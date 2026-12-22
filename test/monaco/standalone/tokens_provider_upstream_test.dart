// Upstream-derived tests for the wave128 MON-CORE-01 gap:
// `monaco.languages.setTokensProvider` /
// `monaco.languages.registerTokensProviderFactory` manual token-provider
// adapters (and the explicit `setMonarchTokensProvider` UnsupportedError stub).
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:283-295`
//       `IToken { startIndex, scopes }`, `ILineTokens { tokens, endState }`;
//       `:322-341` `TokensProviderFactory`, `TokensProvider`,
//       `EncodedTokensProvider`.
//   * `:149-280` `TokenizationSupportAdapter`:
//       `_toClassicTokens` forces the first token to index 0 and later starts
//       to be non-decreasing; a token's raw `scopes` is upstream `Token.type`
//       and `language` is the adapter's language id; a token ends where the
//       next one starts (`LineTokens.convertToEndOffset`); `endState.equals(
//       state)` reuses the incoming state; `dispose` is a NOOP.
//   * `:390-406` `createTokenizationSupportAdapter` chooses the manual
//       adapter for a `TokensProvider` and the encoded adapter for an
//       `EncodedTokensProvider`.
//   * `:408-421` `registerTokensProviderFactory(languageId, factory)` wraps
//       the factory in `LazyTokenizationSupport`, awaits `factory.create()`,
//       resolves null to "no support", adapts a tokens provider, and
//       registers the resolved support through
//       `TokenizationRegistry.registerFactory`; no language-registration
//       check. The factory may also resolve to a Monarch language definition
//       (the Monarch branch is NOT ported).
//   * `:434-438` `setTokensProvider(languageId, providerOrThenable)` throws
//       `Error("Cannot set tokens provider for unknown language <id>")` when
//       `!languageService.isRegisteredLanguageId(languageId)`; a thenable is
//       routed to `registerTokensProviderFactory({ create: () => provider })`;
//       a direct provider goes to `TokenizationRegistry.register(languageId,
//       createTokenizationSupportAdapter(...))`.
//   * `:446-456` `setMonarchTokensProvider` (NOT ported: no Monarch
//       compiler/lexer in the port; the port exposes an explicit
//       UnsupportedError stub and records the gap).
//   * `src/vs/editor/common/tokenizationRegistry.ts:33-88`: `register`
//       replaces by map set and returns a disposable that removes the support
//       only when it is still the current one (`!==` identity), firing
//       `handleChange([languageId])`; `registerFactory` replaces/disposes the
//       previous factory data and returns a disposable that removes its own
//       data; `getOrCreate` returns an existing support first, else awaits a
//       pending factory once and returns the registered support (or null);
//       `isResolved` is false only while a factory is pending.
//   * `src/vs/editor/common/tokenizationRegistry.ts:114-155`
//       `TokenizationSupportFactoryData`: `_create` awaits the lazy support,
//       marks itself resolved, and registers the support only when non-null
//       and not disposed; `dispose` disposes its registration. A disposed
//       pending factory still marks resolved when it finishes but never
//       registers. A null result is final (not retried).
//   * `src/vs/editor/common/languages.ts:2582-2611` `ILazyTokenizationSupport`
//       / `LazyTokenizationSupport`: memoizes the creation promise;
//       `dispose` disposes a resolved support.
//   * `src/vs/editor/common/services/languageService.ts:140-150`
//       `requestRichLanguageFeatures` calls
//       `TokenizationRegistry.getOrCreate(languageId)` (un-awaited) before
//       firing `_onDidRequestRichLanguageFeatures`.
//   * `src/vs/editor/standalone/browser/standaloneEditor.ts:386-397`
//       `monaco.editor.tokenize` calls
//       `TokenizationRegistry.getOrCreate(languageId)` (un-awaited) and then
//       tokenizes synchronously with the current safe support, so the first
//       call while an async factory is pending uses the null fallback.
//   * `src/vs/editor/standalone/test/browser/standaloneLanguages.test.ts:38-208`
//       `TokenizationSupport2Adapter` tests: "tokens always start at index 0",
//       "tokens always start after each other".
//
// Port adaptations pinned here:
//   * The port's token stream is range-based (`MonacoToken` has endIndex);
//       token exclusives ends mirror `LineTokens.convertToEndOffset`. Provider
//       starts are additionally clamped to `[0, line.length]` so the range
//       stream never leaves the line (upstream keeps an out-of-line start
//       as-is).
//   * `MonacoToken.scope` is the raw upstream token type (`scopes`), `type`
//       is the canonical class with the adapter's postfix stripped; `language`
//       is the adapter postfix (`ts`, `json`, or the language id when no
//       support existed) instead of upstream's language id string.
//   * `setTokensProvider` unknown-language failure is a `StateError`
//       (the port's `Error` convention, same as
//       `setLanguageConfiguration`), with upstream's exact message.
//   * `register`'s disposable removes the support and does not restore a
//       previously registered builtin: upstream's registry has no provider
//       stack (`tokenizationRegistry.ts:33-42`). Disposing a superseded
//       registration is a no-op.
//   * The registry-wide `editor.maxTokenizationLineLength` check
//       (`isTokenizationLineTooLong`) applies to manual providers in the
//       port as well (`language/tokenization/line_limit.dart`); upstream's
//       manual adapter is not wrapped in `TokenizationSupportWithLineLimit`
//       and would still be called for an over-long line. Pinned as a port
//       deviation in the line-limit test below.
//   * Wave137 adds `MonacoEncodedTokensProvider` and
//       `EncodedTokensProviderTokenizationSupport`; their acceptance through
//       these same APIs is covered by
//       `encoded_tokens_provider_upstream_test.dart`. Monarch language
//       definitions are still not accepted; `setMonarchTokensProvider`
//       throws UnsupportedError (tested below).
import 'dart:async' show Completer;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model_tokens.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart'
    show MonacoThemes;

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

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

/// Immutable state for providers without cross-line state.
class _FlatState extends TokenizerState {
  const _FlatState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is _FlatState;

  @override
  bool operator ==(Object other) => other is _FlatState;

  @override
  int get hashCode => 0;

  @override
  String toString() => '_FlatState()';
}

/// Immutable block-comment state; already-in-comment is carried across lines.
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

/// Manual provider standing in for upstream's `TokensProvider` examples:
///   * a line starting `/*` or while inside a comment produces one
///     `comment.block.<label>` token from offset 0 and updates the carried
///     state (`/*` and `*/` are on separate lines);
///   * `raw abc` produces an unscoped token (`scopes: ''`) at 0 and a
///     `keyword.<label>` token at 4;
///   * other non-empty lines produce `keyword` (no postfix suffix) at 0 and
///     `string.<label>` at 4;
///   * an empty line produces no tokens at all (upstream empty token list).
class _WaveProvider extends MonacoTokensProvider {
  _WaveProvider({this.label = 'wave128'});

  final String label;
  int initialCalls = 0;
  final List<(String, bool)> calls = <(String, bool)>[];

  @override
  TokenizerState getInitialState() {
    initialCalls++;
    return const _WaveState(false);
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    final _WaveState wave = state as _WaveState;
    calls.add((line, wave.inComment));
    if (wave.inComment || line.startsWith('/*')) {
      final bool stillOpen = !line.contains('*/');
      return MonacoLineTokens(
        tokens: <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 0, scopes: 'comment.block.$label'),
        ],
        endState: _WaveState(stillOpen),
      );
    }
    if (line == 'raw abc') {
      return MonacoLineTokens(
        tokens: <MonacoProviderToken>[
          const MonacoProviderToken(startIndex: 0, scopes: ''),
          MonacoProviderToken(startIndex: 4, scopes: 'keyword.$label'),
        ],
        endState: wave,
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
        const MonacoProviderToken(startIndex: 0, scopes: 'keyword'),
        MonacoProviderToken(startIndex: 4, scopes: 'string.$label'),
      ],
      endState: wave,
    );
  }
}

