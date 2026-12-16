// Custom line heights (WP3 P2): per-view-line height overrides driven by
// model-space decorations.
//
// 1:1 reference: `src/vs/editor/common/viewLayout/lineHeights.ts` plus
// `viewModelImpl.ts`'s `_getCustomLineHeights` / `getCustomLineHeightsDecorations`
// handling. The layering matches the rest of WP3:
//
//   * `EditorLineHeightDecoration` is **model space** — a range plus a multiplier,
//     mirroring Monaco's decoration option `lineHeight` (`d.options.lineHeight *
//     defaultLineHeight`). It is deliberately *not* an `EditorDecoration`: that
//     type describes painting and has no tracked id / height semantics.
//   * `LineHeightsManager` resolves those ranges to **view lines** through a
//     `ViewModel` (folding and wrapping are already applied), takes the maximum
//     multiplier of overlapping decorations on the same view line (upstream
//     `maximumSpecialHeight`), and keeps a sparse prefix sum so layout queries
//     stay O(log n).
//   * `LineHeightsSnapshot` is the immutable value captured by a `ViewLayout` for
//     one frame. Sharing the snapshot object means a frame does not copy the
//     custom-line table, and `needsRelayoutComparedTo` can compare snapshots by
//     identity.
//
// Invariants / differences from upstream (documented because they are easy to
// get wrong):
//
//   * Hidden model lines are *not* decorated. Upstream converts a model range to
//     a view range, which maps a range entirely inside a fold to the fold head;
//     the WP3 design explicitly says "折叠隐藏行不参与", so a range whose visible
//     part is empty produces no height at all.
//   * A decoration that starts/ends inside a wrapped model line applies from the
//     row that owns its start position (affinity right) through the row that owns
//     its end position (affinity left), matching upstream
//     `convertModelRangeToViewRange`. Whole-line ranges therefore cover every
//     wrapped row of the lines they span.
//   * `height = max(minimumLineHeight, round(multiplier * defaultLineHeight))`.
//     `minimumLineHeight` comes from `editor_line_metrics.dart`; upstream has no
//     explicit floor, but a zero/negative height would break layout search.
//   * A multiplier `<= 0` means "default height" and is ignored.
//
// `ViewModel` (out of scope for WP3-C) has no `revision` yet. `apply` therefore
// remembers the projection it resolved against (first/tail `ViewLine` identity +
// counts) and `sync` re-resolves when the projection was rebuilt — folds, wrap
// settings and line-count changes are picked up automatically; an edit that
// keeps the projection shape unchanged while moving a decoration needs the caller
// to call `apply` again (the decorated-view integration does this when tracked
// decorations are refreshed).

import 'dart:math' as math;

import '../textbuffer/range.dart';
import 'editor_line_metrics.dart' show minimumLineHeight;
import 'view_model.dart';

/// A model-space line height decoration: `height = multiplier * defaultLineHeight`.
///
/// 1:1: `IModelDecorationOptions.lineHeight` carried through
/// `CustomLineHeightData.fromDecorations`. [id] identifies the decoration so an
/// update replaces the previous range.
class EditorLineHeightDecoration {
  const EditorLineHeightDecoration({
    required this.id,
    required this.range,
    required this.multiplier,
  }) : assert(id != ''),
       assert(multiplier > 0);

  final String id;
  final Range range;
  final double multiplier;

  @override
  String toString() =>
      'EditorLineHeightDecoration($id, ${range.startLineNumber}..'
      '${range.endLineNumber}, x$multiplier)';
}

/// Immutable per-view-line heights for one layout frame.
///
/// All offsets are relative to the top of view line 1 (no padding, no view
/// zones); `ViewLayout` adds those. Queries are O(1) for the height and
/// O(log n) for prefix sums / binary search; there is no per-query allocation.
class LineHeightsSnapshot {
  LineHeightsSnapshot._({
    required this.defaultLineHeight,
    required Map<int, double> multipliers,
    required this.viewLineCount,
    required this.revision,
  }) {
    final List<int> lines = <int>[];
    final Map<int, double> heights = <int, double>{};
    for (final MapEntry<int, double> entry in multipliers.entries) {
      if (entry.key < 1 || entry.key > viewLineCount || entry.value <= 0) {
        continue;
      }
      lines.add(entry.key);
      heights[entry.key] = math.max(
        minimumLineHeight,
        (entry.value * defaultLineHeight).roundToDouble(),
      );
    }
    lines.sort();
    _sortedLines = lines;
    _heights = heights;
    final List<double> prefix = List<double>.filled(lines.length, 0);
    double running = 0;
    int previous = 0;
    for (int i = 0; i < lines.length; i++) {
      final int line = lines[i];
      running += defaultLineHeight * (line - previous - 1) + heights[line]!;
      prefix[i] = running;
      previous = line;
    }
    _prefixInclusive = prefix;
    double minHeight = defaultLineHeight;
    for (final double height in heights.values) {
      if (height < minHeight) minHeight = height;
    }
    _minLineHeight = minHeight < 0 ? 0 : minHeight;
  }

