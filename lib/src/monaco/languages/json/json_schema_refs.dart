// JSON Schema `$ref` resolution for the local JSON language core.
//
// Port of the `$ref` part of upstream
// `vscode-json-languageservice@5.3.11`
// `services/jsonSchemaService.js` `resolveSchemaContent` /
// `resolveRefs` / `mergeRef` / `findSectionByJSONPointer` /
// `findSchemaById` / `collectAnchors` /
// `resolveExternalLink`, with the VS Code JSON language server's
// `workspaceContext.resolveRelativePath` (see
// `extensions/json-language-features/server/src/jsonServer.ts`) used as the
// base for relative external references.
//
// Upstream resolves `$ref`s once, when a schema is loaded, by mutating the
// registered schema object in place: it deletes each `$ref` and merges the
// target's keys (except `id`/`$id`) into the node that carried the `$ref`.
// Completion, hover and document colors then run against the resolved schema.
// This port performs the same transformation on deep copies so caller-owned
// schema maps stay untouched.
//
// Upstream's `SchemaHandle.getResolvedSchema()` memoizes that resolved schema
// as a promise per handle and `getSchemaForResource` caches it in
// `cachedSchemaForResource`; `JsonSchemaResolver.resolveAsync` mirrors both on
// `JsonSchemaCache` (see `json_schema.dart`). This resolver stays stateless per
// run (it clones every supplied map and never mutates its arguments): nested
// `resolveExternalLink` targets start from the handle content supplied through
// `registry`/`availableSchema`/`loadSchema` (cloned), and
// `parentHandle.dependencies.add(target)` is recorded only after the target's
// `unresolvedSchema` promise resolves (upstream `resolveExternalLink`'s
// `.then`) — so resetting an in-flight target while a parent's resolved schema
// is pending does not clear the parent.
//
// Upstream also mutates each touched handle's `unresolvedSchema.schema` in
// place (shallow merges share nested maps, so resolving the combined root's
// allOf entry rewrites the branch handle's `properties.x`); wave140 models that
// without mutating caller input: the cache-backed `JsonSchemaResolver` supplies
// cache-owned working copies and an `onResolvedHandle` recorder, and this
// resolver reports every touched handle's final mutated working copy
// (`_handlesByUri`/`_asyncHandlesByKey`) after `resolveAsync` completes so the
// cache can keep it as that handle's mutated content for later resolutions.
//
// Supported:
//   * local JSON pointers: `#`, `#/definitions/person`, `#/$defs/tags`,
//     `~0`/`~1` escapes and `%xx` percent decoding (`decodeURIComponent`);
//   * local anchors: `#foo` resolved through `$anchor` or an `$id`/`id`
//     value of `#foo` (`collectAnchors`; the first node visited by the LIFO
//     traversal wins, later duplicates are reported as errors);
//   * chained references and recursive definitions (`$ref` targets that
//     contain `$ref`s, including a definition referencing itself);
//   * sibling keyword merge: `$ref` is removed and the target's keys are
//     merged over the node's remaining keys (`id`/`$id` are not merged);
//   * external references to another schema registered in the same
//     [JsonSchemaSource] registry, absolute (`https://...#/definitions/x`)
//     or relative to the referencing schema's URI (`./shared.json#/...`);
//   * transitive external references through [resolveAsync]: a referenced
//     remote schema is loaded through [JsonSchemaRefLoadService] and its own
//     absolute URI becomes the base for its relative `$ref`s. Nested remotes,
//     cache hits (via the loader supplied by `JsonSchemaResolver.resolveAsync`)
//     and cycles are handled. Like upstream `resolveExternalLink`
//     (`jsonSchemaService.js:368-383`), only the referenced section's merged
//     subtree is traversed (a `B#/definitions/used` reference never loads the
//     remote schemas referenced by other sections of B), nested loads are
//     started in traversal (LIFO) order, and every external link records a
//     direct `parentHandle -> target` dependency. Link continuations follow
//     upstream's promise reactions: a target whose handle content is already
//     resolved (registered inline/bundled handle, a cached host load, or the
//     port's combined handle) queues its continuation during traversal, while
//     a host load's continuation runs one microtask turn after the loader
//     returns (upstream `resolveExternalLink`'s `.then` on `loadSchema`'s
//     `requestService(url).then(...)`). That keeps the mixed-branch request
//     order `[remote root, earlier-inline nested, later-remote nested]` instead
//     of letting Dart's synchronous await propagation pull the remote branch's
//     nested load ahead of the inline branch's. `$id` is only used for
//     anchors (`$id: '#foo'`), never as a relative-ref base: upstream 5.3.11
//     resolves relative `$ref`s against the handle URI (the URL the schema was
//     requested/registered under), so this port does the same.
//   * traversal order/keywords mirror upstream `traverseNodes`:
//     `additionalItems`, `additionalProperties`, `not`, `contains`,
//     `propertyNames`, `if`, `then`, `else`, `unevaluatedItems`,
//     `unevaluatedProperties`, `definitions`, `$defs`, `properties`,
//     `patternProperties`, `dependencies`, `dependentSchemas`, `anyOf`,
//     `allOf`, `oneOf`, `prefixItems`, and `items` (object or array form).
//   * unsupported meta-schema feature tracking (upstream
//     `usesUnsupportedFeatures`): `$recursiveRef` and `$dynamicRef` are
//     recorded whenever `resolveRefs` walks a node (after dereferencing its
//     `$ref`s), and `$recursiveAnchor` / `$dynamicAnchor` are recorded while
//     `collectAnchors` walks a handle (so only when an anchor `$ref` actually
//     triggers `collectAnchors`, like upstream). The feature names keep the
//     upstream insertion order and are exposed on
//     [JsonSchemaRefResolution.unsupportedFeatures]; the resolver composes the
//     single upstream warning message (see `json_schema.dart`). The keywords
//     themselves are left in the schema untouched and ignored by validation,
//     exactly as upstream does.
//
// Not supported (documented gaps): remote loading through the *synchronous*
// `JsonSchemaRefResolver.resolve` entry point (it cannot await a host callback,
// so an external `$ref` inside a schema still has to point at a registered
// schema there; `JsonSchemaResolver.resolveAsync` uses [resolveAsync] and
// loads transitive remote targets through its request service). Bundled
// draft-04/draft-07 meta-schema bodies are supplied by `JsonSchemaResolver`
// as local registry sources / loader results (`bundled_meta_schemas.dart`), so
// a `$ref` to `http://json-schema.org/draft-07/schema#` resolves locally;
// direct `JsonSchemaRefResolver` callers pass any registry they want.
// Relative external `$ref`s are resolved with the caller-supplied
// `relativePathResolver` (default [resolveJsonSchemaRelativePath], the JSON
// server / Monaco worker `workspaceContext.resolveRelativePath`). Resolution
// errors are collected in [JsonSchemaRefResolution.errors];
// `JsonSchemaResolver` exposes them on `JsonSchemaResolution.resolveErrors` and
// `JsonLanguageService.validate` reports the first one as a
// `SchemaResolveError` diagnostic (code 768, see `json_schema_validation.dart`
// and `json_language_service.dart`).
//
// Pure Dart: no Flutter, no controller, no `Document`.

