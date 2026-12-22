// JSON / JSONC hover.
//
// Port of `vscode-json-languageservice`'s JSON hover
// (`services/jsonHover.js`): hover on an object key resolves the property's
// value node, hover on an object/array interior returns `null`, the hover
// range is the hovered key/value/container and the schema title, description
// and matched enum value description are rendered as markdown.
//
// Extensions over upstream (which returns `null` without a schema and only
// title/description/enum-description with one):
//   * AST hover without a schema: type, source value, property key and JSON
//     path derived from the parsed document;
//   * schema details: `type`, `default`, `const`, `required`, the full `enum`
//     value list, the matched enum/const value and the JSON path;
//   * hovering a property whose value is missing (cursor after the colon)
//     resolves the property schema for these extension details;
//   * remarks about `$schema`/`fileMatch` resolution match the completion
//     slice (see `json_schema.dart`): a `$schema` that cannot be loaded is
//     treated as a resolved-but-empty schema, so no AST-only fallback fires;
//     schema matching follows upstream `getMatchingSchemas` through the shared
//     validation traversal (`json_schema.dart` / `json_schema_validation.dart`:
//     `not` inversion, `if`/`then`/`else`, `dependentSchemas`,
//     `anyOf`/`oneOf` best-branch selection and draft-dependent array items).
//     One `matchingSchemasForAll` call runs over the single resolved root;
//     several `fileMatch` schemas resolve to upstream's synthetic
//     `{allOf: [...]}` wrapper (`createCombinedSchema`, 2020-12 default draft),
//     so branch draft declarations do not override the wrapper's draft;
//     schema `$ref`s (local pointers,
//     anchors, external absolute/relative references to locally registered
//     schemas, and transitive remote references in the async path) are
//     resolved before matching (`json_schema_refs.dart`).
//     `hoverAsync` / `JsonHoverComputer.hover(resolution:)` accept the schema
//     resolution from `JsonSchemaResolver.resolveAsync`, so relative/remote
//     `$schema`, external `fileMatch` schemas and transitive remote `$ref`
//     targets loaded by the host request callback are used; the synchronous
//     `hover` path resolves locally only.
//
// [JsonHover.upstreamMarkdown] keeps the upstream-compatible portion (title /
// description / enum value description) separate from the extension lines so
// tests can compare it directly against captured upstream output.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../textbuffer/position.dart';
import '../../textbuffer/range.dart';
import 'json_parser.dart';
import 'json_schema.dart';
import 'json_text_document.dart';
import 'json_utils.dart';

/// A JSON hover result.
class JsonHover {
  const JsonHover({
    required this.range,
    required this.nodeType,
    required this.isKey,
    required this.path,
    this.propertyKey,
    this.value,
    this.valueText,
    this.title,
    this.description,
    this.descriptionIsMarkdown = false,
    this.enumValueDescription,
    this.enumValueDescriptionIsMarkdown = false,
    this.enumValueLabel,
    this.enumValues,
    this.hasConst = false,
    this.constValue,
    this.schemaType,
    this.hasDefault = false,
    this.defaultValue,
    this.required,
    this.fromSchema = false,
    this.schemaPresent = false,
    this.upstreamMarkdown,
  });

  /// Range of the hovered key/value/container (upstream `hoverRange`).
  final Range range;

  /// Type of the hovered node. For a key hover this is the value node's type;
  /// a property without a value is [JsonNodeType.property].
  final JsonNodeType nodeType;

  /// Whether the cursor was on an object property key.
  final bool isKey;

  /// Property key for key hovers and direct property values; `null` for array
  /// items and root containers.
  final String? propertyKey;

  /// Evaluated AST value of the hovered node (`null` for property nodes).
  final Object? value;

  /// Source text of a scalar value node (`null` for containers/property nodes).
  final String? valueText;

  /// JSON path from the root (`[]` for the root node).
  final List<Object?> path;

  /// Schema `title` (from matching schemas or the property-schema fallback).
  final String? title;

  /// Schema `markdownDescription` or `description` (raw; see
  /// [descriptionIsMarkdown]).
  final String? description;

  /// Whether [description] came from `markdownDescription`.
  final bool descriptionIsMarkdown;

  /// Description for the matched enum value (`enumDescriptions` or
  /// `markdownEnumDescriptions`).
  final String? enumValueDescription;

  /// Whether [enumValueDescription] came from `markdownEnumDescriptions`.
  final bool enumValueDescriptionIsMarkdown;

  /// Label of the matched enum value (string values as-is, others JSON).
  final String? enumValueLabel;

