// HTML tokenizer with embedded CSS/JavaScript/JSON support.
//
// Mirrors Monaco 0.57's HTML Monarch definition
// (`src/languages/definitions/html/html.ts`): tags, attributes, comments,
// DOCTYPE, and `<script>`/`<style>` bodies tokenized by the embedded language
// (whose tokens keep their own language postfix, e.g. `tag.css`, matching the
// upstream capture canonicalization).
//
// Token vocabulary:
//   * tag names are `tag`; `<`, `</`, `>`, `/>`, `=` are `delimiter`;
//   * attributes are `attribute.name`, quoted attribute values
//     (`"x"` / `'x'`, including quotes) are `attribute.value`;
//   * `<!-- ... -->` is `comment` (inner text `comment.content`), `<!DOCTYPE>`
//     is `metatag` (inner `metatag.content`), both case-insensitive;
//   * text content and whitespace are unscoped (`text` in canonical form);
//   * `<script>`/`<style>` bodies are delegated to the JavaScript/CSS/JSON
//     tokenizer according to the `type` attribute; their scoped tokens are
//     emitted with the embedded language postfix (`keyword.js`, `tag.css`,
//     `delimiter.bracket.json`, ...), while `<script>`/`<style>` tags
//     themselves stay HTML tokens.
//
// Deliberate approximations relative to a full Monarch interpreter: the
// upstream `scriptWithCustomType` states resolve arbitrary custom MIME types;
// here unknown script/style types are left as unscoped text (no embedded
// tokenizer is registered for them), and a closing tag inside a JS string in
// `<script>` still ends the embedded region just like upstream's
// `scriptEmbedded` rule would.
//
// `editor.maxTokenizationLineLength` (`monarchLexer.ts:480/489`) is applied by
// `LanguageTokenizationRegistry` at its own seams, so the registered
// `const HtmlTokenizer()` relies on the host-line check: a line at or above
// the limit is null-tokenized before this tokenizer runs. Passing
// [HtmlTokenizer.maxTokenizationLineLength] makes a raw instance apply the
// same threshold itself, both for the host line and for the embedded
// segment. Upstream's nested embedded-language tokenization goes through the
// nested language's registered `MonarchTokenizer`
// (`monarchLexer.ts:276/366`), which checks the embedded segment length with
// its own configured limit (`:480/489`); with the port's single registry-wide
// limit a segment is never longer than its host line, so the nested check only
// matters when a caller supplies an explicit limit here.

import '../language/tokenization/line_limit.dart';
import '../language/tokenization/null_tokenize.dart';
import '../language/tokenization/tokenization_types.dart';
import 'css_tokenizer.dart';
import 'json_tokenizer.dart';
import 'script_tokenizer.dart';

/// Tokenizer modes carried across line boundaries.
enum HtmlMode {
  /// Markup text / top-level content.
  text,

  /// Inside `<!-- ... -->`.
  comment,

  /// Inside `<!DOCTYPE ...>`.
  doctype,

  /// Inside a tag's attribute list (opening or closing tag).
  tag,

  /// Inside a `<script>` body.
  scriptContent,

  /// Inside a `<style>` body.
  styleContent,
}

/// Immutable state carried between HTML lines.
class HtmlTokenizerState extends TokenizerState {
  const HtmlTokenizerState({
    this.mode = HtmlMode.text,
    this.closingTag = false,
    this.tagName = '',
    this.attributeName = '',
    this.expectingValue = false,
    this.tagType = '',
    this.embeddedLanguage = '',
    this.embeddedState,
  });

  final HtmlMode mode;

  /// Whether the tag currently being parsed is a closing tag (`</...>`).
  final bool closingTag;

  /// Lowercased name of the tag currently being parsed.
  final String tagName;

  /// Lowercased name of the most recent attribute in the current tag.
  final String attributeName;

  /// Whether the next attribute value belongs to a `type` attribute.
  final bool expectingValue;

  /// Raw value of the current tag's `type` attribute (without quotes).
  final String tagType;

  /// Embedded language id (`javascript`, `css`, `json`, or '' for none)
  /// while [mode] is [HtmlMode.scriptContent] or [HtmlMode.styleContent].
  final String embeddedLanguage;

  /// State of the embedded tokenizer, carried across lines.
  final TokenizerState? embeddedState;

  @override
  TokenizerState clone() => this;

