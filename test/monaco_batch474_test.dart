// 1:1 replay of diffEditor/utils.ts pure functions.
// Truth: tool/ts2dart/_batch474_truth.cjs -> batch474_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/lifecycle.dart' show IDisposable;
import '../lib/src/monaco/editor/browser/widget/diff_editor/utils.dart'
    show deepMerge, filterWithPrevious, joinCombine, translatePosition;
import '../lib/src/monaco/editor/browser/widget/diff_editor/utils.dart'
    show RefCounted;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/ranges/line_range.dart'
    show LineRange;
import '../lib/src/monaco/editor/common/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch474_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _Disposable implements IDisposable {
  _Disposable(this.onDispose);
  final void Function() onDispose;
  @override
  void dispose() => onDispose();
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  test('diffEditor utils pure functions match the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'join_empty1': joinCombine<int>(
          <int>[], <int>[1, 2], (int x) => x, (int a, int b) => a + b),
      'join_interleave': joinCombine<int>(<int>[1, 3, 5], <int>[2, 3, 4],
          (int x) => x, (int a, int b) => a * 10 + b),
      'join_tail': joinCombine<int>(
          <int>[1, 2, 9], <int>[3], (int x) => x, (int a, int b) => a + b),
      'deepMerge': deepMerge(
        <String, Object?>{
          'a': 1,
          'b': <String, Object?>{'x': 1, 'y': 2},
          'c': <String, Object?>{'z': 3},
        },
        <String, Object?>{
          'b': <String, Object?>{'y': 9},
          'c': 5,
          'd': 7,
        },
      ),
      'filterPrev': filterWithPrevious<int>(
          <int>[1, 2, 3, 4, 5],
          (int cur, int? prev) =>
              (prev == null || cur > prev + 1) ? true : cur % 2 == 0),
    };

    int disposed = 0;
    final Object r = RefCounted.create(_Disposable(() => disposed++));
    final Object r2 = (r as dynamic).createNewRef();
    (r as dynamic).dispose();
    final int after1 = disposed;
    (r2 as dynamic).dispose();
    final int after2 = disposed;
    actual['refCount'] = <String, int>{'after1': after1, 'after2': after2};

    final mapping = DetailedLineRangeMapping(
      LineRange(1, 5),
      LineRange(1, 7),
      <RangeMapping>[
        RangeMapping(Range(2, 1, 2, 4), Range(2, 1, 2, 6)),
      ],
    );
    final Range inside = translatePosition(Position(2, 3), <DetailedLineRangeMapping>[mapping]);
    actual['translateInside'] = <int>[
      inside.startLineNumber,
      inside.startColumn,
      inside.endLineNumber,
      inside.endColumn,
    ];
    final Range after = translatePosition(Position(6, 1), <DetailedLineRangeMapping>[mapping]);
    actual['translateAfter'] = <int>[after.startLineNumber, after.startColumn];

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
