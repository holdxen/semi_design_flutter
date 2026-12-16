import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  test('left/right move over an emoji as one character', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\u{1F600}b',
    );
    addTearDown(controller.dispose);

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    expect(controller.executeCommand('cursorRight'), isTrue);
    expect(controller.primarySelection.positionColumn, 4);

    expect(controller.executeCommand('cursorLeft'), isTrue);
    expect(controller.primarySelection.positionColumn, 2);
  });

  test('deleteRight deletes the whole surrogate pair', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\u{1F600}b',
    );
    addTearDown(controller.dispose);

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    controller.executeCommand('deleteRight');
    expect(controller.value, 'ab');
    expect(controller.primarySelection.positionColumn, 2);
  });

  test('deleteLeft deletes the whole surrogate pair', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\u{1F600}b',
    );
    addTearDown(controller.dispose);

    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    controller.executeCommand('deleteLeft');
    expect(controller.value, 'ab');
    expect(controller.primarySelection.positionColumn, 2);
  });
}
