// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorCollection.ts @bfbf12b
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/arrays.dart' show compareBy;
import '../../../base/common/arrays_find.dart' show findFirstMin, findLastMax;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show ISelection, Selection;
import '../cursor_common.dart'
    show CursorState, PartialCursorState, SingleCursorState;
import './cursor_context.dart' show CursorContext;
import './one_cursor.dart' show Cursor;

class _SortedCursor {
  _SortedCursor(this.index, this.selection);
  int index;
  Selection selection;
}

/// 1:1: `export class CursorCollection`
class CursorCollection {
  CursorCollection(this.context)
      : cursors = <Cursor>[Cursor(context)],
        lastAddedCursorIndex = 0;

  CursorContext context;
  List<Cursor> cursors;
  int lastAddedCursorIndex;

  void dispose() {
    for (final Cursor cursor in cursors) {
      cursor.dispose(context);
    }
  }

  void startTrackingSelections() {
    for (final Cursor cursor in cursors) {
      cursor.startTrackingSelection(context);
    }
  }

  void stopTrackingSelections() {
    for (final Cursor cursor in cursors) {
      cursor.stopTrackingSelection(context);
    }
  }

  void updateContext(CursorContext context) => this.context = context;

  void ensureValidState() {
    for (final Cursor cursor in cursors) {
      cursor.ensureValidState(context);
    }
  }

  List<Selection> readSelectionFromMarkers() => cursors
      .map((Cursor c) => c.readSelectionFromMarkers(context))
      .toList();

  List<CursorState> getAll() =>
      cursors.map((Cursor c) => c.asCursorState()).toList();

  List<Position> getViewPositions() =>
      cursors.map((Cursor c) => c.viewState.position).toList();

  Position getTopMostViewPosition() => findFirstMin<Cursor>(
        cursors,
        compareBy<Cursor, Position>(
            (Cursor c) => c.viewState.position, Position.compare),
      )!.viewState.position;

  Position getBottomMostViewPosition() => findLastMax<Cursor>(
        cursors,
        compareBy<Cursor, Position>(
            (Cursor c) => c.viewState.position, Position.compare),
      )!.viewState.position;

  List<Selection> getSelections() =>
      cursors.map((Cursor c) => c.modelState.selection).toList();

  List<Selection> getViewSelections() =>
      cursors.map((Cursor c) => c.viewState.selection).toList();

  void setSelections(List<ISelection> selections) =>
      setStates(CursorState.fromModelSelections(selections));

  CursorState getPrimaryCursor() => cursors[0].asCursorState();

  void setStates(List<PartialCursorState>? states) {
    if (states == null) return;
    final PartialModelState s0 = _asParts(states[0]);
    cursors[0].setState(context, s0.modelState, s0.viewState);
    _setSecondaryStates(states.sublist(1));
  }

  /// Adapter to read `.modelState`/`.viewState` off the partial union.
  PartialModelState _asParts(PartialCursorState state) {
    final dynamic d = state;
    return PartialModelState(d.modelState as SingleCursorState?,
        d.viewState as SingleCursorState?);
  }

  void _setSecondaryStates(List<PartialCursorState> secondaryStates) {
    final int secondaryCursorsLength = cursors.length - 1;
    final int secondaryStatesLength = secondaryStates.length;

    if (secondaryCursorsLength < secondaryStatesLength) {
      final int createCnt = secondaryStatesLength - secondaryCursorsLength;
      for (int i = 0; i < createCnt; i++) {
        _addSecondaryCursor();
      }
    } else if (secondaryCursorsLength > secondaryStatesLength) {
      final int removeCnt = secondaryCursorsLength - secondaryStatesLength;
      for (int i = 0; i < removeCnt; i++) {
        _removeSecondaryCursor(cursors.length - 2);
      }
    }

    for (int i = 0; i < secondaryStatesLength; i++) {
      final PartialModelState p = _asParts(secondaryStates[i]);
      cursors[i + 1].setState(context, p.modelState, p.viewState);
    }
  }

  void killSecondaryCursors() => _setSecondaryStates(<PartialCursorState>[]);

  void _addSecondaryCursor() {
    cursors.add(Cursor(context));
    lastAddedCursorIndex = cursors.length - 1;
  }

  int getLastAddedCursorIndex() {
    if (cursors.length == 1 || lastAddedCursorIndex == 0) return 0;
    return lastAddedCursorIndex;
  }

