import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show Offset, Paint, PaintingStyle, Rect, TextDirection, TextPainter, TextSpan;

import '../../render/overlays.dart';
import 'layer.dart';

/// Paints the suggestion popup (list of completion items, selected row
/// highlighted) anchored below the caret.
class SuggestLayer extends MonacoLayer {
  const SuggestLayer();

  static const int _maxVisible = 8;

  @override
  void paint(MonacoPaintContext ctx) {
    final SuggestState? state = ctx.controller.suggestState;
    if (state == null || state.isEmpty || !ctx.isVisible(state.line)) return;

    final int count = math.min(state.items.length, _maxVisible);
    final double rowH = ctx.lineHeight;
    final double x = ctx.textLeft + (state.column - 1) * ctx.charWidth;

    double width = 0;
    final List<TextPainter> rows = <TextPainter>[];
    for (int i = 0; i < count; i++) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: state.items[i].label, style: ctx.textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      rows.add(tp);
      width = math.max(width, tp.width);
    }
    width += 20;

    final double top = ctx.lineTop(state.line) + rowH;
    final Rect box =
        Rect.fromLTWH(x, top, width, rowH * count);

    ctx.canvas.drawRect(box, Paint()..color = ctx.theme.background);
    ctx.canvas.drawRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ctx.theme.lineNumberForeground.withValues(alpha: 0.5),
    );

    for (int i = 0; i < count; i++) {
      final double ry = top + i * rowH;
      if (i == state.selectedIndex.clamp(0, count - 1)) {
        ctx.canvas.drawRect(
          Rect.fromLTWH(x, ry, width, rowH),
          Paint()..color = ctx.theme.selection,
        );
      }
      rows[i].paint(ctx.canvas, Offset(x + 10, ry + (rowH - rows[i].height) / 2));
      rows[i].dispose();
    }
  }
}
