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
