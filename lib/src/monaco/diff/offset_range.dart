// Port of VSCode `src/vs/editor/common/core/ranges/offsetRange.ts`.
import 'diff_support.dart';

/// 0-based 的偏移区间 `[start, endExclusive)`。
class OffsetRange {
  OffsetRange(this.start, this.endExclusive) {
    if (start > endExclusive) {
      throw BugIndicatingError('Invalid range: [$start, $endExclusive)');
    }
  }

  final int start;
  final int endExclusive;

  static OffsetRange fromTo(int start, int endExclusive) =>
      OffsetRange(start, endExclusive);

  static bool equalsRange(OffsetRange r1, OffsetRange r2) =>
      r1.start == r2.start && r1.endExclusive == r2.endExclusive;

  static OffsetRange ofLength(int length) => OffsetRange(0, length);

  static OffsetRange ofStartAndLength(int start, int length) =>
      OffsetRange(start, start + length);

  static OffsetRange emptyAt(int offset) => OffsetRange(offset, offset);

  bool get isEmpty => start == endExclusive;
  int get length => endExclusive - start;

  OffsetRange delta(int offset) =>
      OffsetRange(start + offset, endExclusive + offset);

  OffsetRange deltaStart(int offset) => OffsetRange(start + offset, endExclusive);

  OffsetRange deltaEnd(int offset) => OffsetRange(start, endExclusive + offset);

  bool equals(OffsetRange other) =>
      start == other.start && endExclusive == other.endExclusive;

  bool containsRange(OffsetRange other) =>
      start <= other.start && other.endExclusive <= endExclusive;

  bool contains(int offset) => start <= offset && offset < endExclusive;

  OffsetRange join(OffsetRange other) => OffsetRange(
      start < other.start ? start : other.start,
      endExclusive > other.endExclusive ? endExclusive : other.endExclusive);

  OffsetRange? intersect(OffsetRange other) {
    final int s = start > other.start ? start : other.start;
    final int e =
        endExclusive < other.endExclusive ? endExclusive : other.endExclusive;
    if (s <= e) return OffsetRange(s, e);
    return null;
  }

  int intersectionLength(OffsetRange range) {
    final int s = start > range.start ? start : range.start;
    final int e = endExclusive < range.endExclusive
        ? endExclusive
        : range.endExclusive;
    return e - s > 0 ? e - s : 0;
  }

  bool intersects(OffsetRange other) {
    final int s = start > other.start ? start : other.start;
    final int e =
        endExclusive < other.endExclusive ? endExclusive : other.endExclusive;
    return s < e;
  }

  bool intersectsOrTouches(OffsetRange other) {
    final int s = start > other.start ? start : other.start;
    final int e =
        endExclusive < other.endExclusive ? endExclusive : other.endExclusive;
    return s <= e;
  }

  bool isBefore(OffsetRange other) => endExclusive <= other.start;

  bool isAfter(OffsetRange other) => start >= other.endExclusive;

  List<T> slice<T>(List<T> arr) => arr.sublist(start, endExclusive);

  String substring(String str) => str.substring(start, endExclusive);

  int clip(int value) {
    if (isEmpty) throw BugIndicatingError('Invalid clipping range: $this');
    final int clamped = value < endExclusive - 1 ? value : endExclusive - 1;
    return clamped > start ? clamped : start;
  }

  int clipCyclic(int value) {
    if (isEmpty) throw BugIndicatingError('Invalid clipping range: $this');
    if (value < start) return endExclusive - ((start - value) % length);
    if (value >= endExclusive) return start + ((value - start) % length);
    return value;
  }

  List<T> map<T>(T Function(int offset) f) {
    final List<T> result = <T>[];
    for (int i = start; i < endExclusive; i++) {
      result.add(f(i));
    }
    return result;
  }

  void forEach(void Function(int offset) f) {
    for (int i = start; i < endExclusive; i++) {
      f(i);
    }
  }

  OffsetRange joinRightTouching(OffsetRange range) {
    if (endExclusive != range.start) {
      throw BugIndicatingError('Invalid join: $this and $range');
    }
    return OffsetRange(start, range.endExclusive);
  }

  OffsetRange withMargin(int marginStart, [int? marginEnd]) =>
      OffsetRange(start - marginStart, endExclusive + (marginEnd ?? marginStart));

  @override
  bool operator ==(Object other) =>
      other is OffsetRange &&
      other.start == start &&
      other.endExclusive == endExclusive;

  @override
  int get hashCode => Object.hash(start, endExclusive);

  @override
  String toString() => '[$start, $endExclusive)';
}

class OffsetRangeSet {
  final List<OffsetRange> _sortedRanges = <OffsetRange>[];

  List<OffsetRange> get ranges => List<OffsetRange>.of(_sortedRanges);

  void addRange(OffsetRange range) {
    int i = 0;
    while (i < _sortedRanges.length && _sortedRanges[i].endExclusive < range.start) {
      i++;
    }
    int j = i;
    while (j < _sortedRanges.length && _sortedRanges[j].start <= range.endExclusive) {
      j++;
    }
    if (i == j) {
      _sortedRanges.insert(i, range);
    } else {
      final int start =
          range.start < _sortedRanges[i].start ? range.start : _sortedRanges[i].start;
      final int end = range.endExclusive > _sortedRanges[j - 1].endExclusive
          ? range.endExclusive
          : _sortedRanges[j - 1].endExclusive;
      _sortedRanges.replaceRange(i, j, <OffsetRange>[OffsetRange(start, end)]);
    }
  }

  bool intersectsStrict(OffsetRange other) {
    int i = 0;
    while (i < _sortedRanges.length && _sortedRanges[i].endExclusive <= other.start) {
      i++;
    }
    return i < _sortedRanges.length && _sortedRanges[i].start < other.endExclusive;
  }

  OffsetRangeSet intersectWithRange(OffsetRange other) {
    final OffsetRangeSet result = OffsetRangeSet();
    for (final OffsetRange range in _sortedRanges) {
      final OffsetRange? intersection = range.intersect(other);
      if (intersection != null) result.addRange(intersection);
    }
    return result;
  }

  int intersectWithRangeLength(OffsetRange other) =>
      intersectWithRange(other).length;

  int get length => _sortedRanges.fold(0, (int p, OffsetRange c) => p + c.length);
}
