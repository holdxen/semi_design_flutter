// Word-part movement and deletion.
//
// 1:1 port of the non-Intl subset of vscode's
// `common/cursor/cursorWordOperations.ts` that backs the
// `contrib/wordPartOperations` feature: `moveWordPartLeft/Right` are the
// maximum/minimum of the two whole-word moves and the camel/snake/kebab
// boundary search, and `deleteWordPartLeft/Right` are the maximum/minimum of
// the two whole-word deletes and the matching part delete.
//
// The whole-word helpers stop at a *word* boundary (a run of separators or a
// run of regular characters); the `_moveWordPart*` helpers additionally stop
// inside a word at `snake_case`, `kebab-case`, `camelCase` and
// `XMLHttpRequest`-style boundaries. Taking max (left) / min (right) of all
// candidates is what makes a single keypress stop at the nearest boundary of
// either kind.
//
// Intl.Segmenter word data is intentionally absent, matching
// `WordCharacterClassifier` in this port (see `word_character_classifier.dart`).

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/word_character_classifier.dart';
import '../language/document_highlight.dart' show WordAtPosition;

/// 1:1: `WordNavigationType` (only the variants word-part operations use).
///
/// Upstream `common/cursor/cursorWordOperations.ts`:
///
///     enum WordNavigationType {
///         WordStart = 0,
///         WordStartFast = 1,
///         WordEnd = 2,
///         WordAccessibility = 3
///     }
///
/// `WordStartFast` (bound to `cursorWordLeft`/`cursorWordLeftSelect`) skips a
/// single separator that is followed by a regular character, so `foo.bar`
/// from after the `.` lands before `foo`. `WordAccessibility` (bound to the
/// `cursorWordAccessibility*` commands) also skips runs made only of
/// separators, matching what NVDA expects.
enum WordNavigationType {
  /// Stop at the start of a word.
  wordStart,

  /// Stop at the start of a word, skipping one single separator followed by a
  /// regular character (only when there is a single cursor).
  wordStartFast,

  /// Stop at the end of a word.
  wordEnd,

  /// Stop at the start/end of a word while skipping separator-only runs.
  wordAccessibility,
}

/// 1:1: `DeleteWordContext` — the inputs a word delete reads.
class DeleteWordContext {
  const DeleteWordContext({
    required this.wordSeparators,
    required this.model,
    required this.selection,
    required this.whitespaceHeuristics,
    this.autoClosingPairDelete = false,
  });

  final WordCharacterClassifier wordSeparators;
  final Document model;
  final Selection selection;
  final bool whitespaceHeuristics;

  /// Whether `CursorDeleteOperations.isAutoClosingPairDelete` holds for this
  /// selection (the controller evaluates the option/pair checks and passes the
  /// boolean in).
  final bool autoClosingPairDelete;
}

const int _wordTypeNone = 0;
const int _wordTypeRegular = 1;
const int _wordTypeSeparator = 2;

/// 1:1: `IFindWordResult`.
class _FindWordResult {
  const _FindWordResult(
    this.start,
    this.end,
    this.wordType,
    this.nextCharClass,
  );

  final int start;
  final int end;
  final int wordType;

  /// The class of the character that ended the word (whitespace at end of
  /// line), used by the WordEnd navigation separator heuristic.
  final int nextCharClass;
}

bool _isSpaceOrTab(int chCode) => chCode == 0x20 || chCode == 0x09;

bool _isLowerAsciiLetter(int chCode) => chCode >= 0x61 && chCode <= 0x7A;

bool _isUpperAsciiLetter(int chCode) => chCode >= 0x41 && chCode <= 0x5A;

bool _isAsciiDigit(int chCode) => chCode >= 0x30 && chCode <= 0x39;

// ---------------------------------------------------------------------------
// Finding words on a line
// ---------------------------------------------------------------------------

