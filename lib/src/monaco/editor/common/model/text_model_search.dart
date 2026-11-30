// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/common/model/textModelSearch.ts @bfbf12b
// Translated 1:1 from TypeScript. Do not refactor.
//
// Platform adaptations (no algorithm/control-flow change):
//   - `TextModel` (textModel.ts, still pending) -> minimal local contract
//     [ITextModelForSearch] exposing exactly the members read here.
//   - JS `regex.lastIndex` / `regex.exec()` stateful search -> Dart
//     `RegExp.firstMatch(text, startIndex)` plus an explicit [_lastIndex]
//     cursor in Searcher, reproducing exec()/lastIndex semantics incl. the
//     zero-length-match advance (surrogate pair -> +2 else +1).
//   - `RegExpExecArray` -> Dart `Match`; `rawMatches[i]` -> `group(i)`.
// ---------------------------------------------------------------------------

import '../../../base/common/char_code.dart' show CharCode;
import '../../../base/common/strings.dart' as strings;
import '../core/position.dart' show Position;
import '../core/range.dart' show Range;
import '../core/word_character_classifier.dart'
    show
        WordCharacterClass,
        WordCharacterClassifier,
        getMapForWordSeparators;
import '../model.dart'
    show EndOfLinePreference, FindMatch, SearchData;

const int LIMIT_FIND_COUNT = 999;

/// Minimal `ITextModel` surface used by the search routines.
abstract class ITextModelForSearch {
  int getLineCount();
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  String getEOL();
  String getValueInRange(Range range, [int? eol]);
  Position getPositionAt(int offset);
  int getOffsetAt(Position position);
}

// ---------------------------------------------------------------------------
// 1:1: `export class SearchParams`
// ---------------------------------------------------------------------------

class SearchParams {
  SearchParams(this.searchString, this.isRegex, this.matchCase,
      this.wordSeparators);

  final String searchString;
  final bool isRegex;
  final bool matchCase;
  final String? wordSeparators;

  /// 1:1: `parseSearchRequest()`
  SearchData? parseSearchRequest() {
    if (searchString == '') {
      return null;
    }

    // Try to create a RegExp out of the params
    final bool multiline = isRegex
        ? isMultilineRegexSource(searchString)
        : searchString.contains('\n');

    RegExp? regex;
    try {
      regex = strings.createRegExp(searchString, isRegex,
          strings.RegExpOptions(
              matchCase: matchCase,
              wholeWord: false,
              multiline: multiline,
              global: true,
              unicode: true));
    } catch (err) {
      return null;
    }
    if (regex == null) {
      return null;
    }

    bool canUseSimpleSearch = (!isRegex && !multiline);
    if (canUseSimpleSearch &&
        searchString.toLowerCase() != searchString.toUpperCase()) {
      // casing might make a difference
      canUseSimpleSearch = matchCase;
    }

    return SearchData(
      regex,
      wordSeparators != null
          ? getMapForWordSeparators(wordSeparators!, <String>[])
          : null,
      canUseSimpleSearch ? searchString : null,
    );
  }
}

/// 1:1: `isMultilineRegexSource(searchString)`
bool isMultilineRegexSource(String searchString) {
  if (searchString.isEmpty) return false;
  for (int i = 0, len = searchString.length; i < len; i++) {
    final int chCode = searchString.codeUnitAt(i);
    if (chCode == CharCode.LineFeed) return true;
    if (chCode == CharCode.Backslash) {
      i++;
      if (i >= len) break;
      final int nextChCode = searchString.codeUnitAt(i);
      if (nextChCode == CharCode.n ||
          nextChCode == CharCode.r ||
          nextChCode == CharCode.W) {
        return true;
      }
    }
  }
  return false;
}

/// 1:1: `createFindMatch(range, rawMatches, captureMatches)`
FindMatch createFindMatch(
    Range range, Match rawMatches, bool captureMatches) {
  if (!captureMatches) {
    return FindMatch(range, null);
  }
  final List<String> matches = <String>[];
  for (int i = 0; i <= rawMatches.groupCount; i++) {
    matches.add(rawMatches.group(i) ?? '');
  }
  return FindMatch(range, matches);
}

// ---------------------------------------------------------------------------
// 1:1: `class LineFeedCounter`
// ---------------------------------------------------------------------------

class LineFeedCounter {
  LineFeedCounter(String text)
      : _lineFeedsOffsets = _collectLineFeeds(text);

  final List<int> _lineFeedsOffsets;

