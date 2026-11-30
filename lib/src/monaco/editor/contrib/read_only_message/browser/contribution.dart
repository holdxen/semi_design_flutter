// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/read_only_message/browser/contribution.ts
// (44 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/html_content.dart' show MarkdownString;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../nls.dart' show localize;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../message/browser/message_controller.dart' show MessageController;

/// 1:1: `export class ReadOnlyMessageController`.
class ReadOnlyMessageController extends Disposable {
  ReadOnlyMessageController(this.editor) : super() {
    register((editor as dynamic).onDidAttemptReadOnlyEdit(
        (dynamic e) => _onDidAttemptReadOnlyEdit()));
  }

  static const String ID = 'editor.contrib.readOnlyMessageController';

  final Object editor;

  void _onDidAttemptReadOnlyEdit() {
    final dynamic messageController = MessageController.get(editor);
    if (messageController != null && (editor as dynamic).hasModel()) {
      Object? message = (editor as dynamic).getOptions().get(EditorOption.readOnlyMessage);
      if (message == null) {
        if ((editor as dynamic).isSimpleWidget == true) {
          message = MarkdownString(localize('editor.simple.readonly',
              'Cannot edit in read-only input', const <Object?>[]));
        } else {
          message = MarkdownString(localize('editor.readonly',
              'Cannot edit in read-only editor', const <Object?>[]));
        }
      }
      messageController.showMessage(message, (editor as dynamic).getPosition());
    }
  }
}

/// 1:1: module-level registration.
void registerReadOnlyMessage() {
  registerEditorContribution(ReadOnlyMessageController.ID,
      ReadOnlyMessageController, EditorContributionInstantiation.BeforeFirstInteraction);
}
