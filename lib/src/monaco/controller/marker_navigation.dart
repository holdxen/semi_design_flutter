// Marker navigation for `contrib/gotoError`.
//
// 1:1 port of the data half of VS Code's gotoError contribution:
//   * `markerNavigationService.ts` — `MarkerList`, `MarkerCoordinate`, the
//     resource filter / sort order / `_initIdx` / `move` / `find` semantics;
//   * `gotoError.ts` — `MarkerController.navigate` (single-file and
//     multi-file marker lists, cursor placement and popup state), and the
//     marker-change follow-up that updates or stales the widget.
//
// The view-facing half (the marker navigation widget) lives in
// `SemiCodeEditor`; the controller exposes [MarkerNavigationState] and emits
// a `markers` change so the widget can render it.
//
// Upstream resources are `URI`s and the marker service reads markers by
// resource. In this port a model is the `Document` object itself and
// `MarkerService` is keyed by it. Multi-file navigation therefore needs the
// host to supply the other models through `markerModelsProvider`; without one
// the multi-file list contains only the current document.
//
// Deviations from upstream that are deliberate (and covered by tests):
//   * `_initIdx` wraps to the next/previous model that actually has markers
//     (upstream leans on numeric cross-resource comparisons and wraps to the
//     first/last marker of the whole list). Single-file behaviour is identical.
//   * `find` only matches markers of the requested model.
//   * The popup's reveal (`revealPositionInCenterIfOutsideViewport`) and the
//     keyboard focus that `MarkerNavigationWidget.showAtMarker` /
//     `MarkerController.close` hand back to the editor are host hooks
//     (`revealInCenterIfOutsideViewport` / `focusEditor`) instead of direct
//     editor access; the data half of the controller is unchanged.
//   * Cross-resource navigation follows upstream `gotoError.ts:144-168`: when
//     the selected marker belongs to another model the current list/popup is
//     torn down (`_cleanUp`), the host opens the target editor through
//     `onOpenMarkerEditor` (the `ICodeEditorService.openCodeEditor` seam), and
//     the target's marker controller is closed and asked to
//     `navigate(next, multiFile)` again. The legacy `onOpenMarkerDocument`
//     notification still runs; when no opener returns a target controller the
//     hand-off stays host-driven, as before.
//   * The multi-file list's model order is the host `modelsProvider` order
//     (a stable global order shared by every controller). When the provider
//     omits the current model it is prepended. Upstream orders by
//     `resource.toString()`; the port has no URI ordering, but keeps the order
//     stable across controllers so recursive cross-resource navigation visits
//     every model before wrapping instead of rotating the list on each hop.

import 'dart:async';

import '../language/marker_service.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'cursor_movement.dart' show PositionRange, wordRangeAt;

/// `problems.sortOrder` values used by upstream `MarkerList`.
enum MarkerSortOrder {
  /// Errors before warnings before infos, then by position (upstream default).
  severity,

  /// Position first, then severity.
  position,
}

/// Host seam mirroring `ICodeEditorService.openCodeEditor` for marker
/// navigation (`gotoError.ts:151-158`).
///
/// Called with the target [model] and the selected [marker]. The host opens or
/// activates an editor showing [model], reveals [marker] (upstream
/// `options: { pinned: false, revealIfOpened: true, selectionRevealType:
/// NearTop, selection: marker }`, which collapses the target selection onto
/// the marker start) and returns that editor's marker controller
/// (`MarkerController.get(otherEditor)`). Returning `null` means no editor was
/// opened (`if (otherEditor)`); the local popup still stays closed.
///
/// When a controller is returned, [MarkerNavigationController.navigate]
/// mirrors upstream by calling `close()` and then `navigate(next, multiFile)`
/// on it, so the target shows its popup (or continues to yet another
/// resource). The callback may return synchronously or asynchronously; a
/// synchronous return keeps [MarkerNavigationController.navigate]
/// synchronous.
typedef MarkerEditorOpener =
    FutureOr<MarkerNavigationController?> Function(
      Object model,
      MarkerData marker,
    );

