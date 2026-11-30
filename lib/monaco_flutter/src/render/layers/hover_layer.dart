import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show Offset, Paint, PaintingStyle, Rect, TextDirection, TextPainter, TextSpan;

import '../../render/overlays.dart';
import 'layer.dart';

/// Paints a simple hover tooltip box anchored below the hovered position.
class HoverLayer extends MonacoLayer {
  const HoverLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final HoverInfo? info = ctx.controller.hoverInfo;
    if (info == null || !ctx.isVisible(info.line)) return;

    const double maxWidth = 360;
    final TextPainter tp = TextPainter(
      text: TextSpan(text: info.text, style: ctx.textStyle),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);

    final double pad = 8;
    final double x = (ctx.textLeft + (info.column - 1) * ctx.charWidth)
        .clamp(0, math.max(0, ctx.size.width - tp.width - pad * 2));
    double y = ctx.lineTop(info.line) + ctx.lineHeight + 2;
    if (y + tp.height + pad * 2 > ctx.size.height) {
      y = ctx.lineTop(info.line) - tp.height - pad * 2 - 2;
    }
    final Rect box = Rect.fromLTWH(x, y, tp.width + pad * 2, tp.height + pad * 2);

    ctx.canvas.drawRect(box, Paint()..color = ctx.theme.background);
    ctx.canvas.drawRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ctx.theme.lineNumberForeground.withValues(alpha: 0.5),
    );
    tp.paint(ctx.canvas, Offset(x + pad, y + pad));
    tp.dispose();
  }
}
