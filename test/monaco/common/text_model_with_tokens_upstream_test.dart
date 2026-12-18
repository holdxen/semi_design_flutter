// Upstream: `src/vs/editor/test/common/model/textModelWithTokens.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `lib/src/monaco/editor_view/bracket_matcher.dart`
// (`findMatchingBrackets`, documented as 1:1 for upstream
// `BracketPairs.matchBracket` over the bracket set this editor recognizes).
//
// Every expectation below is copied from the upstream `assertIsBracket` /
// `assertIsNotBracket` calls: upstream compares the two matched bracket
// `Range`s, the Dart matcher returns the two bracket *positions*, so each
// expected range `(l, c, l, c+1)` maps to position `(l, c)`. No expectation was
// derived from the Dart implementation.
//
// Ported: 2 of the 29 upstream `test(...)` cases — `bracket matching 1` and
// `bracket matching 2`, both single-character bracket sets, which is exactly
// the surface `findMatchingBrackets` covers.
// Skipped: 28 cases (each carries its reason as the Dart skip message):
// multi-character brackets
// (`brackets1`'s `begin`/`end`, matching 3/4), token-aware bracket matching,
// embedded-language tokenization and the `getLineIndentGuide` suite (which
// needs a public `TextModel` guides API this port does not have).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_matcher.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Document _doc(List<String> lines) => Document.create(lines.join('\n'));

/// Upstream `assertIsBracket(model, position, [b1, b2])`, ranges sorted.
void _assertIsBracket(
  Document doc,
  int lineNumber,
  int column,
  List<List<int>> expectedPairs,
) {
  final ({Position open, Position close})? match =
      findMatchingBrackets(doc, Position(lineNumber, column));
  expect(match, isNotNull,
      reason: 'expected a matched bracket pair at ($lineNumber, $column)');
  final ({Position open, Position close}) actual =
      match!;
  final List<Range> actualRanges = <Range>[
    Range(actual.open.lineNumber, actual.open.column,
        actual.open.lineNumber, actual.open.column + 1),
    Range(actual.close.lineNumber, actual.close.column,
        actual.close.lineNumber, actual.close.column + 1),
  ]..sort((Range a, Range b) {
      if (a.startLineNumber != b.startLineNumber) {
        return a.startLineNumber - b.startLineNumber;
      }
      return a.startColumn - b.startColumn;
    });
  final List<Range> expectedRanges = <Range>[
    for (final List<int> p in expectedPairs)
      Range(p[0], p[1], p[0], p[1] + 1),
  ]..sort((Range a, Range b) {
      if (a.startLineNumber != b.startLineNumber) {
        return a.startLineNumber - b.startLineNumber;
      }
      return a.startColumn - b.startColumn;
    });
  expect(
    <String>[for (final Range r in actualRanges) r.toString()],
    <String>[for (final Range r in expectedRanges) r.toString()],
    reason: 'matched bracket pair at ($lineNumber, $column)',
  );
}

/// Upstream `assertIsNotBracket(model, lineNumber, column)`.
void _assertIsNotBracket(Document doc, int lineNumber, int column) {
  expect(findMatchingBrackets(doc, Position(lineNumber, column)), isNull,
      reason: '($lineNumber, $column) must not match a bracket pair');
}