  static List<int> _collectLineFeeds(String text) {
    final List<int> offsets = <int>[];
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == CharCode.LineFeed) {
        offsets.add(i);
      }
    }
    return offsets;
  }

  int findLineFeedCountBeforeOffset(int offset) {
    final List<int> lineFeedsOffsets = _lineFeedsOffsets;
    int min = 0;
    int max = lineFeedsOffsets.length - 1;
    if (max == -1) return 0;
    if (offset <= lineFeedsOffsets[0]) return 0;

    while (min < max) {
      final int mid = min + ((max - min) >> 1);
      if (lineFeedsOffsets[mid] >= offset) {
        max = mid - 1;
      } else {
        if (lineFeedsOffsets[mid + 1] >= offset) {
          min = mid;
          max = mid;
        } else {
          min = mid + 1;
        }
      }
    }
    return min + 1;
  }
}

// ---------------------------------------------------------------------------
// 1:1: `export class TextModelSearch`
// ---------------------------------------------------------------------------

class TextModelSearch {
  /// 1:1: `findMatches(model, searchParams, searchRange, captureMatches, limitResultCount)`
  static List<FindMatch> findMatches(ITextModelForSearch model,
      SearchParams searchParams, Range searchRange, bool captureMatches,
      int limitResultCount) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return <FindMatch>[];

