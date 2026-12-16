// Multi-cursor state for the editor controller.
//
// Port of the selection/state half of vscode `common/cursor/cursorCollection.ts`
// and the column memory of `CursorState`. The view layer already knows how to
// paint a list of ranges; this class is the first owner of *multiple* cursors
// and of the rules that keep them sane after edits and merges.
//
// Dart differences:
//  * A cursor is a `Selection` plus its vertical column memory. There is no
//    separate view-selection state yet; the controller converts model ↔ view
//    through the ViewModel when needed.
//  * `cursors[0]` is always the primary cursor, as upstream.
//  * Tracking ranges for undo/redo is handled by the Document; the collection
//    only stores selections and is replaced from the undo event's selection.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/word_character_classifier.dart';
import 'cursor_movement.dart';

/// One cursor: its selection plus the column remembered for vertical motion.
class CursorState {
  CursorState(this.selection, {CursorColumnMemory? columnMemory})
    : columnMemory = columnMemory ?? CursorColumnMemory();

  Selection selection;
  final CursorColumnMemory columnMemory;

  Position get position => selection.getPosition();
  bool get hasSelection => !Selection.selectionsEqual(
    selection,
    Selection.collapsed(selection.getPosition()),
  );
}

/// Owns an ordered, non-empty list of cursors; index 0 is the primary cursor.
class CursorCollection {
  CursorCollection(
    this.document, {
    List<Selection>? selections,
    this.mergeOverlapping = true,
  }) {
    _states = <CursorState>[];
    setSelections(selections ?? const <Selection>[]);
  }

  final Document document;
  final bool mergeOverlapping;

  late List<CursorState> _states;

  /// Creates a collection with one collapsed cursor. The default is (1, 1).
  factory CursorCollection.single(
    Document document, {
    Position position = const Position(1, 1),
    bool mergeOverlapping = true,
  }) => CursorCollection(
    document,
    selections: <Selection>[Selection.collapsed(position)],
    mergeOverlapping: mergeOverlapping,
  );

  int get length => _states.length;
  bool get isEmpty => _states.isEmpty;

  /// All selections, primary first.
  List<Selection> get selections =>
      List<Selection>.unmodifiable(_states.map((CursorState c) => c.selection));

  /// The primary selection (`cursors[0]` upstream).
  Selection get primarySelection => _states.first.selection;

  /// Internal cursor states; not exposed in the public API.
  List<CursorState> get states => List<CursorState>.unmodifiable(_states);

  /// Replaces the whole cursor set. The first selection is the primary one.
  ///
  /// An empty list is normalised to a single cursor at (1, 1); overlapping or
  /// touching cursors are merged according to the `multiCursorMergeOverlapping`
  /// rule (touching merged when one side is collapsed, otherwise only overlaps).
  void setSelections(List<Selection> selections) {
    final List<Selection> next = selections.isEmpty
        ? <Selection>[Selection.collapsed(const Position(1, 1))]
        : List<Selection>.of(selections);
    _states = <CursorState>[
      for (final Selection selection in next) CursorState(_clamp(selection)),
    ];
    _normalize();
  }

  /// Clamps a selection into the current document.
  Selection _clamp(Selection selection) {
    final int lineCount = document.getLineCount();
    Position clamp(Position p) {
      final int line = p.lineNumber.clamp(1, lineCount);
      return Position(line, p.column.clamp(1, document.getLineMaxColumn(line)));
    }

    return Selection(
      clamp(selection.getStartPosition()).lineNumber,
      clamp(selection.getStartPosition()).column,
      clamp(selection.getPosition()).lineNumber,
      clamp(selection.getPosition()).column,
    );
  }