/// 1:1: `WordOperations._findPreviousWordOnLine`.
_FindWordResult? _findPreviousWordOnLine(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
) {
  final String lineContent = model.getLineContent(position.lineNumber);
  int wordType = _wordTypeNone;
  for (int chIndex = position.column - 2; chIndex >= 0; chIndex--) {
    final int chCode = lineContent.codeUnitAt(chIndex);
    final int chClass = wordSeparators.get(chCode);
    if (chClass == WordCharacterClass.regular) {
      if (wordType == _wordTypeSeparator) {
        return _FindWordResult(
          chIndex + 1,
          _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1),
          wordType,
          chClass,
        );
      }
      wordType = _wordTypeRegular;
    } else if (chClass == WordCharacterClass.wordSeparator) {
      if (wordType == _wordTypeRegular) {
        return _FindWordResult(
          chIndex + 1,
          _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1),
          wordType,
          chClass,
        );
      }
      wordType = _wordTypeSeparator;
    } else if (chClass == WordCharacterClass.whitespace) {
      if (wordType != _wordTypeNone) {
        return _FindWordResult(
          chIndex + 1,
          _findEndOfWord(lineContent, wordSeparators, wordType, chIndex + 1),
          wordType,
          chClass,
        );
      }
    }
  }
  if (wordType != _wordTypeNone) {
    return _FindWordResult(
      0,
      _findEndOfWord(lineContent, wordSeparators, wordType, 0),
      wordType,
      WordCharacterClass.whitespace,
    );
  }
  return null;
}

/// 1:1: `WordOperations._findEndOfWord`.
int _findEndOfWord(
  String lineContent,
  WordCharacterClassifier wordSeparators,
  int wordType,
  int startIndex,
) {
  final int len = lineContent.length;
  for (int chIndex = startIndex; chIndex < len; chIndex++) {
    final int chCode = lineContent.codeUnitAt(chIndex);
    final int chClass = wordSeparators.get(chCode);
    if (chClass == WordCharacterClass.whitespace) return chIndex;
    if (wordType == _wordTypeRegular &&
        chClass == WordCharacterClass.wordSeparator) {
      return chIndex;
    }
    if (wordType == _wordTypeSeparator &&
        chClass == WordCharacterClass.regular) {
      return chIndex;
    }
  }
  return len;
}

/// 1:1: `WordOperations._findNextWordOnLine`.
_FindWordResult? _findNextWordOnLine(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
) {
  final String lineContent = model.getLineContent(position.lineNumber);
  final int len = lineContent.length;
  int wordType = _wordTypeNone;
  for (int chIndex = position.column - 1; chIndex < len; chIndex++) {
    // Upstream reads `lineContent.charCodeAt(-1)`, which is `NaN` -> class
    // `Regular`. That only happens for the accessibility-right "pretend the
    // cursor is right before the first character" case (`column = 0`), and it
    // makes the scan start with `wordType = Regular`; reproduce it instead of
    // throwing on a negative index.
    final int chClass = chIndex < 0
        ? WordCharacterClass.regular
        : wordSeparators.get(lineContent.codeUnitAt(chIndex));
    if (chClass == WordCharacterClass.regular) {
      if (wordType == _wordTypeSeparator) {
        return _FindWordResult(
          _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
          chIndex,
          wordType,
          chClass,
        );
      }
      wordType = _wordTypeRegular;
    } else if (chClass == WordCharacterClass.wordSeparator) {
      if (wordType == _wordTypeRegular) {
        return _FindWordResult(
          _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
          chIndex,
          wordType,
          chClass,
        );
      }
      wordType = _wordTypeSeparator;
    } else if (chClass == WordCharacterClass.whitespace) {
      if (wordType != _wordTypeNone) {
        return _FindWordResult(
          _findStartOfWord(lineContent, wordSeparators, wordType, chIndex - 1),
          chIndex,
          wordType,
          chClass,
        );
      }
    }
  }
  if (wordType != _wordTypeNone) {
    return _FindWordResult(
      _findStartOfWord(lineContent, wordSeparators, wordType, len - 1),
      len,
      wordType,
      WordCharacterClass.whitespace,
    );
  }
  return null;
}

/// 1:1: `WordOperations._findStartOfWord`.
int _findStartOfWord(
  String lineContent,
  WordCharacterClassifier wordSeparators,
  int wordType,
  int startIndex,
) {
  for (int chIndex = startIndex; chIndex >= 0; chIndex--) {
    final int chCode = lineContent.codeUnitAt(chIndex);
    final int chClass = wordSeparators.get(chCode);
    if (chClass == WordCharacterClass.whitespace) return chIndex + 1;
    if (wordType == _wordTypeRegular &&
        chClass == WordCharacterClass.wordSeparator) {
      return chIndex + 1;
    }
    if (wordType == _wordTypeSeparator &&
        chClass == WordCharacterClass.regular) {
      return chIndex + 1;
    }
  }
  return 0;
}

