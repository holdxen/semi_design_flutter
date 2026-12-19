// Upstream-derived tests for `nullTokenize` / the unregistered-language
// fallback (MON-F-59, gap MON-F-59-D2).
//
// Expectations come from `src/vs/editor/common/languages/nullTokenize.ts`:
//
//   export function nullTokenize(languageId: string, state: IState) {
//       return new TokenizationResult([new Token(0, '', languageId)], state);
//   }
//
// and from the two upstream consumers that shield dependents from a null
// support:
//
//   * `standalone/browser/standaloneEditor.ts`
//       getSafeTokenizationSupport -> nullTokenize for unknown languages, and
//       tokenize(text, languageId) loops over splitLines(text), so every line
//       (including an empty one) gets exactly one token;
//   * `common/model/textModelTokens.ts`
//       safeTokenize -> nullTokenizeEncoded, then LineTokens.convertToEndOffset
//       extends the single token to the line end. Its encoded metadata carries
//       StandardTokenType.Other, FontStyle.None, default foreground/background
//       and no balanced-bracket bit; the port records the empty token type as
//       `text` and classifies it `Other` when deriving the standard token type.
//
// The port's canonical form (see tokenization_types.dart) records upstream's
// empty token type `''` as `text`, leaves scope/language empty for an unscoped
// token (the document carries the language id, and inspectTokenLanguage maps an
// unscoped token back to it), and covers a range `[0, lineLength)`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/inspect_tokens.dart'
    show InspectTokenTypes, inspectTokenTypeForScope;
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';

/// Canonical `(startIndex, endIndex, type)` triple for concise expectations.
typedef Tri = (int start, int end, String type);

List<Tri> _triples(List<TokenizedToken> tokens) => <Tri>[
  for (final TokenizedToken token in tokens)
    (token.startIndex, token.endIndex, token.type),
];

/// A stand-in state a caller might hand to a tokenizer (proves the null
/// tokenizer returns the state it was given, like upstream).
class _ForeignState extends TokenizerState {
  const _ForeignState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _ForeignState;

  @override
  bool operator ==(Object other) => other is _ForeignState;

  @override
  int get hashCode => (_ForeignState).hashCode;
}

/// Stateless state of the fake registered tokenizers below.
class _WordState extends TokenizerState {
  const _WordState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _WordState;

  @override
  bool operator ==(Object other) => other is _WordState;

  @override
  int get hashCode => (_WordState).hashCode;
}

/// Fake language whose letter runs are `identifier` tokens.
class _AlphaTokenizer extends TokenizationSupport {
  const _AlphaTokenizer();

  @override
  String get languageId => 'mylang';

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _WordState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      _words(line, 'identifier');

  TokenizationLineResult _words(String line, String type) {
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    int i = 0;
    while (i < line.length) {
      if (!RegExp(r'[A-Za-z]').hasMatch(line[i])) {
        i++;
        continue;
      }
      int end = i + 1;
      while (end < line.length && RegExp(r'[A-Za-z]').hasMatch(line[end])) {
        end++;
      }
      builder.add(i, end, type);
      i = end;
    }
    return TokenizationLineResult(
      tokens: builder.build(),
      endState: const _WordState(),
    );
  }
}

/// Replacement support for the same language id: letter runs are `keyword`.
class _BetaTokenizer extends _AlphaTokenizer {
  const _BetaTokenizer();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      _words(line, 'keyword');
}

/// Support whose `tokenizeLine` throws, like a faulty `TokensProvider`.
class _ThrowingTokenizer extends TokenizationSupport {
  const _ThrowingTokenizer();

  @override
  String get languageId => 'mylang';

  @override
  String get tokenPostfix => 'my';

  @override
  TokenizerState get initialState => const _WordState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    throw StateError('tokenizer exploded');
  }
}

/// Support whose `getInitialState` throws (`initializeTokenization` catches
/// this upstream and treats the language as having no tokenizer).
class _ThrowingStateTokenizer extends _ThrowingTokenizer {
  const _ThrowingStateTokenizer();

  @override
  TokenizerState get initialState => throw StateError('no initial state');
}

