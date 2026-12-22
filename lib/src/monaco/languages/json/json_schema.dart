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
//   * schema resolution (`$schema` id + `fileMatch` globs). A root `$schema`
//     takes precedence over `fileMatch`; relative `$schema` values are resolved
//     against the document URI before lookup/request (upstream
//     `getSchemaFromProperty` + `workspaceContext.resolveRelativePath`).
//     `resolve` is the synchronous, local-association subset. `resolveAsync`
//     adds host schema loading (`JsonSchemaRequestService`, upstream
//     `JSONSchemaService.loadSchema`): relative/remote `$schema`s and matched
//     `fileMatch` associations without inline `schema` content are fetched
//     once per requested URI (`JsonSchemaCache`, mirroring upstream
//     `SchemaHandle.unresolvedSchema`), parsed (BOM / JSON parse errors
//     become upstream-shaped load errors) and resolved. Without a request
//     service the upstream "Unable to load schema ... No schema request service
//     available" error is reported. External `$ref`s inside loaded or inline
//     schemas are resolved transitively: remote A referencing relative/remote
//     B loads B through the same request service/cache, then B's own relative
//     `$ref`s resolve against B's absolute handle URI (the URL it was loaded
//     or registered under; upstream 5.3.11 uses `$id` only for `#anchor`
//     anchors, never as a relative-ref base), nested remotes load in upstream
//     LIFO traversal order, repeated references reuse one load, failed loads
//     are cached and wrapped as upstream `Problems loading reference '...': ...`,
//     and cycles terminate (the port's `_maxLinkDepth` guard bounds
//     pathological shapes). `JsonSchemaCache` records direct
//     `parentHandle -> target` dependencies so `resetSchema` clears a URI and
//     its transitive dependents, like upstream `onResourceChange`; configured
//     inline association handles (and the bundled draft meta-schema contribution
//     handles from `bundled_meta_schemas.dart`) are tracked as handles too, so
//     clearing an inline-only handle returns `true` and drops its inline content
//     before a host reload. The matched
//     schema roots are returned with all `$ref`s resolved (local JSON
//     pointers, `$defs`, anchors, chained references, external
//     absolute/relative references, transitive remote references; see
//     `json_schema_refs.dart`) and `$ref`/load errors collected in
//     `resolveErrors`. Validation reports the first error as
//     `SchemaResolveError`;
//     `resolveWarnings` carries the upstream single unsupported-feature warning
//     for meta-schema keywords (`$recursiveRef`, `$dynamicRef`, and
//     `$recursiveAnchor`/`$dynamicAnchor` when an anchor `$ref` triggers anchor
//     collection; see `json_schema_refs.dart`), joined in traversal order and
//     reported by validation as `SchemaUnsupportedFeature` (code 769) before
//     semantic validation. A schema root whose *own* `$schema` normalizes to
//     `http://json-schema.org/draft-03/schema` resolves to `{}` with the
//     upstream "Draft-03 schemas are not supported." error in `resolveErrors`
//     (code 768, before any `$ref` resolution). Combined `fileMatch` branches
//     are resolved like upstream's synthetic `{allOf: [...]}` root: a draft-03
//     branch is not rejected (its `$schema` is not the combined root's) but its
//     unsupported features are pooled into the one combined warning;
//   * upstream `JSONDocument.getMatchingSchemas` matching for
//     completion/hover/document colors:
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
//     same matches upstream produces. `contains` validates items with a no-op
//     collector (no item matches are collected), while
//     `unevaluatedProperties`/`unevaluatedItems` schemas validate the keys /
//     items upstream leaves unprocessed and contribute their matches
//     (`false` contributes no match; `true`/`contains` draft-dependent
//     processed-item marking follow `json_schema_validation.dart`). A single
//     schema's root draft selects 2020-12 `prefixItems`/`items` vs draft-07
//     array-form `items`;
//     `matchingSchemasForAll` matches several resolved schemas through
//     upstream's `createCombinedSchema` `{allOf: [...]}` wrapper (2020-12
//     default); a single resolved root is matched unchanged and keeps its own
//     draft. Completion, hover and document colors all consume that one
//     combined root (upstream `getSchemaForResource` returns it and they call
//     `doc.getMatchingSchemas(schema.schema, ...)` once), so a multi-
//     `fileMatch` draft-07 schema matches under the 2020-12 wrapper exactly
//     like upstream (`required` is exposed for hover/completion hints;
//     upstream does not use matching for validation). Document colors filter
//     the matches for `format: color`/`color-hex` string nodes
//     (`json_colors.dart`).
//
// Schema validation diagnostics are a separate focused subset in
// `json_schema_validation.dart` (wired in by `JsonLanguageService.validate`);
// it reuses the resolved schemas from this file.
//
// Known limitations (documented in `json_completion.dart` / `json_hover.dart`):
//   * the synchronous `resolve` / `JsonSchemaRefResolver.resolve` entry points
//     cannot await a host callback, so external `$ref`s there resolve only
//     against locally registered schemas; transitive remote loading needs
//     `resolveAsync` / `JsonSchemaRefResolver.resolveAsync` (or the
//     `JsonLanguageService.*Async` methods / executor). `$id` is anchor-only
//     as in upstream 5.3.11;
//   * string `format` validation is supported in `json_schema_validation.dart`
//     for the 5.3.11 table (`color-hex`, `date-time`, `date`, `time`,
//     `email`, `hostname`, `ipv4`, `ipv6`, `uri`, `uri-reference`);
//   * `patternProperties` regular expressions use Dart's `RegExp`;
//     `tryJsonSchemaRegex` mirrors upstream `extendedRegExp`'s `(?i)` prefix
//     and Unicode-first fallback, but JS/Dart regex flavor differences remain;
//   * an empty `$schema` string is ignored and falls back to `fileMatch` (the
//     port's existing behavior; upstream with a `workspaceContext` resolves it
//     to the document directory);
//   * `JsonSchemaCache.resetSchema(uri)` mirrors upstream `onResourceChange`
//     for loaded handles, configured inline association handles (matched or
//     never matched) and the bundled draft meta-schema contribution ids:
//     clearing any handle with content returns `true`, inline content is
//     dropped (the next async resolve loads that URI from the host) and
//     dependents are cleared transitively. Upstream's synthetic
//     `schemaservice://combinedSchema/...` handles created for multi-`fileMatch`
//     documents are not materialized, so resetting exactly such a synthetic id
//     still returns `false`; the synchronous `resolve` entry point has no cache
//     and keeps using configured inline associations after a reset. A
//     *no-request-service* load failure is not stored as a cached handle:
//     upstream `loadSchema` resolves an `UnresolvedSchema` holding the error
//     into the handle, so a later `resetSchema` reports `true` again, whereas
//     the port reports the same 768 error but leaves the handle cleared
//     (`resetSchema` returns `false`). Host load failures (404/parse errors)
//     are cached and reset-able like upstream.
//   * the bundled draft-04/draft-07 meta-schema bodies are ported verbatim
//     (`bundled_meta_schemas.dart`, upstream `configuration.js`
//     `schemaContributions.schemas`), so a root `$schema` naming
//     `http://json-schema.org/draft-04/schema#` or
//     `http://json-schema.org/draft-07/schema#` resolves locally without a
//     host request (`resolve` and `resolveAsync`), including a `fileMatch`
//     association registered for a bundled id without inline content and
//     external `$ref`s to a bundled id. `normalizeId` drops the trailing `#`
//     (so both spellings select the same handle); https draft ids are not
//     bundled (upstream only registers the http ids) and still load through
//     the host. Configuration inline content registered under a bundled id
//     overrides the bundled body (upstream `registerExternalSchema` replaces
//     the contribution handle in `schemasById`); after `resetSchema` the
//     bundled body is cleared too and loads from the host, returning `true`
//     once then `false`, and `clear()`/`resetSchemas()` restore the bundled
//     contributions (upstream `clearExternalSchemas` restores the
//     contribution handles).
//   * URI ids use the full `vscode-uri` `URI.parse(id).toString(true)`
//     canonicalization (`normalizeJsonSchemaId` in `json_schema_request.dart`:
//     scheme case preserved, host lowercased, percent escapes decoded once and
//     `#`/`?` re-encoded in path/query, fragment raw, trailing `#` dropped, dot
//     segments untouched, implicit `file` scheme, drive-letter case lowered);
//     `fileMatch` resources use `normalizeResourceForMatching` (query/fragment
//     stripped) and relative paths follow `Utils.resolvePath` literal-path
//     semantics (`./schema.json?x=1` is a path escape, not a query).
//     `jsonSchemaDisplayUri` follows `toDisplayString`/`fsPath` with POSIX
//     separators (no Windows backslash conversion).
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'dart:async';

