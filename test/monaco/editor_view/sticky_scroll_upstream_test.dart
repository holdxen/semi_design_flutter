// Upstream-derived tests for `contrib/stickyScroll` (MON-F-55).
//
// Semantics come from VS Code
// `src/vs/editor/contrib/stickyScroll/browser/stickyScroll.ts`,
// `stickyScrollWidget.ts` and `stickyScrollProvider.ts`:
//   * the widget renders at most `min(maxLineCount(1..20), 25% of the
//     viewport height / lineHeight)` scope headers that scrolled past the
//     viewport top (`findScrollWidgetState`, `_onDidResize`);
//   * `defaultModel: 'indentationModel'` uses the indentation heuristic and
//     skips the folding-model fallback (`StickyModelProvider`);
//   * `scrollWithEditor` moves the sticky line text with the horizontal
//     scroll (`stickyScrollWidget._updateScrollLeftPosition`);
//   * clicking a sticky line selects and reveals it
//     (`StickyScrollController._revealPosition`);
//   * `editorStickyScrollHover.background` paints the hovered line, and the
//     folding icon follows `showFoldingControls` (`_renderFoldingIconForLine`).

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child, {double width = 400, double height = 160}) =>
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

/// 12 lines with two nesting levels:
/// `class A {` / `  void f() {` / 8 indented statements / `  }` / `}`.
const List<String> _nestedLines = <String>[
  'class A {',
  '  void f() {',
  '    a();',
  '    b();',
  '    c();',
  '    d();',
  '    e();',
  '    f();',
  '    g();',
  '  }',
  '}',
  '',
];

String _nestedText() => _nestedLines.join('\n');

const List<FoldingRegion> _nestedFolds = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 11),
  FoldingRegion(startLine: 2, endLine: 10),
];

final RegExp _stickyRowKey = RegExp(r'^monaco-sticky-line-\d+$');

Finder _stickyRows() => find.byWidgetPredicate(
  (Widget widget) =>
      widget.key is ValueKey<String> &&
      _stickyRowKey.hasMatch((widget.key! as ValueKey<String>).value),
);

