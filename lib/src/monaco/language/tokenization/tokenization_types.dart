// Language tokenization core for the standalone Monaco port (MON-CORE-09).
//
// Upstream Monaco tokenizes through a per-language `TokensProvider`:
//
//   getInitialState() -> IState
//   tokenize(line, state?) -> { tokens: { startIndex, scopes }[], endState }
//
// The standalone `Monaco.tokenize` facade is line-oriented like upstream:
// the document is split on `\n`, each line is tokenized with the state left
// by the previous line, and the resulting flat `MonacoToken` list is a
// projection of the per-line token streams.
//
// This library models that contract in Dart:
//   * [TokenizationSupport] is a language tokenizer (languageId -> support);
//   * [TokenizerState] is an immutable, comparable line-to-line state;
//   * [TokenizedToken] carries the canonical token class (`keyword`,
//     `delimiter.parenthesis`, `string.key`, `text`, ...) plus the upstream
//     scope with the language postfix (`keyword.ts`, `tag.css`, ...);
//   * [LanguageTokenizationRegistry] maps language ids to supports and exposes
//     upstream's safe accessors (`safeSupportFor` / `safeTokenize`), which fall
//     back to `nullTokenize` for an unregistered language instead of pretending
//     a generic tokenizer is the language tokenizer.
//   * manual token providers (`MonacoTokensProvider`,
//     `MonacoEncodedTokensProvider` and their adapters) and the encoded
//     `[startIndex, metadata, ...]` path ([EncodedTokenizationResult]) live in
//     `tokens_provider.dart` / `encoded_tokens_provider.dart`; see
//     `encodedSupportFor` / `tokenizeEncodedLine` / `safeTokenizeEncodedLine`
//     on the registry. `safeTokenizeEncodedLine` is the upstream `safeTokenize`
//     seam and returns end-offset pairs; the editor `LineTokens`
//     representation over them (`EncodedLineTokens`, with
//     `convertToEndOffset`, metadata getters and `getClassName`) lives in
//     `encoded_line_tokens.dart` and feeds `Monaco.colorize` /
//     `Monaco.colorizeModelLine` for every registered support. The model-level
//     encoded store (`ModelLineEncodedTokens` in
//     `editor_view/text_model_tokens.dart`) wraps those pairs together with
//     the tokenizer end state and is what `Monaco.colorizeModelLine` caches
//     per model.
//   * classic supports (typed builtins and the classic manual-provider
//     adapter) get their encoded projection from
//     `ClassicEncodedTokenizationSupport` in `classic_encoded_adapter.dart`:
//     `encodedSupportFor` returns that `EncodedTokenizationSupport` wrapper
//     when the registry has a `TokenTheme` (installed by `Monaco` from the
//     current standalone theme), and `tokenizeEncodedLine` /
//     `safeTokenizeEncodedLine` route through it. Wave141 switches
//     `Monaco.colorize` / `Monaco.colorizeModelLine` to that encoded wrapper
//     for classic supports too (upstream `Colorizer._actualColorize` calls
//     `tokenizeEncoded` for every support) and feeds it into
//     `TextModelTokenization`'s encoded store.
//
// Built-in language definitions live under `lib/src/monaco/languages/`.

import 'dart:collection';

import '../../textmate/line_tokens.dart' show FontInfo;

/// Immutable tokenizer state carried from one line to the next.
///
/// Upstream `IState` exposes `clone()` and `equals()` because its states are
/// mutated in place. Dart states here are immutable value objects, so
/// [clone] may return the same instance; [equals] must compare by value.
abstract class TokenizerState {
  const TokenizerState();

  /// Upstream `IState.clone()`: returns an equivalent state.
  TokenizerState clone();

  /// Upstream `IState.equals()`: value equality.
  bool equals(TokenizerState other);
}

/// One token within a line, in canonical form.
///
/// * [type] is the language-agnostic token class used by `Monaco.tokenize`
///   and `colorize`: the token scope with the scenario language's postfix
///   stripped (`delimiter.parenthesis`, `string.key`, ...). Upstream's
///   unscoped token (`''`) is recorded as `text`.
/// * [scope] is the upstream token type including the language postfix
///   (`keyword.ts`, `string.key.json`, `tag.css`, ...). It is empty for
///   unscoped text.
/// * [language] is the postfix of the token's language (`ts`, `json`, `css`,
///   ...), or empty for unscoped text. Tokens from an embedded language keep
///   their own postfix, so [type] equals [scope] for them.
class TokenizedToken {
  const TokenizedToken({
    required this.startIndex,
    required this.endIndex,
    required this.type,
    this.scope = '',
    this.language = '',
  });

