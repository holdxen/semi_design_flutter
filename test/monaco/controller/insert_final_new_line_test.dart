// `contrib/insertFinalNewLine`: `editor.action.insertFinalNewLine`.
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/contrib/insertFinalNewLine/browser/insertFinalNewLine.ts`
//     — `InsertFinalNewLineAction` (`id: editor.action.insertFinalNewLine`,
//     precondition `EditorContextKeys.writable`) takes the editor selection,
//     pushes an undo stop before and after, and executes
//     `InsertFinalNewLineCommand`.
//   * `src/vs/editor/contrib/insertFinalNewLine/browser/
//     insertFinalNewLineCommand.ts` — `insertFinalNewLine(model)` always returns
//     `EditOperation.insert(new Position(lineCount, getLineMaxColumn(lineCount)),
//     model.getEOL())`. Commit `8ef54d7c28a` (#324194) removed the old
//     "last line is empty/whitespace-only" guard, so the insertion is
//     unconditional: `"abc\n"` gains a second newline and an empty document
//     becomes `"\n"`.
//
// Tracking semantics: with the insertion at or after the last position, an
// empty selection at the end sticks to the previous character
// (`GrowsOnlyWhenTypingBefore`) and a non-empty selection never grows at its
// edges (`NeverGrowsWhenTypingAtEdges`), so every selection stays exactly where
// it was.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

MonacoEditorController _controller(String text, {bool readOnly = false}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: readOnly ? MonacoEditorOptions(readOnly: true) : null,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('inserting the final newline', () {
    test('appends the document EOL when the last line has no terminator', () {
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[caret(1, 2)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection, caret(1, 2));
    });

    test('uses the document EOL for LF and CRLF documents', () {
      final MonacoEditorController lf = _controller('a\nb');
      expect(lf.executeCommand('editor.action.insertFinalNewLine'), isTrue);
      expect(lf.value, 'a\nb\n');

      final MonacoEditorController crlf = _controller('a\r\nb');
      expect(crlf.executeCommand('editor.action.insertFinalNewLine'), isTrue);
      expect(crlf.value, 'a\r\nb\r\n');
    });

    test('unconditionally appends a second newline to a document already '
        'ending with LF', () {
      final MonacoEditorController controller = _controller('abc\n');
      controller.setSelections(<Selection>[caret(2, 1)]);
      final List<bool> contentChanges = <bool>[];
      controller.addListener(
        (MonacoEditorChange change) => contentChanges.add(change.content),
      );

      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n\n');
      // The caret at the old end sticks to the previous character.
      expect(controller.primarySelection, caret(2, 1));
      expect(contentChanges, <bool>[true]);
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection, caret(2, 1));
    });

    test('unconditionally appends a second newline to a document already '
        'ending with CRLF', () {
      final MonacoEditorController controller = _controller('abc\r\n');
      controller.setSelections(<Selection>[caret(2, 1)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\r\n\r\n');
      expect(controller.primarySelection, caret(2, 1));
    });

    test('appends to a document with several trailing newlines', () {
      final MonacoEditorController controller = _controller('a\n\n');
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'a\n\n\n');
    });

    test('an empty document becomes a single EOL', () {
      final MonacoEditorController controller = _controller('');
      controller.setSelections(<Selection>[caret(1, 1)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, '\n');
      expect(controller.primarySelection, caret(1, 1));
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.value, '');
    });

    test('a whitespace-only last line gets a final newline (#324194)', () {
      final MonacoEditorController controller = _controller('abc\n   ');
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n   \n');
    });

    test('a whitespace-only document gets a final newline', () {
      final MonacoEditorController controller = _controller('   ');
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, '   \n');
    });

    test('running twice appends two newlines; undo removes one at a time', () {
      final MonacoEditorController controller = _controller('abc');
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n\n');

      controller.undo();
      expect(controller.value, 'abc\n');
      expect(controller.canUndo, isTrue);
      controller.undo();
      expect(controller.value, 'abc');
      expect(controller.canUndo, isFalse);
    });
  });

  group('selection tracking', () {
    test('keeps a non-empty selection, including one ending at the document '
        'end', () {
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[sel(1, 2, 1, 4)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection, sel(1, 2, 1, 4));
    });

    test('keeps a caret at the very end before the inserted terminator', () {
      // `trackSelection` classifies an empty selection at max column as
      // GrowsOnlyWhenTypingBefore, so the caret sticks to "abc".
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[caret(1, 4)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection, caret(1, 4));
    });

    test('keeps a reversed selection direction', () {
      final MonacoEditorController controller = _controller('abc');
      // Anchor on the right, active end on the left.
      final Selection reversed = Selection(1, 4, 1, 2);
      controller.setSelections(<Selection>[reversed]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection.equalsSelection(reversed), isTrue);
    });

    test('keeps every cursor of a multi-cursor selection unchanged', () {
      final MonacoEditorController controller = _controller('abc\ndef');
      final List<Selection> before = <Selection>[caret(1, 2), sel(2, 1, 2, 3)];
      controller.setSelections(before);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\ndef\n');
      expect(controller.selections, before);
    });
  });

  group('undo and redo', () {
    test('undo restores the text and the pre-command selection; redo '
        're-applies the newline', () {
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[sel(1, 2, 1, 3)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\n');
      expect(controller.canUndo, isTrue);

      controller.undo();
      expect(controller.value, 'abc');
      expect(controller.primarySelection, sel(1, 2, 1, 3));
      expect(controller.canUndo, isFalse);

      controller.redo();
      expect(controller.value, 'abc\n');
      expect(controller.primarySelection, sel(1, 2, 1, 3));
    });

    test('is its own undo step, separate from an open typing group', () {
      final MonacoEditorController controller = _controller('abc');
      controller.setSelections(<Selection>[caret(1, 4)]);
      controller.applyTextInput(
        'abcX',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(controller.value, 'abcX');

      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abcX\n');

      controller.undo();
      expect(controller.value, 'abcX');
      expect(controller.primarySelection, caret(1, 5));
      controller.undo();
      expect(controller.value, 'abc');
      expect(controller.primarySelection, caret(1, 4));
    });

    test('is its own undo step even when the document already ends with a '
        'newline', () {
      final MonacoEditorController controller = _controller('abc\n');
      controller.setSelections(<Selection>[caret(2, 1)]);
      // Type "X\n" at the end: the document now ends with a terminator.
      controller.applyTextInput(
        'abc\nX\n',
        selectionAnchorOffset: 6,
        selectionExtentOffset: 6,
      );
      expect(controller.value, 'abc\nX\n');

      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isTrue,
      );
      expect(controller.value, 'abc\nX\n\n');

      // One undo reverts only the command's newline; the typing group stays.
      controller.undo();
      expect(controller.value, 'abc\nX\n');
      controller.undo();
      expect(controller.value, 'abc\n');
      expect(controller.canUndo, isFalse);
    });
  });

  group('read-only', () {
    test('the command is rejected and the document is unchanged', () {
      final MonacoEditorController controller = _controller(
        'abc',
        readOnly: true,
      );
      controller.setSelections(<Selection>[caret(1, 2)]);
      expect(
        controller.executeCommand('editor.action.insertFinalNewLine'),
        isFalse,
      );
      expect(controller.value, 'abc');
      expect(controller.primarySelection, caret(1, 2));
      expect(controller.canUndo, isFalse);
    });
  });
}