  /// The editor default row height this snapshot was computed for.
  final double defaultLineHeight;

  /// Number of view lines the sparse table was resolved for.
  final int viewLineCount;

  /// Revision of the owning manager when this snapshot was created.
  final int revision;

  late final List<int> _sortedLines;
  late final Map<int, double> _heights;
  late final List<double> _prefixInclusive;
  late final double _minLineHeight;

  /// Whether any view line has a custom height.
  bool get hasCustomHeights => _sortedLines.isNotEmpty;

  /// Whether there is nothing custom (fast path).
  bool get isEmpty => _sortedLines.isEmpty;

  /// Smallest row height in this snapshot (for scroll-window heuristics).
  double get minLineHeight => _minLineHeight;

  /// Whether [viewLineNumber] carries a custom height.
  bool hasCustomHeightFor(int viewLineNumber) =>
      _heights.containsKey(viewLineNumber);

  /// Height of [viewLineNumber]; [defaultLineHeight] when not decorated.
  ///
  /// Mirrors upstream `LineHeightsManager.heightForLineNumber`. Out-of-range
  /// lines fall back to the default instead of throwing.
  double heightFor(int viewLineNumber) =>
      _heights[viewLineNumber] ?? defaultLineHeight;

  /// Sum of the heights of view lines `1 .. viewLineNumber - 1`.
  ///
  /// Mirrors upstream `getAccumulatedLineHeightsIncludingLineNumber(line - 1)`;
  /// the result is the content-space top of [viewLineNumber] before padding and
  /// zones are added. Query is O(log n).
  double offsetFor(int viewLineNumber) {
    if (viewLineNumber <= 1 || _sortedLines.isEmpty) {
      return defaultLineHeight * (viewLineNumber - 1);
    }
    // Last custom line strictly before viewLineNumber.
    int lo = 0;
    int hi = _sortedLines.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_sortedLines[mid] < viewLineNumber) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return defaultLineHeight * (viewLineNumber - 1);
    final int line = _sortedLines[lo - 1];
    return _prefixInclusive[lo - 1] +
        defaultLineHeight * (viewLineNumber - 1 - line);
  }

  /// Total height of all view lines `1 .. viewLineCount`.
  double get totalHeight => offsetFor(viewLineCount + 1);

  /// View line containing [contentY] (relative to the top of view line 1).
  ///
  /// Returns null for y outside `[0, totalHeight)`. Mirrors the line portion of
  /// upstream `getLineNumberAtOrAfterVerticalOffset`.
  ({int viewLine, double top, double height})? locate(double contentY) {
    if (viewLineCount <= 0 || !contentY.isFinite || contentY < 0) return null;
    if (contentY >= totalHeight) return null;
    int lo = 1;
    int hi = viewLineCount;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (offsetFor(mid + 1) <= contentY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return (viewLine: lo, top: offsetFor(lo), height: heightFor(lo));
  }

  @override
  String toString() =>
      'LineHeightsSnapshot(lines: $viewLineCount, custom: '
      '${_sortedLines.length}, default: $defaultLineHeight, rev: $revision)';
}

/// Resolves model-space line height decorations to view lines and owns the
/// prefix sums consumed by `ViewLayout`.
///
/// Lifecycle: construct once per editor, call [apply] whenever the tracked
/// decorations change, [add]/[remove]/[clear] for incremental updates. The
/// manager does not extend `ChangeNotifier`; layout rebuilds compare [revision]
/// (through `ViewLayout.needsRelayoutComparedTo`).
class LineHeightsManager {
  LineHeightsManager({double defaultLineHeight = 0})
    : _defaultLineHeight = defaultLineHeight;

  double _defaultLineHeight;