import '../../textbuffer/position.dart';
import 'bundled_meta_schemas.dart';
import 'json_diagnostics.dart';
import 'json_parser.dart';
import 'json_schema_request.dart';
import 'json_schema_refs.dart';
import 'json_schema_validation.dart';
import 'json_text_document.dart';

export 'json_schema_request.dart'
    show
        jsonSchemaDisplayUri,
        normalizeJsonSchemaId,
        normalizeJsonSchemaResourceForMatching,
        resolveJsonSchemaRelativePath;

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

/// Upstream `resolveSchemaContent` draft-03 rejection (normalized `$schema`).
const String _draft03UnsupportedError = 'Draft-03 schemas are not supported.';

bool _isDraft03JsonSchema(Map<String, Object?> schema) {
  final Object? schemaId = schema[r'$schema'];
  return schemaId is String &&
      normalizeJsonSchemaId(schemaId) ==
          'http://json-schema.org/draft-03/schema';
}

/// Upstream warning for `usesUnsupportedFeatures` (built in
/// `jsonSchemaService.js` `resolveSchemaContent`).
String _unsupportedFeaturesWarning(Iterable<String> features) =>
    'The schema uses meta-schema features (${features.join(', ')}) '
    'that are not yet supported by the validator.';

List<String> _warningsFor(Iterable<String> features) => features.isEmpty
    ? const <String>[]
    : <String>[_unsupportedFeaturesWarning(features)];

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
    this.hasAssociatedSchema = false,
    this.resolveErrors = const <String>[],
    this.resolveWarnings = const <String>[],
  });

  /// Resolved schema objects (deep copies with `$ref`s dereferenced). Empty
  /// when no local schema is available.
  final List<Map<String, Object?>> schemas;

  /// Whether the document root declares a string `$schema` property.
  final bool hasDollarSchema;

  /// Whether at least one `fileMatch` association matched the document URI.
  ///
  /// Upstream's resolved schema is truthy whenever an association matched, even
  /// if the association has no inline `schema` and loading it failed; this flag
  /// lets [isPresent] mirror that case (the async resolver reports the load
  /// error in [resolveErrors]).
  final bool hasAssociatedSchema;

  /// Upstream-shaped `$ref` resolution error messages collected while
  /// resolving the matched schemas (unresolved pointers/anchors, missing
  /// external schemas, duplicate anchors), plus the "Unable to load schema"
  /// error for a root `$schema` that has no locally available schema content.
  /// [JsonLanguageService.validate] reports the first error as a
  /// `SchemaResolveError` diagnostic (code 768).
  final List<String> resolveErrors;

  /// Upstream `ResolvedSchema.warnings`: at most one "The schema uses
  /// meta-schema features (...) that are not yet supported by the validator."
  /// message per resolved schema (or per combined `fileMatch` resolution),
  /// built from the [JsonSchemaRefResolution.unsupportedFeatures] of the
  /// resolved roots in traversal order. [JsonLanguageService.validate] reports
  /// them as `SchemaUnsupportedFeature` diagnostics (code 769) with the
  /// `schemaRequest` severity when no [resolveErrors] exist and
  /// `schemaValidation` is not ignored.
  final List<String> resolveWarnings;

  /// Whether upstream would see a truthy `schema` for this document.
  bool get isPresent =>
      schemas.isNotEmpty || hasDollarSchema || hasAssociatedSchema;
}

/// Per-requested-URI cache of host schema loads for one [JsonLanguageService].
///
/// Upstream `JSONSchemaService` keeps one `SchemaHandle` per schema URI whose
/// `unresolvedSchema`/`resolvedSchema` promises are reused across validations,
/// completions and hovers, so `loadSchema` runs once per requested URI until
/// `onResourceChange(uri)` clears the handle. This cache stores the parsed
/// content plus load/parse errors (failures included) under the final requested
/// URL; repeated async service calls reuse it. Transitive `$ref` targets loaded
/// through a schema share the same cache, so a remote schema referenced from
/// several places is requested once per service.
///
/// Upstream also records `parentHandle.dependencies.add(targetUri)` for every
/// resolved external link and `onResourceChange(uri)` clears the target handle
/// plus every handle that (transitively) depends on it. This cache records the
/// same direct dependency edges (`_recordDependency`, wired to
/// `JsonSchemaRefResolver.resolveAsync`); [resetSchema] removes the requested
/// URI *and* all transitive dependents' cached loads while leaving unrelated
/// cached schemas (e.g. a target only the invalidated schema referenced)
/// intact. [clear] drops every entry and every dependency edge.
///
/// The cache is per [JsonLanguageService] instance; `JsonSchemaResolver`
/// callers may pass their own cache to [JsonSchemaResolver.resolveAsync].
///
/// Inline association handles are tracked too, like upstream
/// `SchemaHandle`s created from `json.schemas[].schema` content (or the
/// bundled draft contributions) whose `unresolvedSchema` is already present.
/// [resetSchema] therefore returns `true` when it clears only inline handles;
/// clearing removes the inline content so a later `resolveAsync` loads that
/// URI through the host callback, exactly like upstream
/// `onResourceChange` → `clearSchema()` → `getUnresolvedSchema()` →
/// `loadSchema`.
class JsonSchemaCache {
  /// Upstream bundled draft meta-schema contribution ids
  /// (`configuration.js` `schemaContributions.schemas`, trailing `#` removed
  /// by `normalizeId`). Their bodies live in `bundled_meta_schemas.dart`; the
  /// ids are tracked as inline-content handles so `resetSchema` reports
  /// clearing them like upstream `onResourceChange` (`clearSchema()` →
  /// `!!unresolvedSchema`) and so a cleared contribution stops resolving
  /// locally until the cache is restored with [clear].
  static const List<String> _contributionSchemaIds = bundledJsonSchemaIds;

  JsonSchemaCache() {
    _resetInlineHandlesToContributions();
  }