/// The selected marker plus its 1-based position in the active marker list.
///
/// Upstream `MarkerCoordinate`; [model] is the document that owns the marker
/// (the port's equivalent of `marker.resource`).
class MarkerCoordinate {
  const MarkerCoordinate({
    required this.marker,
    required this.model,
    required this.index,
    required this.total,
  });

  final MarkerData marker;
  final Object model;

  /// 1-based index of [marker] in the list.
  final int index;

  /// Number of markers in the list.
  final int total;

  @override
  String toString() =>
      'MarkerCoordinate($index/$total, ${marker.severity.name}, '
      '${marker.range})';
}

/// State of the marker navigation popup (upstream `MarkerNavigationWidget`).
class MarkerNavigationState {
  const MarkerNavigationState({
    required this.coordinate,
    required this.position,
    this.stale = false,
  });

  /// The marker shown in the widget.
  final MarkerCoordinate coordinate;

  /// Position the widget is anchored to. Upstream `showAtMarker` uses the
  /// current cursor when it already sits inside the marker, otherwise the
  /// marker's start position.
  final Position position;

  /// True when the markers changed and the marker at [position] no longer
  /// exists (upstream `showStale`).
  final bool stale;

  MarkerNavigationState copyWith({
    MarkerCoordinate? coordinate,
    Position? position,
    bool? stale,
  }) => MarkerNavigationState(
    coordinate: coordinate ?? this.coordinate,
    position: position ?? this.position,
    stale: stale ?? this.stale,
  );

  @override
  String toString() =>
      'MarkerNavigationState(${coordinate.index}/${coordinate.total}, '
      'position: $position, stale: $stale)';
}

class _MarkerEntry {
  const _MarkerEntry(this.model, this.marker, this.sequence);

  final Object model;
  final MarkerData marker;

  /// Original read order, used as the final tie-breaker so sorting is stable.
  final int sequence;
}

/// The marker list for one document or for all documents with markers.
///
/// Mirrors upstream `MarkerList`:
///   * hints are excluded (`Error | Warning | Info` only);
///   * markers are ordered by model order, then severity/position according to
///     [sortOrder];
///   * [move] initialises the index from the cursor on first use, then cycles
///     through the list and wraps at both ends;
///   * markers with an empty range are hit-tested as the word at their start
///     position (`_initIdx`'s `getWordAtPosition` expansion);
///   * marker changes reset the index and notify listeners.
class MarkerList {
  MarkerList({
    required MarkerService markerService,
    Object? model,
    Iterable<Object> Function()? modelsProvider,
    this.sortOrder = MarkerSortOrder.severity,
  }) : _markerService = markerService,
       model = model,
       _modelsProvider = modelsProvider {
    _entries = _readMarkers();
    _markerService.addListener(_onMarkerServiceChanged);
  }

  final MarkerService _markerService;

  /// The single model this list is filtered to, or null for a multi-file list.
  final Object? model;

  final Iterable<Object> Function()? _modelsProvider;

  final MarkerSortOrder sortOrder;

  List<_MarkerEntry> _entries = const <_MarkerEntry>[];
  int _nextIdx = -1;
  final List<void Function()> _listeners = <void Function()>[];
  bool _disposed = false;

  /// Upstream `matches(uri)`: a filtered list only matches its own model, an
  /// unfiltered (multi-file) list only matches `null`.
  bool matches(Object? candidate) {
    if (model == null) return candidate == null;
    return candidate != null && identical(model, candidate);
  }

  /// Markers currently in the list, sorted.
  List<MarkerData> get markers => <MarkerData>[
    for (final _MarkerEntry entry in _entries) entry.marker,
  ];

