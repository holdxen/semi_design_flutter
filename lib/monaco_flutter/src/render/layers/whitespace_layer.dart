import 'package:flutter/rendering.dart' show Offset, Paint;

import '../text_measurement.dart';
import 'layer.dart';

/// Renders whitespace markers: middle dots for spaces, arrows for tabs.
class WhitespaceLayer extends MonacoLayer {
  const WhitespaceLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.renderWhitespace) return;
    final Paint paint = Paint()
      ..color = ctx.theme.foreground.withValues(alpha: 0.25)
      ..strokeWidth = 1;

    for (final int line in ctx.visibleLines) {
      final String content = ctx.controller.lineAt(line);
      if (content.isEmpty) continue;
      final double y = ctx.lineTop(line);
      final LineTextMetrics metrics = ctx.lineMetrics(line);
      final List<double> offsets = metrics.offsets;
      for (int i = 0; i < content.length; i++) {
        final int c = content.codeUnitAt(i);
        final double x1 = ctx.textLeft + offsets[metrics.origToExpanded[i]];
        final double x2 =
            ctx.textLeft + offsets[metrics.origToExpanded[i + 1]];
        if (c == 0x20) {
          ctx.canvas.drawCircle(
            Offset((x1 + x2) / 2, y + ctx.lineHeight / 2),
            1,
            paint,
          );
        } else if (c == 0x09) {
          final double cy = y + ctx.lineHeight / 2;
          ctx.canvas.drawLine(Offset(x1 + 2, cy), Offset(x2 - 2, cy), paint);
          ctx.canvas.drawLine(
              Offset(x2 - 6, cy - 3), Offset(x2 - 2, cy), paint);
          ctx.canvas.drawLine(
              Offset(x2 - 6, cy + 3), Offset(x2 - 2, cy), paint);
        }
      }
    }
  }
}
