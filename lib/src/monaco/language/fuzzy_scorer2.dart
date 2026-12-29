// Faithful port of VS Code's quick-open / quick-pick fuzzy scorer
// (`src/vs/base/common/fuzzyScorer.ts`, upstream HEAD `bfbf12b35b9`).
//
// Upstream evidence
// -----------------
// * `fuzzyScorer.ts:287-337` — `FuzzyScore2` (`[number | undefined, IMatch[]]`),
//   `NO_SCORE2`, `scoreFuzzy2(target, query, patternStart = 0, wordStart = 0)`
//   (multiple inputs when `query.values.length > 1`, single input otherwise)
//   and `doScoreFuzzy2Single`, which delegates to `filters.ts`
//   `fuzzyScore(query.normalized, query.normalizedLowercase, patternStart,
//   target, target.toLowerCase(), wordStart,
//   { firstMatchCanBeWeak: true, boostFullMatch: true })` and converts the
//   `FuzzyScore` with `filters.ts` `createMatches`. `fuzzyScore` /
//   `createMatches` are already ported 1:1 in `fuzzy_scorer.dart`.
// * `fuzzyScorer.ts:601-646` — `normalizeMatches` / `matchOverlaps`.
// * `fuzzyScorer.ts:822-951` — `IPreparedQueryPiece`, `IPreparedQuery`,
//   `prepareQuery`, `normalizeQuery` and both `pieceToQuery` overloads.
// * `fuzzyScorer.ts:25-283` (`scoreFuzzy` + dynamic-programming matrix) is a
//   different algorithm ("alternate fuzzy scorer implementation"), used by
//   `scoreItemFuzzy` / `compareItemsByFuzzyScore` for quick-open items with a
//   label, description and path; it is not needed by the Go to Symbol /
//   workspace-symbol (`#`) pickers, which call `scoreFuzzy2`.
// * `editor/contrib/quickAccess/browser/gotoSymbolQuickAccess.ts:11,193,
//   247-330,357-366` — Go to Symbol: `prepareQuery(value.trim())`,
//   `filterBySymbolKind = query.original.indexOf(':') === 0`,
//   `filterPos = filterBySymbolKind ? 1 : 0`, split into `symbolQuery` /
//   `containerQuery` via `pieceToQuery`, then `scoreFuzzy2(symbolLabelWithIcon,
//   {...query, values: undefined}, filterPos, symbolLabelIconOffset)`,
//   `scoreFuzzy2(symbolLabelWithIcon, symbolQuery, filterPos,
//   symbolLabelIconOffset)`, `scoreFuzzy2(containerLabel, containerQuery)`.
// * `workbench/contrib/search/browser/symbolsQuickAccess.ts:24,101,111-112,
//   149,157,180` — workspace symbols (`#`): `prepareQuery(filter)`,
//   two-part symbol/container split, `scoreFuzzy2(symbolLabel,
//   {...query, values: undefined}, 0, 0)`, `scoreFuzzy2(symbolLabel,
//   symbolQuery, 0, 0)`, `scoreFuzzy2(containerLabel, containerQuery)`.
//
// Dart API notes
// -------------
// * `scoreFuzzy2` returns a [FuzzyScore2] (`score` is null for NO_SCORE2)
//   instead of JS's `[number | undefined, IMatch[]]` tuple.
// * Upstream overloads `pieceToQuery(piece)` and `pieceToQuery(pieces[])`;
//   Dart has no overloads, so the single-piece form is [pieceToQuery] and the
//   list form is [piecesToQuery] (both call `prepareQuery` exactly like
//   upstream).
// * `prepareQuery`'s platform separator follows `defaultTargetPlatform`
//   (Windows `\`, otherwise `/`), the same convention as `glob_pattern.dart`'s
//   `isWindows` / `separator`; an explicit [separator] override is offered for
//   tests of both upstream branches.
// * `scoreItemFuzzy` / `compareItemsByFuzzyScore` / `FuzzyScorerCache` /
//   `IItemAccessor` (`fuzzyScorer.ts:341-820`, the `scoreFuzzy`-based
//   label+description+path scorer) are not ported here: neither the Go to
//   Symbol picker nor the workspace-symbol picker uses them (they sort with
//   their own `compareByScore` / `compareSymbols`). They remain a gap for a
//   future quick-open / `AnythingQuickAccessProvider` port.

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'fuzzy_scorer.dart'
    show FuzzyMatch, FuzzyScore, FuzzyScoreOptions, createMatches, fuzzyScore;

