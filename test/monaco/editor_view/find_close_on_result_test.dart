// `editor.find.closeOnResult` UI behaviour.
//
// Upstream reference (VS Code `bfbf12b35b9`),
// `src/vs/editor/contrib/find/browser/findController.ts` `matchFindAction`:
//
// ```
// const shouldCloseOnResult = editor.getOption(EditorOption.find).closeOnResult;
// const wasFindWidgetVisible = controller.getState().isRevealed;
// ...
// if (landedOnMatch) {
//   controller.editor.pushUndoStop();
//   if (shouldCloseOnResult && wasFindWidgetVisible &&
//       controller.isFindInputFocused()) {
//     controller.closeFindWidget();
//   }
//   return true;
// }
// ```
//
// `EditorFind.defaults.closeOnResult` is `false` (`editorOptions.ts`), so the
// widget stays open unless the option is enabled AND an explicit find
// navigation lands on a result while the find input is focused.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  required MonacoFindOptions findOptions,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: 'foo bar foo',
    options: MonacoEditorOptions(find: findOptions),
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

Future<void> _openFindAndFocusInput(
  WidgetTester tester,
  _Harness harness,
) async {
  expect(
    harness.controller.executeCommand(
      'editor.actions.findWithArgs',
      <String, Object?>{'searchString': 'foo'},
    ),
    isTrue,
  );
  await tester.pump();
  expect(find.byKey(_searchKey), findsOneWidget);
  // `controller.isFindInputFocused()` — the search input has focus.
  await tester.tap(find.byKey(_searchKey));
  await tester.pump();
}

void main() {
  testWidgets('a landed match keeps the widget open by default', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      findOptions: const MonacoFindOptions(),
    );
    await _openFindAndFocusInput(tester, harness);

    expect(
      harness.controller.executeCommand('editor.action.nextMatchFindAction'),
      isTrue,
    );
    await tester.pump();

    // `shouldCloseOnResult` is false: the navigation landed on the first match
    // but the widget stays revealed and the input keeps its focus.
    expect(find.byKey(_searchKey), findsOneWidget);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isTrue,
    );
    expect(
      harness.state.findContextKeysForTest()['findInputFocussed'],
      isTrue,
    );
  });

  testWidgets('closeOnResult hides the widget after a landed match', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(
      tester,
      findOptions: const MonacoFindOptions(closeOnResult: true),
    );
    await _openFindAndFocusInput(tester, harness);

    expect(
      harness.controller.executeCommand('editor.action.nextMatchFindAction'),
      isTrue,
    );
    await tester.pump();

    // `closeFindWidget()` — the bar is gone and `findWidgetVisible` resets.
    expect(find.byKey(_searchKey), findsNothing);
    expect(
      harness.state.findContextKeysForTest()['findWidgetVisible'],
      isFalse,
    );
    // Navigation landed: the first match is selected.
    expect(
      harness.controller.primarySelection.getRange().startLineNumber,
      1,
    );
    expect(harness.controller.primarySelection.getRange().startColumn, 1);
  });
}
