// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorMoveOperations.ts @bfbf12b
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/strings.dart' as strings;
import '../../../base/common/uint.dart' show Constants;
import '../core/cursor_columns.dart' show CursorColumns;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../model.dart' show PositionAffinity;
import '../cursor_common.dart'
    show CursorConfiguration, ICursorSimpleModel, SelectionStartKind, SingleCursorState;
import './cursor_atomic_move_operations.dart'
    show AtomicTabMoveOperations, Direction;

/// 1:1: `export class CursorPosition`
class CursorPosition {
  CursorPosition(this.lineNumber, this.column, this.leftoverVisibleColumns);

  final int lineNumber;
  final int column;
  final num leftoverVisibleColumns;
}

/// 1:1: `export class MoveOperations`
class MoveOperations {
  static Position leftPosition(ICursorSimpleModel model, Position position) {
    if (position.column > model.getLineMinColumn(position.lineNumber)) {
      return position.delta(
          deltaColumn:
              -strings.prevCharLength(model.getLineContent(position.lineNumber), position.column - 1));
    } else if (position.lineNumber > 1) {
      final int newLineNumber = position.lineNumber - 1;
      return Position(newLineNumber, model.getLineMaxColumn(newLineNumber));
    }
    return position;
  }

  static Position leftPositionAtomicSoftTabs(
      ICursorSimpleModel model, Position position, num tabSize) {
    if (position.column <= model.getLineIndentColumn(position.lineNumber)) {
      final int minColumn = model.getLineMinColumn(position.lineNumber);
      final String lineContent = model.getLineContent(position.lineNumber);
      final int newPosition = AtomicTabMoveOperations.atomicPosition(
          lineContent, position.column - 1, tabSize.toInt(), Direction.Left);
      if (newPosition != -1 && newPosition + 1 >= minColumn) {
        return Position(position.lineNumber, newPosition + 1);
      }
    }
    return leftPosition(model, position);
  }

  static CursorPosition left(CursorConfiguration config,
          ICursorSimpleModel model, Position position) =>
      _cursorPos(config.stickyTabStops
          ? leftPositionAtomicSoftTabs(model, position, config.tabSize)
          : leftPosition(model, position));

  static CursorPosition _cursorPos(Position pos) =>
      CursorPosition(pos.lineNumber, pos.column, 0);

  /// noOfColumns must be 1 or round(lineLength/2).
  static SingleCursorState moveLeft(
      CursorConfiguration config,
      ICursorSimpleModel model,
      SingleCursorState cursor,
      bool inSelectionMode,
      int noOfColumns) {
    late final int lineNumber, column;
    if (cursor.hasSelection() && !inSelectionMode) {
      lineNumber = cursor.selection.startLineNumber;
      column = cursor.selection.startColumn;
    } else {
      final Position pos =
          cursor.position.delta(deltaColumn: -(noOfColumns - 1));
      final Position normalizedPos = model.normalizePosition(
          clipPositionColumn(pos, model), PositionAffinity.Left);
      final CursorPosition p = left(config, model, normalizedPos);
      lineNumber = p.lineNumber;
      column = p.column;
    }
    return cursor.move(inSelectionMode, lineNumber, column, 0);
  }

  static Position clipPositionColumn(
          Position position, ICursorSimpleModel model) =>
      Position(
          position.lineNumber,
          clipRange(
              position.column,
              model.getLineMinColumn(position.lineNumber),
              model.getLineMaxColumn(position.lineNumber)));

