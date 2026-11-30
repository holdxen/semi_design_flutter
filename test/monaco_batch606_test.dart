// 1:1 replay of monaco-editor/src/languages/features/typescript/ts.worker.ts.
// Truth: tool/ts2dart/_batch606_truth.cjs -> batch606_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/typescript/ts.worker_entry.dart'
    show TsWorkerBootstrapEnvironment, bootstrapTsWorker;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch606_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('ts worker bootstrap matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    void Function()? handler;
    Object Function(Object, Object)? factory;
    final TsWorkerBootstrapEnvironment env = TsWorkerBootstrapEnvironment(
      setMessageHandler: (void Function() h) {
        handler = h;
        events.add('handlerInstalled');
      },
      initialize: (Object Function(Object, Object) f) {
        factory = f;
        events.add('initialize');
      },
      create: (Object ctx, Object data) {
        events.add(<Object?>['create', ctx, data]);
        return 'worker';
      },
      typeScriptWorker: 'TypeScriptWorker',
      libFileMap: 'libFileMap',
      ts: 'ts',
    );
    final Object exports = bootstrapTsWorker(env);
    expect((handler != null) ? 'function' : 'undefined', expected['handler']);
    events.clear();
    handler!();
    expect(events, expected['first']);
    events.clear();
    factory!('ctx', <String, Object?>{'opt': 1});
    expect(events, expected['worker']);
    final dynamic e = exports;
    expect(<String>[
      'TypeScriptWorker',
      'create',
      'initialize',
      'libFileMap',
      'ts',
    ].where((String key) => _hasExport(e, key)).toList()..sort(),
        expected['exports']);
  });
}

bool _hasExport(Object value, String key) {
  switch (key) {
    case 'TypeScriptWorker':
      return (value as dynamic).TypeScriptWorker != null;
    case 'create':
      return (value as dynamic).create != null;
    case 'initialize':
      return (value as dynamic).initialize != null;
    case 'libFileMap':
      return (value as dynamic).libFileMap != null;
    case 'ts':
      return (value as dynamic).ts != null;
    default:
      return false;
  }
}