  /// Default row height used by the manager's own queries.
  ///
  /// `ViewLayout` always passes its `metrics.lineHeight` to [snapshotFor], so
  /// the layout stays correct even if this value is stale or unset; the field is
  /// only the fallback for direct `heightForViewLine` / `offsetForViewLine` /
  /// `locate` calls.
  double get defaultLineHeight => _defaultLineHeight;
  set defaultLineHeight(double value) {
    if (value == _defaultLineHeight) return;
    _defaultLineHeight = value;
    _cachedSnapshot = null;
  }

  List<EditorLineHeightDecoration> _decorations =
      const <EditorLineHeightDecoration>[];
  ViewModel? _viewModel;
  ViewLine? _appliedFirstLine;
  int _appliedViewLineCount = 0;
  int _appliedModelLineCount = 0;
  Map<int, double> _multipliers = const <int, double>{};
  int _revision = 0;
  LineHeightsSnapshot? _cachedSnapshot;

  /// Monotonically increasing revision of the resolved geometry.
  ///
  /// Bumped only when the resolved view-line heights actually change (or when
  /// the manager is cleared while custom heights exist), so submitting the same
  /// decorations again does not invalidate layout caches.
  int get revision => _revision;

  /// Whether any decoration is registered (even if it resolves to no view line,
  /// e.g. it is entirely inside a folded region).
  bool get hasDecorations => _decorations.isNotEmpty;

  /// Whether any view line currently has a custom height.
  bool get hasCustomHeights => _multipliers.isNotEmpty;

  /// The registered decorations, in application order.
  List<EditorLineHeightDecoration> get decorations =>
      List<EditorLineHeightDecoration>.unmodifiable(_decorations);

  /// View line count of the last resolved projection (0 before the first apply).
  int get viewLineCount => _appliedViewLineCount;

  /// Whether the manager has been resolved against a `ViewModel`.
  bool get isBound => _viewModel != null;

  /// Replaces the decoration set and resolves it against [viewModel].
  ///
  /// Mirrors `LineHeightsManager` receiving the result of
  /// `CustomLineHeightData.fromDecorations`. Calling it with an equal
  /// decoration set / projection is a no-op for [revision].
  void apply(
    Iterable<EditorLineHeightDecoration> decorations,
    ViewModel viewModel,
  ) {
    _decorations = List<EditorLineHeightDecoration>.unmodifiable(decorations);
    _resolveAndPublish(viewModel);
  }

  /// Adds [decoration] or replaces the existing one with the same [id].
  void add(EditorLineHeightDecoration decoration, ViewModel viewModel) {
    final List<EditorLineHeightDecoration> next = _decorations.toList();
    final int index = next.indexWhere(
      (EditorLineHeightDecoration d) => d.id == decoration.id,
    );
    if (index >= 0) {
      next[index] = decoration;
    } else {
      next.add(decoration);
    }
    _decorations = List<EditorLineHeightDecoration>.unmodifiable(next);
    _resolveAndPublish(viewModel);
  }

  /// Removes the decoration with [id]; returns whether one was present.
  ///
  /// [viewModel] defaults to the projection from the last [apply]. When neither
  /// is available the resolved table is cleared.
  bool remove(String id, {ViewModel? viewModel}) {
    final int index = _decorations.indexWhere(
      (EditorLineHeightDecoration d) => d.id == id,
    );
    if (index < 0) return false;
    final List<EditorLineHeightDecoration> next = _decorations.toList()
      ..removeAt(index);
    _decorations = List<EditorLineHeightDecoration>.unmodifiable(next);
    final ViewModel? target = viewModel ?? _viewModel;
    if (target != null) {
      _resolveAndPublish(target);
    } else if (_multipliers.isNotEmpty) {
      _multipliers = const <int, double>{};
      _revision++;
      _cachedSnapshot = null;
    }
    return true;
  }

  /// Removes every decoration and unregisters the projection.
  void clear() {
    final bool hadGeometry = _multipliers.isNotEmpty;
    _decorations = const <EditorLineHeightDecoration>[];
    _viewModel = null;
    _appliedFirstLine = null;
    _appliedViewLineCount = 0;
    _appliedModelLineCount = 0;
    _multipliers = const <int, double>{};
    _cachedSnapshot = null;
    if (hadGeometry) _revision++;
  }

