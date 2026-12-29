// Faithful port of VS Code's base fuzzy scorer (`src/vs/base/common/filters.ts`,
// upstream HEAD `bfbf12b35b9`).
//
// Upstream evidence
// -----------------
// * The suggestion list does **not** use `base/common/fuzzyScorer.ts` (that
//   module is the quick-open / quick-pick scorer: `scoreFuzzy`,
//   `scoreFuzzy2`, `scoreItemFuzzy`, `prepareQuery`, `compareItemsByScore`).
// * `editor/contrib/suggest/browser/suggestModel.ts:620-621` builds
//   `{ ...FuzzyScoreOptions.default,
//      firstMatchCanBeWeak: !editor.getOption(EditorOption.suggest).matchOnWordStartOnly }`
//   and hands it to `new CompletionModel(...)`.
// * `editor/contrib/suggest/browser/completionModel.ts:140` picks
//   `fuzzyScore` (strict) or `fuzzyScoreGracefulAggressive` (when
//   `suggest.filterGraceful` is on and there are at most 2000 items), then
//   scores `item.completion.filterText` or `item.textLabel` with it
//   (`:203`, `:219`). When `filterText` differs from the label the rank comes
//   from the `filterText` match while the highlights are recomputed against
//   the label with `anyScore` (`:213`). The widget renders those highlight
//   ranges with `createMatches(element.score)` (`suggestWidgetRenderer.ts:172`).
// * `editor/contrib/suggest/browser/suggestInlineCompletions.ts:212` uses
//   `{ boostFullMatch: false, firstMatchCanBeWeak: false }` for the inline
//   quick suggestion ("inline" quick suggestions) scorer.
//
// Scope of this port
// ------------------
// Everything below is a 1:1 Dart translation of the `filters.ts` symbols the
// suggestion path depends on:
//
//   * `FuzzyScore` / `FuzzyScore.Default` / `FuzzyScore.isDefault`
//   * `FuzzyScoreOptions` (`default = { boostFullMatch: true, firstMatchCanBeWeak: false }`)
//   * `fuzzyScore` (table/arrow dynamic-programming scorer, `:698-845`),
//     including `isPatternInWord`, `_fillInMaxWordMatchPos`, `_doScore`,
//     `isSeparatorAtPos`, `isWhitespaceAtPos`, `isUpperCaseAtPos`,
//     `isUpper` and `strings.isEmojiImprecise`
//   * `fuzzyScoreGraceful` / `fuzzyScoreGracefulAggressive`
//     (`fuzzyScoreWithPermutations`, `nextTypoPermutation`, `:936-989`)
//   * `anyScore` (`:505-515`)
//   * `createMatches` (`:518-534`)
//   * `compareIgnoreCase` (`base/common/strings.ts:381-383`)
//
// Not ported in this file (not used by the suggest editor code): the rest of
// `filters.ts` (prefix/camel/word/substring filters, `matchesFuzzy`,
// `matchesFuzzy2`). `base/common/fuzzyScorer.ts`'s `prepareQuery` /
// `pieceToQuery` / `scoreFuzzy2` are ported in `fuzzy_scorer2.dart` (wave172;
// they reuse this file's `fuzzyScore` with `firstMatchCanBeWeak: true,
// boostFullMatch: true` and `createMatches`); `scoreFuzzy` /
// `scoreItemFuzzy` / `compareItemsByFuzzyScore` there are not ported yet.
//
// Scores are exact upstream integers (including the `_maxLen = 128` truncation
// and the `Number.MIN_SAFE_INTEGER` sentinel), so the tests can pin upstream's
// exact score values rather than an approximation.

import 'dart:math' as math;

/// Upstream `type FuzzyScore = [score: number, wordStart: number, ...matches: number[]]`.
///
/// 0. [score] — the score; higher is better.
/// 1. [wordStart] — the offset in the word at which matching started.
/// 2. [matches] — matched word offsets relative to [wordStart], stored in
///    reverse pattern order (last pattern character first), exactly like
///    upstream's `score[2..]` array.
class FuzzyScore {
  FuzzyScore(this.score, this.wordStart, this.matches);