Finder _stickyRow(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-$line'));

Finder _stickyLineText(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-text-$line'));

Future<void> _mount(
  WidgetTester tester, {
  required MonacoEditorController controller,
  required EditorScrollState scroll,
  List<FoldingRegion> folds = _nestedFolds,
  MonacoEditorOptions? options,
}) async {
  controller.options = options ?? MonacoEditorOptions(stickyScroll: true);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        foldingRegions: folds,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('stickyScroll:false renders no sticky widget', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      options: MonacoEditorOptions(stickyScroll: false),
    );
    scroll.setScrollPosition(top: 90);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
      findsNothing,
    );
  });

  testWidgets('folding model sticks the enclosing headers above the viewport',
      (WidgetTester tester) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(tester, controller: controller, scroll: scroll);

    // Scroll line 5 to the top: both headers (1 and 2) scrolled past.
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();
    expect(_stickyRows().evaluate().length, 2);
    expect(_stickyRow(1), findsOneWidget);
    expect(_stickyRow(2), findsOneWidget);
  });

  testWidgets('maxLineCount caps the number of sticky rows', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      options: MonacoEditorOptions(
        stickyScroll: true,
        extraOptions: <String, Object?>{
          'stickyScroll': <String, Object?>{'maxLineCount': 1},
        },
      ),
    );
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();
    expect(_stickyRows().evaluate().length, 1);
  });

  testWidgets('maxLineCount is clamped to the upstream 1..20 range', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      options: MonacoEditorOptions(
        stickyScroll: true,
        extraOptions: <String, Object?>{
          // 0 clamps up to 1.
          'stickyScroll': <String, Object?>{'maxLineCount': 0},
        },
      ),
    );
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();
    expect(_stickyRows().evaluate().length, 1);
  });

  testWidgets('defaultModel indentationModel uses the indentation heuristic',
      (WidgetTester tester) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    // No folding regions: only the indentation model can produce rows.
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      folds: const <FoldingRegion>[],
      options: MonacoEditorOptions(
        stickyScroll: true,
        extraOptions: <String, Object?>{
          'stickyScroll': <String, Object?>{'defaultModel': 'indentationModel'},
        },
      ),
    );
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();
    expect(_stickyRow(1), findsOneWidget);
    expect(_stickyRow(2), findsOneWidget);
  });

  testWidgets('clicking a sticky row selects and reveals that scope head', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(tester, controller: controller, scroll: scroll);
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();

    await tester.tap(_stickyRow(2));
    await tester.pump();

    expect(controller.primarySelection.getPosition().lineNumber, 2);
    // `_revealPosition` puts the scope header at the top of the viewport.
    expect(scroll.scrollTop, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hovering a sticky row paints editorStickyScrollHover.background',
      (WidgetTester tester) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(tester, controller: controller, scroll: scroll);
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();

    final TestGesture gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: tester.getCenter(_stickyRow(2)));
    await tester.pump();

    final Container background = tester.widget<Container>(
      find.byKey(const ValueKey<String>('monaco-sticky-line-bg-2')),
    );
    expect(background.color, isNotNull);

    await gesture.moveTo(Offset.zero);
    await tester.pump();
    expect(
      tester
          .widget<Container>(
            find.byKey(const ValueKey<String>('monaco-sticky-line-bg-2')),
          )
          .color,
      isNull,
    );
    await gesture.removePointer();
  });

  testWidgets('the folding icon toggles the fold (`showFoldingControls: always`)',
      (WidgetTester tester) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    // `showFoldingControls: 'always'` renders the icon for expanded regions
    // (`_renderFoldingIconForLine`).
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      options: MonacoEditorOptions(
        stickyScroll: true,
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    scroll.setScrollPosition(top: 4 * 19.0);
    await tester.pump();
    final Finder foldIcon =
        find.byKey(const ValueKey<String>('monaco-sticky-fold-2'));
    expect(foldIcon, findsOneWidget);
    // Expanded region header shows the expanded chevron.
    expect(
      find.descendant(of: foldIcon, matching: find.text('▾')),
      findsOneWidget,
    );

    await tester.tap(foldIcon);
    await tester.pump();
    // Tapping collapses the fold, so the icon switches to the collapsed glyph.
    expect(
      find.descendant(of: foldIcon, matching: find.text('▸')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrollWithEditor:false keeps sticky text independent of the '
      'horizontal scroll', (WidgetTester tester) async {
    final MonacoEditorController controller =
        MonacoEditorController(text: _nestedText());
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(
      tester,
      controller: controller,
      scroll: scroll,
      options: MonacoEditorOptions(
        stickyScroll: true,
        extraOptions: <String, Object?>{
          'stickyScroll': <String, Object?>{'scrollWithEditor': false},
        },
      ),
    );
    scroll.setScrollPosition(top: 4 * 19.0, left: 40);
    await tester.pump();

    final Transform textTransform =
        tester.widget<Transform>(_stickyLineText(2));
    expect(textTransform.transform.getTranslation().x, 0);
  });

  testWidgets('scrollWithEditor:true follows the horizontal scroll',
      (WidgetTester tester) async {
    // Long lines so the horizontal scroll offset is not clamped to 0.
    final List<String> lines = <String>[
      'class A { // ${'x' * 120}',
      '  void f() { // ${'y' * 120}',
      for (int i = 0; i < 8; i++) '    call$i(); // ${'z' * 120}',
      '  }',
      '}',
    ];
    final MonacoEditorController controller =
        MonacoEditorController(text: lines.join('\n'));
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await _mount(tester, controller: controller, scroll: scroll);
    scroll.setScrollPosition(top: 4 * 19.0, left: 40);
    await tester.pump();

    final Transform textTransform =
        tester.widget<Transform>(_stickyLineText(2));
    expect(textTransform.transform.getTranslation().x, -40);
  });
}