  final int startIndex;
  final int endIndex;
  final String type;
  final String scope;
  final String language;

  @override
  bool operator ==(Object other) =>
      other is TokenizedToken &&
      other.startIndex == startIndex &&
      other.endIndex == endIndex &&
      other.type == type &&
      other.scope == scope &&
      other.language == language;

  @override
  int get hashCode => Object.hash(startIndex, endIndex, type, scope, language);

  @override
  String toString() =>
      '$startIndex-$endIndex:$type${scope.isEmpty ? '' : '[$scope]'}';
}

/// Result of tokenizing one line: its tokens and the state after the line.
class TokenizationLineResult {
  const TokenizationLineResult({required this.tokens, required this.endState});

  final List<TokenizedToken> tokens;
  final TokenizerState endState;
}

/// 1:1: upstream `EncodedTokenizationResult` (`common/languages.ts:82-97`).
///
/// The encoded counterpart of [TokenizationLineResult]: [tokens] is a flat
/// `[startIndex, metadata, ...]` list where each metadata int packs the 8-bit
/// language-id slot, standard token type, balanced-bracket bit, font style and
/// colour ids (see `textmate/encoded_token_attributes.dart`), [fontInfo] the
/// theme's font overrides and [endState] the state for the next line.
/// `nullTokenizeEncoded` (`null_tokenize.dart`) produces this shape with one
/// `Other` token at offset 0; the TextMate `Grammar.tokenizeLine2` metadata
/// stream is the same `[start, metadata]` layout.
class EncodedTokenizationResult {
  const EncodedTokenizationResult({
    required this.tokens,
    required this.endState,
    this.fontInfo = const <FontInfo>[],
  });

  /// Flat pairs `[startIndex, metadata, ...]` on the provider / raw
  /// `tokenizeEncoded` path. `safeTokenizeEncodedLine` runs
  /// `LineTokens.convertToEndOffset`, so ITS result carries
  /// `[endOffset, metadata, ...]` pairs instead (last offset == line length);
  /// see `EncodedLineTokens.fromEncodedResult` for wrapping either into the
  /// editor `LineTokens` representation.
  final List<int> tokens;

  /// Font overrides for the line (`IFontToken[]` upstream), empty for the null
  /// tokenization.
  final List<FontInfo> fontInfo;

  final TokenizerState endState;
}

/// A language tokenizer: `languageId -> tokenization support`.
///
/// Implementations are registered in a [LanguageTokenizationRegistry]. The
/// contract mirrors upstream `TokensProvider`:
/// * [initialState] is the state before the first line;
/// * [tokenizeLine] receives the state at the start of the line (never a
///   state produced by a different support) and returns the tokens covering
///   that line plus the state for the next line.
abstract class TokenizationSupport {
  const TokenizationSupport();

  /// The language id this support tokenizes (e.g. `typescript`, `json`).
  String get languageId;

  /// The upstream token postfix without the dot (`ts`, `json`, `css`, ...),
  /// or empty when tokens have no postfix (plaintext).
  String get tokenPostfix;

  /// State before the first line.
  TokenizerState get initialState;

  /// Tokenizes one line (without its trailing `\n`).
  TokenizationLineResult tokenizeLine(String line, TokenizerState state);

  /// Releases the support (`IDisposable` in upstream's concrete tokenizer
  /// implementations: `MonarchTokenizer`, `TokenizationSupportWithLineLimit`,
  /// the standalone adapters, ...). Upstream's `ITokenizationSupport`
  /// interface itself has no `dispose`; `LazyTokenizationSupport.dispose`
  /// calls it on the resolved support, so the port gives every support this
  /// no-op default. The typed supports and the manual-provider adapter have
  /// nothing to release.
  void dispose() {}
}

