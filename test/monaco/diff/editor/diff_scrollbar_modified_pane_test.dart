// Upstream `DiffEditorEditors` builds both inner editors from the diff
// editor's construction options and then adjusts each side
// (`editor/browser/widget/diffEditor/components/diffEditorEditors.ts`):
//
//   _adjustOptionsForRightHandSide (:166-177)
//     result.scrollbar!.verticalHasArrows = false;
//     result.extraEditorClassName = 'modified-in-monaco-diff-editor';
//
// `diffEditor/style.css:313-323` keys off that class: the modified editor's
// pressed slider is `rgba(171, 171, 171, .4)` in `vs` / `vs-dark` and
// `background: none` in `hc-black` / `hc-light`. Every other slider state
// keeps the base rules (`base/browser/ui/scrollbar/media/scrollbars.css:67-81`):
// the slider takes `scrollbarSlider.background` / `.hoverBackground` /
// `.activeBackground`, whose defaults live in
// `platform/theme/common/colors/miscColors.ts:56-70`.
//
// The port used to give both panes the requested arrows and thumbs derived
// from `editor.foreground` at a fixed alpha, with no pressed colour at all.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

/// `.modified-in-monaco-diff-editor .slider.active` (`style.css:321`).
const Color _modifiedSliderActive = Color(0x66ABABAB);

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

String _longText() =>
    <String>[for (int i = 0; i < 200; i++) '${'x' * 400} $i'].join('\n');

Finder _bar(String side, Axis axis) => find.byKey(
  ValueKey<String>(
    'diff-${axis == Axis.vertical ? 'vertical' : 'horizontal'}-scrollbar-$side',
  ),
);

EditorScrollbar _widget(WidgetTester tester, String side, Axis axis) =>
    tester.widget<EditorScrollbar>(_bar(side, axis));

Rect _paintedThumbRect(WidgetTester tester, Finder bar) =>
    _paintedThumb(tester, bar).$1.outerRect;

/// The rect and paint of the thumb's `drawRRect`.
(RRect, Paint) _paintedThumb(WidgetTester tester, Finder bar) {
  final CustomPaint customPaint = tester.widget<CustomPaint>(
    find.descendant(of: bar, matching: find.byType(CustomPaint)).first,
  );
  final TestRecordingCanvas canvas = TestRecordingCanvas();
  customPaint.painter!.paint(canvas, tester.getSize(bar));
  final RecordedInvocation draw = canvas.invocations.firstWhere(
    (RecordedInvocation invocation) =>
        invocation.invocation.memberName == #drawRRect,
  );
  final List<Object?> args = draw.invocation.positionalArguments;
  return (args[0] as RRect, args[1] as Paint);
}

/// `Paint.color` round-trips through float32 components, so `Color ==` on the
/// read-back value is unreliable; compare the packed 8-bit value instead.
int _paintedColor(WidgetTester tester, Finder bar) =>
    _paintedThumb(tester, bar).$2.color.toARGB32();

List<CodiconIcon> _arrowIcons(WidgetTester tester, Finder within) => tester
    .widgetList<CodiconIcon>(
      find.descendant(of: within, matching: find.byType(CodiconIcon)),
    )
    .toList(growable: false);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Widget _split({SemiCodeTheme? theme, bool horizontalArrows = false}) =>
    SemiDiffEditor(
      originalText: _longText(),
      modifiedText: _longText(),
      useInlineViewWhenSpaceIsLimited: false,
      theme: theme ?? SemiCodeTheme.vs,
      verticalScrollbarVisibility: ScrollbarVisibility.visible,
      horizontalScrollbarVisibility: ScrollbarVisibility.visible,
      verticalHasArrows: true,
      horizontalHasArrows: horizontalArrows,
    );

