// 数值回归：拖拽位移量必须精确等于指针位移（含分段拖动、边界夹取、回拖）。
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _regionHost({required Widget child}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: SemiTheme(
      data: const SemiThemeData.light(),
      child: SemiModalRegion(child: child),
    ),
  );
}

Widget _draggableModal({double height = 560}) {
  return SemiModal(
    visible: true,
    motion: false,
    title: '标题',
    width: 560,
    height: height,
    centered: true,
    draggable: true,
    mask: true,
    maskClosable: false,
    content: const SizedBox(height: 300),
  );
}

Rect _box(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey('semi-modal-box')));

void main() {
  testWidgets('单段拖动：位移精确等于指针位移', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(fit: StackFit.expand, children: [_draggableModal()]),
      ),
    );
    await tester.pump();
    await tester.pump();

    final before = _box(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(10, 10));
    await tester.pump();
    await gesture.moveBy(const Offset(50, 30));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    final after = _box(tester);
    expect(after.left - before.left, moreOrLessEquals(60, epsilon: 0.01));
    expect(after.top - before.top, moreOrLessEquals(40, epsilon: 0.01));
  });

  testWidgets('分段拖动：总位移精确等于指针总位移', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(fit: StackFit.expand, children: [_draggableModal()]),
      ),
    );
    await tester.pump();
    await tester.pump();

    final before = _box(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(7, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    final after = _box(tester);
    expect(after.left - before.left, moreOrLessEquals(70, epsilon: 0.01));
    expect(after.top - before.top, moreOrLessEquals(50, epsilon: 0.01));
  });

  testWidgets('边界夹取：拖到右下极限后回拖，位移精确跟随', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(fit: StackFit.expand, children: [_draggableModal()]),
      ),
    );
    await tester.pump();
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    // 拖得很远（超过右下极限）。
    await gesture.moveBy(const Offset(2000, 2000));
    await tester.pump();
    final clamped = _box(tester);
    // 右下极限：right=1200-8=1192, bottom=900-8=892。
    expect(clamped.right, moreOrLessEquals(1192, epsilon: 0.01));
    expect(clamped.bottom, moreOrLessEquals(892, epsilon: 0.01));

    // 回拖：从极限位置往左上拖 100,100，应精确跟随（不粘滞）。
    await gesture.moveBy(const Offset(-100, -100));
    await tester.pump();
    final back = _box(tester);
    expect(back.right, moreOrLessEquals(1092, epsilon: 0.01));
    expect(back.bottom, moreOrLessEquals(792, epsilon: 0.01));
    await gesture.up();
    await tester.pump();
  });

  testWidgets('定高弹层（盒高≈视口高）：拖拽始终留 8px 可见条带且可回拖', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(
          fit: StackFit.expand,
          children: [_draggableModal(height: 1200)],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 布局先把 1200 的定高盒收到视口高（Align 松开约束上限 = 区域高），
    // 居中时 top=0。
    final full = _box(tester);
    expect(full.height, moreOrLessEquals(900, epsilon: 0.01));
    expect(full.top, moreOrLessEquals(0, epsilon: 0.01));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    // 向上拖 2000：夹到极限，底边留 8px（旧实现大盒轴不夹取，会整个飞出屏幕）。
    await gesture.moveBy(const Offset(0, -2000));
    await tester.pump();
    final out = _box(tester);
    expect(out.top, moreOrLessEquals(-892, epsilon: 0.01));
    expect(out.bottom, moreOrLessEquals(8, epsilon: 0.01));

    // 向下拖 2000：夹到对侧极限，顶边留 892px（不粘滞、可来回）。
    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    final back = _box(tester);
    expect(back.top, moreOrLessEquals(892, epsilon: 0.01));
    expect(back.bottom, moreOrLessEquals(1792, epsilon: 0.01));
    await gesture.up();
    await tester.pump();
  });
}
