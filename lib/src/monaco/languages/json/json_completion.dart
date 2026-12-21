// JSON / JSONC completion.
//
// Port of `vscode-json-languageservice`'s JSON completion
// (`services/jsonCompletion.js`) for the JSON/JSONC core. The upstream worker
// (`jsonWorker.ts` `doComplete`) delegates to the same implementation; this
// port keeps the observable behavior (labels, snippet insert text, replacement
// ranges, filterText/documentation, `isIncomplete`, `$schema` suggestions and
// schema-less similar-object/similar-value fallbacks) while exposing plain Dart
// value objects that the provider bindings adapt to the package's existing
// `CompletionItem` type.
//
// Upstream modes covered:
//   * key completion with a resolved schema: `properties` (description,
//     default/enum/const/examples-driven value snippets, `suggestSortText`,
//     `deprecationMessage`/`doNotSuggest` filtering), `propertyNames`
//     enum/const, already-present keys filtered, `$schema`-root and
//     `fileMatch` schema association;
//   * key completion without a schema: `$schema` at the root, keys copied from
//     similar objects (same key under another property or other array items),
//     and the current unquoted word (`isIncomplete: true`);
//   * value completion with a schema: `enum`/`const` (+ descriptions),
//     `default`/`examples` (+ "Default value" label details), `allOf`/`anyOf`/
//     `oneOf` matching, object `items` / array-form `items` (+ `uniqueItems`),
//     `properties`/`patternProperties`/`additionalProperties` lookup, boolean
//     and null types, object/array filler suggestions, `$schema` suggestion
//     values;
//   * value completion without a schema: similar values for the same property
//     key / array items, boolean complement, `Empty object`/`Empty array`;
//   * JSONC comments: completions are suppressed inside line/block comments.
//
// Documented extensions over upstream (all opt-out where practical):
//   * `isRequired` flags on schema property items derived from the matching
//     object schemas' `required` list (upstream does not distinguish required
//     properties; the provider binding uses this for sort priority);
//   * schema-less JSON literal value templates (`true`, `false`, `null`,
//     `""`, `0`, plus `{}`/`[]` inside object/array value positions) controlled
//     by [JsonCompletionComputer.complete]'s `includeValueTemplates`;
//   * color hex templates (`"#RRGGBB"`, `"#RRGGBBAA"`) for schema `format:
//     color`/`color-hex` values and for schema-less keys that look like color
//     properties (`color`, `background`, `tint`, ...), controlled by
//     `includeColorHexTemplates`.
//   * schema matching follows upstream `JSONDocument.getMatchingSchemas`
//     through the shared validation traversal (`json_schema.dart` /
//     `json_schema_validation.dart`): `not` inversion, `if`/`then`/`else`,
//     `dependentSchemas`, `anyOf`/`oneOf` best-branch selection and
//     draft-dependent array items.
//
// `defaultSnippets` (object/array/scalar `body` and `bodyText`), completion
// resolve (`doResolve`), and the upstream commit-character definitions are
// ported in this file as well:
//   * `defaultSnippets` bodies become snippet items whose insert text comes
//     from upstream `stringifyObject` (`^`-prefixed string values are emitted
//     verbatim as snippet text); `bodyText` is indented per `arrayDepth`;
//     labels fall back to the snippet value JSON and `filterText` strips
//     `$n`/`${n:...}` placeholders. The single-`body` shortcut used when a
//     property key is inserted (`getInsertTextForProperty`) is ported too.
//   * `doResolve` walks registered resolve contributions in reverse order
//     (upstream `JSONCompletion.doResolve`); Monaco's JSON worker registers
//     none, so the default is the identity function, which is what upstream
//     does in this configuration. Locally resolvable (`$schema`-registered,
//     `fileMatch`-registered) schemas already attach documentation during
//     `complete`, so nothing is deferred.
//   * upstream defines `propertyCommitCharacters` (`[':']`) and
//     `valueCommitCharacters` (`[',', '}', ']']`) but 5.3.11 hardcodes
//     `supportsCommitCharacters = false` at the collector call site, so no
//     upstream item carries them. The port mirrors that by default
//     (`commitCharacters` empty); passing `supportsCommitCharacters: true`
//     reproduces the upstream definitions for clients that want them.
//
// `preselect` is part of the item shape so provider bindings can forward it,
// but upstream's JSON completion never sets it (reference captures prove
// `false` for every item); `sortText` comes only from schema
// `suggestSortText` (`properties` and `propertyNames`) and `filterText`
// from `filterTextForValue`/`filterTextForSnippetValue` as elsewhere.
//
// Schema `$ref`s inside the matched schemas are dereferenced by
// `JsonSchemaResolver.resolve` (`json_schema_refs.dart`) before completion
// runs. Still not supported in this slice: triggerSuggest commands on the
// package's existing `CompletionItem` (no command surface), remote schema
// loading (an external `$ref` only resolves to a locally registered schema),
// relative `$schema` resolution, `unevaluatedProperties`/`unevaluatedItems`
// matching, and completion *collection* contributions
// (`collectPropertyCompletions`/`collectValueCompletions`; resolve
// contributions are supported through [JsonCompletionComputer.resolve]).
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_formatter.dart' show JsonTextEdit;
import 'json_parser.dart';
import 'json_schema.dart';
import 'json_scanner.dart';
import 'json_text_document.dart';
import 'json_utils.dart';

/// Trigger characters registered by Monaco's JSON mode
/// (`registerCompletionItemProvider(languageId, ..., [' ', ':', '"'])`).
const Set<String> jsonCompletionTriggerCharacters = <String>{' ', ':', '"'};

/// Completion item kinds the JSON slice produces, mirroring the upstream LSP
/// `CompletionItemKind` values after the `jsonMode.ts` adapter (`Property`,
/// `Value`, `Module`).
enum JsonCompletionItemKind { module, property, value }

/// Upstream commit characters (`jsonCompletion.js`), applied only when the
/// client asks for them: 5.3.11 defines both sets but hardcodes
/// `supportsCommitCharacters = false`, so reference captures never see them.
const List<String> jsonPropertyCommitCharacters = <String>[':'];
const List<String> jsonValueCommitCharacters = <String>[',', '}', ']'];

/// Label details (upstream `labelDetails`), used for default-value proposals.
class JsonCompletionLabelDetails {
  const JsonCompletionLabelDetails({this.description, this.detail});

  final String? description;
  final String? detail;

  @override
  String toString() =>
      'JsonCompletionLabelDetails($description${detail == null ? '' : ', $detail'})';
}

/// One completion suggestion, upstream-shaped.
class JsonCompletionItem {
  const JsonCompletionItem({
    required this.label,
    required this.kind,
    required this.textEdit,
    required this.insertText,
    this.filterText,
    this.sortText,
    this.documentation,
    this.detail,
    this.labelDetails,
    this.commitCharacters = const <String>[],
    this.preselect = false,
    this.triggerSuggest = false,
    this.isRequired = false,
  });

  /// Label shown in the suggest widget (unquoted for property names, JSON
  /// stringified for values, `"..."` for enum/default literals).
  final String label;

  final JsonCompletionItemKind kind;

  /// Replacement range + snippet text (upstream attaches `textEdit` to every
  /// item in the collector).
  final JsonTextEdit textEdit;

