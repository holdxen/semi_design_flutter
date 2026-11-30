// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/insertFinalNewLine/browser/insertFinalNewLine.ts
// @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations: `EditorAction`/`registerEditorAction` come from the
// local `editorExtensionsContracts.dart` carrier (editorExtensions.ts pending);
// `ICodeEditor`/`ServicesAccessor` are erased interfaces carried structurally.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions_contracts.dart'
    show EditorAction, IEditorActionOptions, registerEditorAction;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;
import '../../../../nls.dart' show localize2;
import '../../insertFinalNewLine/browser/insert_final_new_line_command.dart' show InsertFinalNewLineCommand;

/// Minimal `ICodeEditor` surface used here.
abstract class ICodeEditorForInsertFinalNewLine {
  Object? getSelection();
  void pushUndoStop();
  void executeCommands(String source, List<Object> commands);
}

/// 1:1: `export class InsertFinalNewLineAction extends EditorAction`
class InsertFinalNewLineAction extends EditorAction {
  InsertFinalNewLineAction()
      : _options = IEditorActionOptions(
          id: ID,
          label: localize2('insertFinalNewLine', 'Insert Final New Line'),
          precondition: EditorContextKeys.writable,
        );

  static const String ID = 'editor.action.insertFinalNewLine';

  final IEditorActionOptions _options;

  @override
  String get id => _options.id;
  @override
  Object get label => _options.label;
  @override
  Object? get precondition => _options.precondition;

  @override
  void run(Object accessor, Object editor, [Object? args]) {
    final ICodeEditorForInsertFinalNewLine codeEditor =
        editor as ICodeEditorForInsertFinalNewLine;
    final Object? selection = codeEditor.getSelection();
    if (selection == null) {
      return;
    }

    final InsertFinalNewLineCommand command =
        InsertFinalNewLineCommand(selection as dynamic);

    codeEditor.pushUndoStop();
    codeEditor.executeCommands(id, <Object>[command]);
    codeEditor.pushUndoStop();
  }
}

/// 1:1: `registerEditorAction(InsertFinalNewLineAction)`
void registerInsertFinalNewLineAction() =>
    registerEditorAction(InsertFinalNewLineAction);
