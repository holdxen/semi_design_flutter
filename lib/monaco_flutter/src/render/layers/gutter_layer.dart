import 'dart:ui' show TextDirection;

import 'package:flutter/rendering.dart'
    show Offset, Paint, Rect, TextPainter, TextSpan;

import 'layer.dart';

/// Paints the line-number gutter (background, separator, numbers and fold
/// chevrons).
class GutterLayer extends MonacoLayer {
  const GutterLayer();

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

      // Fold chevron for foldable region headers.
      if (ctx.controller.isFoldStart(line)) {
        final String glyph = ctx.controller.isFolded(line) ? '▸' : '▾';
        final TextPainter chevron = TextPainter(
          text: TextSpan(text: glyph, style: ctx.gutterTextStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        chevron.paint(
          ctx.canvas,
          Offset(ctx.padding + 1, y + (ctx.lineHeight - chevron.height) / 2),
        );
        chevron.dispose();
      }

      final TextPainter number = TextPainter(
        text: TextSpan(text: '$line', style: ctx.gutterTextStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final double ny = y + (ctx.lineHeight - number.height) / 2;
      final double nx = gutterRight - number.width - 6;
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