  /// Re-resolves the registered decorations when [viewModel]'s projection has
  /// been rebuilt since the last apply.
  ///
  /// Returns whether the projection binding changed. `ViewLayout.compute` calls
  /// this so folding/wrapping/line-count changes never leave heights attached to
  /// stale view lines. A plain in-place edit that keeps the projection shape
  /// unchanged is invisible here (`ViewModel` has no revision); callers refresh
  /// decorations on content changes.
  bool sync(ViewModel viewModel) {
    if (_decorations.isEmpty) return false;
    final ViewLine? firstLine = viewModel.viewLineCount > 0
        ? viewModel.getLine(1)
        : null;
    final bool sameProjection =
        identical(_viewModel, viewModel) &&
        _appliedViewLineCount == viewModel.viewLineCount &&
        _appliedModelLineCount == viewModel.model.getLineCount() &&
        identical(_appliedFirstLine, firstLine);
    if (sameProjection) return false;
    _resolveAndPublish(viewModel);
    return true;
  }

  void _resolveAndPublish(ViewModel viewModel) {
    final Map<int, double> next = _resolveMultipliers(_decorations, viewModel);
    _viewModel = viewModel;
    _appliedFirstLine = viewModel.viewLineCount > 0
        ? viewModel.getLine(1)
        : null;
    _appliedViewLineCount = viewModel.viewLineCount;
    _appliedModelLineCount = viewModel.model.getLineCount();
    if (_sameMultipliers(_multipliers, next)) {
      // Same geometry: keep the snapshot object so layout comparisons see no
      // change. If the view line count changed, the snapshot cache key
      // (viewLineCount) will force a rebuild on the next `snapshotFor`.
      return;
    }
    _multipliers = next;
    _revision++;
    _cachedSnapshot = null;
  }

  /// Builds (or reuses) the immutable snapshot for a layout of
  /// [viewLineCount] lines with [defaultLineHeight].
  ///
  /// The snapshot is cached per `(defaultLineHeight, viewLineCount, revision)`
  /// so constructing two `ViewLayout`s for the same frame returns the same
  /// object (and `needsRelayoutComparedTo` can compare by identity).
  LineHeightsSnapshot snapshotFor(double defaultLineHeight, int viewLineCount) {
    final LineHeightsSnapshot? cached = _cachedSnapshot;
    if (cached != null &&
        cached.defaultLineHeight == defaultLineHeight &&
        cached.viewLineCount == viewLineCount &&
        cached.revision == _revision) {
      return cached;
    }
    final LineHeightsSnapshot snapshot = LineHeightsSnapshot._(
      defaultLineHeight: defaultLineHeight,
      multipliers: _multipliers,
      viewLineCount: viewLineCount,
      revision: _revision,
    );
    _cachedSnapshot = snapshot;
    return snapshot;
  }

  /// Height of [viewLine] using the manager's [defaultLineHeight].
  double heightForViewLine(int viewLine) => snapshotFor(
    _defaultLineHeight,
    _appliedViewLineCount,
  ).heightFor(viewLine);

  /// Sum of heights of view lines `1 .. viewLine - 1` using the manager's
  /// [defaultLineHeight]. Mirrors upstream
  /// `getAccumulatedLineHeightsIncludingLineNumber(viewLine - 1)`.
  double offsetForViewLine(int viewLine) => snapshotFor(
    _defaultLineHeight,
    _appliedViewLineCount,
  ).offsetFor(viewLine);

  /// Locates [contentY] (relative to the top of view line 1) among the resolved
  /// lines, or null when outside them. Mirrors upstream
  /// `getWhitespaceAtVerticalOffset`'s line counterpart.
  ({int viewLine, double top, double height})? locate(double contentY) {
    final LineHeightsSnapshot snapshot = snapshotFor(
      _defaultLineHeight,
      _appliedViewLineCount,
    );
    return snapshot.locate(contentY);
  }

  /// Maximum multiplier per view line for [decorations] against [viewModel].
  ///
  /// Each decoration's model range is mapped through the projection without
  /// touching hidden model lines. Only visible view lines receive a multiplier.
  static Map<int, double> _resolveMultipliers(
    List<EditorLineHeightDecoration> decorations,
    ViewModel viewModel,
  ) {
    if (decorations.isEmpty || viewModel.viewLineCount == 0) {
      return const <int, double>{};
    }
    final Map<int, double> result = <int, double>{};
    for (final EditorLineHeightDecoration decoration in decorations) {
      if (decoration.multiplier <= 0) continue;
      final ({int startViewLine, int endViewLine})? span =
          _viewLineSpanForRange(viewModel, decoration.range);
      if (span == null) continue;
      for (
        int viewLine = span.startViewLine;
        viewLine <= span.endViewLine;
        viewLine++
      ) {
        final double previous = result[viewLine] ?? 0;
        if (decoration.multiplier > previous) {
          result[viewLine] = decoration.multiplier;
        }
      }
    }
    return result.isEmpty
        ? const <int, double>{}
        : Map<int, double>.unmodifiable(result);
  }

