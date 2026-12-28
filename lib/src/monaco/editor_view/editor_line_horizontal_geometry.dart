// Pure horizontal-geometry rules behind `ICodeEditor.getOffsetForColumn` and
// `ICodeEditor.getWidthOfLine` (`MON-CORE-02` D5 / `MON-F-06`).
//
// Upstream references:
// * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:1687-1698`
//   — public `getOffsetForColumn` returns `view.getOffsetForColumn(...)`, public
//   `getWidthOfLine` maps to internal `view.getLineWidth(...)`; both return `-1`
//   when there is no real view (`hasRealView === false`).
// * `src/vs/editor/browser/view.ts:683-705`
//   — `getOffsetForColumn`: `model.validatePosition` →
//   `convertModelPositionToViewPosition` → `visibleRangeForPosition` →
//   `visibleRange.left` (`-1` when `visibleRange` is null).
//   — `getLineWidth`: converts `(modelLineNumber, model.getLineMaxColumn(...))`
//   to a view position, then returns `_viewLines.getLineWidth(viewLineNumber)`
//   (the LAST view line containing the model EOL under word wrap, not the sum of
//   wrapped segments).
// * `src/vs/editor/browser/viewParts/viewLines/viewLines.ts:400-413,482-508`
//   — both `_visibleRangesForLineRange` and `getLineWidth` return null / `-1`
//   when the view line is outside `[rendStartLineNumber, rendEndLineNumber]`
//   (the rendered viewport range from `getLinesViewportData()`, without overscan).
// * `src/vs/editor/browser/viewParts/viewLines/viewLine.ts:292-315,386-396`
//   — `getVisibleRangesForRange` returns `ranges[0].left` (the horizontal offset
//   from the beginning of the VIEW line's content, rounded to integer CSS px);
//   columns beyond `stopRenderingLineAfter + 1` on a truncated line return the
//   rendered line width (`outsideRenderedLine` still carries a valid `left`).
//
// Coordinate frame: horizontal pixels in content-unscrolled coordinates
// relative to the start of the view line's text content — no gutter
// (`glyphMarginWidth + lineNumbersWidth + decorationsWidth`) and no `- scrollLeft`.
// Callers converting to DOM/client coordinates apply upstream's formula from
// `codeEditorWidget.ts:1678`:
// `left + glyphMarginWidth + lineNumbersWidth + decorationsWidth - scrollLeft`.
//
// Pure Dart: no Flutter widgets or `BuildContext` needed.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import 'display_text.dart';
import 'long_lines_helper.dart';
import 'text_model.dart';

/// Pure horizontal-geometry helpers shared by `MonacoEditorView` and unit tests.
class EditorLineHorizontalGeometry {
  const EditorLineHorizontalGeometry._();

  /// `model.validatePosition({lineNumber, column})` (`view.ts:684`).
  ///
  /// Uses the `TextModel.validatePosition` implementation when a [model] is
  /// available (including surrogate-pair boundary adjustment); otherwise
  /// applies the same line/column clamping directly against [document] (which
  /// has no `validatePosition` method in this port).
  static Position validateModelPosition({
    required Document document,
    TextModel? model,
    required int lineNumber,
    required int column,
  }) {
    if (model != null) {
      return model.validatePosition(Position(lineNumber, column));
    }
    final int lineCount = document.getLineCount();
    final int line = lineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final int maxColumn = document.getLineMaxColumn(line);
    return Position(line, column.clamp(1, maxColumn));
  }

  /// Model position `(lineNumber, model.getLineMaxColumn(lineNumber))` from
  /// `view.ts:698` (`getLineWidth`).
  ///
  /// Upstream passes the raw line number into `getLineMaxColumn` and then into
  /// `convertModelPositionToViewPosition`, which itself calls
  /// `validatePosition` internally (`viewModelLines.ts:862`) and clamps the
  /// line into `[1, lineCount]`. Clamping the line before `getLineMaxColumn`
  /// yields the exact same validated position while avoiding the port piece
  /// tree's negative line-length arithmetic on out-of-range line numbers.
  static Position endOfLineModelPosition({
    required Document document,
    TextModel? model,
    required int lineNumber,
  }) {
    final int lineCount = document.getLineCount();
    final int line = lineNumber.clamp(1, lineCount < 1 ? 1 : lineCount);
    final int maxColumn = model != null
        ? model.getLineMaxColumn(line)
        : document.getLineMaxColumn(line);
    return Position(line, maxColumn);
  }

