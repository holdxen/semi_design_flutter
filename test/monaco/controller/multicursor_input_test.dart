import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('typed text is applied to every cursor', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab\ncd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(2, 2)),
    ]);

    // The platform inserted "X" at the primary caret (offset 1).
    controller.applyTextInput(
      'aXb\ncd',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );

    expect(controller.value, 'aXb\ncXd');
    expect(controller.selections, <Selection>[
      Selection.collapsed(const Position(1, 3)),
      Selection.collapsed(const Position(2, 3)),
    ]);
  });

  test('a selection-only platform update does not drop secondary cursors', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab\ncd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(2, 2)),
    ]);

    controller.applyTextInput(
      controller.value,
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.selections, hasLength(2));
  });
}
