import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('Left/Right collapse a selection to its edge without moving', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);

    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection.getRange().isEmptyRange(), isTrue);
    expect(controller.primarySelection.positionColumn, 2);

    controller.setSelections(<Selection>[Selection(1, 2, 1, 5)]);
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection.getRange().isEmptyRange(), isTrue);
    expect(controller.primarySelection.positionColumn, 5);
  });

  test('collapsing follows active direction for reversed selections', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abcdef',
    );
    addTearDown(controller.dispose);

    controller.setSelections(<Selection>[Selection(1, 5, 1, 2)]);
    controller.executeCommand('cursorLeft');
    expect(controller.primarySelection.getRange().isEmptyRange(), isTrue);
    expect(controller.primarySelection.positionColumn, 2);

    controller.setSelections(<Selection>[Selection(1, 5, 1, 2)]);
    controller.executeCommand('cursorRight');
    expect(controller.primarySelection.getRange().isEmptyRange(), isTrue);
    expect(controller.primarySelection.positionColumn, 5);
  });
}