  @override
  bool equals(TokenizerState other) {
    if (other is! HtmlTokenizerState) return false;
    if (other.mode != mode ||
        other.closingTag != closingTag ||
        other.tagName != tagName ||
        other.attributeName != attributeName ||
        other.expectingValue != expectingValue ||
        other.tagType != tagType ||
        other.embeddedLanguage != embeddedLanguage) {
      return false;
    }
    final TokenizerState? mine = embeddedState;
    final TokenizerState? theirs = other.embeddedState;
    if (mine == null || theirs == null) return mine == theirs;
    return mine.equals(theirs);
  }

  @override
  bool operator ==(Object other) =>
      other is HtmlTokenizerState && equals(other);

  @override
  int get hashCode => Object.hash(
    mode,
    closingTag,
    tagName,
    attributeName,
    expectingValue,
    tagType,
    embeddedLanguage,
    embeddedState,
  );

  @override
  String toString() =>
      'HtmlTokenizerState(mode: ${mode.name}, closingTag: $closingTag, '
      'tagName: $tagName, embeddedLanguage: $embeddedLanguage)';
}

/// HTML tokenizer matching Monaco's HTML Monarch definition.
class HtmlTokenizer extends StatefulTokenizationSupport<HtmlTokenizerState> {
  const HtmlTokenizer({this.maxTokenizationLineLength});

  /// `editor.maxTokenizationLineLength` to apply to the host line and to each
  /// embedded `<script>`/`<style>` segment, or null to leave both checks to
  /// the caller.
  ///
  /// The built-in registration (`const HtmlTokenizer()`) leaves it null: the
  /// registry that owns the configured value applies the host-line threshold
  /// before calling the tokenizer, exactly like upstream's registered
  /// `MonarchTokenizer` enforces it internally (`monarchLexer.ts:480/489`).
  /// A raw instance used directly should pass the limit; a line at or above
  /// it then becomes one whole-line `Other` (`text`) token and keeps its
  /// incoming state, matching `nullTokenize(this._languageId, lineState)`.
  final int? maxTokenizationLineLength;

  @override
  String get languageId => 'html';

  @override
  String get tokenPostfix => 'html';

  @override
  HtmlTokenizerState get initialState => const HtmlTokenizerState();

  static const JavaScriptTokenizer _jsTokenizer = JavaScriptTokenizer();
  static const CssTokenizer _cssTokenizer = CssTokenizer();
  static const JsonTokenizer _jsonTokenizer = JsonTokenizer();

  static final RegExp _tagName = RegExp(
    r'(?:[A-Za-z0-9_\-]+:)?[A-Za-z0-9_\-]+',
  );
  static final RegExp _attributeName = RegExp(r'[A-Za-z0-9_\-]+');

