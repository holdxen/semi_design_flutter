// Owner-scoped markers (diagnostics) for editor models.
//
// Port of the data/notification half of VS Code's marker service:
//   * `src/vs/platform/markers/common/markers.ts` (`IMarkerData`, `IMarker`,
//     `MarkerSeverity`, `MarkerTag`, `IRelatedInformation`, read filters);
//   * `src/vs/platform/markers/common/markerService.ts` (`MarkerService`:
//     owner/resource partitioning, `changeOne`/`changeAll`/`remove`/`read`,
//     marker sanitisation and `onMarkerChanged`).
//
// Dart differences (D1 in PORTING_MONACO_MANIFEST.json accepts API shape
// differences):
//   * A resource is any host object (a `Document`, a `Uri`, a `MonacoModel`,
//     ...). `MarkerService` partitions by that object's equality: `Uri` keys
//     compare by value, `Document` keys by identity. `Monaco` maps its
//     `MonacoModel.document` keys back to models for `onDidChangeMarkers`.
//   * The change event is synchronous per operation (upstream
//     `onMarkerChanged` uses a `MicrotaskEmitter` that merges changes in a
//     microtask); existing Dart callers/tests rely on synchronous listeners.
//   * Platform-only pieces are not ported: resource filters
//     (`installResourceFilter`), `getStatistics`, `isSourceTruncated`,
//     `IMarkerData.makeKey`.
//
// Marker identity matters: replacing one owner's list keeps the stored
// `MarkerData` instances of the other owners intact. Upstream
// `MarkerDecorations` diffs markers by reference for exactly this reason.

import '../textbuffer/range.dart';

/// Upstream `MarkerSeverity` numeric values (`Hint=1, Info=2, Warning=4,
/// Error=8`), plus `MarkerSeverity.compare(a, b) = b - a`.
enum MarkerSeverity {
  hint(1),
  info(2),
  warning(4),
  error(8);

  const MarkerSeverity(this.value);

  /// Numeric value used by upstream; also the bit used by upstream's
  /// `severities` read filter.
  final int value;

  /// Upstream `MarkerSeverity.compare`: error (8) sorts before warning (4),
  /// info (2) and hint (1).
  static int compare(MarkerSeverity a, MarkerSeverity b) => b.value - a.value;

  /// Upstream `MarkerSeverity.toString(a)` (`_displayStrings[a] || ''`).
  ///
  /// Upstream only maps `Error`/`Warning`/`Info`; `Hint` and any unknown value
  /// render as the empty string (upstream comment: "hints don't have a display
  /// string"). Preserved verbatim so `MarkerData.makeKey` matches upstream keys.
  String get displayString => switch (this) {
    MarkerSeverity.error => 'Error',
    MarkerSeverity.warning => 'Warning',
    MarkerSeverity.info => 'Info',
    MarkerSeverity.hint => '',
  };

  /// Upstream `MarkerSeverity.toStringPlural(a)`.
  String get displayStringPlural => switch (this) {
    MarkerSeverity.error => 'Errors',
    MarkerSeverity.warning => 'Warnings',
    MarkerSeverity.info => 'Infos',
    MarkerSeverity.hint => '',
  };
}

/// Upstream `MarkerTag` (`Unnecessary = 1`, `Deprecated = 2`).
enum MarkerTag {
  unnecessary(1),
  deprecated(2);

  const MarkerTag(this.value);

  final int value;
}

/// Upstream `IRelatedInformation`: a related location attached to a marker.
class MarkerRelatedInformation {
  const MarkerRelatedInformation({
    required this.resource,
    required this.message,
    required this.range,
  });

  /// URI of the related resource.
  final Uri resource;
  final String message;
  final Range range;
}

/// A problem/warning/etc. published by an owner for one resource.
///
/// Mirrors upstream `IMarkerData` (`range` replaces the four line/column
/// fields; `tags`, `relatedInformation`, `modelVersionId` and `origin` are
/// optional like upstream).
class MarkerData {
  const MarkerData({
    required this.range,
    required this.severity,
    required this.message,
    this.source,
    this.code,
    this.tags = const <MarkerTag>{},
    this.relatedInformation = const <MarkerRelatedInformation>[],
    this.modelVersionId,
    this.origin,
  });

