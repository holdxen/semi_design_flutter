import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Paint, Rect;

import 'layer.dart';

/// M1 minimap **placeholder**: a narrow strip on the right edge that sketches
/// each line as a bar whose width is proportional to its length, plus a
/// translucent viewport indicator.
///
/// A real scaled text minimap (glyph rendering, decorators, drag-to-navigate)
/// arrives in M4. Here we only reserve the geometry and a coarse overview so
/// the layout is known to be correct and testable.
class MinimapLayer extends MonacoLayer {
  const MinimapLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showMinimap) return;

    final double width = math.min(ctx.options.minimapWidth, ctx.size.width * 0.3);
    if (width <= 0) return;
    final double left = ctx.size.width - width;

    // Panel background.
    ctx.canvas.drawRect(
      Rect.fromLTWH(left, 0, width, ctx.size.height),
      Paint()..color = ctx.theme.gutterBackground.withValues(alpha: 0.6),
    );

    final int lineCount = ctx.controller.lineCount;
    if (lineCount <= 0) return;

    final double barPitch = ctx.size.height / lineCount;
    final double barHeight = math.max(1.0, math.min(2.0, barPitch * 0.6));
    final int maxLen = math.max(1, ctx.controller.widestLineLength);
    final Paint bar = Paint()..color = ctx.theme.foreground.withValues(alpha: 0.28);

    // Sample lines so very large documents stay cheap to sketch.
    final int step = math.max(1, (lineCount / 2000).ceil());
    for (int line = 1; line <= lineCount; line += step) {
      final int len = ctx.controller.lineLength(line);
      if (len == 0) continue;
      final double w = math.max(2.0, (len / maxLen) * (width - 6));
      final double y = (line - 1) * barPitch;
      ctx.canvas.drawRect(Rect.fromLTWH(left + 3, y, w, barHeight), bar);
    }

    // Viewport indicator box.
    final double total = ctx.controller.lineCount * ctx.lineHeight;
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

    // Decoration marker ticks on the right edge of the minimap.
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
}
