// Port of vscode `src/vs/editor/common/model/textModelSearch.ts`.
//
// Three things live here:
//   * `SearchParams.parseSearchRequest` — turns user input into a compiled
//     [SearchData] (regex, word classifier, optional fast path).
//   * `Searcher` — the stateful matcher the buffer walks (`reset` / `next`), with
//     the zero-length-match advance that stops an empty pattern from looping.
//   * `TextModelSearch` — line-by-line and multiline find, next, and previous.
//
// Dart differences:
//  * The model is typed structurally: anything implementing [SearchableModel]
//    works (the port passes `PieceTreeTextBuffer`).
//  * `RegExpExecArray` → [RegExpMatch]; capture groups come from
//    `match.group(i)`.
//  * `regex.lastIndex` does not exist in Dart, so [Searcher] tracks the scan
//    position itself and runs `allMatches` on the *whole* text from there.
//    Running on the whole text (instead of a substring) is what keeps anchors
//    such as `^` and `\b` in their original context; the result sequence is
//    identical (including the same-range-twice guard and zero-length advance).

import 'piece_tree_types.dart'
    show EndOfLinePreference, FindMatch, SearchData;
import 'position.dart';
import 'range.dart';
import 'strings.dart';
import 'word_character_classifier.dart';

/// 1:1: `LIMIT_FIND_COUNT`.
const int limitFindCount = 999;

/// The model surface the search reads.
///
/// 1:1: the subset of `ITextModel` used by `TextModelSearch`; declared here so
/// the search does not depend on the whole model.
abstract class SearchableModel {
  String getEOL();
  int getLineCount();
  String getLineContent(int lineNumber);
  int getLineMaxColumn(int lineNumber);
  Position getPositionAt(int offset);
  int getOffsetAt(int lineNumber, int column);
  String getValueInRange(Range range, [int eol]);
}

/// 1:1: `export class SearchParams`.
class SearchParams {
  const SearchParams(this.searchString, this.isRegex, this.matchCase,
      this.wordSeparators);

  final String searchString;
  final bool isRegex;
  final bool matchCase;

  /// The separator set for whole-word matching, or null for a plain search.
  final String? wordSeparators;

  /// 1:1: `parseSearchRequest()` — null when the request cannot be compiled.
  SearchData? parseSearchRequest() {
    if (searchString.isEmpty) return null;

    final bool multiline =
        isRegex ? isMultilineRegexSource(searchString) : searchString.contains('\n');

    final VscodeRegex regex;
    try {
      regex = createRegExp(
        searchString,
        isRegex,
        RegExpOptions(
          matchCase: matchCase,
          wholeWord: false,
          multiline: multiline,
          global: true,
          unicode: true,
        ),
      );
      // Force compilation here so an invalid pattern is caught below rather
      // than throwing from the first `next()` call.
      regex.regex;
    } catch (_) {
      return null;
    }

    bool canUseSimpleSearch = !isRegex && !multiline;
    if (canUseSimpleSearch &&
        searchString.toLowerCase() != searchString.toUpperCase()) {
      // Casing might make a difference.
      canUseSimpleSearch = matchCase;
    }

    return SearchData(
      regex.regex,
      wordSeparators != null
          ? getMapForWordSeparators(wordSeparators!)
          : null,
      canUseSimpleSearch ? searchString : null,
    );
  }
}

/// 1:1: `isMultilineRegexSource`.
bool isMultilineRegexSource(String searchString) {
  if (searchString.isEmpty) return false;

  for (int i = 0; i < searchString.length; i++) {
    final int chCode = searchString.codeUnitAt(i);

    if (chCode == 0x0A) return true;

    if (chCode == 0x5C /* \ */) {
      i++;
      if (i >= searchString.length) break;

      final int nextChCode = searchString.codeUnitAt(i);
      if (nextChCode == 0x6E /* n */ ||
          nextChCode == 0x72 /* r */ ||
          nextChCode == 0x57 /* W */) {
        return true;
      }
    }
  }

  return false;
}