  final Map<String, _JsonSchemaLoadResult> _loaded =
      <String, _JsonSchemaLoadResult>{};
  final Map<String, Set<String>> _dependencies = <String, Set<String>>{};
  final Map<String, Set<String>> _dependents = <String, Set<String>>{};
  // Inline association handles that still carry their inline schema content
  // (upstream `SchemaHandle.unresolvedSchema` present).
  final Set<String> _inlineHandles = <String>{};
  // Inline association ids registered since the last [clear]. Upstream
  // `onResourceChange` clears a handle's `unresolvedSchema` but leaves the
  // handle registered, so later configuration passes must not put cleared
  // inline content back; this set keeps [registerInlineSchemaAssociations]
  // idempotent across a [resetSchema].
  final Set<String> _registeredInlineHandles = <String>{};

  /// Number of requested URIs currently cached (successes and failures).
  int get length => _loaded.length;

  /// Whether [uri] has a cached load (after [normalizeJsonSchemaId] and the
  /// upstream `http://json-schema.org/` -> https rewrite).
  bool contains(String uri) {
    final String normalized = normalizeJsonSchemaId(uri);
    final String requestUrl = _schemaRequestUrl(normalized);
    return _loaded.containsKey(normalized) || _loaded.containsKey(requestUrl);
  }

  /// Registers the inline-schema associations in [schemas] as handles (upstream
  /// `setSchemaContributions` / `registerExternalSchema` calling
  /// `addSchemaHandle(id, schema)`): every association with a non-null
  /// [JsonSchemaAssociation.schema] has an unresolved schema immediately, so
  /// even an association never matched by a document is a handle that
  /// [resetSchema] clears (and reports `true` for).
  ///
  /// Called by `JsonLanguageService` when it is constructed and by
  /// [JsonSchemaResolver.resolveAsync] for every call's association list.
  /// Idempotent per [clear]: an id registered before stays registered after
  /// [resetSchema] cleared its inline content (upstream keeps the handle in
  /// `schemasById` with `unresolvedSchema = undefined`).
  void registerInlineSchemaAssociations(
    Iterable<JsonSchemaAssociation> schemas,
  ) {
    for (final JsonSchemaAssociation association in schemas) {
      if (association.schema == null) continue;
      final String id = normalizeJsonSchemaId(association.uri);
      if (_registeredInlineHandles.add(id)) {
        _inlineHandles.add(id);
      }
    }
  }

  /// Whether the inline association handle identified by the *already
  /// normalized* [normalizedUri] still has its inline content.
  bool _isInlineHandleActive(String normalizedUri) =>
      _inlineHandles.contains(normalizedUri);

  /// The bundled draft meta-schema body registered for [uri], or `null` when
  /// the id is not a bundled contribution (or its handle was cleared by
  /// [resetSchema] and not yet restored by [clear]).
  ///
  /// Mirrors upstream `JSONSchemaService.schemasById[id]` holding the
  /// `setSchemaContributions` handle with its `unresolvedSchema` present:
  /// the body is local content, never a host load. [uri] may carry the
  /// trailing `#` or be the normalized handle id.
  Map<String, Object?>? bundledContributionSchema(String uri) {
    final String normalized = normalizeJsonSchemaId(uri);
    if (!_inlineHandles.contains(normalized)) return null;
    return bundledJsonSchemaBody(normalized);
  }

  void _resetInlineHandlesToContributions() {
    _inlineHandles
      ..clear()
      ..addAll(_contributionSchemaIds);
    _registeredInlineHandles
      ..clear()
      ..addAll(_contributionSchemaIds);
  }

  /// Clears every cached load, dependency edge and inline-handle registration
  /// state (upstream `clearExternalSchemas`-style reset). Configured inline
  /// associations become available again when they are registered by the next
  /// [registerInlineSchemaAssociations] call.
  void clear() {
    _loaded.clear();
    _dependencies.clear();
    _dependents.clear();
    // Upstream `clearExternalSchemas` restores the contribution handles.
    _resetInlineHandlesToContributions();
  }

  /// Drops the handle for [uri] and every handle that depends on it
  /// (transitively), returning whether any handle with content was cleared.
  ///
  /// Mirrors upstream `JSONSchemaService.onResourceChange(uri)` /
  /// `resetSchema(uri)`: the dependency graph is filled from each external
  /// link's `parentHandle -> target` edge. For example, with `A -> B -> C`,
  /// resetting `B` drops `A` and `B` (so both are requested again) and keeps
  /// `C` cached, while resetting `C` drops all three.
  ///
  /// Both loaded handles and inline association handles have content in
  /// upstream's `SchemaHandle` (`unresolvedSchema`), so clearing either
  /// returns `true`; clearing an unknown URI, a registered association that
  /// was never loaded and has no inline content, or an already-cleared handle
  /// returns `false`. Clearing an inline handle drops its inline content
  /// (its dependencies are dropped too), so the next `resolveAsync` loads the
  /// URI from the host like upstream.
  bool resetSchema(String uri) {
    final String normalized = normalizeJsonSchemaId(uri);
    bool removed = false;
    final List<String> toWalk = <String>[normalized];
    final Set<String> seen = <String>{};
    while (toWalk.isNotEmpty) {
      final String key = toWalk.removeLast();
      if (!seen.add(key)) continue;
      if (_loaded.remove(key) != null) removed = true;
      if (_loaded.remove(_schemaRequestUrl(key)) != null) removed = true;
      if (_inlineHandles.remove(key)) removed = true;
      // Upstream `clearSchema()` drops the cleared handle's own dependencies.
      final Set<String>? targets = _dependencies.remove(key);
      if (targets != null) {
        for (final String target in targets) {
          final Set<String>? parents = _dependents[target];
          parents?.remove(key);
          if (parents != null && parents.isEmpty) _dependents.remove(target);
        }
      }
      // Every handle that directly depends on [key] (and, transitively, the
      // handles depending on those) is cleared and walked next.
      final Set<String>? parents = _dependents.remove(key);
      if (parents != null) {
        for (final String parent in parents) {
          _dependencies[parent]?.remove(key);
          toWalk.add(parent);
        }
      }
    }
    return removed;
  }

  /// Records one direct external-link dependency (`parent` references
  /// `target`), mirroring upstream `parentHandle.dependencies.add(uri)`.
  ///
  /// Both arguments are canonical handle ids already (the parent handle's
  /// normalized URI and the normalized target URI), so they are stored as-is:
  /// normalizing again would decode a canonical `%XX` a second time (e.g. a
  /// relative `./Schema%20A.json` reference canonicalizes to a key containing
  /// `%20`), unlike upstream.
  void _recordDependency(String parentUri, String targetUri) {
    _dependencies.putIfAbsent(parentUri, () => <String>{}).add(targetUri);
    _dependents.putIfAbsent(targetUri, () => <String>{}).add(parentUri);
  }
}

/// One loaded (or inline) `fileMatch` branch root for [JsonSchemaResolver.resolveAsync].
class _FileMatchBranchLoad {
  const _FileMatchBranchLoad(this.schema, this.schemaUri, this.loadErrors);

  final Map<String, Object?>? schema;
  final String schemaUri;
  final List<String> loadErrors;
}

/// Resolves the local schemas associated with a document.
class JsonSchemaResolver {
  const JsonSchemaResolver._();