  @override
  TokenizationLineResult tokenizeLineWithState(
    String line,
    HtmlTokenizerState state,
  ) {
    final int? limit = maxTokenizationLineLength;
    if (limit != null && isTokenizationLineTooLong(line, limit)) {
      // Upstream `MonarchTokenizer.tokenize` (`monarchLexer.ts:480`):
      // `nullTokenize(this._languageId, lineState)`. One `Other` (`text`)
      // token for the whole line, incoming state returned unchanged.
      return nullTokenize(languageId, state, line.length);
    }
    final TokenLineBuilder builder = TokenLineBuilder(
      line: line,
      defaultPostfix: tokenPostfix,
    );
    final int length = line.length;
    int i = 0;
    HtmlMode mode = state.mode;
    bool closingTag = state.closingTag;
    String tagName = state.tagName;
    String attributeName = state.attributeName;
    bool expectingValue = state.expectingValue;
    String tagType = state.tagType;
    String embeddedLanguage = state.embeddedLanguage;
    TokenizerState? embeddedState = state.embeddedState;

    while (i < length) {
      if (mode == HtmlMode.comment) {
        final int close = line.indexOf('-->', i);
        if (close < 0) {
          builder.add(i, length, 'comment.content');
          i = length;
          break;
        }
        builder.add(i, close, 'comment.content');
        builder.add(close, close + 3, 'comment');
        i = close + 3;
        mode = HtmlMode.text;
        continue;
      }

      if (mode == HtmlMode.doctype) {
        final int close = line.indexOf('>', i);
        if (close < 0) {
          builder.add(i, length, 'metatag.content');
          i = length;
          break;
        }
        builder.add(i, close, 'metatag.content');
        builder.add(close, close + 1, 'metatag');
        i = close + 1;
        mode = HtmlMode.text;
        continue;
      }

      if (mode == HtmlMode.scriptContent || mode == HtmlMode.styleContent) {
        final bool isScript = mode == HtmlMode.scriptContent;
        final String closingName = isScript ? 'script' : 'style';
        final int close = _findClosingTag(line, i, closingName);
        if (close < 0) {
          final ({int end, TokenizerState? state}) embedded = _tokenizeEmbedded(
            line,
            i,
            length,
            builder,
            embeddedLanguage,
            embeddedState,
          );
          embeddedState = embedded.state;
          i = embedded.end;
          break;
        }
        if (close > i) {
          final ({int end, TokenizerState? state}) embedded = _tokenizeEmbedded(
            line,
            i,
            close,
            builder,
            embeddedLanguage,
            embeddedState,
          );
          embeddedState = embedded.state;
        }
        // Closing tag: `</` delimiter, name tag, then the `tag` mode consumes
        // the trailing whitespace and `>`.
        builder.add(close, close + 2, 'delimiter');
        final Match? name = _tagName.matchAsPrefix(line, close + 2);
        int afterName = close + 2;
        tagName = '';
        if (name != null) {
          builder.add(close + 2, name.end, 'tag');
          tagName = line.substring(close + 2, name.end).toLowerCase();
          afterName = name.end;
        }
        i = afterName;
        mode = HtmlMode.tag;
        closingTag = true;
        attributeName = '';
        expectingValue = false;
        tagType = '';
        embeddedLanguage = '';
        embeddedState = null;
        continue;
      }

      if (mode == HtmlMode.tag) {
        final String char = line[i];
        if (char == ' ' ||
            char == '\t' ||
            char == '\r' ||
            char == '\n' ||
            char == '\f') {
          i++;
          continue;
        }
        if (char == '/' && i + 1 < length && line[i + 1] == '>') {
          builder.add(i, i + 2, 'delimiter');
          i += 2;
          closingTag = false;
          tagName = '';
          attributeName = '';
          expectingValue = false;
          tagType = '';
          mode = HtmlMode.text;
          continue;
        }
        if (char == '>') {
          builder.add(i, i + 1, 'delimiter');
          i++;
          final bool wasClosing = closingTag;
          final String currentTag = tagName;
          final String recordedType = tagType;
          closingTag = false;
          tagName = '';
          attributeName = '';
          expectingValue = false;
          tagType = '';
          if (wasClosing) {
            mode = HtmlMode.text;
            continue;
          }
          if (currentTag == 'script' || currentTag == 'style') {
            final bool isScript = currentTag == 'script';
            embeddedLanguage = _resolveEmbeddedLanguage(
              isScript: isScript,
              type: recordedType,
            );
            final TokenizationSupport? support = _supportFor(embeddedLanguage);
            embeddedState = support?.initialState;
            mode = isScript ? HtmlMode.scriptContent : HtmlMode.styleContent;
          } else {
            mode = HtmlMode.text;
          }
          continue;
        }
        if (char == '=') {
          builder.add(i, i + 1, 'delimiter');
          i++;
          expectingValue =
              !closingTag &&
              attributeName == 'type' &&
              (tagName == 'script' || tagName == 'style');
          continue;
        }
        if (char == '"' || char == "'") {
          final int end = _findClosingQuote(line, i, char);
          if (end < 0) {
            builder.add(i, length, 'attribute.value');
            i = length;
            expectingValue = false;
            break;
          }
          builder.add(i, end, 'attribute.value');
          if (expectingValue) {
            tagType = line.substring(i + 1, end - 1);
            expectingValue = false;
          }
          i = end;
          continue;
        }
        final Match? attribute = _attributeName.matchAsPrefix(line, i);
        if (attribute != null) {
          builder.add(i, attribute.end, 'attribute.name');
          attributeName = line.substring(i, attribute.end).toLowerCase();
          expectingValue = false;
          i = attribute.end;
          continue;
        }
        i++;
        continue;
      }

      // Text mode: scan up to the next `<`.
      final int lt = line.indexOf('<', i);
      if (lt < 0) {
        i = length;
        break;
      }
      i = lt;
      if (line.startsWith('<!--', i)) {
        builder.add(i, i + 4, 'comment');
        i += 4;
        mode = HtmlMode.comment;
        continue;
      }
      if (_startsWithIgnoreCase(line, i, '<!doctype')) {
        builder.add(i, i + 9, 'metatag');
        i += 9;
        mode = HtmlMode.doctype;
        continue;
      }
      if (line.startsWith('</', i)) {
        final Match? name = _tagName.matchAsPrefix(line, i + 2);
        if (name != null) {
          builder.add(i, i + 2, 'delimiter');
          builder.add(i + 2, name.end, 'tag');
          tagName = line.substring(i + 2, name.end).toLowerCase();
          i = name.end;
          mode = HtmlMode.tag;
          closingTag = true;
          attributeName = '';
          expectingValue = false;
          tagType = '';
          continue;
        }
        builder.add(i, i + 1, 'delimiter');
        i++;
        continue;
      }
      final Match? name = _tagName.matchAsPrefix(line, i + 1);
      if (name != null) {
        builder.add(i, i + 1, 'delimiter');
        builder.add(i + 1, name.end, 'tag');
        tagName = line.substring(i + 1, name.end).toLowerCase();
        i = name.end;
        mode = HtmlMode.tag;
        closingTag = false;
        attributeName = '';
        expectingValue = false;
        tagType = '';
        continue;
      }
      builder.add(i, i + 1, 'delimiter');
      i++;
    }

    final HtmlTokenizerState endState = HtmlTokenizerState(
      mode: mode,
      closingTag: closingTag,
      tagName: tagName,
      attributeName: attributeName,
      expectingValue: expectingValue,
      tagType: tagType,
      embeddedLanguage: embeddedLanguage,
      embeddedState: embeddedState,
    );
    return TokenizationLineResult(tokens: builder.build(), endState: endState);
  }

