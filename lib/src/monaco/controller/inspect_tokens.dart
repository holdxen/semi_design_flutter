// Token-inspector data for `standalone/browser/inspectTokens`.
//
// Port of the data half of VS Code's `InspectTokensWidget`
// (`src/vs/editor/standalone/browser/inspectTokens/inspectTokens.ts` at VS Code
// `bfbf12b35b9`):
//
//   * tokenize the current line, carrying the tokenizer state from line 1
//     (`_getStateBeforeLine` / `_getTokensAtLine`, `inspectTokens.ts:292-315`),
//     falling back to upstream's `nullTokenize` when the language has no
//     registered tokenizer;
//   * pick the single token under the caret (`token1Index` / `token2Index`, the
//     last token whose `startIndex <= position.column - 1`, or none when the
//     tokenizer produced no token for the line; `inspectTokens.ts:182-197`);
//   * render the token text for display: tab → `→` (U+2192), space → `·`
//     (U+00B7), other code units verbatim (`renderTokenText`,
//     `inspectTokens.ts:108-126`);
//   * classify the token type (`Other`/`Comment`/`String`/`RegEx`) and format
//     the font-style bitmask (`italic `, `bold `, `underline `,
//     `strikethrough `, or `---`), matching `_tokenTypeToString` and
//     `_fontStyleToString` (`inspectTokens.ts:262-290`);
//   * label the token type shown below the second separator: upstream prints
//     its raw scope name, `tokens1[token1Index].type` (`inspectTokens.ts:240`).
//
// The widget shows only the token under the caret: the heading (rendered text
// and its character count), the metadata table (language, token type, font
// style, foreground, background), a separator and the token type again. There
// is no whole-line list and no token range row (`inspectTokens.ts:206-241`).
//
// The Dart tokenization layer (`lib/src/monaco/language/tokenization`) carries
// the token scope and postfix rather than Monaco's encoded metadata, so the
// token type is derived from the scope prefix (`comment*`, `string*`,
// `regexp*`); the foreground/background/font-style metadata is resolved by the
// view from the TextMate `SyntaxSpan`s (or falls back to the editor theme's
// default foreground/background when no highlighter is configured). This is
// the one deliberate simplification versus upstream's encoded `tokens2`
// attributes; the readable output (rendered text, character count, language,
// token type, font style, colours, scope name) is preserved.
//
// Pure Dart: no Flutter imports, so the selection/classification rules can be
// unit-tested without a widget.

import '../language/tokenization/line_limit.dart';
import '../language/tokenization/null_tokenize.dart';
import '../language/tokenization/tokenization_types.dart';

/// The four `StandardTokenType` labels upstream renders
/// (`_tokenTypeToString`, `inspectTokens.ts:262-270`).
abstract final class InspectTokenTypes {
  static const String other = 'Other';
  static const String comment = 'Comment';
  static const String string = 'String';
  static const String regex = 'RegEx';

  /// Upstream `_tokenTypeToString`'s fallback for an unknown token type.
  static const String unknown = '??';
}

/// The single token under the caret, with the display values the inspector
/// shows (`InspectTokensWidget._compute`, `inspectTokens.ts:179-244`).
class InspectTokenEntry {
  const InspectTokenEntry({
    required this.lineNumber,
    required this.startIndex,
    required this.endIndex,
    required this.text,
    required this.renderedText,
    required this.tokenType,
    required this.scope,
    required this.languageId,
  });

  /// 1-based line number.
  final int lineNumber;

  /// Line-relative UTF-16 offsets, `[startIndex, endIndex)`.
  final int startIndex;
  final int endIndex;

  /// Raw token text (line substring).
  final String text;

  /// Token text with tabs/spaces visualised (`renderTokenText`).
  final String renderedText;

  /// `Other` / `Comment` / `String` / `RegEx`.
  final String tokenType;

