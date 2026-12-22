// Manual tokens-provider contract and its adapter to the port tokenization
// registry (`monaco.languages.setTokensProvider` /
// `monaco.languages.registerTokensProviderFactory`, MON-CORE-01).
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `standalone/browser/standaloneLanguages.ts:322-324`
//       `TokensProviderFactory { create(): ProviderResult<TokensProvider |
//       EncodedTokensProvider | IMonarchLanguage> }`.
//   * `standalone/browser/standaloneLanguages.ts:329-341` `TokensProvider`:
//       `getInitialState(): IState`,
//       `tokenize(line, state): ILineTokens` where `ILineTokens` is
//       `{ tokens: IToken[]; endState: IState }` and `IToken` is
//       `{ startIndex: number; scopes: string }` (no end index; a token
//       covers up to the next token's start, or the line end).
//   * `standalone/browser/standaloneLanguages.ts:149-280`
//       `TokenizationSupportAdapter`: `_toClassicTokens` forces the first
//       token to start at 0 and later starts to be non-decreasing; a token's
//       `scopes` string is used verbatim as upstream's `Token.type` with
//       `language` set to the language id; a token's end is the next token's
//       start (`LineTokens.convertToEndOffset`); `endState.equals(state)`
//       reuses the incoming state; the encoded path skips consecutive tokens
//       with equal metadata (not modelled by the port's typed token stream).
//   * `standalone/browser/standaloneLanguages.ts:390-406`
//       `createTokenizationSupportAdapter` picks the encoded or manual
//       adapter; `:408-421` `registerTokensProviderFactory` adapts a lazy
//       factory (`LazyTokenizationSupport`); `:434-438` `setTokensProvider`
//       (unknown language throws; a thenable goes through the factory path).
//   * Upstream unit tests `standalone/test/browser/standaloneLanguages.test.ts:
//     173-208` pin "tokens always start at index 0" and "tokens always start
//     after each other".
//
// The port's canonical token stream (`TokenizedToken`) is range-based: a
// token has `[startIndex, endIndex)` plus the canonical class `type`, the raw
// upstream `scope` string and the language `language` postfix. The adapter
// therefore mirrors `TokenizationSupportAdapter` as follows:
//
//   * the provider is called with the raw line and the state from the
//     previous line (the registry carries it, exactly like upstream);
//   * the first token is forced to start at 0, later starts are clamped to be
//     non-decreasing; a port-safety deviation also clamps starts into
//     `[0, line.length]` so the range-based token stream stays inside the
//     line (upstream keeps a start beyond the line end as-is);
//   * a token ends where the next token starts (or at `line.length` for the
//     last one), matching `LineTokens.convertToEndOffset`; a provider that
//     returns no tokens yields an empty token list for the line (upstream's
//     `LineTokens` count is 0 as well), not the null-tokenization fallback;
//   * a provider token's `scopes` string is the raw upstream token type. When
//     it is empty upstream emits `Token(start, '', languageId)`, recorded as
//     the port's unscoped `text` token (`type: 'text'`, empty `scope` and
//     `language`). Otherwise `scope` is the raw string; when it ends with
//     `.${tokenPostfix}` the canonical `type` is the prefix (e.g.
//     `string.key.json` -> type `string.key`, language `json`), otherwise
//     `type` is the whole string. `language` is the adapter's `tokenPostfix`:
//     the postfix of the language's previously registered support (e.g. `ts`
//     for TypeScript, `json` for JSON), elsewhere the language id itself.
//     Upstream instead sets `Token.language` to the language id for every
//     token; the port maps that onto its postfix convention (empty for
//     unscoped text, so `inspectTokenLanguage` reports the model language).
//   * `endState.equals(state)` reuses the incoming state instance, like the
//     upstream adapter's "try to save an object if possible".
//
// Encoded providers (`EncodedTokensProvider`, binary metadata) live in
// `encoded_tokens_provider.dart` (`MonacoEncodedTokensProvider`,
// `EncodedTokensProviderTokenizationSupport`). Both provider kinds share
// [MonacoTokenizationProvider], so the standalone
// `setTokensProvider`/`registerTokensProviderFactory` APIs accept upstream's
// `TokensProvider | EncodedTokensProvider` union. Monarch definitions
// (`setMonarchTokensProvider`, `MonarchTokenizer`) are NOT modelled: there is
// no Monarch compiler/lexer in the port. `setMonarchTokensProvider` is exposed
// as an explicit `UnsupportedError` stub and the gap is recorded in the
// audit.

