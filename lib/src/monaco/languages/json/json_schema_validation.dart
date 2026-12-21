// Schema-based validation diagnostics for the JSON language core.
//
// Port of the schema-validation part of `vscode-json-languageservice@5.3.11`:
// `JSONDocument.validate` / the `validate` function in `parser/jsonParser.js`
// plus `schemaAllowsComments` / `schemaAllowsTrailingCommas` from
// `services/jsonValidation.js`. [JsonLanguageService.validate] wires it in the
// way upstream `JSONValidation.doValidation` does:
//
//   * resolve the document's schemas through `JsonSchemaResolver` (root
//     `$schema` first, otherwise matching `fileMatch` associations combined as
//     an `allOf`; `$ref`s already dereferenced);
//   * when the resolution produced errors, report the first one
//     (`SchemaResolveError`, code 768) at the `$schema` value (when `$schema`
//     is the first root property) or at the root start, using the
//     `schemaRequest` severity (default warning) and skip semantic validation;
//   * otherwise validate against the resolved schema(s) with the
//     `schemaValidation` severity (default warning; `ignore` skips), then
//     report syntax/policy diagnostics after the schema problems;
//   * honor schema-level `allowComments` / `allowTrailingCommas` (and the
//     deprecated `allowsTrailingCommas` spelling, including the upstream
//     `allOf` walk) to suppress comment / trailing-comma diagnostics.
//
// Supported validation keywords (same names/ranges/messages/severities/codes
// as upstream):
//   `type` (single or list, `integer`), `enum`, `const`,
//   `deprecated` / `deprecationMessage`,
//   `allOf`, `anyOf`, `oneOf`, `not`, `if`/`then`/`else`,
//   `required`, `properties`, `patternProperties`, `additionalProperties`,
//   `propertyNames`, `minProperties`, `maxProperties`,
//   `dependentRequired`, `dependentSchemas`, `dependencies` (array form,
//   schema form and boolean schema form),
//   `prefixItems`, `items` (object or draft-07 array form), `additionalItems`,
//   `minItems`, `maxItems`, `uniqueItems`,
//   `minimum`, `maximum`, `exclusiveMinimum`, `exclusiveMaximum`,
//   `multipleOf`, `minLength`, `maxLength`, `pattern`.
//
// The draft is selected like upstream `JSONDocument.validate` (`getSchemaDraft`):
// a schema root `$schema` naming draft-07 (or earlier) uses array-form `items`
// and `additionalItems`; unset/unknown ids use 2020-12 (`prefixItems`, scalar
// `items`). A combined `fileMatch` schema (several associations) is validated
// as `{allOf: [...]}` and therefore uses the 2020-12 default, matching
// upstream `createCombinedSchema` + `getSchemaDraft`.
//
// The same traversal also serves schema *matching* for completion/hover:
// `JsonSchemaValidator.matchingSchemas` / `matchingSchemasForAll` run
// `validate` with a schema collector instead of a diagnostics sink (upstream
// `JSONDocument.getMatchingSchemas` passes a `SchemaCollector` where
// validation passes `NoOpSchemaCollector`). That provides upstream-faithful
// `not` inversion, `if`/`then`/`else` branch matching,
// `dependentSchemas`/`dependencies` matching, `anyOf`/`oneOf` best-branch
// selection and draft-dependent array-item matching; see `json_schema.dart`
// for `JsonSchemaMatcher`. Document colors still uses its own focused
// traversal (`json_colors.dart`).
//
// Remaining gaps (documented, not claimed):
//   * `unevaluatedProperties` / `unevaluatedItems` (and the processed-property
//     tracking they need), `contains` / `minContains` / `maxContains` (these
//     also remain matching gaps, since matching shares this traversal);
//   * string `format` validation (uri, email, date-time, color-hex, ...);
//   * `$ref`/`$dynamicRef` unsupported-feature warnings (`SchemaUnsupportedFeature`
//     code 769) and the draft-03 "not supported" error;
//   * bundled draft meta-schema bodies (`$schema` set to a json-schema.org
//     draft id is treated as a schema with no local content, i.e. the
//     no-request-service load error), remote schema loading and relative
//     `$schema` resolution (documented in `json_schema.dart`).
//   * pattern/patternProperties regexps compile through Dart's `RegExp`
//     (`tryJsonSchemaRegex`, which mirrors upstream `extendedRegExp`'s `(?i)`
//     prefix and Unicode-first fallback); JS/Dart regex flavor differences
//     remain.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import '../../language/marker_service.dart';
import '../../textbuffer/range.dart';
import 'json_diagnostics.dart';
import 'json_parser.dart';
import 'json_schema.dart';
import 'json_text_document.dart';
import 'json_utils.dart';

enum _JsonSchemaDraft {
  v3(3),
  v4(4),
  v6(6),
  v7(7),
  v2019_09(19),
  v2020_12(20);

  const _JsonSchemaDraft(this.number);

  final int number;

  /// Upstream `context.schemaDraft >= SchemaDraft.v2020_12`.
  bool get supportsPrefixItems => number >= 20;
}

const Map<String, _JsonSchemaDraft> _draftsById = <String, _JsonSchemaDraft>{
  'http://json-schema.org/draft-03/schema#': _JsonSchemaDraft.v3,
  'http://json-schema.org/draft-04/schema#': _JsonSchemaDraft.v4,
  'http://json-schema.org/draft-06/schema#': _JsonSchemaDraft.v6,
  'http://json-schema.org/draft-07/schema#': _JsonSchemaDraft.v7,
  'https://json-schema.org/draft/2019-09/schema': _JsonSchemaDraft.v2019_09,
  'https://json-schema.org/draft/2020-12/schema': _JsonSchemaDraft.v2020_12,
};

