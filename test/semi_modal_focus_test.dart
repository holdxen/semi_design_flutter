// 弹层栈的键盘焦点行为：只让最上层收焦点、Tab 锁在弹层内、关闭后归还焦点。
//
// 覆盖两条承载路径：
// - 区域路径（SemiModalRegion）：层序直接可见；
// - 全窗引擎路径（没有 region）：层序来自 DialogProxy.dialogQueue。
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/overlay/dialog_engine/helper/dialog_proxy.dart';

Widget _app(Widget home) => SemiApp(
  theme: const SemiThemeData.light(),
  darkTheme: const SemiThemeData.dark(),
  themeMode: SemiThemeMode.light,
  home: home,
);

Widget _twoModals({
  required bool bVisible,
  required VoidCallback onCancelA,
  required VoidCallback onCancelB,
  Widget? page,
}) {
  return Stack(
    children: <Widget>[
      ?page,
      SemiModal(
        visible: true,
        motion: false,
        title: '下层',
        content: const SizedBox(width: 200, height: 80),
        onCancel: onCancelA,
      ),
      SemiModal(
        visible: bVisible,
        motion: false,
        title: '顶层',
        content: const SizedBox(width: 200, height: 80),
        onCancel: onCancelB,
      ),
    ],
  );
}

void main() {
  showLayerTests();
  testWidgets('区域：只有顶层吃 Esc；关掉顶层后 Esc 落到下层', (tester) async {
    var aCancels = 0;
    var bCancels = 0;

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _app(
        SemiModalRegion(
          child: _twoModals(
            bVisible: true,
            onCancelA: () => aCancels++,
            onCancelB: () => bCancels++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(bCancels, 1, reason: 'Esc 应该只关顶层');
    expect(aCancels, 0);

    // 关掉顶层：下层升为顶层，焦点应随之回来。
    await tester.pumpWidget(
      _app(
        SemiModalRegion(
          child: _twoModals(
            bVisible: false,
            onCancelA: () => aCancels++,
            onCancelB: () => bCancels++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(aCancels, 1, reason: '关掉顶层后 Esc 应落到新的顶层');
  });

  testWidgets('区域：Tab 不会跑到被盖住的下层', (tester) async {
    var aCancels = 0;
    var bCancels = 0;

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _app(
        SemiModalRegion(
          child: _twoModals(
            bVisible: true,
            onCancelA: () => aCancels++,
            onCancelB: () => bCancels++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 在顶层里循环 Tab 多次；焦点若逃到下层或页面，后面的 Esc 就不会
    // 命中顶层，bCancels/aCancels 的断言会直接失败。
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(bCancels, 1);
    expect(aCancels, 0);
  });

  testWidgets('区域：最后一个弹层关闭后焦点还给页面', (tester) async {
    final pageFocus = FocusNode(debugLabel: 'page-focus');
    addTearDown(pageFocus.dispose);

    Widget tree({required bool visible}) => _app(
      SemiModalRegion(
        child: Stack(
          children: <Widget>[
            Focus(
              autofocus: true,
              focusNode: pageFocus,
              child: const SizedBox(width: 40, height: 40),
            ),
            SemiModal(
              visible: visible,
              motion: false,
              title: '弹层',
              content: const SizedBox(width: 160, height: 60),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(tree(visible: false));
    await tester.pumpAndSettle();
    expect(pageFocus.hasPrimaryFocus, isTrue);

    await tester.pumpWidget(tree(visible: true));
    await tester.pumpAndSettle();
    expect(pageFocus.hasPrimaryFocus, isFalse);

    await tester.pumpWidget(tree(visible: false));
    await tester.pumpAndSettle();
    expect(pageFocus.hasPrimaryFocus, isTrue, reason: '关闭弹层应恢复页面焦点');
  });

  testWidgets('跨 region：只有后挂载的那个 region 的弹层吃键盘', (tester) async {
    var aCancels = 0;
    var bCancels = 0;

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Widget region({required Widget child}) =>
        SizedBox(width: 480, height: 600, child: SemiModalRegion(child: child));

    Widget tree({required bool bVisible}) => _app(
      Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            child: region(
              child: SemiModal(
                visible: true,
                motion: false,
                title: '区域一',
                content: const SizedBox(width: 140, height: 60),
                onCancel: () => aCancels++,
              ),
            ),
          ),
          Positioned(
            left: 500,
            child: region(
              child: SemiModal(
                visible: bVisible,
                motion: false,
                title: '区域二',
                content: const SizedBox(width: 140, height: 60),
                onCancel: () => bCancels++,
              ),
            ),
          ),
        ],
      ),
    );

    await tester.pumpWidget(tree(bVisible: true));
    await tester.pumpAndSettle();

    // 两个 region 各自都觉得自己的层是顶层；全局仲裁应只认后挂载的“区域二”。
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(bCancels, 1, reason: 'Esc 应该落在后挂载的弹层');
    expect(aCancels, 0);

    await tester.pumpWidget(tree(bVisible: false));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(aCancels, 1, reason: '关掉上层后应轮到另一个 region 的弹层');
  });

  testWidgets('跨承载路径：engine 层永远高于 region 层（哪怕 region 后挂载）', (tester) async {
    var engineCancels = 0;
    var regionCancels = 0;

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() {
      DialogProxy.instance.resetForTest();
    });

    Widget tree({required bool engineVisible, required bool regionVisible}) =>
        _app(
          Stack(
            children: <Widget>[
              // 先挂载：走 engine 路径（没有 region 祖先）。
              SemiModal(
                visible: engineVisible,
                motion: false,
                title: '引擎层',
                content: const SizedBox(width: 120, height: 60),
                onCancel: () => engineCancels++,
              ),
              // 后挂载：走 region 路径，但视觉上在 engine 层下面。
              Positioned(
                left: 0,
                top: 0,
                child: SizedBox(
                  width: 460,
                  height: 500,
                  child: SemiModalRegion(
                    child: SemiModal(
                      visible: regionVisible,
                      motion: false,
                      title: '区域层',
                      content: const SizedBox(width: 120, height: 60),
                      onCancel: () => regionCancels++,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    await tester.pumpWidget(tree(engineVisible: true, regionVisible: true));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(engineCancels, 1, reason: 'engine 层视觉更高，Esc 应先命中它');
    expect(regionCancels, 0);

    await tester.pumpWidget(tree(engineVisible: false, regionVisible: true));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(regionCancels, 1, reason: 'engine 层关掉后轮到 region 层');

    // 冲掉 engine 弹层的关闭动画计时器。
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    DialogProxy.instance.resetForTest();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('引擎路径：没有 region 时同样只让顶层吃 Esc', (tester) async {
    var aCancels = 0;
    var bCancels = 0;

    await tester.binding.setSurfaceSize(const Size(1000, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() {
      // 双保险：即使断言提前失败，也把引擎单例清干净，避免串到下一个用例。
      DialogProxy.instance.resetForTest();
    });

    await tester.pumpWidget(
      _app(
        _twoModals(
          bVisible: true,
          onCancelA: () => aCancels++,
          onCancelB: () => bCancels++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(bCancels, 1, reason: '引擎路径：Esc 应该只关最上层');
    expect(aCancels, 0);

    // 关掉顶层后，下层应升为 active 并拿回焦点。
    await tester.pumpWidget(
      _app(
        _twoModals(
          bVisible: false,
          onCancelA: () => aCancels++,
          onCancelB: () => bCancels++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(aCancels, 1, reason: '引擎路径：关掉顶层后 Esc 应落到下层');

    // 引擎层的关闭动画计时器要在测试体里冲掉（与 semi_modal_test 宿主一致）。
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    DialogProxy.instance.resetForTest();
    await tester.pump(const Duration(seconds: 3));
  });
}

/// 纯 widgets 的触发器（半库测试不依赖 Material 的 TextButton）。
Widget _trigger(String label, VoidCallback onPressed) => GestureDetector(
  behavior: HitTestBehavior.opaque,
  onTap: onPressed,
  child: Text(label),
);

/// `SemiModalRegion.showLayer`：不走路由的返回值弹层。
void showLayerTests() {
  group('SemiModalRegion.showLayer', () {
    Widget regionHost(Widget child) => _app(
      Center(
        child: SizedBox(
          width: 480,
          height: 360,
          child: SemiModalRegion(child: child),
        ),
      ),
    );

    testWidgets('弹层挂在 region 内，遮罩只盖 region', (tester) async {
      late final SemiModalLayerHandle<int>? handle;
      await tester.pumpWidget(
        regionHost(
          Builder(
            builder: (context) => _trigger(
              '打开',
              () => handle = SemiModalRegion.showLayer<int>(
                context,
                builder: (onResult) => SemiModal(
                  visible: true,
                  motion: false,
                  title: '返回值弹层',
                  content: const Text('内容'),
                  onOk: () => onResult(7),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(handle, isNotNull);
      expect(find.text('返回值弹层'), findsOneWidget);
      final mask = find.byKey(const ValueKey('semi-modal-region-mask'));
      expect(
        tester.getRect(mask),
        tester.getRect(find.byType(SemiModalRegion)),
      );

      await tester.tap(find.byType(SemiButton).last);
      await tester.pumpAndSettle();
      expect(await handle!.result, 7);
      expect(find.text('返回值弹层'), findsNothing);
      expect(mask, findsNothing);
    });

    testWidgets('结果只接受一次，重复调用被忽略', (tester) async {
      late final SemiModalLayerHandle<int> handle;
      await tester.pumpWidget(
        regionHost(
          Builder(
            builder: (context) => _trigger(
              '打开',
              () => handle = SemiModalRegion.showLayer<int>(
                context,
                builder: (onResult) => SemiModal(
                  visible: true,
                  motion: false,
                  title: '只答一次',
                  content: const Text('内容'),
                  onOk: () {
                    onResult(1);
                    onResult(2);
                  },
                ),
              )!,
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SemiButton).last);
      await tester.pumpAndSettle();

      expect(await handle.result, 1);
    });

    testWidgets('onResult waits for the modal close animation', (tester) async {
      late final SemiModalLayerHandle<int> handle;
      await tester.pumpWidget(
        regionHost(
          Builder(
            builder: (context) => _trigger(
              '打开',
              () => handle = SemiModalRegion.showLayer<int>(
                context,
                builder: (onResult) => SemiModal(
                  visible: true,
                  motion: true,
                  title: '动画关闭',
                  content: const Text('内容'),
                  onOk: () => onResult(7),
                ),
              )!,
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('动画关闭'), findsOneWidget);

      await tester.tap(find.byType(SemiButton).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // 120ms hide animation is still running.
      expect(find.text('动画关闭'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(await handle.result, 7);
      expect(find.text('动画关闭'), findsNothing);
    });

    testWidgets('区域先被销毁时，Future 以 null 完成', (tester) async {
      final show = ValueNotifier<bool>(true);
      addTearDown(show.dispose);
      Future<int?>? result;

      // 只切换 region 子树，不重建整个 SemiApp（它的 NavigatorObserver
      // 是静态单例，同一测试里重复挂载会触发框架断言）。
      await tester.pumpWidget(
        _app(
          Center(
            child: ValueListenableBuilder<bool>(
              valueListenable: show,
              builder: (context, value, _) => value
                  ? SizedBox(
                      width: 480,
                      height: 360,
                      child: SemiModalRegion(
                        child: Builder(
                          builder: (context) => _trigger(
                            '打开',
                            () => result = SemiModalRegion.showLayer<int>(
                              context,
                              builder: (onResult) => SemiModal(
                                visible: true,
                                motion: false,
                                title: '会被销毁',
                                content: const Text('内容'),
                              ),
                            )?.result,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('会被销毁'), findsOneWidget);

      // 相当于关闭了整个标签页：region 连同里面的弹层一起被卸载。
      show.value = false;
      await tester.pumpAndSettle();

      expect(find.text('会被销毁'), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('context 不在 region 内时返回 null', (tester) async {
      SemiModalLayerHandle<int>? handle;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => _trigger(
              '打开',
              () => handle = SemiModalRegion.showLayer<int>(
                context,
                builder: (onResult) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();

      expect(handle, isNull);
    });
  });
}
