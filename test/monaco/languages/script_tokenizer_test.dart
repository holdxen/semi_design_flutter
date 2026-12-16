// Unit tests for the TypeScript / JavaScript tokenizers.
//
// Upstream sources:
//   * monaco-editor/src/languages/definitions/typescript/typescript.ts
//   * monaco-editor/src/languages/definitions/javascript/javascript.ts
// (JavaScript reuses the TypeScript tokenizer with its own keyword set and
// `.js` postfix.) The captured upstream behavior for the simple statements,
// comments, control flow and type annotations lives in
// test/monaco/behavior/reference/tokenization.json; these tests additionally
// cover strings/templates, numbers, operators, JSDoc, regex literals and
// multi-line state.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart';

import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';

import 'tokenizer_test_support.dart';

void main() {
  const TypeScriptTokenizer ts = TypeScriptTokenizer();
  const JavaScriptTokenizer js = JavaScriptTokenizer();

  group('TypeScript statements and token vocabulary', () {
    test('const assignment', () {
      const String line = 'const x = 42;';
      expect(triplesFor(ts, line), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 12, 'number'),
        (12, 13, 'delimiter'),
      ]);
      final List<TokenizedToken> tokens = tokensFor(ts, line);
      expect(tokens[0].scope, 'keyword.ts');
      expect(tokens[0].language, 'ts');
      expect(tokens[2].scope, 'identifier.ts');
      expect(tokens[4].scope, 'delimiter.ts');
      expect(tokens[6].scope, 'number.ts');
      expect(tokens[1].scope, '');
    });

    test('var declaration with a string literal', () {
      expect(triplesFor(ts, 'var s = "hi";'), <TokenTriple>[
        (0, 3, 'keyword'),
        (3, 4, 'text'),
        (4, 5, 'identifier'),
        (5, 6, 'text'),
        (6, 7, 'delimiter'),
        (7, 8, 'text'),
        (8, 12, 'string'),
        (12, 13, 'delimiter'),
      ]);
    });

    test('binary expression and string concatenation', () {
      expect(triplesFor(ts, 'a + b'), <TokenTriple>[
        (0, 1, 'identifier'),
        (1, 2, 'text'),
        (2, 3, 'delimiter'),
        (3, 4, 'text'),
        (4, 5, 'identifier'),
      ]);
      expect(triplesFor(ts, "'hello' + \"world\""), <TokenTriple>[
        (0, 7, 'string'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 17, 'string'),
      ]);
    });

    test('control flow uses delimiter.parenthesis and delimiter.bracket', () {
      expect(triplesFor(ts, 'if (x) { return 1; }'), <TokenTriple>[
        (0, 2, 'keyword'),
        (2, 3, 'text'),
        (3, 4, 'delimiter.parenthesis'),
        (4, 5, 'identifier'),
        (5, 6, 'delimiter.parenthesis'),
        (6, 7, 'text'),
        (7, 8, 'delimiter.bracket'),
        (8, 9, 'text'),
        (9, 15, 'keyword'),
        (15, 16, 'text'),
        (16, 17, 'number'),
        (17, 18, 'delimiter'),
        (18, 19, 'text'),
        (19, 20, 'delimiter.bracket'),
      ]);
      expect(
        tokensFor(
          ts,
          'if (x) { return 1; }',
        ).map((TokenizedToken t) => t.scope).toList(),
        <String>[
          'keyword.ts',
          '',
          'delimiter.parenthesis.ts',
          'identifier.ts',
          'delimiter.parenthesis.ts',
          '',
          'delimiter.bracket.ts',
          '',
          'keyword.ts',
          '',
          'number.ts',
          'delimiter.ts',
          '',
          'delimiter.bracket.ts',
        ],
      );
    });

    test('built-in type number is a TypeScript keyword', () {
      expect(triplesFor(ts, 'const x: number = 42;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'delimiter'),
        (8, 9, 'text'),
        (9, 15, 'keyword'),
        (15, 16, 'text'),
        (16, 17, 'delimiter'),
        (17, 18, 'text'),
        (18, 20, 'number'),
        (20, 21, 'delimiter'),
      ]);
    });

    test(
      'square brackets are delimiter.square and angle brackets delimiter.angle',
      () {
        expect(triplesFor(ts, 'a[0]'), <TokenTriple>[
          (0, 1, 'identifier'),
          (1, 2, 'delimiter.square'),
          (2, 3, 'number'),
          (3, 4, 'delimiter.square'),
        ]);
        expect(typedTokens(ts, 'a < b > c'), <(String, String)>[
          ('identifier', 'a'),
          ('text', ' '),
          ('delimiter.angle', '<'),
          ('text', ' '),
          ('identifier', 'b'),
          ('text', ' '),
          ('delimiter.angle', '>'),
          ('text', ' '),
          ('identifier', 'c'),
        ]);
        // Operators are not angle brackets.
        expect(typedTokens(ts, 'a <= b >= c'), <(String, String)>[
          ('identifier', 'a'),
          ('text', ' '),
          ('delimiter', '<='),
          ('text', ' '),
          ('identifier', 'b'),
          ('text', ' '),
          ('delimiter', '>='),
          ('text', ' '),
          ('identifier', 'c'),
        ]);
      },
    );

    test(
      'class/type names use type.identifier; private names stay identifiers',
      () {
        expect(typedTokens(ts, 'class Foo { Bar }'), <(String, String)>[
          ('keyword', 'class'),
          ('text', ' '),
          ('type.identifier', 'Foo'),
          ('text', ' '),
          ('delimiter.bracket', '{'),
          ('text', ' '),
          ('type.identifier', 'Bar'),
          ('text', ' '),
          ('delimiter.bracket', '}'),
        ]);
        expect(typedTokens(ts, r'#priv $Foo _x'), <(String, String)>[
          ('identifier', '#priv'),
          ('text', ' '),
          ('identifier', r'$Foo'),
          ('text', ' '),
          ('identifier', '_x'),
        ]);
      },
    );
  });

  group('TypeScript vs JavaScript keyword sets', () {
    test('JavaScript uses .js postfix and JavaScript keywords', () {
      final List<TokenizedToken> tokens = tokensFor(js, 'var x = 1;');
      expect(triples(tokens), <TokenTriple>[
        (0, 3, 'keyword'),
        (3, 4, 'text'),
        (4, 5, 'identifier'),
        (5, 6, 'text'),
        (6, 7, 'delimiter'),
        (7, 8, 'text'),
        (8, 9, 'number'),
        (9, 10, 'delimiter'),
      ]);
      expect(tokens.first.scope, 'keyword.js');
      expect(tokens.first.language, 'js');
    });

    test('function declaration in JavaScript', () {
      expect(triplesFor(js, 'function f(a) { return a + 1; }'), <TokenTriple>[
        (0, 8, 'keyword'),
        (8, 9, 'text'),
        (9, 10, 'identifier'),
        (10, 11, 'delimiter.parenthesis'),
        (11, 12, 'identifier'),
        (12, 13, 'delimiter.parenthesis'),
        (13, 14, 'text'),
        (14, 15, 'delimiter.bracket'),
        (15, 16, 'text'),
        (16, 22, 'keyword'),
        (22, 23, 'text'),
        (23, 24, 'identifier'),
        (24, 25, 'text'),
        (25, 26, 'delimiter'),
        (26, 27, 'text'),
        (27, 28, 'number'),
        (28, 29, 'delimiter'),
        (29, 30, 'text'),
        (30, 31, 'delimiter.bracket'),
      ]);
    });

    test('TypeScript-only keywords are identifiers in JavaScript', () {
      expect(typedTokens(ts, 'number interface'), <(String, String)>[
        ('keyword', 'number'),
        ('text', ' '),
        ('keyword', 'interface'),
      ]);
      expect(typedTokens(js, 'number interface'), <(String, String)>[
        ('identifier', 'number'),
        ('text', ' '),
        ('identifier', 'interface'),
      ]);
      // Shared keywords stay keywords in both.
      expect(typedTokens(js, 'var'), <(String, String)>[('keyword', 'var')]);
      expect(typedTokens(ts, 'let'), <(String, String)>[('keyword', 'let')]);
    });
  });

  group('comments', () {
    test('line comment runs to end of line', () {
      expect(triplesFor(ts, 'const x = 1; // note'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'number'),
        (11, 12, 'delimiter'),
        (12, 13, 'text'),
        (13, 20, 'comment'),
      ]);
      expect(tokensFor(ts, 'const x = 1; // note').last.scope, 'comment.ts');
    });

    test('block comment spans lines with state carried across lines', () {
      const String text = '/* block\ncomment */\nconst x = 1;';
      final List<List<TokenTriple>> lines = documentTriples(ts, text);
      expect(lines[0], <TokenTriple>[(0, 8, 'comment')]);
      expect(lines[1], <TokenTriple>[(0, 10, 'comment')]);
      expect(lines[2], <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'number'),
        (11, 12, 'delimiter'),
      ]);

      // The state after line 1 is an open comment; after line 2 it is closed.
      final TokenizationLineResult first = ts.tokenizeLine(
        '/* block',
        ts.initialState,
      );
      expect(
        first.endState,
        const ScriptTokenizerState(
          mode: ScriptMode.blockComment,
          commentToken: 'comment',
        ),
      );
      expect(first.endState.clone(), same(first.endState));
      final TokenizationLineResult second = ts.tokenizeLine(
        'comment */',
        first.endState,
      );
      expect(second.endState, const ScriptTokenizerState());
      expect(second.endState.clone(), same(second.endState));
    });

    test('JSDoc comments use comment.doc; /**/ is a plain comment', () {
      expect(triplesFor(ts, '/** doc */'), <TokenTriple>[
        (0, 10, 'comment.doc'),
      ]);
      expect(triplesFor(ts, '/**/'), <TokenTriple>[(0, 4, 'comment')]);
      expect(triplesFor(ts, '/***/'), <TokenTriple>[(0, 5, 'comment.doc')]);
      expect(triplesFor(ts, '/* hi */'), <TokenTriple>[(0, 8, 'comment')]);

      final List<List<TokenTriple>> lines = documentTriples(
        ts,
        '/**\n * doc\n */\nlet x;',
      );
      expect(lines[0], <TokenTriple>[(0, 3, 'comment.doc')]);
      expect(lines[1], <TokenTriple>[(0, 6, 'comment.doc')]);
      expect(lines[2], <TokenTriple>[(0, 3, 'comment.doc')]);
      expect(lines[3], <TokenTriple>[
        (0, 3, 'keyword'),
        (3, 4, 'text'),
        (4, 5, 'identifier'),
        (5, 6, 'delimiter'),
      ]);
    });

    test('unterminated block comment keeps comment state to the end', () {
      final TokenizationLineResult first = ts.tokenizeLine(
        'const x = 1; /* open',
        ts.initialState,
      );
      expect(triples(first.tokens), contains((13, 20, 'comment')));
      expect(first.endState, isA<ScriptTokenizerState>());
      final ScriptTokenizerState state = first.endState as ScriptTokenizerState;
      expect(state.mode, ScriptMode.blockComment);
      final TokenizationLineResult second = ts.tokenizeLine(
        'still comment',
        state,
      );
      expect(triples(second.tokens), <TokenTriple>[(0, 13, 'comment')]);
      final ScriptTokenizerState state2 =
          second.endState as ScriptTokenizerState;
      expect(state2.mode, ScriptMode.blockComment);
    });

    test('comment markers inside strings are not comments', () {
      expect(triplesFor(ts, '"http://x"'), <TokenTriple>[(0, 10, 'string')]);
      expect(triplesFor(ts, '"/* x */"'), <TokenTriple>[(0, 9, 'string')]);
    });
  });

  group('strings', () {
    test('single and double quoted strings support escapes', () {
      const String line = "'a\\'b' + \"c\\\"d\"";
      expect(triplesFor(ts, line), <TokenTriple>[
        (0, 2, 'string'),
        (2, 4, 'string.escape'),
        (4, 6, 'string'),
        (6, 7, 'text'),
        (7, 8, 'delimiter'),
        (8, 9, 'text'),
        (9, 11, 'string'),
        (11, 13, 'string.escape'),
        (13, 15, 'string'),
      ]);
    });

    test('invalid and multi-character escape sequences split like Monarch', () {
      // `\q` is not a valid escape -> string.escape.invalid.
      expect(triplesFor(ts, r'"a\qb"'), <TokenTriple>[
        (0, 2, 'string'),
        (2, 4, 'string.escape.invalid'),
        (4, 6, 'string'),
      ]);
      // `\u0041` and `\x41` are valid escapes -> string.escape.
      // Adjacent escapes of the same type merge, like Monarch's collector.
      expect(triplesFor(ts, r'"\u0041\x41"'), <TokenTriple>[
        (0, 1, 'string'),
        (1, 11, 'string.escape'),
        (11, 12, 'string'),
      ]);
    });

    test('unterminated strings are string.invalid and do not span lines', () {
      expect(triplesFor(ts, '"abc'), <TokenTriple>[(0, 4, 'string.invalid')]);
      expect(triplesFor(ts, "'abc"), <TokenTriple>[(0, 4, 'string.invalid')]);
      final List<List<TokenTriple>> lines = documentTriples(ts, '"a\nb"');
      expect(lines[0], <TokenTriple>[(0, 2, 'string.invalid')]);
      expect(lines[1], <TokenTriple>[
        (0, 1, 'identifier'),
        (1, 2, 'string.invalid'),
      ]);
    });

    test('template literals and interpolation expressions', () {
      const String line = r'`hi ${name}!`';
      expect(triplesFor(ts, line), <TokenTriple>[
        (0, 4, 'string'),
        (4, 6, 'delimiter.bracket'),
        (6, 10, 'identifier'),
        (10, 11, 'delimiter.bracket'),
        (11, 13, 'string'),
      ]);
    });

    test('template expression tracks its own braces', () {
      const String line = r'`${ {a: 1} }`';
      expect(triplesFor(ts, line), <TokenTriple>[
        (0, 1, 'string'),
        (1, 3, 'delimiter.bracket'),
        (3, 4, 'text'),
        (4, 5, 'delimiter.bracket'),
        (5, 6, 'identifier'),
        (6, 7, 'delimiter'),
        (7, 8, 'text'),
        (8, 9, 'number'),
        (9, 10, 'delimiter.bracket'),
        (10, 11, 'text'),
        (11, 12, 'delimiter.bracket'),
        (12, 13, 'string'),
      ]);
    });

    test('template literals carry state across lines', () {
      final List<List<TokenTriple>> lines = documentTriples(
        ts,
        'const s = `a\nb`;',
      );
      expect(lines[0], <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 12, 'string'),
      ]);
      expect(lines[1], <TokenTriple>[(0, 2, 'string'), (2, 3, 'delimiter')]);
    });

    test(
      'template escapes are string.escape; a lone dollar sign is invalid',
      () {
        expect(triplesFor(ts, r'`a\nb`'), <TokenTriple>[
          (0, 2, 'string'),
          (2, 4, 'string.escape'),
          (4, 6, 'string'),
        ]);
        // Monarch's string_backtick excludes `$` from its string rule and has
        // no rule for a lone `$`, so the defaultToken `invalid` is emitted.
        expect(triplesFor(ts, r'`a$b`'), <TokenTriple>[
          (0, 2, 'string'),
          (2, 3, 'invalid'),
          (3, 5, 'string'),
        ]);
      },
    );
  });

  group('numbers and operators', () {
    test('number variants follow the Monarch rules', () {
      const String line = '42 1.5 1e3 0xff 0b101 0o17 077 42n 1_000';
      expect(
        typedTokens(
          ts,
          line,
        ).where(((String, String) row) => row.$1.startsWith('number')).toList(),
        <(String, String)>[
          ('number', '42'),
          ('number.float', '1.5'),
          ('number.float', '1e3'),
          ('number.hex', '0xff'),
          ('number.binary', '0b101'),
          ('number.octal', '0o17'),
          ('number.octal', '077'),
          ('number', '42n'),
          ('number', '1_000'),
        ],
      );
    });

    test('operators use delimiter; unknown symbol runs stay unscoped', () {
      expect(typedTokens(ts, 'a ? b : c'), <(String, String)>[
        ('identifier', 'a'),
        ('text', ' '),
        ('delimiter', '?'),
        ('text', ' '),
        ('identifier', 'b'),
        ('text', ' '),
        ('delimiter', ':'),
        ('text', ' '),
        ('identifier', 'c'),
      ]);
      expect(typedTokens(ts, 'a !== b && c || !d'), <(String, String)>[
        ('identifier', 'a'),
        ('text', ' '),
        ('delimiter', '!=='),
        ('text', ' '),
        ('identifier', 'b'),
        ('text', ' '),
        ('delimiter', '&&'),
        ('text', ' '),
        ('identifier', 'c'),
        ('text', ' '),
        ('delimiter', '||'),
        ('text', ' '),
        ('delimiter', '!'),
        ('identifier', 'd'),
      ]);
      expect(typedTokens(ts, 'a / b'), <(String, String)>[
        ('identifier', 'a'),
        ('text', ' '),
        ('delimiter', '/'),
        ('text', ' '),
        ('identifier', 'b'),
      ]);
      // A symbol run that is not in Monarch's operator list is unscoped text.
      expect(typedTokens(ts, 'a <> b'), <(String, String)>[
        ('identifier', 'a'),
        ('text', ' <> '),
        ('identifier', 'b'),
      ]);
    });

    test('regex literals are detected by the Monarch lookahead heuristic', () {
      expect(triplesFor(ts, 'const r = /ab+/g;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 13, 'regexp'),
        (13, 14, 'regexp.escape.control'),
        (14, 15, 'regexp'),
        (15, 16, 'keyword.other'),
        (16, 17, 'delimiter'),
      ]);
      // Division is not mistaken for a regex literal.
      expect(triplesFor(ts, 'const r = a / b;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'identifier'),
        (11, 12, 'text'),
        (12, 13, 'delimiter'),
        (13, 14, 'text'),
        (14, 15, 'identifier'),
        (15, 16, 'delimiter'),
      ]);
    });

    test('regex subcategories follow the Monarch regexp/regexrange rules', () {
      // Character class: `[a-z]` -> control `[`, regexp chars, control `-`,
      // control `]`; `+` -> control; flags -> keyword.other.
      expect(triplesFor(ts, r'const r = /[a-z]+/i;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'regexp'),
        (11, 12, 'regexp.escape.control'),
        (12, 13, 'regexp'),
        (13, 14, 'regexp.escape.control'),
        (14, 15, 'regexp'),
        (15, 17, 'regexp.escape.control'),
        (17, 18, 'regexp'),
        (18, 19, 'keyword.other'),
        (19, 20, 'delimiter'),
      ]);
      // `{2,3}` is one merged control token; `(?:` is one control token too.
      expect(triplesFor(ts, r'const r = /a{2,3}/;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 12, 'regexp'),
        (12, 17, 'regexp.escape.control'),
        (17, 18, 'regexp'),
        (18, 19, 'delimiter'),
      ]);
      expect(triplesFor(ts, r'const r = /(?:a|b)+/;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'regexp'),
        (11, 14, 'regexp.escape.control'),
        (14, 15, 'regexp'),
        (15, 16, 'regexp.escape.control'),
        (16, 17, 'regexp'),
        (17, 19, 'regexp.escape.control'),
        (19, 20, 'regexp'),
        (20, 21, 'delimiter'),
      ]);
      // Escapes are regexp.escape; an escaped slash does not end the literal.
      expect(triplesFor(ts, r'const r = /\d+\w/;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'regexp'),
        (11, 13, 'regexp.escape'),
        (13, 14, 'regexp.escape.control'),
        (14, 16, 'regexp.escape'),
        (16, 17, 'regexp'),
        (17, 18, 'delimiter'),
      ]);
      expect(triplesFor(ts, r'const r = /a\/b/;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 12, 'regexp'),
        (12, 14, 'regexp.escape'),
        (14, 16, 'regexp'),
        (16, 17, 'delimiter'),
      ]);
      // Monarch's regexrange lookahead rejects a `/` as the first character
      // of a class, so `/[/]/` closes at that slash; the `]` is then an
      // ordinary delimiter.square and the final `/` an operator delimiter.
      expect(triplesFor(ts, r'const r = /[/]/;'), <TokenTriple>[
        (0, 5, 'keyword'),
        (5, 6, 'text'),
        (6, 7, 'identifier'),
        (7, 8, 'text'),
        (8, 9, 'delimiter'),
        (9, 10, 'text'),
        (10, 11, 'regexp'),
        (11, 12, 'regexp.escape.control'),
        (12, 13, 'regexp'),
        (13, 14, 'delimiter.square'),
        (14, 16, 'delimiter'),
      ]);
    });

    test('unmatched characters are invalid, matching Monarch defaultToken', () {
      expect(triplesFor(ts, '@decorator'), <TokenTriple>[
        (0, 1, 'invalid'),
        (1, 10, 'identifier'),
      ]);
      expect(triplesFor(ts, 'é'), <TokenTriple>[(0, 1, 'invalid')]);
      expect(triplesFor(ts, '\\'), <TokenTriple>[(0, 1, 'invalid')]);
    });
  });
}