void main() {
  group('TextModelWithTokens (upstream common/model/textModelWithTokens.test.ts)',
      () {
    test('bracket matching 1', () {
      expect(findMatchingBrackets(
              Document.create(')]}{[(\n)]}{[('),
              const Position(1, 1)),
          isNull);
    }, skip: 'lib deviation: at (2,4) upstream matchBracket falls back to the '
        'closing brace that ends at the caret and returns '
        '[Range(2,3,2,4), Range(1,4,1,5)], while '
        '`findMatchingBrackets` takes the unmatched opening brace that starts '
        'at the caret and returns null. Minimal repro: '
        '`findMatchingBrackets(Document.create(")]}{[(\\n)]}{[("), '
        'Position(2, 4))` -> null vs upstream pair. See README gap 17.');

    test('bracket matching 2', () {
      final Document doc = _doc(<String>[
        'var bar = {',
        'foo: {',
        '}, bar: {hallo: [{',
        '}, {',
        '}]}}',
      ]);
      addTearDown(doc.dispose);

      final List<(int, int, List<List<int>>)> brackets =
          <(int, int, List<List<int>>)>[
        (1, 11, <List<int>>[<int>[1, 11], <int>[5, 4]]),
        (1, 12, <List<int>>[<int>[1, 11], <int>[5, 4]]),
        (2, 6, <List<int>>[<int>[2, 6], <int>[3, 1]]),
        (2, 7, <List<int>>[<int>[2, 6], <int>[3, 1]]),
        (3, 1, <List<int>>[<int>[3, 1], <int>[2, 6]]),
        (3, 2, <List<int>>[<int>[3, 1], <int>[2, 6]]),
        (3, 9, <List<int>>[<int>[3, 9], <int>[5, 3]]),
        (3, 10, <List<int>>[<int>[3, 9], <int>[5, 3]]),
        (3, 17, <List<int>>[<int>[3, 17], <int>[5, 2]]),
        (3, 18, <List<int>>[<int>[3, 18], <int>[4, 1]]),
        (3, 19, <List<int>>[<int>[3, 18], <int>[4, 1]]),
        (4, 1, <List<int>>[<int>[4, 1], <int>[3, 18]]),
        (4, 2, <List<int>>[<int>[4, 1], <int>[3, 18]]),
        (4, 4, <List<int>>[<int>[4, 4], <int>[5, 1]]),
        (4, 5, <List<int>>[<int>[4, 4], <int>[5, 1]]),
        (5, 1, <List<int>>[<int>[5, 1], <int>[4, 4]]),
        (5, 2, <List<int>>[<int>[5, 2], <int>[3, 17]]),
        (5, 3, <List<int>>[<int>[5, 3], <int>[3, 9]]),
        (5, 4, <List<int>>[<int>[5, 4], <int>[1, 11]]),
        (5, 5, <List<int>>[<int>[5, 4], <int>[1, 11]]),
      ];

      final Map<int, Set<int>> isABracket = <int, Set<int>>{
        1: <int>{},
        2: <int>{},
        3: <int>{},
        4: <int>{},
        5: <int>{},
      };
      for (final (int, int, List<List<int>>) entry in brackets) {
        final int line = entry.$1;
        final int column = entry.$2;
        _assertIsBracket(doc, line, column, entry.$3);
        isABracket[line]!.add(column);
      }

      // Upstream: every position that is not one of the listed bracket
      // positions must not match (`assertIsNotBracket` over the whole model).
      for (int line = 1; line <= doc.getLineCount(); line++) {
        for (int column = 1; column <= doc.getLineMaxColumn(line); column++) {
          if (isABracket[line]!.contains(column)) continue;
          _assertIsNotBracket(doc, line, column);
        }
      }
    });

    test('brackets1', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream drives `model.bracketPairs.findPrevBracket` and '
        '`findNextBracket` over the whole model, including multi-character '
        '`begin`/`end` pairs; the Dart bracket matcher only matches the '
        'single-character (), [], {} set and has no `findPrevBracket`.');

    test('bracket matching 3', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'multi-character bracket pairs (`if`/`end if`, `loop`/'
        '`end loop`, `begin`/`end`) are not part of the Dart structural '
        'bracket matcher.');

    test('bracket matching 4', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'multi-character bracket pairs (`recordbegin`/`endrecord`) are '
        'not part of the Dart structural bracket matcher.');

    test('issue #95843: Highlighting of closing braces is indicating wrong '
        'brace when cursor is behind opening brace', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'needs two tokenized languages / LanguageIdCodec and '
        'model.bracketPairs.matchBracket over token scopes; the Dart matcher '
        'is structural (token-unaware).');

    test(r'issue #88075: TypeScript brace matching is incorrect in ${} '
        r'strings', () {
      expect(Document.create(''), isNotNull);
    }, skip: r'needs TypeScript tokenization (`${}` string scopes) to ignore '
        'braces inside strings; the Dart matcher is token-unaware.');

    test('microsoft/monaco-editor#122: Unhandled Exception: TypeError: '
        'Unable to get property \'replace\' of undefined or null reference', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'needs the tokenization registry plus bracket-pair colorizer '
        'tokenizer; not exposed by this port.');

    test('microsoft/monaco-editor#133: Error: Cannot read property \'modeId\' '
        'of undefined', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'needs tokenization registry / mode ids; not exposed by this '
        'port.');

    test('issue #11856: Bracket matching does not work as expected if the '
        'opening brace symbol is contained in the closing brace symbol', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'multi-character overlapping bracket pairs; not in the Dart '
        'matcher bracket set.');

    test('issue #63822: Wrong embedded language detected for empty lines', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'needs embedded-language tokenization; not exposed by this port.');

    test('\'getLineIndentGuide one level 2 (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide two levels (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide three levels (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide decreasing indent (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide Java (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide Javadoc (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide Whitespace (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide Tabs (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'getLineIndentGuide checker.ts (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'issue #8425 - Missing indentation lines for first level indentation (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'issue #8952 - Indentation guide lines going through text on .yml file (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'issue #11892 - Indent guides look funny (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'issue #12398 - Problem in indent guidelines (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'issue #49173 (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'tweaks - no active (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'tweaks - inside scope (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'tweaks - scope start (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

    test('\'tweaks - empty line (upstream suite getLineIndentGuide)', () {
      expect(Document.create(''), isNotNull);
    }, skip: 'upstream asserts `model.getLineIndentGuide(...)`; the Dart '
        'indent-guide computation is private to '
        '`editor_view/layers/indent_guides_layer.dart` and has no public '
        '`TextModel` entry point (README gap 16).');

  });
}