/// 1:1: `WordOperations._createWordAtPosition`
/// (`cursorWordOperations.ts:719-726`).
WordAtPosition _createWordAtPosition(
  Document model,
  int lineNumber,
  _FindWordResult word,
) {
  final Range range = Range(
    lineNumber,
    word.start + 1,
    lineNumber,
    word.end + 1,
  );
  return WordAtPosition(
    word: model.getValueInRange(range),
    startColumn: range.startColumn,
    endColumn: range.endColumn,
  );
}

/// 1:1: `WordOperations.getWordAtPosition(model, _wordSeparators,
/// _intlSegmenterLocales, position)` (`cursorWordOperations.ts:728-739`) —
/// the body of `ICodeEditor.getConfiguredWordAtPosition`
/// (`codeEditorWidget.ts:465-470`).
///
/// The classifier comes from the `wordSeparators` **option** (plus
/// `wordSegmenterLocales`), not from the language `wordPattern`: the result
/// is the `WordType.Regular` word *containing* `position`, taken from
/// [_findPreviousWordOnLine] first and [_findNextWordOnLine] second, with the
/// inclusive containment `word.start <= position.column - 1 <= word.end`
/// (`end` is exclusive). Separator and whitespace runs, and positions no
/// Regular word contains, give null.
///
/// The port's classifier carries no `Intl.Segmenter` data
/// (`word_character_classifier.dart`), so [wordSegmenterLocales] only
/// participates in the classifier cache key — see the wave176 report for the
/// remaining locale gap.
WordAtPosition? getConfiguredWordAtPosition(
  Document model,
  Position position, {
  required String wordSeparators,
  List<String> wordSegmenterLocales = const <String>[],
}) {
  final WordCharacterClassifier separators = getMapForWordSeparators(
    wordSeparators,
    wordSegmenterLocales,
  );
  final _FindWordResult? prevWord = _findPreviousWordOnLine(
    separators,
    model,
    position,
  );
  if (prevWord != null &&
      prevWord.wordType == _wordTypeRegular &&
      prevWord.start <= position.column - 1 &&
      position.column - 1 <= prevWord.end) {
    return _createWordAtPosition(model, position.lineNumber, prevWord);
  }
  final _FindWordResult? nextWord = _findNextWordOnLine(
    separators,
    model,
    position,
  );
  if (nextWord != null &&
      nextWord.wordType == _wordTypeRegular &&
      nextWord.start <= position.column - 1 &&
      position.column - 1 <= nextWord.end) {
    return _createWordAtPosition(model, position.lineNumber, nextWord);
  }
  return null;
}

// ---------------------------------------------------------------------------
// Whole-word movement (the two candidates word-part movement competes with)
// ---------------------------------------------------------------------------

/// 1:1: `WordOperations.moveWordLeft` for WordStart/WordEnd navigation.
Position moveWordLeft(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
  WordNavigationType wordNavigationType, {
  bool hasMulticursor = false,
}) {
  int lineNumber = position.lineNumber;
  int column = position.column;

  if (column == 1) {
    if (lineNumber > 1) {
      lineNumber = lineNumber - 1;
      column = model.getLineMaxColumn(lineNumber);
    }
  }

  _FindWordResult? prevWordOnLine = _findPreviousWordOnLine(
    wordSeparators,
    model,
    Position(lineNumber, column),
  );

  if (wordNavigationType == WordNavigationType.wordStart) {
    return Position(
      lineNumber,
      prevWordOnLine != null ? prevWordOnLine.start + 1 : 1,
    );
  }

  if (wordNavigationType == WordNavigationType.wordStartFast) {
    if (!hasMulticursor &&
        prevWordOnLine != null &&
        prevWordOnLine.wordType == _wordTypeSeparator &&
        prevWordOnLine.end - prevWordOnLine.start == 1 &&
        prevWordOnLine.nextCharClass == WordCharacterClass.regular) {
      // Skip over a word made up of one single separator and followed by a
      // regular character.
      prevWordOnLine = _findPreviousWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, prevWordOnLine.start + 1),
      );
    }
    return Position(
      lineNumber,
      prevWordOnLine != null ? prevWordOnLine.start + 1 : 1,
    );
  }

  if (wordNavigationType == WordNavigationType.wordAccessibility) {
    while (prevWordOnLine != null &&
        prevWordOnLine.wordType == _wordTypeSeparator) {
      // Skip over words made up of only separators.
      prevWordOnLine = _findPreviousWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, prevWordOnLine.start + 1),
      );
    }
    return Position(
      lineNumber,
      prevWordOnLine != null ? prevWordOnLine.start + 1 : 1,
    );
  }

  // WordEnd: stop at the end of the previous word.
  if (prevWordOnLine != null && column <= prevWordOnLine.end + 1) {
    prevWordOnLine = _findPreviousWordOnLine(
      wordSeparators,
      model,
      Position(lineNumber, prevWordOnLine.start + 1),
    );
  }
  return Position(
    lineNumber,
    prevWordOnLine != null ? prevWordOnLine.end + 1 : 1,
  );
}

