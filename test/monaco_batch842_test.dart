// batch842 replay: lineCommentCommand.test.ts (official suite, data-driven 1:1).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/comment/test/browser/line_comment_command.test.dart'
    as official;

void main() {
  final Map<String, Object?> truth = jsonDecode(
          File('${Directory.current.path}/tool/ts2dart/batch842_truth.json')
              .readAsStringSync()) as Map<String, Object?>;

  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    final List<Object?> asserts =
        (((entry[1] as Map<Object?, Object?>)['asserts']) as List<Object?>)
            .map((Object? a) => (a as List<Object?>).toList())
            .toList();
    expected[entry[0] as String] = asserts;
  }

  test('official lineCommentCommand suite replayed against TS truth', () {
    official.records.clear();
    official.runAll();

    expect(official.records.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final Object? actual = official.records[entry.key];
      expect(actual, isNotNull, reason: entry.key);
      final List<Object?> dartAsserts = (actual as List<Object?>)
          .map((Object? pair) => (pair as List<Object?>).toList())
          .toList();
      expect(dartAsserts, equals(entry.value), reason: entry.key);
    }
  });
}
