// CSS scanner tests.
//
// The scanner is the shared lexical layer for the parser, folding, symbol and
// color features. Expectations follow CSS Syntax Level 3 tokenization rules
// and the explicit deviations documented in `css_scanner.dart` (`/* */` in CSS
// mode, no `//` comments there; `lineComments: true` adds SCSS/LESS `// ...`
// comments except inside `url(...)`; unclosed strings stop before a line
// break).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

void main() {
  group('tokenization', () {
    test('basic rule tokens with offsets and whitespace flags', () {
      const String text = 'a { color: red; }';
      final List<CssToken> tokens = CssScanner(text).tokenize();
      expect(tokens.map((CssToken t) => t.type), <CssTokenType>[
        CssTokenType.ident,
        CssTokenType.curlyL,
        CssTokenType.ident,
        CssTokenType.colon,
        CssTokenType.ident,
        CssTokenType.semicolon,
        CssTokenType.curlyR,
        CssTokenType.eof,
      ]);
      expect(tokens.map((CssToken t) => t.text), <String>[
        'a',
        '{',
        'color',
        ':',
        'red',
        ';',
        '}',
        '',
      ]);
      final CssToken color = tokens[2];
      expect((color.start, color.end), (4, 9));
      expect(color.leadingWhitespace, isTrue);
      expect(tokens[3].leadingWhitespace, isFalse);
      expect(tokens[4].leadingWhitespace, isTrue);
      expect(tokens.last.start, text.length);
      expect(tokens.last.end, text.length);
    });

    test('numbers with units, signs, fractions and exponents', () {
      const String text = '1.5rem -0.5 50% 1e3px +2em .5s';
      final List<CssToken> tokens = CssScanner(text).tokenize();
      expect(
        tokens
            .where((CssToken t) => t.type != CssTokenType.eof)
            .map((CssToken t) => t.text),
        <String>['1.5rem', '-0.5', '50%', '1e3px', '+2em', '.5s'],
      );
    });

    test('at-keywords, hashes and punctuation', () {
      final List<CssToken> tokens = CssScanner(
        '@media #fff .x > y + z ~ w [a="b"] !important',
      ).tokenize();
      expect(tokens[0].type, CssTokenType.atKeyword);
      expect(tokens[0].text, '@media');
      expect(tokens[1].type, CssTokenType.hash);
      expect(tokens[1].text, '#fff');
      expect(tokens[2].type, CssTokenType.dot);
      expect(tokens[3].type, CssTokenType.ident);
      expect(tokens[4].type, CssTokenType.combinator);
      expect(tokens[5].type, CssTokenType.ident);
      expect(tokens[6].type, CssTokenType.combinator);
      expect(tokens[7].type, CssTokenType.ident);
      expect(tokens[8].type, CssTokenType.combinator);
      expect(tokens[9].type, CssTokenType.ident);
      expect(tokens[10].type, CssTokenType.bracketL);
      expect(tokens[11].type, CssTokenType.ident);
      expect(tokens[12].type, CssTokenType.equals);
      expect(tokens[13].type, CssTokenType.string);
      expect(tokens[14].type, CssTokenType.bracketR);
      expect(tokens[15].type, CssTokenType.bang);
      expect(tokens[16].type, CssTokenType.ident);
    });

    test('CSS escapes inside identifiers', () {
      // The hex escape ends the token at end of input (a hex escape would
      // otherwise consume one optional trailing whitespace).
      final List<CssToken> tokens = CssScanner(
        r'.c .foo\-bar #a\000062',
      ).tokenize();
      expect(tokens[0].type, CssTokenType.dot);
      expect(tokens[1].type, CssTokenType.ident);
      expect(tokens[1].text, 'c');
      expect(tokens[2].type, CssTokenType.dot);
      expect(tokens[3].type, CssTokenType.ident);
      expect(tokens[3].text, r'foo\-bar');
      expect(tokens[4].type, CssTokenType.hash);
      expect(tokens[4].text, r'#a\000062');
      expect(tokens[4].leadingWhitespace, isTrue);
    });

    test('strings support escaped quotes and line continuations', () {
      const String text = r'''"a\"b" 'c\'d' "line\
continued"''';
      final CssScanner scanner = CssScanner(text);
      final List<CssToken> tokens = scanner.tokenize();
      expect(scanner.issues, isEmpty);
      expect(
        tokens
            .where((CssToken t) => t.type == CssTokenType.string)
            .map((CssToken t) => t.text),
        <String>[
          r'"a\"b"',
          r"'c\'d'",
          '"line\\\ncontinued"',
        ],
      );
    });

    test('CRLF is whitespace and does not affect offsets', () {
      const String text = 'a {\r\n  color: red;\r\n}';
      final List<CssToken> tokens = CssScanner(text).tokenize();
      final CssToken color = tokens.firstWhere(
        (CssToken t) => t.text == 'color',
      );
      expect(text.substring(color.start, color.end), 'color');
      expect(color.leadingWhitespace, isTrue);
      expect(tokens[1].start, 2); // `{` after `a `
    });
  });

  group('comments', () {
    test('comments are skipped by default but set whitespace on the next token',
        () {
      const String text = 'a/* x */b';
      final CssScanner scanner = CssScanner(text);
      final List<CssToken> tokens = scanner.tokenize();
      expect(
        tokens.where((CssToken t) => t.type != CssTokenType.eof).map(
          (CssToken t) => t.text,
        ),
        <String>['a', 'b'],
      );
      expect(tokens[1].leadingWhitespace, isTrue);
      expect(scanner.issues, isEmpty);
    });

    test('includeComments emits comment tokens in source order', () {
      const String text = 'a { /* one */ color: red; } // not a comment';
      final List<CssToken> tokens = CssScanner(text).tokenize(
        includeComments: true,
      );
      final List<CssToken> comments = tokens
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList();
      expect(comments, hasLength(1));
      expect(comments.single.text, '/* one */');
      expect((comments.single.start, comments.single.end), (4, 13));
      // `//` is tokenized as two slashes, not a comment (CSS has none).
      expect(
        tokens.where((CssToken t) => t.type == CssTokenType.slash),
        hasLength(2),
      );
    });

    test('unclosed block comment spans to EOF and reports an issue', () {
      const String text = 'a {\n/* open\nstill open';
      final CssScanner scanner = CssScanner(text);
      final List<CssToken> tokens = scanner.tokenize(includeComments: true);
      expect(scanner.issues, hasLength(1));
      final CssScanIssue issue = scanner.issues.single;
      expect(issue.code, CssScanIssueCode.unclosedComment);
      expect(issue.message, 'Unterminated comment');
      expect((issue.start, issue.end), (4, text.length));
      final CssToken comment = tokens.firstWhere(
        (CssToken t) => t.type == CssTokenType.comment,
      );
      expect((comment.start, comment.end), (4, text.length));
    });
  });

  group('unclosed strings', () {
    test('stops before the line break and reports an issue', () {
      const String text = 'a { content: "open\nnext; }';
      final CssScanner scanner = CssScanner(text);
      final List<CssToken> tokens = scanner.tokenize();
      expect(scanner.issues, hasLength(1));
      final CssScanIssue issue = scanner.issues.single;
      expect(issue.code, CssScanIssueCode.unclosedString);
      expect(issue.message, 'Unterminated string');
      expect((issue.start, issue.end), (13, 18));
      final CssToken string = tokens.firstWhere(
        (CssToken t) => t.type == CssTokenType.string,
      );
      expect(string.text, '"open');
    });

    test('unterminated at EOF reports from the opening quote to EOF', () {
      const String text = 'a { content: "open';
      final CssScanner scanner = CssScanner(text);
      scanner.tokenize();
      expect(scanner.issues, hasLength(1));
      expect((scanner.issues.single.start, scanner.issues.single.end), (
        13,
        text.length,
      ));
    });

    test('escaped newline continues the string', () {
      const String text = 'a { content: "a\\\nb"; }';
      final CssScanner scanner = CssScanner(text);
      final List<CssToken> tokens = scanner.tokenize();
      expect(scanner.issues, isEmpty);
      final CssToken string = tokens.firstWhere(
        (CssToken t) => t.type == CssTokenType.string,
      );
      expect(string.text, contains('\n'));
      expect(string.text.endsWith('b"'), isTrue);
    });
  });

  group('SCSS/LESS line comments (lineComments: true)', () {
    test('// runs to end of line and sets whitespace on the next token', () {
      const String text = 'a { // c\n color: red; }';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize(includeComments: true);
      expect(scanner.issues, isEmpty);
      final List<CssToken> comments = tokens
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList();
      expect(comments, hasLength(1));
      expect(comments.single.text, '// c');
      expect((comments.single.start, comments.single.end), (4, 8));
      final CssToken color = tokens.firstWhere(
        (CssToken t) => t.text == 'color',
      );
      expect(color.leadingWhitespace, isTrue);
    });

    test('a line comment at EOF is consumed without an issue', () {
      const String text = 'a { color: red; } // trailing';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize(includeComments: true);
      expect(scanner.issues, isEmpty);
      final CssToken comment = tokens.lastWhere(
        (CssToken t) => t.type == CssTokenType.comment,
      );
      expect(comment.text, '// trailing');
      expect((comment.start, comment.end), (18, text.length));
      expect(tokens.last.type, CssTokenType.eof);
    });

    test('without includeComments the comment is skipped', () {
      const String text = 'a // c\nb';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize();
      expect(
        tokens.where((CssToken t) => t.type != CssTokenType.eof).map(
          (CssToken t) => t.text,
        ),
        <String>['a', 'b'],
      );
      expect(tokens[1].leadingWhitespace, isTrue);
      expect(tokens.where((CssToken t) => t.type == CssTokenType.comment),
          isEmpty);
    });

    test('url(...) keeps // slashes (raw URL literal, like upstream inURL)', () {
      const String text = 'a { background: url(http://x/y.png); }';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize(includeComments: true);
      expect(scanner.issues, isEmpty);
      expect(tokens.where((CssToken t) => t.type == CssTokenType.comment),
          isEmpty);
      // `//` plus the `/` inside `http://x/y.png`.
      expect(tokens.where((CssToken t) => t.type == CssTokenType.slash),
          hasLength(3));
      // After `)` the URL state ends, so a following `//` is a comment again.
      const String text2 = 'a { background: url(http://x/y.png); // c\n}';
      final CssScanner scanner2 = CssScanner(text2, lineComments: true);
      final List<CssToken> tokens2 = scanner2.tokenize(includeComments: true);
      final List<CssToken> comments = tokens2
          .where((CssToken t) => t.type == CssTokenType.comment)
          .toList();
      expect(comments, hasLength(1));
      expect(comments.single.text, '// c');
    });

    test('url with whitespace before ( still keeps // slashes', () {
      const String text = 'a { background: url( http://x/y.png ); }';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize();
      expect(tokens.where((CssToken t) => t.type == CssTokenType.slash),
          hasLength(3));
      expect(tokens.where((CssToken t) => t.type == CssTokenType.comment),
          isEmpty);
    });

    test('quoted strings keep // (string token scanned before comments)', () {
      const String text = 'a { background: url("http://x/y.png"); }';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize();
      expect(tokens.where((CssToken t) => t.type == CssTokenType.string),
          hasLength(1));
      expect(tokens.where((CssToken t) => t.type == CssTokenType.comment),
          isEmpty);
    });

    test('outside url(...) a // after a colon starts a comment', () {
      const String text = 'a { x: http://y; }';
      final CssScanner scanner = CssScanner(text, lineComments: true);
      final List<CssToken> tokens = scanner.tokenize(includeComments: true);
      final CssToken comment = tokens.singleWhere(
        (CssToken t) => t.type == CssTokenType.comment,
      );
      expect(comment.text, '//y; }');
      expect(comment.end, text.length);
    });
  });
}
