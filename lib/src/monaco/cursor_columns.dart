// Pure ports of the two column helpers that live outside the visible-column
// pair already ported in `controller/goto_line.dart`:
//
//  * `CursorColumns.toStatusbarColumn` (`common/core/cursorColumns.ts:61-77`):
//    the value the status bar's "Col" cell shows (`codeEditorWidget.ts:
//    655-661`).
//  * `MouseTargetFactory._getMouseColumn` (`browser/controller/mouseTarget.ts:
//    866-872`): the 1-based mouse column a click maps to when the hit test
//    cannot take the position's visible column.
//
// Both are pure functions so the controller and the view can share them and
// the upstream oracles can run without a widget.

import 'textbuffer/indentation.dart' show nextRenderTabStop;

/// 1:1: `CursorColumns.toStatusbarColumn` (`cursorColumns.ts:61-77`).
///
/// Returns the value to display as "Col" in the status bar: the code points
/// of [lineContent] before [column] — a *code point* walk over the truncated
/// UTF-16 prefix (`strings.CodePointIterator`, `strings.ts:552-587`, i.e. no
/// grapheme clustering, unlike `visibleColumnFromColumn`'s `GraphemeIterator`)
/// — with every tab advancing to the next render tab stop and every other
/// code point (CJK and emoji included) counting exactly one, then `+ 1` for
/// the 1-based result.
///
/// [column] is a 1-based model column: values past the line end read the
/// whole line (upstream's `lineContent.substring(0, Math.min(column - 1,
/// length))`), values `<= 1` read nothing.
int toStatusbarColumn(String lineContent, int column, int tabSize) {
  final int limit = (column - 1).clamp(0, lineContent.length);
  int result = 0;
  int offset = 0;
  while (offset < limit) {
    // `getNextCodePoint(str, len, offset)` (`strings.ts:527-536`): a
    // surrogate pair fully inside the prefix counts once, a pair split by the
    // prefix leaves its lone high surrogate counting once; the iterator then
    // steps 2 units for supplementary code points, else 1 (`strings.ts:
    // 578-582`).
    final int codePoint = _codePointAt(lineContent, offset, limit);
    offset += codePoint > 0xFFFF ? 2 : 1;
    if (codePoint == 0x09) {
      // `CursorColumns.nextRenderTabStop` (`cursorColumns.ts:92-94`), already
      // ported as `textbuffer/indentation.dart`'s helper.
      result = nextRenderTabStop(result, tabSize);
    } else {
      result += 1;
    }
  }
  return result + 1;
}

/// 1:1: `MouseTargetFactory._getMouseColumn` (`mouseTarget.ts:866-872`).
///
/// Returns the 1-based mouse column for a click [mouseContentHorizontalOffset]
/// pixels right of the content origin — upstream's
/// `scrollLeft + relativePos.x - layoutInfo.contentLeft` (`mouseTarget.ts:
/// 407`) — in cells of [typicalHalfwidthCharacterWidth]
/// (`fontInfo.typicalHalfwidthCharacterWidth`, the measured width of `'n'`:
/// `fontMeasurements.ts:183`). Negative offsets answer 1
/// (`mouseTarget.ts:867-869`).
///
/// `BareHitTestRequest` builds it once per event (`mouseTarget.ts:413`) and
/// the per-target `_getMouseColumn(position)` returns it verbatim whenever the
/// resolved position sits at or past the line's max column
/// (`mouseTarget.ts:466-472`); `CoreNavigationCommands.ColumnSelect` then
/// converts it to a 0-based visible column with `- 1`
/// (`coreCommands.ts:470-471`).
int mouseTargetMouseColumn(
  double mouseContentHorizontalOffset,
  double typicalHalfwidthCharacterWidth,
) {
  if (mouseContentHorizontalOffset < 0) return 1;
  // JS `Math.round` rounds half up; Dart's `round()` rounds half away from
  // zero. Every offset that reaches this line is `>= 0`, where the two agree.
  final int chars =
      (mouseContentHorizontalOffset / typicalHalfwidthCharacterWidth).round();
  return chars + 1;
}

/// The UTF-16 code point at [offset] when the iterator's view stops at
/// [limit] — `getNextCodePoint` (`strings.ts:527-536`); same shape as the
/// private helper `goto_line.dart:311-321` (that file is not editable here,
/// so the 8-line body is mirrored rather than imported).
int _codePointAt(String text, int offset, int limit) {
  final int first = text.codeUnitAt(offset);
  if (first >= 0xD800 && first <= 0xDBFF && offset + 1 < limit) {
    final int second = text.codeUnitAt(offset + 1);
    if (second >= 0xDC00 && second <= 0xDFFF) {
      return 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00);
    }
  }
  return first;
}
