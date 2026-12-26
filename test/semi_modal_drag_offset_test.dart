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

  // 复现「手感奇怪」的根因：边界语义随盒尺寸切换成两套。
  //
  // 普通盒（放得下）走「四边留 8px」，内容盒始终整个留在区域内；大盒（比
  // 可用区域还大）走「至少留一条 8px 可见」——允许把盒子几乎整个移出视口，
  // 只剩一条 8px 条带。两种尺寸的拖拽边界完全不同，这正是拖拽位置算法看起来
  // 「奇怪」的地方。本测试把该行为钉成基线（是设计取舍，不是回归）。
  testWidgets('普通盒：四边留 8px，拖到右下极限 right=1192/bottom=892', (tester) async {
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
    await gesture.moveBy(const Offset(3000, 3000));
    await tester.pump();
    final normal = _box(tester);
    expect(normal.right, moreOrLessEquals(1192, epsilon: 0.01));
    expect(normal.bottom, moreOrLessEquals(892, epsilon: 0.01));
    await gesture.up();
    await tester.pump();
  });

  testWidgets('大盒：可只剩 8px 条带（top=-892/bottom=8）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 定高 1200 被收到视口高 900，向上拖到极限只剩底部 8px 条带
    // （top=-892 / bottom=8），整个盒子几乎移出视口——与普通盒语义不同。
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

    final tall = _box(tester);
    expect(tall.height, moreOrLessEquals(900, epsilon: 0.01));

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, -3000));
    await tester.pump();
    final out = _box(tester);
    expect(out.top, moreOrLessEquals(-892, epsilon: 0.01));
    expect(out.bottom, moreOrLessEquals(8, epsilon: 0.01));
    await gesture.up();
    await tester.pump();
  });

  // 回归：连续两次拖拽时，第二次起手的第一帧不得把上一次累计的平移丢掉。
  // 修复前 `_dragOriginTopLeft` 剥掉了平移、`next` 又只算相对自然位置的偏移，
  // 第二次起手第一帧 `_dragOffset` 被覆盖成「相对起手的偏移」→ 弹窗瞬间弹回
  // 原位（跳一大段）。修复后 `next` 加回起手时的 `_dragOffset`。
  testWidgets('连续拖拽：第二次起手第一帧不跳（从当前位移继续）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(fit: StackFit.expand, children: [_draggableModal()]),
      ),
    );
    await tester.pump();
    await tester.pump();

    // 第一次拖 100px。
    var gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    final afterFirst = _box(tester);
    expect(afterFirst.left, moreOrLessEquals(420, epsilon: 0.01));

    // 第二次起手只移 1px：应 420 -> 421，而不是跳回 321。
    gesture = await tester.startGesture(
      tester.getCenter(find.text('标题')),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(1, 0));
    await tester.pump();
    final afterSecond = _box(tester);
    expect(afterSecond.left - afterFirst.left, moreOrLessEquals(1, epsilon: 0.01));
    await gesture.up();
    await tester.pump();
  });

  // 回归：多次拖拽后，可拖拽边界必须恒定，不得随已有平移量漂移。
  // 修复前 `origin` 剥成自然位置、`next` 又叠加 `_dragBaseOffset`，夹取后的
  // 绝对位置被平移两次——第二次拖到右下极限会跑到 1504/1054（越拖越远），
  // 往左上却只能到 944/494。修复后 `origin` 用起手屏幕位置，边界恒定。
  testWidgets('多次拖拽：可拖拽边界恒定（右下 1192/892，左上 8/8）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _regionHost(
        child: Stack(fit: StackFit.expand, children: [_draggableModal()]),
      ),
    );
    await tester.pump();
    await tester.pump();

    Future<void> drag(Offset delta) async {
      final g = await tester.startGesture(
        tester.getCenter(find.text('标题')),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(delta);
      await tester.pump();
      await g.up();
      await tester.pump();
    }

    // 连续两次拖到右下极限，边界都应停在 1192/892。
    await drag(const Offset(3000, 3000));
    expect(_box(tester).right, moreOrLessEquals(1192, epsilon: 0.01));
    expect(_box(tester).bottom, moreOrLessEquals(892, epsilon: 0.01));
    await drag(const Offset(3000, 3000));
    expect(_box(tester).right, moreOrLessEquals(1192, epsilon: 0.01));
    expect(_box(tester).bottom, moreOrLessEquals(892, epsilon: 0.01));

    // 连续两次拖到左上极限，边界都应停在 8/8。
    await drag(const Offset(-3000, -3000));
    expect(_box(tester).left, moreOrLessEquals(8, epsilon: 0.01));
    expect(_box(tester).top, moreOrLessEquals(8, epsilon: 0.01));
    await drag(const Offset(-3000, -3000));
    expect(_box(tester).left, moreOrLessEquals(8, epsilon: 0.01));
    expect(_box(tester).top, moreOrLessEquals(8, epsilon: 0.01));
  });
}
