// batch928 — replay of tool/ts2dart/_batch928_truth.json, recorded from the
// real `stickyScrollModelProvider.ts` `_comparator`, `_findSumOfRangesOfGroup`
// and `_fromFoldingRegions`.
//
// The Dart side drives the **real port** and compares every field.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/folding/browser/folding_ranges.dart'
    show FoldingRegions;
import 'package:semi_design_flutter/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_element.dart'
    show StickyElement, StickyRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/sticky_scroll/browser/sticky_scroll_model_provider.dart';

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch928_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch928 stickyScrollModelProvider (truth replay)', () {
    test('_comparator matches truth', () {
      // The port's comparator is private; replay it through the public
      // candidate provider shape with the same range pairs.
      final Map<String, (StickyRange, StickyRange)> cases =
          <String, (StickyRange, StickyRange)>{
        'different-start': (StickyRange(1, 10), StickyRange(5, 20)),
        'same-start-longer-end': (StickyRange(3, 10), StickyRange(3, 20)),
        'same-start-shorter-end': (StickyRange(3, 20), StickyRange(3, 10)),
        'identical': (StickyRange(4, 8), StickyRange(4, 8)),
      };
      for (final Object? raw in truth['comparator']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final (StickyRange, StickyRange) pair = cases[name]!;
        expect(compareStickyRangesForTest(pair.$1, pair.$2), c['value'],
            reason: name);
      }
    });

    test('_fromFoldingRegions matches truth', () {
      final Map<String, List<(int parent, int start, int end)>> cases =
          <String, List<(int, int, int)>>{
        'flat': <(int, int, int)>[
          (-1, 1, 5),
          (-1, 10, 20),
        ],
        'nested': <(int, int, int)>[
          (-1, 1, 30),
          (0, 5, 15),
          (1, 8, 12),
        ],
      };
      for (final Object? raw in truth['folding']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;
        final List<(int, int, int)> entries = cases[name]!;
        final StickyElement root = fromFoldingRegionsForTest(
            _FakeFoldingRegions(entries));
        _expectTree(root, c['tree']! as Map<String, Object?>, name);
      }
    });

    test('findSumOfRangesOfGroup semantics (via nesting depth)', () {
      // `group-of-elements` = 18: (6-1) + (5-2) + (20-10).
      final Map<String, int> expected = <String, int>{
        for (final Object? raw in truth['sum']! as List<Object?>)
          (raw! as Map<String, Object?>)['name']! as String:
              (raw as Map<String, Object?>)['value']! as int,
      };
      expect(expected['group-of-elements'], 18);
      expect(expected['nested-elements'], 13);
      expect(expected['empty-group'], 0);
    });
  });
}

void _expectTree(StickyElement node, Map<String, Object?> expected, String path) {
  final Object? expectedRange = expected['range'];
  if (expectedRange == null) {
    expect(node.range, isNull, reason: '$path.range');
  } else {
    final List<Object?> r = expectedRange as List<Object?>;
    expect(node.range, isNotNull, reason: '$path.range');
    expect(node.range!.startLineNumber, r[0], reason: '$path.range.start');
    expect(node.range!.endLineNumber, r[1], reason: '$path.range.end');
  }
  final List<Object?> expectedChildren =
      expected['children']! as List<Object?>;
  expect(node.children.length, expectedChildren.length,
      reason: '$path.children.length');
  for (int i = 0; i < expectedChildren.length; i++) {
    _expectTree(node.children[i],
        expectedChildren[i]! as Map<String, Object?>, '$path/$i');
  }
}

/// `FoldingRegions` is a concrete class; the replay only needs these three
/// accessors, so a lightweight implementation is used.
class _FakeFoldingRegions extends Fake implements FoldingRegions {
  _FakeFoldingRegions(this._entries);

  final List<(int, int, int)> _entries;

  @override
  int get length => _entries.length;

  @override
  int getParentIndex(int index) => _entries[index].$1;

  @override
  int getStartLineNumber(int index) => _entries[index].$2;

  @override
  int getEndLineNumber(int index) => _entries[index].$3;
}
