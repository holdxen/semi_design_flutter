// Behaviour matrix for the ported `Position` / `Range`.
//
// The cases are the TS semantics, not Dart idioms: in particular the constructor
// must swap inverted corners, and `isEmpty` is a *zero-length* range rather than
// a "line has no content" notion.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('Position', () {
    test('withPosition returns the same instance when nothing changes', () {
      const Position p = Position(3, 5);
      expect(identical(p.withPosition(), p), isTrue);
      expect(identical(p.withPosition(newLineNumber: 3), p), isTrue);
      final Position q = p.withPosition(newColumn: 6);
      expect(q.lineNumber, 3);
      expect(q.column, 6);
      expect(identical(q, p), isFalse);
    });

    test('delta clamps to line 1 / column 1', () {
      const Position p = Position(2, 2);
      expect(p.delta(deltaLineNumber: -5).lineNumber, 1);
      expect(p.delta(deltaColumn: -5).column, 1);
      final Position moved = p.delta(deltaLineNumber: 1, deltaColumn: 3);
      expect(moved.lineNumber, 3);
      expect(moved.column, 5);
    });

    test('equals / isBefore / isBeforeOrEqual', () {
      const Position a = Position(1, 2);
      const Position b = Position(1, 3);
      const Position c = Position(2, 1);

      expect(Position.equals(a, a), isTrue);
      expect(Position.equals(a, null), isFalse);
      expect(Position.equals(null, null), isTrue);

      expect(Position.isBefore(a, b), isTrue);
      expect(Position.isBefore(a, a), isFalse);
      expect(Position.isBefore(c, a), isFalse);
      expect(Position.isBeforeOrEqual(a, a), isTrue);
    });

    test('instance equalsPosition compares against this, not the argument', () {
      const Position a = Position(1, 2);
      const Position same = Position(1, 2);
      const Position differentColumn = Position(1, 3);
      const Position differentLine = Position(2, 2);

      expect(a.equalsPosition(same), isTrue);
      expect(a.equalsPosition(differentColumn), isFalse);
      expect(a.equalsPosition(differentLine), isFalse);
    });

    test('compare orders by line then column', () {
      const Position a = Position(1, 5);
      const Position b = Position(2, 1);
      const Position c = Position(1, 2);
      expect(Position.compare(a, b), lessThan(0));
      expect(Position.compare(a, c), greaterThan(0));
      expect(Position.compare(a, a), 0);
    });

    test('lift / clone / toJson', () {
      const Position p = Position(4, 7);
      expect(Position.lift(p).lineNumber, 4);
      final Position c = p.clone();
      expect(c.column, 7);
      expect(identical(c, p), isFalse);
      expect(p.toJson(), <String, Object?>{'lineNumber': 4, 'column': 7});
    });
  });

  group('Range', () {
    test('the constructor swaps inverted corners', () {
      final Range inverted = Range(3, 1, 1, 2);
      expect(inverted.startLineNumber, 1);
      expect(inverted.startColumn, 2);
      expect(inverted.endLineNumber, 3);
      expect(inverted.endColumn, 1);

      final Range sameLineInverted = Range(1, 5, 1, 2);
      expect(sameLineInverted.startColumn, 2);
      expect(sameLineInverted.endColumn, 5);
    });

    test('isEmpty is about zero length, not empty lines', () {
      expect(Range(1, 2, 1, 2).isEmptyRange(), isTrue);
      expect(Range(1, 1, 2, 1).isEmptyRange(), isFalse);
      expect(Range.isEmpty(Range(1, 2, 1, 2)), isTrue);
    });

    test('containsPosition', () {
      final Range r = Range(1, 2, 3, 4);
      expect(r.containsPositionIn(const Position(1, 2)), isTrue);
      expect(r.containsPositionIn(const Position(3, 4)), isTrue);
      expect(r.containsPositionIn(const Position(1, 1)), isFalse);
      expect(r.containsPositionIn(const Position(3, 5)), isFalse);
      expect(r.containsPositionIn(const Position(2, 99)), isTrue);
    });

    test('strictContainsPosition excludes the boundary', () {
      final Range r = Range(1, 2, 3, 4);
      expect(Range.strictContainsPosition(r, const Position(1, 2)), isFalse);
      expect(Range.strictContainsPosition(r, const Position(1, 3)), isTrue);
      expect(Range.strictContainsPosition(r, const Position(3, 4)), isFalse);
    });

    test('containsRange / strictContainsRange', () {
      final Range outer = Range(1, 1, 5, 5);
      expect(outer.containsOther(Range(2, 1, 3, 1)), isTrue);
      expect(outer.containsOther(Range(1, 1, 5, 5)), isTrue);
      expect(outer.containsOther(Range(1, 1, 6, 1)), isFalse);

      expect(Range.strictContainsRange(outer, Range(2, 1, 3, 1)), isTrue);
      expect(Range.strictContainsRange(outer, Range(1, 1, 5, 5)), isFalse);
    });

    test('plusRange is the smallest range containing both', () {
      final Range r = Range(1, 5, 2, 3).plus(Range(1, 2, 4, 1));
      expect(r.startLineNumber, 1);
      expect(r.startColumn, 2);
      expect(r.endLineNumber, 4);
      expect(r.endColumn, 1);

      // Same line, both ends compared by column.
      final Range same = Range(1, 5, 1, 9).plus(Range(1, 2, 1, 3));
      expect(same.startColumn, 2);
      expect(same.endColumn, 9);
    });

    test('intersectRanges returns null when disjoint', () {
      expect(Range.intersectRanges(Range(1, 1, 2, 1), Range(3, 1, 4, 1)),
          isNull);
      final Range? overlap =
          Range.intersectRanges(Range(1, 1, 3, 5), Range(2, 2, 4, 1));
      expect(overlap, isNotNull);
      expect(overlap!.startLineNumber, 2);
      expect(overlap.startColumn, 2);
      expect(overlap.endLineNumber, 3);
      expect(overlap.endColumn, 5);
    });

    test('intersectRanges rejects a same-line gap', () {
      expect(Range.intersectRanges(Range(1, 1, 1, 3), Range(1, 5, 1, 7)),
          isNull);
    });

    test('collapseToStart / collapseToEnd', () {
      final Range r = Range(2, 3, 4, 5);
      expect(r.collapsedToStart().startLineNumber, 2);
      expect(r.collapsedToStart().isEmptyRange(), isTrue);
      expect(r.collapsedToEnd().startColumn, 5);
      expect(r.collapsedToEnd().isEmptyRange(), isTrue);
    });

    test('delta shifts line numbers only', () {
      final Range r = Range(2, 3, 4, 5).shifted(10);
      expect(r.startLineNumber, 12);
      expect(r.startColumn, 3);
      expect(r.endLineNumber, 14);
      expect(r.endColumn, 5);
    });

    test('fromPositions defaults end to start', () {
      final Range r = Range.fromPositions(const Position(2, 3));
      expect(r.isEmptyRange(), isTrue);
      final Range span =
          Range.fromPositions(const Position(1, 1), const Position(2, 2));
      expect(span.endLineNumber, 2);
      expect(span.endColumn, 2);
    });

    test('lift is null-safe', () {
      expect(Range.lift(null), isNull);
      expect(Range.lift(Range(1, 1, 2, 2))!.endLineNumber, 2);
    });

    test('areIntersecting is strict, areIntersectingOrTouching is not', () {
      final Range a = Range(1, 1, 2, 5);
      final Range touching = Range(2, 5, 4, 1);
      expect(Range.areIntersecting(a, touching), isFalse);
      expect(Range.areIntersectingOrTouching(a, touching), isTrue);

      final Range overlapping = Range(2, 4, 4, 1);
      expect(Range.areIntersecting(a, overlapping), isTrue);
    });

    test('compareRangesUsingStarts sorts by start, then end', () {
      final List<Range> ranges = <Range>[
        Range(2, 1, 3, 1),
        Range(1, 5, 1, 9),
        Range(1, 2, 1, 3),
        Range(1, 2, 1, 5),
      ]..sort(Range.compareRangesUsingStarts);

      expect(ranges.map((Range r) => r.startLineNumber).toList(),
          <int>[1, 1, 1, 2]);
      // Among the ranges starting at 1:2, the shorter end sorts first.
      final List<Range> atOneTwo =
          ranges.where((Range r) => r.startLineNumber == 1 && r.startColumn == 2).toList();
      expect(atOneTwo.map((Range r) => r.endColumn).toList(), <int>[3, 5]);
    });

    test('compareRangesUsingEnds sorts by end only', () {
      final List<Range> ranges = <Range>[
        Range(1, 1, 5, 2),
        Range(2, 1, 3, 9),
      ]..sort(Range.compareRangesUsingEnds);
      expect(ranges.first.endColumn, 9);
    });

    test('spansMultipleLines', () {
      expect(Range.spansMultipleLines(Range(1, 1, 2, 1)), isTrue);
      expect(Range.spansMultipleLines(Range(1, 1, 1, 9)), isFalse);
    });

    test('toJson / equality', () {
      final Range r = Range(1, 2, 3, 4);
      expect(r.toJson(), <String, Object?>{
        'startLineNumber': 1,
        'startColumn': 2,
        'endLineNumber': 3,
        'endColumn': 4,
      });
      expect(r == Range(1, 2, 3, 4), isTrue);
      expect(r == Range(1, 2, 3, 5), isFalse);
    });
  });
}
