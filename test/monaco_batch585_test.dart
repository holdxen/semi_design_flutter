// 1:1 replay of monaco-editor/src/languages/features/json/workerManager.ts.
// Truth: tool/ts2dart/_batch583_truth.cjs -> batch585_truth.json.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/json/worker_manager.dart'
    show IStyleWorker, LanguageServiceDefaults, WorkerManager, WorkerManagerEnvironment;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch585_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Defaults implements LanguageServiceDefaults {
  _Defaults(this.events);
  final List<Object?> events;
  @override
  String get languageId => 'json';
  @override
  Object get options => const <String, Object>{};
  @override
  Map<String, Object?> get diagnosticsOptions =>
      <String, Object?>{'enableSchemaRequest': true};
  @override
  Object Function(void Function()) get onDidChange => (void Function() cb) {
    _change = cb;
    return _Disposable(events);
  };
  void Function()? _change;
}

class _Disposable {
  _Disposable(this.events);
  final List<Object?> events;
  void dispose() => events.add('disposeListener');
}

class _Worker implements IStyleWorker {
  _Worker(this.events);
  final List<Object?> events;
  @override
  Future<Object> getProxy() async => <String, Object>{'id': 'client'};
  @override
  Future<void> withSyncedResources(List<Object> resources) async =>
      events.add('sync:${resources.length}');
  @override
  void dispose() => events.add('disposeWorker');
}

class _IdleHolder {
  void Function()? cb;
}

class _Env extends WorkerManagerEnvironment {
  _Env(this.events, this.nowValue, this.idle)
      : super(
          setInterval: (void Function() cb) {
            events.add('interval');
            idle.cb = cb;
            return 7;
          },
          clearInterval: (Object handle) => events.add('clearInterval:$handle'),
          createWebWorker: (Object options) {
            final Map<String, Object?> o = options as Map<String, Object?>;
            events.add('createWorker:${o['moduleId']}:${o['label']}');
            return _Worker(events);
          },
          now: () => nowValue.value,
        );
  final List<Object?> events;
  final _Clock nowValue;
  final _IdleHolder idle;
}

class _Clock {
  _Clock(this.value);
  int value;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('WorkerManager matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final _Clock clock = _Clock(1000);
    final _Defaults defaults = _Defaults(events);
    final _IdleHolder idle = _IdleHolder();
    final _Env env = _Env(events, clock, idle);
    final WorkerManager manager = WorkerManager(defaults, env);
    expect(events, expected['ctor']);

    events.clear();
    final Object client = await manager.getLanguageServiceWorker(<Object>['a', 'b']);
    expect(<Object?>[client, events], expected['worker']);

    events.clear();
    final Object client2 = await manager.getLanguageServiceWorker(<Object>['c']);
    expect(<Object?>[client2, events], expected['reuse']);

    events.clear();
    defaults._change!();
    expect(events, expected['configChange']);

    events.clear();
    await manager.getLanguageServiceWorker(<Object>['d']);
    clock.value += 3 * 60 * 1000;
    idle.cb!();
    expect(events, expected['idle']);

    events.clear();
    manager.dispose();
    expect(events, expected['dispose']);
  });
}
