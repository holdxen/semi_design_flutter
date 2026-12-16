// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/defaultLinesDiffComputer.ts`.
import 'dart:math' as math;

import 'diff_support.dart';
import 'line_range.dart';
import 'offset_range.dart';
import 'range_mapping.dart';
import 'lines_diff_computer.dart';
import 'diff_algorithm.dart';
import 'dynamic_programming_diffing.dart';
import 'myers_diff_algorithm.dart';
import 'compute_moved_lines.dart';
import 'heuristic_sequence_optimizations.dart';
import 'line_sequence.dart';
import 'lines_slice_char_sequence.dart';
import 'abstract_text.dart';
import '../textbuffer/range.dart';

typedef ComputeDiffResult = ({LinesDiff diff, List<RangeMapping> rawChanges});

/// 现代默认行 diff 计算机（词级细化 + 启发式优化 + move 检测）。
class DefaultLinesDiffComputer implements ILinesDiffComputer {
  /// [timeoutFactory] 仅用于测试替换实际时钟超时（对应上游测试用 sinon stub
  /// `DateTimeout.prototype.isValid` 的做法）；生产代码保持默认即可。
  DefaultLinesDiffComputer({this.timeoutFactory});

  final ITimeout Function(int timeoutMs)? timeoutFactory;

  final DynamicProgrammingDiffing _dynamicProgrammingDiffing =
      DynamicProgrammingDiffing();
  final MyersDiffAlgorithm _myersDiffingAlgorithm = MyersDiffAlgorithm();

  @override
  LinesDiff computeDiff(List<String> originalLines, List<String> modifiedLines,
          ILinesDiffComputerOptions options) =>
      _computeDiff(originalLines, modifiedLines, options);

  /// 同时返回未加权的字符级变化（复用小切片字符 diff）。
  ComputeDiffResult computeDiffWithRawChanges(List<String> originalLines,
      List<String> modifiedLines, ILinesDiffComputerOptions options) {
    final List<RangeMapping> rawChanges = <RangeMapping>[];
    final LinesDiff diff =
        _computeDiff(originalLines, modifiedLines, options, rawChanges);
    return (diff: diff, rawChanges: rawChanges);
  }