/// 1:1: `WordOperations.moveWordRight` for WordStart/WordEnd navigation.
Position moveWordRight(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
  WordNavigationType wordNavigationType,
) {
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

  _FindWordResult? nextWordOnLine = _findNextWordOnLine(
    wordSeparators,
    model,
    Position(lineNumber, column),
  );

  if (wordNavigationType == WordNavigationType.wordEnd) {
    if (nextWordOnLine != null &&
        nextWordOnLine.wordType == _wordTypeSeparator) {
      if (nextWordOnLine.end - nextWordOnLine.start == 1 &&
          nextWordOnLine.nextCharClass == WordCharacterClass.regular) {
        // Skip over a word made up of one single separator and followed by a
        // regular character.
        nextWordOnLine = _findNextWordOnLine(
          wordSeparators,
          model,
          Position(lineNumber, nextWordOnLine.end + 1),
        );
      }
    }
    column = nextWordOnLine != null
        ? nextWordOnLine.end + 1
        : model.getLineMaxColumn(lineNumber);
  } else if (wordNavigationType == WordNavigationType.wordAccessibility) {
    if (movedDown) {
      // If we move to the next line, pretend that the cursor is right before
      // the first character. This is needed when the first word starts right
      // at the first character - and in order not to miss it, we need to
      // start before.
      column = 0;
    }

    while (nextWordOnLine != null &&
        (nextWordOnLine.wordType == _wordTypeSeparator ||
            nextWordOnLine.start + 1 <= column)) {
      // Skip over a word made up of one single separator.
      // Also skip over word if it begins before current cursor position to
      // ascertain we're moving forward at least 1 character.
      nextWordOnLine = _findNextWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, nextWordOnLine.end + 1),
      );
    }

    column = nextWordOnLine != null
        ? nextWordOnLine.start + 1
        : model.getLineMaxColumn(lineNumber);
  } else {
    if (nextWordOnLine != null &&
        !movedDown &&
        column >= nextWordOnLine.start + 1) {
      nextWordOnLine = _findNextWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, nextWordOnLine.end + 1),
      );
    }
    column = nextWordOnLine != null
        ? nextWordOnLine.start + 1
        : model.getLineMaxColumn(lineNumber);
  }

  return Position(lineNumber, column);
}

// ---------------------------------------------------------------------------
// Part-boundary movement
// ---------------------------------------------------------------------------

/// 1:1: `WordOperations._moveWordPartLeft`.
Position moveWordPartLeftBySegment(Document model, Position position) {
  final int lineNumber = position.lineNumber;
  final int maxColumn = model.getLineMaxColumn(lineNumber);

  if (position.column == 1) {
    return lineNumber > 1
        ? Position(lineNumber - 1, model.getLineMaxColumn(lineNumber - 1))
        : position;
  }

  final String lineContent = model.getLineContent(lineNumber);
  for (int column = position.column - 1; column > 1; column--) {
    final int left = lineContent.codeUnitAt(column - 2);
    final int right = lineContent.codeUnitAt(column - 1);

    if (left == 0x5F /* _ */ && right != 0x5F) {
      // snake_case_variables
      return Position(lineNumber, column);
    }

    if (left == 0x2D /* - */ && right != 0x2D) {
      // kebab-case-variables
      return Position(lineNumber, column);
    }

    if ((_isLowerAsciiLetter(left) || _isAsciiDigit(left)) &&
        _isUpperAsciiLetter(right)) {
      // camelCaseVariables
      return Position(lineNumber, column);
    }

    if (_isUpperAsciiLetter(left) && _isUpperAsciiLetter(right)) {
      // thisIsACamelCaseWithOneLetterWords
      if (column + 1 < maxColumn) {
        final int rightRight = lineContent.codeUnitAt(column);
        if (_isLowerAsciiLetter(rightRight) || _isAsciiDigit(rightRight)) {
          return Position(lineNumber, column);
        }
      }
    }
  }

  return Position(lineNumber, 1);
}

