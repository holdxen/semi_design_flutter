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
        for (final int line in ctx.visibleLines) {
          if (line < d.startLine || line > d.endLine) continue;
          final double y = ctx.lineTop(line);
          ctx.canvas.drawRect(
            Rect.fromLTWH(0, y, ctx.size.width, ctx.lineHeight),
            paint,
          );
        }
      }
      if (d.inlineBackground != null) {
        final Paint paint = Paint()..color = d.inlineBackground!;
        for (final int line in ctx.visibleLines) {
          if (line < d.startLine || line > d.endLine) continue;
          final int fromCol = line == d.startLine ? d.startColumn : 1;
          final int toCol = line == d.endLine
              ? d.endColumn
              : ctx.controller.lineLength(line) + 1;
          if (toCol <= fromCol) continue;
          final double y = ctx.lineTop(line);
          final double x1 = ctx.textLeft + (fromCol - 1) * ctx.charWidth;
          final double x2 = ctx.textLeft + (toCol - 1) * ctx.charWidth;
          ctx.canvas.drawRect(
              Rect.fromLTRB(x1, y, x2, y + ctx.lineHeight), paint);
        }
      }
    }
  }
}