  /// The selected marker, or null when the list is empty or uninitialised.
  MarkerCoordinate? get selected {
    if (_nextIdx < 0 || _nextIdx >= _entries.length) return null;
    final _MarkerEntry entry = _entries[_nextIdx];
    return MarkerCoordinate(
      marker: entry.marker,
      model: entry.model,
      index: _nextIdx + 1,
      total: _entries.length,
    );
  }

  /// Raw (un-expanded) range of the selected marker, or null.
  Range? get selectedRange {
    if (_nextIdx < 0 || _nextIdx >= _entries.length) return null;
    return _entries[_nextIdx].marker.range;
  }

  /// Upstream `resetIndex`: the next [move] re-initialises from the cursor.
  void resetIndex() {
    _nextIdx = -1;
  }

  /// Upstream `move(fwd, model, position)`.
  ///
  /// Returns whether the selected index changed. An empty list returns false
  /// without touching the index.
  bool move(bool forward, Object model, Position position) {
    if (_entries.isEmpty) return false;
    final int oldIdx = _nextIdx;
    if (_nextIdx == -1) {
      _initIdx(model, position, forward);
    } else if (forward) {
      _nextIdx = (_nextIdx + 1) % _entries.length;
    } else {
      _nextIdx = (_nextIdx - 1 + _entries.length) % _entries.length;
    }
    return oldIdx != _nextIdx;
  }

  /// Upstream `find(uri, position)`: the marker of [model] containing
  /// [position], with the marker's current index and the list total.
  MarkerCoordinate? find(Object model, Position position) {
    int idx = _entries.indexWhere(
      (_MarkerEntry entry) => identical(entry.model, model),
    );
    if (idx < 0) return null;
    for (; idx < _entries.length; idx++) {
      final _MarkerEntry entry = _entries[idx];
      if (!identical(entry.model, model)) break;
      if (Range.containsPosition(entry.marker.range, position)) {
        return MarkerCoordinate(
          marker: entry.marker,
          model: entry.model,
          index: idx + 1,
          total: _entries.length,
        );
      }
    }
    return null;
  }

  /// The range used for hit-testing: an empty marker range is expanded to the
  /// word at its start position, like upstream `model.getWordAtPosition`.
  Range _effectiveRange(_MarkerEntry entry) {
    final Range range = entry.marker.range;
    if (!range.isEmptyRange()) return range;
    final Object model = entry.model;
    if (model is! Document) return range;
    final Position start = range.getStartPosition();
    final PositionRange? word = wordRangeAt(model, start);
    if (word == null) return range;
    return Range(
      start.lineNumber,
      word.start.column,
      start.lineNumber,
      word.end.column,
    );
  }

  void _initIdx(Object model, Position position, bool forward) {
    final int idx = _entries.indexWhere(
      (_MarkerEntry entry) => identical(entry.model, model),
    );
    if (idx < 0) {
      // No markers in this model: move to the next/previous model that has
      // markers, wrapping at both ends.
      if (forward) {
        final int nextModel = _firstIndexAfterModel(model);
        _nextIdx = nextModel >= 0 ? nextModel : 0;
      } else {
        final int previousModel = _lastIndexBeforeModel(model);
        _nextIdx = previousModel >= 0 ? previousModel : _entries.length - 1;
      }
      return;
    }

    bool found = false;
    bool wentPast = false;
    for (int i = idx; i < _entries.length; i++) {
      final _MarkerEntry entry = _entries[i];
      // Upstream checks the lifted range before breaking on a resource change;
      // the effective range here is only expanded for the entry's own model,
      // so a marker of another model is only considered through the
      // cross-model branch below.
      if (!identical(entry.model, model)) break;
      final Range range = _effectiveRange(entry);
      if (Range.containsPosition(range, position) ||
          position.isBeforeOrEqualPosition(range.getStartPosition())) {
        _nextIdx = i;
        found = true;
        wentPast = !Range.containsPosition(range, position);
        break;
      }
    }

    if (!found) {
      // After the last marker of this model.
      if (forward) {
        final int nextModel = _firstIndexAfterModel(model);
        _nextIdx = nextModel >= 0 ? nextModel : 0;
      } else {
        final int previousModel = _lastIndexBeforeModel(model);
        _nextIdx = previousModel >= 0 ? previousModel : _entries.length - 1;
      }
    } else if (wentPast && !forward) {
      // We landed on the first marker at/after the cursor; go one back and
      // wrap at the start of the list.
      _nextIdx -= 1;
      if (_nextIdx < 0) _nextIdx = _entries.length - 1;
    }

    if (_nextIdx < 0) _nextIdx = _entries.length - 1;
  }

