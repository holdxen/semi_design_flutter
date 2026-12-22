// Classic tokenization support -> encoded metadata stream (`_toBinaryTokens`),
// MON-CORE-01 wave140.
//
// Upstream reference (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/standalone/browser/standaloneLanguages.ts:209-238`
//       `TokenizationSupportAdapter._toBinaryTokens(languageIdCodec, tokens)`:
//       for every classic token `{ startIndex, scopes }`:
//
//         const metadata = tokenTheme.match(languageId, t.scopes)
//           | MetadataConsts.BALANCED_BRACKETS_MASK;
//         if (resultLen > 0 && result[resultLen - 1] === metadata) continue;
//         // first token forced to start at 0, later starts at least the
//         // previous start ("prevent issues stemming from a buggy external
//         // tokenizer")
//         result[resultLen++] = startIndex;
//         result[resultLen++] = metadata;
//
//       adjacent tokens whose metadata is equal collapse into one; the result
//       is the flat start-offset layout `[startIndex, metadata, ...]`.
//   * `:240-264` `TokenizationSupportAdapter.tokenizeEncoded`: calls the
//       classic provider's `tokenize`, runs `_toBinaryTokens` with
//       `languageIdCodec.encodeLanguageId(this._languageId)` and the current
//       `standaloneThemeService.getColorTheme().tokenTheme`, reuses the
//       incoming state when `endState.equals(state)` (the same state-saving
//       step as `adaptTokenize`) and returns
//       `EncodedTokenizationResult(tokens, [], endState)`.
//   * `:390-406` `createTokenizationSupportAdapter`: a classic `TokensProvider`
//       (and the standalone `MonarchTokenizer`) becomes a
//       `TokenizationSupportAdapter` that has BOTH `tokenize` and
//       `tokenizeEncoded`; the encoded colorizer (`colorizer.ts:182-222`) and
//       the model token store always call `tokenizeEncoded`, so every classic
//       language has an encoded stream upstream.
//   * `:173-208` the two upstream `_toBinaryTokens` tests ("tokens always
//       start at index 0", "tokens always start after each other") live in
//       `standalone/test/browser/standaloneLanguages.test.ts`; they use a
//       `MockTokenTheme` that returns
//       `((counter++) << FOREGROUND_OFFSET) | (languageId << LANGUAGEID_OFFSET)`.
//
// Port layout: the port's typed built-in tokenizers (`JsonTokenizer`,
// `ScriptTokenizer`, `CssTokenizer`, `HtmlTokenizer`, `PlaintextTokenizer`)
// and the classic manual-provider adapter (`TokensProviderTokenizationSupport`)
// only implement `TokenizationSupport.tokenizeLine` and emit
// `TokenizedToken`s (`TokenizedToken.scope` is exactly the upstream `t.scopes`
// string, empty for unscoped text). [ClassicEncodedTokenizationSupport] wraps
// any such support: its `tokenizeEncoded` runs `toBinaryTokens` over the
// classic line result with the registry's current [TokenThemeResolver] and
// encoded-language-id encoder. `LanguageTokenizationRegistry.encodedSupportFor`
// creates/caches one adapter per language once a token theme is installed (the
// port counterpart of `standaloneThemeService.getColorTheme().tokenTheme`).
//
// Fidelity notes / port adaptations:
//   * `TokenizedToken.startIndex` was already normalized by the classic
//     support (the port's classic adapter forces the first start to 0 and
//     makes later starts non-decreasing and inside the line, as
//     `TokenizationSupportAdapter._toClassicTokens` does plus the documented
//     line-length clamp). `toBinaryTokens` re-applies upstream's first-start /
//     non-decreasing rules to whatever list it receives (so the upstream
//     "buggy provider" tests can be reproduced with hand-built tokens).
//   * Every token gets the adapter language's encoded id in bits 0-7, like
//     upstream `_toBinaryTokens`; the port's typed built-in tokenizers do not
//     carry a per-token language codec yet, so embedded-language tokens
//     (`tag.css` in HTML) also carry the host language id. Their scope string
//     still contains the embedded postfix, so theme matching is unaffected.
//   * A classic support gets an encoded adapter only when the registry has a
//     [TokenThemeResolver] (`Monaco` installs `TokenTheme.fromRawTheme` of the
//     current standalone theme); a registry with no theme keeps returning null
//     from `encodedSupportFor` for classic supports (the upstream theme
//     service always has one).
//   * Wave141: `Monaco.colorize` / `colorizeModelLine` use this adapter for
//     classic supports too (`encodedSupportFor` is non-null whenever the
//     facade's theme is installed), matching upstream `Colorizer._actualColorize`
//     which calls `tokenizeEncoded` for every support and renders
//     `mtk<foreground>` + font classes. `TextModelTokenization` likewise reads
//     the wrapper into its encoded store for classic supports
//     (`_classicEncodedWrapper`), and fills the typed store from the same
//     classic `tokenize` call (`tokenizeEncodedWithClassicResult`) so the
//     typed editor renderer keeps its one-call-per-line stream.

