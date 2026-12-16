// ViewLayout: viewport geometry and vertical positioning.
//
// 1:1 reference: `src/vs/editor/common/viewLayout/viewLayout.ts` plus
// `linesLayout.ts` / `verticalObjects.ts` / `lineHeights.ts`. This layer answers
// "where is view line N on screen" and "which view lines are inside the
// viewport" — the arithmetic that turns a `ViewModel` projection into pixels.
//
// It is deliberately view-model-aware rather than model-aware: every number it
// deals with is a **view line**, so folding and wrapping are already accounted
// for before it runs. That is the whole point of having both layers.
//
// **WP3 single vertical authority.** Every vertical quantity — line top/bottom,
// content height, the visible/built row window, content-y hit testing, view zone
// positions and reveal scroll offsets — is computed here and nowhere else.
// Callers must ask this object instead of deriving `(line - 1) * lineHeight`
// themselves. The legacy helpers on `EditorLineMetrics` and the `computeRowWindow`
// entry point are thin wrappers over the fixed-height arithmetic below so old
// call sites cannot drift.
//
// Geometry sources, in ascending order of cost:
//
//   * **Fast path** — fixed line height, no custom heights and no zone with
//     height: every query is the O(1) fixed-height formula (apart from the
//     per-frame `EditorRowWindow`). This is what keeps 100k-line documents cheap
//     and what all pre-WP3 callers get.
//   * **Custom line heights (P2)** — a `LineHeightsManager` snapshot gives the
//     height of each decorated view line and O(log n) prefix sums.
//   * **View zones (P3)** — `ViewZoneSpec`s are resolved against the `ViewModel`
//     to an `afterViewLine` (folding/wrapping/`afterColumn`/`showInHiddenAreas`),
//     sorted by `(afterViewLine, ordinal)`, and assigned content-space tops
//     between lines. Zones are whitespace: they never create or renumber view
//     lines.
//
// Both extensions compose: line heights and zones are resolved once when the
// layout is built, then every query is O(log n) at worst. The layout is a value
// object for one frame: the line-height snapshot and the zone geometry are
// immutable, so later mutations of the manager/controller cannot change a layout
// already handed to the render tree (the next frame builds a new one and
// `needsRelayoutComparedTo` sees the revision change).
//
// The relationship to the other pieces:
//   * `EditorLineMetrics` owns *the row height rules* (golden ratio, em units,
//     minimum) — this layer consumes them;
//   * `LineHeightsManager` / `ViewZones` own *the declarations* — this layer
//     resolves and positions them;
//   * `EditorScrollState` owns *the offset the user moved* — this layer consumes it;
//   * `EditorRowWindow` is the value object describing the materialised band; this
//     layer is the only producer of it.

import 'editor_line_metrics.dart';
import 'editor_row_window.dart';
import 'line_heights.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Vertical geometry of one frame.
///
/// A value object: recomputed from (viewModel, metrics, scroll, line heights,
/// zones) whenever any of them changes, and compared by value so the view can
/// skip a relayout.
class ViewLayout {
  ViewLayout._({
    required this.metrics,
    required this.viewLineCount,
    required this.scrollTop,
    required this.viewportHeight,
    required this.overscanRows,
    required this.paddingTop,
    required this.paddingBottom,
    required LineHeightsSnapshot? lineHeights,
    required _ZoneGeometry zoneGeometry,
    required this.zonesRevision,
    required this.lineHeightsRevision,
    required Object? projectionAnchor,
    required Object? projectionTail,
    required double minLineHeight,
  }) : _lineHeights = lineHeights,
       _zoneGeometry = zoneGeometry,
       _projectionAnchor = projectionAnchor,
       _projectionTail = projectionTail,
       _minLineHeight = minLineHeight;

  /// Builds the layout from bare inputs (no `ViewModel`).
  ///
  /// [viewZones] are resolved with an **identity** projection (model line ==
  /// view line, no folding/wrapping): this is the right thing for tests and for
  /// callers that already know the view-line count, and it is what keeps the
  /// fixed-height fast path allocation-light. Use [ViewLayout.compute] whenever
  /// zones are anchored in model space and folding/wrapping is possible.
  ///
  /// [paddingTop] / [paddingBottom] override `metrics.paddingTop` /
  /// `metrics.paddingBottom` when provided (they are not additive).
  factory ViewLayout({
    required EditorLineMetrics metrics,
    required int viewLineCount,
    required double scrollTop,
    required double viewportHeight,
    int overscanRows = 2,
    double? paddingTop,
    double? paddingBottom,
    LineHeightsManager? lineHeights,
    Iterable<ViewZoneSpec> viewZones = const <ViewZoneSpec>[],
    ViewZoneController? viewZoneController,
  }) {
    final double top = paddingTop ?? metrics.paddingTop;
    final double bottom = paddingBottom ?? metrics.paddingBottom;
    final LineHeightsSnapshot? snapshot = lineHeights?.snapshotFor(
      metrics.lineHeight,
      viewLineCount,
    );
    final Iterable<ViewZoneSpec> specs = viewZoneController?.zones ?? viewZones;
    final List<_PendingZone> pending = <_PendingZone>[];
    int index = 0;
    for (final ViewZoneSpec spec in specs) {
      pending.add(
        _resolveIdentityZone(spec, viewLineCount, metrics.lineHeight, index++),
      );
    }
    return _create(
      metrics: metrics,
      viewLineCount: viewLineCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      overscanRows: overscanRows,
      paddingTop: top,
      paddingBottom: bottom,
      snapshot: snapshot,
      pending: pending,
      zonesRevision: viewZoneController?.revision ?? 0,
      projectionAnchor: null,
      projectionTail: null,
    );
  }

