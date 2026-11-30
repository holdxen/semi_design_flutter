import 'package:flutter/rendering.dart' show Paint, PaintingStyle, Rect;

import '../../controller/monaco_editor_options.dart';
import 'layer.dart';

/// Fills the current line and optionally draws its 1px border.
class CurrentLineLayer extends MonacoLayer {
  const CurrentLineLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final MonacoLineHighlight mode = ctx.options.renderLineHighlight;
    if (mode == MonacoLineHighlight.none || mode == MonacoLineHighlight.gutter) {
      return;
    }
    final int activeLine = ctx.controller.selection.active.lineNumber;
    if (!ctx.isVisible(activeLine)) return;
    final double y = ctx.lineTop(activeLine);
    final Rect r = Rect.fromLTWH(0, y, ctx.size.width, ctx.lineHeight);
    ctx.canvas.drawRect(r, Paint()..color = ctx.theme.activeLine);
    if (ctx.options.showCurrentLineBorder) {
      ctx.canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ctx.theme.activeLineBorder,
      );
    }
  }
}