/// Upstream `getSchemaDraft(schema, fallBack = SchemaDraft.v2020_12)`.
///
/// Mirrors upstream exactly: the root `$schema` id must match one of the
/// draft-id spellings above (including the trailing `#` for draft-03..07);
/// anything else falls back to 2020-12.
_JsonSchemaDraft _draftOf(Map<String, Object?> schema) {
  final Object? schemaId = schema[r'$schema'];
  if (schemaId is String) {
    final _JsonSchemaDraft? draft = _draftsById[schemaId];
    if (draft != null) return draft;
  }
  return _JsonSchemaDraft.v2020_12;
}

/// Port of upstream `JSONDocument.validate(textDocument, schema, severity,
/// schemaDraft)` for a focused set of keywords.
///
/// [schemas] are `$ref`-resolved schema roots as returned by
/// [JsonSchemaResolver.resolve]. A single schema is validated directly (its
/// root `$schema` selects the draft); several matching `fileMatch` schemas are
/// combined as `{allOf: schemas}` like upstream `createCombinedSchema`, which
/// also fixes the draft to the 2020-12 default. Problems are plain
/// [JsonDiagnostic]s with `source: null` (upstream's
/// `JSONDocument.validate` creates them without a source), numeric codes where
/// upstream assigns one (`1` enum/const mismatch, `2` deprecated) and `0`
/// otherwise, all with [severity] unless the keyword forces warning
/// (`deprecated`).
class JsonSchemaValidator {
  const JsonSchemaValidator._();

  /// Validates [jsonDocument]'s root against [schemas].
  ///
  /// Returns an empty list for an empty/unparseable document or no schemas.
  static List<JsonDiagnostic> validate({
    required JsonTextDocument document,
    required JsonDocument jsonDocument,
    required List<Map<String, Object?>> schemas,
    MarkerSeverity severity = MarkerSeverity.warning,
  }) {
    final JsonNode? root = jsonDocument.root;
    if (root == null || schemas.isEmpty) return const <JsonDiagnostic>[];
    final _ValidationSession session = _ValidationSession(document, severity);
    return session.validateDocument(root, schemas);
  }

  /// Upstream `JSONDocument.getMatchingSchemas(schema, focusOffset, exclude)`:
  /// the same `validate` traversal as diagnostics, run with a schema collector
  /// instead of a diagnostics sink (upstream passes a `SchemaCollector` in
  /// place of `NoOpSchemaCollector`).
  ///
  /// Returns every `(node, schema)` match that upstream's traversal produces
  /// (including `inverted` matches from `not`), in traversal order. This is
  /// the validation-driven matching used by completion/hover: `not` submatches
  /// are inverted, `if` always contributes while only the selected
  /// `then`/`else` branch contributes, `dependentSchemas`/`dependencies` only
  /// contribute when their trigger property is present, and `anyOf`/`oneOf`
  /// select the best branch through the same `ValidationResult` comparison as
  /// `JSONDocument.validate`.
  static List<JsonSchemaMatch> matchingSchemas(
    JsonNode root,
    Object? schemaRef, {
    int focusOffset = -1,
    JsonNode? exclude,
  }) {
    final _ValidationSession session = _ValidationSession.forMatching();
    return session.matchingSchemas(
      root,
      schemaRef,
      focusOffset: focusOffset,
      exclude: exclude,
    );
  }

  /// Matches for several resolved schemas, equivalent to upstream's
  /// `createCombinedSchema` (`{allOf: [...]}` when more than one schema is
  /// associated with the document). A single schema keeps its own root draft;
  /// the combined wrapper falls back to the 2020-12 draft like upstream.
  static List<JsonSchemaMatch> matchingSchemasForAll(
    JsonNode root,
    List<Map<String, Object?>> schemas, {
    int focusOffset = -1,
    JsonNode? exclude,
  }) {
    if (schemas.isEmpty) return const <JsonSchemaMatch>[];
    if (schemas.length == 1) {
      return matchingSchemas(
        root,
        schemas.single,
        focusOffset: focusOffset,
        exclude: exclude,
      );
    }
    return matchingSchemas(
      root,
      <String, Object?>{'allOf': schemas},
      focusOffset: focusOffset,
      exclude: exclude,
    );
  }
}

/// One upstream validation problem (`ValidationResult.problems` entry).
class _SchemaProblem {
  _SchemaProblem(
    this.offset,
    this.length,
    this.message, {
    this.code,
    this.severity,
  });

  final int offset;
  final int length;

  /// Mutable because upstream `mergeEnumValues` rewrites enum mismatch
  /// messages in place.
  String message;

  final int? code;
  final MarkerSeverity? severity;
}

/// Port of upstream `ValidationResult`: problems plus the match metrics used
/// to pick the "best" `anyOf`/`oneOf` branch and to compare branches.
class _ValidationResult {
  final List<_SchemaProblem> problems = <_SchemaProblem>[];
  int propertiesMatches = 0;
  final Set<String> processedProperties = <String>{};
  int propertiesValueMatches = 0;
  int primaryValueMatches = 0;
  bool enumValueMatch = false;
  List<Object?>? enumValues;

  bool get hasProblems => problems.isNotEmpty;

  void merge(_ValidationResult other) {
    problems.addAll(other.problems);
    propertiesMatches += other.propertiesMatches;
    propertiesValueMatches += other.propertiesValueMatches;
    mergeProcessedProperties(other);
  }

  void mergeEnumValues(_ValidationResult other) {
    if (!enumValueMatch &&
        !other.enumValueMatch &&
        enumValues != null &&
        other.enumValues != null) {
      enumValues = <Object?>[...enumValues!, ...other.enumValues!];
      for (final _SchemaProblem problem in problems) {
        if (problem.code == JsonErrorCode.enumValueMismatch) {
          problem.message =
              'Value is not accepted. Valid values: '
              '${enumValues!.map(jsonStringify).join(', ')}.';
        }
      }
    }
  }

  void mergePropertyMatch(_ValidationResult other) {
    problems.addAll(other.problems);
    propertiesMatches++;
    if (other.enumValueMatch ||
        (!other.hasProblems && other.propertiesMatches > 0)) {
      propertiesValueMatches++;
    }
    if (other.enumValueMatch &&
        other.enumValues != null &&
        other.enumValues!.length == 1) {
      primaryValueMatches++;
    }
  }

