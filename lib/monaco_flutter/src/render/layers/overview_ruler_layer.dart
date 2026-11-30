import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:flutter/rendering.dart' show Paint, Rect;

import '../decorations.dart';
import 'layer.dart';

/// A thin vertical "overview ruler" strip with markers for decorations and the
/// current line.
class OverviewRulerLayer extends MonacoLayer {
  const OverviewRulerLayer();

  static const double _width = 6;

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showOverviewRuler) return;

    final double left = ctx.size.width - ctx.scrollbarWidth - _width;
    ctx.canvas.drawRect(
      Rect.fromLTWH(left, 0, _width, ctx.size.height),
      Paint()..color = ctx.theme.gutterBackground.withValues(alpha: 0.5),
    );

    final int lineCount = math.max(1, ctx.controller.lineCount);
    final double perLine = ctx.size.height / lineCount;

    for (final MonacoDecoration d in ctx.controller.decorations) {
      final Color? color = d.overviewRuler;
      if (color == null) continue;
      final double y = (d.startLine - 1) * perLine;
      ctx.canvas.drawRect(
        Rect.fromLTWH(left, y, _width, math.max(2, perLine)),
        Paint()..color = color,
      );
    }

    // Current line caret marker.
    final int active = ctx.controller.selection.active.lineNumber;
    final double y = (active - 1) * perLine;
    ctx.canvas.drawRect(
      Rect.fromLTWH(left, y, _width, math.max(2, perLine)),
      Paint()..color = ctx.theme.cursor.withValues(alpha: 0.8),
    );
  }
}
