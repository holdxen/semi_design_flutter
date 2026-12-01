// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/diffAlgorithm.ts`.
//
// 这里的序列接口叫 [IDiffSequence]（与 lcs_diff.dart 里旧式的 `ISequence` 区分）。
import 'diff_support.dart';
import 'offset_range.dart';

/// 同步 diff 算法。
abstract interface class IDiffAlgorithm {
  DiffAlgorithmResult compute(IDiffSequence sequence1, IDiffSequence sequence2,
      [ITimeout? timeout]);
}

class DiffAlgorithmResult {
  DiffAlgorithmResult(this.diffs, this.hitTimeout);

  final List<SequenceDiff> diffs;
  final bool hitTimeout;

  static DiffAlgorithmResult trivial(IDiffSequence seq1, IDiffSequence seq2) =>
      DiffAlgorithmResult(<SequenceDiff>[
        SequenceDiff(
            OffsetRange.ofLength(seq1.length), OffsetRange.ofLength(seq2.length))
      ], false);

  static DiffAlgorithmResult trivialTimedOut(
          IDiffSequence seq1, IDiffSequence seq2) =>
      DiffAlgorithmResult(<SequenceDiff>[
        SequenceDiff(
            OffsetRange.ofLength(seq1.length), OffsetRange.ofLength(seq2.length))
      ], true);
}

class SequenceDiff {
  SequenceDiff(this.seq1Range, this.seq2Range);

  final OffsetRange seq1Range;
  final OffsetRange seq2Range;

  static List<SequenceDiff> invert(
      List<SequenceDiff> sequenceDiffs, int doc1Length) {
    final List<SequenceDiff> result = <SequenceDiff>[];
    forEachAdjacent<SequenceDiff>(sequenceDiffs, (SequenceDiff? a, SequenceDiff? b) {
      result.add(SequenceDiff.fromOffsetPairs(
        a != null ? a.getEndExclusives() : OffsetPair.zero,
        b != null
            ? b.getStarts()
            : OffsetPair(doc1Length,
                (a != null ? a.seq2Range.endExclusive - a.seq1Range.endExclusive : 0) + doc1Length),
      ));
    });
    return result;
  }

  static SequenceDiff fromOffsetPairs(OffsetPair start, OffsetPair endExclusive) =>
      SequenceDiff(OffsetRange(start.offset1, endExclusive.offset1),
          OffsetRange(start.offset2, endExclusive.offset2));

  static void assertSorted(List<SequenceDiff> sequenceDiffs) {
    SequenceDiff? last;
    for (final SequenceDiff cur in sequenceDiffs) {
      if (last != null) {
        if (!(last.seq1Range.endExclusive <= cur.seq1Range.start &&
            last.seq2Range.endExclusive <= cur.seq2Range.start)) {
          throw BugIndicatingError('Sequence diffs must be sorted');
        }
      }
      last = cur;
    }
  }

  SequenceDiff swap() => SequenceDiff(seq2Range, seq1Range);

  SequenceDiff join(SequenceDiff other) =>
      SequenceDiff(seq1Range.join(other.seq1Range), seq2Range.join(other.seq2Range));

  SequenceDiff delta(int offset) => offset == 0
      ? this
      : SequenceDiff(seq1Range.delta(offset), seq2Range.delta(offset));

  SequenceDiff deltaStart(int offset) => offset == 0
      ? this
      : SequenceDiff(seq1Range.deltaStart(offset), seq2Range.deltaStart(offset));

  SequenceDiff deltaEnd(int offset) => offset == 0
      ? this
      : SequenceDiff(seq1Range.deltaEnd(offset), seq2Range.deltaEnd(offset));

  bool intersectsOrTouches(SequenceDiff other) =>
      seq1Range.intersectsOrTouches(other.seq1Range) ||
      seq2Range.intersectsOrTouches(other.seq2Range);

  SequenceDiff? intersect(SequenceDiff other) {
    final OffsetRange? i1 = seq1Range.intersect(other.seq1Range);
    final OffsetRange? i2 = seq2Range.intersect(other.seq2Range);
    if (i1 == null || i2 == null) return null;
    return SequenceDiff(i1, i2);
  }

  OffsetPair getStarts() => OffsetPair(seq1Range.start, seq2Range.start);

  OffsetPair getEndExclusives() =>
      OffsetPair(seq1Range.endExclusive, seq2Range.endExclusive);

  @override
  String toString() => '$seq1Range <-> $seq2Range';
}

class OffsetPair {
  OffsetPair(this.offset1, this.offset2);

  final int offset1;
  final int offset2;

  static final OffsetPair zero = OffsetPair(0, 0);
  static final OffsetPair max = OffsetPair(0x7FFFFFFF, 0x7FFFFFFF);

  OffsetPair delta(int offset) =>
      offset == 0 ? this : OffsetPair(offset1 + offset, offset2 + offset);

  bool equalsPair(OffsetPair other) =>
      offset1 == other.offset1 && offset2 == other.offset2;

  @override
  String toString() => '$offset1 <-> $offset2';
}

/// diff 序列接口（1-based 无关，纯 0-based offset）。
abstract interface class IDiffSequence {
  int getElement(int offset);

  int get length;

  /// 越大越适合作为切分点（用于优化插入位置）；默认无。
  int? getBoundaryScore(int length) => null;

  /// 对「行序列」需按原始行判断强相等，避免移动到更差的行。
  bool isStronglyEqual(int offset1, int offset2);
}

abstract interface class ITimeout {
  bool isValid();
}

class InfiniteTimeout implements ITimeout {
  InfiniteTimeout._();
  static final InfiniteTimeout instance = InfiniteTimeout._();

  @override
  bool isValid() => true;
}

class DateTimeout implements ITimeout {
  DateTimeout(this.timeout) {
    if (timeout <= 0) throw BugIndicatingError('timeout must be positive');
  }

  final int timeout;
  final DateTime _startTime = DateTime.now();
  bool _valid = true;

  @override
  bool isValid() {
    final bool valid =
        DateTime.now().difference(_startTime).inMilliseconds < timeout;
    if (!valid && _valid) _valid = false;
    return _valid;
  }
}