  int _firstIndexAfterModel(Object model) {
    final int rank = _modelRank(model);
    for (int i = 0; i < _entries.length; i++) {
      if (_modelRank(_entries[i].model) > rank) return i;
    }
    return -1;
  }

  int _lastIndexBeforeModel(Object model) {
    final int rank = _modelRank(model);
    for (int i = _entries.length - 1; i >= 0; i--) {
      if (_modelRank(_entries[i].model) < rank) return i;
    }
    return -1;
  }

  int _modelRank(Object model) {
    if (this.model != null) return 0;
    final List<Object> models = _models();
    for (int i = 0; i < models.length; i++) {
      if (identical(models[i], model)) return i;
    }
    return 1 << 30;
  }

  List<Object> _models() {
    if (model != null) return <Object>[model!];
    final List<Object> models = <Object>[];
    final Set<Object> seen = Set<Object>.identity();
    final Iterable<Object> provided =
        _modelsProvider?.call() ?? const <Object>[];
    for (final Object candidate in provided) {
      if (seen.add(candidate)) models.add(candidate);
    }
    return models;
  }

  List<_MarkerEntry> _readMarkers() {
    final List<Object> models = _models();
    final List<_MarkerEntry> entries = <_MarkerEntry>[];
    int sequence = 0;
    for (final Object entryModel in models) {
      for (final MarkerData marker in _markerService.markersFor(entryModel)) {
        // Upstream reads `Error | Warning | Info`; hints are not navigated.
        if (marker.severity == MarkerSeverity.hint) continue;
        entries.add(_MarkerEntry(entryModel, marker, sequence++));
      }
    }
    final Map<Object, int> rank = Map<Object, int>.identity();
    for (int i = 0; i < models.length; i++) {
      rank[models[i]] = i;
    }
    entries.sort((_MarkerEntry a, _MarkerEntry b) {
      final int modelOrder = (rank[a.model] ?? 0).compareTo(rank[b.model] ?? 0);
      if (modelOrder != 0) return modelOrder;
      if (sortOrder == MarkerSortOrder.position) {
        final int byPosition = Range.compareRangesUsingStarts(
          a.marker.range,
          b.marker.range,
        );
        if (byPosition != 0) return byPosition;
        final int bySeverity = _compareSeverity(
          a.marker.severity,
          b.marker.severity,
        );
        if (bySeverity != 0) return bySeverity;
      } else {
        final int bySeverity = _compareSeverity(
          a.marker.severity,
          b.marker.severity,
        );
        if (bySeverity != 0) return bySeverity;
        final int byPosition = Range.compareRangesUsingStarts(
          a.marker.range,
          b.marker.range,
        );
        if (byPosition != 0) return byPosition;
      }
      return a.sequence.compareTo(b.sequence);
    });
    return entries;
  }

  /// Upstream `MarkerSeverity.compare(a, b) = b - a`: error (8) sorts before
  /// warning (4) before info (2). Our enum is declared hint..error, so the
  /// descending index order matches.
  static int _compareSeverity(MarkerSeverity a, MarkerSeverity b) =>
      b.index - a.index;

  void _onMarkerServiceChanged() {
    if (_disposed) return;
    final List<_MarkerEntry> next = _readMarkers();
    if (_entriesEqual(next, _entries)) return;
    _entries = next;
    _nextIdx = -1;
    _notify();
  }

