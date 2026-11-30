// 1:1 replay of monaco-editor/src/languages/features/typescript/workerManager.ts.
// Truth: tool/ts2dart/_batch586_truth.cjs -> batch586_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/typescript/worker_manager.dart'
    show
        ITypeScriptWorker,
        ITypeScriptWorkerProxy,
        TypeScriptServiceDefaults,
        TypeScriptWorkerManager,
        TypeScriptWorkerManagerEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch586_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Proxy implements ITypeScriptWorkerProxy {
  _Proxy(this.events);
  final List<Object?> events;
  @override
  void updateExtraLibs(List<Object> libs) =>
      events.add('updateExtraLibs:${jsonEncode(libs)}');
}

class _Worker implements ITypeScriptWorker {
  _Worker(this.events);
  final List<Object?> events;
  late final _Proxy proxy = _Proxy(events);
  @override
  Future<ITypeScriptWorkerProxy> getProxy() async => proxy;
  @override
  Future<ITypeScriptWorkerProxy> withSyncedResources(List<Object> resources) async {
    events.add('sync:${jsonEncode(resources)}');
    return proxy;
  }

  @override
  void dispose() => events.add('disposeWorker');
}

class _Defaults implements TypeScriptServiceDefaults {
  _Defaults(this.events);
  final List<Object?> events;
  void Function()? _extra;
  void Function()? _config;
  @override
  Object Function(void Function()) get onDidChange => (void Function() cb) {
    _config = cb;
    return _Disposable(events, 'Config');
  };
  void fireConfig() => _config!();
  @override
  Object Function(void Function()) get onDidExtraLibsChange => (void Function() cb) {
    _extra = cb;
    return _Disposable(events, 'Extra');
  };
  void fireExtraLibs() => _extra!();
  @override
  Map<String, Object?> getCompilerOptions() => <String, Object?>{'target': 1};
  @override
  List<Object> getExtraLibs() => <Object>['lib1'];
  @override
  Map<String, Object?> get workerOptions => <String, Object?>{'customWorkerPath': 'p'};
  @override
  Map<String, Object?> get inlayHintsOptions => <String, Object?>{'enabled': true};
  @override
  bool getEagerModelSync() => true;
}

class _Disposable {
  _Disposable(this.events, this.name);
  final List<Object?> events;
  final String name;
  void dispose() => events.add('dispose${name}Listener');
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('WorkerManager matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final _Defaults defaults = _Defaults(events);
    final TypeScriptWorkerManagerEnvironment env =
        TypeScriptWorkerManagerEnvironment(
      createWebWorker: (Map<String, Object?> options) {
        events.add('createWorker:${options['moduleId']}:${options['label']}:${options['keepIdleModels']}:${jsonEncode(options['createData'])}');
        return _Worker(events);
      },
      getModels: () => <({String languageId, Object uri})>[
        (languageId: 'typescript', uri: 'ts1'),
        (languageId: 'json', uri: 'j1'),
      ],
    );
    final TypeScriptWorkerManager manager =
        TypeScriptWorkerManager('typescript', defaults, env);
    expect(events, expected['ctor']);

    events.clear();
    final Object client = await manager.getLanguageServiceWorker(<Object>['res1']);
    expect(<Object?>[client is _Proxy, events], expected['worker']);

    events.clear();
    await manager.getLanguageServiceWorker(<Object>['res2']);
    expect(events, expected['reuse']);

    events.clear();
    defaults.fireExtraLibs();
    await Future<void>.delayed(Duration.zero);
    expect(events, expected['extraLibs']);

    events.clear();
    defaults.fireConfig();
    expect(events, expected['config']);

    events.clear();
    manager.dispose();
    expect(events, expected['dispose']);
  });
}
