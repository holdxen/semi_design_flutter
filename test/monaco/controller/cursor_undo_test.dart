// Upstream-derived behavior tests for `contrib/cursorUndo`.
//
// Sources:
//  * src/vs/editor/contrib/cursorUndo/browser/cursorUndo.ts
//  * src/vs/editor/contrib/cursorUndo/test/browser/cursorUndo.test.ts
//  * src/vs/editor/common/cursor/cursor.ts (`trackSelection`, loser handling)
//
// `CursorUndoRedoController` rules covered here:
//  * history capacity is 50 entries (oldest dropped);
//  * a new selection change clears the redo stack;
//  * a selection change whose `oldSelections` equals the undo stack top is not
//    pushed again;
//  * content edits clear both stacks (text undo/redo does not feed cursor
//    history);
//  * `cursorUndo`/`cursorRedo` have no precondition, so they work read-only;
//  * each history element stores the viewport scroll offset.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int el, int ec) => Selection(sl, sc, el, ec);

void main() {
  test('issue #82535 - edge case with cursorUndo', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    controller.applyTextInput(
      'hello',
      selectionAnchorOffset: 5,
      selectionExtentOffset: 5,
    );
    // press left
    controller.executeCommand('cursorLeft');
    // press Delete
    controller.executeCommand('deleteRight');
    expect(controller.value, 'hell');
    expect(controller.primarySelection, caret(1, 5));

    // press left
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection, caret(1, 4));

    // press Ctrl+U
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 5));
  });

  test('issue #82535 - edge case with cursorUndo (reverse)', () {
    final MonacoEditorController controller = MonacoEditorController(text: '');
    addTearDown(controller.dispose);
    // type "hell", then "o" (same typing group)
    controller.applyTextInput(
      'hell',
      selectionAnchorOffset: 4,
      selectionExtentOffset: 4,
    );
    controller.applyTextInput(
      'hello',
      selectionAnchorOffset: 5,
      selectionExtentOffset: 5,
    );
    expect(controller.value, 'hello');
    expect(controller.primarySelection, caret(1, 6));

    // press Ctrl+U: content edits cleared the cursor history, so nothing moves
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 6));
  });

  test('keeps at most 50 cursor history entries', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'x' * 100,
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    for (int i = 0; i < 60; i++) {
      controller.executeCommand('cursorRight');
    }
    expect(controller.primarySelection, caret(1, 61));

    for (int i = 0; i < 50; i++) {
      expect(controller.executeCommand('cursorUndo'), isTrue);
    }
    // The 50 most recent previous states are columns 60..11.
    expect(controller.primarySelection, caret(1, 11));

    // The 51st undo is a no-op; the oldest state (column 1) was dropped.
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 11));
  });

  test('a new selection change clears the redo stack', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 2));

    // Moving the cursor again drops the redo state.
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection, caret(1, 1));
    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 1));
  });

  test('cursorRedo walks the history forward again', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 4));

    controller.executeCommand('cursorUndo');
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 2));
    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 3));
    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 4));
    // Nothing left to redo.
    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 4));
  });

  test('restores multi-cursor selections', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar foo foo',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('editor.action.selectHighlights');
    expect(controller.selections, hasLength(3));

    controller.executeCommand('cursorUndo');
    expect(controller.selections, <Selection>[sel(1, 1, 1, 4)]);
    controller.executeCommand('cursorRedo');
    expect(controller.selections, hasLength(3));
  });

  test('restores reversed selections exactly', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRightSelect');
    controller.executeCommand('cursorRightSelect');
    expect(controller.primarySelection, sel(1, 1, 1, 3));
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection, caret(1, 1));
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, sel(1, 1, 1, 3));
    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 1));
  });

  test('content edits clear cursor history; text undo does not refill it', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 3));

    // Type at the caret: content edit clears both cursor stacks.
    controller.applyTextInput(
      'abXc',
      selectionAnchorOffset: 3,
      selectionExtentOffset: 3,
      closeUndoGroup: true,
    );
    expect(controller.value, 'abXc');
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 4));

    // Text undo restores the text and the pre-edit selection, but the cursor
    // history stays empty (`onDidChangeModelContent` clears it).
    controller.undo();
    expect(controller.value, 'abc');
    expect(controller.primarySelection, caret(1, 3));
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 3));
  });

  test('cursorUndo and cursorRedo work on a read-only model', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    expect(controller.executeCommand('cursorRight'), isTrue);
    expect(controller.primarySelection, caret(1, 2));
    expect(controller.executeCommand('cursorUndo'), isTrue);
    expect(controller.primarySelection, caret(1, 1));
    expect(controller.executeCommand('cursorRedo'), isTrue);
    expect(controller.primarySelection, caret(1, 2));
  });

  test('records and restores the viewport scroll offset with each entry', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);
    double scrollTop = 0;
    double scrollLeft = 0;
    controller.attachCursorHistoryScroll(
      readTop: () => scrollTop,
      readLeft: () => scrollLeft,
      restore: (double top, double left) {
        scrollTop = top;
        scrollLeft = left;
      },
    );
    controller.setSelections(<Selection>[caret(1, 1)]);

    scrollTop = 5;
    scrollLeft = 1;
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 2));

    scrollTop = 10;
    scrollLeft = 2;
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 3));

    scrollTop = 20;
    scrollLeft = 4;
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 2));
    expect(scrollTop, 10);
    expect(scrollLeft, 2);

    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 3));
    expect(scrollTop, 20);
    expect(scrollLeft, 4);
  });

  test('selection changes from content edits are not pushed to history', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 2));

    // The content edit maps the cursor through the change, but the cursor
    // history is cleared instead of recording the pre-edit selection (upstream
    // `onDidChangeModelContent` clears both stacks; `onDidChangeCursorSelection`
    // ignores changes whose model version changed).
    controller.value = 'abXc';
    final Selection afterEdit = controller.primarySelection;
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, afterEdit);
  });
}
