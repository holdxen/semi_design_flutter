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

import 'dart:math' as math;
import 'dart:ui' show Color, Offset, Path, PathOperation, Radius, RRect;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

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
      );
      for (final SelectionPiece piece in pieces) {
        context.canvas.drawPath(_pathFor(piece), paint);
      }
    }
  }

  Path _pathFor(SelectionPiece piece) {
    final Path base = Path()
      ..addRRect(
        RRect.fromRectAndCorners(
          piece.rect,
          topLeft: _radiusFor(piece.topLeft),
          topRight: _radiusFor(piece.topRight),
          bottomLeft: _radiusFor(piece.bottomLeft),
          bottomRight: _radiusFor(piece.bottomRight),
        ),
      );
    if (!roundedSelection) return base;

    // Concave corners are a fillet *outside* the rectangle. Monaco draws a
    // selection strip past the edge and then a background-coloured rounded piece
    // over it; the visible result is exactly this quarter disc. Unioning the
    // paths (instead of painting twice) keeps a translucent selection colour from
    // darkening where the shapes overlap.
    Path path = base;
    if (piece.topLeft == SelectionCornerStyle.intern) {
      path = Path.combine(
        PathOperation.union,
        path,
        _fillet(piece.rect, _Corner.topLeft),
      );
    }
    if (piece.topRight == SelectionCornerStyle.intern) {
      path = Path.combine(
        PathOperation.union,
        path,
        _fillet(piece.rect, _Corner.topRight),
      );
    }
    if (piece.bottomLeft == SelectionCornerStyle.intern) {
      path = Path.combine(
        PathOperation.union,
        path,
        _fillet(piece.rect, _Corner.bottomLeft),
      );
    }
    if (piece.bottomRight == SelectionCornerStyle.intern) {
      path = Path.combine(
        PathOperation.union,
        path,
        _fillet(piece.rect, _Corner.bottomRight),
      );
    }
    return path;
  }

  Radius _radiusFor(SelectionCornerStyle style) =>
      style == SelectionCornerStyle.extern
      ? const Radius.circular(cornerRadius)
      : Radius.zero;

  /// A quarter disc of radius [cornerRadius] hugging [corner] from the outside.
  ///
  /// For the top-left corner the disc covers `x <= left && y >= top`, which is
  /// the notch left behind when the line above starts further left. The other
  /// three corners are the same construction rotated.
  Path _fillet(Rect rect, _Corner corner) {
    final Offset center = switch (corner) {
      _Corner.topLeft => rect.topLeft,
      _Corner.topRight => rect.topRight,
      _Corner.bottomLeft => rect.bottomLeft,
      _Corner.bottomRight => rect.bottomRight,
    };
    final double startAngle = switch (corner) {
      _Corner.topLeft => math.pi / 2, // down -> left
      _Corner.topRight => 0, // right -> down
      _Corner.bottomLeft => math.pi, // left -> up
      _Corner.bottomRight => 3 * math.pi / 2, // up -> right
    };

    return Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(
        Rect.fromCircle(center: center, radius: cornerRadius),
        startAngle,
        math.pi / 2,
        false,
      )
      ..close();
  }
}

enum _Corner { topLeft, topRight, bottomLeft, bottomRight }
