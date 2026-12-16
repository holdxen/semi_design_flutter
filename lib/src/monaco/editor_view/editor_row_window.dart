// Virtualisation: deciding which rows exist for a given scroll position.
//
// 1:1 reference: `ViewLayout.getLinesViewportData` +
// `ViewLines._renderLines`'s use of it. Monaco computes a viewport window, then
// creates elements only for that window plus a small overscan band, so a 100k-line
// file lays out ~50 rows.
//
// This file is the pure algorithm: given metrics, scroll offset and viewport size,
// produce the row range to materialise. It is separate from the widget so the
// arithmetic can be tested without a render tree — and so a later GPU/scrolling
// path can reuse it.
//
// The overscan exists because of sub-pixel scrolling: while a row is half scrolled
// into view its neighbours must already be built, otherwise a fling shows a blank
// band at the edge before the next frame catches up.

import 'editor_line_metrics.dart';

/// The row window to materialise.
class EditorRowWindow {
  const EditorRowWindow({
    required this.firstVisible,
    required this.lastVisible,
    required this.firstBuilt,
    required this.lastBuilt,
    required this.totalLines,
    required this.scrollTop,
    required this.viewportHeight,
    required this.lineHeight,
  });

  /// First row a user can see (1-based, inclusive).
  final int firstVisible;

  /// Last row a user can see (1-based, inclusive).
  final int lastVisible;

  /// First row to build, including the overscan band.
  final int firstBuilt;

  /// Last row to build, including the overscan band.
  final int lastBuilt;

  final int totalLines;
  final double scrollTop;
  final double viewportHeight;
  final double lineHeight;

  /// Rows a user can see.
  int get visibleCount => lastVisible - firstVisible + 1;

  /// Rows to build (visible + overscan).
  int get builtCount => lastBuilt - firstBuilt + 1;

  /// Whether a row number is inside the built band.
  bool contains(int lineNumber) =>
      lineNumber >= firstBuilt && lineNumber <= lastBuilt;

  /// Content-space top edge of [firstBuilt].
  double get builtTop => (firstBuilt - 1) * lineHeight;

  /// Content-space top edge just past [lastBuilt].
  double get builtBottom => lastBuilt * lineHeight;

  @override
  String toString() =>
      'EditorRowWindow(visible: $firstVisible..$lastVisible, '
      'built: $firstBuilt..$lastBuilt, total: $totalLines)';
}

/// Computes the row window for one frame.
///
/// [overscanRows] is the number of extra rows built on each side. Monaco's
/// equivalent is baked into `ViewLines`'s renderer pooling; two rows is enough for
/// 60fps flings and keeps the element count small.
EditorRowWindow computeRowWindow({
  required EditorLineMetrics metrics,
  required double scrollTop,
  required double viewportHeight,
  required int totalLines,
  int overscanRows = 1,
}) {
  final ({int startLineNumber, int endLineNumber}) visible = metrics
      .visibleRowRange(
        scrollTop: scrollTop,
        viewportHeight: viewportHeight,
        totalLines: totalLines,
      );

  final int firstBuilt = visible.startLineNumber - overscanRows < 1
      ? 1
      : visible.startLineNumber - overscanRows;
  final int lastBuilt = visible.endLineNumber + overscanRows > totalLines
      ? totalLines
      : visible.endLineNumber + overscanRows;

  return EditorRowWindow(
    firstVisible: visible.startLineNumber,
    lastVisible: visible.endLineNumber,
    firstBuilt: firstBuilt,
    lastBuilt: lastBuilt,
    totalLines: totalLines,
    scrollTop: scrollTop,
    viewportHeight: viewportHeight,
    lineHeight: metrics.lineHeight,
  );
}

/// Whether a scroll change is large enough to need a new window.
///
/// Rebuilding the row list every frame would defeat the point. A scroll smaller
/// than one row cannot reveal a row that is not already built (the overscan covers
/// the partial row at each edge), so it must not touch the widget tree.
///
/// Comparing `firstBuilt`/`lastBuilt` alone is not enough: scrolling by one pixel
/// moves `lastVisible` by one when the viewport height is not a multiple of the
/// row height, even though every row a user can see is already materialised.
bool needsWindowRebuild(EditorRowWindow previous, EditorRowWindow next) {
  if (previous.totalLines != next.totalLines) return true;

  final double delta = next.scrollTop - previous.scrollTop;
  if (delta.abs() >= next.lineHeight) return true;

  // A sub-row scroll still needs a rebuild when the window would fall outside the
  // built band — which can happen when overscan is 0.
  if (next.firstVisible < previous.firstBuilt) return true;
  if (next.lastVisible > previous.lastBuilt) return true;

  return false;
}
