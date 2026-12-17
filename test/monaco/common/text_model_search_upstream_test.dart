// Upstream: `src/vs/editor/test/common/model/textModelSearch.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/textbuffer/text_model_search.dart`
// (`SearchParams` / `TextModelSearch` / `isMultilineRegexSource`, ported from
// `src/vs/editor/common/model/textModelSearch.ts`) driven through
// `lib/src/monaco/editor_view/text_model.dart` (`TextModel`, which implements
// `SearchableModel`).
//
// Scope note: `test/monaco/textbuffer/upstream_text_model_test.dart` already
// claims the find/capturing/multiline-scan cases of this upstream file through
// the frozen upstream runtime capture. This file therefore ports the upstream
// cases that file does *not* claim — the `parseSearchRequest` /
// `isMultilineRegexSource` pure-logic cases and the three issue regressions
// whose expectations are literal match ranges — so no upstream case is claimed
// twice.
//
// Every expectation below is copied from the upstream `assert.*` calls; none
// was derived from the Dart implementation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart'
    show FindMatch;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_model_search.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/word_character_classifier.dart'
    show usualWordSeparators;

/// Upstream `assertFindMatch(actual, expectedRange, expectedMatches)`:
/// a `FindMatch` is a range plus the capture list (null when not capturing).
String _fmt(FindMatch? actual) {
  if (actual == null) return 'null';
  final List<String>? matches = actual.matches;
  return '${actual.range.startLineNumber}:${actual.range.startColumn}'
      '-${actual.range.endLineNumber}:${actual.range.endColumn}'
      '${matches == null ? '' : ' $matches'}';
}

List<String> _fmtAll(List<FindMatch> matches) =>
    matches.map(_fmt).toList(growable: false);

