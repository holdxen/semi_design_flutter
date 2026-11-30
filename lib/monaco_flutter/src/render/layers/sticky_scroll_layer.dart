import 'package:flutter/rendering.dart' show Offset, Paint, Rect, TextPainter, TextSpan, TextDirection;

import '../../controller/monaco_editor_controller.dart';
import 'layer.dart';

/// "Sticky scroll": pins the header line of the enclosing (folded) scope at the
/// top of the viewport while that scope is scrolled past.
///
/// Scope approximation: the enclosing [FoldingRegion] whose header is above the
/// first visible line and whose range still contains it.
class StickyScrollLayer extends MonacoLayer {
  const StickyScrollLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showStickyScroll || ctx.visibleLines.isEmpty) return;
    final int firstVisible = ctx.visibleLines.first;

    FoldingRegion? scope;
    for (final FoldingRegion r in ctx.controller.foldingRegions) {
      if (r.startLine < firstVisible && firstVisible <= r.endLine) {
        scope = r;
        break;
      }
    }
    if (scope == null) return;
    final int line = scope.startLine;
    final String content = ctx.controller.lineAt(line);

    ctx.canvas.drawRect(
      Rect.fromLTWH(0, 0, ctx.size.width, ctx.lineHeight),
      Paint()..color = ctx.theme.gutterBackground,
    );
    ctx.canvas.drawLine(
      Offset(0, ctx.lineHeight),
      Offset(ctx.size.width, ctx.lineHeight),
      Paint()
        ..color = ctx.theme.lineNumberForeground.withValues(alpha: 0.25)
        ..strokeWidth = 1,
    );

    if (content.isNotEmpty) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: content, style: ctx.textStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      tp.paint(ctx.canvas, Offset(ctx.textLeft, 0));
      tp.dispose();
    }
  }
}
