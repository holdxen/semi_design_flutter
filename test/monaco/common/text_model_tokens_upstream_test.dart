// Upstream: `src/vs/editor/test/common/model/textModelTokens.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `OffsetRangeSet.addRange`
// (`lib/src/monaco/diff/offset_range.dart`, a 1:1 port of
// `src/vs/editor/common/core/ranges/offsetRange.ts`'s `OffsetRangeSet.addRange`).
//
// Upstream file has two suites:
//   * `RangePriorityQueueImpl` — `addRange` (static `OffsetRange.addRange` helper
//     appending/merging into a sorted array) and `addRangeAndResize`.
//   * only these two tests exist; both are ported here by decision below.
//
// `RangePriorityQueueImpl` does not exist in this repository, which is why the
// suite name is kept only as provenance. The **first** test (`addRange`) is
// portable because the port owns the identical algorithm on `OffsetRangeSet`
// (lib `offset_range.dart` lines 143-162 are a line-by-line port of upstream
// `OffsetRangeSet.addRange`, and upstream's static `OffsetRange.addRange`
// helper at `offsetRange.ts:25-41` uses exactly the same merge algorithm). The
// upstream expectations — the resulting sorted, merged range list rendered
// with `OffsetRange.toString()` — are copied verbatim.
//
// Skipped: `addRangeAndResize`. It needs `RangePriorityQueueImpl`, whose
// `addRangeAndResize` (offset shfiting for text edits) has no counterpart in
// `lib/`; inventing one inside the test would be fake evidence (see README.md
// `跳过明细与缺口`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/offset_range.dart';

const String _skipRangePriorityQueue =
    'RangePriorityQueueImpl (addRangeAndResize) is not implemented in lib/; '
    'offset shifting after edits has no Dart counterpart to assert against';

void main() {
  // Upstream: suite('RangePriorityQueueImpl').
  group('RangePriorityQueueImpl (port: OffsetRangeSet.addRange)', () {
    test('addRange', () {
      final OffsetRangeSet ranges = OffsetRangeSet();

      ranges.addRange(OffsetRange(0, 2));
      ranges.addRange(OffsetRange(10, 13));
      ranges.addRange(OffsetRange(20, 24));

      // Upstream: expect ['[0, 2)', '[10, 13)', '[20, 24)'].
      expect(_toStrings(ranges), <String>['[0, 2)', '[10, 13)', '[20, 24)']);

      ranges.addRange(OffsetRange(2, 10));

      expect(_toStrings(ranges), <String>['[0, 13)', '[20, 24)']);

      ranges.addRange(OffsetRange(14, 19));

      expect(_toStrings(ranges),
          <String>['[0, 13)', '[14, 19)', '[20, 24)']);

      ranges.addRange(OffsetRange(10, 22));

      expect(_toStrings(ranges), <String>['[0, 24)']);

      ranges.addRange(OffsetRange(-1, 29));

      expect(_toStrings(ranges), <String>['[-1, 29)']);

      ranges.addRange(OffsetRange(-10, -5));

      expect(_toStrings(ranges), <String>['[-10, -5)', '[-1, 29)']);
    });

    test(
      'addRangeAndResize',
      () {},
      skip: _skipRangePriorityQueue,
    );
  });
}

List<String> _toStrings(OffsetRangeSet ranges) =>
    <String>[for (final OffsetRange range in ranges.ranges) range.toString()];