/// 1:1: `createFindMatch(range, rawMatches, captureMatches)`.
FindMatch createFindMatchFromMatch(
    Range range, SearchMatchResult? rawMatches, bool captureMatches) {
  if (!captureMatches || rawMatches == null) {
    return FindMatch(range, null);
  }
  return FindMatch(range, rawMatches.groups);
}

/// 1:1: `class LineFeedCounter` — offsets of every `\n`, for CRLF compensation.
class LineFeedCounter {
  LineFeedCounter(String text) {
    for (int i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        _lineFeedsOffsets.add(i);
      }
    }
  }

  final List<int> _lineFeedsOffsets = <int>[];

  /// 1:1: `findLineFeedCountBeforeOffset(offset)` — binary search.
  int findLineFeedCountBeforeOffset(int offset) {
    final List<int> offsets = _lineFeedsOffsets;
    int min = 0;
    int max = offsets.length - 1;

    if (max == -1) {
      // no line feeds
      return 0;
    }

    if (offset <= offsets[0]) {
      // before the first line feed
      return 0;
    }

    while (min < max) {
      final int mid = min + ((max - min) ~/ 2);

      if (offsets[mid] >= offset) {
        max = mid - 1;
      } else {
        if (offsets[mid + 1] >= offset) {
          // bingo!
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

/// 1:1: `export class Searcher`.
///
/// Dart has no `lastIndex`, so this class keeps the scan cursor and resolves each
/// step with `firstMatch` on a substring, then translates the index back. The
/// sequence of returned matches (and the guards against repeats) is the same.
class Searcher {
  Searcher(this.wordSeparators, RegExp searchRegex)
      : _searchRegex = searchRegex;

  final WordCharacterClassifier? wordSeparators;
  final RegExp _searchRegex;

  int _cursor = 0;
  int _prevMatchStartIndex = -1;
  int _prevMatchLength = 0;

  /// 1:1: `reset(lastIndex)`.
  void reset(int lastIndex) {
    _cursor = lastIndex;
    _prevMatchStartIndex = -1;
    _prevMatchLength = 0;
  }

  /// 1:1: `next(text)`.
  ///
  /// Upstream resumes a global regex from `lastIndex` on the whole text so
  /// anchors keep their context. Dart's `RegExp` has no mutable `lastIndex`,
  /// and `firstMatch` on a substring would let `^` match at the substring
  /// start (e.g. at every column); [allMatches] over the full text from
  /// [_cursor] preserves the anchor semantics.
  SearchMatchResult? next(String text) {
    final int textLength = text.length;

    while (true) {
      if (_cursor > textLength) return null;
      if (_prevMatchStartIndex + _prevMatchLength == textLength) {
        // Reached the end of the line.
        return null;
      }

      final Iterator<RegExpMatch> matches =
          _searchRegex.allMatches(text, _cursor).iterator;
      if (!matches.moveNext()) return null;
      final RegExpMatch m = matches.current;

      final int matchStartIndex = m.start;
      final int matchLength = m.end - m.start;

      if (matchStartIndex == _prevMatchStartIndex &&
          matchLength == _prevMatchLength) {
        if (matchLength == 0) {
          // An empty match never advances, so nudge past it — by two when a
          // surrogate pair sits there, by one otherwise.
          final int codePoint =
              getNextCodePoint(text, textLength, m.end);
          _cursor = m.end + (codePoint > 0xFFFF ? 2 : 1);
          continue;
        }
        // The regex matched the same range twice: stop.
        return null;
      }

      _prevMatchStartIndex = matchStartIndex;
      _prevMatchLength = matchLength;
      _cursor = m.end;

      if (wordSeparators == null ||
          isValidMatch(wordSeparators!, text, textLength, matchStartIndex,
              matchLength)) {
        return _rebase(m, 0);
      }
    }
  }

  /// Re-expresses a substring match's indices as text-absolute ones.
  SearchMatchResult _rebase(RegExpMatch m, int offset) {
    final List<String> groups = <String>[];
    for (int i = 0; i < m.groupCount + 1; i++) {
      groups.add(m.group(i) ?? '');
    }
    return SearchMatchResult(m.start + offset, m.end + offset, m[0] ?? '', groups);
  }
}

/// One match as the searcher reports it: absolute indices plus capture groups.
///
/// Dart's `RegExpMatch` cannot be re-based in place, so the searcher returns this
/// value type instead. It carries exactly the fields `createFindMatch` reads.
class SearchMatchResult {
  const SearchMatchResult(
      this.start, this.end, this.group0, this.groups);

  /// Absolute start index in the searched text.
  final int start;

  /// Absolute end index (exclusive).
  final int end;

  /// `m[0]`.
  final String group0;

  /// `m[0]`, `m[1]`, … — index 0 is the whole match.
  final List<String> groups;

  int get length => end - start;
}

/// 1:1: `leftIsWordBounday` (sic — the TS name has the typo).
bool _leftIsWordBoundary(WordCharacterClassifier wordSeparators, String text,
    int textLength, int matchStartIndex, int matchLength) {
  if (matchStartIndex == 0) {
    // Match starts at start of string.
    return true;
  }

  final int charBefore = text.codeUnitAt(matchStartIndex - 1);
  if (wordSeparators.get(charBefore) != WordCharacterClass.regular) {
    // The character before the match is a word separator.
    return true;
  }

  if (charBefore == 0x0D || charBefore == 0x0A) {
    // The character before the match is a line break.
    return true;
  }

  if (matchLength > 0) {
    final int firstCharInMatch = text.codeUnitAt(matchStartIndex);
    if (wordSeparators.get(firstCharInMatch) != WordCharacterClass.regular) {
      // The first character inside the match is a word separator.
      return true;
    }
  }

  return false;
}

/// 1:1: `rightIsWordBounday`.
bool _rightIsWordBoundary(WordCharacterClassifier wordSeparators, String text,
    int textLength, int matchStartIndex, int matchLength) {
  if (matchStartIndex + matchLength == textLength) {
    // Match ends at end of string.
    return true;
  }

  final int charAfter = text.codeUnitAt(matchStartIndex + matchLength);
  if (wordSeparators.get(charAfter) != WordCharacterClass.regular) {
    // The character after the match is a word separator.
    return true;
  }

  if (charAfter == 0x0D || charAfter == 0x0A) {
    // The character after the match is a line break.
    return true;
  }

  if (matchLength > 0) {
    final int lastCharInMatch =
        text.codeUnitAt(matchStartIndex + matchLength - 1);
    if (wordSeparators.get(lastCharInMatch) != WordCharacterClass.regular) {
      // The last character in the match is a word separator.
      return true;
    }
  }

  return false;
}

/// 1:1: `isValidMatch` — both sides must be word boundaries.
bool isValidMatch(WordCharacterClassifier wordSeparators, String text,
        int textLength, int matchStartIndex, int matchLength) =>
    _leftIsWordBoundary(
            wordSeparators, text, textLength, matchStartIndex, matchLength) &&
        _rightIsWordBoundary(
            wordSeparators, text, textLength, matchStartIndex, matchLength);

/// 1:1: `export class TextModelSearch`.
abstract final class TextModelSearch {
  /// 1:1: `findMatches(model, searchParams, searchRange, captureMatches, limit)`.
  static List<FindMatch> findMatches(SearchableModel model,
      SearchParams searchParams, Range searchRange, bool captureMatches,
      int limitResultCount) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return <FindMatch>[];

    if (searchData.regex.isMultiLine) {
      return _doFindMatchesMultiline(model, searchRange,
          Searcher(searchData.wordSeparators as WordCharacterClassifier?,
              searchData.regex),
          captureMatches, limitResultCount);
    }
    return _doFindMatchesLineByLine(
        model, searchRange, searchData, captureMatches, limitResultCount);
  }

  /// 1:1: `_getMultilineMatchRange` — maps a joined-`\n` offset back onto the
  /// real document, adding one offset per CR when the model is CRLF.
  static Range _getMultilineMatchRange(SearchableModel model, int deltaOffset,
      String text, LineFeedCounter? lfCounter, int matchIndex, String match0) {
    final int startOffset;
    int lineFeedCountBeforeMatch = 0;
    if (lfCounter != null) {
      lineFeedCountBeforeMatch =
          lfCounter.findLineFeedCountBeforeOffset(matchIndex);
      // add as many \r as there were \n
      startOffset = deltaOffset + matchIndex + lineFeedCountBeforeMatch;
    } else {
      startOffset = deltaOffset + matchIndex;
    }

    final int endOffset;
    if (lfCounter != null) {
      final int lineFeedCountBeforeEndOfMatch =
          lfCounter.findLineFeedCountBeforeOffset(matchIndex + match0.length);
      final int lineFeedCountInMatch =
          lineFeedCountBeforeEndOfMatch - lineFeedCountBeforeMatch;
      endOffset = startOffset + match0.length + lineFeedCountInMatch;
    } else {
      endOffset = startOffset + match0.length;
    }

    final Position startPosition = model.getPositionAt(startOffset);
    final Position endPosition = model.getPositionAt(endOffset);
    return Range(startPosition.lineNumber, startPosition.column,
        endPosition.lineNumber, endPosition.column);
  }

  static List<FindMatch> _doFindMatchesMultiline(SearchableModel model,
      Range searchRange, Searcher searcher, bool captureMatches,
      int limitResultCount) {
    final int deltaOffset =
        model.getOffsetAt(searchRange.startLineNumber, searchRange.startColumn);
    // Multiline search always runs over the lines joined with `\n`, so `\n`
    // matches the EOL for both CRLF and LF models; offsets are compensated in
    // `_getMultilineMatchRange`.
    final String text = model.getValueInRange(searchRange, EndOfLinePreference.lf);
    final LineFeedCounter? lfCounter =
        model.getEOL() == '\r\n' ? LineFeedCounter(text) : null;

    final List<FindMatch> result = <FindMatch>[];
    searcher.reset(0);
    SearchMatchResult? m;
    while ((m = searcher.next(text)) != null) {
      result.add(createFindMatchFromMatch(
        _getMultilineMatchRange(
            model, deltaOffset, text, lfCounter, m!.start, m.group0),
        m,
        captureMatches,
      ));
      if (result.length >= limitResultCount) return result;
    }
    return result;
  }

  static List<FindMatch> _doFindMatchesLineByLine(SearchableModel model,
      Range searchRange, SearchData searchData, bool captureMatches,
      int limitResultCount) {
    final List<FindMatch> result = <FindMatch>[];

    // Single-line search range.
    if (searchRange.startLineNumber == searchRange.endLineNumber) {
      final String text = model
          .getLineContent(searchRange.startLineNumber)
          .substring(searchRange.startColumn - 1, searchRange.endColumn - 1);
      _findMatchesInLine(searchData, text, searchRange.startLineNumber,
          searchRange.startColumn - 1, result, captureMatches, limitResultCount);
      return result;
    }

    // First line.
    final String firstText = model
        .getLineContent(searchRange.startLineNumber)
        .substring(searchRange.startColumn - 1);
    _findMatchesInLine(searchData, firstText, searchRange.startLineNumber,
        searchRange.startColumn - 1, result, captureMatches, limitResultCount);

    // Middle lines.
    for (int lineNumber = searchRange.startLineNumber + 1;
        lineNumber < searchRange.endLineNumber &&
            result.length < limitResultCount;
        lineNumber++) {
      _findMatchesInLine(searchData, model.getLineContent(lineNumber),
          lineNumber, 0, result, captureMatches, limitResultCount);
    }

    // Last line.
    if (result.length < limitResultCount) {
      final String lastText = model
          .getLineContent(searchRange.endLineNumber)
          .substring(0, searchRange.endColumn - 1);
      _findMatchesInLine(searchData, lastText, searchRange.endLineNumber, 0,
          result, captureMatches, limitResultCount);
    }

    return result;
  }

  static void _findMatchesInLine(
      SearchData searchData,
      String text,
      int lineNumber,
      int deltaOffset,
      List<FindMatch> result,
      bool captureMatches,
      int limitResultCount) {
    final WordCharacterClassifier? wordSeparators =
        searchData.wordSeparators as WordCharacterClassifier?;
    if (!captureMatches && searchData.simpleSearch != null) {
      final String searchString = searchData.simpleSearch!;
      final int searchStringLen = searchString.length;
      final int textLength = text.length;

      int lastMatchIndex = -searchStringLen;
      while (true) {
        lastMatchIndex = text.indexOf(searchString, lastMatchIndex + searchStringLen);
        if (lastMatchIndex == -1) break;
        if (wordSeparators == null ||
            isValidMatch(wordSeparators, text, textLength, lastMatchIndex,
                searchStringLen)) {
          result.add(FindMatch(
            Range(lineNumber, lastMatchIndex + 1 + deltaOffset, lineNumber,
                lastMatchIndex + 1 + searchStringLen + deltaOffset),
            null,
          ));
          if (result.length >= limitResultCount) return;
        }
      }
      return;
    }

    final Searcher searcher = Searcher(wordSeparators, searchData.regex);
    searcher.reset(0);
    SearchMatchResult? m;
    while ((m = searcher.next(text)) != null) {
      result.add(createFindMatchFromMatch(
        Range(lineNumber, m!.start + 1 + deltaOffset, lineNumber,
            m.start + 1 + m.group0.length + deltaOffset),
        m,
        captureMatches,
      ));
      if (result.length >= limitResultCount) return;
    }
  }

  /// 1:1: `findNextMatch(model, searchParams, searchStart, captureMatches)`.
  static FindMatch? findNextMatch(SearchableModel model,
      SearchParams searchParams, Position searchStart, bool captureMatches) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return null;

    final Searcher searcher = Searcher(
        searchData.wordSeparators as WordCharacterClassifier?,
        searchData.regex);

    if (searchData.regex.isMultiLine) {
      return _doFindNextMatchMultiline(
          model, searchStart, searcher, captureMatches);
    }
    return _doFindNextMatchLineByLine(
        model, searchStart, searcher, captureMatches);
  }

  static FindMatch? _doFindNextMatchMultiline(SearchableModel model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final Position searchTextStart = Position(searchStart.lineNumber, 1);
    final int deltaOffset =
        model.getOffsetAt(searchTextStart.lineNumber, searchTextStart.column);
    final int lineCount = model.getLineCount();
    final String text = model.getValueInRange(
      Range(searchTextStart.lineNumber, searchTextStart.column, lineCount,
          model.getLineMaxColumn(lineCount)),
      EndOfLinePreference.lf,
    );
    final LineFeedCounter? lfCounter =
        model.getEOL() == '\r\n' ? LineFeedCounter(text) : null;
    searcher.reset(searchStart.column - 1);
    final SearchMatchResult? m = searcher.next(text);
    if (m != null) {
      return createFindMatchFromMatch(
        _getMultilineMatchRange(
            model, deltaOffset, text, lfCounter, m.start, m.group0),
        m,
        captureMatches,
      );
    }

    if (searchStart.lineNumber != 1 || searchStart.column != 1) {
      // Try again from the top.
      return _doFindNextMatchMultiline(
          model, const Position(1, 1), searcher, captureMatches);
    }

    return null;
  }

  static FindMatch? _doFindNextMatchLineByLine(SearchableModel model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final int lineCount = model.getLineCount();
    final int startLineNumber = searchStart.lineNumber;

    // Look in the first line.
    final String text = model.getLineContent(startLineNumber);
    final FindMatch? r = _findFirstMatchInLine(
        searcher, text, startLineNumber, searchStart.column, captureMatches);
    if (r != null) return r;

    for (int i = 1; i <= lineCount; i++) {
      final int lineIndex = (startLineNumber + i - 1) % lineCount;
      final String lineText = model.getLineContent(lineIndex + 1);
      final FindMatch? lineResult = _findFirstMatchInLine(
          searcher, lineText, lineIndex + 1, 1, captureMatches);
      if (lineResult != null) return lineResult;
    }

    return null;
  }

  static FindMatch? _findFirstMatchInLine(Searcher searcher, String text,
      int lineNumber, int fromColumn, bool captureMatches) {
    searcher.reset(fromColumn - 1);
    final SearchMatchResult? m = searcher.next(text);
    if (m != null) {
      return createFindMatchFromMatch(
        Range(lineNumber, m.start + 1, lineNumber, m.start + 1 + m.group0.length),
        m,
        captureMatches,
      );
    }
    return null;
  }

  /// 1:1: `findPreviousMatch(model, searchParams, searchStart, captureMatches)`.
  static FindMatch? findPreviousMatch(SearchableModel model,
      SearchParams searchParams, Position searchStart, bool captureMatches) {
    final SearchData? searchData = searchParams.parseSearchRequest();
    if (searchData == null) return null;

    final Searcher searcher = Searcher(
        searchData.wordSeparators as WordCharacterClassifier?,
        searchData.regex);

    if (searchData.regex.isMultiLine) {
      return _doFindPreviousMatchMultiline(
          model, searchStart, searcher, captureMatches);
    }
    return _doFindPreviousMatchLineByLine(
        model, searchStart, searcher, captureMatches);
  }

  static FindMatch? _doFindPreviousMatchMultiline(SearchableModel model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final List<FindMatch> matches = _doFindMatchesMultiline(
      model,
      Range(1, 1, searchStart.lineNumber, searchStart.column),
      searcher,
      captureMatches,
      10 * limitFindCount,
    );
    if (matches.isNotEmpty) return matches[matches.length - 1];

    final int lineCount = model.getLineCount();
    if (searchStart.lineNumber != lineCount ||
        searchStart.column != model.getLineMaxColumn(lineCount)) {
      // Try again with all content.
      return _doFindPreviousMatchMultiline(
          model,
          Position(lineCount, model.getLineMaxColumn(lineCount)),
          searcher,
          captureMatches);
    }

    return null;
  }

  static FindMatch? _doFindPreviousMatchLineByLine(SearchableModel model,
      Position searchStart, Searcher searcher, bool captureMatches) {
    final int lineCount = model.getLineCount();
    final int startLineNumber = searchStart.lineNumber;

    // Look in the first line.
    final String text = model
        .getLineContent(startLineNumber)
        .substring(0, searchStart.column - 1);
    final FindMatch? r =
        _findLastMatchInLine(searcher, text, startLineNumber, captureMatches);
    if (r != null) return r;

    for (int i = 1; i <= lineCount; i++) {
      final int lineIndex = (lineCount + startLineNumber - i - 1) % lineCount;
      final String lineText = model.getLineContent(lineIndex + 1);
      final FindMatch? lineResult = _findLastMatchInLine(
          searcher, lineText, lineIndex + 1, captureMatches);
      if (lineResult != null) return lineResult;
    }

    return null;
  }

  static FindMatch? _findLastMatchInLine(Searcher searcher, String text,
      int lineNumber, bool captureMatches) {
    FindMatch? bestResult;
    searcher.reset(0);
    SearchMatchResult? m;
    while ((m = searcher.next(text)) != null) {
      bestResult = createFindMatchFromMatch(
        Range(lineNumber, m!.start + 1, lineNumber, m.start + 1 + m.group0.length),
        m,
        captureMatches,
      );
    }
    return bestResult;
  }
}
