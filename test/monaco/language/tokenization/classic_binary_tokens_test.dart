// Upstream-derived tests for wave140 MON-CORE-01: classic `_toBinaryTokens`,
// the `ClassicEncodedTokenizationSupport` wrapper and the registry theme /
// encoder wiring that gives typed built-in tokenizers and classic manual
// providers an encoded metadata stream.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:209-238`
//       `TokenizationSupportAdapter._toBinaryTokens` — `metadata =
//       tokenTheme.match(languageId, t.scopes) |
//       MetadataConsts.BALANCED_BRACKETS_MASK`; equal consecutive metadata is
//       skipped; the first start is forced to 0 and later starts to be
//       non-decreasing;
//   * `:240-264` `tokenizeEncoded` — classic `tokenize` -> `_toBinaryTokens` ->
//       `EncodedTokenizationResult(tokens, [], endState)` with
//       `endState.equals(state)` state reuse;
//   * `:390-406` `createTokenizationSupportAdapter` — every classic support
//       (incl. built-ins) is also a `tokenizeEncoded` support;
//   * `src/vs/editor/test/browser/standaloneLanguages.test.ts:173-208`
//       ("tokens always start at index 0" / "tokens always start after each
//       other") use a `MockTokenTheme`:
//       `((counter++) << FOREGROUND_OFFSET) | (languageId << LANGUAGEID_OFFSET)`.
//       Both tests are reproduced here against `toBinaryTokens`.
//
// Port wiring under test: `LanguageTokenizationRegistry.setTokenTheme` +
// `setEncodedLanguageIdEncoder` (installed by `Monaco._applyThemeTokenColorMap`
// from `MonacoThemes.currentTheme.tokenTheme` and
// `languages.getEncodedLanguageId`), `encodedSupportFor` wrapping a classic
// support in `ClassicEncodedTokenizationSupport`, and `tokenizeEncodedLine` /
// `safeTokenizeEncodedLine` using `encodedSupportFor`.
//
// Wave141: `Monaco.colorize` / `colorizeModelLine` use the encoded stream for
// classic supports too (upstream `Colorizer._actualColorize` calls
// `tokenizeEncoded` for every support), so the colorize assertions below now
// expect the `mtk<foreground>` classes produced from this wrapper (verified
// with the `monaco-editor` 0.57 Node oracle). The encoded stream is also
// asserted directly through the registry accessors.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Upstream `MockTokenTheme`: every `match` call yields a fresh foreground id
/// (`counter++`) in the foreground slot, plus the language id.
class _MockTokenTheme implements TokenThemeResolver {
  int counter = 0;
  final List<(int languageId, String token)> calls = <(int, String)>[];

  @override
  int match(int languageId, String token) {
    calls.add((languageId, token));
    return (((counter++) << EncodedTokenAttributes.foregroundOffset) |
            (languageId << EncodedTokenAttributes.languageIdOffset)) &
        0xFFFFFFFF;
  }
}

/// A resolver with fixed metadata per scope (for dedupe / balanced-bit tests).
class _MapTokenTheme implements TokenThemeResolver {
  _MapTokenTheme(this.metadataByToken);

  final Map<String, int> metadataByToken;
  final List<String> calls = <String>[];

  @override
  int match(int languageId, String token) {
    calls.add(token);
    return metadataByToken[token] ?? 0;
  }
}

TokenizedToken _token(int startIndex, String scope) => TokenizedToken(
  startIndex: startIndex,
  endIndex: startIndex,
  type: scope,
  scope: scope,
);

int _balanced(int metadata) =>
    metadata | EncodedTokenAttributes.balancedBracketsMask;

const int _balancedMask = EncodedTokenAttributes.balancedBracketsMask;

