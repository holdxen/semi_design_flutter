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

  test('auto-closing applies to every cursor', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
    controller.applyTextInput(
      'a(\nb',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.value, 'a()\nb()');
    expect(controller.selections, <Selection>[caret(1, 3), caret(2, 3)]);
  });

  test('auto-surround applies to every selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab\ncd',
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[sel(1, 1, 1, 3), sel(2, 1, 2, 3)]);
    controller.applyTextInput(
      '(ab\ncd',
      selectionAnchorOffset: 1,
      selectionExtentOffset: 1,
    );
    expect(controller.value, '(ab)\n(cd)');
    // Upstream SurroundSelectionCommand keeps the surrounded text selected for
    // every cursor.
    expect(controller.selections, <Selection>[
      sel(1, 2, 1, 4),
      sel(2, 2, 2, 4),
    ]);
  });

  test('auto-closing honours the never and beforeWhitespace modes', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      languageId: 'dart',
      options: MonacoEditorOptions(
        autoClosingBrackets: MonacoAutoClosingBehavior.never,
      ),
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 2), caret(2, 2)]);
    controller.applyTextInput(
      'a(\nb',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.value, 'a(\nb(');

    controller.options = controller.options.copyWith(
      autoClosingBrackets: MonacoAutoClosingBehavior.beforeWhitespace,
    );
    controller.value = 'a b c';
    controller.setSelections(<Selection>[caret(1, 3), caret(1, 5)]);
    controller.applyTextInput(
      'a (b c',
      selectionAnchorOffset: 3,
      selectionExtentOffset: 3,
    );
    expect(controller.value, 'a (b (c');

    controller.value = 'a b c';
    controller.setSelections(<Selection>[caret(1, 2), caret(1, 4)]);
    controller.applyTextInput(
      'a( b c',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.value, 'a() b() c');
  });

  test('jumpToBracket moves between matching brackets', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo(bar)',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.jumpToBracket');
    expect(controller.primarySelection, caret(1, 8));
    controller.executeCommand('editor.action.jumpToBracket');
    expect(controller.primarySelection, caret(1, 4));
  });

  test('insertLineBefore and insertLineAfter keep line indentation', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: '  foo',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.insertLineBefore');
    expect(controller.value, '  \n  foo');
    expect(controller.primarySelection, caret(1, 3));

    controller.value = '  foo';
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.insertLineAfter');
    expect(controller.value, '  foo\n  ');
    expect(controller.primarySelection, caret(2, 3));
  });

  test('cursorColumnSelect creates a same-column multi-cursor selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcd\nefgh\nij',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[caret(1, 3)]);
    controller.executeCommand('cursorColumnSelectDown');
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
    ]);
    controller.executeCommand('cursorColumnSelectRight');
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 4),
      Selection(2, 3, 2, 4),
    ]);
    controller.executeCommand('cursorColumnSelectDown');
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 4),
      Selection(2, 3, 2, 4),
      Selection(3, 3, 3, 3),
    ]);
    controller.executeCommand('cursorColumnSelectLeft');
    expect(controller.selections, <Selection>[
      Selection(1, 3, 1, 3),
      Selection(2, 3, 2, 3),
      Selection(3, 3, 3, 3),
    ]);
  });
}