  /// Mutable so callers can apply upstream's in-place score overrides
  /// (`candidate[0] -= 3` in graceful permutations and
  /// `item.score[0] = match[0]` in `CompletionModel`).
  int score;

  final int wordStart;

  /// Matched offsets relative to [wordStart], last pattern character first.
  final List<int> matches;

  /// Upstream `FuzzyScore.Default`: no matches with value `-100`.
  static final FuzzyScore defaultScore = FuzzyScore(-100, 0, <int>[]);

  /// Upstream `FuzzyScore.isDefault`.
  bool get isDefault => score == -100 && wordStart == 0 && matches.isEmpty;

  @override
  String toString() => 'FuzzyScore($score, $wordStart, $matches)';
}

/// Upstream `FuzzyScoreOptions` (`filters.ts:684-692`).
///
/// `firstMatchCanBeWeak` is `!editor.suggest.matchOnWordStartOnly`
/// (`suggestModel.ts:621`) and `boostFullMatch` is overridden to `false` by
/// `suggestInlineCompletions.ts:212`.
class FuzzyScoreOptions {
  const FuzzyScoreOptions({
    required this.firstMatchCanBeWeak,
    required this.boostFullMatch,
  });

  /// `FuzzyScoreOptions.default`
  /// (`{ boostFullMatch: true, firstMatchCanBeWeak: false }`).
  static const FuzzyScoreOptions defaultOptions = FuzzyScoreOptions(
    firstMatchCanBeWeak: false,
    boostFullMatch: true,
  );

  final bool firstMatchCanBeWeak;
  final bool boostFullMatch;
}

/// A highlight range (`filters.ts` `IMatch`).
class FuzzyMatch {
  const FuzzyMatch(this.start, this.end);

  final int start;
  final int end;

  @override
  bool operator ==(Object other) =>
      other is FuzzyMatch && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'FuzzyMatch($start, $end)';
}

/// Upstream `FuzzyScorer` (`filters.ts:694-696`).
typedef FuzzyScorer = FuzzyScore? Function(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos, [
  FuzzyScoreOptions options,
]);

/// Upstream `anyScore` has a different signature than [FuzzyScorer] (no
/// options, always returns a score tuple); upstream's tests still pass it
/// where a `FuzzyScorer` is expected. This adapter makes it scorer-shaped.
FuzzyScore anyScoreAsScorer(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos, [
  FuzzyScoreOptions options = FuzzyScoreOptions.defaultOptions,
]) {
  return anyScore(pattern, lowPattern, patternPos, word, lowWord, wordPos);
}

const int _maxLen = 128;

/// Upstream `Number.MIN_SAFE_INTEGER` (-(2^53 - 1)).
const int _minSafeInteger = -9007199254740991;

/// Upstream `isUpper` (`filters.ts:142-144`).
bool isUpperCode(int code) => code >= 0x41 && code <= 0x5A; // A..Z

bool _isSeparatorAtPos(String value, int index) {
  if (index < 0 || index >= value.length) return false;
  final int? code = _codePointAt(value, index);
  switch (code) {
    case 0x5F: // Underline
    case 0x2D: // Dash
    case 0x2E: // Period
    case 0x20: // Space
    case 0x2F: // Slash
    case 0x5C: // Backslash
    case 0x27: // SingleQuote
    case 0x22: // DoubleQuote
    case 0x3A: // Colon
    case 0x24: // DollarSign
    case 0x3C: // LessThan
    case 0x3E: // GreaterThan
    case 0x28: // OpenParen
    case 0x29: // CloseParen
    case 0x5B: // OpenSquareBracket
    case 0x5D: // CloseSquareBracket
    case 0x7B: // OpenCurlyBrace
    case 0x7D: // CloseCurlyBrace
      return true;
    case null:
      return false;
    default:
      return isEmojiImprecise(code);
  }
}

/// `String.prototype.codePointAt` for a UTF-16 index (surrogate pairs are
/// combined, matching JavaScript's semantics used by `isSeparatorAtPos`).
int? _codePointAt(String value, int index) {
  if (index < 0 || index >= value.length) return null;
  final int first = value.codeUnitAt(index);
  if (first >= 0xD800 && first <= 0xDBFF && index + 1 < value.length) {
    final int second = value.codeUnitAt(index + 1);
    if (second >= 0xDC00 && second <= 0xDFFF) {
      return 0x10000 + ((first - 0xD800) << 10) + (second - 0xDC00);
    }
  }
  return first;
}

