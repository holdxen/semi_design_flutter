// Fuzzy matching for completion / quick-pick filtering.
//
// Suggestions are scored with the real upstream scorer in `filters.ts`
// (`fuzzyScore` / `fuzzyScoreGracefulAggressive`, invoked by
// `completionModel.ts:140,203,219`): every character of the pattern must
// appear in order, and the score favours prefix matches, camel-case /
// separator word starts and consecutive characters. That scorer is ported
// faithfully in `fuzzy_scorer.dart`; the wrappers below delegate to it.
//
// `quickOutlineMatchScore` (Go to Symbol / Go to Line quick-open filters)
// intentionally stays a documented approximation of `fuzzyScorer.ts`'s
// `scoreFuzzy2`:

import 'fuzzy_scorer.dart';

export 'fuzzy_scorer.dart';

bool _isWordBoundary(String text, int index) {
  if (index == 0) return true;
  final int prev = text.codeUnitAt(index - 1);
  final int current = text.codeUnitAt(index);
  final bool prevLower = prev >= 0x61 && prev <= 0x7A;
  final bool currentUpper = current >= 0x41 && current <= 0x5A;
  final bool prevWord =
      prevLower ||
      (prev >= 0x41 && prev <= 0x5A) ||
      (prev >= 0x30 && prev <= 0x39) ||
      prev == 0x5F;
  final bool currentWord =
      currentUpper ||
      (current >= 0x61 && current <= 0x7A) ||
      (current >= 0x30 && current <= 0x39) ||
      current == 0x5F;
  if (!prevWord && currentWord) return true;
  return prevLower && currentUpper;
}

/// Returns a score if [pattern] is a fuzzy subsequence of [candidate], or
/// null when it is not. Higher is better; an empty pattern always matches.
///
/// [matchOnWordStartOnly] mirrors `editor.suggest.matchOnWordStartOnly`
/// (`editorOptions.ts:827`): when true (the upstream default) the first typed
/// character must match at a word start — `c` matches `Console` but not
/// `description`. When false the first match may be weak (inside a word), so
/// more candidates match, exactly like upstream `fuzzyScore`'s
/// `firstMatchCanBeWeak: !matchOnWordStartOnly` (`filters.ts:686-691`;
/// `suggestModel.ts:621` passes it).
int? fuzzyMatchScore(
  String pattern,
  String candidate, {
  bool matchOnWordStartOnly = true,
  bool filterGraceful = false,
}) {
  if (pattern.isEmpty) return 0;
  final FuzzyScore? score = scoreFuzzyText(
    pattern,
    candidate,
    matchOnWordStartOnly: matchOnWordStartOnly,
    filterGraceful: filterGraceful,
  );
  return score?.score;
}

/// Upstream `FuzzyScore` for [pattern] against [candidate] with the suggest
/// scorer options (`FuzzyScoreOptions.default` with
/// `firstMatchCanBeWeak: !matchOnWordStartOnly`, `boostFullMatch: true`).
///
/// [filterGraceful] selects `fuzzyScoreGracefulAggressive` instead of the
/// strict `fuzzyScore`, mirroring `completionModel.ts:140`.
FuzzyScore? scoreFuzzyText(
  String pattern,
  String candidate, {
  bool matchOnWordStartOnly = true,
  bool filterGraceful = false,
  bool boostFullMatch = true,
}) {
  final FuzzyScorer scorer = filterGraceful
      ? fuzzyScoreGracefulAggressive
      : fuzzyScore;
  return scorer(
    pattern,
    pattern.toLowerCase(),
    0,
    candidate,
    candidate.toLowerCase(),
    0,
    FuzzyScoreOptions(
      firstMatchCanBeWeak: !matchOnWordStartOnly,
      boostFullMatch: boostFullMatch,
    ),
  );
}

/// Scores one suggest item the way `CompletionModel` does
/// (`completionModel.ts:194-225`): the rank comes from matching the typed
/// [word] against `filterText` when it is a string (else the [label]), using
/// [matchOnWordStartOnly] / [filterGraceful]. When `filterText` differs from
/// the label the highlights are recomputed against the label with `anyScore`
/// (`completionModel.ts:213`) — no label match means no highlights, even
/// though the item matched via `filterText`. Returns null when the item does
/// not match.
///
/// The returned score's [FuzzyScore.matches] are label-relative (matching
/// upstream `item.score` as consumed by `suggestWidgetRenderer.ts:172`).
FuzzyScore? scoreSuggestItem(
  String word, {
  required String label,
  String? filterText,
  int wordPos = 0,
  bool matchOnWordStartOnly = true,
  bool filterGraceful = false,
  bool boostFullMatch = true,
}) {
  final String lowWord = word.toLowerCase();
  final FuzzyScorer scorer = filterGraceful
      ? fuzzyScoreGracefulAggressive
      : fuzzyScore;
  final FuzzyScoreOptions options = FuzzyScoreOptions(
    firstMatchCanBeWeak: !matchOnWordStartOnly,
    boostFullMatch: boostFullMatch,
  );
  final String lowLabel = label.toLowerCase();
  if (filterText != null) {
    final FuzzyScore? match = scorer(
      word,
      lowWord,
      wordPos,
      filterText,
      filterText.toLowerCase(),
      0,
      options,
    );
    if (match == null) return null;
    if (compareIgnoreCase(filterText, label) == 0) {
      // filterText and label are actually the same -> use good highlights
      return match;
    }
    // Re-run the scorer on the label in the hope of a result BUT use the rank
    // of the filterText-match.
    final FuzzyScore labelScore = anyScore(
      word,
      lowWord,
      wordPos,
      label,
      lowLabel,
      0,
    );
    return FuzzyScore(match.score, labelScore.wordStart, labelScore.matches);
  }
  return scorer(word, lowWord, wordPos, label, lowLabel, 0, options);
}

