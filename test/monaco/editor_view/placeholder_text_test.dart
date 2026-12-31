// Upstream-derived tests for `contrib/placeholderText`.
//
// Reference: `src/vs/editor/contrib/placeholderText/browser/
// placeholderTextContribution.ts` + `placeholderText.css` and the
// `editor.placeholder.foreground` color registration in
// `placeholderText.contribution.ts`. VS Code's checkout has no
// `contrib/placeholderText/test` directory, so the expectations below are
// derived from that implementation:
//
//   * visible iff `options.placeholder` is non-empty and the model is empty
//     (`observableCodeEditor.valueIsEmpty` = `getValueLength() === 0`);
//   * placed at `contentLeft` / `getTopForLineNumber(0)` (= `padding.top` plus
//     view zones before line 1) and as wide as the content minus the vertical
//     scrollbar;
//   * editor font family / size / line height, `editor.placeholder.foreground`
//     colour, single line with ellipsis and pointer-events none;
//   * it lives in the non-scrolling overlay layer, so scrolling does not move
//     it; changing the option or the model updates it immediately.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';

Widget _host(Widget child, {double width = 520, double height = 240}) =>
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

Finder get _placeholder =>
    find.byKey(const ValueKey<String>('monaco-placeholder'));

Text _placeholderText(WidgetTester tester) => tester.widget<Text>(_placeholder);

Rect _linesViewportRect(WidgetTester tester) =>
    tester.getRect(find.byType(EditorLinesViewport).first);

/// The host's `layoutInfo.contentWidth` (`editorOptions.ts:3071`): the
/// quantity `placeholderTextContribution.ts:61` measures the placeholder in
/// (`contentWidth - verticalScrollbarWidth`), independent of how wide the
/// view's box is.
double _contentWidth(WidgetTester tester) => tester
    .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
    .getLayoutInfo()
    .contentWidth;

