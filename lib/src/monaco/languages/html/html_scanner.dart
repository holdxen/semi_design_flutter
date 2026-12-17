// HTML token scanner.
//
// Port of `vscode-html-languageservice@5.2.0`'s `parser/htmlScanner.js`
// (`createScanner` + `MultiLineStream`), the tokenizer the Monaco HTML worker
// and VS Code's HTML language server both drive. This is a *different*
// tokenizer from `lib/src/monaco/languages/html_tokenizer.dart` (the Monarch
// highlighter): the upstream scanner is what the parser, folding, links and
// validation consume.
//
// Semantics preserved 1:1:
//   * token types/states with upstream numeric values (`TokenType`,
//     `ScannerState`);
//   * offsets/lengths are UTF-16 code units; `tokenLength` is
//     `streamPos - tokenOffset` (so a pseudo close tag has length 0);
//   * `emitPseudoCloseTags` (the parser mode) emits `StartTagClose` /
//     `EndTagClose` at a `<` that aborts a tag and attaches the upstream
//     `@vscode/l10n` error message ("Closing bracket missing.") to the token;
//   * script/style bodies become single `Script` / `Styles` tokens (the
//     `WithinScriptContent` state machine follows the HTML spec's script data
//     escaping rules and the `<!--<script></script>-->` cases);
//   * `<script type="text/html">` (and `text/x-handlebars-template`) stay in
//     HTML content because the upstream `htmlScriptContents` map decides so;
//   * attribute names are lower-cased *inside* the scanner state
//     (`lastAttributeName`), while `getTokenText()` still returns the raw text,
//     which is why the parser keeps raw attribute-name case;
//   * a non-advancing token falls back to a one-character `Unknown` token
//     (`Scanner.scan` guard) except for `emitPseudoCloseTags` close tokens.
//
// Token error strings are the untranslated `@vscode/l10n` messages the
// reference capture records (`scanner[].tokens[].error`).
//
// Pure Dart: no Flutter, no controller, no `Document`.

/// Upstream `TokenType` values (same numeric values).
enum HtmlTokenType {
  startCommentTag(0),
  comment(1),
  endCommentTag(2),
  startTagOpen(3),
  startTagClose(4),
  startTagSelfClose(5),
  startTag(6),
  endTagOpen(7),
  endTagClose(8),
  endTag(9),
  delimiterAssign(10),
  attributeName(11),
  attributeValue(12),
  startDoctypeTag(13),
  doctype(14),
  endDoctypeTag(15),
  content(16),
  whitespace(17),
  unknown(18),
  script(19),
  styles(20),
  eos(21);

  const HtmlTokenType(this.value);

  /// Numeric value used by upstream `TokenType`.
  final int value;

  /// The upstream enum member name (`StartTagClose`, ...).
  String get typeName {
    if (this == HtmlTokenType.eos) return 'EOS';
    return name[0].toUpperCase() + name.substring(1);
  }
}

/// Upstream `ScannerState` values (same numeric values).
enum HtmlScannerState {
  withinContent(0),
  afterOpeningStartTag(1),
  afterOpeningEndTag(2),
  withinDoctype(3),
  withinTag(4),
  withinEndTag(5),
  withinComment(6),
  withinScriptContent(7),
  withinStyleContent(8),
  afterAttributeName(9),
  beforeAttributeValue(10);

  const HtmlScannerState(this.value);

  /// Numeric value used by upstream `ScannerState`.
  final int value;

  /// The upstream enum member name (`WithinContent`, ...).
  String get stateName => name[0].toUpperCase() + name.substring(1);
}

/// A token error message, mirroring upstream `getTokenError()`.
const String _errorTagNameAfterBracket =
    'Tag name must directly follow the open bracket.';
const String _errorEndTagNameExpected = 'End tag name expected.';
const String _errorClosingBracketExpected = 'Closing bracket expected.';
const String _errorStartTagNameExpected = 'Start tag name expected.';
const String _errorClosingBracketMissing = 'Closing bracket missing.';
const String _errorUnexpectedCharacterInTag = 'Unexpected character in tag.';