  /// Tokenizes `line[start..end)` with the embedded tokenizer for [language]
  /// and adds its scoped tokens with their own postfix. Unscoped embedded
  /// tokens are skipped so the HTML builder fills them as plain text.
  ({int end, TokenizerState? state}) _tokenizeEmbedded(
    String line,
    int start,
    int end,
    TokenLineBuilder builder,
    String language,
    TokenizerState? state,
  ) {
    if (end <= start) return (end: end, state: state);
    final TokenizationSupport? support = _supportFor(language);
    if (support == null) return (end: end, state: state);
    final String segment = line.substring(start, end);
    final TokenizerState startState = state ?? support.initialState;
    final int? limit = maxTokenizationLineLength;
    final TokenizationLineResult result = limit == null
        ? support.tokenizeLine(segment, startState)
        : tokenizeLineWithLineLimit(
            support: support,
            line: segment,
            state: startState,
            maxTokenizationLineLength: limit,
          );
    for (final TokenizedToken token in result.tokens) {
      if (token.type == 'text') continue;
      builder.addEmbedded(
        start + token.startIndex,
        start + token.endIndex,
        token.type,
        postfix: support.tokenPostfix,
      );
    }
    return (end: end, state: result.endState);
  }

  /// Returns the offset of the closing tag marker (`</script` / `</style`,
  /// case-insensitive) at or after [from], or -1.
  static int _findClosingTag(String line, int from, String tagName) {
    return line.toLowerCase().indexOf('</$tagName', from);
  }

  /// Maps a `<script>`/`<style>` `type` attribute to a registered embedded
  /// language id, or '' when no embedded tokenizer applies.
  static String _resolveEmbeddedLanguage({
    required bool isScript,
    required String type,
  }) {
    String normalized = type.trim().toLowerCase();
    final int semicolon = normalized.indexOf(';');
    if (semicolon >= 0) {
      normalized = normalized.substring(0, semicolon).trim();
    }
    if (isScript) {
      if (normalized.isEmpty ||
          normalized == 'module' ||
          normalized.contains('javascript') ||
          normalized.contains('ecmascript') ||
          normalized == 'text/js') {
        return 'javascript';
      }
      if (normalized.contains('json')) return 'json';
      if (normalized.contains('css')) return 'css';
      return '';
    }
    if (normalized.isEmpty || normalized.contains('css')) return 'css';
    if (normalized.contains('json')) return 'json';
    return '';
  }

  static TokenizationSupport? _supportFor(String language) {
    switch (language) {
      case 'javascript':
        return _jsTokenizer;
      case 'css':
        return _cssTokenizer;
      case 'json':
        return _jsonTokenizer;
      default:
        return null;
    }
  }

  static int _findClosingQuote(String line, int start, String quote) {
    int i = start + 1;
    while (i < line.length) {
      if (line[i] == quote) return i + 1;
      i++;
    }
    return -1;
  }

  static bool _startsWithIgnoreCase(String line, int start, String prefix) {
    if (start + prefix.length > line.length) return false;
    return line.substring(start, start + prefix.length).toLowerCase() ==
        prefix.toLowerCase();
  }
}
