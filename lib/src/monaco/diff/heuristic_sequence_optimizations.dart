// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/heuristicSequenceOptimizations.ts`.
import 'dart:math' as math;

import 'diff_support.dart';
import 'offset_range.dart';
import 'diff_algorithm.dart';
import 'line_sequence.dart';
import 'lines_slice_char_sequence.dart';

List<SequenceDiff> optimizeSequenceDiffs(
    IDiffSequence sequence1, IDiffSequence sequence2, List<SequenceDiff> sequenceDiffs) {
  List<SequenceDiff> result = sequenceDiffs;
  result = joinSequenceDiffsByShifting(sequence1, sequence2, result);
  result = joinSequenceDiffsByShifting(sequence1, sequence2, result);
  result = shiftSequenceDiffs(sequence1, sequence2, result);
  return result;
}

List<SequenceDiff> joinSequenceDiffsByShifting(
    IDiffSequence sequence1, IDiffSequence sequence2, List<SequenceDiff> sequenceDiffs) {
  if (sequenceDiffs.isEmpty) return sequenceDiffs;

  final List<SequenceDiff> result = <SequenceDiff>[];
  result.add(sequenceDiffs[0]);

  for (int i = 1; i < sequenceDiffs.length; i++) {
    final SequenceDiff prevResult = result[result.length - 1];
    SequenceDiff cur = sequenceDiffs[i];

    if (cur.seq1Range.isEmpty || cur.seq2Range.isEmpty) {
      final int length = cur.seq1Range.start - prevResult.seq1Range.endExclusive;
      int d;
      for (d = 1; d <= length; d++) {
        if (sequence1.getElement(cur.seq1Range.start - d) !=
                sequence1.getElement(cur.seq1Range.endExclusive - d) ||
            sequence2.getElement(cur.seq2Range.start - d) !=
                sequence2.getElement(cur.seq2Range.endExclusive - d)) {
          break;
        }
      }
      d--;

      if (d == length) {
        result[result.length - 1] = SequenceDiff(
          OffsetRange(prevResult.seq1Range.start, cur.seq1Range.endExclusive - length),
          OffsetRange(prevResult.seq2Range.start, cur.seq2Range.endExclusive - length),
        );
        continue;
      }
      cur = cur.delta(-d);
    }
    result.add(cur);
  }

  final List<SequenceDiff> result2 = <SequenceDiff>[];
  for (int i = 0; i < result.length - 1; i++) {
    final SequenceDiff nextResult = result[i + 1];
    SequenceDiff cur = result[i];

    if (cur.seq1Range.isEmpty || cur.seq2Range.isEmpty) {
      final int length = nextResult.seq1Range.start - cur.seq1Range.endExclusive;
      int d;
      for (d = 0; d < length; d++) {
        if (!sequence1.isStronglyEqual(
                cur.seq1Range.start + d, cur.seq1Range.endExclusive + d) ||
            !sequence2.isStronglyEqual(
                cur.seq2Range.start + d, cur.seq2Range.endExclusive + d)) {
          break;
        }
      }
      if (d == length) {
        result[i + 1] = SequenceDiff(
          OffsetRange(cur.seq1Range.start + length, nextResult.seq1Range.endExclusive),
          OffsetRange(cur.seq2Range.start + length, nextResult.seq2Range.endExclusive),
        );
        continue;
      }
      if (d > 0) cur = cur.delta(d);
    }
    result2.add(cur);
  }
  if (result.isNotEmpty) result2.add(result[result.length - 1]);
  return result2;
}

List<SequenceDiff> shiftSequenceDiffs(
    IDiffSequence sequence1, IDiffSequence sequence2, List<SequenceDiff> sequenceDiffs) {
  for (int i = 0; i < sequenceDiffs.length; i++) {
    final SequenceDiff? prevDiff = i > 0 ? sequenceDiffs[i - 1] : null;
    final SequenceDiff diff = sequenceDiffs[i];
    final SequenceDiff? nextDiff =
        i + 1 < sequenceDiffs.length ? sequenceDiffs[i + 1] : null;

    final OffsetRange seq1ValidRange = OffsetRange(
        prevDiff != null ? prevDiff.seq1Range.endExclusive + 1 : 0,
        nextDiff != null ? nextDiff.seq1Range.start - 1 : sequence1.length);
    final OffsetRange seq2ValidRange = OffsetRange(
        prevDiff != null ? prevDiff.seq2Range.endExclusive + 1 : 0,
        nextDiff != null ? nextDiff.seq2Range.start - 1 : sequence2.length);

    if (diff.seq1Range.isEmpty) {
      sequenceDiffs[i] = _shiftDiffToBetterPosition(
          diff, sequence1, sequence2, seq1ValidRange, seq2ValidRange);
    } else if (diff.seq2Range.isEmpty) {
      sequenceDiffs[i] = _shiftDiffToBetterPosition(
              diff.swap(), sequence2, sequence1, seq2ValidRange, seq1ValidRange)
          .swap();
    }
  }
  return sequenceDiffs;
}