  /// Upstream token scope name printed below the metadata table
  /// (`tokens1[token1Index].type`, `inspectTokens.ts:240`), e.g.
  /// `keyword.ts`, `string.key.json`, or empty for unscoped text.
  final String scope;

  /// Language shown in the metadata table: the editor's language id for host
  /// tokens, or the embedded language postfix for embedded tokens.
  final String languageId;

  /// UTF-16 length of the token text — the `tm-token-length` count
  /// (`inspectTokens.ts:208`).
  int get length => text.length;

  @override
  String toString() =>
      'InspectTokenEntry($lineNumber:$startIndex-$endIndex, '
      '"$renderedText", $tokenType, $languageId)';
}

/// Result of inspecting the line that contains the caret: the token under the
/// caret, or null when the tokenizer produced no token for the line.
class InspectTokensLineResult {
  const InspectTokensLineResult({
    required this.lineNumber,
    required this.lineText,
    required this.activeToken,
  });

  /// 1-based line number.
  final int lineNumber;

  /// Raw line content without its terminator.
  final String lineText;

  /// The token under the caret, or null when there is none (upstream renders
  /// `-?-` for every metadata value in that case, `inspectTokens.ts:212-234`).
  final InspectTokenEntry? activeToken;

  /// Raw text of the token under the caret ('' when there is none).
  String get activeTokenText => activeToken?.text ?? '';
}

/// A token's resolved style: foreground/background as ARGB ints plus the
/// `FontStyle` bitmask (1 italic, 2 bold, 4 underline, 8 strikethrough).
class InspectTokenStyle {
  const InspectTokenStyle({
    required this.foreground,
    required this.background,
    required this.fontStyle,
  });

  final int foreground;
  final int background;
  final int fontStyle;

  @override
  String toString() =>
      'InspectTokenStyle(${inspectColorHex(foreground)} / '
      '${inspectColorHex(background)}, fontStyle: $fontStyle)';
}

/// A rendered token style span, shaped like the editor's `SyntaxSpan` without
/// depending on the view layer.
class InspectStyleSpan {
  const InspectStyleSpan({
    required this.start,
    required this.end,
    required this.foreground,
    this.background,
    this.fontStyle = 0,
  });

  /// Line-relative UTF-16 offsets, `[start, end)`.
  final int start;
  final int end;

  /// Premultiplied ARGB colour.
  final int foreground;

  /// Premultiplied ARGB background, or null when the theme sets none.
  final int? background;

  /// `FontStyle` bitmask (1 italic, 2 bold, 4 underline, 8 strikethrough).
  final int fontStyle;
}

/// Resolves the style for the token `[startIndex, endIndex)` from the
/// highlighter's spans.
///
/// Upstream reads the foreground, background and font style from the token's
/// encoded metadata (the theme's colour map). The Dart tokenization layer does
/// not carry those attributes, so the view passes the TextMate spans covering
/// the line; the span that contains the token's first character supplies the
/// style. When no highlighter is configured (or no span covers the token) the
/// editor theme's default foreground/background and `FontStyle.None` are used,
/// matching a token with no theme rule.
InspectTokenStyle resolveInspectTokenStyle({
  required int startIndex,
  required int endIndex,
  required List<InspectStyleSpan> spans,
  required int fallbackForeground,
  required int fallbackBackground,
}) {
  for (final InspectStyleSpan span in spans) {
    if (span.start <= startIndex && startIndex < span.end) {
      return InspectTokenStyle(
        foreground: span.foreground,
        background: span.background ?? fallbackBackground,
        fontStyle: span.fontStyle,
      );
    }
  }
  return InspectTokenStyle(
    foreground: fallbackForeground,
    background: fallbackBackground,
    fontStyle: 0,
  );
}