void main() {
  group('TextModelSearch (upstream common/model/textModelSearch.test.ts)', () {
    test('isMultilineRegexSource', () {
      expect(isMultilineRegexSource('foo'), false);
      expect(isMultilineRegexSource(''), false);
      expect(isMultilineRegexSource('foo\\sbar'), false);
      expect(isMultilineRegexSource('\\\\notnewline'), false);

      expect(isMultilineRegexSource('foo\\nbar'), true);
      expect(isMultilineRegexSource('foo\\nbar\\s'), true);
      expect(isMultilineRegexSource('foo\\r\\n'), true);
      expect(isMultilineRegexSource('\\n'), true);
      expect(isMultilineRegexSource('foo\\W'), true);
      expect(isMultilineRegexSource('foo\n'), true);
      expect(isMultilineRegexSource('foo\r\n'), true);
    });

    test('isMultilineRegexSource correctly identifies multiline patterns', () {
      const List<String> singleLinePatterns = <String>[
        'MARK:\\s*(?<label>.*)\$',
        '^// Header\$',
        '\\s*[-=]+\\s*',
      ];

      const List<String> multiLinePatterns = <String>[
        '^\\/\\/ =+\\n^\\/\\/ (?<label>[^\\n]+?)\\n^\\/\\/ =+\$',
        'header\\r\\nfooter',
        'start\\r|\\nend',
        'top\nmiddle\r\nbottom',
      ];

      for (final String pattern in singleLinePatterns) {
        expect(isMultilineRegexSource(pattern), false,
            reason: 'Pattern should not be multiline: $pattern');
      }

      for (final String pattern in multiLinePatterns) {
        expect(isMultilineRegexSource(pattern), true,
            reason: 'Pattern should be multiline: $pattern');
      }
    });

    test('parseSearchRequest invalid', () {
      // `assertParseSearchResult(searchString, isRegex, matchCase,
      //  wordSeparators, null)` — an unparsable request yields null.
      expect(
          const SearchParams('', true, true, usualWordSeparators)
              .parseSearchRequest(),
          isNull);
      expect(const SearchParams('(', true, false, null).parseSearchRequest(),
          isNull);
    });

    test('\\r can never be found', () {
      final TextModel model = TextModel.createFromString(
          'a\r\nb\r\nc\r\nd\r\ne\r\nf\r\ng\r\nh\r\ni');
      addTearDown(model.dispose);

      expect(model.getEOL(), '\r\n');

      const SearchParams searchParams = SearchParams('\\r\\n', true, false, null);
      final FindMatch? actual =
          TextModelSearch.findNextMatch(model, searchParams, Position(1, 1), true);
      expect(_fmt(actual), 'null');
      expect(
          _fmtAll(TextModelSearch.findMatches(
              model, searchParams, model.getFullModelRange(), true, 1000)),
          isEmpty);
    });

    test('issue #74715. \\d* finds empty string and stops searching.', () {
      final TextModel model = TextModel.createFromString('10.243.30.10');
      addTearDown(model.dispose);

      const SearchParams searchParams = SearchParams('\\d*', true, false, null);

      final List<FindMatch> actual = TextModelSearch.findMatches(
          model, searchParams, model.getFullModelRange(), true, 100);

      // Upstream expectation, verbatim:
      //   new FindMatch(new Range(1, 1, 1, 3), ['10']),
      //   new FindMatch(new Range(1, 3, 1, 3), ['']),
      //   new FindMatch(new Range(1, 4, 1, 7), ['243']),
      //   new FindMatch(new Range(1, 7, 1, 7), ['']),
      //   new FindMatch(new Range(1, 8, 1, 10), ['30']),
      //   new FindMatch(new Range(1, 10, 1, 10), ['']),
      //   new FindMatch(new Range(1, 11, 1, 13), ['10'])
      expect(_fmtAll(actual), <String>[
        '1:1-1:3 [10]',
        '1:3-1:3 []',
        '1:4-1:7 [243]',
        '1:7-1:7 []',
        '1:8-1:10 [30]',
        '1:10-1:10 []',
        '1:11-1:13 [10]',
      ]);
    });

    test('issue #100134. Zero-length matches should properly step over '
        'surrogate pairs', () {
      // `assertFindMatches(text, '()', true, false, null, expected)` — the
      // upstream helper also re-runs the same expectations against a CRLF copy
      // of the model, so both EOL flavours are asserted here.
      //
      // Upstream passes `captureMatches = true`, so each `FindMatch` carries
      // the raw exec result of the pattern `()`: `['', '']` (whole match plus
      // the one empty group), rendered here as `[, ]`.
      void assertFindMatches(String text, List<String> expected) {
        for (final String eol in <String>['\n', '\r\n']) {
          final TextModel model = TextModel.createFromString(
            eol == '\n' ? text : text.replaceAll('\n', '\r\n'),
          );
          addTearDown(model.dispose);
          const SearchParams searchParams = SearchParams('()', true, false, null);
          expect(
              _fmtAll(TextModelSearch.findMatches(
                  model, searchParams, model.getFullModelRange(), true, 1000)),
              expected,
              reason: 'EOL ${eol == '\n' ? 'LF' : 'CRLF'} for $text');
        }
      }

      // 1[Laptop]1 - there should be no matches inside the [Laptop] emoji.
      assertFindMatches('1\uD83D\uDCBB1', <String>[
        '1:1-1:1 [, ]',
        '1:2-1:2 [, ]',
        '1:4-1:4 [, ]',
        '1:5-1:5 [, ]',
      ]);
      // 1[Hacker Cat]1 = 1[Cat Face][ZWJ][Laptop]1 - there should be matches
      // between emoji and ZWJ, and no matches inside either emoji.
      assertFindMatches('1\uD83D\uDC31\u200D\uD83D\uDCBB1', <String>[
        '1:1-1:1 [, ]',
        '1:2-1:2 [, ]',
        '1:4-1:4 [, ]',
        '1:5-1:5 [, ]',
        '1:7-1:7 [, ]',
        '1:8-1:8 [, ]',
      ]);
    });
  });
}
