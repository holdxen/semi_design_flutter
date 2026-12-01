// ViewLayout: viewport geometry and vertical positioning.
//
// 1:1 reference: `src/vs/editor/common/viewLayout/viewLayout.ts` plus
// `linesLayout.ts` / `verticalObjects.ts`. This layer answers "where is view line
// N on screen" and "which view lines are inside the viewport" — the arithmetic that
// turns a `ViewModel` projection into pixels.
//
// It is deliberately view-model-aware rather than model-aware: every number it
// deals with is a **view line**, so folding and wrapping are already accounted for
// before it runs. That is the whole point of having both layers.
//
// The relationship to the existing pieces:
//   * `EditorLineMetrics` owns *the row height rules* (golden ratio, em units,
//     minimum) — this layer consumes them;
//   * `EditorScrollState` owns *the offset the user moved* — this layer consumes it;
//   * `EditorRowWindow` was the ad-hoc window computation; `ViewLayout` is the same
//     maths promoted to a first-class layer, because both the viewport and the
//     overlay layers need it and they must agree.

import 'editor_line_metrics.dart';
import 'editor_row_window.dart' as window;
import 'view_model.dart';

/// The vertical geometry of one frame.
///
/// A value object: recomputed from (viewModel, metrics, scroll) whenever any of
/// them changes, and compared by value so the view can skip a relayout.
class ViewLayout {
  ViewLayout({
    required this.metrics,
    required this.viewLineCount,
    required this.scrollTop,
    required this.viewportHeight,
    this.overscanRows = 2,
  });

  /// Builds the layout for the current state.
  ///
  /// 1:1: `ViewLayout.onFlushed(viewLineCount, ...)` + `getLinesViewportData()`.
  factory ViewLayout.compute({
    required EditorLineMetrics metrics,
    required ViewModel viewModel,
    required double scrollTop,
    required double viewportHeight,
    int overscanRows = 2,
  }) {
    return ViewLayout(
      metrics: metrics,
      viewLineCount: viewModel.viewLineCount,
      scrollTop: scrollTop,
      viewportHeight: viewportHeight,
      overscanRows: overscanRows,
    );
  }

  final EditorLineMetrics metrics;

  /// Total number of view lines to position.
  final int viewLineCount;

  final double scrollTop;
  final double viewportHeight;

  /// Rows built beyond the visible band, so a fling never shows blank edges.
  final int overscanRows;

  /// 1:1: `getLineHeight()`.
  double get lineHeight => metrics.lineHeight;

  /// 1:1: `getHeight()` — the scrollable content height.
  double get contentHeight => metrics.contentHeight(viewLineCount);

  /// 1:1: `getScrollOffset()`.
  double get scrollOffset => scrollTop;

  /// The maximum scroll offset.
  double get maxScrollTop {
    final double max = contentHeight - viewportHeight;
    return max > 0 ? max : 0;
  }

  /// The visible band, computed by the shared window algorithm.
  window.EditorRowWindow get window_ => window.computeRowWindow(
        metrics: metrics,
        scrollTop: scrollTop,
        viewportHeight: viewportHeight,
        totalLines: viewLineCount,
        overscanRows: overscanRows,
      );

  /// First visible view line (1-based).
  int get firstVisibleLine => window_.firstVisible;

  /// Last visible view line (1-based).
  int get lastVisibleLine => window_.lastVisible;

  /// First view line to materialise (includes overscan).
  int get firstBuiltLine => window_.firstBuilt;

  /// Last view line to materialise (includes overscan).
  int get lastBuiltLine => window_.lastBuilt;

  /// 1:1: `getVerticalOffsetForLineNumber(viewLineNumber)`.
  ///
  /// The *viewport-relative* top edge: content position minus scroll.
  double verticalOffsetForLine(int viewLineNumber) =>
      metrics.rowTop(viewLineNumber) - scrollTop;

  /// The content-space top edge (no scroll subtracted).
  double contentOffsetForLine(int viewLineNumber) =>
      metrics.rowTop(viewLineNumber);

  /// 1:1: `getLineNumberAtVerticalOffset(verticalOffset)` — view coordinates.
  ///
  /// Clamped to the document, like Monaco's version.
  int lineNumberAtVerticalOffset(double verticalOffset) {
    if (viewLineCount <= 0) return 1;
    final int line =
        metrics.rowAtContentY(verticalOffset + scrollTop);
    if (line < 1) return 1;
    if (line > viewLineCount) return viewLineCount;
    return line;
  }

  /// 1:1: `getCurrentViewport()` — the view-line range on screen.
  ({int startLineNumber, int endLineNumber}) get currentViewport => (
        startLineNumber: firstVisibleLine,
        endLineNumber: lastVisibleLine,
      );

  /// 1:1: `getLinesViewportData()` — the band plus its pixel bounds.
  ({
    int firstVisible,
    int lastVisible,
    double top,
    double bottom,
    double contentHeight,
  }) get viewportData => (
        firstVisible: firstVisibleLine,
        lastVisible: lastVisibleLine,
        top: metrics.rowTop(firstVisibleLine) - scrollTop,
        bottom: metrics.rowTop(lastVisibleLine) +
            metrics.lineHeight -
            scrollTop,
        contentHeight: contentHeight,
      );

  /// 1:1: `revealLine`'s minimal-scroll rule, expressed as "what offset would
  /// make [viewLineNumber] visible".
  ///
  /// Returns null when the line is already fully visible, so the caller can avoid
  /// a redundant scroll (and the rebuild it would trigger).
  double? scrollOffsetToReveal(int viewLineNumber) {
    final double top = metrics.rowTop(viewLineNumber);
    final double bottom = top + metrics.lineHeight;

    if (top < scrollTop) return top;
    if (bottom > scrollTop + viewportHeight) {
      final double target = bottom - viewportHeight;
      return target < 0 ? 0 : target;
    }
    return null;
  }

  /// Whether this layout differs from [other] in a way that changes pixels.
  ///
  /// Scroll changes matter only when they move a row boundary, which is what the
  /// window comparison encodes; a strict equality here would relayout on every
  /// sub-pixel scroll.
  bool needsRelayoutComparedTo(ViewLayout? other) {
    if (other == null) return true;
    if (other.viewLineCount != viewLineCount) return true;
    if (!other.metrics.sameGeometry(metrics)) return true;
    if (other.viewportHeight != viewportHeight) return true;
    if (other.scrollTop == scrollTop) return false;

    // A scroll smaller than one row cannot reveal a row outside the built band:
    // the overscan covers the partial row at each edge. Comparing the band alone
    // would flag a 1px scroll, because when the viewport height is not a multiple
    // of the row height the last visible line shifts by one.
    if ((scrollTop - other.scrollTop).abs() >= lineHeight) return true;
    if (firstVisibleLine < other.firstBuiltLine) return true;
    if (lastVisibleLine > other.lastBuiltLine) return true;
    return false;
  }

  @override
  String toString() => 'ViewLayout(lines: $viewLineCount, '
      'visible: $firstVisibleLine..$lastVisibleLine, '
      'scroll: ${scrollTop.toStringAsFixed(1)}, '
      'viewport: ${viewportHeight.toStringAsFixed(1)})';
}