  /// Upstream `getSchemaForResource(document.uri, doc)` without a schema
  /// request service.
  ///
  /// A root `$schema` string takes precedence: relative values are resolved
  /// against [uri] with [resolveJsonSchemaRelativePath] (the worker/server
  /// `workspaceContext.resolveRelativePath`), then the last association with
  /// the matching normalized id is used (with its inline `schema` when
  /// present). When no inline content is available no `fileMatch` associations
  /// are consulted; [JsonSchemaResolution.schemas] is empty,
  /// [JsonSchemaResolution.hasDollarSchema] is true and
  /// [JsonSchemaResolution.resolveErrors] carries the upstream "Unable to load
  /// schema ... No schema request service available" error.
  ///
  /// Without `$schema`, `fileMatch` patterns are matched against [uri] (when
  /// given). A matched association without inline content produces the same
  /// no-service load error: raw for a single association, wrapped as upstream's
  /// `Problems loading reference '<uri>': ...` when the combined schema has
  /// several branches (combined refs resolve in reverse order, like upstream's
  /// LIFO traversal).
  ///
  /// The returned [JsonSchemaResolution.schemas] are resolved copies with
  /// `$ref`s dereferenced through [JsonSchemaRefResolver] (local JSON
  /// pointers/anchors, chained and recursive references, and external
  /// absolute/relative references to schemas in [schemas]). [uri] is
  /// *not* used as the base for relative external `$ref`s: upstream resolves
  /// those against the *schema's* registered handle URI (the association
  /// `uri`), which this port mirrors. Input schema maps are not mutated.
  ///
  /// This synchronous entry point cannot await a host callback; use
  /// [resolveAsync] for remote/relative loading through
  /// [JsonSchemaRequestService].
  static JsonSchemaResolution resolve({
    required JsonDocument document,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
  }) {
    final String? rawSchemaId = _rootDollarSchema(document);

    // Upstream checks `if (schemeId)` (truthy): an empty `$schema` string is
    // ignored and falls back to `fileMatch` associations.
    if (rawSchemaId != null && rawSchemaId.isNotEmpty) {
      String schemaId = rawSchemaId;
      if (uri != null && !jsonSchemaHasScheme(schemaId)) {
        schemaId = resolveJsonSchemaRelativePath(schemaId, uri);
      }
      final String normalizedId = normalizeJsonSchemaId(schemaId);
      final JsonSchemaAssociation? association = _lastAssociationForId(
        normalizedId,
        schemas,
      );
      if (association != null && association.schema != null) {
        return _resolveInline(
          <JsonSchemaAssociation>[association],
          schemas,
          hasDollarSchema: true,
        );
      }
      // Bundled draft-04/draft-07 contribution handle (`configuration.js`
      // `schemaContributions.schemas`): the body is already present in
      // upstream's `schemasById`, so `getResolvedSchema()` resolves it
      // locally without `loadSchema`. A configured inline association for the
      // same id was handled above and takes precedence (upstream
      // `registerExternalSchema` replaces the contribution handle).
      final Map<String, Object?>? bundled = bundledJsonSchemaBody(normalizedId);
      if (bundled != null) {
        return _resolveInline(
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(uri: normalizedId, schema: bundled),
          ],
          schemas,
          hasDollarSchema: true,
        );
      }
      // Upstream `getOrAddSchemaHandle(id).getResolvedSchema()` resolves to an
      // empty schema with `loadSchema`'s error, which JSONValidation reports at
      // the `$schema` value (or root start) as SchemaResolveError.
      return JsonSchemaResolution(
        schemas: const <Map<String, Object?>>[],
        hasDollarSchema: true,
        resolveErrors: <String>[_schemaRequestUnavailable(normalizedId)],
      );
    }

