// Pure behaviour for the `caretOperations` contrib family.
//
// Ports the position helpers used by `contrib/caretOperations/browser/
// transpose.ts` (`MoveOperations.leftPosition` / `rightPosition` from
// `common/cursor/cursorMoveOperations.ts`) plus the range calculation for
// `editor.action.transposeLetters`. The controller turns the returned edit
// into a model change and a cursor state.

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show nextCharLength, prevCharLength;

/// 1:1: `MoveOperations.leftPosition`.
///
/// Steps one grapheme cluster to the left; at the start of a line it wraps to
/// the end of the previous line, and at the start of the file it stays put.
Position moveLeftPosition(Document model, Position position) {
  if (position.column > 1) {
    return position.delta(
      deltaColumn: -prevCharLength(
        model.getLineContent(position.lineNumber),
        position.column - 1,
      ),
    );
  }
  if (position.lineNumber > 1) {
    final int newLineNumber = position.lineNumber - 1;
    return Position(newLineNumber, model.getLineMaxColumn(newLineNumber));
  }
  return position;
}

/// 1:1: `MoveOperations.rightPosition` (the non-atomic-tab variant).
///
/// Steps one grapheme cluster to the right; at the end of a line it wraps to
/// column 1 of the next line, and at the end of the file it stays put.
Position moveRightPosition(Document model, int lineNumber, int column) {
  if (column < model.getLineMaxColumn(lineNumber)) {
    column =
        column + nextCharLength(model.getLineContent(lineNumber), column - 1);
  } else if (lineNumber < model.getLineCount()) {
    lineNumber = lineNumber + 1;
    column = 1;
  }
  return Position(lineNumber, column);
}

/// The range and replacement for transposing the letters around one empty
/// selection, or null when upstream would skip this cursor.
class TransposeLettersEdit {
  const TransposeLettersEdit({
    required this.start,
    required this.end,
    required this.replacement,
    required this.cursor,
  });

  final Position start;
  final Position end;
  final String replacement;

  /// Post-edit cursor position: the end of [replacement].
  final Position cursor;
}

/// 1:1: `TransposeLettersAction`'s per-selection edit calculation.
///
/// At the end of a line this transposes the two characters before the cursor
/// (wrapping across the line break at column 1 of a following line); elsewhere
/// it transposes the characters on either side of the cursor. Non-empty
/// selections are skipped, as are the two "beginning of file" cases upstream
/// avoids.
TransposeLettersEdit? transposeLettersEdit(
  Document model,
  Selection selection,
) {
  if (!selection.getRange().isEmptyRange()) return null;

  final int lineNumber = selection.startLineNumber;
  final int column = selection.startColumn;
  final int lastColumn = model.getLineMaxColumn(lineNumber);

  if (lineNumber == 1 && (column == 1 || (column == 2 && lastColumn == 2))) {
    // at beginning of file, nothing to do
    return null;
  }

  // handle special case: when at end of line, transpose left two chars,
  // otherwise transpose left and right chars
  final Position endPosition = column == lastColumn
      ? selection.getPosition()
      : moveRightPosition(
          model,
          selection.getPosition().lineNumber,
          selection.getPosition().column,
        );
  final Position middlePosition = moveLeftPosition(model, endPosition);
  final Position beginPosition = moveLeftPosition(model, middlePosition);

  final String leftChar = model.getValueInRange(
    Range(
      beginPosition.lineNumber,
      beginPosition.column,
      middlePosition.lineNumber,
      middlePosition.column,
    ),
  );
  final String rightChar = model.getValueInRange(
    Range(
      middlePosition.lineNumber,
      middlePosition.column,
      endPosition.lineNumber,
      endPosition.column,
    ),
  );
  final String replacement = rightChar + leftChar;

  return TransposeLettersEdit(
    start: beginPosition,
    end: endPosition,
    replacement: replacement,
    cursor: positionAfterText(beginPosition, replacement),
  );
}

/// The model position reached after inserting [text] at [start].
Position positionAfterText(Position start, String text) {
  int line = start.lineNumber;
  int column = start.column;
  for (int i = 0; i < text.length; i++) {
    if (text.codeUnitAt(i) == 0x0A /* \n */ ) {
      line++;
      column = 1;
    } else {
      column++;
    }
  }
  return Position(line, column);
}
