// Preserve-case toggle of the find widget's replace row.
//
// Upstream reference (VS Code `bfbf12b35b9`):
//   * `src/vs/editor/contrib/find/browser/findWidget.ts` builds the replace
//     input as a `ContextScopedReplaceInput`; `_replaceInput
//     .setPreserveCase(!!this._state.preserveCase)` mirrors the find state.
//   * `src/vs/base/browser/ui/findinput/replaceInput.ts` `PreserveCaseToggle`
//     uses `icon: Codicon.preserveCase`, the title "Preserve Case", and on
//     change fires `onDidOptionChange` -> `findWidget.ts`
//     `state.change({ preserveCase: ... }, true)`.
//   * The toggle only exists with the replace input, i.e. while the replace
//     row is revealed (`findWidget.ts` `_isReplaceVisible`).
//
// The port renders the toggle as the same codicon button in the replace row;
// activation goes through the existing `togglePreserveCase` state change
// (`_state.change({ preserveCase: !preserveCase }, false)`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _searchKey = ValueKey<String>('monaco-find-search');
const ValueKey<String> _replaceKey = ValueKey<String>('monaco-find-replace');
const ValueKey<String> _preserveCaseKey = ValueKey<String>(
  'monaco-find-preserve-case',
);

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _pumpEditor(
  WidgetTester tester, {
  String text = 'Foo foo Foo',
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

Future<void> _startReplace(
  WidgetTester tester,
  _Harness harness, {
  String replaceString = 'bar',
}) async {
  expect(
    harness.controller.executeCommand(
      'editor.actions.findWithArgs',
      <String, Object?>{
        'searchString': 'foo',
        'replaceString': replaceString,
      },
    ),
    isTrue,
  );
  await tester.pump();
  expect(find.byKey(_searchKey), findsOneWidget);
  expect(find.byKey(_replaceKey), findsOneWidget);
}

void main() {
  testWidgets('preserve-case toggle appears with the replace row only', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);

    // `editor.actions.findWithArgs` with a `searchString` only: the replace
    // row stays collapsed, so the replace input (and its toggle) is absent.
    expect(
      harness.controller.executeCommand(
        'editor.actions.findWithArgs',
        <String, Object?>{'searchString': 'foo'},
      ),
      isTrue,
    );
    await tester.pump();
    expect(find.byKey(_replaceKey), findsNothing);
    expect(find.byKey(_preserveCaseKey), findsNothing);

    // A `replaceString` reveals the replace row and its preserve-case toggle.
    await _startReplace(tester, harness);
    expect(find.byKey(_preserveCaseKey), findsOneWidget);
  });

  testWidgets('preserve-case toggle re-cases the static replacement', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    await _startReplace(tester, harness);

    // `PreserveCaseToggle` on: the static replacement is re-cased from the
    // match, so `Foo` -> `Bar`, `foo` -> `bar`.
    await tester.tap(find.byKey(_preserveCaseKey));
    await tester.pump();
    expect(
      harness.controller.executeCommand('editor.action.replaceAll'),
      isTrue,
    );
    await tester.pump();
    expect(harness.controller.value, 'Bar bar Bar');
  });

  testWidgets('the toggle can be switched back off', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _pumpEditor(tester);
    await _startReplace(tester, harness);

    // `_togglePreserveCase` flips `_findPreserveCase` twice, back to the
    // default: the replacement stays lower case (`bar bar bar`).
    await tester.tap(find.byKey(_preserveCaseKey));
    await tester.pump();
    await tester.tap(find.byKey(_preserveCaseKey));
    await tester.pump();
    expect(
      harness.controller.executeCommand('editor.action.replaceAll'),
      isTrue,
    );
    await tester.pump();
    expect(harness.controller.value, 'bar bar bar');
  });
}
