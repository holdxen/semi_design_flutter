// 1:1 replay of editorTestServices.ts TestGlobalStyleSheet behavior.
// Truth: tool/ts2dart/_batch480_truth.cjs -> batch480_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/test/browser/editor_test_services.dart'
    show TestGlobalStyleSheet;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch480_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('TestGlobalStyleSheet matches the real TS results', () {
    final sheet = TestGlobalStyleSheet();
    sheet.insertRule('.a', 'color:red');
    sheet.insertRule('.b', 'color:blue');
    final Map<String, Object?> actual = <String, Object?>{
      'rules': List<String>.from(sheet.rules),
      'read': sheet.read(),
    };
    sheet.removeRulesContainingSelector('.a');
    actual['afterRemove'] = List<String>.from(sheet.rules);

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
