// Widget-level behaviour of the remaining `contrib/find` commands (upstream
// VS Code `bfbf12b35b9`,
// `src/vs/editor/contrib/find/browser/findController.ts`):
//
//   * `editor.actions.findWithArgs` — `StartFindWithArgsAction.run`: the
//     argument object becomes the new find/replace state; a `replaceString`
//     reveals the replace row; without a `searchString` argument the search
//     string is seeded from the selection while empty.
//   * `togglePreserveCase` — `TogglePreserveCaseCommand`:
//     `_state.change({ preserveCase: !preserveCase }, false)`, so the next
//     replace keeps the matched text's casing.
//   * `editor.action.nextSelectionMatchFindAction` /
//     `editor.action.previousSelectionMatchFindAction` —
//     `SelectionMatchFindAction.run`: seed the search string with
//     `getSelectionSearchString(editor, 'single', false)` and navigate; a
//     hidden widget is revealed by `controller.start` first.
//   * `editor.action.goToMatchFindAction` — `MoveToMatchFindAction.run`: jump
//     to a match number between 1 and `matchesCount` (negative counts from the
//     end). The port takes that number as the command argument; without one
//     it opens the minimal quick input box (see
//     `find_goto_match_ui_test.dart`).
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _replaceKey = ValueKey<String>('monaco-find-replace');

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  required String text,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 500,
          height: 240,
          child: SemiCodeEditor(controller: controller, focusNode: focus),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

String _searchText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(_searchKey))
    .controller!
    .text;

String _replaceText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(_replaceKey))
    .controller!
    .text;

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('findWithArgs applies the argument state and reveals replace', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester, text: 'Foo foo\nFoo');

    // `searchString` + `isCaseSensitive`: only the lowercase `foo` matches.
    expect(
      harness.controller.executeCommand(
        'editor.actions.findWithArgs',
        <String, Object?>{'searchString': 'foo', 'isCaseSensitive': true},
      ),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'foo');
    // `StartFindWithArgsAction` researches without moving the cursor
    // (`moveCursor: false`), so the selection is not on the match yet.
    expect(find.text('0/1'), findsOneWidget);

    // `replaceString` is `isReplaceRevealed`: the replace row is revealed and
    // seeded, while the existing search string is kept.
    expect(
      harness.controller.executeCommand(
        'editor.actions.findWithArgs',
        <String, Object?>{'replaceString': 'bar'},
      ),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_replaceKey), findsOneWidget);
    expect(_replaceText(tester), 'bar');
    expect(_searchText(tester), 'foo');
  });

  testWidgets('findWithArgs without a searchString seeds the selection', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester, text: 'bar baz bar');
    harness.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();

    // `seedSearchStringFromSelection: 'single'` because no `searchString`
    // argument was given and the find state is empty.
    expect(
      harness.controller.executeCommand('editor.actions.findWithArgs'),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'bar');
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isTrue,
    );
  });

  testWidgets('togglePreserveCase re-cases the static replacement', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester, text: 'Foo foo Foo');

    // Case-insensitive find + static replacement: every match is replaced.
    expect(
      harness.controller.executeCommand(
        'editor.actions.findWithArgs',
        <String, Object?>{'searchString': 'foo', 'replaceString': 'bar'},
      ),
      isTrue,
    );
    await tester.pump();
    expect(_replaceText(tester), 'bar');

    // `togglePreserveCase` flips `preserveCase` (upstream
    // `_state.change({ preserveCase: !preserveCase }, false)`).
    expect(
      harness.controller.executeCommand('togglePreserveCase'),
      isTrue,
    );
    await tester.pump();

    expect(harness.controller.executeCommand('editor.action.replaceAll'), isTrue);
    await tester.pump();
    // `buildReplaceStringWithCasePreserved`: `Foo` -> `Bar`, `foo` -> `bar`.
    expect(harness.controller.value, 'Bar bar Bar');
  });

  testWidgets('selection-match commands seed the selection and navigate', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester, text: 'bar foo bar');
    harness.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();
    expect(find.byKey(_searchKey), findsNothing);

    expect(
      harness.controller.executeCommand(
        'editor.action.nextSelectionMatchFindAction',
      ),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'bar');
    expect(
      harness.controller.primarySelection,
      Selection(1, 9, 1, 12),
    );

    expect(
      harness.controller.executeCommand(
        'editor.action.previousSelectionMatchFindAction',
      ),
      isTrue,
    );
    await tester.pump();
    expect(
      harness.controller.primarySelection,
      Selection(1, 1, 1, 4),
    );
  });

  testWidgets('goToMatchFind jumps to the given match number', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester, text: 'foo x foo y foo');
    expect(harness.controller.executeCommand('actions.find'), isTrue);
    await tester.pump();
    await tester.enterText(find.byKey(_searchKey), 'foo');
    await tester.pump();

    // `toFindMatchIndex('2')` -> zero-based 1.
    expect(
      harness.controller.executeCommand(
        'editor.action.goToMatchFindAction',
        2,
      ),
      isTrue,
    );
    await tester.pump();
    expect(harness.controller.primarySelection, Selection(1, 7, 1, 10));

    // `toFindMatchIndex(-1)` -> the last match.
    expect(
      harness.controller.executeCommand(
        'editor.action.goToMatchFindAction',
        '-1',
      ),
      isTrue,
    );
    await tester.pump();
    expect(harness.controller.primarySelection, Selection(1, 13, 1, 16));

    // An out-of-range number is invalid upstream (`toFindMatchIndex` returns
    // undefined) and leaves the current match alone.
    expect(
      harness.controller.executeCommand(
        'editor.action.goToMatchFindAction',
        99,
      ),
      isTrue,
    );
    await tester.pump();
    expect(harness.controller.primarySelection, Selection(1, 13, 1, 16));
  });

  testWidgets('Ctrl+F3 runs the selection-match command on Windows', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final _Harness harness = await _pumpEditor(tester, text: 'bar foo bar');
    harness.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    harness.focus.requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.byKey(_searchKey), findsOneWidget);
    expect(_searchText(tester), 'bar');
    expect(harness.controller.primarySelection, Selection(1, 9, 1, 12));
    debugDefaultTargetPlatformOverride = null;
  });
}
