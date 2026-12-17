// Offset <-> Position helpers for the HTML language core.
//
// Port of `vscode-languageserver-textdocument`'s line-offset table, the same
// helper `vscode-html-languageservice@5.2.0` uses through `TextDocument`
// (`document.positionAt(offset)` / `document.offsetAt(position)` /
// `document.lineCount`). Lines are split on CR, LF and CRLF, and positions are
// 1-based like the rest of this package (`Position`/`Range`).
//
// Offsets are UTF-16 code-unit offsets (Dart `String` indices), matching
// JavaScript `String` offsets: upstream `TextDocument.positionAt` returns
// LSP character positions that count UTF-16 code units, so an emoji spans two
// columns (the reference capture records this, see `offsets` in
// `upstream_html_reference.json`).
//
// This file is pure Dart: no Flutter, no editor controller, no `Document`.

import '../../textbuffer/position.dart';

/// A read-only text snapshot with LSP-compatible line/column math.
class HtmlTextDocument {
  HtmlTextDocument(this.text) : _lineOffsets = _computeLineOffsets(text);

  /// The snapshot text.
  final String text;

  final List<int> _lineOffsets;

  int get length => text.length;

  /// Number of lines. A trailing line break starts a final empty line, like
  /// LSP/VS Code documents do.
  int get lineCount => _lineOffsets.length;

  /// Converts a UTF-16 [offset] into a 1-based [Position].
  ///
  /// Offsets outside `[0, text.length]` are clamped, matching upstream
  /// `positionAt`.
  Position positionAt(int offset) {
    final int clamped = offset < 0
        ? 0
        : (offset > text.length ? text.length : offset);
    int low = 0;
    int high = _lineOffsets.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (_lineOffsets[mid] > clamped) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    final int line = low - 1;
    return Position(line + 1, clamped - _lineOffsets[line] + 1);
  }

  /// Converts a 1-based [position] into a UTF-16 offset.
  ///
  /// Lines past the end map to `text.length`; columns are clamped to the line
  /// (including its line break, matching upstream `offsetAt`).
  int offsetAt(Position position) {
    final int line = position.lineNumber - 1;
    if (line >= _lineOffsets.length) return text.length;
    if (line < 0) return 0;
    final int lineOffset = _lineOffsets[line];
    final int nextLineOffset = line + 1 < _lineOffsets.length
        ? _lineOffsets[line + 1]
        : text.length;
    final int character = position.column - 1;
    final int offset = lineOffset + character;
    if (offset < lineOffset) return lineOffset;
    if (offset > nextLineOffset) return nextLineOffset;
    return offset;
  }

  /// Offset at which 1-based [lineNumber] starts; clamps to the document.
  int lineStartOffset(int lineNumber) {
    final int index = lineNumber - 1;
    if (index < 0) return 0;
    if (index >= _lineOffsets.length) return text.length;
    return _lineOffsets[index];
  }

  /// End offset of 1-based [lineNumber] (before its line break), clamped.
  int lineEndOffset(int lineNumber) {
    final int index = lineNumber - 1;
    if (index < 0) return 0;
    if (index >= _lineOffsets.length) return text.length;
    if (index + 1 < _lineOffsets.length) {
      int end = _lineOffsets[index + 1];
      if (end > 0 && text.codeUnitAt(end - 1) == 10) end--;
      if (end > 0 && text.codeUnitAt(end - 1) == 13) end--;
      return end;
    }
    return text.length;
  }

  static List<int> _computeLineOffsets(String text) {
    final List<int> result = <int>[0];
    for (int i = 0; i < text.length; i++) {
      final int ch = text.codeUnitAt(i);
      if (ch == 13 || ch == 10) {
        if (ch == 13 && i + 1 < text.length && text.codeUnitAt(i + 1) == 10) {
          i++;
        }
        result.add(i + 1);
      }
    }
    return result;
  }
}
