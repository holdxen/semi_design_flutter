// Token-type gates of upstream
// `AutoClosingOpenCharTypeOperation.getAutoClosingPair`
// (`src/vs/editor/common/cursor/cursorTypeEditOperations.ts:215-330`).
//
// Wave130/132 enforced `CharacterPair.notIn` from a scope-prefix
// approximation derived from a full-document `safeTokenize` per checked pair
// (`inspectTokenTypeForScope`). Upstream instead:
//
//   1. refuses to auto-close when the caret line is not cheap to tokenize
//      (`model.tokenization.isCheapToTokenize(lineNumber)`, "Do not force
//      tokenization"; see the recorded short-line catch-up deviation below);
//   2. forces only that line (`model.tokenization.forceTokenization`) and reads
//      its tokens (`getLineTokens`);
//   3. checks `pair.shouldAutoClose(scopedLineTokens, ...)` — the standard
//      token type of the character before the caret
//      (`languageConfiguration.ts:348-357`);
//   4. when the pair has `notIn` (or any pair with a neutral character),
//      probes `model.tokenization.getTokenTypeIfInsertingCharacter(
//      lineNumber, beforeColumn, neutralCharacter)` — the type of the token at
//      the *inserted* character — and checks `pair.isOK(tokenType)`
//      (`languageConfiguration.ts:335-346`). This models issue #132912: a
//      quote that would close a string must not auto-close even when the
//      character before the caret is `Other`.
//
// References (VS Code `bfbf12b35b9`):
//   * `common/model/tokens/tokenizerSyntaxTokenBackend.ts:301-312` and
//     `common/model/tokens/tokenizationTextModelPart.ts:213-217` —
//     `getTokenTypeIfInsertingCharacter(lineNumber, column, character)` forces
//     the line, reads the line's start state, inserts `character` at
//     `position.column - 1` into the line text, `safeTokenize`s the modified
//     line from that start state and returns the standard token type at
//     `position.column - 1` (the inserted character).
//   * `common/model/textModelTokens.ts:77-103` — the concrete probe:
//     `getStartState(lineNumber)` (`null` → `Other`), line text rebuilt as
//     `lineContent.substring(0, column - 1) + character + lineContent.substring(column - 1)`,
//     an empty token stream → `Other`, else
//     `lineTokens.getStandardTokenType(lineTokens.findTokenIndexAtOffset(column - 1))`.
//   * `common/model/textModelTokens.ts:124-139` — `isCheapToTokenize`: the line
//     is cheap when it is already accurate, or it is the first invalid line and
//     its length is below `CHEAP_TOKENIZATION_LENGTH_LIMIT` (2048).
//   * `common/languages/supports/tokenization.ts:250-267` —
//     `toStandardTokenType(tokenType)` matches `\b(comment|string|regex|regexp)\b`
//     anywhere in the token scope (not only as a prefix).
//   * `common/languages/languageConfiguration.ts:335-389` — `isOK` and
//     `findNeutralCharacter` (`[0-9]`, then `[a-z]`, then `[A-Z]`, excluding
//     characters that appear in `open` or `close`).
//
// The port's bound model tokenization (`ITextModel.tokenization`) is used when
// the controller has an attached view model whose `TextModelTokenization` has
// a real support. Headless controllers (tests, hosts without a view) have no
// model token store, so the same line start-state walk is done against the
// controller's `LanguageTokenizationRegistry` via `safeTokenizeLine` — only
// lines 1..caretLine, never the rest of the document. The bound model path
// consults upstream's `isCheapToTokenize`; the registry fallback has no token
// store to consult, so it treats lines 1..caretLine-1 as already tokenized and
// applies the same `CHEAP_TOKENIZATION_LENGTH_LIMIT` test to the caret line
// before touching the tokenizer.
//
// Encoded-only providers (wave184): upstream's single model store IS the
// encoded one, so both halves of `getTokenTypeIfInsertingCharacter` read it —
// `getStartState` comes from the encoded state store
// (`TextModelTokenization.getStartStateFromEncodedStore`, the port mirror of
// `textModelTokens.ts:35-37`/`:271-274`) and the probe re-tokenizes through
// `safeTokenize` -> `tokenizeEncoded` (`:426-443`) instead of the classic
// `tokenizeLine` an encoded-only provider does not implement. The headless
// registry walk keeps its recorded classic fallback (no model store).
//
// Cheap-guard deviation (recorded): upstream's `getAutoClosingPair` returns
// null when `isCheapToTokenize` is false ("Do not force tokenization") because
// its background tokenizer normally advances the valid prefix. The port has
// no background tokenizer, so after an edit to line 1 even line 2 is briefly
// "not cheap" and auto-closing would stop working until something else
// tokenized line 1 (the wave132 multi-line input test regressed that way).
// Both paths therefore still refuse a caret line at/above the 2048 cheap
// limit without calling the tokenizer, but when a shorter line is not cheap
// only because the invalid prefix has not been computed yet they catch up to
// the caret line (`forceTokenization(lineNumber)` on the model, or the
// registry walk), never tokenizing later lines.
//
// Without a tokenizer every line is `Other` (upstream null tokenization:
// `isCheapToTokenize` is true, both token checks pass because `isOK(Other)` is
// always true).

