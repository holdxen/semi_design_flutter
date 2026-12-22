// Upstream-derived tests for the wave137 MON-CORE-01 gap:
// `EncodedTokensProvider` + `EncodedTokenizationSupportAdapter`
// (`standaloneLanguages.ts:115-139,298-320,343-356,362-364,390-406,408-421,
// 428-438`) wired through `Monaco.languages.setTokensProvider` /
// `registerTokensProviderFactory`, and the encoded metadata accessors on
// `Monaco.tokenizers`.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:115-139`
//       `EncodedTokenizationSupportAdapter`: `getInitialState()` forwards to
//       the provider; `tokenizeEncoded` returns
//       `new EncodedTokenizationResult(result.tokens, [], result.endState)`;
//       `tokenize` adapts the provider's optional classic `tokenize` via
//       `TokenizationSupportAdapter.adaptTokenize` when present, else throws
//       `Error('Not supported!')`; `dispose` is a NOOP.
//   * `:298-320` `IEncodedLineTokens { tokens: Uint32Array; endState: IState }`
//       — flat `[startIndex, metadata, ...]` pairs; metadata layout
//       `bbbb bbbb bfff ffff ffFF FFTT LLLL LLLL` (8-bit language id, 2-bit
//       standard token type, balanced-bracket bit, 4-bit font style, 9-bit
//       foreground/background colour ids; `encodedTokenAttributes.ts`).
//   * `:343-356` `EncodedTokensProvider { getInitialState();
//       tokenizeEncoded(line, state): IEncodedLineTokens;
//       tokenize?(line, state): ILineTokens }`.
//   * `:362-364` `isEncodedTokensProvider` (`'tokenizeEncoded' in provider`);
//       `:390-406` `createTokenizationSupportAdapter`; `:408-421`
//       `registerTokensProviderFactory` (lazy `LazyTokenizationSupport`,
//       awaits `factory.create()`, null -> no support, adapts a tokens
//       provider, no language check); `:428-438` `setTokensProvider` (unknown
//       language error message, thenable -> factory, direct provider ->
//       `TokenizationRegistry.register`).
//   * `src/vs/editor/common/tokenizationRegistry.ts:33-88` register /
//       registerFactory / getOrCreate identity and disposal rules;
//       `src/vs/editor/common/languages.ts:82-97,116-127,2582-2611`
//       `EncodedTokenizationResult`, `ITokenizationSupport`, lazy support.
//   * `src/vs/editor/common/model/textModelTokens.ts:426-443` `safeTokenize`:
//       `tokenizeEncoded(text, hasEOL, state.clone())` catch -> fallback
//       `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`.
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:386-397`
//       `monaco.editor.tokenize` calls `tokenizationSupport.tokenize` (classic),
//       so an encoded-only provider throws `'Not supported!'` there.
//   * `src/vs/editor/standalone/test/browser/standaloneLanguages.test.ts:
//     173-208` pins the classic adapter's forced-start/normalization rules.
//
// Port adaptations pinned here:
//   * the provider's `[startIndex, metadata, ...]` pairs are passed through
//     unchanged on the raw adapter / `tokenizeEncodedLine` path
//     (start-offset based); `safeTokenizeEncodedLine` is the upstream
//     `safeTokenize` seam and runs `LineTokens.convertToEndOffset`, returning
//     end-offset pairs (`[line.length, metadata]` for the null fallback);
//   * `encodedLanguageId` for `nullTokenizeEncoded` fallbacks comes from the
//     facade's `LanguageIdCodec` (`monaco.getEncodedLanguageId(id)`); the
//     registry accessors default it to `LanguageId.nullId` (0);
//   * the port's registry-wide `editor.maxTokenizationLineLength` threshold is
//     applied at `tokenizeEncodedLine`/`safeTokenizeEncodedLine` (upstream's
//     manual encoded adapter is not wrapped in
//     `TokenizationSupportWithLineLimit`); the raw adapter ignores it;
//   * `safeTokenize`'s `state.clone()` is unnecessary (port states are
//     immutable value objects);
//   * `Monaco.tokenize`/`tokenizeResult` remain the classic typed path: an
//     encoded-only provider throws `UnsupportedError('Not supported!')`
//     (same as upstream `monaco.editor.tokenize`, which calls
//     `ITokenizationSupport.tokenize`), and the safe classic paths fall back
//     to `nullTokenize`;
//   * `Monaco.colorize` / `colorizeModelLine` consume the encoded stream for
//     encoded providers (upstream `Colorizer._actualColorize` calls
//     `tokenizeEncoded` -> `convertToEndOffset` -> metadata class names), so
//     an encoded-only provider no longer throws from colorize. Wave139 adds
//     the model-level encoded `LineTokens` store (`ModelLineEncodedTokens` in
//     `TextModelTokenization`, read by `colorizeModelLine` through
//     `MonacoModel.tokenization`); wave140 ports the classic `_toBinaryTokens`
//     theme adapter (classic supports get a
//     `ClassicEncodedTokenizationSupport` wrapper from `encodedSupportFor`
//     once a theme is installed); wave141 switches classic colorize /
//     colorizeModelLine to that encoded wrapper too (upstream
//     `Colorizer._actualColorize` calls `tokenizeEncoded` for every support)
//     and fills the model encoded store for classic supports from the same
//     classic `tokenizeLine` call that fills the typed store;
//   * `setTokensProvider` null/direct-null rejection is a port `ArgumentError`;
//     encoded support registration has no provider stack (disposing a
//     replaced builtin does not restore the builtin), like upstream's registry.