  void mergeProcessedProperties(_ValidationResult other) {
    processedProperties.addAll(other.processedProperties);
  }

  int compare(_ValidationResult other) {
    final bool hasProblems = this.hasProblems;
    if (hasProblems != other.hasProblems) return hasProblems ? -1 : 1;
    if (enumValueMatch != other.enumValueMatch) {
      return other.enumValueMatch ? -1 : 1;
    }
    if (primaryValueMatches != other.primaryValueMatches) {
      return primaryValueMatches - other.primaryValueMatches;
    }
    if (propertiesValueMatches != other.propertiesValueMatches) {
      return propertiesValueMatches - other.propertiesValueMatches;
    }
    return propertiesMatches - other.propertiesMatches;
  }
}

/// Port of upstream `SchemaCollector`: focus/exclude filtering plus the
/// `(node, schema)` matches collected during validation.
class _SchemaCollector {
  _SchemaCollector(this.focusOffset, this.exclude);

  final int focusOffset;
  final JsonNode? exclude;
  final List<JsonSchemaMatch> schemas = <JsonSchemaMatch>[];

  void add(JsonSchemaMatch schema) {
    schemas.add(schema);
  }

  void merge(_SchemaCollector other) {
    schemas.addAll(other.schemas);
  }

  bool include(JsonNode node) {
    return (focusOffset == -1 ||
            (focusOffset >= node.offset &&
                focusOffset < node.offset + node.length)) &&
        node != exclude;
  }

  /// Upstream `newSub()`: sub-schema matching on the same node is not
  /// focus-filtered (only `exclude` is inherited).
  _SchemaCollector newSub() => _SchemaCollector(-1, exclude);
}

class _NormalizedFloat {
  const _NormalizedFloat(this.value, this.multiplier);

  final double value;
  final int multiplier;
}

/// One validation run: document/severity plus the draft selected for the run.
class _ValidationSession {
  _ValidationSession(this.document, this.defaultSeverity);

  _ValidationSession.forMatching()
    : document = null,
      defaultSeverity = MarkerSeverity.warning;

  final JsonTextDocument? document;
  final MarkerSeverity defaultSeverity;
  _JsonSchemaDraft _draft = _JsonSchemaDraft.v2020_12;

  /// Guards pathological schema/data recursion (upstream relies on the data
  /// depth; schemas can nest arbitrarily).
  static const int _maxDepth = 256;

  static final RegExp _floatPattern = RegExp(
    r'^(-?\d+)(?:\.(\d+))?(?:e([-+]\d+))?$',
  );

  List<JsonDiagnostic> validateDocument(
    JsonNode root,
    List<Map<String, Object?>> schemas,
  ) {
    final _ValidationResult result = _ValidationResult();
    if (schemas.length == 1) {
      final Map<String, Object?> schema = schemas.single;
      _draft = _draftOf(schema);
      _validate(root, schema, result, 0);
    } else {
      // Upstream createCombinedSchema + resolveSchemaContent: `$ref`s have
      // already been replaced by the full resolved schema roots, so the
      // combined wrapper keeps only the allOf list. The wrapper has no
      // `$schema`, so getSchemaDraft falls back to 2020-12.
      _draft = _JsonSchemaDraft.v2020_12;
      _validate(root, <String, Object?>{'allOf': schemas}, result, 0);
    }
    return <JsonDiagnostic>[
      for (final _SchemaProblem problem in result.problems)
        _toDiagnostic(problem),
    ];
  }

  JsonDiagnostic _toDiagnostic(_SchemaProblem problem) {
    final JsonTextDocument textDocument = document!;
    final start = textDocument.positionAt(problem.offset);
    final end = textDocument.positionAt(problem.offset + problem.length);
    return JsonDiagnostic(
      range: Range(start.lineNumber, start.column, end.lineNumber, end.column),
      severity: problem.severity ?? defaultSeverity,
      message: problem.message,
      code: problem.code ?? JsonErrorCode.undefined,
      // Upstream `JSONDocument.validate` calls
      // `Diagnostic.create(range, message, severity, code)` without a source.
      source: null,
    );
  }

  /// Runs the upstream `validate` traversal with a [SchemaCollector].
  List<JsonSchemaMatch> matchingSchemas(
    JsonNode root,
    Object? schemaRef, {
    int focusOffset = -1,
    JsonNode? exclude,
  }) {
    if (schemaRef is bool && !schemaRef) return const <JsonSchemaMatch>[];
    final Map<String, Object?>? schema = schemaRef is bool
        ? const <String, Object?>{}
        : mapOfJsonSchema(schemaRef);
    if (schema == null) return const <JsonSchemaMatch>[];
    _draft = _draftOf(schema);
    final _SchemaCollector matchingSchemas = _SchemaCollector(
      focusOffset,
      exclude,
    );
    _validate(root, schema, _ValidationResult(), 0, matchingSchemas);
    return matchingSchemas.schemas;
  }

  /// Upstream `asSchema`: booleans become `{}` / `{not: {}}`, objects pass
  /// through, anything else is absent.
  static Map<String, Object?>? _asSchema(Object? schema) {
    if (schema is bool) {
      return schema
          ? const <String, Object?>{}
          : const <String, Object?>{'not': <String, Object?>{}};
    }
    return mapOfJsonSchema(schema);
  }

  static bool _matchesType(JsonNode node, Object? type) {
    if (type is! String) return false;
    return jsonNodeTypeName(node.type) == type ||
        (type == 'integer' &&
            node.type == JsonNodeType.number &&
            node.isInteger);
  }

  static String _errorMessage(Map<String, Object?> schema, String fallback) {
    final Object? override = schema['errorMessage'];
    return isJsonSchemaTruthy(override) ? '$override' : fallback;
  }

