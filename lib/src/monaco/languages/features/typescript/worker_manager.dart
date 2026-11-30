// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/typescript/workerManager.ts
// (103 lines). Translated 1:1. Do not refactor.
//
// Adaptations: worker bootstrap, defaults and editor model lookup are injected.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

/// 1:1: `TypeScriptWorker` proxy subset.
abstract class ITypeScriptWorkerProxy {
  void updateExtraLibs(List<Object> libs);
}

/// 1:1: web worker subset.
abstract class ITypeScriptWorker {
  Future<ITypeScriptWorkerProxy> getProxy();
  Future<ITypeScriptWorkerProxy> withSyncedResources(List<Object> resources);
  void dispose();
}

/// 1:1: `LanguageServiceDefaults` subset.
abstract class TypeScriptServiceDefaults {
  Object Function(void Function() callback) get onDidChange;
  Object Function(void Function() callback) get onDidExtraLibsChange;
  Map<String, Object?> getCompilerOptions();
  List<Object> getExtraLibs();
  Map<String, Object?> get workerOptions;
  Map<String, Object?> get inlayHintsOptions;
  bool getEagerModelSync();
}

/// 1:1: environment.
class TypeScriptWorkerManagerEnvironment {
  TypeScriptWorkerManagerEnvironment({
    required this.createWebWorker,
    required this.getModels,
  });
  final ITypeScriptWorker Function(Map<String, Object?> options) createWebWorker;
  final List<({String languageId, Object uri})> Function() getModels;
}

/// 1:1: `WorkerManager`.
class TypeScriptWorkerManager {
  TypeScriptWorkerManager(this._modeId, this._defaults, this._env) {
    _worker = null;
    _client = null;
    _configChangeListener = _defaults.onDidChange(_stopWorker);
    _updateExtraLibsToken = 0;
    _extraLibsChangeListener =
        _defaults.onDidExtraLibsChange(_updateExtraLibs);
  }

  final String _modeId;
  final TypeScriptServiceDefaults _defaults;
  final TypeScriptWorkerManagerEnvironment _env;
  late final Object _configChangeListener;
  late final Object _extraLibsChangeListener;
  ITypeScriptWorker? _worker;
  Future<ITypeScriptWorkerProxy>? _client;
  int _updateExtraLibsToken = 0;

  void dispose() {
    (_configChangeListener as dynamic).dispose();
    (_extraLibsChangeListener as dynamic).dispose();
    _stopWorker();
  }

  void _stopWorker() {
    final ITypeScriptWorker? worker = _worker;
    if (worker != null) {
      worker.dispose();
      _worker = null;
    }
    _client = null;
  }

  Future<void> _updateExtraLibs() async {
    final ITypeScriptWorker? worker = _worker;
    if (worker == null) return;
    final int myToken = ++_updateExtraLibsToken;
    final ITypeScriptWorkerProxy proxy = await worker.getProxy();
    if (_updateExtraLibsToken != myToken) return;
    proxy.updateExtraLibs(_defaults.getExtraLibs());
  }

  Future<ITypeScriptWorkerProxy> _getClient() {
    Future<ITypeScriptWorkerProxy>? client = _client;
    if (client == null) {
      client = (() async {
        final ITypeScriptWorker worker =
            _env.createWebWorker(<String, Object?>{
          'moduleId': 'vs/language/typescript/tsWorker',
          'label': _modeId,
          'keepIdleModels': true,
          'createData': <String, Object?>{
            'compilerOptions': _defaults.getCompilerOptions(),
            'extraLibs': _defaults.getExtraLibs(),
            'customWorkerPath': _defaults.workerOptions['customWorkerPath'],
            'inlayHintsOptions': _defaults.inlayHintsOptions,
          },
        });
        _worker = worker;
        if (_defaults.getEagerModelSync()) {
          final List<Object> uris = _env
              .getModels()
              .where((m) => m.languageId == _modeId)
              .map((m) => m.uri)
              .toList();
          return worker.withSyncedResources(uris);
        }
        return worker.getProxy();
      })();
      _client = client;
    }
    return client;
  }

  Future<ITypeScriptWorkerProxy> getLanguageServiceWorker(
      List<Object> resources) async {
    final ITypeScriptWorkerProxy client = await _getClient();
    final ITypeScriptWorker? worker = _worker;
    if (worker != null) {
      await worker.withSyncedResources(resources);
    }
    return client;
  }
}
