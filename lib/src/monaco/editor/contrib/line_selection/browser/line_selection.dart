// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/line_selection/browser/lineSelection.ts
// (35 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../nls.dart' show localize2;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        IActionOptions,
        ICommandKeybindingsOptions,
        ServicesAccessor,
        registerEditorAction;
import '../../../common/cursor/cursor_move_commands.dart'
    show CursorMoveCommands;
import '../../../common/cursor_events.dart' show CursorChangeReason;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;

/// 1:1: `interface ExpandLinesSelectionArgs`.
class ExpandLinesSelectionArgs {
  ExpandLinesSelectionArgs({this.source});
  String? source;
}

/// 1:1: `export class ExpandLineSelectionAction extends EditorAction`.
class ExpandLineSelectionAction extends EditorAction {
  ExpandLineSelectionAction()
      : super(IActionOptions(
          id: 'expandLineSelection',
          label: localize2('expandLineSelection', 'Expand Line Selection'),
          precondition: null,
          kbOpts: ICommandKeybindingsOptions(
            weight: KeybindingWeight.EditorCore,
            kbExpr: EditorContextKeys.textInputFocus,
            primary: KeyMod.CtrlCmd | KeyCode.KeyL,
          ),
        ));

  @override
  void run(ServicesAccessor accessor, Object editor, Object? args) {
    if (args is ExpandLinesSelectionArgs) {
      // keep the typed carrier
    } else if (args is Map) {
      args = ExpandLinesSelectionArgs(source: args['source'] as String?);
    } else {
      args = ExpandLinesSelectionArgs();
    }
    final ExpandLinesSelectionArgs a = args;
    if (!(editor as dynamic).hasModel()) {
      return;
    }
    // TS accesses the private `_getViewModel`; Dart uses a public bridge.
    final Object viewModel = (editor as dynamic).getViewModel();
    (viewModel as dynamic).model.pushStackElement();
    (viewModel as dynamic).setCursorStates(
      a.source,
      CursorChangeReason.Explicit,
      CursorMoveCommands.expandLineSelection(
          viewModel as dynamic, (viewModel as dynamic).getCursorStates()),
    );
    (viewModel as dynamic).revealAllCursors(a.source, true);
  }
}

// 1:1: side-effect registration.
// ignore: unused_element
final ExpandLineSelectionAction _registration =
    registerEditorAction<ExpandLineSelectionAction>(
        () => ExpandLineSelectionAction());
