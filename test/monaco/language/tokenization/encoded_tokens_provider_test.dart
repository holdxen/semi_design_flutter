// Registry/adapter-level tests for wave137 MON-CORE-01:
// `EncodedTokensProvider` (`MonacoEncodedTokensProvider`) +
// `EncodedTokenizationSupportAdapter`
// (`EncodedTokensProviderTokenizationSupport`) and the port's encoded
// tokenization seams (`LanguageTokenizationRegistry.encodedSupportFor` /
// `tokenizeEncodedLine` / `safeTokenizeEncodedLine`), without the standalone
// `Monaco` facade.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:115-139`
//       `EncodedTokenizationSupportAdapter`: `getInitialState()` forwards to
//       the provider; `tokenizeEncoded(line, hasEOL, state)` wraps the
//       provider's `IEncodedLineTokens` as
//       `new EncodedTokenizationResult(result.tokens, [], result.endState)`
//       (no `endState.equals(state)` reuse, no token validation/clamping);
//       `tokenize(line, hasEOL, state)` adapts the provider's optional classic
//       `tokenize` through `TokenizationSupportAdapter.adaptTokenize` when
//       `typeof actual.tokenize === 'function'`, else throws
//       `Error('Not supported!')`; `dispose` is a NOOP.
//   * `:298-320` `IEncodedLineTokens { tokens: Uint32Array; endState: IState }`;
//       `:343-356` `EncodedTokensProvider` with optional `tokenize?`.
//   * `src/vs/editor/common/languages.ts:82-97` `EncodedTokenizationResult`;
//       `:116-127` `ITokenizationSupport.tokenizeEncoded`.
//   * `src/vs/editor/common/model/textModelTokens.ts:426-443` `safeTokenize`:
//       `tokenizeEncoded(text, hasEOL, state.clone())` in try/catch, fallback
//       `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`, then
//       `LineTokens.convertToEndOffset(r.tokens, text.length)`.
//   * `src/vs/editor/common/languages/nullTokenize.ts:29-41`
//       `nullTokenizeEncoded`.
//   * `src/vs/editor/standalone/test/browser/standaloneLanguages.test.ts:
//     173-208` pins the classic adapter's forced-start rules.
//
// Port adaptations pinned here:
//   * the provider's `[startIndex, metadata, ...]` pairs are start-offset
//     based and passed through unchanged on the raw adapter /
//     `tokenizeEncodedLine` path (no `convertToEndOffset`; the provider owns
//     its offsets, `nullTokenizeEncoded` stays `[0, metadata]` there);
//   * `safeTokenize`'s `state.clone()` is unnecessary because port states are
//     immutable value objects; `endState.equals(state)` is not applied by the
//     encoded adapter (upstream does not either);
//   * the registry applies its port-wide `editor.maxTokenizationLineLength`
//     threshold at `tokenizeEncodedLine`/`safeTokenizeEncodedLine` (the manual
//     encoded adapter itself is not wrapped upstream either, so the raw
//     adapter's `tokenizeEncoded` never checks the limit);
//   * `safeTokenizeEncodedLine` is the `safeTokenize` seam: it runs
//     `LineTokens.convertToEndOffset(r.tokens, line.length)` on its result
//     (end-offset pairs; the null fallback `[0, metadata]` becomes
//     `[line.length, metadata]`), matching `textModelTokens.ts:426-443`;
//   * in a bare registry with no token theme, a classic `MonacoTokensProvider`
//     / typed built-in support has no encoded stream: `encodedSupportFor` /
//     `tokenizeEncodedLine` return null and `safeTokenizeEncodedLine` returns
//     the null encoded fallback (converted to the line end). Once a theme is
//     installed (a `Monaco` facade installs `TokenTheme.fromRawTheme`),
//     `encodedSupportFor` wraps the classic support in a
//     `ClassicEncodedTokenizationSupport` (upstream `_toBinaryTokens`); see
//     `classic_binary_tokens_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';

/// Immutable state with a counter (identity/value contrast for `endState`).
class _CounterState extends TokenizerState {
  const _CounterState(this.count);

  final int count;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) =>
      other is _CounterState && other.count == count;

  @override
  bool operator ==(Object other) =>
      other is _CounterState && other.count == count;

  @override
  int get hashCode => count.hashCode;

  @override
  String toString() => '_CounterState($count)';
}

