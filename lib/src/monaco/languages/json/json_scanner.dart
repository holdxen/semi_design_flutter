// JSONC scanner.
//
// Direct port of `jsonc-parser`'s scanner
// (`jsonc-parser/lib/umd/impl/scanner.js`), the scanner behind
// `vscode-json-languageservice`'s JSON validation, formatting, folding and
// selection ranges. Token kinds, scan errors, escape handling and the
// lenient-unknown-token recovery match the upstream implementation.
//
// Pure Dart: depends only on `dart:core`.

/// Token kinds, with the same numeric values as upstream `SyntaxKind`.
enum JsonSyntaxKind {
  openBraceToken(1),
  closeBraceToken(2),
  openBracketToken(3),
  closeBracketToken(4),
  commaToken(5),
  colonToken(6),
  nullKeyword(7),
  trueKeyword(8),
  falseKeyword(9),
  stringLiteral(10),
  numericLiteral(11),
  lineCommentTrivia(12),
  blockCommentTrivia(13),
  lineBreakTrivia(14),
  trivia(15),
  unknown(16),
  eof(17);

  const JsonSyntaxKind(this.code);

  final int code;
}

/// Scan errors, with the same numeric values as upstream `ScanError`.
enum JsonScanError {
  none(0),
  unexpectedEndOfComment(1),
  unexpectedEndOfString(2),
  unexpectedEndOfNumber(3),
  invalidUnicode(4),
  invalidEscapeCharacter(5),
  invalidCharacter(6);

  const JsonScanError(this.code);

  final int code;
}

class _CharCodes {
  static const int lineFeed = 10;
  static const int carriageReturn = 13;
  static const int space = 32;
  static const int tab = 9;
  static const int doubleQuote = 34;
  static const int asterisk = 42;
  static const int plus = 43;
  static const int comma = 44;
  static const int minus = 45;
  static const int dot = 46;
  static const int slash = 47;
  static const int digit0 = 48;
  static const int digit9 = 57;
  static const int colon = 58;
  static const int A = 65;
  static const int E = 69;
  static const int F = 70;
  static const int openBracket = 91;
  static const int backslash = 92;
  static const int closeBracket = 93;
  static const int a = 97;
  static const int b = 98;
  static const int e = 101;
  static const int f = 102;
  static const int n = 110;
  static const int r = 114;
  static const int t = 116;
  static const int u = 117;
  static const int openBrace = 123;
  static const int closeBrace = 125;
}

/// Scanner over a JSON/JSONC text.
///
/// Mirrors upstream `createScanner(text, ignoreTrivia)`: when [ignoreTrivia]
/// is true, comments, whitespace and line breaks are skipped by [scan] (used
/// by selection ranges); otherwise they are returned as tokens (used by
/// parsing, formatting and folding).
class JsonScanner {
  JsonScanner(this._text, {this.ignoreTrivia = false})
      : _length = _text.length;

  final String _text;
  final int _length;

  /// Whether comments, whitespace and line breaks are skipped by [scan].
  final bool ignoreTrivia;

  int _pos = 0;
  String _value = '';
  int _tokenOffset = 0;
  JsonSyntaxKind _token = JsonSyntaxKind.unknown;
  int _lineNumber = 0;
  int _tokenStartLine = 0;
  int _tokenLineStartOffset = 0;
  int _prevTokenLineStartOffset = 0;
  JsonScanError _scanError = JsonScanError.none;

  // -------------------------------------------------------------------------
  // Public state accessors (upstream getters).
  // -------------------------------------------------------------------------

  int get position => _pos;
  JsonSyntaxKind get token => _token;
  String get tokenValue => _value;
  int get tokenOffset => _tokenOffset;
  int get tokenLength => _pos - _tokenOffset;
  JsonScanError get tokenError => _scanError;

