// Upstream-derived tests for the faithful port of VS Code's quick-open /
// quick-pick fuzzy scorer (`lib/src/monaco/language/fuzzy_scorer2.dart`,
// `lib/src/monaco/language/fuzzy_match.dart` `quickOutlineMatchScore`,
// `lib/src/monaco/editor_view/symbols_quick_access.dart`).
//
// Upstream reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `src/vs/base/common/fuzzyScorer.ts:287-337` — `FuzzyScore2`,
//    `NO_SCORE2`, `scoreFuzzy2`, `doScoreFuzzy2Multiple`,
//    `doScoreFuzzy2Single` (`filters.ts` `fuzzyScore` with
//    `{ firstMatchCanBeWeak: true, boostFullMatch: true }` + `createMatches`).
//  * `fuzzyScorer.ts:601-646` — `normalizeMatches` / `matchOverlaps`.
//  * `fuzzyScorer.ts:822-951` — `IPreparedQueryPiece` / `IPreparedQuery` /
//    `prepareQuery` / `normalizeQuery` / `pieceToQuery`.
//  * `src/vs/base/test/common/fuzzyScorer.test.ts` — upstream test cases
//    ported verbatim (each cites its `test(...)` name + line).
//  * `editor/contrib/quickAccess/browser/gotoSymbolQuickAccess.ts:193,\
//    247-330,357-366` — Go to Symbol: `prepareQuery`, `filterPos`,
//    `scoreFuzzy2(symbolLabelWithIcon, ..., filterPos, symbolLabelIconOffset)`,
//    `pieceToQuery` symbol/container split.
//  * `workbench/contrib/search/browser/symbolsQuickAccess.ts:101,\
//    111-112,149,157,180` — workspace symbols (`#`).
//
// Exact expected scores / match ranges were captured by executing the upstream
// TypeScript `fuzzyScorer.ts` with Node (oracle harness), not by running the
// old approximation. The previous `quickOutlineMatchScore` approximation was
// removed in wave172 (it returned 0 for an empty pattern, did not strip
// wildcards/quotes/trailing `#`, and used different weights), so its values
// are only cited in comments as the RED-before baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/fuzzy_match.dart';

/// `IMatch` flattened to `[start, end]` pairs for readable expectations.
List<List<int>> _ranges(List<FuzzyMatch> matches) => <List<int>>[
  for (final FuzzyMatch match in matches) <int>[match.start, match.end],
];

/// Port of upstream `_doScore2(target, query, matchOffset)` (`fuzzyScorer.test.ts:95-100`).
FuzzyScore2 _doScore2(String target, String query, {int matchOffset = 0}) =>
    scoreFuzzy2(target, prepareQuery(query), wordStart: matchOffset);

