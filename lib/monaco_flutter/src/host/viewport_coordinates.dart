import 'dart:ui' show Offset, Size;

import 'package:flutter/painting.dart'
    show TextDirection, TextPainter, TextSpan, TextStyle;

/// Pure coordinate math for a fixed-pitch editor viewport.
///
/// M0 assumes a monospace font (fixed character advance). M1 will replace the
/// character advance with real per-glyph shaping from the line layout cache.
class ViewportCoordinates {
  ViewportCoordinates({
    required this.charWidth,
    required this.lineHeight,
    this.gutterWidth = 0,
    this.padding = 0,
    this.lineCount = 1,
  });

  /// Advance width of a single character in logical pixels.
  final double charWidth;

  /// Height of a single line in logical pixels.
  final double lineHeight;

  /// Left gutter width (line numbers area), in logical pixels.
  final double gutterWidth;

  /// Uniform padding around the text content.
  final double padding;

  /// Number of lines; used to clamp [viewportToPosition].
  int lineCount;

  /// Maps a 1-based (lineNumber, column) to a viewport-relative offset.
  Offset positionToViewport(int lineNumber, int column) {
    final double x = padding + gutterWidth + (column - 1).clamp(0, 1 << 30) * charWidth;
    final double y = padding + (lineNumber - 1).clamp(0, 1 << 30) * lineHeight;
    return Offset(x, y);
  }

  /// Maps a viewport-relative offset to a 1-based (lineNumber, column).
  ({int lineNumber, int column}) viewportToPosition(Offset offset) {
    final double localX = offset.dx - padding - gutterWidth;
    final double localY = offset.dy - padding;
    final int line =
        (localY / lineHeight).floor() + 1;
    final int col =
        (localX / charWidth).round() + 1;
    return (
      lineNumber: line.clamp(1, lineCount < 1 ? 1 : lineCount),
      column: col < 1 ? 1 : col,
    );
  }

  /// The total scrollable content size for the given widest line.
  Size contentSize(int widestColumn, {double viewportWidth = 0}) {
    final double width =
        padding * 2 + gutterWidth + widestColumn * charWidth;
    final double height = padding * 2 + lineCount * lineHeight;
    return Size(width < viewportWidth ? viewportWidth : width, height);
  }

  /// Measures a single character advance for [style] using [sample].
  /// Widest digit advance (Monaco `maxDigitWidth`), used by gutter layout.
  static double measureMaxDigitWidth(TextStyle style) {
    double max = 0;
    for (final String digit in const <String>['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: digit, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      if (tp.width > max) max = tp.width;
      tp.dispose();
    }
    return max;
  }

  static double measureCharWidth(String sample, TextStyle style) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: sample, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final double width = tp.width;
    tp.dispose();
    if (sample.isEmpty) return 0;
    return width / sample.length;
  }
}