  /// Snippet insert text (upstream always sends `InsertTextFormat.Snippet`).
  final String insertText;

  final String? filterText;
  final String? sortText;

  /// Markdown/plain documentation, flattened to a string (upstream sends a
  /// string or a MarkupContent; markdownDescription keeps its markdown).
  final String? documentation;

  final String? detail;
  final JsonCompletionLabelDetails? labelDetails;

  /// Upstream `CompletionItem.commitCharacters`. Empty unless the caller
  /// enables `supportsCommitCharacters` (upstream 5.3.11 hardcodes the flag
  /// off, so reference items never carry them).
  final List<String> commitCharacters;

  /// Upstream `CompletionItem.preselect`. The JSON completion implementation
  /// never sets it; kept so provider bindings can forward the field.
  final bool preselect;

  /// Upstream sets a `triggerSuggest` command when the inserted property ends
  /// with `$1` + the separator; exposed as a flag because the existing
  /// `CompletionItem` has no command field.
  final bool triggerSuggest;

  /// Extension: whether the property key is listed in a matching schema's
  /// `required` array. Upstream does not mark required properties.
  final bool isRequired;

  JsonCompletionItem copyWith({
    String? documentation,
    String? detail,
    JsonCompletionLabelDetails? labelDetails,
  }) {
    return JsonCompletionItem(
      label: label,
      kind: kind,
      textEdit: textEdit,
      insertText: insertText,
      filterText: filterText,
      sortText: sortText,
      documentation: documentation ?? this.documentation,
      detail: detail ?? this.detail,
      labelDetails: labelDetails ?? this.labelDetails,
      commitCharacters: commitCharacters,
      preselect: preselect,
      triggerSuggest: triggerSuggest,
      isRequired: isRequired,
    );
  }

  @override
  String toString() => 'JsonCompletionItem($label, ${kind.name})';
}

/// A registered completion resolve contribution (upstream
/// `JSONCompletionContribution.resolveCompletion`).
///
/// Returning a non-null item short-circuits upstream `doResolve`; returning
/// `null` defers to earlier contributions.
typedef JsonCompletionResolveContribution = JsonCompletionItem? Function(
  JsonCompletionItem item,
);

/// Result of a completion request (upstream `CompletionList`).
class JsonCompletionList {
  const JsonCompletionList({required this.items, this.isIncomplete = false});

  final List<JsonCompletionItem> items;
  final bool isIncomplete;

  int get length => items.length;
  bool get isEmpty => items.isEmpty;
}

/// Computes JSON/JSONC completions for plain text + 1-based position.
class JsonCompletionComputer {
  const JsonCompletionComputer._();

  /// Computes completions at [position] in [text].
  ///
  /// [uri] is used for `fileMatch` schema resolution; a document `$schema`
  /// property works without it. [schemas] are the registered associations (the
  /// language service passes its configured list).
  ///
  /// [supportsCommitCharacters] enables the upstream `commitCharacters`
  /// definitions (property items get `[':']`, value items `[',', '}', ']']`).
  /// Upstream 5.3.11 hardcodes the corresponding client-capability flag off,
  /// so the default (`false`) matches the captured upstream results where no
  /// item carries commit characters.
  static JsonCompletionList complete({
    required String text,
    required Position position,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    bool includeValueTemplates = true,
    bool includeColorHexTemplates = true,
    bool supportsCommitCharacters = false,
  }) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument doc = JsonParser.parse(document, languageId: 'json');
    final int offset = document.offsetAt(position);

    final JsonNode? initialNode = doc.getNodeFromOffset(
      offset,
      includeRightBound: true,
    );
    if (_isInComment(text, initialNode?.offset ?? 0, offset)) {
      return const JsonCompletionList(items: <JsonCompletionItem>[]);
    }

    JsonNode? node = initialNode;
    if (node != null && offset == node.offset + node.length && offset > 0) {
      final String ch = text[offset - 1];
      if ((node.type == JsonNodeType.object && ch == '}') ||
          (node.type == JsonNodeType.array && ch == ']')) {
        node = node.parent;
      }
    }

    final String currentWord = _getCurrentWord(text, offset);
    final Range overwriteRange;
    if (node != null && _isScalar(node.type)) {
      final Position start = document.positionAt(node.offset);
      final Position end = document.positionAt(node.offset + node.length);
      overwriteRange = Range(
        start.lineNumber,
        start.column,
        end.lineNumber,
        end.column,
      );
    } else {
      int overwriteStart = offset - currentWord.length;
      if (overwriteStart > 0 && text[overwriteStart - 1] == '"') {
        overwriteStart--;
      }
      final Position start = document.positionAt(overwriteStart);
      overwriteRange = Range(
        start.lineNumber,
        start.column,
        position.lineNumber,
        position.column,
      );
    }

