import 'dart:ui' show PaintingStyle;

import 'package:flutter/rendering.dart' show Paint, Radius, Rect, RRect;

import '../../controller/monaco_editor_controller.dart';
import '../../controller/monaco_editor_options.dart';
import '../text_measurement.dart';
import 'layer.dart';

/// Paints all selection ranges (primary + secondary cursors), optionally
/// rounded like Monaco.
class SelectionLayer extends MonacoLayer {
  const SelectionLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    for (final MonacoSelection sel in ctx.controller.selections) {
      _paintOne(ctx, sel);
    }
  }

  void _paintOne(MonacoPaintContext ctx, MonacoSelection sel) {
    if (sel.isEmpty) return;

    final bool forward = _before(sel.anchor, sel.active);
    final MonacoPosition start = forward ? sel.anchor : sel.active;
    final MonacoPosition end = forward ? sel.active : sel.anchor;

    final Paint paint = Paint()..color = ctx.theme.selection;
    for (final int line in ctx.visibleLines) {
      if (line < start.lineNumber || line > end.lineNumber) continue;
      final int fromCol = line == start.lineNumber ? start.column : 1;
      final int toCol = line == end.lineNumber
          ? end.column
          : ctx.controller.lineLength(line) + 1;
      if (toCol <= fromCol) continue;
      final double y = ctx.lineTop(line);
      final double x1 = ctx.xForColumn(line, fromCol);
      final double x2 = ctx.xForColumn(line, toCol);
      final Rect r = Rect.fromLTRB(x1, y, x2, y + ctx.lineHeight);
      if (ctx.options.roundedSelection) {
        ctx.canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(2)),
          paint,
        );
      } else {
        ctx.canvas.drawRect(r, paint);
      }
    }
  }

  static bool _before(MonacoPosition a, MonacoPosition b) =>
      a.lineNumber < b.lineNumber ||
      (a.lineNumber == b.lineNumber && a.column < b.column);
}

/// Paints a caret for every selection (respects the blink phase and the
/// Monaco `cursorStyle` / `cursorWidth` options).
class CursorLayer extends MonacoLayer {
  const CursorLayer();

  /// Geometry of the caret for [style]; shared with the smooth-caret animator.
  static Rect caretRect({
    required MonacoCursorStyle style,
    required double x,
    required double y,
    required double lineHeight,
    required double advance,
    required double cursorWidth,
  }) {
    final double charAdvance = advance > 0.5 ? advance : 1.5;
    final double width = cursorWidth > 0 ? cursorWidth : 1.5;
    switch (style) {
      case MonacoCursorStyle.line:
        return Rect.fromLTWH(x, y, width, lineHeight);
      case MonacoCursorStyle.lineThin:
        return Rect.fromLTWH(
            x, y, cursorWidth > 0 ? cursorWidth : 1, lineHeight);
      case MonacoCursorStyle.block:
      case MonacoCursorStyle.blockOutline:
        return Rect.fromLTWH(x, y, charAdvance, lineHeight);
      case MonacoCursorStyle.underline:
        return Rect.fromLTWH(
            x, y + lineHeight - 2, cursorWidth > 0 ? cursorWidth : charAdvance, 2);
      case MonacoCursorStyle.underlineThin:
        return Rect.fromLTWH(
            x, y + lineHeight - 1, cursorWidth > 0 ? cursorWidth : charAdvance, 1);
    }
  }

  static double advanceAt(MonacoPaintContext ctx, MonacoPosition position) {
    final LineTextMetrics m = ctx.lineMetrics(position.lineNumber);
    final double a =
        m.xForColumn(position.column + 1) - m.xForColumn(position.column);
    return a > 0.5 ? a : ctx.charWidth;
  }

  static void paintCaret(
      MonacoPaintContext ctx, Rect rect, MonacoCursorStyle style) {
    final Paint paint = Paint();
    if (style == MonacoCursorStyle.blockOutline) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ctx.theme.cursor;
    } else if (style == MonacoCursorStyle.block) {
      // Monaco inverts the glyph under a block caret; a translucent fill keeps
      // the character readable in this renderer.
      paint.color = ctx.theme.cursor.withValues(alpha: 0.55);
    } else {
      paint.color = ctx.theme.cursor;
    }
    ctx.canvas.drawRect(rect, paint);
  }

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.cursorVisible) return;
    final List<MonacoSelection> selections = ctx.controller.selections;
    final MonacoCursorStyle style = ctx.options.cursorStyle;
    for (int i = 0; i < selections.length; i++) {
      final MonacoPosition active = selections[i].active;
      if (!ctx.isVisible(active.lineNumber)) continue;
      final Rect? animated = i == 0 ? ctx.animatedCaretRect : null;
      if (animated != null) {
        paintCaret(ctx, animated, style);
        continue;
      }
      final double x = ctx.xForColumn(active.lineNumber, active.column);
      final double y = ctx.lineTop(active.lineNumber);
      final Rect rect = caretRect(
        style: style,
        x: x,
        y: y,
        lineHeight: ctx.lineHeight,
        advance: advanceAt(ctx, active),
        cursorWidth: ctx.options.cursorWidth,
      );
      paintCaret(ctx, rect, style);
    }
  }
}
