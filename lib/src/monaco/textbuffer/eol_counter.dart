// Port of vscode `src/vs/editor/common/core/misc/eolCounter.ts`.
//
// 1:1 port. `countEOL` answers three questions about a chunk of text at once:
// how many line breaks it contains, how long its first line is, and how far the
// last line starts — plus a bitmask of which EOL forms appeared.
//
// Dart differences:
//  * TS returns a 4-tuple; Dart returns a record with named fields (same arity
//    and order, but callers can read `result.firstLineLength`).
//  * `StringEOL` is a `const enum` in TS; Dart has no such thing, so it becomes
//    an `abstract final class` of ints. The bitmask arithmetic in `eol |=` is
//    preserved exactly.

import 'char_code.dart';

/// 1:1: `export const enum StringEOL`.
abstract final class StringEOL {
  static const int unknown = 0;
  static const int lf = 1;
  static const int crlf = 2;

  /// A lone `\r` (neither followed by `\n` nor preceded by it).
  static const int invalid = 3;
}

/// 1:1: `countEOL(text)`.
///
/// Returns `(eolCount, firstLineLength, lastLineStart, eol)`.
({int eolCount, int firstLineLength, int lastLineLength, int eol}) countEOL(
    String text) {
  int eolCount = 0;
  int firstLineLength = 0;
  int lastLineStart = 0;
  int eol = StringEOL.unknown;
  final int len = text.length;

  for (int i = 0; i < len; i++) {
    final int chr = text.codeUnitAt(i);

    if (chr == CharCode.carriageReturn) {
      if (eolCount == 0) {
        firstLineLength = i;
      }
      eolCount++;
      if (i + 1 < len && text.codeUnitAt(i + 1) == CharCode.lineFeed) {
        // \r\n... case
        eol |= StringEOL.crlf;
        i++; // skip \n
      } else {
        // \r... case
        eol |= StringEOL.invalid;
      }
      lastLineStart = i + 1;
    } else if (chr == CharCode.lineFeed) {
      // \n... case
      eol |= StringEOL.lf;
      if (eolCount == 0) {
        firstLineLength = i;
      }
      eolCount++;
      lastLineStart = i + 1;
    }
  }

  if (eolCount == 0) {
    firstLineLength = text.length;
  }

  return (
    eolCount: eolCount,
    firstLineLength: firstLineLength,
    lastLineLength: text.length - lastLineStart,
    eol: eol,
  );
}
