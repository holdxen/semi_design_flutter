// Port of VSCode `src/vs/editor/common/core/ranges/lineRange.ts`.
import 'diff_support.dart';
import 'offset_range.dart';
import '../textbuffer/range.dart';

/// 1-based 的行区间 `[startLineNumber, endLineNumberExclusive)`。
class LineRange {
  LineRange(this.startLineNumber, this.endLineNumberExclusive) {
    if (startLineNumber > endLineNumberExclusive) {
      throw BugIndicatingError(
          'startLineNumber $startLineNumber cannot be after endLineNumberExclusive $endLineNumberExclusive');
    }
  }

  final int startLineNumber;
  final int endLineNumberExclusive;

  static LineRange ofLength(int startLineNumber, int length) =>
      LineRange(startLineNumber, startLineNumber + length);

  static LineRange fromRange(IRange range) =>
      LineRange(range.startLineNumber, range.endLineNumber);

  static LineRange fromRangeInclusive(IRange range) =>
      LineRange(range.startLineNumber, range.endLineNumber + 1);

  static LineRange joinAll(List<LineRange> lineRanges) {
    if (lineRanges.isEmpty) {
      throw BugIndicatingError('lineRanges cannot be empty');
    }
    int startLineNumber = lineRanges[0].startLineNumber;
    int endLineNumberExclusive = lineRanges[0].endLineNumberExclusive;
    for (int i = 1; i < lineRanges.length; i++) {
      if (lineRanges[i].startLineNumber < startLineNumber) {
        startLineNumber = lineRanges[i].startLineNumber;
      }
      if (lineRanges[i].endLineNumberExclusive > endLineNumberExclusive) {
        endLineNumberExclusive = lineRanges[i].endLineNumberExclusive;
      }
    }
    return LineRange(startLineNumber, endLineNumberExclusive);
  }

  bool contains(int lineNumber) =>
      startLineNumber <= lineNumber && lineNumber < endLineNumberExclusive;

  bool containsRange(LineRange range) =>
      startLineNumber <= range.startLineNumber &&
      range.endLineNumberExclusive <= endLineNumberExclusive;

  bool get isEmpty => startLineNumber == endLineNumberExclusive;

  int get length => endLineNumberExclusive - startLineNumber;

  LineRange delta(int offset) => LineRange(
      startLineNumber + offset, endLineNumberExclusive + offset);

  LineRange deltaLength(int offset) =>
      LineRange(startLineNumber, endLineNumberExclusive + offset);

  LineRange join(LineRange other) => LineRange(
      startLineNumber < other.startLineNumber
          ? startLineNumber
          : other.startLineNumber,
      endLineNumberExclusive > other.endLineNumberExclusive
          ? endLineNumberExclusive
          : other.endLineNumberExclusive);

  LineRange? intersect(LineRange other) {
    final int s =
        startLineNumber > other.startLineNumber ? startLineNumber : other.startLineNumber;
    final int e = endLineNumberExclusive < other.endLineNumberExclusive
        ? endLineNumberExclusive
        : other.endLineNumberExclusive;
    if (s <= e) return LineRange(s, e);
    return null;
  }

  bool intersectsStrict(LineRange other) =>
      startLineNumber < other.endLineNumberExclusive &&
      other.startLineNumber < endLineNumberExclusive;

  bool intersectsOrTouches(LineRange other) =>
      startLineNumber <= other.endLineNumberExclusive &&
      other.startLineNumber <= endLineNumberExclusive;

  bool equals(LineRange b) =>
      startLineNumber == b.startLineNumber &&
      endLineNumberExclusive == b.endLineNumberExclusive;

  Range? toInclusiveRange() {
    if (isEmpty) return null;
    return Range(startLineNumber, 1, endLineNumberExclusive - 1,
        0x7FFFFFFF /* MAX_SAFE_INTEGER-ish */);
  }

  Range toExclusiveRange() =>
      Range(startLineNumber, 1, endLineNumberExclusive, 1);

  OffsetRange toOffsetRange() =>
      OffsetRange(startLineNumber - 1, endLineNumberExclusive - 1);

  int distanceToRange(LineRange other) {
    if (endLineNumberExclusive <= other.startLineNumber) {
      return other.startLineNumber - endLineNumberExclusive;
    }
    if (other.endLineNumberExclusive <= startLineNumber) {
      return startLineNumber - other.endLineNumberExclusive;
    }
    return 0;
  }

  int distanceToLine(int lineNumber) {
    if (contains(lineNumber)) return 0;
    if (lineNumber < startLineNumber) return startLineNumber - lineNumber;
    return lineNumber - endLineNumberExclusive;
  }

  LineRange addMargin(int marginTop, int marginBottom) => LineRange(
      startLineNumber - marginTop, endLineNumberExclusive + marginBottom);

  @override
  bool operator ==(Object other) =>
      other is LineRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumberExclusive == endLineNumberExclusive;

  @override
  int get hashCode => Object.hash(startLineNumber, endLineNumberExclusive);

  @override
  String toString() => '[$startLineNumber,$endLineNumberExclusive)';
}

class LineRangeSet {
  LineRangeSet([List<LineRange> normalizedRanges = const <LineRange>[]])
      : _normalizedRanges = List<LineRange>.of(normalizedRanges);