import 'dart:async' show Completer;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Immutable block-comment state; `equals` compares by value (so the classic
/// adapter's `endState.equals(state)` can reuse the incoming instance).
class _WaveState extends TokenizerState {
  const _WaveState(this.inComment);

  final bool inComment;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _WaveState && other.inComment == inComment;

  @override
  bool operator ==(Object other) =>
      other is _WaveState && other.inComment == inComment;

  @override
  int get hashCode => inComment.hashCode;

  @override
  String toString() => '_WaveState($inComment)';
}

/// Encoded manual provider with a block-comment state machine; optionally also
/// implements the upstream optional classic `tokenize` (hybrid provider).
///
/// * a line starting `/*` or while inside a comment produces one
///   `comment.block` / `comment.block.<postfix>` token from offset 0 and
///   updates the carried state (`/*` and `*/` are on separate lines);
/// * an empty line produces an empty token list;
/// * other lines produce a `keyword`-style token at 0 and a `string`-style
///   token at 4.
///
/// Metadata is built with `EncodedTokenAttributes.set` and the facade's
/// encoded language id (`monaco.getEncodedLanguageId(languageId)`).
class _EncodedProvider extends MonacoEncodedTokensProvider {
  _EncodedProvider({
    required this.monaco,
    required this.languageId,
    this.postfix,
    this.classic = false,
    this.throwOnTokenize = false,
    this.throwOnInitialState = false,
  });

  final Monaco monaco;
  final String languageId;
  final String? postfix;
  final bool classic;
  final bool throwOnTokenize;
  final bool throwOnInitialState;

  int initialCalls = 0;
  final List<String> encodedLines = <String>[];
  final List<TokenizerState> receivedStates = <TokenizerState>[];
  final List<String> classicLines = <String>[];

  String get _postfix => postfix ?? languageId;
  int get encodedLanguageId =>
      monaco.languages.getEncodedLanguageId(languageId);

  int _meta({
    required int tokenType,
    required int fontStyle,
    required int foreground,
    required int background,
    bool balanced = false,
  }) => EncodedTokenAttributes.set(
    0,
    languageId: encodedLanguageId,
    tokenType: tokenType,
    containsBalancedBrackets_: balanced,
    fontStyle: fontStyle,
    foreground: foreground,
    background: background,
  );

  @override
  TokenizerState getInitialState() {
    initialCalls++;
    if (throwOnInitialState) throw StateError('initial boom');
    return const _WaveState(false);
  }

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    final _WaveState wave = state as _WaveState;
    encodedLines.add(line);
    receivedStates.add(state);
    if (throwOnTokenize) throw StateError('tokenize boom');
    if (wave.inComment || line.startsWith('/*')) {
      final bool stillOpen = !line.contains('*/');
      return MonacoEncodedLineTokens(
        tokens: <int>[
          0,
          _meta(
            tokenType: OptionalStandardTokenType.comment,
            fontStyle: FontStyle.italic,
            foreground: 9,
            background: 3,
            balanced: true,
          ),
        ],
        endState: _WaveState(stillOpen),
      );
    }
    if (line.isEmpty) {
      return MonacoEncodedLineTokens(tokens: const <int>[], endState: wave);
    }
    return MonacoEncodedLineTokens(
      tokens: <int>[
        0,
        _meta(
          tokenType: OptionalStandardTokenType.other,
          fontStyle: FontStyle.bold,
          foreground: 5,
          background: 2,
        ),
        4,
        _meta(
          tokenType: OptionalStandardTokenType.string,
          fontStyle: FontStyle.underline,
          foreground: 6,
          background: 3,
        ),
      ],
      endState: wave,
    );
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    classicLines.add(line);
    if (!classic) return super.tokenize(line, state);
    final _WaveState wave = state as _WaveState;
    if (wave.inComment || line.startsWith('/*')) {
      final bool stillOpen = !line.contains('*/');
      return MonacoLineTokens(
        tokens: <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 0, scopes: 'comment.block.$_postfix'),
        ],
        endState: _WaveState(stillOpen),
      );
    }
    if (line.isEmpty) {
      return MonacoLineTokens(
        tokens: const <MonacoProviderToken>[],
        endState: wave,
      );
    }
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'keyword.$_postfix'),
        MonacoProviderToken(startIndex: 4, scopes: 'string.$_postfix'),
      ],
      endState: wave,
    );
  }
}

/// Classic-only provider (no `tokenizeEncoded`): `supportFor` stays the
/// classic `TokensProviderTokenizationSupport`; once a token theme is
/// installed (a `Monaco` facade), `encodedSupportFor` wraps it in a
/// `ClassicEncodedTokenizationSupport` and `tokenizeEncodedLine` runs
/// `_toBinaryTokens` over it (wave140).
class _ClassicProvider extends MonacoTokensProvider {
  _ClassicProvider(this.scope);

  final String scope;
  int calls = 0;

  @override
  TokenizerState getInitialState() => const _WaveState(false);

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    calls++;
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: scope),
      ],
      endState: state,
    );
  }
}

MonacoSubscription _registerLanguage(Monaco monaco, String id) =>
    monaco.languages.register(MonacoLanguageMetadata(id: id));

List<(String, int, int, String, String?, String?, bool)> _summary(
  List<MonacoToken> tokens,
) => tokens
    .map(
      (MonacoToken t) => (
        t.text,
        t.startIndex,
        t.endIndex,
        t.type,
        t.scope,
        t.language,
        t.isFallback,
      ),
    )
    .toList();

