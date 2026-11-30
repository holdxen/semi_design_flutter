// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/cursor/cursorWordOperations.ts @bfbf12b
// Translated 1:1. Do not refactor.
//
// Adaptations (documented inline):
//   - Erased interfaces `IFindWordResult` / `ITextModel` are carried as local
//     minimal classes/contracts (`ITextModelForWordOperations`).
//   - `const enum WordType` / `WordNavigationType` -> class + static const int.
//   - TS `Boolean(el)` filter in `enforceDefined` -> `whereType<T>()`.
// ---------------------------------------------------------------------------

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart' as strings;
import '../config/editor_options.dart'
    show EditorAutoClosingEditStrategy, EditorAutoClosingStrategy;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/selection.dart' show Selection;
import '../core/word_character_classifier.dart'
    show
        IntlWordSegmentData,
        WordCharacterClass,
        WordCharacterClassifier,
        getMapForWordSeparators;
import '../core/word_helper.dart' show IWordAtPosition;
import '../cursor_common.dart'
    show
        CursorConfiguration,
        ICursorSimpleModel,
        SelectionStartKind,
        SingleCursorState;
import '../languages/language_configuration.dart' show AutoClosingPairs;
import './cursor_delete_operations.dart' show DeleteOperations;

/// 1:1: `interface IFindWordResult`
class IFindWordResult {
  IFindWordResult({
    required this.start,
    required this.end,
    required this.wordType,
    required this.nextCharClass,
  });

  /// The index where the word starts.
  final int start;
  /// The index where the word ends.
  final int end;
  /// The word type.
  final int wordType;
  /// The reason the word ended.
  final int nextCharClass;
}

/// 1:1: `const enum WordType`
class WordType {
  const WordType._();
  static const int None = 0;
  static const int Regular = 1;
  static const int Separator = 2;
}

/// 1:1: `export const enum WordNavigationType`
class WordNavigationType {
  const WordNavigationType._();
  static const int WordStart = 0;
  static const int WordStartFast = 1;
  static const int WordEnd = 2;
  /// Respect chrome definition of a word.
  static const int WordAccessibility = 3;
}

/// Minimal `ITextModel` surface used here (erased in model.dart).
abstract class ITextModelForWordOperations extends ICursorSimpleModel {
  String getValueInRange(Range range);
}

/// 1:1: `export interface DeleteWordContext`
class DeleteWordContext {
  DeleteWordContext({
    required this.wordSeparators,
    required this.model,
    required this.selection,
    required this.whitespaceHeuristics,
    required this.autoClosingDelete,
    required this.autoClosingBrackets,
    required this.autoClosingQuotes,
    required this.autoClosingPairs,
    required this.autoClosedCharacters,
  });

  final WordCharacterClassifier wordSeparators;
  final ITextModelForWordOperations model;
  final Selection selection;
  final bool whitespaceHeuristics;
  final String autoClosingDelete;
  final String autoClosingBrackets;
  final String autoClosingQuotes;
  final AutoClosingPairs autoClosingPairs;
  final List<Range> autoClosedCharacters;
}

/// 1:1: `export class WordOperations`
class WordOperations {
  static IFindWordResult _createWord(
      String lineContent, int wordType, int nextCharClass, int start, int end) {
    return IFindWordResult(
        start: start, end: end, wordType: wordType, nextCharClass: nextCharClass);
  }

  static IFindWordResult _createIntlWord(
      IntlWordSegmentData intlWord, int nextCharClass) {
    return IFindWordResult(
      start: intlWord.index,
      end: intlWord.index + intlWord.segment.length,
      wordType: WordType.Regular,
      nextCharClass: nextCharClass,
    );
  }

  static IFindWordResult? _findPreviousWordOnLine(WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model, Position position) {
    final String lineContent = model.getLineContent(position.lineNumber);
    return _doFindPreviousWordOnLine(lineContent, wordSeparators, position);
  }