  final Range range;
  final MarkerSeverity severity;
  final String message;
  final String? source;
  final Object? code;

  /// Upstream `tags` (`Unnecessary` / `Deprecated`). Carried and preserved by
  /// the service; upstream does not filter reads by tag.
  final Set<MarkerTag> tags;

  /// Upstream `relatedInformation`.
  final List<MarkerRelatedInformation> relatedInformation;

  /// Upstream `modelVersionId`, preserved as-is.
  final int? modelVersionId;

  /// Upstream `origin`, preserved as-is.
  final String? origin;

  /// Upstream `IMarkerData.makeKey`: a `¦`-joined identity string used by
  /// `markersModel.ts` / `taskProblemMonitor.ts` to diff markers across
  /// refreshes.
  ///
  /// Equivalent to [makeKeyOptionalMessage] with `useMessage: true` (upstream
  /// `makeKey` is literally `makeKeyOptionalMessage(markerData, true)`).
  String makeKey() => makeKeyOptionalMessage(true);

  /// Upstream `IMarkerData.makeKeyOptionalMessage`.
  ///
  /// Ported field-for-field from `src/vs/platform/markers/common/markers.ts`:
  ///
  /// ```text
  /// ['', source, code, severity, message?, startLine, startCol, endLine, endCol, ''].join('¦')
  /// ```
  ///
  /// with `¦` escaped to `\¦` in `source`, `code` and `message`; absent fields
  /// become empty strings; `message` is only included when [useMessage] is true
  /// (upstream workaround for microsoft/vscode#77475); `severity` renders via
  /// [MarkerSeverity.displayString] (so hints contribute an empty string).
  ///
  /// Upstream accepts `code` as `string | { value: string }` and only
  /// `typeof`-checks for `string`; any other non-null `code` (including a
  /// number) is read as `code.value` and **throws**. Dart preserves that: a
  /// non-[String]/[MarkerCode] code throws [ArgumentError] instead of producing
  /// a fabricated key.
  String makeKeyOptionalMessage(bool useMessage) {
    final List<String> result = <String>[''];
    result.add(_escapeKeyPart(source));
    result.add(_escapeKeyPart(_codeValue(code)));
    result.add(severity.displayString);
    result.add(useMessage ? _escapeKeyPart(message) : '');
    result.add('${range.startLineNumber}');
    result.add('${range.startColumn}');
    result.add('${range.endLineNumber}');
    result.add('${range.endColumn}');
    result.add('');
    return result.join(_markerKeySeparator);
  }

  /// Upstream separator character.
  static const String _markerKeySeparator = '\u00A6'; // ¦

  /// Upstream `.replace('¦', '\\¦')` (first occurrence only, like JS).
  static String _escapeKeyPart(String? value) {
    if (value == null || value.isEmpty) return '';
    return value.replaceFirst(_markerKeySeparator, '\\$_markerKeySeparator');
  }

  /// Upstream `typeof markerData.code === 'string' ? code : code.value`.
  static String _codeValue(Object? code) {
    if (code == null) return '';
    if (code is String) return code;
    if (code is MarkerCode) return code.value;
    throw ArgumentError.value(
      code,
      'code',
      'MarkerData.code must be a String or MarkerCode (upstream reads '
          '`code.value` and throws for any other type)',
    );
  }
}

/// Upstream `IMarkerData['code']` object form (`{ value, target }`).
class MarkerCode {
  const MarkerCode(this.value, {this.target});

  /// The code shown to the user.
  final String value;

  /// Optional documentation/target (upstream `target: URI`), preserved as-is by
  /// [MarkerData.makeKey] (upstream keys use `value` only).
  final Object? target;
}

