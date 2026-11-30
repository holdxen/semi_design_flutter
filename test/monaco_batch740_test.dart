// 1:1 replay of bracketMatching.test.ts against TS truth.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/bracket_matching/test/browser/bracket_matching.test.dart'
    as official;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch740_truth.json').readAsStringSync())
        as Map<String, Object?>;

/// Recursive normalization: every JSON number becomes a double so integer and
/// floating-point decodings of the same value compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is Map) {
    return value.map((Object? k, Object? v) =>
        MapEntry<String, Object?>(k.toString(), _norm(v)));
  }
  if (value is List) {
    return value.map((Object? v) => _norm(v)).toList();
  }
  return value;
}

void main() {
  test('official suite replayed against TS truth', () {
    official.runAll();
    final List<Object?> cases = _truth['cases']! as List<Object?>;
    expect(cases.length, 7);
    for (final Object? raw in cases) {
      final List<Object?> entry = raw as List<Object?>;
      final String name = entry[0] as String;
      final List<Object?> asserts =
          (entry[1] as Map<String, Object?>)['asserts']! as List<Object?>;
      final List<Object?> ts = asserts
          .map((Object? a) => _norm(jsonDecode((a as List<Object?>)[1] as String)))
          .toList();
      expect(_norm(official.bracketMatchingRecords[name]), equals(ts),
          reason: name);
    }
  });
}
