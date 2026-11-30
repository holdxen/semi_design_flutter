// 1:1 replay of the official ViewLineRenderer suite against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/common/view_layout/view_line_renderer.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch698_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? v) {
  if (v is List) return <Object?>['@list', ...v.map(_norm)];
  if (v is Map) {
    final List<String> keys =
        v.keys.map((Object? k) => k.toString()).toList()..sort();
    return <Object?>[
      '@obj',
      ...keys.map((String k) => <Object?>[k, _norm(v[k])]),
    ];
  }
  if (v is num) return v.toDouble();
  return v;
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }

  test('official suite replayed against TS truth', () {
    official.records.clear();
    official.runAll();
    expect(official.records.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final Object? actual = official.records[entry.key];
      expect(actual, isNotNull, reason: entry.key);
      final List<Object?> tsAsserts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>)
              .map((Object? a) => (a as List<Object?>).toList())
              .toList();
      final List<Object?> dartAsserts = (actual as List<Object?>)
          .map((Object? pair) => (pair as List<Object?>).toList())
          .toList();
      expect(dartAsserts.length, equals(tsAsserts.length), reason: entry.key);
      for (int i = 0; i < dartAsserts.length; i++) {
        final List<Object?> a = dartAsserts[i] as List<Object?>;
        final List<Object?> b = tsAsserts[i] as List<Object?>;
        expect(a[0], equals(b[0]), reason: '${entry.key}#$i kind');
        if (a[0] == 'snapshot') {
          expect(_norm(jsonDecode(a[1] as String)),
              equals(_norm(jsonDecode(b[1] as String))),
              reason: '${entry.key}#$i snapshot');
          expect(a[2], equals(b[2]), reason: '${entry.key}#$i ext');
        } else if (a[0] == 'json') {
          expect(_norm(jsonDecode(a[1] as String)),
              equals(_norm(jsonDecode(b[1] as String))),
              reason: '${entry.key}#$i json');
        } else {
          expect(a.sublist(1), equals(b.sublist(1)), reason: '${entry.key}#$i');
        }
      }
    }
  });
}
