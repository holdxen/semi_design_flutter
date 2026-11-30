import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/monaco_flutter/src/render/text_measurement.dart';

const TextStyle _style = TextStyle(fontSize: 16);

double _widthOf(String text, TextStyle style) {
  final TextPainter tp = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final double w = tp.width;
  tp.dispose();
  return w;
}

void main() {
  test('tabs expand to the next tab stop and map columns to shaped x', () {
    final TextMeasurementCache cache = TextMeasurementCache(
      style: _style,
      tabSize: 4,
    );
    final LineTextMetrics m = cache.metricsFor(1, 'a\tb');
    expect(m.expanded, 'a   b');
    expect(m.xForColumn(1), 0);
    expect(m.xForColumn(2), closeTo(_widthOf('a', _style), 0.01));
    // Column 3 is the `b` (after a 3-space tab expansion on column 1).
    expect(m.xForColumn(3), closeTo(_widthOf('a   ', _style), 0.01));
    expect(m.xForColumn(4), closeTo(_widthOf('a   b', _style), 0.01));
  });

  test('columnForX is the inverse of xForColumn for monospace text', () {
    final TextMeasurementCache cache = TextMeasurementCache(
      style: _style,
      tabSize: 4,
    );
    const String text = 'let values = [1, 2];';
    for (int col = 1; col <= text.length + 1; col++) {
      expect(
        cache.columnForX(1, text, cache.xForColumn(1, text, col)),
        col,
        reason: 'column $col',
      );
    }
  });

  test('wide characters and surrogate pairs use the shaped advance', () {
    final TextMeasurementCache cache = TextMeasurementCache(
      style: _style,
      tabSize: 4,
    );
    final LineTextMetrics wide = cache.metricsFor(2, '中a');
    expect(wide.xForColumn(2), closeTo(_widthOf('中', _style), 0.01));
    expect(wide.xForColumn(3), closeTo(_widthOf('中a', _style), 0.01));

    final LineTextMetrics emoji = cache.metricsFor(3, '😀a');
    expect(emoji.xForColumn(3), closeTo(_widthOf('😀', _style), 0.01));
    expect(cache.columnForX(3, '😀a', emoji.xForColumn(3)), 3);
  });

  test('cache is cleared when style or tabSize changes', () {
    final TextMeasurementCache cache = TextMeasurementCache(
      style: _style,
      tabSize: 4,
    );
    final LineTextMetrics first = cache.metricsFor(1, '\tx');
    cache.ensure(const TextStyle(fontSize: 20), 4);
    final LineTextMetrics second = cache.metricsFor(1, '\tx');
    expect(identical(first, second), isFalse);
    expect(second.expanded, first.expanded);
    cache.dispose();
  });

  testWidgets('caret and hit testing respect tab expansion', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: '\tx',
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        tabSize: 4,
        padding: 0,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 120,
            child: MonacoEditor(controller: c),
          ),
        ),
      ),
    );
    await tester.pump();

    final RenderMonacoEditor ro = tester.allRenderObjects
        .whereType<RenderMonacoEditor>()
        .first;
    final double textLeft = ro
        .getOffsetForPosition(const MonacoPosition(1, 1))
        .dx;
    // Column 2 is the offset right after the tab (`x` starts there).
    final Offset afterTab = ro.getOffsetForPosition(const MonacoPosition(1, 2));
    expect(
      afterTab.dx - textLeft,
      closeTo(_widthOf('    ', c.options.textStyle), 0.5),
    );
    expect(
      ro.getPositionForOffset(Offset(afterTab.dx + 1, afterTab.dy + 2)).column,
      2,
    );
    // Column 3 is after the `x` glyph.
    final Offset afterX = ro.getOffsetForPosition(const MonacoPosition(1, 3));
    expect(
      afterX.dx - textLeft,
      closeTo(_widthOf('    x', c.options.textStyle), 0.5),
    );
    c.dispose();
  });
}
