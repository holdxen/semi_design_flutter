// 1:1 replay of editor/common/services/editorWorker.ts (service identifier).
// Truth: tool/ts2dart/_batch591_truth.cjs -> batch591_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/services/editor_worker.dart'
    show IEditorWorkerService;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch591_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  test('service decorator matches real TS truth', () {
    final Object expected = (truth['cases'] as List<dynamic>)[0][1] as Object;
    expect(IEditorWorkerService.toString().contains(expected as String), isTrue);
  });
}
