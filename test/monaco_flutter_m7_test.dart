import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  group('Performance caches', () {
    test('widestLineLength updates after content change', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nbbb');
      expect(c.widestLineLength, 3);
      c.setText('a\nbbbbb');
      expect(c.widestLineLength, 5);
      c.dispose();
    });

    test('visibleLines cache invalidates on content/fold change', () {
      final MonacoEditorController c = MonacoEditorController(
        text: List<String>.generate(10, (int i) => 'l$i').join('\n'),
      );
      final List<int> a = c.visibleLines;
      expect(identical(a, c.visibleLines), isTrue);

      c.setText(List<String>.generate(5, (int i) => 'l$i').join('\n'));
      final List<int> b = c.visibleLines;
      expect(identical(a, b), isFalse);
      expect(b.length, 5);
      c.dispose();
    });
  });

  group('Touch selection', () {
    testWidgets('long press selects the word under the pointer',
        (WidgetTester tester) async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'hello world');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 240,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      final RenderMonacoEditor ro =
          tester.allRenderObjects.whereType<RenderMonacoEditor>().first;
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditor));
      final double pad = c.options.padding;
      final double gx = pad + ro.gutterWidth;
      final Offset wordPos = origin +
          Offset(gx + ro.charWidth * 6 + 2, pad + ro.lineHeight * 0.5);

      await tester.longPressAt(wordPos);
      await tester.pump(const Duration(milliseconds: 600));

      expect(c.selectedText, 'world');
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 600));
      c.dispose();
    });

    testWidgets('selection handles paint safely',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'hello world',
        options: const MonacoEditorOptions(
          fontSize: 14,
          showSelectionHandles: true,
        ),
      );
      c.setSelection(const MonacoSelection(
        MonacoPosition(1, 1),
        MonacoPosition(1, 6),
      ));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            height: 240,
            child: MonacoEditor(controller: c),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });

  group('Performance benchmark', () {
    test('100k-line visible line viewport math is fast', () {
      final Stopwatch sw = Stopwatch()..start();
      for (int i = 0; i < 10000; i++) {
        final VisibleLineRange r = ViewportMath.visibleLineRange(
          scrollOffset: (i * 7) % 100000.0,
          viewportHeight: 600,
          lineHeight: 18,
          padding: 4,
          lineCount: 100000,
        );
        expect(r.firstLine, greaterThanOrEqualTo(1));
      }
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(2000),
          reason: 'viewport math should be O(1): ${sw.elapsedMilliseconds}ms');
    });

    test('100k-line visibleLines is cached after first computation', () {
      final String text =
          List<String>.generate(100000, (int i) => 'line $i').join('\n');
      final MonacoEditorController c = MonacoEditorController(text: text);
      expect(c.lineCount, 100000);

      final Stopwatch first = Stopwatch()..start();
      final List<int> a = c.visibleLines;
      first.stop();
      expect(a.length, 100000);

      final Stopwatch cached = Stopwatch()..start();
      for (int i = 0; i < 1000; i++) {
        c.visibleLines;
      }
      cached.stop();
      expect(cached.elapsedMicroseconds, lessThan(first.elapsedMicroseconds + 1));
      expect(identical(a, c.visibleLines), isTrue);
      c.dispose();
    });

    test('ScrollInertia decays and stops', () {
      final ScrollInertia inertia = ScrollInertia(velocity: 1000);
      double total = 0;
      int steps = 0;
      while (!inertia.done && steps < 2000) {
        total += inertia.advance(1 / 60);
        steps++;
      }
      expect(total, greaterThan(0));
      expect(inertia.done, isTrue);
      expect(steps, lessThan(2000));
    });
  });
}