import '../editor_view/text_model_tokens.dart'
    show
        languageIdOfTokenPostfix,
        ModelLineTokens,
        TextModelTokenization,
        findLineTokenIndexAtOffset,
        kCheapTokenizationLengthLimit;
import '../language/auto_closing.dart' as auto_closing;
import '../language/language_configuration.dart';
import '../language/tokenization/encoded_line_tokens.dart'
    show EncodedLineTokens;
import '../language/tokenization/line_limit.dart'
    show isTokenizationLineTooLong, tokenizeLineWithLineLimit;
import '../language/tokenization/null_tokenize.dart'
    show nullTokenize, nullTokenizeEncoded, nullTokenizeToken;
import '../language/tokenization/tokenization_registry.dart';
import '../language/tokenization/tokenization_types.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textmate/encoded_token_attributes.dart'
    show EncodedTokenAttributes, StandardTokenType;

/// Upstream `STANDARD_TOKEN_TYPE_REGEXP` (`tokenization.ts:249`).
final RegExp _standardTokenTypePattern = RegExp(
  r'\b(comment|string|regex|regexp)\b',
);

/// 1:1: `toStandardTokenType(tokenType)` (`tokenization.ts:250-267`).
///
/// Matches the words anywhere in the token type/scope with word boundaries —
/// the port's `TokenizedToken.scope` is the upstream token type including the
/// language postfix (`comment.line.js`, `string.quoted`, `regexp.ts`, ...), so
/// this replaces the wave130 `inspectTokenTypeForScope` prefix check for the
/// auto-closing gate. Returns the labels
/// [isAutoCloseAllowedInTokenType] consumes: `'comment'`, `'string'`,
/// `'regex'` or `'other'`.
String standardTokenTypeOfToken(TokenizedToken token) {
  final String tokenType = token.scope.isNotEmpty ? token.scope : token.type;
  final RegExpMatch? match = _standardTokenTypePattern.firstMatch(tokenType);
  if (match == null) return 'other';
  switch (match.group(1)) {
    case 'comment':
      return 'comment';
    case 'string':
      return 'string';
    case 'regex':
    case 'regexp':
      return 'regex';
  }
  return 'other';
}

/// `lineTokens.getStandardTokenType(lineTokens.findTokenIndexAtOffset(offset))`
/// (`textModelTokens.ts:95-99`). An empty token stream (upstream
/// `lineTokens.getCount() === 0`) is `Other`.
///
/// [offset] is a 0-based UTF-16 offset into the line (may be `-1` at column 1;
/// upstream's `findIndexInTokensArray` resolves negative offsets to the first
/// token, as does [findLineTokenIndexAtOffset]).
String standardTokenTypeAtOffset(List<TokenizedToken> tokens, int offset) {
  if (tokens.isEmpty) return 'other';
  return standardTokenTypeOfToken(
    tokens[findLineTokenIndexAtOffset(tokens, offset)],
  );
}

