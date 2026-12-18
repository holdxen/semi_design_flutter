// Behaviour of the sticky-scroll focus commands
// (`contrib/stickyScroll/browser/stickyScrollActions.ts`).
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts`:
//   * `focus()` — no-op while already focused; sets
//     `_focusedStickyElementIndex = lineNumbers.length - 1` (the last, innermost
//     row);
//   * `focusNext()` — only while `index < lineNumberCount - 1`;
//   * `focusPrevious()` — only while `index > 0`;
//   * `goToFocused()` — reveals `{ lineNumber: lineNumbers[index], column: 1 }`,
//     sets that collapsed selection and focuses the editor;
//   * `selectEditor()` — focuses the editor (the focus tracker blur handler
//     clears `stickyScrollFocused`);
//   * `ToggleStickyScroll` — `if (isFocused) editor.focus()` after toggling.
//
// The sticky rows come from the indentation model of the nested fixture used by
// `sticky_scroll_interaction_test.dart`; scrolling into the inner scope makes
// `root` (line 1) and `child` (line 2) sticky.
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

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

ValueKey<String> _stickyRowBackgroundKey(int line) =>
    ValueKey<String>('monaco-sticky-line-bg-$line');

/// `root > child > a..e > end > end`; the indentation model chooses lines 1 and
/// 2 once the viewport is scrolled into the inner scope.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

({MonacoEditorController controller, EditorScrollState scroll, FocusNode focus})
_build() {
  return (
    controller: MonacoEditorController(text: _nestedText),
    scroll: EditorScrollState(),
    focus: FocusNode(),
  );
}

Future<void> _mount(
  WidgetTester tester,
  MonacoEditorController controller,
  EditorScrollState scroll,
  FocusNode focus, {
  bool scrollIntoInnerScope = true,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        scrollState: scroll,
        focusNode: focus,
        theme: SemiCodeTheme.vs,
      ),
    ),
  );
  await tester.pump();
  if (scrollIntoInnerScope) {
    scroll.setScrollPosition(top: 100);
    await tester.pump();
  }
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  testWidgets('focusStickyScroll focuses the last sticky row and '
      'goToFocusedStickyScrollLine reveals it', (WidgetTester tester) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);
    expect(find.byKey(_stickyScrollKey), findsOneWidget);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    // `focus()` starts at the last (innermost) row: `child` is line 2.
    expect(state.focus.hasFocus, isTrue);
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(2, 1)),
    );
    expect(state.focus.hasFocus, isTrue);
  });

  testWidgets('selectPreviousStickyScrollLine moves one row up', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    state.controller.executeCommand(
      MonacoViewCommands.selectPreviousStickyScrollLine,
    );
    await tester.pump();
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
  });

  testWidgets('selectNextStickyScrollLine does not move past the last row', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    state.controller.executeCommand(
      MonacoViewCommands.selectNextStickyScrollLine,
    );
    await tester.pump();
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(2, 1)),
    );
  });

  testWidgets('selectEditor returns focus to the editor and clears '
      'stickyScrollFocused', (WidgetTester tester) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    state.controller.executeCommand(MonacoViewCommands.selectEditor);
    await tester.pump();
    expect(state.focus.hasFocus, isTrue);
    // `stickyScrollFocused` is false again: the go-to command declines and the
    // selection stays at the initial caret.
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
  });

  testWidgets('the focused row is painted with the sticky hover background', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    Color? rowBackground(int line) {
      final Container container = tester.widget<Container>(
        find.byKey(_stickyRowBackgroundKey(line)),
      );
      return container.color;
    }

    expect(rowBackground(1), isNull);
    expect(rowBackground(2), isNull);
    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    // Upstream focuses the sticky line DOM node (browser focus outline); the
    // port marks the focused row with the sticky hover background instead.
    expect(rowBackground(2), isNotNull);
    expect(rowBackground(1), isNull);
  });

  testWidgets('the keyboard goes to the sticky rows while focused', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    expect(state.focus.hasFocus, isTrue);

    // UpArrow → `editor.action.selectPreviousStickyScrollLine`.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    // The editor caret must not have moved: the sticky focus owns the arrows.
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
    // Enter → `editor.action.goToFocusedStickyScrollLine` reveals row 1 (root).
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
    expect(state.focus.hasFocus, isTrue);

    // Focus again and press Escape: focus returns to the editor and the sticky
    // focus state is dropped (subsequent arrows move the caret again).
    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(state.focus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(2, 1)),
    );
  });

  testWidgets('toggleStickyScroll takes focus back to the editor while sticky '
      'scroll is focused', (WidgetTester tester) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    await _mount(tester, state.controller, state.scroll, state.focus);

    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    state.controller.executeCommand(MonacoViewCommands.toggleStickyScroll);
    await tester.pump();
    expect(state.focus.hasFocus, isTrue);
    expect(find.byKey(_stickyScrollKey), findsNothing);
    // No sticky rows are focused anymore.
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
  });

  testWidgets('focusStickyScroll declines while no sticky row is visible', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      EditorScrollState scroll,
      FocusNode focus,
    })
    state = _build();
    addTearDown(state.controller.dispose);
    addTearDown(state.scroll.dispose);
    addTearDown(state.focus.dispose);
    // Not scrolled: the viewport top is line 1, so `stickyScrollVisible` is
    // false (the upstream precondition of `focusStickyScroll`).
    await _mount(
      tester,
      state.controller,
      state.scroll,
      state.focus,
      scrollIntoInnerScope: false,
    );
    expect(find.byKey(_stickyScrollKey), findsNothing);
    state.controller.executeCommand(MonacoViewCommands.focusStickyScroll);
    await tester.pump();
    state.controller.executeCommand(
      MonacoViewCommands.goToFocusedStickyScrollLine,
    );
    await tester.pump();
    expect(
      state.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
  });
}