import 'json_schema_request.dart';

/// Registry entry for `$ref` resolution: a schema id and its locally available
/// content. [schema] is `null` when the schema is registered but not available
/// locally (upstream would try to load it).
///
/// Kept separate from `JsonSchemaAssociation` so this module has no imports.
class JsonSchemaSource {
  const JsonSchemaSource({required this.uri, this.schema});

  final String uri;
  final Map<String, Object?>? schema;
}

/// One schema load result for a transitive external `$ref` (upstream
/// `SchemaHandle.getUnresolvedSchema` / `loadSchema`).
///
/// [schema] is the parsed schema content, or `null` when no content could be
/// obtained ([errors] then holds the upstream load error). Parse/BOM errors
/// keep the partial schema, matching upstream's `UnresolvedSchema`.
class JsonSchemaRefLoad {
  const JsonSchemaRefLoad({
    required this.schema,
    this.errors = const <String>[],
  });

  final Map<String, Object?>? schema;
  final List<String> errors;
}

/// Async loader seam for transitive external `$ref` targets; receives the
/// resolved, normalized target URI (relative refs were resolved against the
/// referencing handle's URI before this callback).
typedef JsonSchemaRefLoadService = Future<JsonSchemaRefLoad> Function(
  String uri,
);

/// Synchronous lookup for an external `$ref` target whose handle content is
/// already available without a host request: upstream
/// `getOrAddSchemaHandle(uri)` returns a handle whose `unresolvedSchema`
/// promise is already resolved (a registered inline/bundled handle, a cached
/// host load, or the port's combined handle). Returning it lets
/// [JsonSchemaRefResolver.resolveAsync] queue the link continuation during
/// traversal, like upstream's `Promise.resolve(...).then(...)`; `null` means
/// the target has to be loaded through [JsonSchemaRefLoadService].
typedef JsonSchemaRefAvailableSchema = JsonSchemaRefLoad? Function(String uri);

/// Records one upstream `parentHandle.dependencies.add(targetUri)` edge; used
/// by `JsonSchemaCache.resetSchema` to invalidate dependent cached loads.
typedef JsonSchemaRefDependencyRecorder = void Function(
  String parentUri,
  String targetUri,
);

/// Receives the private, resolution-mutated schema of every handle a
/// [JsonSchemaRefResolver.resolveAsync] run touched, once the run has finished
/// (upstream `resolveSchemaContent` mutates each handle's
/// `unresolvedSchema.schema` in place, so later resolutions see that mutated
/// content). `uri` is the normalized handle URI and `schema` is the session's
/// working copy of the handle content; the map is shared with any merged
/// nested maps in the returned resolved root, so the observer may keep the map
/// as the handle's new raw (mutated) content without copying.
typedef JsonSchemaRefResolvedHandleRecorder = void Function(
  String uri,
  Map<String, Object?> schema,
);

/// Result of resolving `$ref`s in one schema root.
class JsonSchemaRefResolution {
  const JsonSchemaRefResolution({
    required this.schema,
    required this.errors,
    this.unsupportedFeatures = const <String>[],
  });

  /// The resolved schema. This is a deep copy; the input map is unchanged.
  final Map<String, Object?> schema;