  static String _patternErrorMessage(
    Map<String, Object?> schema,
    String fallback,
  ) {
    final Object? patternMessage = schema['patternErrorMessage'];
    if (isJsonSchemaTruthy(patternMessage)) return '$patternMessage';
    return _errorMessage(schema, fallback);
  }

  // -------------------------------------------------------------------------
  // Validation traversal (upstream `validate` + `_validateNode`).
  // -------------------------------------------------------------------------

  void _validate(
    JsonNode? node,
    Object? schemaRef,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    if (node == null || depth > _maxDepth) return;
    if (matchingSchemas != null && !matchingSchemas.include(node)) return;
    if (node.type == JsonNodeType.property) {
      _validate(
        node.valueNode,
        schemaRef,
        validationResult,
        depth + 1,
        matchingSchemas,
      );
      return;
    }
    final Map<String, Object?>? schema = _asSchema(schemaRef);
    if (schema == null) return;

    _validateNode(node, schema, validationResult, depth, matchingSchemas);

    switch (node.type) {
      case JsonNodeType.object:
        _validateObjectNode(
          node,
          schema,
          validationResult,
          depth,
          matchingSchemas,
        );
      case JsonNodeType.array:
        _validateArrayNode(
          node,
          schema,
          validationResult,
          depth,
          matchingSchemas,
        );
      case JsonNodeType.string:
        _validateStringNode(node, schema, validationResult);
      case JsonNodeType.number:
        _validateNumberNode(node, schema, validationResult);
      case JsonNodeType.boolean:
      case JsonNodeType.nullValue:
      case JsonNodeType.property:
        break;
    }
    if (matchingSchemas != null) {
      matchingSchemas.add(JsonSchemaMatch(node: node, schema: schema));
    }
  }