/// Upstream `strings.isEmojiImprecise` (`base/common/strings.ts:769-777`).
bool isEmojiImprecise(int x) {
  return (x >= 0x1F1E6 && x <= 0x1F1FF) ||
      x == 8986 ||
      x == 8987 ||
      x == 9200 ||
      x == 9203 ||
      (x >= 9728 && x <= 10175) ||
      x == 11088 ||
      x == 11093 ||
      (x >= 127744 && x <= 128591) ||
      (x >= 128640 && x <= 128764) ||
      (x >= 128992 && x <= 129008) ||
      (x >= 129280 && x <= 129535) ||
      (x >= 129648 && x <= 129782);
}

bool _isWhitespaceAtPos(String value, int index) {
  if (index < 0 || index >= value.length) return false;
  final int code = value.codeUnitAt(index);
  return code == 0x20 || code == 0x09; // Space | Tab
}

bool _isUpperCaseAtPos(int pos, String word, String wordLow) {
  // Upstream compares UTF-16 code units: `word[pos] !== wordLow[pos]`.
  // A surrogate pair yields the same high surrogate in both strings.
  return word.codeUnitAt(pos) != wordLow.codeUnitAt(pos);
}

/// Upstream `isPatternInWord` (`filters.ts:646-657`). When
/// [minWordMatchPos] is supplied it records the minimum word position for
/// each pattern position (upstream `fillMinWordPosArr = true`).
bool isPatternInWord(
  String patternLow,
  int patternPos,
  int patternLen,
  String wordLow,
  int wordPos,
  int wordLen, [
  List<int>? minWordMatchPos,
]) {
  while (patternPos < patternLen && wordPos < wordLen) {
    if (patternLow.codeUnitAt(patternPos) == wordLow.codeUnitAt(wordPos)) {
      if (minWordMatchPos != null) {
        minWordMatchPos[patternPos] = wordPos;
      }
      patternPos += 1;
    }
    wordPos += 1;
  }
  return patternPos == patternLen;
}

/// Upstream `_doScore` (`filters.ts:865-931`).
int _doScore(
  String pattern,
  String patternLow,
  int patternPos,
  int patternStart,
  String word,
  String wordLow,
  int wordPos,
  int wordLen,
  int wordStart,
  bool newMatchStart,
  List<bool> outFirstMatchStrong,
) {
  if (patternLow.codeUnitAt(patternPos) != wordLow.codeUnitAt(wordPos)) {
    return _minSafeInteger;
  }

  int score = 1;
  bool isGapLocation = false;
  if (wordPos == patternPos - patternStart) {
    // common prefix: `foobar <-> foobaz`
    score = pattern.codeUnitAt(patternPos) == word.codeUnitAt(wordPos) ? 7 : 5;
  } else if (_isUpperCaseAtPos(wordPos, word, wordLow) &&
      (wordPos == 0 || !_isUpperCaseAtPos(wordPos - 1, word, wordLow))) {
    // hitting upper-case: `foo <-> forOthers`
    score = pattern.codeUnitAt(patternPos) == word.codeUnitAt(wordPos) ? 7 : 5;
    isGapLocation = true;
  } else if (_isSeparatorAtPos(wordLow, wordPos) &&
      (wordPos == 0 || !_isSeparatorAtPos(wordLow, wordPos - 1))) {
    // hitting a separator: `. <-> foo.bar`
    score = 5;
  } else if (_isSeparatorAtPos(wordLow, wordPos - 1) ||
      _isWhitespaceAtPos(wordLow, wordPos - 1)) {
    // post separator: `foo <-> bar_foo`
    score = 5;
    isGapLocation = true;
  }

  if (score > 1 && patternPos == patternStart) {
    outFirstMatchStrong[0] = true;
  }

  if (!isGapLocation) {
    isGapLocation =
        _isUpperCaseAtPos(wordPos, word, wordLow) ||
        _isSeparatorAtPos(wordLow, wordPos - 1) ||
        _isWhitespaceAtPos(wordLow, wordPos - 1);
  }

  if (patternPos == patternStart) {
    // first character in pattern
    if (wordPos > wordStart) {
      // the first pattern character would match a word character that is not
      // at the word start, so introduce a penalty to account for the gap
      // preceding this match
      score -= isGapLocation ? 3 : 5;
    }
  } else {
    if (newMatchStart) {
      // beginning of a new match (gap before this location)
      score += isGapLocation ? 2 : 0;
    } else {
      // part of a contiguous match
      score += isGapLocation ? 0 : 1;
    }
  }

  if (wordPos + 1 == wordLen) {
    // always penalize gaps, but this gives unfair advantages to a match that
    // would match the last character in the word so pretend there is a gap
    // after the last character in the word to normalize things
    score -= isGapLocation ? 3 : 5;
  }

  return score;
}

