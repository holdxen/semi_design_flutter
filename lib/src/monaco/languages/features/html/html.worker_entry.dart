// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/html/html.worker.ts
// (15 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

/// 1:1: worker environment.
class HtmlWorkerBootstrapEnvironment {
  HtmlWorkerBootstrapEnvironment({
    required this.setMessageHandler,
    required this.initialize,
    required this.createWorker,
  });
  final void Function(void Function() handler) setMessageHandler;
  final void Function(Object Function(Object ctx, Object createData) factory)
      initialize;
  final Object Function(Object ctx, Object createData) createWorker;
}

/// 1:1: side-effect bootstrap.
void bootstrapHtmlWorker(HtmlWorkerBootstrapEnvironment env) {
  env.setMessageHandler(() {
    // ignore the first message
    env.initialize((Object ctx, Object createData) =>
        env.createWorker(ctx, createData));
  });
}