  /// The schema's full `enum` list, when present.
  final List<Object?>? enumValues;

  /// Whether the schema declared `const` (even when the value is `null`).
  final bool hasConst;

  /// The schema's `const` value.
  final Object? constValue;

  /// Schema `type` (`String`, or `a | b` for list types).
  final String? schemaType;

  /// Whether the schema declared `default`.
  final bool hasDefault;

  /// The schema's `default` value.
  final Object? defaultValue;

  /// Whether the property key is required by the parent object's matching
  /// schemas; `null` when the hover is not on a property or no schema applied.
  final bool? required;

  /// Whether a schema matched the hovered node.
  final bool fromSchema;

  /// Whether the document resolved to a schema (including a declared but
  /// unloadable `$schema`).
  final bool schemaPresent;

  /// Upstream-compatible markdown (title, description, enum description) or
  /// `null` when upstream would return no hover (no schema and no `$schema`).
  final String? upstreamMarkdown;

  /// Full markdown shown by the provider: [upstreamMarkdown] followed by the
  /// extension details (type, const/default, required, allowed values, value,
  /// path).
  String get markdown {
    final List<String> sections = <String>[];
    if (upstreamMarkdown != null && upstreamMarkdown!.isNotEmpty) {
      sections.add(upstreamMarkdown!);
    }

    final List<String> lines = <String>[];
    if (!schemaPresent) {
      if (isKey) {
        lines.add('Property `${propertyKey ?? ''}`');
      } else if (propertyKey == null && nodeType == JsonNodeType.object) {
        lines.add('Object');
      } else if (propertyKey == null && nodeType == JsonNodeType.array) {
        lines.add('Array');
      }
    } else if (nodeType == JsonNodeType.property) {
      lines.add('Property `${propertyKey ?? ''}`');
    }

    final String? effectiveType =
        schemaType ??
        (nodeType == JsonNodeType.property ? null : jsonNodeTypeName(nodeType));
    if (effectiveType != null) {
      lines.add('Type: `$effectiveType`');
    }
    if (hasConst) {
      lines.add('Const: `${_hoverMarkdownCode(jsonStringify(constValue))}`');
    }
    if (hasDefault) {
      lines.add(
        'Default: `${_hoverMarkdownCode(jsonStringify(defaultValue))}`',
      );
    }
    if (required != null) {
      lines.add('Required: $required');
    }
    if (enumValues != null && enumValues!.isNotEmpty) {
      final String allowed = enumValues!
          .map((Object? v) => '`${_hoverMarkdownCode(jsonStringify(v))}`')
          .join(', ');
      lines.add('Allowed values: $allowed');
    }
    if (valueText != null) {
      lines.add('Value: `${_hoverMarkdownCode(valueText!)}`');
    }
    lines.add('Path: `${_hoverMarkdownCode(_hoverFormatPath(path))}`');

    sections.add(lines.join('\n'));
    return sections.join('\n\n');
  }

  @override
  String toString() => 'JsonHover(${jsonNodeTypeName(nodeType)} @$path)';
}

/// Computes JSON/JSONC hovers for plain text + 1-based position.
class JsonHoverComputer {
  const JsonHoverComputer._();

