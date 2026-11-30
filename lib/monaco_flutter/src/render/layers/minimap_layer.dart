import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Color, Paint, Rect;

import '../tokens.dart';
import 'layer.dart';

/// Minimap: renders scaled, token-coloured character blocks per line (sampled
/// for very large documents), plus a viewport box and decoration ticks.
class MinimapLayer extends MonacoLayer {
  const MinimapLayer();

  static const int _maxSampledLines = 400;

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showMinimap) return;

    final double width = math.min(ctx.options.minimapWidth, ctx.size.width * 0.3);
    if (width <= 0) return;
    final double left = ctx.size.width - width;

    ctx.canvas.drawRect(
      Rect.fromLTWH(left, 0, width, ctx.size.height),
      Paint()..color = ctx.theme.gutterBackground.withValues(alpha: 0.6),
    );

    final int lineCount = ctx.controller.lineCount;
    if (lineCount <= 0) return;

    final double barPitch = ctx.size.height / lineCount;
    final double barHeight = math.max(1.0, math.min(2.0, barPitch));
    final int maxLen = math.max(1, ctx.controller.widestLineLength);
    final double charScale = (width - 6) / maxLen;

    final int step = math.max(1, (lineCount / _maxSampledLines).ceil());
    final highlighter = ctx.controller.highlighter;

    for (int line = 1; line <= lineCount; line += step) {
      final String content = ctx.controller.lineAt(line);
      if (content.isEmpty) continue;
      final double y = (line - 1) * barPitch;
      final List<MonacoToken> tokens =
          highlighter?.tokenizeLine(content) ?? const <MonacoToken>[];
      int tIdx = 0;
      String? scope;
      for (int i = 0; i < content.length; i++) {
        final int c = content.codeUnitAt(i);
        if (c == 0x20 || c == 0x09) continue;
        while (tIdx < tokens.length && tokens[tIdx].end <= i) {
          tIdx++;
        }
        scope = (tIdx < tokens.length && tokens[tIdx].start <= i)
            ? tokens[tIdx].scope
            : null;
        final Color color = _colorFor(ctx, scope);
        final double x = left + 3 + i * charScale;
        ctx.canvas.drawRect(
          Rect.fromLTWH(x, y, math.max(1.0, charScale * 0.85), barHeight),
          Paint()..color = color,
        );
      }
    }

    // Viewport indicator box.
    final double total = lineCount * ctx.lineHeight;
    if (total > 0) {
      final double top = (ctx.scrollOffset.dy / total) * ctx.size.height;
      final double h = math.min(
        ctx.size.height,
        (ctx.size.height * ctx.size.height) / math.max(total, 1),
      );
      ctx.canvas.drawRect(
        Rect.fromLTWH(left, top, width, h),
        Paint()..color = ctx.theme.selection.withValues(alpha: 0.35),
      );
    }

    // Decoration markers.
    for (final d in ctx.controller.decorations) {
      final c = d.overviewRuler;
      if (c == null) continue;
      final double y = ((d.startLine - 1) / lineCount) * ctx.size.height;
      ctx.canvas.drawRect(
        Rect.fromLTWH(left + width - 3, y, 3, math.max(2.0, barHeight)),
        Paint()..color = c,
      );
    }
  }

  Color _colorFor(MonacoPaintContext ctx, String? scope) {
    if (scope != null) {
      final Color? themed = ctx.theme.tokenColors[scope];
      if (themed != null) return themed.withValues(alpha: 0.75);
    }
    return ctx.theme.foreground.withValues(alpha: 0.28);
  }
}
