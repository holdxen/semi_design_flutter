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

/// Builds layer geometry from the current scroll state.
abstract final class LayerGeometryFromScroll {
  /// The geometry for one frame.
  ///
  /// The visible row range comes from [EditorLineMetrics.visibleRowRange], the
  /// same O(1) computation the viewport uses — the two must agree, or selection
  /// rectangles would be painted for rows that do not exist.
  static EditorLayerGeometry build({
    required EditorLineMetrics metrics,
    required double scrollTop,
    required double scrollLeft,
    required Size viewport,
    required double contentLeft,
    required Document document,
    int? viewLineCount,
    double paddingTop = 0,
  }) {
    final ({int startLineNumber, int endLineNumber}) range = metrics
        .visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: viewport.height,
          totalLines: viewLineCount ?? document.getLineCount(),
        );

    return EditorLayerGeometry(
      viewport: viewport,
      scrollTop: scrollTop - paddingTop,
      scrollLeft: scrollLeft,
      lineHeight: metrics.lineHeight,
      charWidth: metrics.charWidth,
      contentLeft: contentLeft,
      paddingTop: paddingTop,
      firstVisibleLine: range.startLineNumber,
      lastVisibleLine: range.endLineNumber,
    );
  }
}
