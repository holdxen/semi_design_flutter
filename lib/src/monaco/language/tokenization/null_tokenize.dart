// Upstream `nullTokenize` / `nullTokenizeEncoded` (MON-F-59).
//
// Monaco has no tokenizer for most language ids. Upstream layers this fallback
// in three places:
//
//   * `common/languages/nullTokenize.ts`
//       `nullTokenize(languageId, state)` returns one token at offset 0 whose
//       type is the empty string and whose language is the language id;
//       `nullTokenizeEncoded(languageId, state)` packs the same information
//       into one 32-bit token (StandardTokenType.Other, FontStyle.None, default
//       foreground/background, no balanced-bracket bit) and returns the given
//       state (`NullState` when the caller had none).
//   * `standalone/browser/standaloneEditor.ts`
//       `getSafeTokenizationSupport(languageId)` returns the registered
//       support, else `{ getInitialState: () => NullState,
//         tokenize: (line, hasEOL, state) => nullTokenize(languageId, state) }`,
//       so `monaco.editor.tokenize(text, languageId)` never sees a null
//       support: it `splitLines(text)` and gets one token for every line,
//       including empty lines.
//   * `common/model/textModelTokens.ts`
//       `safeTokenize` uses the support when there is one, else
//       `nullTokenizeEncoded`, and then `LineTokens.convertToEndOffset` extends
//       the single token to the line end. The model therefore always reports a
//       token stream: one token covering the whole line, classified `Other`,
//       with no bracket information. Bracket-pair colorization and the
//       indentation context consume that stream.
//
// The registry itself (`common/tokenizationRegistry.ts`) still returns null for
// an unknown language; only consumers are shielded. This port keeps the same
// split: `LanguageTokenizationRegistry.supportFor`/`tokenize`/`tokenizeLine`
// keep their "is a real tokenizer registered?" null result, and the `safe*`
// members mirror the upstream consumer-facing fallbacks above.
//
// Canonical mapping used here (see `tokenization_types.dart`):
//   * upstream's empty token type (`''`) is recorded as `text`;
//   * an unscoped token keeps `scope`/`language` empty (the port stores token
//     postfixes, not language ids), and `inspectTokenLanguage` maps it back to
//     the editor's language id — exactly what upstream's `Token.language` is;
//   * a token covers a range, so upstream's start-offset-only token is
//     normalised to `[0, lineLength)`, like `convertToEndOffset`;
//   * `StandardTokenType.Other` is what `inspectTokenTypeForScope('text', '')`
//     derives, and no bracket/balanced-bracket information is attached.

import 'tokenization_types.dart';

/// Canonical token type recorded for upstream's empty (`''`) token type.
///
/// Upstream `nullTokenize` emits `new Token(0, '', languageId)`; the port
/// records unscoped tokens as `text` (see `tokenization_types.dart`).
const String nullTokenizeTokenType = 'text';

/// 1:1: upstream `NullState` (`common/languages/nullTokenize.ts`).
///
/// `nullTokenize` always returns the state it was given, and
/// `getSafeTokenizationSupport().getInitialState()` is this state, so every
/// line of an unregistered document starts and ends in it. `equals` accepts any
/// [NullTokenizeState] (the const constructor canonicalises the singleton).
class NullTokenizeState extends TokenizerState {
  const NullTokenizeState();

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) => other is NullTokenizeState;

  @override
  bool operator ==(Object other) => other is NullTokenizeState;

  @override
  int get hashCode => (NullTokenizeState).hashCode;

  @override
  String toString() => 'NullTokenizeState()';
}

/// The single token upstream `nullTokenize` emits for a line of [lineLength].
///
/// Upstream returns `Token(0, '', languageId)` without an end offset and lets
/// `LineTokens.convertToEndOffset(tokens, text.length)` close it, so the token
/// covers `[0, lineLength)`. Even an empty line gets exactly one zero-length
/// token (upstream never returns an empty token list here).
TokenizedToken nullTokenizeToken(int lineLength) => TokenizedToken(
  startIndex: 0,
  endIndex: lineLength,
  type: nullTokenizeTokenType,
);

/// 1:1: upstream `nullTokenize(languageId, state)`.
///
/// Returns one token at offset 0, extended to [lineLength], and the very same
/// [state] (upstream returns its input state unchanged, which is
/// [NullTokenizeState] for the safe support below).
TokenizationLineResult nullTokenize(
  String languageId,
  TokenizerState state,
  int lineLength,
) => TokenizationLineResult(
  tokens: <TokenizedToken>[nullTokenizeToken(lineLength)],
  endState: state,
);

/// 1:1: the fallback object upstream `getSafeTokenizationSupport` returns for
/// a language without a registered tokenization support.
///
/// It is a normal [TokenizationSupport], so dependents (bracket-pair
/// colorization, indentation context, tokenized documents) can tokenize
/// unconditionally instead of branching on a null support.
class NullTokenizationSupport extends TokenizationSupport {
  const NullTokenizationSupport(this.languageId);

  @override
  final String languageId;

  @override
  String get tokenPostfix => '';

  @override
  NullTokenizeState get initialState => const NullTokenizeState();

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) =>
      nullTokenize(languageId, state, line.length);
}

/// 1:1: `monaco.editor.tokenize(text, languageId)` for a language with no
/// registered tokenizer.
///
/// Mirrors upstream's loop over `splitLines(text)` with the safe support: one
/// token for every line, including empty lines, in the unchanged
/// [NullTokenizeState]. Lines are split on `\n` like
/// `LanguageTokenizationRegistry.tokenize`, so a document keeps the same line
/// structure whether or not a tokenizer is registered (CR-only line breaks are
/// a recorded deviation shared with the registered path).
TokenizedDocument nullTokenizeDocument(
  String text, {
  required String languageId,
}) {
  final List<String> lines = text.split('\n');
  final List<TokenizedLine> tokenized = <TokenizedLine>[];
  const NullTokenizeState state = NullTokenizeState();
  int startOffset = 0;
  for (int i = 0; i < lines.length; i++) {
    final String line = lines[i];
    tokenized.add(
      TokenizedLine(
        lineNumber: i + 1,
        startOffset: startOffset,
        text: line,
        tokens: <TokenizedToken>[nullTokenizeToken(line.length)],
        endState: state,
      ),
    );
    startOffset += line.length + 1;
  }
  return TokenizedDocument(languageId: languageId, lines: tokenized);
}