  /// Builds the layout for the current state.
  ///
  /// 1:1: `ViewLayout.onFlushed(viewLineCount, customLineHeights)` +
  /// `getLinesViewportData()` + `getWhitespaceViewportData()`.
  ///
  /// [lineHeights] is synced against [viewModel] before use (so a projection
  /// rebuild from folding/wrapping/line-count changes cannot leave heights on
  /// stale view lines). [viewZoneController] takes precedence over [viewZones]
  /// when both are supplied; its [ViewZoneController.revision] is recorded for
  /// relayout detection.
  factory ViewLayout.compute({
    required EditorLineMetrics metrics,
    required ViewModel viewModel,
    required double scrollTop,
    required double viewportHeight,
    int overscanRows = 2,
    LineHeightsManager? lineHeights,
    Iterable<ViewZoneSpec> viewZones = const <ViewZoneSpec>[],
    ViewZoneController? viewZoneController,
    double? paddingTop,
    double? paddingBottom,
  }) {
    final double top = paddingTop ?? metrics.paddingTop;
    final double bottom = paddingBottom ?? metrics.paddingBottom;
    lineHeights?.sync(viewModel);
    final int viewLineCount = viewModel.viewLineCount;
    final LineHeightsSnapshot? snapshot = lineHeights?.snapshotFor(
      metrics.lineHeight,
      viewLineCount,
    );
    final Iterable<ViewZoneSpec> specs = viewZoneController?.zones ?? viewZones;
    final List<_PendingZone> pending = <_PendingZone>[];
    int index = 0;
    for (final ViewZoneSpec spec in specs) {
      pending.add(
        viewLineCount > 0
            ? _resolveViewModelZone(
                spec: spec,
                viewModel: viewModel,
                defaultLineHeight: metrics.lineHeight,
                index: index++,
              )
            : _resolveIdentityZone(spec, 0, metrics.lineHeight, index++),
      );
    }
    return _create(
      metrics: metrics,
      viewLineCount: viewLineCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      overscanRows: overscanRows,
      paddingTop: top,
      paddingBottom: bottom,
      snapshot: snapshot,
      pending: pending,
      zonesRevision: viewZoneController?.revision ?? 0,
      projectionAnchor: viewLineCount > 0 ? viewModel.getLine(1) : null,
      projectionTail: viewLineCount > 0
          ? viewModel.getLine(viewLineCount)
          : null,
    );
  }

  /// Builds the layout from a bare row count.
  ///
  /// Used by callers that already know the view-line count (the viewport reads
  /// `_rows.rowCount`, hit testing / reveal use the current row count) without
  /// needing a `ViewModel` instance. Same arithmetic as [ViewLayout.compute].
  factory ViewLayout.forRowCount({
    required EditorLineMetrics metrics,
    required int viewLineCount,
    required double scrollTop,
    required double viewportHeight,
    int overscanRows = 2,
    double? paddingTop,
    double? paddingBottom,
    LineHeightsManager? lineHeights,
    Iterable<ViewZoneSpec> viewZones = const <ViewZoneSpec>[],
    ViewZoneController? viewZoneController,
  }) => ViewLayout(
    metrics: metrics,
    viewLineCount: viewLineCount,
    scrollTop: scrollTop,
    viewportHeight: viewportHeight,
    overscanRows: overscanRows,
    paddingTop: paddingTop,
    paddingBottom: paddingBottom,
    lineHeights: lineHeights,
    viewZones: viewZones,
    viewZoneController: viewZoneController,
  );

  final EditorLineMetrics metrics;

  /// Total number of view lines to position.
  final int viewLineCount;

  final double scrollTop;
  final double viewportHeight;

  /// Rows built beyond the visible band, so a fling never shows blank edges.
  final int overscanRows;

  /// `editor.padding.top`, already included in every content-space offset.
  final double paddingTop;

  /// `editor.padding.bottom`, included in [contentHeight].
  final double paddingBottom;

  final LineHeightsSnapshot? _lineHeights;
  final _ZoneGeometry _zoneGeometry;
  final Object? _projectionAnchor;
  final Object? _projectionTail;
  final double _minLineHeight;

  /// Zone controller revision captured when this layout was built (`0` when the
  /// layout was built from a raw list).
  final int zonesRevision;

  /// Line-height manager revision captured when this layout was built (`-1`
  /// when no manager was supplied).
  final int lineHeightsRevision;

  static ViewLayout _create({
    required EditorLineMetrics metrics,
    required int viewLineCount,
    required double scrollTop,
    required double viewportHeight,
    required int overscanRows,
    required double paddingTop,
    required double paddingBottom,
    required LineHeightsSnapshot? snapshot,
    required List<_PendingZone> pending,
    required int zonesRevision,
    required Object? projectionAnchor,
    required Object? projectionTail,
  }) {
    final _ZoneGeometry geometry = _ZoneGeometry.build(
      pending: pending,
      snapshot: snapshot,
      defaultLineHeight: metrics.lineHeight,
      paddingTop: paddingTop,
    );
    final double minLineHeight = snapshot != null && snapshot.hasCustomHeights
        ? snapshot.minLineHeight
        : metrics.lineHeight;
    return ViewLayout._(
      metrics: metrics,
      viewLineCount: viewLineCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      overscanRows: overscanRows,
      paddingTop: paddingTop,
      paddingBottom: paddingBottom,
      lineHeights: snapshot,
      zoneGeometry: geometry,
      zonesRevision: zonesRevision,
      lineHeightsRevision: snapshot?.revision ?? -1,
      projectionAnchor: projectionAnchor,
      projectionTail: projectionTail,
      minLineHeight: minLineHeight < 0 ? 0 : minLineHeight,
    );
  }

  // ---------------------------------------------------------------------------
  // Fixed-height arithmetic (the one implementation shared by the legacy APIs)
  // ---------------------------------------------------------------------------

  /// Content-space top edge of a fixed-height row.
  ///
  /// [paddingTop] is part of the content offset, matching `linesLayout.ts`'s
  /// `getVerticalOffsetForLineNumber` (`... + this._paddingTop`).
  static double fixedRowTop({
    required double paddingTop,
    required double lineHeight,
    required int viewLineNumber,
  }) => paddingTop + (viewLineNumber - 1) * lineHeight;

  /// Content height of a fixed-height document.
  static double fixedContentHeight({
    required double paddingTop,
    required double paddingBottom,
    required double lineHeight,
    required int totalLines,
  }) => paddingTop + totalLines * lineHeight + paddingBottom;

