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
//     (code 768, before any `$ref` resolution). Several matched `fileMatch`
//     ids become upstream `createCombinedSchema`'s synthetic handle with
//     `{allOf: [{$ref: id}, ...]}` content, and that content is resolved as the
//     schema root (`resolveRefs` over the `allOf` LIFO): each branch `$ref`
//     node is replaced by the branch schema (`resolveExternalLink` deletes
//     `$ref`, merges the branch keys except root `id`/`$id`, keeps sibling
//     keys and merges a branch-root `$ref` in the branch handle's context; a
//     failed load leaves `{}` plus the wrapped
//     `Problems loading reference` error; a branch id containing `#` is split
//     by `ref.split('#', 2)`). `schemas` holds the resolved `allOf` entries and
//     consumers wrap them in the same `{allOf: [...]}` root, so combined
//     validation/matching/hover/completion see upstream's merged branch nodes.
//     The combined root's own `$schema` is unset: a draft-03 branch is not
//     rejected (its `$schema` stays in the merged branch), matching uses the
//     2020-12 default, and branch unsupported features pool into the one
//     combined warning;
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
//     default); for multi-`fileMatch` the list is the resolved combined root's
//     `allOf` entries (including `{}` for failed branch loads), so rebuilding
//     the wrapper reproduces upstream's resolved combined root exactly; a
//     single resolved root is matched unchanged and keeps its own draft.
//     Completion, hover and document colors all consume that one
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
//     dependents are cleared transitively. A failed load whose error is
//     produced without a request service is materialized as a failed handle
//     too (upstream `loadSchema` resolves an `UnresolvedSchema` holding the
//     error into `SchemaHandle.unresolvedSchema`), for root `$schema`,
//     `fileMatch` branches and external `$ref` targets: the same 768 error is
//     reported, a later `resetSchema` reports `true` once then `false`, and
//     the next async resolve reloads (from the host when one is supplied).
//     Host load failures (404/parse errors) are cached and reset-able the same
//     way, and an existing failed/successful handle is reused before
//     `loadSchema` is consulted even if the current call has no request service.
//     Several matching `fileMatch` ids also materialize upstream
//     `createCombinedSchema`'s synthetic
//     `schemaservice://combinedSchema/<encodeURIComponent(resource)>` handle
//     with `{allOf: [{$ref: id}, ...]}` content; that content is resolved as
//     the root (each branch `$ref` runs `resolveExternalLink`, recording one
//     combined-handle dependency edge per branch target — the normalized
//     `$ref` URI part). Resetting the synthetic id reports `true` once then
//     `false`, resetting a branch clears the combined handle, and resetting
//     the combined handle leaves its branches cached. The raw
//     `_combinedHandles` entry stays the unresolved `{allOf: [{$ref: id}, ...]}`
//     view returned by `combinedSchemaContent` (a port extension); resolution
//     works on a separate private working copy (upstream mutates the handle's
//     `unresolvedSchema.schema` in place, see the wave140 notes below) and the
//     returned `schemas` are the resolved `allOf` entries. Upstream keeps the
//     handle under the raw
//     synthetic id (no `normalizeId` in `createCombinedSchema`) while
//     `onResourceChange` and `$ref` normalization produce the
//     host-lowercased/decoded id, so upstream can neither reset that raw id
//     nor reach it with a `$ref` (it loads the normalized synthetic URI from
//     the host instead). The port keys the handle by the normalized synthetic
//     id (a deliberate extension): the exact synthetic id is reset-able and a
//     `$ref` naming it resolves the combined content through the handle.
//     Without a cache the synchronous `resolve` entry point resolves a
//     temporary combined content root built from the matched ids with the same
//     semantics and never materializes handles (with a cache it can reuse a
//     completed combined outcome; see the wave140 notes). Async request order
//     follows upstream's
//     LIFO promise traversal and handle-promise reaction order for combined
//     branches with nested refs (see `capture_schema_combined.mjs` and
//     `json_schema_interleaving_test.dart`): branch root requests start
//     last-first, an already-resolved handle (inline, cached or bundled)
//     queues its link continuation during traversal, and a host load's
//     continuation runs one microtask turn after the loader returns (upstream
//     `loadSchema`'s `requestService(url).then(...)` plus
//     `resolveExternalLink`'s `.then`). An earlier inline branch's nested
//     remote refs therefore start before a later remote branch's nested refs
//     (`[b root, a-nested, b-nested]`), while both-remote and both-inline
//     orders stay load-completion/traversal ordered; concurrent refs to one
//     target still share one load (`JsonSchemaCache` + in-flight dedupe).
//   * handle concurrency and reset-during-load (`capture_schema_concurrency.mjs`
//     / `json_schema_concurrency_test.dart`): `JsonSchemaCache` keeps one
//     in-flight host load per final request URL, mirroring upstream
//     `SchemaHandle.getUnresolvedSchema()` memoizing `loadSchema(uri)` in the
//     handle's `unresolvedSchema` promise. Concurrent `resolveAsync` calls,
//     resolver sessions sharing a cache, or two `JsonLanguageService`s sharing
//     their `schemaCache` await the same future and ask the host once; loads
//     start synchronously in caller order (no serialization), and once
//     complete the cached result is reused. A pending load counts as handle
//     content for `resetSchema` (upstream `clearSchema()` returns
//     `!!this.unresolvedSchema`): resetting it returns `true` once, drops the
//     pending entry and bumps a per-request-URL generation; the old completion
//     still resolves callers that already awaited it but is not stored in the
//     cache, and a retry starts a fresh request. `clear()`/`resetSchemas()`
//     invalidate pending loads the same way (`clearExternalSchemas` replaces
//     the handles). Only the reset URI and its transitive dependents are
//     invalidated; unrelated pending/cached handles stay, and independent
//     services/caches do not share loads. `JsonSchemaRefResolver.resolveAsync`
//     keeps its own per-session `_pendingAsyncHandles` for refs within one
//     resolution; cross-call dedupe is the cache-level map. A shared-cache
//     call without its own request service awaits an existing pending load
//     (per-call request services are a port extension; upstream has one
//     service-wide request service) instead of materializing a no-service
//     error.
//   * resolved-schema memoization and `cachedSchemaForResource` (wave139,
//     `capture_schema_concurrency.mjs` / `json_schema_concurrency_test.dart`):
//     `JsonSchemaCache` memoizes the fully `$ref`-resolved schema of each root
//     handle (completed in `_resolvedOutcomes`, pending in `_pendingResolved`,
//     keyed by normalized handle id) exactly like
//     `SchemaHandle.getResolvedSchema()` memoizing `resolvedSchema`: a later
//     `resolveAsync` selecting that handle (root `$schema`, single `fileMatch`,
//     bundled contribution, or the multi-`fileMatch` synthetic combined handle)
//     reuses the resolved schema/errors/warnings without re-running
//     `resolveSchemaContent` or requesting any target again, and concurrent
//     calls await the same future. `resetSchema` drops the resolved memo of the
//     handle and every transitive dependent cleared by the dependency walk and
//     bumps its generation (a late completion only reaches old awaiters);
//     `clear()`/`resetSchemas()` drops all completed/pending memos the same
//     way, and `registerInlineSchemaAssociations` drops
//     `cachedSchemaForResource` when it actually registers a new inline handle
//     (upstream `registerExternalSchema`). For non-`$schema` documents
//     `getSchemaForResource`'s `cachedSchemaForResource` is mirrored: the last
//     resolved resource's future is reused for a repeated resolution of that
//     resource and invalidated by *every* `resetSchema` call (even one that
//     clears nothing, like upstream `onResourceChange`), `clear()` and a new
//     inline registration. For several matched `fileMatch` ids a resource-cache
//     miss re-runs `createCombinedSchema`'s `addSchemaHandle` replacement: the
//     synthetic handle's resolved memo is dropped and its `{allOf: [$ref]}`
//     content is resolved again from the cached branch handles (matching the
//     captured reset scenarios, where resetting a pending branch reloads only
//     that branch on the retry).
//     In-flight nested `$ref` reset parity: `resolveExternalLink` records
//     `parentHandle.dependencies.add(target)` only after the target's
//     `unresolvedSchema` promise resolves. Resetting that target while its load
//     and the parent's `resolvedSchema` are both pending therefore clears only
//     the target handle (the parent is not a dependent yet); the old target
//     completion finishes and caches the parent's resolved schema with the old
//     target content, and the retry reuses it without requesting the
//     invalidated target. Once the parent settled, its late dependency edge
//     exists, so the next target reset clears the parent too and the following
//     resolution reloads both. Captured for an inline `fileMatch` parent and a
//     host-loaded `$schema` parent.
//     In-place handle mutation parity (wave140, captured by the
//     `combined_nested_inflight_target_reset_reuses_mutated_inline_branch`
//     concurrency scenario): upstream `resolveSchemaContent` mutates each
//     handle's `unresolvedSchema.schema` object in place (deleting `$ref`s and
//     shallow-merging target maps, so an allOf branch entry shares the inline
//     branch's nested `properties.x` map). The cache keeps that mutated content
//     as a private per-handle working copy (`_workingContent`, seeded by
//     deep-copying raw content once; caller-owned association maps and host
//     load results are never mutated) and `JsonSchemaRefResolver.resolveAsync`
//     reports every touched handle's final mutated working copy through its
//     `onResolvedHandle` recorder after the run. A later resolution therefore
//     starts from the already-mutated content like upstream: a recreated
//     multi-`fileMatch` combined handle re-resolving a branch whose nested
//     `$ref` was replaced by an earlier combined resolution sees no `$ref` left
//     and does not reload an in-flight-reset target (old content persists);
//     resetting the settled target still clears the inline branch and combined
//     handle and reloads both on the next resolution. `_workingContent` is
//     dropped whenever handle content is cleared/replaced (`resetSchema`,
//     `clear`/`resetSchemas`, `addSchemaHandle` replacement).
//     Configure semantics (wave141, captured in
//     `capture_schema_concurrency.mjs` / `json_schema_concurrency_test.dart`):
//     `JsonSchemaCache.configure(schemas)` / `JsonLanguageService.configure(
//     schemas: ..., diagnostics: ...)` mirror upstream
//     `LanguageService.configure(settings)`:
//     `clearExternalSchemas()` followed by `registerExternalSchema` for every
//     association. Every external handle is replaced first — cached and
//     pending host loads, completed/pending resolved-schema memos, mutated
//     working copies, synthetic combined handles, dependency edges,
//     `cachedSchemaForResource` and prior inline registrations — the bundled
//     contributions are restored, then the new inline bodies are registered as
//     fresh handles. A changed inline body detected on per-call registration is
//     treated as the same configure with the supplied association list
//     (`registerInlineSchemaAssociations` pre-scans its snapshotted
//     `_inlineBodies`; deep equality ignores map order and in-place mutation of
//     the caller's map is detected), so an already-resolved *dependent* handle
//     (e.g. a remote `$schema` whose external `$ref` names the changed inline
//     id) is reloaded and re-resolves against the new content, and unrelated
//     external handles are cleared too. A previously reset inline id is active
//     again (configure re-registers its body), and an inline body omitted from
//     the new association list is no longer configured, like upstream
//     `configure` registering exactly the new settings. Re-registering the same
//     bodies on the incremental path stays idempotent: no clear, no memo
//     dropped, a handle cleared by `resetSchema` remains cleared. A *new*
//     inline id (or first override of a bundled contribution id) is not a
//     configure in this port: the port registers associations per call where
//     upstream reconfigures once, so like upstream `registerExternalSchema` ->
//     `addSchemaHandle` it only replaces its own handle and leaves unrelated
//     cached handles in place. `JsonLanguageService.resetSchemas()` is
//     `configure` with the current `schemas` list.
//     `JsonSchemaResolver.resolve` accepts an optional `cache`: it registers
//     associations, then copies the completed `_resolvedOutcomes` entry for the
//     selected handle (root `$schema`, single `fileMatch`, or the
//     multi-`fileMatch` synthetic handle while its raw `{allOf: [$ref]}`
//     content still matches the current matched ids) when one exists; pending
//     resolutions cannot be awaited and fall back to the stateless local
//     subset. The `JsonLanguageService` sync methods do not pass a cache, so
//     they keep their documented local/no-host behavior (wave148 tried
//     passing the per-service cache; existing sync-local tests conflict — see
//     the `json_language_service.dart` header).
//     Remaining divergence: the synchronous `resolve` cannot await a pending or
//     host-loading resolution even with a cache (it reuses only completed
//     `_resolvedOutcomes` entries); `JsonLanguageService.configure` takes a
//     `JsonDiagnosticsOptions` for the upstream `validate`/`allowComments`/
//     `comments` settings; an omitted/null `diagnostics` resets `validate` and
//     `allowComments` to their upstream `true` defaults (wave148) while the
//     other options stay as currently configured; and the port's per-call
//     association lists are an extension of upstream's configure-once
//     settings. Per-call registration tracks inline body
//     content only: unchanged bodies (and association metadata edits such as
//     `fileMatch` changes, or a new remote association) apply incrementally
//     without clearing external handles, where upstream reconfiguring would
//     clear; callers needing exact upstream semantics call `configure`
//     explicitly.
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