  /// Applies one movement intent to every cursor.
  ///
  /// [extend] keeps each anchor and moves only the active end. Returns whether
  /// any cursor changed. Page movements use [viewportLines]; an argument of 0
  /// behaves like a single-line move, matching `moveCursor`.
  bool moveSelections(
    CursorMove move, {
    bool extend = false,
    int viewportLines = 0,
    String wordSeparators = usualWordSeparators,
    bool wordStartFast = true,
    Position Function(Position position, CursorColumnMemory memory)?
    positionMover,
  }) {
    bool changed = false;
    for (final CursorState cursor in _states) {
      final Position before = cursor.position;
      final Selection old = cursor.selection;
      final bool oldHasSelection =
          old.selectionStartLineNumber != old.positionLineNumber ||
          old.selectionStartColumn != old.positionColumn;
      // Monaco: Left/Right on a non-empty selection collapses to that edge
      // without moving another character. Up/Down (and paging) on a non-empty
      // selection collapse to the selection start/end respectively and then
      // move from there; word moves still start from the active end.
      final bool collapseToHorizontalEdge =
          !extend &&
          oldHasSelection &&
          (move == CursorMove.left || move == CursorMove.right);
      final bool collapseToVerticalEdge =
          !extend &&
          oldHasSelection &&
          (move == CursorMove.up ||
              move == CursorMove.down ||
              move == CursorMove.pageUp ||
              move == CursorMove.pageDown);
      final Position base;
      if (collapseToHorizontalEdge) {
        base = move == CursorMove.left
            ? Position(old.startLineNumber, old.startColumn)
            : Position(old.endLineNumber, old.endColumn);
      } else if (collapseToVerticalEdge) {
        final bool upward = move == CursorMove.up || move == CursorMove.pageUp;
        base = upward
            ? Position(old.startLineNumber, old.startColumn)
            : Position(old.endLineNumber, old.endColumn);
      } else {
        base = before;
      }
      final Position next = collapseToHorizontalEdge
          ? base
          : (positionMover?.call(base, cursor.columnMemory) ??
                moveCursor(
                  document,
                  base,
                  move: move,
                  memory: cursor.columnMemory,
                  viewportLines: viewportLines,
                  wordSeparators: wordSeparators,
                  wordStartFast: wordStartFast,
                ));
      if (collapseToHorizontalEdge || collapseToVerticalEdge) {
        cursor.columnMemory.clear();
      }
      if (!extend && !oldHasSelection && next == before) continue;
      final Selection updated = extend
          ? Selection(
              old.selectionStartLineNumber,
              old.selectionStartColumn,
              next.lineNumber,
              next.column,
            )
          : Selection.collapsed(next);
      if (updated != old) {
        cursor.selection = updated;
        changed = true;
      }
    }
    if (changed) _normalize();
    return changed;
  }

  /// Replaces all cursors with collapsed ones at [positions] (used after a
  /// plain move or a command that inserts new cursors).
  void setCaretPositions(List<Position> positions, {int primaryIndex = 0}) {
    if (positions.isEmpty) return;
    final List<Selection> next = <Selection>[];
    for (int i = 0; i < positions.length; i++) {
      final int source = i == 0
          ? primaryIndex.clamp(0, positions.length - 1)
          : i;
      next.add(Selection.collapsed(positions[source]));
    }
    setSelections(next);
  }

  /// Adds a cursor at [position] (M5 uses this for mouse/keyboard actions).
  void addCursor(Position position) {
    _states.add(CursorState(_clamp(Selection.collapsed(position))));
    _normalize();
  }

  /// Removes every cursor but the primary one.
  void killSecondaryCursors() {
    if (_states.length <= 1) return;
    _states = <CursorState>[_states.first];
  }

  /// Removes the cursor at [index]; the primary cursor cannot be removed.
  void removeCursor(int index) {
    if (index <= 0 || index >= _states.length) return;
    _states.removeAt(index);
  }

  /// Keeps only the last cursor as primary (used by "kill secondary" flows).
  void setPrimaryIndex(int index) {
    if (index <= 0 || index >= _states.length) return;
    final CursorState primary = _states.removeAt(index);
    _states.insert(0, primary);
  }

