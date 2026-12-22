// Registry-level tests for the wave128 MON-CORE-01 token-provider layer:
// `TokensProviderTokenizationSupport` (the port of upstream
// `TokenizationSupportAdapter`), the new lazy-factory support on
// `LanguageTokenizationRegistry` (`registerFactory` / `getOrCreate` /
// `isResolved` / `requestFactoryResolution` / `LazyTokenizationSupport` /
// `TokenizationRegistration`), without the standalone `Monaco` facade.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/tokenizationRegistry.ts:33-88`:
//       `register` sets the support, fires `handleChange([languageId])`, and
//       its disposable removes it only when it is still current (`!==`
//       identity) before firing the change event;
//       `registerFactory` disposes the previous factory data, stores the new
//       data, and its disposable removes only its own data (disposing that
//       data);
//       `getOrCreate` returns an existing support first, else awaits a pending
//       factory and returns the registered support (or null), and returns null
//       without retrying when there is no factory or the factory resolved;
//       `isResolved` is true when a support exists, no factory exists, or the
//       factory resolved, false while the factory is pending.
//   * `src/vs/editor/common/tokenizationRegistry.ts:114-155`
//       `TokenizationSupportFactoryData`: `resolve` memoizes `_create`;
//       `_create` awaits the lazy support, sets `_isResolved = true`, and only
//       registers a non-null support when not disposed; `dispose` sets
//       `_isDisposed` and disposes its registry registration.
//   * `src/vs/editor/common/languages.ts:2582-2611`
//       `ILazyTokenizationSupport` / `LazyTokenizationSupport`: memoized
//       `tokenizationSupport` promise; `dispose` disposes a resolved support.
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:149-280`
//       `TokenizationSupportAdapter` (`_toClassicTokens` + `adaptTokenize`):
//       first start forced to 0, later starts forced non-decreasing;
//       `endState.equals(state)` reuses the incoming state; `dispose` is a
//       NOOP; raw `scopes` is the upstream token type; a token ends at the next
//       token's start (`LineTokens.convertToEndOffset`).
//   * `src/vs/editor/standalone/test/browser/standaloneLanguages.test.ts:
//     173-208` "tokens always start at index 0" / "tokens always start after
//     each other".
//
// Port adaptations:
//   * the port's token stream is range-based (`TokenizedToken.endIndex` mirrors
//     `LineTokens.convertToEndOffset`); provider starts are clamped into
//     `[0, line.length]` (upstream leaves them as-is);
//   * `TokenizedToken.language` is the adapter's postfix (upstream's
//     `Token.language` is the language id string); `type` is the canonical
//     class with that postfix stripped when `scopes` ends with `.<postfix>`;
//   * `LanguageTokenizationRegistry.register` returns
//     `TokenizationRegistration` (the port's `IDisposable`), keeping the old
//     `unregister` API; the port has no `get` alias, `supportFor` is it;
//   * `requestFactoryResolution` is the port helper for upstream's un-awaited
//     `getOrCreate` calls (`standaloneEditor.ts:388`,
//     `languageService.ts:148`); it swallows factory errors so fire-and-forget
//     callers do not leak unhandled async errors.

import 'dart:async' show Completer;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';

/// Stateless value state.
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

/// Value state with a counter, for `endState.equals(state)` identity reuse.
class _CountState extends TokenizerState {
  const _CountState(this.value);

  final int value;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _CountState && other.value == value;

  @override
  bool operator ==(Object other) =>
      other is _CountState && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '_CountState($value)';
}

/// Whole-line support tagged with [tag], counting `dispose` calls.
class _TagSupport extends TokenizationSupport {
  _TagSupport(this.tag);

  final String tag;
  @override
  String get languageId => 'tag-lang';
  @override
  String get tokenPostfix => 'tag';
  int disposeCalls = 0;

  @override
  TokenizerState get initialState => const _FlatState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    if (line.isEmpty) {
      return TokenizationLineResult(
        tokens: const <TokenizedToken>[],
        endState: state,
      );
    }
    return TokenizationLineResult(
      tokens: <TokenizedToken>[
        TokenizedToken(
          startIndex: 0,
          endIndex: line.length,
          type: tag,
          scope: '$tag.$tokenPostfix',
          language: tokenPostfix,
        ),
      ],
      endState: state,
    );
  }

  @override
  void dispose() {
    disposeCalls++;
  }
}