    if (uri == null) {
      return const JsonSchemaResolution(
        schemas: <Map<String, Object?>>[],
        hasDollarSchema: false,
      );
    }
    final List<String> schemaIds = _associatedSchemaIds(uri, schemas);
    if (schemaIds.isEmpty) {
      return const JsonSchemaResolution(
        schemas: <Map<String, Object?>>[],
        hasDollarSchema: false,
      );
    }
    final List<Map<String, Object?>?> resolvedById =
        List<Map<String, Object?>?>.filled(schemaIds.length, null);
    final List<String> errors = <String>[];
    final Set<String> unsupportedFeatures = <String>{};
    // Upstream combines several fileMatch schemas with
    // `{allOf: [{$ref: id1}, ...]}` and `traverseNodes` resolves the array's
    // refs last-first (LIFO); resolve in the same order so the first reported
    // error matches upstream when several branches fail.
    for (int i = schemaIds.length - 1; i >= 0; i--) {
      final String id = schemaIds[i];
      final JsonSchemaAssociation? association = _lastAssociationForId(
        id,
        schemas,
      );
      final Map<String, Object?>? inlineSchema = association?.schema;
      // A matched fileMatch association without inline content still resolves
      // a bundled contribution id from the contribution handle (upstream
      // `getOrAddSchemaHandle(id)` returns the `setSchemaContributions` handle
      // already in `schemasById`, no host load).
      final Map<String, Object?>? content =
          inlineSchema ?? bundledJsonSchemaBody(id);
      if (content != null) {
        final String schemaUri = association?.uri ?? id;
        // A single fileMatch schema is resolved as the root (draft-03 is
        // rejected); several branches are merged into upstream's synthetic
        // `{allOf: [...]}` root, whose own `$schema` is unset, so a draft-03
        // branch is not rejected there.
        final JsonSchemaRefResolution result = schemaIds.length == 1
            ? _resolveRootSchemaRefs(schemaUri, content, schemas)
            : _resolveSchemaRefs(schemaUri, content, schemas);
        resolvedById[i] = result.schema;
        errors.addAll(result.errors);
        unsupportedFeatures.addAll(result.unsupportedFeatures);
      } else {
        final String loadError = _schemaRequestUnavailable(id);
        if (schemaIds.length == 1) {
          errors.add(loadError);
        } else {
          errors.add("Problems loading reference '$id': $loadError");
        }
      }
    }
    return JsonSchemaResolution(
      schemas: <Map<String, Object?>>[
        for (final Map<String, Object?>? schema in resolvedById) ?schema,
      ],
      hasDollarSchema: false,
      hasAssociatedSchema: true,
      resolveErrors: errors.isEmpty ? const <String>[] : errors,
      resolveWarnings: _warningsFor(unsupportedFeatures),
    );
  }

  /// Upstream `getSchemaForResource(document.uri, doc)` with a host schema
  /// request service.
  ///
  /// Same selection rules as [resolve], plus:
  ///   * a root `$schema` value without a scheme is resolved against [uri]
  ///     with [relativePathResolver] (default [resolveJsonSchemaRelativePath])
  ///     before the inline-association lookup and before the request;
  ///   * a root `$schema` without inline association content, and a matched
  ///     `fileMatch` association whose `schema` is `null`, are loaded through
  ///     [requestService] unless a cached load for the requested URI exists in
  ///     [cache] (default: a fresh cache for this call; `JsonLanguageService`
  ///     supplies its per-service cache);
  ///   * `loadSchema` semantics mirror upstream: `http://json-schema.org/`
  ///     requests use https; `null`/empty content reports
  ///     `No content.`; a thrown error is formatted like upstream's rejection
  ///     handler; a UTF-8 BOM reports the upstream BOM error (and parsing
  ///     continues on the trimmed content); JSON parse errors report the first
  ///     `jsonc-parser`-compatible offset;
  ///   * failed loads and parse errors are cached per requested URI too, so a
  ///     repeated call does not invoke the host again until `resetSchema`;
  ///   * external `$ref`s inside any loaded or inline schema are resolved
  ///     transitively through [JsonSchemaRefResolver.resolveAsync]: remote
  ///     targets use their loaded/registered absolute URI as the base for
  ///     their own relative `$ref`s (not the document URI and not `$id`, which
  ///     is anchor-only like upstream 5.3.11), nested remotes share the same
  ///     [cache] and request order, failed targets are wrapped as upstream
  ///     `Problems loading reference '...': ...`, and cycles terminate;
  ///   * each resolved external link records a dependency in [cache], so
  ///     [JsonSchemaCache.resetSchema] removes the URI and all cached schemas
  ///     that transitively reference it.
  ///
  /// With `requestService == null` root/fileMatch loading matches [resolve];
  /// inline schemas' external `$ref`s still resolve to upstream's wrapped
  /// no-request-service error. Errors are ordered like upstream: load/parse
  /// errors before `$ref` resolution errors, and combined `fileMatch` branches
  /// in LIFO resolution order.
  static Future<JsonSchemaResolution> resolveAsync({
    required JsonDocument document,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    JsonSchemaRequestService? requestService,
    JsonSchemaRelativePathResolver? relativePathResolver,
    JsonSchemaCache? cache,
  }) async {
    final JsonSchemaRelativePathResolver resolvePath =
        relativePathResolver ?? resolveJsonSchemaRelativePath;
    final JsonSchemaCache effectiveCache = cache ?? JsonSchemaCache();
    // Every inline association is a registered handle, whether or not this
    // document matches it (upstream `registerExternalSchema` runs at
    // configuration time). Idempotent, so a handle cleared by `resetSchema`
    // is not re-activated.
    effectiveCache.registerInlineSchemaAssociations(schemas);
    final String? rawSchemaId = _rootDollarSchema(document);

    if (rawSchemaId != null && rawSchemaId.isNotEmpty) {
      String schemaId = rawSchemaId;
      if (uri != null && !jsonSchemaHasScheme(schemaId)) {
        schemaId = resolvePath(schemaId, uri);
      }
      final String normalizedId = normalizeJsonSchemaId(schemaId);
      final JsonSchemaAssociation? association = _lastAssociationForId(
        normalizedId,
        schemas,
      );
      if (association != null &&
          association.schema != null &&
          effectiveCache._isInlineHandleActive(normalizedId)) {
        return _resolveInlineAsync(
          <JsonSchemaAssociation>[association],
          schemas,
          hasDollarSchema: true,
          requestService: requestService,
          cache: effectiveCache,
          relativePathResolver: resolvePath,
        );
      }
      // Bundled draft-04/draft-07 contribution body: local content in
      // upstream's `schemasById`, so no host request is made. A cleared
      // contribution handle (`resetSchema`) returns `null` here and falls
      // through to `loadSchema` / the no-service error, like upstream
      // `clearSchema()` leaving `unresolvedSchema` undefined.
      final Map<String, Object?>? bundled = effectiveCache
          .bundledContributionSchema(normalizedId);
      if (bundled != null) {
        return _resolveInlineAsync(
          <JsonSchemaAssociation>[
            JsonSchemaAssociation(uri: normalizedId, schema: bundled),
          ],
          schemas,
          hasDollarSchema: true,
          requestService: requestService,
          cache: effectiveCache,
          relativePathResolver: resolvePath,
        );
      }
      if (requestService == null) {
        return JsonSchemaResolution(
          schemas: const <Map<String, Object?>>[],
          hasDollarSchema: true,
          resolveErrors: <String>[_schemaRequestUnavailable(normalizedId)],
        );
      }
      final _JsonSchemaLoadResult loaded = await _loadJsonSchema(
        normalizedId,
        requestService,
        effectiveCache,
      );
      if (loaded.schema == null) {
        return JsonSchemaResolution(
          schemas: const <Map<String, Object?>>[],
          hasDollarSchema: true,
          resolveErrors: loaded.errors,
        );
      }
      // Upstream `resolveSchemaContent` checks draft-03 before resolving refs
      // and returns only this error (dropping any load/parse error recorded
      // before resolution).
      if (_isDraft03JsonSchema(loaded.schema!)) {
        return const JsonSchemaResolution(
          schemas: <Map<String, Object?>>[<String, Object?>{}],
          hasDollarSchema: true,
          resolveErrors: <String>[_draft03UnsupportedError],
        );
      }
      final JsonSchemaRefResolution result = await _resolveSchemaRefsAsync(
        // Pass the pre-normalization id: the ref resolver normalizes its root
        // URI exactly once (`normalizeId` is not idempotent for canonical
        // keys containing `%XX`, e.g. from `%25` escapes or relative paths).
        schemaId,
        loaded.schema!,
        schemas,
        requestService: requestService,
        cache: effectiveCache,
        relativePathResolver: resolvePath,
        rootErrors: loaded.errors,
      );
      return JsonSchemaResolution(
        schemas: <Map<String, Object?>>[result.schema],
        hasDollarSchema: true,
        resolveErrors: <String>[...loaded.errors, ...result.errors],
        resolveWarnings: _warningsFor(result.unsupportedFeatures),
      );
    }

    if (uri == null) {
      return const JsonSchemaResolution(
        schemas: <Map<String, Object?>>[],
        hasDollarSchema: false,
      );
    }
    final List<String> schemaIds = _associatedSchemaIds(uri, schemas);
    if (schemaIds.isEmpty) {
      return const JsonSchemaResolution(
        schemas: <Map<String, Object?>>[],
        hasDollarSchema: false,
      );
    }
    final List<Map<String, Object?>?> resolvedById =
        List<Map<String, Object?>?>.filled(schemaIds.length, null);
    final List<String> errors = <String>[];
    final Set<String> unsupportedFeatures = <String>{};
    // First load every branch root in upstream LIFO traversal order. Upstream
    // `createCombinedSchema` creates handles for all branches and its
    // `{allOf: [...]}` traversal starts every branch load before nested refs
    // are followed; loading all roots before resolving any preserves the
    // request order when branches have transitive remotes.
    final List<_FileMatchBranchLoad> branches =
        List<_FileMatchBranchLoad>.filled(
          schemaIds.length,
          const _FileMatchBranchLoad(null, '', <String>[]),
        );
    for (int i = schemaIds.length - 1; i >= 0; i--) {
      final String id = schemaIds[i];
      final JsonSchemaAssociation? association = _lastAssociationForId(
        id,
        schemas,
      );
      // A cleared inline handle has lost its content (upstream
      // `clearSchema()` sets `unresolvedSchema = undefined`), so the branch
      // loads the URI from the host instead of using the association schema.
      final bool inlineActive =
          association != null &&
          association.schema != null &&
          effectiveCache._isInlineHandleActive(id);
      Map<String, Object?>? schema = inlineActive ? association.schema : null;
      String schemaUri = association?.uri ?? id;
      List<String> loadErrors = const <String>[];
      if (schema == null) {
        // A matched association without inline content for a bundled
        // contribution id resolves the contribution handle in upstream
        // `schemasById` (`getOrAddSchemaHandle(id)`), no host load. If the
        // contribution handle was cleared, fall through to `loadSchema`.
        final Map<String, Object?>? bundled = effectiveCache
            .bundledContributionSchema(id);
        if (bundled != null) {
          schema = bundled;
          schemaUri = id;
        } else if (requestService == null) {
          loadErrors = <String>[_schemaRequestUnavailable(id)];
        } else {
          final _JsonSchemaLoadResult loaded = await _loadJsonSchema(
            id,
            requestService,
            effectiveCache,
          );
          schema = loaded.schema;
          loadErrors = loaded.errors;
        }
      }
      branches[i] = _FileMatchBranchLoad(schema, schemaUri, loadErrors);
    }
    // Then resolve combined fileMatch branches in upstream LIFO traversal order.
    for (int i = schemaIds.length - 1; i >= 0; i--) {
      final String id = schemaIds[i];
      final _FileMatchBranchLoad branch = branches[i];
      final Map<String, Object?>? schema = branch.schema;
      final String schemaUri = branch.schemaUri;
      final List<String> loadErrors = branch.loadErrors;
      // A single schema root whose own `$schema` is draft-03 is rejected by
      // upstream `resolveSchemaContent` before any refs are resolved; only the
      // draft-03 error is kept (load/parse errors recorded by `loadSchema` are
      // dropped by that early return). Combined branches keep upstream's
      // synthetic root behavior instead.
      if (schemaIds.length == 1 &&
          schema != null &&
          _isDraft03JsonSchema(schema)) {
        resolvedById[i] = <String, Object?>{};
        errors.add(_draft03UnsupportedError);
        continue;
      }
      if (loadErrors.isNotEmpty) {
        if (schemaIds.length == 1) {
          errors.addAll(loadErrors);
        } else {
          // Upstream `resolveExternalLink` wraps only the referenced schema's
          // first unresolved error for a combined `$ref` branch.
          errors.add("Problems loading reference '$id': ${loadErrors.first}");
        }
      }
      if (schema != null) {
        final JsonSchemaRefResolution result = await _resolveSchemaRefsAsync(
          schemaUri,
          schema,
          schemas,
          requestService: requestService,
          cache: effectiveCache,
          relativePathResolver: resolvePath,
          rootErrors: loadErrors,
        );
        resolvedById[i] = result.schema;
        errors.addAll(result.errors);
        unsupportedFeatures.addAll(result.unsupportedFeatures);
      }
    }
    return JsonSchemaResolution(
      schemas: <Map<String, Object?>>[
        for (final Map<String, Object?>? schema in resolvedById) ?schema,
      ],
      hasDollarSchema: false,
      hasAssociatedSchema: true,
      resolveErrors: errors.isEmpty ? const <String>[] : errors,
      resolveWarnings: _warningsFor(unsupportedFeatures),
    );
  }

  /// Dereferences `$ref`s in every matched schema with the full association
  /// list as the local registry (so a schema may reference another registered
  /// schema, e.g. a relative `./shared.json#/...`). Mirrors upstream
  /// `getResolvedSchema()` running `resolveSchemaContent` before matching.
  static JsonSchemaResolution _resolveInline(
    List<JsonSchemaAssociation> matched,
    List<JsonSchemaAssociation> registry, {
    required bool hasDollarSchema,
    bool hasAssociatedSchema = false,
    JsonSchemaRelativePathResolver? relativePathResolver,
  }) {
    final List<Map<String, Object?>> resolved = <Map<String, Object?>>[];
    final List<String> errors = <String>[];
    final Set<String> unsupportedFeatures = <String>{};
    for (final JsonSchemaAssociation association in matched) {
      final Map<String, Object?>? schema = association.schema;
      if (schema == null) continue;
      final JsonSchemaRefResolution result = _resolveRootSchemaRefs(
        association.uri,
        schema,
        registry,
        relativePathResolver: relativePathResolver,
      );
      resolved.add(result.schema);
      errors.addAll(result.errors);
      unsupportedFeatures.addAll(result.unsupportedFeatures);
    }
    return JsonSchemaResolution(
      schemas: resolved,
      hasDollarSchema: hasDollarSchema,
      hasAssociatedSchema: hasAssociatedSchema,
      resolveErrors: errors.isEmpty ? const <String>[] : errors,
      resolveWarnings: _warningsFor(unsupportedFeatures),
    );
  }

  /// Async [resolveInline]: same matched-association selection, but each root
  /// is resolved through [JsonSchemaRefResolver.resolveAsync] so external
  /// `$ref`s (including transitive remotes) are loaded. A root association
  /// whose own `$schema` is draft-03 is still rejected like
  /// [resolveRootSchemaRefs].
  static Future<JsonSchemaResolution> _resolveInlineAsync(
    List<JsonSchemaAssociation> matched,
    List<JsonSchemaAssociation> registry, {
    required bool hasDollarSchema,
    required JsonSchemaRequestService? requestService,
    required JsonSchemaCache cache,
    bool hasAssociatedSchema = false,
    JsonSchemaRelativePathResolver? relativePathResolver,
  }) async {
    final List<Map<String, Object?>> resolved = <Map<String, Object?>>[];
    final List<String> errors = <String>[];
    final Set<String> unsupportedFeatures = <String>{};
    for (final JsonSchemaAssociation association in matched) {
      final Map<String, Object?>? schema = association.schema;
      if (schema == null) continue;
      final JsonSchemaRefResolution result;
      if (_isDraft03JsonSchema(schema)) {
        result = const JsonSchemaRefResolution(
          schema: <String, Object?>{},
          errors: <String>[_draft03UnsupportedError],
        );
      } else {
        result = await _resolveSchemaRefsAsync(
          association.uri,
          schema,
          registry,
          requestService: requestService,
          cache: cache,
          relativePathResolver: relativePathResolver,
        );
      }
      resolved.add(result.schema);
      errors.addAll(result.errors);
      unsupportedFeatures.addAll(result.unsupportedFeatures);
    }
    return JsonSchemaResolution(
      schemas: resolved,
      hasDollarSchema: hasDollarSchema,
      hasAssociatedSchema: hasAssociatedSchema,
      resolveErrors: errors.isEmpty ? const <String>[] : errors,
      resolveWarnings: _warningsFor(unsupportedFeatures),
    );
  }

  /// Upstream `resolveSchemaContent` for one schema root: rejects draft-03
  /// schemas before any `$ref` resolution (returning an empty `{}` schema and
  /// the upstream error) and otherwise dereferences the root. Combined
  /// `fileMatch` branches do not go through this entry point; upstream merges
  /// them into a synthetic root so their own `$schema` never triggers the
  /// draft-03 rejection.
  static JsonSchemaRefResolution _resolveRootSchemaRefs(
    String schemaUri,
    Map<String, Object?> schema,
    List<JsonSchemaAssociation> registry, {
    JsonSchemaRelativePathResolver? relativePathResolver,
  }) {
    if (_isDraft03JsonSchema(schema)) {
      return const JsonSchemaRefResolution(
        schema: <String, Object?>{},
        errors: <String>[_draft03UnsupportedError],
      );
    }
    return _resolveSchemaRefs(
      schemaUri,
      schema,
      registry,
      relativePathResolver: relativePathResolver,
    );
  }

  /// Dereferences `$ref`s in one schema with the association list as local
  /// registry and [JsonSchemaRelativePathResolver] (or the default).
  static JsonSchemaRefResolution _resolveSchemaRefs(
    String schemaUri,
    Map<String, Object?> schema,
    List<JsonSchemaAssociation> registry, {
    JsonSchemaRelativePathResolver? relativePathResolver,
  }) {
    final List<JsonSchemaSource> sources = <JsonSchemaSource>[
      for (final JsonSchemaAssociation association in registry)
        JsonSchemaSource(uri: association.uri, schema: association.schema),
      // Bundled draft contribution handles live in upstream `schemasById`
      // alongside configured schemas, so a `$ref` to one resolves locally.
      // Association sources come first: a configured inline schema for the
      // same id overrides the contribution body (upstream
      // `registerExternalSchema` replaces the handle).
      for (final String id in bundledJsonSchemaIds)
        JsonSchemaSource(uri: id, schema: bundledJsonSchemaBody(id)),
    ];
    return JsonSchemaRefResolver.resolve(
      schema,
      schemaUri: schemaUri,
      registry: sources,
      relativePathResolver: relativePathResolver,
    );
  }

  /// Loops for the async `$ref` resolver: an association with inline content
  /// is a locally registered handle (no request); anything else goes through
  /// the host request service and the per-service [JsonSchemaCache] (so
  /// transitive targets share the load cache and failures are cached too).
  /// Without a request service the loader returns upstream's "No schema
  /// request service available" load error, which the resolver wraps like a
  /// fetched schema's errors.
  static JsonSchemaRefLoadService _refLoadService(
    JsonSchemaRequestService? requestService,
    JsonSchemaCache cache,
  ) {
    return (String uri) async {
      // A `$ref` to a bundled contribution id resolves the contribution handle
      // already in upstream `schemasById` (`getOrAddSchemaHandle`), no host
      // request. A cleared handle falls through to the request service / the
      // no-service error.
      final Map<String, Object?>? bundled = cache.bundledContributionSchema(
        uri,
      );
      if (bundled != null) {
        return JsonSchemaRefLoad(schema: bundled);
      }
      if (requestService == null) {
        return JsonSchemaRefLoad(
          schema: null,
          errors: <String>[_schemaRequestUnavailable(uri)],
        );
      }
      final _JsonSchemaLoadResult loaded = await _loadJsonSchema(
        uri,
        requestService,
        cache,
      );
      return JsonSchemaRefLoad(schema: loaded.schema, errors: loaded.errors);
    };
  }

  /// Async [resolveSchemaRefs] for transitive remote `$ref` loading.
  static Future<JsonSchemaRefResolution> _resolveSchemaRefsAsync(
    String schemaUri,
    Map<String, Object?> schema,
    List<JsonSchemaAssociation> registry, {
    required JsonSchemaRequestService? requestService,
    required JsonSchemaCache cache,
    JsonSchemaRelativePathResolver? relativePathResolver,
    List<String> rootErrors = const <String>[],
  }) {
    final List<JsonSchemaSource> sources = <JsonSchemaSource>[
      for (final JsonSchemaAssociation association in registry)
        // A cleared inline handle no longer has content in upstream
        // `schemasById`: an external `$ref` to it goes through
        // `getOrAddSchemaHandle` → `getUnresolvedSchema` → `loadSchema`, so
        // omit it from the local registry and let the async loader fetch it.
        if (association.schema == null ||
            cache._isInlineHandleActive(normalizeJsonSchemaId(association.uri)))
          JsonSchemaSource(uri: association.uri, schema: association.schema),
      // Bundled draft contribution handles still carrying content (an
      // association for the same id above takes precedence; a cleared
      // contribution is omitted so its `$ref` loads from the host).
      for (final String id in bundledJsonSchemaIds)
        if (cache._isInlineHandleActive(id))
          JsonSchemaSource(uri: id, schema: bundledJsonSchemaBody(id)),
    ];
    return JsonSchemaRefResolver.resolveAsync(
      schema,
      schemaUri: schemaUri,
      registry: sources,
      relativePathResolver: relativePathResolver,
      loadSchema: _refLoadService(requestService, cache),
      onDependency: cache._recordDependency,
      rootErrors: rootErrors,
    );
  }

  /// Schema ids of the `fileMatch` associations matching [uri], deduplicated in
  /// association order (upstream `getAssociatedSchemas`). Associations whose
  /// `schema` is `null` are included: upstream registers a handle for them and
  /// tries to load their content.
  static List<String> _associatedSchemaIds(
    String uri,
    List<JsonSchemaAssociation> schemas,
  ) {
    final String normalizedResource = _normalizeResource(uri);
    final List<String> ids = <String>[];
    for (final JsonSchemaAssociation association in schemas) {
      if (association.fileMatch.isEmpty) continue;
      if (!_matchesAny(association.fileMatch, normalizedResource)) continue;
      final String id = normalizeJsonSchemaId(association.uri);
      // Upstream normalizes association URIs once at registration; even an
      // empty URI becomes the `file:///` handle (and no id is special-cased as
      // "empty" after `normalizeId`).
      if (ids.contains(id)) continue;
      ids.add(id);
    }
    return ids;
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

    for (final String id in bundledJsonSchemaIds) {
      add(id);
    }
    for (final JsonSchemaAssociation association in schemas) {
      final String id = association.uri.trim();
      if (id.startsWith('http://') || id.startsWith('https://')) {
        add(id);
      }
    }
    return ids;
  }

  static String _normalizeResource(String uri) {
    return normalizeJsonSchemaResourceForMatching(uri);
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

// ---------------------------------------------------------------------------
// Schema request / load helpers (upstream `JSONSchemaService.loadSchema`,
// `getSchemaFromProperty`, `toDisplayString`, `normalizeId`; jsonc-parser's
// `parse` error offsets).
// ---------------------------------------------------------------------------

/// Result of one host schema request: the parsed schema (deep-copied by the
/// `$ref` resolver) and upstream-shaped load/parse errors. [schema] is `null`
/// when the content could not be obtained (no service, no content, throw), so
/// callers keep the port's "resolved but empty" representation (`schemas: []`
/// plus errors); with parse/BOM errors the partially parsed schema is kept,
/// matching upstream's use of the partial `Json.parse` result.
class _JsonSchemaLoadResult {
  const _JsonSchemaLoadResult({required this.schema, required this.errors});

  final Map<String, Object?>? schema;
  final List<String> errors;
}

/// Root-level string `$schema` value (upstream `getSchemaFromProperty`).
String? _rootDollarSchema(JsonDocument document) {
  final JsonNode? root = document.root;
  if (root == null || root.type != JsonNodeType.object) return null;
  for (final JsonNode property in root.properties) {
    if (property.keyNode?.value == r'$schema' &&
        property.valueNode?.type == JsonNodeType.string) {
      return property.valueNode!.value as String?;
    }
  }
  return null;
}

/// Last association registered for [normalizedId] (upstream `schemasById` is
/// keyed by normalized id, so a later registration overwrites the handle).
JsonSchemaAssociation? _lastAssociationForId(
  String normalizedId,
  List<JsonSchemaAssociation> schemas,
) {
  for (int i = schemas.length - 1; i >= 0; i--) {
    final JsonSchemaAssociation association = schemas[i];
    if (normalizeJsonSchemaId(association.uri) == normalizedId) {
      return association;
    }
  }
  return null;
}

/// Upstream `loadSchema`'s no-request-service error with `toDisplayString`.
String _schemaRequestUnavailable(String uri) {
  return "Unable to load schema from '${jsonSchemaDisplayUri(uri)}'. "
      'No schema request service available';
}

/// The URL actually sent to the host callback: normalized id, with upstream's
/// `http://json-schema.org/` -> https rewrite (`jsonSchemaService.js:280-282`).
String _schemaRequestUrl(String normalizedUri) {
  // [normalizedUri] is already a canonical handle id (`normalizeJsonSchemaId`);
  // upstream `loadSchema(url)` receives the normalized handle URI and only
  // applies the rewrite. Normalizing again would decode a canonical `%XX` a
  // second time, unlike upstream.
  if (normalizedUri.startsWith('http://json-schema.org/')) {
    return 'https${normalizedUri.substring(4)}';
  }
  return normalizedUri;
}

/// Upstream `JSONSchemaService.loadSchema(url)`.
///
/// The cached entry is keyed by the final request URL and stores failures too,
/// like upstream's `SchemaHandle.unresolvedSchema` promise. A synchronous throw
/// from the host callback is handled like a rejected promise (upstream would
/// throw synchronously; treating it as a load failure is the port's documented
/// robustness deviation).
Future<_JsonSchemaLoadResult> _loadJsonSchema(
  String requestedUri,
  JsonSchemaRequestService requestService,
  JsonSchemaCache cache,
) async {
  final String requestUrl = _schemaRequestUrl(requestedUri);
  final _JsonSchemaLoadResult? cached = cache._loaded[requestUrl];
  if (cached != null) return cached;
  final String display = jsonSchemaDisplayUri(requestUrl);
  _JsonSchemaLoadResult result;
  try {
    final String? content = await requestService(requestUrl);
    if (content == null || content.isEmpty) {
      result = _JsonSchemaLoadResult(
        schema: null,
        errors: <String>["Unable to load schema from '$display': No content."],
      );
    } else {
      result = _parseLoadedJsonSchema(content, display);
    }
  } catch (error) {
    final String message = jsonSchemaRequestErrorText(error);
    result = _JsonSchemaLoadResult(
      schema: null,
      errors: <String>["Unable to load schema from '$display': $message."],
    );
  }
  cache._loaded[requestUrl] = result;
  return result;
}

/// Parses one fetched schema body like `jsonc-parser`'s `parse(content,
/// jsonErrors)` does in upstream `loadSchema`:
///   * a leading UTF-8 BOM adds upstream's BOM error and is trimmed before
///     parsing;
///   * the first JSONC parse error (ignoring duplicate keys, which
///     `jsonc-parser.parse` does not report) adds
///     `Unable to parse content from '…': Parse error at offset N.` using a
///     `jsonc-parser`-compatible offset;
///   * the parsed value is used as the schema even when errors exist (upstream
///     keeps the partial parse result); non-object roots become `{}`.
_JsonSchemaLoadResult _parseLoadedJsonSchema(String content, String display) {
  final List<String> errors = <String>[];
  String text = content;
  if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
    errors.add(
      "Problem reading content from '$display': UTF-8 with BOM detected, "
      'only UTF 8 is allowed.',
    );
    // JS `trimStart()` removes the BOM and following whitespace.
    text = text.substring(1).trimLeft();
  }
  final JsonTextDocument textDocument = JsonTextDocument(text);
  final JsonDocument parsed = JsonParser.parse(
    textDocument,
    languageId: 'json',
    collectComments: true,
  );
  JsonDiagnostic? firstError;
  for (final JsonDiagnostic error in parsed.syntaxErrors) {
    // jsonc-parser's `parse` does not report duplicate keys (they are a
    // language-service validation warning, not a JSONC syntax error).
    if (error.code == JsonErrorCode.duplicateKey) continue;
    firstError = error;
    break;
  }
  if (firstError != null) {
    final int offset = _schemaParseErrorOffset(text, textDocument, firstError);
    errors.add(
      "Unable to parse content from '$display': Parse error at offset $offset.",
    );
  }
  final Object? value = parsed.root?.getNodeValue();
  return _JsonSchemaLoadResult(
    schema: mapOfJsonSchema(value) ?? <String, Object?>{},
    errors: errors,
  );
}

