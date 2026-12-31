// Port of vscode `src/vs/editor/common/cursor/cursorColumnSelection.ts`
// (`ColumnSelection`) and the supporting `IColumnSelectData` /
// `IColumnSelectResult` shapes (`common/cursorCommon.ts:22-28`,
// `common/cursor/cursorColumnSelection.ts:120-127`).
//
// Upstream computes a rectangular (box) selection in *visible* columns, not
// model columns:
//
//  * `columnSelect` converts the visible columns to the closest model column
//    on each line (`CursorColumns.columnFromVisibleColumn`, which expands tabs
//    and counts full-width / emoji code points as two columns), converts those
//    back (`visibleColumnFromColumn`), and skips lines whose visible extent
//    does not cover the requested range (LTR/RTL rules, `:37-52`).
//  * when no line qualifies it falls back to a caret at `lineMaxColumn` on
//    every line in the range (`:55-66`).
//  * `columnSelectLeft`/`Right`/`Up`/`Down` mutate `toViewVisualColumn` /
//    `toViewLineNumber` in visible-column / line space and re-run
//    `columnSelect` (`:79-117`).
//
// The port keeps those semantics in pure functions so the controller and the
// view can share them. `CursorColumns.visibleColumnFromColumn` /
// `columnFromVisibleColumn` already live in `goto_line.dart` and are reused
// here (they were ported from `common/core/cursorColumns.ts` in an earlier
// wave).

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/selection.dart';
import 'goto_line.dart' show columnFromVisibleColumn, visibleColumnFromColumn;

/// 1:1: `IColumnSelectData` (`common/cursorCommon.ts:22-28`).
///
/// Upstream's `isReal` tracks whether the data came from an actual column
/// select (used by clipboard block paste, `clipboardUtils.ts:49`); the port
/// tracks the same flag on its controller field.
class ColumnSelectData {
  const ColumnSelectData({
    this.isReal = false,
    required this.fromViewLineNumber,
    required this.fromViewVisualColumn,
    required this.toViewLineNumber,
    required this.toViewVisualColumn,
  });

  final bool isReal;
  final int fromViewLineNumber;
  final int fromViewVisualColumn;
  final int toViewLineNumber;
  final int toViewVisualColumn;
}

/// 1:1: `IColumnSelectResult` (`cursorColumnSelection.ts`).
class ColumnSelectResult {
  const ColumnSelectResult({
    required this.viewStates,
    required this.reversed,
    required this.fromLineNumber,
    required this.fromVisualColumn,
    required this.toLineNumber,
    required this.toVisualColumn,
  });

  /// One collapsed-anchor selection per qualifying line, in the order upstream
  /// produces them (from `fromLineNumber` towards `toLineNumber`, i.e. the
  /// first entry is the primary `SingleCursorState` upstream).
  final List<Selection> viewStates;
  final bool reversed;
  final int fromLineNumber;
  final int fromVisualColumn;
  final int toLineNumber;
  final int toVisualColumn;
}

/// The port's `CursorCollection` orders its cursors ascending by line and keeps
/// index 0 as the primary (see `cursor_collection.dart`), whereas upstream
/// keeps `ColumnSelection`'s from-line-first order (with the from-line as the
/// primary `cursors[0]`) and only normalizes overlapping ranges. Existing
/// port tests assert the ascending order, so callers that apply
/// [ColumnSelectResult.viewStates] to the controller pass them through this
/// helper.
List<Selection> columnSelectSelectionsByLine(ColumnSelectResult result) {
  return List<Selection>.of(result.viewStates)..sort(
    (Selection a, Selection b) =>
        a.selectionStartLineNumber.compareTo(b.selectionStartLineNumber),
  );
}

/// The model surface `ColumnSelection` reads: line contents + line count.
/// Upstream's `ICursorSimpleModel` also exposes `getLineMaxColumn`; the port's
/// `Document` (and any model adapter) implements this small view.
abstract class ColumnSelectModel {
  int get lineCount;
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
}

/// Adapts the port's [Document] to [ColumnSelectModel] (what upstream's
/// `ICursorSimpleModel` supplies to `ColumnSelection`).
class DocumentColumnSelectModel implements ColumnSelectModel {
  const DocumentColumnSelectModel(this.document);

  final Document document;

  @override
  int get lineCount => document.getLineCount();

  @override
  String getLineContent(int lineNumber) => document.getLineContent(lineNumber);

  @override
  int getLineMaxColumn(int lineNumber) => document.getLineMaxColumn(lineNumber);
}

