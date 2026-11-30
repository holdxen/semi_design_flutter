// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/caretOperations/browser/caretOperations.ts
// (63 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize2;
import '../../../browser/editor_extensions.dart'
    show EditorAction, IActionOptions, ServicesAccessor, registerEditorAction;
import '../../../common/commands/command_interfaces.dart' show ICommand;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../caretOperations/browser/move_caret_command.dart' show MoveCaretCommand;

class MoveCaretAction extends EditorAction {
  MoveCaretAction(this.left, IActionOptions opts) : super(opts);

  final bool left;

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (!(editor as dynamic).hasModel()) {
      return;
    }

    final List<ICommand> commands = <ICommand>[];
    final List<dynamic> selections =
        ((editor as dynamic).getSelections() as List<dynamic>);

    for (final dynamic selection in selections) {
      commands.add(MoveCaretCommand(selection as dynamic, left));
    }

    (editor as dynamic).pushUndoStop();
    (editor as dynamic).executeCommands(id, commands);
    (editor as dynamic).pushUndoStop();
  }
}

class MoveCaretLeftAction extends MoveCaretAction {
  MoveCaretLeftAction()
      : super(true, IActionOptions(
          id: 'editor.action.moveCarretLeftAction',
          precondition: EditorContextKeys.writable,
          label: localize2('caret.moveLeft', 'Move Selected Text Left'),
        ));
}

class MoveCaretRightAction extends MoveCaretAction {
  MoveCaretRightAction()
      : super(false, IActionOptions(
          id: 'editor.action.moveCarretRightAction',
          precondition: EditorContextKeys.writable,
          label: localize2('caret.moveRight', 'Move Selected Text Right'),
        ));
}

/// 1:1: module-level registrations.
void registerCaretOperations() {
  registerEditorAction(() => MoveCaretLeftAction());
  registerEditorAction(() => MoveCaretRightAction());
}