/// Configurable encoded provider: records calls and initial-state reads.
class _EncodedProvider extends MonacoEncodedTokensProvider {
  _EncodedProvider(
    this._onTokenize, {
    this.initial = const _CounterState(0),
    this.classicTokenize,
    this.throwOnInitialState = false,
  });

  final MonacoEncodedLineTokens Function(String line, TokenizerState state)
  _onTokenize;
  final TokenizerState initial;
  final MonacoLineTokens Function(String line, TokenizerState state)?
  classicTokenize;
  final bool throwOnInitialState;

  int initialCalls = 0;
  final List<(String, TokenizerState)> encodedCalls =
      <(String, TokenizerState)>[];
  final List<(String, TokenizerState)> classicCalls =
      <(String, TokenizerState)>[];

  @override
  TokenizerState getInitialState() {
    initialCalls++;
    if (throwOnInitialState) throw StateError('initial boom');
    return initial;
  }

  @override
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
    encodedCalls.add((line, state));
    return _onTokenize(line, state);
  }

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    classicCalls.add((line, state));
    final MonacoLineTokens Function(String, TokenizerState)? classic =
        classicTokenize;
    if (classic != null) return classic(line, state);
    return super.tokenize(line, state);
  }
}

/// Minimal classic provider, for "classic support is not an encoded support".
class _ClassicProvider extends MonacoTokensProvider {
  _ClassicProvider();

  int calls = 0;

  @override
  TokenizerState getInitialState() => const _CounterState(0);

  @override
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    calls++;
    return MonacoLineTokens(
      tokens: <MonacoProviderToken>[
        const MonacoProviderToken(startIndex: 0, scopes: 'keyword'),
      ],
      endState: state,
    );
  }
}

/// Builds one metadata word with every encoded field set.
int _richMetadata({
  int languageId = 5,
  int tokenType = OptionalStandardTokenType.other,
  bool balanced = false,
  int fontStyle = FontStyle.none,
  int foreground = 1,
  int background = 2,
}) => EncodedTokenAttributes.set(
  0,
  languageId: languageId,
  tokenType: tokenType,
  containsBalancedBrackets_: balanced,
  fontStyle: fontStyle,
  foreground: foreground,
  background: background,
);

EncodedTokensProviderTokenizationSupport _support(
  String languageId,
  _EncodedProvider provider,
) => EncodedTokensProviderTokenizationSupport(
  languageId: languageId,
  provider: provider,
  tokenPostfix: languageId,
);