/// Upstream `fuzzyScore` (`filters.ts:698-845`).
///
/// Returns `null` when [pattern] does not match [word] (or when the first
/// match is weak and [options]`[FuzzyScoreOptions.firstMatchCanBeWeak]` is
/// false).
FuzzyScore? fuzzyScore(
  String pattern,
  String patternLow,
  int patternStart,
  String word,
  String wordLow,
  int wordStart, [
  FuzzyScoreOptions options = FuzzyScoreOptions.defaultOptions,
]) {
  final int patternLen = pattern.length > _maxLen ? _maxLen : pattern.length;
  final int wordLen = word.length > _maxLen ? _maxLen : word.length;

  if (patternStart >= patternLen ||
      wordStart >= wordLen ||
      (patternLen - patternStart) > (wordLen - wordStart)) {
    return null;
  }

  // Run a simple check if the characters of pattern occur (in order) at all in
  // word. If that isn't the case we stop because no match will be possible.
  final List<int> minWordMatchPos = List<int>.filled(patternLen, 0);
  if (!isPatternInWord(
    patternLow,
    patternStart,
    patternLen,
    wordLow,
    wordStart,
    wordLen,
    minWordMatchPos,
  )) {
    return null;
  }

  // Find the max matching word position for each pattern position.
  // NOTE: the min matching word position was filled in above.
  final List<int> maxWordMatchPos = List<int>.filled(patternLen, 0);
  _fillInMaxWordMatchPos(
    patternLen,
    wordLen,
    patternStart,
    wordStart,
    patternLow,
    wordLow,
    maxWordMatchPos,
  );

  // Rows are indexed 1..(patternLen - patternStart); columns are word
  // positions relative to wordStart, indexed 1..(wordLen - wordStart).
  // Row 0 and column 0 stay zero (upstream's preallocated tables are never
  // written there), so every cell read during the fill/backtrack belongs to
  // the current call, exactly like upstream's shared scratch tables.
  final int rowCount = patternLen - patternStart + 1;
  final int columnCount = wordLen - wordStart + 1;
  final List<List<int>> table = List<List<int>>.generate(
    rowCount,
    (_) => List<int>.filled(columnCount, 0),
  );
  final List<List<int>> diag = List<List<int>>.generate(
    rowCount,
    (_) => List<int>.filled(columnCount, 0),
  );
  final List<List<int>> arrows = List<List<int>>.generate(
    rowCount,
    (_) => List<int>.filled(columnCount, 0),
  );

  final List<bool> hasStrongFirstMatch = <bool>[false];

  // Arrow values (upstream `const enum Arrow`).
  const int arrowDiag = 1;
  const int arrowLeft = 2;
  const int arrowLeftLeft = 3;

  // There will be a match, fill in tables.
  int patternPos = patternStart;
  int row = 1;
  int column = 0; // declared outside like upstream's shared `column` variable
  for (; patternPos < patternLen; row++, patternPos++) {
    // Reduce search space to possible matching word positions and to possible
    // access from next row.
    final int minPos = minWordMatchPos[patternPos];
    final int maxPos = maxWordMatchPos[patternPos];
    final int nextMaxPos = patternPos + 1 < patternLen
        ? maxWordMatchPos[patternPos + 1]
        : wordLen;

    column = minPos - wordStart + 1;
    for (int wordPos = minPos; wordPos < nextMaxPos; column++, wordPos++) {
      int score = _minSafeInteger;
      bool canComeDiag = false;

      if (wordPos <= maxPos) {
        score = _doScore(
          pattern,
          patternLow,
          patternPos,
          patternStart,
          word,
          wordLow,
          wordPos,
          wordLen,
          wordStart,
          diag[row - 1][column - 1] == 0,
          hasStrongFirstMatch,
        );
      }

      int diagScore = 0;
      if (score != _minSafeInteger) {
        canComeDiag = true;
        diagScore = score + table[row - 1][column - 1];
      }

      final bool canComeLeft = wordPos > minPos;
      // penalty for a gap start
      final int leftScore = canComeLeft
          ? table[row][column - 1] + (diag[row][column - 1] > 0 ? -5 : 0)
          : 0;

      final bool canComeLeftLeft =
          wordPos > minPos + 1 && diag[row][column - 1] > 0;
      // penalty for a gap start
      final int leftLeftScore = canComeLeftLeft
          ? table[row][column - 2] + (diag[row][column - 2] > 0 ? -5 : 0)
          : 0;

      if (canComeLeftLeft &&
          (!canComeLeft || leftLeftScore >= leftScore) &&
          (!canComeDiag || leftLeftScore >= diagScore)) {
        // always prefer choosing left left to jump over a diagonal because
        // that means a match is earlier in the word
        table[row][column] = leftLeftScore;
        arrows[row][column] = arrowLeftLeft;
        diag[row][column] = 0;
      } else if (canComeLeft && (!canComeDiag || leftScore >= diagScore)) {
        // always prefer choosing left since that means a match is earlier in
        // the word
        table[row][column] = leftScore;
        arrows[row][column] = arrowLeft;
        diag[row][column] = 0;
      } else if (canComeDiag) {
        table[row][column] = diagScore;
        arrows[row][column] = arrowDiag;
        diag[row][column] = diag[row - 1][column - 1] + 1;
      } else {
        throw StateError('not possible');
      }
    }
  }

  if (!hasStrongFirstMatch[0] && !options.firstMatchCanBeWeak) {
    return null;
  }

  // `row` and `column` are the loop variables' post-loop values = the
  // bottom-right cell of the filled region, exactly as in upstream.
  row--;
  column--;

  final FuzzyScore result = FuzzyScore(table[row][column], wordStart, <int>[]);

  int backwardsDiagLength = 0;
  int maxMatchColumn = 0;

  while (row >= 1) {
    // Find the column where we go diagonally up.
    int diagColumn = column;
    do {
      final int arrow = arrows[row][diagColumn];
      if (arrow == arrowLeftLeft) {
        diagColumn = diagColumn - 2;
      } else if (arrow == arrowLeft) {
        diagColumn = diagColumn - 1;
      } else {
        // found the diagonal
        break;
      }
    } while (diagColumn >= 1);

    // Overturn the "forwards" decision if keeping the "backwards" diagonal
    // would give a better match.
    if (backwardsDiagLength >
            1 && // only if we would have a contiguous match of 3 characters
        patternLow.codeUnitAt(patternStart + row - 1) ==
            wordLow.codeUnitAt(
              wordStart + column - 1,
            ) && // only if we can do a contiguous match diagonally
        !_isUpperCaseAtPos(
          diagColumn + wordStart - 1,
          word,
          wordLow,
        ) && // only if the forwards chose diagonal is not an uppercase
        backwardsDiagLength + 1 > diag[row][diagColumn]) {
      // only if our contiguous match would be longer than the "forwards" contiguous match
      diagColumn = column;
    }

    if (diagColumn == column) {
      // this is a contiguous match
      backwardsDiagLength++;
    } else {
      backwardsDiagLength = 1;
    }

    if (maxMatchColumn == 0) {
      // remember the last matched column
      maxMatchColumn = diagColumn;
    }

    row--;
    column = diagColumn - 1;
    result.matches.add(column);
  }

  if (wordLen - wordStart == patternLen && options.boostFullMatch) {
    // the word matches the pattern with all characters: giving the score a
    // total match boost (to come up ahead other words)
    result.score += 2;
  }

  // Add 1 penalty for each skipped character in the word.
  final int skippedCharsCount = maxMatchColumn - patternLen;
  result.score -= skippedCharsCount;

  return result;
}