/// Subsequence score for editor quick-open filters (`scoreFuzzy2`), without the
/// word-start restriction of [fuzzyMatchScore]: Go to Symbol / Go to Line style
/// pickers match substrings anywhere (`oo` matches `foo`). Higher is better;
/// an empty pattern matches with score 0.
///
/// This is a compact approximation of upstream `fuzzyScore` (the engine behind
/// `scoreFuzzy2`): an optimal alignment is chosen with dynamic programming
/// rather than a greedy left-to-right scan, rewarding consecutive matches,
/// word-boundary matches (`bar|Foo`, `foo|Bar`, separators), an exact-case
/// match and a first-character match, and boosting a full-string match
/// (`boostFullMatch`). Upstream's exact weights (`SCORE_MATCH_WORD` 0.8,
/// `SCORE_MATCH_CONSECUTIVE` 1.0, ...) are not reproduced verbatim, so scores
/// are only comparable for ordering purposes.
int? quickOutlineMatchScore(String pattern, String candidate) {
  if (pattern.isEmpty) return 0;
  final String p = pattern.toLowerCase();
  final String c = candidate.toLowerCase();
  final int pLen = p.length;
  final int cLen = c.length;
  if (pLen > cLen) return null;
  // Quick rejection: every pattern character must occur in order.
  int scan = 0;
  for (int i = 0; i < cLen && scan < pLen; i++) {
    if (c.codeUnitAt(i) == p.codeUnitAt(scan)) scan++;
  }
  if (scan < pLen) return null;

  const int negative = -1 << 30;
  // `best[pi][ci]`: best score matching pattern[0..pi] with pattern[pi] at
  // target[ci].
  final List<List<int>> best = List<List<int>>.generate(
    pLen,
    (_) => List<int>.filled(cLen, negative),
  );
  for (int ci = 0; ci < cLen; ci++) {
    if (c.codeUnitAt(ci) != p.codeUnitAt(0)) continue;
    int score = 1;
    if (ci == 0) {
      score += 12;
    } else if (_isWordBoundary(candidate, ci)) {
      score += 8;
    } else {
      // `firstMatchCanBeWeak` still allows a middle-of-word first match, but
      // it ranks below a word-start match.
      score -= 2;
    }
    if (candidate.codeUnitAt(ci) == pattern.codeUnitAt(0)) score += 1;
    best[0][ci] = score;
  }
  for (int pi = 1; pi < pLen; pi++) {
    for (int ci = pi; ci < cLen; ci++) {
      if (c.codeUnitAt(ci) != p.codeUnitAt(pi)) continue;
      int rowScore = negative;
      for (int prev = pi - 1; prev < ci; prev++) {
        final int previous = best[pi - 1][prev];
        if (previous == negative) continue;
        int score = previous + 4;
        if (ci == prev + 1) {
          score += 7; // consecutive
        } else {
          // Inner gap: prefer tight matches without making gaps fatal.
          score -= (ci - prev - 1) * 2;
        }
        if (_isWordBoundary(candidate, ci)) score += 8;
        if (candidate.codeUnitAt(ci) == pattern.codeUnitAt(pi)) score += 1;
        if (score > rowScore) rowScore = score;
      }
      best[pi][ci] = rowScore;
    }
  }
  int? result;
  for (int ci = pLen - 1; ci < cLen; ci++) {
    final int score = best[pLen - 1][ci];
    if (score == negative) continue;
    // Trailing gap + candidate length tie-breaker.
    final int total = score - (cLen - ci - 1) ~/ 4;
    if (result == null || total > result) result = total;
  }
  if (result == null) return null;
  // Upstream `boostFullMatch`: the whole target matched the query.
  if (pLen == cLen) result += 20;
  return result;
}

/// Character indices of [candidate] matched by [pattern] (for highlighting).
List<int> fuzzyMatchIndices(
  String pattern,
  String candidate, {
  bool matchOnWordStartOnly = true,
  bool filterGraceful = false,
}) {
  if (pattern.isEmpty) return const <int>[];
  return fuzzyScoreIndices(
    scoreFuzzyText(
      pattern,
      candidate,
      matchOnWordStartOnly: matchOnWordStartOnly,
      filterGraceful: filterGraceful,
    ),
  );
}