void main() {
  group('toBinaryTokens: upstream standaloneLanguages.test.ts', () {
    const int languageId = 5;

    test('tokens always start at index 0', () {
      final _MockTokenTheme theme = _MockTokenTheme();
      final List<int> actual = toBinaryTokens(
        <TokenizedToken>[_token(7, 'foo'), _token(0, 'bar')],
        languageId: languageId,
        tokenTheme: theme,
      );
      expect(actual, <int>[
        0,
        _balanced(
          (0 << EncodedTokenAttributes.foregroundOffset) |
              (languageId << EncodedTokenAttributes.languageIdOffset),
        ),
        0,
        _balanced(
          (1 << EncodedTokenAttributes.foregroundOffset) |
              (languageId << EncodedTokenAttributes.languageIdOffset),
        ),
      ]);
      // The resolver was called once per token, including the first one that
      // was forced to start at 0.
      expect(theme.calls, <(int, String)>[
        (languageId, 'foo'),
        (languageId, 'bar'),
      ]);
    });

    test('tokens always start after each other', () {
      final _MockTokenTheme theme = _MockTokenTheme();
      final List<int> actual = toBinaryTokens(
        <TokenizedToken>[_token(0, 'foo'), _token(5, 'bar'), _token(3, 'foo')],
        languageId: languageId,
        tokenTheme: theme,
      );
      expect(actual, <int>[
        0,
        _balanced(
          (0 << EncodedTokenAttributes.foregroundOffset) |
              (languageId << EncodedTokenAttributes.languageIdOffset),
        ),
        5,
        _balanced(
          (1 << EncodedTokenAttributes.foregroundOffset) |
              (languageId << EncodedTokenAttributes.languageIdOffset),
        ),
        5,
        _balanced(
          (2 << EncodedTokenAttributes.foregroundOffset) |
              (languageId << EncodedTokenAttributes.languageIdOffset),
        ),
      ]);
    });
  });

  group('toBinaryTokens: layout, dedupe, balanced bit', () {
    test('adjacent equal metadata collapses into the first token of the run; '
        'the resolver is still called for the skipped token', () {
      final _MapTokenTheme theme = _MapTokenTheme(<String, int>{
        'a': 10,
        'b': 20,
      });
      final List<int> actual = toBinaryTokens(
        <TokenizedToken>[
          _token(0, 'a'),
          _token(1, 'a'),
          _token(2, 'b'),
          _token(3, 'b'),
          _token(4, 'a'),
        ],
        languageId: 0,
        tokenTheme: theme,
      );
      expect(actual, <int>[
        0,
        _balanced(10),
        2,
        _balanced(20),
        4,
        _balanced(10),
      ]);
      // Every token was passed to the theme, including the duplicates.
      expect(theme.calls, <String>['a', 'a', 'b', 'b', 'a']);
    });

    test('the dedupe compares against the last kept metadata (not the raw '
        'previous token): a run broken by a different token keeps the next '
        'equal token', () {
      final _MapTokenTheme theme = _MapTokenTheme(<String, int>{
        'x': 1,
        'y': 2,
      });
      final List<int> actual = toBinaryTokens(
        <TokenizedToken>[
          _token(0, 'x'),
          _token(1, 'y'),
          _token(2, 'x'),
          _token(3, 'x'),
        ],
        languageId: 0,
        tokenTheme: theme,
      );
      expect(actual, <int>[0, _balanced(1), 1, _balanced(2), 2, _balanced(1)]);
    });

    test(
      'the balanced-brackets bit is ORed into every metadata word, and '
      'metadata of 0 still yields a pair (two such tokens dedupe to one)',
      () {
        final _MapTokenTheme theme = _MapTokenTheme(<String, int>{});
        expect(
          toBinaryTokens(
            <TokenizedToken>[_token(0, 'a')],
            languageId: 0,
            tokenTheme: theme,
          ),
          <int>[0, _balancedMask],
        );
        expect(
          toBinaryTokens(
            <TokenizedToken>[_token(3, 'a'), _token(4, 'b')],
            languageId: 0,
            tokenTheme: theme,
          ),
          <int>[0, _balancedMask],
        );
      },
    );

    test('an empty token list yields an empty pair list; a single token starts '
        'at 0', () {
      expect(
        toBinaryTokens(
          const <TokenizedToken>[],
          languageId: 5,
          tokenTheme: _MockTokenTheme(),
        ),
        isEmpty,
      );
      final _MapTokenTheme theme = _MapTokenTheme(<String, int>{'a': 7});
      expect(
        toBinaryTokens(
          <TokenizedToken>[_token(9, 'a')],
          languageId: 0,
          tokenTheme: theme,
        ),
        <int>[0, _balanced(7)],
      );
    });

    test('start indices are not clamped to a line length (upstream keeps a '
        'bogus start beyond the line end as-is)', () {
      final _MapTokenTheme theme = _MapTokenTheme(<String, int>{
        'a': 1,
        'b': 2,
      });
      expect(
        toBinaryTokens(
          <TokenizedToken>[_token(0, 'a'), _token(100, 'b')],
          languageId: 0,
          tokenTheme: theme,
        ),
        <int>[0, _balanced(1), 100, _balanced(2)],
      );
    });
  });

  group('Monaco built-in classic tokenizer -> encoded stream', () {
    late Monaco monaco;

    setUp(() => monaco = Monaco());
    tearDown(() => monaco.dispose());

    test('encodedSupportFor wraps the typed built-in support in a cached '
        'ClassicEncodedTokenizationSupport; supportFor stays the classic '
        'support; unregistered stays null', () {
      final TokenizationSupport classic = monaco.tokenizers.supportFor(
        'typescript',
      )!;
      expect(classic, isNot(isA<EncodedTokenizationSupport>()));

      final EncodedTokenizationSupport encoded = monaco.tokenizers
          .encodedSupportFor('typescript')!;
      expect(encoded, isA<ClassicEncodedTokenizationSupport>());
      final ClassicEncodedTokenizationSupport adapter =
          encoded as ClassicEncodedTokenizationSupport;
      expect(adapter.classicSupport, same(classic));
      expect(adapter.languageId, 'typescript');
      expect(adapter.tokenPostfix, 'ts');
      expect(adapter.initialState, same(classic.initialState));
      // Cached per language while the support is unchanged.
      expect(monaco.tokenizers.encodedSupportFor('typescript'), same(adapter));
      // Classic lookups unchanged.
      expect(monaco.tokenizers.supportFor('typescript'), same(classic));
      expect(monaco.tokenizers.safeSupportFor('typescript'), same(classic));

      // Every builtin registered by Monaco gets the wrapper.
      for (final String id in <String>[
        'json',
        'jsonc',
        'plaintext',
        'typescript',
        'javascript',
        'css',
        'html',
      ]) {
        expect(
          monaco.tokenizers.encodedSupportFor(id),
          isA<ClassicEncodedTokenizationSupport>(),
          reason: 'encodedSupportFor($id)',
        );
      }
      // Unregistered ids have no encoded support (and no classic support).
      expect(monaco.tokenizers.encodedSupportFor('wave140-unknown'), isNull);
      expect(
        monaco.tokenizers.tokenizeEncodedLine(
          'x',
          languageId: 'wave140-unknown',
        ),
        isNull,
      );
    });

    test('the facade installs the current theme TokenTheme; its colour ids '
        'equal the registry table (the ids _toBinaryTokens embeds)', () {
      final TokenTheme theme = monaco.tokenizers.tokenTheme is TokenTheme
          ? monaco.tokenizers.tokenTheme as TokenTheme
          : TokenTheme.fromRawTheme(MonacoThemes.currentTheme.tokenTheme);
      final List<String?> table = monaco.tokenizers.getColorMap()!;
      expect(theme.getColorMap(), table);
      expect(table.indexOf('#0000FF'), greaterThan(0));
      // The adapter exposes the installed resolver.
      final ClassicEncodedTokenizationSupport adapter =
          monaco.tokenizers.encodedSupportFor('typescript')!
              as ClassicEncodedTokenizationSupport;
      expect(adapter.tokenThemeProvider(), same(theme));
      expect(
        monaco.tokenizers.encodedLanguageIdEncoder!('typescript'),
        monaco.languages.getEncodedLanguageId('typescript'),
      );
    });

    test('tokenizeEncodedLine on typed TypeScript: start-offset pairs with '
        'theme foreground ids, standard token types, language slot, balanced '
        'brackets and collapsed equal metadata', () {
      const String line = 'let x = "s"; // c';
      final List<String?> table = monaco.tokenizers.getColorMap()!;
      final int encodedId = monaco.languages.getEncodedLanguageId('typescript');
      final int keywordFg = table.indexOf('#0000FF');
      final int stringFg = table.indexOf('#A31515');
      final int commentFg = table.indexOf('#008000');
      expect(keywordFg, greaterThan(0));
      expect(stringFg, greaterThan(0));
      expect(commentFg, greaterThan(0));

      final EncodedTokenizationResult raw = monaco.tokenizers
          .tokenizeEncodedLine(line, languageId: 'typescript')!;
      expect(raw.fontInfo, isEmpty);

      final List<int> starts = <int>[];
      final Map<int, int> metadataAt = <int, int>{};
      for (int i = 0; i < raw.tokens.length; i += 2) {
        starts.add(raw.tokens[i]);
        // Adjacent kept metadata words are never equal (the upstream dedupe).
        if (i > 0) {
          expect(raw.tokens[i - 1], isNot(raw.tokens[i + 1]));
        }
        // Every metadata: language slot, balanced bit, and no font style.
        final int metadata = raw.tokens[i + 1];
        expect(
          EncodedTokenAttributes.getLanguageId(metadata),
          encodedId,
          reason: 'language slot at start ${raw.tokens[i]}',
        );
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(metadata),
          isTrue,
          reason: 'balanced bit at start ${raw.tokens[i]}',
        );
        metadataAt[raw.tokens[i]] = metadata;
      }
      expect(starts.first, 0);
      for (int i = 1; i < starts.length; i++) {
        expect(starts[i], greaterThanOrEqualTo(starts[i - 1]));
      }
      // The encoded stream does not invent a last end offset (start-offset
      // layout); the consumer runs convertToEndOffset.
      expect(starts.last, lessThanOrEqualTo(line.length));

      // `let` at 0: vs `keyword` rule, Other token type, default background.
      final int keyword = metadataAt[0]!;
      expect(EncodedTokenAttributes.getForeground(keyword), keywordFg);
      expect(
        EncodedTokenAttributes.getBackground(keyword),
        ColorId.defaultBackground,
      );
      expect(
        EncodedTokenAttributes.getTokenType(keyword),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getFontStyle(keyword), FontStyle.none);

      // The string literal `"s"` at 8: `string` rule, String token type.
      final int stringStart = line.indexOf('"s"');
      final int stringMeta = metadataAt[stringStart]!;
      expect(EncodedTokenAttributes.getForeground(stringMeta), stringFg);
      expect(
        EncodedTokenAttributes.getTokenType(stringMeta),
        StandardTokenType.string,
      );

      // The line comment `// c` at 13: `comment` rule, Comment token type.
      final int commentStart = line.indexOf('//');
      final int commentMeta = metadataAt[commentStart]!;
      expect(EncodedTokenAttributes.getForeground(commentMeta), commentFg);
      expect(
        EncodedTokenAttributes.getTokenType(commentMeta),
        StandardTokenType.comment,
      );

      // The same metadata is not repeated for adjacent tokens: the spaces
      // ("let x") are all plain `text` with default foreground and collapse,
      // so no pair at the space start (3) can have the keyword/identifier
      // foreground; the table is strictly `start -> metadata` with distinct
      // adjacent metadata (asserted above).
      expect(
        monaco.tokenize(line, languageId: 'typescript').first.type,
        'keyword',
      );
    });

    test(
      'safeTokenizeEncodedLine is the end-offset safeTokenize seam: same '
      'metadata, last offset == line length, state carried between lines',
      () {
        const String line = 'let x = "s"; // c';
        final int encodedId = monaco.languages.getEncodedLanguageId(
          'typescript',
        );
        final EncodedTokenizationResult raw = monaco.tokenizers
            .tokenizeEncodedLine(line, languageId: 'typescript')!;
        final EncodedTokenizationResult safe = monaco.tokenizers
            .safeTokenizeEncodedLine(
              line,
              languageId: 'typescript',
              encodedLanguageId: encodedId,
            );
        // End-offset layout: the last *offset* (second-to-last element) is the
        // line length; the last element is the last token's metadata.
        expect(safe.tokens.length.isEven, isTrue);
        expect(safe.tokens[safe.tokens.length - 2], line.length);

        // Start-offset conversion and the safe result describe the same
        // LineTokens.
        final EncodedLineTokens viaStart = EncodedLineTokens.fromStartOffsets(
          raw.tokens,
          line,
          monaco.languages.languageIdCodec,
        );
        // `safeTokenizeEncodedLine` already returns end-offset pairs, so wrap
        // it directly (fromEncodedResult would convert start offsets again).
        final EncodedLineTokens viaSafe = EncodedLineTokens(
          safe.tokens,
          line,
          monaco.languages.languageIdCodec,
        );
        expect(viaStart.equals(viaSafe), isTrue);

        // Multi-line comment state carries through the classic tokenizer's
        // state, exactly like upstream `safeTokenize`.
        final List<String?> table = monaco.tokenizers.getColorMap()!;
        final EncodedTokenizationResult first = monaco.tokenizers
            .safeTokenizeEncodedLine(
              '/* c',
              languageId: 'typescript',
              encodedLanguageId: encodedId,
            );
        expect(
          EncodedTokenAttributes.getTokenType(first.tokens[1]),
          StandardTokenType.comment,
        );
        expect(
          table[EncodedTokenAttributes.getForeground(first.tokens[1])],
          '#008000',
        );
        final EncodedTokenizationResult second = monaco.tokenizers
            .safeTokenizeEncodedLine(
              'still */ let x',
              languageId: 'typescript',
              encodedLanguageId: encodedId,
              state: first.endState,
            );
        expect(
          EncodedTokenAttributes.getTokenType(second.tokens[1]),
          StandardTokenType.comment,
          reason: 'line 2 starts inside the block comment',
        );
        expect(
          table[EncodedTokenAttributes.getForeground(second.tokens[1])],
          '#008000',
        );
      },
    );

    test('classic colorize uses the encoded stream (mtk<foreground>) while '
        'classic tokenize stays typed', () {
      expect(monaco.tokenizers.encodedSupportFor('typescript'), isNotNull);
      // `monaco-editor` 0.57 Node oracle (`vs`): `let` is keyword -> `mtk6`,
      // the space + identifier ` x` is `mtk1` (collapsed by `_toBinaryTokens`).
      expect(
        monaco.colorize('let x', languageId: 'typescript'),
        '<span class="mtk6">let</span>'
        '<span class="mtk1"> x</span>',
      );
      // Classic typed tokenization unchanged as well.
      expect(
        monaco
            .tokenize('let x', languageId: 'typescript')
            .map((MonacoToken t) => t.type)
            .toList(),
        <String>['keyword', 'text', 'identifier'],
      );
    });

    test('a theme switch retargets the cached classic wrapper (theme read on '
        'each call) and updates the registry colour table: metadata ids and '
        'classic colorize follow the current theme', () {
      final EncodedTokenizationSupport before = monaco.tokenizers
          .encodedSupportFor('typescript')!;
      final EncodedTokenizationResult vsLine = monaco.tokenizers
          .tokenizeEncodedLine('let x', languageId: 'typescript')!;
      final int vsFg = EncodedTokenAttributes.getForeground(vsLine.tokens[1]);
      expect(monaco.tokenizers.getColorMap()![vsFg], '#0000FF');
      expect(monaco.tokenizers.getColorMap()![2], '#FFFFFE');

      monaco.setTheme('vs-dark');
      try {
        // Same wrapper instance; the theme and colour table moved underneath.
        expect(monaco.tokenizers.encodedSupportFor('typescript'), same(before));
        final EncodedTokenizationResult darkLine = monaco.tokenizers
            .tokenizeEncodedLine('let x', languageId: 'typescript')!;
        final int darkFg = EncodedTokenAttributes.getForeground(
          darkLine.tokens[1],
        );
        expect(monaco.tokenizers.getColorMap()![darkFg], '#569CD6');
        expect(monaco.tokenizers.getColorMap()![2], '#1E1E1E');
        // Language slot unchanged (append-only codec).
        expect(
          EncodedTokenAttributes.getLanguageId(darkLine.tokens[1]),
          monaco.languages.getEncodedLanguageId('typescript'),
        );
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(darkLine.tokens[1]),
          isTrue,
        );
        // Classic colorize follows the new theme's metadata: in `vs-dark`
        // the keyword `let` is `mtk8` (oracle: `let x` -> `mtk8 let` +
        // `mtk1  x`).
        expect(
          monaco.colorize('let x', languageId: 'typescript'),
          '<span class="mtk8">let</span>'
          '<span class="mtk1"> x</span>',
        );
      } finally {
        monaco.setTheme('vs');
      }
    });

    test('line limit applies at the registry encoded seam for the classic '
        'wrapper (nullTokenizeEncoded fallback); raw adapter ignores it', () {
      final int encodedId = monaco.languages.getEncodedLanguageId('typescript');
      monaco.maxTokenizationLineLength = 4;
      final EncodedTokenizationResult limited = monaco.tokenizers
          .tokenizeEncodedLine(
            'let x',
            languageId: 'typescript',
            encodedLanguageId: encodedId,
          )!;
      expect(limited.tokens, <int>[0, nullTokenizeEncodedMetadata(encodedId)]);
      // Raw adapter call (not the registry seam) is not limited.
      final ClassicEncodedTokenizationSupport adapter =
          monaco.tokenizers.encodedSupportFor('typescript')!
              as ClassicEncodedTokenizationSupport;
      final EncodedTokenizationResult raw = adapter.tokenizeEncoded(
        'let x',
        adapter.initialState,
      );
      expect(raw.tokens.length, greaterThan(2));
      expect(raw.tokens[1], isNot(nullTokenizeEncodedMetadata(encodedId)));
    });
  });

  group('LanguageTokenizationRegistry theme / encoder wiring', () {
    TokenTheme fakeTheme() =>
        TokenTheme.createFromRawTokenTheme(const <TokenThemeRule>[
          TokenThemeRule(token: '', foreground: '111111', background: '222222'),
          TokenThemeRule(
            token: 'keyword',
            foreground: '333333',
            fontStyle: 'bold',
          ),
        ], const <String>[]);

    test('without a theme encodedSupportFor stays null for a classic support; '
        'tokenizeEncodedLine null; safe returns the null fallback', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final _FakeClassicSupport support = _FakeClassicSupport();
      registry.register('fake', support);

      expect(registry.encodedSupportFor('fake'), isNull);
      expect(registry.tokenizeEncodedLine('abc', languageId: 'fake'), isNull);
      final EncodedTokenizationResult safe = registry.safeTokenizeEncodedLine(
        'abc',
        languageId: 'fake',
        encodedLanguageId: 7,
      );
      expect(safe.tokens, <int>[3, nullTokenizeEncodedMetadata(7)]);
      expect(safe.endState, isA<NullTokenizeState>());
      // The classic support itself was not called for the fallback.
      expect(support.tokenizeCalls, 0);
    });

    test('installing a theme wraps the classic support; the adapter reads the '
        'registry encoder and theme on every call', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.register('fake', _FakeClassicSupport());
      final TokenTheme theme = fakeTheme();
      registry.setTokenTheme(theme);

      final EncodedTokenizationSupport? first = registry.encodedSupportFor(
        'fake',
      );
      expect(first, isA<ClassicEncodedTokenizationSupport>());
      final ClassicEncodedTokenizationSupport adapter =
          first! as ClassicEncodedTokenizationSupport;
      expect(adapter.classicSupport, same(registry.supportFor('fake')));
      expect(adapter.tokenThemeProvider(), same(theme));

      // No encoder installed: the language slot is LanguageId.nullId (0).
      final EncodedTokenizationResult noEncoder = registry.tokenizeEncodedLine(
        'abc',
        languageId: 'fake',
      )!;
      expect(noEncoder.tokens[0], 0);
      expect(noEncoder.tokens[1], _expectedKeywordMetadata());
      expect(
        EncodedTokenAttributes.getLanguageId(noEncoder.tokens[1]),
        LanguageId.nullId,
      );

      // Installing the encoder changes the next call without rebuilding the
      // adapter: the language id bits become 7.
      registry.setEncodedLanguageIdEncoder(
        (String languageId) => languageId == 'fake' ? 7 : 0,
      );
      expect(registry.encodedSupportFor('fake'), same(adapter));
      final EncodedTokenizationResult encoded = registry.tokenizeEncodedLine(
        'abc',
        languageId: 'fake',
      )!;
      expect(encoded.tokens, <int>[0, _expectedKeywordMetadata(languageId: 7)]);
      expect(encoded.fontInfo, isEmpty);

      // safeTokenize runs convertToEndOffset and preserves the classic state
      // (the fake provider returns the incoming state, so equals -> reuse).
      final EncodedTokenizationResult safe = registry.safeTokenizeEncodedLine(
        'abc',
        languageId: 'fake',
        encodedLanguageId: 7,
      );
      expect(safe.tokens, <int>[3, _expectedKeywordMetadata(languageId: 7)]);
      expect(safe.endState, const _FakeState(0));
    });

    test(
      'clearing / re-installing the theme: encodedSupportFor goes null and '
      'returns the cached adapter again; register/unregister clear the cache',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        final _FakeClassicSupport original = _FakeClassicSupport();
        registry.register('fake', original);
        registry.setTokenTheme(fakeTheme());
        final EncodedTokenizationSupport adapter = registry.encodedSupportFor(
          'fake',
        )!;

        registry.setTokenTheme(null);
        expect(registry.encodedSupportFor('fake'), isNull);
        expect(registry.tokenizeEncodedLine('abc', languageId: 'fake'), isNull);
        registry.setTokenTheme(fakeTheme());
        expect(registry.encodedSupportFor('fake'), same(adapter));

        // Replacing the support drops the cached adapter.
        final _FakeClassicSupport replacement = _FakeClassicSupport(
          languageId: 'fake',
        );
        registry.register('fake', replacement);
        final EncodedTokenizationSupport next = registry.encodedSupportFor(
          'fake',
        )!;
        expect(next, isA<ClassicEncodedTokenizationSupport>());
        expect(next, isNot(same(adapter)));
        expect(
          (next as ClassicEncodedTokenizationSupport).classicSupport,
          same(replacement),
        );
        expect(registry.supportFor('fake'), same(replacement));

        registry.unregister('fake');
        expect(registry.encodedSupportFor('fake'), isNull);
      },
    );

    test('a classic support whose tokenizeLine throws falls back in '
        'safeTokenizeEncodedLine with the incoming state; tokenizeEncodedLine '
        'propagates the throw', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      registry.register('fake', _FakeClassicSupport(throwOnTokenize: true));
      registry.setTokenTheme(fakeTheme());
      registry.setEncodedLanguageIdEncoder(
        (String languageId) => languageId == 'fake' ? 7 : 0,
      );

      expect(
        () => registry.tokenizeEncodedLine('abc', languageId: 'fake'),
        throwsA(isA<StateError>()),
      );
      final EncodedTokenizationResult safe = registry.safeTokenizeEncodedLine(
        'abc',
        languageId: 'fake',
        encodedLanguageId: 7,
      );
      expect(safe.tokens, <int>[3, nullTokenizeEncodedMetadata(7)]);
      // The classic support's initialState was reached, so the fallback keeps
      // that state (not NullTokenizeState).
      expect(safe.endState, const _FakeState(0));
    });

    test('a classic support whose initialState throws is treated as absent by '
        'safeTokenizeEncodedLine (NullTokenizeState fallback, provider never '
        'called), matching initializeTokenization', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final _FakeClassicSupport support = _FakeClassicSupport(
        throwOnInitialState: true,
      );
      registry.register('fake', support);
      registry.setTokenTheme(fakeTheme());

      final EncodedTokenizationResult safe = registry.safeTokenizeEncodedLine(
        'abc',
        languageId: 'fake',
        encodedLanguageId: 7,
      );
      expect(safe.tokens, <int>[3, nullTokenizeEncodedMetadata(7)]);
      expect(safe.endState, isA<NullTokenizeState>());
      expect(support.tokenizeCalls, 0);
      expect(
        registry.encodedSupportFor('fake'),
        isA<ClassicEncodedTokenizationSupport>(),
      );
    });

    test(
      'raw adapter tokenizeEncoded reuses the incoming state instance when '
      'the classic endState equals it, and returns the new state otherwise',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        registry.register('fake', _FakeClassicSupport());
        registry.setTokenTheme(fakeTheme());
        final ClassicEncodedTokenizationSupport adapter =
            registry.encodedSupportFor('fake')!
                as ClassicEncodedTokenizationSupport;
        const _FakeState incoming = _FakeState(0);
        final EncodedTokenizationResult reused = adapter.tokenizeEncoded(
          'abc',
          incoming,
        );
        expect(reused.endState, same(incoming));

        // A provider that returns a distinct equal state also gets the incoming
        // instance back (equals -> reuse).
        registry.register(
          'fake2',
          _FakeClassicSupport(
            languageId: 'fake2',
            endStateFactory: (_) => const _FakeState(0),
          ),
        );
        final ClassicEncodedTokenizationSupport adapter2 =
            registry.encodedSupportFor('fake2')!
                as ClassicEncodedTokenizationSupport;
        expect(
          adapter2.tokenizeEncoded('abc', incoming).endState,
          same(incoming),
        );

        // A genuinely different end state is returned as produced.
        registry.register(
          'fake3',
          _FakeClassicSupport(
            languageId: 'fake3',
            endStateFactory: (_) => const _FakeState(9),
          ),
        );
        final ClassicEncodedTokenizationSupport adapter3 =
            registry.encodedSupportFor('fake3')!
                as ClassicEncodedTokenizationSupport;
        final EncodedTokenizationResult changed = adapter3.tokenizeEncoded(
          'abc',
          incoming,
        );
        expect(changed.endState, const _FakeState(9));
        expect(changed.endState, isNot(same(incoming)));
      },
    );

    test('dispose is a NOOP on the wrapper (does not dispose or alter the '
        'classic support); the registry still holds the classic support', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final _FakeClassicSupport support = _FakeClassicSupport();
      registry.register('fake', support);
      registry.setTokenTheme(fakeTheme());
      final ClassicEncodedTokenizationSupport adapter =
          registry.encodedSupportFor('fake')!
              as ClassicEncodedTokenizationSupport;
      adapter.dispose();
      expect(support.disposed, 0);
      expect(registry.supportFor('fake'), same(support));
      expect(registry.encodedSupportFor('fake'), same(adapter));
      expect(
        registry.tokenizeEncodedLine('abc', languageId: 'fake')!.tokens,
        hasLength(2),
      );
    });
  });
}