/// 1:1: `ColumnSelection.columnSelect` (`cursorColumnSelection.ts:12-77`).
///
/// [fromLineNumber]/[toLineNumber] are 1-based; [fromVisibleColumn] /
/// [toVisibleColumn] are 0-based visible columns. The result's selections use
/// upstream's `SingleCursorState` orientation: the selection anchor is the
/// collapsed start of the line range and the active position is the computed
/// end column (`new SingleCursorState(new Range(l, start, l, start), ...,
/// new Position(l, end), 0)`).
ColumnSelectResult columnSelect({
  required ColumnSelectModel model,
  required int fromLineNumber,
  required int fromVisibleColumn,
  required int toLineNumber,
  required int toVisibleColumn,
  required int tabSize,
}) {
  final int lineCount = (toLineNumber - fromLineNumber).abs() + 1;
  final bool reversed = fromLineNumber > toLineNumber;
  final bool isRTL = fromVisibleColumn > toVisibleColumn;
  final bool isLTR = fromVisibleColumn < toVisibleColumn;

  final List<Selection> result = <Selection>[];
  for (int i = 0; i < lineCount; i++) {
    final int lineNumber = fromLineNumber + (reversed ? -i : i);
    final String content = model.getLineContent(lineNumber);
    final int startColumn = columnFromVisibleColumn(
      content,
      fromVisibleColumn,
      tabSize,
    );
    final int endColumn = columnFromVisibleColumn(
      content,
      toVisibleColumn,
      tabSize,
    );
    final int visibleStartColumn = visibleColumnFromColumn(
      content,
      startColumn,
      tabSize,
    );
    final int visibleEndColumn = visibleColumnFromColumn(
      content,
      endColumn,
      tabSize,
    );

    if (isLTR) {
      if (visibleStartColumn > toVisibleColumn) continue;
      if (visibleEndColumn < fromVisibleColumn) continue;
    }
    if (isRTL) {
      if (visibleEndColumn > fromVisibleColumn) continue;
      if (visibleStartColumn < toVisibleColumn) continue;
    }

    result.add(Selection(lineNumber, startColumn, lineNumber, endColumn));
  }

  if (result.isEmpty) {
    // We are after all the lines, so add cursor at the end of each line.
    for (int i = 0; i < lineCount; i++) {
      final int lineNumber = fromLineNumber + (reversed ? -i : i);
      final int maxColumn = model.getLineMaxColumn(lineNumber);
      result.add(Selection(lineNumber, maxColumn, lineNumber, maxColumn));
    }
  }

  return ColumnSelectResult(
    viewStates: result,
    reversed: reversed,
    fromLineNumber: fromLineNumber,
    fromVisualColumn: fromVisibleColumn,
    toLineNumber: toLineNumber,
    toVisualColumn: toVisibleColumn,
  );
}

/// 1:1: `ColumnSelection.columnSelectLeft` (`:79-86`).
///
/// Only `toViewVisualColumn` changes, decremented when positive.
ColumnSelectResult columnSelectLeft({
  required ColumnSelectModel model,
  required ColumnSelectData prevColumnSelectData,
  required int tabSize,
}) {
  int toViewVisualColumn = prevColumnSelectData.toViewVisualColumn;
  if (toViewVisualColumn > 0) {
    toViewVisualColumn--;
  }
  return columnSelect(
    model: model,
    fromLineNumber: prevColumnSelectData.fromViewLineNumber,
    fromVisibleColumn: prevColumnSelectData.fromViewVisualColumn,
    toLineNumber: prevColumnSelectData.toViewLineNumber,
    toVisibleColumn: toViewVisualColumn,
    tabSize: tabSize,
  );
}

