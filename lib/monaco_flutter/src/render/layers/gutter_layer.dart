import 'dart:ui' show TextDirection;

import 'package:flutter/rendering.dart'
    show Offset, Paint, Path, Rect, TextPainter, TextSpan;

import 'layer.dart';

/// Paints the line-number gutter (background, separator, numbers and fold
/// chevrons).
class GutterLayer extends MonacoLayer {
  const GutterLayer();

  /// Width of the fold chevron hit / paint zone (left side of the gutter).
  static const double foldIconWidth = 14;

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showLineNumbers || ctx.gutterWidth <= 0) return;

    final double gutterRight = ctx.padding + ctx.gutterWidth;

    ctx.canvas.drawRect(
      Rect.fromLTWH(0, 0, gutterRight, ctx.size.height),
      Paint()..color = ctx.theme.gutterBackground,
    );
    ctx.canvas.drawLine(
      Offset(gutterRight, 0),
      Offset(gutterRight, ctx.size.height),
      Paint()
        ..color = ctx.theme.lineNumberForeground.withValues(alpha: 0.25)
        ..strokeWidth = 1,
    );

    final int activeLine = ctx.controller.selection.active.lineNumber;
    for (final int line in ctx.visibleLines) {
      final double y = ctx.lineTop(line);

      // Self-drawn fold chevron (crisp triangle, independent of font glyphs).
      if (ctx.controller.isFoldStart(line)) {
        final bool collapsed = ctx.controller.isFolded(line);
        final double cx = ctx.padding +
            ctx.effectiveDecorationsLeft +
            foldIconWidth / 2;
        final double cy = y + ctx.lineHeight / 2;
        final Path path = Path();
        if (collapsed) {
          path
            ..moveTo(cx - 3, cy - 4)
            ..lineTo(cx + 3, cy)
            ..lineTo(cx - 3, cy + 4);
        } else {
          path
            ..moveTo(cx - 4, cy - 2)
            ..lineTo(cx + 4, cy - 2)
            ..lineTo(cx, cy + 3);
        }
        path.close();
        ctx.canvas.drawPath(
          path,
          Paint()..color = ctx.theme.lineNumberForeground,
        );
      }

      final TextPainter number = TextPainter(
        text: TextSpan(text: '$line', style: ctx.gutterTextStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final double ny = y + (ctx.lineHeight - number.height) / 2;
      // Numbers right-align at the end of the numbers slice; folding
      // decorations (and content) start after it.
      final double numbersRight =
          ctx.padding + ctx.glyphMarginWidth + ctx.effectiveLineNumbersWidth;
      final double nx = numbersRight - number.width - 6;
      if (line == activeLine) {
        number.text = TextSpan(
          text: '$line',
          style: ctx.gutterTextStyle.copyWith(color: ctx.theme.cursor),
        );
        number.layout();
      }
      number.paint(ctx.canvas, Offset(nx, ny));
      number.dispose();
    }
  }
}
