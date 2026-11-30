import 'package:flutter/rendering.dart' show Paint, Radius, Rect, RRect;

import '../../controller/monaco_editor_controller.dart';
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
      final double x1 = ctx.textLeft + (fromCol - 1) * ctx.charWidth;
      final double x2 = ctx.textLeft + (toCol - 1) * ctx.charWidth;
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

/// Paints a caret for every selection (respects the blink phase).
class CursorLayer extends MonacoLayer {
  const CursorLayer();

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.cursorVisible) return;
    final Paint paint = Paint()..color = ctx.theme.cursor;
    final List<MonacoSelection> selections = ctx.controller.selections;
    for (int i = 0; i < selections.length; i++) {
      final MonacoPosition active = selections[i].active;
      if (!ctx.isVisible(active.lineNumber)) continue;
      final Rect? animated = i == 0 ? ctx.animatedCaretRect : null;
      if (animated != null) {
        ctx.canvas.drawRect(animated, paint);
        continue;
      }
      final double y = ctx.lineTop(active.lineNumber);
      final double x = ctx.textLeft + (active.column - 1) * ctx.charWidth;
      ctx.canvas.drawRect(Rect.fromLTWH(x, y, 1.5, ctx.lineHeight), paint);
    }
  }
}
