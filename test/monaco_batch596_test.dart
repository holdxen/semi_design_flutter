// 1:1 replay of editor/common/services/editorWebWorkerMain.ts.
// Truth: tool/ts2dart/_batch596_truth.cjs -> batch596_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/services/editor_web_worker_main.dart'
    show EditorWebWorkerMainEnvironment, bootstrapEditorWebWorker;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch596_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Worker {
  const _Worker(this.name);
  final String name;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('bootstrap matches real TS truth', () {
    final List<Object?> events = <Object?>[];
    bootstrapEditorWebWorker(EditorWebWorkerMainEnvironment(
      bootstrapWebWorker: (Object Function() factory) {
        events.add('bootstrap');
        final Object worker = factory();
        events.add('worker:${(worker as _Worker).name}');
      },
      createEditorWorker: (Object? context) {
        events.add('ctor:$context');
        return const _Worker('EditorWorker');
      },
    ));
    expect(events, expected['bootstrap']);
  });
}