/// Resources affected by one marker operation.
///
/// Mirrors the payload of upstream `onMarkerChanged(changedResources)` and
/// additionally reports the [owner] for single-owner operations. Multiple
/// mutations are reported together when the Dart API performs them atomically
/// (`changeAll`, `remove`, `removeOwner`, `clear`), matching upstream's
/// merged change event.
class MarkerChange {
  MarkerChange({required Set<Object> resources, this.owner})
    : resources = Set<Object>.unmodifiable(resources);

  /// The resources (model keys) whose markers changed, in the order the
  /// operation touched them.
  final Set<Object> resources;

  /// Owner for single-owner operations, or null for cross-owner clears.
  final String? owner;
}

/// Keeps markers partitioned by resource and owner. Replacing an owner's list
/// replaces it atomically and notifies listeners once.
class MarkerService {
  /// resource -> owner -> markers. Both maps preserve insertion order so that
  /// reads match upstream `DoubleResourceMap` ordering.
  final Map<Object, Map<String, List<MarkerData>>> _byResource =
      <Object, Map<String, List<MarkerData>>>{};

  /// owner -> resources in insertion order (upstream `_byOwner`).
  final Map<String, Set<Object>> _resourcesByOwner = <String, Set<Object>>{};

  final List<void Function()> _listeners = <void Function()>[];
  final List<void Function(MarkerChange)> _changeListeners =
      <void Function(MarkerChange)>[];

  /// Replaces the markers [owner] published for [model] (upstream
  /// `changeOne`).
  ///
  /// An empty list clears the owner's markers for the resource and notifies
  /// only when something was removed. A non-empty list notifies even when
  /// every marker is rejected by sanitisation, matching upstream `changeOne`.
  void setMarkers(Object model, String owner, List<MarkerData> markers) {
    final List<MarkerData> sanitized = _sanitizeMarkers(markers);
    if (sanitized.isEmpty) {
      final bool removed = _removeOwnerFromResource(model, owner);
      if (removed || markers.isNotEmpty) {
        _notify(<Object>{model}, owner: owner);
      }
      return;
    }
    _setOwnerOnResource(model, owner, sanitized);
    _notify(<Object>{model}, owner: owner);
  }

  /// Upstream `changeAll(owner, data)`: atomically replaces every marker owned
  /// by [owner] across all resources.
  ///
  /// [markers] maps a resource key to the markers [owner] should publish for
  /// it. Resources omitted from [markers] (or given an empty list) lose that
  /// owner's markers. One merged change notification is emitted for all
  /// touched resources, in the order old resources are cleared followed by
  /// newly added ones.
  void changeAll(String owner, Map<Object, List<MarkerData>> markers) {
    final Set<Object> changed = <Object>{};
    final Set<Object> existing =
        _resourcesByOwner[owner]?.toSet() ?? <Object>{};
    changed.addAll(existing);
    for (final Object resource in existing) {
      _removeOwnerFromResource(resource, owner);
    }
    for (final MapEntry<Object, List<MarkerData>> entry in markers.entries) {
      final List<MarkerData> sanitized = _sanitizeMarkers(entry.value);
      if (sanitized.isEmpty) continue;
      _setOwnerOnResource(entry.key, owner, sanitized);
      changed.add(entry.key);
    }
    if (changed.isNotEmpty) _notify(changed, owner: owner);
  }

  /// Upstream `remove(owner, resources)`: removes [owner]'s markers from each
  /// resource in [resources] and emits one merged change notification.
  void remove(String owner, Iterable<Object> resources) {
    final Set<Object> changed = <Object>{};
    for (final Object resource in resources) {
      if (_removeOwnerFromResource(resource, owner)) changed.add(resource);
    }
    if (changed.isNotEmpty) _notify(changed, owner: owner);
  }

  /// Removes [owner]'s markers from every resource it published to. Returns
  /// the affected resources; emits one merged notification when non-empty.
  Set<Object> removeOwner(String owner) {
    final Set<Object>? existing = _resourcesByOwner[owner];
    if (existing == null || existing.isEmpty) return const <Object>{};
    final Set<Object> changed = Set<Object>.of(existing);
    for (final Object resource in changed) {
      _removeOwnerFromResource(resource, owner);
    }
    _notify(changed, owner: owner);
    return Set<Object>.unmodifiable(changed);
  }

