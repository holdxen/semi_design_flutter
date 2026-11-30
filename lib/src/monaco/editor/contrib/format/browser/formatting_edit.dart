// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/format/browser/formattingEdit.ts
// (65 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/stable_editor_scroll.dart' show StableEditorScrollState;
import '../../../common/core/edit_operation.dart' show EditOperation, ISingleEditOperation;
import '../../../common/core/range.dart' show Range;

/// 1:1: `export class FormattingEdit`.
class FormattingEdit {
  /// 1:1: `private static _handleEolEdits`.
  static List<ISingleEditOperation> _handleEolEdits(
      Object editor, List<dynamic> edits) {
    int? newEol;
    final List<ISingleEditOperation> singleEdits = <ISingleEditOperation>[];

    for (final dynamic edit in edits) {
      if (edit.eol is int) {
        newEol = edit.eol as int;
      }
      if (edit.range != null && edit.text is String) {
        singleEdits.add(edit as ISingleEditOperation);
      }
    }

    if (newEol is int) {
      if ((editor as dynamic).hasModel()) {
        (editor as dynamic).getModel().pushEOL(newEol);
      }
    }

    return singleEdits;
  }

  /// 1:1: `private static _isFullModelReplaceEdit`.
  static bool _isFullModelReplaceEdit(
      Object editor, ISingleEditOperation edit) {
    if (!(editor as dynamic).hasModel()) {
      return false;
    }
    final Object model = (editor as dynamic).getModel() as Object;
    final Object editRange = (model as dynamic).validateRange(edit.range);
    final Object fullModelRange = (model as dynamic).getFullModelRange();
    return (fullModelRange as Range).equalsRange(editRange as Range);
  }

  /// 1:1: `static execute`.
  static void execute(
    Object editor,
    List<dynamic> edits,
    bool addUndoStops,
  ) {
    if (addUndoStops) {
      (editor as dynamic).pushUndoStop();
    }
    final StableEditorScrollState scrollState =
        StableEditorScrollState.capture(editor);
    final List<ISingleEditOperation> resolved =
        _handleEolEdits(editor, edits);
    if (resolved.length == 1 &&
        _isFullModelReplaceEdit(editor, resolved[0])) {
      (editor as dynamic).executeEdits(
        'formatEditsCommand',
        resolved
            .map((ISingleEditOperation edit) => EditOperation.replace(
                Range.lift(edit.range)!, edit.text))
            .toList(),
      );
    } else {
      (editor as dynamic).executeEdits(
        'formatEditsCommand',
        resolved
            .map((ISingleEditOperation edit) => EditOperation.replaceMove(
                Range.lift(edit.range)!, edit.text))
            .toList(),
      );
    }
    if (addUndoStops) {
      (editor as dynamic).pushUndoStop();
    }
    scrollState.restoreRelativeVerticalPositionOfCursor(editor);
  }
}
