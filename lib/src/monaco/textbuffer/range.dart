// Port of vscode-textbuffer / vscode `src/vs/editor/common/core/range.ts`
//
// 1:1 port. `IRange` is an abstract class (Dart has no structural typing), so
// both `Range` and any external carrier can implement it.
//
// Dart differences (documented per member):
//  * The TS source declares static and instance members with the same name
//    (`isEmpty`, `containsPosition`, …). Dart forbids that, so the static forms
//    keep the TS names for callers, while the instance forms get the `…Range`
//    suffix (`isEmptyRange`, `containsPositionIn`). The static forms delegate to
//    the instance ones, so there is exactly one implementation of each rule.
//  * `| 0` (ToInt32) becomes `.toInt()`; the values are small ints in practice.
//  * `lift`'s overloads collapse to one nullable signature.
//  * `toJSON` → `toJson`.

import 'position.dart';

/// 1:1: `export interface IRange`.
abstract class IRange {
  /// Line number on which the range starts (starts at 1).
  int get startLineNumber;

  /// Column on which the range starts in line `startLineNumber` (starts at 1).
  int get startColumn;

  /// Line number on which the range ends.
  int get endLineNumber;

  /// Column on which the range ends in line `endLineNumber`.
  int get endColumn;
}

/// 1:1: `export class Range implements IRange`.
///
/// `(startLineNumber,startColumn)` is always <= `(endLineNumber,endColumn)`:
/// the constructor swaps the corners when they arrive inverted.
class Range implements IRange {
  /// 1:1: the TS constructor, which swaps inverted corners.
  factory Range(int startLineNumber, int startColumn, int endLineNumber,
      int endColumn) {
    final bool inverted = startLineNumber > endLineNumber ||
        (startLineNumber == endLineNumber && startColumn > endColumn);
    if (inverted) {
      return Range._(endLineNumber, endColumn, startLineNumber, startColumn);
    }
    return Range._(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  const Range._(
      this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);

  @override
  final int startLineNumber;

  @override
  final int startColumn;

  @override
  final int endLineNumber;

  @override
  final int endColumn;

  /// 1:1: `isEmpty()`.
  bool isEmptyRange() => Range.isEmpty(this);

  /// 1:1: `static isEmpty(range)`.
  static bool isEmpty(IRange range) =>
      range.startLineNumber == range.endLineNumber &&
      range.startColumn == range.endColumn;

  /// 1:1: `containsPosition(position)`.
  bool containsPositionIn(IPosition position) =>
      Range.containsPosition(this, position);

  /// 1:1: `static containsPosition(range, position)`.
  static bool containsPosition(IRange range, IPosition position) {
    if (position.lineNumber < range.startLineNumber ||
        position.lineNumber > range.endLineNumber) return false;
    if (position.lineNumber == range.startLineNumber &&
        position.column < range.startColumn) return false;
    if (position.lineNumber == range.endLineNumber &&
        position.column > range.endColumn) return false;
    return true;
  }

  /// 1:1: `static strictContainsPosition(range, position)`.
  static bool strictContainsPosition(IRange range, IPosition position) {
    if (position.lineNumber < range.startLineNumber ||
        position.lineNumber > range.endLineNumber) return false;
    if (position.lineNumber == range.startLineNumber &&
        position.column <= range.startColumn) return false;
    if (position.lineNumber == range.endLineNumber &&
        position.column >= range.endColumn) return false;
    return true;
  }

  /// 1:1: `containsRange(range)`.
  bool containsOther(IRange otherRange) =>
      Range.containsRange(this, otherRange);

  /// 1:1: `static containsRange(range, otherRange)`.
  static bool containsRange(IRange range, IRange otherRange) {
    return range.startLineNumber <= otherRange.startLineNumber &&
        otherRange.endLineNumber <= range.endLineNumber &&
        containsPosition(range,
            Position(otherRange.startLineNumber, otherRange.startColumn)) &&
        containsPosition(range,
            Position(otherRange.endLineNumber, otherRange.endColumn));
  }

  /// 1:1: `strictContainsRange(range)`.
  bool strictContainsOther(IRange otherRange) =>
      Range.strictContainsRange(this, otherRange);

  /// 1:1: `static strictContainsRange(range, otherRange)`.
  static bool strictContainsRange(IRange range, IRange otherRange) {
    return range.startLineNumber <= otherRange.startLineNumber &&
        otherRange.endLineNumber <= range.endLineNumber &&
        strictContainsPosition(range,
            Position(otherRange.startLineNumber, otherRange.startColumn)) &&
        strictContainsPosition(range,
            Position(otherRange.endLineNumber, otherRange.endColumn));
  }

  /// 1:1: `plusRange(range)`.
  Range plus(IRange otherRange) => Range.plusRange(this, otherRange);

  /// 1:1: `static plusRange(a, b)` — the smallest range containing both.
  static Range plusRange(IRange a, IRange b) {
    final int startLineNumber;
    final int startColumn;
    if (a.startLineNumber < b.startLineNumber) {
      startLineNumber = a.startLineNumber;
      startColumn = a.startColumn;
    } else if (a.startLineNumber > b.startLineNumber) {
      startLineNumber = b.startLineNumber;
      startColumn = b.startColumn;
    } else {
      startLineNumber = a.startLineNumber;
      startColumn = a.startColumn < b.startColumn ? a.startColumn : b.startColumn;
    }

    final int endLineNumber;
    final int endColumn;
    if (a.endLineNumber > b.endLineNumber) {
      endLineNumber = a.endLineNumber;
      endColumn = a.endColumn;
    } else if (a.endLineNumber < b.endLineNumber) {
      endLineNumber = b.endLineNumber;
      endColumn = b.endColumn;
    } else {
      endLineNumber = a.endLineNumber;
      endColumn = a.endColumn > b.endColumn ? a.endColumn : b.endColumn;
    }

    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  /// 1:1: `intersectRanges(range)`.
  Range? intersect(IRange otherRange) =>
      Range.intersectRanges(this, otherRange);

  /// 1:1: `static intersectRanges(a, b)` — null when they do not overlap.
  static Range? intersectRanges(IRange a, IRange b) {
    final int startLineNumber;
    final int startColumn;
    if (a.startLineNumber < b.startLineNumber) {
      startLineNumber = b.startLineNumber;
      startColumn = b.startColumn;
    } else if (a.startLineNumber > b.startLineNumber) {
      startLineNumber = a.startLineNumber;
      startColumn = a.startColumn;
    } else {
      startLineNumber = a.startLineNumber;
      startColumn = a.startColumn > b.startColumn ? a.startColumn : b.startColumn;
    }

    final int endLineNumber;
    final int endColumn;
    if (a.endLineNumber > b.endLineNumber) {
      endLineNumber = b.endLineNumber;
      endColumn = b.endColumn;
    } else if (a.endLineNumber < b.endLineNumber) {
      endLineNumber = a.endLineNumber;
      endColumn = a.endColumn;
    } else {
      endLineNumber = a.endLineNumber;
      endColumn = a.endColumn < b.endColumn ? a.endColumn : b.endColumn;
    }

    if (startLineNumber > endLineNumber) return null;
    if (startLineNumber == endLineNumber && startColumn > endColumn) {
      return null;
    }
    return Range(startLineNumber, startColumn, endLineNumber, endColumn);
  }

  /// 1:1: `equalsRange(other)`.
  bool equalsOther(IRange? other) => Range.equalsRange(this, other);

  /// 1:1: `static equalsRange(a, b)`.
  static bool equalsRange(IRange? a, IRange? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.startLineNumber == b.startLineNumber &&
        a.startColumn == b.startColumn &&
        a.endLineNumber == b.endLineNumber &&
        a.endColumn == b.endColumn;
  }

  /// 1:1: `getEndPosition()`.
  Position getEndPosition() => Range.getEndPositionOf(this);

  /// 1:1: `static getEndPosition(range)`.
  static Position getEndPositionOf(IRange range) =>
      Position(range.endLineNumber, range.endColumn);

  /// 1:1: `getStartPosition()`.
  Position getStartPosition() => Range.getStartPositionOf(this);

  /// 1:1: `static getStartPosition(range)`.
  static Position getStartPositionOf(IRange range) =>
      Position(range.startLineNumber, range.startColumn);

  @override
  String toString() =>
      '[${startLineNumber},${startColumn} -> ${endLineNumber},$endColumn]';

  /// 1:1: `setEndPosition(endLineNumber, endColumn)`.
  Range setEndPosition(int endLineNumber, int endColumn) => Range(
      startLineNumber, startColumn, endLineNumber, endColumn);

  /// 1:1: `setStartPosition(startLineNumber, startColumn)`.
  Range setStartPosition(int startLineNumber, int startColumn) => Range(
      startLineNumber, startColumn, endLineNumber, endColumn);

  /// 1:1: `collapseToStart()`.
  Range collapsedToStart() => Range.collapseToStart(this);

  /// 1:1: `static collapseToStart(range)`.
  static Range collapseToStart(IRange range) =>
      Range(range.startLineNumber, range.startColumn, range.startLineNumber,
          range.startColumn);

  /// 1:1: `collapseToEnd()`.
  Range collapsedToEnd() => Range.collapseToEnd(this);

  /// 1:1: `static collapseToEnd(range)`.
  static Range collapseToEnd(IRange range) =>
      Range(range.endLineNumber, range.endColumn, range.endLineNumber,
          range.endColumn);

  /// 1:1: `delta(lineCount)`.
  Range shifted(int lineCount) => Range(
      startLineNumber + lineCount,
      startColumn,
      endLineNumber + lineCount,
      endColumn);

  /// 1:1: `isSingleLine()`.
  bool isSingleLine() => startLineNumber == endLineNumber;

  /// 1:1: `static fromPositions(start, end?)`.
  static Range fromPositions(IPosition start, [IPosition? end]) {
    final IPosition e = end ?? start;
    return Range(start.lineNumber, start.column, e.lineNumber, e.column);
  }

  /// 1:1: `static lift(range)` (the nullable overload).
  static Range? lift(IRange? range) {
    if (range == null) return null;
    return Range(range.startLineNumber, range.startColumn,
        range.endLineNumber, range.endColumn);
  }

  /// 1:1: `static isIRange(obj)`.
  static bool isIRange(Object? obj) => obj is IRange;

  /// 1:1: `static areIntersectingOrTouching(a, b)`.
  static bool areIntersectingOrTouching(IRange a, IRange b) {
    // No `before` or `after` relation: at least one boundary is shared.
    return !(a.endLineNumber < b.startLineNumber ||
        (a.endLineNumber == b.startLineNumber &&
            a.endColumn < b.startColumn) ||
        (b.endLineNumber < a.startLineNumber ||
            (b.endLineNumber == a.startLineNumber &&
                b.endColumn < a.startColumn)));
  }

  /// 1:1: `static areIntersecting(a, b)`.
  static bool areIntersecting(IRange a, IRange b) {
    // Strict intersection: they share at least one character.
    if (a.endLineNumber < b.startLineNumber ||
        (a.endLineNumber == b.startLineNumber &&
            a.endColumn <= b.startColumn)) return false;
    if (b.endLineNumber < a.startLineNumber ||
        (b.endLineNumber == a.startLineNumber &&
            b.endColumn <= a.startColumn)) return false;
    return true;
  }

  /// 1:1: `static areOnlyIntersecting(a, b)`.
  static bool areOnlyIntersecting(IRange a, IRange b) {
    return areIntersecting(a, b) &&
        !areIntersectingOrTouching(
            Range(a.startLineNumber, a.startColumn, a.endLineNumber,
                a.endColumn),
            Range(b.startLineNumber, b.startColumn, b.endLineNumber,
                b.endColumn)) ==
            false &&
        // `areOnlyIntersecting` is "intersect but neither contains the other".
        !containsRange(a, b) &&
        !containsRange(b, a);
  }

  /// 1:1: `static compareRangesUsingStarts(a, b)`.
  static int compareRangesUsingStarts(IRange? a, IRange? b) {
    if (a == null && b == null) return 0;
    if (a == null) return -1;
    if (b == null) return 1;

    final int aStartLineNumber = a.startLineNumber.toInt();
    final int bStartLineNumber = b.startLineNumber.toInt();
    if (aStartLineNumber == bStartLineNumber) {
      final int aStartColumn = a.startColumn.toInt();
      final int bStartColumn = b.startColumn.toInt();
      if (aStartColumn == bStartColumn) {
        final int aEndLineNumber = a.endLineNumber.toInt();
        final int bEndLineNumber = b.endLineNumber.toInt();
        if (aEndLineNumber == bEndLineNumber) {
          final int aEndColumn = a.endColumn.toInt();
          final int bEndColumn = b.endColumn.toInt();
          return aEndColumn - bEndColumn;
        }
        return aEndLineNumber - bEndLineNumber;
      }
      return aStartColumn - bStartColumn;
    }
    return aStartLineNumber - bStartLineNumber;
  }

  /// 1:1: `static compareRangesUsingEnds(a, b)`.
  ///
  /// Ends decide first; equal ends fall back to the start position. That
  /// tie-break is load-bearing for the buffer's operation sort: it orders the
  /// auto-whitespace trim range (`[2,1 -> 2,5]`) before an insertion at the
  /// same end (`[2,5 -> 2,5]`), which keeps them touching instead of
  /// overlapping.
  static int compareRangesUsingEnds(IRange a, IRange b) {
    if (a.endLineNumber == b.endLineNumber) {
      if (a.endColumn == b.endColumn) {
        if (a.startLineNumber == b.startLineNumber) {
          return a.startColumn - b.startColumn;
        }
        return a.startLineNumber - b.startLineNumber;
      }
      return a.endColumn - b.endColumn;
    }
    return a.endLineNumber - b.endLineNumber;
  }

  /// 1:1: `static spansMultipleLines(range)`.
  static bool spansMultipleLines(IRange range) =>
      range.startLineNumber != range.endLineNumber;

  /// 1:1: `toJSON()`.
  Map<String, Object?> toJson() => <String, Object?>{
        'startLineNumber': startLineNumber,
        'startColumn': startColumn,
        'endLineNumber': endLineNumber,
        'endColumn': endColumn,
      };

  @override
  bool operator ==(Object other) =>
      other is IRange && Range.equalsRange(this, other);

  @override
  int get hashCode => Object.hash(
      startLineNumber, startColumn, endLineNumber, endColumn);
}
