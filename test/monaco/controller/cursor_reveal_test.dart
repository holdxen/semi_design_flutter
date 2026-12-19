// `InsertCursorAbove`/`InsertCursorBelow` call `viewModel.revealTopMostCursor`
// / `revealBottomMostCursor` after adding the cursor (`multicursor.ts:93,147`):
// the view reveals the newly added cursor — the top-most line after adding
// above, the bottom-most after adding below. This pins the controller-side
// hook (`onRevealCursor`) firing with the extreme cursor.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

void main() {
  test('adding a cursor above reveals the top-most cursor', () {
    final MonacoEditorController controller = MonacoEditorController(text: 'a\nb\nc');
    addTearDown(controller.dispose);
    final List<Position> revealed = <Position>[];
    controller.onRevealCursor = revealed.add;
    controller.setSelections(<Selection>[Selection(3, 1, 3, 1)]);

    controller.executeCommand('editor.action.insertCursorAbove');
    // The cursor moved to line 2; the top-most cursor (line 2) is revealed.
    expect(revealed, <Position>[const Position(2, 1)]);
  });

  test('adding a cursor below reveals the bottom-most cursor', () {
    final MonacoEditorController controller = MonacoEditorController(text: 'a\nb\nc');
    addTearDown(controller.dispose);
    final List<Position> revealed = <Position>[];
    controller.onRevealCursor = revealed.add;
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);

    controller.executeCommand('editor.action.insertCursorBelow');
    // The cursor moved to line 2; the bottom-most cursor (line 2) is revealed.
    expect(revealed, <Position>[const Position(2, 1)]);
  });

  test('no reveal when nothing was added', () {
    final MonacoEditorController controller = MonacoEditorController(text: 'a\nb');
    addTearDown(controller.dispose);
    final List<Position> revealed = <Position>[];
    controller.onRevealCursor = revealed.add;
    // Line 1 is the first line: adding above adds nothing.
    controller.setSelections(<Selection>[Selection(1, 1, 1, 1)]);
    controller.executeCommand('editor.action.insertCursorAbove');
    expect(revealed, isEmpty);
  });
}