/// 1:1: `WordOperations._moveWordPartRight`.
Position moveWordPartRightBySegment(Document model, Position position) {
  final int lineNumber = position.lineNumber;
  final int maxColumn = model.getLineMaxColumn(lineNumber);

  if (position.column == maxColumn) {
    return lineNumber < model.getLineCount()
        ? Position(lineNumber + 1, 1)
        : position;
  }

  final String lineContent = model.getLineContent(lineNumber);
  for (int column = position.column + 1; column < maxColumn; column++) {
    final int left = lineContent.codeUnitAt(column - 2);
    final int right = lineContent.codeUnitAt(column - 1);

    if (left != 0x5F /* _ */ && right == 0x5F) {
      // snake_case_variables
      return Position(lineNumber, column);
    }

    if (left != 0x2D /* - */ && right == 0x2D) {
      // kebab-case-variables
      return Position(lineNumber, column);
    }

    if ((_isLowerAsciiLetter(left) || _isAsciiDigit(left)) &&
        _isUpperAsciiLetter(right)) {
      // camelCaseVariables
      return Position(lineNumber, column);
    }

    if (_isUpperAsciiLetter(left) && _isUpperAsciiLetter(right)) {
      // thisIsACamelCaseWithOneLetterWords
      if (column + 1 < maxColumn) {
        final int rightRight = lineContent.codeUnitAt(column);
        if (_isLowerAsciiLetter(rightRight) || _isAsciiDigit(rightRight)) {
          return Position(lineNumber, column);
        }
      }
    }
  }

  return Position(lineNumber, maxColumn);
}

/// 1:1: `WordPartOperations.moveWordPartLeft` — the furthest right of the two
/// whole-word left stops and the part-boundary stop.
Position moveWordPartLeft(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position, {
  bool hasMulticursor = false,
}) {
  final List<Position> candidates = <Position>[
    moveWordLeft(
      wordSeparators,
      model,
      position,
      WordNavigationType.wordStart,
      hasMulticursor: hasMulticursor,
    ),
    moveWordLeft(
      wordSeparators,
      model,
      position,
      WordNavigationType.wordEnd,
      hasMulticursor: hasMulticursor,
    ),
    moveWordPartLeftBySegment(model, position),
  ];
  // Stable sort by position, then pick the last (upstream `candidates[2]`):
  // on ties the later candidate wins, matching the insertion order above.
  Position best = candidates[0];
  for (int i = 1; i < candidates.length; i++) {
    if (Position.compare(candidates[i], best) >= 0) best = candidates[i];
  }
  return best;
}

/// 1:1: `WordPartOperations.moveWordPartRight` — the furthest left of the two
/// whole-word right stops and the part-boundary stop.
Position moveWordPartRight(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
) {
  final List<Position> candidates = <Position>[
    moveWordRight(
      wordSeparators,
      model,
      position,
      WordNavigationType.wordStart,
    ),
    moveWordRight(wordSeparators, model, position, WordNavigationType.wordEnd),
    moveWordPartRightBySegment(model, position),
  ];
  // Stable ascending sort, pick the first (upstream `candidates[0]`).
  Position best = candidates[0];
  for (int i = 1; i < candidates.length; i++) {
    if (Position.compare(candidates[i], best) < 0) best = candidates[i];
  }
  return best;
}

// ---------------------------------------------------------------------------
// Deletion candidates
// ---------------------------------------------------------------------------

int _lastNonWhitespaceIndex(String str, int startIndex) {
  for (int i = startIndex; i >= 0; i--) {
    if (!_isSpaceOrTab(str.codeUnitAt(i))) return i;
  }
  return -1;
}

int _firstNonWhitespaceIndex(String str, int startIndex) {
  for (int i = startIndex; i < str.length; i++) {
    if (!_isSpaceOrTab(str.codeUnitAt(i))) return i;
  }
  return str.length;
}

/// 1:1: `WordOperations._deleteWordLeftWhitespace`.
Range? _deleteWordLeftWhitespace(Document model, Position position) {
  final String lineContent = model.getLineContent(position.lineNumber);
  final int startIndex = position.column - 2;
  final int lastNonWhitespace = _lastNonWhitespaceIndex(
    lineContent,
    startIndex,
  );
  if (lastNonWhitespace + 1 < startIndex) {
    return Range(
      position.lineNumber,
      lastNonWhitespace + 2,
      position.lineNumber,
      position.column,
    );
  }
  return null;
}

