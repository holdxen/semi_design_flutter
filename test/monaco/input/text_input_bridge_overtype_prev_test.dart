// wave190 (a): a caret-only overtype replace records the `EditOperationType`
// and the conditional `Before` push upstream's `SimpleCharacterTypeOperation`
// declares, even though the document does not change.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:564-588` — `Cursor.type` passes
//     `this._prevEditOperationType` into `TypeOperations.typeWithInterceptors`
//     (`:578`), the field `cursor.ts:317-319` exposes through
//     `getPrevEditOperationType()`.
//   * `src/vs/editor/common/cursor/cursorTypeOperations.ts:165-197` — the
//     keyboard interceptor chain ends in `SimpleCharacterTypeOperation`
//     (`:197`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:557-570` —
//     `SimpleCharacterTypeOperation.getEdits` picks `ReplaceOvertypeCommand`
//     when `config.inputMode === 'overtype' && !isDoingComposition` (`:561`),
//     records `getTypingOperation(ch, prevEditOperationType)` (`:565`) and
//     pushes before with `shouldPushStackElementBetween(prev, opType)` (`:567`)
//     while `shouldPushStackElementAfter` stays false (`:568`).
//   * `src/vs/editor/common/cursor/commands/replaceCommand.ts:35-61` —
//     `ReplaceOvertypeCommand.getEditOperations` *always* adds an edit
//     operation, so `CommandExecutor.executeCommands` returns a non-null
//     cursor state (`cursor.ts:794-796`) and `cursor.ts:386` records the type
//     even when the typed character equals the one already there (the
//     document ends up unchanged, but the operation really ran).
//   * `src/vs/editor/common/cursor/cursor.ts:361` — the `Before` push runs
//     before the command batch regardless of whether it changes text, which
//     is what splits the open typing element before a first space
//     (`cursorTypeEditOperations.ts:1031-1033`).
//
// The port's overtype branch lives in the input bridge (the port's
// `typeWithInterceptors` slot for `SimpleCharacterTypeOperation`) and used to
// return no type and no push, so a caret-only overtype left
// `getPrevEditOperationType()` untouched and merged the following keystroke
// into the element upstream had already closed.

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

void _input(WidgetTester tester, String text, {required int caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret),
      composing: TextRange.empty,
    ),
  );
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('G7 (a): a caret-only overtype records what upstream records', () {
    testWidgets(
      'typing the character already there records TypingOther '
      '(cursor.ts:386 + cursorTypeEditOperations.ts:561,565)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'abc',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 1)]);
        await _pumpEditor(tester, controller, focus);
        expect(
          controller.executeCommand('editor.action.toggleOvertypeInsertMode'),
          isTrue,
        );
        expect(controller.cursorConfiguration.inputMode, 'overtype');

        // The platform reports the caret one column to the right with the
        // text unchanged: overtyping `a` with `a` replaces it with itself
        // (`ReplaceOvertypeCommand`, `replaceCommand.ts:44-58`), so the
        // document does not move but the operation really runs upstream.
        _input(tester, 'abc', caret: 1);
        await tester.pump();
        expect(controller.value, 'abc');
        expect(controller.primarySelection, caret(1, 2));

        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
          reason: 'SimpleCharacterTypeOperation records '
              'getTypingOperation("a", prev) at cursor.ts:386 inside '
              'if (result) even though the document is unchanged '
              '(cursorTypeEditOperations.ts:565)',
        );
      },
    );

    testWidgets(
      'a caret-only overtype of a space splits the open typing element '
      '(cursorTypeEditOperations.ts:567,1031-1033)',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'a b',
          languageId: 'dart',
          options: MonacoEditorOptions(detectIndentation: false),
        );
        final FocusNode focus = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focus.dispose);
        controller.setSelections(<Selection>[caret(1, 1)]);
        await _pumpEditor(tester, controller, focus);

        // `x` opens a typing element and records `TypingOther`.
        _input(tester, 'xa b', caret: 1);
        await tester.pump();
        expect(controller.value, 'xa b');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
        );

        // Caret-only selection move (insert mode): leaves the field alone
        // (`cursor.ts:386` is inside `if (result)`).
        _input(tester, 'xa b', caret: 2);
        await tester.pump();
        expect(controller.value, 'xa b');
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingOther,
        );

        expect(
          controller.executeCommand('editor.action.toggleOvertypeInsertMode'),
          isTrue,
        );
        // Overtype a space with a space: the document is unchanged, but
        // upstream records `TypingFirstSpace` (`getTypingOperation(' ',
        // TypingOther)`, `:1015-1020`) and pushes before it
        // (`shouldPushStackElementBetween`, `:1031-1033`), closing the
        // element the `x` opened.
        _input(tester, 'xa b', caret: 3);
        await tester.pump();
        expect(controller.value, 'xa b');
        expect(controller.primarySelection, caret(1, 4));
        expect(
          controller.getPrevEditOperationType(),
          EditOperationType.typingFirstSpace,
          reason: 'getTypingOperation(" ", TypingOther) is TypingFirstSpace '
              'and cursor.ts:361 pushed the open element before the '
              'no-text-change operation (cursorTypeEditOperations.ts:565,567)',
        );

        // The next overtype keystroke therefore starts a fresh element: the
        // first Undo removes only it. Before the fix the `x` element was
        // still open, so one Undo removed both.
        _input(tester, 'xa yb', caret: 4);
        await tester.pump();
        expect(controller.value, 'xa y');
        controller.undo();
        expect(
          controller.value,
          'xa b',
          reason: 'shouldPushStackElementBetween(TypingFirstSpace, '
              'TypingOther) is false while the pushed element is closed, so '
              'the keystroke after the space is its own undo step '
              '(cursorTypeEditOperations.ts:1015-1034)',
        );
        controller.undo();
        expect(controller.value, 'a b');
      },
    );
  });
}