/// Computes the token-type gates of upstream `getAutoClosingPair` for one
/// caret position. Per-call, no state: the bound model tokenization owns the
/// token/state cache and its edit/language invalidation.
class AutoClosingTokenTypeGate {
  const AutoClosingTokenTypeGate({
    required this.document,
    required this.languageId,
    this.modelTokenization,
    this.registry,
  });

  /// The document whose line text is tokenized.
  final Document document;

  /// The controller's current language id, used by the registry fallback.
  final String languageId;

  /// The attached projection's `ITextModel.tokenization`, or null headless.
  final TextModelTokenization? modelTokenization;

  /// The controller's `TokenizationRegistry`, used when there is no bound
  /// model tokenization with a real support.
  final LanguageTokenizationRegistry? registry;

  /// Whether typing the last character of [pair.open] at [position] passes
  /// upstream's token gates:
  ///
  /// 1. upstream's cheap tokenization limit: a caret line at/above
  ///    `CHEAP_TOKENIZATION_LENGTH_LIMIT` is refused without forcing (see the
  ///    file-level note on the port's short-line catch-up);
  /// 2. `pair.shouldAutoClose(...)` — the token at `column - 2` (the character
  ///    before the caret) must be allowed by `notIn`;
  /// 3. `pair.findNeutralCharacter()` → `getTokenTypeIfInsertingCharacter` →
  ///    `pair.isOK(type)` — the token at the neutral character inserted at
  ///    `column - 1` must be allowed by `notIn`.
  ///
  /// Returns true when there is no tokenizer (all tokens are `Other`).
  bool allows(CharacterPair pair, Position position) {
    final _CaretLineTokenization line = _caretLine(position.lineNumber);
    if (line.notCheap) return false;
    final List<TokenizedToken>? rawTokens = line.tokens;
    if (rawTokens == null) return true; // No tokenizer: Other everywhere.
    // The encoded store's decode already applied upstream's `_massageTokens`
    // folds with the exact 8-bit language-slot comparison (wave182), so the
    // empty-line fold must not run over it again — the same rule
    // `_boundLineTokens` applies (`monaco_editor_controller.dart:14594-14605`,
    // wave182); the typed store read and the headless walk keep the fold
    // (idempotent with the store since wave182 / needed headless).
    final List<TokenizedToken> tokens = line.storeFolded
        ? rawTokens
        : _emptyLineTokens(position.lineNumber, rawTokens);

    // `StandardAutoClosingPairConditional.shouldAutoClose` reads the token at
    // `column - 2` (the character before the caret; negative offsets resolve
    // to the first token).
    final String beforeCaretType = standardTokenTypeAtOffset(
      tokens,
      position.column - 2,
    );
    if (!auto_closing.isAutoCloseAllowedInTokenType(pair, beforeCaretType)) {
      return false;
    }

    final String? neutralCharacter = auto_closing.findNeutralCharacter(pair);
    if (neutralCharacter == null) return true;
    final String probeType = _tokenTypeIfInsertingCharacter(
      position,
      neutralCharacter,
      line.startState,
      // The line came from the ENCODED store, so the model is encoded-only
      // and the probe must re-tokenize through `tokenizeEncoded` exactly like
      // upstream's `safeTokenize` (`textModelTokens.ts:426-443`).
      encodedOnly: line.storeFolded,
    );
    return auto_closing.isAutoCloseAllowedInTokenType(pair, probeType);
  }