    if (searchData.regex.isMultiLine) {
      return _doFindMatchesMultiline(
          model,
          searchRange,
          Searcher(searchData.wordSeparators, searchData.regex),
          captureMatches,
          limitResultCount);
    }
    return _doFindMatchesLineByLine(
        model, searchRange, searchData, captureMatches, limitResultCount);
  }

  /// 1:1: `_getMultilineMatchRange`
  static Range _getMultilineMatchRange(
      ITextModelForSearch model,
      int deltaOffset,
      String text,
      LineFeedCounter? lfCounter,
      int matchIndex,
      String match0) {
    late final int startOffset;
    int lineFeedCountBeforeMatch = 0;
    if (lfCounter != null) {
      lineFeedCountBeforeMatch =
          lfCounter.findLineFeedCountBeforeOffset(matchIndex);
      startOffset = deltaOffset +
          matchIndex +
          lineFeedCountBeforeMatch; // add as many \r as there were \n
    } else {
      startOffset = deltaOffset + matchIndex;
    }

    late final int endOffset;
    if (lfCounter != null) {
      final int lineFeedCountBeforeEndOfMatch =
          lfCounter.findLineFeedCountBeforeOffset(matchIndex + match0.length);
      final int lineFeedCountInMatch =
          lineFeedCountBeforeEndOfMatch - lineFeedCountBeforeMatch;
      endOffset = startOffset +
          match0.length +
          lineFeedCountInMatch; // add as many \r as there were \n
    } else {
      endOffset = startOffset + match0.length;
    }

    final Position startPosition = model.getPositionAt(startOffset);
    final Position endPosition = model.getPositionAt(endOffset);
    return Range(startPosition.lineNumber, startPosition.column,
        endPosition.lineNumber, endPosition.column);
  }

  /// 1:1: `_doFindMatchesMultiline`
  static List<FindMatch> _doFindMatchesMultiline(
      ITextModelForSearch model,
      Range searchRange,
      Searcher searcher,
      bool captureMatches,
      int limitResultCount) {
    final int deltaOffset = model.getOffsetAt(searchRange.getStartPosition());
    // Always execute multiline search over the lines joined with \n.
    final String text = model.getValueInRange(searchRange, EndOfLinePreference.LF);
    final LineFeedCounter? lfCounter =
        model.getEOL() == '\r\n' ? LineFeedCounter(text) : null;

    final List<FindMatch> result = <FindMatch>[];
    int counter = 0;

    searcher.reset(0);
    Match? m;
    while ((m = searcher.next(text)) != null) {
      result.add(createFindMatch(
          _getMultilineMatchRange(
              model, deltaOffset, text, lfCounter, m!.start, m.group(0)!),
          m,
          captureMatches));
      counter++;
      if (counter >= limitResultCount) return result;
    }
    return result;
  }

  /// 1:1: `_doFindMatchesLineByLine`
  static List<FindMatch> _doFindMatchesLineByLine(ITextModelForSearch model,
      Range searchRange, SearchData searchData, bool captureMatches,
      int limitResultCount) {
    final List<FindMatch> result = <FindMatch>[];
    int resultLen = 0;

    // Early case for a search range that starts & stops on the same line number
    if (searchRange.startLineNumber == searchRange.endLineNumber) {
      final String text = model
          .getLineContent(searchRange.startLineNumber)
          .substring(searchRange.startColumn - 1, searchRange.endColumn - 1);
      resultLen = _findMatchesInLine(searchData, text,
          searchRange.startLineNumber, searchRange.startColumn - 1,
          resultLen, result, captureMatches, limitResultCount);
      return result;
    }

    // Collect results from first line
    String text = model
        .getLineContent(searchRange.startLineNumber)
        .substring(searchRange.startColumn - 1);
    resultLen = _findMatchesInLine(searchData, text, searchRange.startLineNumber,
        searchRange.startColumn - 1, resultLen, result, captureMatches,
        limitResultCount);

    // Collect results from middle lines
    for (int lineNumber = searchRange.startLineNumber + 1;
        lineNumber < searchRange.endLineNumber &&
        resultLen < limitResultCount;
        lineNumber++) {
      resultLen = _findMatchesInLine(searchData,
          model.getLineContent(lineNumber), lineNumber, 0, resultLen, result,
          captureMatches, limitResultCount);
    }

    // Collect results from last line
    if (resultLen < limitResultCount) {
      text = model
          .getLineContent(searchRange.endLineNumber)
          .substring(0, searchRange.endColumn - 1);
      resultLen = _findMatchesInLine(searchData, text,
          searchRange.endLineNumber, 0, resultLen, result, captureMatches,
          limitResultCount);
    }

    return result;
  }

  /// 1:1: `_findMatchesInLine`
  static int _findMatchesInLine(
      SearchData searchData,
      String text,
      int lineNumber,
      int deltaOffset,
      int resultLen,
      List<FindMatch> result,
      bool captureMatches,
      int limitResultCount) {
    final WordCharacterClassifier? wordSeparators = searchData.wordSeparators;
    if (!captureMatches && searchData.simpleSearch != null) {
      final String searchString = searchData.simpleSearch!;
      final int searchStringLen = searchString.length;
      final int textLength = text.length;

      int lastMatchIndex = -searchStringLen;
      while ((lastMatchIndex =
              text.indexOf(searchString, lastMatchIndex + searchStringLen)) !=
          -1) {
        if (wordSeparators == null ||
            isValidMatch(wordSeparators, text, textLength, lastMatchIndex,
                searchStringLen)) {
          result.add(FindMatch(
              Range(
                  lineNumber,
                  lastMatchIndex + 1 + deltaOffset,
                  lineNumber,
                  lastMatchIndex + 1 + searchStringLen + deltaOffset),
              null));
          resultLen++;
          if (resultLen >= limitResultCount) return resultLen;
        }
      }
      return resultLen;
    }

    final Searcher searcher = Searcher(wordSeparators, searchData.regex);
    // Reset regex to search from the beginning
    searcher.reset(0);
    Match? m;
    do {
      m = searcher.next(text);
      if (m != null) {
        result.add(createFindMatch(
            Range(
                lineNumber,
                m.start + 1 + deltaOffset,
                lineNumber,
                m.start + 1 + m.group(0)!.length + deltaOffset),
            m,
            captureMatches));
        resultLen++;
        if (resultLen >= limitResultCount) return resultLen;
      }
    } while (m != null);
    return resultLen;
  }

  /// 1:1: `findNextMatch`
  static FindMatch? findNextMatch(ITextModelForSearch model,
      SearchParams searchParams, Position searchStart, bool captureMatches) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return null;

    final Searcher searcher = Searcher(searchData.wordSeparators, searchData.regex);
    if (searchData.regex.isMultiLine) {
      return _doFindNextMatchMultiline(model, searchStart, searcher, captureMatches);
    }
    return _doFindNextMatchLineByLine(model, searchStart, searcher, captureMatches);
  }

  static FindMatch? _doFindNextMatchMultiline(ITextModelForSearch model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final Position searchTextStart = Position(searchStart.lineNumber, 1);
    final int deltaOffset = model.getOffsetAt(searchTextStart);
    final int lineCount = model.getLineCount();
    final String text = model.getValueInRange(
        Range(searchTextStart.lineNumber, searchTextStart.column, lineCount,
            model.getLineMaxColumn(lineCount)),
        EndOfLinePreference.LF);
    final LineFeedCounter? lfCounter =
        model.getEOL() == '\r\n' ? LineFeedCounter(text) : null;
    searcher.reset(searchStart.column - 1);
    final Match? m = searcher.next(text);
    if (m != null) {
      return createFindMatch(
          _getMultilineMatchRange(
              model, deltaOffset, text, lfCounter, m.start, m.group(0)!),
          m,
          captureMatches);
    }
    if (searchStart.lineNumber != 1 || searchStart.column != 1) {
      // Try again from the top
      return _doFindNextMatchMultiline(
          model, Position(1, 1), searcher, captureMatches);
    }
    return null;
  }

  static FindMatch? _doFindNextMatchLineByLine(ITextModelForSearch model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final int lineCount = model.getLineCount();
    final int startLineNumber = searchStart.lineNumber;

    // Look in first line
    String text = model.getLineContent(startLineNumber);
    FindMatch? r = _findFirstMatchInLine(
        searcher, text, startLineNumber, searchStart.column, captureMatches);
    if (r != null) return r;

    for (int i = 1; i <= lineCount; i++) {
      final int lineIndex = (startLineNumber + i - 1) % lineCount;
      text = model.getLineContent(lineIndex + 1);
      r = _findFirstMatchInLine(
          searcher, text, lineIndex + 1, 1, captureMatches);
      if (r != null) return r;
    }
    return null;
  }

  static FindMatch? _findFirstMatchInLine(Searcher searcher, String text,
      int lineNumber, int fromColumn, bool captureMatches) {
    // Set regex to search from column
    searcher.reset(fromColumn - 1);
    final Match? m = searcher.next(text);
    if (m != null) {
      return createFindMatch(
          Range(lineNumber, m.start + 1, lineNumber, m.start + 1 + m.group(0)!.length),
          m,
          captureMatches);
    }
    return null;
  }

  /// 1:1: `findPreviousMatch`
  static FindMatch? findPreviousMatch(ITextModelForSearch model,
      SearchParams searchParams, Position searchStart, bool captureMatches) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return null;
    final Searcher searcher = Searcher(searchData.wordSeparators, searchData.regex);
    if (searchData.regex.isMultiLine) {
      return _doFindPreviousMatchMultiline(model, searchStart, searcher, captureMatches);
    }
    return _doFindPreviousMatchLineByLine(model, searchStart, searcher, captureMatches);
  }

  static FindMatch? _doFindPreviousMatchMultiline(ITextModelForSearch model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final List<FindMatch> matches = _doFindMatchesMultiline(
        model,
        Range(1, 1, searchStart.lineNumber, searchStart.column),
        searcher,
        captureMatches,
        10 * LIMIT_FIND_COUNT);
    if (matches.isNotEmpty) return matches.last;

    final int lineCount = model.getLineCount();
    if (searchStart.lineNumber != lineCount ||
        searchStart.column != model.getLineMaxColumn(lineCount)) {
      // Try again with all content
      return _doFindPreviousMatchMultiline(
          model,
          Position(lineCount, model.getLineMaxColumn(lineCount)),
          searcher,
          captureMatches);
    }
    return null;
  }

  static FindMatch? _doFindPreviousMatchLineByLine(ITextModelForSearch model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final int lineCount = model.getLineCount();
    final int startLineNumber = searchStart.lineNumber;

    // Look in first line
    String text = model
        .getLineContent(startLineNumber)
        .substring(0, searchStart.column - 1);
    FindMatch? r = _findLastMatchInLine(searcher, text, startLineNumber, captureMatches);
    if (r != null) return r;

    for (int i = 1; i <= lineCount; i++) {
      final int lineIndex = (lineCount + startLineNumber - i - 1) % lineCount;
      text = model.getLineContent(lineIndex + 1);
      r = _findLastMatchInLine(searcher, text, lineIndex + 1, captureMatches);
      if (r != null) return r;
    }
    return null;
  }

  static FindMatch? _findLastMatchInLine(
      Searcher searcher, String text, int lineNumber, bool captureMatches) {
    FindMatch? bestResult;
    searcher.reset(0);
    Match? m;
    while ((m = searcher.next(text)) != null) {
      bestResult = createFindMatch(
          Range(lineNumber, m!.start + 1, lineNumber, m.start + 1 + m.group(0)!.length),
          m,
          captureMatches);
    }
    return bestResult;
  }
}

