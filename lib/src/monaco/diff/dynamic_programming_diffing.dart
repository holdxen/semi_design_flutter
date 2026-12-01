// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/dynamicProgrammingDiffing.ts`.
import 'diff_support.dart';
import 'offset_range.dart';
import 'diff_algorithm.dart';

/// O(MN) 的动态规划 diff，支持自定义相似度分数。
class DynamicProgrammingDiffing implements IDiffAlgorithm {
  @override
  DiffAlgorithmResult compute(IDiffSequence sequence1, IDiffSequence sequence2,
      [ITimeout? timeoutParam,
      double Function(int offset1, int offset2)? equalityScore]) {
    final ITimeout timeout = timeoutParam ?? InfiniteTimeout.instance;
    if (sequence1.length == 0 || sequence2.length == 0) {
      return DiffAlgorithmResult.trivial(sequence1, sequence2);
    }

    final Array2D<double> lcsLengths =
        Array2D<double>(sequence1.length, sequence2.length);
    final Array2D<int> directions =
        Array2D<int>(sequence1.length, sequence2.length);
    final Array2D<double> lengths =
        Array2D<double>(sequence1.length, sequence2.length);

    // ==== Initializing lcsLengths ====
    for (int s1 = 0; s1 < sequence1.length; s1++) {
      for (int s2 = 0; s2 < sequence2.length; s2++) {
        if (!timeout.isValid()) {
          return DiffAlgorithmResult.trivialTimedOut(sequence1, sequence2);
        }

        final double horizontalLen = s1 == 0 ? 0 : lcsLengths.get(s1 - 1, s2);
        final double verticalLen = s2 == 0 ? 0 : lcsLengths.get(s1, s2 - 1);

        double extendedSeqScore;
        if (sequence1.getElement(s1) == sequence2.getElement(s2)) {
          if (s1 == 0 || s2 == 0) {
            extendedSeqScore = 0;
          } else {
            extendedSeqScore = lcsLengths.get(s1 - 1, s2 - 1);
          }
          if (s1 > 0 && s2 > 0 && directions.get(s1 - 1, s2 - 1) == 3) {
            extendedSeqScore += lengths.get(s1 - 1, s2 - 1);
          }
          extendedSeqScore +=
              (equalityScore != null ? equalityScore(s1, s2) : 1);
        } else {
          extendedSeqScore = -1;
        }

        final double newValue = _max3(horizontalLen, verticalLen, extendedSeqScore);

        if (newValue == extendedSeqScore) {
          final double prevLen = s1 > 0 && s2 > 0 ? lengths.get(s1 - 1, s2 - 1) : 0;
          lengths.set(s1, s2, prevLen + 1);
          directions.set(s1, s2, 3);
        } else if (newValue == horizontalLen) {
          lengths.set(s1, s2, 0);
          directions.set(s1, s2, 1);
        } else if (newValue == verticalLen) {
          lengths.set(s1, s2, 0);
          directions.set(s1, s2, 2);
        }

        lcsLengths.set(s1, s2, newValue);
      }
    }

    // ==== Backtracking ====
    final List<SequenceDiff> result = <SequenceDiff>[];
    int lastAligningPosS1 = sequence1.length;
    int lastAligningPosS2 = sequence2.length;

    void reportDecreasingAligningPositions(int s1, int s2) {
      if (s1 + 1 != lastAligningPosS1 || s2 + 1 != lastAligningPosS2) {
        result.add(SequenceDiff(
            OffsetRange(s1 + 1, lastAligningPosS1),
            OffsetRange(s2 + 1, lastAligningPosS2)));
      }
      lastAligningPosS1 = s1;
      lastAligningPosS2 = s2;
    }

    int s1 = sequence1.length - 1;
    int s2 = sequence2.length - 1;
    while (s1 >= 0 && s2 >= 0) {
      if (directions.get(s1, s2) == 3) {
        reportDecreasingAligningPositions(s1, s2);
        s1--;
        s2--;
      } else {
        if (directions.get(s1, s2) == 1) {
          s1--;
        } else {
          s2--;
        }
      }
    }
    reportDecreasingAligningPositions(-1, -1);
    return DiffAlgorithmResult(result.reversed.toList(), false);
  }
}

double _max3(double a, double b, double c) {
  final double m = a > b ? a : b;
  return m > c ? m : c;
}
