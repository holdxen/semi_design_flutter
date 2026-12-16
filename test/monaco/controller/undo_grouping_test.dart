import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('typing followed by backspace are separate undo steps', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    addTearDown(controller.dispose);

    // Type "d" at the end through the input bridge API (offset-based).
    controller.applyTextInput(
      'abcd',
      selectionAnchorOffset: 4,
      selectionExtentOffset: 4,
    );
    expect(controller.value, 'abcd');

    controller.executeCommand('deleteLeft');
    expect(controller.value, 'abc');

    controller.undo();
    expect(
      controller.value,
      'abcd',
      reason: 'undoing the backspace must not undo the preceding typing',
    );
    controller.undo();
    expect(controller.value, 'abc');
  });

  test('consecutive deletes of the same type merge into one undo step', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 5)),
    ]);

    controller.executeCommand('deleteLeft');
    controller.executeCommand('deleteLeft');
    expect(controller.value, 'ab');

    controller.undo();
    expect(controller.value, 'abcd');
  });
}
