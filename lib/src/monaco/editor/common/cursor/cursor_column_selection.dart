// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorColumnSelection.ts @bfbf12b
// Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        IColumnSelectData,
        ICursorSimpleModel,
        SelectionStartKind,
        SingleCursorState;

/// 1:1: `interface IColumnSelectResult`
class IColumnSelectResult {
  IColumnSelectResult(this.viewStates, this.reversed, this.fromLineNumber,
      this.fromVisualColumn, this.toLineNumber, this.toVisualColumn);
  final List<SingleCursorState> viewStates;
  final bool reversed;
  final int fromLineNumber;
  final num fromVisualColumn;
  final int toLineNumber;
  final num toVisualColumn;
}

/// 1:1: `export class ColumnSelection`
class ColumnSelection {
  /// 1:1: `columnSelect(...)`
  static IColumnSelectResult columnSelect(
    CursorConfiguration config,
    ICursorSimpleModel model,
    int fromLineNumber,
    num fromVisibleColumn,
    int toLineNumber,
    num toVisibleColumn,
  ) {
    final int lineCount = (toLineNumber - fromLineNumber).abs() + 1;
    final bool reversed = fromLineNumber > toLineNumber;
    final bool isRTL = fromVisibleColumn > toVisibleColumn;
    final bool isLTR = fromVisibleColumn < toVisibleColumn;

    final List<SingleCursorState> result = <SingleCursorState>[];

    for (int i = 0; i < lineCount; i++) {
      final int lineNumber = fromLineNumber + (reversed ? -i : i);

      final int startColumn = config.columnFromVisibleColumn(
          model, lineNumber, fromVisibleColumn);
      final int endColumn =
          config.columnFromVisibleColumn(model, lineNumber, toVisibleColumn);
      final int visibleStartColumn = config.visibleColumnFromColumn(
          model, Position(lineNumber, startColumn));
      final int visibleEndColumn = config.visibleColumnFromColumn(
          model, Position(lineNumber, endColumn));

      if (isLTR) {
        if (visibleStartColumn > toVisibleColumn) continue;
        if (visibleEndColumn < fromVisibleColumn) continue;
      }
      if (isRTL) {
        if (visibleEndColumn > fromVisibleColumn) continue;
        if (visibleStartColumn < toVisibleColumn) continue;
      }

      result.add(SingleCursorState(
        Range(lineNumber, startColumn, lineNumber, startColumn),
        SelectionStartKind.Simple,
        0,
        Position(lineNumber, endColumn),
        0,
      ));
    }

    if (result.isEmpty) {
      // We are after all the lines, so add cursor at the end of each line
      for (int i = 0; i < lineCount; i++) {
        final int lineNumber = fromLineNumber + (reversed ? -i : i);
        final int maxColumn = model.getLineMaxColumn(lineNumber);
        result.add(SingleCursorState(
          Range(lineNumber, maxColumn, lineNumber, maxColumn),
          SelectionStartKind.Simple,
          0,
          Position(lineNumber, maxColumn),
          0,
        ));
      }
    }

    return IColumnSelectResult(result, reversed, fromLineNumber,
        fromVisibleColumn, toLineNumber, toVisibleColumn);
  }

  /// 1:1: `columnSelectLeft`
  static IColumnSelectResult columnSelectLeft(CursorConfiguration config,
      ICursorSimpleModel model, IColumnSelectData prevColumnSelectData) {
    num toViewVisualColumn = prevColumnSelectData.toViewVisualColumn;
    if (toViewVisualColumn > 0) toViewVisualColumn--;
    return columnSelect(
      config,
      model,
      prevColumnSelectData.fromViewLineNumber,
      prevColumnSelectData.fromViewVisualColumn,
      prevColumnSelectData.toViewLineNumber,
      toViewVisualColumn,
    );
  }

  /// 1:1: `columnSelectRight`
  static IColumnSelectResult columnSelectRight(CursorConfiguration config,
      ICursorSimpleModel model, IColumnSelectData prevColumnSelectData) {
    num maxVisualViewColumn = 0;
    final int minViewLineNumber = _minI(prevColumnSelectData.fromViewLineNumber,
        prevColumnSelectData.toViewLineNumber);
    final int maxViewLineNumber = _maxI(prevColumnSelectData.fromViewLineNumber,
        prevColumnSelectData.toViewLineNumber);
    for (int lineNumber = minViewLineNumber;
        lineNumber <= maxViewLineNumber;
        lineNumber++) {
      final int lineMaxViewColumn = model.getLineMaxColumn(lineNumber);
      final int lineMaxVisualViewColumn = config.visibleColumnFromColumn(
          model, Position(lineNumber, lineMaxViewColumn));
      maxVisualViewColumn = _maxN(maxVisualViewColumn, lineMaxVisualViewColumn);
    }
    num toViewVisualColumn = prevColumnSelectData.toViewVisualColumn;
    if (toViewVisualColumn < maxVisualViewColumn) toViewVisualColumn++;
    return columnSelect(
      config,
      model,
      prevColumnSelectData.fromViewLineNumber,
      prevColumnSelectData.fromViewVisualColumn,
      prevColumnSelectData.toViewLineNumber,
      toViewVisualColumn,
    );
  }

  /// 1:1: `columnSelectUp`
  static IColumnSelectResult columnSelectUp(
      CursorConfiguration config,
      ICursorSimpleModel model,
      IColumnSelectData prevColumnSelectData,
      bool isPaged) {
    final int linesCount = isPaged ? config.pageSize : 1;
    final int toViewLineNumber =
        _maxI(1, prevColumnSelectData.toViewLineNumber - linesCount);
    return columnSelect(
      config,
      model,
      prevColumnSelectData.fromViewLineNumber,
      prevColumnSelectData.fromViewVisualColumn,
      toViewLineNumber,
      prevColumnSelectData.toViewVisualColumn,
    );
  }

  /// 1:1: `columnSelectDown`
  static IColumnSelectResult columnSelectDown(
      CursorConfiguration config,
      ICursorSimpleModel model,
      IColumnSelectData prevColumnSelectData,
      bool isPaged) {
    final int linesCount = isPaged ? config.pageSize : 1;
    final int toViewLineNumber = _minI(
        model.getLineCount(), prevColumnSelectData.toViewLineNumber + linesCount);
    return columnSelect(
      config,
      model,
      prevColumnSelectData.fromViewLineNumber,
      prevColumnSelectData.fromViewVisualColumn,
      toViewLineNumber,
      prevColumnSelectData.toViewVisualColumn,
    );
  }

  static int _minI(int a, int b) => a < b ? a : b;
  static int _maxI(int a, int b) => a > b ? a : b;
  static num _maxN(num a, num b) => a > b ? a : b;
}