/// Upstream `FuzzyScore2 = [number | undefined, IMatch[]]`
/// (`fuzzyScorer.ts:287`): the score (null for no match) and highlight ranges.
class FuzzyScore2 {
  const FuzzyScore2(this.score, this.matches);

  /// The score, or null for `NO_SCORE2` (no match).
  final int? score;

  /// Highlight ranges (`IMatch[]`), ascending and distinct for multi queries.
  final List<FuzzyMatch> matches;

  bool get isMatch => score != null;

  @override
  String toString() => 'FuzzyScore2($score, $matches)';
}

/// Upstream `NO_SCORE2` (`fuzzyScorer.ts:289`).
const FuzzyScore2 noScore2 = FuzzyScore2(null, <FuzzyMatch>[]);

/// Upstream `IPreparedQueryPiece` (`fuzzyScorer.ts:822-849`).
class PreparedQueryPiece {
  const PreparedQueryPiece({
    required this.original,
    required this.originalLowercase,
    required this.pathNormalized,
    required this.normalized,
    required this.normalizedLowercase,
    required this.expectContiguousMatch,
  });

  /// The original query piece as provided as input.
  final String original;
  final String originalLowercase;

  /// Original normalized to platform separators (Windows `\`, Posix `/`).
  final String pathNormalized;

  /// In addition to the normalized path: whitespace, wildcards, quotes,
  /// ellipsis and trailing hash characters removed.
  final String normalized;
  final String normalizedLowercase;

  /// The query is wrapped in quotes: it must be a contiguous substring.
  final bool expectContiguousMatch;

  @override
  String toString() => 'PreparedQueryPiece($original -> $normalized)';
}

/// Upstream `IPreparedQuery` (`fuzzyScorer.ts:852-866`).
class PreparedQuery extends PreparedQueryPiece {
  const PreparedQuery({
    required super.original,
    required super.originalLowercase,
    required super.pathNormalized,
    required super.normalized,
    required super.normalizedLowercase,
    required super.expectContiguousMatch,
    this.values,
    required this.containsPathSeparator,
  });

  /// Query split by spaces into pieces (null when there was no single-space
  /// split, or when every piece normalized to empty).
  final List<PreparedQueryPiece>? values;

  /// Whether the query contains path separator(s) or not.
  final bool containsPathSeparator;

  /// Upstream `{ ...query, values: undefined }` (used by Go to Symbol /
  /// workspace symbols to try the entire query against the label before
  /// falling back to the first-piece symbol query).
  PreparedQuery withoutValues() => PreparedQuery(
    original: original,
    originalLowercase: originalLowercase,
    pathNormalized: pathNormalized,
    normalized: normalized,
    normalizedLowercase: normalizedLowercase,
    expectContiguousMatch: expectContiguousMatch,
    values: null,
    containsPathSeparator: containsPathSeparator,
  );
}

/// Upstream `scoreFuzzy2(target, query, patternStart = 0, wordStart = 0)`
/// (`fuzzyScorer.ts:291-301`).
///
/// Scores [target] against [query]: when the query is a [PreparedQuery] with
/// more than one space-separated piece (`values.length > 1`), every piece must
/// match and the scores are summed (`doScoreFuzzy2Multiple`); otherwise the
/// single query is scored (`doScoreFuzzy2Single`). [patternStart] skips leading
/// pattern characters (Go to Symbol's `:` category prefix) and [wordStart]
/// skips leading target characters (the `$(kind-icon) ` symbol label prefix).
FuzzyScore2 scoreFuzzy2(
  String target,
  PreparedQueryPiece query, {
  int patternStart = 0,
  int wordStart = 0,
}) {
  if (query is PreparedQuery) {
    final List<PreparedQueryPiece>? values = query.values;
    if (values != null && values.length > 1) {
      return _doScoreFuzzy2Multiple(target, values, patternStart, wordStart);
    }
  }
  return _doScoreFuzzy2Single(target, query, patternStart, wordStart);
}