  /// Clamps all cursors after an external document change.
  void clampToDocument() {
    bool changed = false;
    for (final CursorState cursor in _states) {
      final Selection clamped = _clamp(cursor.selection);
      if (clamped != cursor.selection) {
        cursor.selection = clamped;
        cursor.columnMemory.clear();
        changed = true;
      }
    }
    if (changed) _normalize();
  }

  /// Replaces the cursor set from a model's post-edit / undo selection list.
  void restoreSelections(List<Selection>? selections) {
    if (selections == null || selections.isEmpty) return;
    setSelections(selections);
  }

  /// Merges overlapping cursors. Mirrors `CursorCollection.normalize`:
  /// the primary cursor (index 0) wins over secondary cursors, otherwise the
  /// cursor that came first wins; the winner's selection direction is kept.
  void _normalize() {
    if (!mergeOverlapping || _states.length <= 1) return;
    while (true) {
      final List<int> order = List<int>.generate(_states.length, (int i) => i)
        ..sort((int a, int b) {
          final int startCmp = _comparePositions(
            _normalizedStart(_states[a].selection),
            _normalizedStart(_states[b].selection),
          );
          if (startCmp != 0) return startCmp;
          return _comparePositions(
            _normalizedEnd(_states[a].selection),
            _normalizedEnd(_states[b].selection),
          );
        });
      bool merged = false;
      for (int i = 0; i < order.length - 1; i++) {
        final int currentIndex = order[i];
        final int nextIndex = order[i + 1];
        final Selection current = _states[currentIndex].selection;
        final Selection next = _states[nextIndex].selection;
        if (!_shouldMerge(current, next)) continue;

        // Primary (index 0) wins. Otherwise the earlier cursor wins.
        final int winnerOriginal = currentIndex < nextIndex
            ? currentIndex
            : nextIndex;
        final int looserOriginal = winnerOriginal == currentIndex
            ? nextIndex
            : currentIndex;
        final Selection winner = _states[winnerOriginal].selection;
        final Selection looser = _states[looserOriginal].selection;

        if (looser != winner) {
          final Position start = _minPosition(
            _normalizedStart(current),
            _normalizedStart(next),
          );
          final Position end = _maxPosition(
            _normalizedEnd(current),
            _normalizedEnd(next),
          );
          final bool winnerReversed = winner.isReversed();
          final Selection mergedSelection = winnerReversed
              ? Selection(
                  end.lineNumber,
                  end.column,
                  start.lineNumber,
                  start.column,
                )
              : Selection(
                  start.lineNumber,
                  start.column,
                  end.lineNumber,
                  end.column,
                );
          _states[winnerOriginal].selection = mergedSelection;
          _states[winnerOriginal].columnMemory.clear();
        }
        _states.removeAt(looserOriginal);
        merged = true;
        break;
      }
      if (!merged) break;
    }
  }

  bool _shouldMerge(Selection current, Selection next) {
    final bool currentCollapsed = Selection.selectionsEqual(
      current,
      Selection.collapsed(current.getPosition()),
    );
    final bool nextCollapsed = Selection.selectionsEqual(
      next,
      Selection.collapsed(next.getPosition()),
    );
    final int cmp = _comparePositions(
      _normalizedStart(next),
      _normalizedEnd(current),
    );
    return currentCollapsed || nextCollapsed ? cmp <= 0 : cmp < 0;
  }

  static int _comparePositions(Position a, Position b) {
    final int line = a.lineNumber.compareTo(b.lineNumber);
    if (line != 0) return line;
    return a.column.compareTo(b.column);
  }

  static Position _minPosition(Position a, Position b) =>
      _comparePositions(a, b) <= 0 ? a : b;

  static Position _maxPosition(Position a, Position b) =>
      _comparePositions(a, b) >= 0 ? a : b;

  static Position _normalizedStart(Selection selection) =>
      Position(selection.startLineNumber, selection.startColumn);

  static Position _normalizedEnd(Selection selection) =>
      Position(selection.endLineNumber, selection.endColumn);
}