  /// Whether [viewLineNumber] is in the currently rendered viewport range
  /// (`viewLines.ts:401-405` and `viewLines.ts:482-486`).
  static bool isWithinRenderedRange({
    required int viewLineNumber,
    required int rendStartLineNumber,
    required int rendEndLineNumber,
  }) {
    return viewLineNumber >= rendStartLineNumber &&
        viewLineNumber <= rendEndLineNumber;
  }

  /// Monospace character-grid fallback for a view line's content width in px.
  ///
  /// Same formula as the long-lines click fallback in
  /// `monaco_editor_view.dart` (`lineWidth` estimate): visual columns of the
  /// (possibly truncated) view line text plus wrapped indentation, injected
  /// inlay cells, and the `Show more` suffix, multiplied by `charWidth`.
  static double estimateViewLineWidth({
    required String rawViewLineText,
    required int indent,
    required int modelLine,
    required int startColumn,
    required int tabSize,
    required double charWidth,
    required int Function(int modelLine, int column) inlayWidthThrough,
    required int stopRenderingLineAfter,
  }) {
    final int hintWidth = startColumn == 1
        ? inlayWidthThrough(modelLine, rawViewLineText.length + 1)
        : 0;
    final RenderedLineTruncation? truncation = truncateLineForRendering(
      rawViewLineText,
      stopRenderingLineAfter,
    );
    final int displayColumns =
        indent +
        hintWidth +
        (truncation == null
            ? visualColumnForRawIndex(
                rawViewLineText,
                rawViewLineText.length,
                tabSize,
              )
            : visualColumnForRawIndex(
                    rawViewLineText,
                    truncation.limit,
                    tabSize,
                  ) +
                  truncation.suffix.length);
    return displayColumns * charWidth;
  }

  /// Pure decision for `getOffsetForColumn` once the model position has been
  /// validated and converted to [viewPosition] (`view.ts:684-694`).
  ///
  /// Returns `-1` when the view position is outside the rendered range or out
  /// of bounds; otherwise returns the content-space x offset from the start of
  /// that VIEW line (`visibleRange.left`, rounded like `HorizontalPosition`).
  static double offsetInRenderedViewLine({
    required Position viewPosition,
    required int viewLineCount,
    required int rendStartLineNumber,
    required int rendEndLineNumber,
    required String rawViewLineText,
    required int stopRenderingLineAfter,
    required double Function(int viewLineNumber, int viewColumn) columnOffset,
    required double Function(int viewLineNumber) renderedLineWidth,
  }) {
    final int viewLine = viewPosition.lineNumber;
    if (viewLine < 1 || viewLine > viewLineCount) return -1;
    if (!isWithinRenderedRange(
      viewLineNumber: viewLine,
      rendStartLineNumber: rendStartLineNumber,
      rendEndLineNumber: rendEndLineNumber,
    )) {
      return -1;
    }

    // `viewLine.ts:295-306`: a zero-width range strictly past
    // `stopRenderingLineAfter + 1` yields `outsideRenderedLine: true` with
    // `left = getWidth(context)` — the rendered (truncated) line width.
    final RenderedLineTruncation? truncation = truncateLineForRendering(
      rawViewLineText,
      stopRenderingLineAfter,
    );
    if (truncation != null && viewPosition.column > truncation.limit + 1) {
      return renderedLineWidth(viewLine).roundToDouble();
    }

    // `viewLine.ts:296`: `startColumn` is clamped to
    // `[1, lineContent.length + 1]`; `ranges[0].left` is `HorizontalPosition.left`
    // (`renderingContext.ts:201-207`, rounded via `Math.round`).
    final int clampedColumn = viewPosition.column.clamp(
      1,
      rawViewLineText.length + 1,
    );
    return columnOffset(viewLine, clampedColumn).roundToDouble();
  }

  /// Pure decision for `getWidthOfLine` once model EOL has been converted to a
  /// view line (`view.ts:697-703` + `viewLines.ts:400-413`).
  ///
  /// [viewLineNumber] must be the view line containing the model EOL (the last
  /// wrapped segment under word wrap). Returns `-1` outside the rendered range
  /// (`rendStartLineNumber..rendEndLineNumber`, no overscan).
  static double widthInRenderedViewLine({
    required int viewLineNumber,
    required int viewLineCount,
    required int rendStartLineNumber,
    required int rendEndLineNumber,
    required double Function(int viewLineNumber) renderedLineWidth,
  }) {
    if (viewLineNumber < 1 || viewLineNumber > viewLineCount) return -1;
    if (!isWithinRenderedRange(
      viewLineNumber: viewLineNumber,
      rendStartLineNumber: rendStartLineNumber,
      rendEndLineNumber: rendEndLineNumber,
    )) {
      return -1;
    }
    return renderedLineWidth(viewLineNumber).roundToDouble();
  }
}
