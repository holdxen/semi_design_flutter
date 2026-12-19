// `editor.action.goToMatchFindAction` — `MoveToMatchFindAction.run`'s quick
// input.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/find/browser/findController.ts`,
// `MoveToMatchFindAction.run`:
//   * `matchesCount < 1` -> warning notification ("No matches. Try searching
//     for something else.") and no input box;
//   * otherwise `quickInputService.createInputBox()` with placeholder
//     "Type a number to go to a specific match (between 1 and {0})";
//   * `toFindMatchIndex(value)` (ported as `findMatchIndexOfTerm`): a valid
//     number clears `validationMessage` and calls `controller.goToMatch`;
//   * invalid input sets "Please type a number between 1 and {0}" and the
//     accept handler returns early (Enter keeps the box open).
//
// The port renders the input box as a minimal inline overlay; the current
// match's `rangeHighlight` decorations are a documented gap.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _gotoMatchKey = ValueKey<String>('monaco-find-goto-match');
const ValueKey<String> _validationKey = ValueKey<String>(
  'monaco-find-goto-match-validation',
);

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(WidgetTester tester) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'a a a a a',
  );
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

Future<void> _openFind(
  WidgetTester tester,
  _Harness harness, {
  String searchString = 'a',
}) async {
  expect(
    harness.controller.executeCommand(
      'editor.actions.findWithArgs',
      <String, Object?>{'searchString': searchString},
    ),
    isTrue,
  );
  await tester.pump();
  expect(find.byKey(_searchKey), findsOneWidget);
}

void main() {
  testWidgets('the quick input jumps to a valid number and validates others', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    await _openFind(tester, harness);

    // `MoveToMatchFindAction.run` opens the input box (placeholder carries the
    // current `matchesCount`).
    expect(
      harness.controller.executeCommand('editor.action.goToMatchFindAction'),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_gotoMatchKey), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(_gotoMatchKey)).decoration?.hintText,
      '输入数字跳转到指定匹配（1 到 5）',
    );
    expect(find.byKey(_validationKey), findsNothing);

    // `updatePickerAndEditor('3')` -> `toFindMatchIndex` = 2 (zero based):
    // jump to the third match (column 5).
    await tester.enterText(find.byKey(_gotoMatchKey), '3');
    await tester.pump();
    expect(harness.controller.primarySelection.startColumn, 5);
    expect(find.byKey(_validationKey), findsNothing);

    // Out of range: upstream sets the validation message and does not move.
    await tester.enterText(find.byKey(_gotoMatchKey), '9');
    await tester.pump();
    expect(find.byKey(_validationKey), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(_validationKey)).data,
      '请输入 1 到 5 之间的数字',
    );
    expect(harness.controller.primarySelection.startColumn, 5);

    // A valid number again clears the message and jumps (fifth match).
    await tester.enterText(find.byKey(_gotoMatchKey), '5');
    await tester.pump();
    expect(find.byKey(_validationKey), findsNothing);
    expect(harness.controller.primarySelection.startColumn, 9);
  });

  testWidgets('Enter accepts a valid number and an invalid one keeps the box', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    await _openFind(tester, harness);
    expect(
      harness.controller.executeCommand('editor.action.goToMatchFindAction'),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_gotoMatchKey), findsOneWidget);

    // Invalid input: the accept handler returns early, the box stays open.
    await tester.enterText(find.byKey(_gotoMatchKey), 'x');
    await tester.pump();
    expect(find.byKey(_validationKey), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.byKey(_gotoMatchKey), findsOneWidget);

    // A valid number submits: the input box closes, the find bar stays.
    await tester.enterText(find.byKey(_gotoMatchKey), '2');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.byKey(_gotoMatchKey), findsNothing);
    expect(find.byKey(_searchKey), findsOneWidget);
    // Second match (column 3).
    expect(harness.controller.primarySelection.startColumn, 3);
  });

  testWidgets('no matches warns instead of opening the input box', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    await _openFind(tester, harness, searchString: 'zzz');

    expect(
      harness.controller.executeCommand('editor.action.goToMatchFindAction'),
      isTrue,
    );
    await tester.pump();

    // `findMatchAction.noResults`: "No matches. Try searching for something
    // else." — the port's inline notification surface.
    expect(harness.controller.messageController.isVisible, isTrue);
    expect(harness.controller.messageController.message, contains('无匹配项'));
    expect(find.byKey(_gotoMatchKey), findsNothing);
  });
}