  static bool _entriesEqual(List<_MarkerEntry> a, List<_MarkerEntry> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!identical(a[i].model, b[i].model)) return false;
      final MarkerData am = a[i].marker;
      final MarkerData bm = b[i].marker;
      if (am.range.startLineNumber != bm.range.startLineNumber ||
          am.range.startColumn != bm.range.startColumn ||
          am.range.endLineNumber != bm.range.endLineNumber ||
          am.range.endColumn != bm.range.endColumn ||
          am.severity != bm.severity ||
          am.message != bm.message) {
        return false;
      }
    }
    return true;
  }

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  void _notify() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _markerService.removeListener(_onMarkerServiceChanged);
    _listeners.clear();
  }
}

/// The navigation state machine behind `editor.action.marker.*`.
///
/// Owns at most one active [MarkerList] plus the popup state, mirroring
/// `MarkerController._model` / `_widget` / `_widgetVisible`. The controller
/// supplies the model, cursor accessors, popup anchor and notification hook.
class MarkerNavigationController {
  MarkerNavigationController({
    required MarkerService? Function() markerService,
    required Document Function() document,
    required Position Function() cursorPosition,
    required void Function(Position position) collapseTo,
    required void Function() onChanged,
    Iterable<Object> Function()? modelsProvider,
    MarkerSortOrder sortOrder = MarkerSortOrder.severity,
    void Function(Object model, MarkerData marker)? onOpenMarkerDocument,
    MarkerEditorOpener? onOpenMarkerEditor,
    void Function(Position position)? revealInCenterIfOutsideViewport,
    void Function()? focusEditor,
    void Function(MarkerRelatedInformation related)? onOpenRelatedInformation,
  }) : _markerService = markerService,
       _document = document,
       _cursorPosition = cursorPosition,
       _collapseTo = collapseTo,
       _onChanged = onChanged,
       _modelsProvider = modelsProvider,
       _sortOrder = sortOrder,
       _onOpenMarkerDocument = onOpenMarkerDocument,
       _onOpenMarkerEditor = onOpenMarkerEditor,
       _revealInCenterIfOutsideViewport = revealInCenterIfOutsideViewport,
       _focusEditor = focusEditor,
       _onOpenRelatedInformation = onOpenRelatedInformation;

  final MarkerService? Function() _markerService;
  final Document Function() _document;
  final Position Function() _cursorPosition;
  final void Function(Position position) _collapseTo;
  final void Function() _onChanged;

  Iterable<Object> Function()? _modelsProvider;
  MarkerSortOrder _sortOrder;
  void Function(Object model, MarkerData marker)? _onOpenMarkerDocument;
  MarkerEditorOpener? _onOpenMarkerEditor;
  void Function(Position position)? _revealInCenterIfOutsideViewport;
  void Function()? _focusEditor;
  void Function(MarkerRelatedInformation related)? _onOpenRelatedInformation;

  MarkerList? _list;
  MarkerNavigationState? _state;
  bool _disposed = false;

  /// Host-supplied models for multi-file navigation (may be null).
  Iterable<Object> Function()? get modelsProvider => _modelsProvider;
  set modelsProvider(Iterable<Object> Function()? value) {
    if (identical(value, _modelsProvider)) return;
    _modelsProvider = value;
    reset();
  }

  MarkerSortOrder get sortOrder => _sortOrder;
  set sortOrder(MarkerSortOrder value) {
    if (value == _sortOrder) return;
    _sortOrder = value;
    reset();
  }

  /// Host callback for a marker that lives in another document; mirrors
  /// `ICodeEditorService.openCodeEditor`.
  void Function(Object model, MarkerData marker)? get onOpenMarkerDocument =>
      _onOpenMarkerDocument;
  set onOpenMarkerDocument(
    void Function(Object model, MarkerData marker)? value,
  ) {
    _onOpenMarkerDocument = value;
  }