// ---------------------------------------------------------------------------
// Word-boundary helpers
// ---------------------------------------------------------------------------

bool _leftIsWordBounday(WordCharacterClassifier wordSeparators, String text,
    int textLength, int matchStartIndex, int matchLength) {
  if (matchStartIndex == 0) return true;

  final int charBefore = text.codeUnitAt(matchStartIndex - 1);
  if (wordSeparators.get(charBefore) != WordCharacterClass.Regular) return true;
  if (charBefore == CharCode.CarriageReturn || charBefore == CharCode.LineFeed) {
    return true;
  }
  if (matchLength > 0) {
    final int firstCharInMatch = text.codeUnitAt(matchStartIndex);
    if (wordSeparators.get(firstCharInMatch) != WordCharacterClass.Regular) {
      return true;
    }
  }
  return false;
}

bool _rightIsWordBounday(WordCharacterClassifier wordSeparators, String text,
    int textLength, int matchStartIndex, int matchLength) {
  if (matchStartIndex + matchLength == textLength) return true;

  final int charAfter = text.codeUnitAt(matchStartIndex + matchLength);
  if (wordSeparators.get(charAfter) != WordCharacterClass.Regular) return true;
  if (charAfter == CharCode.CarriageReturn || charAfter == CharCode.LineFeed) {
    return true;
  }
  if (matchLength > 0) {
    final int lastCharInMatch =
        text.codeUnitAt(matchStartIndex + matchLength - 1);
    if (wordSeparators.get(lastCharInMatch) != WordCharacterClass.Regular) {
      return true;
    }
  }
  return false;
}