  /// Upstream-shaped resolve error messages (unresolved `$ref`s, duplicate
  /// anchors, external schemas without local content). Exposed on
  /// `JsonSchemaResolution.resolveErrors`; the first one becomes a
  /// `SchemaResolveError` diagnostic in `JsonLanguageService.validate`.
  final List<String> errors;

  /// Upstream `usesUnsupportedFeatures` in insertion order: the meta-schema
  /// keywords (`$recursiveRef`, `$dynamicRef`, `$recursiveAnchor`,
  /// `$dynamicAnchor`) encountered while resolving this schema root.
  /// `JsonSchemaResolver` joins them into the single upstream
  /// "The schema uses meta-schema features (...) that are not yet supported by
  /// the validator." warning (`SchemaUnsupportedFeature`, code 769). Empty when
  /// no such feature was seen or when no anchor `$ref` triggered anchor
  /// collection.
  final List<String> unsupportedFeatures;
}

/// Resolves JSON Schema `$ref`s the way upstream `resolveSchemaContent` does.
class JsonSchemaRefResolver {
  const JsonSchemaRefResolver._();

  /// Resolves `$ref`s in [schema], using [schemaUri] as the schema's registered
  /// id (the base for relative external references) and [registry] as the set
  /// of locally registered schemas.
  ///
  /// [relativePathResolver] resolves relative external `$ref`s against the
  /// referenced schema's URI; `null` uses [resolveJsonSchemaRelativePath]
  /// (the JSON server / Monaco worker `workspaceContext.resolveRelativePath`).
  ///
  /// External targets not in [registry] report upstream's "No schema request
  /// service available" load error; use [resolveAsync] for host loading of
  /// transitive remote `$ref` targets.
  ///
  /// Returns a new schema; [schema] and the registry maps are not modified.
  static JsonSchemaRefResolution resolve(
    Map<String, Object?> schema, {
    required String schemaUri,
    List<JsonSchemaSource> registry = const <JsonSchemaSource>[],
    JsonSchemaRelativePathResolver? relativePathResolver,
  }) {
    final _RefResolutionSession session = _RefResolutionSession(
      registry,
      relativePathResolver ?? resolveJsonSchemaRelativePath,
    );
    return session.resolve(schema, schemaUri);
  }

  /// Async variant of [resolve] used by `JsonSchemaResolver.resolveAsync`:
  /// external references whose target is not in [registry] are fetched through
  /// [loadSchema] (upstream `SchemaHandle.getUnresolvedSchema`), merged, and
  /// their own relative `$ref`s are resolved against the *target* handle URI
  /// (upstream `resolveExternalLink` -> `resolveRefs(node, unresolvedSchema,
  /// referencedHandle)`). Nested remotes, external-load errors, cycles and
  /// dependency recording follow upstream `resolveSchemaContent`; the
  /// `_maxLinkDepth` guard keeps pathological cycles finite.
  ///
  /// [rootErrors] are the load errors of the root schema itself (upstream
  /// `resolveSchemaContent` starts with `schemaToResolve.errors`): they are
  /// attached to the root handle so a `$ref` back to the root reports the
  /// same `Problems loading reference` wrapper upstream would.
  ///
  /// [availableSchema] optionally answers targets whose handle content is
  /// already resolved without a host request (upstream `schemasById` handle
  /// with a resolved `unresolvedSchema` promise). Those links continue in the
  /// microtask turn queued during traversal; a [loadSchema] target continues
  /// one turn after its load settles, mirroring upstream's `loadSchema`
  /// `.then` chain and preserving request interleaving with inline branches.
  ///
  /// [onResolvedHandle] is called once per handle the run touched after
  /// resolution finishes (root handle plus every registry/available/loaded
  /// target), with the normalized handle URI and the session's private mutated
  /// working schema. `JsonSchemaResolver.resolveAsync` uses it to persist the
  /// upstream in-place mutation of each handle's `unresolvedSchema.schema`
  /// (wave140); the map is shared with the returned resolved root's nested maps.
  static Future<JsonSchemaRefResolution> resolveAsync(
    Map<String, Object?> schema, {
    required String schemaUri,
    List<JsonSchemaSource> registry = const <JsonSchemaSource>[],
    JsonSchemaRelativePathResolver? relativePathResolver,
    required JsonSchemaRefLoadService loadSchema,
    JsonSchemaRefAvailableSchema? availableSchema,
    JsonSchemaRefDependencyRecorder? onDependency,
    JsonSchemaRefResolvedHandleRecorder? onResolvedHandle,
    List<String> rootErrors = const <String>[],
  }) {
    final _RefResolutionSession session = _RefResolutionSession(
      registry,
      relativePathResolver ?? resolveJsonSchemaRelativePath,
      asyncLoader: loadSchema,
      availableSchema: availableSchema,
      onDependency: onDependency,
      onResolvedHandle: onResolvedHandle,
    );
    return session.resolveAsync(schema, schemaUri, rootErrors: rootErrors);
  }
}

/// Internal state of one resolution run: cloned handles for every schema the
/// run touches, plus the collected resolve errors.
class _RefResolutionSession {
  _RefResolutionSession(
    List<JsonSchemaSource> sources,
    this._relativePathResolver, {
    this._asyncLoader,
    this._availableSchema,
    this._onDependency,
    this._onResolvedHandle,
  }) : _sources = sources;