  /// 0-based start line of the current token.
  ///
  /// Captured when the token starts, so a token that spans lines (a block
  /// comment) still reports its opening line like upstream's
  /// `getTokenStartLine` (`lineStartOffset`).
  int get tokenStartLine => _tokenStartLine;

  /// 0-based start character of the current token.
  int get tokenStartCharacter => _tokenOffset - _prevTokenLineStartOffset;

  /// Upstream `setPosition`: resets the lookahead token and error state.
  void setPosition(int newPosition) {
    _pos = newPosition;
    _value = '';
    _tokenOffset = 0;
    _token = JsonSyntaxKind.unknown;
    _scanError = JsonScanError.none;
  }

  /// Scans the next token and returns its kind.
  JsonSyntaxKind scan() {
    if (!ignoreTrivia) return _scanNext();
    JsonSyntaxKind result;
    do {
      result = _scanNext();
    } while (result.code >= JsonSyntaxKind.lineCommentTrivia.code &&
        result.code <= JsonSyntaxKind.trivia.code);
    return result;
  }

  // -------------------------------------------------------------------------
  // Scanner internals.
  // -------------------------------------------------------------------------

  /// JS `charCodeAt` semantics: out-of-range -> -1 (NaN comparisons are false).
  int _charCodeAt(int index) =>
      index >= 0 && index < _length ? _text.codeUnitAt(index) : -1;

  static bool _isWhiteSpace(int ch) => ch == _CharCodes.space || ch == _CharCodes.tab;

  static bool _isLineBreak(int ch) =>
      ch == _CharCodes.lineFeed || ch == _CharCodes.carriageReturn;

  static bool _isDigit(int ch) => ch >= _CharCodes.digit0 && ch <= _CharCodes.digit9;

  int _scanHexDigits(int count, bool exact) {
    int digits = 0;
    int value = 0;
    while (digits < count || !exact) {
      final int ch = _charCodeAt(_pos);
      if (ch >= _CharCodes.digit0 && ch <= _CharCodes.digit9) {
        value = value * 16 + ch - _CharCodes.digit0;
      } else if (ch >= _CharCodes.A && ch <= _CharCodes.F) {
        value = value * 16 + ch - _CharCodes.A + 10;
      } else if (ch >= _CharCodes.a && ch <= _CharCodes.f) {
        value = value * 16 + ch - _CharCodes.a + 10;
      } else {
        break;
      }
      _pos++;
      digits++;
    }
    if (digits < count) value = -1;
    return value;
  }

  String _scanNumber() {
    final int start = _pos;
    if (_charCodeAt(_pos) == _CharCodes.digit0) {
      _pos++;
    } else {
      _pos++;
      while (_pos < _length && _isDigit(_charCodeAt(_pos))) {
        _pos++;
      }
    }
    if (_pos < _length && _charCodeAt(_pos) == _CharCodes.dot) {
      _pos++;
      if (_pos < _length && _isDigit(_charCodeAt(_pos))) {
        _pos++;
        while (_pos < _length && _isDigit(_charCodeAt(_pos))) {
          _pos++;
        }
      } else {
        _scanError = JsonScanError.unexpectedEndOfNumber;
        return _text.substring(start, _pos);
      }
    }
    int end = _pos;
    if (_pos < _length &&
        (_charCodeAt(_pos) == _CharCodes.E ||
            _charCodeAt(_pos) == _CharCodes.e)) {
      _pos++;
      if (_pos < _length &&
          (_charCodeAt(_pos) == _CharCodes.plus ||
              _charCodeAt(_pos) == _CharCodes.minus)) {
        _pos++;
      }
      if (_pos < _length && _isDigit(_charCodeAt(_pos))) {
        _pos++;
        while (_pos < _length && _isDigit(_charCodeAt(_pos))) {
          _pos++;
        }
        end = _pos;
      } else {
        _scanError = JsonScanError.unexpectedEndOfNumber;
      }
    }
    return _text.substring(start, end);
  }

