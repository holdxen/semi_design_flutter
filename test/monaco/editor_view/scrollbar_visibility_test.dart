// 上游 `ScrollableElement` / `ScrollbarVisibilityController` 的滚动条可见性管理：
//  - `ScrollbarVisibility.auto` 默认：滚动或指针进入编辑器时 reveal，离开/滚动后
//    500ms 隐藏（`HIDE_TIMEOUT`）；
//  - `visible` 一直显示，`hidden` 一直不显示；
//  - `scrollbar.*ScrollbarSize` / `*SliderSize`、`scrollbar.scrollByPage` 接线。
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerHoverEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

import 'upstream_feature_support.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _horizontalBarKey = ValueKey<String>(
  'editor-horizontal-scrollbar',
);

Document _doc(int lines, {int longAt = 0, int longChars = 60}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    if (i < lines) {
      sb.write(i == longAt ? 'x' * longChars : 'line $i');
      sb.write('\n');
    } else {
      sb.write('line $i');
    }
  }
  return Document.create(sb.toString());
}

Widget _view(
  Document doc,
  EditorScrollState scroll, {
  ScrollbarVisibility vertical = ScrollbarVisibility.auto,
  ScrollbarVisibility horizontal = ScrollbarVisibility.auto,
  double verticalScrollbarSize = 14,
  double? verticalSliderSize,
  double horizontalScrollbarSize = 12,
  double? horizontalSliderSize,
  bool scrollByPage = false,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 400,
      height: 200,
      child: MonacoEditorView(
        document: doc,
        metrics: _metrics,
        textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
        colors: EditorLayerPalettes.light,
        scrollState: scroll,
        showIndentGuides: false,
        scrollBeyondLastLine: false,
        overscanRows: 0,
        verticalScrollbarVisibility: vertical,
        horizontalScrollbarVisibility: horizontal,
        verticalScrollbarSize: verticalScrollbarSize,
        verticalSliderSize: verticalSliderSize,
        horizontalScrollbarSize: horizontalScrollbarSize,
        horizontalSliderSize: horizontalSliderSize,
        scrollByPage: scrollByPage,
      ),
    ),
  ),
);

EditorScrollbar _bar(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<EditorScrollbar>(find.byKey(key));

Rect _paintedThumbRect(WidgetTester tester, Key barKey) {
  final Finder bar = find.byKey(barKey);
  final CustomPaint customPaint = tester.widget<CustomPaint>(
    find.descendant(of: bar, matching: find.byType(CustomPaint)),
  );
  final TestRecordingCanvas canvas = TestRecordingCanvas();
  customPaint.painter!.paint(canvas, tester.getSize(bar));
  final RecordedInvocation draw = canvas.invocations.firstWhere(
    (RecordedInvocation invocation) =>
        invocation.invocation.memberName == #drawRRect,
  );
  return (draw.invocation.positionalArguments[0] as RRect).outerRect;
}

Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
  await tester.pump();
}

