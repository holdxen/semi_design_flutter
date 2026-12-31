// Seam tests for `EditOperationResult.followUp` — the `cursor.ts:393-394`
// slot of `CursorsController._executeEditOperation`.
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:354-395` — ordering inside
//     `_executeEditOperation`: `:361` Before push → command batch → `:389`
//     After push (outside `if (result)`) → `:393-394`
//     `if (result && opResult.followUp) { this._executeEditOperation(
//     opResult.followUp(this.getSelections()), editReason); }`. The recursion
//     re-enters the same function, so a follow-up result may carry a followUp
//     of its own and the chain only stops when one does not.
//   * `src/vs/editor/common/cursor/cursorCommon.ts:414` — the `followUp`
//     field itself.
//   * `src/vs/editor/common/cursor/cursorTypeEditOperations.ts:198-200` — the
//     only upstream producer's follow-up result is `false`/`false` with no
//     further `followUp`, i.e. real upstream recursion is exactly one level
//     deep.
//
// These use the new `followUp` parameter directly, so they cannot compile
// against the pre-wave185 `EditOperationResult`; the behavioural oracles live
// in `edit_operation_follow_up_test.dart` and fail on their own there.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/edit_operation_result.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

MonacoEditorController _controller({required String text}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(detectIndentation: false),
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('cursor.ts:393-394 — the followUp slot', () {
    test('runs after cursor.ts:389 push with the post-edit selections', () {
      final MonacoEditorController controller = _controller(text: 'abc');
      int calls = 0;
      List<Selection>? seen;
      controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
        editOperationResult: EditOperationResult(
          shouldPushStackElementBefore: true,
          shouldPushStackElementAfter: true,
          followUp: (List<Selection> postEditSelections) {
            calls++;
            seen = postEditSelections;
            controller.applyTextInput(
              'abcde',
              selectionAnchorOffset: 5,
              selectionExtentOffset: 5,
              editOperationResult: const EditOperationResult(),
            );
          },
        ),
      );
      expect(controller.value, 'abcde');
      expect(calls, 1, reason: 'one followUp per applied edit');
      expect(
        seen,
        <Selection>[caret(1, 5)],
        reason:
            '`opResult.followUp(this.getSelections())` (`cursor.ts:394`) is '
            'handed the selections *after* the edit that carried it',
      );

      // The ordering pin: `cursor.ts:389`'s push must already have closed the
      // first element before `:394` ran the callback, otherwise the two edits
      // share one element and a single Undo would drop both.
      controller.undo();
      expect(
        controller.value,
        'abcd',
        reason:
            '`shouldPushStackElementAfter` (`cursor.ts:389`) ran before the '
            'followUp (`cursor.ts:394`), so the follow-up edit undoes alone',
      );
      controller.undo();
      expect(controller.value, 'abc');
    });

    test('a followUp chain recurses one level per result and then stops', () {
      final MonacoEditorController controller = _controller(text: 'ab');
      final List<String> order = <String>[];
      controller.applyTextInput(
        'abc',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
        editOperationResult: EditOperationResult(
          followUp: (List<Selection> _) {
            order.add('one');
            controller.applyTextInput(
              'abcd',
              selectionAnchorOffset: 4,
              selectionExtentOffset: 4,
              editOperationResult: EditOperationResult(
                followUp: (List<Selection> _) {
                  order.add('two');
                  controller.applyTextInput(
                    'abcde',
                    selectionAnchorOffset: 5,
                    selectionExtentOffset: 5,
                    editOperationResult: const EditOperationResult(),
                  );
                },
              ),
            );
          },
        ),
      );
      expect(controller.value, 'abcde');
      expect(
        order,
        <String>['one', 'two'],
        reason:
            'each result may carry its own `followUp` (`cursor.ts:394` '
            'recurses); the chain ends with the `false`/`false` result that '
            'has none, exactly like `cursorTypeEditOperations.ts:198-200`, so '
            'the port terminates instead of looping',
      );
    });

    test('no followUp ⇒ the flags alone decide, byte-for-byte', () {
      final MonacoEditorController controller = _controller(text: 'ab');
      controller.applyTextInput(
        'abc',
        selectionAnchorOffset: 3,
        selectionExtentOffset: 3,
        editOperationResult: const EditOperationResult(
          shouldPushStackElementBefore: true,
          shouldPushStackElementAfter: true,
        ),
      );
      controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      expect(controller.value, 'abcd');
      controller.undo();
      expect(controller.value, 'abc');
      controller.undo();
      expect(controller.value, 'ab');
    });
  });
}