/// Upstream `doScoreFuzzy2Multiple` (`fuzzyScorer.ts:303-322`).
FuzzyScore2 _doScoreFuzzy2Multiple(
  String target,
  List<PreparedQueryPiece> queryPieces,
  int patternStart,
  int wordStart,
) {
  int totalScore = 0;
  final List<FuzzyMatch> totalMatches = <FuzzyMatch>[];

  for (final PreparedQueryPiece queryPiece in queryPieces) {
    final FuzzyScore2 result = _doScoreFuzzy2Single(
      target,
      queryPiece,
      patternStart,
      wordStart,
    );
    final int? score = result.score;
    if (score == null) {
      // If a single query value does not match, return with no score
      // entirely: we require all queries to match.
      return noScore2;
    }

    totalScore += score;
    totalMatches.addAll(result.matches);
  }

  // If we have a score, ensure that the positions are sorted in ascending
  // order and distinct.
  return FuzzyScore2(totalScore, _normalizeMatches(totalMatches));
}

/// Upstream `doScoreFuzzy2Single` (`fuzzyScorer.ts:324-333`).
///
/// The scorer is `filters.ts` `fuzzyScore` with `firstMatchCanBeWeak: true`
/// (the word-start restriction is disabled for quick-open) and
/// `boostFullMatch: true`, then `filters.ts` `createMatches`.
FuzzyScore2 _doScoreFuzzy2Single(
  String target,
  PreparedQueryPiece query,
  int patternStart,
  int wordStart,
) {
  final FuzzyScore? score = fuzzyScore(
    query.normalized,
    query.normalizedLowercase,
    patternStart,
    target,
    target.toLowerCase(),
    wordStart,
    const FuzzyScoreOptions(firstMatchCanBeWeak: true, boostFullMatch: true),
  );
  if (score == null) {
    return noScore2;
  }

  return FuzzyScore2(score.score, createMatches(score));
}

/// Upstream `normalizeMatches` (`fuzzyScorer.ts:601-628`): sort matches by
/// start and merge those that overlap (touching ranges count as overlapping,
/// exactly like upstream's `matchOverlaps`).
List<FuzzyMatch> _normalizeMatches(List<FuzzyMatch> matches) {
  // Sort matches by start to be able to normalize.
  final List<FuzzyMatch> sortedMatches = List<FuzzyMatch>.of(matches)
    ..sort((FuzzyMatch matchA, FuzzyMatch matchB) {
      return matchA.start - matchB.start;
    });

  // Merge matches that overlap.
  final List<FuzzyMatch> normalizedMatches = <FuzzyMatch>[];
  FuzzyMatch? currentMatch;
  for (final FuzzyMatch match in sortedMatches) {
    if (currentMatch == null || !_matchOverlaps(currentMatch, match)) {
      currentMatch = match;
      normalizedMatches.add(match);
    } else {
      currentMatch = FuzzyMatch(
        currentMatch.start < match.start ? currentMatch.start : match.start,
        currentMatch.end > match.end ? currentMatch.end : match.end,
      );
      normalizedMatches[normalizedMatches.length - 1] = currentMatch;
    }
  }

  return normalizedMatches;
}

/// Upstream `matchOverlaps` (`fuzzyScorer.ts:631-645`).
bool _matchOverlaps(FuzzyMatch matchA, FuzzyMatch matchB) {
  if (matchA.end < matchB.start) {
    return false; // A ends before B starts
  }
  if (matchB.end < matchA.start) {
    return false; // B ends before A starts
  }
  return true;
}

/// Upstream `queryExpectsExactMatch` (`fuzzyScorer.ts:869-871`): a query
/// wrapped in double quotes expects a contiguous match (no fuzzy matching).
bool _queryExpectsExactMatch(String query) =>
    query.startsWith('"') && query.endsWith('"');

/// Upstream `MULTIPLE_QUERY_VALUES_SEPARATOR` (`fuzzyScorer.ts:877`).
const String _multipleQueryValuesSeparator = ' ';

