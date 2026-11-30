// batch918: focused verification of
// longDistanceHint/inlineEditsLongDistanceHint.ts pure helpers.
// Truth: tool/ts2dart/_batch918_truth.cjs
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/point.dart'
    show Point;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/rect.dart'
    show Rect;
import 'package:semi_design_flutter/src/monaco/editor/common/core/2d/size.dart'
    show Size2D;
import 'package:semi_design_flutter/src/monaco/editor/common/core/ranges/offset_range.dart'
    show OffsetRange;
import 'package:semi_design_flutter/src/monaco/editor/contrib/inline_completions/browser/view/inline_edits/inline_edits_views/long_distance_hint/inline_edits_long_distance_hint.dart'
    show lengthsToOffsetRanges, scrollToReveal, stackSizesDown;

List<Map<String, num>> _ranges(List<OffsetRange> list) => list
    .map((OffsetRange r) => <String, num>{'start': r.start, 'endExclusive': r.endExclusive})
    .toList();

List<Map<String, num>> _rects(List<Rect> list) => list
    .map((Rect r) => <String, num>{'left': r.left, 'top': r.top, 'width': r.width, 'height': r.height})
    .toList();

void main() {
  test('lengthsToOffsetRanges: from 0', () {
    expect(_ranges(lengthsToOffsetRanges(<num>[10, 20, 5])), <Map<String, num>>[
      <String, num>{'start': 0, 'endExclusive': 10},
      <String, num>{'start': 10, 'endExclusive': 30},
      <String, num>{'start': 30, 'endExclusive': 35},
    ]);
  });

  test('lengthsToOffsetRanges: initial offset 100', () {
    expect(_ranges(lengthsToOffsetRanges(<num>[1, 1], 100)), <Map<String, num>>[
      <String, num>{'start': 100, 'endExclusive': 101},
      <String, num>{'start': 101, 'endExclusive': 102},
    ]);
  });

  test('stackSizesDown: left', () {
    expect(
        _rects(stackSizesDown(
            Point(10, 20), <Size2D>[Size2D(5, 10), Size2D(8, 20)])),
        <Map<String, num>>[
          <String, num>{'left': 10, 'top': 20, 'width': 5, 'height': 10},
          <String, num>{'left': 10, 'top': 30, 'width': 8, 'height': 20},
        ]);
  });

  test('stackSizesDown: right', () {
    expect(
        _rects(stackSizesDown(
            Point(10, 20), <Size2D>[Size2D(5, 10), Size2D(8, 20)], 'right')),
        <Map<String, num>>[
          <String, num>{'left': 5, 'top': 20, 'width': 5, 'height': 10},
          <String, num>{'left': 2, 'top': 30, 'width': 8, 'height': 20},
        ]);
  });

  test('scrollToReveal cases', () {
    expect(scrollToReveal(0, 100, OffsetRange(20, 50))['newScrollPosition'], 0);
    expect(scrollToReveal(0, 100, OffsetRange(10, 200))['newScrollPosition'], 10);
    expect(scrollToReveal(0, 100, OffsetRange(80, 150))['newScrollPosition'], 50);
    expect(scrollToReveal(50, 100, OffsetRange(20, 40))['newScrollPosition'], 20);
  });
}