const int _bang = 33; // !
const int _minus = 45; // -
const int _lessthan = 60; // <
const int _greaterthan = 62; // >
const int _slash = 47; // /
const int _equals = 61; // =
const int _doubleQuote = 34; // "
const int _singleQuote = 39; // '
const int _newLine = 10; // \n
const int _carriageReturn = 13; // \r
const int _lineFeed = 12; // \f
const int _space = 32; // space
const int _tab = 9; // \t

final RegExp _elementNamePattern = RegExp(r'^[_:\w][_:\w-.\d]*');
final RegExp _attributeNamePattern =
    RegExp("^[^\\s\"'><=/\\x00-\\x0F\\x7F\\x80-\\x9F]*");
final RegExp _doctypePattern = RegExp(r'^!doctype', caseSensitive: false);
final RegExp _unquotedAttributeValuePattern =
    RegExp("^[^\\s\"'`=<>]+");
final RegExp _scriptContentPattern = RegExp(
  r'<!--|-->|<\/?script\s*\/?>?',
  caseSensitive: false,
);
final RegExp _styleContentPattern = RegExp(
  r'<\/style',
  caseSensitive: false,
);

/// `htmlScriptContents` (upstream): type values that keep `<script>` in HTML.
const Map<String, bool> _htmlScriptContents = <String, bool>{
  'text/x-handlebars-template': true,
  'text/html': true,
};

/// Mutable character stream (`MultiLineStream`).
class _MultiLineStream {
  _MultiLineStream(this.source, this.position) : length = source.length;

  final String source;
  final int length;
  int position;

  bool eos() => length <= position;

  String getSource() => source;

  int pos() => position;

  void goBackTo(int pos) => position = pos;

  void goBack(int n) => position -= n;

  void advance(int n) => position += n;

  void goToEnd() => position = source.length;

  int nextChar() {
    if (position >= length) {
      position++;
      return 0;
    }
    return source.codeUnitAt(position++);
  }

  int peekChar([int n = 0]) {
    final int index = position + n;
    if (index < 0 || index >= length) return 0;
    return source.codeUnitAt(index);
  }

  bool advanceIfChar(int ch) {
    if (position >= length) return false;
    if (source.codeUnitAt(position) != ch) return false;
    position++;
    return true;
  }

  bool advanceIfChars(List<int> chars) {
    if (position + chars.length > length) return false;
    for (int i = 0; i < chars.length; i++) {
      if (source.codeUnitAt(position + i) != chars[i]) return false;
    }
    advance(chars.length);
    return true;
  }

  /// JS `advanceIfRegExp`: matches anywhere in the remaining source and
  /// advances past the match (or returns `''` when nothing matches).
  String advanceIfRegExp(RegExp pattern) {
    final Match? match = pattern.firstMatch(source.substring(position));
    if (match == null) return '';
    final int start = position + match.start;
    final int end = position + match.end;
    position = end;
    return source.substring(start, end);
  }

  /// JS `advanceUntilRegExp`: moves to the match start (or the end of input).
  String advanceUntilRegExp(RegExp pattern) {
    final Match? match = pattern.firstMatch(source.substring(position));
    if (match == null) {
      goToEnd();
      return '';
    }
    position += match.start;
    return match.group(0)!;
  }

  /// JS `advanceUntilChar`: stops before [ch]; returns whether it was found.
  bool advanceUntilChar(int ch) {
    while (position < source.length) {
      if (source.codeUnitAt(position) == ch) return true;
      advance(1);
    }
    return false;
  }

  /// JS `advanceUntilChars`: stops before [chars]; false (and moves to the
  /// end) when the sequence is not found.
  bool advanceUntilChars(List<int> chars) {
    while (position + chars.length <= source.length) {
      int i = 0;
      for (; i < chars.length; i++) {
        if (source.codeUnitAt(position + i) != chars[i]) break;
      }
      if (i == chars.length) return true;
      advance(1);
    }
    goToEnd();
    return false;
  }

  bool skipWhitespace() {
    final int n = advanceWhileChar((int ch) =>
        ch == _space || ch == _tab || ch == _newLine || ch == _lineFeed ||
        ch == _carriageReturn);
    return n > 0;
  }

  int advanceWhileChar(bool Function(int ch) condition) {
    final int posNow = position;
    while (position < length && condition(source.codeUnitAt(position))) {
      position++;
    }
    return position - posNow;
  }
}

