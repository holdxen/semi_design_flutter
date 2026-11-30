import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

RenderMonacoEditor _ro(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderMonacoEditor>().first;

String _longText(int lines) =>
    List<String>.generate(lines, (int i) => 'line ${i + 1}').join('\n');

Future<Offset> _pump(WidgetTester tester, MonacoEditorController c) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 420,
          height: 240,
          child: MonacoEditor(controller: c),
        ),
      ),
    ),
  );
  await tester.pump();
  return tester.getTopLeft(find.byType(MonacoEditor));
}

void main() {
  testWidgets('vertical scrollbar thumb tracks the viewport', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: _longText(300),
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pump(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    expect(ro.scrollbarWidth, greaterThan(0));
    final Rect? atTop = ro.verticalScrollbarThumbRect;
    expect(atTop, isNotNull);

    ro.scroll.scrollToY(ro.scroll.maxScrollY);
    await tester.pump();
    final Rect atBottom = ro.verticalScrollbarThumbRect!;
    expect(atBottom.top, greaterThan(atTop!.top));
    expect(
      atBottom.bottom,
      closeTo(ro.size.height - ro.horizontalScrollbarHeight, 1),
    );
    c.dispose();
  });

  testWidgets(
    'clicking / dragging the vertical scrollbar scrolls, caret stays',
    (tester) async {
      final MonacoEditorController c = MonacoEditorController(
        text: _longText(300),
        options: const MonacoEditorOptions(cursorBlinking: false),
      );
      final Offset origin = await _pump(tester, c);
      final RenderMonacoEditor ro = _ro(tester);
      final double x = origin.dx + ro.verticalScrollbarThumbRect!.center.dx;

      // Clicking the track (outside the thumb) jumps the viewport.
      await tester.tapAt(Offset(x, origin.dy + ro.size.height * 0.7));
      await tester.pump(const Duration(milliseconds: 400));
      expect(ro.scroll.offset.dy, greaterThan(0));
      expect(c.selection.active.lineNumber, 1);

      // Dragging the thumb scrolls further without moving the caret.
      final Rect thumb = ro.verticalScrollbarThumbRect!;
      final double before = ro.scroll.offset.dy;
      final TestGesture g = await tester.startGesture(
        Offset(x, origin.dy + thumb.center.dy),
      );
      await tester.pump();
      await g.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(ro.scroll.offset.dy, greaterThan(before));
      expect(c.selection.active.lineNumber, 1);
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      c.dispose();
    },
  );

  testWidgets('horizontal scrollbar drags long lines', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'x' * 600,
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    final Offset origin = await _pump(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    final Rect thumb = ro.horizontalScrollbarThumbRect!;
    expect(ro.scroll.maxScrollX, greaterThan(0));

    final double y = origin.dy + thumb.center.dy;
    final TestGesture g = await tester.startGesture(
      Offset(origin.dx + thumb.center.dx, y),
    );
    await tester.pump();
    await g.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(ro.scroll.offset.dx, greaterThan(0));
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('scrollbars only appear when the content overflows', (
    tester,
  ) async {
    final MonacoEditorController c = MonacoEditorController(
      text: 'short',
      options: const MonacoEditorOptions(cursorBlinking: false),
    );
    await _pump(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    expect(ro.verticalScrollbarThumbRect, isNull);
    expect(ro.horizontalScrollbarThumbRect, isNull);
    c.dispose();
  });
}