import 'dart:async' show FutureOr;

import 'tokenization_types.dart';

/// 1:1: upstream `IToken` (`standaloneLanguages.ts:283-286`): one token of a
/// manual provider line, given by its start offset and its raw scopes string.
class MonacoProviderToken {
  const MonacoProviderToken({required this.startIndex, required this.scopes});

  /// Zero-based UTF-16 offset where the token starts. The upstream adapter
  /// forces the first token to 0 and later tokens to be non-decreasing.
  final int startIndex;

  /// The raw upstream token type (`keyword`, `string.key.json`, `comment`,
  /// `''` for unscoped text, ...). Used verbatim as `MonacoToken.scope`.
  final String scopes;

  @override
  String toString() => '$startIndex:$scopes';
}

/// 1:1: upstream `ILineTokens` (`standaloneLanguages.ts:288-295`): the tokens
/// of one line plus the state the next line starts with.
class MonacoLineTokens {
  const MonacoLineTokens({required this.tokens, required this.endState});

  final List<MonacoProviderToken> tokens;
  final TokenizerState endState;
}

/// Common supertype of the standalone manual token providers: a
/// [MonacoTokensProvider] (classic scopes) or a [MonacoEncodedTokensProvider]
/// (binary metadata). Upstream types `setTokensProvider` /
/// `TokensProviderFactory` with the union `TokensProvider |
/// EncodedTokensProvider`; Dart models that union with this base, which
/// carries only the `getInitialState()` both provider kinds expose.
abstract class MonacoTokenizationProvider {
  /// State passed to the provider for the first line.
  TokenizerState getInitialState();
}

/// Upstream `TokensProvider` (`standaloneLanguages.ts:329-341`): a "manual"
/// tokens provider.
///
/// ```dart
/// class MyProvider extends MonacoTokensProvider {
///   @override
///   TokenizerState getInitialState() => const MyState();
///   @override
///   MonacoLineTokens tokenize(String line, TokenizerState state) { ... }
/// }
/// ```
///
/// Register one with `monaco.languages.setTokensProvider(languageId, ...)` or
/// a lazy factory with
/// `monaco.languages.registerTokensProviderFactory(languageId, ...)`.
/// [TokenizerState] is the port's immutable state: [TokenizerState.clone] can
/// return `this` and [TokenizerState.equals] must compare by value.
abstract class MonacoTokensProvider extends MonacoTokenizationProvider {
  /// State passed to [tokenize] for the first line.
  @override
  TokenizerState getInitialState();

  /// Tokenizes [line] starting from [state] (the previous line's `endState`).
  MonacoLineTokens tokenize(String line, TokenizerState state);
}

/// Upstream `TokensProviderFactory` (`standaloneLanguages.ts:322-324`):
/// creates a manual provider (a [MonacoTokensProvider] or a
/// [MonacoEncodedTokensProvider]), possibly asynchronously and possibly
/// resolving to null ("no tokenizer for this language").
///
/// A factory is lazy: it is only invoked when the language's tokenization
/// support is requested (`Monaco.tokenize`/`tokenizeResult`, language rich
/// feature request, or an explicit `await monaco.tokenizers.getOrCreate(id)`),
/// and it is memoized (a second request does not re-invoke it). Resolving to
/// null leaves the language without a tokenizer (the null-tokenization
/// fallback applies) and marks the factory resolved (it is not retried).
typedef MonacoTokensProviderFactory =
    FutureOr<MonacoTokenizationProvider?> Function();

/// Adapts a manual [MonacoTokensProvider] to the registry's
/// [TokenizationSupport] (`standaloneLanguages.ts:149-280`,
/// `TokenizationSupportAdapter` + `_toClassicTokens` + `adaptTokenize`).
///
/// The port keeps the typed/classic token path here (`tokenizeLine`). The
/// encoded projection (`_toBinaryTokens`: metadata colours packed into
/// `[startIndex, metadata, ...]`) is not a method of this class: since wave140
/// the registry's `encodedSupportFor` wraps any classic support — including
/// this adapter — in a `ClassicEncodedTokenizationSupport`
/// (`classic_encoded_adapter.dart`) when a token theme is installed, and
/// `tokenizeEncodedLine` / `safeTokenizeEncodedLine` route through that
/// wrapper. The `TokenizationSupportAdapter._toBinaryTokens` loop (theme
/// scope match, balanced-brackets bit, equal-metadata dedupe, forced first /
/// non-decreasing starts) lives there.
class TokensProviderTokenizationSupport extends TokenizationSupport {
  TokensProviderTokenizationSupport({
    required this.languageId,
    required this.provider,
    required this.tokenPostfix,
  });