  /// Computes a hover at [position] in [text].
  ///
  /// [uri] is used for `fileMatch` schema resolution; a root `$schema` works
  /// without it. Returns `null` when there is no node at the position or when
  /// the position is inside an object/array (not on its braces), matching
  /// upstream.
  ///
  /// [resolution] is an already-resolved schema set (from
  /// `JsonSchemaResolver.resolveAsync`, used by `JsonLanguageService.hoverAsync`
  /// for remote/relative `$schema` loading); `null` resolves locally.
  static JsonHover? hover({
    required String text,
    required Position position,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    JsonSchemaResolution? resolution,
  }) {
    final JsonTextDocument document = JsonTextDocument(text);
    final JsonDocument doc = JsonParser.parse(document, languageId: 'json');
    final int offset = document.offsetAt(position);

    JsonNode? node = doc.getNodeFromOffset(offset);
    if (node == null) return null;
    if ((node.type == JsonNodeType.object || node.type == JsonNodeType.array) &&
        offset > node.offset + 1 &&
        offset < node.offset + node.length - 1) {
      return null;
    }
    final JsonNode hoverRangeNode = node;

    bool isKey = false;
    String? keyFromKeyNode;
    if (node.type == JsonNodeType.string) {
      final JsonNode? parent = node.parent;
      if (parent != null &&
          parent.type == JsonNodeType.property &&
          parent.keyNode == node) {
        isKey = true;
        final JsonNode? valueNode = parent.valueNode;
        if (valueNode == null) return null;
        final Object? key = node.value;
        keyFromKeyNode = key is String ? key : null;
        node = valueNode;
      }
    }

    String? propertyKey;
    if (isKey) {
      propertyKey = keyFromKeyNode;
    } else if (node.type == JsonNodeType.property) {
      final Object? key = node.keyNode?.value;
      propertyKey = key is String ? key : null;
    } else if (node.parent != null &&
        node.parent!.type == JsonNodeType.property &&
        node.parent!.valueNode == node) {
      final Object? key = node.parent!.keyNode?.value;
      propertyKey = key is String ? key : null;
    }

    final List<Object?> path;
    if (node.type == JsonNodeType.property) {
      final Object? key = node.keyNode?.value;
      path = <Object?>[...jsonNodePath(node.parent!), if (key is String) key];
    } else {
      path = jsonNodePath(node);
    }

    final JsonSchemaResolution resolved =
        resolution ??
        JsonSchemaResolver.resolve(document: doc, uri: uri, schemas: schemas);
    final List<JsonSchemaMatch> matches = <JsonSchemaMatch>[];
    if (resolved.schemas.isNotEmpty && doc.root != null) {
      // Upstream `JSONHover`: ONE `doc.getMatchingSchemas(schema.schema,
      // node.offset)` call over the resolved root. Several `fileMatch`
      // schemas resolve to the synthetic `{allOf: [...]}` wrapper
      // (`createCombinedSchema`); its missing `$schema` selects the 2020-12
      // default draft, so branch drafts do not apply.
      for (final JsonSchemaMatch match
          in JsonSchemaMatcher.matchingSchemasForAll(
            doc.root!,
            resolved.schemas,
            focusOffset: node.offset,
          )) {
        if (match.node == node && !match.inverted) matches.add(match);
      }
    }

    // ---- upstream fields: title / description / matched enum description ---
    String? title;
    String? description;
    bool descriptionIsMarkdown = false;
    String? enumValueDescription;
    bool enumValueDescriptionIsMarkdown = false;
    String? enumValueLabel;
    List<Object?>? enumValues;
    bool hasConst = false;
    Object? constValue;
    String? schemaType;
    bool hasDefault = false;
    Object? defaultValue;

    final Object? nodeValue = node.type == JsonNodeType.property
        ? null
        : node.getNodeValue();
    for (final JsonSchemaMatch match in matches) {
      final Map<String, Object?> schema = match.schema;
      final Object? schemaTitle = schema['title'];
      if ((title == null || title.isEmpty) &&
          schemaTitle is String &&
          schemaTitle.isNotEmpty) {
        title = schemaTitle;
      }
      if (description == null || description.isEmpty) {
        final Object? markdown = schema['markdownDescription'];
        final Object? desc = schema['description'];
        if (markdown is String && markdown.isNotEmpty) {
          description = markdown;
          descriptionIsMarkdown = true;
        } else if (desc is String && desc.isNotEmpty) {
          description = desc;
          descriptionIsMarkdown = false;
        }
      }
      final Object? enums = schema['enum'];
      if (enums is List) {
        enumValues = enums;
        final int index = enums.indexWhere(
          (Object? entry) => jsonValuesEqual(entry, nodeValue),
        );
        if (index >= 0) {
          final Object? markdownDescriptions =
              schema['markdownEnumDescriptions'];
          final Object? descriptions = schema['enumDescriptions'];
          if (markdownDescriptions is List &&
              index < markdownDescriptions.length &&
              markdownDescriptions[index] is String) {
            enumValueDescription = markdownDescriptions[index] as String;
            enumValueDescriptionIsMarkdown = true;
          } else if (descriptions is List &&
              index < descriptions.length &&
              descriptions[index] is String) {
            enumValueDescription = descriptions[index] as String;
            enumValueDescriptionIsMarkdown = false;
          }
          if (enumValueDescription != null && enumValueDescription.isNotEmpty) {
            enumValueLabel = _enumValueLabel(enums[index]);
          }
        }
      }
      if (schema.containsKey('const')) {
        hasConst = true;
        constValue = schema['const'];
      }
      if (schemaType == null) {
        final Object? type = schema['type'];
        if (type is String) {
          schemaType = type;
        } else if (type is List) {
          final List<String> parts = type.whereType<String>().toList();
          if (parts.isNotEmpty) schemaType = parts.join(' | ');
        }
      }
      if (!hasDefault && schema.containsKey('default')) {
        hasDefault = true;
        defaultValue = schema['default'];
      }
    }

    final String? upstreamMarkdown = _composeUpstreamMarkdown(
      schemaPresent: resolved.isPresent,
      title: title,
      description: description,
      descriptionIsMarkdown: descriptionIsMarkdown,
      enumValueDescription: enumValueDescription,
      enumValueDescriptionIsMarkdown: enumValueDescriptionIsMarkdown,
      enumValueLabel: enumValueLabel,
    );
    final bool fromSchema = matches.isNotEmpty;

    // ---- property-schema fallback (cursor after a colon, no value yet) -----
    if (node.type == JsonNodeType.property &&
        resolved.schemas.isNotEmpty &&
        propertyKey != null) {
      final Map<String, Object?>? fallback = _propertySchemaFor(
        doc,
        resolved.schemas,
        node,
        propertyKey,
      );
      if (fallback != null) {
        final Object? fallbackTitle = fallback['title'];
        if ((title == null || title.isEmpty) &&
            fallbackTitle is String &&
            fallbackTitle.isNotEmpty) {
          title = fallbackTitle;
        }
        if (description == null || description.isEmpty) {
          final Object? markdown = fallback['markdownDescription'];
          final Object? desc = fallback['description'];
          if (markdown is String && markdown.isNotEmpty) {
            description = markdown;
            descriptionIsMarkdown = true;
          } else if (desc is String && desc.isNotEmpty) {
            description = desc;
            descriptionIsMarkdown = false;
          }
        }
        if (schemaType == null) {
          final Object? type = fallback['type'];
          if (type is String) {
            schemaType = type;
          } else if (type is List) {
            final List<String> parts = type.whereType<String>().toList();
            if (parts.isNotEmpty) schemaType = parts.join(' | ');
          }
        }
        if (!hasDefault && fallback.containsKey('default')) {
          hasDefault = true;
          defaultValue = fallback['default'];
        }
        if (!hasConst && fallback.containsKey('const')) {
          hasConst = true;
          constValue = fallback['const'];
        }
        final Object? fallbackEnum = fallback['enum'];
        if (enumValues == null && fallbackEnum is List) {
          enumValues = fallbackEnum;
        }
      }
    }

    // ---- required hint -----------------------------------------------------
    bool? required;
    if (propertyKey != null) {
      JsonNode? propertyNode;
      if (node.type == JsonNodeType.property) {
        propertyNode = node;
      } else if (node.parent != null &&
          node.parent!.type == JsonNodeType.property) {
        propertyNode = node.parent;
      }
      final JsonNode? objectNode = propertyNode?.parent;
      if (objectNode != null &&
          objectNode.type == JsonNodeType.object &&
          propertyNode != null) {
        if (resolved.schemas.isNotEmpty) {
          required = requiredPropertiesForObject(
            doc,
            resolved.schemas,
            objectNode,
          ).contains(propertyKey);
        } else if (resolved.isPresent) {
          required = false;
        }
      }
    }

    // ---- value / valueText -------------------------------------------------
    final Object? value = node.type == JsonNodeType.property
        ? null
        : node.getNodeValue();
    String? valueText;
    switch (node.type) {
      case JsonNodeType.string:
      case JsonNodeType.number:
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
        final int end = (node.offset + node.length).clamp(0, text.length);
        final int start = node.offset.clamp(0, end);
        valueText = text.substring(start, end);
      case JsonNodeType.object:
      case JsonNodeType.array:
      case JsonNodeType.property:
        valueText = null;
    }

    final Position start = document.positionAt(hoverRangeNode.offset);
    final Position end = document.positionAt(
      hoverRangeNode.offset + hoverRangeNode.length,
    );
    return JsonHover(
      range: Range(start.lineNumber, start.column, end.lineNumber, end.column),
      nodeType: node.type,
      isKey: isKey,
      propertyKey: propertyKey,
      value: value,
      valueText: valueText,
      path: path,
      title: title,
      description: description,
      descriptionIsMarkdown: descriptionIsMarkdown,
      enumValueDescription: enumValueDescription,
      enumValueDescriptionIsMarkdown: enumValueDescriptionIsMarkdown,
      enumValueLabel: enumValueLabel,
      enumValues: enumValues,
      hasConst: hasConst,
      constValue: constValue,
      schemaType: schemaType,
      hasDefault: hasDefault,
      defaultValue: defaultValue,
      required: required,
      fromSchema: fromSchema,
      schemaPresent: resolved.isPresent,
      upstreamMarkdown: upstreamMarkdown,
    );
  }

