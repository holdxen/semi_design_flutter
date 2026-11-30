// 1:1 replay of monaco-editor/src/languages/features/json/json.worker.ts.
// Truth: tool/ts2dart/_batch602_truth.cjs -> batch603_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/json/json.worker_entry.dart'
    show JsonWorkerBootstrapEnvironment, bootstrapJsonWorker;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch603_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('json worker bootstrap matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    void Function()? handler;
    Object Function(Object, Object)? factory;
    bootstrapJsonWorker(JsonWorkerBootstrapEnvironment(
      setMessageHandler: (void Function() h) {
        handler = h;
        events.add('handlerInstalled');
      },
      initialize: (Object Function(Object, Object) f) {
        factory = f;
        events.add('initialize');
      },
      createWorker: (Object ctx, Object data) {
        events.add(<Object?>['worker', 'JSONWorker', ctx, data]);
        return Object();
      },
    ));
    expect((handler != null) ? 'function' : 'undefined',
        expected['json:handler']);
    events.clear();
    handler!();
    expect(events, expected['json:first']);
    events.clear();
    factory!('ctx', <String, Object>{'opt': 1});
    expect(events, expected['json:worker']);
  });
}