import '../../textmate/encoded_token_attributes.dart';
import 'token_theme.dart';
import 'tokenization_types.dart';

/// 1:1: `TokenizationSupportAdapter._toBinaryTokens` on the port's classic
/// token list (`TokenizedToken.scope` = upstream `t.scopes`).
///
/// Returns the start-offset layout `[startIndex, metadata, ...]`:
///
///  * `metadata = tokenTheme.match(languageId, token.scope) |
///    EncodedTokenAttributes.balancedBracketsMask` — the theme supplies the
///    font-style / foreground / background ids, the standard token type bits
///    (`comment`/`string`/`regex`/`regexp` words in the scope string) and the
///    language slot (`languageId`);
///  * adjacent tokens whose metadata is equal are skipped (the first token of
///    such a run is kept; compare is against the previous *kept* metadata);
///  * the first token's start index is forced to 0; a later start below the
///    previous one is raised to the previous start. A start beyond the line
///    end is kept as given, exactly like upstream.
///
/// An empty token list yields an empty result (no `[line.length, ...]` pair is
/// synthesized; that is `LineTokens.convertToEndOffset`'s job on the consumer
/// side).
List<int> toBinaryTokens(
  List<TokenizedToken> tokens, {
  required int languageId,
  required TokenThemeResolver tokenTheme,
}) {
  final List<int> result = <int>[];
  int previousStartIndex = 0;
  for (int i = 0, len = tokens.length; i < len; i++) {
    final TokenizedToken t = tokens[i];
    final int metadata =
        tokenTheme.match(languageId, t.scope) |
        EncodedTokenAttributes.balancedBracketsMask;
    if (result.isNotEmpty && result[result.length - 1] == metadata) {
      // same metadata
      continue;
    }

    int startIndex = t.startIndex;

    // Prevent issues stemming from a buggy external tokenizer.
    if (i == 0) {
      // Force first token to start at first index!
      startIndex = 0;
    } else if (startIndex < previousStartIndex) {
      // Force tokens to be after one another!
      startIndex = previousStartIndex;
    }

    result
      ..add(startIndex)
      ..add(metadata);

    previousStartIndex = startIndex;
  }
  return result;
}

/// Adapts any classic [TokenizationSupport] (typed built-in tokenizer or
/// [TokensProviderTokenizationSupport]) to the registry's
/// [EncodedTokenizationSupport] contract, i.e. upstream
/// `TokenizationSupportAdapter.tokenizeEncoded` + `_toBinaryTokens`.
///
/// * [languageId] is the registry key the support was registered under (the
///   adapter's `this._languageId` upstream): the encoded language id and the
///   metadata language slot are derived from it via the registry's encoder.
/// * [classicSupport] remains the registered support: `supportFor` still
///   returns it and the classic `tokenize` / typed model store keep using its
///   `tokenizeLine`; this adapter only adds the encoded projection returned by
///   `encodedSupportFor` / `tokenizeEncodedLine` / `safeTokenizeEncodedLine`.
/// * `tokenizeLine` delegates to [classicSupport] (the `TokenizationSupport`
///   read path stays the classic one).
/// * `initialState` forwards to [classicSupport]'s getter each time (upstream
///   `getInitialState()` forwards to the actual provider, no caching).
/// * `dispose` is a NOOP, like upstream `TokenizationSupportAdapter.dispose`
///   (the registry owns the classic support's lifetime).
///
/// The theme and the language-id encoder are read through callbacks on every
/// `tokenizeEncoded` call, so a theme switch / colour-map override / language
/// registry change is reflected without rebuilding the adapter (upstream reads
/// `standaloneThemeService.getColorTheme().tokenTheme` and
/// `languageService.languageIdCodec` on each `tokenizeEncoded` too). If the
/// theme is cleared after the adapter was obtained, `tokenizeEncoded` throws a
/// [StateError] rather than producing metadata with wrong/unset colour ids.
class ClassicEncodedTokenizationSupport extends EncodedTokenizationSupport {
  ClassicEncodedTokenizationSupport({
    required this.languageId,
    required this.classicSupport,
    required this.tokenThemeProvider,
    required this.encodeLanguageId,
  });