/// Manual provider returning a fixed token list; records the states it sees.
class _FixedProvider extends MonacoTokensProvider {
  _FixedProvider(
    this.tokens, {
    TokenizerState state = const _FlatState(),
    TokenizerState? endState,
  }) : _initialState = state,
       _endState = endState ?? state;

  List<MonacoProviderToken> tokens;
  final TokenizerState _initialState;
  TokenizerState _endState;
  int initialCalls = 0;
  TokenizerState? lastState;

  @override
  TokenizerState getInitialState() {
    initialCalls++;
    return _initialState;
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    lastState = state;
    return MonacoLineTokens(tokens: tokens, endState: _endState);
  }
}

List<(int, int, String, String, String)> _ranges(List<TokenizedToken> tokens) =>
    tokens
        .map(
          (TokenizedToken t) =>
              (t.startIndex, t.endIndex, t.type, t.scope, t.language),
        )
        .toList();

void main() {
  group('TokensProviderTokenizationSupport (TokenizationSupportAdapter)', () {
    test('maps raw scopes to canonical type/scope/postfix, fills ends from the '
        'next start (or line end), and keeps unscoped tokens as text', () {
      final _FixedProvider provider = _FixedProvider(
        const <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 0, scopes: 'keyword.ts'),
          MonacoProviderToken(startIndex: 4, scopes: 'string.ts'),
        ],
      );
      final TokensProviderTokenizationSupport support =
          TokensProviderTokenizationSupport(
            languageId: 'typescript',
            provider: provider,
            tokenPostfix: 'ts',
          );
      expect(support.languageId, 'typescript');
      expect(support.tokenPostfix, 'ts');

      final TokenizationLineResult result = support.tokenizeLine(
        'let abc',
        const _FlatState(),
      );
      expect(_ranges(result.tokens), <(int, int, String, String, String)>[
        (0, 4, 'keyword', 'keyword.ts', 'ts'),
        (4, 7, 'string', 'string.ts', 'ts'),
      ]);
      // `getInitialState` delegates to the provider on every read.
      expect(provider.initialCalls, 0);
      final TokenizerState firstInitial = support.initialState;
      expect(provider.initialCalls, 1);
      final TokenizerState secondInitial = support.initialState;
      expect(provider.initialCalls, 2);
      expect(secondInitial, same(firstInitial));
      // `TokenizationSupportAdapter.dispose` is a NOOP.
      support.dispose();

      // No suffix: the raw scope stays type and scope; language still records
      // the adapter's postfix; empty scopes -> unscoped text.
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: ''),
        MonacoProviderToken(startIndex: 2, scopes: 'keyword'),
        MonacoProviderToken(startIndex: 5, scopes: 'foo.bar'),
      ];
      expect(
        _ranges(support.tokenizeLine('ab cd ef', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 2, 'text', '', ''),
          (2, 5, 'keyword', 'keyword', 'ts'),
          (5, 8, 'foo.bar', 'foo.bar', 'ts'),
        ],
      );

      // An empty provider token list yields an empty token stream for the
      // line (upstream LineTokens count 0), not null tokenization.
      provider.tokens = const <MonacoProviderToken>[];
      expect(support.tokenizeLine('abc', const _FlatState()).tokens, isEmpty);

      // With an empty postfix no suffix is stripped and the raw scope is the
      // canonical type/scope; language is empty like other unscoped tokens.
      final TokensProviderTokenizationSupport plain =
          TokensProviderTokenizationSupport(
            languageId: 'plaintext',
            provider: _FixedProvider(const <MonacoProviderToken>[
              MonacoProviderToken(startIndex: 0, scopes: 'keyword.x'),
            ]),
            tokenPostfix: '',
          );
      expect(
        _ranges(plain.tokenizeLine('abc', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 3, 'keyword.x', 'keyword.x', ''),
        ],
      );
    });

    test('upstream "tokens always start at index 0" / "tokens always start '
        'after each other": starts are normalized and clamped to the line', () {
      final _FixedProvider provider = _FixedProvider(
        const <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 7, scopes: 'foo'),
          MonacoProviderToken(startIndex: 0, scopes: 'bar'),
        ],
      );
      final TokensProviderTokenizationSupport support =
          TokensProviderTokenizationSupport(
            languageId: 'tttt',
            provider: provider,
            tokenPostfix: 'tttt',
          );
      // Upstream classic result: Token(0, foo), Token(0, bar). Range stream:
      // foo is zero-length at 0, bar covers 0..line end.
      expect(
        _ranges(support.tokenizeLine('whatever', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 0, 'foo', 'foo', 'tttt'),
          (0, 8, 'bar', 'bar', 'tttt'),
        ],
      );

      // Upstream classic [0, 5, 5] for starts [0, 5, 3].
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 0, scopes: 'foo'),
        MonacoProviderToken(startIndex: 5, scopes: 'bar'),
        MonacoProviderToken(startIndex: 3, scopes: 'foo'),
      ];
      expect(
        _ranges(support.tokenizeLine('whatever', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 5, 'foo', 'foo', 'tttt'),
          (5, 5, 'bar', 'bar', 'tttt'),
          (5, 8, 'foo', 'foo', 'tttt'),
        ],
      );

      // Negative starts clamp to 0; a start beyond the line end clamps to
      // the line length (port-safety deviation; upstream keeps it raw).
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: -3, scopes: 'a'),
        MonacoProviderToken(startIndex: 20, scopes: 'b'),
      ];
      expect(
        _ranges(support.tokenizeLine('abc', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 3, 'a', 'a', 'tttt'),
          (3, 3, 'b', 'b', 'tttt'),
        ],
      );

      // Empty line: every start clamps to 0 and every end is 0; the provider
      // tokens are still represented (zero-length), like upstream's
      // LineTokens after convertToEndOffset.
      provider.tokens = const <MonacoProviderToken>[
        MonacoProviderToken(startIndex: 5, scopes: 'a'),
        MonacoProviderToken(startIndex: 9, scopes: 'b'),
      ];
      expect(
        _ranges(support.tokenizeLine('', const _FlatState()).tokens),
        <(int, int, String, String, String)>[
          (0, 0, 'a', 'a', 'tttt'),
          (0, 0, 'b', 'b', 'tttt'),
        ],
      );
    });

    test('passes the incoming state to the provider and reuses it when '
        'endState.equals(state); otherwise returns the provider end state', () {
      // Not const: equal value, different instances (const canonicalization
      // would make them identical and hide whether the state was reused).
      final _CountState incoming = _CountState(1);
      final _CountState equalButNew = _CountState(1);
      final _CountState changed = _CountState(2);
      final _FixedProvider provider = _FixedProvider(
        const <MonacoProviderToken>[
          MonacoProviderToken(startIndex: 0, scopes: 'keyword'),
        ],
        endState: equalButNew,
      );
      final TokensProviderTokenizationSupport support =
          TokensProviderTokenizationSupport(
            languageId: 'tttt',
            provider: provider,
            tokenPostfix: 'tttt',
          );

      final TokenizationLineResult reused = support.tokenizeLine(
        'let',
        incoming,
      );
      expect(provider.lastState, same(incoming));
      expect(reused.endState, same(incoming));
      expect(reused.endState, isNot(same(equalButNew)));

      provider._endState = changed;
      final TokenizationLineResult changedResult = support.tokenizeLine(
        'let',
        incoming,
      );
      expect(changedResult.endState, same(changed));
    });
  });

  group('LanguageTokenizationRegistry.register disposable', () {
    test('replacing support keeps the old disposable a no-op; disposing the '
        'current registration removes the support and fires one change event; '
        'disposing twice is harmless', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      registry.addChangeListener(events.add);

      final _TagSupport first = _TagSupport('first');
      final _TagSupport second = _TagSupport('second');
      final TokenizationRegistration firstRegistration = registry.register(
        'r',
        first,
      );
      expect(events, hasLength(1));
      expect(events.single.changedLanguages, <String>['r']);
      expect(events.single.changedColorMap, isFalse);

      final TokenizationRegistration secondRegistration = registry.register(
        'r',
        second,
      );
      expect(events, hasLength(2));
      expect(registry.supportFor('r'), same(second));

      // Old disposable: `if (this._tokenizationSupports.get(languageId) !==
      // support) return;`
      firstRegistration.dispose();
      expect(events, hasLength(2));
      expect(registry.supportFor('r'), same(second));

      secondRegistration.dispose();
      expect(events, hasLength(3));
      expect(events.last.changedLanguages, <String>['r']);
      expect(registry.isRegistered('r'), isFalse);
      expect(registry.tokenize('abc', languageId: 'r'), isNull);

      secondRegistration.dispose();
      expect(events, hasLength(3));

      // The legacy `unregister` API still returns the removed support and
      // fires only when something was removed.
      final TokenizationRegistration thirdRegistration = registry.register(
        'r',
        first,
      );
      expect(events, hasLength(4));
      expect(registry.unregister('r'), same(first));
      expect(events, hasLength(5));
      expect(registry.unregister('r'), isNull);
      expect(events, hasLength(5));
      // Disposing the registration afterwards no longer finds its support.
      thirdRegistration.dispose();
      expect(events, hasLength(5));
    });
  });

  group('LanguageTokenizationRegistry.registerFactory / getOrCreate', () {
    test(
      'lazy: factory not called at registration, getOrCreate resolves it '
      'once, registers the support and fires the language change event',
      () async {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);
        int factoryCalls = 0;
        final _TagSupport support = _TagSupport('resolved');
        registry.registerFactory(
          'lazy',
          LazyTokenizationSupport(() async {
            factoryCalls++;
            return support;
          }),
        );

        expect(factoryCalls, 0);
        expect(registry.isResolved('lazy'), isFalse);
        expect(registry.supportFor('lazy'), isNull);
        expect(registry.tokenize('abc', languageId: 'lazy'), isNull);
        expect(events, isEmpty);
        // Foreign ids without a factory are resolved (upstream `isResolved`
        // returns true) and getOrCreate yields null.
        expect(registry.isResolved('nope'), isTrue);
        expect(await registry.getOrCreate('nope'), isNull);

        final TokenizationSupport? resolved = await registry.getOrCreate(
          'lazy',
        );
        expect(resolved, same(support));
        expect(factoryCalls, 1);
        expect(registry.isResolved('lazy'), isTrue);
        expect(registry.isRegistered('lazy'), isTrue);
        expect(events, hasLength(1));
        expect(events.single.changedLanguages, <String>['lazy']);
        expect(events.single.changedColorMap, isFalse);
        expect(
          _ranges(registry.tokenize('abc', languageId: 'lazy')!.flatTokens),
          <(int, int, String, String, String)>[
            (0, 3, 'resolved', 'resolved.tag', 'tag'),
          ],
        );

        // Memoized: a second await returns the same support, no second call.
        expect(await registry.getOrCreate('lazy'), same(support));
        expect(factoryCalls, 1);
        expect(events, hasLength(1));

        // `register` is validated for empty ids, so is `registerFactory`.
        expect(
          () => registry.registerFactory(
            '',
            LazyTokenizationSupport(() async {
              return null;
            }),
          ),
          throwsArgumentError,
        );
        expect(registry.isResolved(''), isTrue);
        expect(await registry.getOrCreate(''), isNull);
      },
    );

    test('a factory resolving null becomes resolved once, registers nothing '
        'and is not retried; a throwing factory stays unresolved and reports '
        'to explicit awaiters', () async {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      registry.addChangeListener(events.add);

      int nullCalls = 0;
      registry.registerFactory(
        'null-lang',
        LazyTokenizationSupport(() async {
          nullCalls++;
          return null;
        }),
      );
      expect(await registry.getOrCreate('null-lang'), isNull);
      expect(nullCalls, 1);
      expect(registry.isResolved('null-lang'), isTrue);
      expect(registry.isRegistered('null-lang'), isFalse);
      expect(events, isEmpty);
      expect(await registry.getOrCreate('null-lang'), isNull);
      expect(nullCalls, 1);

      int errorCalls = 0;
      registry.registerFactory(
        'error-lang',
        LazyTokenizationSupport(() async {
          errorCalls++;
          throw StateError('factory boom');
        }),
      );
      // The port's fire-and-forget helper starts the factory and swallows
      // its error; `isResolved` stays false (upstream sets it only after the
      // awaited factory future completes).
      registry.requestFactoryResolution('error-lang');
      await Future<void>.delayed(Duration.zero);
      expect(errorCalls, 1);
      expect(registry.isResolved('error-lang'), isFalse);
      expect(registry.supportFor('error-lang'), isNull);
      expect(events, isEmpty);

      // Explicit awaiters get the memoized error; the factory is not retried.
      await expectLater(
        registry.getOrCreate('error-lang'),
        throwsA(
          isA<StateError>().having(
            (StateError error) => error.message,
            'message',
            'factory boom',
          ),
        ),
      );
      expect(errorCalls, 1);
      expect(registry.isResolved('error-lang'), isFalse);
      // The fallback consumers keep working (null tokenization).
      expect(
        _ranges(
          registry.safeTokenizeLine('abc', languageId: 'error-lang').tokens,
        ),
        <(int, int, String, String, String)>[(0, 3, 'text', '', '')],
      );
    });

    test('disposing a pending factory prevents later registration and emits '
        'nothing; disposing a resolved factory removes its support', () async {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      final List<TokenizationSupportChangedEvent> events =
          <TokenizationSupportChangedEvent>[];
      registry.addChangeListener(events.add);

      final Completer<TokenizationSupport?> pendingCompleter =
          Completer<TokenizationSupport?>();
      final TokenizationRegistration pendingRegistration = registry
          .registerFactory(
            'pending-lang',
            LazyTokenizationSupport(() => pendingCompleter.future),
          );
      final _TagSupport dropped = _TagSupport('dropped');
      registry.requestFactoryResolution('pending-lang');
      expect(registry.isResolved('pending-lang'), isFalse);
      pendingRegistration.dispose();
      expect(registry.isResolved('pending-lang'), isTrue);
      pendingCompleter.complete(dropped);
      await Future<void>.delayed(Duration.zero);
      expect(registry.isRegistered('pending-lang'), isFalse);
      expect(registry.supportFor('pending-lang'), isNull);
      expect(events, isEmpty);
      // The dropped support was never registered; upstream's factory data
      // also just skips registering (it does not dispose the value).
      expect(dropped.disposeCalls, 0);

      final _TagSupport kept = _TagSupport('kept');
      final TokenizationRegistration resolvedRegistration = registry
          .registerFactory(
            'resolved-lang',
            LazyTokenizationSupport(() async => kept),
          );
      expect(await registry.getOrCreate('resolved-lang'), same(kept));
      expect(registry.isRegistered('resolved-lang'), isTrue);
      expect(events, hasLength(1));

      resolvedRegistration.dispose();
      expect(registry.isRegistered('resolved-lang'), isFalse);
      expect(events, hasLength(2));
      expect(events.last.changedLanguages, <String>['resolved-lang']);
      // Idempotent second disposal.
      resolvedRegistration.dispose();
      expect(events, hasLength(2));
    });

    test(
      'registering a factory disposes the previous factory (and its resolved '
      'support); a superseded factory disposable is a no-op',
      () async {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);

        final _TagSupport first = _TagSupport('first');
        final _TagSupport second = _TagSupport('second');
        int firstCalls = 0;
        int secondCalls = 0;
        final TokenizationRegistration firstRegistration = registry
            .registerFactory(
              'replace-lang',
              LazyTokenizationSupport(() async {
                firstCalls++;
                return first;
              }),
            );
        expect(await registry.getOrCreate('replace-lang'), same(first));
        expect(firstCalls, 1);
        expect(events, hasLength(1));

        // `this._factories.get(languageId)?.dispose()`: old data's dispose
        // disposes its registry registration, removing `first` and firing.
        final TokenizationRegistration secondRegistration = registry
            .registerFactory(
              'replace-lang',
              LazyTokenizationSupport(() async {
                secondCalls++;
                return second;
              }),
            );
        expect(registry.isRegistered('replace-lang'), isFalse);
        expect(events, hasLength(2));
        expect(events.last.changedLanguages, <String>['replace-lang']);
        expect(registry.isResolved('replace-lang'), isFalse);
        expect(secondCalls, 0);
        expect(await registry.getOrCreate('replace-lang'), same(second));
        expect(secondCalls, 1);
        expect(events, hasLength(3));

        // Disposing the old factory's outer registration: the map entry is now
        // the new data, so nothing happens.
        firstRegistration.dispose();
        expect(registry.isRegistered('replace-lang'), isTrue);
        expect(registry.supportFor('replace-lang'), same(second));
        expect(events, hasLength(3));

        secondRegistration.dispose();
        expect(registry.isRegistered('replace-lang'), isFalse);
        expect(events, hasLength(4));
        expect(firstCalls, 1);
        expect(secondCalls, 1);
      },
    );

    test(
      'an already registered support wins over a pending factory until the '
      'support is disposed; register itself leaves the factory in place',
      () async {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        final _TagSupport support = _TagSupport('support');
        final TokenizationRegistration supportRegistration = registry.register(
          'mixed',
          support,
        );
        int factoryCalls = 0;
        final _TagSupport fromFactory = _TagSupport('factory');
        final TokenizationRegistration factoryRegistration = registry
            .registerFactory(
              'mixed',
              LazyTokenizationSupport(() async {
                factoryCalls++;
                return fromFactory;
              }),
            );
        expect(registry.isResolved('mixed'), isTrue);
        expect(await registry.getOrCreate('mixed'), same(support));
        expect(factoryCalls, 0);

        // Upstream `register` does not clear `_factories`, so removing the
        // support reveals the still-pending factory.
        supportRegistration.dispose();
        expect(registry.isRegistered('mixed'), isFalse);
        expect(registry.isResolved('mixed'), isFalse);
        expect(await registry.getOrCreate('mixed'), same(fromFactory));
        expect(factoryCalls, 1);
        factoryRegistration.dispose();
        expect(registry.isRegistered('mixed'), isFalse);
      },
    );

    test(
      'requestFactoryResolution starts a pending factory without awaiting, '
      'is a no-op without a pending factory, and swallows factory errors',
      () async {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        final List<TokenizationSupportChangedEvent> events =
            <TokenizationSupportChangedEvent>[];
        registry.addChangeListener(events.add);

        // No factory: no-op.
        registry.requestFactoryResolution('none');
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);
        expect(registry.isResolved('none'), isTrue);

        final Completer<TokenizationSupport?> completer =
            Completer<TokenizationSupport?>();
        int calls = 0;
        final _TagSupport support = _TagSupport('async');
        registry.registerFactory(
          'async-lang',
          LazyTokenizationSupport(() {
            calls++;
            return completer.future;
          }),
        );
        registry.requestFactoryResolution('async-lang');
        // Fire-and-forget: the caller returns while the factory is pending and
        // the support is still absent.
        expect(calls, 1);
        expect(registry.isResolved('async-lang'), isFalse);
        expect(registry.supportFor('async-lang'), isNull);

        completer.complete(support);
        await Future<void>.delayed(Duration.zero);
        expect(registry.isRegistered('async-lang'), isTrue);
        expect(events, hasLength(1));
        expect(events.single.changedLanguages, <String>['async-lang']);
        expect(registry.isResolved('async-lang'), isTrue);

        // Once resolved, a second requestFactoryResolution is a no-op.
        registry.requestFactoryResolution('async-lang');
        await Future<void>.delayed(Duration.zero);
        expect(calls, 1);
        expect(events, hasLength(1));
      },
    );
  });

  group('LazyTokenizationSupport', () {
    test('memoizes the creation future and disposes the resolved support on '
        'dispose', () async {
      int calls = 0;
      final _TagSupport support = _TagSupport('lazy');
      final LazyTokenizationSupport lazy = LazyTokenizationSupport(() async {
        calls++;
        return support;
      });
      expect(calls, 0);
      final Future<TokenizationSupport?> first = lazy.tokenizationSupport;
      final Future<TokenizationSupport?> second = lazy.tokenizationSupport;
      expect(calls, 1);
      expect(identical(first, second), isTrue);
      expect(await first, same(support));
      expect(await second, same(support));
      expect(calls, 1);
      expect(support.disposeCalls, 0);

      lazy.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(support.disposeCalls, 1);
    });

    test(
      'dispose before the future resolves disposes the support once it '
      'arrives; dispose without a started future does not create it',
      () async {
        int calls = 0;
        final LazyTokenizationSupport lazy = LazyTokenizationSupport(() {
          calls++;
          return Future<TokenizationSupport?>.value(null);
        });

        lazy.dispose();
        expect(calls, 0);
        expect(await lazy.tokenizationSupport, isNull);
        expect(calls, 1);

        final _TagSupport support = _TagSupport('pending');
        final Completer<TokenizationSupport?> completer =
            Completer<TokenizationSupport?>();
        final LazyTokenizationSupport pending = LazyTokenizationSupport(() {
          return completer.future;
        });
        final Future<TokenizationSupport?> future = pending.tokenizationSupport;
        pending.dispose();
        completer.complete(support);
        expect(await future, same(support));
        await Future<void>.delayed(Duration.zero);
        expect(support.disposeCalls, 1);
      },
    );
  });
}
