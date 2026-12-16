// Selection layer: the rectangles behind selected text.
//
// 1:1 reference: `viewParts/selections` (`SelectionsOverlay`), the second dynamic
// overlay of `contentViewOverlays` — so it paints above the current-line strip
// and below the glyphs.
//
// The rules that matter for correctness (all from `SelectionsOverlay`):
//   * a selection spanning several lines paints one piece per line, plus a
//     **full character** for the line break so a trailing newline looks selected;
//   * an empty selection paints nothing (that is the caret's job);
//   * the rectangle for a line runs from the column's left edge to the *next*
//     column's left edge, so a one-character selection is one character wide;
//   * corners are rounded (`roundedSelection` defaults to true in Monaco) with a
//     3px radius: convex on the outside, a concave fillet where the selection
//     steps in or out, and flat where it continues into the neighbour.
//
// The per-corner classification lives in `selection_geometry.dart` so it can be
// tested without a canvas.

import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show Paint, PaintingStyle;

import '../../textbuffer/range.dart';
import '../editor_layer.dart';
import '../selection_geometry.dart';

/// Paints selection backgrounds.
class EditorSelectionsLayer extends EditorLayer {
  const EditorSelectionsLayer({
    required this.color,
    this.inactiveColor,
    this.roundedSelection = true,
  });

  /// 1:1: `editor.selectionBackground`.
  final Color color;

  /// 1:1: `editor.inactiveSelectionBackground`.
  ///
  /// `SelectionsOverlay` paints `.focused .selected-text` with the active colour
  /// and everything else with the inactive one. Null falls back to [color].
  final Color? inactiveColor;

  /// 1:1: `editor.roundedSelection` (default `true`).
  final bool roundedSelection;

  /// 1:1: `selections.css` — `.top-left-radius { border-top-left-radius: 3px; }`.
  static const double cornerRadius = 3;

  @override
  EditorLayerKind get kind => EditorLayerKind.selections;

  @override
  String get debugName => 'selections';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    final Paint paint = Paint()
      ..color = context.focused ? color : (inactiveColor ?? color)
      ..style = PaintingStyle.fill;

    for (final Range selection in context.selections) {
      if (selection.isEmptyRange()) continue;
      final List<SelectionPiece> pieces = selectionPieces(
        geometry: context.geometry,
        document: context.document,
        selection: selection,
        viewModel: context.viewModel,
      );
      for (final SelectionPiece piece in pieces) {
        context.canvas.drawPath(
          selectionPiecePath(
            piece,
            radius: roundedSelection ? cornerRadius : 0,
          ),
          paint,
        );
      }
    }
  }
}