/// JS `String.prototype.substring`: clamps to the string and swaps inverted
/// arguments (upstream scanner code relies on that when a quote is unterminated,
/// e.g. `source.substring(offset + 1, pos - 1)` with `pos - 1 < offset + 1`).
String _jsSubstring(String source, int start, int end) {
  int a = start < 0 ? 0 : start;
  int b = end < 0 ? 0 : end;
  if (a > source.length) a = source.length;
  if (b > source.length) b = source.length;
  if (a > b) {
    final int tmp = a;
    a = b;
    b = tmp;
  }
  return source.substring(a, b);
}

/// The upstream HTML scanner (`Scanner` interface of
/// `vscode-html-languageservice`).
class HtmlScanner {
  HtmlScanner._(
    String input,
    int initialOffset,
    HtmlScannerState initialState,
    bool emitPseudoCloseTags,
  ) : _stream = _MultiLineStream(input, initialOffset),
      _state = initialState,
      _emitPseudoCloseTags = emitPseudoCloseTags;

  /// Creates a scanner matching upstream `createScanner(input, initialOffset,
  /// initialState, emitPseudoCloseTags)`.
  factory HtmlScanner.create(
    String input, {
    int initialOffset = 0,
    HtmlScannerState initialState = HtmlScannerState.withinContent,
    bool emitPseudoCloseTags = false,
  }) {
    return HtmlScanner._(
      input,
      initialOffset,
      initialState,
      emitPseudoCloseTags,
    );
  }

  final _MultiLineStream _stream;
  final bool _emitPseudoCloseTags;
  HtmlScannerState _state;
  int _tokenOffset = 0;
  HtmlTokenType _tokenType = HtmlTokenType.unknown;
  String? _tokenError;
  bool _hasSpaceAfterTag = false;
  String _lastTag = '';
  String _lastAttributeName = '';
  String _lastTypeValue = '';

  bool get emitPseudoCloseTags => _emitPseudoCloseTags;

  String _nextElementName() =>
      _stream.advanceIfRegExp(_elementNamePattern).toLowerCase();

  String _nextAttributeName() =>
      _stream.advanceIfRegExp(_attributeNamePattern).toLowerCase();

  HtmlTokenType _finishToken(int offset, HtmlTokenType type, [String? error]) {
    _tokenType = type;
    _tokenOffset = offset;
    _tokenError = error;
    return type;
  }

  /// Scans the next token (`Scanner.scan`).
  HtmlTokenType scan() {
    final int offset = _stream.pos();
    final HtmlTokenType token = _internalScan();
    if (token != HtmlTokenType.eos &&
        offset == _stream.pos() &&
        !(_emitPseudoCloseTags &&
            (token == HtmlTokenType.startTagClose ||
                token == HtmlTokenType.endTagClose))) {
      // Upstream logs a warning; the recovery is the same without logging.
      _stream.advance(1);
      return _finishToken(offset, HtmlTokenType.unknown);
    }
    return token;
  }

