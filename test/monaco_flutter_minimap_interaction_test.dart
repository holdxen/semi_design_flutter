import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

RenderMonacoEditor _ro(WidgetTester tester) =>
    tester.allRenderObjects.whereType<RenderMonacoEditor>().first;

String _longText(int lines) =>
    List<String>.generate(lines, (int i) => 'line ${i + 1}').join('\n');

Future<Offset> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController c, {
  double width = 400,
  double height = 240,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: MonacoEditor(controller: c),
        ),
      ),
    ),
  );
  await tester.pump();
  return tester.getTopLeft(find.byType(MonacoEditor));
}

void main() {
  testWidgets('clicking the minimap scrolls without moving the caret', (
    tester,
  ) async {
    final MonacoEditorController c = MonacoEditorController(
      text: _longText(300),
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        showMinimap: true,
      ),
    );
    final Offset topLeft = await _pumpEditor(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    expect(ro.scroll.offset.dy, 0);
    expect(ro.minimapPaintedWidth, greaterThan(0));

    final Offset point =
        topLeft + Offset(ro.size.width - 8, ro.size.height * 0.75);
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 400));

    expect(ro.scroll.offset.dy, greaterThan(0));
    expect(ro.scroll.offset.dy, lessThanOrEqualTo(ro.scroll.maxScrollY));
    expect(c.selection.active.lineNumber, 1);
    expect(c.selection.active.column, 1);
    expect(tester.takeException(), isNull);
    c.dispose();
  });

  testWidgets('dragging on the minimap keeps scrolling', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: _longText(300),
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        showMinimap: true,
      ),
    );
    final Offset topLeft = await _pumpEditor(tester, c);
    final RenderMonacoEditor ro = _ro(tester);

    final double x =
        topLeft.dx + ro.size.width - ro.scrollbarWidth - 8;
    final double startY = topLeft.dy + ro.size.height * 0.2;
    final TestGesture gesture = await tester.startGesture(Offset(x, startY));
    await tester.pump();
    final double afterDown = ro.scroll.offset.dy;

    await gesture.moveTo(Offset(x, topLeft.dy + ro.size.height * 0.8));
    await tester.pump();
    final double afterDrag = ro.scroll.offset.dy;

    expect(afterDown, greaterThan(0));
    expect(afterDrag, greaterThan(afterDown));
    expect(c.selection.active.lineNumber, 1);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 400));
    c.dispose();
  });

  testWidgets('clicking the text area still places the caret', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: _longText(50),
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        showMinimap: true,
      ),
    );
    final Offset topLeft = await _pumpEditor(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    final double y =
        topLeft.dy +
        c.options.padding +
        c.options.resolvedLineHeight * 3 +
        c.options.resolvedLineHeight / 2;
    final double x = topLeft.dx + c.options.padding + ro.gutterWidth + 20;
    await tester.tapAt(Offset(x, y));
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.selection.active.lineNumber, 4);
    c.dispose();
  });

  testWidgets('minimap slider rect tracks the scroll position', (tester) async {
    final MonacoEditorController c = MonacoEditorController(
      text: _longText(300),
      options: const MonacoEditorOptions(
        cursorBlinking: false,
        showMinimap: true,
      ),
    );
    await _pumpEditor(tester, c);
    final RenderMonacoEditor ro = _ro(tester);
    final Rect? atTop = ro.minimapSliderRect;
    expect(atTop, isNotNull);
    expect(atTop!.top, 0);
    expect(atTop.width, ro.minimapPaintedWidth);

    ro.scroll.scrollToY(ro.scroll.maxScrollY);
    await tester.pump();
    final Rect atBottom = ro.minimapSliderRect!;
    expect(atBottom.top, greaterThan(atTop.top));
    expect(atBottom.bottom, closeTo(ro.size.height, 2));
    c.dispose();
  });
}