  @override
  final String languageId;

  /// The postfix recorded on this support's [TokenizedToken.language] (see
  /// the file header for how the adapter chooses it).
  @override
  final String tokenPostfix;

  final MonacoTokensProvider provider;

  /// `TokenizationSupportAdapter.getInitialState`: calls the provider each
  /// time (upstream does not cache it either).
  @override
  TokenizerState get initialState => provider.getInitialState();

  /// `TokenizationSupportAdapter.dispose` is a NOOP; kept so a lazy
  /// factory-created support can be disposed like upstream's.
  @override
  void dispose() {}

  /// `TokenizationSupportAdapter.adaptTokenize`: `adaptTokenize(language,
  /// actual, line, state)` then `_toClassicTokens(actualResult.tokens,
  /// language)`. Shared with the encoded adapter's optional classic `tokenize`
  /// path.
  static TokenizationLineResult adaptClassicLine({
    required String tokenPostfix,
    required MonacoLineTokens actualResult,
    required int lineLength,
    required TokenizerState state,
  }) {
    final List<TokenizedToken> tokens = toClassicTokens(
      actualResult.tokens,
      lineLength,
      tokenPostfix: tokenPostfix,
    );
    // Upstream `adaptTokenize`: try to save an object if possible.
    final TokenizerState endState = actualResult.endState.equals(state)
        ? state
        : actualResult.endState;
    return TokenizationLineResult(tokens: tokens, endState: endState);
  }

  /// `TokenizationSupportAdapter.tokenize`:
  /// `adaptTokenize(language, actual, line, state)` then
  /// `_toClassicTokens(actualResult.tokens, language)`.
  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      adaptClassicLine(
        tokenPostfix: tokenPostfix,
        actualResult: provider.tokenize(line, state),
        lineLength: line.length,
        state: state,
      );

  /// Upstream `TokenizationSupportAdapter._toClassicTokens` +
  /// `LineTokens.convertToEndOffset`: first start forced to 0, later starts
  /// forced to be non-decreasing, each token's exclusive end is the next
  /// token's normalized start (or the line end for the last one).
  static List<TokenizedToken> toClassicTokens(
    List<MonacoProviderToken> providerTokens,
    int lineLength, {
    required String tokenPostfix,
  }) {
    if (providerTokens.isEmpty) return const <TokenizedToken>[];
    final List<int> starts = List<int>.filled(providerTokens.length, 0);
    int previousStartIndex = 0;
    for (int i = 0; i < providerTokens.length; i++) {
      int startIndex = providerTokens[i].startIndex;
      if (i == 0) {
        // "Force first token to start at first index!"
        startIndex = 0;
      } else if (startIndex < previousStartIndex) {
        // "Force tokens to be after one another!"
        startIndex = previousStartIndex;
      }
      // Port-safety deviation: keep the range-based stream inside the line.
      startIndex = startIndex.clamp(0, lineLength);
      starts[i] = startIndex;
      previousStartIndex = startIndex;
    }
    final List<TokenizedToken> tokens = <TokenizedToken>[];
    for (int i = 0; i < providerTokens.length; i++) {
      final int startIndex = starts[i];
      final int endIndex = i + 1 < starts.length ? starts[i + 1] : lineLength;
      final String rawScopes = providerTokens[i].scopes;
      if (rawScopes.isEmpty) {
        // Upstream `Token(start, '', languageId)`: unscoped text.
        tokens.add(
          TokenizedToken(
            startIndex: startIndex,
            endIndex: endIndex,
            type: 'text',
          ),
        );
        continue;
      }
      String type = rawScopes;
      if (tokenPostfix.isNotEmpty &&
          rawScopes.endsWith('.$tokenPostfix') &&
          rawScopes.length > tokenPostfix.length + 1) {
        type = rawScopes.substring(
          0,
          rawScopes.length - tokenPostfix.length - 1,
        );
      }
      tokens.add(
        TokenizedToken(
          startIndex: startIndex,
          endIndex: endIndex,
          type: type,
          scope: rawScopes,
          language: tokenPostfix,
        ),
      );
    }
    return tokens;
  }
}
