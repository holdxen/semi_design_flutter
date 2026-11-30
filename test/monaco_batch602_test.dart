// 1:1 replay of monaco-editor/src/languages/features/css/css.worker.ts.
// Truth: tool/ts2dart/_batch602_truth.cjs -> batch602_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/languages/features/css/css.worker_entry.dart'
    show CssWorkerBootstrapEnvironment, bootstrapCssWorker;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch602_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('css worker bootstrap matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    void Function()? handler;
    Object Function(Object, Object)? factory;
    bootstrapCssWorker(CssWorkerBootstrapEnvironment(
      setMessageHandler: (void Function() h) {
        handler = h;
        events.add('handlerInstalled');
      },
      initialize: (Object Function(Object, Object) f) {
        factory = f;
        events.add('initialize');
      },
      createWorker: (Object ctx, Object data) {
        events.add(<Object?>['worker', ctx, data]);
        return Object();
      },
    ));
    expect((handler != null) ? 'function' : 'undefined',
        expected['handlerInstalled']);
    events.clear();
    handler!();
    expect(events, expected['firstMessage']);
    events.clear();
    factory!('ctx', <String, Object>{'opt': 1});
    expect(events, expected['worker']);
  });
}