/// Metadata for the fake theme's `keyword` rule: foreground id 3, background
/// id 2, fontStyle bold, Other token type, language id [languageId], balanced.
int _expectedKeywordMetadata({int languageId = 0}) =>
    EncodedTokenAttributes.set(
      0,
      languageId: languageId,
      tokenType: OptionalStandardTokenType.other,
      fontStyle: FontStyle.bold,
      foreground: 3,
      background: 2,
      containsBalancedBrackets_: true,
    );

class _FakeState extends TokenizerState {
  const _FakeState(this.value);

  final int value;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _FakeState && other.value == value;

  @override
  bool operator ==(Object other) => other is _FakeState && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '_FakeState($value)';
}

/// Minimal classic `TokenizationSupport` for registry-level tests. Default
/// tokenization is one `keyword.fake` token at 0 covering the line, with the
/// incoming state as the end state.
class _FakeClassicSupport extends TokenizationSupport {
  _FakeClassicSupport({
    this.languageId = 'fake',
    this.throwOnInitialState = false,
    this.throwOnTokenize = false,
    this.endStateFactory,
  });

  @override
  final String languageId;

  @override
  String get tokenPostfix => 'fake';

  final bool throwOnInitialState;
  final bool throwOnTokenize;
  final TokenizerState Function(TokenizerState state)? endStateFactory;

  int tokenizeCalls = 0;
  int disposed = 0;

  @override
  TokenizerState get initialState {
    if (throwOnInitialState) {
      throw StateError('fake initialState throw');
    }
    return const _FakeState(0);
  }

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    tokenizeCalls++;
    if (throwOnTokenize) {
      throw StateError('fake tokenize throw');
    }
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length,
          type: 'keyword',
          scope: 'keyword.$languageId',
          language: tokenPostfix,
        ),
      ],
      endState: endStateFactory?.call(state) ?? state,
    );
  }

  @override
  void dispose() {
    disposed++;
  }
}