/// 1:1: `ColumnSelection.columnSelectRight` (`:88-104`).
///
/// The right bound is the largest *visible* line-end column across the
/// selected line range; `toViewVisualColumn` increments while below it.
ColumnSelectResult columnSelectRight({
  required ColumnSelectModel model,
  required ColumnSelectData prevColumnSelectData,
  required int tabSize,
}) {
  int maxVisualViewColumn = 0;
  final int minViewLineNumber =
      prevColumnSelectData.fromViewLineNumber <=
          prevColumnSelectData.toViewLineNumber
      ? prevColumnSelectData.fromViewLineNumber
      : prevColumnSelectData.toViewLineNumber;
  final int maxViewLineNumber =
      prevColumnSelectData.fromViewLineNumber <=
          prevColumnSelectData.toViewLineNumber
      ? prevColumnSelectData.toViewLineNumber
      : prevColumnSelectData.fromViewLineNumber;
  for (
    int lineNumber = minViewLineNumber;
    lineNumber <= maxViewLineNumber;
    lineNumber++
  ) {
    final String content = model.getLineContent(lineNumber);
    final int lineMaxViewColumn = model.getLineMaxColumn(lineNumber);
    final int lineMaxVisualViewColumn = visibleColumnFromColumn(
      content,
      lineMaxViewColumn,
      tabSize,
    );
    if (lineMaxVisualViewColumn > maxVisualViewColumn) {
      maxVisualViewColumn = lineMaxVisualViewColumn;
    }
  }

  int toViewVisualColumn = prevColumnSelectData.toViewVisualColumn;
  if (toViewVisualColumn < maxVisualViewColumn) {
    toViewVisualColumn++;
  }
  return columnSelect(
    model: model,
    fromLineNumber: prevColumnSelectData.fromViewLineNumber,
    fromVisibleColumn: prevColumnSelectData.fromViewVisualColumn,
    toLineNumber: prevColumnSelectData.toViewLineNumber,
    toVisibleColumn: toViewVisualColumn,
    tabSize: tabSize,
  );
}

/// 1:1: `ColumnSelection.columnSelectUp` (`:106-110`).
///
/// [pageSize] is `config.pageSize` (`cursorCommon.ts:129`,
/// `max(1, floor(height / lineHeight) - 2)`); the command derives it from
/// the view's viewport line count (`max(1, viewportLines - 2)`).
ColumnSelectResult columnSelectUp({
  required ColumnSelectModel model,
  required ColumnSelectData prevColumnSelectData,
  required int pageSize,
  required int tabSize,
  bool isPaged = false,
}) {
  final int linesCount = isPaged ? pageSize : 1;
  final int toViewLineNumber =
      prevColumnSelectData.toViewLineNumber - linesCount;
  final int clamped = toViewLineNumber < 1 ? 1 : toViewLineNumber;
  return columnSelect(
    model: model,
    fromLineNumber: prevColumnSelectData.fromViewLineNumber,
    fromVisibleColumn: prevColumnSelectData.fromViewVisualColumn,
    toLineNumber: clamped,
    toVisibleColumn: prevColumnSelectData.toViewVisualColumn,
    tabSize: tabSize,
  );
}

/// 1:1: `ColumnSelection.columnSelectDown` (`:112-117`).
ColumnSelectResult columnSelectDown({
  required ColumnSelectModel model,
  required ColumnSelectData prevColumnSelectData,
  required int pageSize,
  required int tabSize,
  bool isPaged = false,
}) {
  final int linesCount = isPaged ? pageSize : 1;
  final int toViewLineNumber =
      prevColumnSelectData.toViewLineNumber + linesCount;
  final int clamped = toViewLineNumber > model.lineCount
      ? model.lineCount
      : toViewLineNumber;
  return columnSelect(
    model: model,
    fromLineNumber: prevColumnSelectData.fromViewLineNumber,
    fromVisibleColumn: prevColumnSelectData.fromViewVisualColumn,
    toLineNumber: clamped,
    toVisibleColumn: prevColumnSelectData.toViewVisualColumn,
    tabSize: tabSize,
  );
}

/// Convenience: the live `IColumnSelectData` upstream's
/// `Cursor.getCursorColumnSelectData()` synthesizes when no real column
/// select data is stored (`common/cursor/cursor.ts:289-302`): the current
/// primary selection's start is the `from` position and its active position is
/// the `to` position, converted to visible columns.
ColumnSelectData columnSelectDataFromSelection({
  required ColumnSelectModel model,
  required Selection primarySelection,
  required int tabSize,
}) {
  // `getStartPosition()` on the port's Selection is the *normalized* range
  // start, while upstream's `viewState.selectionStart.getStartPosition()` is
  // the anchor (`selectionStartLineNumber`/`Column`). Use the anchor fields.
  final Position start = Position(
    primarySelection.selectionStartLineNumber,
    primarySelection.selectionStartColumn,
  );
  final Position position = primarySelection.getPosition();
  return ColumnSelectData(
    isReal: false,
    fromViewLineNumber: start.lineNumber,
    fromViewVisualColumn: visibleColumnFromColumn(
      model.getLineContent(start.lineNumber),
      start.column,
      tabSize,
    ),
    toViewLineNumber: position.lineNumber,
    toViewVisualColumn: visibleColumnFromColumn(
      model.getLineContent(position.lineNumber),
      position.column,
      tabSize,
    ),
  );
}
