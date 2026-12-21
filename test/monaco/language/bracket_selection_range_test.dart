// Port of the bracket-selection cases in
// `src/vs/editor/contrib/smartSelect/test/browser/smartSelect.test.ts`
// (`bfbf12b35b9`): `assertRanges(new BracketSelectionRangeProvider(), 'value|', ...)`.
//
// The upstream "mockJSMode" language configuration declares the bracket pairs
// `()`, `{}`, `[]`; the provider receives them through its `brackets` argument
// (upstream reads them from `model.bracketPairs`/the language configuration).
// Expected ranges come from the source test verbatim.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart'
    show CharacterPair;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart'
    show TypeScriptTokenizer;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// `mockJSMode`'s `brackets` from the upstream test setup.
const List<CharacterPair> mockJSBrackets = <CharacterPair>[
  CharacterPair('(', ')'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
];

CancellationToken _token() => (CancellationTokenSource()..token).token;

/// The JavaScript/TypeScript bracket configuration from
/// `extensions/typescript-basics/language-configuration.json`: the template
/// interpolation pair (`${` / `}`) is listed first, exactly like upstream.
const List<CharacterPair> scriptBrackets = <CharacterPair>[
  CharacterPair('\${', '}'),
  CharacterPair('{', '}'),
  CharacterPair('[', ']'),
  CharacterPair('(', ')'),
];

/// The built-in TypeScript tokenizer (real Monarch-equivalent support, so
/// template literals, strings, comments and regexes carry standard token types).
LanguageTokenizationRegistry _scriptTokenization() =>
    LanguageTokenizationRegistry()
      ..register('typescript', const TypeScriptTokenizer());

/// Upstream `assertRanges(provider, value, ...expected)`.
Future<void> _assertRanges(String value, List<String> expected) async {
  final int index = value.indexOf('|');
  final String text = value.replaceRange(index, index + 1, '');
  final Document model = Document.create(text);
  final Position position = model.getPositionAt(index);
  final List<List<SelectionRange>>? all = await BracketSelectionRangeProvider(
    brackets: mockJSBrackets,
  ).provideSelectionRanges(model, <Position>[position], _token());
  final List<String> actual = <String>[
    for (final SelectionRange range in all![0])
      Range.lift(range.range)!.toString(),
  ];
  expect(actual, expected);
  model.dispose();
}

/// `_assertRanges` variant that configures the token-aware provider:
/// [tokenizationRegistry] + [languageId] supply the token stream used to skip
/// comments/strings/regexes; without them the provider scans structurally.
Future<List<String>> _rangesFor({
  required String value,
  required List<CharacterPair> brackets,
  LanguageTokenizationRegistry? tokenizationRegistry,
  String? languageId,
  int? maxTokenizationLineLength,
}) async {
  final int index = value.indexOf('|');
  final String text = value.replaceRange(index, index + 1, '');
  if (tokenizationRegistry != null && maxTokenizationLineLength != null) {
    tokenizationRegistry.maxTokenizationLineLength = maxTokenizationLineLength;
  }
  final Document model = Document.create(text);
  final Position position = model.getPositionAt(index);
  final List<List<SelectionRange>>? all = await BracketSelectionRangeProvider(
    brackets: brackets,
    tokenizationRegistry: tokenizationRegistry,
    languageId: languageId,
  ).provideSelectionRanges(model, <Position>[position], _token());
  final List<String> actual = <String>[
    for (final SelectionRange range in all![0])
      Range.lift(range.range)!.toString(),
  ];
  model.dispose();
  return actual;
}

void main() {
  group('BracketSelectionRangeProvider', () {
    test('bracket selection', () async {
      await _assertRanges('(|)', <String>['[1,2 -> 1,2]', '[1,1 -> 1,3]']);

      await _assertRanges('[[[](|)]]', <String>[
        '[1,6 -> 1,6]', '[1,5 -> 1,7]', // ()
        '[1,3 -> 1,7]', '[1,2 -> 1,8]', // [[]()]
        '[1,2 -> 1,8]', '[1,1 -> 1,9]', // [[[]()]]
      ]);

      await _assertRanges('[a[](|)a]', <String>[
        '[1,6 -> 1,6]',
        '[1,5 -> 1,7]',
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);

      // no bracket
      await _assertRanges('fofof|fofo', <String>[]);

      // empty
      await _assertRanges('[[[]()]]|', <String>[]);
      await _assertRanges('|[[[]()]]', <String>[]);

      // edge
      await _assertRanges('[|[[]()]]', <String>[
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);
      await _assertRanges('[[[]()]|]', <String>[
        '[1,2 -> 1,8]',
        '[1,1 -> 1,9]',
      ]);

      await _assertRanges('aaa(aaa)bbb(b|b)ccc(ccc)', <String>[
        '[1,13 -> 1,15]',
        '[1,12 -> 1,16]',
      ]);
      await _assertRanges('(aaa(aaa)bbb(b|b)ccc(ccc))', <String>[
        '[1,14 -> 1,16]',
        '[1,13 -> 1,17]',
        '[1,2 -> 1,25]',
        '[1,1 -> 1,26]',
      ]);
    });

    test('bracket with leading/trailing', () async {
      await _assertRanges('for(a of b){\n  foo(|);\n}', <String>[
        '[2,7 -> 2,7]',
        '[2,6 -> 2,8]',
        '[1,13 -> 3,1]',
        '[1,12 -> 3,2]',
        '[1,1 -> 3,2]',
        '[1,1 -> 3,2]',
      ]);

      await _assertRanges('for(a of b)\n{\n  foo(|);\n}', <String>[
        '[3,7 -> 3,7]',
        '[3,6 -> 3,8]',
        '[2,2 -> 4,1]',
        '[2,1 -> 4,2]',
        '[1,1 -> 4,2]',
        '[1,1 -> 4,2]',
      ]);
    });
  });

  // Upstream `bracketPairsImpl.findNextBracket` / `findPrevBracket` (the
  // non-AST path used by `BracketSelectionRangeProvider`): the language's
  // configured bracket pairs (including multi-character ones like `${`) are
  // matched by `RichEditBrackets` regexes, and only tokens that are not
  // comments/strings/regexes are searched (`ignoreBracketsInToken`).
  group('token-aware bracket scanning', () {
    test('finds multi-character \${ brackets', () async {
      // `` `${foo}` ``: the `${` opening covers two columns, so the inner
      // range starts after both characters (column 4), not after the `{`.
      expect(
        await _rangesFor(
          value: r'`${foo|}`',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>['[1,4 -> 1,7]', '[1,2 -> 1,8]'],
      );
    });

    test('balances a multi-character and a single-character pair', () async {
      // `` `a${f(x)}b` ``: inside the template interpolation both the
      // `${`...`}` pair and the `(`...`)` call pair are selected.
      expect(
        await _rangesFor(
          value: r'`a${f(|x)}b`',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>[
          '[1,7 -> 1,8]', // () inside
          '[1,6 -> 1,9]', // () outside
          '[1,5 -> 1,9]', // ${} inside
          '[1,3 -> 1,10]', // ${} outside
        ],
      );
    });

    test('keys a shared closing bracket by the first configured opening', () async {
      // `LanguageBracketsConfiguration.getOpeningBrackets()[0]` is the opening
      // in configuration order. With `["${","}"]` listed before `["{","}"]`,
      // a `}` balances `${` — so a plain `{` ... `}` pair produces no bracket
      // range (upstream smart select only reaches this provider when the
      // language has no selection-range provider, e.g. JS outside VS Code).
      expect(
        await _rangesFor(
          value: 'foo { ba|r }',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>[],
      );
      // The configured `${` pair itself still balances normally.
      expect(
        await _rangesFor(
          value: r'`${foo|}`',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>['[1,4 -> 1,7]', '[1,2 -> 1,8]'],
      );
    });

    test('skips brackets inside string and comment tokens', () async {
      expect(
        await _rangesFor(
          value: 'const s = "(|)";',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>[],
      );
      expect(
        await _rangesFor(
          value: 'const t = 1; // (|)',
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
        ),
        <String>[],
      );
      // Documented fallback: without a tokenizer for the language the scan is
      // structural, so the same parentheses are found again.
      expect(
        await _rangesFor(value: 'const s = "(|)";', brackets: scriptBrackets),
        <String>['[1,13 -> 1,13]', '[1,12 -> 1,14]'],
      );
    });

    test('multi-character pairs also work without a tokenizer', () async {
      // Structural fallback: every character is searchable, the bracket pair
      // definitions are still the language configuration's.
      expect(
        await _rangesFor(value: r'`${foo|}`', brackets: scriptBrackets),
        <String>['[1,4 -> 1,7]', '[1,2 -> 1,8]'],
      );
    });

    test('matches word brackets case-insensitively', () async {
      // Upstream `createBracketOrRegExp(..., true)` ignores case; the found
      // text is lower-cased before the `LanguageBracketsConfiguration` lookup.
      const List<CharacterPair> wordBrackets = <CharacterPair>[
        CharacterPair('begin', 'end'),
      ];
      expect(
        await _rangesFor(value: 'BEGIN foo| END', brackets: wordBrackets),
        <String>['[1,6 -> 1,11]', '[1,1 -> 1,14]'],
      );
    });

    test(
      'applies editor.maxTokenizationLineLength to the raw support (limit boundary)',
      () async {
        // Upstream scans `model.tokenization.getLineTokens(...)`
        // (`bracketPairsImpl.ts:460`); the registered tokenizer enforces
        // `editor.maxTokenizationLineLength` (`monarchLexer.ts:480/489`), so a
        // line at or above the limit is the null `Other` token stream. The
        // port's provider reads the raw support from `supportFor`, so it must
        // apply the registry threshold itself.
        //
        // `/* [ ] */` is 9 chars. With limit 10 the line is a single comment
        // token and the brackets are ignored (`ignoreBracketsInToken`).
        expect(
          await _rangesFor(
            value: '/* [| ] */',
            brackets: scriptBrackets,
            tokenizationRegistry: _scriptTokenization(),
            languageId: 'typescript',
            maxTokenizationLineLength: 10,
          ),
          <String>[],
        );
        // With limit 9 the line is skipped: upstream `nullTokenize` is one
        // whole-line `Other` token, which is searchable, so the very same
        // brackets are found again.
        expect(
          await _rangesFor(
            value: '/* [| ] */',
            brackets: scriptBrackets,
            tokenizationRegistry: _scriptTokenization(),
            languageId: 'typescript',
            maxTokenizationLineLength: 9,
          ),
          <String>['[1,5 -> 1,6]', '[1,4 -> 1,7]'],
        );
      },
    );

    test('a skipped line keeps the tokenizer state for the following lines', () async {
      // Line 1 "(`a" opens a template literal and a parenthesis.
      // Line 2 (nine x's followed by a backtick) is 10 chars; its closing
      // backtick would leave the template literal if it were tokenized.
      // Line 3 ")z" closes the parenthesis.
      const String value = '(`a\nxxxxxxxxx`\n|)z';

      // Limit 11 tokenizes line 2: the template literal closes on line 2, so
      // `)` on line 3 is code and balances the `(` on line 1.
      expect(
        await _rangesFor(
          value: value,
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
          maxTokenizationLineLength: 11,
        ),
        <String>['[1,2 -> 3,1]', '[1,1 -> 3,2]'],
      );

      // Limit 8 skips line 2 (10 >= 8) and returns the incoming state
      // unchanged (`nullTokenize`), so line 3 is still inside the template
      // literal: `)` is a string token and is not a bracket match.
      expect(
        await _rangesFor(
          value: value,
          brackets: scriptBrackets,
          tokenizationRegistry: _scriptTokenization(),
          languageId: 'typescript',
          maxTokenizationLineLength: 8,
        ),
        <String>[],
      );
    });
  });
}