  /// Host seam mirroring `ICodeEditorService.openCodeEditor` for cross-resource
  /// navigation: open/activate the editor for [MarkerData]'s target model and
  /// return its marker controller (or `null` when none was opened).
  ///
  /// When set, a cross-resource [navigate] closes the local session, notifies
  /// [onOpenMarkerDocument] if that legacy callback is set, then closes the
  /// returned controller and calls `navigate(next, multiFile)` on it
  /// (`gotoError.ts:149-168`). Without it, only [onOpenMarkerDocument] runs and
  /// the hand-off remains host-driven.
  MarkerEditorOpener? get onOpenMarkerEditor => _onOpenMarkerEditor;
  set onOpenMarkerEditor(MarkerEditorOpener? value) {
    _onOpenMarkerEditor = value;
  }

  /// Host hook mirroring `MarkerNavigationWidget.showAtMarker`'s
  /// `this.editor.revealPositionInCenterIfOutsideViewport(position,
  /// ScrollType.Smooth)`. Called every time the popup is shown, including the
  /// `showAtMarker` entry point. Null means the host keeps its own reveal.
  void Function(Position position)? get revealInCenterIfOutsideViewport =>
      _revealInCenterIfOutsideViewport;
  set revealInCenterIfOutsideViewport(void Function(Position position)? value) {
    _revealInCenterIfOutsideViewport = value;
  }

  /// Host hook mirroring `this.editor.focus()`: `showAtMarker` focuses the
  /// editor after revealing, and `MarkerController.close(focusEditor: true)`
  /// hands keyboard focus back to it. Null means the host focuses on its own.
  void Function()? get focusEditor => _focusEditor;
  set focusEditor(void Function()? value) {
    _focusEditor = value;
  }

  /// Host hook mirroring `onDidSelectRelatedInformation(...)`'s
  /// `ICodeEditorService.openCodeEditor` call: open [related]'s resource with
  /// the related range collapsed to its start. The popup is closed without
  /// taking focus back (upstream `this.close(false)`).
  void Function(MarkerRelatedInformation related)?
  get onOpenRelatedInformation => _onOpenRelatedInformation;
  set onOpenRelatedInformation(
    void Function(MarkerRelatedInformation related)? value,
  ) {
    _onOpenRelatedInformation = value;
  }

  /// The active marker list (null until the first navigation).
  MarkerList? get list => _list;

  /// Whether the marker navigation popup is visible.
  bool get visible => _state != null;

  /// Current popup state, or null when hidden.
  MarkerNavigationState? get state => _state;

  /// Markers of the active list in navigation order.
  List<MarkerData> get markers => _list?.markers ?? const <MarkerData>[];

  /// Upstream `MarkerController.navigate(next, multiFile)`.
  ///
  /// Moves the marker index, places a collapsed cursor on the marker (the
  /// current cursor when it already sits inside the marker) and shows the
  /// popup. A marker in another document closes the local session, notifies
  /// [onOpenMarkerDocument], and — when [onOpenMarkerEditor] returns a target
  /// controller — closes that controller and recursively calls `navigate(next,
  /// multiFile)` on it (upstream `gotoError.ts:149-168`). No markers is a no-op
  /// returning null.
  MarkerCoordinate? navigate({required bool next, bool multiFile = false}) {
    if (_disposed) return null;
    final MarkerService? service = _markerService();
    if (service == null) return null;
    final Document document = _document();
    final MarkerNavigationState? before = _state;
    final MarkerList list = _getOrCreateList(multiFile, document, service);
    list.move(next, document, _cursorPosition());
    final MarkerCoordinate? selected = list.selected;
    if (selected == null) {
      if (!identical(before, _state)) _notify();
      return null;
    }
    if (!identical(selected.model, document)) {
      // Show in another editor (`gotoError.ts:149-158`): `_cleanUp()` first,
      // then ask the host to open the target editor.
      _cleanUp();
      if (!identical(before, _state)) _notify();
      _openInOtherEditor(selected.model, selected.marker, next, multiFile);
      return selected;
    }
    final Position cursor = _cursorPosition();
    final Position target =
        Range.containsPosition(selected.marker.range, cursor)
        ? cursor
        : selected.marker.range.getStartPosition();
    // `ZoneWidget._showImpl` sets the editor selection to the anchor position;
    // the cursor listener keeps the marker index because [target] is inside
    // the selected marker's range.
    _collapseTo(target);
    _state = MarkerNavigationState(
      coordinate: selected,
      position: target,
      stale: false,
    );
    // `MarkerNavigationWidget.showAtMarker` reveals the anchor in the center
    // when it is not already inside the viewport, then focuses the editor.
    _revealInCenterIfOutsideViewport?.call(target);
    _focusEditor?.call();
    _notify();
    return selected;
  }

