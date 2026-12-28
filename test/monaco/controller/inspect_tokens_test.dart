// Token-inspector data (`standalone/browser/inspectTokens`).
//
// Reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/standalone/browser/inspectTokens/inspectTokens.ts` —
//     `renderTokenText` (tab → `→`, space → `·`), the token-under-caret rule
//     (`position.column - 1 >= token.offset`, scanning from the end), the
//     metadata rows (language, token type, font style, foreground, background)
//     and the `Other`/`Comment`/`String`/`RegEx` + `italic`/`bold`/`underline`/
//     `strikethrough`/`---` labels;
//   * `getSafeTokenizationSupport` — languages without a tokenizer fall back to
//     `nullTokenize` (a single unscoped token at offset 0, even on empty lines).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/inspect_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/null_tokenize.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_registry.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization_types.dart';
import 'package:semi_design_flutter/src/monaco/languages/json_tokenizer.dart';
import 'package:semi_design_flutter/src/monaco/languages/plaintext_tokenizer.dart';
import 'package:semi_design_flutter/src/monaco/languages/script_tokenizer.dart'
    show TypeScriptTokenizer;

List<TokenizedToken> _tokens() => const <TokenizedToken>[
  TokenizedToken(startIndex: 0, endIndex: 2, type: 'text'),
  TokenizedToken(
    startIndex: 2,
    endIndex: 6,
    type: 'string',
    scope: 'string.ts',
    language: 'ts',
  ),
  TokenizedToken(startIndex: 6, endIndex: 8, type: 'text'),
  TokenizedToken(
    startIndex: 8,
    endIndex: 12,
    type: 'comment.line',
    scope: 'comment.line.ts',
    language: 'ts',
  ),
];

InspectTokensLineResult _inspect(String line, int column) =>
    inspectTokensOnLine(
      lineNumber: 1,
      lineText: line,
      column: column,
      tokens: _tokens(),
      languageId: 'typescript',
      tokenPostfix: 'ts',
    );

