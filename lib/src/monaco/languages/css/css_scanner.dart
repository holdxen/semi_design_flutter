// CSS tokenizer for the language core (parser, folding and validators).
//
// This is a small CSS Syntax Level 3 style scanner used by `css_parser.dart`
// and `css_folding.dart`. It is intentionally independent from the Monarch
// tokenizer in `lib/src/monaco/languages/css_tokenizer.dart`, which produces
// editor highlight tokens line-by-line; this scanner produces a whole-document
// token stream with exact offsets and reports lexical errors (`/*` and string
// literals that never close) that the upstream CSS language service silently
// tolerates.
//
// Token rules follow CSS Syntax:
//   * identifiers support CSS escapes and vendor/custom-property prefixes;
//   * numbers include sign, fraction, exponent and an optional unit/`%`;
//   * strings end at the matching quote, an unescaped line break, or EOF;
//   * `/* ... */` comments are tokens (skipped by the parser, kept by folding);
//   * `//` is *not* a CSS comment (matching upstream
//     `vscode-css-languageservice` CSS); the Monarch highlighter and formatter
//     tolerate it as a non-standard extension. With `lineComments: true`
//     (SCSS/LESS, mirroring upstream `SCSSScanner`/`LESSScanner`) `//` starts a
//     comment that runs to the end of the line, except inside `url(...)`
//     (upstream sets `inURL` while the parser rescans the URL literal). Line
//     comments are emitted as `comment` tokens when `includeComments` is set
//     and never produce a lexical issue.
//   * with `lessEscapes: true` (LESS only, mirroring upstream
//     `LESSScanner.escapedJavaScript`) a backtick literal runs to the next
//     backtick (`escapedJavaScript`) or to EOF (`badEscapedJavaScript`); CSS
//     and SCSS scanners never emit these token kinds. The SCSS/LESS parser
//     passes `lessEscapes: _isLess`.
//
// Pure Dart: no Flutter, no controller, no `Document`.

/// Token kinds produced by [CssScanner].
enum CssTokenType {
  eof,
  comment,
  ident,
  atKeyword,
  string,
  number,
  hash,
  colon,
  semicolon,
  comma,
  curlyL,
  curlyR,
  parenL,
  parenR,
  bracketL,
  bracketR,
  combinator,
  star,
  slash,
  equals,
  bang,
  ampersand,
  pipe,
  caret,
  dollar,
  dot,
  percent,
  delimiter,
  // LESS-only escaped JavaScript literal (`` `...` ``): upstream
  // `LESSScanner.escapedJavaScript` distinguishes a closed literal
  // (`EscapedJavaScript`) from one running to the end of the input
  // (`BadEscapedJavaScript`). CSS/SCSS scanners never emit these.
  escapedJavaScript,
  badEscapedJavaScript,
}

/// A lexical token with UTF-16 offsets (`end` exclusive).
class CssToken {
  const CssToken({
    required this.type,
    required this.start,
    required this.end,
    required this.text,
    this.leadingWhitespace = false,
  });

  final CssTokenType type;
  final int start;
  final int end;
  final String text;

  /// Whether whitespace or a comment separated this token from the previous
  /// one (used for selector descendant combinators and value term separation).
  final bool leadingWhitespace;

  bool get isTrivia => type == CssTokenType.comment;

  @override
  String toString() =>
      'CssToken(${type.name} @$start..$end ${text == '\n' ? r'\n' : text})';
}

/// A lexical problem found while scanning.
enum CssScanIssueCode { unclosedString, unclosedComment }

class CssScanIssue {
  const CssScanIssue({
    required this.code,
    required this.start,
    required this.end,
    required this.message,
  });

  final CssScanIssueCode code;
  final int start;
  final int end;
  final String message;
}

/// Whole-document CSS scanner.
class CssScanner {
  CssScanner(
    this.text, {
    this.lineComments = false,
    this.lessEscapes = false,
  });

  final String text;

  /// Whether `// ...` to end of line is a comment (SCSS/LESS scanners).
  final bool lineComments;

  /// Whether backtick `` `...` `` escaped JavaScript literals are scanned
  /// (upstream `LESSScanner.escapedJavaScript`, LESS only).
  final bool lessEscapes;

  final List<CssScanIssue> issues = <CssScanIssue>[];

