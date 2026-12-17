import '../controller/editor_options.dart' show MonacoMatchBrackets;
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';

bool _isOpen(int c) => c == 0x28 || c == 0x5B || c == 0x7B;
bool _isClose(int c) => c == 0x29 || c == 0x5D || c == 0x7D;

int _matchingClose(int open) => switch (open) {
  0x28 => 0x29,
  0x5B => 0x5D,
  0x7B => 0x7D,
  _ => -1,
};

int _matchingOpen(int close) => switch (close) {
  0x29 => 0x28,
  0x5D => 0x5B,
  0x7D => 0x7B,
  _ => -1,
};

/// Returns the matching bracket pair adjacent to [position], if any.
///
/// This is the simple structural scan (no token awareness): it matches the
/// bracket at the caret, or immediately before it, across lines.
({Position open, Position close})? findMatchingBrackets(
  Document document,
  Position position,
) {
  final String text = document.getValue();
  final int length = text.length;
  final int offset = document
      .getOffsetAt(position.lineNumber, position.column)
      .clamp(0, length);

  int? bracketOffset;
  if (offset < length &&
      (_isOpen(text.codeUnitAt(offset)) || _isClose(text.codeUnitAt(offset)))) {
    bracketOffset = offset;
  } else if (offset > 0 &&
      (_isOpen(text.codeUnitAt(offset - 1)) ||
          _isClose(text.codeUnitAt(offset - 1)))) {
    bracketOffset = offset - 1;
  }
  if (bracketOffset == null) return null;

  final int bracket = text.codeUnitAt(bracketOffset);
  if (_isOpen(bracket)) {
    final int close = _matchingClose(bracket);
    int depth = 0;
    for (int i = bracketOffset; i < length; i++) {
      final int c = text.codeUnitAt(i);
      if (c == bracket) {
        depth++;
      } else if (c == close) {
        depth--;
        if (depth == 0) {
          return (
            open: document.getPositionAt(bracketOffset),
            close: document.getPositionAt(i),
          );
        }
      }
    }
    return null;
  }

  final int open = _matchingOpen(bracket);
  int depth = 0;
  for (int i = bracketOffset; i >= 0; i--) {
    final int c = text.codeUnitAt(i);
    if (c == bracket) {
      depth++;
    } else if (c == open) {
      depth--;
      if (depth == 0) {
        return (
          open: document.getPositionAt(i),
          close: document.getPositionAt(bracketOffset),
        );
      }
    }
  }
  return null;
}

/// Returns the innermost bracket pair that *encloses* [position], if any.
///
/// 1:1 semantics with upstream `BracketPairs.findEnclosingBrackets`: the pair's
/// open bracket ends at or before the position and its close bracket starts at
/// or after it. The returned positions are the bracket characters themselves
/// (`open` is the `(`/`[`/`{` position, `close` the `)`/`]`/`}` position).
///
/// The scan is structural (no token awareness) and O(n) in the document size;
/// it looks left for the nearest unmatched opener of each bracket type and
/// keeps the pair with the largest opener offset (the innermost one).
({Position open, Position close})? findEnclosingBrackets(
  Document document,
  Position position,
) {
  final String text = document.getValue();
  final int length = text.length;
  final int offset =
      document.getOffsetAt(position.lineNumber, position.column).clamp(0, length);
  int? bestOpen;
  int? bestClose;
  for (final int opener in const <int>[0x28, 0x5B, 0x7B]) {
    final int closer = _matchingClose(opener);
    int depth = 0;
    int? openIndex;
    for (int i = offset - 1; i >= 0; i--) {
      final int c = text.codeUnitAt(i);
      if (c == closer) {
        depth++;
        continue;
      }
      if (c == opener) {
        if (depth == 0) {
          openIndex = i;
          break;
        }
        depth--;
      }
    }
    if (openIndex == null) continue;
    final int closeIndex = _matchingIndex(text, openIndex);
    if (closeIndex < 0 || closeIndex < offset) continue;
    if (bestOpen == null || openIndex > bestOpen) {
      bestOpen = openIndex;
      bestClose = closeIndex;
    }
  }
  if (bestOpen == null || bestClose == null) return null;
  return (
    open: document.getPositionAt(bestOpen),
    close: document.getPositionAt(bestClose),
  );
}

/// Returns the first bracket (open or close) at or after [position], if any.
///
/// 1:1 semantics with upstream `BracketPairs.findNextBracket` for the bracket
/// set this editor recognizes; used as the last fallback of Go to Bracket and
/// Select to Bracket.
Position? findNextBracket(Document document, Position position) {
  final String text = document.getValue();
  final int length = text.length;
  final int offset =
      document.getOffsetAt(position.lineNumber, position.column).clamp(0, length);
  for (int i = offset; i < length; i++) {
    final int c = text.codeUnitAt(i);
    if (_isOpen(c) || _isClose(c)) return document.getPositionAt(i);
  }
  return null;
}

/// Bracket pair to highlight for the current cursor, mirroring upstream
/// `BracketMatchingController._recomputeBrackets` with the `matchBrackets`
/// option: `never` highlights nothing, `near` only the bracket the cursor is
/// next to, and `always` falls back to the enclosing pair when the cursor is
/// not next to a bracket.
({Position open, Position close})? matchingBracketsForHighlight(
  Document document,
  Position position,
  MonacoMatchBrackets matchBrackets,
) {
  switch (matchBrackets) {
    case MonacoMatchBrackets.never:
      return null;
    case MonacoMatchBrackets.near:
      return findMatchingBrackets(document, position);
    case MonacoMatchBrackets.always:
      return findMatchingBrackets(document, position) ??
          findEnclosingBrackets(document, position);
  }
}

/// Index of the bracket matching the bracket at [bracketOffset], or -1.
int _matchingIndex(String text, int bracketOffset) {
  final int bracket = text.codeUnitAt(bracketOffset);
  if (_isOpen(bracket)) {
    final int close = _matchingClose(bracket);
    int depth = 0;
    for (int i = bracketOffset; i < text.length; i++) {
      final int c = text.codeUnitAt(i);
      if (c == bracket) {
        depth++;
      } else if (c == close) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }
  if (_isClose(bracket)) {
    final int open = _matchingOpen(bracket);
    int depth = 0;
    for (int i = bracketOffset; i >= 0; i--) {
      final int c = text.codeUnitAt(i);
      if (c == bracket) {
        depth++;
      } else if (c == open) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }
  return -1;
}
