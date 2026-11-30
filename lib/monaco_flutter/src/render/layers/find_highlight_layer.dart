import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Color, Paint, Rect;

import '../../find/search_match.dart';
import 'layer.dart';

/// Highlights all search matches; the current match uses a stronger colour.
class FindHighlightLayer extends MonacoLayer {
  const FindHighlightLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    final List<SearchMatch> matches = ctx.controller.searchMatches;
    if (matches.isEmpty) return;
    final int current = ctx.controller.currentSearchMatch;

    for (int i = 0; i < matches.length; i++) {
      final SearchMatch m = matches[i];
      final Color color =
          i == current ? ctx.theme.findMatchCurrent : ctx.theme.findMatch;
      final Paint paint = Paint()..color = color;
      final int from = math.max(ctx.firstLine, m.startLine);
      final int to = math.min(ctx.lastLine, m.endLine);
      for (int line = from; line <= to; line++) {
        final int fromCol = line == m.startLine ? m.startColumn : 1;
        final int toCol = line == m.endLine
            ? m.endColumn
            : ctx.controller.lineLength(line) + 1;
        if (toCol <= fromCol) continue;
        final double y = ctx.lineTop(line);
        final double x1 = ctx.textLeft + (fromCol - 1) * ctx.charWidth;
        final double x2 = ctx.textLeft + (toCol - 1) * ctx.charWidth;
        ctx.canvas.drawRect(Rect.fromLTRB(x1, y, x2, y + ctx.lineHeight), paint);
      }
    }
  }
}
