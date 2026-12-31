// G7: the `prevEditOperationType` state machine — the port of upstream's
// `EditOperationType` field that survives undo-stack pushes and decides the
// next operation's `shouldPushStackElementBefore`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:41` (field), `:57` (starts
//     `EditOperationType.Other`), `:386` (set to `opResult.type` AFTER the
//     command batch of `_executeEditOperation`, inside `if (result)` and
//     BEFORE the `shouldPushStackElementAfter` push — so a push never clears
//     it), `:255` (reset to `Other` on a raw content change the cursor did
//     not handle itself, which covers external edits, undo/redo and the
//     `setModel`/`setValue` flush), `:317-323` (public getter/setter),
//     `:559`/`:578`/`:584`/`:605` (read as the `prevEditOperationType`
//     argument of the typing/composition operations).
//   * `src/vs/editor/common/cursorCommon.ts:34-41` — the enum:
//     `Other`, `DeletingLeft`, `DeletingRight`, `TypingOther`,
//     `TypingFirstSpace`, `TypingConsecutiveSpace`.
//   * `src/vs/editor/browser/coreCommands.ts:2063-2068` / `:2087-2092` —
//     `deleteLeft`/`deleteRight` read it for
//     `shouldPushStackElementBefore` and then set `DeletingLeft`/
//     `DeletingRight` after the command batch.
//   * `src/vs/editor/common/cursor/cursorDeleteOperations.ts:172` —
//     `shouldPushStackElementBefore = (prevEditOperationType !==
//     EditOperationType.DeletingLeft)` (the `deleteRight` twin at `:207`).
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:1015-1047` —
//     `getTypingOperation` (space rules) and
//     `shouldPushStackElementBetween` (the typing dispatch's push rule).
//
// The documented divergence (wave184 §3 "Known trade", wave185 §6 G7): the
// port's `_editGroupType` is nulled by every push, so after a
//`Before: true / After: false` producer (Enter, auto-closing, a
// composition commit) a following COMMAND-PATH delete merged where upstream
// splits (`prev !== DeletingLeft`), because upstream's field survives the
// push. Tests 1-2 pin that split; tests 3-6 pin the field's lifecycle.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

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

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
}

void main() {
  group('G7: a command-path delete splits after a Before:true/After:false '
      'producer', () {
    test('after an Enter (cursorDeleteOperations.ts:172)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      // Enter as text: `Before: true`, `After: false`
      // (`cursorTypeEditOperations.ts:582-583`) — the element stays open and
      // `_editGroupType` is nulled, exactly the wave184/185 documented state.
      controller.applyTextInput(
        'ab\n',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(controller.value, 'ab\n');

      // The command-path delete must split: upstream computes
      // `prev !== DeletingLeft` → true → `pushUndoStop()` before the batch
      // (`coreCommands.ts:2063-2066`), and sets `DeletingLeft` after its
      // own batch (`coreCommands.ts:2068`).
      controller.executeCommand('deleteLeft');
      expect(controller.value, 'ab');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.deletingLeft,
      );

      controller.undo();
      expect(
        controller.value,
        'ab\n',
        reason: 'undoing the delete must not undo the Enter — the two are '
            'separate undo steps upstream',
      );
      controller.undo();
      expect(controller.value, 'ab');
    });

    testWidgets('after an auto-closed pair (the pair-delete producer)', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
        languageId: 'dart',
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      await _pumpEditor(tester, controller, focus);

      // Auto-closing open char: `Before: true`, `After: false`
      // (`cursorTypeEditOperations.ts:176-177`) → open element, nulled tag.
      _input(tester, 'a{', caret: 2);
      await tester.pump();
      expect(controller.value, 'a{}');
      expect(controller.primarySelection, caret(1, 3));
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      controller.executeCommand('deleteLeft');
      expect(controller.value, 'a');

      controller.undo();
      expect(
        controller.value,
        'a{}',
        reason: 'the pair delete is its own undo step upstream — '
            '`_runAutoClosingPairDelete` returns `true` and deleteLeft '
            'pushes before the batch (`cursorDeleteOperations.ts:163`)',
      );
      controller.undo();
      expect(controller.value, 'a');
    });
  });

  group('G7: prevEditOperationType lifecycle', () {
    test('starts Other, follows the typing operation type, and survives '
        'pushes (cursor.ts:57, :386)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );

      controller.applyTextInput(
        'ab',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      // `getTypingOperation` space rules (`cursorTypeEditOperations.ts:
      // 1015-1020`).
      controller.applyTextInput(
        'ab ',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingFirstSpace,
      );
      controller.applyTextInput(
        'ab  ',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingConsecutiveSpace,
      );

      // `cursor.ts:386` is the only write on the edit path and a
      // `pushStackElement` (`cursor.ts:361`/`:389`, the port's
      // `pushUndoStop`) must not clear the field.
      controller.pushUndoStop();
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingConsecutiveSpace,
      );

      controller.applyTextInput(
        'ab  x',
        selectionAnchorOffset: 5,
        selectionExtentOffset: 5,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      // `coreCommands.ts:2068` / `:2092` set the deleting types after the
      // command batch — unconditionally, even when the batch produced no
      // edit (the `deleteRight` below runs at end of document).
      controller.executeCommand('deleteLeft');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.deletingLeft,
      );
      controller.executeCommand('deleteLeft');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.deletingLeft,
      );
      controller.executeCommand('deleteRight');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.deletingRight,
      );
    });

    test('a non-keyboard insert sets the type too (cursor.ts:584 + :386)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        '{\n',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
        captureOvertyping: false,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );
    });

    test('resets to Other on setModel (the cursor.ts:255 flush)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'ab\n',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      final Document replacement = Document.create('xy');
      addTearDown(replacement.dispose);
      controller.setModel(replacement);
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );
    });

    test('resets to Other on an external content change (cursor.ts:252-255)',
        () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'ab\n',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );

      // A programmatic `model.applyEdits` is a raw content change the
      // cursor did not handle (`_isHandling` false upstream).
      controller.model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(null, Range(1, 1, 1, 3), 'zz', false,
            false, false),
      ]);
      expect(controller.value, 'zz\n');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );
    });

    test('resets to Other on undo (cursor.ts:252-255)', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'ab\n',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );
      controller.undo();
      expect(controller.value, 'ab');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );
    });

    test('resets to Other on a programmatic value set (the setValue flush)',
        () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab',
      );
      addTearDown(controller.dispose);
      controller.applyTextInput(
        'ab\n',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
      );
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.typingOther,
      );
      controller.value = 'zz';
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );
    });
  });

  group('G7: the typing dispatch reads the field when the group tag is gone',
      () {
    testWidgets('typing after a surround still splits (the surround result '
        'type is Other, cursorTypeEditOperations.ts:444)', (
      WidgetTester tester,
    ) async {
      final LanguageConfigurationRegistry registry =
          LanguageConfigurationRegistry()
            ..register(
              'custom',
              const LanguageConfiguration(
                autoClosingPairs: <CharacterPair>[CharacterPair('(', ')')],
                surroundingPairs: <CharacterPair>[CharacterPair('<', '>')],
              ),
            );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        languageId: 'custom',
        languageConfigurations: registry,
        options: MonacoEditorOptions(detectIndentation: false),
      );
      final FocusNode focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
      await _pumpEditor(tester, controller, focus);

      // `SurroundSelectionOperation` returns `EditOperationType.Other` with
      // `Before: true` / `After: true` (`cursorTypeEditOperations.ts:
      // 444-446`), so `cursor.ts:386` records `Other`.
      _input(tester, '<', caret: 1);
      await tester.pump();
      expect(controller.value, '<abc>');
      expect(
        controller.getPrevEditOperationType(),
        EditOperationType.other,
      );

      // `shouldPushStackElementBetween(Other, TypingOther)` is true
      // (`cursorTypeEditOperations.ts:1022-1034`), so the typing after the
      // surround is its own undo step.
      controller.setSelections(<Selection>[caret(1, 3)]);
      _input(tester, '<axbc>', caret: 3);
      await tester.pump();
      expect(controller.value, '<axbc>');

      controller.undo();
      expect(controller.value, '<abc>');
      controller.undo();
      expect(controller.value, 'abc');
    });
  });
}