void main() {
  testWidgets('auto: 指针进入编辑器显示滚动条，离开即隐藏', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    expect(
      _bar(tester, _verticalBarKey).visible,
      isFalse,
      reason: 'auto 默认在悬停/滚动前不显示',
    );
    expect(find.byKey(_horizontalBarKey), findsNothing, reason: '没有横向溢出');

    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    expect(_bar(tester, _verticalBarKey).visible, isTrue);

    await _hoverAt(tester, const Offset(700, 700));
    expect(
      _bar(tester, _verticalBarKey).visible,
      isFalse,
      reason: '上游 _onMouseLeave → _hide',
    );
  });

  testWidgets('auto: 隐藏后指针在编辑器内移动（mouseover）也会重新显示', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();
    expect(_bar(tester, _verticalBarKey).visible, isFalse);

    // 上游 ScrollableElement 监听 DOM `mouseover`：指针在编辑器内移动（包括在
    // 子元素间移动、不产生新的 mouseenter）都会 `_reveal()`。端口之前只在
    // MouseRegion.onEnter 时 reveal，隐藏后指针已经在区域内再移动不会显示。
    final List<MouseRegion> regions = tester
        .widgetList<MouseRegion>(
          find.ancestor(
            of: find.byKey(_verticalBarKey),
            matching: find.byWidgetPredicate(
              (Widget w) => w is MouseRegion && w.onHover != null,
            ),
          ),
        )
        .toList();
    expect(regions, isNotEmpty, reason: '内容区域应接上 onHover（mouseover）');

    await _hoverAt(tester, const Offset(700, 700));
    expect(_bar(tester, _verticalBarKey).visible, isFalse);

    for (final MouseRegion region in regions) {
      region.onHover!(PointerHoverEvent(position: const Offset(100, 100)));
    }
    await tester.pump();
    expect(
      _bar(tester, _verticalBarKey).visible,
      isTrue,
      reason: '区域内移动（不再触发 onEnter）也 reveal',
    );
  });

  testWidgets('auto: 滚动 reveal，500ms（HIDE_TIMEOUT）后隐藏；悬停时不隐藏', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();
    expect(_bar(tester, _verticalBarKey).visible, isFalse);

    scroll.setScrollPosition(top: 200);
    await tester.pump();
    expect(
      _bar(tester, _verticalBarKey).visible,
      isTrue,
      reason: '上游 _onDidScroll → _reveal（_revealOnScroll 默认开启）',
    );

    await tester.pump(const Duration(milliseconds: 499));
    expect(_bar(tester, _verticalBarKey).visible, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      _bar(tester, _verticalBarKey).visible,
      isFalse,
      reason: 'HIDE_TIMEOUT 500ms 后隐藏',
    );

    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    expect(_bar(tester, _verticalBarKey).visible, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(
      _bar(tester, _verticalBarKey).visible,
      isTrue,
      reason: '指针在编辑器内时 _scheduleHide 不隐藏',
    );
  });

  testWidgets('visible 一直显示；hidden 一直不显示', (WidgetTester tester) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _view(doc, scroll, vertical: ScrollbarVisibility.visible),
    );
    await tester.pump();
    expect(
      _bar(tester, _verticalBarKey).visible,
      isTrue,
      reason: 'visible 设置不依赖 reveal',
    );

    final EditorScrollState hiddenScroll = EditorScrollState();
    addTearDown(hiddenScroll.dispose);
    await tester.pumpWidget(
      _view(doc, hiddenScroll, vertical: ScrollbarVisibility.hidden),
    );
    await tester.pump();
    expect(_bar(tester, _verticalBarKey).visible, isFalse);
    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    expect(
      _bar(tester, _verticalBarKey).visible,
      isFalse,
      reason: 'hidden 设置下悬停/滚动也不显示',
    );
  });

  testWidgets('scrollbar.*ScrollbarSize / *SliderSize 决定轨道与拇指的横轴尺寸', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100, longAt: 1);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _view(
        doc,
        scroll,
        vertical: ScrollbarVisibility.visible,
        horizontal: ScrollbarVisibility.visible,
        verticalScrollbarSize: 18,
        verticalSliderSize: 10,
        horizontalScrollbarSize: 20,
        horizontalSliderSize: 12,
      ),
    );
    await tester.pump();
    await tester.pump();

    final Rect vertical = tester.getRect(find.byKey(_verticalBarKey));
    final Rect horizontal = tester.getRect(find.byKey(_horizontalBarKey));
    expect(vertical.width, 18);
    expect(horizontal.height, 20);
    // 上游 oppositeScrollbarSize = verticalScrollbarSize → 横条右侧让出 18。
    expect(horizontal.right, closeTo(vertical.left, 0.01));

    // `_createSlider` centers a slider of *SliderSize* in the *ScrollbarSize*
    // track; the port's rounded-thumb inset (2px each side) is applied on top.
    expect(_bar(tester, _verticalBarKey).sliderThickness, 10);
    expect(_bar(tester, _horizontalBarKey).sliderThickness, 12);
    final Rect verticalThumb = _paintedThumbRect(tester, _verticalBarKey);
    final Rect horizontalThumb = _paintedThumbRect(tester, _horizontalBarKey);
    expect(verticalThumb.width, 10 - 4);
    expect(horizontalThumb.height, 12 - 4);
    // 居中于轨道：到两边的距离相等。
    expect(verticalThumb.left, closeTo(18 - verticalThumb.right, 0.01));
    expect(horizontalThumb.top, closeTo(20 - horizontalThumb.bottom, 0.01));
  });

  testWidgets('scrollByPage: 轨道点击按视口大小翻页，默认是居中跳转', (WidgetTester tester) async {
    Future<EditorScrollState> pump({required bool scrollByPage}) async {
      final Document doc = _doc(100);
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _view(
          doc,
          scroll,
          vertical: ScrollbarVisibility.visible,
          scrollByPage: scrollByPage,
        ),
      );
      await tester.pump();
      await tester.pump();
      return scroll;
    }

    // 默认 false：点击轨道把拇指中心移到指针处（getDesiredScrollPositionFromOffset）。
    EditorScrollState scroll = await pump(scrollByPage: false);
    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    await tester.tapAt(Offset(bar.center.dx, bar.top + 100));
    await tester.pump();
    // 200 视口、2000 内容（scrollBeyondLastLine: false）：fraction 0.1 →
    // thumbLength 20，travel 180 → progress = (100 - 10) / 180 → scrollTop 900。
    expect(scroll.scrollTop, closeTo(900, 1));

    // scrollByPage: true：点击拇指下方 → 向前翻一页（visibleSize = 视口高 200）。
    scroll = await pump(scrollByPage: true);
    final Rect bar2 = tester.getRect(find.byKey(_verticalBarKey));
    await tester.tapAt(Offset(bar2.center.dx, bar2.top + 100));
    await tester.pump();
    expect(
      scroll.scrollTop,
      200,
      reason: 'getDesiredScrollPositionFromOffsetPaged → scrollPosition + visibleSize',
    );
  });

  testWidgets('SemiCodeEditor 从 extraOptions scrollbar 读取可见性/尺寸/scrollByPage', (
    WidgetTester tester,
  ) async {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 100; i++) {
      sb.writeln(i == 0 ? 'x' * 400 : 'line $i');
    }
    final MonacoEditorController controller = MonacoEditorController(
      text: sb.toString(),
      options: MonacoEditorOptions(
        scrollBeyondLastLine: false,
        extraOptions: <String, Object?>{
          'scrollbar': <String, Object?>{
            'vertical': 'visible',
            'horizontal': 'hidden',
            'verticalScrollbarSize': 18,
            'verticalSliderSize': 10,
            'horizontalScrollbarSize': 20,
            'scrollByPage': true,
          },
        },
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      featureHost(SemiCodeEditor(controller: controller, monaco: monaco)),
    );
    await tester.pump();
    await tester.pump();

    final EditorScrollbar vertical = _bar(tester, _verticalBarKey);
    expect(vertical.visible, isTrue);
    expect(vertical.thickness, 18);
    expect(vertical.sliderThickness, 10);
    expect(vertical.scrollByPage, isTrue);
    final EditorScrollbar horizontal = _bar(tester, _horizontalBarKey);
    expect(horizontal.visible, isFalse, reason: 'horizontal: hidden');
    expect(horizontal.thickness, 20);
    expect(horizontal.scrollByPage, isTrue);
  });

  testWidgets('SemiCodeView: 指针悬停在行号 gutter 上也会 reveal 滚动条', (
    WidgetTester tester,
  ) async {
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < 100; i++) {
      sb.writeln('line $i');
    }
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            height: 300,
            child: SemiCodeView(text: sb.toString(), scrollState: scroll),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(_bar(tester, _verticalBarKey).visible, isFalse);

    final Rect view = tester.getRect(find.byType(MonacoEditorView));
    expect(
      view.left,
      greaterThan(0),
      reason: '行号 gutter 在 MonacoEditorView 左侧',
    );
    await _hoverAt(tester, Offset(view.left - 8, view.center.dy));
    expect(
      _bar(tester, _verticalBarKey).visible,
      isTrue,
      reason: '上游 listenOnDomNode = view DOM node，含行号 gutter',
    );

    await _hoverAt(tester, const Offset(800, 700));
    expect(_bar(tester, _verticalBarKey).visible, isFalse);
  });

  testWidgets('Windows: 拖动时正交偏离超过 140px 回到拖动起始 offset', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _view(doc, scroll, vertical: ScrollbarVisibility.visible),
    );
    await tester.pump();
    await tester.pump();

    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    final TestGesture gesture = await tester.startGesture(
      Offset(bar.center.dx, bar.top + 10),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 40));
    await tester.pump();
    final double dragged = scroll.scrollTop;
    expect(dragged, greaterThan(0));

    await gesture.moveBy(const Offset(141, 0));
    await tester.pump();
    expect(scroll.scrollTop, 0, reason: 'POINTER_DRAG_RESET_DISTANCE = 140');

    // 回到阈值内后继续按轴向拖动（从初始 offset 起算）。
    await gesture.moveBy(const Offset(-141, 0));
    await tester.pump();
    expect(scroll.scrollTop, dragged);

    await gesture.up();
    await tester.pump();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('显隐过渡时长对齐上游：显示 100ms linear，隐藏 800ms fade', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(_view(doc, scroll));
    await tester.pump();

    final EditorScrollbar bar = _bar(tester, _verticalBarKey);
    expect(bar.fadeDuration, const Duration(milliseconds: 100));
    expect(bar.fadeOutDuration, const Duration(milliseconds: 800));
    AnimatedOpacity opacity() => tester.widget<AnimatedOpacity>(
      find.descendant(
        of: find.byKey(_verticalBarKey),
        matching: find.byType(AnimatedOpacity),
      ),
    );
    expect(opacity().duration, const Duration(milliseconds: 800));
    expect(opacity().curve, Curves.linear);

    await _hoverAt(tester, tester.getCenter(find.byType(MonacoEditorView)));
    expect(opacity().duration, const Duration(milliseconds: 100));

    await _hoverAt(tester, const Offset(800, 700));
    expect(opacity().duration, const Duration(milliseconds: 800));
  });

  testWidgets('拖动滚动条时编辑器被移除，之后的 pointer up 不再 setState after dispose', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(100);
    addTearDown(doc.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(
      _view(doc, scroll, vertical: ScrollbarVisibility.visible),
    );
    await tester.pump();
    await tester.pump();

    final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
    final TestGesture gesture = await tester.startGesture(
      Offset(bar.center.dx, bar.top + 10),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();

    // 拖动中编辑器整体被移除（路由切换 / 列表回收等），滚动条 State 被 dispose。
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);

    // 指针抬起仍沿原 hit-test 路径派发给已 dispose 的 RenderPointerListener。
    await gesture.up();
    await tester.pump();
    expect(tester.takeException(), isNull);

    // 定时器也都已清理：不会再有 pending timer 报错。
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