  /// View-line span of a model range: `[right-affinity row of start position,
  /// left-affinity row of end position]`, skipping hidden lines.
  ///
  /// View lines are ordered by model line number, so the span is found with two
  /// binary searches and no full scan of a 100k-line projection.
  static ({int startViewLine, int endViewLine})? _viewLineSpanForRange(
    ViewModel viewModel,
    Range range,
  ) {
    final int viewLineCount = viewModel.viewLineCount;
    final int modelLineCount = viewModel.model.getLineCount();
    if (viewLineCount <= 0 || modelLineCount <= 0) return null;

    final int startLine = range.startLineNumber.clamp(1, modelLineCount);
    final int endLine = range.endLineNumber.clamp(1, modelLineCount);

    // Lower bound: first view line whose model line is >= startLine.
    int lo = 1;
    int hi = viewLineCount + 1;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (viewModel.getLine(mid).modelLineNumber < startLine) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    int startViewLine = lo;
    if (startViewLine <= viewLineCount &&
        viewModel.getLine(startViewLine).modelLineNumber == startLine) {
      final int startColumn = range.startColumn.clamp(
        1,
        viewModel.model.getLineContent(startLine).length + 1,
      );
      startViewLine = _firstRowAtOrAfterColumn(
        viewModel,
        startViewLine,
        startColumn,
      );
    }

    // Upper bound: last view line whose model line is <= endLine.
    lo = 1;
    hi = viewLineCount + 1;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (viewModel.getLine(mid).modelLineNumber <= endLine) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    int endViewLine = lo - 1;
    if (endViewLine >= 1 &&
        viewModel.getLine(endViewLine).modelLineNumber == endLine) {
      final int endColumn = range.endColumn.clamp(
        1,
        viewModel.model.getLineContent(endLine).length + 1,
      );
      endViewLine = _lastRowAtOrBeforeColumn(viewModel, endViewLine, endColumn);
    }

    if (startViewLine < 1) startViewLine = 1;
    if (endViewLine > viewLineCount) endViewLine = viewLineCount;
    if (startViewLine > endViewLine) return null;
    return (startViewLine: startViewLine, endViewLine: endViewLine);
  }

  /// Row that owns [column] under right affinity (a wrap boundary belongs to
  /// the *next* row). Mirrors upstream `convertModelRangeToViewRange`'s start.
  static int _firstRowAtOrAfterColumn(
    ViewModel viewModel,
    int firstRow,
    int column,
  ) {
    final int count = viewModel.viewLineCount;
    final int modelLine = viewModel.getLine(firstRow).modelLineNumber;
    int last = firstRow;
    while (last < count &&
        viewModel.getLine(last + 1).modelLineNumber == modelLine) {
      last++;
    }
    int chosen = firstRow;
    for (int row = firstRow; row <= last; row++) {
      if (viewModel.getLine(row).startColumn <= column) {
        chosen = row;
      } else {
        break;
      }
    }
    return chosen;
  }

  /// Row that owns [column] under left affinity (a wrap boundary belongs to the
  /// *previous* row). Mirrors upstream `convertModelRangeToViewRange`'s end.
  static int _lastRowAtOrBeforeColumn(
    ViewModel viewModel,
    int lastRow,
    int column,
  ) {
    final int modelLine = viewModel.getLine(lastRow).modelLineNumber;
    int first = lastRow;
    while (first > 1 &&
        viewModel.getLine(first - 1).modelLineNumber == modelLine) {
      first--;
    }
    int chosen = lastRow;
    for (int row = first; row <= lastRow; row++) {
      if (column <= viewModel.getLine(row).endColumn + 1) {
        chosen = row;
        break;
      }
    }
    return chosen;
  }

  static bool _sameMultipliers(Map<int, double> a, Map<int, double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final MapEntry<int, double> entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'LineHeightsManager(decorations: ${_decorations.length}, '
      'customLines: ${_multipliers.length}, rev: $_revision)';
}
