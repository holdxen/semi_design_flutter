// The diff editor's revert chain.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0):
//
//   * `diffEditorWidget.ts` `revert(diff)`:
//     `pushUndoStop(); modified.executeEdits('diffEditor', [{ range:
//     diff.modified.toExclusiveRange(), text: original.getValueInRange(diff.original.toExclusiveRange()) }]); pushUndoStop();`
//   * `diffEditorWidget.ts` `revertRangeMappings(diffs)`:
//     one edit per range mapping, `range: c.modifiedRange`,
//     `text: original.getValueInRange(c.originalRange)`;
//   * `diffEditorWidget.ts` `revertFocusedRangeMappings()`: while the modified
//     editor has text focus, revert every mapping whose
//     `lineRangeMapping.modified` intersects
//     `LineRange.fromRange(modifiedEditor.getSelection() || collapsed cursor)`;
//   * `features/revertButtonsFeature.ts`: the glyph-margin `RevertButton` calls
//     `widget.revert(lineRangeMapping)` for a hunk and
//     `widget.revertRangeMappings(rangeMappings)` for a selection;
//   * `commands.ts` `RevertHunkOrSelection` (`diffEditor.revert`) calls
//     `revertFocusedRangeMappings()` when run without a toolbar context.
//
// The port computes its diff synchronously, so upstream's
// `model.isDiffUpToDate` guard is always satisfied; the revert still applies
// through the modified controller so it participates in its undo stack and
// read-only handling.
import '../../controller/monaco_editor_controller.dart';
import '../../textbuffer/document.dart';
import '../../textbuffer/range.dart';
import '../../textbuffer/selection.dart';
import '../line_range.dart';
import '../range_mapping.dart';
import 'diff_text.dart' show diffTextInRange;

/// One revert edit: replace [range] in the **modified** document with [text]
/// read from the original document.
class DiffRevertEdit {
  const DiffRevertEdit({required this.range, required this.text});

  /// Modified-document range (`diff.modified.toExclusiveRange()` for a hunk,
  /// `c.modifiedRange` for a selection revert).
  final Range range;

  /// Original text (`original.getValueInRange(...)`).
  final String text;

  @override
  String toString() => 'DiffRevertEdit($range, ${text.length} chars)';
}

/// 1:1: `diffEditorWidget.ts` `revert(diff)`.
DiffRevertEdit revertEditForMapping(
  DetailedLineRangeMapping diff,
  List<String> originalLines,
) => DiffRevertEdit(
  range: diff.modified.toExclusiveRange(),
  text: diffTextInRange(originalLines, diff.original.toExclusiveRange()),
);

/// 1:1: `diffEditorWidget.ts` `revertRangeMappings(diffs)`.
List<DiffRevertEdit> revertEditsForRangeMappings(
  List<RangeMapping> diffs,
  List<String> originalLines,
) => <DiffRevertEdit>[
  for (final RangeMapping c in diffs)
    DiffRevertEdit(
      range: c.modifiedRange,
      text: diffTextInRange(originalLines, c.originalRange),
    ),
];

/// 1:1: `diffEditorWidget.ts` `revertFocusedRangeMappings()`.
///
/// [selectionRange] is the modified editor's selection (`getSelection()`); when
/// it is collapsed the caller passes the collapsed range, and
/// `LineRange.fromRange` turns it into `[line, line)` — which still intersects
/// a mapping containing that line because upstream `LineRange.intersect` is
/// inclusive of the end (`start <= endLineNumberExclusive`).
List<DiffRevertEdit> revertEditsForFocusedRangeMappings({
  required List<DetailedLineRangeMapping> mappings,
  required List<String> originalLines,
  required Range selectionRange,
}) {
  final LineRange selectedRange = LineRange.fromRange(selectionRange);
  return <DiffRevertEdit>[
    for (final DetailedLineRangeMapping d in mappings)
      if (d.modified.intersect(selectedRange) != null)
        DiffRevertEdit(
          range: d.modified.toExclusiveRange(),
          text: diffTextInRange(originalLines, d.original.toExclusiveRange()),
        ),
  ];
}

/// Applies [edits] to [modifiedText] and returns the new text.
///
/// The edits are non-overlapping (the diff guarantees it) and are applied in
/// ascending order with an accumulated offset, exactly like
/// `executeEdits` does for a batch.
String applyDiffRevertEditsToText(
  String modifiedText,
  List<DiffRevertEdit> edits,
) {
  if (edits.isEmpty) return modifiedText;
  final List<int> lineStarts = _lineStarts(modifiedText);
  final List<({int start, int end, String text})> ops =
      <({int start, int end, String text})>[];
  for (final DiffRevertEdit edit in edits) {
    final ({int start, int end}) offsets = _rangeOffsets(
      lineStarts,
      modifiedText.length,
      edit.range,
    );
    ops.add((start: offsets.start, end: offsets.end, text: edit.text));
  }
  ops.sort(
    (a, b) => a.start != b.start
        ? a.start.compareTo(b.start)
        : a.end.compareTo(b.end),
  );
  final StringBuffer buffer = StringBuffer();
  int cursor = 0;
  for (final ({int start, int end, String text}) op in ops) {
    if (op.start < cursor) continue;
    buffer.write(modifiedText.substring(cursor, op.start));
    buffer.write(op.text);
    cursor = op.end;
  }
  buffer.write(modifiedText.substring(cursor));
  return buffer.toString();
}