  /// Row index containing a content-space offset (1-based).
  ///
  /// Like `EditorLineMetrics.rowAtContentY`, this is the raw inverse: it can
  /// exceed `totalLines` past the last row, so callers that need a valid row
  /// clamp it. `lineAtContentY` is the bounds-aware variant.
  static int fixedRowAtContentY({
    required double paddingTop,
    required double lineHeight,
    required double y,
  }) {
    final int row = ((y - paddingTop) / lineHeight).floor() + 1;
    return row < 1 ? 1 : row;
  }

  /// Visible row range for a fixed-height viewport.
  ///
  /// Mirrors `ViewLayout.getLinesViewportData`: the first row is the one
  /// *containing* the scroll offset, and the last is the one containing the
  /// bottom edge, both clamped to `[1, totalLines]`.
  static ({int startLineNumber, int endLineNumber}) fixedVisibleRowRange({
    required double paddingTop,
    required double lineHeight,
    required double scrollTop,
    required double viewportHeight,
    required int totalLines,
  }) {
    if (totalLines <= 0) {
      return (startLineNumber: 1, endLineNumber: 1);
    }
    final double contentTop = scrollTop - paddingTop;
    int first = (contentTop / lineHeight).floor() + 1;
    int last = ((contentTop + viewportHeight) / lineHeight).ceil();

    if (first < 1) first = 1;
    if (last < first) last = first;
    if (first > totalLines) first = totalLines;
    if (last > totalLines) last = totalLines;

    return (startLineNumber: first, endLineNumber: last);
  }

  // ---------------------------------------------------------------------------
  // Basic geometry queries
  // ---------------------------------------------------------------------------

  /// The default (and, without custom heights, only) row height.
  double get defaultLineHeight => metrics.lineHeight;

  /// 1:1: `getLineHeight()` — retained as the default-line-height alias.
  double get lineHeight => defaultLineHeight;

  /// True when all vertical geometry is the fixed-height fast path.
  bool get _fastPath =>
      !(_lineHeights?.hasCustomHeights ?? false) &&
      _zoneGeometry.totalHeight == 0;

  /// Whether any view line has a custom height in this layout.
  bool get hasCustomLineHeights => _lineHeights?.hasCustomHeights ?? false;

  /// Whether any zone occupies vertical space (hidden zero-height zones do not
  /// count). Use [resolvedZones] to inspect hidden ones.
  bool get hasVisibleZones =>
      _zoneGeometry.zones.any((ResolvedViewZone zone) => zone.height > 0);

  /// Row height of [viewLineNumber].
  ///
  /// 1:1: `getLineHeightForLineNumber`. On the fixed-height fast path this is
  /// [defaultLineHeight]; with custom heights it returns the resolved height of
  /// the view line.
  double lineHeightFor(int viewLineNumber) =>
      _lineHeights?.heightFor(viewLineNumber) ?? defaultLineHeight;

  /// 1:1: `getVerticalOffsetForLineNumber` — content-space top edge.
  ///
  /// Includes `paddingTop`, every line above [viewLineNumber], and every zone
  /// above it (including a zone anchored immediately before it). No scroll.
  double lineTop(int viewLineNumber) {
    if (_fastPath) {
      return fixedRowTop(
        paddingTop: paddingTop,
        lineHeight: defaultLineHeight,
        viewLineNumber: viewLineNumber,
      );
    }
    return paddingTop +
        _lineHeightSumThrough(viewLineNumber - 1) +
        _zoneGeometry.prefixBefore(viewLineNumber);
  }

  /// 1:1: `getVerticalOffsetForLineNumber(line, includeViewZones: true)`.
  ///
  /// The top of [viewLineNumber] **excluding** zones anchored immediately before
  /// it (the edge semantics used when deciding whether the gap belongs to this
  /// line or to the previous one). With no zones this equals [lineTop].
  double lineTopExcludingAdjacentZone(int viewLineNumber) {
    if (_fastPath) return lineTop(viewLineNumber);
    return lineTop(viewLineNumber) -
        _zoneGeometry.heightsAt(viewLineNumber - 1);
  }

  /// Content-space bottom edge of [viewLineNumber].
  ///
  /// Equals `lineTop + lineHeightFor`, i.e. upstream
  /// `getVerticalOffsetAfterLineNumber(line)` (zones anchored *after* the line
  /// are not included; use [lineBottomIncludingAdjacentZone] for that edge).
  double lineBottom(int viewLineNumber) =>
      lineTop(viewLineNumber) + lineHeightFor(viewLineNumber);

  /// 1:1: `getVerticalOffsetAfterLineNumber(line, includeViewZones: true)`.
  ///
  /// The bottom edge of [viewLineNumber] **plus** any zone anchored immediately
  /// after it. For the last line this includes trailing zones.
  double lineBottomIncludingAdjacentZone(int viewLineNumber) {
    if (_fastPath) return lineBottom(viewLineNumber);
    return lineBottom(viewLineNumber) + _zoneGeometry.heightsAt(viewLineNumber);
  }

  /// 1:1: `getHeight()` — the scrollable content height.
  ///
  /// `paddingTop + Σ line heights + Σ visible zone heights + paddingBottom`.
  double get contentHeight {
    if (_fastPath) {
      return fixedContentHeight(
        paddingTop: paddingTop,
        paddingBottom: paddingBottom,
        lineHeight: defaultLineHeight,
        totalLines: viewLineCount,
      );
    }
    return contentHeightFor(viewLineCount);
  }

  /// Content height if the document had [totalLines] view lines.
  ///
  /// Custom line heights are extrapolated for lines beyond the resolved
  /// snapshot; zones anchored at or before [totalLines] are included (all zones
  /// when `totalLines == viewLineCount`).
  double contentHeightFor(int totalLines) {
    final int lines = totalLines < 0 ? 0 : totalLines;
    if (_fastPath && lines == viewLineCount) {
      return fixedContentHeight(
        paddingTop: paddingTop,
        paddingBottom: paddingBottom,
        lineHeight: defaultLineHeight,
        totalLines: lines,
      );
    }
    return paddingTop +
        _lineHeightSumThrough(lines) +
        _zoneGeometry.prefixBefore(lines + 1) +
        paddingBottom;
  }

