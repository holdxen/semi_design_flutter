// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/editor.worker.start.ts
// (48 lines). Translated 1:1. Do not refactor.
//
// Adaptations: web-worker bootstrap / host channel are injectable carriers.
// ---------------------------------------------------------------------------

/// 1:1: `IWorkerContext` subset.
class IWorkerContext {
  IWorkerContext(this.host, this.getMirrorModels);
  final Object host;
  final List<Object> Function() getMirrorModels;
}

/// 1:1: web worker environment.
class EditorWorkerStartEnvironment {
  EditorWorkerStartEnvironment({
    required this.initialize,
    required this.getChannel,
  });

  final Object Function(Object Function(Object server) callback) initialize;
  final Object Function(Object server) getChannel;
}

/// 1:1: `start<THost, TClient>(createClient)`.
Object start(
  Object Function(IWorkerContext context) createClient,
  EditorWorkerStartEnvironment env,
) {
  late Object client;
  late final Object webWorkerServer;
  webWorkerServer = env.initialize((Object workerServer) {
    final dynamic hostChannel = env.getChannel(workerServer);
    final Object host = _HostProxy(hostChannel);
    final IWorkerContext ctx = IWorkerContext(
      host,
      () => (webWorkerServer as dynamic).requestHandler.getModels() as List<Object>,
    );
    client = createClient(ctx);
    return hostChannel;
  });
  return client;
}

class _HostProxy {
  _HostProxy(this._channel);
  final dynamic _channel;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final String name = invocation.memberName.toString().replaceFirst('Symbol("', '').replaceFirst('")', '');
    if (name == 'then') return null;
    return _channel.$fhr(name, invocation.positionalArguments.toList());
  }
}
