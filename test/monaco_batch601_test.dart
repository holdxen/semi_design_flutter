// 1:1 replay of editor/editor.main.ts.
// Truth: tool/ts2dart/_batch601_truth.cjs -> batch601_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/editor.main.dart' show initializeEditorMain;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch601_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('side-effect imports match real TS truth', () {
    final List<Object?> events = <Object?>[];
    initializeEditorMain((String path) => events.add(path));
    expect(events, expected['imports']);
  });
}
