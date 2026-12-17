// Upstream: `src/vs/editor/test/common/core/range.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/textbuffer/range.dart` (`Range`) and
// `lib/src/monaco/textbuffer/position.dart` (`Position`), both 1:1 ports of
// `src/vs/editor/common/core/range.ts` / `position.ts`.
//
// Every expectation below is copied from the upstream `assert.*` calls in the
// upstream test file; none was derived from the Dart implementation.
//
// Dart name mapping (the TS source declares static and instance members with
// the same name, which Dart forbids — see the lib file header):
//   * `range.isEmpty()`        -> `Range.isEmpty(range)` / `range.isEmptyRange()`
//   * `range.containsPosition(p)` -> `range.containsPositionIn(p)`
//   * `range.containsRange(r)` -> `range.containsOther(r)`
//   * `Range.compareRangesUsingEnds`, `Range.areIntersecting` keep their names.
//
// All 9 upstream `test(...)` cases are ported (none skipped).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('Editor Core - Range (upstream common/core/range.test.ts)', () {
    test('empty range', () {
      final Range s = Range(1, 1, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 1);
      expect(s.isEmptyRange(), true);
    });

    test('swap start and stop same line', () {
      final Range s = Range(1, 2, 1, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmptyRange(), false);
    });

    test('swap start and stop', () {
      final Range s = Range(2, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 2);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmptyRange(), false);
    });

    test('no swap same line', () {
      final Range s = Range(1, 1, 1, 2);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 1);
      expect(s.endColumn, 2);
      expect(s.isEmptyRange(), false);
    });

    test('no swap', () {
      final Range s = Range(1, 1, 2, 1);
      expect(s.startLineNumber, 1);
      expect(s.startColumn, 1);
      expect(s.endLineNumber, 2);
      expect(s.endColumn, 1);
      expect(s.isEmptyRange(), false);
    });

    test('compareRangesUsingEnds', () {
      Range a;
      Range b;

      a = Range(1, 1, 1, 3);
      b = Range(1, 2, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) < 0, true,
          reason: 'a.start < b.start, a.end < b.end');

      a = Range(1, 1, 1, 3);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) < 0, true,
          reason: 'a.start = b.start, a.end < b.end');

      a = Range(1, 2, 1, 3);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) < 0, true,
          reason: 'a.start > b.start, a.end < b.end');

      a = Range(1, 1, 1, 4);
      b = Range(1, 2, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) < 0, true,
          reason: 'a.start < b.start, a.end = b.end');

      a = Range(1, 1, 1, 4);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b), 0,
          reason: 'a.start = b.start, a.end = b.end');

      a = Range(1, 2, 1, 4);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) > 0, true,
          reason: 'a.start > b.start, a.end = b.end');

      a = Range(1, 1, 1, 5);
      b = Range(1, 2, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) > 0, true,
          reason: 'a.start < b.start, a.end > b.end');

      a = Range(1, 1, 2, 4);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) > 0, true,
          reason: 'a.start = b.start, a.end > b.end');

      a = Range(1, 2, 5, 1);
      b = Range(1, 1, 1, 4);
      expect(Range.compareRangesUsingEnds(a, b) > 0, true,
          reason: 'a.start > b.start, a.end > b.end');
    });

    test('containsPosition', () {
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(1, 3)), false);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(2, 1)), false);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(2, 2)), true);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(2, 3)), true);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(3, 1)), true);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(5, 9)), true);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(5, 10)), true);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(5, 11)), false);
      expect(Range(2, 2, 5, 10).containsPositionIn(Position(6, 1)), false);
    });

    test('containsRange', () {
      expect(Range(2, 2, 5, 10).containsOther(Range(1, 3, 2, 2)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(2, 1, 2, 2)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(2, 2, 5, 11)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(2, 2, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(5, 9, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(5, 10, 6, 1)), false);
      expect(Range(2, 2, 5, 10).containsOther(Range(2, 2, 5, 10)), true);
      expect(Range(2, 2, 5, 10).containsOther(Range(2, 3, 5, 9)), true);
      expect(Range(2, 2, 5, 10).containsOther(Range(3, 100, 4, 100)), true);
    });

    test('areIntersecting', () {
      expect(Range.areIntersecting(Range(2, 2, 3, 2), Range(4, 2, 5, 2)), false);
      expect(Range.areIntersecting(Range(4, 2, 5, 2), Range(2, 2, 3, 2)), false);
      expect(Range.areIntersecting(Range(4, 2, 5, 2), Range(5, 2, 6, 2)), false);
      expect(Range.areIntersecting(Range(5, 2, 6, 2), Range(4, 2, 5, 2)), false);
      expect(Range.areIntersecting(Range(2, 2, 2, 7), Range(2, 4, 2, 6)), true);
      expect(Range.areIntersecting(Range(2, 2, 2, 7), Range(2, 4, 2, 9)), true);
      expect(Range.areIntersecting(Range(2, 4, 2, 9), Range(2, 2, 2, 7)), true);
    });
  });
}
