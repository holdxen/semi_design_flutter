// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/view/inline_edits/inlineEditsViewProducer.ts
// (97 lines). Translated 1:1. Do not refactor.
//
// Adaptations: observables, inline edit/model/view are injectable carriers.
// ---------------------------------------------------------------------------

import '../../../../../../base/common/lifecycle.dart'
    show Disposable, IDisposable;
import '../../../../../../base/common/observable.dart'
    show IObservable, IReader, derived;

/// 1:1: `InlineEditWithChanges` subset used here.
class InlineEditForProducer {
  InlineEditForProducer(this.inlineCompletion, this.edit);
  final Object inlineCompletion;
  final Object? edit;
}

/// 1:1: `ModelPerInlineEdit` subset used here.
class ModelPerInlineEditForProducer {
  ModelPerInlineEditForProducer(this.model, this.edit, this.tabAction);
  final Object model;
  final InlineEditForProducer edit;
  final Object tabAction;
}

/// 1:1: observable editor subset.
abstract class IObservableCodeEditor {
  IObservable<bool> get isFocused;
}

/// 1:1: environment.
class InlineEditsViewProducerEnvironment {
  InlineEditsViewProducerEnvironment({
    required this.observableCodeEditor,
    required this.createView,
  });
  final IObservableCodeEditor Function(Object editor) observableCodeEditor;
  final IDisposable Function(Object view, Object editor, Object inlineEditModel,
      Object gutterModel, Object gutterData, bool showCollapsed) createView;
}

/// 1:1: `InlineEditsViewAndDiffProducer`.
class InlineEditsViewAndDiffProducer extends Disposable {
  InlineEditsViewAndDiffProducer(
    this._editor,
    this._model,
    this._showCollapsed,
    this._env,
  ) {
    _editorObs = _env.observableCodeEditor(_editor);
    view = register(_env.createView(
      'InlineEditsView',
      _editor,
      _inlineEditModel,
      _model.map((Object? model, IReader r) => model == null ? null : 'simple'),
      (_inlineEdit as dynamic).map((Object? e, IReader r) => e == null ? null : 'gutter'),
      (_showCollapsed as dynamic).read(null),
    ));
  }

  final Object _editor;
  final IObservable<dynamic> _model;
  final IObservable<bool> _showCollapsed;
  final InlineEditsViewProducerEnvironment _env;
  late final IObservableCodeEditor _editorObs;
  late final IDisposable view;

  Object? readEditForTest() => (_inlineEdit as dynamic).read(null);
  Object? readModelForTest() => (_inlineEditModel as dynamic).read(null);

  late final dynamic _inlineEdit =
      derived<dynamic, dynamic>(this, (IReader reader) {
    final dynamic model = _model.read(reader);
    if (model == null) return null;
    if ((_editor as dynamic).getModel() == null) return null;
    final dynamic state = model.inlineEditState.read(reader);
    if (state == null) return null;
    final dynamic action = state.inlineSuggestion.action;
    Object? diffEdits;
    if (action != null && action.kind == 'edit') {
      final List<Object?> edits = (action.stringEdit.replacements as List<Object?>)
          .map((Object? e) => <String, Object?>{'text': (e as dynamic).newText})
          .toList();
      diffEdits = <String, Object?>{'edits': edits};
    }
    return InlineEditForProducer(state.inlineSuggestion, diffEdits);
  });

  late final dynamic _inlineEditModel =
      derived<dynamic, dynamic>(this, (IReader reader) {
    final dynamic model = _model.read(reader);
    if (model == null) return null;
    final InlineEditForProducer? edit = _inlineEdit.read(reader);
    if (edit == null) return null;
    final Object tabAction = derived<dynamic, dynamic>(this, (IReader r) {
      if (_editorObs.isFocused.read(r)) {
        if (model.tabShouldJumpToInlineEdit.read(r) == true) return 1;
        if (model.tabShouldAcceptInlineEdit.read(r) == true) return 2;
      }
      return 0;
    });
    return ModelPerInlineEditForProducer(model, edit, tabAction);
  });
}

