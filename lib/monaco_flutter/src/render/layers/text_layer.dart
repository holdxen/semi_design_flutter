import 'package:flutter/rendering.dart' show Offset;

import 'layer.dart';

/// Paints the visible slice of the document text, one line at a time.
///
/// Only lines in `[ctx.firstLine, ctx.lastLine]` are laid out and drawn; each
/// line's [TextPainter] is cached in [MonacoPaintContext.cache]. The text area
/// is clipped so horizontally-scrolled glyphs never bleed into the gutter.
class TextLayer extends MonacoLayer {
  const TextLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (ctx.lastLine < ctx.firstLine) return;

    ctx.canvas.save();
    ctx.canvas.clipRect(ctx.textArea);

    for (int line = ctx.firstLine; line <= ctx.lastLine; line++) {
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