  HtmlTokenType _internalScan() {
    final int offset = _stream.pos();
    if (_stream.eos()) return _finishToken(offset, HtmlTokenType.eos);
    switch (_state) {
      case HtmlScannerState.withinComment:
        if (_stream.advanceIfChars(<int>[_minus, _minus, _greaterthan])) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(offset, HtmlTokenType.endCommentTag);
        }
        _stream.advanceUntilChars(<int>[_minus, _minus, _greaterthan]);
        return _finishToken(offset, HtmlTokenType.comment);
      case HtmlScannerState.withinDoctype:
        if (_stream.advanceIfChar(_greaterthan)) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(offset, HtmlTokenType.endDoctypeTag);
        }
        _stream.advanceUntilChar(_greaterthan);
        return _finishToken(offset, HtmlTokenType.doctype);
      case HtmlScannerState.withinContent:
        if (_stream.advanceIfChar(_lessthan)) {
          if (!_stream.eos() && _stream.peekChar() == _bang) {
            if (_stream.advanceIfChars(<int>[_bang, _minus, _minus])) {
              _state = HtmlScannerState.withinComment;
              return _finishToken(offset, HtmlTokenType.startCommentTag);
            }
            if (_stream.advanceIfRegExp(_doctypePattern).isNotEmpty) {
              _state = HtmlScannerState.withinDoctype;
              return _finishToken(offset, HtmlTokenType.startDoctypeTag);
            }
          }
          if (_stream.advanceIfChar(_slash)) {
            _state = HtmlScannerState.afterOpeningEndTag;
            return _finishToken(offset, HtmlTokenType.endTagOpen);
          }
          _state = HtmlScannerState.afterOpeningStartTag;
          return _finishToken(offset, HtmlTokenType.startTagOpen);
        }
        _stream.advanceUntilChar(_lessthan);
        return _finishToken(offset, HtmlTokenType.content);
      case HtmlScannerState.afterOpeningEndTag:
        final String tagName = _nextElementName();
        if (tagName.isNotEmpty) {
          _state = HtmlScannerState.withinEndTag;
          return _finishToken(offset, HtmlTokenType.endTag);
        }
        if (_stream.skipWhitespace()) {
          return _finishToken(
            offset,
            HtmlTokenType.whitespace,
            _errorTagNameAfterBracket,
          );
        }
        _state = HtmlScannerState.withinEndTag;
        _stream.advanceUntilChar(_greaterthan);
        if (offset < _stream.pos()) {
          return _finishToken(
            offset,
            HtmlTokenType.unknown,
            _errorEndTagNameExpected,
          );
        }
        return _internalScan();
      case HtmlScannerState.withinEndTag:
        if (_stream.skipWhitespace()) {
          return _finishToken(offset, HtmlTokenType.whitespace);
        }
        if (_stream.advanceIfChar(_greaterthan)) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(offset, HtmlTokenType.endTagClose);
        }
        if (_emitPseudoCloseTags && _stream.peekChar() == _lessthan) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(
            offset,
            HtmlTokenType.endTagClose,
            _errorClosingBracketMissing,
          );
        }
        _stream.advance(1);
        _state = HtmlScannerState.withinContent;
        return _finishToken(
          offset,
          HtmlTokenType.unknown,
          _errorClosingBracketExpected,
        );
      case HtmlScannerState.afterOpeningStartTag:
        _lastTag = _nextElementName();
        _lastTypeValue = '';
        _lastAttributeName = '';
        if (_lastTag.isNotEmpty) {
          _hasSpaceAfterTag = false;
          _state = HtmlScannerState.withinTag;
          return _finishToken(offset, HtmlTokenType.startTag);
        }
        if (_stream.skipWhitespace()) {
          return _finishToken(
            offset,
            HtmlTokenType.whitespace,
            _errorTagNameAfterBracket,
          );
        }
        _state = HtmlScannerState.withinTag;
        _stream.advanceUntilChar(_greaterthan);
        if (offset < _stream.pos()) {
          return _finishToken(
            offset,
            HtmlTokenType.unknown,
            _errorStartTagNameExpected,
          );
        }
        return _internalScan();
      case HtmlScannerState.withinTag:
        if (_stream.skipWhitespace()) {
          _hasSpaceAfterTag = true;
          return _finishToken(offset, HtmlTokenType.whitespace);
        }
        if (_hasSpaceAfterTag) {
          _lastAttributeName = _nextAttributeName();
          if (_lastAttributeName.isNotEmpty) {
            _state = HtmlScannerState.afterAttributeName;
            _hasSpaceAfterTag = false;
            return _finishToken(offset, HtmlTokenType.attributeName);
          }
        }
        if (_stream.advanceIfChars(<int>[_slash, _greaterthan])) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(offset, HtmlTokenType.startTagSelfClose);
        }
        if (_stream.advanceIfChar(_greaterthan)) {
          if (_lastTag == 'script') {
            if (_lastTypeValue.isNotEmpty &&
                (_htmlScriptContents[_lastTypeValue] ?? false)) {
              _state = HtmlScannerState.withinContent;
            } else {
              _state = HtmlScannerState.withinScriptContent;
            }
          } else if (_lastTag == 'style') {
            _state = HtmlScannerState.withinStyleContent;
          } else {
            _state = HtmlScannerState.withinContent;
          }
          return _finishToken(offset, HtmlTokenType.startTagClose);
        }
        if (_emitPseudoCloseTags && _stream.peekChar() == _lessthan) {
          _state = HtmlScannerState.withinContent;
          return _finishToken(
            offset,
            HtmlTokenType.startTagClose,
            _errorClosingBracketMissing,
          );
        }
        _stream.advance(1);
        return _finishToken(
          offset,
          HtmlTokenType.unknown,
          _errorUnexpectedCharacterInTag,
        );
      case HtmlScannerState.afterAttributeName:
        if (_stream.skipWhitespace()) {
          _hasSpaceAfterTag = true;
          return _finishToken(offset, HtmlTokenType.whitespace);
        }
        if (_stream.advanceIfChar(_equals)) {
          _state = HtmlScannerState.beforeAttributeValue;
          return _finishToken(offset, HtmlTokenType.delimiterAssign);
        }
        _state = HtmlScannerState.withinTag;
        return _internalScan();
      case HtmlScannerState.beforeAttributeValue:
        if (_stream.skipWhitespace()) {
          return _finishToken(offset, HtmlTokenType.whitespace);
        }
        String attributeValue = _stream.advanceIfRegExp(
          _unquotedAttributeValuePattern,
        );
        if (attributeValue.isNotEmpty) {
          if (_stream.peekChar() == _greaterthan &&
              _stream.peekChar(-1) == _slash) {
            // <foo bar=http://foo/>
            _stream.goBack(1);
            attributeValue = attributeValue.substring(
              0,
              attributeValue.length - 1,
            );
          }
          if (_lastAttributeName == 'type') {
            _lastTypeValue = attributeValue;
          }
          if (attributeValue.isNotEmpty) {
            _state = HtmlScannerState.withinTag;
            _hasSpaceAfterTag = false;
            return _finishToken(offset, HtmlTokenType.attributeValue);
          }
        }
        final int ch = _stream.peekChar();
        if (ch == _singleQuote || ch == _doubleQuote) {
          _stream.advance(1); // consume quote
          if (_stream.advanceUntilChar(ch)) {
            _stream.advance(1); // consume quote
          }
          if (_lastAttributeName == 'type') {
            _lastTypeValue = _jsSubstring(
              _stream.getSource(),
              offset + 1,
              _stream.pos() - 1,
            );
          }
          _state = HtmlScannerState.withinTag;
          _hasSpaceAfterTag = false;
          return _finishToken(offset, HtmlTokenType.attributeValue);
        }
        _state = HtmlScannerState.withinTag;
        _hasSpaceAfterTag = false;
        return _internalScan();
      case HtmlScannerState.withinScriptContent:
        // See http://stackoverflow.com/questions/14574471
        int scriptState = 1;
        while (!_stream.eos()) {
          final String match = _stream.advanceIfRegExp(_scriptContentPattern);
          if (match.isEmpty) {
            _stream.goToEnd();
            return _finishToken(offset, HtmlTokenType.script);
          } else if (match == '<!--') {
            if (scriptState == 1) scriptState = 2;
          } else if (match == '-->') {
            scriptState = 1;
          } else if (match.length < 2 || match[1] != '/') {
            // <script
            if (scriptState == 2) scriptState = 3;
          } else {
            // </script
            if (scriptState == 3) {
              scriptState = 2;
            } else {
              _stream.goBack(match.length); // to the closing tag start
              break;
            }
          }
        }
        _state = HtmlScannerState.withinContent;
        if (offset < _stream.pos()) {
          return _finishToken(offset, HtmlTokenType.script);
        }
        return _internalScan();
      case HtmlScannerState.withinStyleContent:
        _stream.advanceUntilRegExp(_styleContentPattern);
        _state = HtmlScannerState.withinContent;
        if (offset < _stream.pos()) {
          return _finishToken(offset, HtmlTokenType.styles);
        }
        return _internalScan();
    }
  }

  /// Upstream `getTokenType()`.
  HtmlTokenType getTokenType() => _tokenType;

  /// Upstream `getTokenOffset()` (0-based UTF-16 offset).
  int getTokenOffset() => _tokenOffset;

  /// Upstream `getTokenLength()`.
  int getTokenLength() => _stream.pos() - _tokenOffset;

  /// Upstream `getTokenEnd()`.
  int getTokenEnd() => _stream.pos();

  /// Upstream `getTokenText()`.
  String getTokenText() =>
      _jsSubstring(_stream.getSource(), _tokenOffset, _stream.pos());

  /// Upstream `getScannerState()`.
  HtmlScannerState getScannerState() => _state;

  /// Upstream `getTokenError()` (the untranslated l10n message, or `null`).
  String? getTokenError() => _tokenError;
}
