// Port of VSCode
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/length.ts`
// (`Length` — a non-allocating `{ lineCount, columnCount }` packed into a
// single JS number).
//
// 1:1 with these Dart differences (documented per member):
//  * upstream `Length` is a branded `number` (`toLength` returns
//    `lineCount * 2^26 + columnCount`, so `a + b` *is* the packed addition and
//    negative values encode "before the start"); Dart has no branded numeric
//    type, so [Length] is a `final class`/`typedef` pair over [int] and the
//    packing identity is kept as a machine-checked invariant
//    (`toLength(l1, c1) + toLength(l2, c2) ==
//    toLength(l1 + l2, c1 + c2)` whenever no value reaches 2^26), see the
//    `Length` cases of `test/monaco/common/length_upstream_test.dart`.
//  * `lengthZero` is a `const` instead of `0 as any as Length`.
//  * `lengthOfString`/`lengthOfStringObj` split on `\r\n|\r|\n` like the
//    upstream `base/common/strings.splitLines` (the last line keeps no line
//    break), which Dart's `String.split` does not do for `'a\n'`.
//  * `sumLengths` takes a positional getter (upstream `(item: T) => Length`)
//    and an `Iterable<T>` instead of a `readonly T[]`.
//  * `lengthToPosition` keeps the upstream 1-based [Position] construction.
//
// Only the members this port needs are carried; `lengthOfRange` is kept
// because it is the only consumer of `Range` in this file upstream.
import '../diff/text_text_length.dart';
import 'position.dart';
import 'range.dart';

/// 1:1: `export type Length = { _brand: 'Length' }` — the packed
/// `lineCount * [factor] + columnCount` value.
typedef Length = int;

/// 1:1: `const factor = 2 ** 26;` (the JS number keeps 52 usable bits: 26 for
/// the line count, 26 for the column count).
const int factor = 1 << 26;

/// 1:1: `export const lengthZero = 0;`.
const Length lengthZero = 0;

/// 1:1: `lengthIsZero(length)`.
bool lengthIsZero(Length length) => length == 0;

/// 1:1: `toLength(lineCount, columnCount)`.
///
/// `llllllllllllllllllllllllllcccccccccccccccccccccccccc` (52 bits).
/// If there is no overflow (all values/sums below 2^26 = 67108864), then
/// `toLength(lns1, cols1) + toLength(lns2, cols2) ==
/// toLength(lns1 + lns2, cols1 + cols2)`.
Length toLength(int lineCount, int columnCount) =>
    lineCount * factor + columnCount;

/// 1:1: `lengthToObj(length)`.
TextLength lengthToObj(Length length) {
  final int lineCount = (length / factor).floor();
  final int columnCount = length - lineCount * factor;
  return TextLength(lineCount, columnCount);
}

/// 1:1: `lengthGetLineCount(length)`.
int lengthGetLineCount(Length length) => (length / factor).floor();

/// 1:1: `lengthGetColumnCountIfZeroLineCount(length)`.
///
/// Returns the amount of columns of the given length, assuming that it does
/// not span any line.
int lengthGetColumnCountIfZeroLineCount(Length length) => length;

/// 1:1: `lengthAdd(length1, length2)`.
///
/// `[10 lines, 5 cols] + [ 0 lines, 3 cols] = [10 lines, 8 cols]`;
/// `[10 lines, 5 cols] + [20 lines, 3 cols] = [30 lines, 3 cols]`.
Length lengthAdd(Length length1, Length length2) {
  int r = length1 + length2;
  if (length2 >= factor) {
    r = r - (length1 % factor);
  }
  return r;
}

/// 1:1: `sumLengths(items, lengthFn)`.
Length sumLengths<T>(Iterable<T> items, Length Function(T item) lengthFn) {
  Length acc = lengthZero;
  for (final T item in items) {
    acc = lengthAdd(acc, lengthFn(item));
  }
  return acc;
}

/// 1:1: `lengthEquals(length1, length2)`.
bool lengthEquals(Length length1, Length length2) => length1 == length2;