  final List<LineRange> _normalizedRanges;

  List<LineRange> get ranges => _normalizedRanges;

  void addRange(LineRange range) {
    if (range.length == 0) return;

    final int joinRangeStartIdx = findFirstIdxMonotonousOrArrLen(
        _normalizedRanges, (LineRange r) => r.endLineNumberExclusive >= range.startLineNumber);
    final int joinRangeEndIdxExclusive = findLastIdxMonotonous(
            _normalizedRanges, (LineRange r) => r.startLineNumber <= range.endLineNumberExclusive) +
        1;

    if (joinRangeStartIdx == joinRangeEndIdxExclusive) {
      _normalizedRanges.insert(joinRangeStartIdx, range);
    } else if (joinRangeStartIdx == joinRangeEndIdxExclusive - 1) {
      _normalizedRanges[joinRangeStartIdx] =
          _normalizedRanges[joinRangeStartIdx].join(range);
    } else {
      final LineRange joinRange = _normalizedRanges[joinRangeStartIdx]
          .join(_normalizedRanges[joinRangeEndIdxExclusive - 1])
          .join(range);
      _normalizedRanges.replaceRange(joinRangeStartIdx,
          joinRangeEndIdxExclusive, <LineRange>[joinRange]);
    }
  }

  bool contains(int lineNumber) {
    final LineRange? r = findLastMonotonous(
        _normalizedRanges, (LineRange r) => r.startLineNumber <= lineNumber);
    return r != null && r.endLineNumberExclusive > lineNumber;
  }

  bool intersects(LineRange range) {
    final LineRange? r = findLastMonotonous(_normalizedRanges,
        (LineRange r) => r.startLineNumber < range.endLineNumberExclusive);
    return r != null && r.endLineNumberExclusive > range.startLineNumber;
  }

  LineRangeSet getUnion(LineRangeSet other) {
    if (_normalizedRanges.isEmpty) return other;
    if (other._normalizedRanges.isEmpty) return this;

    final List<LineRange> result = <LineRange>[];
    int i1 = 0;
    int i2 = 0;
    LineRange? current;
    while (i1 < _normalizedRanges.length || i2 < other._normalizedRanges.length) {
      LineRange? next;
      if (i1 < _normalizedRanges.length && i2 < other._normalizedRanges.length) {
        final LineRange a = _normalizedRanges[i1];
        final LineRange b = other._normalizedRanges[i2];
        if (a.startLineNumber < b.startLineNumber) {
          next = a;
          i1++;
        } else {
          next = b;
          i2++;
        }
      } else if (i1 < _normalizedRanges.length) {
        next = _normalizedRanges[i1++];
      } else {
        next = other._normalizedRanges[i2++];
      }

      if (current == null) {
        current = next;
      } else if (current.endLineNumberExclusive >= next.startLineNumber) {
        current = LineRange(current.startLineNumber,
            current.endLineNumberExclusive > next.endLineNumberExclusive
                ? current.endLineNumberExclusive
                : next.endLineNumberExclusive);
      } else {
        result.add(current);
        current = next;
      }
    }
    if (current != null) result.add(current);
    return LineRangeSet(result);
  }

  LineRangeSet subtractFrom(LineRange range) {
    final int joinRangeStartIdx = findFirstIdxMonotonousOrArrLen(
        _normalizedRanges, (LineRange r) => r.endLineNumberExclusive >= range.startLineNumber);
    final int joinRangeEndIdxExclusive = findLastIdxMonotonous(
            _normalizedRanges, (LineRange r) => r.startLineNumber <= range.endLineNumberExclusive) +
        1;

    if (joinRangeStartIdx == joinRangeEndIdxExclusive) {
      return LineRangeSet(<LineRange>[range]);
    }

    final List<LineRange> result = <LineRange>[];
    int startLineNumber = range.startLineNumber;
    for (int i = joinRangeStartIdx; i < joinRangeEndIdxExclusive; i++) {
      final LineRange r = _normalizedRanges[i];
      if (r.startLineNumber > startLineNumber) {
        result.add(LineRange(startLineNumber, r.startLineNumber));
      }
      startLineNumber = r.endLineNumberExclusive;
    }
    if (startLineNumber < range.endLineNumberExclusive) {
      result.add(LineRange(startLineNumber, range.endLineNumberExclusive));
    }
    return LineRangeSet(result);
  }

  LineRangeSet getIntersection(LineRangeSet other) {
    final List<LineRange> result = <LineRange>[];
    int i1 = 0;
    int i2 = 0;
    while (i1 < _normalizedRanges.length && i2 < other._normalizedRanges.length) {
      final LineRange r1 = _normalizedRanges[i1];
      final LineRange r2 = other._normalizedRanges[i2];
      final LineRange? i = r1.intersect(r2);
      if (i != null && !i.isEmpty) result.add(i);
      if (r1.endLineNumberExclusive < r2.endLineNumberExclusive) {
        i1++;
      } else {
        i2++;
      }
    }
    return LineRangeSet(result);
  }

  LineRangeSet getWithDelta(int value) =>
      LineRangeSet(_normalizedRanges.map((LineRange r) => r.delta(value)).toList());

  @override
  String toString() => _normalizedRanges.join(', ');
}