  /// 1:1: `getScrollOffset()`.
  double get scrollOffset => scrollTop;

  /// The maximum scroll offset.
  double get maxScrollTop {
    final double max = contentHeight - viewportHeight;
    return max > 0 ? max : 0;
  }

  /// Content-space y of the viewport's top edge.
  double get viewportTop => scrollTop;

  /// Content-space y of the viewport's bottom edge.
  double get viewportBottom => scrollTop + viewportHeight;

  /// Sum of the heights of view lines `1 .. lines` (relative to the top of line
  /// 1; padding and zones are not included).
  double _lineHeightSumThrough(int lines) {
    if (lines <= 0) return 0;
    final LineHeightsSnapshot? snapshot = _lineHeights;
    if (snapshot == null || !snapshot.hasCustomHeights) {
      return defaultLineHeight * lines;
    }
    return snapshot.offsetFor(lines + 1);
  }

  /// 1:1: `getLineNumberAtVerticalOffset(verticalOffset)` — view coordinates.
  ///
  /// Clamped to the document, like Monaco's version.
  int lineNumberAtVerticalOffset(double verticalOffset) {
    if (viewLineCount <= 0) return 1;
    final int line = lineNumberAtContentY(verticalOffset + scrollTop);
    if (line < 1) return 1;
    if (line > viewLineCount) return viewLineCount;
    return line;
  }

  /// Raw row containing a content-space y (1-based).
  ///
  /// On the fixed-height fast path this is the raw division (unbounded above,
  /// matching `EditorLineMetrics.rowAtContentY`). With custom heights/zones a
  /// y inside a zone maps to the line the zone is anchored after (or line 1 for
  /// a zone before the first line) and y past the content clamps to the last
  /// line. Use [locateContentY] to distinguish a zone hit from a line hit.
  int lineNumberAtContentY(double contentY) {
    if (_fastPath) {
      return fixedRowAtContentY(
        paddingTop: paddingTop,
        lineHeight: defaultLineHeight,
        y: contentY,
      );
    }
    if (viewLineCount <= 0) return 1;
    final ({
      int? viewLine,
      ResolvedViewZone? zone,
      bool inPadding,
      double top,
      double height,
    })
    hit = _locateDynamic(contentY);
    if (hit.zone != null) return _nearestLineForZone(hit.zone!);
    if (hit.viewLine != null) return hit.viewLine!;
    return contentY < paddingTop ? 1 : viewLineCount;
  }

  /// The view line containing [contentY], or null when [contentY] is outside
  /// the text (top/bottom padding, or past the document).
  ///
  /// Unlike [lineNumberAtContentY], this never returns a row outside
  /// `[1, viewLineCount]`. With zones, a y inside a zone returns the line the
  /// zone is anchored after (or line 1 for a zone before the first line) — the
  /// `nearestLine` interpretation; callers that need to suppress caret movement
  /// should use [locateContentY] and inspect `zone.hitPolicy`.
  int? lineAtContentY(double contentY) {
    if (_fastPath) {
      if (viewLineCount <= 0) return null;
      if (contentY < paddingTop) return null;
      final int line = lineNumberAtContentY(contentY);
      if (line > viewLineCount) return null;
      return line;
    }
    if (viewLineCount <= 0) return null;
    final ({
      int? viewLine,
      ResolvedViewZone? zone,
      bool inPadding,
      double top,
      double height,
    })
    hit = _locateDynamic(contentY);
    if (hit.zone != null) return _nearestLineForZone(hit.zone!);
    if (hit.inPadding) return null;
    return hit.viewLine;
  }

  /// Where a content-space y lands: inside a line, inside a view zone, or in the
  /// surrounding padding.
  ///
  /// `top`/`height` describe the matched band in content coordinates. With no
  /// zones, `zone` is always null and `viewLine == null` means `inPadding` is
  /// true. A zone hit returns `viewLine: null`, `zone != null`, `inPadding:
  /// false`; callers should branch on `zone` first, then `viewLine`, then
  /// padding.
  ({
    int? viewLine,
    ResolvedViewZone? zone,
    bool inPadding,
    double top,
    double height,
  })
  locateContentY(double contentY) {
    if (_fastPath) return _locateFixed(contentY);
    return _locateDynamic(contentY);
  }

  ({
    int? viewLine,
    ResolvedViewZone? zone,
    bool inPadding,
    double top,
    double height,
  })
  _locateFixed(double contentY) {
    if (viewLineCount <= 0) {
      return (
        viewLine: null,
        zone: null,
        inPadding: true,
        top: paddingTop,
        height: paddingBottom,
      );
    }
    if (contentY < paddingTop) {
      return (
        viewLine: null,
        zone: null,
        inPadding: true,
        top: 0,
        height: paddingTop,
      );
    }
    final int line = lineNumberAtContentY(contentY);
    if (line > viewLineCount) {
      final double textBottom = lineBottom(viewLineCount);
      return (
        viewLine: null,
        zone: null,
        inPadding: true,
        top: textBottom,
        height: paddingBottom,
      );
    }
    return (
      viewLine: line,
      zone: null,
      inPadding: false,
      top: lineTop(line),
      height: lineHeightFor(line),
    );
  }

