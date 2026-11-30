// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/ts.worker.ts
// (19 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

/// 1:1: worker bootstrap environment.
class TsWorkerBootstrapEnvironment {
  TsWorkerBootstrapEnvironment({
    required this.setMessageHandler,
    required this.initialize,
    required this.create,
    required this.typeScriptWorker,
    required this.libFileMap,
    required this.ts,
  });
  final void Function(void Function() handler) setMessageHandler;
  final void Function(Object Function(Object ctx, Object createData) factory)
      initialize;
  final Object Function(Object ctx, Object createData) create;
  final Object typeScriptWorker;
  final Object libFileMap;
  final Object ts;
}

/// 1:1: re-exported surface.
class TsWorkerExports {
  TsWorkerExports(this.env);
  final TsWorkerBootstrapEnvironment env;
  Object get TypeScriptWorker => env.typeScriptWorker;
  Object Function(Object, Object) get create => env.create;
  Object get initialize => env.initialize;
  Object get libFileMap => env.libFileMap;
  Object get ts => env.ts;
}

/// 1:1: side-effect bootstrap.
TsWorkerExports bootstrapTsWorker(TsWorkerBootstrapEnvironment env) {
  env.setMessageHandler(() {
    // ignore the first message
    env.initialize((Object ctx, Object createData) =>
        env.create(ctx, createData));
  });
  return TsWorkerExports(env);
}
