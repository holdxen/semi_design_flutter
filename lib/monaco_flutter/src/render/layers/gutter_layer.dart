import 'dart:ui' show TextDirection;

import 'package:flutter/rendering.dart'
    show Offset, Paint, Rect, TextPainter, TextSpan;

import 'layer.dart';

/// Paints the line-number gutter (background, separator and numbers).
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
    for (int line = ctx.firstLine; line <= ctx.lastLine; line++) {
      final TextPainter number = TextPainter(
        text: TextSpan(text: '$line', style: ctx.gutterTextStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final double y = ctx.lineTop(line) + (ctx.lineHeight - number.height) / 2;
      final double x = gutterRight - number.width - 6;
      if (line == activeLine) {
        // Slightly brighter number for the active line.
        number.text = TextSpan(
          text: '$line',
          style: ctx.gutterTextStyle.copyWith(color: ctx.theme.cursor),
        );
        number.layout();
      }
      number.paint(ctx.canvas, Offset(x, y));
      number.dispose();
    }
  }
}
