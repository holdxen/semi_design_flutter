// Upstream diff sub-editors inherit the parent editor's `editor.scrollbar.*`
// options (`components/diffEditorEditors.ts` clones the construction options
// for both inner `CodeEditorWidget`s): `verticalScrollbarSize` 14 /
// `horizontalScrollbarSize` 12, `verticalSliderSize` / `horizontalSliderSize`
// (default to the track size), `arrowSize` 11 and the arrow click step
// (`50 * mouseWheelScrollSensitivity`, `ScrollableElement`).
//
// The port's diff panes used to hard-code a 10 px track for both axes and a
// fixed arrow step of 50. They now expose and forward the MonacoEditorView
// sizes (`DiffPane` / `DiffEditorPane` / `SemiDiffEditor`).
//
// Also pinned here:
//  * upstream `HorizontalScrollbar`'s `oppositeScrollbarSize` is
//    `vertical === Hidden ? 0 : verticalScrollbarSize` — the horizontal track
//    yields its right-hand stripe to the vertical bar unless vertical
//    visibility is `hidden`, independent of whether content overflows
//    vertically;
//  * the end-arrow codicons use `editor.foreground` (inherited CSS colour),
//    not the thumb's `scrollbarSlider.*`;
//  * the modified (and inline) editor never gets the vertical arrows
//    (`_adjustOptionsForRightHandSide`) — see
//    `diff_scrollbar_modified_pane_test.dart` for the slider colours too.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 400, child: child),
    ),
  ),
);

String _lines(int count, {int longChars = 0}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 0; i < count; i++) {
    sb.write(longChars > 0 ? '${'x' * longChars} $i' : 'line $i');
    if (i < count - 1) sb.write('\n');
  }
  return sb.toString();
}

/// Both panes overflow in both axes: 200 rows of 400-char lines.
String _longText() => _lines(200, longChars: 400);

Finder _bar(String side, Axis axis) => find.byKey(
  ValueKey<String>(
    'diff-${axis == Axis.vertical ? 'vertical' : 'horizontal'}-scrollbar-$side',
  ),
);

EditorScrollbar _widget(WidgetTester tester, String side, Axis axis) =>
    tester.widget<EditorScrollbar>(_bar(side, axis));