  /// Clears every marker on every resource. Returns the affected resources;
  /// emits one merged notification when non-empty.
  Set<Object> clear() {
    if (_byResource.isEmpty) return const <Object>{};
    final Set<Object> changed = Set<Object>.of(_byResource.keys);
    _byResource.clear();
    _resourcesByOwner.clear();
    _notify(changed);
    return Set<Object>.unmodifiable(changed);
  }

  /// Clears markers for [model] (one owner when [owner] is given, otherwise
  /// all owners of that resource).
  void removeAll(Object model, {String? owner}) {
    if (owner != null) {
      if (_removeOwnerFromResource(model, owner)) {
        _notify(<Object>{model}, owner: owner);
      }
      return;
    }
    final Map<String, List<MarkerData>>? owners = _byResource[model];
    if (owners == null) return;
    final List<String> names = owners.keys.toList();
    for (final String name in names) {
      _removeOwnerFromResource(model, name);
    }
    _notify(<Object>{model});
  }

  /// Queries markers, mirroring upstream `read(filter)`:
  ///   * [resource] (resource key) restricts to one resource and returns
  ///     markers grouped by owner insertion order;
  ///   * [owner] restricts to one owner and returns markers grouped by that
  ///     owner's resource insertion order;
  ///   * with neither, markers are returned owner insertion order first, then
  ///     resource insertion order, matching upstream `_byOwner` iteration;
  ///   * [severity] restricts to one severity, [severities] to a set of
  ///     severities (upstream passes a numeric bitmask);
  ///   * [take] caps the number of returned markers; null or `<= 0` means
  ///     unlimited, like upstream.
  List<MarkerData> read({
    Object? resource,
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) {
    final int limit = (take == null || take <= 0) ? -1 : take;
    final List<MarkerData> result = <MarkerData>[];

    if (resource != null) {
      final Map<String, List<MarkerData>>? owners = _byResource[resource];
      if (owners == null) return result;
      for (final MapEntry<String, List<MarkerData>> entry in owners.entries) {
        if (owner != null && entry.key != owner) continue;
        for (final MarkerData marker in entry.value) {
          if (!_accept(marker, severity, severities)) continue;
          if (limit > 0 && result.length >= limit) return result;
          result.add(marker);
        }
      }
      return result;
    }

    final Iterable<String> owners = owner != null
        ? <String>[owner]
        : _resourcesByOwner.keys;
    for (final String currentOwner in owners) {
      final Set<Object>? resources = _resourcesByOwner[currentOwner];
      if (resources == null) continue;
      for (final Object currentResource in resources) {
        final List<MarkerData>? markers =
            _byResource[currentResource]?[currentOwner];
        if (markers == null) continue;
        for (final MarkerData marker in markers) {
          if (!_accept(marker, severity, severities)) continue;
          if (limit > 0 && result.length >= limit) return result;
          result.add(marker);
        }
      }
    }
    return result;
  }

  /// Markers for one resource with optional [owner]/severity/limit filters.
  /// Equivalent to `read(resource: model, ...)`; kept for existing callers.
  List<MarkerData> markersFor(
    Object model, {
    String? owner,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
    int? take,
  }) => read(
    resource: model,
    owner: owner,
    severity: severity,
    severities: severities,
    take: take,
  );

  /// Owners currently publishing markers for [model], in insertion order.
  Iterable<String> ownersFor(Object model) {
    final Map<String, List<MarkerData>>? owners = _byResource[model];
    if (owners == null) return const <String>[];
    return List<String>.unmodifiable(owners.keys);
  }

  /// Legacy coarse-grained listener (no payload); called once per operation
  /// that changed markers.
  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Detailed change listener receiving the affected resources.
  void addChangeListener(void Function(MarkerChange change) listener) =>
      _changeListeners.add(listener);
  void removeChangeListener(void Function(MarkerChange change) listener) =>
      _changeListeners.remove(listener);

  void _notify(Set<Object> resources, {String? owner}) {
    final MarkerChange change = MarkerChange(
      resources: resources,
      owner: owner,
    );
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
    for (final void Function(MarkerChange) listener
        in List<void Function(MarkerChange)>.of(_changeListeners)) {
      listener(change);
    }
  }

  // --- storage helpers -----------------------------------------------------

  void _setOwnerOnResource(
    Object resource,
    String owner,
    List<MarkerData> markers,
  ) {
    final Map<String, List<MarkerData>> owners = _byResource.putIfAbsent(
      resource,
      () => <String, List<MarkerData>>{},
    );
    owners[owner] = List<MarkerData>.unmodifiable(markers);
    _resourcesByOwner.putIfAbsent(owner, () => <Object>{}).add(resource);
  }

  bool _removeOwnerFromResource(Object resource, String owner) {
    final Map<String, List<MarkerData>>? owners = _byResource[resource];
    if (owners == null) {
      // Defensive: keep the owner index consistent if the maps ever diverge.
      final Set<Object>? resources = _resourcesByOwner[owner];
      if (resources != null) {
        resources.remove(resource);
        if (resources.isEmpty) _resourcesByOwner.remove(owner);
      }
      return false;
    }
    final bool removed = owners.remove(owner) != null;
    if (owners.isEmpty) _byResource.remove(resource);
    final Set<Object>? resources = _resourcesByOwner[owner];
    if (resources != null) {
      resources.remove(resource);
      if (resources.isEmpty) _resourcesByOwner.remove(owner);
    }
    return removed;
  }

  // --- sanitisation (upstream `MarkerService._toMarker`) --------------------

  static List<MarkerData> _sanitizeMarkers(Iterable<MarkerData> markers) {
    final List<MarkerData> result = <MarkerData>[];
    for (final MarkerData marker in markers) {
      final MarkerData? sanitized = _sanitizeMarker(marker);
      if (sanitized != null) result.add(sanitized);
    }
    return result;
  }

  /// Upstream `_toMarker`:
  ///   * drops markers without a message (`if (!message) return undefined`);
  ///   * clamps `startLineNumber`/`startColumn` to at least 1;
  ///   * clamps `endLineNumber` to `startLineNumber`;
  ///   * clamps `endColumn` to `startColumn`.
  ///
  /// Valid markers are returned unchanged so object identity is preserved
  /// (upstream marker decorations rely on that identity).
  static MarkerData? _sanitizeMarker(MarkerData marker) {
    if (marker.message.isEmpty) return null;
    final Range range = marker.range;
    final int startLineNumber = range.startLineNumber > 0
        ? range.startLineNumber
        : 1;
    final int startColumn = range.startColumn > 0 ? range.startColumn : 1;
    final int endLineNumber = range.endLineNumber >= startLineNumber
        ? range.endLineNumber
        : startLineNumber;
    final int endColumn = range.endColumn > 0 ? range.endColumn : startColumn;
    if (startLineNumber == range.startLineNumber &&
        startColumn == range.startColumn &&
        endLineNumber == range.endLineNumber &&
        endColumn == range.endColumn) {
      return marker;
    }
    return MarkerData(
      range: Range(startLineNumber, startColumn, endLineNumber, endColumn),
      severity: marker.severity,
      message: marker.message,
      source: marker.source,
      code: marker.code,
      tags: marker.tags,
      relatedInformation: marker.relatedInformation,
      modelVersionId: marker.modelVersionId,
      origin: marker.origin,
    );
  }

  /// Upstream `_accept`: `severities === undefined || (severities & severity)
  /// === severity`. A `Set` of `MarkerSeverity` is the Dart spelling of that
  /// bitmask.
  static bool _accept(
    MarkerData marker,
    MarkerSeverity? severity,
    Set<MarkerSeverity>? severities,
  ) {
    if (severity != null && marker.severity != severity) return false;
    if (severities != null && !severities.contains(marker.severity)) {
      return false;
    }
    return true;
  }

  void dispose() {
    _byResource.clear();
    _resourcesByOwner.clear();
    _listeners.clear();
    _changeListeners.clear();
  }
}