void main() {
  late Monaco monaco;

  setUp(() {
    monaco = Monaco();
  });

  tearDown(() {
    monaco.setColorMap(null);
    monaco.dispose();
  });

  group('monaco.languages.setTokensProvider (encoded provider adapter)', () {
    test('accepts MonacoEncodedTokensProvider, registers an '
        'EncodedTokensProviderTokenizationSupport, and encoded metadata '
        '+ state carry flow through tokenizeEncodedLine', () {
      _registerLanguage(monaco, 'wave137');
      final _EncodedProvider provider = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137',
      );
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave137', provider);

      expect(monaco.hasTokenizer('wave137'), isTrue);
      final TokenizationSupport? rawSupport = monaco.tokenizers.supportFor(
        'wave137',
      );
      expect(rawSupport, isA<EncodedTokensProviderTokenizationSupport>());
      expect(monaco.tokenizers.encodedSupportFor('wave137'), same(rawSupport));
      final EncodedTokensProviderTokenizationSupport support =
          rawSupport! as EncodedTokensProviderTokenizationSupport;
      expect(support.languageId, 'wave137');
      expect(support.tokenPostfix, 'wave137');
      expect(support.provider, same(provider));

      // `getInitialState` forwards each time (not cached), like upstream.
      final TokenizerState initial = support.initialState;
      expect(provider.initialCalls, 1);
      expect(support.initialState, const _WaveState(false));
      expect(provider.initialCalls, 2);

      final int encodedId = monaco.languages.getEncodedLanguageId('wave137');
      expect(encodedId, greaterThan(7)); // dynamic language id after builtins
      final List<String> lines = <String>['/*', 'abc', '*/', 'let x', ''];
      final List<EncodedTokenizationResult> results =
          <EncodedTokenizationResult>[];
      TokenizerState state = initial;
      for (final String line in lines) {
        final EncodedTokenizationResult? encoded = monaco.tokenizers
            .tokenizeEncodedLine(
              line,
              languageId: 'wave137',
              state: state,
              encodedLanguageId: encodedId,
            );
        expect(encoded, isNotNull);
        results.add(encoded!);
        state = encoded.endState;
      }

      // Lines 1-3 are block-comment lines: one token at 0 whose metadata is
      // comment / italic / foreground 9 / background 3 / balanced.
      for (int i = 0; i < 3; i++) {
        final List<int> tokens = results[i].tokens;
        expect(tokens, hasLength(2));
        expect(tokens[0], 0);
        final int metadata = tokens[1];
        expect(EncodedTokenAttributes.getLanguageId(metadata), encodedId);
        expect(
          EncodedTokenAttributes.getTokenType(metadata),
          StandardTokenType.comment,
        );
        expect(
          EncodedTokenAttributes.containsBalancedBrackets(metadata),
          isTrue,
        );
        expect(EncodedTokenAttributes.getFontStyle(metadata), FontStyle.italic);
        expect(EncodedTokenAttributes.getForeground(metadata), 9);
        expect(EncodedTokenAttributes.getBackground(metadata), 3);
        expect(results[i].fontInfo, isEmpty);
      }
      // Line 4 `let x`: two pairs, starts 0 and 4, metadata language slot +
      // font/colour bits per token (Other/bold/fg5/bg2 and String/underline/
      // fg6/bg3).
      final List<int> line4 = results[3].tokens;
      expect(line4, hasLength(4));
      expect(line4[0], 0);
      expect(line4[2], 4);
      expect(EncodedTokenAttributes.getLanguageId(line4[1]), encodedId);
      expect(EncodedTokenAttributes.getLanguageId(line4[3]), encodedId);
      expect(
        EncodedTokenAttributes.getTokenType(line4[1]),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getFontStyle(line4[1]), FontStyle.bold);
      expect(EncodedTokenAttributes.getForeground(line4[1]), 5);
      expect(EncodedTokenAttributes.getBackground(line4[1]), 2);
      expect(
        EncodedTokenAttributes.getTokenType(line4[3]),
        StandardTokenType.string,
      );
      expect(
        EncodedTokenAttributes.getFontStyle(line4[3]),
        FontStyle.underline,
      );
      expect(EncodedTokenAttributes.getForeground(line4[3]), 6);
      expect(EncodedTokenAttributes.getBackground(line4[3]), 3);
      // The empty fifth line returns empty tokens and keeps the state.
      expect(results[4].tokens, isEmpty);
      expect(results[4].endState, same(results[3].endState));

      // Provider saw each line with the state at its start: line 2 received
      // line 1's endState instance, line 3 line 2's, etc.
      expect(provider.encodedLines, lines);
      expect(provider.receivedStates[0], same(initial));
      expect(provider.receivedStates[1], same(results[0].endState));
      expect(provider.receivedStates[2], same(results[1].endState));
      expect(provider.receivedStates[3], same(results[2].endState));
      expect(provider.receivedStates[4], same(results[3].endState));
      expect((results[0].endState as _WaveState).inComment, isTrue);
      expect((results[2].endState as _WaveState).inComment, isFalse);
      expect((results[3].endState as _WaveState).inComment, isFalse);

      // Raw adapter accessor: same start-offset stream, no end-offset
      // conversion (start 4 on a 3-char line is passed through unchanged).
      final EncodedTokenizationResult raw = support.tokenizeEncoded(
        'abc',
        initial,
      );
      expect(raw.tokens, hasLength(4));
      expect(raw.tokens[2], 4);
      expect(raw.fontInfo, isEmpty);

      registration.dispose();
      expect(monaco.hasTokenizer('wave137'), isFalse);
      expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
      expect(
        monaco.tokenizers.tokenizeEncodedLine('x', languageId: 'wave137'),
        isNull,
      );
    });

    test('an encoded-only provider: Monaco.tokenize/tokenizeResult throw '
        'UnsupportedError("Not supported!") like upstream '
        'monaco.editor.tokenize; colorize/colorizeModelLine consume the '
        'encoded metadata (upstream Colorizer._actualColorize) while the '
        'encoded accessor and safe classic fallbacks still work', () {
      _registerLanguage(monaco, 'wave137');
      final _EncodedProvider provider = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137',
      );
      monaco.languages.setTokensProvider('wave137', provider);

      expect(
        () => monaco.tokenize('let x', languageId: 'wave137'),
        throwsA(
          isA<UnsupportedError>().having(
            (UnsupportedError e) => e.message,
            'message',
            'Not supported!',
          ),
        ),
      );
      expect(
        () => monaco.tokenizeResult('let x', languageId: 'wave137'),
        throwsUnsupportedError,
      );
      // The provider is still the registered tokenizer, and its classic
      // `tokenize` was attempted (without a classic implementation) only by
      // the two classic tokenize calls above.
      expect(monaco.hasTokenizer('wave137'), isTrue);
      expect(monaco.tokenizers.encodedSupportFor('wave137'), isNotNull);
      expect(provider.classicLines, <String>['let x', 'let x']);

      // Colorize is upstream `Colorizer._actualColorize`: it calls
      // `tokenizeEncoded`, converts the start-offset pairs with
      // `LineTokens.convertToEndOffset` and renders the metadata class names
      // (TokenMetadata.getClassNameFromMetadata): `mtk<foreground>` plus
      // `mtki`/`mtkb`/`mtku`/`mtks`. 'let x' has [Other, bold, fg 5] at 0 and
      // [String, underline, fg 6] at 4, so ends 4 and 5.
      expect(
        monaco.colorize('let x', languageId: 'wave137'),
        '<span class="mtk5 mtkb">let </span>'
        '<span class="mtk6 mtku">x</span>',
      );
      // Colorize never calls the classic `tokenize`; encoded state carries
      // from line to line: line 1 '/*' leaves the provider in-comment, so
      // line 2 is one comment token (italic, fg 9) spanning the whole line.
      expect(
        monaco.colorize('/*\nlet x', languageId: 'wave137'),
        '<span class="mtk9 mtki">&#47;*</span>\n'
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(provider.classicLines, <String>['let x', 'let x']);
      expect(provider.encodedLines, <String>['let x', '/*', 'let x']);

      // colorizeModelLine on an encoded-only provider: upstream's model path
      // (`safeTokenize` + encoded LineTokens) carries state from line 1
      // through the safe encoded seam and renders only the requested line.
      final MonacoModel model = monaco.createModel(
        id: 'encode-state-wave137.txt',
        text: '/*\nlet x',
        languageId: 'wave137',
      );
      expect(
        monaco.colorizeModelLine(model, 1),
        '<span class="mtk9 mtki">&#47;*</span>',
      );
      expect(
        monaco.colorizeModelLine(model, 2),
        '<span class="mtk9 mtki">let x</span>',
      );
      expect(provider.classicLines, <String>['let x', 'let x']);
      model.dispose();

      // safe classic paths: nullTokenize fallback, state kept.
      final TokenizedDocument safeDocument = monaco.tokenizers.safeTokenize(
        'let x',
        languageId: 'wave137',
      );
      expect(safeDocument.lines, hasLength(1));
      expect(safeDocument.lines.single.tokens, <TokenizedToken>[
        nullTokenizeToken(5),
      ]);
      expect(safeDocument.lines.single.tokens.single.type, 'text');
      expect(safeDocument.lines.single.endState, const _WaveState(false));

      const _WaveState inComment = _WaveState(true);
      final TokenizationLineResult safeLine = monaco.tokenizers
          .safeTokenizeLine('let x', languageId: 'wave137', state: inComment);
      expect(safeLine.tokens, hasLength(1));
      expect(safeLine.tokens.single.endIndex, 5);
      expect(safeLine.endState, same(inComment));

      // The encoded path is unaffected by the classic throw.
      final EncodedTokenizationResult? encoded = monaco.tokenizers
          .tokenizeEncodedLine(
            'let x',
            languageId: 'wave137',
            state: inComment,
            encodedLanguageId: monaco.languages.getEncodedLanguageId('wave137'),
          );
      expect(encoded, isNotNull);
      // The provider saw the in-comment state, so it emits the single
      // comment token (tokenType comment, italic, fg 9, bg 3, balanced).
      expect(encoded!.tokens, hasLength(2));
      expect(encoded.tokens.first, 0);
      expect(
        EncodedTokenAttributes.getTokenType(encoded.tokens[1]),
        StandardTokenType.comment,
      );
      expect(
        EncodedTokenAttributes.getFontStyle(encoded.tokens[1]),
        FontStyle.italic,
      );
      // The provider returns a fresh `_WaveState(true)` (value-equal to the
      // incoming state; the encoded adapter does not reuse the instance).
      expect(encoded.endState, const _WaveState(true));
    });

    test('unknown language throws StateError with the upstream message for '
        'an encoded provider too and registers nothing', () {
      final _EncodedProvider provider = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137-unknown',
      );
      expect(
        () => monaco.languages.setTokensProvider('wave137-unknown', provider),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'Cannot set tokens provider for unknown language '
                'wave137-unknown',
          ),
        ),
      );
      expect(monaco.hasTokenizer('wave137-unknown'), isFalse);
      expect(monaco.tokenizers.encodedSupportFor('wave137-unknown'), isNull);
      expect(provider.initialCalls, 0);
      expect(provider.encodedLines, isEmpty);

      // A dynamic language registration makes the id valid.
      final MonacoSubscription contribution = _registerLanguage(
        monaco,
        'wave137-unknown',
      );
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave137-unknown', provider);
      expect(
        monaco.tokenizers.encodedSupportFor('wave137-unknown'),
        isA<EncodedTokensProviderTokenizationSupport>(),
      );
      contribution.dispose();
      // Metadata and tokenizer registries are independent, like upstream.
      expect(monaco.hasTokenizer('wave137-unknown'), isTrue);
      registration.dispose();
    });

    test('an encoded provider with the optional classic tokenize override: '
        'Monaco.tokenize adapts classic scopes with the language postfix '
        '(builtin typescript -> ts) while the encoded accessor keeps the '
        'provider metadata', () {
      final _EncodedProvider provider = _EncodedProvider(
        monaco: monaco,
        languageId: 'typescript',
        postfix: 'ts',
        classic: true,
      );
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('typescript', provider);

      final MonacoTokenizationResult result = monaco.tokenizeResult(
        '/*\nabc\n*/\nlet x',
        languageId: 'typescript',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.usedFallback, isFalse);
      expect(
        _summary(result.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('/*', 0, 2, 'comment.block', 'comment.block.ts', 'ts', false),
          ('abc', 3, 6, 'comment.block', 'comment.block.ts', 'ts', false),
          ('*/', 7, 9, 'comment.block', 'comment.block.ts', 'ts', false),
          ('let ', 10, 14, 'keyword', 'keyword.ts', 'ts', false),
          ('x', 14, 15, 'string', 'string.ts', 'ts', false),
        ],
      );
      expect(provider.classicLines, <String>['/*', 'abc', '*/', 'let x']);

      // Encoded path on the same provider: builtin typescript encodes to 5;
      // the metadata language slot is the provider's (it reads the facade's
      // codec), and the font/colour bits survive unchanged.
      expect(monaco.languages.getEncodedLanguageId('typescript'), 5);
      final EncodedTokenizationResult encoded = monaco.tokenizers
          .tokenizeEncodedLine(
            'let x',
            languageId: 'typescript',
            encodedLanguageId: 5,
          )!;
      expect(encoded.tokens, hasLength(4));
      expect(EncodedTokenAttributes.getLanguageId(encoded.tokens[1]), 5);
      expect(
        EncodedTokenAttributes.getFontStyle(encoded.tokens[1]),
        FontStyle.bold,
      );
      expect(
        EncodedTokenAttributes.getTokenType(encoded.tokens[3]),
        StandardTokenType.string,
      );
      expect(EncodedTokenAttributes.getLanguageId(encoded.tokens[3]), 5);
      // The classic override did not run for the encoded call.
      expect(provider.classicLines, hasLength(4));
      expect(provider.encodedLines, <String>['let x']);

      // `monaco.tokenizers.supportFor` / `encodedSupportFor` both point at
      // the encoded adapter; its tokenPostfix keeps the replaced builtin's.
      final TokenizationSupport support = monaco.tokenizers.supportFor(
        'typescript',
      )!;
      expect(support, isA<EncodedTokensProviderTokenizationSupport>());
      expect(support.tokenPostfix, 'ts');
      expect(monaco.tokenizers.encodedSupportFor('typescript'), same(support));

      registration.dispose();
      expect(monaco.tokenizers.encodedSupportFor('typescript'), isNull);
    });

    test(
      'replace semantics and disposal for encoded providers: a later '
      'provider wins, disposing a superseded registration is a no-op, the '
      'current registration removes the support and fires the change event',
      () {
        _registerLanguage(monaco, 'wave137');
        final _EncodedProvider first = _EncodedProvider(
          monaco: monaco,
          languageId: 'wave137',
        );
        final _EncodedProvider second = _EncodedProvider(
          monaco: monaco,
          languageId: 'wave137',
        );
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        monaco.tokenizers.addChangeListener(events.add);

        final MonacoSubscription firstRegistration = monaco.languages
            .setTokensProvider('wave137', first);
        final EncodedTokenizationSupport afterFirst = monaco.tokenizers
            .encodedSupportFor('wave137')!;
        expect(
          (afterFirst as EncodedTokensProviderTokenizationSupport).provider,
          same(first),
        );

        final MonacoSubscription secondRegistration = monaco.languages
            .setTokensProvider('wave137', second);
        final EncodedTokenizationSupport afterSecond = monaco.tokenizers
            .encodedSupportFor('wave137')!;
        expect(
          (afterSecond as EncodedTokensProviderTokenizationSupport).provider,
          same(second),
        );

        // Superseded registration disposal does not remove the new support.
        firstRegistration.dispose();
        expect(
          monaco.tokenizers.encodedSupportFor('wave137'),
          same(afterSecond),
        );
        expect(
          monaco.tokenizers.tokenizeEncodedLine(
            'let x',
            languageId: 'wave137',
            encodedLanguageId: monaco.languages.getEncodedLanguageId('wave137'),
          ),
          isNotNull,
        );
        expect(second.encodedLines, <String>['let x']);
        expect(first.encodedLines, isEmpty);

        final int eventsBeforeDispose = events.length;
        secondRegistration.dispose();
        secondRegistration.dispose();
        expect(monaco.hasTokenizer('wave137'), isFalse);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(
          monaco.tokenizers.tokenizeEncodedLine('x', languageId: 'wave137'),
          isNull,
        );
        expect(events.length, eventsBeforeDispose + 1);
        expect(events.last.changedLanguages, <String>['wave137']);
        expect(events.last.changedColorMap, isFalse);

        monaco.tokenizers.removeChangeListener(events.add);
      },
    );

    test('a classic manual provider stays the classic adapter and is also '
        'wrapped for the encoded stream (`_toBinaryTokens`); classic tokenize '
        'stays typed and colorize uses the encoded wrapper (mtk<fg>)', () {
      _registerLanguage(monaco, 'wave137-classic');
      final _ClassicProvider provider = _ClassicProvider(
        'keyword.wave137-classic',
      );
      monaco.languages.setTokensProvider('wave137-classic', provider);

      final TokenizationSupport support = monaco.tokenizers.supportFor(
        'wave137-classic',
      )!;
      expect(support, isA<TokensProviderTokenizationSupport>());
      expect(support, isNot(isA<EncodedTokenizationSupport>()));

      // Wave140: `encodedSupportFor` wraps the classic adapter in
      // `ClassicEncodedTokenizationSupport` (upstream
      // `TokenizationSupportAdapter` implements `tokenizeEncoded` as well);
      // the wrapper is cached and points at the registered classic support.
      final EncodedTokenizationSupport encodedSupport = monaco.tokenizers
          .encodedSupportFor('wave137-classic')!;
      expect(encodedSupport, isA<ClassicEncodedTokenizationSupport>());
      expect(
        (encodedSupport as ClassicEncodedTokenizationSupport).classicSupport,
        same(support),
      );
      expect(
        monaco.tokenizers.encodedSupportFor('wave137-classic'),
        same(encodedSupport),
      );

      final int encodedId = monaco.languages.getEncodedLanguageId(
        'wave137-classic',
      );
      // `_toBinaryTokens` matches the scope through the vs theme's
      // `TokenTheme`: `keyword.wave137-classic` matches the `keyword` rule by
      // dot prefix (foreground #0000FF), the background is the default
      // (ColorId 2), font style none, token type Other (no
      // comment/string/regex word in the scope), language slot = encoded id,
      // and the balanced-brackets bit is ORed in.
      final List<String?> colorMap = monaco.tokenizers.getColorMap()!;
      final int keywordForeground = colorMap.indexOf('#0000FF');
      expect(keywordForeground, greaterThan(0));
      final int metadata = EncodedTokenAttributes.set(
        0,
        languageId: encodedId,
        tokenType: OptionalStandardTokenType.other,
        fontStyle: FontStyle.none,
        foreground: keywordForeground,
        background: ColorId.defaultBackground,
        containsBalancedBrackets_: true,
      );
      expect(
        EncodedTokenAttributes.containsBalancedBrackets(metadata),
        isTrue,
      );

      // `tokenizeEncodedLine` is the raw adapter path: start-offset pairs.
      final EncodedTokenizationResult encoded = monaco.tokenizers
          .tokenizeEncodedLine(
            'let x',
            languageId: 'wave137-classic',
            encodedLanguageId: encodedId,
          )!;
      expect(encoded.tokens, <int>[0, metadata]);
      expect(provider.calls, 1);

      // `safeTokenizeEncodedLine` runs `LineTokens.convertToEndOffset`: the
      // `[0, meta]` pair is extended to the 5-char line end, and the classic
      // adapter reuses the provider's state (not the null-tokenization
      // fallback).
      final EncodedTokenizationResult safe = monaco.tokenizers
          .safeTokenizeEncodedLine(
            'let x',
            languageId: 'wave137-classic',
            encodedLanguageId: encodedId,
          );
      expect(safe.tokens, <int>[5, metadata]);
      expect(safe.endState, const _WaveState(false));
      expect(provider.calls, 2);

      expect(
        _summary(monaco.tokenize('let x', languageId: 'wave137-classic')),
        <(String, int, int, String, String?, String?, bool)>[
          (
            'let x',
            0,
            5,
            'keyword',
            'keyword.wave137-classic',
            'wave137-classic',
            false,
          ),
        ],
      );
      expect(provider.calls, 3);
      // Wave141: classic colorize goes through the same encoded wrapper
      // (`_toBinaryTokens` with the `vs` theme). The provider's
      // `keyword.wave137-classic` scope matches the keyword rule (`#0000FF`,
      // `ColorId` 6), so the whole-line keyword token renders as `mtk6`.
      expect(
        monaco.colorize('let x', languageId: 'wave137-classic'),
        '<span class="mtk6">let x</span>',
      );
      expect(provider.calls, 4);
    });

    test('provider errors: tokenizeEncodedLine propagates a throw; '
        'safeTokenizeEncodedLine falls back to nullTokenizeEncoded with the '
        'encoded language id and keeps the incoming state; a throwing '
        'getInitialState is treated as an absent tokenizer', () {
      _registerLanguage(monaco, 'wave137');
      final _EncodedProvider throwing = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137',
        throwOnTokenize: true,
      );
      final MonacoSubscription throwingReg = monaco.languages.setTokensProvider(
        'wave137',
        throwing,
      );
      const _WaveState state = _WaveState(true);
      final int encodedId = monaco.languages.getEncodedLanguageId('wave137');

      expect(
        () => monaco.tokenizers.tokenizeEncodedLine(
          'let x',
          languageId: 'wave137',
          state: state,
          encodedLanguageId: encodedId,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'tokenize boom',
          ),
        ),
      );
      final EncodedTokenizationResult safe = monaco.tokenizers
          .safeTokenizeEncodedLine(
            'let x',
            languageId: 'wave137',
            state: state,
            encodedLanguageId: encodedId,
          );
      expect(safe.tokens, <int>[5, nullTokenizeEncodedMetadata(encodedId)]);
      expect(EncodedTokenAttributes.getLanguageId(safe.tokens[1]), encodedId);
      expect(
        EncodedTokenAttributes.getTokenType(safe.tokens[1]),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getForeground(safe.tokens[1]), 1);
      expect(EncodedTokenAttributes.getBackground(safe.tokens[1]), 2);
      // The safe seam converts the `[0, metadata]` null fallback to the
      // end-offset layout: `[5, metadata]` for the 5-char line.
      expect(safe.tokens, hasLength(2));
      expect(safe.fontInfo, isEmpty);
      expect(safe.endState, same(state));
      throwingReg.dispose();

      // A throwing `getInitialState`: safe path treats the tokenizer as
      // absent (NullTokenizeState); the non-safe path propagates.
      final _EncodedProvider badInitial = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137',
        throwOnInitialState: true,
      );
      monaco.languages.setTokensProvider('wave137', badInitial);
      expect(
        () => monaco.tokenizers.tokenizeEncodedLine(
          'let x',
          languageId: 'wave137',
          encodedLanguageId: encodedId,
        ),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'initial boom',
          ),
        ),
      );
      final EncodedTokenizationResult safeInitial = monaco.tokenizers
          .safeTokenizeEncodedLine(
            'let x',
            languageId: 'wave137',
            encodedLanguageId: encodedId,
          );
      expect(safeInitial.tokens, <int>[
        5,
        nullTokenizeEncodedMetadata(encodedId),
      ]);
      expect(safeInitial.endState, isA<NullTokenizeState>());
      // The safe classic path falls back the same way (one `text` token).
      final TokenizationLineResult safeClassic = monaco.tokenizers
          .safeTokenizeLine('let x', languageId: 'wave137');
      expect(safeClassic.tokens, <TokenizedToken>[nullTokenizeToken(5)]);
      expect(safeClassic.endState, isA<NullTokenizeState>());
    });

    test('line limit through the facade: monaco.maxTokenizationLineLength '
        'applies to tokenizeEncodedLine/safeTokenizeEncodedLine with '
        'nullTokenizeEncoded(encodedLanguageId, state); raw adapter ignores '
        'it', () {
      _registerLanguage(monaco, 'wave137');
      final _EncodedProvider provider = _EncodedProvider(
        monaco: monaco,
        languageId: 'wave137',
      );
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave137', provider);
      final EncodedTokensProviderTokenizationSupport support =
          monaco.tokenizers.encodedSupportFor('wave137')!
              as EncodedTokensProviderTokenizationSupport;
      final int encodedId = monaco.languages.getEncodedLanguageId('wave137');
      const _WaveState state = _WaveState(false);

      monaco.maxTokenizationLineLength = 4;
      expect(monaco.tokenizers.maxTokenizationLineLength, 4);

      // length == limit: skipped, provider not called, incoming state kept.
      final EncodedTokenizationResult skipped = monaco.tokenizers
          .tokenizeEncodedLine(
            'abcd',
            languageId: 'wave137',
            state: state,
            encodedLanguageId: encodedId,
          )!;
      expect(provider.encodedLines, isEmpty);
      expect(skipped.tokens, <int>[0, nullTokenizeEncodedMetadata(encodedId)]);
      expect(skipped.endState, same(state));
      expect(skipped.fontInfo, isEmpty);

      // length < limit: tokenized by the provider.
      final EncodedTokenizationResult tokenized = monaco.tokenizers
          .tokenizeEncodedLine(
            'abc',
            languageId: 'wave137',
            state: state,
            encodedLanguageId: encodedId,
          )!;
      expect(provider.encodedLines, <String>['abc']);
      // The normal branch emits two `[start, metadata]` pairs (starts 0 and
      // 4; the encoded path never clamps or extends them).
      expect(tokenized.tokens, hasLength(4));
      expect(tokenized.tokens.first, 0);
      expect(tokenized.tokens[2], 4);
      expect(tokenized.endState, same(state));

      // safe variant: over-long -> null fallback with the encoded id.
      final EncodedTokenizationResult safeSkipped = monaco.tokenizers
          .safeTokenizeEncodedLine(
            'abcd',
            languageId: 'wave137',
            state: state,
            encodedLanguageId: encodedId,
          );
      expect(safeSkipped.tokens, <int>[
        4,
        nullTokenizeEncodedMetadata(encodedId),
      ]);
      expect(safeSkipped.endState, same(state));
      expect(provider.encodedLines, <String>['abc']);

      // Raw adapter is not wrapped in TokenizationSupportWithLineLimit.
      final EncodedTokenizationResult raw = support.tokenizeEncoded(
        'abcd',
        state,
      );
      expect(provider.encodedLines, <String>['abc', 'abcd']);
      expect(raw.tokens, hasLength(4));
      expect(raw.tokens.first, 0);
      expect(raw.tokens[2], 4);

      registration.dispose();
    });
  });

  group(
    'monaco.languages.registerTokensProviderFactory (encoded providers)',
    () {
      test('a synchronous factory returning an encoded provider is lazy and '
          'memoized; after getOrCreate the encoded adapter is registered and '
          'the encoded path works', () async {
        _registerLanguage(monaco, 'wave137');
        int factoryCalls = 0;
        final _EncodedProvider provider = _EncodedProvider(
          monaco: monaco,
          languageId: 'wave137',
        );
        final MonacoSubscription registration = monaco.languages
            .registerTokensProviderFactory('wave137', () {
              factoryCalls++;
              return provider;
            });

        // Lazy: not invoked at registration; nothing registered yet.
        expect(factoryCalls, 0);
        expect(monaco.tokenizers.isResolved('wave137'), isFalse);
        expect(monaco.hasTokenizer('wave137'), isFalse);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(provider.initialCalls, 0);

        // Before resolution an encoded call returns null; no throw.
        expect(
          monaco.tokenizers.tokenizeEncodedLine('let x', languageId: 'wave137'),
          isNull,
        );

        final TokenizationSupport? resolved = await monaco.tokenizers
            .getOrCreate('wave137');
        expect(factoryCalls, 1);
        expect(resolved, isA<EncodedTokensProviderTokenizationSupport>());
        expect(monaco.tokenizers.isResolved('wave137'), isTrue);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), same(resolved));
        expect(monaco.hasTokenizer('wave137'), isTrue);
        expect(provider.initialCalls, 0); // support creation does not call it

        // Memoized: a second request does not re-invoke the factory.
        expect(await monaco.tokenizers.getOrCreate('wave137'), same(resolved));
        expect(factoryCalls, 1);

        final int encodedId = monaco.languages.getEncodedLanguageId('wave137');
        final EncodedTokenizationResult encoded = monaco.tokenizers
            .tokenizeEncodedLine(
              'let x',
              languageId: 'wave137',
              encodedLanguageId: encodedId,
            )!;
        expect(encoded.tokens, hasLength(4));
        expect(
          EncodedTokenAttributes.getLanguageId(encoded.tokens[1]),
          encodedId,
        );
        expect(
          EncodedTokenAttributes.getFontStyle(encoded.tokens[1]),
          FontStyle.bold,
        );
        expect(provider.encodedLines, <String>['let x']);

        // Classic path still throws for an encoded-only provider.
        expect(
          () => monaco.tokenize('let x', languageId: 'wave137'),
          throwsUnsupportedError,
        );

        registration.dispose();
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(monaco.hasTokenizer('wave137'), isFalse);
        expect(monaco.tokenizers.isResolved('wave137'), isTrue);
      });

      test(
        'an asynchronous factory returning Future<MonacoEncodedTokensProvider> '
        'resolves to the encoded adapter; while pending the encoded seam is '
        'null and the safe fallback is nullTokenizeEncoded',
        () async {
          _registerLanguage(monaco, 'wave137-async');
          final Completer<MonacoEncodedTokensProvider> completer =
              Completer<MonacoEncodedTokensProvider>();
          final _EncodedProvider provider = _EncodedProvider(
            monaco: monaco,
            languageId: 'wave137-async',
          );
          final int encodedId = monaco.languages.getEncodedLanguageId(
            'wave137-async',
          );
          int factoryCalls = 0;
          monaco.languages.registerTokensProviderFactory('wave137-async', () {
            factoryCalls++;
            return completer.future;
          });

          expect(monaco.tokenizers.isResolved('wave137-async'), isFalse);
          expect(factoryCalls, 0);
          expect(
            monaco.tokenizers.tokenizeEncodedLine(
              'let x',
              languageId: 'wave137-async',
            ),
            isNull,
          );
          final EncodedTokenizationResult pendingSafe = monaco.tokenizers
              .safeTokenizeEncodedLine(
                'let x',
                languageId: 'wave137-async',
                encodedLanguageId: encodedId,
              );
          expect(pendingSafe.tokens, <int>[
            5,
            nullTokenizeEncodedMetadata(encodedId),
          ]);
          expect(pendingSafe.endState, isA<NullTokenizeState>());

          final Future<TokenizationSupport?> pending = monaco.tokenizers
              .getOrCreate('wave137-async');
          expect(factoryCalls, 1);
          expect(monaco.tokenizers.isResolved('wave137-async'), isFalse);

          completer.complete(provider);
          final TokenizationSupport? resolved = await pending;
          expect(resolved, isA<EncodedTokensProviderTokenizationSupport>());
          expect(monaco.tokenizers.isResolved('wave137-async'), isTrue);
          expect(
            monaco.tokenizers.encodedSupportFor('wave137-async'),
            same(resolved),
          );
          expect(factoryCalls, 1);

          final EncodedTokenizationResult encoded = monaco.tokenizers
              .tokenizeEncodedLine(
                'let x',
                languageId: 'wave137-async',
                encodedLanguageId: encodedId,
              )!;
          expect(encoded.tokens, hasLength(4));
          expect(provider.encodedLines, <String>['let x']);
        },
      );

      test(
        'a factory resolving to null leaves no encoded support: resolved '
        'once, not retried, encoded seam returns null / safe fallback',
        () async {
          _registerLanguage(monaco, 'wave137-null');
          int factoryCalls = 0;
          monaco.languages.registerTokensProviderFactory('wave137-null', () {
            factoryCalls++;
            return null;
          });
          final int encodedId = monaco.languages.getEncodedLanguageId(
            'wave137-null',
          );

          expect(await monaco.tokenizers.getOrCreate('wave137-null'), isNull);
          expect(monaco.tokenizers.isResolved('wave137-null'), isTrue);
          expect(factoryCalls, 1);
          expect(monaco.tokenizers.encodedSupportFor('wave137-null'), isNull);
          expect(monaco.hasTokenizer('wave137-null'), isFalse);
          // Not retried on the next request.
          expect(await monaco.tokenizers.getOrCreate('wave137-null'), isNull);
          expect(factoryCalls, 1);

          expect(
            monaco.tokenizers.tokenizeEncodedLine(
              'let x',
              languageId: 'wave137-null',
            ),
            isNull,
          );
          final EncodedTokenizationResult fallback = monaco.tokenizers
              .safeTokenizeEncodedLine(
                'let x',
                languageId: 'wave137-null',
                encodedLanguageId: encodedId,
              );
          expect(fallback.tokens, <int>[
            5,
            nullTokenizeEncodedMetadata(encodedId),
          ]);
          expect(fallback.endState, isA<NullTokenizeState>());
        },
      );

      test(
        'a factory resolving to a classic provider still uses the classic '
        'adapter, and after resolution the encoded wrapper exposes '
        '`_toBinaryTokens` for it',
        () async {
          _registerLanguage(monaco, 'wave137-classic');
          final _ClassicProvider provider = _ClassicProvider(
            'keyword.wave137-classic',
          );
          monaco.languages.registerTokensProviderFactory(
            'wave137-classic',
            () => provider,
          );
          final TokenizationSupport? resolved = await monaco.tokenizers
              .getOrCreate('wave137-classic');
          expect(resolved, isA<TokensProviderTokenizationSupport>());
          expect(resolved, isNot(isA<EncodedTokenizationSupport>()));

          // Once resolved, the classic support has the cached encoded wrapper
          // (the theme was installed by the Monaco facade at construction).
          final EncodedTokenizationSupport? encodedSupport = monaco.tokenizers
              .encodedSupportFor('wave137-classic');
          expect(encodedSupport, isA<ClassicEncodedTokenizationSupport>());
          expect(
            (encodedSupport! as ClassicEncodedTokenizationSupport)
                .classicSupport,
            same(resolved),
          );

          // Raw `tokenizeEncodedLine` path: start-offset pairs, metadata from
          // the vs `keyword` rule (foreground #0000FF) + the facade-encoded
          // language id + balanced brackets.
          final int encodedId = monaco.languages.getEncodedLanguageId(
            'wave137-classic',
          );
          final List<String?> colorMap = monaco.tokenizers.getColorMap()!;
          final int keywordForeground = colorMap.indexOf('#0000FF');
          expect(keywordForeground, greaterThan(0));
          final int metadata = EncodedTokenAttributes.set(
            0,
            languageId: encodedId,
            tokenType: OptionalStandardTokenType.other,
            fontStyle: FontStyle.none,
            foreground: keywordForeground,
            background: ColorId.defaultBackground,
            containsBalancedBrackets_: true,
          );
          final EncodedTokenizationResult? encoded = monaco.tokenizers
              .tokenizeEncodedLine(
                'let x',
                languageId: 'wave137-classic',
              );
          expect(encoded, isNotNull);
          expect(encoded!.tokens, <int>[0, metadata]);

          // Classic tokenize still uses the classic adapter/typed stream.
          expect(
            _summary(monaco.tokenize('let x', languageId: 'wave137-classic')),
            <(String, int, int, String, String?, String?, bool)>[
              (
                'let x',
                0,
                5,
                'keyword',
                'keyword.wave137-classic',
                'wave137-classic',
                false,
              ),
            ],
          );
          expect(provider.calls, 2);
        },
      );

      test('setTokensProvider accepts a Future<MonacoEncodedTokensProvider> '
          'thenable (routed through the lazy factory path); it registers the '
          'encoded adapter once resolved', () async {
        _registerLanguage(monaco, 'wave137');
        final Completer<MonacoEncodedTokensProvider> completer =
            Completer<MonacoEncodedTokensProvider>();
        final _EncodedProvider provider = _EncodedProvider(
          monaco: monaco,
          languageId: 'wave137',
        );
        final int encodedId = monaco.languages.getEncodedLanguageId('wave137');

        final MonacoSubscription registration = monaco.languages
            .setTokensProvider('wave137', completer.future);
        // Thenable -> factory: lazy, nothing registered yet.
        expect(monaco.tokenizers.isResolved('wave137'), isFalse);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(
          monaco.tokenizers.tokenizeEncodedLine(
            'let x',
            languageId: 'wave137',
            encodedLanguageId: encodedId,
          ),
          isNull,
        );

        completer.complete(provider);
        final TokenizationSupport? resolved = await monaco.tokenizers
            .getOrCreate('wave137');
        expect(resolved, isA<EncodedTokensProviderTokenizationSupport>());
        expect(monaco.tokenizers.isResolved('wave137'), isTrue);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), same(resolved));
        expect(provider.encodedLines, isEmpty); // resolution does not tokenize

        final EncodedTokenizationResult encoded = monaco.tokenizers
            .tokenizeEncodedLine(
              'let x',
              languageId: 'wave137',
              encodedLanguageId: encodedId,
            )!;
        expect(encoded.tokens, hasLength(4));
        expect(provider.encodedLines, <String>['let x']);

        registration.dispose();
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(monaco.hasTokenizer('wave137'), isFalse);
      });

      test('disposing a pending encoded factory subscription drops the support '
          'it later resolves; a throwing encoded factory memoizes the failure '
          'and never registers', () async {
        _registerLanguage(monaco, 'wave137');
        final Completer<MonacoEncodedTokensProvider> completer =
            Completer<MonacoEncodedTokensProvider>();
        final _EncodedProvider provider = _EncodedProvider(
          monaco: monaco,
          languageId: 'wave137',
        );
        final MonacoSubscription registration = monaco.languages
            .registerTokensProviderFactory('wave137', () => completer.future);

        final Future<TokenizationSupport?> pending = monaco.tokenizers
            .getOrCreate('wave137');
        registration.dispose();
        completer.complete(provider);
        expect(await pending, isNull);
        expect(monaco.tokenizers.encodedSupportFor('wave137'), isNull);
        expect(monaco.hasTokenizer('wave137'), isFalse);
        expect(monaco.tokenizers.isResolved('wave137'), isTrue);

        _registerLanguage(monaco, 'wave137-broken');
        monaco.languages.registerTokensProviderFactory(
          'wave137-broken',
          () => throw StateError('factory boom'),
        );
        await expectLater(
          monaco.tokenizers.getOrCreate('wave137-broken'),
          throwsA(
            isA<StateError>().having(
              (StateError e) => e.message,
              'message',
              'factory boom',
            ),
          ),
        );
        expect(monaco.tokenizers.isResolved('wave137-broken'), isFalse);
        expect(monaco.tokenizers.encodedSupportFor('wave137-broken'), isNull);
        expect(monaco.hasTokenizer('wave137-broken'), isFalse);
        // Second await rethrows the memoized failure, factory not retried.
        await expectLater(
          monaco.tokenizers.getOrCreate('wave137-broken'),
          throwsStateError,
        );
      });
    },
  );
}
