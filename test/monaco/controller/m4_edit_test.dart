import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);
Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  test('applyTextInput does not modify a read-only model', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    addTearDown(controller.dispose);
    final bool applied = controller.applyTextInput(
      'abX',
      selectionAnchorOffset: 3,
      selectionExtentOffset: 3,
      closeUndoGroup: true,
    );
    expect(applied, isFalse);
    expect(controller.value, 'abc');
  });

  test(
    'tab on a partial single-line selection replaces it with indentation',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abcdef',
      );
      addTearDown(controller.dispose);
      controller.setSelections(<Selection>[sel(1, 3, 1, 5)]);
      controller.executeCommand('tab');
      expect(controller.value, 'ab  ef');
      expect(controller.primarySelection, caret(1, 5));
    },
  );

  test('tab on a full-line selection indents the line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab\ncd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[sel(1, 1, 2, 3)]);
    controller.executeCommand('tab');
    expect(controller.value, '    ab\n    cd');
  });

  test('tab on a blank line reindents from the previous line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'if {\n  ',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(2, 3)]);
    controller.executeCommand('tab');
    expect(controller.value, 'if {\n    ');
  });

  test('cursorUndo records ordinary cursor movement', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection, caret(1, 3));

    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 2));
    controller.executeCommand('cursorUndo');
    expect(controller.primarySelection, caret(1, 1));

    controller.executeCommand('cursorRedo');
    expect(controller.primarySelection, caret(1, 2));
  });

  test('content edits clear the cursor undo stack', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('cursorRight');
    controller.applyTextInput(
      'abXc',
      selectionAnchorOffset: 3,
      selectionExtentOffset: 3,
    );
    controller.executeCommand('cursorUndo');
    // The edit cleared the stack, so the cursor stays where typing left it.
    expect(controller.primarySelection, caret(1, 4));
  });
}
