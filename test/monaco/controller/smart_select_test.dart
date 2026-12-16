// Smart select: word -> line content -> line incl. EOL -> document.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));
Selection sel(int sl, int sc, int pl, int pc) => Selection(sl, sc, pl, pc);

void main() {
  test('expand grows from word to line to full document, shrink reverses it', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo bar\nbaz');
    controller.setSelections(<Selection>[caret(1, 2)]);

    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 1, 8));
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 2, 1));
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 2, 4));
    // No further level: stays put.
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 2, 4));

    controller.executeCommand('editor.action.smartSelect.shrink');
    expect(controller.primarySelection, sel(1, 1, 2, 1));
    controller.executeCommand('editor.action.smartSelect.shrink');
    expect(controller.primarySelection, sel(1, 1, 1, 8));
    controller.executeCommand('editor.action.smartSelect.shrink');
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.executeCommand('editor.action.smartSelect.shrink');
    expect(controller.primarySelection, caret(1, 2));
    controller.dispose();
  });

  test('a partial multi-line selection expands to whole lines first', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'abc\ndef\nghi');
    controller.setSelections(<Selection>[sel(1, 2, 2, 2)]);
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 2, 4));
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 3, 1));
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 3, 4));
    controller.dispose();
  });

  test('an unrelated selection change clears smart-select history', () {
    final MonacoEditorController controller =
        MonacoEditorController(text: 'foo bar');
    controller.setSelections(<Selection>[caret(1, 2)]);
    controller.executeCommand('editor.action.smartSelect.expand');
    controller.executeCommand('editor.action.smartSelect.expand');
    expect(controller.primarySelection, sel(1, 1, 1, 8));

    controller.setSelections(<Selection>[caret(1, 5)]);
    controller.executeCommand('editor.action.smartSelect.shrink');
    expect(controller.primarySelection, caret(1, 5));
    controller.dispose();
  });

  test('read-only allows smart select', () {
    final MonacoEditorController controller = MonacoEditorController(text: 'abc');
    controller.setSelections(<Selection>[caret(1, 2)]);
    expect(controller.executeCommand('editor.action.smartSelect.expand'), isTrue);
    expect(controller.primarySelection, sel(1, 1, 1, 4));
    controller.dispose();
  });
}