SequenceDiff _shiftDiffToBetterPosition(SequenceDiff diff, IDiffSequence sequence1,
    IDiffSequence sequence2, OffsetRange seq1ValidRange, OffsetRange seq2ValidRange) {
  const int maxShiftLimit = 100;

  int deltaBefore = 1;
  while (diff.seq1Range.start - deltaBefore >= seq1ValidRange.start &&
      diff.seq2Range.start - deltaBefore >= seq2ValidRange.start &&
      sequence2.isStronglyEqual(diff.seq2Range.start - deltaBefore,
          diff.seq2Range.endExclusive - deltaBefore) &&
      deltaBefore < maxShiftLimit) {
    deltaBefore++;
  }
  deltaBefore--;

  int deltaAfter = 0;
  while (diff.seq1Range.start + deltaAfter < seq1ValidRange.endExclusive &&
      diff.seq2Range.endExclusive + deltaAfter < seq2ValidRange.endExclusive &&
      sequence2.isStronglyEqual(diff.seq2Range.start + deltaAfter,
          diff.seq2Range.endExclusive + deltaAfter) &&
      deltaAfter < maxShiftLimit) {
    deltaAfter++;
  }

  if (deltaBefore == 0 && deltaAfter == 0) return diff;

  int bestDelta = 0;
  int bestScore = -1;
  for (int delta = -deltaBefore; delta <= deltaAfter; delta++) {
    final int seq2OffsetStart = diff.seq2Range.start + delta;
    final int seq2OffsetEndExclusive = diff.seq2Range.endExclusive + delta;
    final int seq1Offset = diff.seq1Range.start + delta;
    final int score = (sequence1.getBoundaryScore(seq1Offset) ?? 0) +
        (sequence2.getBoundaryScore(seq2OffsetStart) ?? 0) +
        (sequence2.getBoundaryScore(seq2OffsetEndExclusive) ?? 0);
    if (score > bestScore) {
      bestScore = score;
      bestDelta = delta;
    }
  }
  return diff.delta(bestDelta);
}

List<SequenceDiff> removeShortMatches(
    IDiffSequence sequence1, IDiffSequence sequence2, List<SequenceDiff> sequenceDiffs) {
  final List<SequenceDiff> result = <SequenceDiff>[];
  for (final SequenceDiff s in sequenceDiffs) {
    if (result.isEmpty) {
      result.add(s);
      continue;
    }
    final SequenceDiff last = result[result.length - 1];
    if (s.seq1Range.start - last.seq1Range.endExclusive <= 2 ||
        s.seq2Range.start - last.seq2Range.endExclusive <= 2) {
      result[result.length - 1] = SequenceDiff(
          last.seq1Range.join(s.seq1Range), last.seq2Range.join(s.seq2Range));
    } else {
      result.add(s);
    }
  }
  return result;
}

