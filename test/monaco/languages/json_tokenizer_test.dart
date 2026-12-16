// Unit tests for the JSON/JSONC tokenizer.
//
// Upstream source: monaco-editor/src/languages/features/json/tokenization.ts
// (`createTokenizationSupport(true)` as registered by the json mode).
// The captured upstream behavior for `42` and `{"a": 1, "b": true}` lives in
// test/monaco/behavior/reference/tokenization.json; these tests cover the same
// token vocabulary plus arrays, comments, strings, nested containers and
// multi-line state recovery.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json_tokenizer.dart';

import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

import 'tokenizer_test_support.dart';

void main() {
  const JsonTokenizer tokenizer = JsonTokenizer();

  group('JSON token vocabulary', () {
    test('object keys are string.key and values use their own classes', () {
      const String line = '{"a": 1, "b": true}';
      final List<TokenizedToken> tokens = tokensFor(tokenizer, line);
      expect(triples(tokens), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 7, 'number'),
        (7, 8, 'delimiter.comma'),
        (8, 9, 'text'),
        (9, 12, 'string.key'),
        (12, 13, 'delimiter.colon'),
        (13, 14, 'text'),
        (14, 18, 'keyword'),
        (18, 19, 'delimiter.bracket'),
      ]);
      expect(tokenScopes(tokens), <(int, int, String, String, String)>[
        (0, 1, 'delimiter.bracket', 'delimiter.bracket.json', 'json'),
        (1, 4, 'string.key', 'string.key.json', 'json'),
        (4, 5, 'delimiter.colon', 'delimiter.colon.json', 'json'),
        (5, 6, 'text', '', ''),
        (6, 7, 'number', 'number.json', 'json'),
        (7, 8, 'delimiter.comma', 'delimiter.comma.json', 'json'),
        (8, 9, 'text', '', ''),
        (9, 12, 'string.key', 'string.key.json', 'json'),
        (12, 13, 'delimiter.colon', 'delimiter.colon.json', 'json'),
        (13, 14, 'text', '', ''),
        (14, 18, 'keyword', 'keyword.json', 'json'),
        (18, 19, 'delimiter.bracket', 'delimiter.bracket.json', 'json'),
      ]);
    });

    test('scalar numbers use number.json', () {
      final List<TokenizedToken> tokens = tokensFor(tokenizer, '42');
      expect(triples(tokens), <TokenTriple>[(0, 2, 'number')]);
      expect(tokens.single.scope, 'number.json');
      expect(tokens.single.language, 'json');
    });

    test('arrays use delimiter.array and strings inside arrays are values', () {
      const String line = '[1, "x", true, null]';
      expect(triplesFor(tokenizer, line), <TokenTriple>[
        (0, 1, 'delimiter.array'),
        (1, 2, 'number'),
        (2, 3, 'delimiter.comma'),
        (3, 4, 'text'),
        (4, 7, 'string.value'),
        (7, 8, 'delimiter.comma'),
        (8, 9, 'text'),
        (9, 13, 'keyword'),
        (13, 14, 'delimiter.comma'),
        (14, 15, 'text'),
        (15, 19, 'keyword'),
        (19, 20, 'delimiter.array'),
      ]);
    });

    test('nested objects keep key/value context per container', () {
      const String line = '{"a": {"b": null}}';
      expect(triplesFor(tokenizer, line), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 7, 'delimiter.bracket'),
        (7, 10, 'string.key'),
        (10, 11, 'delimiter.colon'),
        (11, 12, 'text'),
        (12, 16, 'keyword'),
        (16, 17, 'delimiter.bracket'),
        (17, 18, 'delimiter.bracket'),
      ]);
    });

    test('string values after a colon or in arrays are string.value', () {
      const String line = '{"a": "x", "b": ["y", "z"]}';
      final List<TokenizedToken> tokens = tokensFor(tokenizer, line);
      final List<String> valueStrings = <String>[
        for (final TokenizedToken token in tokens)
          if (token.type == 'string.value') tokenText(line, token),
      ];
      expect(valueStrings, <String>['"x"', '"y"', '"z"']);
      expect(
        <String>[
          for (final TokenizedToken token in tokens)
            if (token.type == 'string.key') tokenText(line, token),
        ],
        <String>['"a"', '"b"'],
      );
    });

    test('escaped quotes stay inside the string token', () {
      const String line = r'{"a": "x\"y", "b": "c\\d"}';
      final List<TokenizedToken> tokens = tokensFor(tokenizer, line);
      expect(
        <String>[
          for (final TokenizedToken token in tokens)
            if (token.type == 'string.value') tokenText(line, token),
        ],
        <String>[r'"x\"y"', r'"c\\d"'],
      );
      // `"x\"y"` covers 6-12; the escaped quote at 9 must not end it early.
      expect(
        tokens.firstWhere((TokenizedToken t) => t.startIndex == 6),
        isA<TokenizedToken>()
            .having((TokenizedToken t) => t.endIndex, 'endIndex', 12)
            .having((TokenizedToken t) => t.type, 'type', 'string.value'),
      );
    });

    test('unknown words are unscoped text, not keywords or numbers', () {
      expect(triplesFor(tokenizer, 'truex'), <TokenTriple>[(0, 5, 'text')]);
      expect(triplesFor(tokenizer, 'nul'), <TokenTriple>[(0, 3, 'text')]);
      expect(triplesFor(tokenizer, 'truetrue'), <TokenTriple>[(0, 8, 'text')]);
      expect(triplesFor(tokenizer, 'true false null'), <TokenTriple>[
        (0, 4, 'keyword'),
        (4, 5, 'text'),
        (5, 10, 'keyword'),
        (10, 11, 'text'),
        (11, 15, 'keyword'),
      ]);
    });

    test('negative, fractional and exponent numbers are number tokens', () {
      const String line = '[-12, 0.5, 1e3, -2.5e-2]';
      expect(
        <String>[
          for (final TokenizedToken token in tokensFor(tokenizer, line))
            if (token.type == 'number') tokenText(line, token),
        ],
        <String>['-12', '0.5', '1e3', '-2.5e-2'],
      );
    });

    test(
      'adjacent same-type tokens stay separate, like the raw JSON scanner',
      () {
        // The upstream JSON tokenizer is not Monarch-based: it pushes one token
        // per scanner result and never merges adjacent same-scope tokens.
        expect(triplesFor(tokenizer, '[[1]]'), <TokenTriple>[
          (0, 1, 'delimiter.array'),
          (1, 2, 'delimiter.array'),
          (2, 3, 'number'),
          (3, 4, 'delimiter.array'),
          (4, 5, 'delimiter.array'),
        ]);
        expect(triplesFor(tokenizer, '{{}}'), <TokenTriple>[
          (0, 1, 'delimiter.bracket'),
          (1, 2, 'delimiter.bracket'),
          (2, 3, 'delimiter.bracket'),
          (3, 4, 'delimiter.bracket'),
        ]);
      },
    );
  });

  group('JSONC comments', () {
    test('line comments run to end of line', () {
      const String line = '{"a": 1} // note';
      expect(triplesFor(tokenizer, line), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 7, 'number'),
        (7, 8, 'delimiter.bracket'),
        (8, 9, 'text'),
        (9, 16, 'comment.line'),
      ]);
      expect(tokensFor(tokenizer, line).last.scope, 'comment.line.json');
    });

    test('block comments on one line are comment.block', () {
      const String line = '{"a": /* c */ 1}';
      expect(triplesFor(tokenizer, line), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 13, 'comment.block'),
        (13, 14, 'text'),
        (14, 15, 'number'),
        (15, 16, 'delimiter.bracket'),
      ]);
    });

    test('multi-line block comments carry state across lines', () {
      const String text = '/* block\ncomment */\n{"a": 1}';
      final List<List<TokenTriple>> lines = documentTriples(tokenizer, text);
      expect(lines, <List<TokenTriple>>[
        <TokenTriple>[(0, 8, 'comment.block')],
        <TokenTriple>[(0, 10, 'comment.block')],
        <TokenTriple>[
          (0, 1, 'delimiter.bracket'),
          (1, 4, 'string.key'),
          (4, 5, 'delimiter.colon'),
          (5, 6, 'text'),
          (6, 7, 'number'),
          (7, 8, 'delimiter.bracket'),
        ],
      ]);
    });

    test('unterminated block comment stays in comment on following lines', () {
      const String text = '/* start\nstill\n*/ {"a": 1}';
      final List<List<TokenTriple>> lines = documentTriples(tokenizer, text);
      expect(lines[0], <TokenTriple>[(0, 8, 'comment.block')]);
      expect(lines[1], <TokenTriple>[(0, 5, 'comment.block')]);
      expect(lines[2], <TokenTriple>[
        (0, 2, 'comment.block'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.bracket'),
        (4, 7, 'string.key'),
        (7, 8, 'delimiter.colon'),
        (8, 9, 'text'),
        (9, 10, 'number'),
        (10, 11, 'delimiter.bracket'),
      ]);
    });

    test('block comment delimiters do not open inside a string', () {
      const String line = '{"a": "/* not a comment */"}';
      expect(triplesFor(tokenizer, line), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 27, 'string.value'),
        (27, 28, 'delimiter.bracket'),
      ]);
    });
  });

  group('JSON multi-line strings', () {
    test('unterminated string keeps its type on the continuation line', () {
      final JsonTokenizerState state0 = tokenizer.initialState;
      final TokenizationLineResult first = tokenizer.tokenizeLine(
        '{"a": "hello',
        state0,
      );
      expect(triples(first.tokens), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 4, 'string.key'),
        (4, 5, 'delimiter.colon'),
        (5, 6, 'text'),
        (6, 12, 'string.value'),
      ]);
      expect(first.endState, isA<JsonTokenizerState>());
      final JsonTokenizerState state1 = first.endState as JsonTokenizerState;
      expect(state1.inString, isTrue);
      expect(state1.parents, <JsonParent>[JsonParent.object]);

      // Upstream resets `lastWasColon` while scanning the string token, so a
      // value string continued on the next line in an object is re-scanned as
      // a `string.key`; the brace still closes the object.
      final TokenizationLineResult second = tokenizer.tokenizeLine(
        'world"}',
        state1,
      );
      expect(triples(second.tokens), <TokenTriple>[
        (0, 6, 'string.key'),
        (6, 7, 'delimiter.bracket'),
      ]);
      final JsonTokenizerState state2 = second.endState as JsonTokenizerState;
      expect(state2.inString, isFalse);
      expect(state2.parents, isEmpty);
    });

    test('unterminated string inside an array continues as string.value', () {
      final TokenizationLineResult first = tokenizer.tokenizeLine(
        '["hello',
        tokenizer.initialState,
      );
      expect(triples(first.tokens), <TokenTriple>[
        (0, 1, 'delimiter.array'),
        (1, 7, 'string.value'),
      ]);
      final TokenizationLineResult second = tokenizer.tokenizeLine(
        'world"]',
        first.endState,
      );
      expect(triples(second.tokens), <TokenTriple>[
        (0, 6, 'string.value'),
        (6, 7, 'delimiter.array'),
      ]);
    });

    test('line state is immutable and value-comparable', () {
      final JsonTokenizerState state = tokenizer.initialState.copyWith(
        parents: const <JsonParent>[JsonParent.object],
      );
      expect(state.clone(), same(state));
      expect(state, state.copyWith());
      expect(
        state,
        isNot(state.copyWith(parents: const <JsonParent>[JsonParent.array])),
      );
      expect(state, isNot(state.copyWith(lastWasColon: true)));
      expect(state, isNot(state.copyWith(inBlockComment: true)));
      expect(state, isNot(state.copyWith(inString: true)));
      expect(state.hashCode, state.copyWith().hashCode);
    });

    test('empty lines produce no tokens and preserve state', () {
      const String text = '{\n\n"a": 1\n}';
      final List<List<TokenTriple>> lines = documentTriples(tokenizer, text);
      expect(lines[0], <TokenTriple>[(0, 1, 'delimiter.bracket')]);
      expect(lines[1], isEmpty);
      expect(lines[2], <TokenTriple>[
        (0, 3, 'string.key'),
        (3, 4, 'delimiter.colon'),
        (4, 5, 'text'),
        (5, 6, 'number'),
      ]);
      expect(lines[3], <TokenTriple>[(0, 1, 'delimiter.bracket')]);
    });
  });
}