/// 1:1: `WordOperations._deleteWordRightWhitespace`.
Range? _deleteWordRightWhitespace(Document model, Position position) {
  final String lineContent = model.getLineContent(position.lineNumber);
  final int startIndex = position.column - 1;
  final int firstNonWhitespace = _firstNonWhitespaceIndex(
    lineContent,
    startIndex,
  );
  if (startIndex < firstNonWhitespace) {
    return Range(
      position.lineNumber,
      position.column,
      position.lineNumber,
      firstNonWhitespace + 1,
    );
  }
  return null;
}

/// 1:1: `WordOperations.deleteWordLeft`. Returns null at the beginning of the
/// file (for an empty selection).
Range? deleteWordLeft(
  DeleteWordContext ctx,
  WordNavigationType wordNavigationType,
) {
  final Document model = ctx.model;
  final Selection selection = ctx.selection;
  final WordCharacterClassifier wordSeparators = ctx.wordSeparators;

  if (!selection.getRange().isEmptyRange()) {
    return selection.getRange();
  }

  if (ctx.autoClosingPairDelete) {
    final Position position = selection.getPosition();
    return Range(
      position.lineNumber,
      position.column - 1,
      position.lineNumber,
      position.column + 1,
    );
  }

  final Position position = selection.getPosition();

  int lineNumber = position.lineNumber;
  int column = position.column;

  if (lineNumber == 1 && column == 1) {
    // Ignore deleting at beginning of file
    return null;
  }

  if (ctx.whitespaceHeuristics) {
    final Range? r = _deleteWordLeftWhitespace(model, position);
    if (r != null) return r;
  }

  _FindWordResult? prevWordOnLine = _findPreviousWordOnLine(
    wordSeparators,
    model,
    position,
  );

  if (wordNavigationType == WordNavigationType.wordStart) {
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
      prevWordOnLine = _findPreviousWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, prevWordOnLine.start + 1),
      );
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

/// 1:1: `WordOperations.deleteWordRight`. Returns null at the end of the file
/// (for an empty selection).
Range? deleteWordRight(
  DeleteWordContext ctx,
  WordNavigationType wordNavigationType,
) {
  final Document model = ctx.model;
  final Selection selection = ctx.selection;
  final WordCharacterClassifier wordSeparators = ctx.wordSeparators;

  if (!selection.getRange().isEmptyRange()) {
    return selection.getRange();
  }

  final Position position = selection.getPosition();

  int lineNumber = position.lineNumber;
  int column = position.column;

  final int lineCount = model.getLineCount();
  final int maxColumn = model.getLineMaxColumn(lineNumber);
  if (lineNumber == lineCount && column == maxColumn) {
    // Ignore deleting at end of file
    return null;
  }

  if (ctx.whitespaceHeuristics) {
    final Range? r = _deleteWordRightWhitespace(model, position);
    if (r != null) return r;
  }

  _FindWordResult? nextWordOnLine = _findNextWordOnLine(
    wordSeparators,
    model,
    position,
  );

  if (wordNavigationType == WordNavigationType.wordEnd) {
    if (nextWordOnLine != null) {
      column = nextWordOnLine.end + 1;
    } else {
      if (column < maxColumn || lineNumber == lineCount) {
        column = maxColumn;
      } else {
        lineNumber++;
        nextWordOnLine = _findNextWordOnLine(
          wordSeparators,
          model,
          Position(lineNumber, 1),
        );
        column = nextWordOnLine != null
            ? nextWordOnLine.start + 1
            : model.getLineMaxColumn(lineNumber);
      }
    }
  } else {
    if (nextWordOnLine != null && column >= nextWordOnLine.start + 1) {
      nextWordOnLine = _findNextWordOnLine(
        wordSeparators,
        model,
        Position(lineNumber, nextWordOnLine.end + 1),
      );
    }
    if (nextWordOnLine != null) {
      column = nextWordOnLine.start + 1;
    } else {
      if (column < maxColumn || lineNumber == lineCount) {
        column = maxColumn;
      } else {
        lineNumber++;
        nextWordOnLine = _findNextWordOnLine(
          wordSeparators,
          model,
          Position(lineNumber, 1),
        );
        column = nextWordOnLine != null
            ? nextWordOnLine.start + 1
            : model.getLineMaxColumn(lineNumber);
      }
    }
  }

  return Range(lineNumber, column, position.lineNumber, position.column);
}

// ---------------------------------------------------------------------------
// `deleteInsideWord` (`contrib/wordOperations`
// `DeleteInsideWord`)
// ---------------------------------------------------------------------------