  /// Upstream's model token store read of a ZERO-LENGTH caret line
  /// (`src/vs/editor/common/tokens/contiguousTokensStore.ts`): `_massageTokens`
  /// (`:55-85`) collapses a line whose text length is 0 to `EMPTY_LINE_TOKENS`
  /// unless its first token carries a *different* language id
  /// (`hasDifferentLanguageId`, `:57-67` — the embedded-region escape), and
  /// `getTokens` (`:39-56`) reads that marker back as ONE default `Other`
  /// token (`:247-257`), so `shouldAutoClose`/`isOK` see `Other` there even
  /// when the carried tokenizer state says the line sits inside a block
  /// comment or string.
  ///
  /// The headless registry walk has no store to fold the stream, so this
  /// normalizes the gate's own read to the same value — the exact mirror of
  /// `_ElectricLineTokensReader._emptyLineTokens`
  /// (`monaco_editor_controller.dart:14501-14544`, wave181), sharing
  /// [languageIdOfTokenPostfix] for the `hasDifferentLanguageId` test. The
  /// bound-model path already receives the store's folded read
  /// (`getLineTokensWithoutTokenizing`), making this idempotent there; the
  /// bound ENCODED read (wave183) skips it entirely (`storeFolded`) because
  /// its decode applies the same folds with the exact language-slot
  /// comparison this postfix-based test can only approximate.
  ///
  /// Non-empty lines are returned unchanged (upstream folds only zero-length
  /// lines), `null` ("no tokenizer") never reaches this method, and the
  /// neutral-character probe re-tokenizes the *modified* — therefore
  /// non-empty — line, which upstream reads from the tokenizer without a
  /// store fold (`textModelTokens.ts:77-103`).
  List<TokenizedToken> _emptyLineTokens(
    int lineNumber,
    List<TokenizedToken> tokens,
  ) {
    if (document.getLineContent(lineNumber).isNotEmpty) return tokens;
    if (tokens.isNotEmpty &&
        languageIdOfTokenPostfix(tokens.first.language, languageId, registry) !=
            languageId) {
      return tokens;
    }
    return <TokenizedToken>[nullTokenizeToken(0)];
  }

  /// `model.tokenization.forceTokenization(lineNumber)` + `getLineTokens`, or
  /// the registry line walk. `tokens == null` means "no tokenizer".
  _CaretLineTokenization _caretLine(int lineNumber) {
    final TextModelTokenization? model = modelTokenization;
    final TokenizationSupport? modelSupport = model?.tokenizationSupport;
    if (model != null && modelSupport != null) {
      return _caretLineFromModel(model, modelSupport, lineNumber);
    }
    final LanguageTokenizationRegistry? registry = this.registry;
    if (registry == null) return const _CaretLineTokenization();
    final TokenizationSupport? support = registry.supportFor(languageId);
    if (support == null) return const _CaretLineTokenization();
    return _caretLineFromRegistry(registry, support, lineNumber);
  }

  /// Bound model tokenization (`ITextModel.tokenization`):
  /// `isCheapToTokenize` → `forceTokenization` → state/token read.
  ///
  /// `forceTokenization` tokenizes the invalid prefix through [lineNumber]
  /// (only when cheap, or for a short line that has not been reached yet:
  /// the port's no-background-tokenizer catch-up) and the following read is
  /// the pure store read (`getLineTokensWithoutTokenizing`); later lines are
  /// never tokenized.
  ///
  /// The token read goes to the model's ENCODED store first (wave183): an
  /// encoded-only provider fills only that store (`forceTokenization` →
  /// `_ensureEncodedValidThrough`), while upstream's single model store IS
  /// the encoded one (`safeTokenize` → `tokenizeEncoded` →
  /// `ContiguousTokensStore`), so a typed-only read would report the default
  /// whole-line `Other` stream and never reject a comment/string line. Null
  /// means "the typed store holds the tokens" (classic dual projection, no
  /// encoded store, or a line beyond the encoded prefix) and the typed read
  /// follows — the identical pattern `_boundLineTokens` applies to the
  /// electric gate (`monaco_editor_controller.dart:14594-14605`, wave182).
  _CaretLineTokenization _caretLineFromModel(
    TextModelTokenization model,
    TokenizationSupport support,
    int lineNumber,
  ) {
    try {
      if (!model.isCheapToTokenize(lineNumber)) {
        // Upstream "Do not force tokenization" for a line at/above the cheap
        // length limit: return null from `getAutoClosingPair`.
        if (document.getLineContent(lineNumber).length >=
            kCheapTokenizationLengthLimit) {
          return const _CaretLineTokenization(notCheap: true);
        }
        // A shorter line is not cheap only because the invalid prefix has not
        // been computed yet; catch up through the caret line (the port has no
        // background tokenizer). Later lines stay untouched.
      }
      model.forceTokenization(lineNumber);
      final ModelLineTokens? fromEncoded = model
          .getLineTokensFromEncodedStoreWithoutTokenizing(lineNumber);
      final ModelLineTokens lineTokens =
          fromEncoded ?? model.getLineTokensWithoutTokenizing(lineNumber);
      // `TokenizerWithStateStoreAndTextModel.getTokenTypeIfInsertingCharacter`
      // reads `getStartState(position.lineNumber)` from the STATE store
      // (`textModelTokens.ts:35-37` -> `TrackingTokenizationStateStore.
      // getStartState` `:271-274`). For an ENCODED-only provider that state
      // lives in the encoded store (wave184: the typed store is never filled
      // by `forceTokenization` and read back null beyond line 1), so the
      // probe gets the encoded start state via
      // `getStartStateFromEncodedStore`; a classic support keeps the typed
      // store read (line 1 = the support's initial state, later lines the
      // previous cached line's end state).
      final TokenizerState? startState = fromEncoded != null
          ? model.getStartStateFromEncodedStore(lineNumber)
          : lineNumber == 1
          ? support.initialState
          : model.getLineTokensWithoutTokenizing(lineNumber - 1).endState;
      return _CaretLineTokenization(
        tokens: lineTokens.tokens,
        startState: startState,
        storeFolded: fromEncoded != null,
      );
    } catch (_) {
      // A tokenizer whose `getInitialState()` throws is treated as no
      // tokenizer upstream (`initializeTokenization`); the null tokenization
      // yields `Other`, which `isOK` always allows.
      return const _CaretLineTokenization();
    }
  }

