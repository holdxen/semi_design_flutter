import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

String _numberedLines(int count) =>
    List<String>.generate(count, (int i) => 'line ${i + 1}').join('\n');

void main() {
  group('ViewportMath.visibleLineRange', () {
    test('top of document shows a buffered window', () {
      final VisibleLineRange r = ViewportMath.visibleLineRange(
        scrollOffset: 0,
        viewportHeight: 100,
        lineHeight: 20,
        padding: 0,
        lineCount: 100,
      );
      expect(r.firstLine, 1);
      expect(r.lastLine, 6); // lines 1..5 fill 100px, +1 buffer
      expect(r.count, 6);
    });

    test('scrolled window excludes earlier lines', () {
      final VisibleLineRange r = ViewportMath.visibleLineRange(
        scrollOffset: 200,
        viewportHeight: 100,
        lineHeight: 20,
        padding: 0,
        lineCount: 100,
      );
      expect(r.firstLine, 11);
      expect(r.lastLine, 16);
    });

    test('clamps to document end and empty documents', () {
      final VisibleLineRange end = ViewportMath.visibleLineRange(
        scrollOffset: 120,
        viewportHeight: 100,
        lineHeight: 20,
        padding: 0,
        lineCount: 10,
      );
      expect(end.firstLine, 7);
      expect(end.lastLine, 10);

      final VisibleLineRange empty = ViewportMath.visibleLineRange(
        scrollOffset: 0,
        viewportHeight: 100,
        lineHeight: 20,
        padding: 0,
        lineCount: 0,
      );
      expect(empty.isEmpty, isTrue);
    });

    test('contentHeight includes top and bottom padding', () {
      expect(
        ViewportMath.contentHeight(lineCount: 10, lineHeight: 20, padding: 4),
        208,
      );
    });
  });

  group('LineLayoutCache', () {
    const TextStyle style = TextStyle(fontSize: 14, fontFamily: 'monospace');

    test('lays out and caches a line painter', () {
      final LineLayoutCache cache = LineLayoutCache(style);
      final width = cache.lineWidth(1, 'hello');
      expect(width, greaterThan(0));
      expect(cache.contains(1), isTrue);
      // Same instance returned on subsequent access.
      expect(cache.painter(1, 'hello'), same(cache.painter(1, 'hello')));
      expect(cache.length, 1);
      cache.dispose();
    });

    test('invalidate / clear / ensureStyle drop cached painters', () {
      final LineLayoutCache cache = LineLayoutCache(style);
      cache.painter(1, 'a');
      cache.painter(2, 'b');
      expect(cache.length, 2);

      cache.invalidate(1);
      expect(cache.contains(1), isFalse);
      expect(cache.length, 1);

      cache.ensureStyle(const TextStyle(fontSize: 16, fontFamily: 'monospace'));
      expect(cache.length, 0);

      cache.dispose();
    });
  });

  group('ScrollBridge', () {
    test('applyMetrics clamps offset without notifying', () {
      final ScrollBridge s = ScrollBridge();
      int notified = 0;
      s.addListener(() => notified++);

      s.applyMetrics(const Size(100, 100), const Size(100, 500));
      expect(s.maxScrollY, 400);
      expect(notified, 0);
      s.dispose();
    });

    test('scrollBy clamps and notifies on movement', () {
      final ScrollBridge s = ScrollBridge();
      s.applyMetrics(const Size(100, 100), const Size(100, 500));
      int notified = 0;
      s.addListener(() => notified++);

      s.scrollBy(const Offset(0, 1000));
      expect(s.offset.dy, 400); // clamped to maxScrollY
      expect(notified, 1);

      s.scrollBy(const Offset(0, -50));
      expect(s.offset.dy, 350);
      expect(notified, 2);

      // No movement → no notification.
      s.scrollTo(const Offset(0, 350));
      expect(notified, 2);
      s.dispose();
    });
  });

  group('RenderMonacoEditor (M1)', () {
    Future<RenderMonacoEditor> pumpEditor(
      WidgetTester tester,
      MonacoEditorController controller,
    ) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 200,
            child: MonacoEditor(controller: controller),
          ),
        ),
      ));
      return tester.allRenderObjects.whereType<RenderMonacoEditor>().first;
    }

    testWidgets('virtualizes lines and hit-tests positions',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: _numberedLines(100),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      final RenderMonacoEditor ro = await pumpEditor(tester, c);

      // Only a small window of the 100 lines is laid out/painted.
      expect(ro.visibleRange.firstLine, 1);
      expect(ro.visibleRange.count, lessThan(20));

      // Hit-testing: top-left of the text area maps to (1, 1).
      final MonacoPosition p = ro.getPositionForOffset(
        Offset(c.options.padding + ro.gutterWidth, c.options.padding),
      );
      expect(p.lineNumber, 1);
      expect(p.column, 1);

      // Round-trip of the same position.
      expect(
        ro.getOffsetForPosition(const MonacoPosition(1, 1)),
        Offset(c.options.padding + ro.gutterWidth, c.options.padding),
      );

      expect(tester.takeException(), isNull);
      c.dispose();
    });

    testWidgets('scrolling drives virtualization window',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: _numberedLines(100),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      final RenderMonacoEditor ro = await pumpEditor(tester, c);

      ro.scroll.scrollBy(const Offset(0, 1000));
      await tester.pump();

      expect(ro.scroll.offset.dy, greaterThan(0));
      expect(ro.visibleRange.firstLine, greaterThan(1));

      // Clamps at max scroll.
      ro.scroll.scrollBy(const Offset(0, 999999));
      await tester.pump();
      expect(ro.scroll.offset.dy, ro.scroll.maxScrollY);

      expect(tester.takeException(), isNull);
      c.dispose();
    });

    testWidgets('minimap placeholder paints without errors',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: _numberedLines(50),
        options: const MonacoEditorOptions(fontSize: 13, showMinimap: true),
      );
      await pumpEditor(tester, c);
      expect(tester.takeException(), isNull);
      c.dispose();
    });

    testWidgets('content change repaints and re-clamps',
        (WidgetTester tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: _numberedLines(100),
        options: const MonacoEditorOptions(fontSize: 14),
      );
      final RenderMonacoEditor ro = await pumpEditor(tester, c);
      ro.scroll.scrollBy(const Offset(0, 1000));
      await tester.pump();

      c.setText('only\nthree\nlines');
      await tester.pump();

      // Scroll offset clamped into the new (smaller) content extent.
      expect(ro.scroll.offset.dy, lessThanOrEqualTo(ro.scroll.maxScrollY));
      expect(c.lineCount, 3);
      expect(tester.takeException(), isNull);
      c.dispose();
    });
  });
}