  void _removeSecondaryCursor(int removeIndex) {
    if (lastAddedCursorIndex >= removeIndex + 1) {
      lastAddedCursorIndex--;
    }
    cursors[removeIndex + 1].dispose(context);
    cursors.removeAt(removeIndex + 1);
  }

  void normalize() {
    if (cursors.length == 1) return;
    final List<Cursor> cursorsCopy = List<Cursor>.from(cursors);

    final List<_SortedCursor> sortedCursors = <_SortedCursor>[];
    for (int i = 0; i < cursorsCopy.length; i++) {
      sortedCursors.add(_SortedCursor(i, cursorsCopy[i].modelState.selection));
    }
    sortedCursors.sort(compareBy<_SortedCursor, Selection>(
        (c) => c.selection, Range.compareRangesUsingStarts));

    for (int sortedCursorIndex = 0;
        sortedCursorIndex < sortedCursors.length - 1;
        sortedCursorIndex++) {
      final _SortedCursor current = sortedCursors[sortedCursorIndex];
      final _SortedCursor next = sortedCursors[sortedCursorIndex + 1];
      final Selection currentSelection = current.selection;
      final Selection nextSelection = next.selection;

      if (!(context.cursorConfig as dynamic).multiCursorMergeOverlapping as bool) {
        continue;
      }

      late final bool shouldMergeCursors;
      if (nextSelection.isEmpty() || currentSelection.isEmpty()) {
        shouldMergeCursors = nextSelection
            .getStartPosition()
            .isBeforeOrEqual(currentSelection.getEndPosition());
      } else {
        shouldMergeCursors = nextSelection
            .getStartPosition()
            .isBefore(currentSelection.getEndPosition());
      }

      if (shouldMergeCursors) {
        final int winnerSortedCursorIndex = current.index < next.index
            ? sortedCursorIndex
            : sortedCursorIndex + 1;
        final int looserSortedCursorIndex = current.index < next.index
            ? sortedCursorIndex + 1
            : sortedCursorIndex;

        final int looserIndex = sortedCursors[looserSortedCursorIndex].index;
        final int winnerIndex = sortedCursors[winnerSortedCursorIndex].index;
        final Selection looserSelection =
            sortedCursors[looserSortedCursorIndex].selection;
        final Selection winnerSelection =
            sortedCursors[winnerSortedCursorIndex].selection;

        if (!looserSelection.equalsSelection(winnerSelection)) {
          final Range resultingRange = looserSelection.plusRange(winnerSelection);
          final bool looserSelectionIsLTR =
              looserSelection.selectionStartLineNumber ==
                      looserSelection.startLineNumber &&
                  looserSelection.selectionStartColumn ==
                      looserSelection.startColumn;
          final bool winnerSelectionIsLTR =
              winnerSelection.selectionStartLineNumber ==
                      winnerSelection.startLineNumber &&
                  winnerSelection.selectionStartColumn ==
                      winnerSelection.startColumn;

          late final bool resultingSelectionIsLTR;
          if (looserIndex == lastAddedCursorIndex) {
            resultingSelectionIsLTR = looserSelectionIsLTR;
            lastAddedCursorIndex = winnerIndex;
          } else {
            resultingSelectionIsLTR = winnerSelectionIsLTR;
          }

          late final Selection resultingSelection;
          if (resultingSelectionIsLTR) {
            resultingSelection = Selection(
                resultingRange.startLineNumber,
                resultingRange.startColumn,
                resultingRange.endLineNumber,
                resultingRange.endColumn);
          } else {
            resultingSelection = Selection(
                resultingRange.endLineNumber,
                resultingRange.endColumn,
                resultingRange.startLineNumber,
                resultingRange.startColumn);
          }

          sortedCursors[winnerSortedCursorIndex].selection = resultingSelection;
          final PartialModelState resultingState = _asParts(
              CursorState.fromModelSelection(resultingSelection));
          cursorsCopy[winnerIndex]
              .setState(context, resultingState.modelState, resultingState.viewState);
        }

        for (final _SortedCursor sortedCursor in sortedCursors) {
          if (sortedCursor.index > looserIndex) {
            sortedCursor.index--;
          }
        }

        cursorsCopy.removeAt(looserIndex);
        sortedCursors.removeAt(looserSortedCursorIndex);
        _removeSecondaryCursor(looserIndex - 1);
        sortedCursorIndex--;
      }
    }
    cursors = cursorsCopy;
  }
}

/// Carrier for the two nullable states of a partial cursor state.
class PartialModelState {
  PartialModelState(this.modelState, this.viewState);
  final SingleCursorState? modelState;
  final SingleCursorState? viewState;
}