/// Upstream `renderTokenText` (`inspectTokens.ts:108-126`): tabs become `→`,
/// spaces become `·`.
String renderInspectTokenText(String tokenText) {
  final StringBuffer result = StringBuffer();
  for (int i = 0; i < tokenText.length; i++) {
    final int charCode = tokenText.codeUnitAt(i);
    switch (charCode) {
      case 0x09: // Tab
        result.write('\u2192');
        break;
      case 0x20: // Space
        result.write('\u00B7');
        break;
      default:
        result.writeCharCode(charCode);
    }
  }
  return result.toString();
}

/// Upstream `_tokenTypeToString` derived from a token scope
/// (`inspectTokens.ts:262-270`).
///
/// Monaco's encoded metadata marks comments, strings and regular expressions
/// with `StandardTokenType`; every other scope (keywords, numbers, delimiters,
/// identifiers, plain text) is `Other`. The scope prefix check reproduces that
/// split for the Dart tokenizers (`comment.line.js`, `string.key.json`,
/// `regexp.ts`, ...).
String inspectTokenTypeForScope(String type, String scope) {
  final String effective = scope.isNotEmpty ? scope : type;
  final String lower = effective.toLowerCase();
  if (lower.startsWith('comment')) return InspectTokenTypes.comment;
  if (lower.startsWith('string')) return InspectTokenTypes.string;
  if (lower.startsWith('regexp') || lower.startsWith('regex')) {
    return InspectTokenTypes.regex;
  }
  return InspectTokenTypes.other;
}

/// Upstream `_fontStyleToString` (`inspectTokens.ts:272-290`): `FontStyle`
/// bitmask (1 italic, 2 bold, 4 underline, 8 strikethrough) to the readable
/// label. Returns `---` when no flag is set and keeps upstream's trailing space
/// after each flag.
String inspectFontStyleLabel(int fontStyle) {
  String result = '';
  if (fontStyle & 1 != 0) result += 'italic ';
  if (fontStyle & 2 != 0) result += 'bold ';
  if (fontStyle & 4 != 0) result += 'underline ';
  if (fontStyle & 8 != 0) result += 'strikethrough ';
  if (result.isEmpty) result = '---';
  return result;
}

/// Upstream `Color.Format.CSS.formatHex`: `#rrggbb` (lowercase, alpha
/// dropped).
String inspectColorHex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// The language label shown for a token.
///
/// The Dart tokenizer stores the language *postfix* (`json`, `ts`, `css`);
/// upstream stores the decoded language id. Host tokens therefore map back to
/// the editor's [languageId] (so `jsonc` stays `jsonc`), while embedded tokens
/// keep their postfix (`css`, `js`). An unscoped token (plaintext / fallback)
/// belongs to the editor's language id, like upstream `nullTokenize`.
String inspectTokenLanguage(
  TokenizedToken token, {
  required String languageId,
  String tokenPostfix = '',
}) {
  if (token.language.isEmpty) return languageId;
  if (tokenPostfix.isNotEmpty && token.language == tokenPostfix) {
    return languageId;
  }
  return token.language;
}