  /// Scans the whole document.
  ///
  /// When [includeComments] is true, comments are emitted as tokens in the
  /// stream (used by folding to compute `prevToken` and comment ranges).
  /// Otherwise comments are skipped, but their presence still sets
  /// [CssToken.leadingWhitespace] on the following token.
  List<CssToken> tokenize({bool includeComments = false}) {
    final List<CssToken> tokens = <CssToken>[];
    int i = 0;
    bool hadWhitespace = false;
    final int length = text.length;
    // Upstream SCSS/LESS scanners skip `//` comments unless `inURL` is set
    // while scanning a raw `url(...)` literal. Track that here so unquoted
    // URLs such as `url(http://x/y.png)` keep their `//`.
    bool urlPending = false;
    bool inUrl = false;
    int urlParenDepth = 0;

    void emit(CssTokenType type, int start, int end, {bool ws = false}) {
      final String tokenText = text.substring(start, end);
      tokens.add(
        CssToken(
          type: type,
          start: start,
          end: end,
          text: tokenText,
          leadingWhitespace: ws,
        ),
      );
      if (type == CssTokenType.comment || type == CssTokenType.eof) return;
      if (inUrl) {
        if (type == CssTokenType.parenL) {
          urlParenDepth++;
        } else if (type == CssTokenType.parenR) {
          urlParenDepth--;
          if (urlParenDepth == 0) inUrl = false;
        }
        return;
      }
      if (urlPending && type == CssTokenType.parenL) {
        inUrl = true;
        urlParenDepth = 1;
        urlPending = false;
        return;
      }
      final String lower = tokenText.toLowerCase();
      urlPending =
          type == CssTokenType.ident &&
          (lower == 'url' || lower == 'url-prefix');
    }

    while (i < length) {
      final int code = text.codeUnitAt(i);
      // Whitespace.
      if (_isWhitespace(code)) {
        hadWhitespace = true;
        i++;
        continue;
      }
      // Block comment.
      if (code == 0x2F /* / */ &&
          i + 1 < length &&
          text.codeUnitAt(i + 1) == 0x2A /* * */) {
        final int start = i;
        final int close = text.indexOf('*/', i + 2);
        int end;
        if (close < 0) {
          end = length;
          issues.add(
            CssScanIssue(
              code: CssScanIssueCode.unclosedComment,
              start: start,
              end: end,
              message: 'Unterminated comment',
            ),
          );
        } else {
          end = close + 2;
        }
        if (includeComments) {
          emit(
            CssTokenType.comment,
            start,
            end,
            ws: hadWhitespace,
          );
        }
        hadWhitespace = true;
        i = end;
        continue;
      }
      // SCSS/LESS line comment (`// ...` to end of line), unless the scanner
      // is inside a raw `url(...)` literal.
      if (lineComments &&
          !inUrl &&
          code == 0x2F /* / */ &&
          i + 1 < length &&
          text.codeUnitAt(i + 1) == 0x2F /* / */) {
        final int start = i;
        int end = i + 2;
        while (end < length) {
          final int c = text.codeUnitAt(end);
          if (c == 0x0A || c == 0x0D || c == 0x0C) break;
          end++;
        }
        if (includeComments) {
          emit(CssTokenType.comment, start, end, ws: hadWhitespace);
        }
        hadWhitespace = true;
        i = end;
        continue;
      }
      // LESS escaped JavaScript literal (upstream `LESSScanner.
      // escapedJavaScript`): a backtick runs to the next backtick or EOF; an
      // unclosed one becomes `BadEscapedJavaScript`.
      if (lessEscapes && code == 0x60 /* ` */) {
        final int start = i;
        int end = i + 1;
        while (end < length && text.codeUnitAt(end) != 0x60) {
          end++;
        }
        final bool closed = end < length;
        if (closed) end++;
        emit(
          closed
              ? CssTokenType.escapedJavaScript
              : CssTokenType.badEscapedJavaScript,
          start,
          end,
          ws: hadWhitespace,
        );
        hadWhitespace = false;
        i = end;
        continue;
      }
      // Strings.
      if (code == 0x22 /* " */ || code == 0x27 /* ' */) {
        final int start = i;
        final int quote = code;
        int j = i + 1;
        bool closed = false;
        while (j < length) {
          final int c = text.codeUnitAt(j);
          if (c == 0x5C /* \ */) {
            // Escape: skip the escaped code point (handle CRLF as one break).
            if (j + 1 < length) {
              final int next = text.codeUnitAt(j + 1);
              if (next == 0x0D &&
                  j + 2 < length &&
                  text.codeUnitAt(j + 2) == 0x0A) {
                j += 3;
              } else {
                j += 2;
              }
              continue;
            }
            j++;
            continue;
          }
          if (c == quote) {
            closed = true;
            j++;
            break;
          }
          if (c == 0x0A || c == 0x0D) {
            // Unescaped newline ends the (bad) string before the newline.
            break;
          }
          j++;
        }
        if (!closed) {
          issues.add(
            CssScanIssue(
              code: CssScanIssueCode.unclosedString,
              start: start,
              end: j,
              message: 'Unterminated string',
            ),
          );
        }
        emit(CssTokenType.string, start, j, ws: hadWhitespace);
        hadWhitespace = false;
        i = j;
        continue;
      }
      // At-keyword.
      if (code == 0x40 /* @ */) {
        final int start = i;
        final int nameEnd = _scanIdent(i + 1);
        if (nameEnd > i + 1) {
          emit(CssTokenType.atKeyword, start, nameEnd, ws: hadWhitespace);
          hadWhitespace = false;
          i = nameEnd;
        } else {
          emit(CssTokenType.delimiter, start, i + 1, ws: hadWhitespace);
          hadWhitespace = false;
          i++;
        }
        continue;
      }
      // Hash.
      if (code == 0x23 /* # */) {
        final int start = i;
        int j = i + 1;
        while (j < length) {
          final int c = text.codeUnitAt(j);
          if (_isNameChar(c)) {
            j++;
          } else if (c == 0x5C /* \ */) {
            // Escapes are allowed in hash tokens (`#a\000062`).
            j = _scanIdent(j);
          } else {
            break;
          }
        }
        if (j > i + 1) {
          emit(CssTokenType.hash, start, j, ws: hadWhitespace);
          hadWhitespace = false;
          i = j;
        } else {
          emit(CssTokenType.delimiter, start, i + 1, ws: hadWhitespace);
          hadWhitespace = false;
          i++;
        }
        continue;
      }
      // Numbers (and dimensions / percentages).
      if (_isNumberStart(i)) {
        final int start = i;
        final int end = _scanNumber(i);
        emit(CssTokenType.number, start, end, ws: hadWhitespace);
        hadWhitespace = false;
        i = end;
        continue;
      }
      // Identifiers.
      if (_isIdentStart(i)) {
        final int start = i;
        final int end = _scanIdent(i);
        emit(CssTokenType.ident, start, end, ws: hadWhitespace);
        hadWhitespace = false;
        i = end;
        continue;
      }
      // Punctuation.
      final CssTokenType? type = _punctuation(code);
      if (type != null) {
        emit(type, i, i + 1, ws: hadWhitespace);
        hadWhitespace = false;
        i++;
        continue;
      }
      // Unknown character.
      int j = i + 1;
      if (text.codeUnitAt(i) >= 0xD800) {
        // Keep surrogate pairs together.
        if (text.codeUnitAt(i) <= 0xDBFF && j < length) j++;
      }
      emit(CssTokenType.delimiter, i, j, ws: hadWhitespace);
      hadWhitespace = false;
      i = j;
    }
    tokens.add(
      CssToken(
        type: CssTokenType.eof,
        start: length,
        end: length,
        text: '',
        leadingWhitespace: hadWhitespace,
      ),
    );
    return tokens;
  }

