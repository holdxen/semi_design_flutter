import 'dart:ui' show Canvas, Paint, PaintingStyle, Rect, Size;

import 'package:flutter/painting.dart' show Color, TextStyle;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

class _RectRecorder implements Canvas {
  final List<String> rects = <String>[];

  @override
  void drawRect(Rect rect, Paint paint) {
    final String style = paint.style == PaintingStyle.stroke
        ? 'stroke'
        : 'fill';
    rects.add(
      '${rect.left.toStringAsFixed(0)},${rect.top.toStringAsFixed(0)},'
      '${rect.width.toStringAsFixed(0)},${rect.height.toStringAsFixed(0)},$style',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  const EditorLineMetrics metrics = EditorLineMetrics(
    fontSize: 16,
    lineHeight: 20,
    charWidth: 8,
    letterSpacing: 0,
  );

  EditorGutterPainter painter({
    bool highlight = true,
    Color? border = const Color(0xFFAA0000),
    Color fill = const Color(0x11223344),
  }) {
    final Document document = Document.create('a\nb\nc');
    addTearDown(document.dispose);
    return EditorGutterPainter(
      document: document,
      metrics: metrics,
      scrollTop: 0,
      padding: 8,
      color: const Color(0xFF000000),
      textStyle: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
      activeLineNumber: 2,
      activeColor: const Color(0xFF000000),
      showLineHighlight: highlight,
      highlightColor: fill,
      highlightBorder: border,
    );
  }

  test('gutter highlight paints the active line background and border', () {
    final _RectRecorder canvas = _RectRecorder();
    painter().paint(canvas, const Size(80, 100));

    expect(canvas.rects, contains('0,20,80,20,fill'));
    expect(canvas.rects, contains('1,21,78,18,stroke'));
  });

  test('gutter highlight is absent when the mode is line or none', () {
    final _RectRecorder canvas = _RectRecorder();
    painter(highlight: false).paint(canvas, const Size(80, 100));

    expect(canvas.rects, isEmpty);
  });

  test('gutter highlight skips a transparent fill but keeps the border', () {
    final _RectRecorder canvas = _RectRecorder();
    painter(fill: const Color(0x00000000)).paint(canvas, const Size(80, 100));

    expect(canvas.rects, <String>['1,21,78,18,stroke']);
  });
}