void main() {
  group(
    'prepareQuery (fuzzyScorer.test.ts:1236-1303, fuzzyScorer.ts:878-941)',
    () {
      test('strips spaces, wildcards, ellipsis and a trailing hash', () {
        expect(prepareQuery(' f*a ').normalized, 'fa');
        expect(prepareQuery(' f\u2026a ').normalized, 'fa');
        expect(prepareQuery('main#').normalized, 'main');
        expect(prepareQuery('main#').original, 'main#');
        expect(prepareQuery('foo*').normalized, 'foo');
        expect(prepareQuery('foo*').original, 'foo*');
        // `(strip [*…\s"])` then `(?<=.)#$`: only one trailing # disappears.
        expect(prepareQuery('main##').normalized, 'main#');
        expect(prepareQuery('foo#*').normalized, 'foo');
      });

      test('original / lowercase / normalized fields', () {
        final PreparedQuery query = prepareQuery('model Tester.ts');
        expect(query.original, 'model Tester.ts');
        expect(query.originalLowercase, 'model tester.ts');
        expect(query.normalized, 'modelTester.ts');
        expect(query.expectContiguousMatch, isFalse);
        expect(
          prepareQuery('Model Tester.ts').normalizedLowercase,
          'modeltester.ts',
        );
        expect(prepareQuery('ModelTester.ts').containsPathSeparator, isFalse);
        expect(prepareQuery('Model/Tester.ts').containsPathSeparator, isTrue);
        expect(prepareQuery('"hello"').expectContiguousMatch, isTrue);
        expect(prepareQuery('"hello"').normalized, 'hello');
      });

      test(
        'splits on single spaces into values whose normalized forms survive',
        () {
          final PreparedQuery query = prepareQuery('He*llo World');
          expect(query.original, 'He*llo World');
          expect(query.normalized, 'HelloWorld');
          expect(query.normalizedLowercase, 'helloworld');
          expect(query.values?.length, 2);
          expect(query.values?[0].original, 'He*llo');
          expect(query.values?[0].normalized, 'Hello');
          expect(query.values?[0].normalizedLowercase, 'hello');
          expect(query.values?[1].original, 'World');
          expect(query.values?[1].normalized, 'World');
          expect(query.values?[1].normalizedLowercase, 'world');

          final PreparedQuery restoredQuery = piecesToQuery(query.values!);
          expect(restoredQuery.original, query.original);
          expect(restoredQuery.values?.length, query.values?.length);
          expect(
            restoredQuery.containsPathSeparator,
            query.containsPathSeparator,
          );
          // `pieceToQuery(piece)` re-prepares the piece's original text.
          final PreparedQuery first = pieceToQuery(query.values![0]);
          expect(first.original, 'He*llo');
          expect(first.normalized, 'Hello');
          expect(first.values, isNull);
        },
      );

      test('spaces that are empty are dropped from values', () {
        final PreparedQuery query = prepareQuery(' Hello   World  \t');
        expect(query.original, ' Hello   World  \t');
        expect(query.originalLowercase, ' hello   world  \t');
        expect(query.normalized, 'HelloWorld');
        expect(query.normalizedLowercase, 'helloworld');
        expect(query.values?.length, 2);
        expect(query.values?[0].original, 'Hello');
        expect(query.values?[0].originalLowercase, 'hello');
        expect(query.values?[1].original, 'World');
        expect(query.values?[1].originalLowercase, 'world');
        // No single-space split -> values is undefined (`originalSplit.length === 1`).
        expect(prepareQuery('foo').values, isNull);
        // Split exists but every piece normalizes to empty -> values stays undefined
        // (upstream only allocates `values` when a piece survives).
        expect(prepareQuery('   ').values, isNull);
      });

      test('path separator normalization follows the platform', () {
        // Posix (the default on this host; `separator: '/'` pins the branch):
        // backslashes become `/`, as upstream's `isWindows ? ... : ...`.
        final PreparedQuery posix = prepareQuery(r'\some\path', separator: '/');
        expect(posix.pathNormalized, '/some/path');
        expect(posix.normalized, '/some/path');
        expect(posix.containsPathSeparator, isTrue);
        expect(
          prepareQuery('/some/path', separator: '/').pathNormalized,
          '/some/path',
        );
        expect(
          prepareQuery('/some/path', separator: '/').containsPathSeparator,
          isTrue,
        );

        // Windows branch (`separator: r'\'`): slashes become `\`.
        final PreparedQuery windows = prepareQuery(
          'C:/some/path',
          separator: r'\',
        );
        expect(windows.pathNormalized, r'C:\some\path');
        expect(windows.normalized, r'C:\some\path');
        expect(windows.containsPathSeparator, isTrue);
        expect(
          prepareQuery(r'C:\some\path', separator: r'\').pathNormalized,
          r'C:\some\path',
        );
      });

      test('a quoted query keeps quotes out of normalized but sets expectContiguousMatch', () {
        final PreparedQuery query = prepareQuery('"main"');
        expect(query.original, '"main"');
        expect(query.normalized, 'main');
        expect(query.expectContiguousMatch, isTrue);
        expect(prepareQuery('main').expectContiguousMatch, isFalse);
      });
    },
  );

  group('scoreFuzzy2 (fuzzyScorer.test.ts:1305-1378)', () {
    test('fuzzyScore2 (matching): full and camel-case matches at wordStart 0 and 3', () {
      const String target = 'HelLo-World';
      for (final int offset in <int>[0, 3]) {
        final String shiftedTarget = offset == 0 ? target : '123$target';
        // `_doScore2(offset === 0 ? target : `123${target}`, 'HelLo-World', offset)`
        final FuzzyScore2 full = _doScore2(
          shiftedTarget,
          'HelLo-World',
          matchOffset: offset,
        );
        expect(full.score, offset == 0 ? 82 : 38);
        expect(_ranges(full.matches), <List<int>>[
          <int>[0 + offset, target.length + offset],
        ]);
        // `HW`
        final FuzzyScore2 hw = _doScore2(
          shiftedTarget,
          'HW',
          matchOffset: offset,
        );
        expect(hw.score, 1);
        expect(_ranges(hw.matches), <List<int>>[
          <int>[0 + offset, 1 + offset],
          <int>[6 + offset, 7 + offset],
        ]);
      }
    });

    test('fuzzyScore2 (multiple queries): all pieces must match, ranges normalized', () {
      const String target = 'HelLo-World';
      final FuzzyScore2 firstSingle = _doScore2(target, 'HelLo');
      final FuzzyScore2 secondSingle = _doScore2(target, 'World');
      final List<List<int>> firstAndSecondSingleMatches = <List<int>>[
        ..._ranges(firstSingle.matches),
        ..._ranges(secondSingle.matches),
      ];
      expect(firstSingle.score, 33);
      expect(secondSingle.score, 1);

      void assertScore(FuzzyScore2 multi) {
        expect(
          (multi.score ?? 0) >=
              ((firstSingle.score ?? 0) + (secondSingle.score ?? 0)),
          isTrue,
        );
        expect(_ranges(multi.matches), firstAndSecondSingleMatches);
      }

      final FuzzyScore2 multiOrder = _doScore2(target, 'HelLo World');
      expect(multiOrder.score, 34);
      assertScore(multiOrder);

      final FuzzyScore2 reverseOrder = _doScore2(target, 'World HelLo');
      expect(reverseOrder.score, 34);
      assertScore(reverseOrder);

      // Repeated identical piece: `normalizeMatches` merges the overlapping
      // ranges into one [0, 5) range.
      final FuzzyScore2 repeated = _doScore2(target, 'World HelLo World');
      expect(repeated.score, 35);
      expect(_ranges(repeated.matches), <List<int>>[
        <int>[0, 5],
        <int>[6, 11],
      ]);

      // Any non-matching piece -> NO_SCORE2.
      final FuzzyScore2 worldNothing = _doScore2(target, 'World HelLo Nothing');
      expect(worldNothing.score, isNull);
      expect(worldNothing.matches, isEmpty);

      final FuzzyScore2 moreNothing = _doScore2(target, 'More Nothing');
      expect(moreNothing.score, isNull);
      expect(moreNothing.matches, isEmpty);
    });

    test('fuzzyScore2 (#95716): emoji match', () {
      const String target = '# ❌ Wow';
      final FuzzyScore2 score = _doScore2(target, '❌');
      expect(score.score, isNotNull);
      expect(score.score, -5);
      expect(_ranges(score.matches), <List<int>>[
        <int>[2, 3],
      ]);
    });

    test('normalizeMatches merges touching/overlapping ranges', () {
      const String target = 'HelLo-World';
      // `HelLo HelLo` scores both pieces identically at [0,5); upstream
      // `normalizeMatches` merges them into a single range because
      // `matchOverlaps` treats touching ranges (`end < start`) as overlapping.
      final FuzzyScore2 repeated = _doScore2(target, 'HelLo HelLo');
      expect(repeated.score, 66);
      expect(_ranges(repeated.matches), <List<int>>[
        <int>[0, 5],
      ]);
    });

    test('empty normalized query is NO_SCORE2 (filters.ts:703)', () {
      expect(prepareQuery('').normalized, '');
      expect(_doScore2('anything', '').score, isNull);
      expect(_doScore2('anything', '*').score, isNull);
      expect(_doScore2('anything', '   ').score, isNull);
    });
  });

  group('quotes and special characters (fuzzyScorer.test.ts:1380-1451)', () {
    test(
      'Using quotes should expect contiguous matches match (scoreFuzzy gap)',
      () {
        // Upstream `fuzzyScorer.test.ts:1380-1386` drives `_doScore`, i.e.
        // `fuzzyScorer.ts:25` `scoreFuzzy(..., allowNonContiguousMatches =
        // !expectContiguousMatch)` — a different algorithm from `scoreFuzzy2`.
        // `scoreFuzzy` is part of the not-yet-ported `scoreItemFuzzy` /
        // `compareItemsByFuzzyScore` family, so this upstream case is recorded
        // as a remaining gap. `scoreFuzzy2` itself ignores
        // `expectContiguousMatch` (`doScoreFuzzy2Single` only passes
        // `firstMatchCanBeWeak: true, boostFullMatch: true` to `fuzzyScore`).
        expect(prepareQuery('"contiguous"').expectContiguousMatch, isTrue);
        expect(prepareQuery('"contiguous"').normalized, 'contiguous');
        final FuzzyScore2 fuzzy = _doScore2('contiguous', '"contiguous"');
        expect(fuzzy.score, 76);
        expect(_ranges(fuzzy.matches), <List<int>>[
          <int>[0, 10],
        ]);
        // Non-contiguous fuzzy still matches the typo'd quote query, whereas
        // upstream's `scoreFuzzy(... false)` would not (`filters.ts:487-500`).
        final FuzzyScore2 typo = _doScore2('contiguous', '"contguous"');
        expect(typo.score, isNotNull);
      },
    );

    test('Using quotes should highlight contiguous indexes (scoreFuzzy gap)', () {
      // Upstream `_doScore('2021-7-26.md', '"26"')` (scoreFuzzy without fuzzy)
      // gives score 14 with matches [7,8]. `scoreFuzzy2` (weak fuzzyScore)
      // instead aligns the first '2' at index 0 and '6' at index 8: -9 with
      // ranges [0,1),[8,9). The contiguous `scoreFuzzy` path is not ported.
      final FuzzyScore2 fuzzy = _doScore2('2021-7-26.md', '"26"');
      expect(fuzzy.score, -9);
      expect(_ranges(fuzzy.matches), <List<int>>[
        <int>[0, 1],
        <int>[8, 9],
      ]);
    });

    test('Workspace symbol search with special characters (#, *)', () {
      for (final (String target, String rawQuery, String normalized, int score)
          in <(String, String, String, int)>[
            ('main', 'main#', 'main', 28),
            ('foo', 'foo*', 'foo', 20),
            ('MyClass', 'MyClass#*', 'MyClass', 51),
            ('MyClass', 'MC#', 'MC', 5),
            ('#SpecialFunction', '#SpecialFunction', '#SpecialFunction', 122),
            ('#', '#', '#', 4),
          ]) {
        final PreparedQuery query = prepareQuery(rawQuery);
        expect(query.original, rawQuery);
        expect(query.normalized, normalized);
        final FuzzyScore2 result = _doScore2(target, rawQuery);
        expect(result.score, score, reason: rawQuery);
        expect(result.matches, isNotEmpty, reason: rawQuery);
      }
      // RED-before: the old `quickOutlineMatchScore` returned null for
      // `main#`/`main`, `foo*`/`foo`, `MyClass#*`/`MyClass` and `MC#`/`MyClass`
      // (it did not strip wildcards/quotes/trailing `#` before matching).
      expect(quickOutlineMatchScore('main#', 'main'), 28);
      expect(quickOutlineMatchScore('foo*', 'foo'), 20);
      expect(quickOutlineMatchScore('MyClass#*', 'MyClass'), 51);
      expect(quickOutlineMatchScore('MC#', 'MyClass'), 5);
      expect(quickOutlineMatchScore('f*b', 'fooBar'), 2);
    });
  });

  group('Go to Symbol label scoring (gotoSymbolQuickAccess.ts:247-330)', () {
    test('wordStart skips the \$(kind) icon prefix and patternStart skips the : category prefix', () {
      // `symbolLabelWithIcon = `$(${icon}) ${symbolLabel}``; `symbolLabelIconOffset`
      // is the prefix length. `filterPos = filterBySymbolKind ? 1 : 0`.
      const String methodBar = r'$(symbol-method) bar';
      final int iconOffset = methodBar.length - 'bar'.length;
      expect(iconOffset, 17);

      // Filter `:ba` (kind grouping): patternStart = 1 skips ':'.
      final FuzzyScore2 kindFiltered = scoreFuzzy2(
        methodBar,
        prepareQuery(':ba'),
        patternStart: 1,
        wordStart: iconOffset,
      );
      expect(kindFiltered.score, 5);
      expect(_ranges(kindFiltered.matches), <List<int>>[
        <int>[17, 19],
      ]);

      // Filter `bar`: patternStart = 0, icon prefix skipped via wordStart.
      final FuzzyScore2 full = scoreFuzzy2(
        methodBar,
        prepareQuery('bar'),
        wordStart: iconOffset,
      );
      expect(full.score, 6);
      expect(_ranges(full.matches), <List<int>>[
        <int>[17, 20],
      ]);

      // Filter `ba` against the icon-prefixed label with wordStart: the score
      // differs from scoring the bare name (`quickOutlineMatchScore('ba','bar')`
      // = 10) because the target still starts with `$(symbol-method) ` — the
      // upstream label-includes-icon behavior; matching alignment is [17,19).
      final FuzzyScore2 prefixed = scoreFuzzy2(
        methodBar,
        prepareQuery('ba'),
        wordStart: iconOffset,
      );
      expect(prefixed.score, 2);
      expect(_ranges(prefixed.matches), <List<int>>[
        <int>[17, 19],
      ]);

      // `:to` on a function: patternStart = 1, wordStart = icon offset.
      const String functionTopLevel = r'$(symbol-function) topLevel';
      final int topOffset = functionTopLevel.length - 'topLevel'.length;
      final FuzzyScore2 top = scoreFuzzy2(
        functionTopLevel,
        prepareQuery(':to'),
        patternStart: 1,
        wordStart: topOffset,
      );
      expect(top.score, 3);
      expect(_ranges(top.matches), <List<int>>[
        <int>[19, 21],
      ]);

      // Without the icon prefix and with wordStart 0 (the port's plain-name
      // label): `:ba` with patternStart = 1 scores the bare name `bar`
      // differently (13: pattern `ba` starts at pattern index 1, skipping the
      // ':' but matching at word position 0 as a prefix), while the upstream
      // icon-prefixed label with wordStart 17 gives 5. `ba` matches with 10.
      final FuzzyScore2 bareKind = scoreFuzzy2(
        'bar',
        prepareQuery(':ba'),
        patternStart: 1,
      );
      expect(bareKind.score, 13);
      expect(_ranges(bareKind.matches), <List<int>>[
        <int>[0, 2],
      ]);
      expect(scoreFuzzy2('bar', prepareQuery('ba')).score, 10);
    });

    test(
      'full query first, then symbolQuery + containerQuery (pieceToQuery)',
      () {
        final PreparedQuery query = prepareQuery('bar foo');
        expect(query.values?.length, 2);
        final PreparedQuery symbolQuery = pieceToQuery(query.values![0]);
        final PreparedQuery containerQuery = piecesToQuery(
          query.values!.skip(1).toList(),
        );
        expect(symbolQuery.original, 'bar');
        expect(symbolQuery.normalized, 'bar');
        expect(containerQuery.original, 'foo');
        expect(containerQuery.normalized, 'foo');

        const String label = r'$(symbol-method) bar';
        // Trying the entire query against the label fails (`bar` then `foo`).
        final FuzzyScore2 full = scoreFuzzy2(
          label,
          query.withoutValues(),
          wordStart: 17,
        );
        expect(full.score, isNull);
        // Symbol query matches, container query ('foo' vs container 'Foo')
        // matches separately: 6 + 18 = 24 (container scored with offsets 0).
        final FuzzyScore2 symbol = scoreFuzzy2(
          label,
          symbolQuery,
          wordStart: 17,
        );
        expect(symbol.score, 6);
        expect(_ranges(symbol.matches), <List<int>>[
          <int>[17, 20],
        ]);
        final FuzzyScore2 container = scoreFuzzy2('Foo', containerQuery);
        expect(container.score, 18);
        expect(_ranges(container.matches), <List<int>>[
          <int>[0, 3],
        ]);
        // Full-query label match (`change log` vs `change log`): the entire
        // query (`normalized: 'changelog'`, spaces stripped) is consumed and
        // the container query is skipped upstream.
        final PreparedQuery changeLog = prepareQuery('change log');
        expect(changeLog.normalized, 'changelog');
        final FuzzyScore2 labelMatch = scoreFuzzy2(
          'change log',
          changeLog.withoutValues(),
        );
        expect(labelMatch.score, 47);
        expect(_ranges(labelMatch.matches), <List<int>>[
          <int>[0, 6],
          <int>[7, 10],
        ]);
      },
    );
  });

  group('workspace symbol scoring (symbolsQuickAccess.ts:149,157,180)', () {
    test('plain label scores and DP highlight ranges', () {
      FuzzyScore2 s(String target, String query) =>
          scoreFuzzy2(target, prepareQuery(query));

      // `foo` on `FooBar`/`foo`/`BarFoo`: 16 / 20 / -2 (old approximation:
      // 37 / 58 / 33, with the word-boundary weights changed).
      expect(s('FooBar', 'foo').score, 16);
      expect(_ranges(s('FooBar', 'foo').matches), <List<int>>[
        <int>[0, 3],
      ]);
      expect(s('foo', 'foo').score, 20);
      expect(s('BarFoo', 'foo').score, -2);
      expect(_ranges(s('BarFoo', 'foo').matches), <List<int>>[
        <int>[3, 6],
      ]);

      // Camel-case DP alignment: `fb` on `FooBar` -> f(0), B(3).
      expect(s('FooBar', 'fb').score, 0);
      expect(_ranges(s('FooBar', 'fb').matches), <List<int>>[
        <int>[0, 1],
        <int>[3, 4],
      ]);
      // `oob` on `FooBar` -> contiguous `ooB` at [1,4).
      expect(s('FooBar', 'oob').score, -3);
      expect(_ranges(s('FooBar', 'oob').matches), <List<int>>[
        <int>[1, 4],
      ]);

      // Container label `Gamma • src/a.dart` with `gam`.
      expect(s('Gamma • src/a.dart', 'gam').score, 16);
      expect(_ranges(s('Gamma • src/a.dart', 'gam').matches), <List<int>>[
        <int>[0, 3],
      ]);

      // Two-part query `alpha gam`: full-query attempt on the label fails
      // (`alpha` then `gam`), so the label scores the first piece (`alpha` ->
      // 36 on `alpha`) and the container scores `gam` (16). Upstream sums
      // symbolScore += containerScore.
      final PreparedQuery twoPart = prepareQuery('alpha gam');
      expect(scoreFuzzy2('alpha', twoPart.withoutValues()).score, isNull);
      expect(scoreFuzzy2('alpha', pieceToQuery(twoPart.values![0])).score, 36);
      final FuzzyScore2 container = scoreFuzzy2(
        'Gamma • src/a.dart',
        piecesToQuery(twoPart.values!.skip(1).toList()),
      );
      expect(container.score, 16);
      expect(_ranges(container.matches), <List<int>>[
        <int>[0, 3],
      ]);
    });
  });

  group('quickOutlineMatchScore now delegates to scoreFuzzy2 (wave172)', () {
    test('exact upstream scores replace the approximation (RED-before values in comments)', () {
      // (query, target, upstream score, old approximation score)
      final List<(String, String, int, int?)> cases =
          <(String, String, int, int?)>[
            ('foo', 'fooBar', 18, 38),
            ('foo', 'barFoo', -2, 33),
            ('fb', 'fooBar', 2, 22),
            ('fb', 'fabric', -3, 17),
            ('fb', 'FooBar', 0, 21),
            ('bar', 'foobAr', -5, 31),
            ('bar', 'bar', 20, 58),
            ('bar', 'barFoo', 18, 38),
            ('bar', 'bxaXR', -4, 19),
            ('bar', 'handleBars', -5, 33),
            ('oo', 'fooBar', -8, 12),
            ('a', 'beta', -12, 0),
            ('a', 'Alpha', 0, 12),
            ('a', 'Gamma', -10, 0),
            ('aa', 'Alpha', -7, 12),
            ('aa', 'Gamma', -16, 1),
            ('abc', 'abcd', 18, 38),
            ('abc', 'axbxc', -8, 20),
            ('abc', 'ABC', 14, 55),
            ('abc', 'aBc', 17, 65),
            ('te', 'Tester', 8, 24),
            ('te', 'tester', 10, 25),
            ('FB', 'FooBar', 4, 23),
            ('cc', 'camelCase', 0, 18),
            ('cc', 'cC', 11, 53),
            ('ma', 'Gamma', -10, 12),
            ('ma', 'magic', 10, 26),
            ('dir', 'directory', 18, 37),
            ('foo', 'FooBar', 16, 37),
            ('foo', 'foo', 20, 58),
            ('TEdit', 'TextEditor', 9, 57),
          ];
      for (final (String query, String target, int upstream, int? old)
          in cases) {
        expect(
          quickOutlineMatchScore(query, target),
          upstream,
          reason: 'query=$query target=$target (old approximation: $old)',
        );
      }
    });

    test('normalized queries now match (old approximation returned null)', () {
      // RED-before: the old DP approximation did not call `prepareQuery`, so
      // `*`, `"`, `…` and a trailing `#` stayed in the pattern and failed.
      expect(quickOutlineMatchScore('main#', 'main'), 28);
      expect(quickOutlineMatchScore('foo*', 'foo'), 20);
      expect(quickOutlineMatchScore('MC#', 'MyClass'), 5);
      expect(quickOutlineMatchScore('f*b', 'fooBar'), 2);
      expect(quickOutlineMatchScore('"26"', '2021-7-26.md'), isNotNull);
      expect(prepareQuery('"26"').expectContiguousMatch, isTrue);
      // Old approximation returned 0 for an empty pattern; upstream
      // `scoreFuzzy2` returns NO_SCORE2 (score undefined) => null here.
      expect(quickOutlineMatchScore('', 'anything'), isNull);
      expect(quickOutlineMatchScore('*', 'anything'), isNull);
    });

    test(
      'ordering flips vs the approximation: fooBar > FooBar > BarFoo for foo',
      () {
        // Upstream: fooBar(18) > FooBar(16) > BarFoo(-2).
        // Old approximation: fooBar(38) > FooBar(37) > BarFoo(33): the old
        // scores differed by only 1 between fooBar and FooBar.
        final int fooBar = quickOutlineMatchScore('foo', 'fooBar')!;
        final int capitalFooBar = quickOutlineMatchScore('foo', 'FooBar')!;
        final int barFoo = quickOutlineMatchScore('foo', 'BarFoo')!;
        expect(fooBar, 18);
        expect(capitalFooBar, 16);
        expect(barFoo, -2);
        expect(capitalFooBar - barFoo, 18);
      },
    );

    test('does not consult expectContiguousMatch (upstream scoreFuzzy2 ignores it)', () {
      // Upstream `doScoreFuzzy2Single` passes only firstMatchCanBeWeak and
      // boostFullMatch to `fuzzyScore`; quotes merely strip from normalized.
      const String target = 'contiguous';
      final FuzzyScore2 quoted = scoreFuzzy2(
        target,
        prepareQuery('"contiguous"'),
      );
      final FuzzyScore2 plain = scoreFuzzy2(target, prepareQuery('contiguous'));
      expect(quoted.score, plain.score);
      expect(quoted.score, 76);
    });
  });
}