  LinesDiff _computeDiff(List<String> originalLines, List<String> modifiedLines,
      ILinesDiffComputerOptions options, [List<RangeMapping>? rawChanges]) {
    if (originalLines.length <= 1 &&
        equalsList<String>(originalLines, modifiedLines, (String a, String b) => a == b)) {
      return const LinesDiff(<DetailedLineRangeMapping>[], <MovedText>[], false);
    }

    if ((originalLines.length == 1 && originalLines[0].isEmpty) ||
        (modifiedLines.length == 1 && modifiedLines[0].isEmpty)) {
      final RangeMapping rangeMapping = RangeMapping(
        Range(1, 1, originalLines.length,
            originalLines[originalLines.length - 1].length + 1),
        Range(1, 1, modifiedLines.length,
            modifiedLines[modifiedLines.length - 1].length + 1),
      );
      rawChanges?.add(rangeMapping);
      return LinesDiff(<DetailedLineRangeMapping>[
        DetailedLineRangeMapping(
          LineRange(1, originalLines.length + 1),
          LineRange(1, modifiedLines.length + 1),
          <RangeMapping>[rangeMapping],
        )
      ], <MovedText>[], false);
    }

    final ITimeout timeout = options.maxComputationTimeMs == 0
        ? InfiniteTimeout.instance
        : (timeoutFactory?.call(options.maxComputationTimeMs) ??
            DateTimeout(options.maxComputationTimeMs));
    final bool considerWhitespaceChanges = !options.ignoreTrimWhitespace;

    final Map<String, int> perfectHashes = <String, int>{};
    int getOrCreateHash(String text) {
      int? hash = perfectHashes[text];
      if (hash == null) {
        hash = perfectHashes.length;
        perfectHashes[text] = hash;
      }
      return hash;
    }

    final List<int> originalLinesHashes =
        originalLines.map((String l) => getOrCreateHash(l.trim())).toList();
    final List<int> modifiedLinesHashes =
        modifiedLines.map((String l) => getOrCreateHash(l.trim())).toList();

    final LineSequence sequence1 =
        LineSequence(originalLinesHashes, originalLines);
    final LineSequence sequence2 =
        LineSequence(modifiedLinesHashes, modifiedLines);

    final DiffAlgorithmResult lineAlignmentResult = () {
      if (sequence1.length + sequence2.length < 1700) {
        return _dynamicProgrammingDiffing.compute(
          sequence1,
          sequence2,
          timeout,
          (int offset1, int offset2) => originalLines[offset1] ==
                  modifiedLines[offset2]
              ? modifiedLines[offset2].isEmpty
                  ? 0.1
                  : 1 + _log(1 + modifiedLines[offset2].length)
              : 0.99,
        );
      }
      return _myersDiffingAlgorithm.compute(sequence1, sequence2, timeout);
    }();

    List<SequenceDiff> lineAlignments = lineAlignmentResult.diffs;
    bool hitTimeout = lineAlignmentResult.hitTimeout;
    lineAlignments = optimizeSequenceDiffs(sequence1, sequence2, lineAlignments);
    lineAlignments = removeVeryShortMatchingLinesBetweenDiffs(
        sequence1, sequence2, lineAlignments);

    final List<RangeMapping> alignments = <RangeMapping>[];

    int seq1LastStart = 0;
    int seq2LastStart = 0;

    void scanForWhitespaceChanges(int equalLinesCount) {
      if (!considerWhitespaceChanges) return;
      for (int i = 0; i < equalLinesCount; i++) {
        final int seq1Offset = seq1LastStart + i;
        final int seq2Offset = seq2LastStart + i;
        if (originalLines[seq1Offset] != modifiedLines[seq2Offset]) {
          final _RefineResult characterDiffs = _refineDiff(
            originalLines,
            modifiedLines,
            SequenceDiff(OffsetRange(seq1Offset, seq1Offset + 1),
                OffsetRange(seq2Offset, seq2Offset + 1)),
            timeout,
            considerWhitespaceChanges,
            options,
            rawChanges,
          );
          alignments.addAll(characterDiffs.mappings);
          if (characterDiffs.hitTimeout) hitTimeout = true;
        }
      }
    }

    for (final SequenceDiff diff in lineAlignments) {
      assertFn(() =>
          diff.seq1Range.start - seq1LastStart ==
          diff.seq2Range.start - seq2LastStart);

      final int equalLinesCount = diff.seq1Range.start - seq1LastStart;
      scanForWhitespaceChanges(equalLinesCount);

      seq1LastStart = diff.seq1Range.endExclusive;
      seq2LastStart = diff.seq2Range.endExclusive;

      final _RefineResult characterDiffs = _refineDiff(originalLines,
          modifiedLines, diff, timeout, considerWhitespaceChanges, options, rawChanges);
      if (characterDiffs.hitTimeout) hitTimeout = true;
      alignments.addAll(characterDiffs.mappings);
    }

    scanForWhitespaceChanges(originalLines.length - seq1LastStart);

    final ArrayText original = ArrayText(originalLines);
    final ArrayText modified = ArrayText(modifiedLines);

    final List<DetailedLineRangeMapping> changes =
        lineRangeMappingFromRangeMappings(alignments, original, modified);

    List<MovedText> moves = <MovedText>[];
    if (options.computeMoves) {
      moves = _computeMoves(changes, originalLines, modifiedLines,
          originalLinesHashes, modifiedLinesHashes, timeout,
          considerWhitespaceChanges, options);
    }

    return LinesDiff(changes, moves, hitTimeout);
  }

