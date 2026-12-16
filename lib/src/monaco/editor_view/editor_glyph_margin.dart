// Glyph margin: a narrow column left of the line numbers that shows markers
// (breakpoints, diagnostics, etc.) aligned to model lines.
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'view_model.dart';

class EditorGlyphMarker {
  const EditorGlyphMarker({
    required this.lineNumber,
    required this.color,
    this.symbol,
  });

  /// Model line number (1-based).
  final int lineNumber;
  final Color color;

  /// Optional glyph label; currently unused by the default painter, reserved
  /// for custom painters that want to draw a character.
  final String? symbol;
}

class EditorGlyphMargin extends StatelessWidget {
  const EditorGlyphMargin({
    super.key,
    required this.document,
    required this.metrics,
    required this.scroll,
    required this.colors,
    required this.markers,
    this.width = 16,
    this.viewModel,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final List<EditorGlyphMarker> markers;
  final double width;
  final ViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        child: ListenableBuilder(
          listenable: scroll,
          builder: (BuildContext context, Widget? child) {
            return CustomPaint(
              key: const ValueKey<String>('monaco-glyph-margin'),
              painter: _GlyphMarginPainter(
                document: document,
                metrics: metrics,
                scrollTop: scroll.scrollTop,
                markers: markers,
                color: colors.foreground,
                width: width,
                viewModel: viewModel,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GlyphMarginPainter extends CustomPainter {
  const _GlyphMarginPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.markers,
    required this.color,
    required this.width,
    this.viewModel,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<EditorGlyphMarker> markers;
  final Color color;
  final double width;
  final ViewModel? viewModel;

  @override
  void paint(Canvas canvas, Size size) {
    for (final EditorGlyphMarker marker in markers) {
      if (marker.lineNumber < 1 ||
          marker.lineNumber > document.getLineCount()) {
        continue;
      }
      final int viewLine =
          viewModel?.modelToViewLine(marker.lineNumber) ?? marker.lineNumber;
      final double top = metrics.rowTop(viewLine) - scrollTop;
      final double centerY = top + metrics.lineHeight / 2;
      if (centerY < -8 || centerY > size.height + 8) continue;
      final double radius = (metrics.lineHeight * 0.18).clamp(2.5, 5.0);
      canvas.drawCircle(
        Offset(width / 2, centerY),
        radius,
        Paint()..color = marker.color,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphMarginPainter oldDelegate) =>
      oldDelegate.document.getVersionId() != document.getVersionId() ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.metrics.lineHeight != metrics.lineHeight ||
      oldDelegate.color != color ||
      oldDelegate.width != width ||
      !identical(oldDelegate.viewModel, viewModel) ||
      !_sameMarkers(oldDelegate.markers, markers);
}

bool _sameMarkers(List<EditorGlyphMarker> a, List<EditorGlyphMarker> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].lineNumber != b[i].lineNumber || a[i].color != b[i].color) {
      return false;
    }
  }
  return true;
}