Rect _paintedThumbRect(WidgetTester tester, Finder bar) {
  final CustomPaint customPaint = tester.widget<CustomPaint>(
    find.descendant(of: bar, matching: find.byType(CustomPaint)).first,
  );
  final TestRecordingCanvas canvas = TestRecordingCanvas();
  customPaint.painter!.paint(canvas, tester.getSize(bar));
  final RecordedInvocation draw = canvas.invocations.firstWhere(
    (RecordedInvocation invocation) =>
        invocation.invocation.memberName == #drawRRect,
  );
  return (draw.invocation.positionalArguments[0] as RRect).outerRect;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('默认使用 editor.scrollbar 尺寸 14/12，滑块回退轨道尺寸，箭头用前景色', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _longText(),
          modifiedText: _longText(),
          useInlineViewWhenSpaceIsLimited: false,
        ),
      ),
    );
    await _settle(tester);

    for (final String side in <String>['original', 'modified']) {
      final EditorScrollbar vertical = _widget(tester, side, Axis.vertical);
      final EditorScrollbar horizontal = _widget(tester, side, Axis.horizontal);
      expect(vertical.thickness, kDefaultVerticalScrollbarSize);
      expect(vertical.thickness, 14);
      expect(vertical.sliderThickness, isNull, reason: '未显式给 slider → 回退轨道尺寸');
      expect(vertical.arrowSize, 11);
      expect(horizontal.thickness, kDefaultHorizontalScrollbarSize);
      expect(horizontal.thickness, 12);
      expect(horizontal.sliderThickness, isNull);
      expect(horizontal.arrowSize, 11);
      expect(vertical.arrowScrollStep, 50);
      expect(horizontal.arrowScrollStep, 50);
      expect(vertical.arrowColor, SemiCodeTheme.vs.colors.foreground);
      expect(horizontal.arrowColor, SemiCodeTheme.vs.colors.foreground);
      expect(vertical.arrowColor, isNot(vertical.thumbColor));
    }

    final Rect vertical = tester.getRect(_bar('original', Axis.vertical));
    final Rect horizontal = tester.getRect(_bar('original', Axis.horizontal));
    expect(vertical.width, 14, reason: '轨道宽度 = verticalScrollbarSize（不再是 10）');
    expect(
      horizontal.height,
      12,
      reason: '轨道高度 = horizontalScrollbarSize（不再是 10）',
    );
    expect(horizontal.right, closeTo(vertical.left, 0.01));

    // 默认 slider = 轨道尺寸；端口圆角拇指内缩 2px × 2。
    final Rect verticalThumb = _paintedThumbRect(
      tester,
      _bar('original', Axis.vertical),
    );
    final Rect horizontalThumb = _paintedThumbRect(
      tester,
      _bar('original', Axis.horizontal),
    );
    expect(verticalThumb.width, 14 - 4);
    expect(horizontalThumb.height, 12 - 4);
  });

  testWidgets(
    'SemiDiffEditor 透传 *ScrollbarSize / *SliderSize 到 split 两个 pane 与滚动条几何',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            scrollState: scroll,
            originalText: _longText(),
            modifiedText: _longText(),
            useInlineViewWhenSpaceIsLimited: false,
            verticalScrollbarVisibility: ScrollbarVisibility.visible,
            horizontalScrollbarVisibility: ScrollbarVisibility.visible,
            verticalScrollbarSize: 18,
            verticalSliderSize: 10,
            horizontalScrollbarSize: 20,
            horizontalSliderSize: 12,
            verticalHasArrows: true,
            mouseWheelScrollSensitivity: 2,
          ),
        ),
      );
      await _settle(tester);

      for (final String side in <String>['original', 'modified']) {
        final EditorScrollbar vertical = _widget(tester, side, Axis.vertical);
        final EditorScrollbar horizontal = _widget(
          tester,
          side,
          Axis.horizontal,
        );
        expect(vertical.thickness, 18);
        expect(vertical.sliderThickness, 10);
        expect(horizontal.thickness, 20);
        expect(horizontal.sliderThickness, 12);
        // 上游 `_adjustOptionsForRightHandSide`（diffEditorEditors.ts:175）把
        // modified 子编辑器的 verticalHasArrows 强制为 false；横条不受影响。
        expect(
          vertical.hasArrows,
          side == 'original',
          reason: '$side: 只有 original pane 保留竖向箭头',
        );
        expect(horizontal.hasArrows, isFalse);
        expect(vertical.arrowSize, 11);
        // 上游箭头 = host.onMouseWheel(delta 1) → 50 * mouseWheelScrollSensitivity.
        expect(vertical.arrowScrollStep, 100);
        expect(horizontal.arrowScrollStep, 100);
        expect(vertical.arrowColor, SemiCodeTheme.vs.colors.foreground);
      }

      final Rect vertical = tester.getRect(_bar('original', Axis.vertical));
      final Rect horizontal = tester.getRect(_bar('original', Axis.horizontal));
      expect(vertical.width, 18);
      expect(horizontal.height, 20);
      // 上游 oppositeScrollbarSize = verticalScrollbarSize（vertical 非 hidden）。
      expect(
        horizontal.right,
        closeTo(vertical.left, 0.01),
        reason: '横条右侧让出 18',
      );

      final Rect verticalThumb = _paintedThumbRect(
        tester,
        _bar('original', Axis.vertical),
      );
      final Rect horizontalThumb = _paintedThumbRect(
        tester,
        _bar('original', Axis.horizontal),
      );
      expect(verticalThumb.width, 10 - 4);
      expect(horizontalThumb.height, 12 - 4);
      // `_createSlider` 把 slider 居中在 track 内；端口圆角内缩在 slider 上对称。
      expect(verticalThumb.left, closeTo(18 - verticalThumb.right, 0.01));
      expect(horizontalThumb.top, closeTo(20 - horizontalThumb.bottom, 0.01));

      // 点箭头：一个滚轮档位 × sensitivity 2 = 100px。
      scroll.setScrollPosition(top: 300);
      await tester.pump();
      await tester.tapAt(Offset(vertical.center.dx, vertical.top + 5));
      await tester.pump();
      expect(scroll.scrollTop, 200, reason: '上箭头 -100');
    },
  );

  testWidgets('vertical 为 hidden 时横条占满右侧（oppositeScrollbarSize = 0）', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _host(
        SemiDiffEditor(
          originalText: _longText(),
          modifiedText: _longText(),
          useInlineViewWhenSpaceIsLimited: false,
          verticalScrollbarVisibility: ScrollbarVisibility.hidden,
          horizontalScrollbarVisibility: ScrollbarVisibility.visible,
        ),
      ),
    );
    await _settle(tester);

    final Finder vertical = _bar('original', Axis.vertical);
    final Finder horizontal = _bar('original', Axis.horizontal);
    expect(vertical, findsOneWidget);
    expect(tester.widget<EditorScrollbar>(vertical).visible, isFalse);
    expect(tester.widget<EditorScrollbar>(horizontal).visible, isTrue);
    expect(
      tester.getRect(horizontal).right,
      closeTo(tester.getRect(vertical).right, 0.01),
      reason: 'vertical hidden → 横条不再让出垂直轨道条带',
    );
  });

  testWidgets('inline（unified）与 true-inline 回退 pane 同样转发滚动条尺寸', (
    WidgetTester tester,
  ) async {
    final List<String> modifiedLines = <String>[
      for (int i = 0; i < 200; i++) i == 100 ? 'CHANGED' : '${'x' * 400} $i',
    ];
    Future<void> pump({required bool useTrueInlineView}) async {
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: _longText(),
            modifiedText: modifiedLines.join('\n'),
            renderSideBySide: false,
            useTrueInlineView: useTrueInlineView,
            verticalScrollbarVisibility: ScrollbarVisibility.visible,
            horizontalScrollbarVisibility: ScrollbarVisibility.visible,
            verticalScrollbarSize: 18,
            verticalSliderSize: 10,
            horizontalScrollbarSize: 20,
            horizontalSliderSize: 12,
            verticalHasArrows: true,
            mouseWheelScrollSensitivity: 2,
          ),
        ),
      );
      await _settle(tester);
    }

    for (final bool trueInline in <bool>[false, true]) {
      await pump(useTrueInlineView: trueInline);
      final EditorScrollbar vertical = _widget(
        tester,
        'unified',
        Axis.vertical,
      );
      final EditorScrollbar horizontal = _widget(
        tester,
        'unified',
        Axis.horizontal,
      );
      expect(vertical.thickness, 18, reason: 'trueInline=$trueInline');
      expect(vertical.sliderThickness, 10);
      expect(horizontal.thickness, 20, reason: 'trueInline=$trueInline');
      expect(horizontal.sliderThickness, 12);
      // inline 唯一可见的子编辑器是 modified → 竖向箭头强制关闭。
      expect(vertical.hasArrows, isFalse, reason: 'trueInline=$trueInline');
      expect(vertical.arrowSize, 11);
      expect(vertical.arrowScrollStep, 100);
      expect(vertical.arrowColor, SemiCodeTheme.vs.colors.foreground);

      final Rect verticalRect = tester.getRect(_bar('unified', Axis.vertical));
      final Rect horizontalRect = tester.getRect(
        _bar('unified', Axis.horizontal),
      );
      expect(verticalRect.width, 18);
      expect(horizontalRect.height, 20);
      expect(horizontalRect.right, closeTo(verticalRect.left, 0.01));

      final Rect verticalThumb = _paintedThumbRect(
        tester,
        _bar('unified', Axis.vertical),
      );
      expect(verticalThumb.width, 10 - 4);
    }
  });
}
