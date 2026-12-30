// Upstream-derived undo-grouping tests for the `EditOperationResult`
// stack-push flags (`shouldPushStackElementBefore` / `shouldPushStackElementAfter`).
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursorCommon.ts:407-408` — `EditOperationResult`
//     carries both flags; ctor `:419-429`.
//   * `src/vs/editor/common/cursor/cursor.ts:354-395`
//     (`_executeEditOperation`) — `:361` pushes the model's stack element
//     *before* `CommandExecutor.executeCommands` when the `Before` flag is
//     set; `:389` pushes *after* the batch (independently of whether the
//     commands produced an edit) when the `After` flag is set.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:546-547` —
//     `InterceptorElectricCharOperation` returns
//     `shouldPushStackElementBefore: false, shouldPushStackElementAfter: true`.
//   * `src/vs/editor/test/browser/controller/cursor.test.ts:5937-6273` — the
//     upstream `Undo stops` suite whose grouping expectations these cases
//     mirror (an edit whose flags open/close an element changes how many
//     `Undo` calls restore the document).
//
// The port models the flags on `MonacoEditorController.applyTextInput` (the
// platform text-input seam that mirrors upstream's `_executeEditOperation`
// for typing operations). Every other call site keeps the default
// `false`/`false`, so ordinary typing and deleting stay byte-for-byte the
// same — that regression is asserted by `undo_grouping_test.dart`,
// `upstream_input_parity_test.dart`, `m4_edit_test.dart` and
// `cursor_undo_test.dart`, all of which must stay green.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/edit_operation_result.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Upstream `electricCharLanguage` fixture (`cursor.test.ts:1206-1213`).
const LanguageConfiguration _electricCharConfiguration = LanguageConfiguration(
  brackets: <CharacterPair>[
    CharacterPair('{', '}'),
    CharacterPair('[', ']'),
    CharacterPair('(', ')'),
  ],
  electricCharacterSupport: ElectricCharacterSupport(
    docComment: DocComment(open: '/**', close: ' */'),
  ),
);

MonacoEditorController _controller({required String text}) {
  final LanguageConfigurationRegistry registry = LanguageConfigurationRegistry()
    ..register('electricCharLanguage', _electricCharConfiguration);
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'electricCharLanguage',
    languageConfigurations: registry,
    options: MonacoEditorOptions(detectIndentation: false),
  );
  addTearDown(controller.dispose);
  return controller;
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

/// Types [ch] at the primary caret exactly like the input bridge does: the
/// whole text with the character inserted at the collapsed selection.
void _type(MonacoEditorController controller, String ch) {
  final Selection selection = controller.primarySelection;
  final int start = controller.model.getOffsetAt(
    selection.startLineNumber,
    selection.startColumn,
  );
  final int end = controller.model.getOffsetAt(
    selection.endLineNumber,
    selection.endColumn,
  );
  final String text = controller.value;
  final String newText = text.substring(0, start) + ch + text.substring(end);
  final int caretOffset = start + ch.length;
  controller.applyTextInput(
    newText,
    selectionAnchorOffset: caretOffset,
    selectionExtentOffset: caretOffset,
  );
}

