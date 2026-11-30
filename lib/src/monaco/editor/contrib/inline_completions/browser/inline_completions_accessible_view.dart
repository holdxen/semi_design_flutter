// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/inlineCompletionsAccessibleView.ts
// (90 lines). Translated 1:1. Do not refactor.
//
// Adaptations: accessible-view interfaces and the inline-completions model are
// opaque carriers; the text-edit/line-edit helpers are the real ported ones.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyExpr, ContextKeyExpression;
import '../../../../platform/instantiation/common/instantiation.dart'
    show ServicesAccessor;
import '../../../browser/services/code_editor_service.dart'
    show ICodeEditorService;
import '../../../common/core/edits/line_edit.dart' show LineEdit;
import '../../../common/core/edits/text_edit.dart' show TextEdit;
import '../../../common/model/text_model_text.dart' show TextModelText;
import '../../inlineCompletions/browser/controller/inline_completion_context_keys.dart'
    show InlineCompletionContextKeys;

/// 1:1: `AccessibleViewType` subset.
class AccessibleViewType {
  const AccessibleViewType._();
  static const String View = 'view';
}

/// 1:1: `AccessibleViewProviderId` subset.
class AccessibleViewProviderId {
  const AccessibleViewProviderId._();
  static const String InlineCompletions = 'inlineCompletions';
}

/// 1:1: `InlineCompletionsAccessibleView`.
class InlineCompletionsAccessibleView {
  final String type = AccessibleViewType.View;
  final int priority = 95;
  final String name = 'inline-completions';
  final Object? when = ContextKeyExpr.or(<ContextKeyExpression?>[
    InlineCompletionContextKeys.inlineSuggestionVisible,
    InlineCompletionContextKeys.inlineEditVisible,
  ]);

  Object? getProvider(ServicesAccessor accessor) {
    final Object codeEditorService = accessor.get(ICodeEditorService) as Object;
    final dynamic ces = codeEditorService;
    final Object? editor = ces.getActiveCodeEditor() ?? ces.getFocusedCodeEditor();
    if (editor == null) return null;

    final Object? model = (editor as dynamic).controller?.model?.get();
    if (model == null || (model as dynamic).state?.get() == null) return null;
    return InlineCompletionsAccessibleViewContentProvider(editor, model);
  }
}

/// 1:1: content provider.
class InlineCompletionsAccessibleViewContentProvider extends Disposable {
  InlineCompletionsAccessibleViewContentProvider(
    this._editor,
    this._model,
  ) {
    _onDidChangeContent = register(Emitter<void>());
    onDidChangeContent = _onDidChangeContent.event;
    options = <String, Object?>{
      'language': (_editor as dynamic).getModel()?.getLanguageId(),
      'type': AccessibleViewType.View,
    };
  }

  final Object _editor;
  final Object _model;
  late final Emitter<void> _onDidChangeContent;
  late final Event<void> onDidChangeContent;
  late final Map<String, Object?> options;

  final String id = AccessibleViewProviderId.InlineCompletions;
  final String verbositySettingKey =
      'accessibility.verbosity.inlineCompletions';

  String provideContent() {
    final dynamic model = _model;
    final Object? state = model.state.get();
    if (state == null) {
      throw StateError('Inline completion is visible but state is not available');
    }
    final dynamic s = state;
    if (s.kind == 'ghostText') {
      final String lineText = model.textModel
          .getLineContent(s.primaryGhostText.lineNumber) as String;
      final String? ghostText =
          s.primaryGhostText.renderForScreenReader(lineText) as String?;
      if (ghostText == null || ghostText.isEmpty) {
        throw StateError('Inline completion is visible but ghost text is not available');
      }
      return lineText + ghostText;
    }
    final TextModelText text = TextModelText(model.textModel);
    final LineEdit lineEdit = LineEdit.fromTextEdit(
        TextEdit((s.edits as List<Object?>).cast()), text);
    return lineEdit.humanReadablePatch(text.getLines());
  }

  void provideNextContent() {
    (_model as dynamic).next().then((_) => _onDidChangeContent.fire(null));
  }

  void providePreviousContent() {
    (_model as dynamic).previous().then((_) => _onDidChangeContent.fire(null));
  }

  void onClose() {
    (_model as dynamic).stop();
    (_editor as dynamic).focus();
  }
}
