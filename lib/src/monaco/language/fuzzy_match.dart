// Fuzzy matching for completion / quick-pick filtering.
//
// Suggestions are scored with the real upstream scorer in `filters.ts`
// (`fuzzyScore` / `fuzzyScoreGracefulAggressive`, invoked by
// `completionModel.ts:140,203,219`): every character of the pattern must
// appear in order, and the score favours prefix matches, camel-case /
// separator word starts and consecutive characters. That scorer is ported
// faithfully in `fuzzy_scorer.dart`; the wrappers below delegate to it.
//
// `quickOutlineMatchScore` (Go to Symbol quick-open filters) now delegates to
// the faithful `fuzzyScorer.ts` port in `fuzzy_scorer2.dart` (`prepareQuery` +
// `scoreFuzzy2`, which itself runs `filters.ts`'s `fuzzyScore` with
// `firstMatchCanBeWeak: true, boostFullMatch: true`). (Go to Line quick input
// does not use a fuzzy scorer upstream: `gotoLineQuickAccess.ts` only parses
// line/column/offset numbers.)

import 'fuzzy_scorer.dart';
import 'fuzzy_scorer2.dart';

export 'fuzzy_scorer.dart';
export 'fuzzy_scorer2.dart';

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

/// Upstream `scoreFuzzy2` score for a quick-open filter (`fuzzyScorer.ts:291`):
/// [pattern] is prepared with `prepareQuery` (quotes/wildcards/ellipsis/
/// whitespace stripped, a trailing `#` dropped, platform path separators
/// normalized) and scored against [candidate] with `filters.ts` `fuzzyScore`
/// (`firstMatchCanBeWeak: true, boostFullMatch: true`, i.e. the word-start
/// requirement is off for quick-open, so `oo` matches `fooBar`), returning the
/// exact upstream integer score and highlighting via `createMatches`.
///
/// Returns null when the normalized pattern is empty or does not match
/// (`NO_SCORE2` / `fuzzyScore` undefined), exactly like upstream
/// `scoreFuzzy2`. Note that upstream's Go to Symbol scores the label
/// `$(${kindIcon.id}) name` with `wordStart = symbolLabelIconOffset` and
/// `patternStart = filterPos` (`gotoSymbolQuickAccess.ts:276-319`); this
/// wrapper scores [candidate] as given with offsets 0 (the port's symbol
/// pickers display/render the plain name and have no codicon-prefixed text),
/// so scores of icon-prefixed labels differ from upstream while the ordering
/// and highlight alignments follow the same scorer.
int? quickOutlineMatchScore(String pattern, String candidate) {
  final PreparedQuery query = prepareQuery(pattern);
  return scoreFuzzy2(candidate, query).score;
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
