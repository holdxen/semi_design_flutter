// ---------------------------------------------------------------------------
// Port of monaco-editor/src/languages/features/json/workerManager.ts
// (91 lines). Translated 1:1. Do not refactor.
//
// Adaptations: worker bootstrap, timers and defaults are injectable carriers.
// ---------------------------------------------------------------------------

import 'dart:async' show Future;

/// 1:1: `LanguageServiceDefaults` subset.
abstract class LanguageServiceDefaults {
  String get languageId;
  Object get options;
  Map<String, Object?> get diagnosticsOptions;
  Object Function(void Function() callback) get onDidChange;
}

/// 1:1: web worker subset.
abstract class IStyleWorker {
  Future<Object> getProxy();
  Future<void> withSyncedResources(List<Object> resources);
  void dispose();
}

/// 1:1: environment for timers and worker creation.
class WorkerManagerEnvironment {
  WorkerManagerEnvironment({
    required this.setInterval,
    required this.clearInterval,
    required this.createWebWorker,
    required this.now,
  });
  final Object Function(void Function() callback) setInterval;
  final void Function(Object handle) clearInterval;
  final IStyleWorker Function(Object options) createWebWorker;
  final int Function() now;
}

/// 1:1: `WorkerManager`.
class WorkerManager {
  WorkerManager(this._defaults, this._env) {
    _worker = null;
    _client = null;
    _idleCheckInterval = _env.setInterval(_checkIfIdle);
    _lastUsedTime = 0;
    _configChangeListener = _defaults.onDidChange(_stopWorker);
  }

  static const int STOP_WHEN_IDLE_FOR = 2 * 60 * 1000; // 2min

  final LanguageServiceDefaults _defaults;
  final WorkerManagerEnvironment _env;
  IStyleWorker? _worker;
  Future<Object>? _client;
  late final Object _idleCheckInterval;
  late final Object _configChangeListener;
  int _lastUsedTime = 0;

  void _stopWorker() {
    final IStyleWorker? worker = _worker;
    if (worker != null) {
      worker.dispose();
      _worker = null;
    }
    _client = null;
  }

  void dispose() {
    _env.clearInterval(_idleCheckInterval);
    (_configChangeListener as dynamic).dispose();
    _stopWorker();
  }

  void _checkIfIdle() {
    final IStyleWorker? worker = _worker;
    if (worker == null) return;
    final int timePassed = _env.now() - _lastUsedTime;
    if (timePassed > STOP_WHEN_IDLE_FOR) {
      _stopWorker();
    }
  }

  Future<Object> _getClient() {
    _lastUsedTime = _env.now();
    Future<Object>? client = _client;
    if (client == null) {
      final IStyleWorker worker = _env.createWebWorker(<String, Object?>{
        'moduleId': 'vs/language/json/jsonWorker',
        'label': _defaults.languageId,
        'createData': <String, Object?>{
          'languageSettings': _defaults.diagnosticsOptions,
          'languageId': _defaults.languageId,
          'enableSchemaRequest':
              _defaults.diagnosticsOptions['enableSchemaRequest'],
        },
      });
      _worker = worker;
      client = worker.getProxy();
      _client = client;
    }
    return client;
  }

  Future<Object> getLanguageServiceWorker(List<Object> resources) async {
    late final Object client;
    client = await _getClient();
    final IStyleWorker? worker = _worker;
    if (worker != null) {
      await worker.withSyncedResources(resources);
    }
    return client;
  }
}
