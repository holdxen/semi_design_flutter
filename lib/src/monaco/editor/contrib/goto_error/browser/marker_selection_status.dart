// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/goto_error/browser/markerSelectionStatus.ts
// (71 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased TS interfaces (`ICodeEditor`, `IContextKeyService`,
// `IMarkerService`) are read via `as dynamic`.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../../base/common/resources.dart' show isEqual;
import '../../../../platform/markers/common/markers.dart'
    show MarkerSeverity;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation, registerEditorContribution;
import '../../../common/core/range.dart' show Range;
import '../../../common/editor_context_keys.dart' show EditorContextKeys;

class MarkerSelectionStatus extends Disposable {
  MarkerSelectionStatus(
    this._editor,
    Object contextKeyService,
    this._markerService,
  ) : super() {
    _ctxHasDiagnostics = (EditorContextKeys.selectionHasDiagnostics as dynamic)
        .bindTo(contextKeyService) as dynamic;

    register((_editor as dynamic).onDidChangeCursorSelection(() => _update()) as IDisposable);
    register((_editor as dynamic).onDidChangeModel(() => _update()) as IDisposable);
    register((_markerService as dynamic).onMarkerChanged((List<dynamic> e) {
      final Object? model = (_editor as dynamic).getModel();
      if (model != null &&
          e.any((dynamic uri) => isEqual(uri, (model as dynamic).uri as dynamic))) {
        _update();
      }
    }) as IDisposable);

    _update();
  }

  static const String ID = 'editor.contrib.markerSelectionStatus';

  final Object _editor;
  final Object _markerService;
  late final dynamic _ctxHasDiagnostics;

  @override
  void dispose() {
    (_ctxHasDiagnostics as dynamic).reset();
    super.dispose();
  }

  void _update() {
    final Object? model = (_editor as dynamic).getModel();
    final Object? selection = (_editor as dynamic).getSelection();
    if (model == null || selection == null) {
      (_ctxHasDiagnostics as dynamic).reset();
      return;
    }

    final List<dynamic> markers = (_markerService as dynamic).read(<String, Object?>{
      'resource': (model as dynamic).uri,
      'severities': MarkerSeverity.Error |
          MarkerSeverity.Warning |
          MarkerSeverity.Info,
    }) as List<dynamic>;

    final bool hasIntersecting = markers.any((dynamic marker) =>
        Range.areIntersecting(
          Range(
            marker.startLineNumber as int,
            marker.startColumn as int,
            marker.endLineNumber as int,
            marker.endColumn as int,
          ),
          selection as Range,
        ));
    (_ctxHasDiagnostics as dynamic).set(hasIntersecting);
  }
}

/// 1:1: module-level registration.
void registerMarkerSelectionStatus() {
  registerEditorContribution(MarkerSelectionStatus.ID, MarkerSelectionStatus,
      EditorContributionInstantiation.AfterFirstRender);
}