void main() {
  testWidgets('shows only while the document is empty', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: 'Start typing'),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(_placeholder, findsOneWidget);
    expect(find.text('Start typing'), findsOneWidget);

    controller.value = 'x';
    await tester.pump();
    expect(_placeholder, findsNothing);
    expect(find.text('Start typing'), findsNothing);

    // Whitespace-only (a newline) is not an empty model upstream:
    // `getValueLength() === 0` is false.
    controller.value = 'x\n';
    await tester.pump();
    expect(_placeholder, findsNothing);

    controller.value = '';
    await tester.pump();
    expect(_placeholder, findsOneWidget);
  });

  testWidgets('null or empty placeholder option renders nothing', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: ''),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    expect(_placeholder, findsNothing);

    controller.options = controller.options.copyWith(placeholder: null);
    await tester.pump();
    expect(_placeholder, findsNothing);

    controller.options = controller.options.copyWith(placeholder: 'Ask AI');
    await tester.pump();
    expect(_placeholder, findsOneWidget);
    expect(find.text('Ask AI'), findsOneWidget);
  });

  testWidgets('is anchored at the content origin plus padding.top and spans '
      'the content width minus the scrollbar', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: 'Start typing', paddingTop: 10),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();

    final Rect viewport = _linesViewportRect(tester);
    final Rect placeholder = tester.getRect(_placeholder);
    // `contentLeft`: the placeholder shares the row content origin (after the
    // gutter; the `EditorLinesViewport` starts at the same content x).
    expect(placeholder.left, moreOrLessEquals(viewport.left, epsilon: 0.01));
    // `getTopForLineNumber(0)` clamps to line 1 -> padding.top.
    expect(placeholder.top, moreOrLessEquals(viewport.top + 10, epsilon: 0.01));
    // `placeholderTextContribution.ts:61`: `info.contentWidth -
    // info.verticalScrollbarWidth`, with `verticalScrollbarWidth` =
    // `scrollbar.verticalScrollbarSize` (14, `editorOptions.ts:3042`).
    expect(
      placeholder.width,
      moreOrLessEquals(_contentWidth(tester) - 14, epsilon: 0.01),
    );

    // `showScrollbars: false` only hides the port's overlay bars: upstream
    // `layoutInfo.verticalScrollbarWidth` stays 14, so the placeholder keeps
    // the reservation.
    controller.options = controller.options.copyWith(showScrollbars: false);
    await tester.pump();
    final Rect placeholderNoScrollbar = tester.getRect(_placeholder);
    expect(
      placeholderNoScrollbar.width,
      moreOrLessEquals(_contentWidth(tester) - 14, epsilon: 0.01),
    );
  });

  testWidgets('view zones before line 1 push the placeholder down', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: 'Start typing', paddingTop: 10),
    );
    addTearDown(controller.dispose);
    final ViewZoneController zones = ViewZoneController();
    addTearDown(zones.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, viewZoneController: zones)),
    );
    await tester.pump();
    final Rect viewport = _linesViewportRect(tester);
    expect(
      tester.getRect(_placeholder).top,
      moreOrLessEquals(viewport.top + 10, epsilon: 0.01),
    );

    // CodeLens/notice rows before line 1 are part of `getTopForLineNumber(0)`
    // upstream, so the placeholder starts below them.
    zones.setZones(<ViewZoneSpec>[
      ViewZoneSpec.beforeLine(1, id: 'notice', heightInPx: 30),
    ]);
    await tester.pump();
    expect(
      tester.getRect(_placeholder).top,
      moreOrLessEquals(viewport.top + 10 + 30, epsilon: 0.01),
    );
  });

  testWidgets('uses the editor font family, size and line height', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(
        placeholder: 'Start typing',
        fontSize: 18,
        lineHeight: 30,
        fontFamily: 'Fira Code, monospace',
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();

    final TextStyle style = _placeholderText(tester).style!;
    expect(style.fontSize, 18);
    expect(style.fontFamily, 'Fira Code');
    expect(style.fontFamilyFallback, <String>['monospace']);
    // CSS `line-height: 30px` on an 18px font -> Flutter height multiplier.
    expect(
      style.height! * style.fontSize!,
      moreOrLessEquals(30, epsilon: 0.01),
    );

    // A dynamic font change rebuilds the overlay with the new metrics.
    controller.options = controller.options.copyWith(
      fontSize: 12,
      lineHeight: 20,
    );
    await tester.pump();
    final TextStyle updated = _placeholderText(tester).style!;
    expect(updated.fontSize, 12);
    expect(
      updated.height! * updated.fontSize!,
      moreOrLessEquals(20, epsilon: 0.01),
    );
  });

  testWidgets('uses editor.placeholder.foreground from the active theme', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(placeholder: 'Start typing'),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
    await tester.pump();
    // `vs` theme's `editor.placeholder.foreground` (upstream default).
    expect(_placeholderText(tester).style!.color, const Color(0x78000000));

    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, theme: SemiCodeTheme.vsDark),
      ),
    );
    await tester.pump();
    // `vs-dark` theme's `editor.placeholder.foreground`.
    expect(_placeholderText(tester).style!.color, const Color(0x57FFFFFF));
  });

  testWidgets(
    'is a single non-wrapping, ellipsized, pointer-transparent line',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        options: MonacoEditorOptions(
          placeholder:
              'A very long placeholder text that must never wrap onto a second '
              'line inside the editor content area',
        ),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      final Text text = _placeholderText(tester);
      expect(text.maxLines, 1);
      expect(text.softWrap, isFalse);
      expect(text.overflow, TextOverflow.ellipsis);
      // `pointer-events: none` + clipped to the content width.
      expect(
        find.ancestor(of: _placeholder, matching: find.byType(IgnorePointer)),
        findsOneWidget,
      );
      expect(
        tester.getRect(_placeholder).width,
        moreOrLessEquals(_contentWidth(tester) - 14, epsilon: 0.01),
      );
    },
  );

  testWidgets('stays at the content top while the editor scrolls', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: '',
      options: MonacoEditorOptions(
        placeholder: 'Start typing',
        paddingTop: 10,
        paddingBottom: 200,
      ),
    );
    addTearDown(controller.dispose);
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, scrollState: scroll),
        height: 100,
      ),
    );
    await tester.pump();
    final Rect viewport = _linesViewportRect(tester);
    final double topBefore = tester.getRect(_placeholder).top;
    expect(topBefore, moreOrLessEquals(viewport.top + 10, epsilon: 0.01));
    expect(scroll.canScrollVertically, isTrue);

    scroll.setScrollPosition(top: 60);
    await tester.pump();
    // The placeholder is an overlay (not part of the scrolled rows): upstream
    // `top = getTopForLineNumber(0)` excludes `scrollTop`.
    expect(
      tester.getRect(_placeholder).top,
      moreOrLessEquals(topBefore, epsilon: 0.01),
    );
    expect(scroll.scrollTop, 60);
  });
}
