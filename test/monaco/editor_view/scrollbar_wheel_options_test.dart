// 上游 `editor.scrollbar.handleMouseWheel` / `alwaysConsumeMouseWheel`
// （`ScrollableElement._onMouseWheel`）：
//  * handleMouseWheel: false → 不监听滚轮；
//  * alwaysConsumeMouseWheel: false → 滚轮没有改变滚动位置时不再 consume，
//    外层可滚动容器可以接手（默认 true 仍然 consume）。
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

Widget _view(
  Document doc,
  EditorScrollState scroll, {
  bool handleMouseWheel = true,
  bool alwaysConsumeMouseWheel = true,
  bool scrollBeyondLastLine = false,
  double width = 400,
  double height = 200,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      height: height,
      child: MonacoEditorView(
        document: doc,
        metrics: _metrics,
        textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
        colors: EditorLayerPalettes.light,
        scrollState: scroll,
        showIndentGuides: false,
        scrollBeyondLastLine: scrollBeyondLastLine,
        overscanRows: 0,
        handleMouseWheel: handleMouseWheel,
        alwaysConsumeMouseWheel: alwaysConsumeMouseWheel,
      ),
    ),
  ),
);

Future<void> _wheel(WidgetTester tester, Offset position, Offset delta) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

void main() {
  testWidgets('handleMouseWheel: false 时滚轮不滚动', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _view(doc, scroll, handleMouseWheel: false, scrollBeyondLastLine: true),
    );
    await tester.pump();
    await _wheel(
      tester,
      tester.getCenter(find.byType(MonacoEditorView)),
      const Offset(0, 120),
    );
    expect(scroll.scrollTop, 0);

    final EditorScrollState normal = EditorScrollState();
    addTearDown(normal.dispose);
    await tester.pumpWidget(_view(doc, normal, scrollBeyondLastLine: true));
    await tester.pump();
    await _wheel(
      tester,
      tester.getCenter(find.byType(MonacoEditorView)),
      const Offset(0, 120),
    );
    expect(
      normal.scrollTop,
      greaterThan(0),
      reason: '默认 handleMouseWheel: true',
    );
  });

  Future<double> outerOffset(
    WidgetTester tester, {
    required bool alwaysConsumeMouseWheel,
  }) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);
    // Dispose the previous tree so the ListView starts fresh.
    await tester.pumpWidget(const SizedBox());
    final Document doc = _doc(2); // 不能滚动（scrollBeyondLastLine: false）
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          controller: controller,
          children: <Widget>[
            _view(
              doc,
              scroll,
              alwaysConsumeMouseWheel: alwaysConsumeMouseWheel,
              height: 100,
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );
    await tester.pump();
    await _wheel(
      tester,
      tester.getCenter(find.byType(MonacoEditorView)),
      const Offset(0, 120),
    );
    expect(scroll.scrollTop, 0, reason: '编辑器本身不能滚动');
    return controller.offset;
  }

  testWidgets('alwaysConsumeMouseWheel: false 且滚不动时不 consume，外层 ListView 接手', (
    WidgetTester tester,
  ) async {
    final double unclaimed = await outerOffset(
      tester,
      alwaysConsumeMouseWheel: false,
    );
    expect(unclaimed, greaterThan(0));

    final double claimed = await outerOffset(
      tester,
      alwaysConsumeMouseWheel: true,
    );
    expect(claimed, 0, reason: '默认 true：即使没有滚动也 consume，外层不动');
  });

  test(
    'scrollPredominantAxis 平手时垂直胜出（上游 Math.abs(deltaY) >= Math.abs(deltaX)）',
    () {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      scroll.applyMetrics(
        contentWidth: 500,
        contentHeight: 500,
        viewportWidth: 100,
        viewportHeight: 100,
      );
      applyWheelScroll(
        scroll,
        dx: 10,
        dy: 10,
        shiftPressed: false,
        predominantAxis: true,
      );
      expect(scroll.scrollTop, 10);
      expect(scroll.scrollLeft, 0, reason: '平手时 X 被清零');

      scroll.reset();
      applyWheelScroll(
        scroll,
        dx: 10,
        dy: 5,
        shiftPressed: false,
        predominantAxis: true,
      );
      expect(scroll.scrollLeft, 10, reason: '|dx| > |dy| 时走水平');
      expect(scroll.scrollTop, 0);
    },
  );
}
