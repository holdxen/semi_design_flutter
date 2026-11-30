import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../controller/monaco_editor_controller.dart';

/// Paints the visible slice of the editor.
///
/// M0 paints only the lines intersecting `[scrollOffset, scrollOffset+height)`
/// (light-weight virtualization by line). M1 moves this into a dedicated
/// `RenderMonacoEditor` with a line layout cache.
class MonacoEditorPainter extends CustomPainter {
  MonacoEditorPainter({
    required this.controller,
    required this.scrollOffset,
    required this.viewportSize,
    required this.charWidth,
    required this.gutterWidth,
    required this.lineHeight,
    required this.padding,
  });

  final MonacoEditorController controller;
  final double scrollOffset;
  final Size viewportSize;
  final double charWidth;
  final double gutterWidth;
  final double lineHeight;
  final double padding;

  @override
  void paint(Canvas canvas, Size size) {
    final MonacoEditorController c = controller;
    final Color background = c.theme.background;

    // Background.
    canvas.drawRect(Offset.zero & size, Paint()..color = background);

    final double contentTop = padding;
    final int lineCount = c.lineCount;
    final int firstLine =
        math.max(1, ((scrollOffset - contentTop) / lineHeight).floor() + 1);
    final int lastLine = math.min(
      lineCount,
      ((scrollOffset + viewportSize.height - contentTop) / lineHeight)
              .ceil() +
          1,
    );

    final TextStyle textStyle = c.options.textStyle
        .copyWith(color: c.theme.foreground);
    final TextStyle gutterStyle = c.options.textStyle.copyWith(
      color: c.theme.lineNumberForeground,
      fontSize: c.options.fontSize * 0.85,
    );

    // Gutter background + separator.
    if (c.options.showLineNumbers && gutterWidth > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, padding + gutterWidth, size.height),
        Paint()..color = c.theme.gutterBackground,
      );
      canvas.drawLine(
        Offset(padding + gutterWidth, 0),
        Offset(padding + gutterWidth, size.height),
        Paint()
          ..color = c.theme.lineNumberForeground.withValues(alpha: 0.25)
          ..strokeWidth = 1,
      );
    }

    // Active line highlight.
    final int activeLine = c.selection.active.lineNumber;
    if (activeLine >= firstLine && activeLine <= lastLine) {
      final double y = contentTop + (activeLine - 1) * lineHeight - scrollOffset;
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, lineHeight),
        Paint()..color = c.theme.activeLine,
      );
    }

    // Selection highlight (single contiguous range).
    _paintSelection(canvas, firstLine, lastLine, contentTop);

    // Text + line numbers.
    for (int line = firstLine; line <= lastLine; line++) {
      final double y = contentTop + (line - 1) * lineHeight - scrollOffset;
      final String content = c.lineAt(line);

      if (c.options.showLineNumbers) {
        final TextPainter number = TextPainter(
          text: TextSpan(text: '$line', style: gutterStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        number.paint(
          canvas,
          Offset(padding + gutterWidth - number.width - 6,
              y + (lineHeight - number.height) / 2),
        );
        number.dispose();
      }

      if (content.isNotEmpty) {
        final TextPainter tp = TextPainter(
          text: TextSpan(text: content, style: textStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        tp.paint(canvas, Offset(padding + gutterWidth, y));
        tp.dispose();
      }
    }

    // Cursor (static in M0).
    final MonacoPosition active = c.selection.active;
    if (active.lineNumber >= firstLine && active.lineNumber <= lastLine) {
      final double y =
          contentTop + (active.lineNumber - 1) * lineHeight - scrollOffset;
      final double x = padding +
          gutterWidth +
          (active.column - 1) * charWidth;
      canvas.drawRect(
        Rect.fromLTWH(x, y, 1.5, lineHeight),
        Paint()..color = c.theme.cursor,
      );
    }
  }

  void _paintSelection(
      Canvas canvas, int firstLine, int lastLine, double contentTop) {
    final MonacoSelection sel = controller.selection;
    if (sel.isEmpty) return;

    final MonacoPosition start = _before(sel.anchor, sel.active)
        ? sel.anchor
        : sel.active;
    final MonacoPosition end =
        _before(sel.anchor, sel.active) ? sel.active : sel.anchor;

    final Paint paint = Paint()..color = controller.theme.selection;
    for (int line = math.max(firstLine, start.lineNumber);
        line <= math.min(lastLine, end.lineNumber);
        line++) {
      final int fromCol = line == start.lineNumber ? start.column : 1;
      final int toCol =
          line == end.lineNumber ? end.column : controller.lineLength(line) + 1;
      if (toCol <= fromCol) continue;
      final double y = contentTop + (line - 1) * lineHeight - scrollOffset;
      final double x1 = padding + gutterWidth + (fromCol - 1) * charWidth;
      final double x2 = padding + gutterWidth + (toCol - 1) * charWidth;
      canvas.drawRect(
        Rect.fromLTRB(x1, y, x2, y + lineHeight),
        paint,
      );
    }
  }

  bool _before(MonacoPosition a, MonacoPosition b) =>
      a.lineNumber < b.lineNumber ||
      (a.lineNumber == b.lineNumber && a.column < b.column);

  @override
  bool shouldRepaint(covariant MonacoEditorPainter old) {
    return old.controller != controller ||
        old.scrollOffset != scrollOffset ||
        old.viewportSize != viewportSize ||
        old.charWidth != charWidth ||
        old.gutterWidth != gutterWidth ||
        old.lineHeight != lineHeight ||
        old.padding != padding;
  }
}