/// A [TokenizationSupport] that can also emit upstream's encoded token stream
/// (`ITokenizationSupport.tokenizeEncoded`, `common/languages.ts:116-127`).
///
/// In the port the encoded manual-provider adapter
/// (`EncodedTokensProviderTokenizationSupport`, adapting a
/// `MonacoEncodedTokensProvider`) implements this directly. A classic support
/// (typed builtin tokenizer or classic manual-provider adapter) only emits
/// scopes (`tokenizeLine`); `LanguageTokenizationRegistry.encodedSupportFor`
/// wraps it in `ClassicEncodedTokenizationSupport` — upstream
/// `TokenizationSupportAdapter.tokenizeEncoded` / `_toBinaryTokens` with the
/// token theme's colour ids — once a token theme is installed (`Monaco`
/// installs the current standalone theme's `TokenTheme`), so the registry's
/// encoded accessors expose an [EncodedTokenizationSupport] for it too.
/// `Monaco.colorize` / `colorizeModelLine` and the model token store
/// (`TextModelTokenization`'s encoded cache) consume this encoded path for
/// every registered support: an [EncodedTokenizationSupport] directly, or a
/// classic support through this wrapper (wave141 switched the colorizer and
/// the classic model store from the typed path to the encoded stream).
abstract class EncodedTokenizationSupport extends TokenizationSupport {
  const EncodedTokenizationSupport();

  /// Upstream `ITokenizationSupport.tokenizeEncoded(line, hasEOL, state)`:
  /// the `[startIndex, metadata, ...]` pairs (start-offset based, metadata
  /// packed via `EncodedTokenAttributes`) and the state for the next line.
  EncodedTokenizationResult tokenizeEncoded(String line, TokenizerState state);
}

/// Base class for supports whose state type is [S].
///
/// The registry always feeds back the state returned by the same support, so
/// the cast is safe; if a caller passes a foreign state (for example a fresh
/// document or a manually constructed state), the support starts from
/// [initialState] instead of throwing.
abstract class StatefulTokenizationSupport<S extends TokenizerState>
    extends TokenizationSupport {
  const StatefulTokenizationSupport();

  @override
  S get initialState;

  @override
  TokenizationLineResult tokenizeLine(String line, TokenizerState state) {
    final S typed = state is S ? state : initialState;
    return tokenizeLineWithState(line, typed);
  }

  /// Tokenizes [line] starting from [state] of this support's own state type.
  TokenizationLineResult tokenizeLineWithState(String line, S state);
}

/// Collector used by tokenizers to emit scoped tokens and have gaps filled.
///
/// Supports emit only the tokens they recognize (matching upstream, where
/// gaps between token offsets are unscoped text). [build] fills every
/// uncovered character range with a `text` token, so the returned stream
/// covers the line contiguously, and merges adjacent tokens that share the
/// same type and scope (upstream line tokens are merged the same way, which
/// is why `"hi"` is one `string` token rather than quote/content/quote).
class TokenLineBuilder {
  TokenLineBuilder({
    required this.line,
    required this.defaultPostfix,
    this.mergeAdjacent = true,
  });

  /// The line being tokenized.
  final String line;

  /// Token postfix of the language being tokenized (`ts`, `json`, ...);
  /// empty when tokens have no postfix.
  final String defaultPostfix;

  /// Whether adjacent tokens with the same canonical type and scope are
  /// merged into one token.
  ///
  /// Monarch-based languages (TypeScript, JavaScript, CSS, HTML) merge
  /// consecutive same-scope emissions, so this defaults to true. The JSON
  /// tokenizer is *not* Monarch-based and emits adjacent delimiters/comments
  /// as separate tokens upstream (for example `}}`), so it disables merging.
  /// Embedded tokens added via [addEmbedded] are never merged.
  final bool mergeAdjacent;

  final List<TokenizedToken> _tokens = <TokenizedToken>[];