  /// The language id the support is registered under (registry key), used for
  /// `languageIdCodec.encodeLanguageId(this._languageId)` and therefore the
  /// metadata language slot and `tokenTheme.match(languageId, scope)`.
  @override
  final String languageId;

  /// The wrapped classic support (`TokenizationSupportAdapter._actual`).
  final TokenizationSupport classicSupport;

  /// Reads the registry's current token theme on every `tokenizeEncoded` call
  /// (`standaloneThemeService.getColorTheme().tokenTheme`).
  final TokenThemeResolver? Function() tokenThemeProvider;

  /// `languageId -> encoded language id` (`languageIdCodec.encodeLanguageId`);
  /// the registry's current encoder is read on every call.
  final int Function(String languageId) encodeLanguageId;

  /// The wrapped support's token postfix.
  @override
  String get tokenPostfix => classicSupport.tokenPostfix;

  /// `TokenizationSupportAdapter.getInitialState`: forwards to the classic
  /// support (which forwards to its provider) each time.
  @override
  TokenizerState get initialState => classicSupport.initialState;

  /// `TokenizationSupportAdapter.tokenize`: the classic line result.
  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      classicSupport.tokenizeLine(line, state);

  /// Upstream `TokenizationSupportAdapter.dispose` is a NOOP; the adapter does
  /// not own the classic support.
  @override
  void dispose() {}

  /// Port seam: runs the classic tokenizer once and returns BOTH the classic
  /// line result and the encoded result produced from it.
  ///
  /// Upstream `TokenizationSupportAdapter.tokenizeEncoded`
  /// (`standaloneLanguages.ts:240-264`) calls `this._actual.tokenize` once and
  /// keeps only the encoded stream. The port keeps a typed model store next
  /// to the encoded one (the Flutter editor renderer reads typed
  /// `TokenizedToken`s), so `TextModelTokenization` fills both projections
  /// from this single classic call: same provider call count and same end
  /// state as upstream's one `tokenizeEncoded` per line.
  ///
  /// The classic result is the raw `classicSupport.tokenizeLine` result (the
  /// typed store keeps its tokens/endState unchanged); the encoded result is
  /// the exact `tokenizeEncoded` shape: `toBinaryTokens` start-offset pairs
  /// with the theme and encoder read at call time, the incoming [state]
  /// reused when `endState.equals(state)`, and an empty `fontInfo`.
  ({TokenizationLineResult classic, EncodedTokenizationResult encoded})
  tokenizeEncodedWithClassicResult(String line, TokenizerState state) {
    final TokenThemeResolver? tokenTheme = tokenThemeProvider();
    if (tokenTheme == null) {
      throw StateError(
        'No token theme is installed for the classic tokenization adapter '
        'of "$languageId"',
      );
    }
    final TokenizationLineResult actualResult = classicSupport.tokenizeLine(
      line,
      state,
    );
    final List<int> tokens = toBinaryTokens(
      actualResult.tokens,
      languageId: encodeLanguageId(languageId),
      tokenTheme: tokenTheme,
    );

    final TokenizerState endState = actualResult.endState.equals(state)
        ? state
        : actualResult.endState;

    return (
      classic: actualResult,
      encoded: EncodedTokenizationResult(tokens: tokens, endState: endState),
    );
  }

  /// 1:1: `TokenizationSupportAdapter.tokenizeEncoded(line, hasEOL, state)`:
  ///
  /// 1. run the classic `tokenizeLine(line, state)` (`_actual.tokenize`);
  /// 2. `toBinaryTokens` with `encodeLanguageId(languageId)` and the current
  ///    `tokenTheme` (`_toBinaryTokens`), returning start-offset pairs;
  /// 3. reuse the incoming [state] instance when the result's end state
  ///    equals it (`endState.equals(state)`), like `adaptTokenize` /
  ///    `tokenizeEncoded`'s "try to save an object if possible";
  /// 4. wrap in [EncodedTokenizationResult] with an empty `fontInfo` (`[]`).
  @override
  EncodedTokenizationResult tokenizeEncoded(String line, TokenizerState state) {
    return tokenizeEncodedWithClassicResult(line, state).encoded;
  }
}
