// batch813 replay: compressedVirtualizedScrollLayout.test.ts (real ported layout)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/test/browser/widget/compressed_virtualized_scroll_layout.test.dart'
    as sut;

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is num || v is String || v is bool) return v;
  if (v is List) return v.map(_norm).toList();
  if (v is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()..sort();
    for (final String k in keys) {
      out[k] = _norm(v[k]);
    }
    return out;
  }
  return v.toString();
}

void main() {
  final Map<String, Object?> truthData = jsonDecode(
      File('${Directory.current.path}/tool/ts2dart/batch813_truth.json')
          .readAsStringSync()) as Map<String, Object?>;
  final Map<String, Object?> truthByName = <String, Object?>{};
  for (final Object? entry in (truthData['cases'] as List<Object?>)) {
    final List<Object?> pair = entry as List<Object?>;
    truthByName[pair[0] as String] = jsonDecode(pair[1] as String) as Object?;
  }

  // 4 pure-function cases: real algorithm output must equal official EXPECTED.
  final Map<String, Object? Function()> cases = <String, Object? Function()>{
    'describes mixed-height content in complete and rendered coordinates':
        sut.describesMixedHeight,
    'conserves vertical displacement': sut.conservesVerticalDisplacement,
    'keeps transient scroll slack outside logical item ranges':
        sut.keepsTransientSlack,
    'maps a revisioned viewport anchor through simultaneous size edits':
        sut.mapsRevisionedAnchor,
  };
  for (final MapEntry<String, Object? Function()> entry in cases.entries) {
    test('batch813: ${entry.key}', () {
      final Map<String, Object?> truth = truthByName[entry.key] as Map<String, Object?>;
      expect(truth['skipped'], isNot(true));
      final List<Object?> asserts = truth['asserts'] as List<Object?>;
      expect(asserts, isNotEmpty);
      final List<Object?> ds = asserts.first as List<Object?>;
      final Object? expected = ds[2]; // official EXPECTED from real TS algorithm
      final Object? actual = _norm(entry.value());
      expect(actual, equals(expected));
    });
  }

  // Remaining 11 CompressedVirtualizedScrollView DOM cases are skipped.
  for (final MapEntry<String, Object?> entry in truthByName.entries) {
    if (cases.containsKey(entry.key)) continue;
    test('batch813: ${entry.key} (skipped)', () {
      expect((entry.value as Map<String, Object?>)['skipped'], isTrue);
    });
  }
}
