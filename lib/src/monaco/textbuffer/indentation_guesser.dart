// Port of vscode `src/vs/editor/common/model/indentationGuesser.ts`.
//
// `TextModel.resolveOptions` (creation with `detectIndentation: true`) and
// `TextModel.detectIndentation(defaultInsertSpaces, defaultTabSize)` both run
// this guesser over the first 10,000 lines: it decides whether the document is
// indented with tabs or spaces, and (when spaces) which indent width is most
// common. It only reads lines through [IndentationSource] so the textbuffer
// layer does not need to depend on the editor-view `TextModel` wrapper.
//
// Dart differences: none in the algorithm. Upstream's `charCodeAt` loop over
// the line content is kept verbatim; the only dropped shortcut is the
// `getLineCharCode` fast path for very long chunk-based lines (Dart strings are
// flat, so `codeUnitAt` is already cheap).

/// The subset of a text buffer the indentation guesser reads.
abstract class IndentationSource {
  int getLineCount();
  int getLineLength(int lineNumber);
  String getLineContent(int lineNumber);
}

/// 1:1: `export interface IGuessedIndentation`.
class GuessedIndentation {
  const GuessedIndentation({
    required this.tabSize,
    required this.insertSpaces,
  });

  /// The indent unit in spaces (only meaningful when [insertSpaces] is true,
  /// though Upstream always reports a number).
  final int tabSize;

  /// Whether indentation uses spaces.
  final bool insertSpaces;

  @override
  String toString() =>
      'GuessedIndentation(tabSize: $tabSize, insertSpaces: $insertSpaces)';
}

class _SpacesDiffResult {
  int spacesDiff = 0;
  bool looksLikeAlignment = false;
}

/// Compute the diff in spaces between the indentation of two lines.
///
/// 1:1 with Upstream's local `spacesDiff`; returns early (leaving `spacesDiff`
/// at 0) for mixed tab/space indentation or non-multiples, and flags alignment
/// patterns such as a trailing comma.
void _spacesDiff(
  String a,
  int aLength,
  String b,
  int bLength,
  _SpacesDiffResult result,
) {
  result.spacesDiff = 0;
  result.looksLikeAlignment = false;

  // This can go both ways (e.g.):
  //  - a: "\t"
  //  - b: "\t    "
  //  => This should count 1 tab and 4 spaces
  int i;
  for (i = 0; i < aLength && i < bLength; i++) {
    final int aCharCode = a.codeUnitAt(i);
    final int bCharCode = b.codeUnitAt(i);
    if (aCharCode != bCharCode) break;
  }

  int aSpacesCnt = 0, aTabsCount = 0;
  for (int j = i; j < aLength; j++) {
    if (a.codeUnitAt(j) == 0x20) {
      aSpacesCnt++;
    } else {
      aTabsCount++;
    }
  }

  int bSpacesCnt = 0, bTabsCount = 0;
  for (int j = i; j < bLength; j++) {
    if (b.codeUnitAt(j) == 0x20) {
      bSpacesCnt++;
    } else {
      bTabsCount++;
    }
  }

  if (aSpacesCnt > 0 && aTabsCount > 0) return;
  if (bSpacesCnt > 0 && bTabsCount > 0) return;

  final int tabsDiff = (aTabsCount - bTabsCount).abs();
  final int spacesDiff = (aSpacesCnt - bSpacesCnt).abs();

  if (tabsDiff == 0) {
    // Check if the indentation difference might be caused by alignment reasons.
    // Some folks like to align their code, but that should not be used as a hint.
    result.spacesDiff = spacesDiff;

    if (spacesDiff > 0 &&
        0 <= bSpacesCnt - 1 &&
        bSpacesCnt - 1 < a.length &&
        bSpacesCnt < b.length) {
      if (b.codeUnitAt(bSpacesCnt) != 0x20 &&
          a.codeUnitAt(bSpacesCnt - 1) == 0x20) {
        if (a.codeUnitAt(a.length - 1) == 0x2C) {
          // This looks like an alignment desire: e.g.
          // const a = b + c,
          //       d = b - c;
          result.looksLikeAlignment = true;
        }
      }
    }
    return;
  }
  if (spacesDiff % tabsDiff == 0) {
    result.spacesDiff = spacesDiff ~/ tabsDiff;
    return;
  }
}