void main() {
  group('nullTokenize (upstream nullTokenize.ts)', () {
    test('emits one unscoped token at offset 0, typed Other', () {
      const String line = 'const x = 1;';
      final TokenizationLineResult result = nullTokenize(
        'typescript',
        const NullTokenizeState(),
        line.length,
      );

      // Upstream: new TokenizationResult([new Token(0, '', languageId)], state).
      expect(result.tokens, hasLength(1));
      expect(_triples(result.tokens), <Tri>[(0, 12, 'text')]);
      final TokenizedToken token = result.tokens.single;
      expect(token.type, nullTokenizeTokenType);
      // Unscoped: upstream's empty token type carries no postfix and no bracket
      // information; the port keeps scope/language empty for such a token.
      expect(token.scope, isEmpty);
      expect(token.language, isEmpty);
      expect(token.type, isNot(startsWith('delimiter')));
      // The encoded metadata uses StandardTokenType.Other; the port's scope ->
      // standard-type mapping derives exactly that.
      expect(inspectTokenTypeForScope(token.type, token.scope),
          InspectTokenTypes.other);
      expect(inspectTokenTypeForScope(token.type, token.scope), 'Other');
      expect(result.endState, isA<NullTokenizeState>());
    });

    test('an empty line still gets one zero-length token', () {
      // nullTokenize returns a token list of length 1 unconditionally;
      // convertToEndOffset keeps it at offset 0 when the line is empty.
      final TokenizationLineResult result = nullTokenize(
        'mylang',
        const NullTokenizeState(),
        0,
      );
      expect(_triples(result.tokens), <Tri>[(0, 0, 'text')]);

      final TokenizedDocument blank = nullTokenizeDocument(
        '\n',
        languageId: 'mylang',
      );
      expect(blank.lines, hasLength(2));
      expect(_triples(blank.lines[0].tokens), <Tri>[(0, 0, 'text')]);
      expect(_triples(blank.lines[1].tokens), <Tri>[(0, 0, 'text')]);
      expect(blank.lines[1].startOffset, 1);
    });

    test('tabs, non-ASCII and astral characters stay in the same token', () {
      // Offsets are UTF-16 code units, like upstream (text.length), so an
      // astral character counts as two.
      const String line = '\tvar x = "café"; 😀';
      expect(line.length, 19);
      final TokenizedDocument doc = nullTokenizeDocument(
        line,
        languageId: 'mylang',
      );
      expect(_triples(doc.flatTokens), <Tri>[(0, 19, 'text')]);
      final TokenizedToken token = doc.lines.single.tokens.single;
      expect(line.substring(token.startIndex, token.endIndex), line);
      expect(token.endIndex, line.length);
    });

    test('no length cap: a very long line is still a single token', () {
      // nullTokenize itself has no line-length limit; maxTokenizationLineLength
      // is a renderer/colorizer concern, not part of this path.
      final String line = List<String>.filled(4096, 'x').join();
      final TokenizedDocument doc = nullTokenizeDocument(
        line,
        languageId: 'mylang',
      );
      expect(_triples(doc.flatTokens), <Tri>[(0, 4096, 'text')]);
      expect(doc.flatTokens, hasLength(1));
    });

    test('document keeps one token per line and LF offsets', () {
      final TokenizedDocument doc = nullTokenizeDocument(
        'ab\n\ncd',
        languageId: 'mylang',
      );
      expect(doc.languageId, 'mylang');
      expect(doc.lines, hasLength(3));
      expect(doc.lines.map((TokenizedLine l) => l.lineNumber).toList(), <int>[
        1,
        2,
        3,
      ]);
      expect(doc.lines.map((TokenizedLine l) => l.startOffset).toList(), <int>[
        0,
        3,
        4,
      ]);
      expect(_triples(doc.lines[0].tokens), <Tri>[(0, 2, 'text')]);
      expect(_triples(doc.lines[1].tokens), <Tri>[(0, 0, 'text')]);
      expect(_triples(doc.lines[2].tokens), <Tri>[(0, 2, 'text')]);
      // Nothing is scoped, and no token carries bracket information.
      expect(doc.flatTokens.every((TokenizedToken t) => t.scope.isEmpty),
          isTrue);
      expect(
        doc.flatTokens.every((TokenizedToken t) => !t.type.startsWith('delimiter')),
        isTrue,
      );
    });
  });

  group('NullTokenizationSupport (getSafeTokenizationSupport fallback)', () {
    test('behaves like upstream\'s safe support', () {
      // getSafeTokenizationSupport returns getInitialState: () => NullState and
      // tokenize: (line, hasEOL, state) => nullTokenize(languageId, state).
      const NullTokenizationSupport support = NullTokenizationSupport(
        'mylang',
      );
      expect(support.languageId, 'mylang');
      expect(support.tokenPostfix, isEmpty);
      expect(support.initialState, const NullTokenizeState());

      final TokenizationLineResult result = support.tokenizeLine(
        'abc',
        support.initialState,
      );
      expect(_triples(result.tokens), <Tri>[(0, 3, 'text')]);
      expect(result.endState, const NullTokenizeState());

      // Upstream returns the given state unchanged, whatever it is.
      final _ForeignState foreign = const _ForeignState();
      final TokenizationLineResult odd = support.tokenizeLine('abc', foreign);
      expect(_triples(odd.tokens), <Tri>[(0, 3, 'text')]);
      expect(odd.endState, same(foreign));
    });

    test('NullTokenizeState is the upstream NullState singleton', () {
      const NullTokenizeState a = NullTokenizeState();
      expect(a.clone(), same(a));
      expect(a, const NullTokenizeState());
      expect(a.equals(const NullTokenizeState()), isTrue);
      expect(a.equals(const _ForeignState()), isFalse);
      expect(a.hashCode, const NullTokenizeState().hashCode);
    });
  });

  group('LanguageTokenizationRegistry safe accessors', () {
    test('never return null; the compatibility null results are unchanged',
        () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();

      // Upstream TokenizationRegistry.get returns null for an unknown language,
      // and so do the existing registry accessors (unchanged contract).
      expect(registry.isRegistered('mylang'), isFalse);
      expect(registry.supportFor('mylang'), isNull);
      expect(registry.tokenize('ab', languageId: 'mylang'), isNull);
      expect(registry.tokenizeLine('ab', languageId: 'mylang'), isNull);

      // The safe layer mirroring getSafeTokenizationSupport/safeTokenize never
      // returns null.
      final TokenizationSupport safe = registry.safeSupportFor('mylang');
      expect(safe, isA<NullTokenizationSupport>());
      expect(safe.languageId, 'mylang');

      final TokenizationLineResult line = registry.safeTokenizeLine(
        'hé',
        languageId: 'mylang',
      );
      expect(_triples(line.tokens), <Tri>[(0, 2, 'text')]);
      expect(line.endState, isA<NullTokenizeState>());

      final TokenizedDocument doc = registry.safeTokenize(
        'ab\n\ncd',
        languageId: 'mylang',
      );
      expect(_triples(doc.flatTokens), <Tri>[
        (0, 2, 'text'),
        (3, 3, 'text'),
        (4, 6, 'text'),
      ]);
    });

    test('use the registered tokenizer once one exists', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', const _AlphaTokenizer());

      expect(registry.safeSupportFor('mylang'), isA<_AlphaTokenizer>());
      expect(
        _triples(
          registry
              .safeTokenize('ab cd', languageId: 'mylang')
              .lines
              .single
              .tokens,
        ),
        <Tri>[(0, 2, 'identifier'), (2, 3, 'text'), (3, 5, 'identifier')],
      );
      // The safe document tokenizer matches the registered one.
      expect(
        _triples(
          registry
              .safeTokenize('ab\ncd', languageId: 'mylang')
              .flatTokens,
        ),
        _triples(registry.tokenize('ab\ncd', languageId: 'mylang')!.flatTokens),
      );
      expect(
        _triples(
          registry.safeTokenizeLine('ab', languageId: 'mylang').tokens,
        ),
        <Tri>[(0, 2, 'identifier')],
      );
    });
  });

  group('registry change event (upstream onDidChange / re-tokenization path)', () {
    test('register and unregister fire changedLanguages; re-tokenizing after '
        'the event picks up the new support', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      void listener(TokenizationSupportChangedEvent event) =>
          events.add(event);
      registry.addChangeListener(listener);
      expect(registry.hasChangeListeners, isTrue);

      // Unregistered: the consumer sees the null-tokenization result.
      expect(
        _triples(
          registry.safeTokenize('ab', languageId: 'mylang').lines.single.tokens,
        ),
        <Tri>[(0, 2, 'text')],
      );

      // Upstream register fires onDidChange(changedLanguages: [languageId]);
      // the model re-tokenizes that language, so the consumer re-runs its
      // tokenization and now sees the real tokenizer's stream.
      registry.register('mylang', const _AlphaTokenizer());
      expect(events, hasLength(1));
      expect(events.single.changedLanguages, <String>['mylang']);
      expect(events.single.changedColorMap, isFalse);
      expect(
        _triples(
          registry.safeTokenize('ab', languageId: 'mylang').lines.single.tokens,
        ),
        <Tri>[(0, 2, 'identifier')],
      );

      // Replacing the support fires again and re-tokenization follows it.
      registry.register('mylang', const _BetaTokenizer());
      expect(events, hasLength(2));
      expect(events.last.changedLanguages, <String>['mylang']);
      expect(
        _triples(
          registry.safeTokenize('ab', languageId: 'mylang').lines.single.tokens,
        ),
        <Tri>[(0, 2, 'keyword')],
      );

      // Removal fires when something was registered, and the consumer falls
      // back to upstream null tokenization again.
      expect(registry.unregister('mylang'), isA<_BetaTokenizer>());
      expect(events, hasLength(3));
      expect(events.last.changedLanguages, <String>['mylang']);
      expect(
        _triples(
          registry.safeTokenize('ab', languageId: 'mylang').lines.single.tokens,
        ),
        <Tri>[(0, 2, 'text')],
      );

      // Removing nothing does not fire (upstream's disposable is a no-op).
      expect(registry.unregister('mylang'), isNull);
      expect(events, hasLength(3));

      // handleChange is public, like upstream, and notifies listeners only.
      registry.handleChange(<String>['other']);
      expect(events, hasLength(4));
      expect(events.last.changedLanguages, <String>['other']);

      registry.removeChangeListener(listener);
      expect(registry.hasChangeListeners, isFalse);
      registry.register('mylang', const _AlphaTokenizer());
      expect(events, hasLength(4));
    });
  });

  group('safeTokenize catches a faulty tokenizer (upstream safeTokenize)',
      () {
    test('safeTokenizeLine falls back to nullTokenize for the whole line', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', const _ThrowingTokenizer());

      // `safeTokenize` wraps the support call in try/catch (`onUnexpectedError`)
      // and then uses `nullTokenizeEncoded`: one token over the whole line, in
      // the state the line started in.
      final TokenizationLineResult line = registry.safeTokenizeLine(
        'ab cd',
        languageId: 'mylang',
      );
      expect(_triples(line.tokens), <Tri>[(0, 5, 'text')]);
      expect(line.tokens.single.type, nullTokenizeTokenType);
      expect(line.endState, isA<_WordState>());

      // The unsafe line accessor still surfaces the tokenizer's error.
      expect(
        () => registry.tokenizeLine('ab', languageId: 'mylang'),
        throwsStateError,
      );
    });

    test('safeTokenize falls back per line and resumes with the start state',
        () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', const _ThrowingTokenizer());

      final TokenizedDocument document = registry.safeTokenize(
        'ab\n\ncd',
        languageId: 'mylang',
      );
      expect(_triples(document.flatTokens), <Tri>[
        (0, 2, 'text'),
        (3, 3, 'text'),
        (4, 6, 'text'),
      ]);
      for (final TokenizedLine line in document.lines) {
        expect(line.endState, isA<_WordState>());
      }

      // `tokenize` keeps propagating the provider's error (like
      // `monaco.editor.tokenize` with a faulty provider).
      expect(
        () => registry.tokenize('ab', languageId: 'mylang'),
        throwsStateError,
      );
    });

    test('a throwing getInitialState is treated as no tokenizer', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('mylang', const _ThrowingStateTokenizer());

      final TokenizationLineResult line = registry.safeTokenizeLine(
        'ab',
        languageId: 'mylang',
      );
      expect(_triples(line.tokens), <Tri>[(0, 2, 'text')]);
      expect(line.endState, isA<NullTokenizeState>());

      final TokenizedDocument document = registry.safeTokenize(
        'ab',
        languageId: 'mylang',
      );
      expect(_triples(document.flatTokens), <Tri>[(0, 2, 'text')]);
      expect(document.lines.single.endState, isA<NullTokenizeState>());
    });
  });
}
