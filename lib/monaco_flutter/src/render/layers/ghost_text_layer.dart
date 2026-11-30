import 'package:flutter/rendering.dart'
    show FontStyle, Offset, TextDirection, TextPainter, TextSpan;

import 'layer.dart';

/// Paints "ghost text" (inline completion preview) just after the caret.
class GhostTextLayer extends MonacoLayer {
  const GhostTextLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showGhostText) return;
    final String? ghost = ctx.controller.ghostText;
    if (ghost == null || ghost.isEmpty) return;

    final active = ctx.controller.selection.active;
    if (!ctx.isVisible(active.lineNumber)) return;

    final double y = ctx.lineTop(active.lineNumber);
    final double x = ctx.textLeft + (active.column - 1) * ctx.charWidth;
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: ghost,
        style: ctx.textStyle.copyWith(
          color: ctx.theme.foreground.withValues(alpha: 0.4),
          fontStyle: FontStyle.italic,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    tp.paint(ctx.canvas, Offset(x, y));
    tp.dispose();
  }
}