/// Private deep copy of a JSON-schema-shaped value (maps stringify keys like
/// [mapOfJsonSchema]); used for the cache's mutable handle working copies and
/// inline-body snapshots so caller-owned maps are never mutated.
Map<String, Object?> _copyJsonSchemaContent(Map<Object?, Object?> schema) {
  Object? copyValue(Object? value) {
    if (value is Map) return _copyJsonSchemaContent(value);
    if (value is List) {
      return <Object?>[for (final Object? entry in value) copyValue(entry)];
    }
    return value;
  }

  return <String, Object?>{
    for (final MapEntry<Object?, Object?> entry in schema.entries)
      entry.key.toString(): copyValue(entry.value),
  };
}

/// Structural equality of two JSON-schema-shaped values (map order ignored),
/// used to detect a changed inline association body for a registered id.
bool _jsonSchemaDeepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    final Map<String, Object?> other = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in b.entries)
        entry.key.toString(): entry.value,
    };
    if (other.length != a.length) return false;
    for (final MapEntry<Object?, Object?> entry in a.entries) {
      final String key = entry.key.toString();
      if (!other.containsKey(key) ||
          !_jsonSchemaDeepEquals(entry.value, other[key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_jsonSchemaDeepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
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

/// Synthetic combined-schema id upstream `createCombinedSchema` builds for a
/// document [resource]:
/// `schemaservice://combinedSchema/<encodeURIComponent(resource)>`.
String _combinedSchemaHandleId(String resource) =>
    'schemaservice://combinedSchema/${Uri.encodeComponent(resource)}';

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
  /// when no local schema is available. For one matched `fileMatch` id (or a
  /// root `$schema`) this is the single resolved root; for several matched ids
  /// it is the resolved `allOf` entries of upstream `createCombinedSchema`
  /// (`{allOf: [{$ref: id}, ...]}` resolved as the schema root), including an
  /// empty `{}` entry for a branch that failed to load, so consumers rebuild
  /// the combined root with `{allOf: schemas}`.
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
/// Host loads in flight are shared too: `_inFlightLoads` holds one pending
/// future per final request URL (upstream `SchemaHandle.unresolvedSchema`
/// promise), so concurrent `resolveAsync` calls and resolver sessions sharing
/// this cache ask the host once; the result is stored on completion unless a
/// reset/clear invalidated it in the meantime. [resetSchema] drops a pending
/// load (reporting `true` once like upstream `clearSchema()` returning
/// `!!this.unresolvedSchema`) and bumps its load generation, so a late
/// completion never repopulates the cache while existing awaiters keep their
/// old result. [clear] invalidates every pending load the same way.
///
/// Resolved schemas are memoized per handle too, mirroring upstream
/// `SchemaHandle.getResolvedSchema()` (`resolvedSchema` promise): completed
/// outcomes live in `_resolvedOutcomes`, an in-flight resolution in
/// `_pendingResolved` (concurrent callers await the same future), both keyed by
/// normalized handle id (root `$schema` handle, single `fileMatch` handle,
/// bundled contribution handle, or the multi-`fileMatch` synthetic combined
/// handle). A hit reuses the fully `$ref`-resolved schema/errors/warnings
/// without re-running `resolveSchemaContent` or requesting a `$ref` target
/// again. [resetSchema] removes the memo of every cleared handle (the URI and
/// all transitive dependents) and bumps its resolved generation, [clear]
/// drops all completed/pending memos (bumping pending generations so a late
/// completion only reaches old awaiters), and `_addCombinedSchemaHandle`
/// (upstream `addSchemaHandle` replacing the synthetic handle) drops the
/// combined handle's memo. For non-`$schema` documents the cache also mirrors
/// upstream `getSchemaForResource`'s `cachedSchemaForResource`: the last
/// resource's resolved-schema future is reused for a repeated resolution and
/// invalidated by every [resetSchema] call, [clear], and a newly registered
/// inline association (`registerExternalSchema`).
///
/// Inline association handles are tracked too, like upstream
/// `SchemaHandle`s created from `json.schemas[].schema` content (or the
/// bundled draft contributions) whose `unresolvedSchema` is already present.
/// [resetSchema] therefore returns `true` when it clears only inline handles;
/// clearing removes the inline content so a later `resolveAsync` loads that
/// URI through the host callback, exactly like upstream
/// `onResourceChange` → `clearSchema()` → `getUnresolvedSchema()` →
/// `loadSchema`.
///
/// Failed no-request-service loads and the synthetic combined-schema handles
/// created for several matched `fileMatch` schemas are materialized as
/// handles with content as well: the failed load stores upstream's
/// `UnresolvedSchema` error (in `_loaded`, counted by [length]/[contains]
/// like any cached failure), and the combined handle stores
/// `{allOf: [{$ref: id}, ...]}` (in `_combinedHandles`, not a host load).
/// [resetSchema] clears either and reports `true` once; a combined handle is a
/// dependent of each branch id so resetting a branch clears it, while
/// resetting only the combined handle leaves the branches cached.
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
  // In-flight host loads keyed by the final request URL. Upstream
  // `schemasById` keeps one `SchemaHandle` per normalized id and
  // `SchemaHandle.getUnresolvedSchema()` memoizes `loadSchema(uri)` in the
  // handle's `unresolvedSchema` promise, so concurrent resolutions of one URI
  // (even from different validation calls or separate resolver sessions on a
  // shared cache) share a single host request. The map lives on the cache so
  // the dedupe survives across `JsonSchemaResolver.resolveAsync` calls, not
  // only inside one resolver session's `_pendingAsyncHandles`.
  final Map<String, _InFlightSchemaLoad> _inFlightLoads =
      <String, _InFlightSchemaLoad>{};
  // Generation of each request URL's handle load. A load captures the current
  // generation when it starts; [resetSchema]/[clear] bump it and drop the
  // pending entry, so a late completion from before the reset cannot
  // repopulate `_loaded` (upstream `clearSchema()` drops `unresolvedSchema`,
  // and a later `getUnresolvedSchema()` starts a fresh `loadSchema`).
  final Map<String, int> _loadGenerations = <String, int>{};
  final Map<String, Set<String>> _dependencies = <String, Set<String>>{};
  final Map<String, Set<String>> _dependents = <String, Set<String>>{};
  // Inline association handles that still carry their inline schema content
  // (upstream `SchemaHandle.unresolvedSchema` present).
  final Set<String> _inlineHandles = <String>{};
  // Upstream `resolveSchemaContent` mutates each handle's
  // `unresolvedSchema.schema` object in place (deleting `$ref`s, shallow-merging
  // target maps, sharing nested maps between a merged node and the source
  // handle). The cache keeps that mutated working copy per handle here so a
  // later resolution starts from the already-mutated content, like upstream,
  // while caller-owned association maps and host load results stay untouched
  // (the working copy is seeded by deep-copying raw content once). It is
  // dropped whenever the handle's content is cleared/replaced (`resetSchema`,
  // `clear`, `addSchemaHandle` replacement, inline re-registration) and is not
  // counted by [length]/[contains] (it is not a host load).
  final Map<String, Map<String, Object?>> _workingContent =
      <String, Map<String, Object?>>{};
  // Cloned inline association bodies for the handles registered since the
  // last [clear] (keyed by normalized id), used to detect a changed body for
  // an already-registered id (upstream `configure` -> `clearExternalSchemas` +
  // `registerExternalSchema` -> `addSchemaHandle` would replace the handle).
  // A changed body replaces the handle and drops its resolved/load memo.
  final Map<String, Map<String, Object?>> _inlineBodies =
      <String, Map<String, Object?>>{};
  // Synthetic combined-schema handles created for multi-`fileMatch` documents
  // (upstream `createCombinedSchema`: `addSchemaHandle(combinedSchemaId,
  // {allOf: [{$ref: id}, ...]})` stores the handle with its `unresolvedSchema`
  // present immediately). Keyed by the *normalized* synthetic id; the value is
  // the unresolved combined schema content. They are handles with content, not
  // host loads, so they are not counted by [length]/[contains].
  final Map<String, Map<String, Object?>> _combinedHandles =
      <String, Map<String, Object?>>{};
  // Inline association ids registered since the last [clear]. Upstream
  // `onResourceChange` clears a handle's `unresolvedSchema` but leaves the
  // handle registered, so later configuration passes must not put cleared
  // inline content back; this set keeps [registerInlineSchemaAssociations]
  // idempotent across a [resetSchema].
  final Set<String> _registeredInlineHandles = <String>{};
  // Bundled contribution ids for which a configuration inline body replaced
  // the contribution handle since the last [clear] (upstream
  // `registerExternalSchema` calling `addSchemaHandle(id, schema)` over the
  // contribution handle). Tracked separately from `_registeredInlineHandles`
  // because the contribution ids are seeded as registered handles already; the
  // first user inline body under such an id is still a handle replacement.
  final Set<String> _registeredInlineOverrides = <String>{};
  // Completed resolved-schema outcomes per normalized handle id (upstream
  // `SchemaHandle.resolvedSchema` promise once settled): the fully
  // `$ref`-resolved root for a `$schema` / single-`fileMatch` association
  // handle, or the resolved combined `allOf` root for a multi-`fileMatch`
  // synthetic handle. A hit reuses the resolved schema without re-running
  // `$ref` resolution or asking the host again until the handle (or one of its
  // recorded dependencies) is cleared.
  final Map<String, _ResolvedJsonSchemaOutcome> _resolvedOutcomes =
      <String, _ResolvedJsonSchemaOutcome>{};
  // Pending resolved-schema futures per normalized handle id. Concurrent
  // `resolveAsync` calls selecting the same handle await the same future
  // (upstream `getResolvedSchema()` memoizing `resolvedSchema`), so `$ref`
  // resolution runs once.
  final Map<String, _PendingResolvedSchema> _pendingResolved =
      <String, _PendingResolvedSchema>{};
  // Generation of each handle's resolved-schema memo. Mirrors
  // `_loadGenerations`: a resolution captures the generation when it starts;
  // [resetSchema]/[clear] remove the entry and bump the generation, so a late
  // completion from before the reset only resolves the callers that already
  // awaited it and never becomes the handle's cached resolved schema (upstream
  // `clearSchema()` dropping `resolvedSchema`).
  final Map<String, int> _resolvedGenerations = <String, int>{};
  // Upstream `cachedSchemaForResource`: the last non-`$schema` document
  // resource and the resolved-schema future `getSchemaForResource` returned
  // for it. A repeated resolution of the same resource reuses the promise;
  // `onResourceChange` (every [resetSchema] call, even one that clears
  // nothing), `registerExternalSchema` (a new inline handle) and
  // `clearExternalSchemas` ([clear]) invalidate it.
  String? _cachedSchemaResource;
  // The matched schema ids the cached resource future was resolved for. A
  // port extension: associations are passed per `resolveAsync` call (upstream
  // registers them at configuration time, and configuring again clears
  // `cachedSchemaForResource`), so a call whose matched id list for the same
  // resource differs must not replay the old promise (e.g. a newly added
  // remote `fileMatch` association changes a single-handle selection into a
  // combined one).
  List<String>? _cachedSchemaResourceIds;
  Future<_ResolvedJsonSchemaOutcome>? _cachedSchemaResolution;

  /// Number of requested URIs currently cached (successes and failures).
  int get length => _loaded.length;

  /// Whether [uri] has a cached load (after [normalizeJsonSchemaId] and the
  /// upstream `http://json-schema.org/` -> https rewrite).
  bool contains(String uri) {
    final String normalized = normalizeJsonSchemaId(uri);
    final String requestUrl = _schemaRequestUrl(normalized);
    return _loaded.containsKey(normalized) || _loaded.containsKey(requestUrl);
  }

  /// Upstream `LanguageService.configure({ schemas })`:
  /// `clearExternalSchemas()` followed by `registerExternalSchema` for every
  /// association.
  ///
  /// Replaces every external handle like upstream `clearExternalSchemas`:
  /// cached and pending host loads, completed/pending resolved-schema memos,
  /// mutated working copies, synthetic combined handles, dependency edges,
  /// `cachedSchemaForResource` and all prior inline registrations are dropped
  /// (late completions only reach callers already awaiting them), and the
  /// bundled draft contribution handles are restored. The inline bodies in
  /// [schemas] are then registered as fresh handles; an association without
  /// inline content adds no handle content until it is matched and loaded
  /// through the host (upstream `registerExternalSchema` ->
  /// `getOrAddSchemaHandle`).
  ///
  /// Called by [registerInlineSchemaAssociations] whenever a body changed for
  /// an already-registered id (the port's registration-time equivalent of
  /// upstream reconfiguring) and directly by `JsonLanguageService.configure`.
  /// Passing the same bodies again still clears every external handle (upstream
  /// `configure` always calls `clearExternalSchemas`); the incremental
  /// registration path is the one that stays idempotent for unchanged bodies.
  void configure(Iterable<JsonSchemaAssociation> schemas) {
    clear();
    registerInlineSchemaAssociations(schemas);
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
  /// Idempotent for an unchanged body: an id registered before stays registered
  /// after [resetSchema] cleared its inline content (upstream keeps the handle
  /// in `schemasById` with `unresolvedSchema = undefined`) and no memo is
  /// dropped.
  ///
  /// A *changed* body for an already-registered id is upstream `configure`:
  /// `clearExternalSchemas()` followed by `registerExternalSchema` for the new
  /// settings, i.e. [configure] runs with the whole [schemas] list instead of
  /// only replacing the changed handle. Bodies are snapshotted when registered
  /// (deep equality ignores map order; mutating the caller's map in place
  /// between calls is also detected); on a change every external handle is
  /// replaced: cached/pending host loads, resolved-schema memos, mutated
  /// working copies, synthetic combined handles, dependency edges,
  /// `cachedSchemaForResource` and all prior inline registrations are dropped
  /// (late completions only reach callers already awaiting them), the bundled
  /// contributions are restored, and the inline bodies in [schemas] are
  /// registered as fresh handles. An already-resolved *dependent* handle (e.g.
  /// a remote `$schema` whose `$ref` names the changed inline id) therefore
  /// re-resolves against the new content, a previously reset inline id is
  /// active again, and an inline body omitted from [schemas] is no longer
  /// configured (upstream `configure` registers exactly the new settings).
  ///
  /// A *new* inline id (or the first override of a bundled contribution id) is
  /// not a configure: the port registers associations per resolution call while
  /// upstream configures once, so like upstream `registerExternalSchema` ->
  /// `addSchemaHandle(id, schema)` it only replaces its own handle (dropping a
  /// previous load/pending load, resolved memo, working copy, outgoing
  /// dependency edges and `cachedSchemaForResource`) and leaves unrelated
  /// cached handles in place.
  ///
  /// Returns whether any inline handle was registered or re-registered (a new
  /// id, a first contribution override, or a changed body that triggered
  /// [configure]).
  bool registerInlineSchemaAssociations(
    Iterable<JsonSchemaAssociation> schemas,
  ) {
    final List<JsonSchemaAssociation> associations = schemas.toList();
    // Pre-scan: a structurally different (or in-place-modified) body for an
    // already-registered id is upstream `configure` with the new settings, so
    // every external handle (including already-resolved dependents and
    // unrelated remote handles) is replaced before re-registration. A new id
    // only adds/replaces its own handle (see the doc comment above).
    for (final JsonSchemaAssociation association in associations) {
      final Map<String, Object?>? body = association.schema;
      if (body == null) continue;
      final String id = normalizeJsonSchemaId(association.uri);
      final bool alreadyRegistered = _contributionSchemaIds.contains(id)
          ? _registeredInlineOverrides.contains(id)
          : _registeredInlineHandles.contains(id);
      if (!alreadyRegistered) continue;
      final Map<String, Object?>? previous = _inlineBodies[id];
      if (previous == null || !_jsonSchemaDeepEquals(previous, body)) {
        configure(associations);
        return true;
      }
    }
    bool registered = false;
    for (final JsonSchemaAssociation association in associations) {
      if (association.schema == null) continue;
      final Map<String, Object?> body = association.schema!;
      final String id = normalizeJsonSchemaId(association.uri);
      bool replace = false;
      if (_contributionSchemaIds.contains(id)) {
        // The bundled contribution handle already counts as registered; the
        // first configured inline body for it replaces the contribution handle
        // (upstream `registerExternalSchema` -> `addSchemaHandle`).
        if (_registeredInlineOverrides.add(id)) {
          replace = true;
        } else {
          final Map<String, Object?>? previous = _inlineBodies[id];
          replace = previous == null || !_jsonSchemaDeepEquals(previous, body);
        }
        _registeredInlineHandles.add(id);
      } else if (_registeredInlineHandles.contains(id)) {
        final Map<String, Object?>? previous = _inlineBodies[id];
        replace = previous == null || !_jsonSchemaDeepEquals(previous, body);
      } else {
        _registeredInlineHandles.add(id);
        replace = true;
      }
      if (replace) {
        // Upstream `registerExternalSchema` -> `addSchemaHandle` replaces any
        // existing handle under the id: the previous load/pending load,
        // resolved memo, working copy, synthetic combined content and outgoing
        // dependency edges are dropped and the new inline body becomes the
        // handle's content.
        _replaceInlineHandleState(id);
        _inlineHandles.add(id);
        // Keep a private snapshot so an in-place mutation of the caller's map
        // between calls is still detected as a changed body.
        _inlineBodies[id] = _copyJsonSchemaContent(body);
        registered = true;
      }
    }
    if (registered) _invalidateCachedResource();
    return registered;
  }

  /// The private, resolution-mutated working copy for the active handle [id]
  /// (already normalized) when one has been recorded, otherwise [raw] itself.
  ///
  /// The resolver clones whatever content it is handed and reports every
  /// touched handle's mutated session copy through its `onResolvedHandle`
  /// recorder, which [JsonSchemaResolver] hands to [_storeWorkingContent]; so
  /// no eager copy is made here for associations/handles a resolution never
  /// touches (upstream `SchemaHandle.unresolvedSchema.schema` is only mutated
  /// when `resolveSchemaContent` walks it). Once a working copy exists, later
  /// resolutions start from that already-mutated content.
  Map<String, Object?> _workingOrRaw(String id, Map<String, Object?> raw) =>
      _workingContent[id] ?? raw;

  /// Persists the resolution-mutated working copy [schema] of the handle
  /// [uri] (observed after a cache-aware `$ref` resolution run). Only handles
  /// that currently still have content (a loaded handle, an active inline
  /// handle or a materialized combined handle) keep the mutated copy; an
  /// in-flight target whose handle was cleared by `resetSchema` while its old
  /// load was pending has no handle content to mutate any more, matching
  /// upstream's `clearSchema()` dropping `unresolvedSchema`.
  void _storeWorkingContent(String uri, Map<String, Object?> schema) {
    if (_hasHandleContent(uri)) {
      _workingContent[uri] = schema;
    } else {
      _workingContent.remove(uri);
    }
  }

  bool _hasHandleContent(String key) {
    if (_inlineHandles.contains(key) || _combinedHandles.containsKey(key)) {
      return true;
    }
    if (_loaded.containsKey(key) ||
        _loaded.containsKey(_schemaRequestUrl(key))) {
      return true;
    }
    return false;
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
    _registeredInlineOverrides.clear();
    _inlineBodies.clear();
  }

  /// Clears every cached load, dependency edge and inline-handle registration
  /// state (upstream `clearExternalSchemas`-style reset). Configured inline
  /// associations become available again when they are registered by the next
  /// [registerInlineSchemaAssociations] call.
  ///
  /// Pending host loads are invalidated too (upstream `clearExternalSchemas`
  /// replaces every `SchemaHandle`): their late completions still resolve the
  /// callers that already awaited them, but are not stored in the cache, and a
  /// later resolution starts a new request.
  void clear() {
    for (final String requestUrl in _inFlightLoads.keys) {
      _loadGenerations[requestUrl] = (_loadGenerations[requestUrl] ?? 0) + 1;
    }
    _inFlightLoads.clear();
    // Upstream `clearExternalSchemas` replaces every handle, so a pending
    // resolved-schema promise from the old handles completes old awaiters but
    // never repopulates the new handle map; bump the generation of every
    // pending resolution the same way as the load generations above.
    for (final String handleId in _pendingResolved.keys) {
      _resolvedGenerations[handleId] =
          (_resolvedGenerations[handleId] ?? 0) + 1;
    }
    _pendingResolved.clear();
    _resolvedOutcomes.clear();
    _invalidateCachedResource();
    _loaded.clear();
    _combinedHandles.clear();
    _workingContent.clear();
    _dependencies.clear();
    _dependents.clear();
    // Upstream `clearExternalSchemas` restores the contribution handles.
    _resetInlineHandlesToContributions();
  }

  /// The cached load result for the *already normalized* handle id
  /// [normalizedUri], or `null` when no handle with content is cached
  /// (upstream `schemasById[id].unresolvedSchema` absent).
  _JsonSchemaLoadResult? _cachedLoad(String normalizedUri) {
    final String requestUrl = _schemaRequestUrl(normalizedUri);
    return _loaded[requestUrl] ?? _loaded[normalizedUri];
  }

  /// The shared pending host load for the *already normalized* handle id
  /// [normalizedUri], or `null` when none is in flight. Upstream
  /// `getOrAddSchemaHandle(id).getUnresolvedSchema()` hands the same pending
  /// `unresolvedSchema` promise to every caller of the handle; this lets a
  /// caller whose current invocation has no request service (per-call request
  /// services are a port extension) await that pending load instead of
  /// materializing a no-service error.
  Future<_JsonSchemaLoadResult>? _pendingLoad(String normalizedUri) =>
      _inFlightLoads[_schemaRequestUrl(normalizedUri)]?.future;

  /// Memoizes the fully `$ref`-resolved schema for one upstream handle
  /// (already normalized [handleId]) behind [resolve], mirroring
  /// `SchemaHandle.getResolvedSchema()`:
  ///
  ///   * a completed outcome is returned directly: a later resolution of the
  ///     handle reuses the old resolved schema and does not re-run
  ///     `resolveSchemaContent` or request any `$ref` target again;
  ///   * concurrent calls while the first resolution is pending share one
  ///     future (one `$ref` resolution pass, one set of target loads);
  ///   * [resetSchema] (the handle itself or a transitive dependent) and
  ///     [clear] remove the handle's completed/pending entry and bump its
  ///     resolved generation, so the next resolution starts over; a late
  ///     completion only resolves callers that already awaited it and never
  ///     becomes the handle's cached resolved schema.
  Future<_ResolvedJsonSchemaOutcome> _resolvedHandle(
    String handleId,
    Future<_ResolvedJsonSchemaOutcome> Function() resolve,
  ) {
    final _ResolvedJsonSchemaOutcome? completed = _resolvedOutcomes[handleId];
    if (completed != null) {
      return Future<_ResolvedJsonSchemaOutcome>.value(completed);
    }
    final int generation = _resolvedGenerations[handleId] ?? 0;
    final _PendingResolvedSchema? pending = _pendingResolved[handleId];
    if (pending != null && pending.generation == generation) {
      return pending.future;
    }
    final _PendingResolvedSchema entry = _PendingResolvedSchema(generation);
    _pendingResolved[handleId] = entry;
    Future<_ResolvedJsonSchemaOutcome>.sync(resolve).then(
      (_ResolvedJsonSchemaOutcome outcome) {
        // Store the outcome only when this resolution still belongs to the
        // current handle: a reset/clear during the resolution removed the
        // entry and bumped the generation, so the late outcome reaches the
        // awaiters of [entry] but does not resurrect the cleared handle.
        if (identical(_pendingResolved[handleId], entry) &&
            entry.generation == (_resolvedGenerations[handleId] ?? 0)) {
          _pendingResolved.remove(handleId);
          _resolvedOutcomes[handleId] = outcome;
        }
        entry.complete(outcome);
      },
      onError: (Object error, StackTrace stack) {
        if (identical(_pendingResolved[handleId], entry)) {
          _pendingResolved.remove(handleId);
        }
        entry.completer.completeError(error, stack);
      },
    );
    return entry.future;
  }

  /// Upstream `cachedSchemaForResource`: returns the resolved-schema future
  /// cached for [resource] (raw document URI) when it is still the last
  /// non-`$schema` resource resolved for the same matched [schemaIds], otherwise
  /// starts [resolve], stores its future and returns it. Concurrent resolutions
  /// of the same resource share one resolved schema future.
  Future<_ResolvedJsonSchemaOutcome> _resolvedForResource(
    String resource,
    List<String> schemaIds,
    Future<_ResolvedJsonSchemaOutcome> Function() resolve,
  ) {
    final Future<_ResolvedJsonSchemaOutcome>? cached = _cachedSchemaResolution;
    if (cached != null &&
        _cachedSchemaResource == resource &&
        _sameSchemaIds(_cachedSchemaResourceIds, schemaIds)) {
      return cached;
    }
    final Future<_ResolvedJsonSchemaOutcome> resolution = resolve();
    _cachedSchemaResource = resource;
    _cachedSchemaResourceIds = List<String>.of(schemaIds);
    _cachedSchemaResolution = resolution;
    return resolution;
  }

  /// Drops `cachedSchemaForResource` (upstream `onResourceChange` always sets
  /// it to undefined, even when no handle was cleared; `registerExternalSchema`
  /// and `clearExternalSchemas` also drop it).
  void _invalidateCachedResource() {
    _cachedSchemaResource = null;
    _cachedSchemaResourceIds = null;
    _cachedSchemaResolution = null;
  }

  static bool _sameSchemaIds(List<String>? cached, List<String> current) {
    if (cached == null || cached.length != current.length) return false;
    for (int i = 0; i < cached.length; i++) {
      if (cached[i] != current[i]) return false;
    }
    return true;
  }

  /// Whether the materialized combined handle [normalizedId] is the one
  /// upstream `createCombinedSchema` would create for [schemaIds] right now
  /// (same branch ids in the same order), so a completed resolved outcome for
  /// it may be reused by the synchronous [JsonSchemaResolver.resolve].
  bool _combinedHandleMatches(String normalizedId, List<String> schemaIds) {
    final Map<String, Object?>? raw = _combinedHandles[normalizedId];
    if (raw == null) return false;
    final Object? allOf = raw['allOf'];
    if (allOf is! List || allOf.length != schemaIds.length) return false;
    for (int i = 0; i < schemaIds.length; i++) {
      final Object? entry = allOf[i];
      if (entry is! Map || entry[r'$ref'] != schemaIds[i]) return false;
    }
    return true;
  }

  /// Drops one handle's completed and pending resolved schema and bumps its
  /// generation, used by [resetSchema] and by `addSchemaHandle`'s combined
  /// handle replacement (`_addCombinedSchemaHandle`).
  void _invalidateResolvedHandle(String handleId) {
    final bool hadResolved =
        _resolvedOutcomes.remove(handleId) != null ||
        _pendingResolved.remove(handleId) != null;
    if (hadResolved) {
      _resolvedGenerations[handleId] =
          (_resolvedGenerations[handleId] ?? 0) + 1;
    }
  }

  /// Drops the observable state of a handle that upstream `addSchemaHandle`
  /// replaces with a fresh inline-content handle (`registerExternalSchema`):
  /// its host load (completed or pending, bumping the load generation so a
  /// late completion is ignored), its resolved-schema memo, any synthetic
  /// combined content and its own outgoing dependency edges. Other handles'
  /// dependency on [handleId] stays recorded (the replacement handle keeps the
  /// same URI, so resetting it still clears those dependents).
  void _replaceInlineHandleState(String handleId) {
    final String requestUrl = _schemaRequestUrl(handleId);
    _loaded.remove(handleId);
    _loaded.remove(requestUrl);
    if (_inFlightLoads.remove(requestUrl) != null) {
      _loadGenerations[requestUrl] = (_loadGenerations[requestUrl] ?? 0) + 1;
    }
    _invalidateResolvedHandle(handleId);
    _combinedHandles.remove(handleId);
    _workingContent.remove(handleId);
    final Set<String>? targets = _dependencies.remove(handleId);
    if (targets != null) {
      for (final String target in targets) {
        final Set<String>? parents = _dependents[target];
        parents?.remove(handleId);
        if (parents != null && parents.isEmpty) _dependents.remove(target);
      }
    }
  }

  /// Stores the failed load upstream `loadSchema` resolves when no request
  /// service is available: `UnresolvedSchema({}, [error])` is put into the
  /// handle's `unresolvedSchema`, so the handle stays in `schemasById` with
  /// content and `resetSchema` reports `true` once (then `false` after the
  /// handle is cleared). The error is keyed like any host load result, so
  /// repeated async resolutions reuse it until reset and [clear] drops it.
  ///
  /// Returns the upstream "No schema request service available" message.
  String _cacheUnavailableLoad(String normalizedUri) {
    final String message = _schemaRequestUnavailable(normalizedUri);
    _loaded[_schemaRequestUrl(normalizedUri)] = _JsonSchemaLoadResult(
      schema: null,
      errors: <String>[message],
    );
    return message;
  }

  /// Adds (or replaces, like upstream `addSchemaHandle` in
  /// `createCombinedSchema`) the synthetic combined-schema handle for a
  /// document matched by several `fileMatch` schema ids:
  ///
  ///   id: `schemaservice://combinedSchema/<encodeURIComponent(resource)>`
  ///   content: `{allOf: [{$ref: id}, ...]}`
  ///
  /// The stored content is the *unresolved* handle schema upstream creates;
  /// resolution works on a separate private working copy (upstream mutates the
  /// handle's `unresolvedSchema.schema` in place, see `_workingContent`), and
  /// `combinedSchemaContent` keeps returning the unresolved `{allOf: [$ref]}`
  /// view. `JsonSchemaResolver` resolves the working copy as the schema root
  /// (`resolveRefs` over the combined handle), so each branch `$ref` runs
  /// upstream's
  /// `resolveExternalLink`: the handle's dependency on the branch target is
  /// recorded there (`parentHandle.dependencies.add(uri)`), including branches
  /// whose load failed, and resetting a branch clears the combined handle as a
  /// dependent. Because the target is the normalized `$ref` URI part, a branch
  /// id containing a `#fragment` behaves exactly like upstream
  /// (`ref.split('#', 2)` references the fragment-less handle). A previous
  /// handle's dependency edges are dropped first, like `addSchemaHandle`
  /// replacing the handle.
  ///
  /// Upstream stores the handle under the raw synthetic id (it does not call
  /// `normalizeId` in `createCombinedSchema`) while `onResourceChange`
  /// normalizes its argument, so the raw id cannot match that handle upstream;
  /// the same normalization also means a `$ref` naming the raw synthetic id
  /// resolves to a *different* normalized id upstream and loads from the host
  /// instead of finding the combined handle. The port keys the materialized
  /// handle by the normalized synthetic id (a deliberate extension, see
  /// [combinedSchemaContent] and the synthetic-id reset / `$ref` tests), so
  /// `resetSchema(<synthetic id>)` clears it (true once, then false) and a
  /// `$ref` naming it resolves the combined content.
  String _addCombinedSchemaHandle(String resource, List<String> schemaIds) {
    final String rawId = _combinedSchemaHandleId(resource);
    final String normalizedId = normalizeJsonSchemaId(rawId);
    _combinedHandles[normalizedId] = <String, Object?>{
      'allOf': <Object?>[
        for (final String id in schemaIds) <String, Object?>{r'$ref': id},
      ],
    };
    // Upstream `addSchemaHandle` replaces any previous handle, dropping its
    // old dependency edges. The current branches' edges are recorded when the
    // combined root (the stored `$ref` content) is resolved.
    // A replaced handle is a fresh upstream `SchemaHandle` without a
    // `resolvedSchema` promise, so any resolved-schema memo for this synthetic
    // id is dropped too (a non-`$schema` document resource whose
    // `cachedSchemaForResource` was invalidated re-resolves through it).
    _invalidateResolvedHandle(normalizedId);
    _workingContent.remove(normalizedId);
    final Set<String>? previous = _dependencies.remove(normalizedId);
    if (previous != null) {
      for (final String target in previous) {
        final Set<String>? parents = _dependents[target];
        parents?.remove(normalizedId);
        if (parents != null && parents.isEmpty) _dependents.remove(target);
      }
    }
    return normalizedId;
  }

  /// The unresolved combined-schema content upstream stores in
  /// `schemasById[combinedSchemaId].unresolvedSchema.schema` for the synthetic
  /// handle materialized for a multi-`fileMatch` document: either
  /// `{allOf: [{$ref: id}, ...]}` or `null` when no handle exists (or it was
  /// cleared by [resetSchema] and not recreated by a later resolution).
  ///
  /// [syntheticIdOrResource] may be the exact
  /// `schemaservice://combinedSchema/<encodeURIComponent(resource)>` id (or
  /// any normalized spelling of it) or the document resource URI itself.
  /// Returns a private copy so callers cannot mutate the cached handle.
  Map<String, Object?>? combinedSchemaContent(String syntheticIdOrResource) {
    final Map<String, Object?>? direct =
        _combinedHandles[normalizeJsonSchemaId(syntheticIdOrResource)];
    if (direct != null) return _copyCombinedSchema(direct);
    final String syntheticId = _combinedSchemaHandleId(syntheticIdOrResource);
    final Map<String, Object?>? byResource =
        _combinedHandles[normalizeJsonSchemaId(syntheticId)];
    return byResource == null ? null : _copyCombinedSchema(byResource);
  }

  Map<String, Object?> _copyCombinedSchema(Map<String, Object?> schema) {
    Object? copyValue(Object? value) {
      if (value is Map) {
        return _copyCombinedSchema(
          value.map((Object? k, Object? v) => MapEntry(k.toString(), v)),
        );
      }
      if (value is List) return value.map(copyValue).toList();
      return value;
    }

    return <String, Object?>{
      for (final MapEntry<String, Object?> entry in schema.entries)
        entry.key: copyValue(entry.value),
    };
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
  ///
  /// Failed no-service loads and the synthetic combined-schema handle created
  /// for several matched `fileMatch` schemas also materialize an
  /// `unresolvedSchema` upstream, so they report `true` once too. Resetting a
  /// `fileMatch` branch clears the combined handle that depends on it, and
  /// resetting the combined handle leaves its branches cached.
  bool resetSchema(String uri) {
    final String normalized = normalizeJsonSchemaId(uri);
    // Upstream `onResourceChange` always sets `cachedSchemaForResource` to
    // undefined, even when the URI matches no handle: a later non-`$schema`
    // resolution recomputes `getAssociatedSchemas` and, for several matched
    // ids, recreates the synthetic combined handle (`addSchemaHandle` replaces
    // it) instead of replaying a promise cached before the resource change.
    _invalidateCachedResource();
    bool removed = false;
    final List<String> toWalk = <String>[normalized];
    final Set<String> seen = <String>{};
    while (toWalk.isNotEmpty) {
      final String key = toWalk.removeLast();
      if (!seen.add(key)) continue;
      if (_loaded.remove(key) != null) removed = true;
      if (_loaded.remove(_schemaRequestUrl(key)) != null) removed = true;
      // A pending host load counts as a handle with content upstream:
      // `SchemaHandle.getUnresolvedSchema()` stores the pending promise in
      // `unresolvedSchema` before it settles, so `clearSchema()` returns
      // `!!this.unresolvedSchema` (true) and drops it. The generation bump
      // makes the late completion ignored by the cache; a retry after the
      // reset starts a fresh host request instead of reusing the old future.
      final String requestUrl = _schemaRequestUrl(key);
      if (_inFlightLoads.remove(requestUrl) != null) {
        removed = true;
        _loadGenerations[requestUrl] = (_loadGenerations[requestUrl] ?? 0) + 1;
      }
      if (_inlineHandles.remove(key)) removed = true;
      if (_combinedHandles.remove(key) != null) removed = true;
      _workingContent.remove(key);
      // Upstream `clearSchema()` also sets `resolvedSchema = undefined` for
      // the handle (whose `hasChanges` is `!!unresolvedSchema`, already
      // accounted for above): drop the handle's resolved-schema memo and bump
      // its generation so a late `$ref` resolution cannot repopulate it.
      _invalidateResolvedHandle(key);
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
  /// [JsonSchemaRequestService]. Without [cache] the call is fully stateless:
  /// it resolves fresh copies of the local associations and never consults
  /// any resolved-schema memo.
  ///
  /// With [cache] it mirrors upstream `SchemaHandle.getResolvedSchema()`
  /// memoization where the synchronous subset allows: the associations are
  /// first registered (so a changed inline body replaces the handle and drops
  /// its memo), then a *completed* `_resolvedOutcomes` entry for the selected
  /// handle is returned as-is (root `$schema`, single `fileMatch` id, bundled
  /// contribution, or the multi-`fileMatch` synthetic combined handle when its
  /// raw `{allOf: [$ref: id]}` content still matches the current matched ids).
  /// A pending resolution or uncached host load cannot be awaited by this
  /// entry point, so the stateless local subset runs instead (and any
  /// unresolved external content reports the no-service load error).
  static JsonSchemaResolution resolve({
    required JsonDocument document,
    String? uri,
    List<JsonSchemaAssociation> schemas = const <JsonSchemaAssociation>[],
    JsonSchemaCache? cache,
  }) {
    // With a cache, register the inline associations first (so a changed
    // inline body replaces the handle like upstream `configure`, invalidating
    // the old resolved memo) and reuse completed resolved-schema outcomes
    // (upstream `SchemaHandle.getResolvedSchema()` memoization). The sync path
    // cannot await pending resolutions or host loads; those fall through to
    // the stateless local subset below.
    if (cache != null) cache.registerInlineSchemaAssociations(schemas);
    final String? rawSchemaId = _rootDollarSchema(document);

    // Upstream checks `if (schemeId)` (truthy): an empty `$schema` string is
    // ignored and falls back to `fileMatch` associations.
    if (rawSchemaId != null && rawSchemaId.isNotEmpty) {
      String schemaId = rawSchemaId;
      if (uri != null && !jsonSchemaHasScheme(schemaId)) {
        schemaId = resolveJsonSchemaRelativePath(schemaId, uri);
      }
      final String normalizedId = normalizeJsonSchemaId(schemaId);
      if (cache != null) {
        final _ResolvedJsonSchemaOutcome? completed =
            cache._resolvedOutcomes[normalizedId];
        if (completed != null) {
          return _resolutionFromHandleOutcome(completed, hasDollarSchema: true);
        }
      }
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
    // Upstream `createCombinedSchema`: several matched schemas become one
    // synthetic handle with `{allOf: [{$ref: id}, ...]}` content and
    // `resolveSchemaContent` resolves that combined root. `resolveRefs` walks
    // the `allOf` entries last-first (LIFO); each entry's `$ref` goes through
    // `resolveExternalLink`, which deletes `$ref` and merges the branch
    // content into the entry (dropping its root `id`/`$id`), then resolves
    // the merged subtree with the branch handle as local context. Resolving
    // this content here (instead of each branch separately) produces upstream's
    // merged branch nodes, error order and cross-branch handle sharing. The
    // resolved `allOf` entries are returned as `schemas`; consumers combine
    // them again with the same `{allOf: [...]}` wrapper.
    if (schemaIds.length > 1) {
      final String rawCombinedId = _combinedSchemaHandleId(uri);
      final String normalizedCombinedId = normalizeJsonSchemaId(rawCombinedId);
      if (cache != null &&
          cache._combinedHandleMatches(normalizedCombinedId, schemaIds)) {
        final _ResolvedJsonSchemaOutcome? completed =
            cache._resolvedOutcomes[normalizedCombinedId];
        if (completed != null) {
          return _resolutionFromHandleOutcome(
            completed,
            hasAssociatedSchema: true,
          );
        }
      }
      final String combinedId = rawCombinedId;
      final Map<String, Object?> combinedContent = <String, Object?>{
        'allOf': <Object?>[
          for (final String id in schemaIds) <String, Object?>{r'$ref': id},
        ],
      };
      final JsonSchemaRefResolution result = _resolveSchemaRefs(
        combinedId,
        combinedContent,
        schemas,
      );
      return JsonSchemaResolution(
        schemas: _combinedRootBranches(result.schema),
        hasDollarSchema: false,
        hasAssociatedSchema: true,
        resolveErrors: result.errors,
        resolveWarnings: _warningsFor(result.unsupportedFeatures),
      );
    }
    // A single matched `fileMatch` id: upstream `createCombinedSchema` returns
    // the `getOrAddSchemaHandle(id)` handle itself (no synthetic allOf root),
    // so the root keeps its own `$schema` (`_resolveRootSchemaRefs` rejects
    // draft-03) and a matched association without inline content resolves a
    // bundled contribution id from the contribution handle.
    final String id = schemaIds.single;
    if (cache != null) {
      final _ResolvedJsonSchemaOutcome? completed = cache._resolvedOutcomes[id];
      if (completed != null) {
        return _resolutionFromHandleOutcome(
          completed,
          hasAssociatedSchema: true,
        );
      }
    }
    final JsonSchemaAssociation? association = _lastAssociationForId(
      id,
      schemas,
    );
    final Map<String, Object?>? content =
        association?.schema ?? bundledJsonSchemaBody(id);
    if (content == null) {
      return JsonSchemaResolution(
        schemas: const <Map<String, Object?>>[],
        hasDollarSchema: false,
        hasAssociatedSchema: true,
        resolveErrors: <String>[_schemaRequestUnavailable(id)],
      );
    }
    final JsonSchemaRefResolution result = _resolveRootSchemaRefs(
      association?.uri ?? id,
      content,
      schemas,
    );
    return JsonSchemaResolution(
      schemas: <Map<String, Object?>>[result.schema],
      hasDollarSchema: false,
      hasAssociatedSchema: true,
      resolveErrors: result.errors,
      resolveWarnings: _warningsFor(result.unsupportedFeatures),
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
  ///   * concurrent calls/resolver sessions sharing [cache] share one in-flight
  ///     host request per final request URL (upstream `SchemaHandle` promise
  ///     memoization) while still starting independent requests synchronously
  ///     in traversal order; a reset/clear during a pending load drops it from
  ///     the cache and invalidates its generation, so the late completion only
  ///     reaches callers already awaiting it and a retry reloads;
  ///   * resolved schemas are memoized per handle like upstream
  ///     `SchemaHandle.getResolvedSchema()`: a completed resolution of the
  ///     selected handle (root `$schema`, single `fileMatch`, bundled
  ///     contribution, or the combined multi-`fileMatch` synthetic handle) is
  ///     returned again without re-running `$ref` resolution or requesting a
  ///     target again, and concurrent calls share the pending future.
  ///     `resetSchema` (the handle or a transitive dependent),
  ///     `clear`/`resetSchemas`, and the combined-handle replacement on a
  ///     resource-cache miss drop the memo;
  ///   * for non-`$schema` documents the resolved future is also cached per
  ///     document resource like upstream `cachedSchemaForResource`: repeated
  ///     resolutions of the same [uri] reuse it, while every `resetSchema`
  ///     call (even one that clears nothing), `clear`/`resetSchemas` and a
  ///     newly registered inline association invalidate it (a multi-`fileMatch`
  ///     miss re-resolves the recreated combined handle from the cached branch
  ///     handles). Because `resolveExternalLink` records a dependency only
  ///     after the target's unresolved promise resolves, resetting an
  ///     in-flight nested `$ref` target leaves a pending parent's resolved
  ///     schema intact: the retry reuses the parent's old resolved schema
  ///     without requesting the invalidated target (captured in
  ///     `json_schema_concurrency_test.dart`);
  ///   * external `$ref`s inside any loaded or inline schema are resolved
  ///     transitively through [JsonSchemaRefResolver.resolveAsync]: remote
  ///     targets use their loaded/registered absolute URI as the base for
  ///     their own relative `$ref`s (not the document URI and not `$id`, which
  ///     is anchor-only like upstream 5.3.11), nested remotes share the same
  ///     [cache] and request order, failed targets are wrapped as upstream
  ///     `Problems loading reference '...': ...`, and cycles terminate;
  ///   * combined `fileMatch` branch request *interleaving* mirrors upstream's
  ///     promise reactions: branch roots start last-first, a branch whose
  ///     handle is already resolved (inline, cached or bundled) starts its
  ///     nested remote refs during traversal, and a host-loaded branch starts
  ///     its nested refs one microtask turn after its loader returns — so an
  ///     earlier inline branch's nested requests precede a later remote
  ///     branch's nested requests, while concurrent refs to one target still
  ///     share a single load (see `json_schema_interleaving_test.dart`);
  ///   * each resolved external link records a dependency in [cache], so
  ///     [JsonSchemaCache.resetSchema] removes the URI and all cached schemas
  ///     that transitively reference it. A pending load of a reset handle
  ///     counts as content for the reset return value (upstream
  ///     `clearSchema()` returns `!!unresolvedSchema`).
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
      // Upstream `getSchemaForResource` -> `getOrAddSchemaHandle(id)
      // .getResolvedSchema()`: the root `$schema` handle's resolved schema is
      // memoized on the cache, so a retry reuses the old resolved schema
      // (without re-running `$ref` resolution or reloading a target that was
      // invalidated in flight) until the handle or a recorded dependent is
      // cleared.
      if (association != null &&
          association.schema != null &&
          effectiveCache._isInlineHandleActive(normalizedId)) {
        final _ResolvedJsonSchemaOutcome outcome = await effectiveCache
            ._resolvedHandle(
              normalizedId,
              () => _resolveInlineHandleOutcome(
                association.uri,
                effectiveCache._workingOrRaw(normalizedId, association.schema!),
                schemas,
                requestService: requestService,
                cache: effectiveCache,
                relativePathResolver: resolvePath,
              ),
            );
        return _resolutionFromHandleOutcome(outcome, hasDollarSchema: true);
      }
      // Bundled draft-04/draft-07 contribution body: local content in
      // upstream's `schemasById`, so no host request is made. A cleared
      // contribution handle (`resetSchema`) returns `null` here and falls
      // through to `loadSchema` / the no-service error, like upstream
      // `clearSchema()` leaving `unresolvedSchema` undefined.
      final Map<String, Object?>? bundled = effectiveCache
          .bundledContributionSchema(normalizedId);
      if (bundled != null) {
        final _ResolvedJsonSchemaOutcome outcome = await effectiveCache
            ._resolvedHandle(
              normalizedId,
              () => _resolveInlineHandleOutcome(
                normalizedId,
                effectiveCache._workingOrRaw(normalizedId, bundled),
                schemas,
                requestService: requestService,
                cache: effectiveCache,
                relativePathResolver: resolvePath,
              ),
            );
        return _resolutionFromHandleOutcome(outcome, hasDollarSchema: true);
      }
      // Upstream `getOrAddSchemaHandle(id).getResolvedSchema()` reuses an
      // existing handle with content even when the current call has no request
      // service (e.g. a cache shared with an earlier host-enabled call).
      final _ResolvedJsonSchemaOutcome outcome = await effectiveCache
          ._resolvedHandle(
            normalizedId,
            () => _resolveRemoteHandleOutcome(
              normalizedId: normalizedId,
              // Pass the pre-normalization id: the ref resolver normalizes its
              // root URI exactly once (`normalizeId` is not idempotent for
              // canonical keys containing `%XX`, e.g. from `%25` escapes or
              // relative paths).
              schemaUri: schemaId,
              registry: schemas,
              requestService: requestService,
              cache: effectiveCache,
              relativePathResolver: resolvePath,
            ),
          );
      return _resolutionFromHandleOutcome(outcome, hasDollarSchema: true);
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
    // Upstream `getSchemaForResource` -> `createCombinedSchema`: several
    // matched `fileMatch` schemas materialize a synthetic handle
    // `schemaservice://combinedSchema/<encodeURIComponent(resource)>` whose
    // content is `{allOf: [{$ref: id}, ...]}`, and `getSchemaForResource`
    // returns that handle's `getResolvedSchema()` — the combined *content* is
    // the resolved schema root, not just a lifecycle artifact. Resolve it as
    // the root here: `resolveRefs` walks the `allOf` entries last-first
    // (LIFO, so branch root requests start in traversal order and an inline
    // branch's traversal-queued continuation starts before a pending remote
    // branch resumes; `_asyncHandleFor`/`_loadAsyncHandle` in
    // `json_schema_refs.dart` keep the upstream interleaving), each entry's
    // `$ref` goes through `resolveExternalLink` (delete `$ref`, merge the
    // branch content into the entry with root `id`/`$id` dropped, record
    // `combinedHandle -> branch` dependency, resolve the merged subtree with
    // the branch handle as local context; a failed load leaves `{}` and
    // records the wrapped "Problems loading reference" error). The resolved
    // `allOf` entries are returned as `schemas`; consumers rebuild the same
    // wrapper via `combinedSchema`, and matching keeps the empty failed-branch
    // entry / the default 2020-12 combined draft like upstream.
    if (schemaIds.length > 1) {
      // Upstream `getSchemaForResource` calls `createCombinedSchema(...)
      // .getResolvedSchema()` and caches that promise in
      // `cachedSchemaForResource` keyed by the document resource. A repeated
      // resolution of the same resource reuses the promise; after any
      // `resetSchema` (`onResourceChange` always clears
      // `cachedSchemaForResource`) or [JsonSchemaCache.clear] the resource
      // cache misses, `createCombinedSchema`'s `addSchemaHandle` replaces the
      // synthetic handle (a fresh handle without `resolvedSchema`, so
      // `_addCombinedSchemaHandle` drops the resolved-schema memo) and the
      // combined root is resolved again from the cached branch handles.
      final String rawCombinedId = _combinedSchemaHandleId(uri);
      final String combinedId = normalizeJsonSchemaId(rawCombinedId);
      final _ResolvedJsonSchemaOutcome outcome = await effectiveCache
          ._resolvedForResource(uri, schemaIds, () async {
            effectiveCache._addCombinedSchemaHandle(uri, schemaIds);
            final Map<String, Object?> combinedContent = effectiveCache
                .combinedSchemaContent(rawCombinedId)!;
            return effectiveCache._resolvedHandle(combinedId, () async {
              final JsonSchemaRefResolution result =
                  await _resolveSchemaRefsAsync(
                    // Pass the raw synthetic id: the ref resolver normalizes
                    // its root URI exactly once to the key the cache stores
                    // the combined handle under.
                    rawCombinedId,
                    combinedContent,
                    schemas,
                    requestService: requestService,
                    cache: effectiveCache,
                    relativePathResolver: resolvePath,
                  );
              return _ResolvedJsonSchemaOutcome(
                schemas: _combinedRootBranches(result.schema),
                errors: result.errors,
                unsupportedFeatures: result.unsupportedFeatures,
              );
            });
          });
      return _resolutionFromHandleOutcome(outcome, hasAssociatedSchema: true);
    }
    // A single matched `fileMatch` id: upstream `createCombinedSchema` returns
    // `getOrAddSchemaHandle(id)` itself (no synthetic allOf root), so the root
    // keeps its own `$schema` and draft-03 is rejected before `$ref`
    // resolution.
    final String id = schemaIds.single;
    final JsonSchemaAssociation? association = _lastAssociationForId(
      id,
      schemas,
    );
    // Upstream `getSchemaForResource` caches the resolved schema promise of
    // the single matched handle in `cachedSchemaForResource` per resource and
    // `getResolvedSchema()` memoizes it per handle: a retry reuses the old
    // resolved schema (no `$ref` resolution, no target reload) until the
    // handle or a recorded dependent is cleared.
    final _ResolvedJsonSchemaOutcome outcome = await effectiveCache
        ._resolvedForResource(uri, schemaIds, () async {
          // A cleared inline handle has lost its content (upstream
          // `clearSchema()` sets `unresolvedSchema = undefined`), so the
          // branch loads the URI from the host instead of using the
          // association schema.
          final bool inlineActive =
              association != null &&
              association.schema != null &&
              effectiveCache._isInlineHandleActive(id);
          if (inlineActive) {
            return effectiveCache._resolvedHandle(
              id,
              () => _resolveInlineHandleOutcome(
                association.uri,
                effectiveCache._workingOrRaw(id, association.schema!),
                schemas,
                requestService: requestService,
                cache: effectiveCache,
                relativePathResolver: resolvePath,
              ),
            );
          }
          // A matched association without inline content for a bundled
          // contribution id resolves the contribution handle in upstream
          // `schemasById` (`getOrAddSchemaHandle(id)`), no host load. If the
          // contribution handle was cleared, fall through to `loadSchema`.
          final Map<String, Object?>? bundled = effectiveCache
              .bundledContributionSchema(id);
          if (bundled != null) {
            return effectiveCache._resolvedHandle(
              id,
              () => _resolveInlineHandleOutcome(
                id,
                effectiveCache._workingOrRaw(id, bundled),
                schemas,
                requestService: requestService,
                cache: effectiveCache,
                relativePathResolver: resolvePath,
              ),
            );
          }
          // Upstream `getOrAddSchemaHandle(id)` reuses an existing handle with
          // content (a previous host load, a cached failure, or a materialized
          // no-service error) even if this call has no request service.
          return effectiveCache._resolvedHandle(
            id,
            () => _resolveRemoteHandleOutcome(
              normalizedId: id,
              schemaUri: association?.uri ?? id,
              registry: schemas,
              requestService: requestService,
              cache: effectiveCache,
              relativePathResolver: resolvePath,
            ),
          );
        });
    return _resolutionFromHandleOutcome(outcome, hasAssociatedSchema: true);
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

  /// Wraps one memoized resolved-handle outcome (upstream
  /// `SchemaHandle.getResolvedSchema()`) into the per-call
  /// [JsonSchemaResolution] flags: the resolved schema/errors/warnings belong
  /// to the handle, while `hasDollarSchema` / `hasAssociatedSchema` describe
  /// how this document selected it.
  static JsonSchemaResolution _resolutionFromHandleOutcome(
    _ResolvedJsonSchemaOutcome outcome, {
    bool hasDollarSchema = false,
    bool hasAssociatedSchema = false,
  }) {
    return JsonSchemaResolution(
      schemas: outcome.schemas,
      hasDollarSchema: hasDollarSchema,
      hasAssociatedSchema: hasAssociatedSchema,
      resolveErrors: outcome.errors.isEmpty ? const <String>[] : outcome.errors,
      resolveWarnings: _warningsFor(outcome.unsupportedFeatures),
    );
  }

  /// Resolved outcome for one inline/bundled handle whose `unresolvedSchema`
  /// content is already present (upstream `SchemaHandle.getResolvedSchema()`
  /// resolving its inline content): draft-03 is rejected before any `$ref`
  /// resolution with only its own error, otherwise the root's `$ref`s are
  /// dereferenced through [JsonSchemaRefResolver.resolveAsync] with the full
  /// association list as local registry.
  static Future<_ResolvedJsonSchemaOutcome> _resolveInlineHandleOutcome(
    String schemaUri,
    Map<String, Object?> schema,
    List<JsonSchemaAssociation> registry, {
    required JsonSchemaRequestService? requestService,
    required JsonSchemaCache cache,
    required JsonSchemaRelativePathResolver relativePathResolver,
  }) async {
    if (_isDraft03JsonSchema(schema)) {
      return const _ResolvedJsonSchemaOutcome(
        schemas: <Map<String, Object?>>[<String, Object?>{}],
        errors: <String>[_draft03UnsupportedError],
      );
    }
    final JsonSchemaRefResolution result = await _resolveSchemaRefsAsync(
      schemaUri,
      schema,
      registry,
      requestService: requestService,
      cache: cache,
      relativePathResolver: relativePathResolver,
    );
    return _ResolvedJsonSchemaOutcome(
      schemas: <Map<String, Object?>>[result.schema],
      errors: result.errors,
      unsupportedFeatures: result.unsupportedFeatures,
    );
  }

  /// Resolved outcome for one handle loaded through the host (or already
  /// cached / pending on [cache]): upstream `getUnresolvedSchema()` then
  /// `resolveSchemaContent`. Root load/parse errors prefix the `$ref` errors
  /// and are attached to the root handle (`rootErrors`) like upstream's
  /// `schemaToResolve.errors`; draft-03 returns only its own error (dropping
  /// load errors); a failed load (`schema == null`) keeps the port's
  /// empty-schema representation plus the load errors. The handle content is
  /// reused even when this call has no request service.
  static Future<_ResolvedJsonSchemaOutcome> _resolveRemoteHandleOutcome({
    required String normalizedId,
    required String schemaUri,
    required List<JsonSchemaAssociation> registry,
    required JsonSchemaRequestService? requestService,
    required JsonSchemaCache cache,
    required JsonSchemaRelativePathResolver relativePathResolver,
  }) async {
    _JsonSchemaLoadResult? cached = cache._cachedLoad(normalizedId);
    if (cached == null) {
      final Future<_JsonSchemaLoadResult>? pending = cache._pendingLoad(
        normalizedId,
      );
      if (pending != null) {
        // Upstream `getOrAddSchemaHandle(id).getUnresolvedSchema()` hands out
        // an existing pending promise to every caller; await it even when
        // this call has no request service of its own.
        cached = await pending;
      } else if (requestService == null) {
        // Upstream `loadSchema` resolves an `UnresolvedSchema` holding the
        // no-service error into the handle, so the handle stays in
        // `schemasById` with its `unresolvedSchema` present and a later
        // `resetSchema` reports true once (then false). Materialize it.
        final String error = cache._cacheUnavailableLoad(normalizedId);
        return _ResolvedJsonSchemaOutcome(
          schemas: const <Map<String, Object?>>[],
          errors: <String>[error],
        );
      } else {
        cached = await _loadJsonSchema(normalizedId, requestService, cache);
      }
    }
    final _JsonSchemaLoadResult loaded = cached;
    final Map<String, Object?>? schema = loaded.schema;
    if (schema == null) {
      return _ResolvedJsonSchemaOutcome(
        schemas: const <Map<String, Object?>>[],
        errors: loaded.errors,
      );
    }
    // Upstream `resolveSchemaContent` checks draft-03 before resolving refs
    // and returns only this error (dropping any load/parse error recorded
    // before resolution).
    if (_isDraft03JsonSchema(schema)) {
      return const _ResolvedJsonSchemaOutcome(
        schemas: <Map<String, Object?>>[<String, Object?>{}],
        errors: <String>[_draft03UnsupportedError],
      );
    }
    final JsonSchemaRefResolution result = await _resolveSchemaRefsAsync(
      schemaUri,
      cache._workingOrRaw(normalizedId, schema),
      registry,
      requestService: requestService,
      cache: cache,
      relativePathResolver: relativePathResolver,
      rootErrors: loaded.errors,
    );
    return _ResolvedJsonSchemaOutcome(
      schemas: <Map<String, Object?>>[result.schema],
      errors: <String>[...loaded.errors, ...result.errors],
      unsupportedFeatures: result.unsupportedFeatures,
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

  /// The resolved `allOf` entries of upstream's combined `fileMatch` root
  /// (`createCombinedSchema` content resolved as the schema root), in `allOf`
  /// order. Each entry is the branch node after `resolveExternalLink` deleted
  /// its `$ref` and merged the branch schema into it: a failed load leaves an
  /// empty `{}` entry (upstream merges `UnresolvedSchema({}, errors)`), and a
  /// branch root `id`/`$id` is not merged. Consumers wrap the list back into
  /// the identical `{allOf: [...]}` root via `combinedSchema`.
  static List<Map<String, Object?>> _combinedRootBranches(
    Map<String, Object?> combinedRoot,
  ) {
    final Object? allOf = combinedRoot['allOf'];
    if (allOf is List) {
      final List<Map<String, Object?>> branches = <Map<String, Object?>>[];
      for (final Object? branch in allOf) {
        if (branch is Map<String, Object?>) {
          branches.add(branch);
        } else if (branch is Map) {
          branches.add(<String, Object?>{
            for (final MapEntry<Object?, Object?> entry in branch.entries)
              entry.key.toString(): entry.value,
          });
        }
      }
      return branches;
    }
    return <Map<String, Object?>>[combinedRoot];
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
      // Upstream `registerExternalSchema` keeps one handle per normalized id,
      // so a later association with the same id replaces an earlier one.
      // `_RefResolutionSession._handleFor` returns the first matching source,
      // hence list associations last-first.
      for (final JsonSchemaAssociation association in registry.reversed)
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

  /// Synchronous part of the async `$ref` loader: the handle content for a
  /// target whose upstream `SchemaHandle.unresolvedSchema` promise is already
  /// resolved, or `null` when the target must be fetched from the host.
  ///
  /// Mirrors the checks of [_refLoadService] in the same order:
  ///   * a `$ref` to a bundled contribution id resolves the contribution handle
  ///     already in upstream `schemasById` (`getOrAddSchemaHandle`), no host
  ///     request; a cleared handle falls through to the request service / the
  ///     no-service error;
  ///   * a `$ref` naming the materialized multi-`fileMatch` synthetic id
  ///     resolves the combined handle content (a port extension: upstream keys
  ///     the handle by the raw synthetic id while `$ref`/`normalizeId` produce
  ///     the host-lowercased/decoded id, so upstream loads that URI from the
  ///     host instead); [uri] is already the normalized handle id;
  ///   * an existing handle with content (a previous host load or cached
  ///     failure, including a materialized no-service error) is reused by
  ///     upstream `getOrAddSchemaHandle(uri)` before `loadSchema` is consulted;
  ///   * a pending shared load in [cache] (the handle's `unresolvedSchema`
  ///     promise is in flight) is not synchronously available: this returns
  ///     `null`, and the async loader awaits the shared future even when the
  ///     current invocation has no request service (the per-call service is a
  ///     port extension; upstream has one service-wide request service);
  ///   * without a request service, `loadSchema` resolves an `UnresolvedSchema`
  ///     holding the "No schema request service available" error into the
  ///     handle immediately (`Promise.resolve`), so the failed target is
  ///     reset-able once too (unless a pending shared load exists, above).
  ///
  /// Answering these synchronously lets `JsonSchemaRefResolver` queue the link
  /// continuation during traversal, exactly like upstream's `.then` on an
  /// already-resolved handle promise; only a real host load pays the extra
  /// microtask turn.
  static JsonSchemaRefLoad? _refAvailableLoad(
    String uri,
    JsonSchemaRequestService? requestService,
    JsonSchemaCache cache,
  ) {
    final Map<String, Object?>? bundled = cache.bundledContributionSchema(uri);
    if (bundled != null) {
      return JsonSchemaRefLoad(schema: cache._workingOrRaw(uri, bundled));
    }
    final Map<String, Object?>? combined = cache._combinedHandles[uri];
    if (combined != null) {
      return JsonSchemaRefLoad(schema: cache._workingOrRaw(uri, combined));
    }
    final _JsonSchemaLoadResult? cached = cache._cachedLoad(uri);
    if (cached != null) {
      return JsonSchemaRefLoad(
        schema: cached.schema == null
            ? null
            : cache._workingOrRaw(uri, cached.schema!),
        errors: cached.errors,
      );
    }
    if (requestService == null) {
      // A pending shared load wins over the no-service error: upstream's
      // handle already has its `unresolvedSchema` promise, and this invocation
      // simply awaits it (the loader handles that case below).
      if (cache._pendingLoad(uri) != null) return null;
      return JsonSchemaRefLoad(
        schema: null,
        errors: <String>[cache._cacheUnavailableLoad(uri)],
      );
    }
    return null;
  }

  /// Loops for the async `$ref` resolver: an association with inline content
  /// is a locally registered handle (no request); anything else goes through
  /// the host request service and the per-service [JsonSchemaCache] (so
  /// transitive targets share the load cache and failures are cached too).
  /// Without a request service the loader returns upstream's "No schema
  /// request service available" load error, which the resolver wraps like a
  /// fetched schema's errors — unless the shared cache already has that target
  /// in flight, in which case it awaits the same future as any host-enabled
  /// caller (upstream handle promise sharing).
  static JsonSchemaRefLoadService _refLoadService(
    JsonSchemaRequestService? requestService,
    JsonSchemaCache cache,
  ) {
    return (String uri) async {
      final JsonSchemaRefLoad? available = _refAvailableLoad(
        uri,
        requestService,
        cache,
      );
      if (available != null) return available;
      final JsonSchemaRequestService? service = requestService;
      if (service == null) {
        // `_refAvailableLoad` only declines without a request service when a
        // pending shared load exists for the target.
        final _JsonSchemaLoadResult loaded = await cache._pendingLoad(uri)!;
        return JsonSchemaRefLoad(
          schema: loaded.schema == null
              ? null
              : cache._workingOrRaw(uri, loaded.schema!),
          errors: loaded.errors,
        );
      }
      final _JsonSchemaLoadResult loaded = await _loadJsonSchema(
        uri,
        service,
        cache,
      );
      return JsonSchemaRefLoad(
        schema: loaded.schema == null
            ? null
            : cache._workingOrRaw(uri, loaded.schema!),
        errors: loaded.errors,
      );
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
      // Last registration wins (upstream `schemasById[id]` is replaced by a
      // later association with the same id); `_handleFor` takes the first
      // matching source, so list associations last-first.
      for (final JsonSchemaAssociation association in registry.reversed)
        // A cleared inline handle no longer has content in upstream
        // `schemasById`: an external `$ref` to it goes through
        // `getOrAddSchemaHandle` → `getUnresolvedSchema` → `loadSchema`, so
        // omit it from the local registry and let the async loader fetch it.
        if (association.schema == null ||
            cache._isInlineHandleActive(normalizeJsonSchemaId(association.uri)))
          JsonSchemaSource(
            uri: association.uri,
            schema: association.schema == null
                ? null
                : cache._workingOrRaw(
                    normalizeJsonSchemaId(association.uri),
                    association.schema!,
                  ),
          ),
      // Bundled draft contribution handles still carrying content (an
      // association for the same id above takes precedence; a cleared
      // contribution is omitted so its `$ref` loads from the host).
      for (final String id in bundledJsonSchemaIds)
        if (cache._isInlineHandleActive(id))
          JsonSchemaSource(
            uri: id,
            schema: cache._workingOrRaw(id, bundledJsonSchemaBody(id)!),
          ),
    ];
    return JsonSchemaRefResolver.resolveAsync(
      schema,
      schemaUri: schemaUri,
      registry: sources,
      relativePathResolver: relativePathResolver,
      loadSchema: _refLoadService(requestService, cache),
      availableSchema: (String uri) =>
          _refAvailableLoad(uri, requestService, cache),
      onDependency: cache._recordDependency,
      onResolvedHandle: cache._storeWorkingContent,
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

/// One pending host load shared by every concurrent caller of the same
/// request URL on a [JsonSchemaCache] (upstream `SchemaHandle.unresolvedSchema`
/// promise). [generation] is the cache's load generation when it started;
/// [JsonSchemaCache.resetSchema]/[JsonSchemaCache.clear] bump the generation
/// and drop the entry so a late completion is ignored, while the callers
/// already awaiting [future] still receive the result they subscribed to.
class _InFlightSchemaLoad {
  _InFlightSchemaLoad(this.generation);

  final int generation;
  final Completer<_JsonSchemaLoadResult> completer =
      Completer<_JsonSchemaLoadResult>();

  Future<_JsonSchemaLoadResult> get future => completer.future;
}

/// Fully `$ref`-resolved schema for one upstream `SchemaHandle`
/// (`ResolvedSchema` shape as consumed by this port): the resolved root(s) plus
/// every resolve/load error and the unsupported-feature flags that build the
/// single upstream warning. Cached per handle by [JsonSchemaCache] behind
/// `SchemaHandle.getResolvedSchema()` so repeated resolutions reuse the same
/// resolved schema instead of re-running `resolveSchemaContent`.
class _ResolvedJsonSchemaOutcome {
  const _ResolvedJsonSchemaOutcome({
    required this.schemas,
    required this.errors,
    this.unsupportedFeatures = const <String>[],
  });

  /// Resolved schema roots: one entry for a `$schema` / single-`fileMatch`
  /// handle (empty when a host load failed, matching the port's
  /// "resolved but empty" representation), or the resolved `allOf` entries for
  /// a multi-`fileMatch` synthetic handle.
  final List<Map<String, Object?>> schemas;

  /// Upstream `ResolvedSchema.errors` (load/parse errors first, then `$ref`
  /// resolution errors; draft-03 replaces them with its own error).
  final List<String> errors;

  /// Upstream `usesUnsupportedFeatures` in insertion order; the resolver
  /// composes the single warning message via `_warningsFor`.
  final List<String> unsupportedFeatures;
}

/// One pending resolved-schema promise shared by every concurrent caller of
/// the same handle on a [JsonSchemaCache] (upstream
/// `SchemaHandle.resolvedSchema`). [generation] is the cache's resolved
/// generation for the handle when it started; [JsonSchemaCache.resetSchema] /
/// [JsonSchemaCache.clear] bump the generation and drop the entry, so a late
/// completion only reaches the callers already awaiting [future].
class _PendingResolvedSchema {
  _PendingResolvedSchema(this.generation);

  final int generation;
  final Completer<_ResolvedJsonSchemaOutcome> completer =
      Completer<_ResolvedJsonSchemaOutcome>();

  Future<_ResolvedJsonSchemaOutcome> get future => completer.future;

  void complete(_ResolvedJsonSchemaOutcome outcome) =>
      completer.complete(outcome);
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
///
/// In-flight loads are shared per [JsonSchemaCache] (one pending request per
/// final request URL, mirroring the single `unresolvedSchema` promise on
/// upstream's `SchemaHandle`): concurrent callers — including different
/// `resolveAsync` calls/resolver sessions sharing the cache — await the same
/// future and the host is asked once. The first caller starts the request
/// synchronously, so loads are not serialized and their start order still
/// follows the callers' traversal order. When a load settles its result is
/// stored in `_loaded` only if no [JsonSchemaCache.resetSchema] or
/// [JsonSchemaCache.clear] invalidated that request URL in the meantime; stale
/// completions still resolve the callers that already awaited them, but never
/// repopulate the cache.
Future<_JsonSchemaLoadResult> _loadJsonSchema(
  String requestedUri,
  JsonSchemaRequestService requestService,
  JsonSchemaCache cache,
) {
  final String requestUrl = _schemaRequestUrl(requestedUri);
  final _JsonSchemaLoadResult? cached = cache._loaded[requestUrl];
  if (cached != null) return Future<_JsonSchemaLoadResult>.value(cached);
  final _InFlightSchemaLoad? pending = cache._inFlightLoads[requestUrl];
  if (pending != null) return pending.future;
  final _InFlightSchemaLoad inFlight = _InFlightSchemaLoad(
    cache._loadGenerations[requestUrl] ?? 0,
  );
  cache._inFlightLoads[requestUrl] = inFlight;
  _completeJsonSchemaLoad(requestUrl, requestService, cache, inFlight);
  return inFlight.future;
}

/// Performs one host load for [inFlight] and settles its shared future.
///
/// The request is started synchronously by the caller (before this `async`
/// function's first `await`) so concurrent loads are not serialized. After the
/// response/parse result is known, the cache entry is written only when
/// [inFlight]'s generation is still current; a reset during the load bumped
/// the generation and removed the in-flight entry, leaving the late result
/// uncached and the pending entry untouched (it may already belong to a retry).
Future<void> _completeJsonSchemaLoad(
  String requestUrl,
  JsonSchemaRequestService requestService,
  JsonSchemaCache cache,
  _InFlightSchemaLoad inFlight,
) async {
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
  if ((cache._loadGenerations[requestUrl] ?? 0) == inFlight.generation) {
    cache._loaded[requestUrl] = result;
    if (identical(cache._inFlightLoads[requestUrl], inFlight)) {
      cache._inFlightLoads.remove(requestUrl);
    }
  }
  inFlight.completer.complete(result);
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
