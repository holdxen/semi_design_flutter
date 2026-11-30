// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/model/textModelTokens.test.ts
// @bfbf12b — both cases preserved.
// ---------------------------------------------------------------------------

import '../../../common/core/ranges/offset_range.dart' show OffsetRange;
import '../../../common/model/text_model_tokens.dart' show RangePriorityQueueImpl;

void _assertRanges(Object actual, List<String> expected, String msg) {
  final List<String> list = (actual as List<OffsetRange>)
      .map((OffsetRange r) => r.toString())
      .toList();
  assert(_listEq(list, expected),
      '$msg: expected $expected, got $list');
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 1:1: `test('addRange')`
void testAddRange() {
  final List<OffsetRange> ranges = <OffsetRange>[];
  OffsetRange.addRange(OffsetRange(0, 2), ranges);
  OffsetRange.addRange(OffsetRange(10, 13), ranges);
  OffsetRange.addRange(OffsetRange(20, 24), ranges);
  _assertRanges(ranges, <String>['[0, 2)', '[10, 13)', '[20, 24)'], 'init');

  OffsetRange.addRange(OffsetRange(2, 10), ranges);
  _assertRanges(ranges, <String>['[0, 13)', '[20, 24)'], 'merge');

  OffsetRange.addRange(OffsetRange(14, 19), ranges);
  _assertRanges(ranges, <String>['[0, 13)', '[14, 19)', '[20, 24)'], 'insert');

  OffsetRange.addRange(OffsetRange(10, 22), ranges);
  _assertRanges(ranges, <String>['[0, 24)'], 'bridge');

  OffsetRange.addRange(OffsetRange(-1, 29), ranges);
  _assertRanges(ranges, <String>['[-1, 29)'], 'extend');

  OffsetRange.addRange(OffsetRange(-10, -5), ranges);
  _assertRanges(ranges, <String>['[-10, -5)', '[-1, 29)'], 'negative');
}

/// 1:1: `test('addRangeAndResize')`
void testAddRangeAndResize() {
  final RangePriorityQueueImpl queue = RangePriorityQueueImpl();
  queue.addRange(OffsetRange(0, 20));
  queue.addRange(OffsetRange(100, 120));
  queue.addRange(OffsetRange(200, 220));

  // disjoint
  queue.addRangeAndResize(OffsetRange(25, 27), 0);
  _assertRanges(queue.getRanges(),
      <String>['[0, 20)', '[98, 118)', '[198, 218)'], 'disjoint');

  queue.addRangeAndResize(OffsetRange(19, 20), 0);
  _assertRanges(queue.getRanges(),
      <String>['[0, 19)', '[97, 117)', '[197, 217)'], 'at-edge');

  queue.addRangeAndResize(OffsetRange(19, 97), 0);
  _assertRanges(queue.getRanges(),
      <String>['[0, 39)', '[119, 139)'], 'merge-gap');

  queue.addRangeAndResize(OffsetRange(-1000, 1000), 0);
  _assertRanges(queue.getRanges(), <String>[], 'all');
}

void runAll() {
  testAddRange();
  testAddRangeAndResize();
}