/// `jsonc-parser.parse` reports some errors at a different offset than the
/// port's `jsonParser`-shaped syntax diagnostics (which mirror the language
/// service's `JSONDocument` parser):
///   * a trailing comma error points at the closing bracket after the comma;
///   * a property expected after a trailing comma at EOF, or a missing closing
///     bracket at EOF, points at `text.length`.
/// Other error kinds already share `jsonc-parser` offsets.
int _schemaParseErrorOffset(
  String text,
  JsonTextDocument document,
  JsonDiagnostic error,
) {
  final int offset = document.offsetAt(
    Position(error.range.startLineNumber, error.range.startColumn),
  );
  switch (error.code) {
    case JsonErrorCode.trailingComma:
      return _nextSchemaSignificantOffset(text, offset + 1);
    case JsonErrorCode.propertyExpected:
    case JsonErrorCode.commaOrCloseBraceExpected:
      final int next = _nextSchemaSignificantOffset(text, offset + 1);
      return next >= text.length ? text.length : offset;
    default:
      return offset;
  }
}

/// Offset of the next non-whitespace, non-JSONC-comment character at or after
/// [from], or `text.length`. Used to reproduce jsonc-parser's error offsets.
int _nextSchemaSignificantOffset(String text, int from) {
  int i = from;
  while (i < text.length) {
    final int ch = text.codeUnitAt(i);
    if (ch == 0x20 || ch == 0x09 || ch == 0x0A || ch == 0x0D) {
      i++;
      continue;
    }
    if (ch == 0x2F && i + 1 < text.length) {
      final int next = text.codeUnitAt(i + 1);
      if (next == 0x2F) {
        i += 2;
        while (i < text.length) {
          final int c = text.codeUnitAt(i);
          if (c == 0x0A || c == 0x0D) break;
          i++;
        }
        continue;
      }
      if (next == 0x2A) {
        i += 2;
        while (i + 1 < text.length &&
            !(text.codeUnitAt(i) == 0x2A && text.codeUnitAt(i + 1) == 0x2F)) {
          i++;
        }
        i = i + 1 < text.length ? i + 2 : text.length;
        continue;
      }
    }
    return i;
  }
  return text.length;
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

  /// Upstream `JSONSchemaService.createCombinedSchema`: several resolved
  /// schema roots become one synthetic `{allOf: [...]}` schema; a single root
  /// is returned unchanged (keeping its own `$schema` draft); none is `null`.
  ///
  /// Completion/hover pass the result to [matchingSchemas] and to schema
  /// value completion (`addSchemaValueCompletions`), matching upstream
  /// `getSchemaForResource().schema`.
  static Map<String, Object?>? combinedSchema(
    List<Map<String, Object?>> schemas,
  ) {
    return JsonSchemaValidator.combinedSchema(schemas);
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