/// 1:1: `WordOperations._charAtIsWhitespace`.
///
/// Out-of-range indices are not whitespace, matching `charCodeAt` returning
/// `NaN` for an index outside the string.
bool _charAtIsWhitespace(String str, int index) {
  if (index < 0 || index >= str.length) return false;
  final int charCode = str.codeUnitAt(index);
  return charCode == 0x20 || charCode == 0x09;
}

/// 1:1: `WordOperations._deleteInsideWordWhitespace`.
Range? _deleteInsideWordWhitespace(Document model, Position position) {
  final String lineContent = model.getLineContent(position.lineNumber);
  final int lineContentLength = lineContent.length;

  if (lineContentLength == 0) {
    // empty line
    return null;
  }

  int leftIndex = position.column - 2 < 0 ? 0 : position.column - 2;
  if (!_charAtIsWhitespace(lineContent, leftIndex)) {
    // touches a non-whitespace character to the left
    return null;
  }

  int rightIndex = position.column - 1;
  if (rightIndex > lineContentLength - 1) rightIndex = lineContentLength - 1;
  if (!_charAtIsWhitespace(lineContent, rightIndex)) {
    // touches a non-whitespace character to the right
    return null;
  }

  // walk over whitespace to the left
  while (leftIndex > 0 && _charAtIsWhitespace(lineContent, leftIndex - 1)) {
    leftIndex--;
  }

  // walk over whitespace to the right
  while (rightIndex + 1 < lineContentLength &&
      _charAtIsWhitespace(lineContent, rightIndex + 1)) {
    rightIndex++;
  }

  return Range(
    position.lineNumber,
    leftIndex + 1,
    position.lineNumber,
    rightIndex + 2,
  );
}

