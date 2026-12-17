// Multi-cursor bookkeeping for the `linesOperations` commands.
//
// Two pieces are ported from Upstream:
//
//  * `CommandExecutor._getLoserCursorMap`
//    (`src/vs/editor/common/cursor/cursor.ts`): edit operations produced by
//    different cursors must not overlap; when they do, the cursor with the
//    larger index loses all of its operations and its selection is dropped.
//  * `IntervalTree` tracked-range movement (`nodeAcceptEdit`,
//    `src/vs/editor/common/model/intervalTree.ts`) with the stickiness chosen
//    by `CommandExecutor._getEditOperationsFromCommand.trackSelection`:
//      - non-empty selection: `NeverGrowsWhenTypingAtEdges`
//      - empty selection at the line's max column:
//        `GrowsOnlyWhenTypingBefore`
//      - any other empty selection: `GrowsOnlyWhenTypingAfter`
//
// Keeping these exact matters for `moveLines`/`sortLines` with adjacent or
// overlapping selections and for cursors sitting on an edit boundary.

/// One logical single-cursor edit operation, expressed with pre-edit UTF-16
/// offsets. Point insertions have `start == end`.
class LinesOperationOp {
  const LinesOperationOp(this.major, this.start, this.end);

  final int major;
  final int start;
  final int end;
}

class _IndexedOp {
  const _IndexedOp(this.index, this.op);

  final int index;
  final LinesOperationOp op;
}

/// Port of `CommandExecutor._getLoserCursorMap`.
///
/// Returns the cursor indices whose operations must be dropped. Mirrors the
/// upstream algorithm exactly, including the stable tie-break on the original
/// operation order when two operations end at the same offset.
Set<int> computeLoserCursors(List<LinesOperationOp> operations) {
  final List<_IndexedOp> ops = <_IndexedOp>[
    for (int i = 0; i < operations.length; i++) _IndexedOp(i, operations[i]),
  ];
  ops.sort((_IndexedOp a, _IndexedOp b) {
    // Operations with the last end first (upstream sorts by
    // `Range.compareRangesUsingEnds` descending).
    final int byEnd = b.op.end.compareTo(a.op.end);
    if (byEnd != 0) return byEnd;
    return a.index.compareTo(b.index);
  });

  final Set<int> losers = <int>{};
  for (int i = 1; i < ops.length; i++) {
    final LinesOperationOp previousOp = ops[i - 1].op;
    final LinesOperationOp currentOp = ops[i].op;
    if (previousOp.start < currentOp.end) {
      final int loserMajor =
          previousOp.major > currentOp.major ? previousOp.major : currentOp.major;
      losers.add(loserMajor);
      for (int j = 0; j < ops.length; j++) {
        if (ops[j].op.major == loserMajor) {
          ops.removeAt(j);
          if (j < i) i--;
          j--;
        }
      }
      if (i > 0) i--;
    }
  }
  return losers;
}

enum _MarkerMoveSemantics { defined, forceMove, forceStay }

bool _adjustMarkerBeforeColumn(
  int markerOffset,
  bool stickToPreviousCharacter,
  int checkOffset,
  _MarkerMoveSemantics moveSemantics,
) {
  if (markerOffset < checkOffset) return true;
  if (markerOffset > checkOffset) return false;
  if (moveSemantics == _MarkerMoveSemantics.forceMove) return false;
  if (moveSemantics == _MarkerMoveSemantics.forceStay) return true;
  return stickToPreviousCharacter;
}

/// Port of the marker-moving half of `nodeAcceptEdit`.
///
/// A selection's start marker corresponds to the tracked range's `start`, and
/// its end marker to `end`. Only the first three adjustment steps and the
/// final delta are relevant here: the move-lines/sort-lines commands never
/// set `collapseOnReplaceEdit`.
class TrackedRange {
  TrackedRange({
    required this.start,
    required this.end,
    required bool startStickToPreviousCharacter,
    required bool endStickToPreviousCharacter,
  })  : _startStick = startStickToPreviousCharacter,
        _endStick = endStickToPreviousCharacter;

