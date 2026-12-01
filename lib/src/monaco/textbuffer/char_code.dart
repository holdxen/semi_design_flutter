// Port of the subset of vscode `src/vs/base/common/charCode.ts` that
// vscode-textbuffer uses.
//
// Only the three constants the piece tree and EOL counter read are ported. The
// TS file defines ~400 of them; the rest arrive with whichever later module
// needs them (see the v2 plan's "no speculative porting" rule).

/// 1:1: `export const CharCode` — the subset used by the text buffer.
abstract final class CharCode {
  static const int tab = 9; // 0x09
  static const int lineFeed = 10; // 0x0a
  static const int carriageReturn = 13; // 0x0d
}