  static IFindWordResult? _doFindPreviousWordOnLine(String lineContent,
      WordCharacterClassifier wordSeparators, Position position) {
    int wordType = WordType.None;

    final IntlWordSegmentData? previousIntlWord =
        wordSeparators.findPrevIntlWordBeforeOrAtOffset(
            lineContent, position.column - 2);

    for (int chIndex = position.column - 2; chIndex >= 0; chIndex--) {
      final int chCode = lineContent.codeUnitAt(chIndex);
      final int chClass = wordSeparators.get(chCode);

      if (previousIntlWord != null && chIndex == previousIntlWord.index) {
        return _createIntlWord(previousIntlWord, chClass);
      }

      if (chClass == WordCharacterClass.Regular) {
        if (wordType == WordType.Separator) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              chIndex + 1,
              _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1));
        }
        wordType = WordType.Regular;
      } else if (chClass == WordCharacterClass.WordSeparator) {
        if (wordType == WordType.Regular) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              chIndex + 1,
              _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1));
        }
        wordType = WordType.Separator;
      } else if (chClass == WordCharacterClass.Whitespace) {
        if (wordType != WordType.None) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              chIndex + 1,
              _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1));
        }
      }
    }

    if (wordType != WordType.None) {
      return _createWord(
          lineContent,
          wordType,
          WordCharacterClass.Whitespace,
          0,
          _findEndOfWord(lineContent, wordSeparators, wordType, 0));
    }

    return null;
  }

  static int _findEndOfWord(String lineContent,
      WordCharacterClassifier wordSeparators, int wordType, int startIndex) {
    final IntlWordSegmentData? nextIntlWord =
        wordSeparators.findNextIntlWordAtOrAfterOffset(lineContent, startIndex);

    final int len = lineContent.length;
    for (int chIndex = startIndex; chIndex < len; chIndex++) {
      final int chCode = lineContent.codeUnitAt(chIndex);
      final int chClass = wordSeparators.get(chCode);

      if (nextIntlWord != null &&
          chIndex == nextIntlWord.index + nextIntlWord.segment.length) {
        return chIndex;
      }

      if (chClass == WordCharacterClass.Whitespace) {
        return chIndex;
      }
      if (wordType == WordType.Regular &&
          chClass == WordCharacterClass.WordSeparator) {
        return chIndex;
      }
      if (wordType == WordType.Separator &&
          chClass == WordCharacterClass.Regular) {
        return chIndex;
      }
    }
    return len;
  }

  static IFindWordResult? _findNextWordOnLine(WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model, Position position) {
    final String lineContent = model.getLineContent(position.lineNumber);
    return _doFindNextWordOnLine(lineContent, wordSeparators, position);
  }

  static IFindWordResult? _doFindNextWordOnLine(String lineContent,
      WordCharacterClassifier wordSeparators, Position position) {
    int wordType = WordType.None;
    final int len = lineContent.length;

    final IntlWordSegmentData? nextIntlWord =
        wordSeparators.findNextIntlWordAtOrAfterOffset(
            lineContent, position.column - 1);

    for (int chIndex = position.column - 1; chIndex < len; chIndex++) {
      final int chCode = lineContent.codeUnitAt(chIndex);
      final int chClass = wordSeparators.get(chCode);

      if (nextIntlWord != null && chIndex == nextIntlWord.index) {
        return _createIntlWord(nextIntlWord, chClass);
      }

      if (chClass == WordCharacterClass.Regular) {
        if (wordType == WordType.Separator) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
              chIndex);
        }
        wordType = WordType.Regular;
      } else if (chClass == WordCharacterClass.WordSeparator) {
        if (wordType == WordType.Regular) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
              chIndex);
        }
        wordType = WordType.Separator;
      } else if (chClass == WordCharacterClass.Whitespace) {
        if (wordType != WordType.None) {
          return _createWord(
              lineContent,
              wordType,
              chClass,
              _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
              chIndex);
        }
      }
    }

    if (wordType != WordType.None) {
      return _createWord(
          lineContent,
          wordType,
          WordCharacterClass.Whitespace,
          _findStartOfWord(lineContent, wordSeparators, wordType, len - 1),
          len);
    }

    return null;
  }

  static int _findStartOfWord(String lineContent,
      WordCharacterClassifier wordSeparators, int wordType, int startIndex) {
    final IntlWordSegmentData? previousIntlWord =
        wordSeparators.findPrevIntlWordBeforeOrAtOffset(lineContent, startIndex);

    for (int chIndex = startIndex; chIndex >= 0; chIndex--) {
      final int chCode = lineContent.codeUnitAt(chIndex);
      final int chClass = wordSeparators.get(chCode);

      if (previousIntlWord != null && chIndex == previousIntlWord.index) {
        return chIndex;
      }

      if (chClass == WordCharacterClass.Whitespace) {
        return chIndex + 1;
      }
      if (wordType == WordType.Regular &&
          chClass == WordCharacterClass.WordSeparator) {
        return chIndex + 1;
      }
      if (wordType == WordType.Separator &&
          chClass == WordCharacterClass.Regular) {
        return chIndex + 1;
      }
    }
    return 0;
  }

  static Position moveWordLeft(
      WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model,
      Position position,
      int wordNavigationType,
      bool hasMulticursor) {
    int lineNumber = position.lineNumber;
    int column = position.column;

    if (column == 1) {
      if (lineNumber > 1) {
        lineNumber = lineNumber - 1;
        column = model.getLineMaxColumn(lineNumber);
      }
    }

    IFindWordResult? prevWordOnLine = _findPreviousWordOnLine(
        wordSeparators, model, Position(lineNumber, column));

    if (wordNavigationType == WordNavigationType.WordStart) {
      return Position(
          lineNumber, prevWordOnLine != null ? prevWordOnLine.start + 1 : 1);
    }

    if (wordNavigationType == WordNavigationType.WordStartFast) {
      if (!hasMulticursor && // avoid having multiple cursors stop at different locations when doing word start
          prevWordOnLine != null &&
          prevWordOnLine.wordType == WordType.Separator &&
          prevWordOnLine.end - prevWordOnLine.start == 1 &&
          prevWordOnLine.nextCharClass == WordCharacterClass.Regular) {
        // Skip over a word made up of one single separator and followed by a regular character
        prevWordOnLine = _findPreviousWordOnLine(
            wordSeparators, model, Position(lineNumber, prevWordOnLine.start + 1));
      }

      return Position(
          lineNumber, prevWordOnLine != null ? prevWordOnLine.start + 1 : 1);
    }

    if (wordNavigationType == WordNavigationType.WordAccessibility) {
      while (prevWordOnLine != null &&
          prevWordOnLine.wordType == WordType.Separator) {
        // Skip over words made up of only separators
        prevWordOnLine = _findPreviousWordOnLine(
            wordSeparators, model, Position(lineNumber, prevWordOnLine.start + 1));
      }

      return Position(
          lineNumber, prevWordOnLine != null ? prevWordOnLine.start + 1 : 1);
    }

    // We are stopping at the ending of words

    if (prevWordOnLine != null && column <= prevWordOnLine.end + 1) {
      prevWordOnLine = _findPreviousWordOnLine(
          wordSeparators, model, Position(lineNumber, prevWordOnLine.start + 1));
    }

    return Position(
        lineNumber, prevWordOnLine != null ? prevWordOnLine.end + 1 : 1);
  }

  static Position _moveWordPartLeft(
      ICursorSimpleModel model, Position position) {
    final int lineNumber = position.lineNumber;
    final int maxColumn = model.getLineMaxColumn(lineNumber);

    if (position.column == 1) {
      return (lineNumber > 1
          ? Position(lineNumber - 1, model.getLineMaxColumn(lineNumber - 1))
          : position);
    }

    final String lineContent = model.getLineContent(lineNumber);
    for (int column = position.column - 1; column > 1; column--) {
      final int left = lineContent.codeUnitAt(column - 2);
      final int right = lineContent.codeUnitAt(column - 1);

      if (left == CharCode.Underline && right != CharCode.Underline) {
        // snake_case_variables
        return Position(lineNumber, column);
      }

      if (left == CharCode.Dash && right != CharCode.Dash) {
        // kebab-case-variables
        return Position(lineNumber, column);
      }

      if ((strings.isLowerAsciiLetter(left) || strings.isAsciiDigit(left)) &&
          strings.isUpperAsciiLetter(right)) {
        // camelCaseVariables
        return Position(lineNumber, column);
      }

      if (strings.isUpperAsciiLetter(left) &&
          strings.isUpperAsciiLetter(right)) {
        // thisIsACamelCaseWithOneLetterWords
        if (column + 1 < maxColumn) {
          final int rightRight = lineContent.codeUnitAt(column);
          if (strings.isLowerAsciiLetter(rightRight) ||
              strings.isAsciiDigit(rightRight)) {
            return Position(lineNumber, column);
          }
        }
      }
    }

    return Position(lineNumber, 1);
  }

  static Position moveWordRight(WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model, Position position, int wordNavigationType) {
    int lineNumber = position.lineNumber;
    int column = position.column;

    bool movedDown = false;
    if (column == model.getLineMaxColumn(lineNumber)) {
      if (lineNumber < model.getLineCount()) {
        movedDown = true;
        lineNumber = lineNumber + 1;
        column = 1;
      }
    }

    IFindWordResult? nextWordOnLine = _findNextWordOnLine(
        wordSeparators, model, Position(lineNumber, column));

    if (wordNavigationType == WordNavigationType.WordEnd) {
      if (nextWordOnLine != null &&
          nextWordOnLine.wordType == WordType.Separator) {
        if (nextWordOnLine.end - nextWordOnLine.start == 1 &&
            nextWordOnLine.nextCharClass == WordCharacterClass.Regular) {
          // Skip over a word made up of one single separator and followed by a regular character
          nextWordOnLine = _findNextWordOnLine(
              wordSeparators, model, Position(lineNumber, nextWordOnLine.end + 1));
        }
      }
      if (nextWordOnLine != null) {
        column = nextWordOnLine.end + 1;
      } else {
        column = model.getLineMaxColumn(lineNumber);
      }
    } else if (wordNavigationType == WordNavigationType.WordAccessibility) {
      if (movedDown) {
        // If we move to the next line, pretend that the cursor is right before the first character.
        // This is needed when the first word starts right at the first character - and in order not to miss it,
        // we need to start before.
        column = 0;
      }

      while (nextWordOnLine != null &&
          (nextWordOnLine.wordType == WordType.Separator ||
              nextWordOnLine.start + 1 <= column)) {
        // Skip over a word made up of one single separator
        // Also skip over word if it begins before current cursor position to ascertain we're moving forward at least 1 character.
        nextWordOnLine = _findNextWordOnLine(
            wordSeparators, model, Position(lineNumber, nextWordOnLine.end + 1));
      }

      if (nextWordOnLine != null) {
        column = nextWordOnLine.start + 1;
      } else {
        column = model.getLineMaxColumn(lineNumber);
      }
    } else {
      if (nextWordOnLine != null &&
          !movedDown &&
          column >= nextWordOnLine.start + 1) {
        nextWordOnLine = _findNextWordOnLine(
            wordSeparators, model, Position(lineNumber, nextWordOnLine.end + 1));
      }
      if (nextWordOnLine != null) {
        column = nextWordOnLine.start + 1;
      } else {
        column = model.getLineMaxColumn(lineNumber);
      }
    }

    return Position(lineNumber, column);
  }

  static Position _moveWordPartRight(
      ICursorSimpleModel model, Position position) {
    final int lineNumber = position.lineNumber;
    final int maxColumn = model.getLineMaxColumn(lineNumber);

    if (position.column == maxColumn) {
      return (lineNumber < model.getLineCount()
          ? Position(lineNumber + 1, 1)
          : position);
    }

    final String lineContent = model.getLineContent(lineNumber);
    for (int column = position.column + 1; column < maxColumn; column++) {
      final int left = lineContent.codeUnitAt(column - 2);
      final int right = lineContent.codeUnitAt(column - 1);

      if (left != CharCode.Underline && right == CharCode.Underline) {
        // snake_case_variables
        return Position(lineNumber, column);
      }

      if (left != CharCode.Dash && right == CharCode.Dash) {
        // kebab-case-variables
        return Position(lineNumber, column);
      }

      if ((strings.isLowerAsciiLetter(left) || strings.isAsciiDigit(left)) &&
          strings.isUpperAsciiLetter(right)) {
        // camelCaseVariables
        return Position(lineNumber, column);
      }

      if (strings.isUpperAsciiLetter(left) &&
          strings.isUpperAsciiLetter(right)) {
        // thisIsACamelCaseWithOneLetterWords
        if (column + 1 < maxColumn) {
          final int rightRight = lineContent.codeUnitAt(column);
          if (strings.isLowerAsciiLetter(rightRight) ||
              strings.isAsciiDigit(rightRight)) {
            return Position(lineNumber, column);
          }
        }
      }
    }

    return Position(lineNumber, maxColumn);
  }

  static Range? _deleteWordLeftWhitespace(
      ICursorSimpleModel model, Position position) {
    final String lineContent = model.getLineContent(position.lineNumber);
    final int startIndex = position.column - 2;
    final int lastNonWhitespace =
        strings.lastNonWhitespaceIndex(lineContent, startIndex);
    if (lastNonWhitespace + 1 < startIndex) {
      return Range(position.lineNumber, lastNonWhitespace + 2,
          position.lineNumber, position.column);
    }
    return null;
  }

  static Range? deleteWordLeft(DeleteWordContext ctx, int wordNavigationType) {
    final WordCharacterClassifier wordSeparators = ctx.wordSeparators;
    final ITextModelForWordOperations model = ctx.model;
    final Selection selection = ctx.selection;
    final bool whitespaceHeuristics = ctx.whitespaceHeuristics;

    if (!selection.isEmpty()) {
      return selection;
    }

    if (DeleteOperations.isAutoClosingPairDelete(
        ctx.autoClosingDelete,
        ctx.autoClosingBrackets,
        ctx.autoClosingQuotes,
        ctx.autoClosingPairs.autoClosingPairsOpenByEnd,
        ctx.model,
        <Selection>[ctx.selection],
        ctx.autoClosedCharacters)) {
      final Position position = ctx.selection.getPosition();
      return Range(position.lineNumber, position.column - 1,
          position.lineNumber, position.column + 1);
    }

    final Position position =
        Position(selection.positionLineNumber, selection.positionColumn);

    int lineNumber = position.lineNumber;
    int column = position.column;

    if (lineNumber == 1 && column == 1) {
      // Ignore deleting at beginning of file
      return null;
    }

    if (whitespaceHeuristics) {
      final Range? r = _deleteWordLeftWhitespace(model, position);
      if (r != null) {
        return r;
      }
    }

    IFindWordResult? prevWordOnLine =
        _findPreviousWordOnLine(wordSeparators, model, position);

    if (wordNavigationType == WordNavigationType.WordStart) {
      if (prevWordOnLine != null) {
        column = prevWordOnLine.start + 1;
      } else {
        if (column > 1) {
          column = 1;
        } else {
          lineNumber--;
          column = model.getLineMaxColumn(lineNumber);
        }
      }
    } else {
      if (prevWordOnLine != null && column <= prevWordOnLine.end + 1) {
        prevWordOnLine = _findPreviousWordOnLine(wordSeparators, model,
            Position(lineNumber, prevWordOnLine.start + 1));
      }
      if (prevWordOnLine != null) {
        column = prevWordOnLine.end + 1;
      } else {
        if (column > 1) {
          column = 1;
        } else {
          lineNumber--;
          column = model.getLineMaxColumn(lineNumber);
        }
      }
    }

    return Range(lineNumber, column, position.lineNumber, position.column);
  }

  static Range deleteInsideWord(WordCharacterClassifier wordSeparators,
      ITextModelForWordOperations model, Selection selection,
      [bool onlyWord = false]) {
    if (!selection.isEmpty()) {
      return selection;
    }

    final Position position =
        Position(selection.positionLineNumber, selection.positionColumn);

    final Range? r = _deleteInsideWordWhitespace(model, position);
    if (r != null) {
      return r;
    }

    return _deleteInsideWordDetermineDeleteRange(
        wordSeparators, model, position, onlyWord);
  }

  static bool _charAtIsWhitespace(String str, int index) {
    final int charCode = str.codeUnitAt(index);
    return (charCode == CharCode.Space || charCode == CharCode.Tab);
  }

  static Range? _deleteInsideWordWhitespace(
      ICursorSimpleModel model, Position position) {
    final String lineContent = model.getLineContent(position.lineNumber);
    final int lineContentLength = lineContent.length;

    if (lineContentLength == 0) {
      // empty line
      return null;
    }

    int leftIndex = position.column - 2 > 0 ? position.column - 2 : 0;
    if (!_charAtIsWhitespace(lineContent, leftIndex)) {
      // touches a non-whitespace character to the left
      return null;
    }

    int rightIndex = position.column - 1 < lineContentLength - 1
        ? position.column - 1
        : lineContentLength - 1;
    if (!_charAtIsWhitespace(lineContent, rightIndex)) {
      // touches a non-whitespace character to the right
      return null;
    }

    // walk over whitespace to the left
    while (leftIndex > 0 &&
        _charAtIsWhitespace(lineContent, leftIndex - 1)) {
      leftIndex--;
    }

    // walk over whitespace to the right
    while (rightIndex + 1 < lineContentLength &&
        _charAtIsWhitespace(lineContent, rightIndex + 1)) {
      rightIndex++;
    }

    return Range(position.lineNumber, leftIndex + 1, position.lineNumber,
        rightIndex + 2);
  }

  static Range _deleteInsideWordDetermineDeleteRange(
      WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model,
      Position position,
      bool onlyWord) {
    final String lineContent = model.getLineContent(position.lineNumber);
    final int lineLength = lineContent.length;
    if (lineLength == 0) {
      // empty line
      if (position.lineNumber > 1) {
        return Range(
            position.lineNumber - 1,
            model.getLineMaxColumn(position.lineNumber - 1),
            position.lineNumber,
            1);
      } else {
        if (position.lineNumber < model.getLineCount()) {
          return Range(position.lineNumber, 1, position.lineNumber + 1, 1);
        } else {
          // empty model
          return Range(position.lineNumber, 1, position.lineNumber, 1);
        }
      }
    }

    bool touchesWord(IFindWordResult word) {
      return (word.start + 1 <= position.column &&
          position.column <= word.end + 1);
    }

    Range createRangeWithPosition(int startColumn, int endColumn) {
      startColumn = startColumn < position.column ? startColumn : position.column;
      endColumn = endColumn > position.column ? endColumn : position.column;
      return Range(
          position.lineNumber, startColumn, position.lineNumber, endColumn);
    }

    Range deleteWordAndAdjacentWhitespace(IFindWordResult word) {
      int startColumn = word.start + 1;
      int endColumn = word.end + 1;
      if (onlyWord) {
        return createRangeWithPosition(startColumn, endColumn);
      }
      bool expandedToTheRight = false;
      while (endColumn - 1 < lineLength &&
          _charAtIsWhitespace(lineContent, endColumn - 1)) {
        expandedToTheRight = true;
        endColumn++;
      }
      if (!expandedToTheRight) {
        while (startColumn > 1 &&
            _charAtIsWhitespace(lineContent, startColumn - 2)) {
          startColumn--;
        }
      }
      return createRangeWithPosition(startColumn, endColumn);
    }

    final IFindWordResult? prevWordOnLine =
        _findPreviousWordOnLine(wordSeparators, model, position);
    if (prevWordOnLine != null && touchesWord(prevWordOnLine)) {
      return deleteWordAndAdjacentWhitespace(prevWordOnLine);
    }
    final IFindWordResult? nextWordOnLine =
        _findNextWordOnLine(wordSeparators, model, position);
    if (nextWordOnLine != null && touchesWord(nextWordOnLine)) {
      return deleteWordAndAdjacentWhitespace(nextWordOnLine);
    }
    if (prevWordOnLine != null && nextWordOnLine != null) {
      return createRangeWithPosition(
          prevWordOnLine.end + 1, nextWordOnLine.start + 1);
    }
    if (prevWordOnLine != null) {
      return createRangeWithPosition(
          prevWordOnLine.start + 1, prevWordOnLine.end + 1);
    }
    if (nextWordOnLine != null) {
      return createRangeWithPosition(
          nextWordOnLine.start + 1, nextWordOnLine.end + 1);
    }

    return createRangeWithPosition(1, lineLength + 1);
  }

  static Range _deleteWordPartLeft(
      ICursorSimpleModel model, Selection selection) {
    if (!selection.isEmpty()) {
      return selection;
    }

    final Position pos = selection.getPosition();
    final Position toPosition = _moveWordPartLeft(model, pos);
    return Range(
        pos.lineNumber, pos.column, toPosition.lineNumber, toPosition.column);
  }

  static int _findFirstNonWhitespaceChar(String str, int startIndex) {
    final int len = str.length;
    for (int chIndex = startIndex; chIndex < len; chIndex++) {
      final String ch = str.substring(chIndex, chIndex + 1);
      if (ch != ' ' && ch != '\t') {
        return chIndex;
      }
    }
    return len;
  }

  static Range? _deleteWordRightWhitespace(
      ICursorSimpleModel model, Position position) {
    final String lineContent = model.getLineContent(position.lineNumber);
    final int startIndex = position.column - 1;
    final int firstNonWhitespace =
        _findFirstNonWhitespaceChar(lineContent, startIndex);
    if (startIndex < firstNonWhitespace) {
      // bingo
      return Range(position.lineNumber, position.column, position.lineNumber,
          firstNonWhitespace + 1);
    }
    return null;
  }

  static Range? deleteWordRight(DeleteWordContext ctx, int wordNavigationType) {
    final WordCharacterClassifier wordSeparators = ctx.wordSeparators;
    final ITextModelForWordOperations model = ctx.model;
    final Selection selection = ctx.selection;
    final bool whitespaceHeuristics = ctx.whitespaceHeuristics;

    if (!selection.isEmpty()) {
      return selection;
    }

    final Position position =
        Position(selection.positionLineNumber, selection.positionColumn);

    int lineNumber = position.lineNumber;
    int column = position.column;

    final int lineCount = model.getLineCount();
    final int maxColumn = model.getLineMaxColumn(lineNumber);
    if (lineNumber == lineCount && column == maxColumn) {
      // Ignore deleting at end of file
      return null;
    }

    if (whitespaceHeuristics) {
      final Range? r = _deleteWordRightWhitespace(model, position);
      if (r != null) {
        return r;
      }
    }

    IFindWordResult? nextWordOnLine =
        _findNextWordOnLine(wordSeparators, model, position);

    if (wordNavigationType == WordNavigationType.WordEnd) {
      if (nextWordOnLine != null) {
        column = nextWordOnLine.end + 1;
      } else {
        if (column < maxColumn || lineNumber == lineCount) {
          column = maxColumn;
        } else {
          lineNumber++;
          nextWordOnLine = _findNextWordOnLine(
              wordSeparators, model, Position(lineNumber, 1));
          if (nextWordOnLine != null) {
            column = nextWordOnLine.start + 1;
          } else {
            column = model.getLineMaxColumn(lineNumber);
          }
        }
      }
    } else {
      if (nextWordOnLine != null && column >= nextWordOnLine.start + 1) {
        nextWordOnLine = _findNextWordOnLine(
            wordSeparators, model, Position(lineNumber, nextWordOnLine.end + 1));
      }
      if (nextWordOnLine != null) {
        column = nextWordOnLine.start + 1;
      } else {
        if (column < maxColumn || lineNumber == lineCount) {
          column = maxColumn;
        } else {
          lineNumber++;
          nextWordOnLine = _findNextWordOnLine(
              wordSeparators, model, Position(lineNumber, 1));
          if (nextWordOnLine != null) {
            column = nextWordOnLine.start + 1;
          } else {
            column = model.getLineMaxColumn(lineNumber);
          }
        }
      }
    }

    return Range(lineNumber, column, position.lineNumber, position.column);
  }

  static Range _deleteWordPartRight(
      ICursorSimpleModel model, Selection selection) {
    if (!selection.isEmpty()) {
      return selection;
    }

    final Position pos = selection.getPosition();
    final Position toPosition = _moveWordPartRight(model, pos);
    return Range(
        pos.lineNumber, pos.column, toPosition.lineNumber, toPosition.column);
  }

  static IWordAtPosition _createWordAtPosition(
      ITextModelForWordOperations model, int lineNumber, IFindWordResult word) {
    final Range range =
        Range(lineNumber, word.start + 1, lineNumber, word.end + 1);
    return IWordAtPosition(
      word: model.getValueInRange(range),
      startColumn: range.startColumn,
      endColumn: range.endColumn,
    );
  }

  static IWordAtPosition? getWordAtPosition(
      ITextModelForWordOperations model,
      String _wordSeparators,
      List<String> _intlSegmenterLocales,
      Position position) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
        _wordSeparators, _intlSegmenterLocales);
    final IFindWordResult? prevWord =
        _findPreviousWordOnLine(wordSeparators, model, position);
    if (prevWord != null &&
        prevWord.wordType == WordType.Regular &&
        prevWord.start <= position.column - 1 &&
        position.column - 1 <= prevWord.end) {
      return _createWordAtPosition(model, position.lineNumber, prevWord);
    }
    final IFindWordResult? nextWord =
        _findNextWordOnLine(wordSeparators, model, position);
    if (nextWord != null &&
        nextWord.wordType == WordType.Regular &&
        nextWord.start <= position.column - 1 &&
        position.column - 1 <= nextWord.end) {
      return _createWordAtPosition(model, position.lineNumber, nextWord);
    }
    return null;
  }

  static SingleCursorState word(
      CursorConfiguration config,
      ICursorSimpleModel model,
      SingleCursorState cursor,
      bool inSelectionMode,
      Position position) {
    final WordCharacterClassifier wordSeparators = getMapForWordSeparators(
        config.wordSeparators, config.wordSegmenterLocales);
    final IFindWordResult? prevWord =
        _findPreviousWordOnLine(wordSeparators, model, position);
    final IFindWordResult? nextWord =
        _findNextWordOnLine(wordSeparators, model, position);

    if (!inSelectionMode) {
      // Entering word selection for the first time
      late final int startColumn;
      late final int endColumn;

      if (prevWord != null &&
          prevWord.wordType == WordType.Regular &&
          prevWord.start <= position.column - 1 &&
          position.column - 1 <= prevWord.end) {
        // isTouchingPrevWord (Regular word)
        startColumn = prevWord.start + 1;
        endColumn = prevWord.end + 1;
      } else if (prevWord != null &&
          prevWord.wordType == WordType.Separator &&
          prevWord.start <= position.column - 1 &&
          position.column - 1 < prevWord.end) {
        // isTouchingPrevWord (Separator word) - stricter check, don't include end boundary
        startColumn = prevWord.start + 1;
        endColumn = prevWord.end + 1;
      } else if (nextWord != null &&
          nextWord.wordType == WordType.Regular &&
          nextWord.start <= position.column - 1 &&
          position.column - 1 <= nextWord.end) {
        // isTouchingNextWord (Regular word)
        startColumn = nextWord.start + 1;
        endColumn = nextWord.end + 1;
      } else if (nextWord != null &&
          nextWord.wordType == WordType.Separator &&
          nextWord.start <= position.column - 1 &&
          position.column - 1 < nextWord.end) {
        // isTouchingNextWord (Separator word) - stricter check, don't include end boundary
        startColumn = nextWord.start + 1;
        endColumn = nextWord.end + 1;
      } else {
        if (prevWord != null) {
          startColumn = prevWord.end + 1;
        } else {
          startColumn = 1;
        }
        if (nextWord != null) {
          endColumn = nextWord.start + 1;
        } else {
          endColumn = model.getLineMaxColumn(position.lineNumber);
        }
      }

      return SingleCursorState(
        Range(position.lineNumber, startColumn, position.lineNumber, endColumn),
        SelectionStartKind.Word,
        0,
        Position(position.lineNumber, endColumn),
        0,
      );
    }

    late final int startColumn;
    late final int endColumn;

    if (prevWord != null &&
        prevWord.wordType == WordType.Regular &&
        prevWord.start < position.column - 1 &&
        position.column - 1 < prevWord.end) {
      // isInsidePrevWord (Regular word)
      startColumn = prevWord.start + 1;
      endColumn = prevWord.end + 1;
    } else if (nextWord != null &&
        nextWord.wordType == WordType.Regular &&
        nextWord.start < position.column - 1 &&
        position.column - 1 < nextWord.end) {
      // isInsideNextWord (Regular word)
      startColumn = nextWord.start + 1;
      endColumn = nextWord.end + 1;
    } else {
      startColumn = position.column;
      endColumn = position.column;
    }

    final int lineNumber = position.lineNumber;
    int column;
    if (cursor.selectionStart.containsPosition(position)) {
      column = cursor.selectionStart.endColumn;
    } else if (position.isBeforeOrEqual(
        cursor.selectionStart.getStartPosition())) {
      column = startColumn;
      final Position possiblePosition = Position(lineNumber, column);
      if (cursor.selectionStart.containsPosition(possiblePosition)) {
        column = cursor.selectionStart.endColumn;
      }
    } else {
      column = endColumn;
      final Position possiblePosition = Position(lineNumber, column);
      if (cursor.selectionStart.containsPosition(possiblePosition)) {
        column = cursor.selectionStart.startColumn;
      }
    }

    return cursor.move(true, lineNumber, column, 0);
  }
}