  /// Upstream `MarkerController.showAtMarker(marker)`: show the popup for a
  /// marker the caller already knows (used by contributions that jump from a
  /// problem list). The marker list is re-anchored at the marker's start and
  /// the popup is shown exactly like [navigate].
  MarkerCoordinate? showAtMarker(MarkerData marker) {
    if (_disposed) return null;
    final MarkerService? service = _markerService();
    if (service == null) return null;
    final Document document = _document();
    final MarkerNavigationState? before = _state;
    final MarkerList list = _getOrCreateList(false, document, service);
    list.resetIndex();
    list.move(true, document, marker.range.getStartPosition());
    final MarkerCoordinate? selected = list.selected;
    if (selected == null) {
      if (!identical(before, _state)) _notify();
      return null;
    }
    final Position cursor = _cursorPosition();
    final Position target =
        Range.containsPosition(selected.marker.range, cursor)
        ? cursor
        : selected.marker.range.getStartPosition();
    // `MarkerNavigationWidget.showAtMarker` → `PeekViewWidget.show` →
    // `ZoneWidget._showImpl` collapses the selection onto the anchor
    // (`keepEditorSelection` is false for the marker widget).
    _collapseTo(target);
    _state = MarkerNavigationState(
      coordinate: selected,
      position: target,
      stale: false,
    );
    _revealInCenterIfOutsideViewport?.call(target);
    _focusEditor?.call();
    _notify();
    return selected;
  }

  /// Upstream `onDidSelectRelatedInformation`: open the related location
  /// through [onOpenRelatedInformation] and close the popup without taking the
  /// keyboard focus back to the editor (`this.close(false)`).
  void selectRelatedInformation(MarkerRelatedInformation related) {
    if (_disposed) return;
    _onOpenRelatedInformation?.call(related);
    close(focusEditor: false);
  }

  /// Upstream `MarkerController.close(focusEditor = true)`: drops the list and
  /// hides the popup; by default the host gives the keyboard focus back to the
  /// editor (`this._editor.focus()`). Related-information selection closes
  /// with `focusEditor: false` because the related editor takes focus.
  void close({bool focusEditor = true}) {
    final bool hadState = _state != null || _list != null;
    _cleanUp();
    if (hadState && !_disposed) _notify();
    if (focusEditor && !_disposed) _focusEditor?.call();
  }

  /// Upstream cursor listener: moving the cursor outside the selected marker
  /// lets the next navigation re-initialise from the new cursor position.
  void handleCursorChanged() {
    final MarkerList? list = _list;
    if (list == null) return;
    final MarkerCoordinate? selected = list.selected;
    if (selected == null ||
        !Range.containsPosition(selected.marker.range, _cursorPosition())) {
      list.resetIndex();
    }
  }

  /// Drops the active list and popup (used when the marker service, models or
  /// sort order change).
  void reset() {
    final bool hadState = _state != null || _list != null;
    _cleanUp();
    if (hadState && !_disposed) _notify();
  }