  final List<JsonSchemaSource> _sources;
  final JsonSchemaRelativePathResolver _relativePathResolver;
  final JsonSchemaRefLoadService? _asyncLoader;
  final JsonSchemaRefAvailableSchema? _availableSchema;
  final JsonSchemaRefDependencyRecorder? _onDependency;
  final JsonSchemaRefResolvedHandleRecorder? _onResolvedHandle;
  final Map<String, _SchemaHandle> _handlesByUri = <String, _SchemaHandle>{};
  final Map<int, _SchemaHandle> _handlesBySource = <int, _SchemaHandle>{};
  final Map<String, _SchemaHandle> _asyncHandlesByKey =
      <String, _SchemaHandle>{};
  // In-flight loads for this resolution session only. Upstream shares one
  // handle/promise across *all* callers through `schemasById`; cross-call /
  // cross-session dedupe for `JsonSchemaResolver.resolveAsync` (and
  // `JsonLanguageService.*Async`) is the request-level in-flight map on
  // `JsonSchemaCache`, which the supplied loader awaits. This session map still
  // keeps concurrent refs inside one resolution run from loading one target
  // twice (raw `JsonSchemaRefResolver.resolveAsync` callers have no cache).
  final Map<String, Future<_SchemaHandle>> _pendingAsyncHandles =
      <String, Future<_SchemaHandle>>{};
  final List<String> _errors = <String>[];
  final Set<String> _unsupportedFeatures = <String>{};

  /// Guards mutually recursive external references (pathological schemas; the
  /// upstream async handle cache has the same shape of problem).
  static const int _maxLinkDepth = 64;

  static final RegExp _absoluteLink = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://');

  JsonSchemaRefResolution resolve(
    Map<String, Object?> schema,
    String schemaUri,
  ) {
    final Map<String, Object?> root = _cloneSchema(schema);
    final String rootUri = _normalizeId(schemaUri);
    final _SchemaHandle rootHandle = _SchemaHandle(rootUri, root);
    // Upstream registers the document's schema handle under its id, so a
    // `$ref` to its own absolute URI resolves to the same handle.
    _handlesByUri[rootUri] = rootHandle;
    _resolveRefs(root, root, rootHandle, 0);
    return JsonSchemaRefResolution(
      schema: root,
      errors: List<String>.unmodifiable(_errors),
      unsupportedFeatures: List<String>.unmodifiable(_unsupportedFeatures),
    );
  }

  Future<JsonSchemaRefResolution> resolveAsync(
    Map<String, Object?> schema,
    String schemaUri, {
    List<String> rootErrors = const <String>[],
  }) async {
    final Map<String, Object?> root = _cloneSchema(schema);
    final String rootUri = _normalizeId(schemaUri);
    final _SchemaHandle rootHandle = _SchemaHandle(
      rootUri,
      root,
      errors: rootErrors,
    );
    _handlesByUri[rootUri] = rootHandle;
    _asyncHandlesByKey[_handleKey(rootUri)] = rootHandle;
    await _resolveRefsAsync(root, root, rootHandle, 0);
    // Upstream `resolveSchemaContent` mutated each touched handle's
    // `unresolvedSchema.schema` in place. Publish the final mutated working
    // copy of every handle this run touched so a cache-backed caller can keep
    // it as the handle's raw content (a later resolution then sees the
    // already-merged nested maps, e.g. the recreated combined handle reusing
    // an inline branch whose `$ref` was already replaced).
    final JsonSchemaRefResolvedHandleRecorder? recorder = _onResolvedHandle;
    if (recorder != null) {
      final Set<_SchemaHandle> observed = Set<_SchemaHandle>.identity();
      for (final _SchemaHandle handle in _handlesByUri.values) {
        if (observed.add(handle)) recorder(handle.uri, handle.schema);
      }
      for (final _SchemaHandle handle in _asyncHandlesByKey.values) {
        if (observed.add(handle)) recorder(handle.uri, handle.schema);
      }
    }
    return JsonSchemaRefResolution(
      schema: root,
      errors: List<String>.unmodifiable(_errors),
      unsupportedFeatures: List<String>.unmodifiable(_unsupportedFeatures),
    );
  }

  // -------------------------------------------------------------------------
  // Resolution traversal (upstream `traverseNodes` + `resolveRefs`).
  // -------------------------------------------------------------------------

  void _resolveRefs(
    Map<String, Object?> root,
    Map<String, Object?> parentRoot,
    _SchemaHandle parentHandle,
    int depth,
  ) {
    if (depth > _maxLinkDepth) return;
    final List<Map<String, Object?>> toWalk = <Map<String, Object?>>[root];
    final Set<Map<String, Object?>> seen = Set<Map<String, Object?>>.identity();
    while (toWalk.isNotEmpty) {
      final Map<String, Object?> next = toWalk.removeLast();
      if (!seen.add(next)) continue;

      final Set<String> seenRefs = <String>{};
      while (true) {
        final Object? refValue = next[r'$ref'];
        if (refValue is! String || refValue.isEmpty) break;
        final String ref = refValue;
        // Upstream deletes `$ref` before resolving; a failed reference leaves
        // the node without the `$ref` key.
        next.remove(r'$ref');
        final int hashIndex = ref.indexOf('#');
        final String uriPart = hashIndex >= 0
            ? ref.substring(0, hashIndex)
            : ref;
        final String refSegment = hashIndex >= 0
            ? ref.substring(hashIndex + 1)
            : '';
        if (uriPart.isNotEmpty) {
          // Upstream returns from the traversal callback after scheduling an
          // external link; the referenced schema is resolved from the merged
          // node with the external schema as context.
          _resolveExternalLink(
            next,
            uriPart,
            refSegment,
            parentHandle,
            depth + 1,
          );
          break;
        }
        if (seenRefs.add(ref)) {
          _mergeRef(next, parentRoot, parentHandle, refSegment);
        }
      }

      // Upstream `resolveRefs` checks these after dereferencing `$ref`s.
      if (_truthy(next[r'$recursiveRef'])) {
        _unsupportedFeatures.add(r'$recursiveRef');
      }
      if (_truthy(next[r'$dynamicRef'])) {
        _unsupportedFeatures.add(r'$dynamicRef');
      }

      for (final Map<String, Object?> child in _childSchemas(next)) {
        if (!seen.contains(child)) toWalk.add(child);
      }
    }
  }

