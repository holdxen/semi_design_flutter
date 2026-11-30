// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/in_place_replace/browser/inPlaceReplace.ts
// (165 lines). Translated 1:1. Do not refactor.
//
// Adaptations: async helpers, worker, decorations and registries are injected.
// ---------------------------------------------------------------------------

import '../../../common/core/range.dart' show Range;

/// 1:1: worker result subset.
class IInplaceReplaceResult {
  IInplaceReplaceResult(this.range, this.value);
  final Range range;
  final String value;
}

/// 1:1: cancellable promise carrier.
class Cancellable<T> {
  Cancellable(this.future, this.cancel);
  final Future<T> future;
  final void Function() cancel;
}

/// 1:1: environment.
class InPlaceReplaceEnvironment {
  InPlaceReplaceEnvironment({
    required this.createCancelablePromise,
    required this.timeout,
    required this.canNavigateValueSet,
    required this.navigateValueSet,
    required this.createCommand,
    required this.registerContribution,
    required this.registerAction,
  });
  final Cancellable<Object?> Function(Future<Object?> Function() factory)
      createCancelablePromise;
  final Cancellable<void> Function(int ms) timeout;
  final bool Function(Object uri) canNavigateValueSet;
  final Future<IInplaceReplaceResult?> Function(Object uri, Object selection, bool up)
      navigateValueSet;
  final Object Function(Object range, Object selection, String value) createCommand;
  final void Function(String id, int instantiation) registerContribution;
  final void Function(String id) registerAction;
}

/// 1:1: `InPlaceReplaceController`.
class InPlaceReplaceController {
  InPlaceReplaceController(this._editor, this._env) {
    _decorations = (_editor as dynamic).createDecorationsCollection();
  }

  static const String ID = 'editor.contrib.inPlaceReplaceController';
  static Object? get(Object editor) =>
      (editor as dynamic).getContribution(ID) as Object?;

  final Object _editor;
  final InPlaceReplaceEnvironment _env;
  late final Object _decorations;
  Cancellable<Object?>? _currentRequest;
  Cancellable<void>? _decorationRemover;

  void dispose() {}

  Future<void>? run(String source, bool up) async {
    _currentRequest?.cancel();
    final dynamic editor = _editor;
    final Object? editorSelection = editor.getSelection();
    final Object? model = editor.getModel();
    if (model == null || editorSelection == null) return;
    final dynamic selection = editorSelection;
    if (selection.startLineNumber != selection.endLineNumber) return;

    final Object modelURI = (model as dynamic).uri as Object;
    if (!_env.canNavigateValueSet(modelURI)) return;

    final Cancellable<Object?> request = _env.createCancelablePromise(() =>
        _env.navigateValueSet(modelURI, editorSelection, up) as Future<Object?>);
    _currentRequest = request;
    final Object? result = await request.future;
    if (result == null) return;
    final dynamic r = result;
    if (r.range == null || r.value == null || (r.value as String).isEmpty) return;

    final Object editRange = r.range;
    Object finalSelection = editorSelection;
    final num diff = (r.value as String).length -
        (selection.endColumn - selection.startColumn);
    final Object highlightRange = <String, Object?>{
      'startLineNumber': r.range.startLineNumber,
      'startColumn': r.range.startColumn,
      'endLineNumber': r.range.endLineNumber,
      'endColumn': r.range.startColumn + (r.value as String).length,
    };
    if (diff > 1) {
      finalSelection = <String, Object?>{
        'startLineNumber': selection.startLineNumber,
        'startColumn': selection.startColumn,
        'endLineNumber': selection.endLineNumber,
        'endColumn': selection.endColumn + diff - 1,
      };
    }
    final Object command =
        _env.createCommand(editRange, finalSelection, r.value as String);
    editor.pushUndoStop();
    editor.executeCommand(source, command);
    editor.pushUndoStop();
    (_decorations as dynamic).set(<Object?>[
      <String, Object?>{'range': highlightRange, 'options': 'in-place-replace'}
    ]);
    _decorationRemover?.cancel();
    _decorationRemover = _env.timeout(350);
    await _decorationRemover!.future;
    (_decorations as dynamic).clear();
  }
}

/// 1:1: action ids.
const String upActionId = 'editor.action.inPlaceReplace.up';
const String downActionId = 'editor.action.inPlaceReplace.down';

/// 1:1: side-effect registrations.
void registerInPlaceReplace(InPlaceReplaceEnvironment env) {
  env.registerContribution(InPlaceReplaceController.ID, 4);
  env.registerAction(upActionId);
  env.registerAction(downActionId);
}
