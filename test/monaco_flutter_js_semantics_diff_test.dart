import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/base/common/diff/diff.dart' as diff;

/// Differential checks for `base/common/diff/diff.dart` against the **real
/// upstream TypeScript** executed by Node (see
/// `tool/ts2dart/_js_semantics_diff_truth.cjs`). The recorded truth lives in
/// `docs/port-results/js_semantics_diff.json` so it can be re-generated and
/// diffed independently of this test.
class _IntSequence implements diff.ISequence {
  final List<int> values;
  _IntSequence(this.values);

  @override
  Object getElements() => Int32List.fromList(values);

  @override
  String? getStrictElement(int index) => null;
}

List<List<int>> _tuples(List<diff.IDiffChange> changes) => changes
    .map((diff.IDiffChange c) => <int>[
          c.originalStart,
          c.originalLength,
          c.modifiedStart,
          c.modifiedLength,
        ])
    .toList();

Map<String, dynamic> _loadTruth() {
  final File file = File('docs/port-results/js_semantics_diff.json');
  if (!file.existsSync()) {
    fail('missing ${file.path}; run _js_semantics_diff_truth.cjs');
  }
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  final Map<String, dynamic> truth = _loadTruth();

  test('JS diff semantics: stringDiff (incl. pretty + surrogates)', () {
    final List<dynamic> cases = truth['stringDiff'] as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final dynamic raw in cases) {
      final Map<String, dynamic> c = raw as Map<String, dynamic>;
      final String original = c['original'] as String;
      final String modified = c['modified'] as String;
      final String label = 'stringDiff(${jsonEncode(original)}, ${jsonEncode(modified)})';

      expect(
        _tuples(diff.stringDiff(original, modified, false)),
        c['notPretty'],
        reason: '$label pretty=false',
      );
      expect(
        _tuples(diff.stringDiff(original, modified, true)),
        c['pretty'],
        reason: '$label pretty=true',
      );
    }
  });

  test('JS diff semantics: computeLevenshteinDistance', () {
    final List<dynamic> cases = truth['levenshtein'] as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final dynamic raw in cases) {
      final Map<String, dynamic> c = raw as Map<String, dynamic>;
      final String first = c['first'] as String;
      final String second = c['second'] as String;
      expect(
        diff.computeLevenshteinDistance(first, second),
        c['distance'],
        reason: 'levenshtein(${jsonEncode(first)}, ${jsonEncode(second)})',
      );
      // Symmetry is part of the contract; the port must match it too.
      expect(
        diff.computeLevenshteinDistance(second, first),
        c['distance'],
        reason: 'levenshtein(${jsonEncode(second)}, ${jsonEncode(first)})',
      );
    }
  });

  test('JS diff semantics: numeric LcsDiff', () {
    final List<dynamic> cases = truth['lcs'] as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final dynamic raw in cases) {
      final Map<String, dynamic> c = raw as Map<String, dynamic>;
      final List<int> original =
          (c['original'] as List<dynamic>).cast<int>();
      final List<int> modified =
          (c['modified'] as List<dynamic>).cast<int>();
      final String label = 'LcsDiff($original, $modified)';

      for (final bool pretty in <bool>[false, true]) {
        final diff.IDiffResult result = diff.LcsDiff(
          _IntSequence(original),
          _IntSequence(modified),
        ).ComputeDiff(pretty);
        final Map<String, dynamic> expected =
            c[pretty ? 'pretty' : 'notPretty'] as Map<String, dynamic>;
        expect(result.quitEarly, expected['quitEarly'],
            reason: '$label pretty=$pretty quitEarly');
        expect(_tuples(result.changes), expected['changes'],
            reason: '$label pretty=$pretty changes');
      }
    }
  });

  test('JS diff semantics: StringDiffSequence + LcsDiff', () {
    final diff.IDiffResult result = diff.LcsDiff(
      diff.StringDiffSequence('abcdef'),
      diff.StringDiffSequence('abXdef'),
    ).ComputeDiff(true);
    expect(_tuples(result.changes), truth['asciiSequenceChanges']);
  });
}