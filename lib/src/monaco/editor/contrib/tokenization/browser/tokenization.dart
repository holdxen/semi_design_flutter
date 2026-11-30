// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/tokenization/browser/tokenization.ts
// @bfbf12b (34 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `EditorAction` / registration come from the local
// editorExtensionsContracts.dart carrier (editorExtensions.ts still pending).
// ---------------------------------------------------------------------------

import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../browser/editor_extensions_contracts.dart'
    show
        EditorAction,
        ServicesAccessor,
        registerEditorAction;
import '../../../../nls.dart' show localize2;

class ForceRetokenizeAction extends EditorAction {
  @override
  String get id => 'editor.action.forceRetokenize';

  @override
  Object get label => localize2('forceRetokenize', 'Developer: Force Retokenize');

  @override
  Object? get precondition => null;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    if (!((editor as dynamic).hasModel() as bool)) {
      return;
    }
    final Object model = (editor as dynamic).getModel() as Object;
    (model as dynamic).tokenization.resetTokenization();
    final StopWatch sw = StopWatch();
    (model as dynamic).tokenization.forceTokenization(
        (model as dynamic).getLineCount() as int);
    sw.stop();
    // ignore: avoid_print
    print('tokenization took ${sw.elapsed()}');
  }
}

void registerTokenizationActions() {
  registerEditorAction(ForceRetokenizeAction);
}