/// 1:1: `isValidMatch`
bool isValidMatch(WordCharacterClassifier wordSeparators, String text,
        int textLength, int matchStartIndex, int matchLength) =>
    _leftIsWordBounday(
        wordSeparators, text, textLength, matchStartIndex, matchLength) &&
    _rightIsWordBounday(
        wordSeparators, text, textLength, matchStartIndex, matchLength);

// ---------------------------------------------------------------------------
// 1:1: `export class Searcher`
// ---------------------------------------------------------------------------

class Searcher {
  Searcher(this._wordSeparators, this._searchRegex)
      : _prevMatchStartIndex = -1,
        _prevMatchLength = 0,
        _lastIndex = 0;

  final WordCharacterClassifier? _wordSeparators;
  final RegExp _searchRegex;

  /// 1:1: TS reads `searcher._wordSeparators` from sibling files
  /// (pieceTreeBase.ts); Dart privates are library-local, so a public getter
  /// carries the same value.
  WordCharacterClassifier? get wordSeparators => _wordSeparators;
  int _prevMatchStartIndex;
  int _prevMatchLength;
  int _lastIndex; // mirrors JS regex.lastIndex

  /// 1:1: `reset(lastIndex)` — sets the start offset and clears match state.
  void reset(int lastIndex) {
    _lastIndex = lastIndex;
    _prevMatchStartIndex = -1;
    _prevMatchLength = 0;
  }

  /// 1:1: `next(text)` — mirrors stateful `regex.exec()` with lastIndex.
  /// Dart RegExp has no lastIndex/exec. `matchAsPrefix(text, index)` tries a
  /// match at an exact index while keeping ^/$/\b anchored to the WHOLE text —
  /// the exact semantics of JS exec() starting at lastIndex. Scanning index by
  /// index also finds overlapping anchor matches (e.g. `^` on a later line)
  /// that Dart's `allMatches` skips after a longer preceding match.
  Match? next(String text) {
    final int textLength = text.length;
    while (_lastIndex <= textLength) {
      if (_prevMatchStartIndex + _prevMatchLength == textLength) {
        // Reached end of line — JS exec would return null here.
        return null;
      }
      final Match? m = _searchRegex.matchAsPrefix(text, _lastIndex);
      if (m == null) {
        _lastIndex++;
        continue;
      }
      // JS exec() advances lastIndex to the end of the match.
      _lastIndex = m.end;

      final int matchStartIndex = m.start;
      final int matchLength = m.group(0)!.length;
      if (matchStartIndex == _prevMatchStartIndex &&
          matchLength == _prevMatchLength) {
        if (matchLength == 0) {
          // empty match: advance by surrogate pair (2) or one otherwise
          if (strings.getNextCodePoint(text, textLength, _lastIndex) > 0xFFFF) {
            _lastIndex += 2;
          } else {
            _lastIndex += 1;
          }
          continue;
        }
        // Exit early if the regex matches the same range twice
        return null;
      }
      _prevMatchStartIndex = matchStartIndex;
      _prevMatchLength = matchLength;

      if (_wordSeparators == null ||
          isValidMatch(_wordSeparators!, text, textLength, matchStartIndex,
              matchLength)) {
        return m;
      }
    }
    return null;
  }
}