void _fillInMaxWordMatchPos(
  int patternLen,
  int wordLen,
  int patternStart,
  int wordStart,
  String patternLow,
  String wordLow,
  List<int> maxWordMatchPos,
) {
  int patternPos = patternLen - 1;
  int wordPos = wordLen - 1;
  while (patternPos >= patternStart && wordPos >= wordStart) {
    if (patternLow.codeUnitAt(patternPos) == wordLow.codeUnitAt(wordPos)) {
      maxWordMatchPos[patternPos] = wordPos;
      patternPos--;
    }
    wordPos--;
  }
}

/// Upstream `fuzzyScoreGracefulAggressive` (`filters.ts:936-938`).
FuzzyScore? fuzzyScoreGracefulAggressive(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos, [
  FuzzyScoreOptions options = FuzzyScoreOptions.defaultOptions,
]) {
  return _fuzzyScoreWithPermutations(
    pattern,
    lowPattern,
    patternPos,
    word,
    lowWord,
    wordPos,
    true,
    options,
  );
}

/// Upstream `fuzzyScoreGraceful` (`filters.ts:940-942`).
FuzzyScore? fuzzyScoreGraceful(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos, [
  FuzzyScoreOptions options = FuzzyScoreOptions.defaultOptions,
]) {
  return _fuzzyScoreWithPermutations(
    pattern,
    lowPattern,
    patternPos,
    word,
    lowWord,
    wordPos,
    false,
    options,
  );
}