  static bool _isWhitespace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

  static bool _isNameChar(int c) =>
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x30 && c <= 0x39) ||
      c == 0x5F /* _ */ ||
      c == 0x2D /* - */ ||
      c >= 0x80;

  static bool _isNameStart(int c) =>
      (c >= 0x61 && c <= 0x7A) ||
      (c >= 0x41 && c <= 0x5A) ||
      c == 0x5F /* _ */ ||
      c >= 0x80;

  bool _isIdentStart(int i) {
    final int c = text.codeUnitAt(i);
    if (_isNameStart(c)) return true;
    if (c == 0x5C /* \ */) {
      return i + 1 < text.length;
    }
    if (c == 0x2D /* - */) {
      if (i + 1 >= text.length) return false;
      final int next = text.codeUnitAt(i + 1);
      if (_isNameStart(next) || next == 0x2D || next == 0x5C) return true;
      return false;
    }
    return false;
  }

  bool _isNumberStart(int i) {
    final int c = text.codeUnitAt(i);
    if (c >= 0x30 && c <= 0x39) return true;
    if (c == 0x2E /* . */) {
      return i + 1 < text.length &&
          text.codeUnitAt(i + 1) >= 0x30 &&
          text.codeUnitAt(i + 1) <= 0x39;
    }
    if (c == 0x2B /* + */ || c == 0x2D /* - */) {
      if (i + 1 >= text.length) return false;
      final int next = text.codeUnitAt(i + 1);
      if (next >= 0x30 && next <= 0x39) return true;
      if (next == 0x2E &&
          i + 2 < text.length &&
          text.codeUnitAt(i + 2) >= 0x30 &&
          text.codeUnitAt(i + 2) <= 0x39) {
        return true;
      }
    }
    return false;
  }

  int _scanNumber(int start) {
    int i = start;
    final int length = text.length;
    if (i < length &&
        (text.codeUnitAt(i) == 0x2B || text.codeUnitAt(i) == 0x2D)) {
      i++;
    }
    while (i < length &&
        text.codeUnitAt(i) >= 0x30 &&
        text.codeUnitAt(i) <= 0x39) {
      i++;
    }
    if (i < length && text.codeUnitAt(i) == 0x2E) {
      i++;
      while (i < length &&
          text.codeUnitAt(i) >= 0x30 &&
          text.codeUnitAt(i) <= 0x39) {
        i++;
      }
    }
    if (i < length &&
        (text.codeUnitAt(i) == 0x65 || text.codeUnitAt(i) == 0x45)) {
      int j = i + 1;
      if (j < length &&
          (text.codeUnitAt(j) == 0x2B || text.codeUnitAt(j) == 0x2D)) {
        j++;
      }
      int digits = 0;
      while (j < length &&
          text.codeUnitAt(j) >= 0x30 &&
          text.codeUnitAt(j) <= 0x39) {
        digits++;
        j++;
      }
      if (digits > 0) i = j;
    }
    // Unit or percentage.
    if (i < length && text.codeUnitAt(i) == 0x25 /* % */) {
      i++;
    } else if (i < length && _isIdentStart(i)) {
      i = _scanIdent(i);
    }
    return i;
  }

  int _scanIdent(int start) {
    int i = start;
    final int length = text.length;
    while (i < length) {
      final int c = text.codeUnitAt(i);
      if (_isNameChar(c)) {
        i++;
        continue;
      }
      if (c == 0x5C /* \ */) {
        int j = i + 1;
        if (j >= length) {
          i = j;
          break;
        }
        // Hex escape: up to 6 hex digits + optional whitespace.
        int hexDigits = 0;
        while (j < length && hexDigits < 6 && _isHex(text.codeUnitAt(j))) {
          j++;
          hexDigits++;
        }
        if (hexDigits > 0) {
          if (j < length && _isWhitespace(text.codeUnitAt(j))) {
            if (text.codeUnitAt(j) == 0x0D &&
                j + 1 < length &&
                text.codeUnitAt(j + 1) == 0x0A) {
              j += 2;
            } else {
              j++;
            }
          }
          i = j;
          continue;
        }
        // Escaped single character.
        i = j + 1;
        continue;
      }
      break;
    }
    return i;
  }

  static bool _isHex(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x61 && c <= 0x66) ||
      (c >= 0x41 && c <= 0x46);

  static CssTokenType? _punctuation(int c) {
    switch (c) {
      case 0x7B:
        return CssTokenType.curlyL;
      case 0x7D:
        return CssTokenType.curlyR;
      case 0x28:
        return CssTokenType.parenL;
      case 0x29:
        return CssTokenType.parenR;
      case 0x5B:
        return CssTokenType.bracketL;
      case 0x5D:
        return CssTokenType.bracketR;
      case 0x3A:
        return CssTokenType.colon;
      case 0x3B:
        return CssTokenType.semicolon;
      case 0x2C:
        return CssTokenType.comma;
      case 0x3E:
      case 0x2B:
      case 0x7E:
        return CssTokenType.combinator;
      case 0x2A:
        return CssTokenType.star;
      case 0x2F:
        return CssTokenType.slash;
      case 0x3D:
        return CssTokenType.equals;
      case 0x21:
        return CssTokenType.bang;
      case 0x26:
        return CssTokenType.ampersand;
      case 0x7C:
        return CssTokenType.pipe;
      case 0x5E:
        return CssTokenType.caret;
      case 0x24:
        return CssTokenType.dollar;
      case 0x2E:
        return CssTokenType.dot;
      case 0x25:
        return CssTokenType.percent;
      default:
        return null;
    }
  }
}