void main() {
  group(
    'shouldPushStackElementAfter — InterceptorElectricCharOperation '
    '(cursorTypeEditOperations.ts:546-547: Before false, After true)',
    () {
      test(
        'the re-indent closes its undo element, so the next keystroke '
        'undoes on its own',
        () {
          final MonacoEditorController controller = _controller(
            text: '  if (a) {\n',
          );
          controller.setSelections(<Selection>[caret(2, 1)]);

          _type(controller, '}');
          expect(controller.value, '  if (a) {\n  }');

          _type(controller, 'x');
          expect(controller.value, '  if (a) {\n  }x');

          controller.undo();
          expect(
            controller.value,
            '  if (a) {\n  }',
            reason:
                '`shouldPushStackElementAfter: true` (`cursor.ts:389`) must '
                'close the element the electric edit opened, so the `x` that '
                'follows undoes first',
          );
          controller.undo();
          expect(controller.value, '  if (a) {\n');
        },
      );

      test(
        'the re-indent does not close the element a preceding delete left '
        'open (shouldPushStackElementBefore: false)',
        () {
          final MonacoEditorController controller = _controller(
            text: '  if (a) {\nx',
          );
          controller.setSelections(<Selection>[caret(2, 2)]);
          controller.executeCommand('deleteLeft');
          expect(controller.value, '  if (a) {\n');
          expect(
            controller.primarySelection.getPosition(),
            const Position(2, 1),
          );

          _type(controller, '}');
          expect(controller.value, '  if (a) {\n  }');

          controller.undo();
          expect(
            controller.value,
            '  if (a) {\nx',
            reason:
                '`shouldPushStackElementBefore: false` (`cursor.ts:361`) must '
                'let the electric edit merge into the still-open delete '
                'element, so one undo restores both',
          );
        },
      );
    },
  );


  group('EditOperationResult flags honoured by applyTextInput', () {
    test(
      'shouldPushStackElementBefore splits the edit from the open element',
      () {
        final MonacoEditorController controller = _controller(text: 'abc');
        controller.applyTextInput(
          'abcd',
          selectionAnchorOffset: 4,
          selectionExtentOffset: 4,
        );
        expect(controller.value, 'abcd');

        controller.applyTextInput(
          'abcde',
          selectionAnchorOffset: 5,
          selectionExtentOffset: 5,
          editOperationResult: const EditOperationResult(
            shouldPushStackElementBefore: true,
          ),
        );
        expect(controller.value, 'abcde');

        controller.undo();
        expect(
          controller.value,
          'abcd',
          reason: '`cursor.ts:361` pushed before the edit, so it undoes alone',
        );
        controller.undo();
        expect(controller.value, 'abc');
      },
    );

    test('shouldPushStackElementAfter splits the following edit from it', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
        editOperationResult: const EditOperationResult(
          shouldPushStackElementAfter: true,
        ),
      );
      expect(controller.value, 'abcd');

      controller.applyTextInput(
        'abcde',
        selectionAnchorOffset: 5,
        selectionExtentOffset: 5,
      );
      expect(controller.value, 'abcde');

      controller.undo();
      expect(
        controller.value,
        'abcd',
        reason:
            '`cursor.ts:389` pushed after the edit, so the next keystroke '
            'starts a new element',
      );
      controller.undo();
      expect(controller.value, 'abc');
    });

    test('the default false/false leaves grouping untouched', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      controller.applyTextInput(
        'abcde',
        selectionAnchorOffset: 5,
        selectionExtentOffset: 5,
      );
      expect(controller.value, 'abcde');

      controller.undo();
      expect(
        controller.value,
        'abc',
        reason: 'with both flags false the two keystrokes stay one element',
      );
    });
  });

  group(
    'shouldPushStackElementBefore — AutoIndentOperation '
    '(cursorTypeEditOperations.ts:97: Before true, After false)',
    () {
      test('the re-indent opens its own undo element', () {
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry()
              ..register(
                'autoIndentLang',
                const LanguageConfiguration(
                  indentationRules: IndentationRules(
                    increaseIndentPattern: r'\{$',
                    decreaseIndentPattern: r'\}',
                  ),
                ),
              );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'if (x) {\n        ',
          languageId: 'autoIndentLang',
          languageConfigurations: registry,
          options: MonacoEditorOptions(
            detectIndentation: false,
            autoIndent: MonacoAutoIndent.full,
          ),
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(2, 9)]);

        // Ordinary typing opens one undo element.
        controller.applyTextInput(
          'if (x) {\n        x',
          selectionAnchorOffset: 18,
          selectionExtentOffset: 18,
        );
        expect(controller.value, 'if (x) {\n        x');

        // The `}` triggers the auto-indent outdent, which upstream returns
        // with `shouldPushStackElementBefore: true` (`:97`).
        controller.applyTextInput(
          'if (x) {\n        x}',
          selectionAnchorOffset: 19,
          selectionExtentOffset: 19,
        );
        expect(controller.value, 'if (x) {\n    x}');

        controller.undo();
        expect(
          controller.value,
          'if (x) {\n        x',
          reason:
              '`shouldPushStackElementBefore: true` (`cursor.ts:361`) must '
              'close the typing element first, so the re-indent undoes alone',
        );
        controller.undo();
        expect(controller.value, 'if (x) {\n        ');
      });
    },
  );

  group(
    'shouldPushStackElementBefore — EnterOperation '
    '(cursorTypeEditOperations.ts:582-583: Before true, After false)',
    () {
      test('consecutive Enter presses are separate undo steps', () {
        final MonacoEditorController controller = MonacoEditorController(
          text: 'ab',
        );
        addTearDown(controller.dispose);
        controller.setSelections(<Selection>[caret(1, 3)]);

        controller.executeCommand('editor.action.insertNewline');
        expect(controller.value, 'ab\n');
        controller.executeCommand('editor.action.insertNewline');
        expect(controller.value, 'ab\n\n');

        controller.undo();
        expect(
          controller.value,
          'ab\n',
          reason:
              '`EnterOperation` returns `shouldPushStackElementBefore: true` '
              '(`cursorTypeEditOperations.ts:582-583` → `cursor.ts:361`), so '
              'the second Enter closes the element the first one opened',
        );
        controller.undo();
        expect(controller.value, 'ab');
      });

      test(
        'typing after an Enter merges with it (Enter is '
        'EditOperationType.TypingOther, cursorTypeEditOperations.ts:579)',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'ab',
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(1, 3)]);

          controller.executeCommand('editor.action.insertNewline');
          expect(controller.value, 'ab\n');

          controller.applyTextInput(
            'ab\nx',
            selectionAnchorOffset: 4,
            selectionExtentOffset: 4,
          );
          expect(controller.value, 'ab\nx');

          controller.undo();
          expect(
            controller.value,
            'ab',
            reason:
                'upstream leaves the Enter element open (`After: false`) and '
                '`shouldPushStackElementBetween(TypingOther, TypingOther)` is '
                'false for the keystroke that follows (`:1022-1034`), so both '
                'undo together',
          );
        },
      );
    },
  );

  group(
    'multi-cursor auto-closing — AutoClosingOpenCharTypeOperation '
    '(cursorTypeEditOperations.ts:176-177: Before true, After false)',
    () {
      test(
        'typing an opening pair at several cursors opens its own undo element',
        () {
          final MonacoEditorController controller = MonacoEditorController(
            text: 'ab\ncd',
            languageId: 'dart',
            options: MonacoEditorOptions(detectIndentation: false),
          );
          addTearDown(controller.dispose);
          controller.setSelections(<Selection>[caret(1, 3), caret(2, 3)]);

          // Ordinary typing at both cursors opens one undo element.
          // The platform mirrors the *primary* cursor only, so its value
          // carries the keystroke at the first caret and the controller
          // distributes it to every cursor.
          controller.applyTextInput(
            'abX\ncd',
            selectionAnchorOffset: 3,
            selectionExtentOffset: 3,
          );
          expect(controller.value, 'abX\ncdX');

          // `(` auto-closes at both cursors; unlike the single-cursor path the
          // plans here are built *by* the interceptor inside `applyTextInput`,
          // so the flags do not have to travel from the bridge.
          controller.applyTextInput(
            'abX(\ncdX',
            selectionAnchorOffset: 4,
            selectionExtentOffset: 4,
          );
          expect(controller.value, 'abX()\ncdX()');

          controller.undo();
          expect(
            controller.value,
            'abX\ncdX',
            reason:
                '`shouldPushStackElementBefore: true` (`cursor.ts:361`) must '
                'close the typing element before the auto-closed pairs',
          );
          controller.undo();
          expect(controller.value, 'ab\ncd');
        },
      );
    },
  );
}