  void _validateNode(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    // --- type ---------------------------------------------------------------
    final Object? type = schema['type'];
    if (type is List) {
      if (!type.any((Object? candidate) => _matchesType(node, candidate))) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _errorMessage(
              schema,
              'Incorrect type. Expected one of ${type.join(', ')}.',
            ),
          ),
        );
      }
    } else if (isJsonSchemaTruthy(type)) {
      if (!_matchesType(node, type)) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _errorMessage(schema, 'Incorrect type. Expected "$type".'),
          ),
        );
      }
    }

    // --- allOf --------------------------------------------------------------
    final Object? allOf = schema['allOf'];
    if (allOf is List) {
      for (final Object? subSchemaRef in allOf) {
        final _ValidationResult subValidationResult = _ValidationResult();
        final _SchemaCollector? subMatchingSchemas = matchingSchemas?.newSub();
        _validate(
          node,
          _asSchema(subSchemaRef),
          subValidationResult,
          depth + 1,
          subMatchingSchemas,
        );
        validationResult.merge(subValidationResult);
        if (subMatchingSchemas != null) {
          matchingSchemas!.merge(subMatchingSchemas);
        }
      }
    }

    // --- not ----------------------------------------------------------------
    final Map<String, Object?>? notSchema = _asSchema(schema['not']);
    if (notSchema != null) {
      final _ValidationResult subValidationResult = _ValidationResult();
      final _SchemaCollector? subMatchingSchemas = matchingSchemas?.newSub();
      _validate(
        node,
        notSchema,
        subValidationResult,
        depth + 1,
        subMatchingSchemas,
      );
      if (!subValidationResult.hasProblems) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _errorMessage(schema, 'Matches a schema that is not allowed.'),
          ),
        );
      }
      if (subMatchingSchemas != null) {
        for (final JsonSchemaMatch match in subMatchingSchemas.schemas) {
          matchingSchemas!.add(
            JsonSchemaMatch(
              node: match.node,
              schema: match.schema,
              inverted: !match.inverted,
            ),
          );
        }
      }
    }

    // --- anyOf / oneOf ------------------------------------------------------
    final Object? anyOf = schema['anyOf'];
    if (anyOf is List) {
      _testAlternatives(
        node,
        anyOf,
        false,
        validationResult,
        depth,
        matchingSchemas,
      );
    }
    final Object? oneOf = schema['oneOf'];
    if (oneOf is List) {
      _testAlternatives(
        node,
        oneOf,
        true,
        validationResult,
        depth,
        matchingSchemas,
      );
    }

    // --- if / then / else ---------------------------------------------------
    final Map<String, Object?>? ifSchema = _asSchema(schema['if']);
    if (ifSchema != null) {
      final _ValidationResult subValidationResult = _ValidationResult();
      final _SchemaCollector? subMatchingSchemas = matchingSchemas?.newSub();
      _validate(
        node,
        ifSchema,
        subValidationResult,
        depth + 1,
        subMatchingSchemas,
      );
      if (subMatchingSchemas != null) {
        matchingSchemas!.merge(subMatchingSchemas);
      }
      validationResult.mergeProcessedProperties(subValidationResult);
      if (!subValidationResult.hasProblems) {
        final Map<String, Object?>? thenSchema = _asSchema(schema['then']);
        if (thenSchema != null) {
          _testBranch(
            node,
            thenSchema,
            validationResult,
            depth,
            matchingSchemas,
          );
        }
      } else {
        final Map<String, Object?>? elseSchema = _asSchema(schema['else']);
        if (elseSchema != null) {
          _testBranch(
            node,
            elseSchema,
            validationResult,
            depth,
            matchingSchemas,
          );
        }
      }
    }

    // --- enum ---------------------------------------------------------------
    final Object? enumValues = schema['enum'];
    if (enumValues is List) {
      final Object? value = node.getNodeValue();
      bool enumValueMatch = false;
      for (final Object? candidate in enumValues) {
        if (jsonValuesEqual(value, candidate)) {
          enumValueMatch = true;
          break;
        }
      }
      validationResult.enumValues = enumValues;
      validationResult.enumValueMatch = enumValueMatch;
      if (!enumValueMatch) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _errorMessage(
              schema,
              'Value is not accepted. Valid values: '
              '${enumValues.map(jsonStringify).join(', ')}.',
            ),
            code: JsonErrorCode.enumValueMismatch,
          ),
        );
      }
    }

    // --- const --------------------------------------------------------------
    if (schema.containsKey('const')) {
      final Object? constValue = schema['const'];
      final Object? value = node.getNodeValue();
      if (!jsonValuesEqual(value, constValue)) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _errorMessage(
              schema,
              'Value must be ${jsonStringify(constValue)}.',
            ),
            code: JsonErrorCode.enumValueMismatch,
          ),
        );
        validationResult.enumValueMatch = false;
      } else {
        validationResult.enumValueMatch = true;
      }
      validationResult.enumValues = <Object?>[constValue];
    }

    // --- deprecated / deprecationMessage ------------------------------------
    final Object? deprecationMessage = schema['deprecationMessage'];
    if (isJsonSchemaTruthy(deprecationMessage) ||
        isJsonSchemaTruthy(schema['deprecated'])) {
      final String message = isJsonSchemaTruthy(deprecationMessage)
          ? '$deprecationMessage'
          : 'Value is deprecated';
      final JsonNode targetNode = node.parent?.type == JsonNodeType.property
          ? node.parent!
          : node;
      validationResult.problems.add(
        _SchemaProblem(
          targetNode.offset,
          targetNode.length,
          message,
          code: JsonErrorCode.deprecated,
          severity: MarkerSeverity.warning,
        ),
      );
    }
  }

  /// Upstream `testAlternatives(alternatives, maxOneMatch)`.
  int _testAlternatives(
    JsonNode node,
    List<Object?> alternatives,
    bool maxOneMatch,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    final List<Map<String, Object?>> matches = <Map<String, Object?>>[];
    _ValidationResult? best;
    _SchemaCollector? bestMatchingSchemas;
    for (final Object? subSchemaRef in alternatives) {
      final Map<String, Object?>? subSchema = _asSchema(subSchemaRef);
      if (subSchema == null) continue;
      final _ValidationResult subValidationResult = _ValidationResult();
      final _SchemaCollector? subMatchingSchemas = matchingSchemas?.newSub();
      _validate(
        node,
        subSchema,
        subValidationResult,
        depth + 1,
        subMatchingSchemas,
      );
      if (!subValidationResult.hasProblems) matches.add(subSchema);
      if (best == null) {
        best = subValidationResult;
        bestMatchingSchemas = subMatchingSchemas;
      } else if (!maxOneMatch &&
          !subValidationResult.hasProblems &&
          !best.hasProblems) {
        // no errors, both are equally good matches
        best.propertiesMatches += subValidationResult.propertiesMatches;
        best.propertiesValueMatches +=
            subValidationResult.propertiesValueMatches;
        best.mergeProcessedProperties(subValidationResult);
        if (bestMatchingSchemas != null && subMatchingSchemas != null) {
          bestMatchingSchemas.merge(subMatchingSchemas);
        }
      } else {
        final int compareResult = subValidationResult.compare(best);
        if (compareResult > 0) {
          // our node is the best matching so far
          best = subValidationResult;
          bestMatchingSchemas = subMatchingSchemas;
        } else if (compareResult == 0) {
          // there's already a best matching but we are as good
          best.mergeEnumValues(subValidationResult);
          if (bestMatchingSchemas != null && subMatchingSchemas != null) {
            bestMatchingSchemas.merge(subMatchingSchemas);
          }
        }
      }
    }
    if (matches.length > 1 && maxOneMatch) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          1,
          'Matches multiple schemas when only one must validate.',
        ),
      );
    }
    if (best != null) {
      validationResult.merge(best);
      if (matchingSchemas != null && bestMatchingSchemas != null) {
        matchingSchemas.merge(bestMatchingSchemas);
      }
    }
    return matches.length;
  }

  void _testBranch(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    final _ValidationResult subValidationResult = _ValidationResult();
    final _SchemaCollector? subMatchingSchemas = matchingSchemas?.newSub();
    _validate(node, schema, subValidationResult, depth + 1, subMatchingSchemas);
    validationResult.merge(subValidationResult);
    if (subMatchingSchemas != null) {
      matchingSchemas!.merge(subMatchingSchemas);
    }
  }

  // -------------------------------------------------------------------------
  // Object keywords (`_validateObjectNode`).
  // -------------------------------------------------------------------------

  void _validateObjectNode(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    final Map<String, JsonNode?> seenKeys = <String, JsonNode?>{};
    final Set<String> unprocessedProperties = <String>{};
    for (final JsonNode propertyNode in node.properties) {
      final Object? key = propertyNode.keyNode?.value;
      if (key is! String) continue;
      seenKeys[key] = propertyNode.valueNode;
      unprocessedProperties.add(key);
    }

    // --- required -----------------------------------------------------------
    final Object? required = schema['required'];
    if (required is List) {
      for (final Object? propertyName in required) {
        if (propertyName is! String) continue;
        if (seenKeys[propertyName] == null) {
          final JsonNode? keyNode = node.parent?.type == JsonNodeType.property
              ? node.parent!.keyNode
              : null;
          final int offset = keyNode != null ? keyNode.offset : node.offset;
          final int length = keyNode != null ? keyNode.length : 1;
          validationResult.problems.add(
            _SchemaProblem(offset, length, 'Missing property "$propertyName".'),
          );
        }
      }
    }

    void propertyProcessed(String propertyName) {
      unprocessedProperties.remove(propertyName);
      validationResult.processedProperties.add(propertyName);
    }

    // --- properties ---------------------------------------------------------
    final Map<String, Object?>? properties = mapOfJsonSchema(
      schema['properties'],
    );
    if (properties != null) {
      for (final MapEntry<String, Object?> entry in properties.entries) {
        final String propertyName = entry.key;
        final Object? propertySchema = entry.value;
        propertyProcessed(propertyName);
        final JsonNode? child = seenKeys[propertyName];
        if (child == null) continue;
        if (propertySchema is bool) {
          if (!propertySchema) {
            final JsonNode? keyNode = child.parent?.keyNode;
            if (keyNode != null) {
              validationResult.problems.add(
                _SchemaProblem(
                  keyNode.offset,
                  keyNode.length,
                  _errorMessage(
                    schema,
                    'Property $propertyName is not allowed.',
                  ),
                ),
              );
            }
          } else {
            validationResult.propertiesMatches++;
            validationResult.propertiesValueMatches++;
          }
        } else if (propertySchema is Map) {
          final _ValidationResult propertyValidationResult =
              _ValidationResult();
          _validate(
            child,
            propertySchema,
            propertyValidationResult,
            depth + 1,
            matchingSchemas,
          );
          validationResult.mergePropertyMatch(propertyValidationResult);
        }
      }
    }

    // --- patternProperties --------------------------------------------------
    final Map<String, Object?>? patternProperties = mapOfJsonSchema(
      schema['patternProperties'],
    );
    if (patternProperties != null) {
      for (final MapEntry<String, Object?> entry in patternProperties.entries) {
        final RegExp? regex = tryJsonSchemaRegex(entry.key);
        if (regex == null) continue;
        final Object? propertySchema = entry.value;
        final List<String> processed = <String>[];
        for (final String propertyName in unprocessedProperties.toList()) {
          if (!regex.hasMatch(propertyName)) continue;
          processed.add(propertyName);
          final JsonNode? child = seenKeys[propertyName];
          if (child == null) continue;
          if (propertySchema is bool) {
            if (!propertySchema) {
              final JsonNode? keyNode = child.parent?.keyNode;
              if (keyNode != null) {
                validationResult.problems.add(
                  _SchemaProblem(
                    keyNode.offset,
                    keyNode.length,
                    _errorMessage(
                      schema,
                      'Property $propertyName is not allowed.',
                    ),
                  ),
                );
              }
            } else {
              validationResult.propertiesMatches++;
              validationResult.propertiesValueMatches++;
            }
          } else if (propertySchema is Map) {
            final _ValidationResult propertyValidationResult =
                _ValidationResult();
            _validate(
              child,
              propertySchema,
              propertyValidationResult,
              depth + 1,
              matchingSchemas,
            );
            validationResult.mergePropertyMatch(propertyValidationResult);
          }
        }
        for (final String propertyName in processed) {
          propertyProcessed(propertyName);
        }
      }
    }

    // --- additionalProperties ----------------------------------------------
    if (schema.containsKey('additionalProperties')) {
      final Object? additionalProperties = schema['additionalProperties'];
      for (final String propertyName in unprocessedProperties.toList()) {
        propertyProcessed(propertyName);
        final JsonNode? child = seenKeys[propertyName];
        if (child == null) continue;
        if (additionalProperties == false) {
          final JsonNode? keyNode = child.parent?.keyNode;
          if (keyNode != null) {
            validationResult.problems.add(
              _SchemaProblem(
                keyNode.offset,
                keyNode.length,
                _errorMessage(schema, 'Property $propertyName is not allowed.'),
              ),
            );
          }
        } else if (additionalProperties != true &&
            additionalProperties is Map) {
          final _ValidationResult propertyValidationResult =
              _ValidationResult();
          _validate(
            child,
            additionalProperties,
            propertyValidationResult,
            depth + 1,
            matchingSchemas,
          );
          validationResult.mergePropertyMatch(propertyValidationResult);
        }
      }
    }

    // --- maxProperties / minProperties --------------------------------------
    final Object? maxProperties = schema['maxProperties'];
    if (maxProperties is num && node.properties.length > maxProperties) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Object has more properties than limit of '
          '${jsonNumberToString(maxProperties)}.',
        ),
      );
    }
    final Object? minProperties = schema['minProperties'];
    if (minProperties is num && node.properties.length < minProperties) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Object has fewer properties than the required number of '
          '${jsonNumberToString(minProperties)}',
        ),
      );
    }

    // --- dependentRequired / dependentSchemas / dependencies ----------------
    //
    // Upstream `_validatePropertyDependencies` (jsonParser.js:961-983): an
    // array dependency requires every listed property to be present on the
    // object; a schema dependency validates the object itself against that
    // schema. Everything is reported on the object node (`node.offset`,
    // `node.length`), and a satisfied array entry bumps
    // `propertiesValueMatches`, while a schema branch goes through
    // `mergePropertyMatch` (jsonParser.js:926-951).
    void validatePropertyDependencies(String key, Object? propertyDependency) {
      if (propertyDependency is List) {
        for (final Object? rawRequiredProperty in propertyDependency) {
          final String requiredProperty = '$rawRequiredProperty';
          if (seenKeys[requiredProperty] == null) {
            validationResult.problems.add(
              _SchemaProblem(
                node.offset,
                node.length,
                'Object is missing property $requiredProperty required by '
                'property $key.',
              ),
            );
          } else {
            validationResult.propertiesValueMatches++;
          }
        }
      } else {
        final Map<String, Object?>? propertySchema = _asSchema(
          propertyDependency,
        );
        if (propertySchema != null) {
          final _ValidationResult propertyValidationResult =
              _ValidationResult();
          _validate(
            node,
            propertySchema,
            propertyValidationResult,
            depth + 1,
            matchingSchemas,
          );
          validationResult.mergePropertyMatch(propertyValidationResult);
        }
      }
    }

    final Map<String, Object?>? dependentRequired = mapOfJsonSchema(
      schema['dependentRequired'],
    );
    if (dependentRequired != null) {
      for (final MapEntry<String, Object?> entry in dependentRequired.entries) {
        // Upstream `if (prop && Array.isArray(propertyDeps))`: the property
        // must be present and the dependency value must be an array.
        if (seenKeys[entry.key] != null && entry.value is List) {
          validatePropertyDependencies(entry.key, entry.value);
        }
      }
    }
    final Map<String, Object?>? dependentSchemas = mapOfJsonSchema(
      schema['dependentSchemas'],
    );
    if (dependentSchemas != null) {
      for (final MapEntry<String, Object?> entry in dependentSchemas.entries) {
        // Upstream `if (prop && isObject(propertyDeps))`: arrays and boolean
        // schemas are ignored here (unlike `dependencies`).
        if (seenKeys[entry.key] != null && entry.value is Map) {
          validatePropertyDependencies(entry.key, entry.value);
        }
      }
    }
    final Map<String, Object?>? dependencies = mapOfJsonSchema(
      schema['dependencies'],
    );
    if (dependencies != null) {
      for (final MapEntry<String, Object?> entry in dependencies.entries) {
        if (seenKeys[entry.key] != null) {
          validatePropertyDependencies(entry.key, entry.value);
        }
      }
    }

    // --- propertyNames ------------------------------------------------------
    final Map<String, Object?>? propertyNames = _asSchema(
      schema['propertyNames'],
    );
    if (propertyNames != null) {
      for (final JsonNode property in node.properties) {
        final JsonNode? key = property.keyNode;
        if (key != null) {
          // Upstream uses `NoOpSchemaCollector` for `propertyNames`, so the
          // key-node matches are not collected.
          _validate(key, propertyNames, validationResult, depth + 1);
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // Array keywords (`_validateArrayNode`).
  // -------------------------------------------------------------------------

  void _validateArrayNode(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
    int depth, [
    _SchemaCollector? matchingSchemas,
  ]) {
    final List<Object?>? prefixItemsSchemas;
    final Object? additionalItemSchema;
    if (_draft.supportsPrefixItems) {
      final Object? prefixItems = schema['prefixItems'];
      prefixItemsSchemas = prefixItems is List ? prefixItems : null;
      final Object? items = schema['items'];
      additionalItemSchema = items is List ? null : items;
    } else {
      final Object? items = schema['items'];
      prefixItemsSchemas = items is List ? items : null;
      additionalItemSchema = items is List ? schema['additionalItems'] : items;
    }

    int index = 0;
    if (prefixItemsSchemas != null) {
      final int max = prefixItemsSchemas.length < node.items.length
          ? prefixItemsSchemas.length
          : node.items.length;
      for (; index < max; index++) {
        final Map<String, Object?>? subSchema = _asSchema(
          prefixItemsSchemas[index],
        );
        final _ValidationResult itemValidationResult = _ValidationResult();
        if (subSchema != null) {
          _validate(
            node.items[index],
            subSchema,
            itemValidationResult,
            depth + 1,
            matchingSchemas,
          );
        }
        validationResult.mergePropertyMatch(itemValidationResult);
        validationResult.processedProperties.add('$index');
      }
    }
    if (additionalItemSchema != null && index < node.items.length) {
      if (additionalItemSchema is bool) {
        if (!additionalItemSchema) {
          validationResult.problems.add(
            _SchemaProblem(
              node.offset,
              node.length,
              'Array has too many items according to schema. '
              'Expected $index or fewer.',
            ),
          );
        }
        for (; index < node.items.length; index++) {
          validationResult.processedProperties.add('$index');
          validationResult.propertiesValueMatches++;
        }
      } else {
        final Map<String, Object?>? itemSchema = _asSchema(
          additionalItemSchema,
        );
        if (itemSchema != null) {
          for (; index < node.items.length; index++) {
            final _ValidationResult itemValidationResult = _ValidationResult();
            _validate(
              node.items[index],
              itemSchema,
              itemValidationResult,
              depth + 1,
              matchingSchemas,
            );
            validationResult.mergePropertyMatch(itemValidationResult);
            validationResult.processedProperties.add('$index');
          }
        }
      }
    }

    // --- minItems / maxItems / uniqueItems ---------------------------------
    final Object? minItems = schema['minItems'];
    if (minItems is num && node.items.length < minItems) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Array has too few items. Expected '
          '${jsonNumberToString(minItems)} or more.',
        ),
      );
    }
    final Object? maxItems = schema['maxItems'];
    if (maxItems is num && node.items.length > maxItems) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Array has too many items. Expected '
          '${jsonNumberToString(maxItems)} or fewer.',
        ),
      );
    }
    if (schema['uniqueItems'] == true) {
      final Object? values = node.getNodeValue();
      if (values is List) {
        bool hasDuplicates = false;
        for (int i = 0; i < values.length - 1 && !hasDuplicates; i++) {
          for (int j = i + 1; j < values.length; j++) {
            if (jsonValuesEqual(values[i], values[j])) {
              hasDuplicates = true;
              break;
            }
          }
        }
        if (hasDuplicates) {
          validationResult.problems.add(
            _SchemaProblem(
              node.offset,
              node.length,
              'Array has duplicate items.',
            ),
          );
        }
      }
    }
  }

  // -------------------------------------------------------------------------
  // String keywords (`_validateStringNode`); `format` is a documented gap.
  // -------------------------------------------------------------------------

  void _validateStringNode(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
  ) {
    final String value = node.value is String ? node.value! as String : '';
    final Object? minLength = schema['minLength'];
    if (minLength is num && _stringLength(value) < minLength) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'String is shorter than the minimum length of '
          '${jsonNumberToString(minLength)}.',
        ),
      );
    }
    final Object? maxLength = schema['maxLength'];
    if (maxLength is num && _stringLength(value) > maxLength) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'String is longer than the maximum length of '
          '${jsonNumberToString(maxLength)}.',
        ),
      );
    }
    final Object? pattern = schema['pattern'];
    if (pattern is String) {
      final RegExp? regex = tryJsonSchemaRegex(pattern);
      // Upstream: `if (!(regex?.test(node.value)))` pushes a problem when the
      // pattern is invalid (`regex` undefined) as well as on a mismatch.
      if (regex == null || !regex.hasMatch(value)) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            _patternErrorMessage(
              schema,
              'String does not match the pattern of "$pattern".',
            ),
          ),
        );
      }
    }
  }

  /// Upstream `strings.stringLength`: counts Unicode code points (skips a low
  /// surrogate after a high surrogate) over the UTF-16 code units.
  static int _stringLength(String value) {
    int count = 0;
    for (int i = 0; i < value.length; i++) {
      count++;
      final int code = value.codeUnitAt(i);
      if (code >= 0xD800 && code <= 0xDBFF) i++;
    }
    return count;
  }

  // -------------------------------------------------------------------------
  // Number keywords (`_validateNumberNode`).
  // -------------------------------------------------------------------------

  void _validateNumberNode(
    JsonNode node,
    Map<String, Object?> schema,
    _ValidationResult validationResult,
  ) {
    final double value = node.value is num
        ? (node.value! as num).toDouble()
        : double.nan;
    final Object? multipleOf = schema['multipleOf'];
    if (multipleOf is num) {
      num remainder = -1;
      if (multipleOf == multipleOf.truncateToDouble()) {
        remainder = value % multipleOf;
      } else {
        final _NormalizedFloat? normMultipleOf = _normalizeFloats(multipleOf);
        final _NormalizedFloat? normValue = _normalizeFloats(value);
        if (normMultipleOf != null && normValue != null) {
          final int exponent =
              (normValue.multiplier - normMultipleOf.multiplier).abs();
          // `10 ** exponent` as a double (JS `10 ** n`); exponent is a
          // non-negative int difference of normalized decimal multipliers.
          final double multiplier = double.parse('1e$exponent');
          double left = normValue.value;
          double right = normMultipleOf.value;
          if (normValue.multiplier < normMultipleOf.multiplier) {
            left *= multiplier;
          } else {
            right *= multiplier;
          }
          remainder = left % right;
        }
      }
      if (remainder != 0) {
        validationResult.problems.add(
          _SchemaProblem(
            node.offset,
            node.length,
            'Value is not divisible by ${jsonNumberToString(multipleOf)}.',
          ),
        );
      }
    }

    num? exclusiveLimit(Object? limit, Object? exclusive) {
      if (exclusive is num) return exclusive;
      if (exclusive is bool && exclusive && limit is num) return limit;
      return null;
    }

    num? inclusiveLimit(Object? limit, Object? exclusive) {
      if (exclusive is bool && exclusive) return null;
      return limit is num ? limit : null;
    }

    final num? exclusiveMinimum = exclusiveLimit(
      schema['minimum'],
      schema['exclusiveMinimum'],
    );
    if (exclusiveMinimum != null && value <= exclusiveMinimum) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Value is below the exclusive minimum of '
          '${jsonNumberToString(exclusiveMinimum)}.',
        ),
      );
    }
    final num? exclusiveMaximum = exclusiveLimit(
      schema['maximum'],
      schema['exclusiveMaximum'],
    );
    if (exclusiveMaximum != null && value >= exclusiveMaximum) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Value is above the exclusive maximum of '
          '${jsonNumberToString(exclusiveMaximum)}.',
        ),
      );
    }
    final num? minimum = inclusiveLimit(
      schema['minimum'],
      schema['exclusiveMinimum'],
    );
    if (minimum != null && value < minimum) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Value is below the minimum of ${jsonNumberToString(minimum)}.',
        ),
      );
    }
    final num? maximum = inclusiveLimit(
      schema['maximum'],
      schema['exclusiveMaximum'],
    );
    if (maximum != null && value > maximum) {
      validationResult.problems.add(
        _SchemaProblem(
          node.offset,
          node.length,
          'Value is above the maximum of ${jsonNumberToString(maximum)}.',
        ),
      );
    }
  }

  /// Upstream `normalizeFloats` from `_validateNumberNode`.
  static _NormalizedFloat? _normalizeFloats(num float) {
    final RegExpMatch? match = _floatPattern.firstMatch(float.toString());
    if (match == null) return null;
    final String whole = match.group(1)!;
    final String? fraction = match.group(2);
    final int exponent = int.tryParse(match.group(3) ?? '') ?? 0;
    final double? normalized = double.tryParse('$whole${fraction ?? ''}');
    if (normalized == null) return null;
    return _NormalizedFloat(normalized, (fraction?.length ?? 0) - exponent);
  }
}