/// Tokenizes the line at [lineNumber] with [support], carrying state from
/// line 1 (upstream `_getStateBeforeLine` + `_getTokensAtLine`,
/// `inspectTokens.ts:292-315`).
///
/// When [support] is null (the language has no registered tokenizer), the
/// upstream `nullTokenize` fallback runs:
/// `_tokenizationSupport = getSafeTokenizationSupport(languageIdCodec,
/// languageId)` (`inspectTokens.ts:128-139,164`), whose tokenizer is
/// `nullTokenize(languageId, state)`. It emits one unscoped `Other` token
/// covering the whole line, even when the line is empty (offset 0, length 0).
///
/// [maxTokenizationLineLength] is `editor.maxTokenizationLineLength`.
/// Upstream's `_getStateBeforeLine` / `_getTokensAtLine` call
/// `_tokenizationSupport.tokenize(...)` on the support returned by
/// `getSafeTokenizationSupport` (`inspectTokens.ts:128,164,292-311`); for a
/// standalone Monarch language that support is the `MonarchTokenizer`, whose
/// `tokenize` checks `line.length >= this._maxTokenizationLineLength` and
/// returns `nullTokenize(this._languageId, lineState)` (`monarchLexer.ts:480`)
/// — one whole-line `Other` token and the incoming state unchanged. The port
/// hands this function the raw support from `registry.supportFor`, so the
/// threshold is applied here through [tokenizeLineWithLineLimit]. The default
/// is the upstream schema default, 20000; a caller holding a registry should
/// pass its `maxTokenizationLineLength`.
List<TokenizedToken> inspectTokensForLine({
  required TokenizationSupport? support,
  required String languageId,
  required int lineNumber,
  required String Function(int lineNumber) lineContent,
  int maxTokenizationLineLength = kDefaultMaxTokenizationLineLength,
}) {
  if (support == null) {
    final String line = lineContent(lineNumber);
    return nullTokenize(
      languageId,
      const NullTokenizeState(),
      line.length,
    ).tokens;
  }
  TokenizerState state = support.initialState;
  for (int line = 1; line < lineNumber; line++) {
    state = tokenizeLineWithLineLimit(
      support: support,
      line: lineContent(line),
      state: state,
      maxTokenizationLineLength: maxTokenizationLineLength,
    ).endState;
  }
  return tokenizeLineWithLineLimit(
    support: support,
    line: lineContent(lineNumber),
    state: state,
    maxTokenizationLineLength: maxTokenizationLineLength,
  ).tokens;
}

/// Builds the inspector data for one line: the single token under the caret.
///
/// [column] is the caret's 1-based active column (`editor.getPosition()`).
/// The active token is the last one whose `startIndex <= column - 1`, exactly
/// like upstream `InspectTokensWidget._compute` (`inspectTokens.ts:182-197`).
/// The token text ends at the next token's start or the end of the line
/// (`tokenText = lineContent.substring(tokenStartIndex, tokenEndIndex)`,
/// `inspectTokens.ts:199-205`), and its rendered form, character count,
/// language, token type and scope name are exposed on the result's
/// [InspectTokensLineResult.activeToken].
///
/// With no token under the caret (an empty token stream, or a caret before the
/// first token), the result's active token is null and the view shows `-?-` for
/// every metadata value, like upstream.
InspectTokensLineResult inspectTokensOnLine({
  required int lineNumber,
  required String lineText,
  required int column,
  required List<TokenizedToken> tokens,
  required String languageId,
  String tokenPostfix = '',
}) {
  final int activeIndex = _activeTokenIndex(tokens, column);
  InspectTokenEntry? active;
  if (activeIndex >= 0) {
    final TokenizedToken token = tokens[activeIndex];
    final int startIndex = token.startIndex.clamp(0, lineText.length);
    final int endIndex = activeIndex + 1 < tokens.length
        ? tokens[activeIndex + 1].startIndex.clamp(startIndex, lineText.length)
        : lineText.length;
    final String text = lineText.substring(startIndex, endIndex);
    active = InspectTokenEntry(
      lineNumber: lineNumber,
      startIndex: startIndex,
      endIndex: endIndex,
      text: text,
      renderedText: renderInspectTokenText(text),
      tokenType: inspectTokenTypeForScope(token.type, token.scope),
      scope: token.scope,
      languageId: inspectTokenLanguage(
        token,
        languageId: languageId,
        tokenPostfix: tokenPostfix,
      ),
    );
  }
  return InspectTokensLineResult(
    lineNumber: lineNumber,
    lineText: lineText,
    activeToken: active,
  );
}

int _activeTokenIndex(List<TokenizedToken> tokens, int column) {
  // `position.column - 1` is the zero-based caret offset.
  final int caretOffset = column - 1;
  for (int i = tokens.length - 1; i >= 0; i--) {
    if (caretOffset >= tokens[i].startIndex) return i;
  }
  return -1;
}
