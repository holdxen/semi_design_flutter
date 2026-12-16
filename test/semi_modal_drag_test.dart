// 可拖拽弹层（SemiModal.draggable）的命中测试回归。
//
// 拖拽只平移呈现时，命中测试必须跟着位移走：内容盒拖出原布局盒后，按钮仍要
// 能点、悬停有响应（此前 `Transform.translate` 放在 Opacity/Transform.scale
// 之内，祖先按未平移的内容盒尺寸做命中判断，越界部分全部落到遮罩）。
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/dialog_proxy.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/smart_dialog_test_state.dart';

/// 区域路径（`SemiModalRegion`，同 `showAppDialog` / CheckoutDialog 的承载）。
Widget _regionHost({required Widget child}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: SemiTheme(
      data: const SemiThemeData.light(),
      child: SemiModalRegion(child: child),
    ),
  );
}

/// 引擎路径（无 region，SmartDialog 全窗 overlay）。
final _engineBody = ValueNotifier<Widget>(const SizedBox.shrink());

Widget _engineHost() {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: SemiTheme(
      data: const SemiThemeData.light(),
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1200, 900)),
        child: Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => ValueListenableBuilder<Widget>(
                valueListenable: _engineBody,
                builder: (context, value, _) => Center(child: value),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _pumpEngineHost(WidgetTester tester) async {
  addTearDown(() async {
    await tester.pump(const Duration(seconds: 3));
    _engineBody.value = const SizedBox.shrink();
    await tester.pump();
    DialogProxy.instance.resetForTest();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  });
  await tester.binding.setSurfaceSize(const Size(1200, 900));
  await tester.pumpWidget(_engineHost());
  await tester.pump();
  DialogProxy.instance.bind(tester.state<OverlayState>(find.byType(Overlay)));
  await tester.pump();
}

Widget _draggableModal({required VoidCallback onOk, bool visible = true}) {
  return SemiModal(
    visible: visible,
    motion: false,
    title: '标题',
    width: 560,
    height: 560,
    centered: true,
    draggable: true,
    mask: true,
    maskClosable: false,
    content: const SizedBox(height: 300),
    footer: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [SemiButton('检出', onPressed: onOk)],
    ),
  );
}

Future<void> _dragHeader(WidgetTester tester, Offset delta) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.text('标题')),
    kind: PointerDeviceKind.mouse,
  );
  await gesture.moveBy(const Offset(10, 10));
  await tester.pump();
  await gesture.moveBy(delta - const Offset(10, 10));
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

void main() {
  testWidgets('区域：向右下拖出原布局盒后按钮仍可点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var ok = 0;

    await tester.pumpWidget(
      _regionHost(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const SizedBox.shrink(),
            _draggableModal(onOk: () => ok++),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await _dragHeader(tester, const Offset(60, 40));
    final button = tester.getRect(find.widgetWithText(SemiButton, '检出'));
    // 原布局盒为 (320,170)-(880,730)，拖后按钮已在原盒右/下之外。
    expect(button.center.dx, greaterThan(880));
    expect(button.bottom, greaterThan(730));

    await tester.tapAt(button.center);
    await tester.pump();
    expect(ok, 1);
  });

  testWidgets('区域：向左上拖后按钮仍可点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var ok = 0;

    await tester.pumpWidget(
      _regionHost(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const SizedBox.shrink(),
            _draggableModal(onOk: () => ok++),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await _dragHeader(tester, const Offset(-60, -40));
    final button = tester.getRect(find.widgetWithText(SemiButton, '检出'));
    await tester.tapAt(button.center);
    await tester.pump();
    expect(ok, 1);
  });

  testWidgets('引擎路径：拖出原布局盒后按钮仍可点', (tester) async {
    var ok = 0;
    await _pumpEngineHost(tester);
    _engineBody.value = _draggableModal(onOk: () => ok++);
    await tester.pump();
    await tester.pump();
    await tester.pump();

    await _dragHeader(tester, const Offset(60, 40));
    final button = tester.getRect(find.widgetWithText(SemiButton, '检出'));
    expect(button.center.dx, greaterThan(880));

    await tester.tapAt(button.center);
    await tester.pump();
    expect(ok, 1);

    // 走声明式关闭（visible: false）让引擎跑完关闭动画，再把声明节点摘掉。
    _engineBody.value = _draggableModal(onOk: () => ok++, visible: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    _engineBody.value = const SizedBox.shrink();
    await tester.pump(const Duration(milliseconds: 250));
    SmartDialogTestState.reset();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  });
}