  // -------------------------------------------------------------------------
  // Helpers.
  // -------------------------------------------------------------------------

  static Map<String, Object?>? _propertySchemaFor(
    JsonDocument doc,
    List<Map<String, Object?>> schemas,
    JsonNode propertyNode,
    String key,
  ) {
    final JsonNode? objectNode = propertyNode.parent;
    if (objectNode == null || objectNode.type != JsonNodeType.object) {
      return null;
    }
    // Port extension (hovering a property whose value is missing): match the
    // object node through the same combined resolved root as the main hover
    // path, so a multi-fileMatch draft-07 `items` object behaves like the
    // 2020-12 wrapper.
    for (final JsonSchemaMatch match in JsonSchemaMatcher.matchingSchemasForAll(
      objectNode,
      schemas,
      focusOffset: objectNode.offset,
    )) {
      if (match.node != objectNode || match.inverted) continue;
      final Map<String, Object?> map = match.schema;
      final Map<String, Object?>? properties = mapOfJsonSchema(
        map['properties'],
      );
      final Object? property = properties?[key];
      if (property is Map) return mapOfJsonSchema(property);
      final Map<String, Object?>? patternProperties = mapOfJsonSchema(
        map['patternProperties'],
      );
      if (patternProperties != null) {
        for (final MapEntry<String, Object?> entry
            in patternProperties.entries) {
          final RegExp? regex = tryJsonSchemaRegex(entry.key);
          if (regex != null && regex.hasMatch(key) && entry.value is Map) {
            return mapOfJsonSchema(entry.value);
          }
        }
      }
      final Object? additional = map['additionalProperties'];
      if (additional is Map) return mapOfJsonSchema(additional);
      if (additional == true) return const <String, Object?>{};
    }
    return null;
  }