  // -------------------------------------------------------------------------
  // Async resolution traversal (upstream `resolveRefs` with `openPromises`).
  // -------------------------------------------------------------------------

  /// Mirrors upstream `resolveRefs`: `traverseNodes` schedules every external
  /// link found in the current tree (in LIFO traversal order, so requests start
  /// in that order), then awaits all of them. Local refs are resolved inline
  /// exactly like the synchronous path. Each external link recursively
  /// resolves the merged subtree with the referenced handle as its parent
  /// context before its own future completes. Link continuations keep
  /// upstream's promise-reaction order: a registered/available handle resumes
  /// in the microtask queued during traversal, a host-loaded handle one turn
  /// after its loader returns (see `_asyncHandleFor`/`_loadAsyncHandle`).
  Future<void> _resolveRefsAsync(
    Map<String, Object?> root,
    Map<String, Object?> parentRoot,
    _SchemaHandle parentHandle,
    int depth,
  ) async {
    if (depth > _maxLinkDepth) return;
    final List<Map<String, Object?>> toWalk = <Map<String, Object?>>[root];
    final Set<Map<String, Object?>> seen = Set<Map<String, Object?>>.identity();
    final List<Future<void>> openLinks = <Future<void>>[];
    while (toWalk.isNotEmpty) {
      final Map<String, Object?> next = toWalk.removeLast();
      if (!seen.add(next)) continue;

      final Set<String> seenRefs = <String>{};
      while (true) {
        final Object? refValue = next[r'$ref'];
        if (refValue is! String || refValue.isEmpty) break;
        final String ref = refValue;
        next.remove(r'$ref');
        final int hashIndex = ref.indexOf('#');
        final String uriPart = hashIndex >= 0
            ? ref.substring(0, hashIndex)
            : ref;
        final String refSegment = hashIndex >= 0
            ? ref.substring(hashIndex + 1)
            : '';
        if (uriPart.isNotEmpty) {
          openLinks.add(
            _resolveExternalLinkAsync(
              next,
              uriPart,
              refSegment,
              parentHandle,
              depth + 1,
            ),
          );
          break;
        }
        if (seenRefs.add(ref)) {
          _mergeRef(next, parentRoot, parentHandle, refSegment);
        }
      }

      if (_truthy(next[r'$recursiveRef'])) {
        _unsupportedFeatures.add(r'$recursiveRef');
      }
      if (_truthy(next[r'$dynamicRef'])) {
        _unsupportedFeatures.add(r'$dynamicRef');
      }

      for (final Map<String, Object?> child in _childSchemas(next)) {
        if (!seen.contains(child)) toWalk.add(child);
      }
    }
    if (openLinks.isNotEmpty) {
      await Future.wait(openLinks);
    }
  }

  /// Upstream `resolveExternalLink` for one `$ref` target: resolve relative
  /// URIs against [parentHandle]'s URI (the *referencing* schema's handle, not
  /// the document URI and not `$id`), load through the async loader when the
  /// target is not registered locally, report upstream's wrapped load error,
  /// merge the target section, then resolve the merged subtree with the target
  /// handle as parent context.
  Future<void> _resolveExternalLinkAsync(
    Map<String, Object?> next,
    String uri,
    String refSegment,
    _SchemaHandle parentHandle,
    int depth,
  ) async {
    if (depth > _maxLinkDepth) return;
    String target = uri;
    if (!_absoluteLink.hasMatch(uri)) {
      target = _resolveRelativePath(uri, parentHandle.uri);
    }
    target = _normalizeId(target);
    final _SchemaHandle? handle = await _asyncHandleFor(target);
    if (handle == null) {
      final String loc = refSegment.isEmpty ? target : '$target#$refSegment';
      _errors.add(
        "Problems loading reference '$loc': Unable to load schema from "
        "'${_displayUri(target)}'. No schema request service available",
      );
      if (refSegment.isNotEmpty) {
        _errors.add("\$ref '$refSegment' in '$target' can not be resolved.");
      }
      return;
    }
    // Upstream `parentHandle.dependencies.add(uri)` happens for every resolved
    // external link (successful or failed), so cache invalidation can walk
    // dependents transitively.
    _onDependency?.call(parentHandle.uri, target);
    if (handle.errors.isNotEmpty) {
      final String loc = refSegment.isEmpty ? target : '$target#$refSegment';
      _errors.add("Problems loading reference '$loc': ${handle.errors.first}");
    }
    _mergeRef(next, handle.schema, handle, refSegment);
    await _resolveRefsAsync(next, handle.schema, handle, depth + 1);
  }

