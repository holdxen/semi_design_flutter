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
int? fuzzyMatchScore(String pattern, String candidate) {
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
    // word, which permits `fb` to match `fooBar`.
    if (pi == 0 && !_isWordBoundary(candidate, i)) continue;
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
int? quickOutlineMatchScore(String pattern, String candidate) {
  if (pattern.isEmpty) return 0;
  final String p = pattern.toLowerCase();
  final String c = candidate.toLowerCase();
  int pi = 0;
  int score = 0;
  int lastMatch = -2;
  for (int i = 0; i < c.length && pi < p.length; i++) {
    if (c.codeUnitAt(i) != p.codeUnitAt(pi)) continue;
    score += 1;
    if (i == 0) score += 12;
    if (i == lastMatch + 1) score += 6;
    if (_isWordBoundary(candidate, i)) score += 4;
    // Matching a separator/word boundary earlier is preferred over matching
    // in the middle of a word.
    if (pi == 0 && !_isWordBoundary(candidate, i)) score -= 2;
    lastMatch = i;
    pi++;
  }
  if (pi < p.length) return null;
  // Prefer shorter candidates when the match quality is equal.
  return score - (c.length ~/ 16);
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
