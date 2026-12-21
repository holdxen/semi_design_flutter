// `editor.maxTokenizationLineLength` (MON-F-59).
//
// Upstream skips tokenization of long lines on the two tokenizer paths the
// editor uses:
//
//   * `standalone/common/monarch/monarchLexer.ts:480` (`tokenize`) and `:489`
//     (`tokenizeEncoded`):
//       `if (line.length >= this._maxTokenizationLineLength) return
//        nullTokenize(this._languageId, lineState);`
//     `MonarchTokenizer` reads `editor.maxTokenizationLineLength` from the
//     configuration service when it is constructed (`:430`) and updates it on
//     configuration change (`:434-437`). The standalone construction option is
//     declared in `standalone/browser/standaloneCodeEditor.ts:151`, and
//     `standaloneServices.ts:801-820` (`updateConfigurationService`) forwards
//     it to the configuration service's `editor.maxTokenizationLineLength`.
//   * `workbench/services/textMate/browser/tokenizationSupport/
//     tokenizationSupportWithLineLimit.ts:40`:
//       `if (line.length >= this._maxTokenizationLineLength.get()) return
//        nullTokenizeEncoded(this._encodedLanguageId, state);`
//     `TokenizationSupportWithLineLimit` wraps the TextMate tokenization
//     support; the observable value is read from
//     `editor.maxTokenizationLineLength` in
//     `textMateTokenizationFeatureImpl.ts:305`.
//
// The key is an integer configuration option with a default of 20000
// (`common/config/editorConfigurationSchema.ts:94-98`: `default: 20_000`). It
// is *not* one of the 180 `EditorOption` keys in the option reference (it is a
// configuration-schema / standalone-construction option, not an
// `editorOptions.ts` option), which is why `monacoStandaloneOptionSpecs` in
// `options_registry.dart` keeps it separate from `monacoOptionSpecs`.
//
// In both branches the fallback is the null tokenization: one `Other` token
// covering the whole line, and — importantly — the *incoming* state is
// returned unchanged (`nullTokenize(this._languageId, lineState)` /
// `nullTokenizeEncoded(encodedLanguageId, state)`), so the next line resumes
// from the state before the skipped line. `line.length` is the UTF-16 length,
// like Dart's `String.length`.
//
// The threshold is `>=`: a line whose length equals the limit is already
// skipped. `monarch.test.ts:400-431` (upstream
// "microsoft/monaco-editor#3025: Check maxTokenizationLineLength before
// tokenizing") sets the limit to 4 and expects `'ham'` (3) to be tokenized and
// `'hamham'` (6) to become upstream's empty-type token.

import 'null_tokenize.dart';
import 'tokenization_types.dart';

/// Upstream default of `editor.maxTokenizationLineLength`
/// (`editorConfigurationSchema.ts:94`: `default: 20_000`).
const int kDefaultMaxTokenizationLineLength = 20000;

/// Whether [line] is too long to be tokenized under [maxTokenizationLineLength].
///
/// 1:1: `line.length >= maxTokenizationLineLength` — upstream skips a line at
/// the limit, not only above it (`monarchLexer.ts:480/489`,
/// `tokenizationSupportWithLineLimit.ts:40`).
bool isTokenizationLineTooLong(String line, int maxTokenizationLineLength) =>
    line.length >= maxTokenizationLineLength;

/// 1:1: `TokenizationSupportWithLineLimit`
/// (`workbench/services/textMate/browser/tokenizationSupport/
/// tokenizationSupportWithLineLimit.ts`).
///
/// Wraps [actual] and returns [nullTokenize] for a line whose length is at or
/// above [maxTokenizationLineLength]. The port's registry applies the same
/// threshold at its own tokenization seam (the `LanguageTokenizationRegistry`
/// methods and `TextModelTokenization`); this wrapper is the reusable piece for
/// a caller that holds a raw [TokenizationSupport] and still needs the
/// configured limit.
class TokenizationSupportWithLineLimit extends TokenizationSupport {
  const TokenizationSupportWithLineLimit({
    required this.actual,
    required this.maxTokenizationLineLength,
  });

  /// The wrapped tokenizer.
  final TokenizationSupport actual;

  /// `editor.maxTokenizationLineLength`; a line with
  /// `line.length >= maxTokenizationLineLength` is not tokenized.
  final int maxTokenizationLineLength;

  @override
  String get languageId => actual.languageId;

  @override
  String get tokenPostfix => actual.tokenPostfix;

  @override
  TokenizerState get initialState => actual.initialState;

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    if (isTokenizationLineTooLong(line, maxTokenizationLineLength)) {
      // `nullTokenizeEncoded(encodedLanguageId, state)`: one whole-line
      // `Other` token, input state unchanged.
      return nullTokenize(actual.languageId, state, line.length);
    }
    return actual.tokenizeLine(line, state);
  }
}

/// Tokenizes [line] with a raw [support] while honoring
/// [maxTokenizationLineLength].
///
/// Upstream's consumers that hold a raw support do not apply the threshold
/// themselves: `inspectTokens.ts`'s `_tokenizationSupport` and
/// `bracketPairsImpl.ts`'s `model.tokenization.getLineTokens` obtain the
/// support from `TokenizationRegistry`, and the threshold lives inside the
/// registered tokenizer (`MonarchTokenizer.tokenize` / `tokenizeEncoded`,
/// `monarchLexer.ts:480/489`; workbench TextMate supports are wrapped by
/// `TokenizationSupportWithLineLimit`, `tokenizationSupportWithLineLimit.ts:40`).
/// The port's registry stores the raw supports and checks the threshold at its
/// own seams, so a caller that read the support through
/// `LanguageTokenizationRegistry.supportFor` must apply the same rule here.
///
/// `line.length >= maxTokenizationLineLength` yields upstream's
/// `nullTokenize` result: one whole-line `Other` (`text`) token and [state]
/// returned unchanged, so the next line resumes from the state before the
/// skipped line. Shorter lines are tokenized by [support].
TokenizationLineResult tokenizeLineWithLineLimit({
  required TokenizationSupport support,
  required String line,
  required TokenizerState state,
  required int maxTokenizationLineLength,
}) {
  return TokenizationSupportWithLineLimit(
    actual: support,
    maxTokenizationLineLength: maxTokenizationLineLength,
  ).tokenizeLine(line, state);
}
