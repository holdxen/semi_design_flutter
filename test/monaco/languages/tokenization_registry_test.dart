// Unit tests for the language tokenization layer itself:
// TokenizationSupport/TokenizerState contract, TokenLineBuilder, the
// LanguageTokenizationRegistry and the built-in sequence/serialization.
//
// No Monaco facade is involved here; the standalone API wiring is covered by
// monaco_tokenization_api_test.dart and by the behavior reference tests.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/languages/builtin_tokenizers.dart';

import 'tokenizer_test_support.dart';

/// State of the fake bracket tokenizer: depth of open `{` across lines.
class _BracketState extends TokenizerState {
  const _BracketState(this.depth);

  final int depth;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _BracketState && other.depth == depth;

  @override
  bool operator ==(Object other) =>
      other is _BracketState && depth == other.depth;

  @override
  int get hashCode => depth.hashCode;

  @override
  String toString() => '_BracketState($depth)';
}

/// Foreign state type, to prove a support falls back to its initial state
/// instead of throwing when handed someone else's state.
class _ForeignState extends TokenizerState {
  const _ForeignState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _ForeignState;

  @override
  bool operator ==(Object other) => other is _ForeignState;

  @override
  int get hashCode => 0;
}

/// Fake stateful language: words inside `{ ... }` are keywords, words outside
/// are identifiers; braces are delimiter.bracket; everything else is text.
class _BracketTokenizer extends StatefulTokenizationSupport<_BracketState> {
  const _BracketTokenizer();

  @override
  String get languageId => 'bracket';

  @override
  String get tokenPostfix => 'brk';

  @override
  _BracketState get initialState => const _BracketState(0);

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _BracketState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    int i = 0;
    int depth = state.depth;
    while (i < line.length) {
      final String char = line[i];
      if (char == '{') {
        builder.add(i, i + 1, 'delimiter.bracket');
        depth++;
        i++;
        continue;
      }
      if (char == '}') {
        builder.add(i, i + 1, 'delimiter.bracket');
        if (depth > 0) depth--;
        i++;
        continue;
      }
      if (RegExp(r'[a-z]').hasMatch(char)) {
        int end = i + 1;
        while (end < line.length && RegExp(r'[a-z]').hasMatch(line[end])) {
          end++;
        }
        builder.add(i, end, depth > 0 ? 'keyword' : 'identifier');
        i = end;
        continue;
      }
      i++;
    }
    return TokenizationLineResult(
      tokens: builder.build(),
      endState: _BracketState(depth),
    );
  }
}

/// A second support for the same language id, to test replacement.
class _OtherBracketTokenizer
    extends StatefulTokenizationSupport<_BracketState> {
  const _OtherBracketTokenizer();

  @override
  String get languageId => 'bracket';

  @override
  String get tokenPostfix => 'brk2';

  @override
  _BracketState get initialState => const _BracketState(0);

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _BracketState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    builder.add(0, line.length, 'keyword');
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

/// Custom tokenizer for plaintext that splits on spaces, used to prove that
/// re-registering overrides a built-in.
class _WordTokenizer extends StatefulTokenizationSupport<_ForeignState> {
  const _WordTokenizer();

  @override
  String get languageId => 'plaintext';

  @override
  String get tokenPostfix => 'word';

  @override
  _ForeignState get initialState => const _ForeignState();

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    _ForeignState state,
  ) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    int start = 0;
    for (int i = 0; i <= line.length; i++) {
      if (i == line.length || line[i] == ' ') {
        if (i > start) builder.add(start, i, 'keyword');
        start = i + 1;
      }
    }
    return TokenizationLineResult(tokens: builder.build(), endState: state);
  }
}