  void dispose() {
    if (_disposed) return;
    _cleanUp();
    _disposed = true;
  }

  MarkerList _getOrCreateList(
    bool multiFile,
    Document document,
    MarkerService service,
  ) {
    final Object? filter = multiFile ? null : document;
    final MarkerList? existing = _list;
    if (existing != null && existing.matches(filter)) return existing;

    bool reusePosition = false;
    if (existing != null) {
      reusePosition = true;
      _cleanUp();
    }
    final MarkerList list = MarkerList(
      markerService: service,
      model: multiFile ? null : document,
      modelsProvider: multiFile ? _effectiveModels : null,
      sortOrder: _sortOrder,
    );
    list.addListener(_onListChanged);
    _list = list;
    // Upstream reuses the cursor position when switching between single-file
    // and multi-file lists.
    if (reusePosition) list.move(true, document, _cursorPosition());
    return list;
  }

  /// Models for a multi-file list: the host-supplied models in provider order
  /// (deduplicated by identity). When the provider omits the current document
  /// it is prepended, so the current document is always present and the old
  /// "current first, then other models" provider shape keeps working.
  ///
  /// Upstream `MarkerNavigationService` builds one unfiltered `MarkerList`
  /// ordered by `resource.toString()`, so every editor shares the same global
  /// marker order. Keeping the provider order stable across controllers is the
  /// port's equivalent; putting the current model first would rotate the list
  /// on every cross-resource hop and skip a model when wrapping.
  Iterable<Object> _effectiveModels() {
    final Document document = _document();
    final List<Object> models = <Object>[];
    final Set<Object> seen = Set<Object>.identity();
    final Iterable<Object>? provider = _modelsProvider?.call();
    if (provider != null) {
      for (final Object model in provider) {
        if (seen.add(model)) models.add(model);
      }
    }
    if (seen.contains(document)) return models;
    return <Object>[document, ...models];
  }

  /// Upstream `gotoError.ts:149-168` cross-resource branch.
  ///
  /// The legacy `onOpenMarkerDocument` callback is always notified first (hosts
  /// that only open/reveal a document keep working). When `onOpenMarkerEditor`
  /// returns a target controller, it is closed and re-navigated exactly like
  /// `MarkerController.get(otherEditor)?.close(); ...navigate(next, multiFile)`.
  void _openInOtherEditor(
    Object model,
    MarkerData marker,
    bool next,
    bool multiFile,
  ) {
    _onOpenMarkerDocument?.call(model, marker);
    final MarkerEditorOpener? opener = _onOpenMarkerEditor;
    if (opener == null) return;
    final FutureOr<MarkerNavigationController?> opened = opener(model, marker);
    if (opened is Future<MarkerNavigationController?>) {
      unawaited(
        opened.then(
          (MarkerNavigationController? other) =>
              _continueInOtherEditor(other, next, multiFile),
        ),
      );
    } else {
      _continueInOtherEditor(opened, next, multiFile);
    }
  }

  void _continueInOtherEditor(
    MarkerNavigationController? other,
    bool next,
    bool multiFile,
  ) {
    if (other == null) return;
    other.close();
    other.navigate(next: next, multiFile: multiFile);
  }

  void _onListChanged() {
    final MarkerList? list = _list;
    final MarkerNavigationState? state = _state;
    if (list == null || state == null) return;
    final MarkerCoordinate? found = list.find(
      state.coordinate.model,
      state.position,
    );
    _state = found != null
        ? MarkerNavigationState(
            coordinate: found,
            position: state.position,
            stale: false,
          )
        : MarkerNavigationState(
            coordinate: state.coordinate,
            position: state.position,
            stale: true,
          );
    _notify();
  }

  void _cleanUp() {
    final MarkerList? list = _list;
    if (list != null) {
      list.removeListener(_onListChanged);
      list.dispose();
    }
    _list = null;
    _state = null;
  }

  void _notify() {
    if (_disposed) return;
    _onChanged();
  }
}
