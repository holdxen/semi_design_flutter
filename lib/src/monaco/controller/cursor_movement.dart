// Caret movement as pure functions.
//
// Every arrow key is a coordinate transform: "given this position and this document, what
// is the next position". Nothing here touches a widget, a canvas, or the undo stack, which
// is why the whole keyboard surface can be tested by calling functions.
//
// Reference: `cursorMoveCommands.ts` / `cursorCommon.ts` in vscode. The port keeps the two
// rules that make VS Code's arrow keys feel right and that are easy to get wrong:
//
//   * **Column memory.** Moving up from a long line onto a short one and back down must
//     land where the caret started, not at the short line's end. VS Code records the
//     preferred column and reuses it while the caret moves vertically.
//   * **Home/End are display-column aware.** The "home" of an indented line is its first
//     non-whitespace character, and pressing Home there a second time goes to column 1.
//
// What is not here: selection. These functions move a caret; extending a selection is the
// same transforms plus "keep the anchor", which belongs to the widget that owns the anchor.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/strings.dart' show nextCharLength, prevCharLength;
import '../textbuffer/word_character_classifier.dart';

/// The movement intents a keyboard can express.
///
/// Grouped as one enum rather than a function per key so a keybinding map is a table
/// lookup and a test can iterate every intent.
enum CursorMove {
  left,
  right,
  up,
  down,
  lineStart,
  lineEnd,
  /// `cursorEnd`: end of the current *wrapped view line* when wrapped, then
  /// the model line end on the next press. Unlike [lineEnd] (`cursorLineEnd`)
  /// this depends on the attached ViewModel.
  cursorEnd,
  lineStartNonWhitespace,
  wordLeft,
  wordRight,
  wordLeftSelect,
  wordRightSelect,
  documentStart,
  documentEnd,
  pageUp,
  pageDown,
}

/// 1:1: `CursorState`'s column-memory half.
///
/// Mutable and stateful on purpose: it is the only part of movement that cannot be a pure
/// function, because "remember where I was" is history. A widget holds one of these next to
/// its caret.
class CursorColumnMemory {
  int? _preferredColumn;

  /// The column to try when moving vertically, or null when there is none.
  int? get preferredColumn => _preferredColumn;

  /// Forgets the remembered column. Called when the caret moves horizontally, because a
  /// horizontal move replaces the vertical goal.
  void clear() => _preferredColumn = null;

  /// Records [column] as the vertical goal.
  void remember(int column) => _preferredColumn = column;
}