void main() {
  group('TokenLineBuilder', () {
    test('fills unscoped gaps with one text token and covers the line', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'foo  bar',
        defaultPostfix: 'x',
      );
      builder.add(0, 3, 'keyword');
      builder.add(5, 8, 'identifier');
      final List<TokenizedToken> tokens = builder.build();
      expect(triples(tokens), <TokenTriple>[
        (0, 3, 'keyword'),
        (3, 5, 'text'),
        (5, 8, 'identifier'),
      ]);
      expect(tokens[0].scope, 'keyword.x');
      expect(tokens[0].language, 'x');
      expect(tokens[1].scope, '');
      expect(tokens[1].language, '');
    });

    test('merges adjacent tokens with the same type and scope', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: '"hi"',
        defaultPostfix: 'js',
      );
      builder.add(0, 1, 'string');
      builder.add(1, 3, 'string');
      builder.add(3, 4, 'string');
      expect(triples(builder.build()), <TokenTriple>[(0, 4, 'string')]);
    });

    test('does not merge adjacent tokens of different types or postfixes', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'abcd',
        defaultPostfix: 'html',
      );
      builder.add(0, 2, 'tag');
      builder.add(2, 4, 'tag', postfix: 'css');
      final List<TokenizedToken> tokens = builder.build();
      expect(triples(tokens), <TokenTriple>[(0, 2, 'tag'), (2, 4, 'tag.css')]);
      expect(tokens[1].scope, 'tag.css');
      expect(tokens[1].language, 'css');
    });

    test('mergeAdjacent: false keeps adjacent same-type tokens separate', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: '}}',
        defaultPostfix: 'json',
        mergeAdjacent: false,
      );
      builder.add(0, 1, 'delimiter.bracket');
      builder.add(1, 2, 'delimiter.bracket');
      expect(triples(builder.build()), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
        (1, 2, 'delimiter.bracket'),
      ]);
      // `merge: false` on a single add also prevents merging that token with
      // the previous one, even when the builder merges by default.
      final TokenLineBuilder mixed = TokenLineBuilder(
        line: 'aa',
        defaultPostfix: 'ts',
      );
      mixed.add(0, 1, 'keyword');
      mixed.add(1, 2, 'keyword', merge: false);
      expect(triples(mixed.build()), <TokenTriple>[
        (0, 1, 'keyword'),
        (1, 2, 'keyword'),
      ]);
    });

    test('embedded tokens keep their own postfix and type', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'ab',
        defaultPostfix: 'html',
      );
      builder.addEmbedded(0, 2, 'keyword', postfix: 'js');
      builder.addEmbedded(0, 0, 'text', postfix: 'js');
      final TokenizedToken token = builder.build().single;
      expect(token.type, 'keyword.js');
      expect(token.scope, 'keyword.js');
      expect(token.language, 'js');
    });

    test('embedded tokens are never merged with each other', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'ab',
        defaultPostfix: 'html',
      );
      builder.addEmbedded(0, 1, 'tag', postfix: 'css');
      builder.addEmbedded(1, 2, 'tag', postfix: 'css');
      expect(triples(builder.build()), <TokenTriple>[
        (0, 1, 'tag.css'),
        (1, 2, 'tag.css'),
      ]);
    });

    test('empty a line produces no tokens; whitespace stays text', () {
      expect(TokenLineBuilder(line: '', defaultPostfix: 'ts').build(), isEmpty);
      expect(
        triples(TokenLineBuilder(line: '   ', defaultPostfix: 'ts').build()),
        <TokenTriple>[(0, 3, 'text')],
      );
    });

    test('rejects out-of-range, empty-type and overlapping tokens', () {
      expect(
        () =>
            TokenLineBuilder(line: 'abc', defaultPostfix: 'x').add(0, 4, 'tag'),
        throwsStateError,
      );
      expect(
        () => TokenLineBuilder(line: 'abc', defaultPostfix: 'x').add(0, 1, ''),
        throwsStateError,
      );
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'abcd',
        defaultPostfix: 'x',
      );
      builder.add(0, 3, 'tag');
      expect(() => builder.add(2, 4, 'tag'), throwsStateError);
    });

    test('empty-range add is ignored', () {
      final TokenLineBuilder builder = TokenLineBuilder(
        line: 'ab',
        defaultPostfix: 'x',
      );
      builder.add(1, 1, 'tag');
      expect(triples(builder.build()), <TokenTriple>[(0, 2, 'text')]);
    });
  });

  group('StatefulTokenizationSupport', () {
    test('carries state across lines through the registry', () {
      const _BracketTokenizer support = _BracketTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('bracket', support);
      final TokenizedDocument doc = registry.tokenize(
        'alpha {\nbeta\n}\ngamma',
        languageId: 'bracket',
      )!;
      expect(doc.lines, hasLength(4));
      expect(triples(doc.lines[0].tokens), <TokenTriple>[
        (0, 5, 'identifier'),
        (5, 6, 'text'),
        (6, 7, 'delimiter.bracket'),
      ]);
      expect((doc.lines[0].endState as _BracketState).depth, 1);
      expect(triples(doc.lines[1].tokens), <TokenTriple>[(0, 4, 'keyword')]);
      expect((doc.lines[1].endState as _BracketState).depth, 1);
      expect(triples(doc.lines[2].tokens), <TokenTriple>[
        (0, 1, 'delimiter.bracket'),
      ]);
      expect((doc.lines[2].endState as _BracketState).depth, 0);
      expect(triples(doc.lines[3].tokens), <TokenTriple>[(0, 5, 'identifier')]);
      expect(doc.lines[3].endState, const _BracketState(0));
      expect(doc.lines[0].tokens.first.scope, 'identifier.brk');
      expect(doc.lines[1].tokens.first.scope, 'keyword.brk');
    });

    test('tokenizeLine restarts from initial state when state is omitted', () {
      const _BracketTokenizer support = _BracketTokenizer();
      final TokenizationLineResult result = support.tokenizeLine(
        'abc',
        const _BracketState(1),
      );
      expect(triples(result.tokens), <TokenTriple>[(0, 3, 'keyword')]);
      // Foreign state is ignored in favor of initialState (not an error).
      final TokenizationLineResult foreign = support.tokenizeLine(
        'abc',
        const _ForeignState(),
      );
      expect(triples(foreign.tokens), <TokenTriple>[(0, 3, 'identifier')]);
      expect(foreign.endState, const _BracketState(0));
    });

    test('clone() and equals() behave as value semantics', () {
      const _BracketState a = _BracketState(2);
      expect(a.clone(), same(a));
      expect(a.equals(const _BracketState(2)), isTrue);
      expect(a.equals(const _BracketState(1)), isFalse);
      expect(a == const _BracketState(2), isTrue);
      expect(a.hashCode, const _BracketState(2).hashCode);
    });
  });

  group('LanguageTokenizationRegistry', () {
    test(
      'built-ins register all supported languages with the right postfix',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        registerBuiltinTokenizers(registry);
        expect(
          registry.registeredLanguageIds,
          containsAll(builtinTokenizerLanguages),
        );
        expect(registry.isRegistered('json'), isTrue);
        expect(registry.isRegistered('jsonc'), isTrue);
        expect(registry.isRegistered('plaintext'), isTrue);
        expect(registry.isRegistered('typescript'), isTrue);
        expect(registry.isRegistered('javascript'), isTrue);
        expect(registry.isRegistered('css'), isTrue);
        expect(registry.isRegistered('html'), isTrue);
        expect(registry.isRegistered('dart'), isFalse);
        expect(registry.supportFor('dart'), isNull);

        expect(registry.supportFor('json')!.tokenPostfix, 'json');
        expect(registry.supportFor('jsonc')!.tokenPostfix, 'json');
        expect(registry.supportFor('plaintext')!.tokenPostfix, '');
        expect(registry.supportFor('typescript')!.tokenPostfix, 'ts');
        expect(registry.supportFor('javascript')!.tokenPostfix, 'js');
        expect(registry.supportFor('css')!.tokenPostfix, 'css');
        expect(registry.supportFor('html')!.tokenPostfix, 'html');
      },
    );

    test('register, replace, unregister and unknown language lookups', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      expect(registry.tokenize('x', languageId: 'bracket'), isNull);
      expect(registry.tokenizeLine('x', languageId: 'bracket'), isNull);

      const _BracketTokenizer first = _BracketTokenizer();
      registry.register('bracket', first);
      expect(registry.isRegistered('bracket'), isTrue);
      expect(registry.supportFor('bracket'), same(first));
      expect(
        triples(
          registry.tokenize('abc', languageId: 'bracket')!.lines.single.tokens,
        ),
        <TokenTriple>[(0, 3, 'identifier')],
      );

      const _OtherBracketTokenizer second = _OtherBracketTokenizer();
      registry.register('bracket', second);
      expect(registry.supportFor('bracket'), same(second));
      expect(
        triples(
          registry.tokenize('abc', languageId: 'bracket')!.lines.single.tokens,
        ),
        <TokenTriple>[(0, 3, 'keyword')],
      );

      expect(registry.unregister('bracket'), same(second));
      expect(registry.unregister('bracket'), isNull);
      expect(registry.isRegistered('bracket'), isFalse);
      expect(registry.tokenize('abc', languageId: 'bracket'), isNull);
    });

    test('registeredLanguageIds is an unmodifiable snapshot', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('bracket', const _BracketTokenizer());
      final Set<String> ids = registry.registeredLanguageIds;
      expect(ids, <String>{'bracket'});
      expect(() => ids.add('other'), throwsUnsupportedError);
      registry.register('second', const _OtherBracketTokenizer());
      // The earlier snapshot is not mutated by later registrations.
      expect(ids, <String>{'bracket'});
    });

    test('empty language ids are rejected', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      expect(
        () => registry.register('', const _BracketTokenizer()),
        throwsArgumentError,
      );
      expect(registry.isRegistered(''), isFalse);
      expect(registry.unregister(''), isNull);
    });

    test('re-registering plaintext overrides the built-in support', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registerBuiltinTokenizers(registry);
      expect(
        triples(
          registry
              .tokenize('hi there', languageId: 'plaintext')!
              .lines
              .single
              .tokens,
        ),
        <TokenTriple>[(0, 8, 'text')],
      );
      registry.register('plaintext', const _WordTokenizer());
      final List<TokenizedToken> tokens = registry
          .tokenize('hi there', languageId: 'plaintext')!
          .lines
          .single
          .tokens;
      expect(triples(tokens), <TokenTriple>[
        (0, 2, 'keyword'),
        (2, 3, 'text'),
        (3, 8, 'keyword'),
      ]);
      expect(tokens.first.scope, 'keyword.word');
    });
  });

  group('document tokenization', () {
    test('splits on LF, keeps empty lines and tracks line offsets', () {
      const _BracketTokenizer support = _BracketTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('bracket', support);

      final TokenizedDocument empty = registry.tokenize(
        '',
        languageId: 'bracket',
      )!;
      expect(empty.lines, hasLength(1));
      expect(empty.lines.single.lineNumber, 1);
      expect(empty.lines.single.startOffset, 0);
      expect(empty.lines.single.tokens, isEmpty);
      expect(empty.flatTokens, isEmpty);

      final TokenizedDocument blank = registry.tokenize(
        '\n',
        languageId: 'bracket',
      )!;
      expect(blank.lines, hasLength(2));
      expect(blank.lines[0].tokens, isEmpty);
      expect(blank.lines[1].tokens, isEmpty);
      expect(blank.lines[1].startOffset, 1);

      final TokenizedDocument doc = registry.tokenize(
        'ab\ncd\n\nef',
        languageId: 'bracket',
      )!;
      expect(doc.lines.map((TokenizedLine l) => l.startOffset).toList(), <int>[
        0,
        3,
        6,
        7,
      ]);
      expect(doc.lines.map((TokenizedLine l) => l.lineNumber).toList(), <int>[
        1,
        2,
        3,
        4,
      ]);
      expect(doc.lines[2].tokens, isEmpty);
    });

    test('flatTokens use document-relative offsets and omit line breaks', () {
      const _BracketTokenizer support = _BracketTokenizer();
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('bracket', support);
      const String text = 'ab {\ncd\n}';
      final TokenizedDocument doc = registry.tokenize(
        text,
        languageId: 'bracket',
      )!;
      // Tokens cover each line contiguously; no token covers the '\n' at 4 or 7.
      expect(triples(doc.flatTokens), <TokenTriple>[
        (0, 2, 'identifier'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.bracket'),
        (5, 7, 'keyword'),
        (8, 9, 'delimiter.bracket'),
      ]);
      for (final TokenizedToken token in doc.flatTokens) {
        expect(
          text.substring(token.startIndex, token.endIndex),
          isNot(contains('\n')),
        );
      }
      expect(
        doc.flatTokens.map((TokenizedToken t) => t.scope).toList(),
        <String>[
          'identifier.brk',
          '',
          'delimiter.bracket.brk',
          'keyword.brk',
          'delimiter.bracket.brk',
        ],
      );
    });

    test('real built-in document tokenization matches the reference style', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registerBuiltinTokenizers(registry);
      final TokenizedDocument doc = registry.tokenize(
        'const x = 42;\nconst y = 1;',
        languageId: 'typescript',
      )!;
      expect(doc.lines, hasLength(2));
      expect(triples(doc.lines[0].tokens), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 12, 'number'),
        (12, 13, 'delimiter'),
      ]);
      expect(doc.lines[1].startOffset, 14);
      expect(triples(doc.lines[1].tokens).first, (0, 5, 'keyword'));
      // Flat tokens are shifted by the line offset.
      expect(
        doc.flatTokens
            .where((TokenizedToken t) => t.type == 'keyword')
            .map((TokenizedToken t) => (t.startIndex, t.endIndex))
            .toList(),
        <(int, int)>[(0, 5), (14, 19)],
      );
    });
  });
}
