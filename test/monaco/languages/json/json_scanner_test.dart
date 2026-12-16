// Scanner and text-coordinate tests.
//
// Expected token kinds/offsets/lengths/errors were checked against
// `jsonc-parser`'s scanner (the one used by vscode-json-languageservice); see
// `capture_upstream.mjs` and `json_scanner.dart`.
//
// `JsonTextDocument` line splitting mirrors LSP's
// `vscode-languageserver-textdocument` (CR, LF and CRLF line breaks, 1-based
// positions, out-of-range offsets/positions clamp).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  group('JsonScanner: non-trivia token stream', () {
    test('object, array, keywords, numbers and strings', () {
      const String text = '{"a": true, "b": [1, -2.5e3, null]}';
      final JsonScanner scanner = JsonScanner(text, ignoreTrivia: true);
      final List<List<Object?>> tokens = <List<Object?>>[];
      JsonSyntaxKind kind;
      do {
        kind = scanner.scan();
        tokens.add(<Object?>[
          kind.name,
          scanner.tokenOffset,
          scanner.tokenLength,
          scanner.tokenValue,
          scanner.tokenError.name,
        ]);
      } while (kind != JsonSyntaxKind.eof);

      expect(tokens, <List<Object?>>[
        <Object?>['openBraceToken', 0, 1, '', 'none'],
        <Object?>['stringLiteral', 1, 3, 'a', 'none'],
        <Object?>['colonToken', 4, 1, '', 'none'],
        <Object?>['trueKeyword', 6, 4, 'true', 'none'],
        <Object?>['commaToken', 10, 1, '', 'none'],
        <Object?>['stringLiteral', 12, 3, 'b', 'none'],
        <Object?>['colonToken', 15, 1, '', 'none'],
        <Object?>['openBracketToken', 17, 1, '', 'none'],
        <Object?>['numericLiteral', 18, 1, '1', 'none'],
        <Object?>['commaToken', 19, 1, '', 'none'],
        <Object?>['numericLiteral', 21, 6, '-2.5e3', 'none'],
        <Object?>['commaToken', 27, 1, '', 'none'],
        <Object?>['nullKeyword', 29, 4, 'null', 'none'],
        <Object?>['closeBracketToken', 33, 1, '', 'none'],
        <Object?>['closeBraceToken', 34, 1, '', 'none'],
        <Object?>['eof', 35, 0, '', 'none'],
      ]);
    });

    test('ignoreTrivia skips whitespace, line breaks and comments', () {
      final JsonScanner scanner =
          JsonScanner('a // c\n/* b */ 1', ignoreTrivia: true);
      final List<JsonSyntaxKind> kinds = <JsonSyntaxKind>[];
      final List<int> offsets = <int>[];
      JsonSyntaxKind kind;
      do {
        kind = scanner.scan();
        kinds.add(kind);
        offsets.add(scanner.tokenOffset);
      } while (kind != JsonSyntaxKind.eof);
      expect(kinds, <JsonSyntaxKind>[
        JsonSyntaxKind.unknown, // `a`
        JsonSyntaxKind.numericLiteral,
        JsonSyntaxKind.eof,
      ]);
      expect(offsets, <int>[0, 15, 16]);
    });

    test('without ignoreTrivia comments/trivia are returned as tokens', () {
      final JsonScanner scanner = JsonScanner('a // c\n/* b */ 1');
      final List<List<Object?>> tokens = <List<Object?>>[];
      JsonSyntaxKind kind;
      do {
        kind = scanner.scan();
        tokens.add(<Object?>[
          kind.name,
          scanner.tokenOffset,
          scanner.tokenLength,
          scanner.tokenError.name,
        ]);
      } while (kind != JsonSyntaxKind.eof);

      expect(tokens, <List<Object?>>[
        <Object?>['unknown', 0, 1, 'none'],
        <Object?>['trivia', 1, 1, 'none'],
        // Line comment token range is `// c` (the token value quirk that
        // upstream's `start = pos - 1` produces does not affect ranges).
        <Object?>['lineCommentTrivia', 2, 4, 'none'],
        <Object?>['lineBreakTrivia', 6, 1, 'none'],
        <Object?>['blockCommentTrivia', 7, 7, 'none'],
        <Object?>['trivia', 14, 1, 'none'],
        <Object?>['numericLiteral', 15, 1, 'none'],
        <Object?>['eof', 16, 0, 'none'],
      ]);
    });

    test('comment token values follow the upstream token-value convention', () {
      final JsonScanner line = JsonScanner('a// x\n1', ignoreTrivia: false);
      expect(line.scan(), JsonSyntaxKind.unknown); // `a`
      expect(line.scan(), JsonSyntaxKind.lineCommentTrivia);
      expect(line.tokenOffset, 1);
      expect(line.tokenLength, 4);
      expect(line.tokenValue, 'a// x');
      expect(line.scan(), JsonSyntaxKind.lineBreakTrivia);
      expect(line.scan(), JsonSyntaxKind.numericLiteral);
      expect(line.tokenValue, '1');
    });

    test('trivia lines and block-comment line accounting', () {
      final JsonScanner scanner = JsonScanner('{\n  /* x\n  y */ "k"}');
      final List<int> commentTokenLines = <int>[];
      JsonSyntaxKind kind;
      do {
        kind = scanner.scan();
        if (kind == JsonSyntaxKind.blockCommentTrivia) {
          commentTokenLines.add(scanner.tokenStartLine);
        }
      } while (kind != JsonSyntaxKind.eof);
      // The block comment starts on line 2 (0-based line 1); newlines inside
      // it advance the scanner's line counter.
      expect(commentTokenLines, <int>[1]);
      expect(scanner.tokenStartLine, 2); // 0-based line 2 = line 3.
    });
  });

  group('JsonScanner: strings, escapes and literals', () {
    test('string escapes decode like JSON.stringify round-trips', () {
      final JsonScanner scanner =
          JsonScanner(r'"a\"b\\c\/d\b\f\n\r\t\u00e9"');
      expect(scanner.scan(), JsonSyntaxKind.stringLiteral);
      expect(scanner.tokenError, JsonScanError.none);
      expect(scanner.tokenValue, 'a"b\\c/d\b\f\n\r\t\u00e9');
      expect(scanner.tokenLength, 28);
    });

    test('unterminated string reports UnexpectedEndOfString', () {
      final JsonScanner scanner = JsonScanner('"abc');
      expect(scanner.scan(), JsonSyntaxKind.stringLiteral);
      expect(scanner.tokenValue, 'abc');
      expect(scanner.tokenError, JsonScanError.unexpectedEndOfString);
      expect(scanner.tokenOffset, 0);
      expect(scanner.tokenLength, 4);
    });

    test('invalid escape, unicode, control characters', () {
      final JsonScanner escape = JsonScanner(r'"\q"');
      expect(escape.scan(), JsonSyntaxKind.stringLiteral);
      expect(escape.tokenError, JsonScanError.invalidEscapeCharacter);
      expect(escape.tokenValue, '');
      expect(escape.tokenLength, 4);

      final JsonScanner unicode = JsonScanner(r'"\u12"');
      expect(unicode.scan(), JsonSyntaxKind.stringLiteral);
      expect(unicode.tokenError, JsonScanError.invalidUnicode);
      expect(unicode.tokenValue, '');
      expect(unicode.tokenLength, 6);

      final JsonScanner control = JsonScanner('"a\u0001b"');
      expect(control.scan(), JsonSyntaxKind.stringLiteral);
      expect(control.tokenError, JsonScanError.invalidCharacter);
      expect(control.tokenValue, 'a\u0001b');
      expect(control.tokenLength, 5);
    });

    test('numbers: valid, dot end, exponent end, lone minus', () {
      final JsonScanner valid = JsonScanner('-0.5e+10');
      expect(valid.scan(), JsonSyntaxKind.numericLiteral);
      expect(valid.tokenValue, '-0.5e+10');
      expect(valid.tokenError, JsonScanError.none);

      final JsonScanner dot = JsonScanner('1.');
      expect(dot.scan(), JsonSyntaxKind.numericLiteral);
      expect(dot.tokenValue, '1.');
      expect(dot.tokenError, JsonScanError.unexpectedEndOfNumber);
      expect(dot.tokenLength, 2);

      final JsonScanner exp = JsonScanner('1e');
      expect(exp.scan(), JsonSyntaxKind.numericLiteral);
      expect(exp.tokenValue, '1');
      expect(exp.tokenError, JsonScanError.unexpectedEndOfNumber);
      expect(exp.tokenLength, 2);

      final JsonScanner minus = JsonScanner('-x');
      expect(minus.scan(), JsonSyntaxKind.unknown);
      expect(minus.tokenValue, '-');
      expect(minus.tokenOffset, 0);
      expect(minus.tokenLength, 1);
    });

    test('unclosed block comment and lone slash', () {
      final JsonScanner comment = JsonScanner('/* unclosed');
      expect(comment.scan(), JsonSyntaxKind.blockCommentTrivia);
      expect(comment.tokenError, JsonScanError.unexpectedEndOfComment);
      expect(comment.tokenOffset, 0);
      expect(comment.tokenLength, 11);

      final JsonScanner slash = JsonScanner('/');
      expect(slash.scan(), JsonSyntaxKind.unknown);
      expect(slash.tokenError, JsonScanError.none);
      expect(slash.tokenOffset, 0);
      expect(slash.tokenLength, 1);
    });

    test('keywords are recognized as whole words only', () {
      final JsonScanner scanner = JsonScanner('true false null truex');
      final List<List<Object?>> tokens = <List<Object?>>[];
      JsonSyntaxKind kind;
      do {
        kind = scanner.scan();
        if (kind == JsonSyntaxKind.trivia || kind == JsonSyntaxKind.eof) {
          continue;
        }
        tokens.add(<Object?>[kind.name, scanner.tokenValue]);
      } while (kind != JsonSyntaxKind.eof);
      expect(tokens, <List<Object?>>[
        <Object?>['trueKeyword', 'true'],
        <Object?>['falseKeyword', 'false'],
        <Object?>['nullKeyword', 'null'],
        <Object?>['unknown', 'truex'],
      ]);
    });

    test('setPosition resets lookahead error state', () {
      final JsonScanner scanner = JsonScanner('"abc" 1');
      scanner.scan();
      expect(scanner.scan(), JsonSyntaxKind.trivia);
      expect(scanner.scan(), JsonSyntaxKind.numericLiteral);
      scanner.setPosition(0);
      expect(scanner.scan(), JsonSyntaxKind.stringLiteral);
      expect(scanner.tokenValue, 'abc');
      expect(scanner.tokenError, JsonScanError.none);
      expect(scanner.tokenLength, 5);
    });
  });

  group('JsonTextDocument', () {
    test('splits lines on LF, CRLF and CR', () {
      final JsonTextDocument doc = JsonTextDocument('a\nb\r\nc\rd');
      expect(doc.lineCount, 4);
      expect(doc.positionAt(0), const Position(1, 1));
      expect(doc.positionAt(1), const Position(1, 2));
      expect(doc.positionAt(2), const Position(2, 1));
      // Offset 4 is the LF inside the CRLF pair on line 2.
      expect(doc.positionAt(4), const Position(2, 3));
      expect(doc.positionAt(5), const Position(3, 1));
      expect(doc.positionAt(7), const Position(4, 1));
      expect(doc.positionAt(8), const Position(4, 2));
      expect(doc.offsetAt(const Position(2, 1)), 2);
      expect(doc.offsetAt(const Position(3, 1)), 5);
      expect(doc.offsetAt(const Position(4, 1)), 7);
      expect(doc.offsetAt(const Position(4, 2)), 8);
      expect(doc.lineStartOffset(1), 0);
      expect(doc.lineStartOffset(3), 5);
    });

    test('trailing line break starts a final empty line', () {
      final JsonTextDocument doc = JsonTextDocument('{\n}');
      expect(doc.lineCount, 2);
      expect(doc.positionAt(2), const Position(2, 1));
      expect(doc.positionAt(3), const Position(2, 2));

      final JsonTextDocument trailing = JsonTextDocument('a\n');
      expect(trailing.lineCount, 2);
      expect(trailing.positionAt(2), const Position(2, 1));
      expect(trailing.offsetAt(const Position(2, 1)), 2);
      expect(trailing.offsetAt(const Position(2, 5)), 2);
    });

    test('offsetAt clamps to the line including its line break (LSP behavior)',
        () {
      final JsonTextDocument doc = JsonTextDocument('ab\ncd');
      // Column 99 on line 1 clamps to the start of line 2 (after `\n`).
      expect(doc.offsetAt(const Position(1, 99)), 3);
      expect(doc.offsetAt(const Position(2, 99)), 5);
      expect(doc.offsetAt(const Position(9, 1)), 5);
      expect(doc.offsetAt(const Position(0, 1)), 0);
      // positionAt clamps negative/overflow offsets.
      expect(doc.positionAt(-5), const Position(1, 1));
      expect(doc.positionAt(999), const Position(2, 3));
    });

    test('empty document has one line and offset zero', () {
      final JsonTextDocument doc = JsonTextDocument('');
      expect(doc.lineCount, 1);
      expect(doc.positionAt(0), const Position(1, 1));
      expect(doc.offsetAt(const Position(1, 1)), 0);
      expect(doc.offsetAt(const Position(1, 50)), 0);
      expect(doc.offsetAt(const Position(2, 1)), 0);
    });
  });
}