  /// Returns the handle for an external target in the async path: an existing
  /// root/registered/loaded handle first, then a target whose content is
  /// synchronously available without a host request (`availableSchema`:
  /// upstream `schemasById` handle with a resolved `unresolvedSchema` promise,
  /// e.g. a cached load), then the shared in-flight load for the same
  /// canonical target *within this resolution session* (upstream
  /// `getOrAddSchemaHandle` returns the same handle while its
  /// `unresolvedSchema` promise is pending; cross-session/cross-call sharing
  /// happens in the loader's `JsonSchemaCache`, see `_pendingAsyncHandles`),
  /// then a new load through the async loader.
  ///
  /// Returning an already-available handle from this `async` function still
  /// completes its future in the microtask queued at the traversal call, like
  /// upstream's `.then` on an already-resolved promise; only the host-load
  /// path pays the extra `_loadAsyncHandle` turn.
  Future<_SchemaHandle?> _asyncHandleFor(String target) async {
    final _SchemaHandle? rooted = _handlesByUri[target];
    if (rooted != null) return rooted;
    final _SchemaHandle? registered = _handleFor(target);
    if (registered != null) {
      _asyncHandlesByKey[_handleKey(target)] = registered;
      return registered;
    }
    final String key = _handleKey(target);
    final _SchemaHandle? loaded = _asyncHandlesByKey[key];
    if (loaded != null) return loaded;
    final JsonSchemaRefLoad? available = _availableSchema?.call(target);
    if (available != null) return _handleFromLoad(target, key, available);
    final JsonSchemaRefLoadService? loader = _asyncLoader;
    if (loader == null) return null;
    final Future<_SchemaHandle>? pending = _pendingAsyncHandles[key];
    if (pending != null) return pending;
    final Future<_SchemaHandle> load = _loadAsyncHandle(target, key, loader);
    _pendingAsyncHandles[key] = load;
    return load;
  }

  Future<_SchemaHandle> _loadAsyncHandle(
    String target,
    String key,
    JsonSchemaRefLoadService loader,
  ) async {
    final JsonSchemaRefLoad loaded = await loader(target);
    // Upstream `loadSchema` is `requestService(url).then(...)` and
    // `resolveExternalLink` chains its own `.then` on that returned promise:
    // the link continuation runs one microtask turn after the host response,
    // not in the same reaction. Dart resumes all awaiters synchronously inside
    // the microtask that completes the future, so without this turn a loading
    // remote branch would resume before an inline branch whose continuation
    // was queued during traversal (upstream `[f2, a-nested, b-nested]`, port
    // `[f2, b-nested, a-nested]`). One explicit turn restores the upstream
    // interleaving; every link waiting on the same pending load keeps sharing
    // this one load future (concurrent request dedupe within the session; the
    // loader's `JsonSchemaCache` shares the host request across calls).
    await Future<void>.microtask(() {});
    return _handleFromLoad(target, key, loaded);
  }

  /// Materializes the handle for one [loaded] schema result: clones the
  /// content (an unavailable load merges `{}` like upstream's
  /// `UnresolvedSchema({}, errors)`) and stores it under both its normalized
  /// target and handle key so later references reuse it without a request.
  _SchemaHandle _handleFromLoad(
    String target,
    String key,
    JsonSchemaRefLoad loaded,
  ) {
    final Map<String, Object?> raw = loaded.schema == null
        ? <String, Object?>{}
        : _cloneSchema(loaded.schema!);
    final _SchemaHandle handle = _SchemaHandle(
      target,
      raw,
      errors: loaded.errors,
    );
    _handlesByUri[target] = handle;
    _asyncHandlesByKey[key] = handle;
    return handle;
  }

  /// Schema-bearing children in upstream `traverseNodes` collection order.
  Iterable<Map<String, Object?>> _childSchemas(
    Map<String, Object?> node,
  ) sync* {
    for (final String key in const <String>[
      'additionalItems',
      'additionalProperties',
      'not',
      'contains',
      'propertyNames',
      'if',
      'then',
      'else',
      'unevaluatedItems',
      'unevaluatedProperties',
    ]) {
      final Object? value = node[key];
      if (value is Map) yield _asMap(value);
    }
    for (final String key in const <String>[
      'definitions',
      r'$defs',
      'properties',
      'patternProperties',
      'dependencies',
      'dependentSchemas',
    ]) {
      final Object? value = node[key];
      if (value is Map) {
        for (final MapEntry<Object?, Object?> entry in value.entries) {
          if (entry.value is Map) yield _asMap(entry.value);
        }
      }
    }
    for (final String key in const <String>[
      'anyOf',
      'allOf',
      'oneOf',
      'prefixItems',
    ]) {
      final Object? value = node[key];
      if (value is List) {
        for (final Object? entry in value) {
          if (entry is Map) yield _asMap(entry);
        }
      }
    }
    final Object? items = node['items'];
    if (items is List) {
      for (final Object? entry in items) {
        if (entry is Map) yield _asMap(entry);
      }
    } else if (items is Map) {
      yield _asMap(items);
    }
  }

