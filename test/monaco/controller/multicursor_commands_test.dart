// Multi-cursor add/occurrence commands and cursor undo/redo.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  test(
    'insertCursorBelow adds a cursor on the next line and clamps its column',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc\nx\nabcdef',
      );
      controller.setSelections(<Selection>[caret(1, 3)]);
      controller.executeCommand('editor.action.insertCursorBelow');
      expect(controller.selections, <Selection>[caret(1, 3), caret(2, 2)]);

      controller.executeCommand('editor.action.insertCursorBelow');
      expect(controller.selections, <Selection>[
        caret(1, 3),
        caret(2, 2),
        caret(3, 2),
      ]);
      controller.dispose();
    },
  );

  test('insertCursorAbove adds a cursor on the previous line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
    );
    controller.setSelections(<Selection>[caret(2, 2)]);
    controller.executeCommand('editor.action.insertCursorAbove');
    expect(controller.selections, <Selection>[caret(2, 2), caret(1, 2)]);

    controller.executeCommand('editor.action.insertCursorAbove');
    expect(controller.selections, <Selection>[caret(2, 2), caret(1, 2)]);
    controller.dispose();
  });

  test('addSelectionToNextFindMatch adds occurrences of the selected text', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo foo',
    );
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.addSelectionToNextFindMatch');
    expect(controller.selections, <Selection>[
      sel(1, 1, 1, 4),
      sel(1, 9, 1, 12),
    ]);
    controller.executeCommand('editor.action.addSelectionToNextFindMatch');
    expect(controller.selections.last, sel(1, 13, 1, 16));
    controller.dispose();
  });

  test(
    'addSelectionToNextFindMatch selects the word first from an empty caret',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'foo bar foo',
      );
      controller.setSelections(<Selection>[caret(1, 2)]);
      controller.executeCommand('editor.action.addSelectionToNextFindMatch');
      expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);
      controller.dispose();
    },
  );

  test('selectHighlights selects all occurrences of the selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo foo',
    );
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.selectHighlights');
    expect(controller.selections, <Selection>[
      sel(1, 1, 1, 4),
      sel(1, 9, 1, 12),
      sel(1, 13, 1, 16),
    ]);
    controller.dispose();
  });

  test('cursorUndo and cursorRedo restore cursor selections', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo foo',
    );
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.selectHighlights');
    expect(controller.selections, hasLength(3));

    controller.executeCommand('cursorUndo');
    expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);

    controller.executeCommand('cursorRedo');
    expect(controller.selections, hasLength(3));
    controller.dispose();
  });

  test('column-select commands add cursors at the same column', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcde\nabcde\nabcde\nabcde',
    );
    controller.setSelections(<Selection>[caret(1, 3)]);
    controller.executeCommand('cursorColumnSelectDown');
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
    ]);
    controller.setSelections(<Selection>[caret(3, 3)]);
    controller.executeCommand('cursorColumnSelectUp');
    expect(controller.selections, <Selection>[
      Selection(2, 3, 2, 3),
      Selection(3, 3, 3, 3),
    ]);
    controller.setSelections(<Selection>[caret(1, 3)]);
    // The argument is the view's `viewportLines`; upstream's paged step is
    // `CursorConfiguration.pageSize = max(1, floor(height / lineHeight) - 2)`
    // (`cursorCommon.ts:129`), so viewportLines 4 -> page step 2 -> lines
    // 1..3 below (viewportLines 2 would clamp to a 1-line step).
    controller.executeCommand('cursorColumnSelectPageDown', 4);
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
      Selection(3, 3, 3, 3),
    ]);
    controller.dispose();
  });

  test('insertCursorAtEndOfEachLineSelected puts cursors at line ends', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nbb\nccc',
    );
    controller.setSelections(<Selection>[sel(1, 1, 2, 2)]);
    controller.executeCommand(
      'editor.action.insertCursorAtEndOfEachLineSelected',
    );
    expect(controller.selections, <Selection>[caret(1, 2), caret(2, 3)]);
    controller.dispose();
  });

  test('read-only blocks insertCursorAbove/Below', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc\ndef',
      options: MonacoEditorOptions(readOnly: true),
    );
    controller.setSelections(<Selection>[caret(1, 1)]);
    expect(
      controller.executeCommand('editor.action.insertCursorBelow'),
      isFalse,
    );
    expect(
      controller.executeCommand('editor.action.insertCursorAbove'),
      isFalse,
    );
    expect(controller.selections, hasLength(1));
    controller.dispose();
  });
}
