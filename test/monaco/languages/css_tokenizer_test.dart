// Unit tests for the CSS tokenizer.
//
// Upstream source: monaco-editor/src/languages/definitions/css/css.ts.
// The captured upstream `css.rule` scenario lives in
// test/monaco/behavior/reference/tokenization.json; these tests cover the
// same selector/property/value vocabulary plus multi-line state, comments,
// at-rules, functions, units and strings.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css_tokenizer.dart';

import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

import 'tokenizer_test_support.dart';

void main() {
  const CssTokenizer css = CssTokenizer();

  group('CSS selectors and declarations', () {
    test('captured rule: selector, property, hex color and brackets', () {
      const String line = '.a { color: #fff; }';
      final List<TokenizedToken> tokens = tokensFor(css, line);
      expect(triples(tokens), <TokenTriple>[
        (0, 2, 'tag'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.bracket'),
        (4, 5, 'text'),
        (5, 11, 'attribute.name'),
        (11, 12, 'text'),
        (12, 16, 'attribute.value.hex'),
        (16, 17, 'delimiter'),
        (17, 18, 'text'),
        (18, 19, 'delimiter.bracket'),
      ]);
      expect(tokenScopes(tokens), <(int, int, String, String, String)>[
        (0, 2, 'tag', 'tag.css', 'css'),
        (2, 3, 'text', '', ''),
        (3, 4, 'delimiter.bracket', 'delimiter.bracket.css', 'css'),
        (4, 5, 'text', '', ''),
        (5, 11, 'attribute.name', 'attribute.name.css', 'css'),
        (11, 12, 'text', '', ''),
        (12, 16, 'attribute.value.hex', 'attribute.value.hex.css', 'css'),
        (16, 17, 'delimiter', 'delimiter.css', 'css'),
        (17, 18, 'text', '', ''),
        (18, 19, 'delimiter.bracket', 'delimiter.bracket.css', 'css'),
      ]);
    });

    test(
      'multiple selectors, combinators and pseudo classes are tag tokens',
      () {
        final List<TokenizedToken> tokens = tokensFor(
          css,
          'div > .a, #id:hover { }',
        );
        expect(
          <String>[
            for (final TokenizedToken token in tokens)
              if (token.type == 'tag')
                tokenText('div > .a, #id:hover { }', token),
          ],
          <String>['div', '.a', '#id:hover'],
        );
        expect(
          typedTokens(css, 'div > .a, #id:hover { }'),
          containsAllInOrder(<(String, String)>[
            ('tag', 'div'),
            ('delimiter', '>'),
            ('tag', '.a'),
            ('delimiter', ','),
            ('tag', '#id:hover'),
          ]),
        );
      },
    );

    test('property definitions include the colon; numbers get units', () {
      const String line = 'h1 { font-size: 12px; width: .5em; }';
      final List<TokenizedToken> tokens = tokensFor(css, line);
      final List<String> names = <String>[
        for (final TokenizedToken token in tokens)
          if (token.type == 'attribute.name') tokenText(line, token),
      ];
      expect(names, <String>['font-size:', 'width:']);
      expect(
        <(String, String)>[
          for (final TokenizedToken token in tokens)
            if (token.type.startsWith('attribute.value.'))
              (token.type, tokenText(line, token)),
        ],
        <(String, String)>[
          ('attribute.value.number', '12'),
          ('attribute.value.unit', 'px'),
          ('attribute.value.number', '.5'),
          ('attribute.value.unit', 'em'),
        ],
      );
    });

    test('function invocations and arguments', () {
      const String line = 'body { color: rgb(1, 2, 3); }';
      expect(typedTokens(css, line), <(String, String)>[
        ('tag', 'body'),
        ('text', ' '),
        ('delimiter.bracket', '{'),
        ('text', ' '),
        ('attribute.name', 'color:'),
        ('text', ' '),
        ('attribute.value', 'rgb('),
        ('attribute.value.number', '1'),
        ('delimiter', ','),
        ('text', ' '),
        ('attribute.value.number', '2'),
        ('delimiter', ','),
        ('text', ' '),
        ('attribute.value.number', '3'),
        ('attribute.value', ')'),
        ('delimiter', ';'),
        ('text', ' '),
        ('delimiter.bracket', '}'),
      ]);
    });

    test('!important is a keyword and strings keep delimiters inside', () {
      expect(
        typedTokens(css, 'a { color: red !important; }'),
        <(String, String)>[
          ('tag', 'a'),
          ('text', ' '),
          ('delimiter.bracket', '{'),
          ('text', ' '),
          ('attribute.name', 'color:'),
          ('text', ' '),
          ('attribute.value', 'red'),
          ('text', ' '),
          ('keyword', '!important'),
          ('delimiter', ';'),
          ('text', ' '),
          ('delimiter.bracket', '}'),
        ],
      );
      expect(typedTokens(css, 'a { content: "a;b"; }'), <(String, String)>[
        ('tag', 'a'),
        ('text', ' '),
        ('delimiter.bracket', '{'),
        ('text', ' '),
        ('attribute.name', 'content:'),
        ('text', ' '),
        ('string', '"a;b"'),
        ('delimiter', ';'),
        ('text', ' '),
        ('delimiter.bracket', '}'),
      ]);
    });

    test('attribute selectors and url() are tokenized', () {
      expect(typedTokens(css, 'input[type="text"] { }'), <(String, String)>[
        ('tag', 'input'),
        ('delimiter.bracket', '['),
        ('attribute.value', 'type'),
        ('delimiter', '='),
        ('string', '"text"'),
        ('delimiter.bracket', ']'),
        ('text', ' '),
        ('delimiter.bracket', '{'),
        ('text', ' '),
        ('delimiter.bracket', '}'),
      ]);
      expect(
        typedTokens(css, 'body { background: url("a.png"); }'),
        containsAllInOrder(<(String, String)>[
          ('attribute.name', 'background:'),
          ('text', ' '),
          ('attribute.value', 'url'),
          ('delimiter.parenthesis', '('),
          ('string', '"a.png"'),
          ('delimiter.parenthesis', ')'),
          ('delimiter', ';'),
        ]),
      );
    });
  });

  group('CSS multi-line state, comments and at-rules', () {
    test('declaration blocks, functions and comments span lines', () {
      const String text =
          '.a {\n'
          '  color: #fff;\n'
          '  background: rgb(1, 2, 3);\n'
          '}';
      final List<List<TokenTriple>> lines = documentTriples(css, text);
      expect(lines[0], <TokenTriple>[
        (0, 2, 'tag'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.bracket'),
      ]);
      expect(lines[1], <TokenTriple>[
        (0, 2, 'text'),
        (2, 8, 'attribute.name'),
        (8, 9, 'text'),
        (9, 13, 'attribute.value.hex'),
        (13, 14, 'delimiter'),
      ]);
      expect(lines[2], <TokenTriple>[
        (0, 2, 'text'),
        (2, 13, 'attribute.name'),
        (13, 14, 'text'),
        (14, 18, 'attribute.value'),
        (18, 19, 'attribute.value.number'),
        (19, 20, 'delimiter'),
        (20, 21, 'text'),
        (21, 22, 'attribute.value.number'),
        (22, 23, 'delimiter'),
        (23, 24, 'text'),
        (24, 25, 'attribute.value.number'),
        (25, 26, 'attribute.value'),
        (26, 27, 'delimiter'),
      ]);
      expect(lines[3], <TokenTriple>[(0, 1, 'delimiter.bracket')]);
    });

    test('block comment carries state across lines', () {
      const String text = '/* a\nb */ .x { color: red; }';
      final List<List<TokenTriple>> lines = documentTriples(css, text);
      expect(lines[0], <TokenTriple>[(0, 4, 'comment')]);
      expect(lines[1], <TokenTriple>[
        (0, 4, 'comment'),
        (4, 5, 'text'),
        (5, 7, 'tag'),
        (7, 8, 'text'),
        (8, 9, 'delimiter.bracket'),
        (9, 10, 'text'),
        (10, 16, 'attribute.name'),
        (16, 17, 'text'),
        (17, 20, 'attribute.value'),
        (20, 21, 'delimiter'),
        (21, 22, 'text'),
        (22, 23, 'delimiter.bracket'),
      ]);
    });

    test(
      'keyframes at-rule switches through declaration/keyframe/selector states',
      () {
        const String line = '@keyframes spin { from { opacity: 0; } }';
        expect(triplesFor(css, line), <TokenTriple>[
          (0, 10, 'keyword'),
          (10, 11, 'text'),
          (11, 15, 'attribute.value'),
          (15, 16, 'text'),
          (16, 17, 'delimiter.bracket'),
          (17, 18, 'text'),
          (18, 22, 'attribute.value'),
          (22, 23, 'text'),
          (23, 24, 'delimiter.bracket'),
          (24, 25, 'text'),
          (25, 33, 'attribute.name'),
          (33, 34, 'text'),
          (34, 35, 'attribute.value.number'),
          (35, 36, 'delimiter'),
          (36, 37, 'text'),
          (37, 38, 'delimiter.bracket'),
          (38, 39, 'text'),
          (39, 40, 'delimiter.bracket'),
        ]);
      },
    );

    test('@import declaration body with url()', () {
      expect(triplesFor(css, '@import url("x.css");'), <TokenTriple>[
        (0, 7, 'keyword'),
        (7, 8, 'text'),
        (8, 11, 'attribute.value'),
        (11, 12, 'delimiter.parenthesis'),
        (12, 19, 'string'),
        (19, 20, 'delimiter.parenthesis'),
        (20, 21, 'delimiter'),
      ]);
    });

    test('state stack is immutable and value-comparable across lines', () {
      final TokenizationLineResult open = css.tokenizeLine(
        '.a {',
        css.initialState,
      );
      expect(
        open.endState,
        const CssTokenizerState(
          stack: <CssContext>[CssContext.selector, CssContext.selectorBody],
        ),
      );
      expect(open.endState.clone(), same(open.endState));
      expect(open.endState.hashCode, open.endState.clone().hashCode);

      final TokenizationLineResult close = css.tokenizeLine('}', open.endState);
      expect(close.endState, const CssTokenizerState());
      expect(close.endState.clone(), same(close.endState));

      // A fresh call without state always starts in the selector state.
      expect(triplesFor(css, '}'), <TokenTriple>[(0, 1, 'text')]);
    });

    test('empty lines preserve state and produce no tokens', () {
      final List<List<TokenTriple>> lines = documentTriples(css, '.a {\n\n}');
      expect(lines[0], <TokenTriple>[
        (0, 2, 'tag'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.bracket'),
      ]);
      expect(lines[1], isEmpty);
      expect(lines[2], <TokenTriple>[(0, 1, 'delimiter.bracket')]);
    });
  });
}