  // -------------------------------------------------------------------------
  // Reference merging (upstream `mergeRef`, `merge`, pointer/anchor lookup).
  // -------------------------------------------------------------------------

  void _mergeRef(
    Map<String, Object?> target,
    Map<String, Object?> sourceRoot,
    _SchemaHandle sourceHandle,
    String refSegment,
  ) {
    final Object? section = _sectionFor(sourceRoot, sourceHandle, refSegment);
    if (section == null || !_truthy(section)) {
      _errors.add(
        "\$ref '$refSegment' in '${sourceHandle.uri}' can not be resolved.",
      );
      return;
    }
    if (section is Map) _merge(target, section);
  }

  Object? _sectionFor(
    Map<String, Object?> sourceRoot,
    _SchemaHandle sourceHandle,
    String refSegment,
  ) {
    if (refSegment.isEmpty) return sourceRoot;
    if (refSegment.startsWith('/')) {
      return _findSectionByJsonPointer(sourceRoot, refSegment);
    }
    return _findSchemaByAnchor(sourceRoot, sourceHandle, refSegment);
  }

  /// Upstream `findSectionByJSONPointer`: strip the leading `/`, percent-decode
  /// the whole path, split on `/`, unescape `~1` then `~0`, and walk maps (or
  /// list indices, which JavaScript happens to support through `current[part]`).
  Object? _findSectionByJsonPointer(Map<String, Object?> root, String path) {
    String decoded;
    try {
      decoded = Uri.decodeComponent(path);
    } catch (_) {
      return null;
    }
    if (decoded.startsWith('/')) decoded = decoded.substring(1);
    Object? current = root;
    for (final String rawPart in decoded.split('/')) {
      final String part = rawPart.replaceAll('~1', '/').replaceAll('~0', '~');
      if (current is Map) {
        if (!current.containsKey(part)) return null;
        current = current[part];
      } else if (current is List) {
        final int? index = int.tryParse(part);
        if (index == null || index < 0 || index >= current.length) {
          return null;
        }
        current = current[index];
      } else {
        return null;
      }
      // Upstream's `.some` callback stops as soon as `current` is falsy and
      // returns that value (so a `false` pointer target counts as unresolved).
      if (!_truthy(current)) return current;
    }
    return current;
  }

  Object? _findSchemaByAnchor(
    Map<String, Object?> sourceRoot,
    _SchemaHandle sourceHandle,
    String refSegment,
  ) {
    final Map<String, Map<String, Object?>> anchors = sourceHandle.anchors ??=
        _collectAnchors(sourceRoot);
    return anchors[refSegment];
  }

  /// Upstream `collectAnchors`: walk all schema nodes; an anchor is the part
  /// after `#` of a truthy `$id` (or `id` fallback) string starting with `#`,
  /// otherwise `$anchor`. Duplicate anchors are an error; the first node
  /// visited by the LIFO traversal wins (so the last map entry is seen first).
  Map<String, Map<String, Object?>> _collectAnchors(Map<String, Object?> root) {
    final Map<String, Map<String, Object?>> result =
        <String, Map<String, Object?>>{};
    final List<Map<String, Object?>> toWalk = <Map<String, Object?>>[root];
    final Set<Map<String, Object?>> seen = Set<Map<String, Object?>>.identity();
    while (toWalk.isNotEmpty) {
      final Map<String, Object?> next = toWalk.removeLast();
      if (!seen.add(next)) continue;
      final Object? id = _truthy(next[r'$id']) ? next[r'$id'] : next['id'];
      String? anchor;
      if (id is String && id.startsWith('#')) {
        anchor = id.substring(1);
      } else {
        final Object? explicitAnchor = next[r'$anchor'];
        if (explicitAnchor is String) anchor = explicitAnchor;
      }
      if (anchor != null && anchor.isNotEmpty) {
        if (result.containsKey(anchor)) {
          _errors.add("Duplicate anchor declaration: '$anchor'");
        } else {
          result[anchor] = next;
        }
      }
      // Upstream `collectAnchors` records these; since anchors are collected
      // lazily (only for a non-pointer anchor `$ref`), the warning appears
      // only when anchor collection actually happened.
      if (_truthy(next[r'$recursiveAnchor'])) {
        _unsupportedFeatures.add(r'$recursiveAnchor');
      }
      if (_truthy(next[r'$dynamicAnchor'])) {
        _unsupportedFeatures.add(r'$dynamicAnchor');
      }
      for (final Map<String, Object?> child in _childSchemas(next)) {
        if (!seen.contains(child)) toWalk.add(child);
      }
    }
    return result;
  }

  /// Upstream `merge(target, section)`: copy every key except `id`/`$id`.
  void _merge(Map<String, Object?> target, Map<Object?, Object?> section) {
    for (final MapEntry<Object?, Object?> entry in section.entries) {
      final String key = entry.key.toString();
      if (key == 'id' || key == r'$id') continue;
      target[key] = entry.value;
    }
  }

  // -------------------------------------------------------------------------
  // External references (upstream `resolveExternalLink`).
  // -------------------------------------------------------------------------