  /// Registry fallback for headless controllers: tokenize only lines
  /// `1..lineNumber` via `safeTokenizeLine` (line limit + null-tokenization
  /// fallback + carried state), keeping the start state of [lineNumber] for
  /// the neutral-character probe. This is the upstream state-store walk with
  /// the prefix assumed already tokenized; the rest of the document is never
  /// touched.
  _CaretLineTokenization _caretLineFromRegistry(
    LanguageTokenizationRegistry registry,
    TokenizationSupport support,
    int lineNumber,
  ) {
    final String targetLine = document.getLineContent(lineNumber);
    if (targetLine.length >= kCheapTokenizationLengthLimit) {
      // Upstream `isCheapToTokenize`: the first invalid line is only cheap
      // while shorter than 2048; the model path above has the real store, the
      // fallback applies the same limit to the caret line.
      return const _CaretLineTokenization(notCheap: true);
    }
    TokenizerState state;
    try {
      state = support.initialState;
    } catch (_) {
      return const _CaretLineTokenization();
    }
    for (int current = 1; current <= lineNumber; current++) {
      final TokenizerState startState = state;
      final TokenizationLineResult result = registry.safeTokenizeLine(
        document.getLineContent(current),
        languageId: languageId,
        state: state,
      );
      if (current == lineNumber) {
        return _CaretLineTokenization(
          tokens: result.tokens,
          startState: startState,
        );
      }
      state = result.endState;
    }
    return const _CaretLineTokenization();
  }

  /// 1:1: `TokenizerWithStateStoreAndTextModel.getTokenTypeIfInsertingCharacter`
  /// (`textModelTokens.ts:77-103`) for the modified line.
  String _tokenTypeIfInsertingCharacter(
    Position position,
    String character,
    TokenizerState? startState, {
    required bool encodedOnly,
  }) {
    if (startState == null) return 'other';
    final int lineNumber = position.lineNumber;
    final String lineContent = document.getLineContent(lineNumber);
    // Upstream `position.column - 1` is the 0-based insert offset; the
    // validated position's line is `lineNumber`.
    final int offset = (position.column - 1).clamp(0, lineContent.length);
    final String text =
        lineContent.substring(0, offset) +
        character +
        lineContent.substring(offset);
    final List<TokenizedToken> tokens = _tokenizeProbeLine(
      text,
      startState,
      encodedOnly: encodedOnly,
    );
    if (tokens.isEmpty) return 'other';
    // Upstream `lineTokens.findTokenIndexAtOffset(position.column - 1)` — the
    // inserted neutral character's offset in the modified text.
    return standardTokenTypeAtOffset(tokens, offset);
  }