/// Applies [move] to [position] and returns the new position.
///
/// [memory] is updated in place: a vertical move records its column, a horizontal move
/// clears it.
///
/// [viewportLines] is how many rows fit on screen, for page moves; a value of 0 makes
/// [CursorMove.pageUp] / [CursorMove.pageDown] behave like a single line.
Position moveCursor(
  Document document,
  Position position, {
  required CursorMove move,
  CursorColumnMemory? memory,
  int viewportLines = 0,
  String wordSeparators = usualWordSeparators,
  bool wordStartFast = true,
}) {
  final int lineCount = document.getLineCount();
  final int line = position.lineNumber.clamp(1, lineCount);
  final int maxColumn = document.getLineMaxColumn(line);
  final int column = position.column.clamp(1, maxColumn);

  switch (move) {
    // -------------------------------------------------------------------------
    // Horizontal
    // -------------------------------------------------------------------------
    case CursorMove.left:
      memory?.clear();
      if (column > 1) {
        final String content = document.getLineContent(line);
        final int length = prevCharLength(content, column - 1);
        return Position(line, column - length);
      }
      if (line > 1) {
        final int previousLine = line - 1;
        return Position(previousLine, document.getLineMaxColumn(previousLine));
      }
      return Position(line, column);

    case CursorMove.right:
      memory?.clear();
      if (column < maxColumn) {
        final String content = document.getLineContent(line);
        final int length = nextCharLength(content, column - 1);
        return Position(line, column + (length < 1 ? 1 : length));
      }
      if (line < lineCount) return Position(line + 1, 1);
      return Position(line, column);

    case CursorMove.wordLeft:
      memory?.clear();
      return _seekWord(
        document,
        Position(line, column),
        forward: false,
        wordSeparators: wordSeparators,
        wordStartFast: wordStartFast,
      );

    case CursorMove.wordRight:
      memory?.clear();
      return _seekWord(
        document,
        Position(line, column),
        forward: true,
        wordSeparators: wordSeparators,
      );

    // Select variants move identically; the difference is what the caller does with the
    // returned position, so they are aliases here rather than duplicated logic.
    case CursorMove.wordLeftSelect:
      memory?.clear();
      return _seekWord(
        document,
        Position(line, column),
        forward: false,
        wordSeparators: wordSeparators,
        wordStartFast: wordStartFast,
      );

    case CursorMove.wordRightSelect:
      memory?.clear();
      return _seekWord(
        document,
        Position(line, column),
        forward: true,
        wordSeparators: wordSeparators,
      );

    // -------------------------------------------------------------------------
    // Vertical
    // -------------------------------------------------------------------------
    case CursorMove.up:
      return _moveVertically(document, line, column, -1, memory);

    case CursorMove.down:
      return _moveVertically(document, line, column, 1, memory);

    case CursorMove.pageUp:
      return _moveVertically(
        document,
        line,
        column,
        -(viewportLines < 1 ? 1 : viewportLines),
        memory,
      );

    case CursorMove.pageDown:
      return _moveVertically(
        document,
        line,
        column,
        viewportLines < 1 ? 1 : viewportLines,
        memory,
      );

    // -------------------------------------------------------------------------
    // Line bounds
    // -------------------------------------------------------------------------
    case CursorMove.lineStart:
      memory?.clear();
      return Position(line, 1);

    case CursorMove.lineEnd:
    case CursorMove.cursorEnd:
      // Without a ViewModel `cursorEnd` cannot know wrapped rows, so it lands
      // at the model line end (the controller replaces this with a
      // ViewModel-aware mover when a view is attached).
      memory?.clear();
      return Position(line, maxColumn);

    case CursorMove.lineStartNonWhitespace:
      memory?.clear();
      // Toggle: from the first non-whitespace column, Home goes to column 1. This is why
      // it is not simply "first non-whitespace" — pressing Home twice must leave the line.
      final int firstNonWhitespace = _firstNonWhitespaceColumn(document, line);
      final int target = firstNonWhitespace == 0 ? 1 : firstNonWhitespace;
      return Position(line, column == target ? 1 : target);

    // -------------------------------------------------------------------------
    // Document bounds
    // -------------------------------------------------------------------------
    case CursorMove.documentStart:
      memory?.clear();
      return const Position(1, 1);

    case CursorMove.documentEnd:
      memory?.clear();
      return Position(lineCount, document.getLineMaxColumn(lineCount));
  }
}

/// Moves [delta] lines and restores the preferred column, clamped to the target line.
///
/// The clamp is what makes column memory observable: going up from column 40 onto a
/// 10-character line lands at column 11, but the *remembered* column stays 40, so going
/// back down returns to 40.
Position _moveVertically(
  Document document,
  int line,
  int column,
  int delta,
  CursorColumnMemory? memory,
) {
  final int lineCount = document.getLineCount();
  final int targetLine = (line + delta).clamp(1, lineCount);

  final int goal = memory?.preferredColumn ?? column;
  memory?.remember(goal);

  // A vertical move that cannot move (already at the edge) still records the goal, so a
  // later home/end does not inherit a stale one.
  final int targetMax = document.getLineMaxColumn(targetLine);
  return Position(targetLine, goal.clamp(1, targetMax));
}

