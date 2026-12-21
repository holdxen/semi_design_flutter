// JSON Schema resolution + matching subset shared by completion, hover,
// document colors and validation.
//
// Upstream `vscode-json-languageservice` resolves the schema for a document in
// `JSONSchemaService.getSchemaForResource` (an explicit root `$schema` takes
// precedence over `json.schemas[].fileMatch` associations), dereferences the
// schema's `$ref`s (`resolveSchemaContent`, ported in `json_schema_refs.dart`)
// and then collects matching schemas for an AST node with
// `JSONDocument.getMatchingSchemas`. This file ports:
//
//   * schema resolution for the local subset the JSON core supports
//     (`$schema` id + `fileMatch` globs, no remote loading); the matched schema
//     roots are returned with all `$ref`s resolved (local JSON pointers,
//     `$defs`, anchors, chained references, external absolute/relative
//     references to locally registered schemas; see `json_schema_refs.dart`)
//     and `$ref`/load errors collected in `resolveErrors`. A root `$schema`
//     with no locally registered content resolves to no schemas and the
//     upstream "Unable to load schema ... No schema request service
//     available" error (validation reports it as `SchemaResolveError`);
//   * upstream `JSONDocument.getMatchingSchemas` matching for completion/hover:
//     the validation traversal in `json_schema_validation.dart` run with a
//     schema collector (`JsonSchemaValidator.matchingSchemas`, called by
//     `JsonSchemaMatcher`). `not` submatches are inverted (completion/hover
//     filter them like upstream's `!s.inverted` checks); `if` always
//     contributes while only the selected `then`/`else` branch contributes;
//     `dependentSchemas`/`dependencies` contribute only when their trigger
//     property is present; `anyOf`/`oneOf` select the best branch through
//     `ValidationResult` metrics (merging equally valid or equally invalid
//     branches); `allOf`/`properties`/`patternProperties`/
//     `additionalProperties`/`propertyNames`/array keywords contribute the
//     same matches upstream produces. A single schema's root draft selects
//     2020-12 `prefixItems`/`items` vs draft-07 array-form `items`;
//     `matchingSchemasForAll`/`matchingSchemasForNode` match several resolved
//     schemas through upstream's combined `{allOf: [...]}` wrapper (2020-12
//     default), while completion/hover call `matchingSchemas` for each
//     resolved schema root in turn. `required` is exposed for hover/completion
//     hints; upstream does not use matching for validation. Document colors
//     use a separate focused traversal (`json_colors.dart`), not this matcher.
//
// Schema validation diagnostics are a separate focused subset in
// `json_schema_validation.dart` (wired in by `JsonLanguageService.validate`);
// it reuses the resolved schemas from this file.
//
// Known limitations (documented in `json_completion.dart` / `json_hover.dart`):
//   * no remote schema loading (an external `$ref` must point at a schema
//     registered in the same association list) and no relative `$schema`
//     resolution;
//   * `unevaluatedProperties`/`unevaluatedItems`, `contains`/`minContains`/
//     `maxContains`, string `format` validation and `$ref`/`$dynamicRef`
//     unsupported-feature warnings (code 769) are not validated, so they also
//     cannot contribute matches (see `json_schema_validation.dart`); document
//     colors has its own focused traversal and lacks `not`/`if`/`then`/`else`/
//     `dependentSchemas`/`anyOf`/`oneOf` matching (`json_colors.dart`);
//   * `patternProperties` regular expressions use Dart's `RegExp`;
//     `tryJsonSchemaRegex` mirrors upstream `extendedRegExp`'s `(?i)` prefix
//     and Unicode-first fallback, but JS/Dart regex flavor differences remain;
//   * relative `$schema` ids are not resolved against the document URI (the
//     worker's `workspaceContext.resolveRelativePath`); only ids that match a
//     configured association URI (after stripping a trailing `#`) resolve. An
//     empty `$schema` string is ignored and falls back to `fileMatch`, like
//     upstream's truthy `if (schemeId)` check. Relative `$ref`s *inside* a
//     schema are resolved against the schema's association URI.
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'json_parser.dart';
import 'json_schema_refs.dart';
import 'json_schema_validation.dart';

/// Converts a JSON-decoded schema node to a string-keyed map, or `null` when it
/// is not an object (boolean schemas, arrays, scalars).
Map<String, Object?>? mapOfJsonSchema(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key.toString(): entry.value,
    };
  }
  return null;
}

