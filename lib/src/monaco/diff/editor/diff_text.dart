// Text-range helpers over the diff editor's normalized line lists.
//
// Both the inline rendering (`diff_view_model.dart`, the true-inline deleted
// text) and the revert chain (`features/revertButtonsFeature.ts` /
// `components/diffEditorViewZones/copySelection.ts`) read text out of a model
// range (`model.getValueInRange(...)`). The port's diff works on normalized
// line lists (every EOL is `\n`), so this file owns that equivalent.
import '../../textbuffer/range.dart';

/// `model.getValueInRange(range)` over a normalized line list.
///
/// Mirrors upstream `ITextModel.getValueInRange`: a single-line range returns
/// its columns' slice, a multi-line range joins the lines with `\n` and clamps
/// both positions like Monaco's `validateRange` — a line past the end clamps to
/// the last line, and the end position takes that line's max column
/// (`.length + 1`). That clamping is what makes
/// `LineRange.toExclusiveRange()` (an end line of `endLineNumberExclusive`)
/// select the full last line instead of the empty string.
String diffTextInRange(List<String> lines, Range range) {
  if (lines.isEmpty) return '';
  final int lineCount = lines.length;
  final int startLine = _clampLine(range.startLineNumber, lineCount);
  final int lastLine = _clampLine(range.endLineNumber, lineCount);
  final int startColumn = _clampColumn(
    range.startColumn,
    lines[startLine - 1],
    lineWasPastEnd: range.startLineNumber > lineCount,
  );
  final int endColumn = _clampColumn(
    range.endColumn,
    lines[lastLine - 1],
    lineWasPastEnd: range.endLineNumber > lineCount,
  );
  if (startLine == lastLine) {
    if (endColumn <= startColumn) return '';
    return lines[startLine - 1].substring(startColumn - 1, endColumn - 1);
  }
  final StringBuffer buffer = StringBuffer();
  buffer.write(lines[startLine - 1].substring(startColumn - 1));
  for (int line = startLine + 1; line < lastLine; line++) {
    buffer.write('\n');
    buffer.write(lines[line - 1]);
  }
  buffer.write('\n');
  buffer.write(lines[lastLine - 1].substring(0, endColumn - 1));
  return buffer.toString();
}

int _clampLine(int lineNumber, int lineCount) {
  if (lineNumber < 1) return 1;
  return lineNumber > lineCount ? lineCount : lineNumber;
}

int _clampColumn(int column, String line, {required bool lineWasPastEnd}) {
  final int max = line.length + 1;
  if (lineWasPastEnd) return max;
  if (column < 1) return 1;
  return column > max ? max : column;
}