  String _scanString() {
    final StringBuffer result = StringBuffer();
    int start = _pos;
    while (true) {
      if (_pos >= _length) {
        result.write(_text.substring(start, _pos));
        _scanError = JsonScanError.unexpectedEndOfString;
        break;
      }
      final int ch = _charCodeAt(_pos);
      if (ch == _CharCodes.doubleQuote) {
        result.write(_text.substring(start, _pos));
        _pos++;
        break;
      }
      if (ch == _CharCodes.backslash) {
        result.write(_text.substring(start, _pos));
        _pos++;
        if (_pos >= _length) {
          _scanError = JsonScanError.unexpectedEndOfString;
          break;
        }
        final int ch2 = _charCodeAt(_pos);
        _pos++;
        switch (ch2) {
          case _CharCodes.doubleQuote:
            result.write('"');
          case _CharCodes.backslash:
            result.write(r'\');
          case _CharCodes.slash:
            result.write('/');
          case _CharCodes.b:
            result.write('\b');
          case _CharCodes.f:
            result.write('\f');
          case _CharCodes.n:
            result.write('\n');
          case _CharCodes.r:
            result.write('\r');
          case _CharCodes.t:
            result.write('\t');
          case _CharCodes.u:
            final int ch3 = _scanHexDigits(4, true);
            if (ch3 >= 0) {
              result.writeCharCode(ch3);
            } else {
              _scanError = JsonScanError.invalidUnicode;
            }
          default:
            _scanError = JsonScanError.invalidEscapeCharacter;
        }
        start = _pos;
        continue;
      }
      if (ch >= 0 && ch <= 0x1f) {
        if (_isLineBreak(ch)) {
          result.write(_text.substring(start, _pos));
          _scanError = JsonScanError.unexpectedEndOfString;
          break;
        } else {
          _scanError = JsonScanError.invalidCharacter;
          // Mark as error but continue with the string.
        }
      }
      _pos++;
    }
    return result.toString();
  }

  bool _isUnknownContentCharacter(int code) {
    if (_isWhiteSpace(code) || _isLineBreak(code)) return false;
    switch (code) {
      case _CharCodes.closeBrace:
      case _CharCodes.closeBracket:
      case _CharCodes.openBrace:
      case _CharCodes.openBracket:
      case _CharCodes.doubleQuote:
      case _CharCodes.colon:
      case _CharCodes.comma:
      case _CharCodes.slash:
        return false;
    }
    return true;
  }

  JsonSyntaxKind _scanNext() {
    _value = '';
    _scanError = JsonScanError.none;
    _tokenOffset = _pos;
    _tokenStartLine = _lineNumber;
    _prevTokenLineStartOffset = _tokenLineStartOffset;
    if (_pos >= _length) {
      _tokenOffset = _length;
      return _token = JsonSyntaxKind.eof;
    }

    int code = _charCodeAt(_pos);

    // Trivia: whitespace.
    if (_isWhiteSpace(code)) {
      do {
        _pos++;
        _value += String.fromCharCode(code);
        code = _charCodeAt(_pos);
      } while (_isWhiteSpace(code));
      return _token = JsonSyntaxKind.trivia;
    }

    // Trivia: newlines.
    if (_isLineBreak(code)) {
      _pos++;
      _value += String.fromCharCode(code);
      if (code == _CharCodes.carriageReturn &&
          _charCodeAt(_pos) == _CharCodes.lineFeed) {
        _pos++;
        _value += '\n';
      }
      _lineNumber++;
      _tokenLineStartOffset = _pos;
      return _token = JsonSyntaxKind.lineBreakTrivia;
    }

    switch (code) {
      case _CharCodes.openBrace:
        _pos++;
        return _token = JsonSyntaxKind.openBraceToken;
      case _CharCodes.closeBrace:
        _pos++;
        return _token = JsonSyntaxKind.closeBraceToken;
      case _CharCodes.openBracket:
        _pos++;
        return _token = JsonSyntaxKind.openBracketToken;
      case _CharCodes.closeBracket:
        _pos++;
        return _token = JsonSyntaxKind.closeBracketToken;
      case _CharCodes.colon:
        _pos++;
        return _token = JsonSyntaxKind.colonToken;
      case _CharCodes.comma:
        _pos++;
        return _token = JsonSyntaxKind.commaToken;
      case _CharCodes.doubleQuote:
        _pos++;
        _value = _scanString();
        return _token = JsonSyntaxKind.stringLiteral;
      case _CharCodes.slash:
        // Upstream quirk: `start = pos - 1`, so `getTokenValue()` includes the
        // character before the comment (JS `substring(-1, ...)` clamps to 0).
        // Token offsets/lengths (what every upstream consumer uses) are
        // unaffected. We keep the value identical to upstream.
        final int start = _pos - 1;
        // Single-line comment.
        if (_charCodeAt(_pos + 1) == _CharCodes.slash) {
          _pos += 2;
          while (_pos < _length) {
            if (_isLineBreak(_charCodeAt(_pos))) break;
            _pos++;
          }
          _value = _text.substring(start < 0 ? 0 : start, _pos);
          return _token = JsonSyntaxKind.lineCommentTrivia;
        }
        // Multi-line comment.
        if (_charCodeAt(_pos + 1) == _CharCodes.asterisk) {
          _pos += 2;
          final int safeLength = _length - 1; // For lookahead.
          bool commentClosed = false;
          while (_pos < safeLength) {
            final int ch = _charCodeAt(_pos);
            if (ch == _CharCodes.asterisk &&
                _charCodeAt(_pos + 1) == _CharCodes.slash) {
              _pos += 2;
              commentClosed = true;
              break;
            }
            _pos++;
            if (_isLineBreak(ch)) {
              if (ch == _CharCodes.carriageReturn &&
                  _charCodeAt(_pos) == _CharCodes.lineFeed) {
                _pos++;
              }
              _lineNumber++;
              _tokenLineStartOffset = _pos;
            }
          }
          if (!commentClosed) {
            _pos++;
            _scanError = JsonScanError.unexpectedEndOfComment;
          }
          _value = _text.substring(start < 0 ? 0 : start, _pos);
          return _token = JsonSyntaxKind.blockCommentTrivia;
        }
        // Just a single slash.
        _value += String.fromCharCode(code);
        _pos++;
        return _token = JsonSyntaxKind.unknown;
      case _CharCodes.minus:
        _value += String.fromCharCode(code);
        _pos++;
        if (_pos == _length || !_isDigit(_charCodeAt(_pos))) {
          return _token = JsonSyntaxKind.unknown;
        }
        // Found a minus followed by a number: fall through to scanNumber.
        _value += _scanNumber();
        return _token = JsonSyntaxKind.numericLiteral;
      case _CharCodes.digit0:
      case 49:
      case 50:
      case 51:
      case 52:
      case 53:
      case 54:
      case 55:
      case 56:
      case _CharCodes.digit9:
        _value += _scanNumber();
        return _token = JsonSyntaxKind.numericLiteral;
      default:
        // Literal or unknown symbol: read the full word.
        while (_pos < _length && _isUnknownContentCharacter(code)) {
          _pos++;
          code = _charCodeAt(_pos);
        }
        if (_tokenOffset != _pos) {
          _value = _text.substring(_tokenOffset, _pos);
          switch (_value) {
            case 'true':
              return _token = JsonSyntaxKind.trueKeyword;
            case 'false':
              return _token = JsonSyntaxKind.falseKeyword;
            case 'null':
              return _token = JsonSyntaxKind.nullKeyword;
          }
          return _token = JsonSyntaxKind.unknown;
        }
        _value += String.fromCharCode(code);
        _pos++;
        return _token = JsonSyntaxKind.unknown;
    }
  }
}