/// Applies the revert through the modified controller, mirroring upstream
/// `pushUndoStop(); executeEdits('diffEditor', edits); pushUndoStop()`.
///
/// The port's public programmatic-edit primitive is
/// `MonacoEditorController.applyTextInput`, whose whole-document replacement
/// keeps the document (and therefore the undo stack) and maps the primary
/// selection through the change; this function computes the mapped primary
/// selection offsets so the revert does not collapse the cursor.
///
/// Returns whether the document changed. A read-only controller rejects the
/// edit (upstream `executeEdits` is a no-op on a read-only editor, firing the
/// read-only-edit notification).
bool applyDiffRevertEdits(
  MonacoEditorController controller,
  List<DiffRevertEdit> edits,
) {
  if (edits.isEmpty) return false;
  final Document model = controller.model;
  final String oldValue = controller.value;
  final String newValue = applyDiffRevertEditsToText(oldValue, edits);
  if (newValue == oldValue) return false;
  final List<({int start, int end, String text})> ops = _offsetOperations(
    model,
    edits,
  );
  Selection primary = controller.primarySelection;
  final int anchorOffset = _clampedOffset(
    model,
    primary.selectionStartLineNumber,
    primary.selectionStartColumn,
  );
  final int extentOffset = _clampedOffset(
    model,
    primary.positionLineNumber,
    primary.positionColumn,
  );
  final int mappedAnchor = _mapOffsetThroughEdits(anchorOffset, ops);
  final int mappedExtent = _mapOffsetThroughEdits(extentOffset, ops);
  // Close the open undo group before the edit, like upstream's first
  // `pushUndoStop()`; `closeUndoGroup` pushes the follow-up stack element.
  controller.pushUndoStop();
  final bool applied = controller.applyTextInput(
    newValue,
    selectionAnchorOffset: mappedAnchor,
    selectionExtentOffset: mappedExtent,
    closeUndoGroup: true,
    // Upstream revert uses `executeEdits` (`diffEditorWidget.ts:673`), which
    // is programmatic and never fires keyboard `onWillType`.
    captureOvertyping: false,
  );
  return applied;
}

/// Offset operations in modified-document coordinates (clamped to the model).
List<({int start, int end, String text})> _offsetOperations(
  Document model,
  List<DiffRevertEdit> edits,
) => <({int start, int end, String text})>[
  for (final DiffRevertEdit edit in edits)
    (
      start: _clampedOffset(
        model,
        edit.range.startLineNumber,
        edit.range.startColumn,
      ),
      end: _clampedOffset(
        model,
        edit.range.endLineNumber,
        edit.range.endColumn,
      ),
      text: edit.text,
    ),
];

int _clampedOffset(Document model, int lineNumber, int column) {
  final int line = _clamp(lineNumber, 1, model.getLineCount());
  final int col = _clamp(column, 1, model.getLineMaxColumn(line));
  return model.getOffsetAt(line, col);
}

/// 1:1: `ViewModelImpl`'s cursor mapping helper (`mapOffsetThroughEdits`).
int _mapOffsetThroughEdits(
  int offset,
  List<({int start, int end, String text})> operations,
) {
  int delta = 0;
  for (final ({int start, int end, String text}) op in operations) {
    if (op.start == op.end) {
      if (offset >= op.start) delta += op.text.length;
      continue;
    }
    if (offset <= op.start) break;
    if (offset >= op.end) {
      delta += op.text.length - (op.end - op.start);
      continue;
    }
    return op.start + delta;
  }
  return offset + delta;
}

List<int> _lineStarts(String text) {
  final List<int> starts = <int>[0];
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A) starts.add(i + 1);
  }
  return starts;
}

({int start, int end}) _rangeOffsets(
  List<int> lineStarts,
  int textLength,
  Range range,
) {
  int offsetOf(int lineNumber, int column) {
    final int line = _clamp(lineNumber, 1, lineStarts.length);
    final int lineStart = lineStarts[line - 1];
    final int lineEnd = line < lineStarts.length
        ? lineStarts[line] - 1
        : textLength;
    final int maxColumn = lineEnd - lineStart + 1;
    // `validateRange`: a line past the end clamps to the last line and the
    // column to that line's max column, so `LineRange.toExclusiveRange()`
    // (end line = endLineNumberExclusive) covers the full last line.
    final int clampedColumn = lineNumber > lineStarts.length
        ? maxColumn
        : _clamp(column, 1, maxColumn);
    return lineStart + clampedColumn - 1;
  }

  final int start = offsetOf(range.startLineNumber, range.startColumn);
  final int end = offsetOf(range.endLineNumber, range.endColumn);
  return (start: start, end: end < start ? start : end);
}

int _clamp(int value, int min, int max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}