/// 1:1: `export class WordPartOperations extends WordOperations`
class WordPartOperations extends WordOperations {
  static Range deleteWordPartLeft(DeleteWordContext ctx) {
    final List<Range> candidates = enforceDefined(<Range?>[
      WordOperations.deleteWordLeft(ctx, WordNavigationType.WordStart),
      WordOperations.deleteWordLeft(ctx, WordNavigationType.WordEnd),
      WordOperations._deleteWordPartLeft(ctx.model, ctx.selection),
    ]);
    candidates.sort(Range.compareRangesUsingEnds);
    return candidates[2];
  }

  static Range deleteWordPartRight(DeleteWordContext ctx) {
    final List<Range> candidates = enforceDefined(<Range?>[
      WordOperations.deleteWordRight(ctx, WordNavigationType.WordStart),
      WordOperations.deleteWordRight(ctx, WordNavigationType.WordEnd),
      WordOperations._deleteWordPartRight(ctx.model, ctx.selection),
    ]);
    candidates.sort(Range.compareRangesUsingStarts);
    return candidates[0];
  }

  static Position moveWordPartLeft(
      WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model,
      Position position,
      bool hasMulticursor) {
    final List<Position> candidates = enforceDefined(<Position?>[
      WordOperations.moveWordLeft(wordSeparators, model, position,
          WordNavigationType.WordStart, hasMulticursor),
      WordOperations.moveWordLeft(wordSeparators, model, position,
          WordNavigationType.WordEnd, hasMulticursor),
      WordOperations._moveWordPartLeft(model, position),
    ]);
    candidates.sort(Position.compare);
    return candidates[2];
  }

  static Position moveWordPartRight(WordCharacterClassifier wordSeparators,
      ICursorSimpleModel model, Position position) {
    final List<Position> candidates = enforceDefined(<Position?>[
      WordOperations.moveWordRight(
          wordSeparators, model, position, WordNavigationType.WordStart),
      WordOperations.moveWordRight(
          wordSeparators, model, position, WordNavigationType.WordEnd),
      WordOperations._moveWordPartRight(model, position),
    ]);
    candidates.sort(Position.compare);
    return candidates[0];
  }
}

/// 1:1: `function enforceDefined<T>(arr)` — TS `Boolean(el)` filter.
List<T> enforceDefined<T>(List<T?> arr) => arr.whereType<T>().toList();
