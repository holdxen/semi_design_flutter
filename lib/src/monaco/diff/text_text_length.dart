// Port of VSCode `src/vs/editor/common/core/text/textLength.ts`
// (`TextLength`).
//
// 1:1 with these Dart differences (documented per member):
//  * `isLessThan`/`isGreaterThan`/`isGreaterThanOrEqualTo`/`equals`/`compare`/
//    `add` keep their upstream names; the static forms `lengthDiffNonNegative`,
//    `betweenPositions`, `fromPosition`, `ofRange`, `ofText`, `ofSubstr`,
//    `sum` are kept as static methods of the same class (Dart allows a static
//    and an instance member with the same name only when the names differ, and
//    upstream has no such collision here).
//  * `toString()` returns the upstream `` `${lineCount},${columnCount}` ``
//    so callers (and tests) can assert the upstream string form.
//  * `ofText` iterates over UTF-16 code units, exactly like the upstream
//    `for (const c of text)` loop: a surrogate pair is two code units and
//    contributes 2 columns (upstream `column += c.length`).
//  * `sum` takes an `Iterable<T>` plus a length getter (upstream
//    `readonly T[]` + callback).
//  * line-range helpers (`toLineRange`) live in `line_range.dart` and are
//    added here as `toLineRange` returning a [LineRange].
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'line_range.dart';
import 'offset_range.dart';

/// 1:1: `export class TextLength`.
class TextLength {
  const TextLength(this.lineCount, this.columnCount);

  /// 1:1: `TextLength.zero`.
  static const TextLength zero = TextLength(0, 0);

  /// 1:1: `TextLength.lengthDiffNonNegative(start, end)`.
  static TextLength lengthDiffNonNegative(TextLength start, TextLength end) {
    if (end._isLessThan(start)) {
      return TextLength.zero;
    }
    if (start.lineCount == end.lineCount) {
      return TextLength(0, end.columnCount - start.columnCount);
    } else {
      return TextLength(end.lineCount - start.lineCount, end.columnCount);
    }
  }

  /// 1:1: `TextLength.betweenPositions(position1, position2)`.
  static TextLength betweenPositions(Position position1, Position position2) {
    if (position1.lineNumber == position2.lineNumber) {
      return TextLength(0, position2.column - position1.column);
    } else {
      return TextLength(
          position2.lineNumber - position1.lineNumber, position2.column - 1);
    }
  }

  /// 1:1: `TextLength.fromPosition(pos)`.
  static TextLength fromPosition(Position pos) =>
      TextLength(pos.lineNumber - 1, pos.column - 1);

  /// 1:1: `TextLength.ofRange(range)`.
  static TextLength ofRange(Range range) => betweenPositions(
      range.getStartPosition(), range.getEndPosition());

  /// 1:1: `TextLength.ofText(text)`.
  ///
  /// Iterates UTF-16 code units (`for (const c of text)` in upstream JS walks
  /// code units, and a surrogate pair contributes `c.length == 2`).
  static TextLength ofText(String text) {
    int line = 0;
    int column = 0;
    for (int i = 0; i < text.length; i++) {
      final String c = text[i];
      if (c == '\n') {
        line++;
        column = 0;
      } else {
        column += c.length;
      }
    }
    return TextLength(line, column);
  }

  /// 1:1: `TextLength.ofSubstr(str, range)`.
  static TextLength ofSubstr(String str, OffsetRange range) =>
      ofText(range.substring(str));

  /// 1:1: `TextLength.sum(fragments, getLength)`.
  static TextLength sum<T>(
      Iterable<T> fragments, TextLength Function(T f) getLength) {
    TextLength acc = TextLength.zero;
    for (final T f in fragments) {
      acc = acc.add(getLength(f));
    }
    return acc;
  }

  /// Number of line breaks.
  final int lineCount;

  /// Number of columns in the last line.
  final int columnCount;

  /// 1:1: `isZero()`.
  bool isZero() => lineCount == 0 && columnCount == 0;

  /// 1:1: `isLessThan(other)`.
  bool isLessThan(TextLength other) => _isLessThan(other);

  bool _isLessThan(TextLength other) {
    if (lineCount != other.lineCount) {
      return lineCount < other.lineCount;
    }
    return columnCount < other.columnCount;
  }

  /// 1:1: `isGreaterThan(other)`.
  bool isGreaterThan(TextLength other) {
    if (lineCount != other.lineCount) {
      return lineCount > other.lineCount;
    }
    return columnCount > other.columnCount;
  }

  /// 1:1: `isGreaterThanOrEqualTo(other)`.
  bool isGreaterThanOrEqualTo(TextLength other) {
    if (lineCount != other.lineCount) {
      return lineCount > other.lineCount;
    }
    return columnCount >= other.columnCount;
  }

  /// 1:1: `equals(other)`.
  bool equals(TextLength other) =>
      lineCount == other.lineCount && columnCount == other.columnCount;

  /// 1:1: `compare(other)`.
  int compare(TextLength other) {
    if (lineCount != other.lineCount) {
      return lineCount - other.lineCount;
    }
    return columnCount - other.columnCount;
  }

  /// 1:1: `add(other)`.
  TextLength add(TextLength other) {
    if (other.lineCount == 0) {
      return TextLength(lineCount, columnCount + other.columnCount);
    } else {
      return TextLength(lineCount + other.lineCount, other.columnCount);
    }
  }

  /// 1:1: `createRange(startPosition)`.
  Range createRange(Position startPosition) {
    if (lineCount == 0) {
      return Range(startPosition.lineNumber, startPosition.column,
          startPosition.lineNumber, startPosition.column + columnCount);
    } else {
      return Range(startPosition.lineNumber, startPosition.column,
          startPosition.lineNumber + lineCount, columnCount + 1);
    }
  }

  /// 1:1: `toRange()`.
  Range toRange() => Range(1, 1, lineCount + 1, columnCount + 1);

  /// 1:1: `toLineRange()`.
  LineRange toLineRange() => LineRange.ofLength(1, lineCount + 1);

  /// 1:1: `addToPosition(position)`.
  Position addToPosition(Position position) {
    if (lineCount == 0) {
      return Position(position.lineNumber, position.column + columnCount);
    } else {
      return Position(position.lineNumber + lineCount, columnCount + 1);
    }
  }

  /// 1:1: `addToRange(range)`.
  Range addToRange(Range range) => Range.fromPositions(
        addToPosition(range.getStartPosition()),
        addToPosition(range.getEndPosition()),
      );

  @override
  String toString() => '$lineCount,$columnCount';
}