  static String? _composeUpstreamMarkdown({
    required bool schemaPresent,
    required String? title,
    required String? description,
    required bool descriptionIsMarkdown,
    required String? enumValueDescription,
    required bool enumValueDescriptionIsMarkdown,
    required String? enumValueLabel,
  }) {
    if (!schemaPresent) return null;
    final List<String> parts = <String>[];
    if (title != null && title.isNotEmpty) {
      final String? markdown = _toMarkdown(title);
      if (markdown != null) parts.add(markdown);
    }
    if (description != null && description.isNotEmpty) {
      final String? rendered = descriptionIsMarkdown
          ? description
          : _toMarkdown(description);
      if (rendered != null && rendered.isNotEmpty) parts.add(rendered);
    }
    if (enumValueDescription != null && enumValueDescription.isNotEmpty) {
      final String? rendered = enumValueDescriptionIsMarkdown
          ? enumValueDescription
          : _toMarkdown(enumValueDescription);
      if (rendered != null && rendered.isNotEmpty) {
        parts.add('`${_hoverMarkdownCode(enumValueLabel ?? '')}`: $rendered');
      }
    }
    return parts.join('\n\n');
  }

  static final RegExp _markdownSpecial = RegExp(r'[\\`*_{}\[\]()#+\-.!]');

  /// Upstream `toMarkdown`: paragraphs on single newlines, then escape markdown
  /// syntax tokens.
  static String? _toMarkdown(String? plain) {
    if (plain == null || plain.isEmpty) return null;
    final String paragraphs = plain.replaceAllMapped(
      RegExp(r'([^\n\r])(\r?\n)([^\n\r])'),
      (Match match) => '${match[1]}\n\n${match[3]}',
    );
    return paragraphs.replaceAllMapped(
      _markdownSpecial,
      (Match match) => '\\${match[0]}',
    );
  }

  static String _enumValueLabel(Object? value) =>
      value is String ? value : jsonStringify(value);
}

/// Upstream `toMarkdownCodeBlock`: wraps content containing a backtick.
String _hoverMarkdownCode(String content) =>
    content.contains('`') ? '`` $content ``' : content;

/// Formats a root-to-node JSON path (`$`, `$.meta.x`, `$.tags[0]`).
String _hoverFormatPath(List<Object?> path) {
  if (path.isEmpty) return r'$';
  final StringBuffer buffer = StringBuffer(r'$');
  for (final Object? segment in path) {
    if (segment is int) {
      buffer.write('[$segment]');
      continue;
    }
    final String key = segment.toString();
    if (RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$').hasMatch(key)) {
      buffer.write('.$key');
    } else {
      buffer.write('[${jsonStringify(key)}]');
    }
  }
  return buffer.toString();
}
