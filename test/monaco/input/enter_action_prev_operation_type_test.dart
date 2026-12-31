// wave190 (b): which upstream producer the port's Enter *action* route
// corresponds to, pinned at `cursor.ts:386`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/browser/controller/editContext/native/
//     nativeEditContext.ts:157-162` — the platform's explicit Enter action
//     (`beforeinput` with `inputType === 'insertParagraph' |
//     'insertLineBreak'`) is converted into `_onType(viewController,
//     { text: '\n', ... })`, i.e. a *typing* edit.
//     The textarea route does the same: Enter inserts `'\n'` into the text
//     area (`src/vs/editor/test/browser/controller/textAreaInput.test.ts:
//     713-714`) and the diff is delivered as `'\n'`.
//   * `src/vs/editor/common/cursor/cursor.ts:564-588` — `Cursor.type` runs
//     `TypeOperations.typeWithInterceptors(..., chr)` per character for
//     `source === 'keyboard'` (`:567,578`).
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:167` — the chain
//     tries `EnterOperation.getEdits` first.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:575-587` —
//     `EnterOperation.getEdits` returns `EditOperationResult(
//     EditOperationType.TypingOther, commands, { shouldPushStackElementBefore:
//     true, shouldPushStackElementAfter: false })` (`:581-585`), and
//     `cursor.ts:386` records that type after the batch.
//
// `coreCommands.ts:1983-1998` (`LineBreakInsert`, the
// `EnterOperation.lineBreakInsert` producer) is a *different* command: it is
// registered with `primary: 0` and only `mac: { primary: WinCtrl | KeyO }`
// (`coreCommands.ts:1986-1991`) and nothing in `src/vs/editor` binds
// `KeyCode.Enter` to it — the editor's only `KeyCode.Enter` bindings are
// `suggestController.ts:855` (suggestion widget visible), `findController.ts:
// 788/1171` (find input) and the like. It therefore reaches
// `editor.executeCommands` → `EditOperationResult(EditOperationType.Other,
// …)` (`cursor.ts:641`), while the Enter *key* always arrives as text and
// records `TypingOther`. The port has no `lineBreakInsert` command; both of
// its Enter routes model the typing producer, which is why they record the
// same type (and why `_insertNewline` carries `EnterOperation`'s
// `Before: true` / `After: false` flags, `cursorTypeEditOperations.ts:
// 582-583`, instead of `lineBreakInsert`'s `pushUndoStop()` before *and*
// after, `coreCommands.ts:1996,1998`).

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Future<void> _pumpEditor(
  WidgetTester tester,
  MonacoEditorController controller,
  FocusNode focus,
) async {
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, focusNode: focus)),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('G7 (b): both Enter routes record TypingOther', () {
    testWidgets(
      'performAction(newline) → editor.action.insertNewline records '
      'TypingOther (cursorTypeEditOperations.ts:581-585 → cursor.ts:386)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 2)]);
        await _pumpEditor(tester, controller, focus);

        await tester.testTextInput.receiveAction(TextInputAction.newline);
        await tester.pump();

        expect(controller.value, 'a\nb');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
          reason: 'the platform Enter action is upstream '
              '`type("\n")` (nativeEditContext.ts:158-161), whose '
              'EnterOperation result type is TypingOther '
              '(cursorTypeEditOperations.ts:581) recorded at cursor.ts:386',
        );
      },
    );

    testWidgets(
      'a "\n" delivered as platform text records the same type '
      '(cursor.ts:564-588 → cursorTypeEditOperations.ts:581)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 2)]);
        await _pumpEditor(tester, controller, focus);

        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'a\nb',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        await tester.pump();

        expect(controller.value, 'a\nb');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
        );
      },
    );

    test(
      'the registered editor.action.insertNewline handler records the same '
      'type as the platform action route',
      () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 2)]);

        expect(
          controller.executeCommand('editor.action.insertNewline'),
          isTrue,
        );
        expect(controller.value, 'a\nb');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
        );
      },
    );
  });
}
