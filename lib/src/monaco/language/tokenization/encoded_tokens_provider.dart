// Encoded manual tokens providers and their adapter to the port tokenization
// registry (`monaco.languages.setTokensProvider` /
// `monaco.languages.registerTokensProviderFactory` accepting an upstream
// `EncodedTokensProvider`, MON-CORE-01).
//
// Upstream reference (VS Code `bfbf12b35b9` = 1.148.0):
//   * `standalone/browser/standaloneLanguages.ts:115-139`
//       `EncodedTokenizationSupportAdapter implements ITokenizationSupport`:
//       `getInitialState()` forwards to the provider; `tokenizeEncoded(line,
//       hasEOL, state)` calls the provider and wraps the result in
//       `new EncodedTokenizationResult(result.tokens, [], result.endState)`;
//       `tokenize(line, hasEOL, state)` adapts the provider's optional classic
//       `tokenize` through
//       `TokenizationSupportAdapter.adaptTokenize(languageId, actual, line,
//       state)` when `typeof actual.tokenize === 'function'`, and throws
//       `Error('Not supported!')` otherwise; `dispose` is a NOOP.
//   * `:298-320` `IEncodedLineTokens { tokens: Uint32Array; endState: IState }`
//       — each token occupies two array indices: `2*i` startIndex,
//       `2*i + 1` metadata. Metadata packs the 8-bit language slot, 2-bit
//       standard token type, balanced-bracket bit, 4-bit font style and the
//       9-bit foreground/background colour ids (see
//       `textmate/encoded_token_attributes.dart`, the vscode-textmate value
//       type port).
//   * `:343-356` `EncodedTokensProvider { getInitialState();
//       tokenizeEncoded(line, state): IEncodedLineTokens;
//       tokenize?(line, state): ILineTokens }`.
//   * `:362-364` `isEncodedTokensProvider` (`'tokenizeEncoded' in provider`);
//       `:390-406` `createTokenizationSupportAdapter` picks the encoded
//       adapter for an encoded provider; `:408-421`
//       `registerTokensProviderFactory` and `:428-438` `setTokensProvider`
//       accept `TokensProvider | EncodedTokensProvider` (and a thenable of
//       either).
//   * `common/languages.ts:82-97` `EncodedTokenizationResult(tokens, fontInfo,
//       endState)`; `:116-127` `ITokenizationSupport.tokenizeEncoded`.
//   * `common/model/textModelTokens.ts:426-443` `safeTokenize`: calls
//       `tokenizeEncoded(text, hasEOL, state.clone())` and falls back to
//       `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)` on a
//       throw, then `LineTokens.convertToEndOffset(r.tokens, text.length)`.
//
// Port adaptations:
//   * `EncodedTokensProvider` is exposed as [MonacoEncodedTokensProvider] with
//     [MonacoEncodedLineTokens] as its `IEncodedLineTokens`. Both provider
//     kinds share [MonacoTokenizationProvider] so `setTokensProvider` and
//     `MonacoTokensProviderFactory` accept the upstream union.
//   * The optional classic `tokenize` is a method on the base class that
//     throws `UnsupportedError('Not supported!')`; a subclass that overrides
//     it is adapted through
//     [TokensProviderTokenizationSupport.adaptClassicLine] (same
//     forced-first-start / non-decreasing / end-at-next-start / state-reuse
//     rules as the classic adapter).
//   * `tokenizeEncoded` returns the port's [EncodedTokenizationResult] with the
//     provider's token list passed through unchanged (start-offset pairs, no
//     clamping or validation — upstream's encoded adapter validates neither),
//     an empty `fontInfo` and the provider's `endState` as-is (the upstream
//     encoded adapter does not do `endState.equals(state)` reuse).
//   * `safeTokenizeEncodedLine` is the port's `safeTokenize` seam and runs
//     `LineTokens.convertToEndOffset` on its result (end-offset pairs, last
//     offset == line length); `EncodedLineTokens` (`encoded_line_tokens.dart`)
//     ports the editor `LineTokens` representation over those pairs, and
//     `Monaco.colorize` / `Monaco.colorizeModelLine` tokenize every
//     registered support through `tokenizeEncoded` (encoded providers directly,
//     classic supports through `ClassicEncodedTokenizationSupport`) and render
//     the metadata class names, which is what upstream
//     `Colorizer._actualColorize` does.
//   * `Monaco.tokenize` / `tokenizeResult` on an encoded-only provider still
//     throw `UnsupportedError('Not supported!')` exactly like upstream
//     `monaco.editor.tokenize` (which calls `ITokenizationSupport.tokenize`,
//     not `tokenizeEncoded`). The safe classic paths keep their
//     `nullTokenize` fallback. Turning metadata back into scopes is impossible
//     without the editor token theme, so it is not faked.
//   * Since wave139 the model-level encoded store is ported as a contained
//     subset in `editor_view/text_model_tokens.dart`: `TextModelTokenization`
//     keeps `ModelLineEncodedTokens` (end-offset pairs + end state) per line
//     for an active `EncodedTokenizationSupport`, filled lazily through this
//     registry's `safeTokenizeEncodedLine` (`safeTokenize` semantics: line
//     limit, throwing provider / `initialState` fallback, state carry),
//     invalidated on edits, language switches, registry changes and
//     `resetTokenization`. `MonacoModel.tokenization` owns one and
//     `Monaco.colorizeModelLine` reads it (`forceTokenization` then
//     `getLineEncodedTokens`), so repeated calls reuse the cached prefix.
//   * Still unported: the typed `getLineTokens` store of an encoded provider
//     (it keeps the classic `ModelLineTokens` null-tokenization fallback) and
//     the editor renderer reading metadata (typed classic rendering remains).
//     Wave140 ports the classic `_toBinaryTokens` projection
//     (`classic_encoded_adapter.dart` / `token_theme.dart`;
//     `encodedSupportFor` wraps classic supports when a theme is installed)
//     and the `LineTokens` helpers on `EncodedLineTokens` (`inflate`,
//     `sliceAndInflate`, `sliceZeroCopy`, `withInserted`,
//     `getTokensInRange`, `getPresentation`, `getInlineStyle`). Wave141 uses
//     that wrapper for classic colorize / `colorizeModelLine` too and feeds it
//     into `TextModelTokenization`'s encoded store; the classic `tokenizeLine`
//     call also fills the typed store from the same provider call
//     (`tokenizeEncodedWithClassicResult`), so the editor renderer's
//     `getLineTokens` path keeps working with one call per line.

