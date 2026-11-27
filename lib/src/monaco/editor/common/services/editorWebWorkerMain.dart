// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/services/editorWebWorkerMain.ts
// (11 lines). Translated 1:1. Do not refactor.
//
// Adaptations: bootstrap and worker construction are injected for replay.
// ---------------------------------------------------------------------------

/// 1:1: environment for web worker bootstrap.
class EditorWebWorkerMainEnvironment {
  EditorWebWorkerMainEnvironment({
    required this.bootstrapWebWorker,
    required this.createEditorWorker,
  });
  final void Function(Object Function() factory) bootstrapWebWorker;
  final Object Function(Object? context) createEditorWorker;
}

/// 1:1: side-effect bootstrap.
void bootstrapEditorWebWorker(EditorWebWorkerMainEnvironment env) {
  env.bootstrapWebWorker(() => env.createEditorWorker(null));
}