  ({
    int? viewLine,
    ResolvedViewZone? zone,
    bool inPadding,
    double top,
    double height,
  })
  _locateDynamic(double contentY) {
    // Content bottom before the bottom padding: lines and zones are contiguous
    // on `[paddingTop, contentTextBottom)`.
    final double contentTextBottom = contentHeight - paddingBottom;
    if (contentY < paddingTop) {
      return (
        viewLine: null,
        zone: null,
        inPadding: true,
        top: 0,
        height: paddingTop,
      );
    }
    if (contentY >= contentTextBottom || viewLineCount <= 0) {
      if (viewLineCount <= 0) {
        final ResolvedViewZone? zone = _zoneGeometry.zoneAt(contentY);
        if (zone != null) {
          return (
            viewLine: null,
            zone: zone,
            inPadding: false,
            top: zone.top,
            height: zone.height,
          );
        }
      }
      return (
        viewLine: null,
        zone: null,
        inPadding: true,
        top: contentTextBottom,
        height: paddingBottom,
      );
    }

    final ResolvedViewZone? zone = _zoneGeometry.zoneAt(contentY);
    if (zone != null) {
      return (
        viewLine: null,
        zone: zone,
        inPadding: false,
        top: zone.top,
        height: zone.height,
      );
    }

    // First line whose bottom edge is strictly past contentY. (A y inside a
    // zone was handled above; zones occupy the gaps between line bands.)
    int lo = 1;
    int hi = viewLineCount;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (lineBottom(mid) <= contentY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final int line = lo;
    return (
      viewLine: line,
      zone: null,
      inPadding: false,
      top: lineTop(line),
      height: lineHeightFor(line),
    );
  }

  int _nearestLineForZone(ResolvedViewZone zone) {
    final int anchor = zone.afterViewLine;
    if (anchor < 1) return 1;
    if (anchor > viewLineCount) return viewLineCount;
    return anchor;
  }

  // ---------------------------------------------------------------------------
  // View zones
  // ---------------------------------------------------------------------------

  /// All resolved zones in vertical order, including hidden ones (height 0).
  List<ResolvedViewZone> get resolvedZones => _zoneGeometry.zones;

  /// Zones that occupy height and overlap the current viewport band.
  ///
  /// Hidden zones (height 0) and zones entirely above/below the viewport are
  /// excluded. This is what `EditorViewport` renders and hit testing resolves.
  late final List<ResolvedViewZone> _zonesInViewport =
      _computeZonesInViewport();

  List<ResolvedViewZone> _computeZonesInViewport() {
    if (_zoneGeometry.zones.isEmpty) return const <ResolvedViewZone>[];
    final double top = scrollTop;
    final double bottom = scrollTop + viewportHeight;
    final List<ResolvedViewZone> result = <ResolvedViewZone>[];
    for (final ResolvedViewZone zone in _zoneGeometry.zones) {
      if (zone.height > 0 &&
          zone.top < bottom &&
          zone.top + zone.height > top) {
        result.add(zone);
      }
    }
    return List<ResolvedViewZone>.unmodifiable(result);
  }

  /// Zones visible in the current viewport (see [_computeZonesInViewport]).
  List<ResolvedViewZone> get zonesInViewport => _zonesInViewport;

  /// Widest `minWidthInPx` among all resolved zones (`0` when none).
  ///
  /// The viewport folds this into its content width so horizontal scrolling can
  /// reach the widest zone. Mirrors upstream `LinesLayout.getWhitespaceMinWidth`.
  double get minZoneWidth => _zoneGeometry.maxMinWidth;

  // ---------------------------------------------------------------------------
  // Visible window
  // ---------------------------------------------------------------------------

  /// Visible row range for the current viewport.
  ({int startLineNumber, int endLineNumber}) get visibleRowRange {
    if (_fastPath) {
      return fixedVisibleRowRange(
        paddingTop: paddingTop,
        lineHeight: defaultLineHeight,
        scrollTop: scrollTop,
        viewportHeight: viewportHeight,
        totalLines: viewLineCount,
      );
    }
    if (viewLineCount <= 0) {
      return (startLineNumber: 1, endLineNumber: 1);
    }
    int first = _firstLineWithBottomAfter(scrollTop);
    int last = _firstLineWithTopAfterAtLeast(scrollTop + viewportHeight);
    if (last < first) last = first;
    return (startLineNumber: first, endLineNumber: last);
  }

  /// Smallest line whose content-space bottom edge is strictly greater than
  /// [contentY]. Returns the last line when the point is past the document.
  ///
  /// Mirrors upstream `getLineNumberAtOrAfterVerticalOffset`, including the
  /// "y inside a zone" rule: the first line *below* the zone.
  int _firstLineWithBottomAfter(double contentY) {
    if (lineBottom(viewLineCount) <= contentY) return viewLineCount;
    int lo = 1;
    int hi = viewLineCount;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (lineBottom(mid) > contentY) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// Content-space edge just after [line]: the top of the next line, or the
  /// bottom of the last line plus trailing zones for the last line.
  double _topAfterLine(int line) => line < viewLineCount
      ? lineTop(line + 1)
      : lineBottom(viewLineCount) + _zoneGeometry.heightsAt(viewLineCount);

  /// Smallest line whose "edge after the line" reaches [contentY] (the line
  /// containing the bottom edge of the viewport). Returns the last line when the
  /// viewport bottom is past the document.
  int _firstLineWithTopAfterAtLeast(double contentY) {
    if (_topAfterLine(viewLineCount) < contentY) return viewLineCount;
    int lo = 1;
    int hi = viewLineCount;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_topAfterLine(mid) >= contentY) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  /// The visible band, computed by the shared window algorithm.
  late final EditorRowWindow _window = _computeWindow();

  EditorRowWindow _computeWindow() {
    final ({int startLineNumber, int endLineNumber}) visible = visibleRowRange;
    final int firstBuilt = visible.startLineNumber - overscanRows < 1
        ? 1
        : visible.startLineNumber - overscanRows;
    final int lastBuilt = visible.endLineNumber + overscanRows > viewLineCount
        ? viewLineCount
        : visible.endLineNumber + overscanRows;
    return EditorRowWindow(
      firstVisible: visible.startLineNumber,
      lastVisible: visible.endLineNumber,
      firstBuilt: firstBuilt,
      lastBuilt: lastBuilt,
      totalLines: viewLineCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      lineHeight: defaultLineHeight,
      paddingTop: paddingTop,
    );
  }

  /// The window to materialise, as a pure value object.
  EditorRowWindow get window_ => _window;

  /// First visible view line (1-based).
  int get firstVisibleLine => _window.firstVisible;

  /// Last visible view line (1-based).
  int get lastVisibleLine => _window.lastVisible;

  /// First view line to materialise (includes overscan).
  int get firstBuiltLine => _window.firstBuilt;

  /// Last view line to materialise (includes overscan).
  int get lastBuiltLine => _window.lastBuilt;

  /// 1:1: `getVerticalOffsetForLineNumber(viewLineNumber)`.
  ///
  /// The *viewport-relative* top edge: content position minus scroll.
  double verticalOffsetForLine(int viewLineNumber) =>
      lineTop(viewLineNumber) - scrollTop;

  /// The content-space top edge (no scroll subtracted).
  double contentOffsetForLine(int viewLineNumber) => lineTop(viewLineNumber);

  /// 1:1: `getCurrentViewport()` — the view-line range on screen.
  ({int startLineNumber, int endLineNumber}) get currentViewport =>
      (startLineNumber: firstVisibleLine, endLineNumber: lastVisibleLine);

  /// 1:1: `getLinesViewportData()` — the band plus its pixel bounds.
  ///
  /// `zonesInViewport` is the zone counterpart of the built row window: a zone
  /// whose band overlaps the visible viewport (not the overscan band).
  ({
    int firstVisible,
    int lastVisible,
    double top,
    double bottom,
    double contentHeight,
    double firstLineDeltaTop,
    List<ResolvedViewZone> zonesInViewport,
  })
  get viewportData => (
    firstVisible: firstVisibleLine,
    lastVisible: lastVisibleLine,
    top: lineTop(firstVisibleLine) - scrollTop,
    bottom: lineBottom(lastVisibleLine) - scrollTop,
    contentHeight: contentHeight,
    firstLineDeltaTop: lineTop(firstVisibleLine) - scrollTop,
    zonesInViewport: zonesInViewport,
  );

  /// Number of full rows a viewport of [height] can display.
  ///
  /// Used by paging and cursor movement so they do not re-derive the division
  /// from `lineHeight`/`viewportHeight` themselves.
  int lineCountForViewportHeight(double height) {
    if (lineHeight <= 0 || height <= 0) return 0;
    return (height / lineHeight).floor();
  }

  // ---------------------------------------------------------------------------
  // Reveal / scroll offsets
  // ---------------------------------------------------------------------------

  /// Content offset that puts [viewLineNumber]'s top edge at the viewport top.
  double scrollOffsetForLineTop(int viewLineNumber) => lineTop(viewLineNumber);

  /// 1:1: `revealLine`'s minimal-scroll rule, expressed as "what offset would
  /// make [viewLineNumber] visible".
  ///
  /// Uses the line's actual top and bottom in content space, so zones above the
  /// line and custom line heights are taken into account. A zone anchored
  /// *after* the line is not part of the line's box (upstream reveal uses
  /// `getVerticalOffsetForLineNumber + lineHeight`); include it explicitly via
  /// [scrollOffsetToRevealRange] / [scrollOffsetForLineTop] if needed.
  ///
  /// Returns null when the line is already fully visible, so the caller can avoid
  /// a redundant scroll (and the rebuild it would trigger).
  double? scrollOffsetToReveal(int viewLineNumber) {
    final double top = lineTop(viewLineNumber);
    final double bottom = lineBottom(viewLineNumber);

    if (top < scrollTop) return top;
    if (bottom > scrollTop + viewportHeight) {
      final double target = bottom - viewportHeight;
      return target < 0 ? 0 : target;
    }
    return null;
  }

  /// Design-doc name for [scrollOffsetToReveal] (P1/P2 callers).
  double? scrollOffsetToRevealLine(int viewLineNumber) =>
      scrollOffsetToReveal(viewLineNumber);

  /// Minimal scroll offset that reveals the inclusive view-line range.
  ///
  /// Matches upstream `_computeMinimumScrolling` for a range: a range taller than
  /// the viewport reveals its top edge; otherwise the smallest scroll that brings
  /// either edge into view. Returns null when the range is already visible.
  double? scrollOffsetToRevealRange(int startLineNumber, int endLineNumber) {
    if (viewLineCount <= 0) return null;
    int start = startLineNumber.clamp(1, viewLineCount);
    int end = endLineNumber.clamp(start, viewLineCount);
    final double boxStart = lineTop(start);
    final double boxEnd = lineBottom(end);
    final double viewportEnd = scrollTop + viewportHeight;
    final double boxLength = boxEnd - boxStart;

    double next;
    if (boxLength >= viewportHeight) {
      next = boxStart;
    } else if (boxStart < scrollTop) {
      next = boxStart;
    } else if (boxEnd > viewportEnd) {
      next = boxEnd - viewportHeight;
      if (next < 0) next = 0;
    } else {
      return null;
    }
    return next == scrollTop ? null : next;
  }

  /// Whether this layout differs from [other] in a way that changes pixels.
  ///
  /// Scroll changes matter only when they move a row boundary or bring a
  /// different set of zones into the viewport; a strict equality here would
  /// relayout on every sub-pixel scroll. The threshold is the smallest row height
  /// in the layout (default or custom), so a scroll smaller than any row cannot
  /// reveal a row outside the built band (the overscan covers the partial row at
  /// each edge).
  bool needsRelayoutComparedTo(ViewLayout? other) {
    if (other == null) return true;
    if (other.viewLineCount != viewLineCount) return true;
    if (!other.metrics.sameGeometry(metrics)) return true;
    if (other.viewportHeight != viewportHeight) return true;
    if (other.overscanRows != overscanRows) return true;
    if (other.paddingTop != paddingTop ||
        other.paddingBottom != paddingBottom) {
      return true;
    }
    // A rebuilt projection (fold/wrap/settings change) allocates new ViewLine
    // objects for every row; an in-place identity edit keeps the anchor object.
    if (!identical(other._projectionAnchor, _projectionAnchor) ||
        !identical(other._projectionTail, _projectionTail)) {
      return true;
    }
    if (!identical(other._lineHeights, _lineHeights)) return true;
    if (other.lineHeightsRevision != lineHeightsRevision) return true;
    if (other.zonesRevision != zonesRevision) return true;
    if (!_sameZoneGeometry(other._zoneGeometry.zones, _zoneGeometry.zones)) {
      return true;
    }
    if (other.scrollTop == scrollTop) return false;

    // A zone entering/leaving the viewport changes which builders must exist.
    if (!_sameZoneIds(other.zonesInViewport, zonesInViewport)) return true;

    final double delta = (scrollTop - other.scrollTop).abs();
    if (_minLineHeight > 0) {
      if (delta >= _minLineHeight) return true;
    } else if (delta > 0) {
      return true;
    }
    if (firstVisibleLine < other.firstBuiltLine) return true;
    if (lastVisibleLine > other.lastBuiltLine) return true;
    return false;
  }

  static bool _sameZoneGeometry(
    List<ResolvedViewZone> a,
    List<ResolvedViewZone> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      final ResolvedViewZone x = a[i];
      final ResolvedViewZone y = b[i];
      if (x.id != y.id ||
          x.afterViewLine != y.afterViewLine ||
          x.top != y.top ||
          x.height != y.height ||
          x.inHiddenArea != y.inHiddenArea ||
          x.minWidthInPx != y.minWidthInPx ||
          x.effectiveOrdinal != y.effectiveOrdinal ||
          x.kind != y.kind ||
          x.hitPolicy != y.hitPolicy) {
        return false;
      }
    }
    return true;
  }

  static bool _sameZoneIds(List<ResolvedViewZone> a, List<ResolvedViewZone> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------------
  // Zone resolution
  // ---------------------------------------------------------------------------

  /// Resolves a zone with an identity projection (no folding/wrapping).
  static _PendingZone _resolveIdentityZone(
    ViewZoneSpec spec,
    int viewLineCount,
    double defaultLineHeight,
    int index,
  ) {
    final int anchor = spec.afterModelLine <= 0
        ? 0
        : (viewLineCount <= 0
              ? 0
              : spec.afterModelLine.clamp(1, viewLineCount));
    return _PendingZone(
      spec: spec,
      afterViewLine: anchor,
      height: spec.heightFor(defaultLineHeight),
      inHiddenArea: false,
      index: index,
    );
  }

  /// Resolves a zone against [viewModel], mirroring upstream
  /// `ViewZones._computeWhitespaceProps`.
  static _PendingZone _resolveViewModelZone({
    required ViewZoneSpec spec,
    required ViewModel viewModel,
    required double defaultLineHeight,
    required int index,
  }) {
    final int modelLineCount = viewModel.model.getLineCount();
    final double declaredHeight = spec.heightFor(defaultLineHeight);
    if (spec.afterModelLine <= 0 || modelLineCount <= 0) {
      return _PendingZone(
        spec: spec,
        afterViewLine: 0,
        height: declaredHeight,
        inHiddenArea: false,
        index: index,
      );
    }

    final int anchorLine = spec.afterModelLine > modelLineCount
        ? modelLineCount
        : spec.afterModelLine;
    final int anchorMaxColumn =
        viewModel.model.getLineContent(anchorLine).length + 1;
    final int column = spec.afterColumn == null
        ? anchorMaxColumn
        : spec.afterColumn!.clamp(1, anchorMaxColumn);

    // `zoneBeforeModelPosition`: the model position immediately after the zone.
    // Its visibility decides whether the zone is suppressed in a hidden area.
    final int beforeLine;
    final int beforeColumn;
    if (column == anchorMaxColumn) {
      if (anchorLine < modelLineCount) {
        beforeLine = anchorLine + 1;
        beforeColumn = 1;
      } else {
        // Upstream validates (lineCount + 1, 1) back to (lineCount, 1).
        beforeLine = anchorLine;
        beforeColumn = 1;
      }
    } else {
      beforeLine = anchorLine;
      beforeColumn = column + 1;
    }
    final bool beforeVisible = _modelPositionIsVisible(
      viewModel,
      beforeLine,
      beforeColumn,
    );
    final bool visible = spec.showInHiddenAreas || beforeVisible;

    // `afterViewLine`: where the zone attaches in view space.
    int afterViewLine;
    final bool anchorVisible = _modelPositionIsVisible(
      viewModel,
      anchorLine,
      1,
    );
    if (anchorVisible) {
      afterViewLine = _viewLineForModelPosition(
        viewModel,
        anchorLine,
        column,
        spec.affinity,
      );
    } else {
      // Upstream maps a hidden position to the nearest visible line above, at
      // the end of that line (the fold head's last wrapped row).
      int visibleLine = anchorLine;
      while (visibleLine > 1 &&
          !_modelPositionIsVisible(viewModel, visibleLine, 1)) {
        visibleLine--;
      }
      afterViewLine = _lastViewLineForModelLine(viewModel, visibleLine);
    }
    if (afterViewLine < 1) afterViewLine = 1;
    if (afterViewLine > viewModel.viewLineCount) {
      afterViewLine = viewModel.viewLineCount;
    }

    return _PendingZone(
      spec: spec,
      afterViewLine: afterViewLine,
      height: visible ? declaredHeight : 0,
      inHiddenArea: !visible,
      index: index,
    );
  }

  /// 1:1: `modelPositionIsVisible`. Hidden lines map to the nearest visible line
  /// above, so visibility is "the mapped view line actually shows this model
  /// line".
  static bool _modelPositionIsVisible(
    ViewModel viewModel,
    int modelLine,
    int modelColumn,
  ) {
    final int modelLineCount = viewModel.model.getLineCount();
    if (modelLine < 1 || modelLine > modelLineCount) return false;
    final int row = viewModel.modelToViewLine(modelLine, 1);
    return row >= 1 &&
        row <= viewModel.viewLineCount &&
        viewModel.getLine(row).modelLineNumber == modelLine;
  }

  /// View row for a visible model position with wrap-boundary affinity.
  ///
  /// `ViewModel.modelToViewLine` assigns a wrap boundary to the previous row
  /// (left affinity); [PositionAffinity.right] moves it to the next row.
  static int _viewLineForModelPosition(
    ViewModel viewModel,
    int modelLine,
    int column,
    PositionAffinity affinity,
  ) {
    int row = viewModel.modelToViewLine(modelLine, column);
    if (affinity == PositionAffinity.right &&
        column > 1 &&
        row < viewModel.viewLineCount) {
      final ViewLine current = viewModel.getLine(row);
      final ViewLine next = viewModel.getLine(row + 1);
      if (next.modelLineNumber == modelLine &&
          current.endColumn + 1 == column) {
        row += 1;
      }
    }
    return row;
  }

  /// Last wrapped row of a visible model line (end-of-line position maps there).
  static int _lastViewLineForModelLine(ViewModel viewModel, int modelLine) {
    final int maxColumn = viewModel.model.getLineContent(modelLine).length + 1;
    return viewModel.modelToViewLine(modelLine, maxColumn);
  }

  @override
  String toString() =>
      'ViewLayout(lines: $viewLineCount, '
      'visible: $firstVisibleLine..$lastVisibleLine, '
      'scroll: ${scrollTop.toStringAsFixed(1)}, '
      'viewport: ${viewportHeight.toStringAsFixed(1)}'
      '${_zoneGeometry.zones.isEmpty ? '' : ', zones: ${_zoneGeometry.zones.length}'})';
}

/// A zone whose anchor has been resolved to a view line but whose content-space
/// top has not been computed yet.
class _PendingZone {
  const _PendingZone({
    required this.spec,
    required this.afterViewLine,
    required this.height,
    required this.inHiddenArea,
    required this.index,
  });

  final ViewZoneSpec spec;
  final int afterViewLine;
  final double height;
  final bool inHiddenArea;

  /// Declaration order, used as the stable tiebreak for equal anchors/ordinals.
  final int index;
}

/// Resolved zones plus the prefix sums `ViewLayout` queries.
class _ZoneGeometry {
  _ZoneGeometry._({
    required this.zones,
    required List<double> cumulative,
    required List<ResolvedViewZone> visibleZones,
    required this.maxMinWidth,
  }) : _cumulative = cumulative,
       _visibleZones = visibleZones;

  factory _ZoneGeometry.empty() => _ZoneGeometry._(
    zones: const <ResolvedViewZone>[],
    cumulative: const <double>[],
    visibleZones: const <ResolvedViewZone>[],
    maxMinWidth: 0,
  );

  /// All resolved zones, sorted by `(afterViewLine, effectiveOrdinal, index)`.
  final List<ResolvedViewZone> zones;

  /// `_cumulative[i]` = sum of heights of `zones[0..i]` (inclusive).
  final List<double> _cumulative;

  /// Zones with height > 0, in the same order (strictly increasing tops).
  final List<ResolvedViewZone> _visibleZones;

  /// Widest `minWidthInPx` among all zones, including hidden ones (matches
  /// upstream `getWhitespaceMinWidth`, which walks every whitespace).
  final double maxMinWidth;

  double get totalHeight => _cumulative.isEmpty ? 0 : _cumulative.last;

  /// Sum of heights of zones anchored before [viewLineNumber].
  double prefixBefore(int viewLineNumber) {
    if (zones.isEmpty || viewLineNumber <= 0) return 0;
    int lo = 0;
    int hi = zones.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (zones[mid].afterViewLine < viewLineNumber) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == 0 ? 0 : _cumulative[lo - 1];
  }

  /// Sum of heights of zones anchored immediately after [viewLineNumber].
  double heightsAt(int viewLineNumber) =>
      prefixBefore(viewLineNumber + 1) - prefixBefore(viewLineNumber);

  /// The visible zone whose band contains [contentY], or null.
  ResolvedViewZone? zoneAt(double contentY) {
    if (_visibleZones.isEmpty) return null;
    // Last visible zone whose top <= contentY. Visible tops are strictly
    // increasing and bands do not overlap, so one check decides the hit.
    int lo = 0;
    int hi = _visibleZones.length;
    while (lo < hi) {
      final int mid = (lo + hi) >> 1;
      if (_visibleZones[mid].top <= contentY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == 0) return null;
    final ResolvedViewZone candidate = _visibleZones[lo - 1];
    return contentY < candidate.top + candidate.height ? candidate : null;
  }

  static _ZoneGeometry build({
    required List<_PendingZone> pending,
    required LineHeightsSnapshot? snapshot,
    required double defaultLineHeight,
    required double paddingTop,
  }) {
    if (pending.isEmpty) return _ZoneGeometry.empty();

    final List<_PendingZone> sorted = pending.toList()
      ..sort((_PendingZone a, _PendingZone b) {
        int order = a.afterViewLine.compareTo(b.afterViewLine);
        if (order != 0) return order;
        order = a.spec.effectiveOrdinal.compareTo(b.spec.effectiveOrdinal);
        if (order != 0) return order;
        return a.index.compareTo(b.index);
      });

    final bool customHeights = snapshot != null && snapshot.hasCustomHeights;
    double lineSumThrough(int lines) {
      if (lines <= 0) return 0;
      if (customHeights) return snapshot.offsetFor(lines + 1);
      return defaultLineHeight * lines;
    }

    final List<ResolvedViewZone> zones = <ResolvedViewZone>[];
    final List<double> cumulative = <double>[];
    final List<ResolvedViewZone> visibleZones = <ResolvedViewZone>[];
    double total = 0;
    double maxMinWidth = 0;
    int currentAnchor = -1;
    double cursor = 0;
    for (final _PendingZone pendingZone in sorted) {
      if (pendingZone.afterViewLine != currentAnchor) {
        currentAnchor = pendingZone.afterViewLine;
        cursor = currentAnchor <= 0
            ? paddingTop
            : paddingTop + lineSumThrough(currentAnchor) + total;
      }
      final ResolvedViewZone zone = ResolvedViewZone(
        spec: pendingZone.spec,
        afterViewLine: currentAnchor,
        top: cursor,
        height: pendingZone.height,
        inHiddenArea: pendingZone.inHiddenArea,
      );
      zones.add(zone);
      cursor += pendingZone.height;
      total += pendingZone.height;
      cumulative.add(total);
      if (pendingZone.height > 0) visibleZones.add(zone);
      if (pendingZone.spec.minWidthInPx > maxMinWidth) {
        maxMinWidth = pendingZone.spec.minWidthInPx;
      }
    }
    return _ZoneGeometry._(
      zones: List<ResolvedViewZone>.unmodifiable(zones),
      cumulative: List<double>.unmodifiable(cumulative),
      visibleZones: List<ResolvedViewZone>.unmodifiable(visibleZones),
      maxMinWidth: maxMinWidth,
    );
  }
}
