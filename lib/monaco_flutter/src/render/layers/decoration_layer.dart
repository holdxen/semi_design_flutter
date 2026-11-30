import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Paint, Rect;

import '../decorations.dart';
import 'layer.dart';

/// Paints whole-line and inline-range background decorations.
class DecorationLayer extends MonacoLayer {
  const DecorationLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final List<MonacoDecoration> decorations = ctx.controller.decorations;
    if (decorations.isEmpty) return;

    for (final MonacoDecoration d in decorations) {
      if (d.wholeLineBackground != null) {
        final Paint paint = Paint()..color = d.wholeLineBackground!;
        final int from = math.max(ctx.firstLine, d.startLine);
        final int to = math.min(ctx.lastLine, d.endLine);
        for (int line = from; line <= to; line++) {
          final double y = ctx.lineTop(line);
          ctx.canvas.drawRect(
            Rect.fromLTWH(0, y, ctx.size.width, ctx.lineHeight),
            paint,
          );
        }
      }
      if (d.inlineBackground != null) {
        final Paint paint = Paint()..color = d.inlineBackground!;
        final int from = math.max(ctx.firstLine, d.startLine);
        final int to = math.min(ctx.lastLine, d.endLine);
        for (int line = from; line <= to; line++) {
          final int fromCol = line == d.startLine ? d.startColumn : 1;
          final int toCol = line == d.endLine
              ? d.endColumn
              : ctx.controller.lineLength(line) + 1;
          if (toCol <= fromCol) continue;
          final double y = ctx.lineTop(line);
          final double x1 = ctx.textLeft + (fromCol - 1) * ctx.charWidth;
          final double x2 = ctx.textLeft + (toCol - 1) * ctx.charWidth;
          ctx.canvas.drawRect(Rect.fromLTRB(x1, y, x2, y + ctx.lineHeight), paint);
        }
      }
    }
  }
}