/// Finds the next word boundary in [forward] direction.
///
/// 1:1: `moveWordLeft` / `moveWordRight`. The rule is a two-phase skip, expressed once
/// per direction rather than as a shared loop with a direction flag, because the two
/// directions read very differently and a shared loop got the boundary conditions wrong
/// on the first attempt.
///
/// **Right** from a position: skip the run of characters that share the class of the
/// character *after* the caret, then skip whitespace, and stop.
///
///     "foo bar":  from 1 -> 5   (skip `foo`, skip the space, stop at `b`)
///                 from 5 -> 9   (skip `bar`, then whitespace, stop at end)
///
/// **Left** from a position: skip whitespace to the left, then skip the run of characters
/// that share the class of the character *before* the caret, and stop.
///
///     "foo bar":  from 8 -> 5   (skip nothing, skip `bar`, stop at `b`)
///                 from 5 -> 1   (skip the space, skip `foo`, stop at `f`)
///
/// A punctuation run is its own class, which is why `"foo.bar"` from the end stops at `.`
/// rather than running all the way to `f`.
Position _seekWord(
  Document document,
  Position position, {
  required bool forward,
  required String wordSeparators,
  bool wordStartFast = true,
}) {
  final WordCharacterClassifier classifier = getMapForWordSeparators(
    wordSeparators,
  );

  int line = position.lineNumber;
  int column = position.column;

  if (forward) {
    return _seekWordForward(document, classifier, line, column);
  }
  return _seekWordBackward(
    document,
    classifier,
    line,
    column,
    wordStartFast: wordStartFast,
  );
}

Position _seekWordForward(
  Document document,
  WordCharacterClassifier classifier,
  int line,
  int column,
) {
  final int lineCount = document.getLineCount();

  while (true) {
    final String text = document.getLineContent(line);

    // At the line's end the break is itself a boundary, so the next line's first column
    // is where the caret lands. Returning here rather than continuing is what stops a
    // second word from being swallowed: from the end of `foo` in "foo\nbar" the answer is
    // `bar`'s start, not its end.
    if (column - 1 >= text.length) {
      if (line >= lineCount) return Position(line, column);
      return Position(line + 1, 1);
    }

    // Phase 1: skip characters of the class the caret currently sits on.
    final int firstClass = classifier.get(text.codeUnitAt(column - 1));
    while (column - 1 < text.length &&
        classifier.get(text.codeUnitAt(column - 1)) == firstClass &&
        firstClass != WordCharacterClass.whitespace) {
      column++;
    }

    // Reached the end after phase 1: the line break is the boundary.
    if (column - 1 >= text.length) {
      if (line >= lineCount) return Position(line, column);
      return Position(line + 1, 1);
    }

    // Phase 2: skip whitespace, then stop at the first non-whitespace character.
    while (column - 1 < text.length &&
        classifier.get(text.codeUnitAt(column - 1)) ==
            WordCharacterClass.whitespace) {
      column++;
    }

    if (column - 1 >= text.length) {
      if (line >= lineCount) return Position(line, column);
      return Position(line + 1, 1);
    }

    return Position(line, column);
  }
}

Position _seekWordBackward(
  Document document,
  WordCharacterClassifier classifier,
  int line,
  int column, {
  bool wordStartFast = true,
}) {
  while (true) {
    // At the line's start, upstream `moveWordLeft` first jumps to the end of
    // the previous line and then continues searching for a word boundary, so
    // word-left from column 1 lands on the previous word's start instead of
    // stopping at the previous line's end.
    if (column - 1 <= 0) {
      if (line <= 1) return Position(line, 1);
      line = line - 1;
      column = document.getLineMaxColumn(line);
      continue;
    }

    final String text = document.getLineContent(line);

    // Phase 1: skip whitespace to the left.
    while (column - 1 > 0 &&
        classifier.get(text.codeUnitAt(column - 2)) ==
            WordCharacterClass.whitespace) {
      column--;
    }

    // Phase 2: skip the run of one class, then stop.
    if (column - 1 > 0) {
      final int targetClass = classifier.get(text.codeUnitAt(column - 2));
      final int runEnd = column;
      while (column - 1 > 0 &&
          classifier.get(text.codeUnitAt(column - 2)) == targetClass) {
        column--;
      }
      // 1:1: `WordStartFast` skips a single separator followed by a regular
      // character (so `foo.bar` from after the `.` lands before `foo`).
      if (wordStartFast &&
          targetClass == WordCharacterClass.wordSeparator &&
          runEnd - column == 1 &&
          column > 1 &&
          classifier.get(text.codeUnitAt(column - 2)) ==
              WordCharacterClass.regular) {
        column--;
        while (column - 1 > 0 &&
            classifier.get(text.codeUnitAt(column - 2)) ==
                WordCharacterClass.regular) {
          column--;
        }
      }
    }

    return Position(line, column);
  }
}

