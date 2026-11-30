import 'package:flutter/rendering.dart' show Offset;

import 'layer.dart';

/// Paints the visible slice of the document text, one visual line at a time.
class TextLayer extends MonacoLayer {
  const TextLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (ctx.visibleLines.isEmpty) return;

    ctx.canvas.save();
    ctx.canvas.clipRect(ctx.textArea);

    for (final int line in ctx.visibleLines) {
      final String content = ctx.controller.lineAt(line);
      if (content.isEmpty) continue;
      final double y = ctx.lineTop(line);
      ctx.cache
          .painter(line, content)
          .paint(ctx.canvas, Offset(ctx.textLeft, y));
    }

    ctx.canvas.restore();
  }
}