List<SequenceDiff> extendDiffsToEntireWordIfAppropriate(
  LinesSliceCharSequence sequence1,
  LinesSliceCharSequence sequence2,
  List<SequenceDiff> sequenceDiffs,
  OffsetRange? Function(LinesSliceCharSequence seq, int idx) findParent, {
  bool force = false,
}) {
  final List<SequenceDiff> equalMappings =
      SequenceDiff.invert(sequenceDiffs, sequence1.length);
  final List<SequenceDiff> additional = <SequenceDiff>[];
  OffsetPair lastPoint = OffsetPair(0, 0);

  void scanWord(OffsetPair pair, SequenceDiff equalMapping) {
    if (pair.offset1 < lastPoint.offset1 || pair.offset2 < lastPoint.offset2) {
      return;
    }
    final OffsetRange? w1 = findParent(sequence1, pair.offset1);
    final OffsetRange? w2 = findParent(sequence2, pair.offset2);
    if (w1 == null || w2 == null) return;
    SequenceDiff w = SequenceDiff(w1, w2);
    final SequenceDiff equalPart = w.intersect(equalMapping)!;

    int equalChars1 = equalPart.seq1Range.length;
    int equalChars2 = equalPart.seq2Range.length;

    while (equalMappings.isNotEmpty) {
      final SequenceDiff next = equalMappings[0];
      final bool intersects = next.seq1Range.intersects(w.seq1Range) ||
          next.seq2Range.intersects(w.seq2Range);
      if (!intersects) break;

      final OffsetRange? v1 = findParent(sequence1, next.seq1Range.start);
      final OffsetRange? v2 = findParent(sequence2, next.seq2Range.start);
      final SequenceDiff v = SequenceDiff(v1!, v2!);
      final SequenceDiff equalPart = v.intersect(next)!;
      equalChars1 += equalPart.seq1Range.length;
      equalChars2 += equalPart.seq2Range.length;
      w = w.join(v);

      if (w.seq1Range.endExclusive >= next.seq1Range.endExclusive) {
        equalMappings.removeAt(0);
      } else {
        break;
      }
    }

    if ((force &&
            equalChars1 + equalChars2 <
                w.seq1Range.length + w.seq2Range.length) ||
        equalChars1 + equalChars2 <
            (w.seq1Range.length + w.seq2Range.length) * 2 / 3) {
      additional.add(w);
    }
    lastPoint = w.getEndExclusives();
  }

  while (equalMappings.isNotEmpty) {
    final SequenceDiff next = equalMappings.removeAt(0);
    if (next.seq1Range.isEmpty) continue;
    scanWord(next.getStarts(), next);
    scanWord(next.getEndExclusives().delta(-1), next);
  }

  return _mergeSequenceDiffs(List<SequenceDiff>.of(sequenceDiffs), additional);
}

List<SequenceDiff> _mergeSequenceDiffs(
    List<SequenceDiff> sequenceDiffs1, List<SequenceDiff> sequenceDiffs2) {
  final List<SequenceDiff> result = <SequenceDiff>[];
  while (sequenceDiffs1.isNotEmpty || sequenceDiffs2.isNotEmpty) {
    final SequenceDiff? sd1 = sequenceDiffs1.isNotEmpty ? sequenceDiffs1[0] : null;
    final SequenceDiff? sd2 = sequenceDiffs2.isNotEmpty ? sequenceDiffs2[0] : null;

    SequenceDiff next;
    if (sd1 != null && (sd2 == null || sd1.seq1Range.start < sd2.seq1Range.start)) {
      next = sequenceDiffs1.removeAt(0);
    } else {
      next = sequenceDiffs2.removeAt(0);
    }

    if (result.isNotEmpty &&
        result[result.length - 1].seq1Range.endExclusive >= next.seq1Range.start) {
      result[result.length - 1] = result[result.length - 1].join(next);
    } else {
      result.add(next);
    }
  }
  return result;
}

List<SequenceDiff> removeVeryShortMatchingLinesBetweenDiffs(
    LineSequence sequence1, LineSequence _sequence2, List<SequenceDiff> sequenceDiffs) {
  List<SequenceDiff> diffs = sequenceDiffs;
  if (diffs.isEmpty) return diffs;

  int counter = 0;
  bool shouldRepeat;
  do {
    shouldRepeat = false;
    final List<SequenceDiff> result = <SequenceDiff>[diffs[0]];

    for (int i = 1; i < diffs.length; i++) {
      final SequenceDiff cur = diffs[i];
      final SequenceDiff lastResult = result[result.length - 1];

      bool shouldJoinDiffs(SequenceDiff before, SequenceDiff after) {
        final OffsetRange unchangedRange =
            OffsetRange(lastResult.seq1Range.endExclusive, cur.seq1Range.start);
        final String unchangedText = sequence1.getText(unchangedRange);
        final String unchangedTextWithoutWs =
            unchangedText.replaceAll(RegExp(r'\s'), '');
        if (unchangedTextWithoutWs.length <= 4 &&
            (before.seq1Range.length + before.seq2Range.length > 5 ||
                after.seq1Range.length + after.seq2Range.length > 5)) {
          return true;
        }
        return false;
      }

      if (shouldJoinDiffs(lastResult, cur)) {
        shouldRepeat = true;
        result[result.length - 1] = result[result.length - 1].join(cur);
      } else {
        result.add(cur);
      }
    }
    diffs = result;
  } while (counter++ < 10 && shouldRepeat);

  return diffs;
}