void main() {
  group('EncodedTokenizationSupportAdapter (tokenizeEncoded)', () {
    test("passes [start, metadata, ...] through unchanged with empty "
        'fontInfo and the provider endState as-is (no equals reuse)', () {
      final int meta0 = _richMetadata(
        languageId: 9,
        tokenType: OptionalStandardTokenType.comment,
        balanced: true,
        fontStyle: FontStyle.italic | FontStyle.bold,
        foreground: 12,
        background: 3,
      );
      final int meta1 = _richMetadata(
        languageId: 9,
        tokenType: OptionalStandardTokenType.string,
        fontStyle: FontStyle.underline | FontStyle.strikethrough,
        foreground: 4,
        background: 5,
      );
      final List<int> providerTokens = <int>[0, meta0, 7, meta1];
      // Equal-by-value to the incoming state, but a different instance:
      // the encoded adapter must return the provider's instance, not reuse
      // the incoming one (upstream `EncodedTokenizationSupportAdapter` does
      // not do `endState.equals(state)`).
      final _CounterState returnedEnd = _CounterState(0);
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: providerTokens,
          endState: returnedEnd,
        ),
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      final _CounterState incoming = _CounterState(0);

      final EncodedTokenizationResult result = support.tokenizeEncoded(
        'abcdefgh',
        incoming,
      );

      // Provider called with the raw line and the incoming state.
      expect(provider.encodedCalls, hasLength(1));
      expect(provider.encodedCalls.single.$1, 'abcdefgh');
      expect(provider.encodedCalls.single.$2, same(incoming));
      // Token list is passed through as the same list (no clamping, no
      // merge, no new end offsets).
      expect(result.tokens, same(providerTokens));
      expect(result.tokens, <int>[0, meta0, 7, meta1]);
      expect(result.fontInfo, isEmpty);
      expect(result.endState, same(returnedEnd));
      expect(result.endState, isNot(same(incoming)));

      // Metadata bit layout (vscode-textmate `EncodedTokenAttributes`).
      expect(EncodedTokenAttributes.getLanguageId(meta0), 9);
      expect(
        EncodedTokenAttributes.getTokenType(meta0),
        StandardTokenType.comment,
      );
      expect(EncodedTokenAttributes.containsBalancedBrackets(meta0), isTrue);
      expect(
        EncodedTokenAttributes.getFontStyle(meta0),
        FontStyle.italic | FontStyle.bold,
      );
      expect(EncodedTokenAttributes.getForeground(meta0), 12);
      expect(EncodedTokenAttributes.getBackground(meta0), 3);

      expect(EncodedTokenAttributes.getLanguageId(meta1), 9);
      expect(
        EncodedTokenAttributes.getTokenType(meta1),
        StandardTokenType.string,
      );
      expect(EncodedTokenAttributes.containsBalancedBrackets(meta1), isFalse);
      expect(
        EncodedTokenAttributes.getFontStyle(meta1),
        FontStyle.underline | FontStyle.strikethrough,
      );
      expect(EncodedTokenAttributes.getForeground(meta1), 4);
      expect(EncodedTokenAttributes.getBackground(meta1), 5);
    });

    test('8-bit language slot round-trips through the encoded metadata '
        '(multiple tokens, 0 and 255)', () {
      final int meta0 = _richMetadata(languageId: 255);
      final int meta1 = _richMetadata(languageId: 0, tokenType: 3);
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, meta0, 3, meta1],
          endState: state,
        ),
      );
      final EncodedTokenizationResult result = _support(
        'enc',
        provider,
      ).tokenizeEncoded('abcdef', const _CounterState(0));
      expect(EncodedTokenAttributes.getLanguageId(result.tokens[1]), 255);
      expect(EncodedTokenAttributes.getLanguageId(result.tokens[3]), 0);
      expect(
        EncodedTokenAttributes.getTokenType(result.tokens[3]),
        StandardTokenType.regEx,
      );
    });

    test('state is passed to the provider and returned by identity across '
        'lines (line 2 receives line 1 endState)', () {
      final _EncodedProvider provider = _EncodedProvider((
        String line,
        TokenizerState state,
      ) {
        final _CounterState counter = state as _CounterState;
        return MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata(languageId: 9)],
          endState: _CounterState(counter.count + 1),
        );
      });
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      const _CounterState initial = _CounterState(4);
      final EncodedTokenizationResult first = support.tokenizeEncoded(
        'a',
        initial,
      );
      final TokenizerState firstEnd = first.endState;
      expect(firstEnd, isA<_CounterState>());
      expect((firstEnd as _CounterState).count, 5);

      final EncodedTokenizationResult second = support.tokenizeEncoded(
        'b',
        firstEnd,
      );
      expect(provider.encodedCalls[0].$2, same(initial));
      expect(provider.encodedCalls[1].$2, same(firstEnd));
      expect((second.endState as _CounterState).count, 6);
    });

    test('empty token list stays empty; endState is forwarded', () {
      const _CounterState end = _CounterState(2);
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) =>
            const MonacoEncodedLineTokens(tokens: <int>[], endState: end),
      );
      final EncodedTokenizationResult result = _support(
        'enc',
        provider,
      ).tokenizeEncoded('', const _CounterState(0));
      expect(result.tokens, isEmpty);
      expect(result.fontInfo, isEmpty);
      expect(result.endState, same(end));
    });

    test('getInitialState forwards to the provider on every read (not '
        'cached), and dispose is a NOOP', () {
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) =>
            MonacoEncodedLineTokens(tokens: const <int>[], endState: state),
        initial: const _CounterState(7),
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      expect(support.initialState, same(provider.initial));
      expect(support.initialState, same(provider.initial));
      expect(provider.initialCalls, 2);

      support.dispose();
      support.dispose();
      expect(support.initialState, same(provider.initial));
      expect(provider.initialCalls, 3);
    });

    test('provider throw propagates from the raw adapter (upstream '
        'ITokenizationSupport.tokenizeEncoded does not catch)', () {
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => throw StateError('boom'),
      );
      expect(
        () => _support(
          'enc',
          provider,
        ).tokenizeEncoded('x', const _CounterState(0)),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            'boom',
          ),
        ),
      );
    });
  });

  group('encoded adapter classic tokenize path (provider optional tokenize)', () {
    test('an encoded-only provider throws UnsupportedError("Not supported!") '
        'from tokenizeLine and registry.tokenizeLine/tokenize', () {
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata()],
          endState: state,
        ),
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      expect(
        () => support.tokenizeLine('let x', const _CounterState(0)),
        throwsA(
          isA<UnsupportedError>().having(
            (UnsupportedError e) => e.message,
            'message',
            'Not supported!',
          ),
        ),
      );
      expect(provider.classicCalls, hasLength(1));

      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..register('enc', support);
      expect(
        () => registry.tokenizeLine('let x', languageId: 'enc'),
        throwsUnsupportedError,
      );
      expect(
        () => registry.tokenize('let x', languageId: 'enc'),
        throwsUnsupportedError,
      );
      // The encoded accessor keeps working alongside the throwing classic path.
      final EncodedTokenizationResult? encoded = registry.tokenizeEncodedLine(
        'let x',
        languageId: 'enc',
        encodedLanguageId: 9,
      );
      expect(encoded, isNotNull);
      expect(encoded!.tokens, hasLength(2));
    });

    test('safe classic paths fall back to nullTokenize when the encoded-only '
        'provider throws "Not supported!" (state kept)', () {
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata()],
          endState: state,
        ),
        initial: const _CounterState(3),
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('enc', _support('enc', provider));
      const _CounterState state = _CounterState(1);

      final TokenizationLineResult line = registry.safeTokenizeLine(
        'let x',
        languageId: 'enc',
        state: state,
      );
      expect(line.tokens, <TokenizedToken>[nullTokenizeToken(5)]);
      expect(line.tokens.single.type, 'text');
      expect(line.tokens.single.startIndex, 0);
      expect(line.tokens.single.endIndex, 5);
      expect(line.endState, same(state));

      // Initial state comes from the provider when no state is passed; the
      // null fallback returns that same state.
      final TokenizationLineResult initialLine = registry.safeTokenizeLine(
        'ab',
        languageId: 'enc',
      );
      expect(initialLine.tokens.single.endIndex, 2);
      expect(initialLine.endState, same(provider.initial));

      // safeTokenize: per-line null tokenization with the carried state.
      final TokenizedDocument document = registry.safeTokenize(
        'ab\n\ncd',
        languageId: 'enc',
      );
      expect(document.lines, hasLength(3));
      expect(document.lines[0].tokens, <TokenizedToken>[nullTokenizeToken(2)]);
      expect(document.lines[1].tokens, <TokenizedToken>[nullTokenizeToken(0)]);
      expect(document.lines[2].tokens, <TokenizedToken>[nullTokenizeToken(2)]);
      expect(document.lines[0].endState, same(provider.initial));
      expect(document.lines[2].endState, same(provider.initial));
    });

    test('an encoded provider that also implements the optional classic '
        'tokenize is adapted through adaptClassicLine (forced start, '
        'non-decreasing, ends, scope/type/postfix, endState reuse)', () {
      final _CounterState incoming = const _CounterState(0);
      final _CounterState providerEnd = const _CounterState(
        0,
      ); // equals incoming
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata()],
          endState: state,
        ),
        classicTokenize: (String line, TokenizerState state) =>
            MonacoLineTokens(
              // First start forced to 0; 9 -> 0; 3 stays (< 6); 2 is forced
              // back up to 3; a start beyond the line clamps to line.length.
              tokens: const <MonacoProviderToken>[
                MonacoProviderToken(startIndex: 9, scopes: 'keyword.enc'),
                MonacoProviderToken(startIndex: 3, scopes: 'string.key.enc'),
                MonacoProviderToken(startIndex: 2, scopes: ''),
                MonacoProviderToken(startIndex: 8, scopes: 'comment.enc'),
              ],
              endState: providerEnd,
            ),
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      final TokenizationLineResult result = support.tokenizeLine(
        'abcdef',
        incoming,
      );
      expect(result.tokens, <TokenizedToken>[
        const TokenizedToken(
          startIndex: 0,
          endIndex: 3,
          type: 'keyword',
          scope: 'keyword.enc',
          language: 'enc',
        ),
        const TokenizedToken(
          startIndex: 3,
          endIndex: 3,
          type: 'string.key',
          scope: 'string.key.enc',
          language: 'enc',
        ),
        const TokenizedToken(startIndex: 3, endIndex: 6, type: 'text'),
        TokenizedToken(
          startIndex: 6,
          endIndex: 6,
          type: 'comment',
          scope: 'comment.enc',
          language: 'enc',
        ),
      ]);
      // endState.equals(incoming) -> incoming instance reused.
      expect(result.endState, same(incoming));
      // The optional classic tokenize received the raw line and state.
      expect(provider.classicCalls.single.$1, 'abcdef');
      expect(provider.classicCalls.single.$2, same(incoming));
    });
  });

  group('LanguageTokenizationRegistry encoded seams', () {
    test('encodedSupportFor returns the adapter for encoded supports only '
        'and register/dispose is identity-guarded', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry();
      expect(registry.encodedSupportFor('enc'), isNull);
      expect(registry.encodedSupportFor('classic'), isNull);

      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata()],
          endState: state,
        ),
      );
      final EncodedTokensProviderTokenizationSupport encoded = _support(
        'enc',
        provider,
      );
      final _ClassicProvider classic = _ClassicProvider();
      final TokensProviderTokenizationSupport classicSupport =
          TokensProviderTokenizationSupport(
            languageId: 'classic',
            provider: classic,
            tokenPostfix: 'classic',
          );

      final TokenizationRegistration first = registry.register('enc', encoded);
      final TokenizationRegistration classicReg = registry.register(
        'classic',
        classicSupport,
      );
      expect(registry.encodedSupportFor('enc'), same(encoded));
      expect(registry.encodedSupportFor('classic'), isNull);
      expect(registry.supportFor('classic'), same(classicSupport));

      // tokenizeEncodedLine is null for a classic support (no metadata
      // stream), and also for the unregistered language.
      expect(registry.tokenizeEncodedLine('x', languageId: 'classic'), isNull);
      expect(registry.tokenizeEncodedLine('x', languageId: 'nope'), isNull);

      // A replacement makes the old registration's disposal a no-op.
      final EncodedTokensProviderTokenizationSupport replacement = _support(
        'enc',
        provider,
      );
      final TokenizationRegistration second = registry.register(
        'enc',
        replacement,
      );
      expect(registry.encodedSupportFor('enc'), same(replacement));
      first.dispose();
      expect(registry.encodedSupportFor('enc'), same(replacement));

      second.dispose();
      second.dispose();
      expect(registry.encodedSupportFor('enc'), isNull);
      expect(registry.tokenizeEncodedLine('x', languageId: 'enc'), isNull);
      classicReg.dispose();
      expect(registry.supportFor('classic'), isNull);
    });

    test('tokenizeEncodedLine calls the encoded provider with the state '
        '(default: support initialState), returns its result, and null for '
        'unregistered/classic languages', () {
      final int metadata = _richMetadata(
        languageId: 9,
        tokenType: OptionalStandardTokenType.comment,
        foreground: 11,
        background: 6,
      );
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, metadata],
          endState: _CounterState((state as _CounterState).count + 1),
        ),
        initial: const _CounterState(10),
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('enc', _support('enc', provider));

      final EncodedTokenizationResult? fromInitial = registry
          .tokenizeEncodedLine('abcdef', languageId: 'enc');
      expect(fromInitial, isNotNull);
      expect(fromInitial!.tokens, <int>[0, metadata]);
      expect(fromInitial.fontInfo, isEmpty);
      expect((fromInitial.endState as _CounterState).count, 11);
      expect(provider.encodedCalls.single.$2, same(provider.initial));

      const _CounterState explicitState = _CounterState(20);
      final EncodedTokenizationResult? fromState = registry.tokenizeEncodedLine(
        'abcdef',
        languageId: 'enc',
        state: explicitState,
        encodedLanguageId: 9,
      );
      expect(fromState, isNotNull);
      expect((fromState!.endState as _CounterState).count, 21);
      expect(provider.encodedCalls.last.$2, same(explicitState));

      expect(registry.tokenizeEncodedLine('x', languageId: 'nope'), isNull);
    });

    test('line limit: an over-long line is not handed to the provider and '
        'yields nullTokenizeEncoded(encodedLanguageId, state); raw adapter '
        'does not apply the limit', () {
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata(languageId: 9)],
          endState: state,
        ),
        initial: const _CounterState(0),
      );
      final EncodedTokensProviderTokenizationSupport support = _support(
        'enc',
        provider,
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..maxTokenizationLineLength = 3
            ..register('enc', support);
      const _CounterState state = _CounterState(5);

      // `line.length >= maxTokenizationLineLength`: 'abc' (3) is skipped,
      // 'ab' (2) is tokenized.
      final EncodedTokenizationResult skipped = registry.tokenizeEncodedLine(
        'abc',
        languageId: 'enc',
        state: state,
        encodedLanguageId: 42,
      )!;
      expect(provider.encodedCalls, isEmpty);
      expect(skipped.tokens, <int>[0, nullTokenizeEncodedMetadata(42)]);
      // One `[0, metadata]` pair only: `tokenizeEncodedLine` is the raw
      // provider path, start-offset based and NOT extended to the line end
      // (`safeTokenizeEncodedLine`, the `safeTokenize` seam, converts).
      expect(skipped.tokens, hasLength(2));
      expect(EncodedTokenAttributes.getLanguageId(skipped.tokens[1]), 42);
      expect(
        EncodedTokenAttributes.getTokenType(skipped.tokens[1]),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getForeground(skipped.tokens[1]), 1);
      expect(EncodedTokenAttributes.getBackground(skipped.tokens[1]), 2);
      expect(skipped.endState, same(state));
      expect(skipped.fontInfo, isEmpty);

      final EncodedTokenizationResult tokenized = registry.tokenizeEncodedLine(
        'ab',
        languageId: 'enc',
        state: state,
      )!;
      expect(provider.encodedCalls, hasLength(1));
      expect(tokenized.tokens, hasLength(2));
      expect(tokenized.tokens.first, 0);
      expect(tokenized.tokens, isNot(skipped.tokens));

      // Per-language override applies too.
      registry.setMaxTokenizationLineLengthOverride('enc', 5);
      expect(
        registry
            .tokenizeEncodedLine(
              'abcd',
              languageId: 'enc',
              state: state,
              encodedLanguageId: 42,
            )!
            .tokens,
        hasLength(2),
      );
      expect(provider.encodedCalls, hasLength(2)); // 'abcd' (4 < 5) tokenized

      // The raw adapter is not wrapped in TokenizationSupportWithLineLimit:
      // even with max 3 a direct call hands the 3-char line to the provider.
      final EncodedTokenizationResult raw = support.tokenizeEncoded(
        'abc',
        state,
      );
      expect(provider.encodedCalls, hasLength(3));
      expect(raw.tokens, hasLength(2));
      expect(raw.tokens.first, 0);
    });

    test('safeTokenizeEncodedLine: unregistered / classic support / '
        'over-long / throwing provider / throwing getInitialState all fall '
        'back to nullTokenizeEncoded; state carried as-is', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()..maxTokenizationLineLength = 4;
      const _CounterState state = _CounterState(2);

      // Unregistered language: encodedLanguageId drives the metadata slot;
      // state defaults to NullTokenizeState. The safe seam is upstream
      // `safeTokenize`: the `[0, metadata]` null fallback is extended to the
      // line end by `LineTokens.convertToEndOffset` (`[3, metadata]` here).
      final EncodedTokenizationResult missing = registry
          .safeTokenizeEncodedLine(
            'abc',
            languageId: 'nope',
            encodedLanguageId: 9,
          );
      expect(missing.tokens, <int>[3, nullTokenizeEncodedMetadata(9)]);
      expect(missing.fontInfo, isEmpty);
      expect(missing.endState, isA<NullTokenizeState>());
      expect(
        registry
            .safeTokenizeEncodedLine(
              'abc',
              languageId: 'nope',
              encodedLanguageId: 9,
              state: state,
            )
            .endState,
        same(state),
      );

      // Classic support: no encoded stream -> null encoded fallback.
      registry.register(
        'classic',
        TokensProviderTokenizationSupport(
          languageId: 'classic',
          provider: _ClassicProvider(),
          tokenPostfix: 'classic',
        ),
      );
      final EncodedTokenizationResult classic = registry
          .safeTokenizeEncodedLine(
            'abc',
            languageId: 'classic',
            encodedLanguageId: 7,
            state: state,
          );
      expect(classic.tokens, <int>[3, nullTokenizeEncodedMetadata(7)]);
      expect(classic.endState, same(state));

      // Throwing provider: caught, fallback keeps the incoming state.
      final _EncodedProvider throwing = _EncodedProvider(
        (String line, TokenizerState state) => throw StateError('boom'),
        initial: const _CounterState(30),
      );
      registry.register('enc-throw', _support('enc-throw', throwing));
      final EncodedTokenizationResult caught = registry.safeTokenizeEncodedLine(
        'abc',
        languageId: 'enc-throw',
        encodedLanguageId: 11,
        state: state,
      );
      expect(caught.tokens, <int>[3, nullTokenizeEncodedMetadata(11)]);
      expect(caught.endState, same(state));
      // Without a state the support's initial state is the start state and
      // is returned unchanged in the fallback.
      final EncodedTokenizationResult caughtInitial = registry
          .safeTokenizeEncodedLine(
            'abc',
            languageId: 'enc-throw',
            encodedLanguageId: 11,
          );
      expect(caughtInitial.endState, same(throwing.initial));

      // Throwing getInitialState: treated as absent, NullTokenizeState.
      final _EncodedProvider badInitial = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata()],
          endState: state,
        ),
        throwOnInitialState: true,
      );
      registry.register('enc-bad-init', _support('enc-bad-init', badInitial));
      final EncodedTokenizationResult badInit = registry
          .safeTokenizeEncodedLine(
            'abc',
            languageId: 'enc-bad-init',
            encodedLanguageId: 12,
          );
      expect(badInit.tokens, <int>[3, nullTokenizeEncodedMetadata(12)]);
      expect(badInit.endState, isA<NullTokenizeState>());

      // Over-long line: fallback, provider not called for it, state kept.
      final _EncodedProvider provider = _EncodedProvider(
        (String line, TokenizerState state) => MonacoEncodedLineTokens(
          tokens: <int>[0, _richMetadata(languageId: 8)],
          endState: state,
        ),
      );
      registry.register('enc', _support('enc', provider));
      final EncodedTokenizationResult overLong = registry
          .safeTokenizeEncodedLine(
            'abcd',
            languageId: 'enc',
            encodedLanguageId: 8,
            state: state,
          );
      expect(provider.encodedCalls, isEmpty);
      expect(overLong.tokens, <int>[4, nullTokenizeEncodedMetadata(8)]);
      expect(overLong.endState, same(state));

      final EncodedTokenizationResult shortLine = registry
          .safeTokenizeEncodedLine(
            'abc',
            languageId: 'enc',
            encodedLanguageId: 8,
            state: state,
          );
      expect(provider.encodedCalls, hasLength(1));
      // Provider `[0, metadata]` -> end-offset `[3, metadata]`.
      expect(shortLine.tokens, hasLength(2));
      expect(shortLine.tokens.first, 3);
      expect(shortLine.tokens[1], _richMetadata(languageId: 8));
      expect(shortLine.endState, same(state));
    });

    test('tokenizeEncodedLine propagates a provider throw (safe variant is '
        'the fallback); encodedLanguageId defaults to LanguageId.nullId', () {
      final _EncodedProvider throwing = _EncodedProvider(
        (String line, TokenizerState state) => throw StateError('boom'),
      );
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('enc', _support('enc', throwing));
      expect(
        () => registry.tokenizeEncodedLine('x', languageId: 'enc'),
        throwsStateError,
      );
      final EncodedTokenizationResult fallback = registry
          .safeTokenizeEncodedLine('x', languageId: 'enc');
      expect(fallback.tokens, <int>[
        1,
        nullTokenizeEncodedMetadata(LanguageId.nullId),
      ]);
      expect(fallback.tokens[1], 0x02008000);
    });
  });
}
