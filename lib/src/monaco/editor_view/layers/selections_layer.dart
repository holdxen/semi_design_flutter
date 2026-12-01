// Selection layer: the rectangles behind selected text.
//
// 1:1 reference: `viewParts/selections` (`SelectionsOverlay`), the second dynamic
// overlay of `contentViewOverlays` — so it paints above the current-line strip
// and below the glyphs.
//
// The rules that matter for correctness (all from `SelectionsOverlay`):
//   * a selection spanning several lines paints one rect per line, plus a small
//     "end of line" stub so a trailing newline looks selected;
//   * an empty selection paints nothing (that is the caret's job);
//   * the rectangle for a line runs from the column's left edge to the *next*
//     column's left edge, so a one-character selection is one character wide.

import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

import '../../textbuffer/range.dart';
import '../editor_layer.dart';

/// Paints selection backgrounds.
class EditorSelectionsLayer extends EditorLayer {
  const EditorSelectionsLayer({required this.color});

  /// 1:1: `editor.selectionBackground`.
  final Color color;

  @override
  EditorLayerKind get kind => EditorLayerKind.selections;

  @override
  String get debugName => 'selections';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final Range selection in context.selections) {
      if (selection.isEmptyRange()) continue;
      _paintSelection(context, selection, paint);
    }
  }

  void _paintSelection(EditorLayerContext context, Range selection, Paint paint) {
    final EditorLayerGeometry g = context.geometry;

    for (int line = selection.startLineNumber;
        line <= selection.endLineNumber;
        line++) {
      if (!g.isLineVisible(line)) continue;

      // Column bounds for this line: the first line starts at the selection's
      // start column, the last ends at its end column, middles span the line.
      final int startColumn =
          line == selection.startLineNumber ? selection.startColumn : 1;
      final int endColumn = line == selection.endLineNumber
          ? selection.endColumn
          : context.document.getLineMaxColumn(line);

      // Pass the line so the geometry can use exact glyph offsets when the font is not
      // strictly monospaced; `charWidth * n` would make the rectangle short on the right
      // and shifted on some words.
      final double left = g.columnLeft(startColumn, lineNumber: line);
      final double right = g.columnLeft(endColumn, lineNumber: line);
      final double top = g.lineTop(line);

      if (right > left) {
        context.canvas.drawRect(
            Rect.fromLTWH(left, top, right - left, g.lineHeight), paint);
      }

      if (line < selection.endLineNumber) {
        // A line break is selected: paint a thin stub past the line's end so the
        // break reads as selected.
        final double breakLeft = g.columnLeft(
            context.document.getLineMaxColumn(line),
            lineNumber: line);
        context.canvas.drawRect(
          Rect.fromLTWH(breakLeft, top, g.charWidth * 0.4, g.lineHeight),
          paint,
        );
      }
    }
  }
}