  /// Tokenizes the modified line from the cached line start state, applying
  /// the same line limit / safe fallback as the line's own tokenization.
  ///
  /// With [encodedOnly] (the caret line came from the ENCODED store, i.e. the
  /// provider is encoded-only) the bound branch routes through upstream's
  /// `safeTokenize` (`textModelTokens.ts:426-443`), which ALWAYS calls
  /// `tokenizeEncoded`: the classic `support.tokenizeLine` of an encoded-only
  /// provider throws `UnsupportedError` and the old `nullTokenize` fallback
  /// answered whole-line `Other` where upstream answers the decoded encoded
  /// token (wave184). The headless registry walk is unchanged (it has no
  /// model store; recorded port fallback).
  List<TokenizedToken> _tokenizeProbeLine(
    String text,
    TokenizerState startState, {
    required bool encodedOnly,
  }) {
    final TextModelTokenization? model = modelTokenization;
    final TokenizationSupport? support = model?.tokenizationSupport;
    if (model != null && support != null) {
      if (encodedOnly && support is EncodedTokenizationSupport) {
        return _tokenizeProbeLineEncoded(model, support, text, startState);
      }
      final LanguageTokenizationRegistry? boundRegistry =
          model.tokenizationRegistry;
      final String modelLanguageId = model.model.languageId;
      try {
        final TokenizationLineResult result = boundRegistry != null
            ? tokenizeLineWithLineLimit(
                support: support,
                line: text,
                state: startState,
                maxTokenizationLineLength: boundRegistry
                    .maxTokenizationLineLengthFor(modelLanguageId),
              )
            : support.tokenizeLine(text, startState);
        return result.tokens;
      } catch (_) {
        // Upstream `safeTokenize` catch branch: `nullTokenizeEncoded`.
        return nullTokenize(modelLanguageId, startState, text.length).tokens;
      }
    }
    final LanguageTokenizationRegistry? registry = this.registry;
    if (registry == null) return const <TokenizedToken>[];
    return registry
        .safeTokenizeLine(text, languageId: languageId, state: startState)
        .tokens;
  }

  /// The probe's `safeTokenize` (`textModelTokens.ts:426-443`) for an
  /// ENCODED-only provider: `tokenizeEncoded` (never the classic
  /// `tokenizeLine`), the registry seam's line limit / catch fallback when
  /// the bound registry owns the support, `nullTokenizeEncoded` otherwise,
  /// and `LineTokens.convertToEndOffset(tokens, text.length)` on the result
  /// — exactly what upstream runs before `new LineTokens(r.tokens, ...)`
  /// (`:94-96`).
  List<TokenizedToken> _tokenizeProbeLineEncoded(
    TextModelTokenization model,
    EncodedTokenizationSupport support,
    String text,
    TokenizerState startState,
  ) {
    final String modelLanguageId = model.model.languageId;
    final LanguageTokenizationRegistry? boundRegistry =
        model.tokenizationRegistry;
    final int encodedLanguageId =
        model.encodedLanguageIdEncoder?.call(modelLanguageId) ?? 0;
    final EncodedTokenizationResult result;
    if (boundRegistry != null &&
        identical(boundRegistry.encodedSupportFor(modelLanguageId), support)) {
      // The registry seam is `safeTokenize` itself (line limit, state
      // defaulting, catch fallback) and already returns end-offset pairs.
      result = boundRegistry.safeTokenizeEncodedLine(
        text,
        languageId: modelLanguageId,
        encodedLanguageId: encodedLanguageId,
        state: startState,
      );
    } else {
      EncodedTokenizationResult raw;
      try {
        if (boundRegistry != null &&
            isTokenizationLineTooLong(
              text,
              boundRegistry.maxTokenizationLineLengthFor(modelLanguageId),
            )) {
          raw = nullTokenizeEncoded(encodedLanguageId, startState);
        } else {
          raw = support.tokenizeEncoded(text, startState);
        }
      } catch (_) {
        // Upstream `safeTokenize`'s catch branch: `onUnexpectedError(e)` then
        // `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`.
        raw = nullTokenizeEncoded(encodedLanguageId, startState);
      }
      // `LineTokens.convertToEndOffset(r.tokens, text.length)`.
      raw = EncodedTokenizationResult(
        tokens: EncodedLineTokens.endOffsetTokens(raw.tokens, text.length),
        fontInfo: raw.fontInfo,
        endState: raw.endState,
      );
      result = raw;
    }
    return _typedTokensForProbe(result.tokens);
  }

