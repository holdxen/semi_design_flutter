// `contrib/insertFinalNewLine`: the edit computation behind
// `editor.action.insertFinalNewLine`.
//
// 1:1 port of `InsertFinalNewLineCommand`'s `insertFinalNewLine(model)` helper
// from `src/vs/editor/contrib/insertFinalNewLine/browser/
// insertFinalNewLineCommand.ts` at VS Code `bfbf12b35b9`.
//
// Upstream commit `8ef54d7c28a` (#324194, "making insertFinalNewLine work if
// last line contains whitespaces") removed the old "last line is empty or
// whitespace-only -> return undefined" guard. The helper is therefore
// unconditional: it always produces an insertion of `model.getEOL()` at
// `(getLineCount(), getLineMaxColumn(getLineCount()))`. Consequences:
//   * a document that already ends with a terminator gets a second one
//     (`"abc\n"` -> `"abc\n\n"`, `"abc\r\n"` -> `"abc\r\n\r\n"`);
//   * a whitespace-only last line receives the terminator after the whitespace
//     (`"abc\n   "` -> `"abc\n   \n"`, the case #324194 fixed);
//   * an empty document becomes `"\n"`.
//
// The command layer (see `MonacoEditorController._insertFinalNewLine`) supplies
// the undo stops and the tracked selection; this file owns only the pure edit
// geometry so it can be unit-tested without a widget.

import '../textbuffer/document.dart';

/// The single edit produced by [insertFinalNewLineEdit].
///
/// Upstream represents it as `ISingleEditOperation`:
/// `EditOperation.insert(new Position(lineCount, getLineMaxColumn(lineCount)),
/// model.getEOL())`.
class InsertFinalNewLineEdit {
  const InsertFinalNewLineEdit({
    required this.lineNumber,
    required this.column,
    required this.text,
  });

  /// 1-based line of the insertion point (always the last line).
  final int lineNumber;

  /// 1-based column of the insertion point (the last line's max column).
  final int column;

  /// The text to insert: the model's EOL (`\n`, `\r\n` or `\r`).
  final String text;
}

/// The edit for `editor.action.insertFinalNewLine`.
///
/// Unconditional, matching upstream HEAD: there is no "already terminated" or
/// "empty document" guard.
InsertFinalNewLineEdit insertFinalNewLineEdit(Document model) {
  final int lineCount = model.getLineCount();
  return InsertFinalNewLineEdit(
    lineNumber: lineCount,
    column: model.getLineMaxColumn(lineCount),
    text: model.getEOL(),
  );
}