List<SequenceDiff> removeVeryShortMatchingTextBetweenLongDiffs(LinesSliceCharSequence sequence1,
    LinesSliceCharSequence sequence2, List<SequenceDiff> sequenceDiffs) {
  List<SequenceDiff> diffs = sequenceDiffs;
  if (diffs.isEmpty) return diffs;

  int counter = 0;
  bool shouldRepeat;
  do {
    shouldRepeat = false;
    final List<SequenceDiff> result = <SequenceDiff>[diffs[0]];

    for (int i = 1; i < diffs.length; i++) {
      final SequenceDiff cur = diffs[i];
      final SequenceDiff lastResult = result[result.length - 1];

      bool shouldJoinDiffs(SequenceDiff before, SequenceDiff after) {
        final OffsetRange unchangedRange =
            OffsetRange(lastResult.seq1Range.endExclusive, cur.seq1Range.start);

        final int unchangedLineCount = sequence1.countLinesIn(unchangedRange);
        if (unchangedLineCount > 5 || unchangedRange.length > 500) return false;

        final String unchangedText =
            sequence1.getText(unchangedRange).trim();
        if (unchangedText.length > 20 ||
            unchangedText.split(RegExp(r'\r\n|\r|\n')).length > 1) {
          return false;
        }

        final int beforeLineCount1 = sequence1.countLinesIn(before.seq1Range);
        final int beforeSeq1Length = before.seq1Range.length;
        final int beforeLineCount2 = sequence2.countLinesIn(before.seq2Range);
        final int beforeSeq2Length = before.seq2Range.length;

        final int afterLineCount1 = sequence1.countLinesIn(after.seq1Range);
        final int afterSeq1Length = after.seq1Range.length;
        final int afterLineCount2 = sequence2.countLinesIn(after.seq2Range);
        final int afterSeq2Length = after.seq2Range.length;

        const int max = 2 * 40 + 50;
        double cap(num v) => math.min(v.toDouble(), max.toDouble());

        final double value = math.pow(
                math.pow(cap(beforeLineCount1 * 40 + beforeSeq1Length), 1.5) +
                    math.pow(cap(beforeLineCount2 * 40 + beforeSeq2Length), 1.5),
                1.5) +
            math.pow(
                math.pow(cap(afterLineCount1 * 40 + afterSeq1Length), 1.5) +
                    math.pow(cap(afterLineCount2 * 40 + afterSeq2Length), 1.5),
                1.5);
        if (value > math.pow(math.pow(max, 1.5), 1.5) * 1.3) {
          return true;
        }
        return false;
      }

      if (shouldJoinDiffs(lastResult, cur)) {
        shouldRepeat = true;
        result[result.length - 1] = result[result.length - 1].join(cur);
      } else {
        result.add(cur);
      }
    }
    diffs = result;
  } while (counter++ < 10 && shouldRepeat);

  final List<SequenceDiff> newDiffs = <SequenceDiff>[];

  forEachWithNeighbors<SequenceDiff>(diffs,
      (SequenceDiff? prev, SequenceDiff cur, SequenceDiff? next) {
    SequenceDiff newDiff = cur;

    bool shouldMarkAsChanged(String text) =>
        text.isNotEmpty &&
        text.trim().length <= 3 &&
        cur.seq1Range.length + cur.seq2Range.length > 100;

    final OffsetRange fullRange1 = sequence1.extendToFullLines(cur.seq1Range);
    final String prefix =
        sequence1.getText(OffsetRange(fullRange1.start, cur.seq1Range.start));
    if (shouldMarkAsChanged(prefix)) {
      newDiff = newDiff.deltaStart(-prefix.length);
    }
    final String suffix = sequence1.getText(
        OffsetRange(cur.seq1Range.endExclusive, fullRange1.endExclusive));
    if (shouldMarkAsChanged(suffix)) {
      newDiff = newDiff.deltaEnd(suffix.length);
    }

    final SequenceDiff availableSpace = SequenceDiff.fromOffsetPairs(
      prev != null ? prev.getEndExclusives() : OffsetPair.zero,
      next != null ? next.getStarts() : OffsetPair.max,
    );
    final SequenceDiff result = newDiff.intersect(availableSpace)!;
    if (newDiffs.isNotEmpty &&
        result.getStarts().equalsPair(newDiffs[newDiffs.length - 1].getEndExclusives())) {
      newDiffs[newDiffs.length - 1] = newDiffs[newDiffs.length - 1].join(result);
    } else {
      newDiffs.add(result);
    }
  });

  return newDiffs;
}
