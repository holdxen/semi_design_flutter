// 1:1 replay of editor/editor.worker.start.ts.
// Truth: tool/ts2dart/_batch582_truth.cjs -> batch582_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/editor.worker.start.dart'
    show EditorWorkerStartEnvironment, IWorkerContext, start;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch582_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Server {
  const _Server(this.events);
  final List<Object?> events;
  Object get requestHandler => _Handler(events);
}

class _Handler {
  _Handler(this.events);
  final List<Object?> events;
  List<Object> getModels() => <Object>['m1', 'm2'];
}

class _Channel {
  Object $fhr(String method, List<Object?> args) =>
      'fhr:$method:${args.length}';
}

void main() {
  test('worker start matches real TS truth', () {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final List<Object?> events = <Object?>[];
  final _Server server = _Server(events);
  late IWorkerContext capturedCtx;
  final EditorWorkerStartEnvironment env = EditorWorkerStartEnvironment(
    initialize: (Object Function(Object server) cb) {
      cb(server);
      events.add('channel');
      return server;
    },
    getChannel: (Object s) => _Channel(),
  );
  final Object client = start((IWorkerContext ctx) {
    capturedCtx = ctx;
    return 'client';
  }, env);

  expect(client, expected['client']);
  expect(capturedCtx.getMirrorModels(), expected['models']);
  expect((capturedCtx.host as dynamic).foo(1, 2), expected['hostCall']);
  expect((capturedCtx.host as dynamic).then == null, expected['then']);
  expect(events, expected['events']);
  });
}
