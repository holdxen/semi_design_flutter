// Glyph margin: a narrow column left of the line numbers that shows markers
// (breakpoints, diagnostics, etc.) aligned to model lines.
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart' show EditorLayerColors;
import 'line_heights.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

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
    this.lineHeights,
    this.viewZoneController,
    this.layout,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final List<EditorGlyphMarker> markers;
  final double width;
  final ViewModel? viewModel;

  /// Optional custom row heights (WP3 P2).
  ///
  /// When supplied, markers are positioned with the same `ViewLayout` the rows
  /// use (`lineTop` / `lineHeightFor`) so a taller decorated line keeps its
  /// marker centred and every marker below it moves down by the added height.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3).
  ///
  /// CodeLens rows are per-line zones anchored before their model line; without
  /// this the glyph margin ignores those gaps and its markers drift upward
  /// (the `glyphMargin + CodeLens` misalignment). The controller is also merged
  /// into the rebuild listenable so a zone set update repaints the margin.
  final ViewZoneController? viewZoneController;

  /// An already-resolved layout for the current frame.
  ///
  /// Callers that build a `ViewLayout` for the editor view (for example
  /// `SemiCodeEditor._viewLayout`) can hand the same snapshot over so the gutter
  /// and the margin cannot disagree. When null, the painter resolves one from
  /// [viewModel] / [lineHeights] / [viewZoneController] on demand.
  final ViewLayout? layout;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        child: ListenableBuilder(
          listenable: viewZoneController == null
              ? scroll
              : Listenable.merge(<Listenable>[scroll, viewZoneController!]),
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
                lineHeights: lineHeights,
                viewZoneController: viewZoneController,
                layout: layout,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _GlyphMarginPainter extends CustomPainter {
  _GlyphMarginPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.markers,
    required this.color,
    required this.width,
    this.viewModel,
    this.lineHeights,
    this.viewZoneController,
    this.layout,
  }) : lineHeightsRevision = lineHeights?.revision,
       zonesRevision = viewZoneController?.revision;

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<EditorGlyphMarker> markers;
  final Color color;
  final double width;
  final ViewModel? viewModel;
  final LineHeightsManager? lineHeights;
  final ViewZoneController? viewZoneController;
  final ViewLayout? layout;

  /// Revisions captured at construction so an in-place revision bump (same
  /// manager/controller identity) still repaints the margin.
  final int? lineHeightsRevision;
  final int? zonesRevision;

  /// Builds the layout used by [paint], or null on the fixed-height fast path.
  ViewLayout? _resolveLayout(double viewportHeight) {
    final ViewLayout? provided = layout;
    if (provided != null) return provided;
    if (viewModel == null &&
        lineHeights == null &&
        viewZoneController == null) {
      return null;
    }
    final double height = viewportHeight > 0 ? viewportHeight : 1;
    final ViewModel? vm = viewModel;
    return vm != null
        ? ViewLayout.compute(
            metrics: metrics,
            viewModel: vm,
            scrollTop: scrollTop,
            viewportHeight: height,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          )
        : ViewLayout.forRowCount(
            metrics: metrics,
            viewLineCount: document.getLineCount(),
            scrollTop: scrollTop,
            viewportHeight: height,
            lineHeights: lineHeights,
            viewZoneController: viewZoneController,
          );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ViewLayout? resolved = _resolveLayout(size.height);
    for (final EditorGlyphMarker marker in markers) {
      if (marker.lineNumber < 1 ||
          marker.lineNumber > document.getLineCount()) {
        continue;
      }
      final int viewLine =
          viewModel?.modelToViewLine(marker.lineNumber) ?? marker.lineNumber;
      final double rowTop =
          (resolved != null
              ? resolved.lineTop(viewLine)
              : metrics.rowTop(viewLine)) -
          scrollTop;
      final double rowHeight =
          resolved?.lineHeightFor(viewLine) ?? metrics.lineHeight;
      final double centerY = rowTop + rowHeight / 2;
      if (centerY < -8 || centerY > size.height + 8) continue;
      final double radius = (rowHeight * 0.18).clamp(2.5, 5.0);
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
      oldDelegate.metrics.paddingTop != metrics.paddingTop ||
      oldDelegate.metrics.paddingBottom != metrics.paddingBottom ||
      oldDelegate.color != color ||
      oldDelegate.width != width ||
      !identical(oldDelegate.viewModel, viewModel) ||
      oldDelegate.lineHeights != lineHeights ||
      oldDelegate.lineHeightsRevision != lineHeightsRevision ||
      oldDelegate.viewZoneController != viewZoneController ||
      oldDelegate.zonesRevision != zonesRevision ||
      oldDelegate.layout != layout ||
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
