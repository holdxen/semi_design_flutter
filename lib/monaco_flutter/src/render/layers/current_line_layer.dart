import 'package:flutter/rendering.dart' show Paint, Rect;

import 'layer.dart';

/// Fills the current (caret) line with the theme's active-line colour.
class CurrentLineLayer extends MonacoLayer {
  const CurrentLineLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final int activeLine = ctx.controller.selection.active.lineNumber;
    if (!ctx.isVisible(activeLine)) return;
    final double y = ctx.lineTop(activeLine);
    ctx.canvas.drawRect(
      Rect.fromLTWH(0, y, ctx.size.width, ctx.lineHeight),
      Paint()..color = ctx.theme.activeLine,
    );
  }
}