/// 1:1: `lengthDiffNonNegative(length1, length2)`.
///
/// Returns a non negative length `result` such that
/// `lengthAdd(length1, result) == length2`, or zero if such a length does not
/// exist.
Length lengthDiffNonNegative(Length length1, Length length2) {
  final int l1 = length1;
  final int l2 = length2;

  final int diff = l2 - l1;
  if (diff <= 0) {
    // line-count of length1 is higher than line-count of length2
    // or they are equal and column-count of length1 is higher than
    // column-count of length2
    return lengthZero;
  }

  final int lineCount1 = (l1 / factor).floor();
  final int lineCount2 = (l2 / factor).floor();

  final int colCount2 = l2 - lineCount2 * factor;

  if (lineCount1 == lineCount2) {
    final int colCount1 = l1 - lineCount1 * factor;
    return toLength(0, colCount2 - colCount1);
  } else {
    return toLength(lineCount2 - lineCount1, colCount2);
  }
}

/// 1:1: `lengthLessThan(length1, length2)` — compares the packed values, i.e.
/// first the line counts, then the column counts.
bool lengthLessThan(Length length1, Length length2) => length1 < length2;

/// 1:1: `lengthLessThanEqual(length1, length2)`.
bool lengthLessThanEqual(Length length1, Length length2) => length1 <= length2;

/// 1:1: `lengthGreaterThanEqual(length1, length2)`.
bool lengthGreaterThanEqual(Length length1, Length length2) =>
    length1 >= length2;

/// 1:1: `lengthToPosition(length)`.
Position lengthToPosition(Length length) {
  final int l = length;
  final int lineCount = (l / factor).floor();
  final int colCount = l - lineCount * factor;
  return Position(lineCount + 1, colCount + 1);
}

/// 1:1: `positionToLength(position)`.
Length positionToLength(Position position) =>
    toLength(position.lineNumber - 1, position.column - 1);

/// 1:1: `lengthsToRange(lengthStart, lengthEnd)`.
Range lengthsToRange(Length lengthStart, Length lengthEnd) {
  final int l = lengthStart;
  final int lineCount = (l / factor).floor();
  final int colCount = l - lineCount * factor;

  final int l2 = lengthEnd;
  final int lineCount2 = (l2 / factor).floor();
  final int colCount2 = l2 - lineCount2 * factor;

  return Range(lineCount + 1, colCount + 1, lineCount2 + 1, colCount2 + 1);
}

/// 1:1: `lengthOfRange(range)`.
TextLength lengthOfRange(Range range) {
  if (range.startLineNumber == range.endLineNumber) {
    return TextLength(0, range.endColumn - range.startColumn);
  } else {
    return TextLength(
        range.endLineNumber - range.startLineNumber, range.endColumn - 1);
  }
}

/// 1:1: `lengthCompare(length1, length2)`.
int lengthCompare(Length length1, Length length2) => length1 - length2;

/// 1:1: `lengthOfString(str)` (`splitLines` on `\r\n|\r|\n`).
Length lengthOfString(String str) {
  final List<String> lines = _splitLines(str);
  return toLength(lines.length - 1, lines[lines.length - 1].length);
}

/// 1:1: `lengthOfStringObj(str)`.
TextLength lengthOfStringObj(String str) {
  final List<String> lines = _splitLines(str);
  return TextLength(lines.length - 1, lines[lines.length - 1].length);
}

/// 1:1: `lengthHash(length)` (JS: the identity hash of a number).
int lengthHash(Length length) => length;

/// 1:1: `lengthMax(length1, length2)`.
Length lengthMax(Length length1, Length length2) =>
    length1 > length2 ? length1 : length2;

/// 1:1: `base/common/strings.ts` `splitLines(str)` — one entry per line; the
/// terminating line break is not followed by an empty entry.
List<String> _splitLines(String str) {
  final List<String> result = <String>[];
  int start = 0;
  int i = 0;
  while (i < str.length) {
    final String ch = str[i];
    if (ch == '\r') {
      result.add(str.substring(start, i));
      if (i + 1 < str.length && str[i + 1] == '\n') {
        i++;
      }
      i++;
      start = i;
    } else if (ch == '\n') {
      result.add(str.substring(start, i));
      i++;
      start = i;
    } else {
      i++;
    }
  }
  result.add(str.substring(start));
  return result;
}
