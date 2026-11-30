// 1:1 replay of editor/contrib/inline_completions/browser/view/inline_edits/utils/towersLayout.ts.
// Truth: tool/ts2dart/_batch589_truth.cjs -> batch589_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/2d/size.dart' show Size2D;
import '../lib/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import '../lib/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/utils/towers_layout.dart'
    show getMaxTowerHeightInAvailableArea;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch589_truth.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, List<Size2D>> areas = <String, List<Size2D>>{
    'single': <Size2D>[Size2D(10, 20)],
    'partial': <Size2D>[Size2D(5, 10), Size2D(5, 20)],
    'gap': <Size2D>[Size2D(5, 10)],
    'beyond': <Size2D>[Size2D(5, 10), Size2D(5, 20)],
    'empty': <Size2D>[],
    'zeroWidth': <Size2D>[Size2D(5, 10)],
  };
  final Map<String, OffsetRange> ranges = <String, OffsetRange>{
    'single': OffsetRange(0, 5),
    'partial': OffsetRange(2, 8),
    'gap': OffsetRange(2, 8),
    'beyond': OffsetRange(0, 20),
    'empty': OffsetRange(0, 5),
    'zeroWidth': OffsetRange(5, 5),
  };
  for (final String name in ranges.keys) {
    test('tower $name matches real TS truth', () {
      expect(getMaxTowerHeightInAvailableArea(ranges[name]!, areas[name]!),
          expected[name]);
    });
  }
}
