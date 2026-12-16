// Painter for [EditorDecoration]s.
//
// Painted in [EditorLayerKind.contentDecorations]: after the current line,
// selections and indent guides, before the glyphs. That order is Monaco's
// `contentViewOverlays` order and it is why diff highlights tint the text
// background instead of covering the characters.

import 'dart:ui' show Canvas, Color, Offset;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

import '../editor_decoration.dart';
import '../editor_layer.dart';

class EditorContentDecorationsLayer extends EditorLayer {
  const EditorContentDecorationsLayer({required this.decorations});

  final List<EditorDecoration> decorations;

  @override
  EditorLayerKind get kind => EditorLayerKind.contentDecorations;

  @override
  String get debugName => 'contentDecorations';

  @override
  void paint(EditorLayerContext context) {
    if (decorations.isEmpty) return;

    final EditorLayerGeometry g = context.geometry;
    final Paint fill = Paint()..style = PaintingStyle.fill;

    // Line highlights and spacers first; inline ranges sit on top of them.
    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind == EditorDecorationKind.inline ||
          decoration.kind == EditorDecorationKind.underline) {
        continue;
      }
      for (
        int line = decoration.range.startLineNumber;
        line <= decoration.range.endLineNumber;
        line++
      ) {
        if (!g.isLineVisible(line)) continue;
        final Rect rect = Rect.fromLTWH(
          0,
          g.lineTop(line),
          g.viewport.width,
          g.lineHeight,
        );
        if (decoration.kind == EditorDecorationKind.spacer) {
          _paintSpacer(context.canvas, rect, decoration.color, g.lineHeight);
        } else {
          fill.color = decoration.color;
          context.canvas.drawRect(rect, fill);
        }
      }
    }

    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind != EditorDecorationKind.inline) continue;
      fill.color = decoration.color;
      _paintInline(context, decoration, fill, g);
    }

    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind != EditorDecorationKind.underline) continue;
      _paintUnderline(context, decoration, g);
    }
  }

  void _paintUnderline(
    EditorLayerContext context,
    EditorDecoration decoration,
    EditorLayerGeometry g,
  ) {
    final Paint stroke = Paint()
      ..color = decoration.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final int startLine = decoration.range.startLineNumber;
    final int endLine = decoration.range.endLineNumber;
    for (int line = startLine; line <= endLine; line++) {
      if (!g.isLineVisible(line)) continue;
      final int lineMax = context.document.getLineMaxColumn(line);
      final int start = line == startLine ? decoration.range.startColumn : 1;
      final int end = line == endLine ? decoration.range.endColumn : lineMax;
      if (end <= start) continue;
      final double left = g.columnLeft(start, lineNumber: line);
      final double right = g.columnLeft(end, lineNumber: line);
      if (right <= left) continue;
      final double y = g.lineTop(line) + g.lineHeight - 1.5;
      context.canvas.drawLine(Offset(left, y), Offset(right, y), stroke);
    }
  }

  void _paintInline(
    EditorLayerContext context,
    EditorDecoration decoration,
    Paint paint,
    EditorLayerGeometry g,
  ) {
    final int startLine = decoration.range.startLineNumber;
    final int endLine = decoration.range.endLineNumber;

    for (int line = startLine; line <= endLine; line++) {
      if (!g.isLineVisible(line)) continue;
      final int lineMax = context.document.getLineMaxColumn(line);
      final int start = line == startLine ? decoration.range.startColumn : 1;
      final int end = line == endLine ? decoration.range.endColumn : lineMax;
      if (end <= start) continue;

      final double left = g.columnLeft(start, lineNumber: line);
      final double right = g.columnLeft(end, lineNumber: line);
      if (right <= left) continue;

      context.canvas.drawRect(
        Rect.fromLTWH(left, g.lineTop(line), right - left, g.lineHeight),
        paint,
      );
    }
  }

  /// Monaco's `diffEditor.diagonalFill`: a hatched strip for an alignment row
  /// that has no line on one side.
  void _paintSpacer(Canvas canvas, Rect rect, Color color, double cell) {
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    canvas.save();
    canvas.clipRect(rect);
    const double step = 6;
    for (double x = rect.left - rect.height; x < rect.right; x += step) {
      canvas.drawLine(
        Offset(x, rect.top),
        Offset(x + rect.height, rect.bottom),
        stroke,
      );
    }
    canvas.restore();
  }
}
