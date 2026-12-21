// Unit tests for the HTML tokenizer, including embedded language handling.
//
// Upstream source: monaco-editor/src/languages/definitions/html/html.ts.
// The captured upstream `html.element` scenario lives in
// test/monaco/behavior/reference/tokenization.json; these tests cover the
// same tag/attribute/text vocabulary plus comments, DOCTYPE, multi-line tags,
// case-insensitivity and `<script>`/`<style>` bodies tokenized by the embedded
// language (whose tokens keep their own postfix: `tag.css`, `keyword.js`, ...).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html_tokenizer.dart';

import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

import 'tokenizer_test_support.dart';

void main() {
  const HtmlTokenizer html = HtmlTokenizer();

  group('HTML elements and attributes', () {
    test('captured element: tags, attributes, quoted value and text', () {
      const String line = '<div class="x">hi</div>';
      final List<TokenizedToken> tokens = tokensFor(html, line);
      expect(triples(tokens), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 4, 'tag'),
        (4, 5, 'text'),
        (5, 10, 'attribute.name'),
        (10, 11, 'delimiter'),
        (11, 14, 'attribute.value'),
        (14, 15, 'delimiter'),
        (15, 17, 'text'),
        (17, 19, 'delimiter'),
        (19, 22, 'tag'),
        (22, 23, 'delimiter'),
      ]);
      expect(tokenScopes(tokens), <(int, int, String, String, String)>[
        (0, 1, 'delimiter', 'delimiter.html', 'html'),
        (1, 4, 'tag', 'tag.html', 'html'),
        (4, 5, 'text', '', ''),
        (5, 10, 'attribute.name', 'attribute.name.html', 'html'),
        (10, 11, 'delimiter', 'delimiter.html', 'html'),
        (11, 14, 'attribute.value', 'attribute.value.html', 'html'),
        (14, 15, 'delimiter', 'delimiter.html', 'html'),
        (15, 17, 'text', '', ''),
        (17, 19, 'delimiter', 'delimiter.html', 'html'),
        (19, 22, 'tag', 'tag.html', 'html'),
        (22, 23, 'delimiter', 'delimiter.html', 'html'),
      ]);
    });

    test('self-closing tags emit one delimiter token for />', () {
      expect(triplesFor(html, '<br/>'), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 3, 'tag'),
        (3, 5, 'delimiter'),
      ]);
      expect(triplesFor(html, '<img src="a.png" />'), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 4, 'tag'),
        (4, 5, 'text'),
        (5, 8, 'attribute.name'),
        (8, 9, 'delimiter'),
        (9, 16, 'attribute.value'),
        (16, 17, 'text'),
        (17, 19, 'delimiter'),
      ]);
    });

    test('unquoted attribute values follow the attribute.name rule', () {
      expect(typedTokens(html, '<div class=x>'), <(String, String)>[
        ('delimiter', '<'),
        ('tag', 'div'),
        ('text', ' '),
        ('attribute.name', 'class'),
        ('delimiter', '='),
        ('attribute.name', 'x'),
        ('delimiter', '>'),
      ]);
    });

    test('tag and attribute names are case-insensitive for parsing only', () {
      final List<TokenizedToken> tokens = tokensFor(
        html,
        '<DIV CLASS="x">hi</DIV>',
      );
      expect(triples(tokens), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 4, 'tag'),
        (4, 5, 'text'),
        (5, 10, 'attribute.name'),
        (10, 11, 'delimiter'),
        (11, 14, 'attribute.value'),
        (14, 15, 'delimiter'),
        (15, 17, 'text'),
        (17, 19, 'delimiter'),
        (19, 22, 'tag'),
        (22, 23, 'delimiter'),
      ]);
      expect(tokenText('<DIV CLASS="x">hi</DIV>', tokens[1]), 'DIV');
      expect(tokenText('<DIV CLASS="x">hi</DIV>', tokens[3]), 'CLASS');
      expect(tokenText('<DIV CLASS="x">hi</DIV>', tokens[9]), 'DIV');
    });

    test('multi-line opening tag carries tag state across lines', () {
      const String text = '<div\n  class="x"\n>hi</div>';
      final List<List<TokenTriple>> lines = documentTriples(html, text);
      expect(lines[0], <TokenTriple>[(0, 1, 'delimiter'), (1, 4, 'tag')]);
      expect(lines[1], <TokenTriple>[
        (0, 2, 'text'),
        (2, 7, 'attribute.name'),
        (7, 8, 'delimiter'),
        (8, 11, 'attribute.value'),
      ]);
      expect(lines[2], <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 3, 'text'),
        (3, 5, 'delimiter'),
        (5, 8, 'tag'),
        (8, 9, 'delimiter'),
      ]);
    });

    test('a bare < in text is a delimiter and text stays unscoped', () {
      expect(triplesFor(html, 'a < b'), <TokenTriple>[
        (0, 2, 'text'),
        (2, 3, 'delimiter'),
        (3, 5, 'text'),
      ]);
    });
  });

  group('HTML comments and DOCTYPE', () {
    test('comment open, content and close use comment/comment.content', () {
      const String line = '<!-- hello -->';
      final List<TokenizedToken> tokens = tokensFor(html, line);
      expect(triples(tokens), <TokenTriple>[
        (0, 4, 'comment'),
        (4, 11, 'comment.content'),
        (11, 14, 'comment'),
      ]);
      expect(tokens[0].scope, 'comment.html');
      expect(tokens[1].scope, 'comment.content.html');
      expect(tokens[2].scope, 'comment.html');
    });

    test('multi-line comments carry state across lines', () {
      const String text = '<!-- a\nb -->\n<div>';
      final List<List<TokenTriple>> lines = documentTriples(html, text);
      expect(lines[0], <TokenTriple>[
        (0, 4, 'comment'),
        (4, 6, 'comment.content'),
      ]);
      expect(lines[1], <TokenTriple>[
        (0, 2, 'comment.content'),
        (2, 5, 'comment'),
      ]);
      expect(lines[2], <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 4, 'tag'),
        (4, 5, 'delimiter'),
      ]);
    });

    test('DOCTYPE is a metatag and is case-insensitive', () {
      expect(triplesFor(html, '<!DOCTYPE html>'), <TokenTriple>[
        (0, 9, 'metatag'),
        (9, 14, 'metatag.content'),
        (14, 15, 'metatag'),
      ]);
      expect(triplesFor(html, '<!doctype html>'), <TokenTriple>[
        (0, 9, 'metatag'),
        (9, 14, 'metatag.content'),
        (14, 15, 'metatag'),
      ]);
      final List<List<TokenTriple>> lines = documentTriples(
        html,
        '<!DOCTYPE\nhtml>',
      );
      expect(lines[0], <TokenTriple>[(0, 9, 'metatag')]);
      expect(lines[1], <TokenTriple>[
        (0, 4, 'metatag.content'),
        (4, 5, 'metatag'),
      ]);
    });
  });

  group('embedded script/style', () {
    test('script body uses JavaScript tokens with the .js postfix', () {
      const String line = '<script>const x = 1;</script>';
      final List<TokenizedToken> tokens = tokensFor(html, line);
      expect(triples(tokens), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 7, 'tag'),
        (7, 8, 'delimiter'),
        (8, 13, 'keyword.js'),
        (13, 14, 'text'),
        (14, 15, 'identifier.js'),
        (15, 16, 'text'),
        (16, 17, 'delimiter.js'),
        (17, 18, 'text'),
        (18, 19, 'number.js'),
        (19, 20, 'delimiter.js'),
        (20, 22, 'delimiter'),
        (22, 28, 'tag'),
        (28, 29, 'delimiter'),
      ]);
      final TokenizedToken keyword = tokens[3];
      expect(keyword.type, 'keyword.js');
      expect(keyword.scope, 'keyword.js');
      expect(keyword.language, 'js');
      expect(tokens[0].scope, 'delimiter.html');
      expect(tokens[1].scope, 'tag.html');
      expect(tokens[12].scope, 'tag.html');
    });

    test('style body uses CSS tokens with the .css postfix', () {
      const String line = '<style>.a { color: #fff; }</style>';
      expect(triplesFor(html, line), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 6, 'tag'),
        (6, 7, 'delimiter'),
        (7, 9, 'tag.css'),
        (9, 10, 'text'),
        (10, 11, 'delimiter.bracket.css'),
        (11, 12, 'text'),
        (12, 18, 'attribute.name.css'),
        (18, 19, 'text'),
        (19, 23, 'attribute.value.hex.css'),
        (23, 24, 'delimiter.css'),
        (24, 25, 'text'),
        (25, 26, 'delimiter.bracket.css'),
        (26, 28, 'delimiter'),
        (28, 33, 'tag'),
        (33, 34, 'delimiter'),
      ]);
      final TokenizedToken selector = tokensFor(html, line)[3];
      expect(selector.type, 'tag.css');
      expect(selector.scope, 'tag.css');
      expect(selector.language, 'css');
    });

    test('embedded script body spans lines and carries its JS state', () {
      const String text =
          '<script>\n'
          'function f() {\n'
          '  return 1;\n'
          '}\n'
          '</script>';
      final List<List<TokenTriple>> lines = documentTriples(html, text);
      expect(lines[0], <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 7, 'tag'),
        (7, 8, 'delimiter'),
      ]);
      expect(lines[1], <TokenTriple>[
        (0, 8, 'keyword.js'),
        (8, 9, 'text'),
        (9, 10, 'identifier.js'),
        (10, 12, 'delimiter.parenthesis.js'),
        (12, 13, 'text'),
        (13, 14, 'delimiter.bracket.js'),
      ]);
      expect(lines[2], <TokenTriple>[
        (0, 2, 'text'),
        (2, 8, 'keyword.js'),
        (8, 9, 'text'),
        (9, 10, 'number.js'),
        (10, 11, 'delimiter.js'),
      ]);
      expect(lines[3], <TokenTriple>[(0, 1, 'delimiter.bracket.js')]);
      expect(lines[4], <TokenTriple>[
        (0, 2, 'delimiter'),
        (2, 8, 'tag'),
        (8, 9, 'delimiter'),
      ]);
    });

    test('script type attribute selects the embedded language', () {
      const String jsonLine =
          '<script type="application/json">{"a": 1}</script>';
      final List<TokenizedToken> jsonTokens = tokensFor(html, jsonLine);
      expect(
        jsonTokens.map((TokenizedToken t) => t.type).toList(),
        containsAll(<String>[
          'string.key.json',
          'delimiter.colon.json',
          'number.json',
          'delimiter.bracket.json',
          'tag',
        ]),
      );
      expect(
        jsonTokens
            .where((TokenizedToken t) => t.type == 'attribute.value')
            .map((TokenizedToken t) => tokenText(jsonLine, t)),
        <String>['"application/json"'],
      );

      const String cssLine =
          '<script type="text/css">.a { color: red; }</script>';
      final List<TokenizedToken> cssTokens = tokensFor(html, cssLine);
      expect(
        cssTokens.map((TokenizedToken t) => t.type).toList(),
        containsAll(<String>[
          'tag.css',
          'attribute.name.css',
          'attribute.value.css',
        ]),
      );

      // Embedded JSON tokens are appended raw (no same-type merge), matching
      // the upstream Monarch embedded-token path.
      const String nestedJson =
          '<script type="application/json">[[1]]</script>';
      expect(
        triplesFor(
          html,
          nestedJson,
        ).where((TokenTriple t) => t.$3 == 'delimiter.array.json').toList(),
        <TokenTriple>[
          (32, 33, 'delimiter.array.json'),
          (33, 34, 'delimiter.array.json'),
          (35, 36, 'delimiter.array.json'),
          (36, 37, 'delimiter.array.json'),
        ],
      );
    });

    test('unknown script/style types leave the body unscoped', () {
      const String line = '<style type="text/less">.a { }</style>';
      expect(typedTokens(html, line), <(String, String)>[
        ('delimiter', '<'),
        ('tag', 'style'),
        ('text', ' '),
        ('attribute.name', 'type'),
        ('delimiter', '='),
        ('attribute.value', '"text/less"'),
        ('delimiter', '>'),
        ('text', '.a { }'),
        ('delimiter', '</'),
        ('tag', 'style'),
        ('delimiter', '>'),
      ]);
    });

    test('embedded state is carried in the HTML tokenizer state', () {
      final TokenizationLineResult open = html.tokenizeLine(
        '<script>',
        html.initialState,
      );
      expect(open.endState, isA<HtmlTokenizerState>());
      final HtmlTokenizerState state = open.endState as HtmlTokenizerState;
      expect(state.mode, HtmlMode.scriptContent);
      expect(state.embeddedLanguage, 'javascript');
      expect(state.embeddedState, isNotNull);
      expect(state.clone(), same(state));
      expect(state, state.clone());

      final TokenizationLineResult again = html.tokenizeLine(
        '<script>',
        html.initialState,
      );
      expect(state, again.endState);
      expect(state.hashCode, again.endState.hashCode);
    });
  });

  group('maxTokenizationLineLength', () {
    test('a raw tokenizer applies the >= threshold to the host line (limit 4)', () {
      // Upstream `MonarchTokenizer.tokenize` / `tokenizeEncoded`
      // (`monarchLexer.ts:480/489`): `line.length >= maxTokenizationLineLength`
      // returns `nullTokenize(this._languageId, lineState)` — one whole-line
      // `Other` token, incoming state unchanged. A raw instance that is given
      // the limit mimics that check itself; the registered `const
      // HtmlTokenizer()` leaves it to the registry (see the next tests).
      const HtmlTokenizer limited = HtmlTokenizer(maxTokenizationLineLength: 4);

      // '<b>' is 3 chars (< 4): tokenized normally.
      expect(triplesFor(limited, '<b>'), <TokenTriple>[
        (0, 1, 'delimiter'),
        (1, 2, 'tag'),
        (2, 3, 'delimiter'),
      ]);

      // '<br>' is 4 chars (== limit): skipped.
      final TokenizationLineResult skipped = limited.tokenizeLine(
        '<br>',
        limited.initialState,
      );
      expect(triples(skipped.tokens), <TokenTriple>[(0, 4, 'text')]);
      expect(skipped.tokens.single.scope, isEmpty);
      expect(skipped.tokens.single.language, isEmpty);
      expect(skipped.endState, limited.initialState);

      // One below the limit (4 < 5) the same tag is tokenized.
      expect(
        triplesFor(
          const HtmlTokenizer(maxTokenizationLineLength: 5),
          '<br>',
        ),
        <TokenTriple>[(0, 1, 'delimiter'), (1, 3, 'tag'), (3, 4, 'delimiter')],
      );
    });

    test('a skipped line keeps the HTML state and embedded JS state', () {
      const HtmlTokenizer limited = HtmlTokenizer(maxTokenizationLineLength: 12);
      // '<script>' (8 chars < 12) enters the embedded JavaScript mode.
      final TokenizationLineResult open = limited.tokenizeLine(
        '<script>',
        limited.initialState,
      );
      final HtmlTokenizerState openState =
          open.endState as HtmlTokenizerState;
      expect(openState.mode, HtmlMode.scriptContent);
      expect(openState.embeddedLanguage, 'javascript');

      // 'var abcdefg;' is 12 chars == limit: skipped, and the incoming state
      // (`scriptContent` + embedded initial state) is returned unchanged.
      final TokenizationLineResult skipped = limited.tokenizeLine(
        'var abcdefg;',
        openState,
      );
      expect(triples(skipped.tokens), <TokenTriple>[(0, 12, 'text')]);
      expect(skipped.endState, openState);
      expect(
        (skipped.endState as HtmlTokenizerState).embeddedState,
        openState.embeddedState,
      );

      // Next line still tokenizes as embedded JavaScript, not HTML text.
      final TokenizationLineResult next = limited.tokenizeLine(
        'var x = 1;',
        skipped.endState,
      );
      expect(
        next.tokens.any(
          (TokenizedToken t) =>
              t.type == 'keyword.js' && t.scope == 'keyword.js',
        ),
        isTrue,
      );
      // And the closing tag is still recognised from `scriptContent`.
      final TokenizationLineResult close = limited.tokenizeLine(
        '</script>',
        next.endState,
      );
      expect((close.endState as HtmlTokenizerState).mode, HtmlMode.text);
    });

    test('one below the limit tokenizes the embedded JavaScript line', () {
      const HtmlTokenizer limited = HtmlTokenizer(maxTokenizationLineLength: 13);
      final TokenizationLineResult open = limited.tokenizeLine(
        '<script>',
        limited.initialState,
      );
      // 'var abcdefg;' is 12 chars (< 13): embedded JS tokenizer runs.
      final TokenizationLineResult line = limited.tokenizeLine(
        'var abcdefg;',
        open.endState,
      );
      expect(triples(line.tokens), <TokenTriple>[
        (0, 3, 'keyword.js'),
        (3, 4, 'text'),
        (4, 11, 'identifier.js'),
        (11, 12, 'delimiter.js'),
      ]);
    });
  });
}
