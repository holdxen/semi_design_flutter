// Fuzzy matching for completion / quick-pick filtering.
//
// Monaco scores suggestions with a fuzzy matcher (`filters.ts` ->
// `scoreItem`): every character of the pattern must appear in order, and the
// score favours prefix matches, word boundaries and consecutive characters.
// This is a compact approximation of that scoring; the important behavioural
// difference from a plain `startsWith` filter is that e.g. `fb` matches
// `fooBar`.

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
}) {
  if (pattern.isEmpty) return 0;
  final String p = pattern.toLowerCase();
  final String c = candidate.toLowerCase();
  int pi = 0;
  int score = 0;
  int lastMatch = -2;
  for (int i = 0; i < c.length && pi < p.length; i++) {
    if (c.codeUnitAt(i) != p.codeUnitAt(pi)) continue;
    // Monaco's default `suggest.matchOnWordStartOnly` rejects a match whose
    // first typed character occurs inside a word (`a` must not match only the
    // final letter of `beta`). Further pattern characters may match inside a
    // word, which permits `fb` to match `fooBar`. With the option off the
    // first match may be weak, exactly like `firstMatchCanBeWeak`.
    if (pi == 0 &&
        matchOnWordStartOnly &&
        !_isWordBoundary(candidate, i)) {
      continue;
    }
    score += 1;
    if (i == 0) score += 12;
    if (i == lastMatch + 1) score += 6;
    if (_isWordBoundary(candidate, i)) score += 4;
    lastMatch = i;
    pi++;
  }
  if (pi < p.length) return null;
  // Prefer shorter candidates when the match quality is equal.
  return score - (c.length ~/ 16);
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
List<int> fuzzyMatchIndices(String pattern, String candidate) {
  if (pattern.isEmpty) return const <int>[];
  final String p = pattern.toLowerCase();
  final String c = candidate.toLowerCase();
  final List<int> indices = <int>[];
  int pi = 0;
  for (int i = 0; i < c.length && pi < p.length; i++) {
    if (c.codeUnitAt(i) == p.codeUnitAt(pi)) {
      if (pi == 0 && !_isWordBoundary(candidate, i)) continue;
      indices.add(i);
      pi++;
    }
  }
  return pi == p.length ? indices : const <int>[];
}