  /// Decodes the probe's end-offset pairs `[endOffset, metadata, ...]` into
  /// the typed stream [standardTokenTypeAtOffset] reads — the same decode
  /// `TextModelTokenization._typedTokensFromEncoded` performs for store
  /// reads, WITHOUT the store folds: upstream feeds `r.tokens` straight into
  /// `new LineTokens(...)` (`textModelTokens.ts:94-96`), and the modified
  /// line is never empty. An empty stream is `[]`, which the caller reads as
  /// `Other` (upstream `lineTokens.getCount() === 0`); a trailing half pair
  /// is ignored like upstream's `length >>> 1` pair count.
  List<TokenizedToken> _typedTokensForProbe(List<int> pairs) {
    if (pairs.isEmpty) return const <TokenizedToken>[];
    final List<TokenizedToken> result = <TokenizedToken>[];
    int start = 0;
    for (int i = 0; i + 1 < pairs.length; i += 2) {
      final int end = pairs[i];
      result.add(
        TokenizedToken(
          startIndex: start,
          endIndex: end,
          type: _standardTypeNameOfEncodedSlot(
            EncodedTokenAttributes.getTokenType(pairs[i + 1]),
          ),
        ),
      );
      start = end;
    }
    return result;
  }

  /// The typed `type` for an encoded `StandardTokenType` slot — the same
  /// mapping `TextModelTokenization._standardTokenTypeName` applies to store
  /// reads: `comment` / `string` / `regex` match the gate's
  /// `\b(comment|string|regex|regexp)\b` pattern, `Other` is the port's
  /// canonical `text` (`text_model_tokens.dart:1134-1145`).
  static String _standardTypeNameOfEncodedSlot(int standardTokenType) {
    switch (standardTokenType) {
      case StandardTokenType.comment:
        return 'comment';
      case StandardTokenType.string:
        return 'string';
      case StandardTokenType.regEx:
        return 'regex';
      default:
        return 'text';
    }
  }
}

/// Result of tokenizing the caret line (or refusing to force it).
class _CaretLineTokenization {
  const _CaretLineTokenization({
    this.tokens,
    this.startState,
    this.notCheap = false,
    this.storeFolded = false,
  });

  /// The caret line's tokens; `null` means "no tokenizer" (Other everywhere).
  final List<TokenizedToken>? tokens;

  /// Tokenizer state at the start of the caret line, used for the neutral
  /// character probe; null when unavailable (probe returns `Other`).
  final TokenizerState? startState;

  /// The caret line is at/above `CHEAP_TOKENIZATION_LENGTH_LIMIT`: upstream
  /// (`isCheapToTokenize` false) returns null without forcing tokenization.
  final bool notCheap;

  /// The tokens came from a store read that already applied upstream's
  /// `_massageTokens` folds with the exact 8-bit language-slot comparison
  /// (the encoded store decode, wave183), so [AutoClosingTokenTypeGate]'s
  /// `_emptyLineTokens` must not run over them again — the rule
  /// `_boundLineTokens` applies (`monaco_editor_controller.dart:14594-14605`,
  /// wave182). False for the typed store read (its fold is idempotent with
  /// the store since wave182) and for the headless walk (no store to fold).
  ///
  /// It also flags an ENCODED-only provider (the caret line's tokens came
  /// from the encoded store, wave184): the neutral-character probe then
  /// re-tokenizes through `tokenizeEncoded` (`safeTokenize`,
  /// `textModelTokens.ts:426-443`) and reads its start state from the
  /// encoded state store instead of the classic/typed path.
  final bool storeFolded;
}
