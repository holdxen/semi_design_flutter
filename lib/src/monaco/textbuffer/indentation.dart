// Port of vscode `src/vs/editor/common/core/misc/indentation.ts`.
//
// Upstream lives in `common/core/misc`; it is grouped with the textbuffer
// helpers here because `TextModel.normalizeIndentation` is the only caller in
// this port's current layer set. The algorithm is unchanged: measure the
// leading whitespace in "spaces", then re-emit it as tabs and/or spaces
// according to the model's `insertSpaces`/`indentSize` options.

import 'model_types.dart' show firstNonWhitespaceIndex;

/// 1:1: `CursorColumns.nextRenderTabStop` / `nextIndentTabStop`.
///
/// `visibleColumn` is 0-based.
int nextRenderTabStop(int visibleColumn, int tabSize) =>
    visibleColumn + tabSize - visibleColumn % tabSize;

/// 1:1: `nextIndentTabStop` — identical to [nextRenderTabStop] upstream.
int nextIndentTabStop(int visibleColumn, int indentSize) =>
    nextRenderTabStop(visibleColumn, indentSize);

/// 1:1: `_normalizeIndentationFromWhitespace`.
String _normalizeIndentationFromWhitespace(
    String str, int indentSize, bool insertSpaces) {
  int spacesCnt = 0;
  for (int i = 0; i < str.length; i++) {
    if (str.codeUnitAt(i) == 0x09 /* \t */) {
      spacesCnt = nextIndentTabStop(spacesCnt, indentSize);
    } else {
      spacesCnt++;
    }
  }

  final StringBuffer result = StringBuffer();
  if (!insertSpaces) {
    final int tabsCnt = spacesCnt ~/ indentSize;
    spacesCnt = spacesCnt % indentSize;
    for (int i = 0; i < tabsCnt; i++) {
      result.write('\t');
    }
  }

  for (int i = 0; i < spacesCnt; i++) {
    result.write(' ');
  }

  return result.toString();
}

/// 1:1: `normalizeIndentation(str, indentSize, insertSpaces)`.
///
/// Only the leading whitespace run is rewritten; the rest of the string is
/// copied verbatim.
String normalizeIndentation(String str, int indentSize, bool insertSpaces) {
  int firstNonWhitespace = firstNonWhitespaceIndex(str);
  if (firstNonWhitespace == -1) {
    firstNonWhitespace = str.length;
  }
  return _normalizeIndentationFromWhitespace(
          str.substring(0, firstNonWhitespace), indentSize, insertSpaces) +
      str.substring(firstNonWhitespace);
}