/// 1:1: `guessIndentation(source, defaultTabSize, defaultInsertSpaces)`.
///
/// [defaultTabSize] and [defaultInsertSpaces] are returned unchanged when the
/// document gives no clue. When both tabs and spaces are present in equal
/// numbers, `defaultInsertSpaces` also wins.
GuessedIndentation guessIndentation(
  IndentationSource source,
  int defaultTabSize,
  bool defaultInsertSpaces,
) {
  // Look at most at the first 10k lines.
  final int linesCount =
      source.getLineCount() < 10000 ? source.getLineCount() : 10000;

  int linesIndentedWithTabsCount = 0; // lines with at least one tab in indentation
  int linesIndentedWithSpacesCount = 0; // lines with only spaces in indentation

  String previousLineText = ''; // latest line that contained non-whitespace chars
  int previousLineIndentation = 0; // index of its first non-whitespace char

  const List<int> allowedTabSizeGuesses = <int>[2, 4, 6, 8, 3, 5, 7];
  const int maxAllowedTabSizeGuess = 8;

  // `tabSize` scores, indexed by guess (0..8).
  final List<int> spacesDiffCount = List<int>.filled(9, 0);
  final _SpacesDiffResult tmp = _SpacesDiffResult();

  for (int lineNumber = 1; lineNumber <= linesCount; lineNumber++) {
    final int currentLineLength = source.getLineLength(lineNumber);
    final String currentLineText = source.getLineContent(lineNumber);

    bool currentLineHasContent = false;
    int currentLineIndentation = 0;
    int currentLineSpacesCount = 0;
    int currentLineTabsCount = 0;
    for (int j = 0, lenJ = currentLineLength; j < lenJ; j++) {
      final int charCode = currentLineText.codeUnitAt(j);

      if (charCode == 0x09 /* tab */) {
        currentLineTabsCount++;
      } else if (charCode == 0x20 /* space */) {
        currentLineSpacesCount++;
      } else {
        // Hit a non-whitespace character on this line.
        currentLineHasContent = true;
        currentLineIndentation = j;
        break;
      }
    }

    // Ignore empty or only-whitespace lines.
    if (!currentLineHasContent) continue;

    if (currentLineTabsCount > 0) {
      linesIndentedWithTabsCount++;
    } else if (currentLineSpacesCount > 1) {
      linesIndentedWithSpacesCount++;
    }

    _spacesDiff(previousLineText, previousLineIndentation, currentLineText,
        currentLineIndentation, tmp);

    if (tmp.looksLikeAlignment) {
      // If defaultInsertSpaces === true && the spaces count == tabSize, we may
      // want to count it as valid indentation:
      //
      // - item1
      //   - item2
      //
      // Otherwise skip this line entirely:
      //
      // const a = 1,
      //       b = 2;
      if (!(defaultInsertSpaces && defaultTabSize == tmp.spacesDiff)) {
        continue;
      }
    }

    final int currentSpacesDiff = tmp.spacesDiff;
    if (currentSpacesDiff <= maxAllowedTabSizeGuess) {
      spacesDiffCount[currentSpacesDiff]++;
    }

    previousLineText = currentLineText;
    previousLineIndentation = currentLineIndentation;
  }

  bool insertSpaces = defaultInsertSpaces;
  if (linesIndentedWithTabsCount != linesIndentedWithSpacesCount) {
    insertSpaces = linesIndentedWithTabsCount < linesIndentedWithSpacesCount;
  }

  int tabSize = defaultTabSize;

  // Guess tabSize only if inserting spaces.
  if (insertSpaces) {
    int tabSizeScore = 0;
    for (final int possibleTabSize in allowedTabSizeGuesses) {
      final int possibleTabSizeScore = spacesDiffCount[possibleTabSize];
      if (possibleTabSizeScore > tabSizeScore) {
        tabSizeScore = possibleTabSizeScore;
        tabSize = possibleTabSize;
      }
    }

    // Let a tabSize of 2 win over 4 only if it has at least 2/3 of the
    // occurrences of 4. This helps detect 2-space indentation in cases like
    // YAML files where there might be some 4-space diffs from deeper nesting,
    // while still preferring 4 when it's clearly predominant.
    if (tabSize == 4 &&
        spacesDiffCount[4] > 0 &&
        spacesDiffCount[2] > 0 &&
        spacesDiffCount[2] >= spacesDiffCount[4] * 2 / 3) {
      tabSize = 2;
    }
  }

  return GuessedIndentation(tabSize: tabSize, insertSpaces: insertSpaces);
}