/// Upstream `fuzzyScoreWithPermutations` (`filters.ts:944-971`).
FuzzyScore? _fuzzyScoreWithPermutations(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos,
  bool aggressive,
  FuzzyScoreOptions options,
) {
  FuzzyScore? top = fuzzyScore(
    pattern,
    lowPattern,
    patternPos,
    word,
    lowWord,
    wordPos,
    options,
  );

  if (top != null && !aggressive) {
    // when using the original pattern yields a result we return it unless we
    // are aggressive and try to find a better alignment, e.g. `cno` ->
    // `^co^ns^ole` or `^c^o^nsole`.
    return top;
  }

  if (pattern.length >= 3) {
    // When the pattern is long enough then try a few (max 7) permutations of
    // the pattern to find a better match. The permutations only swap
    // neighbouring characters, e.g. `cnoso` becomes `conso`, `cnsoo`, `cnoos`.
    final int tries = math.min(7, pattern.length - 1);
    for (
      int movingPatternPos = patternPos + 1;
      movingPatternPos < tries;
      movingPatternPos++
    ) {
      final String? newPattern = _nextTypoPermutation(
        pattern,
        movingPatternPos,
      );
      if (newPattern != null) {
        final FuzzyScore? candidate = fuzzyScore(
          newPattern,
          newPattern.toLowerCase(),
          patternPos,
          word,
          lowWord,
          wordPos,
          options,
        );
        if (candidate != null) {
          candidate.score -= 3; // permutation penalty
          if (top == null || candidate.score > top.score) {
            top = candidate;
          }
        }
      }
    }
  }

  return top;
}

/// Upstream `nextTypoPermutation` (`filters.ts:973-989`).
String? _nextTypoPermutation(String pattern, int patternPos) {
  if (patternPos + 1 >= pattern.length) {
    return null;
  }

  // Upstream indexes UTF-16 code units (single code units become 1-char
  // strings with `String[index]`); use the equivalent `substring`.
  final String swap1 = pattern.substring(patternPos, patternPos + 1);
  final String swap2 = pattern.substring(patternPos + 1, patternPos + 2);

  if (swap1 == swap2) {
    return null;
  }

  return pattern.substring(0, patternPos) +
      swap2 +
      swap1 +
      pattern.substring(patternPos + 2);
}

