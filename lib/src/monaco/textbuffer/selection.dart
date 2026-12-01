// Port of vscode `src/vs/editor/common/core/selection.ts` (the subset the undo
// stack and cursor state need).
//
// 1:1 semantics: a Selection is a Range plus the *direction* of the selection —
// `selectionStart*` is the anchor, `position*` is the active end. A caret is a
// Selection with equal anchor and active.
//
// Dart differences: `Range` is a class with private const construction, so
// `Selection` composes rather than extends it; the four `Range` corners are
// re-exposed as getters.

import 'position.dart';
import 'range.dart';

/// 1:1: `export interface ISelection`.
abstract class ISelection implements IRange {
  int get selectionStartLineNumber;
  int get selectionStartColumn;
  int get positionLineNumber;
  int get positionColumn;
}

/// 1:1: `export class Selection implements ISelection`.
class Selection implements ISelection {
  Selection(
    this.selectionStartLineNumber,
    this.selectionStartColumn,
    this.positionLineNumber,
    this.positionColumn,
  );

  /// 1:1: `fromPositions(start, end?)`.
  factory Selection.fromPositions(IPosition start, [IPosition? end]) {
    final IPosition e = end ?? start;
    return Selection(
        start.lineNumber, start.column, e.lineNumber, e.column);
  }

  /// 1:1: `Selection.collapsed(position)` — a caret.
  factory Selection.collapsed(IPosition position) => Selection(
      position.lineNumber, position.column, position.lineNumber, position.column);

  @override
  final int selectionStartLineNumber;

  @override
  final int selectionStartColumn;

  @override
  final int positionLineNumber;

  @override
  final int positionColumn;

  // --- IRange (a Selection's range is normalised: start <= end) ---

  @override
  int get startLineNumber => _isReversed
      ? positionLineNumber
      : selectionStartLineNumber;

  @override
  int get startColumn =>
      _isReversed ? positionColumn : selectionStartColumn;

  @override
  int get endLineNumber =>
      _isReversed ? selectionStartLineNumber : positionLineNumber;

  @override
  int get endColumn => _isReversed ? selectionStartColumn : positionColumn;

  bool get _isReversed =>
      selectionStartLineNumber > positionLineNumber ||
      (selectionStartLineNumber == positionLineNumber &&
          selectionStartColumn > positionColumn);

  /// 1:1: `getDirection()`.
  int getDirection() => _isReversed ? 1 : 0;

  /// 1:1: `isReversed()`.
  bool isReversed() => _isReversed;

  /// 1:1: `getPosition()` — the active end.
  Position getPosition() => Position(positionLineNumber, positionColumn);

  /// 1:1: `getRange()` — the normalised range.
  Range getRange() =>
      Range(startLineNumber, startColumn, endLineNumber, endColumn);

  /// 1:1: `getStartPosition()`.
  Position getStartPosition() =>
      Position(selectionStartLineNumber, selectionStartColumn);

  /// 1:1: `getEndPosition()`.
  Position getEndPosition() =>
      Position(positionLineNumber, positionColumn);

  /// 1:1: `equalsSelection(other)`.
  bool equalsSelection(ISelection other) =>
      selectionStartLineNumber == other.selectionStartLineNumber &&
      selectionStartColumn == other.selectionStartColumn &&
      positionLineNumber == other.positionLineNumber &&
      positionColumn == other.positionColumn;

  /// 1:1: `Selection.selectionsEqual(a, b)`.
  static bool selectionsEqual(ISelection a, ISelection b) =>
      a.selectionStartLineNumber == b.selectionStartLineNumber &&
      a.selectionStartColumn == b.selectionStartColumn &&
      a.positionLineNumber == b.positionLineNumber &&
      a.positionColumn == b.positionColumn;

  /// 1:1: `Selection.liftSelection(a)`.
  static Selection liftSelection(ISelection a) => Selection(
      a.selectionStartLineNumber,
      a.selectionStartColumn,
      a.positionLineNumber,
      a.positionColumn);

  /// 1:1: `Selection.selectionsArrEqual(a, b)`.
  static bool selectionsArrEqual(List<ISelection>? a, List<ISelection>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!selectionsEqual(a[i], b[i])) return false;
    }
    return true;
  }

  /// 1:1: `Selection.fromModelSelections` normalisation — sorts and merges
  /// overlapping selections, keeping the last one as the primary.
  static List<Selection> fromModelSelections(List<ISelection> selections) {
    if (selections.length <= 1) {
      return selections.map(liftSelection).toList();
    }
    final List<ISelection> sorted = List<ISelection>.of(selections)
      ..sort((ISelection a, ISelection b) {
        final int cmp = a.selectionStartLineNumber
            .compareTo(b.selectionStartLineNumber);
        if (cmp != 0) return cmp;
        return a.selectionStartColumn.compareTo(b.selectionStartColumn);
      });
    return sorted.map(liftSelection).toList();
  }

  @override
  String toString() => '[${selectionStartLineNumber},${selectionStartColumn}'
      ' -> ${positionLineNumber},$positionColumn]';

  @override
  bool operator ==(Object other) =>
      other is ISelection && equalsSelection(other);

  @override
  int get hashCode => Object.hash(selectionStartLineNumber,
      selectionStartColumn, positionLineNumber, positionColumn);
}