  void _resolveExternalLink(
    Map<String, Object?> next,
    String uri,
    String refSegment,
    _SchemaHandle parentHandle,
    int depth,
  ) {
    if (depth > _maxLinkDepth) return;
    String target = uri;
    // Upstream only treats `scheme://...` links as absolute; everything else
    // (including `./x.json`, `../x.json`, `x.json`, `/x.json`) is resolved
    // against the referencing schema's handle URI by the server context.
    if (!_absoluteLink.hasMatch(uri)) {
      target = _resolveRelativePath(uri, parentHandle.uri);
    }
    target = _normalizeId(target);
    final _SchemaHandle? handle = _handleFor(target);
    if (handle == null) {
      final String loc = refSegment.isEmpty ? target : '$target#$refSegment';
      _errors.add(
        "Problems loading reference '$loc': Unable to load schema from "
        "'${_displayUri(target)}'. No schema request service available",
      );
      // Upstream merges an empty `{}` unresolved schema; a whole-schema
      // reference therefore merges nothing and records no second error, while
      // a pointer/anchor reference cannot be found.
      if (refSegment.isNotEmpty) {
        _errors.add("\$ref '$refSegment' in '$target' can not be resolved.");
      }
      return;
    }
    _mergeRef(next, handle.schema, handle, refSegment);
    // Upstream resolves refs in the merged node with the external schema's
    // root as the local-reference context.
    _resolveRefs(next, handle.schema, handle, depth + 1);
  }

  /// Upstream `workspaceContext.resolveRelativePath`; defaults to
  /// [resolveJsonSchemaRelativePath].
  String _resolveRelativePath(String relativePath, String resource) {
    return _relativePathResolver(relativePath, resource);
  }

  _SchemaHandle? _handleFor(String normalizedUri) {
    final _SchemaHandle? existing = _handlesByUri[normalizedUri];
    if (existing != null) return existing;
    for (int i = 0; i < _sources.length; i++) {
      final JsonSchemaSource source = _sources[i];
      final String sourceId = _normalizeId(source.uri);
      // Upstream `getOrAddSchemaHandle(uri)` looks up `schemasById[uri]` by
      // the exact normalized handle id (query and fragment included): the
      // port's local registry of registered sources mirrors that map. A
      // resource-only match would wrongly reuse e.g. a `?v=1` inline schema
      // for a `?v=2` reference, or the `schema.json#frag` handle for a
      // `schema.json` reference (upstream loads the latter and fails when it
      // is not configured).
      if (sourceId != normalizedUri) continue;
      if (_handlesBySource.containsKey(i)) return _handlesBySource[i];
      final Map<String, Object?>? schema = source.schema;
      if (schema == null) continue;
      final _SchemaHandle handle = _SchemaHandle(
        sourceId,
        _cloneSchema(schema),
      );
      _handlesBySource[i] = handle;
      _handlesByUri[normalizedUri] = handle;
      _handlesByUri[sourceId] = handle;
      return handle;
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Small helpers shared with upstream semantics.
  // -------------------------------------------------------------------------

  static Map<String, Object?> _asMap(Object? value) {
    if (value is Map<String, Object?>) return value;
    final Map<Object?, Object?> raw = value! as Map<Object?, Object?>;
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        entry.key.toString(): entry.value,
    };
  }

  static Map<String, Object?> _cloneSchema(Map<Object?, Object?> schema) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in schema.entries)
        entry.key.toString(): _cloneValue(entry.value),
    };
  }

  static Object? _cloneValue(Object? value) {
    if (value is Map) return _cloneSchema(value);
    if (value is List) {
      return <Object?>[for (final Object? entry in value) _cloneValue(entry)];
    }
    return value;
  }

  /// JavaScript truthiness, as used by upstream's `if (section)` checks.
  static bool _truthy(Object? value) {
    if (value == null || value == false) return false;
    if (value is num) return value != 0;
    if (value is String) return value.isNotEmpty;
    return true;
  }

  /// Upstream `normalizeId` (`URI.parse(id).toString(true)`, raw input on an
  /// invalid URI): see `normalizeJsonSchemaId` in `json_schema_request.dart`.
  static String _normalizeId(String id) {
    return normalizeJsonSchemaId(id);
  }

  /// Async handle key: upstream keys handles by the exact `normalizeId`
  /// result (`schemasById[id]`), so every call site passes an already
  /// normalized id and no further case-folding happens here. Scheme case is
  /// preserved (as in `vscode-uri`), the authority is already lowercased and
  /// the query/fragment stay part of the key. Normalizing again here would
  /// decode canonical `%XX` a second time.
  static String _handleKey(String normalizedUri) {
    return normalizedUri;
  }

  /// Upstream `toDisplayString`: file URIs are shown as a filesystem path.
  static String _displayUri(String uri) => jsonSchemaDisplayUri(uri);
}

class _SchemaHandle {
  _SchemaHandle(this.uri, this.schema, {this.errors = const <String>[]});

  final String uri;

  /// The handle's schema root (a private deep copy). Resolution mutates it in
  /// place, mirroring upstream's resolved schema handle.
  final Map<String, Object?> schema;

  /// Upstream `UnresolvedSchema.errors` for this handle (empty for locally
  /// registered schemas and root schemas without load errors).
  final List<String> errors;

  /// Lazily collected `$anchor` / `$id: '#foo'` map (upstream `handle.anchors`).
  Map<String, Map<String, Object?>>? anchors;
}