/// Upstream `anyScore` (`filters.ts:505-515`): loop over pattern starts
/// `0..min(13, pattern.length)` with `firstMatchCanBeWeak: true` and
/// `boostFullMatch: true`, returning `[0, wordPos]` when nothing matches.
///
/// Used by `CompletionModel` to compute label highlights when the item's
/// `filterText` differs from its label (`completionModel.ts:213`).
FuzzyScore anyScore(
  String pattern,
  String lowPattern,
  int patternPos,
  String word,
  String lowWord,
  int wordPos,
) {
  const int maxScoreStart = 13;
  final int max = math.min(maxScoreStart, pattern.length);
  for (; patternPos < max; patternPos++) {
    final FuzzyScore? result = fuzzyScore(
      pattern,
      lowPattern,
      patternPos,
      word,
      lowWord,
      wordPos,
      const FuzzyScoreOptions(firstMatchCanBeWeak: true, boostFullMatch: true),
    );
    if (result != null) {
      return result;
    }
  }
  return FuzzyScore(0, wordPos, <int>[]);
}

/// Upstream `createMatches` (`filters.ts:518-534`): turns a [FuzzyScore] into
/// merged absolute highlight ranges (`score[i] + wordStart`, adjacent ranges
/// joined). Returns an empty list for `null`.
List<FuzzyMatch> createMatches(FuzzyScore? score) {
  if (score == null) {
    return const <FuzzyMatch>[];
  }
  final List<FuzzyMatch> res = <FuzzyMatch>[];
  final int wordPos = score.wordStart;
  for (int i = score.matches.length - 1; i >= 0; i--) {
    final int pos = score.matches[i] + wordPos;
    if (res.isNotEmpty && res.last.end == pos) {
      res[res.length - 1] = FuzzyMatch(res.last.start, pos + 1);
    } else {
      res.add(FuzzyMatch(pos, pos + 1));
    }
  }
  return res;
}

/// Ascending character indices of [score]'s matches relative to its own word
/// (equivalent to `createMatches(score)` expanded per character).
List<int> fuzzyScoreIndices(FuzzyScore? score) {
  if (score == null) return const <int>[];
  final List<int> indices = <int>[];
  for (final FuzzyMatch match in createMatches(score)) {
    for (int i = match.start; i < match.end; i++) {
      indices.add(i);
    }
  }
  return indices;
}

/// Upstream `compareIgnoreCase` (`base/common/strings.ts:381-430`):
/// ASCII fast path comparing upper-cased letters, falling back to lower-cased
/// substring comparison for non-ASCII code units.
int compareIgnoreCase(String a, String b) {
  int aStart = 0;
  int bStart = 0;
  final int aEnd = a.length;
  final int bEnd = b.length;
  for (; aStart < aEnd && bStart < bEnd; aStart++, bStart++) {
    int codeA = a.codeUnitAt(aStart);
    int codeB = b.codeUnitAt(bStart);

    if (codeA == codeB) {
      continue;
    }

    if (codeA >= 128 || codeB >= 128) {
      // not ASCII letters -> fallback to lower-casing strings
      return _compareStrings(
        a.substring(aStart, aEnd).toLowerCase(),
        b.substring(bStart, bEnd).toLowerCase(),
      );
    }

    // map lower-case ASCII letter onto upper-case variants
    if (codeA >= 0x61 && codeA <= 0x7A) {
      codeA -= 32;
    }
    if (codeB >= 0x61 && codeB <= 0x7A) {
      codeB -= 32;
    }

    final int diff = codeA - codeB;
    if (diff == 0) {
      continue;
    }

    return diff;
  }

  final int aLen = aEnd - aStart;
  final int bLen = bEnd - bStart;
  if (aLen < bLen) return -1;
  if (aLen > bLen) return 1;
  return 0;
}

/// Upstream `strings.compare` (lexicographic UTF-16 code-unit comparison).
int _compareStrings(String a, String b) {
  final int len = math.min(a.length, b.length);
  for (int i = 0; i < len; i++) {
    final int diff = a.codeUnitAt(i) - b.codeUnitAt(i);
    if (diff != 0) return diff;
  }
  return a.length - b.length;
}