void main() {
  group('_adjustOptionsForRightHandSide: verticalHasArrows = false', () {
    testWidgets('split：竖向箭头只到 original pane，横条不受影响', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(_split(horizontalArrows: true)));
      await _settle(tester);

      expect(_widget(tester, 'original', Axis.vertical).hasArrows, isTrue);
      expect(
        _widget(tester, 'modified', Axis.vertical).hasArrows,
        isFalse,
        reason: 'diffEditorEditors.ts:175 对 modified 强制关闭',
      );
      expect(_widget(tester, 'original', Axis.horizontal).hasArrows, isTrue);
      expect(
        _widget(tester, 'modified', Axis.horizontal).hasArrows,
        isTrue,
        reason: '上游只调整 verticalHasArrows',
      );

      // 箭头带：original 两个 codicon，modified 一个都没有。
      expect(
        _arrowIcons(tester, _bar('original', Axis.vertical)),
        hasLength(2),
      );
      expect(_arrowIcons(tester, _bar('modified', Axis.vertical)), isEmpty);

      // `ScrollbarState._computeValues` 从可表示轨道里减去 2 * arrowSize：
      // original 拇指从 arrowSize(11) 起，modified 从轨道顶端起。
      final Rect originalThumb = _paintedThumbRect(
        tester,
        _bar('original', Axis.vertical),
      );
      final Rect modifiedThumb = _paintedThumbRect(
        tester,
        _bar('modified', Axis.vertical),
      );
      // 拇指矩形是 CustomPaint 的本地坐标。
      expect(originalThumb.top, closeTo(11, 0.01));
      expect(modifiedThumb.top, closeTo(0, 0.01));
    });

    testWidgets(
      'inline（DiffEditorPane 与 true-inline 回退）：唯一可见编辑器是 modified，箭头关闭',
      (WidgetTester tester) async {
        for (final bool trueInline in <bool>[false, true]) {
          await tester.pumpWidget(
            _host(
              SemiDiffEditor(
                originalText: _longText(),
                modifiedText: _longText(),
                renderSideBySide: false,
                useTrueInlineView: trueInline,
                verticalScrollbarVisibility: ScrollbarVisibility.visible,
                horizontalScrollbarVisibility: ScrollbarVisibility.visible,
                verticalHasArrows: true,
                horizontalHasArrows: true,
              ),
            ),
          );
          await _settle(tester);

          final EditorScrollbar vertical = _widget(
            tester,
            'unified',
            Axis.vertical,
          );
          expect(vertical.hasArrows, isFalse, reason: 'trueInline=$trueInline');
          expect(
            _widget(tester, 'unified', Axis.horizontal).hasArrows,
            isTrue,
            reason: 'trueInline=$trueInline',
          );
          expect(_arrowIcons(tester, _bar('unified', Axis.vertical)), isEmpty);
        }
      },
    );
  });

  group('slider 颜色：scrollbars.css:71-81 + .modified-in-monaco-diff-editor .slider.active', () {
    testWidgets(
      'vs：两 pane 都用 scrollbarSlider.background/hoverBackground；modified 的 active 为 rgba(171,171,171,.4)',
      (WidgetTester tester) async {
        await tester.pumpWidget(_host(_split()));
        await _settle(tester);

        const Color slider = Color(0x66646464); // #646464 @ .4
        const Color hover = Color(0xB3646464); // #646464 @ .7
        const Color active = Color(0x99000000); // #000000 @ .6
        for (final String side in <String>['original', 'modified']) {
          for (final Axis axis in Axis.values) {
            final EditorScrollbar bar = _widget(tester, side, axis);
            expect(bar.thumbColor, slider, reason: '$side $axis');
            expect(bar.thumbHoverColor, hover, reason: '$side $axis');
            expect(
              bar.thumbActiveColor,
              side == 'modified' ? _modifiedSliderActive : active,
              reason: '$side $axis',
            );
          }
        }
        // 箭头仍继承 editor.foreground，不随拇指色。
        expect(
          _widget(tester, 'modified', Axis.vertical).arrowColor,
          SemiCodeTheme.vs.colors.foreground,
        );
      },
    );

    testWidgets('vs-dark：主题 active 为 #BFBFBF@.4，modified 覆盖与主题无关', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_host(_split(theme: SemiCodeTheme.vsDark)));
      await _settle(tester);

      const Color slider = Color(0x66797979); // #797979 @ .4
      const Color active = Color(0x66BFBFBF); // #BFBFBF @ .4
      final EditorScrollbar original = _widget(
        tester,
        'original',
        Axis.vertical,
      );
      final EditorScrollbar modified = _widget(
        tester,
        'modified',
        Axis.vertical,
      );
      expect(original.thumbColor, slider);
      expect(modified.thumbColor, slider);
      expect(original.thumbActiveColor, active);
      expect(modified.thumbActiveColor, _modifiedSliderActive);
    });

    testWidgets('调色板未定义 scrollbarSlider.* 时回退前景色 alpha（同 MonacoEditorView）', (
      WidgetTester tester,
    ) async {
      final SemiCodeTheme theme = SemiCodeTheme.fromColors(
        0xFFFFFFFF,
        0xFF112233,
      );
      await tester.pumpWidget(_host(_split(theme: theme)));
      await _settle(tester);

      final Color fallback = theme.colors.foreground;
      final EditorScrollbar original = _widget(
        tester,
        'original',
        Axis.vertical,
      );
      final EditorScrollbar modified = _widget(
        tester,
        'modified',
        Axis.vertical,
      );
      for (final EditorScrollbar bar in <EditorScrollbar>[original, modified]) {
        expect(bar.thumbColor, fallback.withValues(alpha: 0.32));
        expect(bar.thumbHoverColor, fallback.withValues(alpha: 0.62));
      }
      expect(
        original.thumbActiveColor,
        original.thumbHoverColor,
        reason: '主题无 active 色 → 回退 hover',
      );
      expect(modified.thumbActiveColor, _modifiedSliderActive);
    });

    testWidgets(
      'hc-black / hc-light：modified 的 .slider.active 为 none，original 用主题 active（contrastBorder）',
      (WidgetTester tester) async {
        for (final SemiCodeTheme theme in <SemiCodeTheme>[
          SemiCodeTheme.hcBlack,
          SemiCodeTheme.hcLight,
        ]) {
          await tester.pumpWidget(_host(_split(theme: theme)));
          await _settle(tester);

          final EditorScrollbar original = _widget(
            tester,
            'original',
            Axis.vertical,
          );
          final EditorScrollbar modified = _widget(
            tester,
            'modified',
            Axis.vertical,
          );
          expect(
            original.thumbActiveColor,
            theme.colors.scrollbarSliderActive,
            reason: '${theme.themeColors.length}',
          );
          expect(
            modified.thumbActiveColor,
            const Color(0x00000000),
            reason: 'style.css:322-323 `background: none`',
          );
          expect(original.thumbColor, theme.colors.scrollbarSlider);
          expect(modified.thumbColor, theme.colors.scrollbarSlider);
        }
      },
    );

    testWidgets(
      '拖动时绘制的颜色：modified 画 rgba(171,171,171,.4)，original 画主题 active',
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
              verticalHasArrows: true,
            ),
          ),
        );
        await _settle(tester);

        Finder originalBar = _bar('original', Axis.vertical);
        Finder modifiedBar = _bar('modified', Axis.vertical);
        // 静止：两 pane 都画 scrollbarSlider.background。
        expect(_paintedColor(tester, originalBar), 0x66646464);
        expect(_paintedColor(tester, modifiedBar), 0x66646464);

        // 拇指矩形是 CustomPaint 本地坐标，换算到全局再按下。
        final Rect thumb = _paintedThumbRect(
          tester,
          modifiedBar,
        ).shift(tester.getRect(modifiedBar).topLeft);
        final TestGesture gesture = await tester.startGesture(thumb.center);
        await tester.pump();
        expect(
          _paintedColor(tester, modifiedBar),
          0x66ABABAB,
          reason: '按下拖动 = .slider.active',
        );
        expect(
          _paintedColor(tester, originalBar),
          0x66646464,
          reason: '`.slider.active` 只作用于被按下的那个 slider',
        );

        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        expect(scroll.scrollTop, greaterThan(0));
        await gesture.up();
        await tester.pump();
        // 松手回到静止色。
        expect(_paintedColor(tester, modifiedBar), 0x66646464);
        expect(_paintedColor(tester, originalBar), 0x66646464);

        // original 自己的 slider 被按下：主题 scrollbarSlider.activeBackground
        // （light `#000000` @ .6）。
        final Rect originalThumb = _paintedThumbRect(
          tester,
          originalBar,
        ).shift(tester.getRect(originalBar).topLeft);
        final TestGesture originalGesture = await tester.startGesture(
          originalThumb.center,
        );
        await tester.pump();
        expect(_paintedColor(tester, originalBar), 0x99000000);
        expect(_paintedColor(tester, modifiedBar), 0x66646464);
        await originalGesture.up();
        await tester.pump();
        expect(_paintedColor(tester, originalBar), 0x66646464);
      },
    );

    testWidgets('inline unified pane 同样带 modified 的 active 覆盖', (
      WidgetTester tester,
    ) async {
      for (final bool trueInline in <bool>[false, true]) {
        await tester.pumpWidget(
          _host(
            SemiDiffEditor(
              originalText: _longText(),
              modifiedText: _longText(),
              renderSideBySide: false,
              useTrueInlineView: trueInline,
              verticalScrollbarVisibility: ScrollbarVisibility.visible,
            ),
          ),
        );
        await _settle(tester);

        final EditorScrollbar vertical = _widget(
          tester,
          'unified',
          Axis.vertical,
        );
        expect(vertical.thumbColor, SemiCodeTheme.vs.colors.scrollbarSlider);
        expect(vertical.thumbActiveColor, _modifiedSliderActive);
      }
    });
  });
}
