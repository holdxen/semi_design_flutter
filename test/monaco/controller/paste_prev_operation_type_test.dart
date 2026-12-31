// Upstream-derived test for `prevEditOperationType` on the paste producers
// (wave189, gap (d), from wave187-agent-di's report §6: "prev not set by
// every upstream producer").
//
// Reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/cursor/cursor.ts:386` — `_executeEditOperation`
//     records `opResult.type` in `_prevEditOperationType` after every batch
//     `CommandExecutor.executeCommands` applied (`if (result)`), before the
//     trailing push of `:389`.
//   * `cursorTypeEditOperations.ts:729,770,797` — all three paste producers
//     (`PasteOperation._blockPaste`, `_distributedPaste`, `_simplePaste`)
//     build `new EditOperationResult(EditOperationType.Other, …)`, so a
//     successful paste leaves `prev === Other`.
//   * `cursorTypeEditOperations.ts:1022-1034` — the typing dispatch consults
//     `shouldPushStackElementBetween(prev, getTypingOperation(...))` when
//     `_editGroupType` is null (the paste's trailing push cleared it): with
//     `prev === Other` vs `TypingOther` the rule "insert undo stop between
//     different operation types" (`:1033`) splits the typing into its own
//     undo group; with a stale `TypingOther` the keystroke merges into the
//     paste's group.
//
// Before this wave the port's `_paste()` producers never wrote
// `_prevEditOperationType`, so the field kept the pre-paste typing value.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/clipboard.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'paste records prevEditOperationType.Other so the next typing starts '
    'its own undo group (cursor.ts:386)',
    () async {
      final MonacoEditorController controller = MonacoEditorController(
        text: '',
        clipboard: MemoryMonacoClipboard('X'),
      );
      addTearDown(controller.dispose);

      // `applyTextInput` is the port's whole-document platform seam: the
      // text is the FULL new document and the offsets are the platform's
      // post-edit selection (`monaco_editor_controller.dart` — "the
      // platform's offsets are against the post-edit text").
      controller.applyTextInput(
        'ab',
        selectionAnchorOffset: 2,
        selectionExtentOffset: 2,
      );
      await _settle();
      expect(controller.value, 'ab');

      controller.executeCommand('editor.action.clipboardPasteAction');
      await _settle();
      expect(controller.value, 'abX');

      // The paste's trailing push cleared `_editGroupType`, so this typing
      // dispatch consults `prevEditOperationType` (the G7 state machine):
      // upstream's `Other` forces an undo stop before `TypingOther`.
      controller.applyTextInput(
        'abXc',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
      );
      await _settle();
      expect(controller.value, 'abXc');

      controller.undo();
      expect(controller.value, 'abX');
    },
  );
}
