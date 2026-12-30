// Sticky scroll interaction and model semantics (MON-F-55).
//
// Upstream references:
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts`
//    (`_revealPosition`, click / shift-click / folding-icon handling,
//    `findScrollWidgetState`, `_readConfiguration`);
//  * `stickyScrollWidget.ts` (`RenderedStickyLine`, `.sticky-line-content:hover`,
//    `_updateScrollLeftPosition` for `scrollWithEditor`);
//  * `stickyScrollProvider.ts` (candidate filtering for hidden ranges);
//  * `stickyScrollModelProvider.ts` (`outlineModel` -> `foldingProviderModel` ->
//    `indentationModel` fallback);
//  * `src/vs/editor/common/config/editorOptions.ts` (option defaults and
//    `maxLineCount` clamp 1..20).
//
// Scope of this file: what the view can own without controller/commands changes
// (click-to-jump + selection, hover highlight, sticky folding-icon click,
// 25%-of-height and `maxLineCount` caps, `scrollWithEditor`, folding-model
// fallback, hidden-line filtering). The sticky-scroll commands
// (`editor.action.focusStickyScroll`, `selectNextStickyScrollLine`, ...) live in
// `commands/` and are reported separately.
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

Widget _host(Widget child, {double width = 500, double height = 240}) =>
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

const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);

ValueKey<String> _stickyRowKey(int line) =>
    ValueKey<String>('monaco-sticky-line-$line');

ValueKey<String> _stickyRowBackgroundKey(int line) =>
    ValueKey<String>('monaco-sticky-line-bg-$line');

ValueKey<String> _stickyLineTextKey(int line) =>
    ValueKey<String>('monaco-sticky-line-text-$line');

ValueKey<String> _stickyFoldIconKey(int line) =>
    ValueKey<String>('monaco-sticky-fold-$line');

/// Every `monaco-sticky-line-N` row key, ignoring the row background and line
/// text keys that share the prefix.
Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  final Key? key = widget.key;
  if (key is! ValueKey<String>) return false;
  final String value = key.value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-fold-');
});

Finder _inSticky(Finder matching) =>
    find.descendant(of: find.byKey(_stickyScrollKey), matching: matching);

/// Model line numbers currently materialised in the viewport rows.
Set<int> _visibleModelLines(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .map((EditorLineWidget widget) => widget.line.lineNumber)
    .toSet();

/// Sticks `root > child > a..e > end > end`; the indentation model chooses
/// lines 1 and 2 once the viewport is scrolled into the inner scope.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

/// Nine indented scopes followed by many lines at the deepest indent, so any
/// scroll position inside the tail is nested under lines 1..8.
String _deepScopeText({int tailLines = 60}) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 0; i < 9; i++) {
    buffer.writeln('${'  ' * i}L$i');
  }
  for (int i = 0; i < tailLines; i++) {
    buffer.writeln('${'  ' * 8}deep $i');
  }
  return buffer.toString();
}

/// Host folding regions indicate scopes that the indentation heuristic cannot
/// recover (`c` at column 0 opens a scope whose children are indented).
const String _foldModelText = 'root\n  a\n  b\nc\n  d\n  e';

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('the sticky overlay is not wrapped in IgnorePointer', (
    WidgetTester tester,
  ) async {
    // Upstream `stickyScrollWidget` is hit-testable: clicks on the line content,
    // the line number, and the folding icon all reach the controller. An outer
    // `IgnorePointer` would make every interaction test below pass a hit-test
    // trap instead of the widget.
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();
    scroll.setScrollPosition(top: 100);
    await tester.pump();

    expect(find.byKey(_stickyScrollKey), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(_stickyScrollKey),
        matching: find.byType(IgnorePointer),
      ),
      findsNothing,
    );
  });

  testWidgets('sticky rows are interactive: a click selects and reveals the '
      'scope line', (WidgetTester tester) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 100);
    await tester.pump();
    expect(find.byKey(_stickyScrollKey), findsOneWidget);

    final double lineHeight = tester
        .getSize(find.byKey(_stickyRowKey(2)))
        .height;
    expect(controller.primarySelection.positionLineNumber, lessThan(2));

    // Clicking the sticky line number behaves like upstream's
    // `getEditorPositionFromNode` fallback: column 1 of that model line.
    await tester.tap(
      _inSticky(
        find.descendant(
          of: find.byKey(_stickyRowKey(2)),
          matching: find.text('2'),
        ),
      ),
    );
    await tester.pump();
    expect(controller.primarySelection.positionLineNumber, 2);
    expect(controller.primarySelection.positionColumn, 1);
    expect(scroll.scrollTop, closeTo(lineHeight, 0.5));
    // Line 2 is now the viewport top; line 2 itself is no longer sticky, only
    // its remaining enclosing scope (line 1) is.
    expect(
      find.descendant(
        of: find.byKey(_stickyScrollKey),
        matching: find.text('root'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a click inside an unstyled sticky line maps to the single '
      'rendered span start column', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 100);
    await tester.pump();

    final Finder stickyRoot = _inSticky(find.text('root'));
    expect(stickyRoot, findsOneWidget);
    // Upstream `StickyScrollWidget.getEditorPositionFromNode` maps the clicked
    // leaf DOM span through `getColumnOfNodeOffset(characterMapping, span, 0)`
    // (`stickyScrollWidget.ts:360-374`, `viewLine.ts:746-756`): the column is
    // the span's *first* column, not the character under the pointer. With no
    // highlighter installed the row is one `Text` span (upstream: one token
    // span), so a click two characters into `root` still lands on column 1.
    // The token-span mapping (and the `charWidth` hit-test under it) is covered
    // by `sticky_scroll_a11y_contextmenu_test.dart`; the shaped (tab /
    // grapheme / emoji) mapping is covered by
    // `sticky_scroll_shaped_column_test.dart`.
    final double charWidth = tester
        .getSize(
          find.descendant(
            of: find.byKey(_stickyRowKey(1)),
            matching: find.text('1'),
          ),
        )
        .width;
    await tester.tapAt(
      tester.getTopLeft(stickyRoot) + Offset(charWidth * 2 + 0.5, 10),
    );
    await tester.pump();

    expect(controller.primarySelection.positionLineNumber, 1);
    expect(controller.primarySelection.positionColumn, 1);
    expect(scroll.scrollTop, 0);
  });

  testWidgets('hovering a sticky row uses editorStickyScrollHover.background', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _nestedText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 100);
    await tester.pump();
    expect(find.byKey(_stickyRowKey(1)), findsOneWidget);

    final TestGesture mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    addTearDown(mouse.removePointer);
    await mouse.addPointer();
    await mouse.moveTo(tester.getCenter(find.byKey(_stickyRowKey(1))));
    await tester.pump();

    final Container hovered = tester.widget<Container>(
      find.byKey(_stickyRowBackgroundKey(1)),
    );
    expect(
      hovered.color,
      const Color(0xFFF0F0F0),
      reason: 'built-in light theme editorStickyScrollHover.background',
    );

    await mouse.moveTo(const Offset(900, 900));
    await tester.pump();
    final Container idle = tester.widget<Container>(
      find.byKey(_stickyRowBackgroundKey(1)),
    );
    expect(idle.color, isNull);
  });

  testWidgets('a sticky folding-icon click toggles the fold region', (
    WidgetTester tester,
  ) async {
    const String text =
        'root\n  one\n    two\n      three\n        four\n          five';
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(
        showFoldingControls: MonacoShowFoldingControls.always,
      ),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 6),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(
      controller.options.showFoldingControls,
      MonacoShowFoldingControls.always,
    );

    scroll.setScrollPosition(top: 90);
    await tester.pump();

    expect(find.byKey(_stickyFoldIconKey(1)), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(_stickyFoldIconKey(1)),
        matching: find.text('▾'),
      ),
      findsOneWidget,
    );
    expect(_visibleModelLines(tester), isNotEmpty);

    await tester.tap(find.byKey(_stickyFoldIconKey(1)));
    await tester.pump();

    // Same fold state as the gutter icon: collapsing 1..6 hides lines 2..6.
    expect(
      _visibleModelLines(tester),
      <int>{1},
      reason: 'the sticky icon must toggle the same fold region as the gutter',
    );
    // Clicking the folding icon must not also run the line-jump.
    expect(controller.primarySelection.positionLineNumber, 1);
    expect(controller.primarySelection.positionColumn, 1);
    expect(scroll.scrollTop, 0);
  });

  testWidgets('folding-model fallback sticks host fold-region headers', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _foldModelText,
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          scrollState: scroll,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 6),
            FoldingRegion(startLine: 4, endLine: 6),
          ],
        ),
      ),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 90);
    await tester.pump();

    // Indentation alone can only recover line 4 for this shape; the
    // `outlineModel` default falls back to the folding model first.
    expect(_inSticky(find.text('root')), findsOneWidget);
    expect(_inSticky(find.text('c')), findsOneWidget);
    expect(_inSticky(find.text('a')), findsNothing);
    expect(_stickyRows(), findsNWidgets(2));
  });

  testWidgets('maxLineCount defaults to 5 sticky lines', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _deepScopeText(),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, scrollState: scroll),
        height: 800,
      ),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 500);
    await tester.pump();

    final double lineHeight = tester
        .getSize(find.byKey(_stickyRowKey(1)))
        .height;
    final int heightCap = ((scroll.viewportHeight / lineHeight) * 0.25).round();
    expect(
      math.min(5, heightCap),
      5,
      reason: 'a tall viewport must expose the full default maxLineCount',
    );

    expect(_stickyRows(), findsNWidgets(5));
    // Outer scopes win: L0..L4 are sticky, L5+ are clipped by the option cap.
    for (int line = 1; line <= 5; line++) {
      expect(
        find.byKey(_stickyRowKey(line)),
        findsOneWidget,
        reason: 'outermost scope header $line must survive the cap',
      );
    }
    for (int line = 6; line <= 9; line++) {
      expect(
        find.byKey(_stickyRowKey(line)),
        findsNothing,
        reason: 'inner scope header $line is beyond maxLineCount',
      );
    }
    expect(_inSticky(find.text('L0')), findsOneWidget);
    expect(_inSticky(find.text('  L1')), findsOneWidget);
  });

  testWidgets('sticky lines are capped at 25% of the editor height', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: _deepScopeText(),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(controller: controller, scrollState: scroll),
        height: 120,
      ),
    );
    await tester.pump();

    scroll.setScrollPosition(top: 500);
    await tester.pump();

    final double lineHeight = tester
        .getSize(find.byKey(_stickyRowKey(1)))
        .height;
    final int heightCap = math.max(
      0,
      ((scroll.viewportHeight / lineHeight) * 0.25).round(),
    );
    expect(heightCap, lessThan(5));
    expect(_stickyRows(), findsNWidgets(math.min(5, heightCap)));
  });

  testWidgets(
    'scrollWithEditor shifts sticky line text with horizontal scroll',
    (WidgetTester tester) async {
      final String text = 'root\n  child\n    ${'x' * 200}\n  end';
      final MonacoEditorController controller = MonacoEditorController(
        text: text,
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, scrollState: scroll)),
      );
      await tester.pump();
      await tester.pump();

      scroll.setScrollPosition(top: 50);
      await tester.pump();
      scroll.setScrollPosition(left: 40);
      await tester.pump();
      expect(scroll.scrollLeft, 40);

      final Transform shifted = tester.widget<Transform>(
        find.byKey(_stickyLineTextKey(1)),
      );
      expect(shifted.transform.getTranslation().x, -40);

      scroll.setScrollPosition(left: 0);
      await tester.pump();
      final Transform unshifted = tester.widget<Transform>(
        find.byKey(_stickyLineTextKey(1)),
      );
      expect(unshifted.transform.getTranslation().x, 0);
    },
  );
}