import '../../textmate/line_tokens.dart' show FontInfo;
import 'tokenization_types.dart';
import 'tokens_provider.dart';

/// 1:1: upstream `IEncodedLineTokens` (`standaloneLanguages.ts:298-320`): the
/// tokens of one line in binary metadata form plus the state the next line
/// starts with.
class MonacoEncodedLineTokens {
  const MonacoEncodedLineTokens({required this.tokens, required this.endState});

  /// Flat pairs `[startIndex, metadata, ...]`; token `i` starts at
  /// `tokens[2*i]` and its metadata word is `tokens[2*i + 1]`.
  final List<int> tokens;

  /// The tokenization end state. A pointer is held to this; a provider must
  /// not mutate it after returning it (`IEncodedLineTokens.endState`).
  final TokenizerState endState;
}

/// 1:1: upstream `EncodedTokensProvider` (`standaloneLanguages.ts:343-356`): a
/// "manual" provider of tokens, returning tokens in binary metadata form.
///
/// ```dart
/// class MyEncodedProvider extends MonacoEncodedTokensProvider {
///   @override
///   TokenizerState getInitialState() => const MyState();
///   @override
///   MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state) {
///     final metadata = EncodedTokenAttributes.set(
///       0,
///       languageId: encodedLanguageId,
///       tokenType: OptionalStandardTokenType.other,
///       fontStyle: FontStyle.none,
///       foreground: 1,
///       background: 2,
///     );
///     return MonacoEncodedLineTokens(
///       tokens: <int>[0, metadata],
///       endState: state,
///     );
///   }
/// }
/// ```
///
/// Register one with `monaco.languages.setTokensProvider(languageId, ...)` or
/// a lazy factory with
/// `monaco.languages.registerTokensProviderFactory(languageId, ...)`.
abstract class MonacoEncodedTokensProvider extends MonacoTokenizationProvider {
  /// State passed to [tokenizeEncoded] for the first line.
  @override
  TokenizerState getInitialState();

