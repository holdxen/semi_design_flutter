import 'dart:math' as math;

/// A half-open-ish visible line window: `[firstLine, lastLine]` (1-based,
/// inclusive). `lastLine < firstLine` means "no lines visible".
class VisibleLineRange {
  const VisibleLineRange(this.firstLine, this.lastLine);

  final int firstLine;
  final int lastLine;

  bool get isEmpty => lastLine < firstLine;
  int get count => isEmpty ? 0 : lastLine - firstLine + 1;

  @override
  String toString() => 'VisibleLineRange($firstLine..$lastLine)';
}

/// Pure geometry helpers for a fixed-line-height editor viewport.
///
/// Kept free of any widget/render-object state so it can be unit-tested and
/// reused by both the render object and overlays (hit testing, reveal).
class ViewportMath {
  const ViewportMath._();

  /// Computes which lines intersect the vertical viewport window.
  ///
  /// [scrollOffset] is the vertical scroll in logical pixels (0 = content top).
  /// A single extra line is included at the bottom to avoid a blank strip while
  /// partially-scrolled lines are being painted.
  static VisibleLineRange visibleLineRange({
    required double scrollOffset,
    required double viewportHeight,
    required double lineHeight,
    required double padding,
    required int lineCount,
  }) {
    if (lineCount < 1) return const VisibleLineRange(1, 0);
    if (lineHeight <= 0) return VisibleLineRange(1, lineCount);

    final double contentTop = padding;
    final int first =
        math.max(1, ((scrollOffset - contentTop) / lineHeight).floor() + 1);
    final int last = math.min(
      lineCount,
      ((scrollOffset + viewportHeight - contentTop) / lineHeight).ceil() + 1,
    );
    return VisibleLineRange(first, math.max(first - 1, last));
  }

  /// Vertical pixel offset (in content space) of the top of [lineNumber].
  static double lineTop({
    required int lineNumber,
    required double lineHeight,
    required double padding,
  }) =>
      padding + (lineNumber - 1) * lineHeight;

  /// Total content height for [lineCount] lines.
  static double contentHeight({
    required int lineCount,
    required double lineHeight,
    required double padding,
  }) =>
      padding * 2 + lineCount * lineHeight;
}
