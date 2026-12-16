// Painter for [EditorDecoration]s.
//
// Painted in [EditorLayerKind.contentDecorations]: after the current line,
// selections and indent guides, before the glyphs. That order is Monaco's
// `contentViewOverlays` order and it is why diff highlights tint the text
// background instead of covering the characters.

import 'dart:math' as math;
import 'dart:ui' show Canvas, Color, Offset;

import 'package:flutter/painting.dart' show Paint, PaintingStyle, Rect;

import '../../textbuffer/range.dart';
import '../editor_decoration.dart';
import '../editor_layer.dart';
import '../view_model.dart';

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
    final ViewModel? viewModel = context.viewModel;
    if (viewModel != null) {
      _paintViewAware(context, viewModel);
      return;
    }

    final EditorLayerGeometry g = context.geometry;
    final Paint fill = Paint()..style = PaintingStyle.fill;

    // Line highlights and spacers first; inline ranges sit on top of them.
    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind == EditorDecorationKind.inline ||
          decoration.kind == EditorDecorationKind.underline ||
          decoration.kind == EditorDecorationKind.bracketMatch) {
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

    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind != EditorDecorationKind.bracketMatch) continue;
      for (
        int line = decoration.range.startLineNumber;
        line <= decoration.range.endLineNumber;
        line++
      ) {
        if (!g.isLineVisible(line)) continue;
        final int lineMax = context.document.getLineMaxColumn(line);
        final int start = line == decoration.range.startLineNumber
            ? decoration.range.startColumn
            : 1;
        final int end = line == decoration.range.endLineNumber
            ? decoration.range.endColumn
            : lineMax;
        if (end <= start) continue;
        final double left = g.columnLeft(start, lineNumber: line);
        final double right = g.columnLeft(end, lineNumber: line);
        final Rect rect = Rect.fromLTRB(
          left,
          g.lineTop(line),
          right,
          g.lineTop(line) + g.lineHeight,
        );
        _paintBracketMatch(context.canvas, rect, decoration);
      }
    }
  }

  /// View-line aware path used once folds/wrapping are active. The model-line
  /// loop above assumes one model line == one row.
  void _paintViewAware(EditorLayerContext context, ViewModel viewModel) {
    final EditorLayerGeometry g = context.geometry;
    final Paint fill = Paint()..style = PaintingStyle.fill;

    for (final EditorDecoration decoration in decorations) {
      if (decoration.kind == EditorDecorationKind.inline ||
          decoration.kind == EditorDecorationKind.underline ||
          decoration.kind == EditorDecorationKind.bracketMatch) {
        continue;
      }
      for (int viewLine = 1; viewLine <= viewModel.viewLineCount; viewLine++) {
        final int modelLine = viewModel.getLine(viewLine).modelLineNumber;
        if (modelLine < decoration.range.startLineNumber ||
            modelLine > decoration.range.endLineNumber) {
          continue;
        }
        if (!g.isLineVisible(viewLine)) continue;
        final Rect rect = Rect.fromLTWH(
          0,
          g.lineTop(viewLine),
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
      if (decoration.kind != EditorDecorationKind.inline &&
          decoration.kind != EditorDecorationKind.underline &&
          decoration.kind != EditorDecorationKind.bracketMatch) {
        continue;
      }
      final int startView = viewModel.modelToViewLine(
        decoration.range.startLineNumber,
        decoration.range.startColumn,
      );
      final int endView = viewModel.modelToViewLine(
        decoration.range.endLineNumber,
        decoration.range.endColumn,
      );
      for (int viewLine = startView; viewLine <= endView; viewLine++) {
        if (!g.isLineVisible(viewLine)) continue;
        final ({double left, double right})? segment = _segmentForRange(
          decoration.range,
          viewModel,
          g,
          viewLine,
        );
        if (segment == null) continue;
        if (decoration.kind == EditorDecorationKind.inline) {
          fill.color = decoration.color;
          context.canvas.drawRect(
            Rect.fromLTWH(
              segment.left,
              g.lineTop(viewLine),
              segment.right - segment.left,
              g.lineHeight,
            ),
            fill,
          );
        } else if (decoration.kind == EditorDecorationKind.underline) {
          final Paint stroke = Paint()
            ..color = decoration.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5;
          final double y = g.lineTop(viewLine) + g.lineHeight - 1.5;
          context.canvas.drawLine(
            Offset(segment.left, y),
            Offset(segment.right, y),
            stroke,
          );
        } else {
          final Rect rect = Rect.fromLTWH(
            segment.left,
            g.lineTop(viewLine),
            segment.right - segment.left,
            g.lineHeight,
          );
          _paintBracketMatch(context.canvas, rect, decoration);
        }
      }
    }
  }

  void _paintBracketMatch(
    Canvas canvas,
    Rect rect,
    EditorDecoration decoration,
  ) {
    final Paint fill = Paint()
      ..color = decoration.color
      ..style = PaintingStyle.fill;
    canvas.drawRect(rect, fill);
    final Color? border = decoration.borderColor;
    if (border != null) {
      final Paint stroke = Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRect(rect.deflate(0.5), stroke);
    }
  }

  ({double left, double right})? _segmentForRange(
    Range range,
    ViewModel viewModel,
    EditorLayerGeometry g,
    int viewLine,
  ) {
    final ViewLine line = viewModel.getLine(viewLine);
    final int modelLine = line.modelLineNumber;
    final int segmentStart = line.startColumn;
    final int segmentEndCursor = line.endColumn + 1;
    int start;
    int end;
    if (modelLine == range.startLineNumber &&
        modelLine == range.endLineNumber) {
      start = math.max(range.startColumn, segmentStart);
      end = math.min(range.endColumn, segmentEndCursor);
    } else if (modelLine == range.startLineNumber) {
      start = math.max(range.startColumn, segmentStart);
      end = segmentEndCursor;
    } else if (modelLine == range.endLineNumber) {
      start = segmentStart;
      end = math.min(range.endColumn, segmentEndCursor);
    } else if (modelLine > range.startLineNumber &&
        modelLine < range.endLineNumber) {
      start = segmentStart;
      end = segmentEndCursor;
    } else {
      return null;
    }
    if (end <= start) return null;
    final int viewStart = start - segmentStart + 1;
    final int viewEnd = end - segmentStart + 1;
    return (
      left: g.columnLeft(viewStart, lineNumber: viewLine),
      right: g.columnLeft(viewEnd, lineNumber: viewLine),
    );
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
