// Port of VSCode `src/vs/editor/common/diff/defaultLinesDiffComputer/algorithms/myersDiffAlgorithm.ts`.
import 'offset_range.dart';
import 'diff_algorithm.dart';

/// O(ND) diff（二次空间最坏情况）。
class MyersDiffAlgorithm implements IDiffAlgorithm {
  @override
  DiffAlgorithmResult compute(IDiffSequence seq1, IDiffSequence seq2,
      [ITimeout? timeoutParam]) {
    final ITimeout timeout = timeoutParam ?? InfiniteTimeout.instance;
    if (seq1.length == 0 || seq2.length == 0) {
      return DiffAlgorithmResult.trivial(seq1, seq2);
    }

    final IDiffSequence seqX = seq1;
    final IDiffSequence seqY = seq2;

    int getXAfterSnake(int x, int y) {
      while (x < seqX.length &&
          y < seqY.length &&
          seqX.getElement(x) == seqY.getElement(y)) {
        x++;
        y++;
      }
      return x;
    }

    int d = 0;
    final Map<int, int> v = <int, int>{};
    int vGet(int k) => v[k] ?? 0;
    v[0] = getXAfterSnake(0, 0);

    final Map<int, SnakePath?> paths = <int, SnakePath?>{};
    paths[0] = vGet(0) == 0 ? null : SnakePath(null, 0, 0, vGet(0));

    int k = 0;

    outer:
    while (true) {
      d++;
      if (!timeout.isValid()) {
        return DiffAlgorithmResult.trivialTimedOut(seqX, seqY);
      }
      final int lowerBound = -_min(d, seqY.length + (d % 2));
      final int upperBound = _min(d, seqX.length + (d % 2));
      for (k = lowerBound; k <= upperBound; k += 2) {
        final int maxXofDLineTop = k == upperBound ? -1 : vGet(k + 1);
        final int maxXofDLineLeft = k == lowerBound ? -1 : vGet(k - 1) + 1;
        final int x = _min(_max(maxXofDLineTop, maxXofDLineLeft), seqX.length);
        final int y = x - k;
        if (x > seqX.length || y > seqY.length) {
          continue;
        }
        final int newMaxX = getXAfterSnake(x, y);
        v[k] = newMaxX;
        final SnakePath? lastPath =
            x == maxXofDLineTop ? paths[k + 1] : paths[k - 1];
        paths[k] =
            newMaxX != x ? SnakePath(lastPath, x, y, newMaxX - x) : lastPath;

        if (vGet(k) == seqX.length && vGet(k) - k == seqY.length) {
          break outer;
        }
      }
    }

    SnakePath? path = paths[k];
    final List<SequenceDiff> result = <SequenceDiff>[];
    int lastAligningPosS1 = seqX.length;
    int lastAligningPosS2 = seqY.length;

    while (true) {
      final int endX = path != null ? path.x + path.length : 0;
      final int endY = path != null ? path.y + path.length : 0;
      if (endX != lastAligningPosS1 || endY != lastAligningPosS2) {
        result.add(SequenceDiff(OffsetRange(endX, lastAligningPosS1),
            OffsetRange(endY, lastAligningPosS2)));
      }
      if (path == null) break;
      lastAligningPosS1 = path.x;
      lastAligningPosS2 = path.y;
      path = path.prev;
    }

    return DiffAlgorithmResult(result.reversed.toList(), false);
  }
}

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

class SnakePath {
  SnakePath(this.prev, this.x, this.y, this.length);

  final SnakePath? prev;
  final int x;
  final int y;
  final int length;
}
