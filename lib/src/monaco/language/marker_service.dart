// Owner-scoped markers (diagnostics) for editor models.
//
// This is the data/change-notification half of Monaco's marker service. A
// later milestone renders markers as squiggles/overview marks; keeping the
// service pure Dart here lets language providers publish diagnostics without
// depending on Flutter.

import '../textbuffer/range.dart';

enum MarkerSeverity { hint, info, warning, error }

class MarkerData {
  const MarkerData({
    required this.range,
    required this.severity,
    required this.message,
    this.source,
    this.code,
  });

  final Range range;
  final MarkerSeverity severity;
  final String message;
  final String? source;
  final Object? code;
}

/// Keeps markers partitioned by model and owner. Replacing an owner's list
/// replaces it atomically and notifies listeners once.
class MarkerService {
  final Map<Object, Map<String, List<MarkerData>>> _byModel =
      <Object, Map<String, List<MarkerData>>>{};
  final List<void Function()> _listeners = <void Function()>[];

  void setMarkers(Object model, String owner, List<MarkerData> markers) {
    final Map<String, List<MarkerData>> owners = _byModel.putIfAbsent(
      model,
      () => <String, List<MarkerData>>{},
    );
    if (markers.isEmpty) {
      final bool changed = owners.remove(owner) != null;
      if (owners.isEmpty) _byModel.remove(model);
      if (changed) _notify();
      return;
    }
    owners[owner] = List<MarkerData>.unmodifiable(markers);
    _notify();
  }

  void removeAll(Object model, {String? owner}) {
    final Map<String, List<MarkerData>>? owners = _byModel[model];
    if (owners == null) return;
    final bool changed;
    if (owner == null) {
      _byModel.remove(model);
      changed = true;
    } else {
      changed = owners.remove(owner) != null;
      if (owners.isEmpty) _byModel.remove(model);
    }
    if (changed) _notify();
  }

  List<MarkerData> markersFor(Object model, {String? owner, MarkerSeverity? severity}) {
    final Map<String, List<MarkerData>>? owners = _byModel[model];
    if (owners == null) return const <MarkerData>[];
    final List<MarkerData> result = <MarkerData>[];
    for (final MapEntry<String, List<MarkerData>> entry in owners.entries) {
      if (owner != null && entry.key != owner) continue;
      for (final MarkerData marker in entry.value) {
        if (severity == null || marker.severity == severity) result.add(marker);
      }
    }
    return result;
  }

  Iterable<String> ownersFor(Object model) =>
      _byModel[model]?.keys ?? const <String>[];

  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final void Function() listener in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  void dispose() {
    _byModel.clear();
    _listeners.clear();
  }
}