  static int clipRange(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  static Position rightPosition(
      ICursorSimpleModel model, int lineNumber, int column) {
    if (column < model.getLineMaxColumn(lineNumber)) {
      column += strings.nextCharLength(
          model.getLineContent(lineNumber), column - 1);
    } else if (lineNumber < model.getLineCount()) {
      lineNumber++;
      column = model.getLineMinColumn(lineNumber);
    }
    return model.normalizePosition(
        Position(lineNumber, column), PositionAffinity.Right);
  }

  static Position rightPositionAtomicSoftTabs(ICursorSimpleModel model,
      int lineNumber, int column, num tabSize, num indentSize) {
    if (column < model.getLineIndentColumn(lineNumber)) {
      final String lineContent = model.getLineContent(lineNumber);
      final int newPosition = AtomicTabMoveOperations.atomicPosition(
          lineContent, column - 1, tabSize.toInt(), Direction.Right);
      if (newPosition != -1) {
        return Position(lineNumber, newPosition + 1);
      }
    }
    return rightPosition(model, lineNumber, column);
  }

  static CursorPosition right(CursorConfiguration config,
          ICursorSimpleModel model, Position position) =>
      _cursorPos(config.stickyTabStops
          ? rightPositionAtomicSoftTabs(model, position.lineNumber,
              position.column, config.tabSize, config.indentSize)
          : rightPosition(model, position.lineNumber, position.column));

  static SingleCursorState moveRight(
      CursorConfiguration config,
      ICursorSimpleModel model,
      SingleCursorState cursor,
      bool inSelectionMode,
      int noOfColumns) {
    late final int lineNumber, column;
    if (cursor.hasSelection() && !inSelectionMode) {
      lineNumber = cursor.selection.endLineNumber;
      column = cursor.selection.endColumn;
    } else {
      final Position pos = cursor.position.delta(deltaColumn: noOfColumns - 1);
      final Position normalizedPos = model.normalizePosition(
          clipPositionColumn(pos, model), PositionAffinity.Right);
      final CursorPosition r = right(config, model, normalizedPos);
      lineNumber = r.lineNumber;
      column = r.column;
    }
    return cursor.move(inSelectionMode, lineNumber, column, 0);
  }

  static CursorPosition vertical(
      CursorConfiguration config,
      ICursorSimpleModel model,
      int lineNumber,
      int column,
      num leftoverVisibleColumns,
      int newLineNumber,
      bool allowMoveOnEdgeLine, [
      int? normalizationAffinity]) {
    num currentVisibleColumn =
        CursorColumns.visibleColumnFromColumn(
            model.getLineContent(lineNumber), column, config.tabSize.toInt()) +
            leftoverVisibleColumns;
    final int lineCount = model.getLineCount();
    final bool wasOnFirstPosition = lineNumber == 1 && column == 1;
    final bool wasOnLastPosition =
        lineNumber == lineCount && column == model.getLineMaxColumn(lineNumber);
    final bool wasAtEdgePosition =
        newLineNumber < lineNumber ? wasOnFirstPosition : wasOnLastPosition;

    lineNumber = newLineNumber;
    if (lineNumber < 1) {
      lineNumber = 1;
      column = allowMoveOnEdgeLine
          ? model.getLineMinColumn(lineNumber)
          : _minI(model.getLineMaxColumn(lineNumber), column);
    } else if (lineNumber > lineCount) {
      lineNumber = lineCount;
      column = allowMoveOnEdgeLine
          ? model.getLineMaxColumn(lineNumber)
          : _minI(model.getLineMaxColumn(lineNumber), column);
    } else {
      column = config.columnFromVisibleColumn(
          model, lineNumber, currentVisibleColumn);
    }

    leftoverVisibleColumns = wasAtEdgePosition
        ? 0
        : currentVisibleColumn -
            CursorColumns.visibleColumnFromColumn(
                model.getLineContent(lineNumber), column, config.tabSize.toInt());

    if (normalizationAffinity != null) {
      final Position position = Position(lineNumber, column);
      final Position newPosition =
          model.normalizePosition(position, normalizationAffinity);
      leftoverVisibleColumns += column - newPosition.column;
      lineNumber = newPosition.lineNumber;
      column = newPosition.column;
    }
    return CursorPosition(lineNumber, column, leftoverVisibleColumns);
  }

  static int _minI(int a, int b) => a < b ? a : b;

  static CursorPosition down(
          CursorConfiguration config,
          ICursorSimpleModel model,
          int lineNumber,
          int column,
          num leftoverVisibleColumns,
          int count,
          bool allowMoveOnLastLine) =>
      vertical(config, model, lineNumber, column, leftoverVisibleColumns,
          lineNumber + count, allowMoveOnLastLine, PositionAffinity.RightOfInjectedText);

  static SingleCursorState moveDown(
      CursorConfiguration config,
      ICursorSimpleModel model,
      SingleCursorState cursor,
      bool inSelectionMode,
      int linesCount) {
    late final int lineNumber, column;
    if (cursor.hasSelection() && !inSelectionMode) {
      lineNumber = cursor.selection.endLineNumber;
      column = cursor.selection.endColumn;
    } else {
      lineNumber = cursor.position.lineNumber;
      column = cursor.position.column;
    }
    int i = 0;
    late final CursorPosition r;
    do {
      r = down(config, model, lineNumber + i, column,
          cursor.leftoverVisibleColumns, linesCount, true);
      final Position np =
          model.normalizePosition(Position(r.lineNumber, r.column), PositionAffinity.None);
      if (np.lineNumber > lineNumber) break;
    } while (i++ < 10 && lineNumber + i < model.getLineCount());
    return cursor.move(
        inSelectionMode, r.lineNumber, r.column, r.leftoverVisibleColumns);
  }

  static SingleCursorState translateDown(CursorConfiguration config,
          ICursorSimpleModel model, SingleCursorState cursor) =>
      _translate(config, model, cursor, false);

  static CursorPosition up(
          CursorConfiguration config,
          ICursorSimpleModel model,
          int lineNumber,
          int column,
          num leftoverVisibleColumns,
          int count,
          bool allowMoveOnFirstLine) =>
      vertical(config, model, lineNumber, column, leftoverVisibleColumns,
          lineNumber - count, allowMoveOnFirstLine, PositionAffinity.LeftOfInjectedText);

  static SingleCursorState moveUp(
      CursorConfiguration config,
      ICursorSimpleModel model,
      SingleCursorState cursor,
      bool inSelectionMode,
      int linesCount) {
    late final int lineNumber, column;
    if (cursor.hasSelection() && !inSelectionMode) {
      lineNumber = cursor.selection.startLineNumber;
      column = cursor.selection.startColumn;
    } else {
      lineNumber = cursor.position.lineNumber;
      column = cursor.position.column;
    }
    final CursorPosition r = up(config, model, lineNumber, column,
        cursor.leftoverVisibleColumns, linesCount, true);
    return cursor.move(
        inSelectionMode, r.lineNumber, r.column, r.leftoverVisibleColumns);
  }

  static SingleCursorState translateUp(CursorConfiguration config,
          ICursorSimpleModel model, SingleCursorState cursor) =>
      _translate(config, model, cursor, true);

  static SingleCursorState _translate(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool isUp) {
    final Selection selection = cursor.selection;
    late final CursorPosition selectionStart, position;
    if (isUp) {
      selectionStart = up(config, model, selection.selectionStartLineNumber,
          selection.selectionStartColumn,
          cursor.selectionStartLeftoverVisibleColumns, 1, false);
      position = up(config, model, selection.positionLineNumber,
          selection.positionColumn, cursor.leftoverVisibleColumns, 1, false);
    } else {
      selectionStart = down(config, model, selection.selectionStartLineNumber,
          selection.selectionStartColumn,
          cursor.selectionStartLeftoverVisibleColumns, 1, false);
      position = down(config, model, selection.positionLineNumber,
          selection.positionColumn, cursor.leftoverVisibleColumns, 1, false);
    }
    return SingleCursorState(
      Range(selectionStart.lineNumber, selectionStart.column,
          selectionStart.lineNumber, selectionStart.column),
      SelectionStartKind.Simple,
      selectionStart.leftoverVisibleColumns,
      Position(position.lineNumber, position.column),
      position.leftoverVisibleColumns,
    );
  }

  static bool _isBlankLine(ICursorSimpleModel model, int lineNumber) =>
      model.getLineFirstNonWhitespaceColumn(lineNumber) == 0;

  static SingleCursorState moveToPrevBlankLine(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode) {
    int lineNumber = cursor.position.lineNumber;
    while (lineNumber > 1 && _isBlankLine(model, lineNumber)) {
      lineNumber--;
    }
    while (lineNumber > 1 && !_isBlankLine(model, lineNumber)) {
      lineNumber--;
    }
    return cursor.move(
        inSelectionMode, lineNumber, model.getLineMinColumn(lineNumber), 0);
  }

  static SingleCursorState moveToNextBlankLine(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode) {
    final int lineCount = model.getLineCount();
    int lineNumber = cursor.position.lineNumber;
    while (lineNumber < lineCount && _isBlankLine(model, lineNumber)) {
      lineNumber++;
    }
    while (lineNumber < lineCount && !_isBlankLine(model, lineNumber)) {
      lineNumber++;
    }
    return cursor.move(
        inSelectionMode, lineNumber, model.getLineMinColumn(lineNumber), 0);
  }

  static SingleCursorState moveToBeginningOfLine(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode) {
    final int lineNumber = cursor.position.lineNumber;
    final int minColumn = model.getLineMinColumn(lineNumber);
    final int firstNonBlankColumn =
        model.getLineFirstNonWhitespaceColumn(lineNumber) == 0
            ? minColumn
            : model.getLineFirstNonWhitespaceColumn(lineNumber);
    final int relevantColumnNumber = cursor.position.column;
    final int column = relevantColumnNumber == firstNonBlankColumn
        ? minColumn
        : firstNonBlankColumn;
    return cursor.move(inSelectionMode, lineNumber, column, 0);
  }

  static SingleCursorState moveToEndOfLine(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode,
      bool sticky) {
    final int lineNumber = cursor.position.lineNumber;
    final int maxColumn = model.getLineMaxColumn(lineNumber);
    return cursor.move(
        inSelectionMode,
        lineNumber,
        maxColumn,
        sticky ? Constants.MAX_SAFE_SMALL_INTEGER - maxColumn : 0);
  }

  static SingleCursorState moveToBeginningOfBuffer(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode) =>
      cursor.move(inSelectionMode, 1, 1, 0);

  static SingleCursorState moveToEndOfBuffer(CursorConfiguration config,
      ICursorSimpleModel model, SingleCursorState cursor, bool inSelectionMode) {
    final int lastLineNumber = model.getLineCount();
    return cursor.move(inSelectionMode, lastLineNumber,
        model.getLineMaxColumn(lastLineNumber), 0);
  }
}