void main() {
  group('token text rendering', () {
    test('tabs become → and spaces become ·', () {
      expect(renderInspectTokenText('a\tb c'), 'a→b·c');
      expect(renderInspectTokenText('  '), '··');
      expect(renderInspectTokenText('\t'), '→');
      expect(renderInspectTokenText(''), '');
      expect(renderInspectTokenText('const'), 'const');
    });
  });

  group('token type classification', () {
    test(
      'comment/string/regexp scopes map to upstream StandardTokenType labels',
      () {
        expect(
          inspectTokenTypeForScope('comment.line', 'comment.line.js'),
          'Comment',
        );
        expect(
          inspectTokenTypeForScope('comment.block', 'comment.block.css'),
          'Comment',
        );
        expect(inspectTokenTypeForScope('string', 'string.key.json'), 'String');
        expect(inspectTokenTypeForScope('string', 'string.ts'), 'String');
        expect(inspectTokenTypeForScope('regexp', 'regexp.ts'), 'RegEx');
        expect(inspectTokenTypeForScope('regex', ''), 'RegEx');
        expect(inspectTokenTypeForScope('keyword', 'keyword.ts'), 'Other');
        expect(inspectTokenTypeForScope('number', 'number.json'), 'Other');
        expect(inspectTokenTypeForScope('text', ''), 'Other');
        expect(InspectTokenTypes.unknown, '??');
      },
    );
  });

  group('font style labels', () {
    test('mirrors _fontStyleToString (including the trailing space)', () {
      expect(inspectFontStyleLabel(0), '---');
      expect(inspectFontStyleLabel(1), 'italic ');
      expect(inspectFontStyleLabel(2), 'bold ');
      expect(inspectFontStyleLabel(4), 'underline ');
      expect(inspectFontStyleLabel(8), 'strikethrough ');
      expect(inspectFontStyleLabel(3), 'italic bold ');
      expect(inspectFontStyleLabel(15), 'italic bold underline strikethrough ');
      expect(inspectFontStyleLabel(1 | 8), 'italic strikethrough ');
    });
  });

  group('colour hex', () {
    test('formats #rrggbb like Color.Format.CSS.formatHex', () {
      expect(inspectColorHex(0xFF000000), '#000000');
      expect(inspectColorHex(0xFFAABBCC), '#aabbcc');
      expect(inspectColorHex(0x80123456), '#123456');
      expect(inspectColorHex(0xFFFFFFFF), '#ffffff');
    });
  });

  group('language labels', () {
    test('host postfix maps back to the editor language id', () {
      expect(
        inspectTokenLanguage(
          const TokenizedToken(
            startIndex: 0,
            endIndex: 1,
            type: 'keyword',
            scope: 'keyword.ts',
            language: 'ts',
          ),
          languageId: 'typescript',
          tokenPostfix: 'ts',
        ),
        'typescript',
      );
    });

    test('embedded token keeps its own postfix', () {
      expect(
        inspectTokenLanguage(
          const TokenizedToken(
            startIndex: 0,
            endIndex: 1,
            type: 'tag.css',
            scope: 'tag.css',
            language: 'css',
          ),
          languageId: 'html',
          tokenPostfix: 'html',
        ),
        'css',
      );
    });

    test('unscoped tokens belong to the editor language id', () {
      expect(
        inspectTokenLanguage(
          const TokenizedToken(startIndex: 0, endIndex: 1, type: 'text'),
          languageId: 'dart',
        ),
        'dart',
      );
    });
  });

  group('token under the caret', () {
    test('picks the last token whose start is at or before the caret offset '
        '(inspectTokens.ts:182-197)', () {
      const String line = '  "hi"  // c';
      // 0-2 text, 2-6 string, 6-8 text, 8-12 comment.
      expect(_inspect(line, 1).activeToken!.scope, '');
      expect(_inspect(line, 2).activeToken!.scope, '');
      expect(_inspect(line, 3).activeToken!.scope, 'string.ts');
      expect(_inspect(line, 5).activeToken!.scope, 'string.ts');
      expect(_inspect(line, 7).activeToken!.scope, '');
      expect(_inspect(line, 9).activeToken!.scope, 'comment.line.ts');
      // Caret at the trailing edge of the line (max column 13): last token.
      expect(_inspect(line, 13).activeToken!.scope, 'comment.line.ts');
      // A column before the first token selects nothing (upstream's
      // `token1Index = 0` initialiser finds no match).
      expect(_inspect(line, 0).activeToken, isNull);
    });

    test('shows only the token under the caret with its display values', () {
      final InspectTokensLineResult result = _inspect('  "hi"  // c', 4);
      final InspectTokenEntry active = result.activeToken!;
      expect(active.lineNumber, 1);
      expect(active.startIndex, 2);
      expect(active.endIndex, 6);
      expect(active.text, '"hi"');
      expect(active.renderedText, '"hi"');
      expect(active.length, 4);
      expect(active.tokenType, 'String');
      expect(active.languageId, 'typescript');
      expect(active.scope, 'string.ts');
      expect(result.activeTokenText, '"hi"');
      // The whitespace token under a leading caret visualises spaces.
      final InspectTokenEntry leading = _inspect(
        '  "hi"  // c',
        1,
      ).activeToken!;
      expect(leading.renderedText, '··');
      expect(leading.tokenType, 'Other');
      // The token text runs to the next token's start (`inspectTokens.ts:203`).
      expect(leading.startIndex, 0);
      expect(leading.endIndex, 2);
    });

    test('no tokens means no active token (metadata renders -?-)', () {
      final InspectTokensLineResult result = inspectTokensOnLine(
        lineNumber: 1,
        lineText: 'abc',
        column: 1,
        tokens: const <TokenizedToken>[],
        languageId: 'plaintext',
      );
      expect(result.activeToken, isNull);
      expect(result.activeTokenText, '');
      expect(result.lineText, 'abc');
    });

    test('a zero-length fallback token is still selectable', () {
      final InspectTokensLineResult result = inspectTokensOnLine(
        lineNumber: 2,
        lineText: '',
        column: 1,
        tokens: const <TokenizedToken>[
          TokenizedToken(startIndex: 0, endIndex: 0, type: 'text'),
        ],
        languageId: 'dart',
      );
      expect(result.activeToken!.text, '');
      expect(result.activeToken!.renderedText, '');
      expect(result.activeToken!.length, 0);
      expect(result.activeToken!.startIndex, 0);
      expect(result.activeToken!.endIndex, 0);
      expect(result.activeToken!.tokenType, 'Other');
      expect(result.activeToken!.languageId, 'dart');
    });

    test('the token text ends at the next token start or the line end', () {
      // `tokenEndIndex = token1Index + 1 < data.tokens1.length ?
      // data.tokens1[token1Index + 1].offset : lineContent.length`
      // (`inspectTokens.ts:203`): the token's stored endIndex is ignored.
      final InspectTokensLineResult result = inspectTokensOnLine(
        lineNumber: 1,
        lineText: 'abcdef',
        column: 2,
        tokens: const <TokenizedToken>[
          TokenizedToken(startIndex: 0, endIndex: 1, type: 'text'),
          TokenizedToken(startIndex: 4, endIndex: 99, type: 'text'),
        ],
        languageId: 'plaintext',
      );
      expect(result.activeToken!.text, 'abcd');
      expect(result.activeToken!.endIndex, 4);
      // The last token runs to the end of the line.
      final InspectTokensLineResult last = inspectTokensOnLine(
        lineNumber: 1,
        lineText: 'abcdef',
        column: 5,
        tokens: const <TokenizedToken>[
          TokenizedToken(startIndex: 0, endIndex: 1, type: 'text'),
          TokenizedToken(startIndex: 4, endIndex: 99, type: 'text'),
        ],
        languageId: 'plaintext',
      );
      expect(last.activeToken!.text, 'ef');
      expect(last.activeToken!.endIndex, 6);
    });
  });

  group('style resolution', () {
    const List<InspectStyleSpan> spans = <InspectStyleSpan>[
      InspectStyleSpan(start: 0, end: 3, foreground: 0xFF111111),
      InspectStyleSpan(
        start: 3,
        end: 7,
        foreground: 0xFF22AA33,
        background: 0xFFEEEEEE,
        fontStyle: 3,
      ),
    ];

    test('uses the span containing the token start', () {
      final InspectTokenStyle style = resolveInspectTokenStyle(
        startIndex: 3,
        endIndex: 7,
        spans: spans,
        fallbackForeground: 0xFF000000,
        fallbackBackground: 0xFFFFFFFF,
      );
      expect(style.foreground, 0xFF22AA33);
      expect(style.background, 0xFFEEEEEE);
      expect(style.fontStyle, 3);
      expect(inspectColorHex(style.foreground), '#22aa33');
      expect(inspectFontStyleLabel(style.fontStyle), 'italic bold ');
    });

    test('falls back to theme colours and no font style', () {
      final InspectTokenStyle style = resolveInspectTokenStyle(
        startIndex: 7,
        endIndex: 9,
        spans: spans,
        fallbackForeground: 0xFF010203,
        fallbackBackground: 0xFFF0F0F0,
      );
      expect(style.foreground, 0xFF010203);
      expect(style.background, 0xFFF0F0F0);
      expect(style.fontStyle, 0);
      expect(inspectFontStyleLabel(style.fontStyle), '---');
    });

    test('a span without a background keeps the fallback background', () {
      final InspectTokenStyle style = resolveInspectTokenStyle(
        startIndex: 1,
        endIndex: 2,
        spans: spans,
        fallbackForeground: 0xFF000000,
        fallbackBackground: 0xFFFFFFFF,
      );
      expect(style.foreground, 0xFF111111);
      expect(style.background, 0xFFFFFFFF);
      expect(style.fontStyle, 0);
    });
  });

  group('inspectTokensForLine', () {
    test(
      'tokenizes with the language support and carries state from line 1',
      () {
        final LanguageTokenizationRegistry registry =
            LanguageTokenizationRegistry();
        registry.register('json', const JsonTokenizer());
        final TokenizationSupport support = registry.supportFor('json')!;
        final List<String> lines = <String>[
          '{',
          '  /* start',
          '  still */ "a": 1',
          '}',
        ];
        final List<TokenizedToken> tokens = inspectTokensForLine(
          support: support,
          languageId: 'json',
          lineNumber: 3,
          lineContent: (int line) => lines[line - 1],
        );
        // The block comment opened on line 2 continues on line 3 up to "*/".
        expect(tokens.first.scope, 'comment.block.json');
        expect(tokens.first.startIndex, 0);
        expect(tokens.first.endIndex, 10);
        expect(
          tokens.any((TokenizedToken t) => t.scope == 'string.key.json'),
          isTrue,
        );
      },
    );

    test('line 1 starts from the initial state', () {
      final TokenizationSupport support = const PlaintextTokenizer();
      final List<TokenizedToken> tokens = inspectTokensForLine(
        support: support,
        languageId: 'plaintext',
        lineNumber: 1,
        lineContent: (int line) => 'hello',
      );
      expect(tokens, hasLength(1));
      expect(tokens.single.startIndex, 0);
      expect(tokens.single.endIndex, 5);
      expect(tokens.single.type, 'text');
    });

    test('null support reproduces upstream nullTokenize (single token, even empty)', () {
      final List<TokenizedToken> nonEmpty = inspectTokensForLine(
        support: null,
        languageId: 'dart',
        lineNumber: 2,
        lineContent: (int line) => line == 1 ? 'ignored' : 'void main() {}',
      );
      expect(nonEmpty, hasLength(1));
      expect(nonEmpty.single.startIndex, 0);
      expect(nonEmpty.single.endIndex, 14);
      expect(nonEmpty.single.type, 'text');

      final List<TokenizedToken> empty = inspectTokensForLine(
        support: null,
        languageId: 'dart',
        lineNumber: 1,
        lineContent: (int line) => '',
      );
      expect(empty, hasLength(1));
      expect(empty.single.startIndex, 0);
      expect(empty.single.endIndex, 0);
    });

    test('null support uses nullTokenize\'s canonical Other token', () {
      final List<TokenizedToken> tokens = inspectTokensForLine(
        support: null,
        languageId: 'dart',
        lineNumber: 1,
        lineContent: (int line) => 'void main() {}',
      );
      // Upstream `getSafeTokenizationSupport` -> `nullTokenize(languageId,
      // state)`: one unscoped token whose (empty) type is the encoded
      // `StandardTokenType.Other`, rendered as `Other` and labelled with the
      // editor's language id.
      final TokenizedToken token = tokens.single;
      expect(token.type, nullTokenizeTokenType);
      expect(token.scope, isEmpty);
      expect(token.language, isEmpty);
      expect(
        inspectTokenTypeForScope(token.type, token.scope),
        InspectTokenTypes.other,
      );
      expect(inspectTokenLanguage(token, languageId: 'dart'), 'dart');
    });

    test('applies editor.maxTokenizationLineLength at the >= boundary (limit 4)', () {
      // Upstream `_getTokensAtLine` calls `_tokenizationSupport.tokenize`, and
      // the support from `TokenizationRegistry.get` is the `MonarchTokenizer`
      // that checks `line.length >= this._maxTokenizationLineLength`
      // (`monarchLexer.ts:480`). The port passes the raw support, so
      // `inspectTokensForLine` applies the same threshold.
      const TypeScriptTokenizer ts = TypeScriptTokenizer();
      List<(int, int, String)> triples(List<TokenizedToken> tokens) => tokens
          .map((TokenizedToken t) => (t.startIndex, t.endIndex, t.type))
          .toList();

      // 'var' is 3 chars (< 4): the real tokenizer runs.
      expect(
        triples(
          inspectTokensForLine(
            support: ts,
            languageId: 'typescript',
            lineNumber: 1,
            lineContent: (int line) => 'var',
            maxTokenizationLineLength: 4,
          ),
        ),
        <(int, int, String)>[(0, 3, 'keyword')],
      );
      // 'var ' is 4 chars (== limit): upstream `nullTokenize` -> one whole-line
      // Other (`text`) token.
      final List<TokenizedToken> skipped = inspectTokensForLine(
        support: ts,
        languageId: 'typescript',
        lineNumber: 1,
        lineContent: (int line) => 'var ',
        maxTokenizationLineLength: 4,
      );
      expect(triples(skipped), <(int, int, String)>[(0, 4, 'text')]);
      expect(skipped.single.scope, isEmpty);
      expect(skipped.single.language, isEmpty);
      expect(
        inspectTokenTypeForScope(skipped.single.type, skipped.single.scope),
        InspectTokenTypes.other,
      );
      // One below the limit the same 4-char line is tokenized normally.
      expect(
        triples(
          inspectTokensForLine(
            support: ts,
            languageId: 'typescript',
            lineNumber: 1,
            lineContent: (int line) => 'var ',
            maxTokenizationLineLength: 5,
          ),
        ),
        <(int, int, String)>[(0, 3, 'keyword'), (3, 4, 'text')],
      );
    });

    test('a skipped line leaves the tokenizer state unchanged for later lines', () {
      final LanguageTokenizationRegistry registry =
          LanguageTokenizationRegistry()
            ..register('json', const JsonTokenizer());
      final TokenizationSupport support = registry.supportFor('json')!;
      final List<String> lines = <String>['/*', 'abcdef*/', '"a": 1'];
      List<TokenizedToken> tokensAtLine3(int limit) => inspectTokensForLine(
        support: support,
        languageId: 'json',
        lineNumber: 3,
        lineContent: (int line) => lines[line - 1],
        maxTokenizationLineLength: limit,
      );

      // 'abcdef*/' is 8 chars == limit 8: skipped. Upstream returns the input
      // state (`nullTokenize`), so line 3 still starts inside the block comment
      // opened on line 1 and is one comment token.
      final List<TokenizedToken> preserved = tokensAtLine3(8);
      expect(preserved.map((TokenizedToken t) => t.type).toList(), <String>[
        'comment.block',
      ]);
      expect(preserved.single.scope, 'comment.block.json');

      // Limit 9 tokenizes the 8-char line 2, whose `*/` closes the comment, so
      // line 3 starts in normal JSON state.
      final List<TokenizedToken> closed = tokensAtLine3(9);
      expect(
        closed.any((TokenizedToken t) => t.scope == 'string.key.json'),
        isTrue,
      );
    });
  });
}