  /// Upstream `trackSelection` stickiness for a non-empty selection:
  /// `TrackedRangeStickiness.NeverGrowsWhenTypingAtEdges`.
  factory TrackedRange.forSelection({
    required int start,
    required int end,
    required bool empty,
    required bool atLineMaxColumn,
  }) {
    if (!empty) {
      return TrackedRange(
        start: start,
        end: end,
        startStickToPreviousCharacter: false,
        endStickToPreviousCharacter: true,
      );
    }
    if (atLineMaxColumn) {
      // GrowsOnlyWhenTypingBefore: both markers stick to the previous char.
      return TrackedRange(
        start: start,
        end: end,
        startStickToPreviousCharacter: true,
        endStickToPreviousCharacter: true,
      );
    }
    // GrowsOnlyWhenTypingAfter: neither marker sticks.
    return TrackedRange(
      start: start,
      end: end,
      startStickToPreviousCharacter: false,
      endStickToPreviousCharacter: false,
    );
  }

  int start;
  int end;
  final bool _startStick;
  final bool _endStick;

  void acceptEdit({
    required int editStart,
    required int editEnd,
    required int textLength,
  }) {
    final int deletingCnt = editEnd - editStart;
    final int insertingCnt = textLength;
    final int commonLength =
        deletingCnt < insertingCnt ? deletingCnt : insertingCnt;

    final int nodeStart = start;
    final int nodeEnd = end;
    bool startDone = false;
    bool endDone = false;

    // Step 1: adjust at the edit start.
    {
      final _MarkerMoveSemantics moveSemantics = deletingCnt > 0
          ? _MarkerMoveSemantics.forceStay
          : _MarkerMoveSemantics.defined;
      if (_adjustMarkerBeforeColumn(
        nodeStart,
        _startStick,
        editStart,
        moveSemantics,
      )) {
        startDone = true;
      }
      if (_adjustMarkerBeforeColumn(
        nodeEnd,
        _endStick,
        editStart,
        moveSemantics,
      )) {
        endDone = true;
      }
    }

    // Step 2: adjust within the common prefix of deletion and insertion.
    if (commonLength > 0) {
      final _MarkerMoveSemantics moveSemantics =
          deletingCnt > insertingCnt
              ? _MarkerMoveSemantics.forceStay
              : _MarkerMoveSemantics.defined;
      if (!startDone &&
          _adjustMarkerBeforeColumn(
            nodeStart,
            _startStick,
            editStart + commonLength,
            moveSemantics,
          )) {
        startDone = true;
      }
      if (!endDone &&
          _adjustMarkerBeforeColumn(
            nodeEnd,
            _endStick,
            editStart + commonLength,
            moveSemantics,
          )) {
        endDone = true;
      }
    }

    // Step 3: markers before the edit end land on the end of the inserted
    // text; markers after it fall through to the final delta.
    {
      if (!startDone &&
          _adjustMarkerBeforeColumn(
            nodeStart,
            _startStick,
            editEnd,
            _MarkerMoveSemantics.defined,
          )) {
        start = editStart + insertingCnt;
        startDone = true;
      }
      if (!endDone &&
          _adjustMarkerBeforeColumn(
            nodeEnd,
            _endStick,
            editEnd,
            _MarkerMoveSemantics.defined,
          )) {
        end = editStart + insertingCnt;
        endDone = true;
      }
    }

    final int delta = insertingCnt - deletingCnt;
    if (!startDone) {
      final int candidate = nodeStart + delta;
      start = candidate < 0 ? 0 : candidate;
    }
    if (!endDone) {
      final int candidate = nodeEnd + delta;
      end = candidate < 0 ? 0 : candidate;
    }
    if (start > end) end = start;
  }
}
