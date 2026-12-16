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

  test('IME composition update and commit apply to every cursor', () {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'ab\ncd',
    );
    addTearDown(controller.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
      Selection.collapsed(const Position(2, 2)),
    ]);

    // Composition starts: the platform adds "n" at the primary caret.
    controller.applyTextInput(
      'anb\ncd',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.value, 'anb\ncnd');

    // Composition updates to "ni".
    controller.applyTextInput(
      'anib\ncnd',
      selectionAnchorOffset: 3,
      selectionExtentOffset: 3,
    );
    expect(controller.value, 'anib\ncnid');

    // Commit replaces the primary composition with "你"; each cursor's own
    // composition text must be replaced as well.
    controller.applyTextInput(
      'a\u4f60b\ncnid',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
    );
    expect(controller.value, 'a\u4f60b\nc\u4f60d');
    expect(controller.selections, <Selection>[
      Selection.collapsed(const Position(1, 3)),
      Selection.collapsed(const Position(2, 3)),
    ]);
  });
}
