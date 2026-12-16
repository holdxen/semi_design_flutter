// Bridging scroll state to `EditorLayerGeometry`.
//
// `EditorLayerGeometry` is the view of the world the layers paint against;
// `EditorScrollState` is the mutable thing the user moves. Keeping the conversion
// in one place means the layers never learn about scrolling and the scroll state
// never learns about the document.

import 'dart:ui' show Size;

import '../textbuffer/document.dart';
import 'editor_layer.dart';
import 'editor_line_metrics.dart';
import 'line_heights.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Builds layer geometry from the current scroll state.
abstract final class LayerGeometryFromScroll {
  /// The geometry for one frame.
  ///
  /// When any WP3 input is supplied — [layout], [viewModel], [lineHeights],
  /// [viewZoneController], or a non-zero [paddingTop] — the geometry is derived
  /// from a `ViewLayout` so `lineTop`/`lineHeightFor` and the visible row range
  /// match the rows (folding, wrapping, custom row heights and view zones all
  /// included). With none of them the legacy O(1) `EditorLineMetrics` path is
  /// used unchanged, which is what standalone callers and tests get.
  ///
  /// `paddingTop` is `null` by default, meaning `metrics.paddingTop`; pass a
  /// value to override it (the layout then uses that padding for every offset).
  static EditorLayerGeometry build({
    required EditorLineMetrics metrics,
    required double scrollTop,
    required double scrollLeft,
    required Size viewport,
    required double contentLeft,
    required Document document,
    int? viewLineCount,
    double? paddingTop,
    ViewLayout? layout,
    ViewModel? viewModel,
    LineHeightsManager? lineHeights,
    ViewZoneController? viewZoneController,
  }) {
    final double padding = paddingTop ?? metrics.paddingTop;
    ViewLayout? resolved = layout;
    if (resolved == null &&
        (viewModel != null ||
            lineHeights != null ||
            viewZoneController != null ||
            padding != 0)) {
      resolved = viewModel != null
          ? ViewLayout.compute(
              metrics: metrics,
              viewModel: viewModel,
              scrollTop: scrollTop,
              viewportHeight: viewport.height,
              paddingTop: padding,
              lineHeights: lineHeights,
              viewZoneController: viewZoneController,
            )
          : ViewLayout.forRowCount(
              metrics: metrics,
              viewLineCount: viewLineCount ?? document.getLineCount(),
              scrollTop: scrollTop,
              viewportHeight: viewport.height,
              paddingTop: padding,
              lineHeights: lineHeights,
              viewZoneController: viewZoneController,
            );
    }
    if (resolved != null) {
      final ViewLayout effective = resolved;
      return EditorLayerGeometry(
        viewport: viewport,
        scrollTop: scrollTop,
        scrollLeft: scrollLeft,
        lineHeight: effective.defaultLineHeight,
        charWidth: metrics.charWidth,
        contentLeft: contentLeft,
        paddingTop: effective.paddingTop,
        firstVisibleLine: effective.firstVisibleLine,
        lastVisibleLine: effective.lastVisibleLine,
        layout: effective,
      );
    }

    // Fixed-height fast path: the visible row range comes from
    // `EditorLineMetrics.visibleRowRange`, the same O(1) computation used before
    // ViewLayout, so existing geometry expectations are unchanged.
    final ({int startLineNumber, int endLineNumber}) range = metrics
        .visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: viewport.height,
          totalLines: viewLineCount ?? document.getLineCount(),
        );

    return EditorLayerGeometry(
      viewport: viewport,
      scrollTop: scrollTop,
      scrollLeft: scrollLeft,
      lineHeight: metrics.lineHeight,
      charWidth: metrics.charWidth,
      contentLeft: contentLeft,
      paddingTop: padding,
      firstVisibleLine: range.startLineNumber,
      lastVisibleLine: range.endLineNumber,
    );
  }
}
