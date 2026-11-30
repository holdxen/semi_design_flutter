import 'package:flutter/rendering.dart' show Offset, Paint, Rect;

import '../../controller/monaco_editor_controller.dart';
import 'layer.dart';

/// Draws draggable-looking selection handles at the anchor / active ends of each
/// non-empty selection (touch-friendly visual affordance).
class SelectionHandlesLayer extends MonacoLayer {
  const SelectionHandlesLayer();

  static const double _radius = 4;

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showSelectionHandles) return;
    final Paint paint = Paint()..color = ctx.theme.cursor;
    for (final MonacoSelection sel in ctx.controller.selections) {
      if (sel.isEmpty) continue;
      for (final MonacoPosition p in <MonacoPosition>[sel.anchor, sel.active]) {
        if (!ctx.isVisible(p.lineNumber)) continue;
        final double x = ctx.textLeft + (p.column - 1) * ctx.charWidth;
        final double y = ctx.lineTop(p.lineNumber) + ctx.lineHeight;
        ctx.canvas.drawCircle(Offset(x, y + _radius), _radius, paint);
        ctx.canvas.drawRect(
          Rect.fromLTWH(x - 0.75, y - 10, 1.5, 10),
          paint,
        );
      }
    }
  }
}