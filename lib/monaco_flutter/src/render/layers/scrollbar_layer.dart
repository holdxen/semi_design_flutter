import 'dart:math' as math;

import 'package:flutter/rendering.dart' show Color, Paint, RRect, Radius, Rect;

import 'layer.dart';

/// Monaco-style overlay scrollbars (right edge + bottom edge).
///
/// Geometry is shared with [RenderMonacoEditor] so dragging the slider and
/// hit testing use exactly the painted rect.
class ScrollbarLayer extends MonacoLayer {
  const ScrollbarLayer();

  static const double _minThumb = 24;

  static Rect? verticalThumb({
    required double viewportWidth,
    required double viewportHeight,
    required double contentHeight,
    required double maxScroll,
    required double scrollY,
    required double scrollbarWidth,
    required double horizontalScrollbarHeight,
  }) {
    if (scrollbarWidth <= 0 || maxScroll <= 0) return null;
    final double trackH = math.max(
      0.0,
      viewportHeight - horizontalScrollbarHeight,
    );
    if (trackH <= 0) return null;
    final double thumbH = math.min(
      trackH,
      math.max(
        _minThumb,
        trackH * (viewportHeight / math.max(contentHeight, 1)),
      ),
    );
    final double ratio = (scrollY / maxScroll).clamp(0.0, 1.0);
    final double top = (trackH - thumbH) * ratio;
    final double sliderW = math.max(6.0, scrollbarWidth - 6);
    return Rect.fromLTWH(
      viewportWidth - scrollbarWidth + 3,
      top,
      sliderW,
      thumbH,
    );
  }

  static Rect? horizontalThumb({
    required double viewportWidth,
    required double viewportHeight,
    required double contentWidth,
    required double maxScroll,
    required double scrollX,
    required double scrollbarWidth,
    required double horizontalScrollbarHeight,
  }) {
    if (horizontalScrollbarHeight <= 0 || maxScroll <= 0) return null;
    final double trackW = math.max(0.0, viewportWidth - scrollbarWidth);
    if (trackW <= 0) return null;
    final double thumbW = math.min(
      trackW,
      math.max(36.0, trackW * (viewportWidth / math.max(contentWidth, 1))),
    );
    final double ratio = (scrollX / maxScroll).clamp(0.0, 1.0);
    final double left = (trackW - thumbW) * ratio;
    final double sliderH = math.max(6.0, horizontalScrollbarHeight - 4);
    return Rect.fromLTWH(
      left,
      viewportHeight - horizontalScrollbarHeight + 2,
      thumbW,
      sliderH,
    );
  }

  static Rect? verticalThumbFor(MonacoPaintContext ctx) => verticalThumb(
    viewportWidth: ctx.size.width,
    viewportHeight: ctx.size.height,
    contentHeight: ctx.padding * 2 + ctx.visibleLines.length * ctx.lineHeight,
    maxScroll: math.max(
      0.0,
      ctx.padding * 2 +
          ctx.visibleLines.length * ctx.lineHeight -
          ctx.size.height,
    ),
    scrollY: ctx.scrollOffset.dy,
    scrollbarWidth: ctx.scrollbarWidth,
    horizontalScrollbarHeight: ctx.horizontalScrollbarHeight,
  );

  static Rect? horizontalThumbFor(MonacoPaintContext ctx) => horizontalThumb(
    viewportWidth: ctx.size.width,
    viewportHeight: ctx.size.height,
    contentWidth:
        ctx.padding * 2 +
        ctx.gutterWidth +
        ctx.controller.widestLineLength * ctx.charWidth,
    maxScroll: math.max(
      0.0,
      ctx.padding * 2 +
          ctx.gutterWidth +
          ctx.controller.widestLineLength * ctx.charWidth -
          (ctx.size.width - ctx.scrollbarWidth),
    ),
    scrollX: ctx.scrollOffset.dx,
    scrollbarWidth: ctx.scrollbarWidth,
    horizontalScrollbarHeight: ctx.horizontalScrollbarHeight,
  );

  @override
  void paint(MonacoPaintContext ctx) {
    if (ctx.scrollbarWidth <= 0 && ctx.horizontalScrollbarHeight <= 0) return;
    final double alpha = ctx.scrollbarDragging
        ? 0.6
        : (ctx.scrollbarHover ? 0.45 : 0.28);
    final Color color = ctx.theme.foreground.withValues(alpha: alpha);

    final Rect? v = verticalThumbFor(ctx);
    final Rect? h = horizontalThumbFor(ctx);
    if (ctx.scrollbarHover || ctx.scrollbarDragging) {
      final Color track = ctx.theme.foreground.withValues(alpha: 0.06);
      if (v != null) {
        ctx.canvas.drawRect(
          Rect.fromLTWH(
            ctx.size.width - ctx.scrollbarWidth,
            0,
            ctx.scrollbarWidth,
            ctx.size.height - ctx.horizontalScrollbarHeight,
          ),
          Paint()..color = track,
        );
      }
      if (h != null) {
        ctx.canvas.drawRect(
          Rect.fromLTWH(
            0,
            ctx.size.height - ctx.horizontalScrollbarHeight,
            ctx.size.width - ctx.scrollbarWidth,
            ctx.horizontalScrollbarHeight,
          ),
          Paint()..color = track,
        );
      }
    }

    const Radius radius = Radius.circular(4);
    if (v != null) {
      ctx.canvas.drawRRect(
        RRect.fromRectAndRadius(v, radius),
        Paint()..color = color,
      );
    }
    if (h != null) {
      ctx.canvas.drawRRect(
        RRect.fromRectAndRadius(h, radius),
        Paint()..color = color,
      );
    }
  }
}
