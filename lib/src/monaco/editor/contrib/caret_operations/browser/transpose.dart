// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/caret_operations/browser/transpose.ts
// (84 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `ICodeEditor`/`ITextModel` are read via `as dynamic`; the
// module-level `registerEditorAction` call is exposed as a function.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../nls.dart' show localize2;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show EditorAction, IActionOptions, ServicesAccessor, registerEditorAction;
import '../../../common/commands/replace_command.dart' show ReplaceCommand;
import '../../../common/cursor/cursor_move_operations.dart' show MoveOperations;
import '../../../common/cursor_common.dart' show ICursorSimpleModel;
import '../../../common/core/range.dart' show Range;
import '../../../common/commands/command_interfaces.dart' show ICommand;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;

class TransposeLettersAction extends EditorAction {
  TransposeLettersAction()
      : super(IActionOptions(
          id: 'editor.action.transposeLetters',
          precondition: EditorContextKeys.writable,
          label: localize2('transposeLetters.label', 'Transpose Letters'),
          kbOpts: <String, Object?>{
            'kbExpr': EditorContextKeys.textInputFocus,
            'primary': 0,
            'mac': <String, Object?>{
              'primary': KeyMod.WinCtrl | KeyCode.KeyT,
            },
            'weight': KeybindingWeight.EditorContrib,
          },
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!(editor as dynamic).hasModel()) {
      return;
    }

    final Object model = (editor as dynamic).getModel() as Object;
    final ICursorSimpleModel simpleModel = model as ICursorSimpleModel;
    final List<ICommand> commands = <ICommand>[];
    final List<dynamic> selections =
        ((editor as dynamic).getSelections() as List<dynamic>);

    for (final dynamic selection in selections) {
      if (!(selection as dynamic).isEmpty()) {
        continue;
      }

      final int lineNumber = (selection as dynamic).startLineNumber as int;
      final int column = (selection as dynamic).startColumn as int;

      final int lastColumn = (model as dynamic).getLineMaxColumn(lineNumber);

      if (lineNumber == 1 && (column == 1 || (column == 2 && lastColumn == 2))) {
        continue;
      }

      final dynamic endPosition = column == lastColumn
          ? (selection as dynamic).getPosition()
          : MoveOperations.rightPosition(
              simpleModel,
              (selection as dynamic).getPosition().lineNumber as int,
              (selection as dynamic).getPosition().column as int,
            );

      final Object middlePosition = MoveOperations.leftPosition(
          simpleModel, endPosition as dynamic);
      final Object beginPosition = MoveOperations.leftPosition(
          simpleModel, middlePosition as dynamic);

      final String leftChar = (model as dynamic).getValueInRange(
          Range.fromPositions(beginPosition as dynamic, end: middlePosition as dynamic));
      final String rightChar = (model as dynamic).getValueInRange(
          Range.fromPositions(middlePosition as dynamic, end: endPosition as dynamic));

      final Range replaceRange = Range.fromPositions(
          beginPosition as dynamic, end: endPosition as dynamic);
      commands.add(ReplaceCommand(replaceRange, rightChar + leftChar));
    }

    if (commands.isNotEmpty) {
      (editor as dynamic).pushUndoStop();
      (editor as dynamic).executeCommands(id, commands);
      (editor as dynamic).pushUndoStop();
    }
  }
}

/// 1:1: module-level registration.
void registerTranspose() {
  registerEditorAction(() => TransposeLettersAction());
}