/// 1:1: `WordOperations._deleteInsideWordDetermineDeleteRange`.
Range _deleteInsideWordDetermineDeleteRange(
  WordCharacterClassifier wordSeparators,
  Document model,
  Position position,
  bool onlyWord,
) {
  final String lineContent = model.getLineContent(position.lineNumber);
  final int lineLength = lineContent.length;

  if (lineLength == 0) {
    // empty line
    if (position.lineNumber > 1) {
      return Range(
        position.lineNumber - 1,
        model.getLineMaxColumn(position.lineNumber - 1),
        position.lineNumber,
        1,
      );
    }
    if (position.lineNumber < model.getLineCount()) {
      return Range(position.lineNumber, 1, position.lineNumber + 1, 1);
    }
    // empty model
    return Range(position.lineNumber, 1, position.lineNumber, 1);
  }

  bool touchesWord(_FindWordResult word) =>
      word.start + 1 <= position.column && position.column <= word.end + 1;

  Range createRangeWithPosition(int startColumn, int endColumn) {
    if (startColumn > position.column) startColumn = position.column;
    if (endColumn < position.column) endColumn = position.column;
    return Range(position.lineNumber, startColumn, position.lineNumber, endColumn);
  }

  Range deleteWordAndAdjacentWhitespace(_FindWordResult word) {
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

  final _FindWordResult? prevWordOnLine = _findPreviousWordOnLine(
    wordSeparators,
    model,
    position,
  );
  if (prevWordOnLine != null && touchesWord(prevWordOnLine)) {
    return deleteWordAndAdjacentWhitespace(prevWordOnLine);
  }
  final _FindWordResult? nextWordOnLine = _findNextWordOnLine(
    wordSeparators,
    model,
    position,
  );
  if (nextWordOnLine != null && touchesWord(nextWordOnLine)) {
    return deleteWordAndAdjacentWhitespace(nextWordOnLine);
  }
  if (prevWordOnLine != null && nextWordOnLine != null) {
    return createRangeWithPosition(
      prevWordOnLine.end + 1,
      nextWordOnLine.start + 1,
    );
  }
  if (prevWordOnLine != null) {
    return createRangeWithPosition(
      prevWordOnLine.start + 1,
      prevWordOnLine.end + 1,
    );
  }
  if (nextWordOnLine != null) {
    return createRangeWithPosition(
      nextWordOnLine.start + 1,
      nextWordOnLine.end + 1,
    );
  }

  return createRangeWithPosition(1, lineLength + 1);
}

/// 1:1: `WordOperations.deleteInsideWord` (`DeleteInsideWord` in
/// `contrib/wordOperations/browser/wordOperations.ts`).
///
/// For a non-empty selection the selection itself is deleted; otherwise the
/// word (and, unless [onlyWord], its adjacent whitespace) around the caret is.
Range deleteInsideWord(
  WordCharacterClassifier wordSeparators,
  Document model,
  Selection selection, {
  bool onlyWord = false,
}) {
  if (!selection.getRange().isEmptyRange()) {
    return selection.getRange();
  }

  final Position position = selection.getPosition();
  final Range? r = _deleteInsideWordWhitespace(model, position);
  if (r != null) return r;

  return _deleteInsideWordDetermineDeleteRange(
    wordSeparators,
    model,
    position,
    onlyWord,
  );
}

/// 1:1: `WordOperations._deleteWordPartLeft`.
Range _deleteWordPartLeft(Document model, Selection selection) {
  if (!selection.getRange().isEmptyRange()) return selection.getRange();
  final Position pos = selection.getPosition();
  final Position toPosition = moveWordPartLeftBySegment(model, pos);
  return Range(
    pos.lineNumber,
    pos.column,
    toPosition.lineNumber,
    toPosition.column,
  );
}

/// 1:1: `WordOperations._deleteWordPartRight`.
Range _deleteWordPartRight(Document model, Selection selection) {
  if (!selection.getRange().isEmptyRange()) return selection.getRange();
  final Position pos = selection.getPosition();
  final Position toPosition = moveWordPartRightBySegment(model, pos);
  return Range(
    pos.lineNumber,
    pos.column,
    toPosition.lineNumber,
    toPosition.column,
  );
}

/// 1:1: `WordPartOperations.deleteWordPartLeft` — the delete range with the
/// greatest end among the two whole-word left deletes and the part delete.
Range deleteWordPartLeft(DeleteWordContext ctx) {
  final List<Range> candidates = <Range>[];
  final Range? wordStart = deleteWordLeft(ctx, WordNavigationType.wordStart);
  if (wordStart != null) candidates.add(wordStart);
  final Range? wordEnd = deleteWordLeft(ctx, WordNavigationType.wordEnd);
  if (wordEnd != null) candidates.add(wordEnd);
  candidates.add(_deleteWordPartLeft(ctx.model, ctx.selection));

  // Upstream sorts by ends (tie-breaking on the start, which is what makes a
  // whole-word delete win over the longer part delete when both end at the
  // caret) and takes candidates[2]; exact ties keep insertion order, so the
  // later candidate wins.
  Range best = candidates[0];
  for (int i = 1; i < candidates.length; i++) {
    if (_compareRangesUsingEnds(candidates[i], best) >= 0) {
      best = candidates[i];
    }
  }
  return best;
}

/// 1:1: `WordPartOperations.deleteWordPartRight` — the delete range with the
/// smallest start among the two whole-word right deletes and the part delete.
Range deleteWordPartRight(DeleteWordContext ctx) {
  final List<Range> candidates = <Range>[];
  final Range? wordStart = deleteWordRight(ctx, WordNavigationType.wordStart);
  if (wordStart != null) candidates.add(wordStart);
  final Range? wordEnd = deleteWordRight(ctx, WordNavigationType.wordEnd);
  if (wordEnd != null) candidates.add(wordEnd);
  candidates.add(_deleteWordPartRight(ctx.model, ctx.selection));

  // Upstream sorts by starts (tie-breaking on the end) and takes
  // candidates[0]; exact ties keep insertion order, so the earlier candidate
  // wins.
  Range best = candidates[0];
  for (int i = 1; i < candidates.length; i++) {
    if (_compareRangesUsingStarts(candidates[i], best) < 0) {
      best = candidates[i];
    }
  }
  return best;
}

/// 1:1: `Range.compareRangesUsingEnds` (including the start tie-break that
/// the Dart `Range` helper omits).
int _compareRangesUsingEnds(Range a, Range b) {
  if (a.endLineNumber != b.endLineNumber) {
    return a.endLineNumber - b.endLineNumber;
  }
  if (a.endColumn != b.endColumn) return a.endColumn - b.endColumn;
  if (a.startLineNumber != b.startLineNumber) {
    return a.startLineNumber - b.startLineNumber;
  }
  return a.startColumn - b.startColumn;
}

/// 1:1: `Range.compareRangesUsingStarts` (including the end tie-break).
int _compareRangesUsingStarts(Range a, Range b) {
  if (a.startLineNumber != b.startLineNumber) {
    return a.startLineNumber - b.startLineNumber;
  }
  if (a.startColumn != b.startColumn) return a.startColumn - b.startColumn;
  if (a.endLineNumber != b.endLineNumber) {
    return a.endLineNumber - b.endLineNumber;
  }
  return a.endColumn - b.endColumn;
}