/// The column of the first non-whitespace character, or 0 for a blank line.
///
/// `TextModel` has this as a method; `Document` does not, and movement only needs the
/// document (so it can be a pure function of the buffer).
int _firstNonWhitespaceColumn(Document document, int line) {
  final String text = document.getLineContent(line);
  for (int i = 0; i < text.length; i++) {
    final int c = text.codeUnitAt(i);
    if (c != 0x20 /* space */ && c != 0x09 /* tab */ ) return i + 1;
  }
  return 0;
}

/// The word around [position], or null when there is no word there.
///
/// Used by double-click. "Around" is decided by the character the caret sits *on or
/// after*: clicking a glyph selects that glyph's word, which is what makes a double click
/// on the right half of a letter still select it.
///
/// A position on whitespace or punctuation selects that run, not a neighbouring word.
/// VS Code does the same: double-clicking a space selects the space, and clicking `.` in
/// `foo.bar` selects the dot.
///
/// Returns null when the position is past the end of a line, where there is no character
/// to belong to.
PositionRange? wordRangeAt(
  Document document,
  Position position, {
  String wordSeparators = usualWordSeparators,
}) {
  final int lineCount = document.getLineCount();
  final int line = position.lineNumber.clamp(1, lineCount);
  final String text = document.getLineContent(line);

  // The character looked at: the one the caret is on. Column N indexes text[N-1], and a
  // caret at maxColumn sits past the last character.
  int index = position.column.clamp(1, text.length + 1) - 1;
  if (index >= text.length) return null;

  final WordCharacterClassifier classifier = getMapForWordSeparators(
    wordSeparators,
  );

  // A selection must not span two classes: `foo` and `.` are separate runs even though
  // both are non-whitespace.
  final int targetClass = classifier.get(text.codeUnitAt(index));
  if (targetClass == WordCharacterClass.whitespace) {
    // Select the whole whitespace run.
    int start = index;
    int end = index;
    while (start > 0 &&
        classifier.get(text.codeUnitAt(start - 1)) ==
            WordCharacterClass.whitespace) {
      start--;
    }
    while (end + 1 < text.length &&
        classifier.get(text.codeUnitAt(end + 1)) ==
            WordCharacterClass.whitespace) {
      end++;
    }
    return PositionRange(Position(line, start + 1), Position(line, end + 2));
  }

  int start = index;
  int end = index;
  while (start > 0 &&
      classifier.get(text.codeUnitAt(start - 1)) == targetClass) {
    start--;
  }
  while (end + 1 < text.length &&
      classifier.get(text.codeUnitAt(end + 1)) == targetClass) {
    end++;
  }

  return PositionRange(Position(line, start + 1), Position(line, end + 2));
}

/// The whole line around [position], including its line break.
///
/// Used by triple-click. The end is the *next* line's start when a next line exists, so the
/// newline is included — selecting a line and copying it must produce a newline, or pasting
/// would splice two lines together.
PositionRange lineRangeAt(Document document, Position position) {
  final int lineCount = document.getLineCount();
  final int line = position.lineNumber.clamp(1, lineCount);

  if (line < lineCount) {
    return PositionRange(Position(line, 1), Position(line + 1, 1));
  }
  // The last line has no break to include.
  return PositionRange(
    Position(line, 1),
    Position(line, document.getLineMaxColumn(line)),
  );
}

/// A pair of positions with a start and an end, in document order.
///
/// Deliberately not a `Range`: a `Range` collapses to its two corners and forgets which one
/// the caret should be at. A word selection puts the caret at the *end* (so typing replaces
/// the word), while the anchor stays at the start.
class PositionRange {
  const PositionRange(this.start, this.end);

  final Position start;
  final Position end;

  @override
  bool operator ==(Object other) =>
      other is PositionRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'PositionRange($start..$end)';
}
