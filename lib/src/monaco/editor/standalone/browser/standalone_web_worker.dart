// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/standaloneWebWorker.ts
// (100 lines). Translated 1:1. Do not refactor.
//
// Adaptations: the worker client, proxy and registries are injected carriers.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

/// 1:1: `IInternalWebWorkerOptions`.
class IInternalWebWorkerOptions {
  IInternalWebWorkerOptions({
    required this.worker,
    this.host,
    this.keepIdleModels,
  });
  final Object worker;
  final Map<String, Function>? host;
  final bool? keepIdleModels;
}

/// 1:1: `MonacoWebWorker` subset.
abstract class IMonacoWebWorker {
  void dispose();
  Future<Object> getProxy();
  Future<Object> withSyncedResources(List<Object> resources);
  Future<Object> fhr(String method, List<Object> args);
}

/// 1:1: base worker client seam.
abstract class IEditorWorkerClient {
  Future<Object> getProxyInternal();
  Future<void> workerWithSyncedResources(List<Object> resources);
  void dispose();
}

/// 1:1: environment.
class StandaloneWebWorkerEnvironment {
  StandaloneWebWorkerEnvironment({
    required this.createClient,
    required this.createProxy,
  });
  final IEditorWorkerClient Function(IInternalWebWorkerOptions options) createClient;
  final Object Function(Object Function(String method, List<Object> args) call)
      createProxy;
}

class _MonacoWebWorkerImpl implements IMonacoWebWorker {
  _MonacoWebWorkerImpl(this._client, this._host, this._env) {
    _foreignProxy = _client.getProxyInternal().then(
        (Object proxy) => _env.createProxy((String method, List<Object> args) =>
            (() {
              final dynamic p = proxy;
              if (p is Map) {
                return (p[r'$fmr'] as Function)(method, args);
              }
              return p.$fmr(method, args);
            })()));
  }

  final IEditorWorkerClient _client;
  final Map<String, Function>? _host;
  final StandaloneWebWorkerEnvironment _env;
  late final Future<Object> _foreignProxy;

  @override
  void dispose() => _client.dispose();

  @override
  Future<Object> getProxy() => _foreignProxy;

  @override
  Future<Object> withSyncedResources(List<Object> resources) =>
      _client.workerWithSyncedResources(resources).then((_) => getProxy());

  @override
  Future<Object> fhr(String method, List<Object> args) {
    final Function? fn = _host?[method];
    if (fn == null) {
      return Future<Object>.error(StateError(
          'Missing method $method or missing main thread foreign host.'));
    }
    try {
      return Future<Object>.value(
          (Function.apply(fn, args) ?? <String, Object>{}) as Object);
    } catch (e) {
      return Future<Object>.error(e);
    }
  }
}

/// 1:1: `createWebWorker`.
IMonacoWebWorker createWebWorker(
  Object modelService,
  Object webWorkerService,
  IInternalWebWorkerOptions opts,
  StandaloneWebWorkerEnvironment env,
) =>
    _MonacoWebWorkerImpl(
        env.createClient(opts), opts.host, env);
