// Whole-line move/copy/delete commands (M3 linesOperations subset).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  test('moveLinesUpAction swaps the current line with the previous one', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc',
    );
    controller.setSelections(<Selection>[caret(3, 1)]);
    controller.executeCommand('editor.action.moveLinesUpAction');
    expect(controller.value, 'a\nc\nb');
    expect(controller.primarySelection.startLineNumber, 2);
    controller.dispose();
  });

  test('moveLinesDownAction swaps the current line with the next one', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc',
    );
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('editor.action.moveLinesDownAction');
    expect(controller.value, 'b\na\nc');
    expect(controller.primarySelection.startLineNumber, 2);
    controller.dispose();
  });

  test('moving past either edge is a no-op', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('editor.action.moveLinesUpAction');
    expect(controller.value, 'a\nb');
    controller.setSelections(<Selection>[caret(2, 1)]);
    controller.executeCommand('editor.action.moveLinesDownAction');
    expect(controller.value, 'a\nb');
    controller.dispose();
  });

  test('moveLinesDownAction moves a multi-line selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    controller.setSelections(<Selection>[sel(2, 1, 3, 2)]);
    controller.executeCommand('editor.action.moveLinesDownAction');
    expect(controller.value, 'a\nd\nb\nc');
    expect(controller.primarySelection.startLineNumber, 3);
    controller.dispose();
  });

  test('copyLinesDownAction duplicates the line below', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    controller.setSelections(<Selection>[caret(1, 1)]);
    controller.executeCommand('editor.action.copyLinesDownAction');
    expect(controller.value, 'a\na\nb');
    expect(controller.primarySelection.startLineNumber, 2);
    controller.dispose();
  });

  test('copyLinesDownAction handles the last line at EOF', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    controller.setSelections(<Selection>[caret(2, 1)]);
    controller.executeCommand('editor.action.copyLinesDownAction');
    expect(controller.value, 'a\nb\nb');
    expect(controller.primarySelection.startLineNumber, 3);
    controller.dispose();
  });

  test('copyLinesUpAction duplicates the line above', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    controller.setSelections(<Selection>[caret(2, 1)]);
    controller.executeCommand('editor.action.copyLinesUpAction');
    expect(controller.value, 'a\nb\nb');
    expect(controller.primarySelection.startLineNumber, 2);
    controller.dispose();
  });

  test('deleteLines removes the current line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc',
    );
    controller.setSelections(<Selection>[caret(2, 1)]);
    controller.executeCommand('editor.action.deleteLines');
    expect(controller.value, 'a\nc');
    expect(controller.primarySelection, caret(2, 1));
    controller.dispose();
  });

  test(
    'deleteLines removes the last line without leaving a trailing break',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
      );
      controller.setSelections(<Selection>[caret(2, 1)]);
      controller.executeCommand('editor.action.deleteLines');
      expect(controller.value, 'a');
      expect(controller.primarySelection, caret(1, 1));
      controller.dispose();
    },
  );

  test('deleteLines removes every line in a multi-line selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    controller.setSelections(<Selection>[sel(2, 1, 3, 2)]);
    controller.executeCommand('editor.action.deleteLines');
    expect(controller.value, 'a\nd');
    expect(controller.primarySelection, caret(2, 2));
    controller.dispose();
  });

  test(
    'joinLines joins the current line with the next and trims indentation',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\n  b\nc',
      );
      controller.setSelections(<Selection>[caret(1, 1)]);
      controller.executeCommand('editor.action.joinLines');
      expect(controller.value, 'a b\nc');
      // Upstream JoinLinesAction keeps the caret on the joined first line,
      // before the appended text (`trimmed.length - columnDeltaOffset + 1`).
      expect(controller.primarySelection, caret(1, 2));
      controller.dispose();
    },
  );

  test('joinLines joins a selected line range', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    controller.setSelections(<Selection>[sel(2, 1, 3, 2)]);
    controller.executeCommand('editor.action.joinLines');
    expect(controller.value, 'a\nb c\nd');
    controller.dispose();
  });

  test('sortLinesAscending and Descending sort the selected lines', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'c\na\nb',
    );
    controller.setSelections(<Selection>[sel(1, 1, 3, 2)]);
    controller.executeCommand('editor.action.sortLinesAscending');
    expect(controller.value, 'a\nb\nc');
    controller.setSelections(<Selection>[sel(1, 1, 3, 2)]);
    controller.executeCommand('editor.action.sortLinesDescending');
    expect(controller.value, 'c\nb\na');
    controller.dispose();
  });

  test('removeDuplicateLines keeps the first occurrence', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\na\nc',
    );
    controller.setSelections(<Selection>[sel(1, 1, 4, 2)]);
    controller.executeCommand('editor.action.removeDuplicateLines');
    expect(controller.value, 'a\nb\nc');
    controller.dispose();
  });

  test('reverseLines reverses the selected lines', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc',
    );
    controller.setSelections(<Selection>[sel(1, 1, 3, 2)]);
    controller.executeCommand('editor.action.reverseLines');
    expect(controller.value, 'c\nb\na');
    controller.dispose();
  });

  test('case transforms operate on the selected text', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'helloWorld foo_bar',
    );
    controller.setSelections(<Selection>[sel(1, 1, 1, 19)]);

    controller.executeCommand('editor.action.transformToUppercase');
    expect(controller.value, 'HELLOWORLD FOO_BAR');
    controller.executeCommand('editor.action.transformToLowercase');
    expect(controller.value, 'helloworld foo_bar');

    controller.value = 'helloWorld foo_bar';
    controller.setSelections(<Selection>[sel(1, 1, 1, 19)]);
    // Upstream snake/kebab only split camel and underscore boundaries; a
    // space is left untouched (see lines_operations_case_test.dart).
    controller.executeCommand('editor.action.transformToSnakecase');
    expect(controller.value, 'hello_world foo_bar');
    controller.executeCommand('editor.action.transformToKebabcase');
    expect(controller.value, 'hello-world foo-bar');
    controller.executeCommand('editor.action.transformToCamelcase');
    expect(controller.value, 'helloWorldFooBar');
    controller.executeCommand('editor.action.transformToPascalcase');
    expect(controller.value, 'HelloWorldFooBar');
    controller.dispose();
  });

  test(
    'duplicateSelection duplicates a non-empty selection and selects the copy',
    () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      controller.setSelections(<Selection>[sel(1, 1, 1, 3)]);
      controller.executeCommand('editor.action.duplicateSelection');
      expect(controller.value, 'ababc');
      expect(controller.primarySelection, sel(1, 3, 1, 5));
      controller.dispose();
    },
  );

  test('duplicateSelection with an empty selection copies the line down', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.duplicateSelection');
    expect(controller.value, 'abc\nabc');
    controller.dispose();
  });

  test('transpose swaps characters around the caret', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.transpose');
    expect(controller.value, 'bac');
    expect(controller.primarySelection, caret(1, 3));
    controller.dispose();
  });

  test('transpose at the end of a line swaps with the line break', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
    );
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.transpose');
    expect(controller.value, '\nab');
    controller.dispose();
  });

  test('transpose at the end of the last line is a no-op', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    controller.setSelections(<Selection>[caret(1, 4)]);
    controller.executeCommand('editor.action.transpose');
    expect(controller.value, 'abc');
    controller.dispose();
  });

  test('read-only blocks line operations', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb',
      options: MonacoEditorOptions(readOnly: true),
    );
    expect(controller.executeCommand('editor.action.deleteLines'), isFalse);
    expect(
      controller.executeCommand('editor.action.moveLinesUpAction'),
      isFalse,
    );
    expect(
      controller.executeCommand('editor.action.copyLinesDownAction'),
      isFalse,
    );
    expect(controller.value, 'a\nb');
    controller.dispose();
  });

  test('sort and dedup operate on every selection', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'b\na\nc\nd\na\nc',
    );
    controller.setSelections(<Selection>[sel(1, 1, 2, 2), sel(4, 1, 5, 2)]);
    controller.executeCommand('editor.action.sortLinesAscending');
    expect(controller.value, 'a\nb\nc\na\nd\nc');

    controller.value = 'b\nb\nc\na\na\nx';
    controller.setSelections(<Selection>[sel(1, 1, 2, 2), sel(4, 1, 5, 2)]);
    controller.executeCommand('editor.action.removeDuplicateLines');
    expect(controller.value, 'b\nc\na\nx');
    controller.dispose();
  });

  test('deleteLines deletes every multi-cursor line', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd',
    );
    controller.setSelections(<Selection>[caret(2, 1), caret(4, 1)]);
    controller.executeCommand('editor.action.deleteLines');
    expect(controller.value, 'a\nc');
    controller.dispose();
  });

  test('case transform works on empty selections and multiple cursors', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'foo bar',
    );
    controller.setSelections(<Selection>[caret(1, 2), caret(1, 6)]);
    controller.executeCommand('editor.action.transformToUppercase');
    expect(controller.value, 'FOO BAR');
    expect(controller.selections, <Selection>[caret(1, 2), caret(1, 6)]);
    controller.dispose();
  });

  test('transpose applies to every cursor', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab cd',
    );
    controller.setSelections(<Selection>[caret(1, 2), caret(1, 5)]);
    controller.executeCommand('editor.action.transpose');
    expect(controller.value, 'ba dc');
    controller.dispose();
  });
}
