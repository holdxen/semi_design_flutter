// A lightweight minimap for the editor.
//
// The full Monaco minimap renders glyphs on a canvas; this first Flutter
// version draws one thin bar per sampled model line plus a viewport slider.
// It is intentionally a view over (document, scrollState) so it works with both
// the read-only viewer and the editable editor.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;

class EditorMinimap extends StatelessWidget {
  const EditorMinimap({
    super.key,
    required this.document,
    required this.scroll,
    required this.colors,
    this.width = 84,
  });

  final Document document;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double height = constraints.maxHeight;
            return ListenableBuilder(
              listenable: scroll,
              builder: (BuildContext context, Widget? child) {
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (TapDownDetails details) {
                    if (height <= 0) return;
                    final double fraction = (details.localPosition.dy / height)
                        .clamp(0.0, 1.0);
                    scroll.setScrollPosition(
                      top: fraction * scroll.maxScrollTop,
                    );
                  },
                  child: CustomPaint(
                    key: const ValueKey<String>('monaco-minimap'),
                    painter: _MinimapPainter(
                      document: document,
                      scroll: scroll,
                      colors: colors,
                      width: width,
                      height: height,
                      versionId: document.getVersionId(),
                      scrollTop: scroll.scrollTop,
                      maxScrollTop: scroll.maxScrollTop,
                      contentHeight: scroll.contentHeight,
                      viewportHeight: scroll.viewportHeight,
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  const _MinimapPainter({
    required this.document,
    required this.scroll,
    required this.colors,
    required this.width,
    required this.height,
    required this.versionId,
    required this.scrollTop,
    required this.maxScrollTop,
    required this.contentHeight,
    required this.viewportHeight,
  });

  final Document document;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double width;
  final double height;
  final int versionId;
  final double scrollTop;
  final double maxScrollTop;
  final double contentHeight;
  final double viewportHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final int lineCount = document.getLineCount();
    if (lineCount <= 0 || size.height <= 0) return;

    // 1:1: `minimapLineHeight` — a 2px line, not the document stretched to
    // fill the whole minimap height.
    const double minimapLineHeight = 2;
    // Sample lines so very large documents do not paint one rect per line.
    final int step = math.max(1, (lineCount / size.height).ceil());
    final Paint linePaint = Paint()
      ..color = colors.foreground.withValues(alpha: 0.38);
    for (int line = 1; line <= lineCount; line += step) {
      final String content = document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final double y = (line - 1) * minimapLineHeight;
      if (y > size.height) break;
      final double lineWidth = math.min(size.width, content.length * 1.1);
      canvas.drawRect(
        Rect.fromLTWH(
          2,
          y,
          lineWidth,
          math.max(1, minimapLineHeight * step * 0.55),
        ),
        linePaint,
      );
    }

    if (contentHeight > 0) {
      final double sliderHeight = math.max(
        12,
        (viewportHeight / contentHeight).clamp(0.0, 1.0) *
            math.min(size.height, lineCount * minimapLineHeight),
      );
      final double travel = math.max(0, size.height - sliderHeight);
      final double top = maxScrollTop <= 0
          ? 0
          : (scrollTop / maxScrollTop).clamp(0.0, 1.0) * travel;
      final Paint sliderPaint = Paint()
        ..color =
            colors.minimapSlider ?? colors.foreground.withValues(alpha: 0.10);
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          top.clamp(0.0, math.max(0.0, size.height - sliderHeight)),
          size.width,
          math.min(sliderHeight, size.height),
        ),
        sliderPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_MinimapPainter oldDelegate) =>
      oldDelegate.document != document ||
      oldDelegate.versionId != versionId ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.maxScrollTop != maxScrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.viewportHeight != viewportHeight ||
      oldDelegate.colors.foreground != colors.foreground ||
      oldDelegate.colors.minimapSlider != colors.minimapSlider ||
      oldDelegate.height != height;
}
