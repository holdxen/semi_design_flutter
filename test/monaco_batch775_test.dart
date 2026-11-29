// 1:1 replay of the official suggest.test.ts suite against TS truth generated
// by tool/ts2dart/_batch775_truth.cjs (real 165-line TS test body + headless
// fakes for text model / language-feature registry / completion providers /
// provideSuggestionItems services).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/suggest/test/browser/suggest.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch775_truth.json').readAsStringSync())
        as Map<String, Object?>;

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is List) return value.map((Object? v) => _norm(v)).toList();
  return value;
}

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }

  test('official suite replayed against TS truth', () async {
    await official.runAll();
    final Map<String, Object?> actual = official.suggestTestRecords;
    expect(actual.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final Object? record = actual[entry.key];
      expect(record, isNotNull, reason: entry.key);
      final List<Object?> tsAsserts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>);
      final List<Object?> dartAsserts = (record as List<Object?>)
          .map((Object? a) => (a as List<Object?>).toList())
          .toList();
      expect(dartAsserts.length, equals(tsAsserts.length), reason: entry.key);
      for (int i = 0; i < dartAsserts.length; i++) {
        final List<Object?> a = dartAsserts[i] as List<Object?>;
        final List<Object?> b = tsAsserts[i] as List<Object?>;
        expect(a[0], equals(b[0]), reason: '${entry.key}#$i kind');
        expect(_norm(jsonDecode(a[1] as String)),
            equals(_norm(jsonDecode(b[1] as String))),
            reason: '${entry.key}#$i payload');
      }
    }
  });
}
