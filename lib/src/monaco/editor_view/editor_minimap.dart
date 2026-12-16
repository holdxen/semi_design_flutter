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

/// Height of one model line in the minimap.
const double kMinimapLineHeight = 2;

/// Minimap-space scroll offset matching an editor [scrollTop].
double minimapScrollOffset(double scrollTop, double lineHeight) {
  if (lineHeight <= 0) return 0;
  return (scrollTop / lineHeight) * kMinimapLineHeight;
}

/// Model line whose minimap row contains [localY].
int minimapLineAt(
  double localY,
  double scrollTop,
  double lineHeight,
  int lineCount,
) {
  final double contentY = localY + minimapScrollOffset(scrollTop, lineHeight);
  final int line = (contentY / kMinimapLineHeight).floor() + 1;
  return line.clamp(1, math.max(1, lineCount));
}

/// Editor scrollTop that puts [line] in the middle of the viewport.
double minimapScrollTopToCenter(
  int line,
  double lineHeight,
  double viewportHeight,
  double maxScrollTop,
) {
  final double target =
      (line - 1) * lineHeight - (viewportHeight - lineHeight) / 2;
  return target.clamp(0.0, math.max(0.0, maxScrollTop)).toDouble();
}

class EditorMinimap extends StatelessWidget {
  const EditorMinimap({
    super.key,
    required this.document,
    required this.scroll,
    required this.colors,
    this.width = 84,
    this.lineHeight = 20,
  });

  final Document document;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double width;

  /// Height of one model line in the editor, used to map minimap positions
  /// back to scroll offsets.
  final double lineHeight;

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
                    // 1:1: clicking a minimap line centers that line in the
                    // viewport (upstream scrolls the clicked position into the
                    // middle instead of treating the map as a scrollbar).
                    final int line = minimapLineAt(
                      details.localPosition.dy,
                      scroll.scrollTop,
                      lineHeight,
                      document.getLineCount(),
                    );
                    scroll.setScrollPosition(
                      top: minimapScrollTopToCenter(
                        line,
                        lineHeight,
                        scroll.viewportHeight,
                        scroll.maxScrollTop,
                      ),
                    );
                  },
                  onVerticalDragUpdate: (DragUpdateDetails details) {
                    if (height <= 0) return;
                    // Dragging moves the visible window: one minimap pixel is
                    // lineHeight / minimapLineHeight editor pixels.
                    scroll.scrollBy(
                      dy: details.delta.dy * lineHeight / kMinimapLineHeight,
                    );
                  },
                  child: CustomPaint(
                    key: const ValueKey<String>('monaco-minimap'),
                    painter: _MinimapPainter(
                      document: document,
                      colors: colors,
                      width: width,
                      height: height,
                      versionId: document.getVersionId(),
                      scrollTop: scroll.scrollTop,
                      maxScrollTop: scroll.maxScrollTop,
                      contentHeight: scroll.contentHeight,
                      viewportHeight: scroll.viewportHeight,
                      lineHeight: lineHeight,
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
    required this.colors,
    required this.width,
    required this.height,
    required this.versionId,
    required this.scrollTop,
    required this.maxScrollTop,
    required this.contentHeight,
    required this.viewportHeight,
    required this.lineHeight,
  });

  final Document document;
  final EditorLayerColors colors;
  final double width;
  final double height;
  final int versionId;
  final double scrollTop;
  final double maxScrollTop;
  final double contentHeight;
  final double viewportHeight;
  final double lineHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final int lineCount = document.getLineCount();
    if (lineCount <= 0 || size.height <= 0) return;

    // 1:1: `minimapLineHeight` — a 2px line, not the document stretched to
    // fill the whole minimap height. The minimap window follows the editor's
    // scroll position (it is a window into the document, not the whole file).
    const double minimapLineHeight = kMinimapLineHeight;
    // Sample lines so very large documents do not paint one rect per line.
    final int step = math.max(1, (lineCount / size.height).ceil());
    final double scrollOffset = minimapScrollOffset(scrollTop, lineHeight);
    final int firstSample =
        ((scrollOffset / minimapLineHeight) ~/ step) * step + 1;
    final Paint linePaint = Paint()
      ..color = colors.foreground.withValues(alpha: 0.38);
    for (int line = firstSample; line <= lineCount; line += step) {
      final String content = document.getLineContent(line);
      if (content.trim().isEmpty) continue;
      final double y = (line - 1) * minimapLineHeight - scrollOffset;
      if (y + minimapLineHeight < 0) continue;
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
      oldDelegate.height != height ||
      oldDelegate.lineHeight != lineHeight;
}
