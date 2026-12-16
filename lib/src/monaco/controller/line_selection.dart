// Line selection expansion.
//
// 1:1 port of `CursorMoveCommands.expandLineSelection`
// (`common/cursor/cursorMoveCommands.ts`) used by
// `contrib/lineSelection/browser/lineSelection.ts`: each press extends the
// selection down by one line and resets the anchor to column 1 of the current
// start line; on the last line it extends to the end of that line and then
// stops changing.

import '../textbuffer/document.dart';
import '../textbuffer/selection.dart';

/// The next selection for [selection] when `expandLineSelection` runs.
Selection expandLineSelection(Document model, Selection selection) {
  final int startLineNumber = selection.startLineNumber;
  final int lineCount = model.getLineCount();

  int endLineNumber = selection.endLineNumber;
  final int endColumn;
  if (endLineNumber == lineCount) {
    endColumn = model.getLineMaxColumn(lineCount);
  } else {
    endLineNumber++;
    endColumn = 1;
  }

  return Selection(startLineNumber, 1, endLineNumber, endColumn);
}
