// `contrib/caretOperations`: move selected text left/right and transpose
// letters.
//
// The four MoveCaret cases are the upstream `moveCarretCommand.test.ts` cases
// (VS Code commit bfbf12b35b9). The rest follow the command/action code in
// `caretOperations.ts` and `transpose.ts`: multi-line and empty selections are
// ignored by MoveCaret, transpose skips the beginning-of-file cases, wraps
// across line breaks at column 1, works on grapheme clusters and reports
// `pushUndoStop` around the edit batch.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  group('move selected text left/right', () {
    test('move selection to left', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '023145');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
    });

    test('move selection to right', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      controller.executeCommand('editor.action.moveCarretRightAction');
      expect(controller.value, '014235');
      expect(controller.primarySelection, sel(1, 4, 1, 6));
    });

    test('move selection to left from first column is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 1)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '012345');
      expect(controller.primarySelection, sel(1, 1, 1, 1));
    });

    test('move selection to right from the last column is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      // `endColumn` is already the line's max column (length + 1).
      controller.setSelections(<Selection>[sel(1, 5, 1, 7)]);
      controller.executeCommand('editor.action.moveCarretRightAction');
      expect(controller.value, '012345');
      expect(controller.primarySelection, sel(1, 5, 1, 7));
    });

    test('a reversed selection is moved by its normalized range and becomes '
        'forward', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 5, 1, 3)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '023145');
      // MoveCaretCommand.computeCursorState builds
      // `new Selection(startLine, startColumn - 1, endLine, endColumn - 1)`.
      expect(controller.primarySelection, sel(1, 2, 1, 4));
    });

    test('multi-line selections are ignored', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\ndef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 2, 2, 2)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, 'abc\ndef');
      expect(controller.primarySelection, sel(1, 2, 2, 2));

      controller.executeCommand('editor.action.moveCarretRightAction');
      expect(controller.value, 'abc\ndef');
      expect(controller.primarySelection, sel(1, 2, 2, 2));
    });

    test('an empty selection is ignored', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 3)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '012345');
      expect(controller.primarySelection, caret(1, 3));
    });

    test('each cursor moves independently on different lines', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345\nabcdef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5), sel(2, 3, 2, 5)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '023145\nacdbef');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
      expect(controller.selections, <Selection>[
        sel(1, 2, 1, 4),
        sel(2, 2, 2, 4),
      ]);
    });

    test('each cursor moves independently on the same line', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '0123456789',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5), sel(1, 7, 1, 9)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '0231467589');
      expect(controller.selections, <Selection>[
        sel(1, 2, 1, 4),
        sel(1, 6, 1, 8),
      ]);
    });

    test('a mixed cursor set only moves the eligible selections', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345\nabcdef\nxyz',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[
        sel(1, 3, 1, 5),
        sel(2, 2, 2, 2), // empty: ignored
        sel(3, 1, 3, 2), // at column 1: ignored
        sel(2, 4, 3, 2), // multi-line: ignored
      ]);
      // Overlapping/normalizing selections above would be merged, so use a
      // cleaner cursor set instead: one eligible and two ineligible on their
      // own lines.
      controller.setSelections(<Selection>[
        sel(1, 3, 1, 5),
        caret(2, 2),
        sel(3, 1, 3, 1),
      ]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '023145\nabcdef\nxyz');
      expect(controller.selections, <Selection>[
        sel(1, 2, 1, 4),
        caret(2, 2),
        caret(3, 1),
      ]);
    });

    test('works on an empty document', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
      );
      addTearDown(controller.dispose);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      controller.executeCommand('editor.action.moveCarretRightAction');
      expect(controller.value, '');
      expect(controller.primarySelection, caret(1, 1));
    });

    test('read-only blocks the commands', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      expect(
        controller.executeCommand('editor.action.moveCarretLeftAction'),
        isFalse,
      );
      expect(
        controller.executeCommand('editor.action.moveCarretRightAction'),
        isFalse,
      );
      expect(controller.value, '012345');
      expect(controller.primarySelection, sel(1, 3, 1, 5));
    });

    test('each move is its own undo step and restores the selection', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      controller.executeCommand('editor.action.moveCarretLeftAction');
      controller.executeCommand('editor.action.moveCarretLeftAction');
      expect(controller.value, '230145');
      expect(controller.primarySelection, sel(1, 1, 1, 3));
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.value, '023145');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
      controller.undo();
      expect(controller.value, '012345');
      expect(controller.primarySelection, sel(1, 3, 1, 5));
    });

    test('the corrected moveCaret spelling is an alias', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: '012345',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      controller.executeCommand('editor.action.moveCaretRightAction');
      expect(controller.value, '014235');
    });
  });

  group('transpose letters', () {
    test('swaps the characters around the cursor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 3)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'acbd');
      expect(controller.primarySelection, caret(1, 4));
    });

    test('at the end of a line swaps the two characters before the cursor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'acb');
      expect(controller.primarySelection, caret(1, 4));
    });

    test('at the beginning of the file is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 1)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'abc');
      expect(controller.primarySelection, caret(1, 1));
      expect(controller.canUndo, isFalse);
    });

    test('at the end of a single-character first line is a no-op', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'a');
      expect(controller.primarySelection, caret(1, 2));
      expect(controller.canUndo, isFalse);
    });

    test('at the start of a non-empty later line swaps the line break with '
        'the first character', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\nbar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('editor.action.transposeLetters');
      // Not the end of line, so `rightPosition` reaches the 'b'; the range
      // (1,4)-(2,2) ("\nb") becomes "b\n" and the cursor lands after it.
      expect(controller.value, 'foob\nar');
      expect(controller.primarySelection, caret(2, 1));
    });

    test('at the start of an empty later line swaps with the line break', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\n\nbar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'fo\no\nbar');
      expect(controller.primarySelection, caret(2, 2));
    });

    test('works across a CRLF line break', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo\r\nbar',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'foob\r\nar');
      expect(controller.primarySelection, caret(2, 1));
    });

    test('does not split a surrogate pair', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\u{1F600}b',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'ab\u{1F600}');
      expect(controller.primarySelection, caret(1, 5));
    });

    test('non-empty selections are skipped', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 2, 1, 4)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'abcd');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
      expect(controller.canUndo, isFalse);
    });

    test('each empty cursor is transposed on its own line', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'ba\ndc');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
    });

    test('mixed empty and non-empty cursors skip only the non-empty one', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'ab\ncd',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 1, 1, 2), caret(2, 2)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'ab\ndc');
      expect(controller.selections, <Selection>[sel(1, 1, 1, 2), caret(2, 3)]);
    });

    test('overlapping transpose edits drop the higher-indexed cursor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
      );
      addTearDown(controller.dispose);
      // Caret 0 transposes [1,3); caret 1 transposes [2,4). Upstream
      // CommandExecutor drops cursor 1's operations; cursor 1 keeps its old
      // position and merges with cursor 0's new caret at column 3.
      controller.setSelections(<Selection>[caret(1, 2), caret(1, 3)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'bacd');
      expect(controller.selections, <Selection>[caret(1, 3)]);
    });

    test('read-only blocks transpose', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 3)]);
      expect(
        controller.executeCommand('editor.action.transposeLetters'),
        isFalse,
      );
      expect(controller.value, 'abcd');
      expect(controller.primarySelection, caret(1, 3));
    });

    test('each transpose is its own undo step and restores the cursor', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcd',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 3)]);
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'acbd');
      controller.executeCommand('editor.action.transposeLetters');
      expect(controller.value, 'acdb');
      expect(controller.primarySelection, caret(1, 5));

      controller.undo();
      expect(controller.value, 'acbd');
      expect(controller.primarySelection, caret(1, 4));
      controller.undo();
      expect(controller.value, 'abcd');
      expect(controller.primarySelection, caret(1, 3));
    });

    test('the existing editor.action.transpose command is unaffected', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.transpose');
      // `editor.action.transpose` (linesOperations) reverses the characters
      // around the cursor and keeps the caret after the original cursor
      // position; it is a different command from transposeLetters.
      expect(controller.value, 'bac');
      expect(controller.primarySelection, caret(1, 3));
    });
  });
}