  List<MovedText> _computeMoves(
    List<DetailedLineRangeMapping> changes,
    List<String> originalLines,
    List<String> modifiedLines,
    List<int> hashedOriginalLines,
    List<int> hashedModifiedLines,
    ITimeout timeout,
    bool considerWhitespaceChanges,
    ILinesDiffComputerOptions options,
  ) {
    final List<LineRangeMapping> moves = computeMovedLines(changes,
        originalLines, modifiedLines, hashedOriginalLines, hashedModifiedLines, timeout);
    return moves.map((LineRangeMapping m) {
      final _RefineResult moveChanges = _refineDiff(
        originalLines,
        modifiedLines,
        SequenceDiff(m.original.toOffsetRange(), m.modified.toOffsetRange()),
        timeout,
        considerWhitespaceChanges,
        options,
      );
      final List<DetailedLineRangeMapping> mappings =
          lineRangeMappingFromRangeMappings(moveChanges.mappings,
              ArrayText(originalLines), ArrayText(modifiedLines),
              dontAssertStartLine: true);
      return MovedText(m, mappings);
    }).toList();
  }

  _RefineResult _refineDiff(
    List<String> originalLines,
    List<String> modifiedLines,
    SequenceDiff diff,
    ITimeout timeout,
    bool considerWhitespaceChanges,
    ILinesDiffComputerOptions options, [
    List<RangeMapping>? rawChanges,
  ]) {
    final LineRangeMapping lineRangeMapping = _toLineRangeMapping(diff);
    final RangeMapping rangeMapping =
        lineRangeMapping.toRangeMapping2(originalLines, modifiedLines);

    final LinesSliceCharSequence slice1 = LinesSliceCharSequence(
        originalLines, rangeMapping.originalRange, considerWhitespaceChanges);
    final LinesSliceCharSequence slice2 = LinesSliceCharSequence(
        modifiedLines, rangeMapping.modifiedRange, considerWhitespaceChanges);

    final bool useDynamicProgramming = slice1.length + slice2.length < 500;
    final DiffAlgorithmResult diffResult = useDynamicProgramming
        ? _dynamicProgrammingDiffing.compute(slice1, slice2, timeout)
        : _myersDiffingAlgorithm.compute(slice1, slice2, timeout);

    bool hitTimeout = diffResult.hitTimeout;
    if (rawChanges != null) {
      final DiffAlgorithmResult rawResult =
          useDynamicProgramming && !hitTimeout
              ? _myersDiffingAlgorithm.compute(slice1, slice2, timeout)
              : diffResult;
      hitTimeout = hitTimeout || rawResult.hitTimeout;
      for (final SequenceDiff change in rawResult.diffs) {
        rawChanges.add(RangeMapping(
            slice1.translateRange(change.seq1Range),
            slice2.translateRange(change.seq2Range)));
      }
    }

    List<SequenceDiff> diffs = diffResult.diffs;
    diffs = optimizeSequenceDiffs(slice1, slice2, diffs);
    diffs = extendDiffsToEntireWordIfAppropriate(
        slice1, slice2, diffs,
        (LinesSliceCharSequence seq, int idx) => seq.findWordContaining(idx));
    if (options.extendToSubwords) {
      diffs = extendDiffsToEntireWordIfAppropriate(
          slice1, slice2, diffs,
          (LinesSliceCharSequence seq, int idx) => seq.findSubWordContaining(idx),
          force: true);
    }
    diffs = removeShortMatches(slice1, slice2, diffs);
    diffs = removeVeryShortMatchingTextBetweenLongDiffs(slice1, slice2, diffs);

    final List<RangeMapping> result = diffs
        .map((SequenceDiff d) => RangeMapping(
            slice1.translateRange(d.seq1Range), slice2.translateRange(d.seq2Range)))
        .toList();

    return _RefineResult(result, hitTimeout);
  }
}

class _RefineResult {
  _RefineResult(this.mappings, this.hitTimeout);
  final List<RangeMapping> mappings;
  final bool hitTimeout;
}

LineRangeMapping _toLineRangeMapping(SequenceDiff sequenceDiff) {
  return LineRangeMapping(
    LineRange(sequenceDiff.seq1Range.start + 1,
        sequenceDiff.seq1Range.endExclusive + 1),
    LineRange(sequenceDiff.seq2Range.start + 1,
        sequenceDiff.seq2Range.endExclusive + 1),
  );
}

double _log(num x) => math.log(x.toDouble());
