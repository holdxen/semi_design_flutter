// 选中拖拽越过视口边缘时应自动滚动。
//
// 回归：之前拖拽时只用 `details.localPosition` 更新选区，指针一旦拖出视口外，位置被 clamp
// 到可见范围，视口却不滚动 —— 于是一直选中不到屏幕外的行。现在拖拽期间由 ticker 按指针
// 离边缘的距离持续滚动，并把选区延伸到指针下的新行。
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

String _document(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.writeln('line $i');
  }
  return sb.toString();
}

Widget _host(Widget child, {double width = 400, double height = 300}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

void main() {
  testWidgets('拖拽到视口下方会自动向下滚动并扩展选区', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final List<Range?> reported = <Range?>[];

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(500),
      scrollState: scroll,
      onSelectionChanged: (Range? r) => reported.add(r),
    )));
    await tester.pump();

    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    expect(scroll.scrollTop, 0);

    // 从内容中部按下，避免一开始就落在右下角的滚动条热区上。
    final TestGesture gesture = await tester.startGesture(
      Offset(editor.center.dx, editor.top + 100),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    // 先小幅移动以越过 pan 的 slop、真正开始拖拽。
    await gesture.moveTo(Offset(editor.center.dx, editor.top + 160));
    await tester.pump();
    // 再拖到视口下方并保持住，让自动滚动 ticker 连续跑若干帧。
    await gesture.moveTo(Offset(editor.center.dx, editor.bottom + 40));
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(scroll.scrollTop, greaterThan(0),
        reason: '拖到视口外必须触发向下自动滚动');

    final Range? last = reported.isEmpty ? null : reported.last;
    expect(last, isNotNull, reason: '拖拽应持续更新选区');
    expect(last!.endLineNumber, greaterThan(20),
        reason: '自动滚动后选区应延伸到首屏以下的可见行之外');

    await gesture.up();
    await tester.pump();

    // 松手后必须停下，不再自动滚动。
    final double afterUp = scroll.scrollTop;
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(scroll.scrollTop, afterUp, reason: '松手后应停止自动滚动');
  });

  testWidgets('拖出视口上方会自动向上滚动', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(500),
      scrollState: scroll,
    )));
    await tester.pump();

    // 先把视口滚到中间，才能验证向上自动滚动。
    scroll.setScrollPosition(top: 2000);
    await tester.pump();

    final Rect editor = tester.getRect(find.byType(MonacoEditorView));
    final double start = scroll.scrollTop;

    final TestGesture gesture = await tester.startGesture(
      Offset(editor.center.dx, editor.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(Offset(editor.center.dx, editor.center.dy - 20));
    await tester.pump();
    await gesture.moveTo(Offset(editor.center.dx, editor.top - 40));
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(scroll.scrollTop, lessThan(start),
        reason: '拖到视口上方必须触发向上自动滚动');

    await gesture.up();
    await tester.pump();
  });
}
