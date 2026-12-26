// 上游 diff 子编辑器继承 `editor.mouseWheelScrollSensitivity` /
// `editor.fastScrollSensitivity` / `editor.scrollPredominantAxis`
// （`EditorScrollbar` 把它们传给 `ScrollableElement`）。
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Future<void> _wheel(WidgetTester tester, Offset position, Offset delta) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

String _lines(int count, {int longChars = 0}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 0; i < count; i++) {
    sb.write(longChars > 0 ? '${'x' * longChars} $i' : 'line $i');
    if (i < count - 1) sb.write('\n');
  }
  return sb.toString();
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(width: 1000, height: 400, child: child),
);

// 行号 gutter 在 original pane 左侧（split sash 中心点不处理滚轮）。
Offset _gutterPoint(WidgetTester tester) {
  final Rect rect = tester.getRect(find.byType(SemiDiffEditor));
  return Offset(rect.left + 20, rect.center.dy);
}

Future<void> _pumpDiff(
  WidgetTester tester, {
  required EditorScrollState scroll,
  required String text,
  double mouseWheelScrollSensitivity = 1,
  double fastScrollSensitivity = 5,
  bool scrollPredominantAxis = true,
}) async {
  await tester.pumpWidget(
    _host(
      SemiDiffEditor(
        scrollState: scroll,
        originalText: text,
        modifiedText: text,
        useInlineViewWhenSpaceIsLimited: false,
        mouseWheelScrollSensitivity: mouseWheelScrollSensitivity,
        fastScrollSensitivity: fastScrollSensitivity,
        scrollPredominantAxis: scrollPredominantAxis,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('mouseWheelScrollSensitivity 放大 diff pane 的滚轮步长', (
    WidgetTester tester,
  ) async {
    final String doc = _lines(200);
    final EditorScrollState normal = EditorScrollState();
    addTearDown(normal.dispose);
    await _pumpDiff(tester, scroll: normal, text: doc);
    await _wheel(tester, _gutterPoint(tester), const Offset(0, 30));
    expect(normal.scrollTop, 30);

    final EditorScrollState faster = EditorScrollState();
    addTearDown(faster.dispose);
    await _pumpDiff(
      tester,
      scroll: faster,
      text: doc,
      mouseWheelScrollSensitivity: 2,
    );
    await _wheel(tester, _gutterPoint(tester), const Offset(0, 30));
    expect(faster.scrollTop, 60);
  });

  testWidgets('fastScrollSensitivity：Alt 按下时 diff 滚轮按倍数加速', (
    WidgetTester tester,
  ) async {
    final String doc = _lines(200);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await _pumpDiff(tester, scroll: scroll, text: doc);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await _wheel(tester, _gutterPoint(tester), const Offset(0, 30));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(scroll.scrollTop, 5 * 30, reason: '默认 fastScrollSensitivity 5');

    final EditorScrollState slow = EditorScrollState();
    addTearDown(slow.dispose);
    await _pumpDiff(tester, scroll: slow, text: doc, fastScrollSensitivity: 2);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await _wheel(tester, _gutterPoint(tester), const Offset(0, 30));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(slow.scrollTop, 2 * 30);
  });

  testWidgets('scrollPredominantAxis: false 时斜向滚轮同时滚动两个轴', (
    WidgetTester tester,
  ) async {
    final String doc = _lines(60, longChars: 200);

    final EditorScrollState predominant = EditorScrollState();
    addTearDown(predominant.dispose);
    await _pumpDiff(tester, scroll: predominant, text: doc);
    await _wheel(tester, _gutterPoint(tester), const Offset(10, 10));
    expect(predominant.scrollTop, 10, reason: '平局时垂直胜出（默认 true）');
    expect(predominant.scrollLeft, 0);

    final EditorScrollState both = EditorScrollState();
    addTearDown(both.dispose);
    await _pumpDiff(
      tester,
      scroll: both,
      text: doc,
      scrollPredominantAxis: false,
    );
    await _wheel(tester, _gutterPoint(tester), const Offset(10, 10));
    expect(both.scrollTop, 10);
    expect(both.scrollLeft, 10);
  });
}