    final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
      document: doc,
      uri: uri,
      schemas: schemas,
    );
    final _Collector collector = _Collector(
      overwriteRange,
      supportsCommitCharacters: supportsCommitCharacters,
    );

    bool addValue = true;
    JsonNode? currentProperty;
    if (node != null && node.type == JsonNodeType.string) {
      final JsonNode? parent = node.parent;
      if (parent != null &&
          parent.type == JsonNodeType.property &&
          parent.keyNode == node) {
        addValue = parent.valueNode == null;
        currentProperty = parent;
        node = parent.parent;
      }
    }

    // ---- property proposals ------------------------------------------------
    if (node != null && node.type == JsonNodeType.object) {
      // Don't suggest keys when the cursor is just before the opening brace.
      if (node.offset == offset) {
        return const JsonCompletionList(items: <JsonCompletionItem>[]);
      }
      for (final JsonNode property in node.properties) {
        if (currentProperty == null || currentProperty != property) {
          final Object? key = property.keyNode?.value;
          if (key is String) collector.reserve(key);
        }
      }
      String separatorAfter = '';
      if (addValue) {
        separatorAfter = _evaluateSeparatorAfter(
          text,
          document.offsetAt(
            Position(overwriteRange.endLineNumber, overwriteRange.endColumn),
          ),
        );
      }
      if (resolution.isPresent) {
        final Set<String> required = requiredPropertiesForObject(
          doc,
          resolution.schemas,
          node,
        );
        for (final Map<String, Object?> schema in resolution.schemas) {
          _getPropertyCompletions(
            schema,
            doc,
            node,
            addValue,
            separatorAfter,
            collector,
            required,
          );
        }
      } else {
        _getSchemaLessPropertyCompletions(doc, node, collector);
      }
      if (!resolution.isPresent &&
          currentWord.isNotEmpty &&
          text[offset - currentWord.length - 1] != '"') {
        collector.add(
          label: _labelForValue(currentWord),
          kind: JsonCompletionItemKind.property,
          insertText: _getInsertTextForProperty(
            currentWord,
            null,
            false,
            separatorAfter,
          ),
          documentation: '',
        );
        collector.isIncomplete = true;
      }
    }

    // ---- value proposals ---------------------------------------------------
    final Map<String, bool> types = <String, bool>{};
    if (resolution.isPresent) {
      if (resolution.schemas.isEmpty) {
        // Upstream: a `$schema` that cannot be loaded resolves to a truthy
        // schema object with no schema content, so the schema-less fallback is
        // skipped while `$schema` value suggestions still work.
        _getValueCompletions(
          doc,
          null,
          node,
          offset,
          document,
          collector,
          types,
          schemas,
          includeColorHexTemplates,
        );
      } else {
        for (final Map<String, Object?> schema in resolution.schemas) {
          _getValueCompletions(
            doc,
            schema,
            node,
            offset,
            document,
            collector,
            types,
            schemas,
            includeColorHexTemplates,
          );
        }
      }
    } else {
      _getSchemaLessValueCompletions(
        doc,
        node,
        offset,
        document,
        collector,
        JsonSchemaResolver.registeredSchemaIds(schemas),
      );
    }

    // ---- extensions: schema-less literal templates / color hex -------------
    if (!resolution.isPresent) {
      final _ValueContext context = _valueContext(doc, document, offset);
      if (context.active) {
        final String separatorAfter = _evaluateSeparatorAfter(
          text,
          context.offsetForSeparator,
        );
        if (includeValueTemplates) {
          _addSchemaLessValueTemplates(
            includeObjects: context.hasNode,
            separatorAfter: separatorAfter,
            collector: collector,
          );
        }
        if (includeColorHexTemplates &&
            _looksLikeColorKey(context.propertyKey)) {
          _addColorHexValueCompletions(separatorAfter, collector);
        }
      }
    }

    // ---- fillers -----------------------------------------------------------
    if (collector.count == 0) {
      int offsetForSeparator = offset;
      if (node != null && _isScalar(node.type)) {
        offsetForSeparator = node.offset + node.length;
      }
      final String separatorAfter = _evaluateSeparatorAfter(
        text,
        offsetForSeparator,
      );
      _addFillerValueCompletions(types, separatorAfter, collector);
    }

    return JsonCompletionList(
      items: List<JsonCompletionItem>.unmodifiable(collector.items),
      isIncomplete: collector.isIncomplete,
    );
  }

  /// Applies registered resolve contributions to [item], mirroring upstream
  /// `JSONCompletion.doResolve`: contributions are consulted last-registered
  /// first and the first non-null result wins; otherwise [item] is returned
  /// unchanged.
  ///
  /// Monaco's JSON worker builds `vscode-json-languageservice` without any
  /// `contributions` (`jsonWorker.ts`), so in the upstream configuration this
  /// is the identity function: schema documentation is already attached while
  /// completions are computed, and external `$ref` schemas are only resolved
  /// when registered locally (no network), so there is nothing to resolve
  /// asynchronously. The captured reference stores pre/post items for every
  /// resolve fixture and they are always identical.
  static JsonCompletionItem resolve(
    JsonCompletionItem item, {
    List<JsonCompletionResolveContribution> contributions =
        const <JsonCompletionResolveContribution>[],
  }) {
    for (int i = contributions.length - 1; i >= 0; i--) {
      final JsonCompletionItem? resolved = contributions[i](item);
      if (resolved != null) return resolved;
    }
    return item;
  }

  // -------------------------------------------------------------------------
  // Schema property completions.
  // -------------------------------------------------------------------------

  static void _getPropertyCompletions(
    Map<String, Object?> schemaMap,
    JsonDocument doc,
    JsonNode node,
    bool addValue,
    String separatorAfter,
    _Collector collector,
    Set<String> required,
  ) {
    for (final JsonSchemaMatch match in JsonSchemaMatcher.matchingSchemas(
      doc.root!,
      schemaMap,
      focusOffset: node.offset,
    )) {
      if (match.node != node || match.inverted) continue;
      final Map<String, Object?>? schemaProperties = mapOfJsonSchema(
        match.schema['properties'],
      );
      if (schemaProperties != null) {
        for (final MapEntry<String, Object?> entry
            in schemaProperties.entries) {
          final String key = entry.key;
          final Map<String, Object?>? propertySchema = mapOfJsonSchema(
            entry.value,
          );
          if (propertySchema == null) continue;
          if (isJsonSchemaTruthy(propertySchema['deprecationMessage']) ||
              isJsonSchemaTruthy(propertySchema['doNotSuggest'])) {
            continue;
          }
          final String insertText = _getInsertTextForProperty(
            key,
            propertySchema,
            addValue,
            separatorAfter,
          );
          final Object? suggestSortText = propertySchema['suggestSortText'];
          collector.add(
            label: key,
            kind: JsonCompletionItemKind.property,
            insertText: insertText,
            filterText: _getFilterTextForValue(key),
            documentation: _plainDocumentation(propertySchema),
            sortText: suggestSortText is String ? suggestSortText : null,
            triggerSuggest:
                addValue && insertText.endsWith('\$1$separatorAfter'),
            isRequired: required.contains(key),
          );
        }
      }

      final Map<String, Object?>? propertyNames = mapOfJsonSchema(
        match.schema['propertyNames'],
      );
      if (propertyNames != null &&
          !isJsonSchemaTruthy(propertyNames['deprecationMessage']) &&
          !isJsonSchemaTruthy(propertyNames['doNotSuggest'])) {
        void addPropertyName(String name, [String? enumDescription]) {
          final String insertText = _getInsertTextForProperty(
            name,
            null,
            addValue,
            separatorAfter,
          );
          final String documentation =
              (enumDescription != null && enumDescription.isNotEmpty)
              ? enumDescription
              : _plainDocumentation(propertyNames);
          final Object? suggestSortText = propertyNames['suggestSortText'];
          collector.add(
            label: name,
            kind: JsonCompletionItemKind.property,
            insertText: insertText,
            filterText: _getFilterTextForValue(name),
            documentation: documentation,
            sortText: suggestSortText is String ? suggestSortText : null,
            triggerSuggest:
                addValue && insertText.endsWith('\$1$separatorAfter'),
            isRequired: required.contains(name),
          );
        }

        final Object? enumValues = propertyNames['enum'];
        if (enumValues is List) {
          final Object? markdownDescriptions =
              propertyNames['markdownEnumDescriptions'];
          final Object? descriptions = propertyNames['enumDescriptions'];
          for (int i = 0; i < enumValues.length; i++) {
            String? enumDescription;
            if (markdownDescriptions is List &&
                i < markdownDescriptions.length &&
                markdownDescriptions[i] is String) {
              enumDescription = markdownDescriptions[i] as String;
            } else if (descriptions is List &&
                i < descriptions.length &&
                descriptions[i] is String) {
              enumDescription = descriptions[i] as String;
            }
            final Object? value = enumValues[i];
            addPropertyName(
              value is String ? value : jsonStringify(value),
              enumDescription,
            );
          }
        }
        if (propertyNames.containsKey('const')) {
          final Object? value = propertyNames['const'];
          addPropertyName(value is String ? value : jsonStringify(value));
        }
      }
    }
  }

  static void _getSchemaLessPropertyCompletions(
    JsonDocument doc,
    JsonNode node,
    _Collector collector,
  ) {
    void collectCompletionsForSimilarObject(JsonNode object) {
      for (final JsonNode property in object.properties) {
        final Object? key = property.keyNode?.value;
        if (key is! String) continue;
        collector.add(
          label: key,
          kind: JsonCompletionItemKind.property,
          insertText: _getInsertTextForValue(key, ''),
          filterText: _getFilterTextForValue(key),
          documentation: '',
        );
      }
    }

    final JsonNode? parent = node.parent;
    if (parent != null) {
      if (parent.type == JsonNodeType.property) {
        final Object? parentKey = parent.keyNode?.value;
        visitJsonNodes(doc.root, (JsonNode n) {
          if (n.type == JsonNodeType.property &&
              n != parent &&
              n.keyNode?.value == parentKey &&
              n.valueNode?.type == JsonNodeType.object) {
            collectCompletionsForSimilarObject(n.valueNode!);
          }
          return true;
        });
      } else if (parent.type == JsonNodeType.array) {
        for (final JsonNode item in parent.items) {
          if (item.type == JsonNodeType.object && item != node) {
            collectCompletionsForSimilarObject(item);
          }
        }
      }
    } else if (node.type == JsonNodeType.object) {
      collector.add(
        label: r'$schema',
        kind: JsonCompletionItemKind.property,
        insertText: _getInsertTextForProperty(r'$schema', null, true, ''),
        filterText: _getFilterTextForValue(r'$schema'),
        documentation: '',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Schema-less value completions (upstream behavior).
  // -------------------------------------------------------------------------

  static void _getSchemaLessValueCompletions(
    JsonDocument doc,
    JsonNode? node,
    int offset,
    JsonTextDocument document,
    _Collector collector,
    List<String> registeredSchemaIds,
  ) {
    int offsetForSeparator = offset;
    if (node != null && _isScalar(node.type)) {
      offsetForSeparator = node.offset + node.length;
      node = node.parent;
    }
    if (node == null) {
      collector.add(
        label: 'Empty object',
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForValue(<String, Object?>{}, ''),
        documentation: '',
      );
      collector.add(
        label: 'Empty array',
        kind: JsonCompletionItemKind.value,
        insertText: _getInsertTextForValue(<Object?>[], ''),
        documentation: '',
      );
      return;
    }

    final String separatorAfter = _evaluateSeparatorAfter(
      document.text,
      offsetForSeparator,
    );

    void collectSuggestionsForValues(JsonNode value) {
      final JsonNode? parent = value.parent;
      if (parent != null &&
          !jsonNodeContains(parent, offset, includeRightBound: true)) {
        collector.add(
          label: _getLabelTextForMatchingNode(value, document.text),
          kind: _suggestionKindForNodeType(value.type),
          insertText: _getInsertTextForMatchingNode(
            value,
            document.text,
            separatorAfter,
          ),
          documentation: '',
        );
      }
      if (value.type == JsonNodeType.boolean) {
        _addBooleanValueCompletion(
          value.value != true,
          separatorAfter,
          collector,
        );
      }
    }

    if (node.type == JsonNodeType.property) {
      final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
      if (offset > colonOffset) {
        final JsonNode? valueNode = node.valueNode;
        if (valueNode != null &&
            (offset > valueNode.offset + valueNode.length ||
                valueNode.type == JsonNodeType.object ||
                valueNode.type == JsonNodeType.array)) {
          return;
        }
        final Object? parentKey = node.keyNode?.value;
        if (parentKey is String) {
          visitJsonNodes(doc.root, (JsonNode n) {
            if (n.type == JsonNodeType.property &&
                n.keyNode?.value == parentKey &&
                n.valueNode != null) {
              collectSuggestionsForValues(n.valueNode!);
            }
            return true;
          });
        }
        if (parentKey == r'$schema' &&
            node.parent != null &&
            node.parent!.parent == null) {
          _addDollarSchemaCompletions(
            separatorAfter,
            collector,
            registeredSchemaIds,
          );
        }
      }
    }

    if (node.type == JsonNodeType.array) {
      final JsonNode? parent = node.parent;
      if (parent != null && parent.type == JsonNodeType.property) {
        final Object? parentKey = parent.keyNode?.value;
        if (parentKey is String) {
          visitJsonNodes(doc.root, (JsonNode n) {
            if (n.type == JsonNodeType.property &&
                n.keyNode?.value == parentKey &&
                n.valueNode?.type == JsonNodeType.array) {
              for (final JsonNode item in n.valueNode!.items) {
                collectSuggestionsForValues(item);
              }
            }
            return true;
          });
        }
      } else {
        for (final JsonNode item in node.items) {
          collectSuggestionsForValues(item);
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // Schema value completions.
  // -------------------------------------------------------------------------

  static void _getValueCompletions(
    JsonDocument doc,
    Map<String, Object?>? schemaMap,
    JsonNode? node,
    int offset,
    JsonTextDocument document,
    _Collector collector,
    Map<String, bool> types,
    List<JsonSchemaAssociation> schemas,
    bool includeColorHexTemplates,
  ) {
    int offsetForSeparator = offset;
    String? parentKey;
    JsonNode? valueNode;

    if (node != null && _isScalar(node.type)) {
      offsetForSeparator = node.offset + node.length;
      valueNode = node;
      node = node.parent;
    }
    if (node == null) {
      if (schemaMap != null) {
        _addSchemaValueCompletions(
          schemaMap,
          '',
          collector,
          types,
          includeColorHexTemplates: includeColorHexTemplates,
        );
      }
      return;
    }
    if (node.type == JsonNodeType.property) {
      final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
      if (offset > colonOffset) {
        final JsonNode? propertyValue = node.valueNode;
        if (propertyValue != null &&
            offset > propertyValue.offset + propertyValue.length) {
          return; // we are past the value node
        }
        final Object? key = node.keyNode?.value;
        if (key is String) parentKey = key;
        node = node.parent;
      }
    }

    if (node != null &&
        (parentKey != null || node.type == JsonNodeType.array)) {
      final String separatorAfter = _evaluateSeparatorAfter(
        document.text,
        offsetForSeparator,
      );
      final List<JsonSchemaMatch> matching = <JsonSchemaMatch>[];
      if (schemaMap != null) {
        for (final JsonSchemaMatch match in JsonSchemaMatcher.matchingSchemas(
          doc.root!,
          schemaMap,
          focusOffset: node.offset,
          exclude: valueNode,
        )) {
          if (match.node == node && !match.inverted) matching.add(match);
        }
      }

      for (final JsonSchemaMatch match in matching) {
        final Map<String, Object?> schema = match.schema;

        if (node.type == JsonNodeType.array && schema['items'] != null) {
          Set<String>? existingValues;
          if (isJsonSchemaTruthy(schema['uniqueItems'])) {
            existingValues = <String>{};
            for (final JsonNode child in node.items) {
              if (child.type != JsonNodeType.array &&
                  child.type != JsonNodeType.object) {
                existingValues.add(_labelForValue(child.getNodeValue()));
              }
            }
          }
          final bool Function(String)? previousFilter = collector.labelFilter;
          if (existingValues != null) {
            collector.labelFilter = (String label) =>
                !existingValues!.contains(label);
          }
          try {
            final Object? items = schema['items'];
            if (items is List) {
              final int index = _findItemAtOffset(node, document, offset);
              if (index < items.length) {
                _addSchemaValueCompletions(
                  items[index],
                  separatorAfter,
                  collector,
                  types,
                  includeColorHexTemplates: includeColorHexTemplates,
                );
              }
            } else {
              _addSchemaValueCompletions(
                items,
                separatorAfter,
                collector,
                types,
                includeColorHexTemplates: includeColorHexTemplates,
              );
            }
          } finally {
            collector.labelFilter = previousFilter;
          }
        }

        if (parentKey != null) {
          bool propertyMatched = false;
          final Map<String, Object?>? properties = mapOfJsonSchema(
            schema['properties'],
          );
          final Object? propertySchema = properties?[parentKey];
          if (propertySchema != null) {
            propertyMatched = true;
            _addSchemaValueCompletions(
              propertySchema,
              separatorAfter,
              collector,
              types,
              includeColorHexTemplates: includeColorHexTemplates,
            );
          }
          if (!propertyMatched) {
            final Map<String, Object?>? patternProperties = mapOfJsonSchema(
              schema['patternProperties'],
            );
            if (patternProperties != null) {
              for (final MapEntry<String, Object?> entry
                  in patternProperties.entries) {
                final RegExp? regex = tryJsonSchemaRegex(entry.key);
                if (regex != null && regex.hasMatch(parentKey)) {
                  propertyMatched = true;
                  _addSchemaValueCompletions(
                    entry.value,
                    separatorAfter,
                    collector,
                    types,
                    includeColorHexTemplates: includeColorHexTemplates,
                  );
                }
              }
            }
          }
          if (!propertyMatched) {
            final Object? additionalProperties = schema['additionalProperties'];
            if (isJsonSchemaTruthy(additionalProperties)) {
              _addSchemaValueCompletions(
                additionalProperties,
                separatorAfter,
                collector,
                types,
                includeColorHexTemplates: includeColorHexTemplates,
              );
            }
          }
        }
      }

      if (parentKey == r'$schema' && node.parent == null) {
        _addDollarSchemaCompletions(
          separatorAfter,
          collector,
          JsonSchemaResolver.registeredSchemaIds(schemas),
        );
      }
      if (types['boolean'] == true) {
        _addBooleanValueCompletion(true, separatorAfter, collector);
        _addBooleanValueCompletion(false, separatorAfter, collector);
      }
      if (types['null'] == true) {
        _addNullValueCompletion(separatorAfter, collector);
      }
    }
  }

  static void _addSchemaValueCompletions(
    Object? schemaRef,
    String separatorAfter,
    _Collector collector,
    Map<String, bool> types, {
    required bool includeColorHexTemplates,
  }) {
    final Map<String, Object?>? schema = mapOfJsonSchema(schemaRef);
    if (schema == null) return;
    _addEnumValueCompletions(schema, separatorAfter, collector);
    _addDefaultValueCompletions(schema, separatorAfter, collector);
    _collectTypes(schema, types);
    for (final String keyword in const <String>['allOf', 'anyOf', 'oneOf']) {
      final Object? alternatives = schema[keyword];
      if (alternatives is List) {
        for (final Object? alternative in alternatives) {
          _addSchemaValueCompletions(
            alternative,
            separatorAfter,
            collector,
            types,
            includeColorHexTemplates: includeColorHexTemplates,
          );
        }
      }
    }
    if (includeColorHexTemplates && _isColorFormat(schema)) {
      _addColorHexValueCompletions(separatorAfter, collector);
    }
  }

  static void _addEnumValueCompletions(
    Map<String, Object?> schema,
    String separatorAfter,
    _Collector collector,
  ) {
    final Object? schemaType = schema['type'];
    final String? documentation = _optionalDocumentation(schema);
    if (schema.containsKey('const')) {
      final Object? value = schema['const'];
      collector.add(
        label: _labelForValue(value),
        kind: _suggestionKindForSchemaType(schemaType),
        insertText: _getInsertTextForValue(value, separatorAfter),
        documentation: documentation,
      );
    }
    final Object? enumValues = schema['enum'];
    if (enumValues is List) {
      final Object? markdownDescriptions = schema['markdownEnumDescriptions'];
      final Object? descriptions = schema['enumDescriptions'];
      for (int i = 0; i < enumValues.length; i++) {
        String? itemDocumentation = documentation;
        if (markdownDescriptions is List &&
            i < markdownDescriptions.length &&
            markdownDescriptions[i] is String) {
          itemDocumentation = markdownDescriptions[i] as String;
        } else if (descriptions is List &&
            i < descriptions.length &&
            descriptions[i] is String) {
          itemDocumentation = descriptions[i] as String;
        }
        final Object? value = enumValues[i];
        collector.add(
          label: _labelForValue(value),
          kind: _suggestionKindForSchemaType(schemaType),
          insertText: _getInsertTextForValue(value, separatorAfter),
          documentation: itemDocumentation,
        );
      }
    }
  }

  static void _addDefaultValueCompletions(
    Map<String, Object?> schema,
    String separatorAfter,
    _Collector collector, [
    int arrayDepth = 0,
  ]) {
    bool hasProposals = false;
    Object? wrap(Object? value) {
      Object? wrapped = value;
      for (int i = 0; i < arrayDepth; i++) {
        wrapped = <Object?>[wrapped];
      }
      return wrapped;
    }

    JsonCompletionItemKind kindFor() => arrayDepth > 0
        ? JsonCompletionItemKind.value
        : _suggestionKindForSchemaType(schema['type']);

    if (schema.containsKey('default')) {
      final Object? value = wrap(schema['default']);
      collector.add(
        label: _labelForValue(value),
        kind: kindFor(),
        insertText: _getInsertTextForValue(value, separatorAfter),
        labelDetails: const JsonCompletionLabelDetails(
          description: 'Default value',
        ),
      );
      hasProposals = true;
    }
    final Object? examples = schema['examples'];
    if (examples is List) {
      for (final Object? example in examples) {
        final Object? value = wrap(example);
        collector.add(
          label: _labelForValue(value),
          kind: kindFor(),
          insertText: _getInsertTextForValue(value, separatorAfter),
        );
        hasProposals = true;
      }
    }
    final Object? defaultSnippets = schema['defaultSnippets'];
    if (defaultSnippets is List) {
      for (final Object? entry in defaultSnippets) {
        final Map<String, Object?>? snippet = mapOfJsonSchema(entry);
        if (snippet == null) continue;
        Object? type = schema['type'];
        Object? value = snippet['body'];
        String? label = snippet['label'] is String
            ? snippet['label'] as String
            : null;
        String? insertText;
        String? filterText;
        if (snippet.containsKey('body')) {
          // Upstream shadows `type` inside this branch (`let type =
          // schema.type`) and the `arrayDepth` loop only mutates that shadow,
          // so the item kind still comes from the schema type (a snippet body
          // wrapped for an array item stays `module` for object schemas).
          for (int i = 0; i < arrayDepth; i++) {
            value = <Object?>[value];
          }
          insertText = _getInsertTextForSnippetValue(value, separatorAfter);
          filterText = _getFilterTextForSnippetValue(value);
          label ??= _getLabelForSnippetValue(value);
        } else {
          final Object? bodyText = snippet['bodyText'];
          if (bodyText is! String) continue;
          String prefix = '';
          String suffix = '';
          String indent = '';
          for (int i = 0; i < arrayDepth; i++) {
            prefix = '$prefix$indent[\n';
            suffix = '$suffix\n$indent]';
            indent += '\t';
            type = 'array';
          }
          insertText =
              '$prefix$indent${bodyText.split('\n').join('\n$indent')}'
              '$suffix$separatorAfter';
          label ??= insertText;
          filterText = insertText.replaceAll('\n', '');
        }
        collector.add(
          label: label,
          kind: _suggestionKindForSchemaType(type),
          insertText: insertText,
          filterText: filterText,
          documentation: _snippetDocumentation(snippet),
        );
        hasProposals = true;
      }
    }
    final Object? items = schema['items'];
    if (!hasProposals && items is Map && arrayDepth < 5) {
      final Map<String, Object?>? itemSchema = mapOfJsonSchema(items);
      if (itemSchema != null) {
        _addDefaultValueCompletions(
          itemSchema,
          separatorAfter,
          collector,
          arrayDepth + 1,
        );
      }
    }
  }

  static void _collectTypes(
    Map<String, Object?> schema,
    Map<String, bool> types,
  ) {
    if (schema['enum'] is List || schema.containsKey('const')) return;
    final Object? type = schema['type'];
    if (type is List) {
      for (final Object? entry in type) {
        if (entry is String) types[entry] = true;
      }
    } else if (type is String) {
      types[type] = true;
    }
  }

  static void _addFillerValueCompletions(
    Map<String, bool> types,
    String separatorAfter,
    _Collector collector,
  ) {
    if (types['object'] == true) {
      collector.add(
        label: '{}',
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForGuessedValue(
          <String, Object?>{},
          separatorAfter,
        ),
        detail: 'New object',
        documentation: '',
      );
    }
    if (types['array'] == true) {
      collector.add(
        label: '[]',
        kind: JsonCompletionItemKind.value,
        insertText: _getInsertTextForGuessedValue(<Object?>[], separatorAfter),
        detail: 'New array',
        documentation: '',
      );
    }
  }

  static void _addBooleanValueCompletion(
    bool value,
    String separatorAfter,
    _Collector collector,
  ) {
    collector.add(
      label: value ? 'true' : 'false',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(value, separatorAfter),
      documentation: '',
    );
  }

  static void _addNullValueCompletion(
    String separatorAfter,
    _Collector collector,
  ) {
    collector.add(
      label: 'null',
      kind: JsonCompletionItemKind.value,
      insertText: 'null$separatorAfter',
      documentation: '',
    );
  }

  static void _addDollarSchemaCompletions(
    String separatorAfter,
    _Collector collector,
    List<String> registeredSchemaIds,
  ) {
    for (final String schemaId in registeredSchemaIds) {
      String value = schemaId;
      if (value.startsWith('http://json-schema.org/draft-')) {
        value = '$value#';
      }
      collector.add(
        label: _labelForValue(value),
        kind: JsonCompletionItemKind.module,
        insertText: _getInsertTextForValue(value, separatorAfter),
        filterText: _getFilterTextForValue(value),
        documentation: '',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Extensions: schema-less value templates and color hex templates.
  // -------------------------------------------------------------------------

  static void _addSchemaLessValueTemplates({
    required bool includeObjects,
    required String separatorAfter,
    required _Collector collector,
  }) {
    collector.add(
      label: 'true',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(true, separatorAfter),
      documentation: '',
    );
    collector.add(
      label: 'false',
      kind: JsonCompletionItemKind.value,
      insertText: _getInsertTextForValue(false, separatorAfter),
      documentation: '',
    );
    collector.add(
      label: 'null',
      kind: JsonCompletionItemKind.value,
      insertText: 'null$separatorAfter',
      documentation: '',
    );
    collector.add(
      label: '""',
      kind: JsonCompletionItemKind.value,
      insertText: '"${r'$'}{1:}"$separatorAfter',
      documentation: '',
    );
    collector.add(
      label: '0',
      kind: JsonCompletionItemKind.value,
      insertText: '${r'$'}{1:0}$separatorAfter',
      documentation: '',
    );
    if (includeObjects) {
      collector.add(
        label: '{}',
        kind: JsonCompletionItemKind.module,
        insertText: '{\$1}$separatorAfter',
        documentation: '',
      );
      collector.add(
        label: '[]',
        kind: JsonCompletionItemKind.value,
        insertText: '[\$1]$separatorAfter',
        documentation: '',
      );
    }
  }

  static void _addColorHexValueCompletions(
    String separatorAfter,
    _Collector collector,
  ) {
    for (final String hex in const <String>['#RRGGBB', '#RRGGBBAA']) {
      collector.add(
        label: _labelForValue(hex),
        kind: JsonCompletionItemKind.value,
        insertText: '"#${r'$'}{1:${hex.substring(1)}}"$separatorAfter',
        filterText: _getFilterTextForValue(hex),
        documentation: 'Hex color',
      );
    }
  }

  static bool _isColorFormat(Map<String, Object?> schema) {
    final Object? format = schema['format'];
    return format == 'color' || format == 'color-hex';
  }

  static final RegExp _colorKeyPattern = RegExp(
    r'^(?:bg|.*(?:colou?r|background|foreground|tint|fill|stroke|border))$',
    caseSensitive: false,
  );

  static bool _looksLikeColorKey(String? key) =>
      key != null && _colorKeyPattern.hasMatch(key);

  /// Classifies the cursor position for schema-less value templates/color hex.
  static _ValueContext _valueContext(
    JsonDocument doc,
    JsonTextDocument document,
    int offset,
  ) {
    JsonNode? node = doc.getNodeFromOffset(offset, includeRightBound: true);
    if (node != null && offset == node.offset + node.length && offset > 0) {
      final String ch = document.text[offset - 1];
      if ((node.type == JsonNodeType.object && ch == '}') ||
          (node.type == JsonNodeType.array && ch == ']')) {
        node = node.parent;
      }
    }
    if (node == null) {
      return _ValueContext(
        active: true,
        offsetForSeparator: offset,
        hasNode: false,
      );
    }
    switch (node.type) {
      case JsonNodeType.property:
        final int colonOffset = node.colonOffset > 0 ? node.colonOffset : 0;
        if (offset <= colonOffset) {
          return const _ValueContext.inactive();
        }
        final JsonNode? valueNode = node.valueNode;
        final Object? key = node.keyNode?.value;
        if (valueNode == null) {
          return _ValueContext(
            active: true,
            offsetForSeparator: offset,
            propertyKey: key is String ? key : null,
            hasNode: true,
          );
        }
        if (valueNode.type == JsonNodeType.object ||
            valueNode.type == JsonNodeType.array) {
          return const _ValueContext.inactive();
        }
        return _ValueContext(
          active: true,
          offsetForSeparator: valueNode.offset + valueNode.length,
          propertyKey: key is String ? key : null,
          hasNode: true,
        );
      case JsonNodeType.array:
        final JsonNode? parent = node.parent;
        Object? key;
        if (parent != null &&
            parent.type == JsonNodeType.property &&
            parent.valueNode == node) {
          key = parent.keyNode?.value;
        }
        return _ValueContext(
          active: true,
          offsetForSeparator: offset,
          propertyKey: key is String ? key : null,
          hasNode: true,
        );
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        final JsonNode? parent = node.parent;
        final int end = node.offset + node.length;
        if (parent == null) {
          return _ValueContext(
            active: true,
            offsetForSeparator: end,
            hasNode: true,
          );
        }
        if (parent.type == JsonNodeType.property) {
          final int colonOffset = parent.colonOffset > 0
              ? parent.colonOffset
              : 0;
          if (parent.valueNode == node && offset > colonOffset) {
            final Object? key = parent.keyNode?.value;
            return _ValueContext(
              active: true,
              offsetForSeparator: end,
              propertyKey: key is String ? key : null,
              hasNode: true,
            );
          }
          return const _ValueContext.inactive();
        }
        if (parent.type == JsonNodeType.array) {
          return _ValueContext(
            active: true,
            offsetForSeparator: end,
            hasNode: true,
          );
        }
        return const _ValueContext.inactive();
      case JsonNodeType.object:
        return const _ValueContext.inactive();
    }
  }

  // -------------------------------------------------------------------------
  // Snippet / text helpers (upstream jsonCompletion.js).
  // -------------------------------------------------------------------------

  static String _labelForValue(Object? value) => jsonStringify(value);
  static String _getFilterTextForValue(Object? value) => jsonStringify(value);

  /// Upstream snippet-placeholder regex
  /// (`/\$\{\d+:([^}]+)\}|\$\d+/g`).
  static final RegExp _snippetPlaceholderPattern = RegExp(
    r'\$\{\d+:([^}]+)\}|\$\d+',
  );

  /// Upstream `getFilterTextForSnippetValue`: compact JSON with `$n` and
  /// `${n:default}` snippet placeholders stripped (`$1` disappears, the
  /// placeholder default is kept).
  static String _getFilterTextForSnippetValue(Object? value) =>
      jsonStringify(value).replaceAllMapped(
        _snippetPlaceholderPattern,
        (Match match) => match.group(1) ?? '',
      );

  /// Upstream `getLabelForSnippetValue`: compact JSON with snippet
  /// placeholders stripped.
  static String _getLabelForSnippetValue(Object? value) => jsonStringify(value)
      .replaceAllMapped(
        _snippetPlaceholderPattern,
        (Match match) => match.group(1) ?? '',
      );

  /// Upstream `getInsertTextForSnippetValue`: `stringifyObject` (string values
  /// beginning with `^` become verbatim snippet text) plus the separator.
  static String _getInsertTextForSnippetValue(
    Object? value,
    String separatorAfter,
  ) => '${jsonStringifySnippetValue(value)}$separatorAfter';

  /// Upstream `fromMarkup(s.markdownDescription) || s.description` for a
  /// `defaultSnippets` entry. An empty `description` stays an empty string
  /// (upstream sends `''` rather than omitting documentation).
  static String? _snippetDocumentation(Map<String, Object?> snippet) {
    final Object? markdown = snippet['markdownDescription'];
    if (markdown is String && markdown.isNotEmpty) return markdown;
    final Object? description = snippet['description'];
    return description is String ? description : null;
  }

  static String _getInsertTextForPlainText(String text) {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < text.length; i++) {
      final String ch = text[i];
      if (ch == r'\' || ch == r'$' || ch == '}') {
        buffer.write(r'\');
      }
      buffer.write(ch);
    }
    return buffer.toString();
  }

  static String _getInsertTextForValue(Object? value, String separatorAfter) {
    final String text = jsonPrettyStringify(value);
    if (text == '{}') {
      return '{\$1}$separatorAfter';
    }
    if (text == '[]') {
      return '[\$1]$separatorAfter';
    }
    return _getInsertTextForPlainText('$text$separatorAfter');
  }

  static String _getInsertTextForGuessedValue(
    Object? value,
    String separatorAfter,
  ) {
    if (value == null) {
      return '${r'$'}{1:null}$separatorAfter';
    }
    if (value is Map || value is List) {
      return _getInsertTextForValue(value, separatorAfter);
    }
    if (value is String) {
      final String quoted = jsonStringify(value);
      final String stripped = quoted.substring(1, quoted.length - 1);
      return '"${r'$'}{1:${_getInsertTextForPlainText(stripped)}}"$separatorAfter';
    }
    if (value is num || value is bool) {
      return '${r'$'}{1:${jsonStringify(value)}}$separatorAfter';
    }
    return _getInsertTextForValue(value, separatorAfter);
  }

  static String _getInsertTextForProperty(
    String key,
    Map<String, Object?>? propertySchema,
    bool addValue,
    String separatorAfter,
  ) {
    final String propertyText = _getInsertTextForValue(key, '');
    if (!addValue) return propertyText;
    final String resultText = '$propertyText: ';
    String? value;
    int nValueProposals = 0;
    if (propertySchema != null) {
      final Object? defaultSnippets = propertySchema['defaultSnippets'];
      if (defaultSnippets is List) {
        if (defaultSnippets.length == 1) {
          final Map<String, Object?>? snippet = mapOfJsonSchema(
            defaultSnippets[0],
          );
          if (snippet != null && snippet.containsKey('body')) {
            value = _getInsertTextForSnippetValue(snippet['body'], '');
          }
        }
        nValueProposals += defaultSnippets.length;
      }
      final Object? enumValues = propertySchema['enum'];
      if (enumValues is List) {
        if (enumValues.length == 1) {
          value = _getInsertTextForGuessedValue(enumValues[0], '');
        }
        nValueProposals += enumValues.length;
      }
      if (propertySchema.containsKey('const')) {
        value ??= _getInsertTextForGuessedValue(propertySchema['const'], '');
        nValueProposals++;
      }
      if (propertySchema.containsKey('default')) {
        value ??= _getInsertTextForGuessedValue(propertySchema['default'], '');
        nValueProposals++;
      }
      final Object? examples = propertySchema['examples'];
      if (examples is List && examples.isNotEmpty) {
        value ??= _getInsertTextForGuessedValue(examples[0], '');
        nValueProposals += examples.length;
      }
      if (nValueProposals == 0) {
        Object? type = propertySchema['type'];
        if (type is List) {
          type = type.isNotEmpty ? type[0] : null;
        }
        if (type == null) {
          if (propertySchema['properties'] != null) {
            type = 'object';
          } else if (propertySchema['items'] != null) {
            type = 'array';
          }
        }
        switch (type) {
          case 'boolean':
            value = '\$1';
          case 'string':
            value = '"\$1"';
          case 'object':
            value = '{\$1}';
          case 'array':
            value = '[\$1]';
          case 'number':
          case 'integer':
            value = '${r'$'}{1:0}';
          case 'null':
            value = '${r'$'}{1:null}';
          default:
            return propertyText;
        }
      }
    }
    if (value == null || value.isEmpty || nValueProposals > 1) {
      value = '\$1';
    }
    return '$resultText$value$separatorAfter';
  }

  static String _getLabelTextForMatchingNode(JsonNode node, String text) {
    switch (node.type) {
      case JsonNodeType.array:
        return '[]';
      case JsonNodeType.object:
        return '{}';
      case JsonNodeType.property:
        return text.substring(node.offset, node.offset + node.length);
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return text.substring(node.offset, node.offset + node.length);
    }
  }

  static String _getInsertTextForMatchingNode(
    JsonNode node,
    String text,
    String separatorAfter,
  ) {
    switch (node.type) {
      case JsonNodeType.array:
        return _getInsertTextForValue(<Object?>[], separatorAfter);
      case JsonNodeType.object:
        return _getInsertTextForValue(<String, Object?>{}, separatorAfter);
      case JsonNodeType.property:
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        final String content =
            text.substring(node.offset, node.offset + node.length) +
            separatorAfter;
        return _getInsertTextForPlainText(content);
    }
  }

  static String? _optionalDocumentation(Map<String, Object?> schema) {
    final Object? markdown = schema['markdownDescription'];
    if (markdown is String && markdown.isNotEmpty) return markdown;
    final Object? description = schema['description'];
    if (description is String && description.isNotEmpty) return description;
    return null;
  }

  static String _plainDocumentation(Map<String, Object?> schema) =>
      _optionalDocumentation(schema) ?? '';

  static JsonCompletionItemKind _suggestionKindForSchemaType(Object? type) {
    Object? effective = type;
    if (effective is List) {
      effective = effective.isNotEmpty ? effective[0] : null;
    }
    if (effective == 'object') return JsonCompletionItemKind.module;
    if (effective == 'property') return JsonCompletionItemKind.property;
    return JsonCompletionItemKind.value;
  }

  static JsonCompletionItemKind _suggestionKindForNodeType(JsonNodeType type) {
    switch (type) {
      case JsonNodeType.object:
        return JsonCompletionItemKind.module;
      case JsonNodeType.property:
        return JsonCompletionItemKind.property;
      case JsonNodeType.array:
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return JsonCompletionItemKind.value;
    }
  }

  static bool _isScalar(JsonNodeType type) {
    switch (type) {
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        return true;
      case JsonNodeType.object:
      case JsonNodeType.array:
      case JsonNodeType.property:
        return false;
    }
  }

  // -------------------------------------------------------------------------
  // Scanner helpers (ported verbatim from jsonCompletion.js).
  // -------------------------------------------------------------------------

  static String _getCurrentWord(String text, int offset) {
    int i = offset - 1;
    while (i >= 0 && !' \t\n\r\v":{[,]}'.contains(text[i])) {
      i--;
    }
    return text.substring(i + 1, offset);
  }

  static String _evaluateSeparatorAfter(String text, int offset) {
    final JsonScanner scanner = JsonScanner(text, ignoreTrivia: true);
    scanner.setPosition(offset);
    final JsonSyntaxKind token = scanner.scan();
    switch (token) {
      case JsonSyntaxKind.commaToken:
      case JsonSyntaxKind.closeBraceToken:
      case JsonSyntaxKind.closeBracketToken:
      case JsonSyntaxKind.eof:
        return '';
      default:
        return ',';
    }
  }

  static int _findItemAtOffset(
    JsonNode node,
    JsonTextDocument document,
    int offset,
  ) {
    final JsonScanner scanner = JsonScanner(document.text, ignoreTrivia: true);
    final List<JsonNode> children = node.items;
    for (int i = children.length - 1; i >= 0; i--) {
      final JsonNode child = children[i];
      if (offset > child.offset + child.length) {
        scanner.setPosition(child.offset + child.length);
        final JsonSyntaxKind token = scanner.scan();
        if (token == JsonSyntaxKind.commaToken &&
            offset >= scanner.tokenOffset + scanner.tokenLength) {
          return i + 1;
        }
        return i;
      } else if (offset >= child.offset) {
        return i;
      }
    }
    return 0;
  }

  static bool _isInComment(String text, int start, int offset) {
    final JsonScanner scanner = JsonScanner(text, ignoreTrivia: false);
    scanner.setPosition(start);
    JsonSyntaxKind token = scanner.scan();
    while (token != JsonSyntaxKind.eof &&
        scanner.tokenOffset + scanner.tokenLength < offset) {
      token = scanner.scan();
    }
    return (token == JsonSyntaxKind.lineCommentTrivia ||
            token == JsonSyntaxKind.blockCommentTrivia) &&
        scanner.tokenOffset <= offset;
  }
}

/// Cursor classification for the schema-less value template extension.
class _ValueContext {
  const _ValueContext({
    required this.active,
    required this.offsetForSeparator,
    this.propertyKey,
    this.hasNode = true,
  });

  const _ValueContext.inactive()
    : active = false,
      offsetForSeparator = 0,
      propertyKey = null,
      hasNode = false;

  final bool active;
  final int offsetForSeparator;
  final String? propertyKey;
  final bool hasNode;
}

/// Accumulates completion items with upstream's label de-duplication/shortening
/// and documentation merging rules.
class _Collector {
  _Collector(this.overwriteRange, {this.supportsCommitCharacters = false});

  final Range overwriteRange;
  final List<JsonCompletionItem> items = <JsonCompletionItem>[];
  final Map<String, JsonCompletionItem?> _proposed =
      <String, JsonCompletionItem?>{};
  bool isIncomplete = false;

  /// Whether added items carry upstream's commit-character definitions.
  /// Upstream 5.3.11 hardcodes this off at the collector call site.
  final bool supportsCommitCharacters;

  /// When set, labels rejected by this filter are dropped (upstream's
  /// `uniqueItems` collector wrapper).
  bool Function(String label)? labelFilter;

  int get count => items.length;

  /// Marks [label] as already present without adding an item (upstream
  /// pre-populates existing object keys so they are not suggested again).
  void reserve(String label) {
    _proposed.putIfAbsent(label, () => null);
  }

  void add({
    required String label,
    required JsonCompletionItemKind kind,
    required String insertText,
    String? filterText,
    String? sortText,
    String? documentation,
    String? detail,
    JsonCompletionLabelDetails? labelDetails,
    bool triggerSuggest = false,
    bool isRequired = false,
  }) {
    final bool Function(String)? filter = labelFilter;
    if (filter != null && !filter(label)) return;

    if (!_proposed.containsKey(label)) {
      String finalLabel = label.replaceAll('\n', '↵');
      if (finalLabel.length > 60) {
        final String shortened = '${finalLabel.substring(0, 57).trim()}...';
        if (!_proposed.containsKey(shortened)) {
          finalLabel = shortened;
        }
      }
      final JsonCompletionItem item = JsonCompletionItem(
        label: finalLabel,
        kind: kind,
        textEdit: JsonTextEdit(range: overwriteRange, newText: insertText),
        insertText: insertText,
        filterText: filterText,
        sortText: sortText,
        documentation: documentation,
        detail: detail,
        labelDetails: labelDetails,
        commitCharacters: supportsCommitCharacters
            ? (kind == JsonCompletionItemKind.property
                  ? jsonPropertyCommitCharacters
                  : jsonValueCommitCharacters)
            : const <String>[],
        triggerSuggest: triggerSuggest,
        isRequired: isRequired,
      );
      _proposed[finalLabel] = item;
      items.add(item);
      return;
    }

    final JsonCompletionItem? existing = _proposed[label];
    if (existing == null) return;
    final bool replaceDocumentation =
        (existing.documentation == null || existing.documentation!.isEmpty) &&
        documentation != null &&
        documentation.isNotEmpty;
    final bool replaceDetail =
        (existing.detail == null || existing.detail!.isEmpty) &&
        detail != null &&
        detail.isNotEmpty;
    final bool replaceLabelDetails =
        existing.labelDetails == null && labelDetails != null;
    if (!replaceDocumentation && !replaceDetail && !replaceLabelDetails) {
      return;
    }
    final JsonCompletionItem updated = existing.copyWith(
      documentation: replaceDocumentation ? documentation : null,
      detail: replaceDetail ? detail : null,
      labelDetails: replaceLabelDetails ? labelDetails : null,
    );
    final int index = items.indexOf(existing);
    if (index >= 0) items[index] = updated;
    _proposed[existing.label] = updated;
  }
}
