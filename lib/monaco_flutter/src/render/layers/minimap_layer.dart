import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Color, Paint, PaintingStyle, Rect;

import '../tokens.dart';
import 'layer.dart';

/// Minimap: scaled token-coloured character blocks with a fixed mini line
/// height (Monaco-like). Short documents sit at the top; long documents show a
/// scrolling window that follows the editor, clipped horizontally.
class MinimapLayer extends MonacoLayer {
  const MinimapLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showMinimap) return;

    final double width = math.min(ctx.minimapWidth, ctx.size.width * 0.3);
    if (width <= 0) return;
    // The scrollbar occupies the rightmost strip; the minimap sits left of it.
    final double left = ctx.size.width - ctx.scrollbarWidth - width;

    ctx.canvas.drawRect(
      Rect.fromLTWH(left, 0, width, ctx.size.height),
      Paint()..color = ctx.theme.gutterBackground.withValues(alpha: 0.6),
    );

    final List<int> rows = ctx.controller.visibleLines;
    final int rowCount = rows.length;
    if (rowCount == 0) return;

    // Fixed scaled line height (independent of document size).
    final double miniLineH =
        (ctx.options.fontSize * 0.18).clamp(1.5, 3.0).toDouble();
    final double miniContentH = rowCount * miniLineH;
    final double editorContentH =
        ctx.options.padding * 2 + rowCount * ctx.lineHeight;
    final double editorMaxScroll =
        math.max(0.0, editorContentH - ctx.size.height);
    final double ratio = editorMaxScroll <= 0
        ? 0.0
        : (ctx.scrollOffset.dy / editorMaxScroll).clamp(0.0, 1.0);
    final double miniMaxScroll = math.max(0.0, miniContentH - ctx.size.height);
    final double miniScroll = ratio * miniMaxScroll;

    final int firstRow =
        (miniScroll / miniLineH).floor().clamp(0, rowCount - 1);
    final int lastRow =
        ((miniScroll + ctx.size.height) / miniLineH).ceil().clamp(0, rowCount);

    // Horizontal: fixed scaled char width, clipped by the minimap width.
    final double charW = math.max(0.5, ctx.charWidth * 0.08);
    final double right = left + width - 3;
    final double blockW = math.max(0.6, charW * 0.85);
    final highlighter = ctx.controller.highlighter;

    for (int row = firstRow; row < lastRow; row++) {
      final int line = rows[row];
      final String content = ctx.controller.lineAt(line);
      if (content.isEmpty) continue;
      final double y = row * miniLineH - miniScroll;
      if (y + miniLineH < 0 || y > ctx.size.height) continue;

      final List<MonacoToken> tokens =
          highlighter?.tokenizeLine(content) ?? const <MonacoToken>[];
      int tIdx = 0;
      String? scope;
      for (int i = 0; i < content.length; i++) {
        final int c = content.codeUnitAt(i);
        if (c == 0x20 || c == 0x09) continue;
        final double x = left + 3 + i * charW;
        if (x > right) break;
        while (tIdx < tokens.length && tokens[tIdx].end <= i) {
          tIdx++;
        }
        scope = (tIdx < tokens.length && tokens[tIdx].start <= i)
            ? tokens[tIdx].scope
            : null;
        ctx.canvas.drawRect(
          Rect.fromLTWH(x, y, blockW, miniLineH * 0.85),
          Paint()..color = _colorFor(ctx, scope),
        );
      }
    }

    // Viewport indicator: proportional window over the minimap.
    final double boxH = ctx.size.height <= 0
        ? 0
        : (ctx.size.height *
                (ctx.size.height / math.max(editorContentH, 1)))
            .clamp(4.0, ctx.size.height);
    final double boxTop = (ctx.size.height - boxH) * ratio;
    ctx.canvas.drawRect(
      Rect.fromLTWH(left, boxTop, width, boxH),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ctx.theme.selection,
    );

    // Decoration markers (mapped through the row table).
    for (final d in ctx.controller.decorations) {
      final c = d.overviewRuler;
      if (c == null) continue;
      final int? row = ctx.rowOfLine[d.startLine];
      if (row == null) continue;
      final double y = row * miniLineH - miniScroll;
      if (y < -miniLineH || y > ctx.size.height) continue;
      ctx.canvas.drawRect(
        Rect.fromLTWH(left + width - 3, y, 3, math.max(2.0, miniLineH)),
        Paint()..color = c,
      );
    }
  }

  Color _colorFor(MonacoPaintContext ctx, String? scope) {
    if (scope != null) {
      final Color? themed = ctx.theme.tokenColors[scope];
      if (themed != null) return themed.withValues(alpha: 0.8);
    }
    return ctx.theme.foreground.withValues(alpha: 0.3);
  }
}
