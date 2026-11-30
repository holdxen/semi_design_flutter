// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlineCompletions/browser/view/inlineEdits/inlineEditsModel.ts
// (57 lines). Translated 1:1. Do not refactor.
//
// Adaptations: InlineCompletionsModel / inline completion / view-data types
// are opaque carriers; `isSuggestionInViewport` is an injectable seam because
// inlineCompletionsModel.dart is not ported yet.
// ---------------------------------------------------------------------------

import '../../../../../../base/common/event.dart' show Event;
import '../../../../../../base/common/observable.dart'
    show IObservable, derived;
import '../../../../../../base/common/platform.dart' show setTimeout0;
import '../../../../inlineCompletions/browser/view/inlineEdits/inline_edit_with_changes.dart' show InlineEditWithChanges;

/// 1:1: `isSuggestionInViewport(editor, inlineCompletion, reader)`.
typedef IsSuggestionInViewport = bool Function(
    Object editor, Object completion, Object reader);

/// Warning: This is not per inline edit id and gets created often.
/// @deprecated TODO@hediet remove
class ModelPerInlineEdit {
  ModelPerInlineEdit(
    this._model,
    this.inlineEdit,
    this.tabAction,
  )   : editorType = (_model as dynamic).editorType as Object,
        displayLocation = (inlineEdit.inlineCompletion as dynamic).hint as Object?,
        inViewPort = derived<bool, dynamic>(ModelPerInlineEdit, (Object? reader) =>
            isSuggestionInViewportFn(
                (_model as dynamic).editor as Object,
                inlineEdit.inlineCompletion,
                reader ?? const <String, Object>{})),
        onDidAccept = (_model as dynamic).onDidAccept as Event<void>;

  /// Test seam for the unported `isSuggestionInViewport`.
  static IsSuggestionInViewport isSuggestionInViewportFn =
      (Object editor, Object completion, Object reader) => true;

  final Object _model;
  final InlineEditWithChanges inlineEdit;
  final IObservable<int> tabAction;

  final Object editorType;
  final Object? displayLocation;
  final IObservable<bool> inViewPort;
  final Event<void> onDidAccept;

  void accept([bool? alternativeAction]) {
    (_model as dynamic).accept(null, alternativeAction);
  }

  void handleInlineEditShownNextFrame(Object viewKind, Object viewData) {
    final Object item = inlineEdit.inlineCompletion;
    final int timeWhenShown = DateTime.now().millisecondsSinceEpoch;
    (item as dynamic).addRef();
    setTimeout0(() {
      (_model as dynamic)
          .handleInlineSuggestionShown(item, viewKind, viewData, timeWhenShown);
      (item as dynamic).removeRef();
    });
  }
}