/// Upstream `prepareQuery(original)` (`fuzzyScorer.ts:878-918`).
///
/// [separator] defaults to the upstream platform separator (`\` on Windows,
/// `/` elsewhere; `path.ts` `sep` / `isWindows`).
PreparedQuery prepareQuery(String original, {String? separator}) {
  final String sep =
      separator ??
      (defaultTargetPlatform == TargetPlatform.windows ? r'\' : '/');
  final String originalLowercase = original.toLowerCase();
  final _NormalizedQuery normalizedQuery = _normalizeQuery(original, sep);
  final String pathNormalized = normalizedQuery.pathNormalized;
  final String normalized = normalizedQuery.normalized;
  final String normalizedLowercase = normalizedQuery.normalizedLowercase;
  final bool containsPathSeparator = pathNormalized.contains(sep);
  final bool expectExactMatch = _queryExpectsExactMatch(original);

  List<PreparedQueryPiece>? values;

  final List<String> originalSplit = original.split(
    _multipleQueryValuesSeparator,
  );
  if (originalSplit.length > 1) {
    for (final String originalPiece in originalSplit) {
      final bool expectExactMatchPiece = _queryExpectsExactMatch(originalPiece);
      final _NormalizedQuery normalizedPiece = _normalizeQuery(
        originalPiece,
        sep,
      );

      if (normalizedPiece.normalized.isNotEmpty) {
        (values ??= <PreparedQueryPiece>[]).add(
          PreparedQueryPiece(
            original: originalPiece,
            originalLowercase: originalPiece.toLowerCase(),
            pathNormalized: normalizedPiece.pathNormalized,
            normalized: normalizedPiece.normalized,
            normalizedLowercase: normalizedPiece.normalizedLowercase,
            expectContiguousMatch: expectExactMatchPiece,
          ),
        );
      }
    }
  }

  return PreparedQuery(
    original: original,
    originalLowercase: originalLowercase,
    pathNormalized: pathNormalized,
    normalized: normalized,
    normalizedLowercase: normalizedLowercase,
    values: values,
    containsPathSeparator: containsPathSeparator,
    expectContiguousMatch: expectExactMatch,
  );
}

class _NormalizedQuery {
  const _NormalizedQuery(
    this.pathNormalized,
    this.normalized,
    this.normalizedLowercase,
  );

  final String pathNormalized;
  final String normalized;
  final String normalizedLowercase;
}

/// Upstream `normalizeQuery` (`fuzzyScorer.ts:920-941`).
_NormalizedQuery _normalizeQuery(String original, String sep) {
  // Upstream `isWindows` branches on the platform separator: Windows maps
  // `/` to `\`, Posix maps `\` to `/` (`path.ts` `sep`).
  final String pathNormalized = sep == r'\'
      ? original.replaceAll('/', r'\')
      : original.replaceAll(r'\', '/');

  // Remove certain characters that help find better results:
  // - quotes: used for exact match search
  // - wildcards: used for fuzzy matching
  // - whitespace: used to separate queries
  // - ellipsis: sometimes used to indicate any path segments
  // - trailing hash: used by some language servers (e.g. rust-analyzer) as
  //   query modifiers
  String normalized = pathNormalized.replaceAll(RegExp(r'[\*\u2026\s"]'), '');
  // `.replace(/(?<=.)#$/, '')`: drop a trailing `#` when at least one
  // character precedes it.
  if (normalized.length > 1 && normalized.endsWith('#')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }

  return _NormalizedQuery(pathNormalized, normalized, normalized.toLowerCase());
}

/// Upstream `pieceToQuery(piece)` (`fuzzyScorer.ts:943-951`): an already
/// prepared piece is returned to a full query via `prepareQuery(piece.original)`
/// (the normalized forms agree).
PreparedQuery pieceToQuery(PreparedQueryPiece piece, {String? separator}) =>
    prepareQuery(piece.original, separator: separator);

/// Upstream `pieceToQuery(pieces[])` (`fuzzyScorer.ts:943-951`): the pieces'
/// originals joined with a space and prepared again.
PreparedQuery piecesToQuery(
  List<PreparedQueryPiece> pieces, {
  String? separator,
}) => prepareQuery(
  pieces
      .map((PreparedQueryPiece piece) => piece.original)
      .join(_multipleQueryValuesSeparator),
  separator: separator,
);
