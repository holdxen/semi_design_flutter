// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/lineSelection/browser/lineSelection.ts
// @bfbf12b (49 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `EditorAction` / registration come from the local
// editorExtensionsContracts.dart carrier (editorExtensions.ts still pending).
// ---------------------------------------------------------------------------

import '../../../../base/common/keyCodes.dart' show KeyCode, KeyMod;
import '../../../browser/editorExtensionsContracts.dart'
    show EditorAction, ServicesAccessor, registerEditorAction;
import '../../../common/cursor/cursorMoveCommands.dart' show CursorMoveCommands;
import '../../../common/cursorEvents.dart' show CursorChangeReason;
import '../../../common/editorContextKeys.dart' show EditorContextKeys;
import '../../../../nls.dart' show localize2;
import '../../../../platform/keybinding/common/keybindingsRegistry.dart'
    show KeybindingWeight;

/// 1:1: `interface ExpandLinesSelectionArgs`
class ExpandLinesSelectionArgs {
  ExpandLinesSelectionArgs({this.source});

  final String? source;
}

/// 1:1: `export class ExpandLineSelectionAction`
class ExpandLineSelectionAction extends EditorAction {
  @override
  String get id => 'expandLineSelection';

  @override
  Object get label => localize2('expandLineSelection', 'Expand Line Selection');

  @override
  Object? get precondition => null;

  /// 1:1: `kbOpts` from the source constructor.
  static Map<String, Object?> get _kbOpts => <String, Object?>{
        'weight': KeybindingWeight.EditorCore,
        'kbExpr': EditorContextKeys.textInputFocus,
        'primary': KeyMod.CtrlCmd | KeyCode.KeyL,
      };

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    ExpandLinesSelectionArgs a = args as ExpandLinesSelectionArgs? ??
        ExpandLinesSelectionArgs();
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }
    // Source calls `_getViewModel()` (TS `_` is a convention, not private).
    // Dart's `_` is library-private, so fall back to a public spelling.
    late final Object viewModel;
    try {
      viewModel = (editor as dynamic)._getViewModel() as Object;
    } catch (_) {
      viewModel = (editor as dynamic).getViewModel() as Object;
    }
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

void registerLineSelectionActions() {
  registerEditorAction(ExpandLineSelectionAction);
}