  /// Tokenizes [line] starting from [state] (the previous line's `endState`)
  /// and returns the flat `[startIndex, metadata, ...]` pairs.
  MonacoEncodedLineTokens tokenizeEncoded(String line, TokenizerState state);

  /// Upstream optional `tokenize?`: the classic (scopes) path. A subclass may
  /// override this to also serve `TokenizationSupport.tokenizeLine` /
  /// `Monaco.tokenize`; the base implementation throws the same
  /// `'Not supported!'` error upstream's `EncodedTokenizationSupportAdapter`
  /// throws when the optional method is absent.
  MonacoLineTokens tokenize(String line, TokenizerState state) {
    throw UnsupportedError('Not supported!');
  }
}

/// Adapts a manual [MonacoEncodedTokensProvider] to the registry's
/// [EncodedTokenizationSupport] (`standaloneLanguages.ts:115-139`,
/// `EncodedTokenizationSupportAdapter`).
///
/// * [initialState] calls `provider.getInitialState()` each time, like
///   upstream.
/// * [tokenizeEncoded] calls `provider.tokenizeEncoded(line, state)` and wraps
///   the result in an [EncodedTokenizationResult] with empty `fontInfo`
///   (`new languages.EncodedTokenizationResult(result.tokens, [],
///   result.endState)`).
/// * [tokenizeLine] calls `provider.tokenize(line, state)` and adapts it as a
///   classic line through [TokensProviderTokenizationSupport.adaptClassicLine];
///   an encoded-only provider throws `UnsupportedError('Not supported!')`.
/// * [dispose] is a NOOP, exactly like upstream's adapter.
class EncodedTokensProviderTokenizationSupport
    extends EncodedTokenizationSupport {
  EncodedTokensProviderTokenizationSupport({
    required this.languageId,
    required this.provider,
    required this.tokenPostfix,
  });

  @override
  final String languageId;

  /// The postfix recorded on classic tokens of the optional [tokenize] path
  /// (chosen by the standalone registry like for the classic adapter).
  @override
  final String tokenPostfix;

  final MonacoEncodedTokensProvider provider;

  /// `EncodedTokenizationSupportAdapter.getInitialState`: forwards to the
  /// provider each time (neither side caches it).
  @override
  TokenizerState get initialState => provider.getInitialState();

  /// `EncodedTokenizationSupportAdapter.dispose` is a NOOP; kept so a lazy
  /// factory-created support can be disposed like upstream's.
  @override
  void dispose() {}

  /// `EncodedTokenizationSupportAdapter.tokenize`: when the provider also has
  /// the optional classic `tokenize`, `adaptTokenize` turns it into a classic
  /// [TokenizationLineResult]; otherwise the provider's base `tokenize` throws
  /// `UnsupportedError('Not supported!')`, mirroring upstream's
  /// `throw new Error('Not supported!')`.
  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    return TokensProviderTokenizationSupport.adaptClassicLine(
      tokenPostfix: tokenPostfix,
      actualResult: provider.tokenize(line, state),
      lineLength: line.length,
      state: state,
    );
  }

  /// `EncodedTokenizationSupportAdapter.tokenizeEncoded`: the provider's
  /// `[startIndex, metadata, ...]` pairs and `endState` are passed through
  /// unchanged; `fontInfo` is empty (`[]`), like upstream.
  @override
  EncodedTokenizationResult tokenizeEncoded(String line, TokenizerState state) {
    final MonacoEncodedLineTokens result = provider.tokenizeEncoded(
      line,
      state,
    );
    return EncodedTokenizationResult(
      tokens: result.tokens,
      fontInfo: const <FontInfo>[],
      endState: result.endState,
    );
  }
}
