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
//     or relative to the referencing schema's URI (`./shared.json#/...`).
//   * traversal order/keywords mirror upstream `traverseNodes`:
//     `additionalItems`, `additionalProperties`, `not`, `contains`,
//     `propertyNames`, `if`, `then`, `else`, `unevaluatedItems`,
//     `unevaluatedProperties`, `definitions`, `$defs`, `properties`,
//     `patternProperties`, `dependencies`, `dependentSchemas`, `anyOf`,
//     `allOf`, `oneOf`, `prefixItems`, and `items` (object or array form).
//
// Not supported (documented gaps): fetching remote schemas from the network,
// `$schema` bodies for the bundled draft meta-schemas (`http://json-schema.org/
// draft-07/schema#` etc.), `$recursiveRef`/`$dynamicRef`/`$recursiveAnchor`/
// `$dynamicAnchor` (upstream only records "unsupported feature" warnings for
// these), and relative `$schema` values on the document (this file only
// resolves references *inside* schemas; `JsonSchemaResolver` still matches the
// document's `$schema` as a literal id). Resolution errors are collected in
// [JsonSchemaRefResolution.errors]; `JsonSchemaResolver` exposes them on
// `JsonSchemaResolution.resolveErrors` and `JsonLanguageService.validate`
// reports the first one as a `SchemaResolveError` diagnostic (code 768, see
// `json_schema_validation.dart` and `json_language_service.dart`).
//
// Pure Dart: no Flutter, no controller, no `Document`.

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

/// Result of resolving `$ref`s in one schema root.
class JsonSchemaRefResolution {
  const JsonSchemaRefResolution({required this.schema, required this.errors});

  /// The resolved schema. This is a deep copy; the input map is unchanged.
  final Map<String, Object?> schema;

  /// Upstream-shaped resolve error messages (unresolved `$ref`s, duplicate
  /// anchors, external schemas without local content). Exposed on
  /// `JsonSchemaResolution.resolveErrors`; the first one becomes a
  /// `SchemaResolveError` diagnostic in `JsonLanguageService.validate`.
  final List<String> errors;
}

/// Resolves JSON Schema `$ref`s the way upstream `resolveSchemaContent` does.
class JsonSchemaRefResolver {
  const JsonSchemaRefResolver._();

  /// Resolves `$ref`s in [schema], using [schemaUri] as the schema's registered
  /// id (the base for relative external references) and [registry] as the set
  /// of locally registered schemas.
  ///
  /// Returns a new schema; [schema] and the registry maps are not modified.
  static JsonSchemaRefResolution resolve(
    Map<String, Object?> schema, {
    required String schemaUri,
    List<JsonSchemaSource> registry = const <JsonSchemaSource>[],
  }) {
    final _RefResolutionSession session = _RefResolutionSession(registry);
    return session.resolve(schema, schemaUri);
  }
}

/// Internal state of one resolution run: cloned handles for every schema the
/// run touches, plus the collected resolve errors.
class _RefResolutionSession {
  _RefResolutionSession(List<JsonSchemaSource> sources) : _sources = sources;

  final List<JsonSchemaSource> _sources;
  final Map<String, _SchemaHandle> _handlesByUri = <String, _SchemaHandle>{};
  final Map<int, _SchemaHandle> _handlesBySource = <int, _SchemaHandle>{};
  final List<String> _errors = <String>[];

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

      for (final Map<String, Object?> child in _childSchemas(next)) {
        if (!seen.contains(child)) toWalk.add(child);
      }
    }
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

  /// Upstream `workspaceContext.resolveRelativePath` from
  /// `extensions/json-language-features/server/src/jsonServer.ts`:
  /// `Utils.resolvePath(URI.parse(base), relativePath).toString()` where
  /// `base = resource.substring(0, resource.lastIndexOf('/') + 1)`.
  String _resolveRelativePath(String relativePath, String resource) {
    final int lastSlash = resource.lastIndexOf('/');
    final String base = lastSlash >= 0
        ? resource.substring(0, lastSlash + 1)
        : '';
    try {
      return Uri.parse(base).resolve(relativePath).toString();
    } catch (_) {
      return '$base$relativePath';
    }
  }

  _SchemaHandle? _handleFor(String normalizedUri) {
    final _SchemaHandle? existing = _handlesByUri[normalizedUri];
    if (existing != null) return existing;
    final String wantedResource = _normalizeResource(normalizedUri);
    for (int i = 0; i < _sources.length; i++) {
      final JsonSchemaSource source = _sources[i];
      final String sourceId = _normalizeId(source.uri);
      final bool matches =
          sourceId == normalizedUri ||
          _normalizeResource(sourceId) == wantedResource;
      if (!matches) continue;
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

  /// Upstream `normalizeId`: trim and remove trailing `#`.
  static String _normalizeId(String id) {
    String value = id.trim();
    while (value.endsWith('#')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  /// Upstream `normalizeResourceForMatching` subset: drop fragment/query and
  /// lowercase scheme and authority.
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

  /// Upstream `toDisplayString`: file URIs are shown as a filesystem path.
  static String _displayUri(String uri) {
    try {
      final Uri parsed = Uri.parse(uri);
      if (parsed.scheme == 'file') return parsed.toFilePath();
    } catch (_) {
      // Fall through to the raw URI.
    }
    return uri;
  }
}

class _SchemaHandle {
  _SchemaHandle(this.uri, this.schema);

  final String uri;

  /// The handle's schema root (a private deep copy). Resolution mutates it in
  /// place, mirroring upstream's resolved schema handle.
  final Map<String, Object?> schema;

  /// Lazily collected `$anchor` / `$id: '#foo'` map (upstream `handle.anchors`).
  Map<String, Map<String, Object?>>? anchors;
}
