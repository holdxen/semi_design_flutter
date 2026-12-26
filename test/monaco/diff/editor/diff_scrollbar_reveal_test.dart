// 上游 diff 编辑器每个 pane 都有自己的 `ScrollableElement`，滚动条同样走
// `ScrollbarVisibility.auto`：悬停 / 滚动 reveal，离开 / 滚动后 500ms 隐藏。
// 端口 diff pane 的 `_PaneScrollbars` / `_DiffPaneScrollbars` 之前一直传
// `visible: true`，这里验证两类 pane 都接上了 reveal 状态机。
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerHoverEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _host(Widget child, {double height = 400}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: height, child: child),
    ),
  ),
);

Future<void> _hoverAt(WidgetTester tester, Offset position) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(position));
  await tester.pump();
}

String _lines(int count) =>
    <String>[for (int i = 0; i < count; i++) 'line $i'].join('\n');

void main() {
  testWidgets('split diff pane 滚动条：悬停 reveal，离开隐藏', (
    WidgetTester tester,
  ) async {
    final String original = _lines(200);
    final List<String> modifiedLines = <String>[
      for (int i = 0; i < 200; i++) i == 100 ? 'changed' : 'line $i',
    ];
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: original,
          modifiedText: modifiedLines.join('\n'),
          useInlineViewWhenSpaceIsLimited: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final Finder verticalBar = find.byKey(
      const ValueKey<String>('diff-vertical-scrollbar-original'),
    );
    expect(verticalBar, findsOneWidget);
    expect(tester.widget<EditorScrollbar>(verticalBar).visible, isFalse);

    await _hoverAt(tester, tester.getCenter(verticalBar));
    expect(
      tester.widget<EditorScrollbar>(verticalBar).visible,
      isTrue,
      reason: 'auto：指针进入 pane 即 reveal',
    );

    await _hoverAt(tester, const Offset(3000, 3000));
    expect(
      tester.widget<EditorScrollbar>(verticalBar).visible,
      isFalse,
      reason: '指针离开 pane → hide',
    );
  });

  testWidgets('true inline（unified）pane 滚动条同样悬停 reveal', (
    WidgetTester tester,
  ) async {
    final List<String> modifiedLines = <String>[
      for (int i = 0; i < 200; i++) i == 100 ? 'changed' : 'line $i',
    ];
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _lines(200),
          modifiedText: modifiedLines.join('\n'),
          useTrueInlineView: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final Finder verticalBar = find.byKey(
      const ValueKey<String>('diff-vertical-scrollbar-unified'),
    );
    expect(verticalBar, findsOneWidget);
    expect(tester.widget<EditorScrollbar>(verticalBar).visible, isFalse);

    await _hoverAt(tester, tester.getCenter(verticalBar));
    expect(tester.widget<EditorScrollbar>(verticalBar).visible, isTrue);

    await _hoverAt(tester, const Offset(3000, 3000));
    expect(tester.widget<EditorScrollbar>(verticalBar).visible, isFalse);
  });

  testWidgets(
    'SemiDiffEditor 透传 scrollbar 可见性/箭头/scrollByPage 到 diff pane 滚动条',
    (WidgetTester tester) async {
      final List<String> longLines = <String>[
        for (int i = 0; i < 200; i++) '${'x' * 400} $i',
      ];
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: longLines.join('\n'),
            modifiedText: <String>[
              for (int i = 0; i < 200; i++) i == 100 ? 'changed' : longLines[i],
            ].join('\n'),
            useInlineViewWhenSpaceIsLimited: false,
            verticalScrollbarVisibility: ScrollbarVisibility.hidden,
            horizontalScrollbarVisibility: ScrollbarVisibility.visible,
            verticalHasArrows: true,
            horizontalHasArrows: true,
            arrowSize: 13,
            scrollByPage: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      final EditorScrollbar vertical = tester.widget<EditorScrollbar>(
        find.byKey(const ValueKey<String>('diff-vertical-scrollbar-original')),
      );
      expect(vertical.visible, isFalse, reason: 'vertical: hidden');
      expect(vertical.hasArrows, isTrue);
      expect(vertical.arrowSize, 13);
      expect(vertical.scrollByPage, isTrue);
      expect(vertical.arrowScrollStep, 50);

      final EditorScrollbar horizontal = tester.widget<EditorScrollbar>(
        find.byKey(
          const ValueKey<String>('diff-horizontal-scrollbar-original'),
        ),
      );
      expect(horizontal.visible, isTrue, reason: 'horizontal: visible 常显');
      expect(horizontal.hasArrows, isTrue);
      expect(horizontal.arrowSize, 13);
      expect(horizontal.scrollByPage, isTrue);

      // hidden 的垂直条即使悬停也不出来。
      await _hoverAt(
        tester,
        tester.getCenter(
          find.byKey(
            const ValueKey<String>('diff-vertical-scrollbar-original'),
          ),
        ),
      );
      expect(
        tester
            .widget<EditorScrollbar>(
              find.byKey(
                const ValueKey<String>('diff-vertical-scrollbar-original'),
              ),
            )
            .visible,
        isFalse,
      );
    },
  );

  testWidgets('split 完全新增：modified 水平滚动条悬停显示且可拖动（共享尺寸不被 original 覆盖）', (
    WidgetTester tester,
  ) async {
    final String modified = <String>[
      for (int i = 0; i < 50; i++) '${'x' * 400} $i',
    ].join('\n');
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          scrollState: scroll,
          originalText: '',
          modifiedText: modified,
          useInlineViewWhenSpaceIsLimited: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    final Finder bar = find.byKey(
      const ValueKey<String>('diff-horizontal-scrollbar-modified'),
    );
    expect(bar, findsOneWidget);
    final double contentWidth = scroll.contentWidth;
    expect(scroll.maxScrollLeft, greaterThan(0));

    // auto：指针进入 pane 才显示；以前 original 的空文档会在 rebuild 时把共享
    // contentWidth 覆盖成 52，横条消失 / 拖动失效。
    await _hoverAt(tester, tester.getCenter(find.byType(SemiDiffEditor)));
    expect(tester.widget<EditorScrollbar>(bar).visible, isTrue);
    expect(scroll.contentWidth, contentWidth);
    expect(
      find.byKey(const ValueKey<String>('diff-horizontal-scrollbar-modified')),
      findsOneWidget,
    );

    final Rect rect = tester.getRect(bar);
    final TestGesture gesture = await tester.startGesture(
      Offset(rect.left + 8, rect.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(scroll.contentWidth, contentWidth);

    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(
      scroll.scrollLeft,
      greaterThan(0),
      reason: '拖动水平滚动条拇指应改变 scrollLeft',
    );

    await gesture.up();
    await tester.pump();
  });

  testWidgets('split diff pane：隐藏后指针在 pane 内移动（mouseover）也 reveal', (
    WidgetTester tester,
  ) async {
    final List<String> longLines = <String>[
      for (int i = 0; i < 200; i++) '${'x' * 40} $i',
    ];
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: longLines.join('\n'),
          modifiedText: longLines.join('\n'),
          useInlineViewWhenSpaceIsLimited: false,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final Finder bar = find.byKey(
      const ValueKey<String>('diff-vertical-scrollbar-modified'),
    );
    expect(bar, findsOneWidget);
    final MouseRegion paneRegion = tester.widget<MouseRegion>(
      find
          .ancestor(
            of: bar,
            matching: find.byWidgetPredicate(
              (Widget w) => w is MouseRegion && w.onHover != null,
            ),
          )
          .first,
    );

    await _hoverAt(tester, const Offset(3000, 3000));
    expect(tester.widget<EditorScrollbar>(bar).visible, isFalse);

    // 上游 ScrollableElement 监听 DOM `mouseover`（子元素间移动也会触发），
    // 端口接上了 MouseRegion.onHover。
    paneRegion.onHover!(PointerHoverEvent(position: const Offset(100, 100)));
    await tester.pump();
    expect(tester.widget<EditorScrollbar>(bar).visible, isTrue);
  });
}