/// Upstream `JSONValidation.schemaAllowsComments`: the first boolean
/// `allowComments` declared at the schema root or, recursively, in an `allOf`
/// branch. Returns `null` when the schema does not opt in either way.
bool? jsonSchemaAllowsComments(Object? schemaRef) {
  if (schemaRef is Map) {
    final Object? allowComments = schemaRef['allowComments'];
    if (allowComments is bool) return allowComments;
    final Object? allOf = schemaRef['allOf'];
    if (allOf is List) {
      for (final Object? branch in allOf) {
        final bool? allow = jsonSchemaAllowsComments(branch);
        if (allow != null) return allow;
      }
    }
  }
  return null;
}

/// Upstream `JSONValidation.schemaAllowsTrailingCommas`: the first boolean
/// `allowTrailingCommas` (or the deprecated `allowsTrailingCommas` spelling)
/// at the schema root or, recursively, in an `allOf` branch. Returns `null`
/// when the schema does not opt in either way.
bool? jsonSchemaAllowsTrailingCommas(Object? schemaRef) {
  if (schemaRef is Map) {
    final Object? allow = schemaRef['allowTrailingCommas'];
    if (allow is bool) return allow;
    final Object? deprecatedAllow = schemaRef['allowsTrailingCommas'];
    if (deprecatedAllow is bool) return deprecatedAllow;
    final Object? allOf = schemaRef['allOf'];
    if (allOf is List) {
      for (final Object? branch in allOf) {
        final bool? allowed = jsonSchemaAllowsTrailingCommas(branch);
        if (allowed != null) return allowed;
      }
    }
  }
  return null;
}
