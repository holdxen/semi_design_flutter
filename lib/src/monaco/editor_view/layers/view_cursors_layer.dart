// Cursor layer: carets and selection handles.
//
// 1:1 reference: `viewParts/viewCursors` (`ViewCursors` + `ViewCursor`). Painted
// after `ViewLines` (see `view.ts`'s `_linesContent` append order), so the caret
// sits on top of the glyphs.
//
// What the skeleton keeps from `ViewCursor`:
//   * caret styles: line / block / underline, and the `line-thin` variant;
//   * blinking (driven by a phase the host supplies, not a timer here, so the
//     layer stays pure and testable);
//   * hiding the caret when the editor is not focused;
//   * one caret per selection, with the primary drawn last so it wins overlaps.
//
// Left out for later phases: smooth-caret animation, the secondary-caret
// "capsule" styling, and the `overtype` block half-width.

import 'dart:ui' show Color;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

import '../../textbuffer/range.dart';
import '../editor_cursor_style.dart';
import '../editor_layer.dart';

export '../editor_cursor_style.dart'
    show EditorCursorBlinking, EditorCursorStyle;

/// Paints carets.
class EditorViewCursorsLayer extends EditorLayer {
  const EditorViewCursorsLayer({
    required this.color,
    this.style = EditorCursorStyle.line,
    this.blinking = EditorCursorBlinking.blink,
    this.caretWidth = 2,
    this.overrideBlinkPhase,
  });

  /// 1:1: `editorCursor.foreground`.
  final Color color;

  final EditorCursorStyle style;
  final EditorCursorBlinking blinking;

  /// Caret width in logical pixels (`editor.cursorWidth`).
  final double caretWidth;

  /// Forces a blink phase; when null the host's phase is used.
  ///
  /// Exposed so tests can assert "visible" and "hidden" without a ticker.
  final bool? overrideBlinkPhase;

  @override
  EditorLayerKind get kind => EditorLayerKind.viewCursors;

  @override
  String get debugName => 'viewCursors';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    if (!context.focused) return;
    if (!_isVisible(context)) return;

    final List<Range> selections = context.selections;
    if (selections.isEmpty) return;

    // Secondary carets first so the primary wins where they overlap.
    for (int i = selections.length - 1; i >= 0; i--) {
      final Range selection = selections[i];
      if (!selection.isEmptyRange())
        continue; // non-empty selections have no caret
      _paintCaret(context, selection);
    }
  }

  bool _isVisible(EditorLayerContext context) {
    final bool? override = overrideBlinkPhase;
    if (override != null) return override;
    if (blinking == EditorCursorBlinking.hidden) return false;
    return blinking == EditorCursorBlinking.solid || _blinkPhase;
  }

  /// The blink phase; the host sets this once per frame.
  ///
  /// A plain field keeps the layer `const`-constructible while still allowing a
  /// ticker to drive it.
  static bool _blinkPhase = true;

  /// 1:1: the blink state the ticker computes (`on` during the visible half).
  static void setBlinkPhase(bool visible) => _blinkPhase = visible;

  void _paintCaret(EditorLayerContext context, Range selection) {
    final EditorLayerGeometry g = context.geometry;
    final int line = selection.startLineNumber;
    if (!g.isLineVisible(line)) return;

    final double left = g.columnLeft(selection.startColumn);
    final double top = g.lineTop(line);

    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (style) {
      case EditorCursorStyle.line:
        context.canvas.drawRect(
          Rect.fromLTWH(left, top, caretWidth, g.lineHeight),
          paint,
        );
      case EditorCursorStyle.lineThin:
        context.canvas.drawRect(
          Rect.fromLTWH(left, top, caretWidth / 2, g.lineHeight),
          paint,
        );
      case EditorCursorStyle.underline:
        context.canvas.drawRect(
          Rect.fromLTWH(
            left,
            top + g.lineHeight - caretWidth,
            g.charWidth,
            caretWidth,
          ),
          paint,
        );
      case EditorCursorStyle.underlineThin:
        context.canvas.drawRect(
          Rect.fromLTWH(
            left,
            top + g.lineHeight - caretWidth / 2,
            g.charWidth,
            caretWidth / 2,
          ),
          paint,
        );
      case EditorCursorStyle.block:
        context.canvas.drawRect(
          Rect.fromLTWH(left, top, g.charWidth, g.lineHeight),
          paint,
        );
      case EditorCursorStyle.blockOutline:
        final Paint stroke = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1;
        context.canvas.drawRect(
          Rect.fromLTWH(left, top, g.charWidth, g.lineHeight),
          stroke,
        );
    }
  }
}
