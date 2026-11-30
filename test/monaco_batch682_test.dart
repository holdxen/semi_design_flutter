// 1:1 replay of the official LineHeightsManager suite (38 cases): every
// `assert.strictEqual` recorded by the Dart translation is compared with the
// value observed from the real TypeScript manager.
// Truth: _batch682_truth.cjs -> batch682_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/view_layout/line_heights.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch682_truth.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }

  test('official suite assertions replayed against TS truth', () {
    official.records.clear();
    official.runAll();
    expect(official.records.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final Object? actual = official.records[entry.key];
      expect(actual, isNotNull, reason: entry.key);
      final List<Object?> tsAsserts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>);
      final List<Object?> dartAsserts = (actual as List<Object?>)
          .map((Object? pair) => (pair as List<Object?>).toList())
          .toList();
      expect(dartAsserts, equals(tsAsserts), reason: entry.key);
    }
  });
}
