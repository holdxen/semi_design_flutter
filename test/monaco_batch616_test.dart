// 1:1 replay of editor/standalone/browser/standaloneWebWorker.ts.
// Truth: tool/ts2dart/_batch616_truth.cjs -> batch616_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/standalone/browser/standalone_web_worker.dart'
    show
      IEditorWorkerClient,
      IInternalWebWorkerOptions,
      StandaloneWebWorkerEnvironment,
      createWebWorker;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch616_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Client implements IEditorWorkerClient {
  _Client(this.events);
  final List<Object?> events;
  @override
  Future<Object> getProxyInternal() {
    events.add('getProxy');
    return Future<Object>.value(<String, Object?>{
      r'$fmr': (String method, List<Object> args) => 'fmr:$method:${args.length}',
    });
  }

  @override
  Future<void> workerWithSyncedResources(List<Object> resources) async =>
      events.add('sync:${resources.length}');
  @override
  void dispose() => events.add('dispose');
}

class _Proxy {
  _Proxy(this.call);
  final Object Function(String method, List<Object> args) call;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName.toString() == 'Symbol("then")') return null;
    String name = invocation.memberName.toString();
    if (name.startsWith('Symbol("') && name.endsWith('")')) {
      name = name.substring(8, name.length - 2);
    }
    return call(name, invocation.positionalArguments.cast<Object>());
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('standalone web worker matches real TS truth', () async {
    final List<Object?> events = <Object?>[];
    final StandaloneWebWorkerEnvironment env = StandaloneWebWorkerEnvironment(
      createClient: (IInternalWebWorkerOptions opts) {
        events.add(<Object?>['ctor', opts.keepIdleModels]);
        return _Client(events);
      },
      createProxy: (Object Function(String, List<Object>) call) => _Proxy(call),
    );
    final Object worker = createWebWorker(
      'model',
      'service',
      IInternalWebWorkerOptions(
        worker: 'worker',
        host: <String, Function>{'ping': () => events.add('ping')},
        keepIdleModels: true,
      ),
      env,
    );
    expect(events, expected['ctor']);

    events.clear();
    final dynamic proxy = await (worker as dynamic).getProxy();
    expect(<Object?>[
      (proxy as dynamic).then == null,
      await (proxy as dynamic).foo(1, 2),
    ], expected['proxy']);

    events.clear();
    await (worker as dynamic).withSyncedResources(<Object>['a', 'b']);
    expect(events, expected['sync']);

    events.clear();
    await (worker as dynamic).fhr('ping', <Object>[]);
    expect(events, expected['fhr']);

    String message = '';
    try {
      await (worker as dynamic).fhr('missing', <Object>[]);
    } catch (e) {
      message = e.toString();
    }
    expect(message.contains(expected['missing'] as String), isTrue);
    (worker as dynamic).dispose();
  });
}