  /// Adds a token covering `[startIndex, endIndex)`.
  ///
  /// [type] is the token class without postfix (`keyword`,
  /// `delimiter.parenthesis`, ...). [postfix] overrides [defaultPostfix] for
  /// embedded-language tokens; an embedded token keeps its own postfix in the
  /// canonical [TokenizedToken.type] (`tag.css`) so it cannot be confused
  /// with a token of the host language.
  ///
  /// Tokens must be added in non-overlapping, non-decreasing order.
  void add(
    int startIndex,
    int endIndex,
    String type, {
    String? postfix,
    bool merge = true,
  }) {
    if (endIndex <= startIndex) return;
    if (startIndex < 0 || endIndex > line.length) {
      throw StateError(
        'token range $startIndex-$endIndex is outside the line '
        '(length ${line.length})',
      );
    }
    if (type.isEmpty) {
      throw StateError('token type must not be empty at $startIndex-$endIndex');
    }
    final String languagePostfix = postfix ?? defaultPostfix;
    final bool unscoped = type == 'text' || languagePostfix.isEmpty;
    final String scope = unscoped ? '' : '$type.$languagePostfix';
    final String canonicalType = unscoped
        ? 'text'
        : (languagePostfix == defaultPostfix ? type : scope);
    final String language = unscoped ? '' : languagePostfix;

    if (_tokens.isNotEmpty) {
      final TokenizedToken previous = _tokens.last;
      if (startIndex < previous.endIndex) {
        throw StateError(
          'overlapping tokens: ${previous.startIndex}-${previous.endIndex} '
          'and $startIndex-$endIndex',
        );
      }
      if (merge &&
          mergeAdjacent &&
          startIndex == previous.endIndex &&
          previous.type == canonicalType &&
          previous.scope == scope &&
          previous.language == language) {
        _tokens[_tokens.length - 1] = TokenizedToken(
          startIndex: previous.startIndex,
          endIndex: endIndex,
          type: canonicalType,
          scope: scope,
          language: language,
        );
        return;
      }
    }
    _tokens.add(
      TokenizedToken(
        startIndex: startIndex,
        endIndex: endIndex,
        type: canonicalType,
        scope: scope,
        language: language,
      ),
    );
  }

  /// Adds a token from an embedded tokenizer, preserving its language
  /// postfix. Unscoped child tokens are skipped so the host fills them as
  /// plain text.
  void addEmbedded(
    int startIndex,
    int endIndex,
    String type, {
    required String postfix,
  }) {
    if (type == 'text') return;
    // Upstream Monarch appends embedded-language tokens raw instead of
    // running them through the host's same-type merge, so never merge here.
    add(startIndex, endIndex, type, postfix: postfix, merge: false);
  }

  /// Whether any token has been added (used to avoid building empty lines).
  bool get isEmpty => _tokens.isEmpty;

  /// Fills uncovered ranges with `text` tokens and returns the final stream.
  List<TokenizedToken> build() {
    if (line.isEmpty) return const <TokenizedToken>[];
    final List<TokenizedToken> result = <TokenizedToken>[];
    int cursor = 0;
    for (final TokenizedToken token in _tokens) {
      if (token.startIndex > cursor) {
        result.add(
          TokenizedToken(
            startIndex: cursor,
            endIndex: token.startIndex,
            type: 'text',
          ),
        );
      }
      result.add(token);
      cursor = token.endIndex;
    }
    if (cursor < line.length) {
      result.add(
        TokenizedToken(startIndex: cursor, endIndex: line.length, type: 'text'),
      );
    }
    return result;
  }
}

/// One tokenized document line with its absolute offsets.
class TokenizedLine {
  const TokenizedLine({
    required this.lineNumber,
    required this.startOffset,
    required this.text,
    required this.tokens,
    required this.endState,
  });

  /// 1-based line number, matching upstream `monaco.editor.tokenize`.
  final int lineNumber;

  /// UTF-16 offset of the line start within the document.
  final int startOffset;

  /// Line content without the trailing `\n`.
  final String text;

  /// Contiguous tokens covering [text], with line-relative offsets.
  final List<TokenizedToken> tokens;

  /// State after tokenizing this line (input to the next line).
  final TokenizerState endState;
}

/// Result of tokenizing a whole document with a language support.
class TokenizedDocument {
  const TokenizedDocument({required this.languageId, required this.lines});

  final String languageId;
  final List<TokenizedLine> lines;

  /// Flattens the per-line tokens into document-relative token ranges.
  ///
  /// Line breaks are not part of any token, exactly like upstream's
  /// per-line token streams; callers that render the flat stream keep the
  /// original text around it (for example [Monaco.colorize]).
  List<TokenizedToken> get flatTokens {
    final List<TokenizedToken> out = <TokenizedToken>[];
    for (final TokenizedLine line in lines) {
      for (final TokenizedToken token in line.tokens) {
        out.add(
          TokenizedToken(
            startIndex: line.startOffset + token.startIndex,
            endIndex: line.startOffset + token.endIndex,
            type: token.type,
            scope: token.scope,
            language: token.language,
          ),
        );
      }
    }
    return out;
  }
}

/// Immutable view of the language ids registered in a registry.
UnmodifiableSetView<String> unmodifiableLanguageIds(Set<String> ids) =>
    UnmodifiableSetView<String>(ids);
