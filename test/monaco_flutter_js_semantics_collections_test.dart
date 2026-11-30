import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/arrays.dart' as arrays;
import 'package:semi_design_flutter/src/monaco/base/common/collections.dart' as collections;
import 'package:semi_design_flutter/src/monaco/base/common/map.dart' as maps;

/// Differential checks for arrays/maps/collections against JS runtime semantics.
/// Expected values from `tool/ts2dart/_js_semantics_truth.cjs`.
void main() {
  const Map<String, dynamic> expected = <String, dynamic>{
    'range3': [0, 1, 2],
    'range2_5': [2, 3, 4],
    'range5_2': [5, 4, 3],
    'binary_found': 3,
    'binary_missing': -3,
    'move': ["b", "c", "a"],
    'distinct': [1, 2, 3],
    'uniqueFilter': [1, 2],
    'sum': 6,
    'sumEmpty': 0,
    'falsyNull': true,
    'falsyEmpty': true,
    'falsyNonEmpty': false,
    'commonPrefix': 2,
    'getOrSet_existing': 0,
    'getOrSet_missing': 7,
    'getOrSet_mapAfter': {"x": 7},
    'mapToString': "Map(2) {a => 1, b => true}",
    'setToString': "Set(2) {x, 2}",
    'mapEqualOrder': true,
    'mapNotEqual': false,
    'setsEqual': true,
    'setsNotEqual': false,
    'intersection': [3, 2],
  };

  test('JS semantics conformance (arrays/maps/collections)', () {
    final List<String> moved = <String>['a', 'b', 'c'];
    arrays.move(moved, 0, 2);
    final bool Function(int) uniq = arrays.uniqueFilter<int, int>((int x) => x % 2);
    final Map<String, int> gm = <String, int>{};
    final int missing = maps.getOrSet<String, int>(gm, 'x', 7);

    final Map<String, dynamic> actual = <String, dynamic>{
      'range3': arrays.range(3),
      'range2_5': arrays.range(2, 5),
      'range5_2': arrays.range(5, 2),
      'binary_found': arrays.binarySearch2(
          5, (int i) => <int>[1, 3, 5, 7, 9][i] - 7),
      'binary_missing': arrays.binarySearch2(
          5, (int i) => <int>[1, 3, 5, 7, 9][i] - 4),
      'move': moved,
      'distinct': arrays.distinct(<int>[1, 2, 1, 3, 2]),
      'uniqueFilter': <int>[1, 2, 3, 4, 5].where(uniq).toList(),
      'sum': arrays.sum(<num>[1, 2, 3]),
      'sumEmpty': arrays.sum(<num>[]),
      'falsyNull': arrays.isFalsyOrEmpty(null),
      'falsyEmpty': arrays.isFalsyOrEmpty(<Object>[]),
      'falsyNonEmpty': arrays.isFalsyOrEmpty(<Object>[1]),
      'commonPrefix':
          arrays.commonPrefixLength(<int>[1, 2, 3], <int>[1, 2, 4]),
      'getOrSet_existing': maps.getOrSet<String, int>(<String, int>{'a': 0}, 'a', 5),
      'getOrSet_missing': missing,
      'getOrSet_mapAfter': gm,
      'mapToString': maps.mapToString<String, Object>(<String, Object>{'a': 1, 'b': true}),
      'setToString': maps.setToString<Object>(<Object>{'x', 2}),
      'mapEqualOrder': maps.mapsStrictEqualIgnoreOrder(
          <String, int>{'a': 1, 'b': 2}, <String, int>{'b': 2, 'a': 1}),
      'mapNotEqual': maps.mapsStrictEqualIgnoreOrder(
          <String, int>{'a': 1}, <String, int>{'a': 2}),
      'setsEqual': collections.equalSets<int>(<int>{1, 2}, <int>{2, 1}),
      'setsNotEqual': collections.equalSets<int>(<int>{1}, <int>{2}),
      'intersection': collections
          .intersection<int>(<int>{1, 2, 3}, <int>[3, 2, 4])
          .toList(),
    };

    for (final MapEntry<String, dynamic> e in expected.entries) {
      expect(actual[e.key], e.value, reason: e.key);
    }
  });
}