/// JavaScript truthiness for schema flags (`additionalProperties`, `default`,
/// `doNotSuggest`, ...).
bool isJsonSchemaTruthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  return true;
}

/// Compiles a schema regular expression, returning `null` for invalid patterns
/// (upstream `extendedRegExp` fallback behavior).
///
/// Mirrors upstream `extendedRegExp`: a leading `(?i)` switches to
/// case-insensitive matching, the `u` (Unicode) flag is tried first and an
/// invalid pattern returns `null` (validation treats that as a pattern
/// mismatch; matching skips the entry).
RegExp? tryJsonSchemaRegex(String pattern) {
  bool caseInsensitive = false;
  String source = pattern;
  if (source.startsWith('(?i)')) {
    source = source.substring(4);
    caseInsensitive = true;
  }
  try {
    return RegExp(source, unicode: true, caseSensitive: !caseInsensitive);
  } catch (_) {
    try {
      return RegExp(source, caseSensitive: !caseInsensitive);
    } catch (_) {
      return null;
    }
  }
}

/// Removes a trailing `#` from a schema id (upstream `normalizeId`).
String normalizeJsonSchemaId(String id) {
  String value = id.trim();
  while (value.endsWith('#')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// Upstream `toDisplayString`: `file:` URIs are shown as a filesystem path,
/// other URIs stay as-is. Used in schema load error messages.
String jsonSchemaDisplayUri(String uri) {
  try {
    final Uri parsed = Uri.parse(uri);
    if (parsed.scheme == 'file') return parsed.toFilePath();
  } catch (_) {
    // Fall through to the raw URI.
  }
  return uri;
}

/// A schema association, mirroring the `json.schemas` entries registered via
/// upstream `LanguageService.configure({ schemas })`.
class JsonSchemaAssociation {
  const JsonSchemaAssociation({
    required this.uri,
    this.fileMatch = const <String>[],
    this.schema,
  });

  /// Schema id; also matched against a document's `$schema` property and used
  /// as the base URI for relative `$ref`s from this schema.
  final String uri;

  /// Glob patterns for file URIs; `!` prefix excludes. Patterns without `/`
  /// match the basename; patterns with `/` match the URI path (a
  /// `**/`-prefixed glob).
  final List<String> fileMatch;

  /// The schema object (JSON-decoded map). `null` means "not available
  /// locally" (upstream would try to fetch it; this slice does not). The map
  /// is never mutated: `$ref` resolution works on a deep copy.
  final Map<String, Object?>? schema;
}

/// Result of resolving the schema(s) for one document.
///
/// [isPresent] mirrors upstream's truthy `schema` value: either a document
/// `$schema` was declared (even when no local association exists, which
/// upstream treats as a resolved-but-empty schema) or at least one `fileMatch`
/// association matched. When [schemas] is empty but [hasDollarSchema] is true,
/// completion/hover take the "schema present, nothing matched" path rather than
/// the schema-less fallback, matching upstream.
class JsonSchemaResolution {
  const JsonSchemaResolution({
    required this.schemas,
    required this.hasDollarSchema,
    this.resolveErrors = const <String>[],
  });

  /// Resolved schema objects (deep copies with `$ref`s dereferenced). Empty
  /// when no local schema is available.
  final List<Map<String, Object?>> schemas;

  /// Whether the document root declares a string `$schema` property.
  final bool hasDollarSchema;

  /// Upstream-shaped `$ref` resolution error messages collected while
  /// resolving the matched schemas (unresolved pointers/anchors, missing
  /// external schemas, duplicate anchors), plus the "Unable to load schema"
  /// error for a root `$schema` that has no locally available schema content.
  /// [JsonLanguageService.validate] reports the first error as a
  /// `SchemaResolveError` diagnostic (code 768).
  final List<String> resolveErrors;

  /// Whether upstream would see a truthy `schema` for this document.
  bool get isPresent => schemas.isNotEmpty || hasDollarSchema;
}

/// Resolves the local schemas associated with a document.
class JsonSchemaResolver {
  const JsonSchemaResolver._();

  /// Upstream `getSchemaForResource(document.uri, doc)` for the local subset.
  ///
  /// A root `$schema` string takes precedence: the association with the same
  /// normalized id is used (with its local `schema` when present); when it is
  /// missing locally no `fileMatch` associations are consulted, mirroring
  /// upstream loading behavior. In that case [JsonSchemaResolution.schemas] is
  /// empty, [JsonSchemaResolution.hasDollarSchema] is true (upstream sees a
  /// truthy resolved-but-empty schema) and [JsonSchemaResolution.resolveErrors]
  /// carries the upstream "Unable to load schema ... No schema request service
  /// available" error. Without `$schema`, `fileMatch` patterns are matched
  /// against [uri] (when given).
  ///
  /// The returned [JsonSchemaResolution.schemas] are resolved copies with
  /// `$ref`s dereferenced through [JsonSchemaRefResolver] (local JSON
  /// pointers/anchors, chained and recursive references, and external
  /// absolute/relative references to schemas in [schemas]). [uri] is
  /// *not* used as the base for relative external `$ref`s: upstream resolves
  /// those against the *schema's* registered handle URI (the association
  /// `uri`), which this port mirrors. Input schema maps are not mutated.
  static JsonSchemaResolution resolve({
    required JsonDocument document,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
  }) {
    String? schemaId;
    final JsonNode? root = document.root;
    if (root != null && root.type == JsonNodeType.object) {
      for (final JsonNode property in root.properties) {
        if (property.keyNode?.value == r'$schema' &&
            property.valueNode?.type == JsonNodeType.string) {
          schemaId = property.valueNode!.value as String;
          break;
        }
      }
    }

    // Upstream checks `if (schemeId)` (truthy): an empty `$schema` string is
    // ignored and falls back to `fileMatch` associations.
    if (schemaId != null && schemaId.isNotEmpty) {
      final String normalizedId = normalizeJsonSchemaId(schemaId);
      final List<JsonSchemaAssociation> withContent = <JsonSchemaAssociation>[];
      for (final JsonSchemaAssociation association in schemas) {
        if (association.schema != null &&
            normalizeJsonSchemaId(association.uri) == normalizedId) {
          withContent.add(association);
        }
      }
      if (withContent.isEmpty) {
        // Upstream has no schema request service in the worker/server slice:
        // `getOrAddSchemaHandle(id).getResolvedSchema()` resolves to an empty
        // schema with `loadSchema`'s error, which JSONValidation reports at
        // the `$schema` value (or root start) as SchemaResolveError.
        return JsonSchemaResolution(
          schemas: const <Map<String, Object?>>[],
          hasDollarSchema: true,
          resolveErrors: <String>[
            "Unable to load schema from '${jsonSchemaDisplayUri(normalizedId)}'. "
                'No schema request service available',
          ],
        );
      }
      return _resolveMatched(withContent, schemas, hasDollarSchema: true);
    }

    if (uri == null) {
      return const JsonSchemaResolution(
        schemas: <Map<String, Object?>>[],
        hasDollarSchema: false,
      );
    }
    final String normalizedResource = _normalizeResource(uri);
    final List<JsonSchemaAssociation> matched = <JsonSchemaAssociation>[];
    for (final JsonSchemaAssociation association in schemas) {
      final Map<String, Object?>? schema = association.schema;
      if (schema == null || association.fileMatch.isEmpty) continue;
      if (_matchesAny(association.fileMatch, normalizedResource)) {
        matched.add(association);
      }
    }
    return _resolveMatched(matched, schemas, hasDollarSchema: false);
  }

  /// Dereferences `$ref`s in every matched schema with the full association
  /// list as the local registry (so a schema may reference another registered
  /// schema, e.g. a relative `./shared.json#/...`). Mirrors upstream
  /// `getResolvedSchema()` running `resolveSchemaContent` before matching.
  static JsonSchemaResolution _resolveMatched(
    List<JsonSchemaAssociation> matched,
    List<JsonSchemaAssociation> registry, {
    required bool hasDollarSchema,
  }) {
    if (matched.isEmpty) {
      return JsonSchemaResolution(
        schemas: const <Map<String, Object?>>[],
        hasDollarSchema: hasDollarSchema,
      );
    }
    final List<JsonSchemaSource> sources = <JsonSchemaSource>[
      for (final JsonSchemaAssociation association in registry)
        JsonSchemaSource(uri: association.uri, schema: association.schema),
    ];
    final List<Map<String, Object?>> resolved =
        <Map<String, Object?>>[];
    final List<String> errors = <String>[];
    for (final JsonSchemaAssociation association in matched) {
      final Map<String, Object?>? schema = association.schema;
      if (schema == null) continue;
      final JsonSchemaRefResolution result = JsonSchemaRefResolver.resolve(
        schema,
        schemaUri: association.uri,
        registry: sources,
      );
      resolved.add(result.schema);
      errors.addAll(result.errors);
    }
    return JsonSchemaResolution(
      schemas: resolved,
      hasDollarSchema: hasDollarSchema,
      resolveErrors: errors.isEmpty ? const <String>[] : errors,
    );
  }

  /// The schema ids upstream would offer for a root `$schema` value.
  ///
  /// Upstream registers two bundled draft meta-schemas and every configured
  /// external schema; `getRegisteredSchemaIds` filters to http/https and
  /// `addDollarSchemaCompletions` appends `#` to drafts. Ids are returned
  /// normalized (no trailing `#`) in registration order: bundled drafts first,
  /// then configured associations.
  static List<String> registeredSchemaIds(List<JsonSchemaAssociation> schemas) {
    final List<String> ids = <String>[];
    void add(String raw) {
      final String normalized = normalizeJsonSchemaId(raw);
      if (normalized.isEmpty || ids.contains(normalized)) return;
      ids.add(normalized);
    }

    add('http://json-schema.org/draft-04/schema');
    add('http://json-schema.org/draft-07/schema');
    for (final JsonSchemaAssociation association in schemas) {
      final String id = association.uri.trim();
      if (id.startsWith('http://') || id.startsWith('https://')) {
        add(id);
      }
    }
    return ids;
  }

  static String _normalizeResource(String uri) {
    String value = uri;
    final int hashIndex = value.indexOf('#');
    if (hashIndex >= 0) value = value.substring(0, hashIndex);
    final int queryIndex = value.indexOf('?');
    if (queryIndex >= 0) value = value.substring(0, queryIndex);
    final int schemeEnd = value.indexOf('://');
    if (schemeEnd < 0) return value;
    final String scheme = value.substring(0, schemeEnd).toLowerCase();
    final String rest = value.substring(schemeEnd + 3);
    final int slash = rest.indexOf('/');
    if (slash < 0) return '$scheme://${rest.toLowerCase()}/';
    final String authority = rest.substring(0, slash).toLowerCase();
    return '$scheme://$authority${rest.substring(slash)}';
  }

  static String _pathOf(String normalizedResource) {
    final int schemeEnd = normalizedResource.indexOf('://');
    if (schemeEnd < 0) return normalizedResource;
    final String rest = normalizedResource.substring(schemeEnd + 3);
    final int slash = rest.indexOf('/');
    if (slash < 0) return '/';
    return rest.substring(slash);
  }

  static bool _matchesAny(List<String> patterns, String normalizedResource) {
    final String path = _pathOf(normalizedResource);
    final int lastSlash = path.lastIndexOf('/');
    final String basename = lastSlash >= 0
        ? path.substring(lastSlash + 1)
        : path;
    bool match = false;
    for (final String rawPattern in patterns) {
      String pattern = rawPattern;
      final bool include = !pattern.startsWith('!');
      if (!include) pattern = pattern.substring(1);
      if (pattern.isEmpty) continue;
      if (pattern.startsWith('/')) pattern = pattern.substring(1);
      if (pattern.contains('/')) {
        final String normalizedPattern = pattern.startsWith('**/')
            ? pattern
            : '**/$pattern';
        if (_globRegex(normalizedPattern).hasMatch(path)) match = include;
      } else {
        if (_globRegex(pattern).hasMatch(basename)) match = include;
      }
    }
    return match;
  }

  static RegExp _globRegex(String glob) {
    final StringBuffer buffer = StringBuffer('^');
    int i = 0;
    while (i < glob.length) {
      final String ch = glob[i];
      if (ch == '*') {
        if (i + 1 < glob.length && glob[i + 1] == '*') {
          int j = i;
          while (j < glob.length && glob[j] == '*') {
            j++;
          }
          if (j < glob.length && glob[j] == '/') {
            buffer.write('(?:.*/)?');
            i = j + 1;
          } else {
            buffer.write('.*');
            i = j;
          }
        } else {
          buffer.write('[^/]*');
          i++;
        }
      } else if (ch == '?') {
        buffer.write('[^/]');
        i++;
      } else {
        buffer.write(RegExp.escape(ch));
        i++;
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString());
  }
}

/// One `(node, schema)` match collected by [JsonSchemaMatcher].
class JsonSchemaMatch {
  const JsonSchemaMatch({
    required this.node,
    required this.schema,
    this.inverted = false,
  });

  final JsonNode node;
  final Map<String, Object?> schema;

  /// Mirrors upstream's `inverted` flag, set by `not` (toggled for every
  /// submatch of the negated schema). Completion/hover ignore inverted
  /// matches, matching upstream's `!s.inverted` checks.
  final bool inverted;
}

/// Port of upstream `JSONDocument.getMatchingSchemas`.
///
/// Matching runs the shared `validate` traversal in
/// `json_schema_validation.dart` with a schema collector, exactly like
/// upstream (`jsonParser.js` passes a `SchemaCollector` where validation
/// passes `NoOpSchemaCollector`). That makes completion/hover matching honor
/// `not` (inverted matches), `if`/`then`/`else`, `dependentSchemas` /
/// `dependencies`, `anyOf`/`oneOf` best-branch selection and every other
/// keyword that contributes validation problems or matches.
class JsonSchemaMatcher {
  const JsonSchemaMatcher._();

  /// Collects schemas matching [node] (and ancestors along the focus path).
  ///
  /// [schemaRef] is expected to be a `$ref`-resolved schema as returned by
  /// [JsonSchemaResolver.resolve]; raw `$ref` nodes are matched literally.
  /// [focusOffset] limits traversal to nodes whose range contains the offset
  /// (`-1` visits the whole tree). [exclude] skips a node and its subtree (used
  /// by value completion to ignore the value being replaced). Callers usually
  /// filter the result with `match.node == target`.
  static List<JsonSchemaMatch> matchingSchemas(
    JsonNode root,
    Object? schemaRef, {
    int focusOffset = -1,
    JsonNode? exclude,
  }) {
    return JsonSchemaValidator.matchingSchemas(
      root,
      schemaRef,
      focusOffset: focusOffset,
      exclude: exclude,
    );
  }

  /// [matchingSchemas] across several resolved schemas, via upstream's
  /// combined `{allOf: [...]}` schema (a single schema keeps its own draft).
  static List<JsonSchemaMatch> matchingSchemasForAll(
    JsonNode root,
    List<Map<String, Object?>> schemas, {
    int focusOffset = -1,
    JsonNode? exclude,
  }) {
    return JsonSchemaValidator.matchingSchemasForAll(
      root,
      schemas,
      focusOffset: focusOffset,
      exclude: exclude,
    );
  }

  /// Matches for one target [node], in schema traversal order (root first).
  static List<JsonSchemaMatch> matchingSchemasForNode(
    JsonNode root,
    List<Map<String, Object?>> schemas,
    JsonNode node, {
    int? focusOffset,
  }) {
    return <JsonSchemaMatch>[
      for (final JsonSchemaMatch match in matchingSchemasForAll(
        root,
        schemas,
        focusOffset: focusOffset ?? node.offset,
      ))
        if (match.node == node && !match.inverted) match,
    ];
  }
}

/// Convenience used by hover/completion: the matching schemas for [node].
List<JsonSchemaMatch> matchingSchemasForNode(
  JsonDocument document,
  List<Map<String, Object?>> schemas,
  JsonNode node, {
  int? focusOffset,
}) {
  final JsonNode? root = document.root;
  if (root == null) return const <JsonSchemaMatch>[];
  return JsonSchemaMatcher.matchingSchemasForNode(
    root,
    schemas,
    node,
    focusOffset: focusOffset,
  );
}

/// The `required` list declared by the matching schemas of an object [node].
Set<String> requiredPropertiesForObject(
  JsonDocument document,
  List<Map<String, Object?>> schemas,
  JsonNode node,
) {
  final Set<String> result = <String>{};
  for (final JsonSchemaMatch match in matchingSchemasForNode(
    document,
    schemas,
    node,
  )) {
    final Object? required = match.schema['required'];
    if (required is List) {
      for (final Object? name in required) {
        if (name is String) result.add(name);
      }
    }
  }
  return result;
}
