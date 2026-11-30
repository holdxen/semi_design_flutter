import 'package:flutter/rendering.dart'
    show FontStyle, Offset, TextDirection, TextPainter, TextSpan;

import '../../render/overlays.dart';
import 'layer.dart';

/// Paints inline inlay hints (e.g. type annotations) after positions.
class InlayHintsLayer extends MonacoLayer {
  const InlayHintsLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final List<InlayHint> hints = ctx.controller.inlayHints;
    if (hints.isEmpty) return;
    final style = ctx.textStyle.copyWith(
      color: ctx.theme.lineNumberForeground,
      fontStyle: FontStyle.italic,
      fontSize: ctx.options.fontSize * 0.9,
    );
    for (final InlayHint h in hints) {
      if (!ctx.isVisible(h.line)) continue;
      final TextPainter tp = TextPainter(
        text: TextSpan(text: h.label, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final double x = ctx.textLeft + (h.column - 1) * ctx.charWidth;
      final double y = ctx.lineTop(h.line) +
          (ctx.lineHeight - tp.height) / 2;
      tp.paint(ctx.canvas, Offset(x, y));
      tp.dispose();
    }
  }
}