/// Provider returning a fixed token list (the upstream "bad tokens provider"
/// shape) or a mutable one, for normalization and replacement tests.
class _FixedProvider extends MonacoTokensProvider {
  _FixedProvider(this.tokens);

  List<MonacoProviderToken> tokens;
  final TokenizerState state = const _FlatState();
  int tokenizeCalls = 0;

  @override
  TokenizerState getInitialState() => state;

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    tokenizeCalls++;
    return MonacoLineTokens(tokens: tokens, endState: this.state);
  }
}

/// Whole-line provider: one `<scope>` token from 0 to the line end (for a
/// non-empty line); empty lines produce one zero-length token.
class _WholeLineProvider extends MonacoTokensProvider {
  _WholeLineProvider(this.scope);

  final String scope;
  int calls = 0;
  final List<String> lines = <String>[];

  @override
  TokenizerState getInitialState() => const _FlatState();

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    calls++;
    lines.add(line);
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: scope),
      ],
      endState: state,
    );
  }
}

MonacoSubscription _registerLanguage(Monaco monaco, String id) {
  return monaco.languages.register(MonacoLanguageMetadata(id: id));
}

void main() {
  late Monaco monaco;

  setUp(() {
    monaco = Monaco();
  });

  tearDown(() {
    monaco.setColorMap(null);
    monaco.dispose();
  });

  group('monaco.languages.setTokensProvider (manual provider adapter)', () {
    test('manual provider tokenizes multi-line text with state carry, '
        'types, scopes, language postfix and offsets', () {
      _registerLanguage(monaco, 'wave128');
      final _WaveProvider provider = _WaveProvider();
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave128', provider);

      final MonacoTokenizationResult result = monaco.tokenizeResult(
        '/*\nabc\n*/\nlet abc',
        languageId: 'wave128',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      expect(result.usedFallback, isFalse);
      expect(
        _summary(result.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          // Line 1: `/*` opens the block comment.
          (
            '/*',
            0,
            2,
            'comment.block',
            'comment.block.wave128',
            'wave128',
            false,
          ),
          // Line 2: the state carried inComment=true, so `abc` is a comment.
          (
            'abc',
            3,
            6,
            'comment.block',
            'comment.block.wave128',
            'wave128',
            false,
          ),
          // Line 3: closes the comment; the incoming state is still true.
          (
            '*/',
            7,
            9,
            'comment.block',
            'comment.block.wave128',
            'wave128',
            false,
          ),
          // Line 4: back to code. `keyword` has no postfix suffix: type and
          // scope stay the raw string; `string.wave128` is stripped to the
          // canonical `string` class.
          ('let ', 10, 14, 'keyword', 'keyword', 'wave128', false),
          ('abc', 14, 17, 'string', 'string.wave128', 'wave128', false),
        ],
      );

      // The provider saw each line with the state at its start, proving the
      // state is carried from line to line (and that the empty state went
      // through _WaveState.equals/_WaveState on the way).
      expect(provider.calls, <(String, bool)>[
        ('/*', false),
        ('abc', true),
        ('*/', true),
        ('let abc', false),
      ]);
      // `getInitialState` is called once per document tokenization (upstream
      // `TokenizationSupportAdapter.getInitialState` delegates each time).
      expect(provider.initialCalls, 1);
      monaco.tokenize('let abc', languageId: 'wave128');
      expect(provider.initialCalls, 2);

      // The same tokens come through `Monaco.tokenize` (classic path).
      expect(
        _summary(monaco.tokenize('let abc', languageId: 'wave128')),
        <(String, int, int, String, String?, String?, bool)>[
          ('let ', 0, 4, 'keyword', 'keyword', 'wave128', false),
          ('abc', 4, 7, 'string', 'string.wave128', 'wave128', false),
        ],
      );

      // `monaco.colorize` (wave141: encoded path for classic supports too)
      // runs the provider's scopes through `ClassicEncodedTokenizationSupport`:
      // in `vs` the `keyword` scope is `mtk6` and `string` is `mtk20`
      // (`monaco-editor` 0.57 Node oracle: keyword/string foreground ids).
      expect(
        monaco.colorize('let abc', languageId: 'wave128', allowFallback: false),
        '<span class="mtk6">let </span>'
        '<span class="mtk20">abc</span>',
      );

      registration.dispose();
      expect(monaco.hasTokenizer('wave128'), isFalse);
    });

    test('unscoped provider tokens (scopes "") map to text; an empty token '
        'list yields no tokens for that line (not the null fallback)', () {
      _registerLanguage(monaco, 'wave128');
      final _WaveProvider provider = _WaveProvider();
      monaco.languages.setTokensProvider('wave128', provider);

      final MonacoTokenizationResult result = monaco.tokenizeResult(
        'raw abc\n',
        languageId: 'wave128',
      );
      expect(result.source, MonacoTokenizationSource.languageTokenizer);
      // Line 1: `''` at 0..4 -> unscoped `text` (scope/language null) and
      // `keyword.wave128` at 4..7. Line 2 is empty and the provider returned
      // no tokens, so the document has none for it (upstream's LineTokens
      // count is 0 for that line, not a null-tokenization `text` token).
      expect(
        _summary(result.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('raw ', 0, 4, 'text', null, null, false),
          ('abc', 4, 7, 'keyword', 'keyword.wave128', 'wave128', false),
        ],
      );
      // The provider was still called for the empty line.
      expect(provider.calls.last, ('', false));
    });

    test('upstream "tokens always start at index 0": first token is forced to '
        '0 and later starts are clamped non-decreasing', () {
      _registerLanguage(monaco, 'wave128');
      final _FixedProvider provider = _FixedProvider(
        const <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 7, scopes: 'foo'),
          MonacoProviderToken(startIndex: 0, scopes: 'bar'),
        ],
      );
      monaco.languages.setTokensProvider('wave128', provider);

      // Line 'whatever' has length 8. Upstream `_toClassicTokens` yields
      // Token(0, 'foo') and Token(0, 'bar'); the range stream gives the first
      // zero-length `foo` and the whole line `bar` (start is the next token's
      // start, the last end is the line length).
      expect(
        _summary(monaco.tokenize('whatever', languageId: 'wave128')),
        <(String, int, int, String, String?, String?, bool)>[
          ('', 0, 0, 'foo', 'foo', 'wave128', false),
          ('whatever', 0, 8, 'bar', 'bar', 'wave128', false),
        ],
      );

      // Second upstream test: starts [0, 5, 3] -> classic [0, 5, 5].
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'foo'),
        MonacoProviderToken(startIndex: 5, scopes: 'bar'),
        MonacoProviderToken(startIndex: 3, scopes: 'foo'),
      ];
      expect(
        _summary(monaco.tokenize('whatever', languageId: 'wave128')),
        <(String, int, int, String, String?, String?, bool)>[
          ('whate', 0, 5, 'foo', 'foo', 'wave128', false),
          ('', 5, 5, 'bar', 'bar', 'wave128', false),
          ('ver', 5, 8, 'foo', 'foo', 'wave128', false),
        ],
      );

      // Port-safety deviation: a start beyond the line end is clamped to the
      // line length (upstream leaves the raw start as-is).
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'foo'),
        MonacoProviderToken(startIndex: 20, scopes: 'bar'),
      ];
      expect(
        _summary(monaco.tokenize('whatever', languageId: 'wave128')),
        <(String, int, int, String, String?, String?, bool)>[
          ('whatever', 0, 8, 'foo', 'foo', 'wave128', false),
          ('', 8, 8, 'bar', 'bar', 'wave128', false),
        ],
      );
    });

    test('unknown language throws StateError with the upstream message; a '
        'dynamic language registration makes the id valid', () {
      final _WaveProvider provider = _WaveProvider();
      expect(
        () => monaco.languages.setTokensProvider('wave128-unknown', provider),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'Cannot set tokens provider for unknown language '
                'wave128-unknown',
          ),
        ),
      );
      expect(monaco.hasTokenizer('wave128-unknown'), isFalse);
      expect(monaco.tokenizers.isResolved('wave128-unknown'), isTrue);

      // The empty id is not registered either, so it fails the same check.
      expect(
        () => monaco.languages.setTokensProvider('', provider),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'Cannot set tokens provider for unknown language ',
          ),
        ),
      );

      // Registering the metadata makes the id valid; the provider then
      // registers into the tokenization registry for that id.
      final MonacoSubscription contribution = _registerLanguage(
        monaco,
        'wave128',
      );
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave128', provider);
      expect(monaco.hasTokenizer('wave128'), isTrue);
      expect(
        monaco.tokenize('let abc', languageId: 'wave128').first.type,
        'keyword',
      );

      // The metadata registry and the tokenization registry are independent:
      // dropping the language contribution does not unregister the tokenizer
      // (upstream `ModesRegistry` vs `TokenizationRegistry`), so tokenization
      // still works, while a *new* setTokensProvider fails the language check.
      contribution.dispose();
      expect(monaco.languages.isRegisteredLanguageId('wave128'), isFalse);
      expect(monaco.hasTokenizer('wave128'), isTrue);
      expect(
        monaco.tokenize('let abc', languageId: 'wave128').first.type,
        'keyword',
      );
      expect(
        () => monaco.languages.setTokensProvider('wave128', provider),
        throwsStateError,
      );
      registration.dispose();
    });

    test(
      'replace semantics: a later provider wins; disposing a superseded '
      'registration is a no-op; disposing the current one removes the support',
      () {
        _registerLanguage(monaco, 'wave128');
        final _WholeLineProvider first = _WholeLineProvider('keyword.wave128');
        final _WholeLineProvider second = _WholeLineProvider('string.wave128');

        final MonacoSubscription firstRegistration = monaco.languages
            .setTokensProvider('wave128', first);
        expect(
          _summary(monaco.tokenize('abcdef', languageId: 'wave128')),
          <(String, int, int, String, String?, String?, bool)>[
            ('abcdef', 0, 6, 'keyword', 'keyword.wave128', 'wave128', false),
          ],
        );

        final MonacoSubscription secondRegistration = monaco.languages
            .setTokensProvider('wave128', second);
        expect(
          (monaco.tokenizers.supportFor(
            'wave128',
          ) as TokensProviderTokenizationSupport).provider,
          same(second),
        );
        expect(
          _summary(monaco.tokenize('abcdef', languageId: 'wave128')),
          <(String, int, int, String, String?, String?, bool)>[
            ('abcdef', 0, 6, 'string', 'string.wave128', 'wave128', false),
          ],
        );

        // Disposing the superseded registration does not remove the current
        // support (upstream register's disposable compares by identity).
        firstRegistration.dispose();
        expect(monaco.hasTokenizer('wave128'), isTrue);
        expect(
          monaco.tokenize('abcdef', languageId: 'wave128').first.type,
          'string',
        );

        // Disposing the current registration removes it; tokenization falls
        // back to null tokenization. Disposing twice is harmless.
        secondRegistration.dispose();
        secondRegistration.dispose();
        expect(monaco.hasTokenizer('wave128'), isFalse);
        final MonacoTokenizationResult fallback = monaco.tokenizeResult(
          'abcdef',
          languageId: 'wave128',
        );
        expect(fallback.source, MonacoTokenizationSource.nullTokenization);
        expect(
          _summary(fallback.tokens),
          <(String, int, int, String, String?, String?, bool)>[
            ('abcdef', 0, 6, 'text', null, null, true),
          ],
        );
      },
    );

    test(
      'setTokensProvider on a builtin replaces the builtin; disposal removes '
      'the support (no builtin restoration: upstream has no stack) and falls '
      'back to null tokenization',
      () {
        // Builtin JSON first: `42` is a number.json token.
        expect(
          _summary(monaco.tokenize('42', languageId: 'json')),
          <(String, int, int, String, String?, String?, bool)>[
            ('42', 0, 2, 'number', 'number.json', 'json', false),
          ],
        );

        // A manual provider replacing JSON keeps the `json` postfix of the
        // existing support: `keyword.json` -> type keyword, language json.
        final _FixedProvider provider = _FixedProvider(
          const <MonacoProviderToken>[
            MonacoProviderToken(startIndex: 0, scopes: 'keyword.json'),
          ],
        );
        final MonacoSubscription registration = monaco.languages
            .setTokensProvider('json', provider);
        expect(
          _summary(monaco.tokenize('42', languageId: 'json')),
          <(String, int, int, String, String?, String?, bool)>[
            ('42', 0, 2, 'keyword', 'keyword.json', 'json', false),
          ],
        );
        expect(provider.tokenizeCalls, 1);

        // Upstream `TokenizationRegistry.register` has no provider stack: its
        // disposable deletes the support when still current, and the builtin
        // that was replaced is NOT restored. The language stays registered as
        // a language id; only its tokenizer is gone (null-tokenization
        // fallback).
        registration.dispose();
        expect(monaco.languages.isRegisteredLanguageId('json'), isTrue);
        expect(monaco.hasTokenizer('json'), isFalse);
        final MonacoTokenizationResult fallback = monaco.tokenizeResult(
          '42',
          languageId: 'json',
        );
        expect(fallback.source, MonacoTokenizationSource.nullTokenization);
        expect(
          _summary(fallback.tokens),
          <(String, int, int, String, String?, String?, bool)>[
            ('42', 0, 2, 'text', null, null, true),
          ],
        );
        // The provider is no longer called.
        monaco.tokenize('42', languageId: 'json');
        expect(provider.tokenizeCalls, 1);
      },
    );
  });

  group('monaco.languages.setTokensProvider (thenable provider)', () {
    test('a non-null Future<MonacoTokensProvider> is accepted as a thenable '
        'provider', () async {
      _registerLanguage(monaco, 'wave128');
      final _WaveProvider provider = _WaveProvider();
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider(
            'wave128',
            Future<MonacoTokensProvider>.value(provider),
          );
      expect(monaco.hasTokenizer('wave128'), isFalse);
      expect(monaco.tokenizers.isResolved('wave128'), isFalse);
      expect(await monaco.tokenizers.getOrCreate('wave128'), isNotNull);
      expect(monaco.hasTokenizer('wave128'), isTrue);
      expect(
        monaco.tokenize('let abc', languageId: 'wave128').first.type,
        'keyword',
      );
      registration.dispose();
    });

    test('a Future provider is lazy: pending uses the null fallback, then the '
        'resolved provider takes over; null resolution is final', () async {
      _registerLanguage(monaco, 'wave128');
      _registerLanguage(monaco, 'wave128-null');

      final Completer<MonacoTokensProvider?> completer =
          Completer<MonacoTokensProvider?>();
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave128', completer.future);
      // Thenable -> `registerTokensProviderFactory({create: () => provider})`
      // (`standaloneLanguages.ts:434-436`): not resolved synchronously.
      expect(monaco.hasTokenizer('wave128'), isFalse);
      expect(monaco.tokenizers.isResolved('wave128'), isFalse);

      // First tokenize triggers factory resolution but, like upstream
      // `monaco.editor.tokenize`'s un-awaited getOrCreate, still uses null
      // tokenization while the future is pending.
      final MonacoTokenizationResult pending = monaco.tokenizeResult(
        'let abc',
        languageId: 'wave128',
      );
      expect(pending.source, MonacoTokenizationSource.nullTokenization);
      expect(pending.tokens.every((MonacoToken t) => t.isFallback), isTrue);
      expect(
        _summary(pending.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('let abc', 0, 7, 'text', null, null, true),
        ],
      );

      final _WaveProvider provider = _WaveProvider();
      completer.complete(provider);
      final TokenizationSupport? support = await monaco.tokenizers.getOrCreate(
        'wave128',
      );
      expect(support, isNotNull);
      expect(monaco.hasTokenizer('wave128'), isTrue);
      expect(monaco.tokenizers.isResolved('wave128'), isTrue);

      final MonacoTokenizationResult resolved = monaco.tokenizeResult(
        'let abc',
        languageId: 'wave128',
      );
      expect(resolved.source, MonacoTokenizationSource.languageTokenizer);
      expect(
        _summary(resolved.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('let ', 0, 4, 'keyword', 'keyword', 'wave128', false),
          ('abc', 4, 7, 'string', 'string.wave128', 'wave128', false),
        ],
      );
      expect(provider.initialCalls, 1);

      // Disposal removes the thenable's factory registration and the support
      // it resolved to.
      registration.dispose();
      expect(monaco.hasTokenizer('wave128'), isFalse);
      expect(
        monaco.tokenizeResult('let abc', languageId: 'wave128').source,
        MonacoTokenizationSource.nullTokenization,
      );

      // A thenable resolving to null leaves the language on the fallback and
      // marks the factory resolved (no retry).
      final Completer<MonacoTokensProvider?> nullCompleter =
          Completer<MonacoTokensProvider?>();
      monaco.languages.setTokensProvider('wave128-null', nullCompleter.future);
      expect(monaco.tokenizers.isResolved('wave128-null'), isFalse);
      nullCompleter.complete(null);
      expect(await monaco.tokenizers.getOrCreate('wave128-null'), isNull);
      expect(monaco.tokenizers.isResolved('wave128-null'), isTrue);
      expect(monaco.hasTokenizer('wave128-null'), isFalse);
      expect(await monaco.tokenizers.getOrCreate('wave128-null'), isNull);
      expect(
        monaco.tokenizeResult('x', languageId: 'wave128-null').source,
        MonacoTokenizationSource.nullTokenization,
      );
    });
  });

  group('monaco.languages.registerTokensProviderFactory', () {
    test('is lazy and memoized: not called at registration, started by '
        'tokenize (first call falls back), resolved support then used, '
        'disposal removes it', () async {
      _registerLanguage(monaco, 'lazy128');
      int factoryCalls = 0;
      final _WaveProvider provider = _WaveProvider(label: 'lazy128');
      final MonacoSubscription registration = monaco.languages
          .registerTokensProviderFactory('lazy128', () async {
            factoryCalls++;
            return provider;
          });

      // No language-registration check: any non-empty id is accepted even
      // when it is not a registered Monaco language.
      final MonacoSubscription unregisteredFactory = monaco.languages
          .registerTokensProviderFactory('lazy128-not-a-language', () async {
            return null;
          });
      expect(monaco.tokenizers.isResolved('lazy128-not-a-language'), isFalse);

      expect(factoryCalls, 0);
      expect(monaco.hasTokenizer('lazy128'), isFalse);
      expect(monaco.tokenizers.isResolved('lazy128'), isFalse);

      // First synchronous tokenize: upstream `tokenize` kicks off
      // `getOrCreate` without awaiting, so the pending factory falls back to
      // null tokenization.
      final MonacoTokenizationResult pending = monaco.tokenizeResult(
        'let abc',
        languageId: 'lazy128',
      );
      expect(pending.source, MonacoTokenizationSource.nullTokenization);
      expect(factoryCalls, 1);
      expect(monaco.hasTokenizer('lazy128'), isFalse);

      // A second tokenize while still pending does not invoke the factory
      // again.
      monaco.tokenize('let abc', languageId: 'lazy128');
      expect(factoryCalls, 1);

      // Awaiting getOrCreate completes the memoized future and registers
      // the support.
      final TokenizationSupport? support = await monaco.tokenizers.getOrCreate(
        'lazy128',
      );
      expect(support, isNotNull);
      expect(factoryCalls, 1);
      expect(monaco.hasTokenizer('lazy128'), isTrue);
      expect(monaco.tokenizers.isResolved('lazy128'), isTrue);
      expect(monaco.tokenizers.supportFor('lazy128'), same(support));

      final MonacoTokenizationResult resolved = monaco.tokenizeResult(
        'let abc',
        languageId: 'lazy128',
      );
      expect(resolved.source, MonacoTokenizationSource.languageTokenizer);
      expect(
        _summary(resolved.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('let ', 0, 4, 'keyword', 'keyword', 'lazy128', false),
          ('abc', 4, 7, 'string', 'string.lazy128', 'lazy128', false),
        ],
      );
      // Neither pending tokenize reached the provider; the resolved one did.
      expect(provider.calls, <(String, bool)>[('let abc', false)]);

      // A resolved factory is not invoked again.
      expect(await monaco.tokenizers.getOrCreate('lazy128'), same(support));
      expect(factoryCalls, 1);

      // Disposal removes the factory's resolved support.
      registration.dispose();
      expect(monaco.hasTokenizer('lazy128'), isFalse);
      expect(monaco.tokenizers.isResolved('lazy128'), isTrue);
      expect(
        monaco.tokenizeResult('let abc', languageId: 'lazy128').source,
        MonacoTokenizationSource.nullTokenization,
      );
      expect(factoryCalls, 1);

      unregisteredFactory.dispose();
    });

    test('a factory resolving null marks the factory resolved once, never '
        'registers a support and is not retried', () async {
      int factoryCalls = 0;
      final MonacoSubscription registration = monaco.languages
          .registerTokensProviderFactory('lazy128-null', () async {
            factoryCalls++;
            return null;
          });
      expect(factoryCalls, 0);
      expect(monaco.tokenizers.isResolved('lazy128-null'), isFalse);

      expect(await monaco.tokenizers.getOrCreate('lazy128-null'), isNull);
      expect(factoryCalls, 1);
      expect(monaco.tokenizers.isResolved('lazy128-null'), isTrue);
      expect(monaco.hasTokenizer('lazy128-null'), isFalse);

      expect(await monaco.tokenizers.getOrCreate('lazy128-null'), isNull);
      expect(factoryCalls, 1);
      expect(
        monaco.tokenizeResult('abc', languageId: 'lazy128-null').source,
        MonacoTokenizationSource.nullTokenization,
      );
      registration.dispose();
    });

    test('a synchronous (non-Future) factory is accepted (ProviderResult) and '
        'the language is not checked', () async {
      final _WholeLineProvider provider = _WholeLineProvider(
        'keyword.lazy128-sync',
      );
      final MonacoSubscription registration = monaco.languages
          .registerTokensProviderFactory('lazy128-sync', () => provider);
      expect(monaco.hasTokenizer('lazy128-sync'), isFalse);
      final TokenizationSupport? support = await monaco.tokenizers.getOrCreate(
        'lazy128-sync',
      );
      expect(support, isNotNull);
      expect(
        monaco.tokenize('abc', languageId: 'lazy128-sync').single.type,
        'keyword',
      );
      registration.dispose();
    });

    test('disposing a pending factory drops the support it later resolves: no '
        'registration and no change event', () async {
      final Completer<MonacoTokensProvider?> completer =
          Completer<MonacoTokensProvider?>();
      int factoryCalls = 0;
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      monaco.tokenizers.addChangeListener(events.add);
      final MonacoSubscription registration = monaco.languages
          .registerTokensProviderFactory('lazy128-cancel', () {
            factoryCalls++;
            return completer.future;
          });

      // Kick off resolution, then dispose before it completes.
      monaco.tokenizeResult('x', languageId: 'lazy128-cancel');
      expect(factoryCalls, 1);
      registration.dispose();
      expect(monaco.tokenizers.isResolved('lazy128-cancel'), isTrue);

      completer.complete(_WholeLineProvider('keyword.lazy128-cancel'));
      await Future<void>.delayed(Duration.zero);

      expect(monaco.hasTokenizer('lazy128-cancel'), isFalse);
      expect(monaco.tokenizers.supportFor('lazy128-cancel'), isNull);
      expect(
        monaco.tokenizeResult('x', languageId: 'lazy128-cancel').source,
        MonacoTokenizationSource.nullTokenization,
      );
      expect(events, isEmpty);
      monaco.tokenizers.removeChangeListener(events.add);
    });

    test('a throwing factory does not leak from tokenize/requestRich; explicit '
        'getOrCreate reports the error and the failure is memoized', () async {
      _registerLanguage(monaco, 'lazy128-broken');
      int factoryCalls = 0;
      final MonacoSubscription registration = monaco.languages
          .registerTokensProviderFactory('lazy128-broken', () async {
            factoryCalls++;
            throw StateError('factory boom');
          });

      // `Monaco.tokenize` starts the factory fire-and-forget and must not
      // throw synchronously; the line is null-tokenized.
      final MonacoTokenizationResult first = monaco.tokenizeResult(
        'abc',
        languageId: 'lazy128-broken',
      );
      expect(first.source, MonacoTokenizationSource.nullTokenization);
      expect(factoryCalls, 1);
      // Let any unhandled async error surface here; there must be none.
      await Future<void>.delayed(Duration.zero);

      // An explicit awaiter gets the factory's error, and the failed future
      // is memoized (factory not invoked again).
      await expectLater(
        monaco.tokenizers.getOrCreate('lazy128-broken'),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'factory boom',
          ),
        ),
      );
      expect(factoryCalls, 1);
      // A failed factory never completed, so upstream `isResolved` is false
      // (`_isResolved = true` sits after the awaited factory future).
      expect(monaco.tokenizers.isResolved('lazy128-broken'), isFalse);
      expect(monaco.hasTokenizer('lazy128-broken'), isFalse);
      expect(
        monaco.tokenizeResult('abc', languageId: 'lazy128-broken').source,
        MonacoTokenizationSource.nullTokenization,
      );

      // Disposing removes the failed factory; the id is resolved (no support,
      // no pending factory) and tokenization falls back.
      registration.dispose();
      expect(monaco.tokenizers.isResolved('lazy128-broken'), isTrue);
      expect(
        monaco.tokenizeResult('abc', languageId: 'lazy128-broken').source,
        MonacoTokenizationSource.nullTokenization,
      );
    });

    test('registering a new factory disposes the previous one and its resolved '
        'support; superseded factory disposals are no-ops', () async {
      _registerLanguage(monaco, 'lazy128-replace');
      int firstCalls = 0;
      int secondCalls = 0;
      final MonacoSubscription firstRegistration = monaco.languages
          .registerTokensProviderFactory('lazy128-replace', () async {
            firstCalls++;
            return _WholeLineProvider('keyword.lazy128-replace');
          });
      await monaco.tokenizers.getOrCreate('lazy128-replace');
      expect(firstCalls, 1);
      expect(
        monaco.tokenize('abc', languageId: 'lazy128-replace').single.type,
        'keyword',
      );

      // Registering a second factory disposes the old factory data: the old
      // resolved support is unregistered, the new factory is pending.
      final MonacoSubscription secondRegistration = monaco.languages
          .registerTokensProviderFactory('lazy128-replace', () async {
            secondCalls++;
            return _WholeLineProvider('string.lazy128-replace');
          });
      expect(monaco.hasTokenizer('lazy128-replace'), isFalse);
      expect(monaco.tokenizers.isResolved('lazy128-replace'), isFalse);
      expect(secondCalls, 0);

      // First tokenize after replacement triggers the new factory and falls
      // back while it is pending.
      expect(
        monaco.tokenizeResult('abc', languageId: 'lazy128-replace').source,
        MonacoTokenizationSource.nullTokenization,
      );
      expect(secondCalls, 1);
      await monaco.tokenizers.getOrCreate('lazy128-replace');
      expect(
        monaco.tokenize('abc', languageId: 'lazy128-replace').single.type,
        'string',
      );

      // Disposing the superseded factory registration must not touch the new
      // factory or its support.
      firstRegistration.dispose();
      expect(monaco.hasTokenizer('lazy128-replace'), isTrue);
      expect(
        monaco.tokenize('abc', languageId: 'lazy128-replace').single.type,
        'string',
      );

      // Disposing an already-disposed registration is harmless.
      firstRegistration.dispose();
      expect(monaco.hasTokenizer('lazy128-replace'), isTrue);

      secondRegistration.dispose();
      expect(monaco.hasTokenizer('lazy128-replace'), isFalse);
      expect(monaco.tokenizers.isResolved('lazy128-replace'), isTrue);
      expect(firstCalls, 1);
      expect(secondCalls, 1);
    });

    test('an existing registered support wins over a factory: getOrCreate '
        'does not resolve the factory until the support is gone', () async {
      _registerLanguage(monaco, 'wave128');
      final _WholeLineProvider manual = _WholeLineProvider('keyword.wave128');
      final MonacoSubscription manualRegistration = monaco.languages
          .setTokensProvider('wave128', manual);
      int factoryCalls = 0;
      final _WholeLineProvider fromFactory = _WholeLineProvider(
        'string.wave128',
      );
      final MonacoSubscription factoryRegistration = monaco.languages
          .registerTokensProviderFactory('wave128', () async {
            factoryCalls++;
            return fromFactory;
          });

      // Upstream `getOrCreate` checks the support first.
      final TokenizationSupport? existing = await monaco.tokenizers.getOrCreate(
        'wave128',
      );
      expect(existing, same(monaco.tokenizers.supportFor('wave128')));
      expect(factoryCalls, 0);
      expect(
        monaco.tokenize('abc', languageId: 'wave128').single.type,
        'keyword',
      );

      // Remove the manual support: the factory is still pending and is
      // resolved by the next getOrCreate.
      manualRegistration.dispose();
      expect(monaco.hasTokenizer('wave128'), isFalse);
      expect(monaco.tokenizers.isResolved('wave128'), isFalse);
      final TokenizationSupport? resolved = await monaco.tokenizers.getOrCreate(
        'wave128',
      );
      expect(resolved, isNotNull);
      expect(factoryCalls, 1);
      expect(
        monaco.tokenize('abc', languageId: 'wave128').single.type,
        'string',
      );
      factoryRegistration.dispose();
    });
  });

  group('tokenization integration after registration', () {
    test('line limit: an over-long line is null-tokenized without calling the '
        'manual provider, and the incoming state is kept; per-language '
        'override is honored (port-wide threshold deviation)', () {
      _registerLanguage(monaco, 'limit128');
      final _WholeLineProvider provider = _WholeLineProvider(
        'keyword.limit128',
      );
      monaco.languages.setTokensProvider('limit128', provider);
      monaco.maxTokenizationLineLength = 5;

      final MonacoTokenizationResult limited = monaco.tokenizeResult(
        'abcdef\nab',
        languageId: 'limit128',
      );
      expect(limited.source, MonacoTokenizationSource.languageTokenizer);
      // Port deviation: the registry-wide `isTokenizationLineTooLong` check
      // runs before support.tokenizeLine, so the provider is NOT called for
      // the 6-char line (upstream's manual adapter would still be called);
      // the long line becomes one whole-line `text` token that is not a
      // fallback token, and `ab` is tokenized from the incoming state.
      expect(
        _summary(limited.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('abcdef', 0, 6, 'text', null, null, false),
          ('ab', 7, 9, 'keyword', 'keyword.limit128', 'limit128', false),
        ],
      );
      expect(provider.lines, <String>['ab']);

      // Per-language override: with a threshold of 10 both lines are
      // tokenized by the provider.
      monaco.tokenizers.setMaxTokenizationLineLengthOverride('limit128', 10);
      final MonacoTokenizationResult override = monaco.tokenizeResult(
        'abcdef\nab',
        languageId: 'limit128',
      );
      expect(
        _summary(override.tokens),
        <(String, int, int, String, String?, String?, bool)>[
          ('abcdef', 0, 6, 'keyword', 'keyword.limit128', 'limit128', false),
          ('ab', 7, 9, 'keyword', 'keyword.limit128', 'limit128', false),
        ],
      );
      expect(provider.lines, <String>['ab', 'abcdef', 'ab']);
    });

    test('the theme colour map is untouched by provider registration / '
        'disposal and remains the active table for token colours', () {
      final List<String?>? previousOverride =
          MonacoThemeService.colorMapOverride;
      addTearDown(
        () => MonacoThemeService.setColorMapOverride(previousOverride),
      );
      _registerLanguage(monaco, 'wave128');

      monaco.languages.setColorMap(<String?>[null, '#112233', '#445566']);
      expect(monaco.tokenizers.getColorMap(), <String?>[
        null,
        '#112233',
        '#445566',
      ]);
      expect(monaco.tokenizers.getDefaultBackground(), '#445566');

      final _WaveProvider provider = _WaveProvider();
      final MonacoSubscription registration = monaco.languages
          .setTokensProvider('wave128', provider);
      final List<MonacoToken> tokens = monaco.tokenize(
        'let abc',
        languageId: 'wave128',
      );
      expect(tokens.map((MonacoToken t) => t.type).toList(), <String>[
        'keyword',
        'string',
      ]);
      // Registering a tokens provider does not alter the registry's colour
      // table (upstream `register` only sets the support and fires
      // handleChange with `changedColorMap: false`).
      expect(monaco.tokenizers.getColorMap(), <String?>[
        null,
        '#112233',
        '#445566',
      ]);
      expect(monaco.tokenizers.getDefaultBackground(), '#445566');

      registration.dispose();
      expect(monaco.tokenizers.getColorMap(), <String?>[
        null,
        '#112233',
        '#445566',
      ]);

      // `setColorMap(null)` clears the override and re-installs the current
      // theme's table, which is still what the registry reports.
      monaco.languages.setColorMap(null);
      expect(MonacoThemeService.colorMapOverride, isNull);
      expect(
        monaco.tokenizers.getColorMap(),
        MonacoThemeService.colorMapFor(MonacoThemes.currentTheme),
      );
    });

    test('dynamic register metadata + onLanguage: registering metadata or '
        'setting a provider does not fire onLanguage; the first model '
        'creation does (once), and tokenization uses the provider', () {
      final MonacoSubscription contribution = _registerLanguage(
        monaco,
        'lang128',
      );
      int onLanguageFired = 0;
      final MonacoSubscription onLanguage = monaco.languages.onLanguage(
        'lang128',
        () => onLanguageFired++,
      );

      final _WaveProvider provider = _WaveProvider(label: 'lang128');
      monaco.languages.setTokensProvider('lang128', provider);
      // onLanguage is about the first model association, not language or
      // provider registration (`languageService.requestRichLanguageFeatures`).
      expect(onLanguageFired, 0);

      final MonacoModel model = monaco.createModel(
        id: 'file:///wave128-lang',
        text: 'let abc',
        languageId: 'lang128',
      );
      expect(onLanguageFired, 1);
      expect(model.languageId, 'lang128');
      expect(
        _summary(monaco.tokenize('let abc', languageId: model.languageId)),
        <(String, int, int, String, String?, String?, bool)>[
          ('let ', 0, 4, 'keyword', 'keyword', 'lang128', false),
          ('abc', 4, 7, 'string', 'string.lang128', 'lang128', false),
        ],
      );

      // A second model with the same language does not fire again.
      monaco.createModel(
        id: 'file:///wave128-lang-2',
        text: 'let abc',
        languageId: 'lang128',
      );
      expect(onLanguageFired, 1);

      // A language registered without a tokenizer is tokenized by the
      // null-tokenization fallback, and its first model request still fires
      // onLanguage.
      final MonacoSubscription bareContribution = _registerLanguage(
        monaco,
        'bare128',
      );
      int bareFired = 0;
      monaco.languages.onLanguage('bare128', () => bareFired++);
      monaco.createModel(
        id: 'file:///wave128-bare',
        text: 'abc',
        languageId: 'bare128',
      );
      expect(bareFired, 1);
      expect(
        monaco.tokenizeResult('abc', languageId: 'bare128').source,
        MonacoTokenizationSource.nullTokenization,
      );

      onLanguage.dispose();
      contribution.dispose();
      bareContribution.dispose();
    });

    testWidgets(
      'a lazy factory is started by createEditor\'s rich-language request, '
      'and a mounted standalone editor tokenizes with the resolved provider',
      (WidgetTester tester) async {
        _registerLanguage(monaco, 'wired128');
        int factoryCalls = 0;
        final _WaveProvider provider = _WaveProvider(label: 'wired128');
        final MonacoSubscription registration = monaco.languages
            .registerTokensProviderFactory('wired128', () async {
              factoryCalls++;
              return provider;
            });

        // `Monaco.createEditor` -> `requestRichLanguageFeatures` ->
        // `TokenizationRegistry.getOrCreate` (languageService.ts:148), so the
        // factory starts even before any tokenize call.
        final MonacoEditorController controller = monaco.createEditor(
          text: '/*\nabc\n*/\nlet abc',
          languageId: 'wired128',
        );
        addTearDown(controller.dispose);
        expect(factoryCalls, 1);
        expect(monaco.hasTokenizer('wired128'), isFalse);

        final TokenizationSupport? support = await monaco.tokenizers
            .getOrCreate('wired128');
        expect(support, isNotNull);

        await tester.pumpWidget(
          _host(SemiCodeEditor(controller: controller, monaco: monaco)),
        );
        await tester.pump();

        // `SemiCodeEditor` wired the facade's registry onto the controller and
        // bound the model's tokenization part, which adopted the provider.
        expect(controller.tokenizationRegistry, same(monaco.tokenizers));
        final SemiCodeEditorStateOf state = tester.state<SemiCodeEditorStateOf>(
          find.byType(SemiCodeEditor),
        );
        final TextModelTokenization tokenization =
            state.textModelForTest.tokenization;
        expect(tokenization.tokenizationSupport, same(support));
        final List<ModelLineTokens> lines = <ModelLineTokens>[
          for (int i = 1; i <= state.textModelForTest.getLineCount(); i++)
            tokenization.getLineTokens(i),
        ];
        expect(lines, hasLength(4));
        expect(lines[0].tokens.single.type, 'comment.block');
        expect(lines[0].tokens.single.scope, 'comment.block.wired128');
        expect(lines[0].tokens.single.startIndex, 0);
        expect(lines[0].tokens.single.endIndex, 2);
        expect(lines[1].tokens.single.type, 'comment.block');
        expect(lines[1].tokens.single.startIndex, 0);
        expect(lines[1].tokens.single.endIndex, 3);
        expect(lines[2].tokens.single.type, 'comment.block');
        expect(
          lines[3].tokens.map((TokenizedToken t) => t.type).toList(),
          <String>['keyword', 'string'],
        );
        registration.dispose();
      },
    );
  });

  group('monaco.languages.setMonarchTokensProvider (not ported)', () {
    test('throws UnsupportedError, names the Monarch gap and leaves the '
        'existing builtin tokenizer untouched', () {
      expect(
        _summary(monaco.tokenize('42', languageId: 'json')),
        <(String, int, int, String, String?, String?, bool)>[
          ('42', 0, 2, 'number', 'number.json', 'json', false),
        ],
      );
      expect(
        () => monaco.languages.setMonarchTokensProvider(
          'json',
          const <String, Object?>{'tokenPostfix': '.json'},
        ),
        throwsA(
          isA<UnsupportedError>().having(
            (UnsupportedError error) => error.message,
            'message',
            allOf(contains('Monarch'), contains('setMonarchTokensProvider')),
          ),
        ),
      );
      expect(monaco.hasTokenizer('json'), isTrue);
      expect(
        _summary(monaco.tokenize('42', languageId: 'json')),
        <(String, int, int, String, String?, String?, bool)>[
          ('42', 0, 2, 'number', 'number.json', 'json', false),
        ],
      );
      // No unknown-language check happens before the unsupported error: the
      // whole API is unavailable regardless of the language id.
      expect(
        () => monaco.languages.setMonarchTokensProvider(
          'not-a-language',
          const <String, Object?>{},
        ),
        throwsUnsupportedError,
      );
      expect(monaco.hasTokenizer('not-a-language'), isFalse);
    });
  });
}
