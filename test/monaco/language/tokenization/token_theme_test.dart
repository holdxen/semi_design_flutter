// Upstream-derived tests for wave140 MON-CORE-01: the editor `TokenTheme`
// (`editor/common/languages/supports/tokenization.ts`) used by
// `_toBinaryTokens`, ported as `token_theme.dart`.
//
// Upstream references (VS Code HEAD bfbf12b35b9 = 1.148.0):
//   * `src/vs/editor/common/languages/supports/tokenization.ts:24-403` —
//     `ITokenThemeRule`, `ParsedTokenThemeRule`, `parseTokenTheme`,
//     `ColorMap`, `TokenTheme` (`createFromRawTokenTheme`,
//     `createFromParsedTokenTheme`, `_match`, `match`, `getColorMap`,
//     `getThemeTrieElement`), `toStandardTokenType`, `ThemeTrieElementRule`,
//     `ExternalThemeTrieElement`, `ThemeTrieElement`;
//   * `src/vs/editor/test/common/modes/supports/tokenization.test.ts:86-403` —
//     the "Token theme matching", "Token theme parsing" and "Token theme
//     resolving" suites are reproduced assertion-for-assertion (the font CSS
//     suite in that file belongs to `generateTokensCSSForFontMap`, which the
//     port does not model);
//   * `src/vs/editor/standalone/browser/standaloneThemeService.ts:130-160` —
//     `TokenTheme.createFromRawTokenTheme(rules, encodedTokensColors)` is built
//     from `themeData.rules` (with `editor.foreground` / `editor.background`
//     appended as an empty-token default rule) and its `getColorMap()` is the
//     table `TokenizationRegistry.setColorMap` receives.
//
// Port bridge: `TokenTheme.fromRawTheme` builds the editor theme from the
// port's TextMate-shaped `MonacoTheme.tokenTheme` (`RawTheme`) and seeds its
// colour table from `Theme.createFromRawTheme(rawTheme).getColorMap()` so the
// ids line up with the `MonacoThemeService.themeColorMapFor` table installed on
// the tokenization registry (`Monaco._applyThemeTokenColorMap`). The builtin
// themes (vs, vs-dark, hc-black, hc-light) are checked against exactly that
// table; `match` is checked for the foreground/background/font ids, the
// standard token type bits and the language-id bits (`_toBinaryTokens` ORs in
// the balanced-brackets bit itself; see `classic_binary_tokens_test.dart`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/tokenization.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';
import 'package:semi_design_flutter/src/monaco/textmate/theme.dart'
    show RawTheme, Theme;

TokenThemeTrieElementRule _rule(
  int fontStyle,
  int foreground,
  int background,
) => TokenThemeTrieElementRule(fontStyle, foreground, background);

/// Canonicalises a TextMate colour-table entry the same way [TokenColorMap]
/// does (`#` + upper-case hex); builtin themes only use `#RRGGBB[AA]` forms.
List<String?> _canonicalTable(List<String?> table) => <String?>[
  for (final String? entry in table)
    entry == null
        ? null
        : (entry.startsWith('#') ? entry : '#$entry').toUpperCase(),
];

void main() {
  group('Token theme parsing (upstream tokenization.test.ts)', () {
    test('can parse', () {
      final List<ParsedTokenThemeRule> actual = parseTokenTheme(
        const <TokenThemeRule>[
          TokenThemeRule(token: '', foreground: 'F8F8F2', background: '272822'),
          TokenThemeRule(token: 'source', background: '100000'),
          TokenThemeRule(token: 'something', background: '100000'),
          TokenThemeRule(token: 'bar', background: '010000'),
          TokenThemeRule(token: 'baz', background: '010000'),
          TokenThemeRule(token: 'bar', fontStyle: 'bold'),
          TokenThemeRule(
            token: 'constant',
            fontStyle: 'italic',
            foreground: 'ff0000',
          ),
          TokenThemeRule(token: 'constant.numeric', foreground: '00ff00'),
          TokenThemeRule(token: 'constant.numeric.hex', fontStyle: 'bold'),
          TokenThemeRule(
            token: 'constant.numeric.oct',
            fontStyle: 'bold italic underline',
          ),
          TokenThemeRule(
            token: 'constant.numeric.dec',
            fontStyle: '',
            foreground: '0000ff',
          ),
        ],
      );

      const List<ParsedTokenThemeRule> expected = <ParsedTokenThemeRule>[
        ParsedTokenThemeRule('', 0, FontStyle.notSet, 'F8F8F2', '272822'),
        ParsedTokenThemeRule('source', 1, FontStyle.notSet, null, '100000'),
        ParsedTokenThemeRule('something', 2, FontStyle.notSet, null, '100000'),
        ParsedTokenThemeRule('bar', 3, FontStyle.notSet, null, '010000'),
        ParsedTokenThemeRule('baz', 4, FontStyle.notSet, null, '010000'),
        ParsedTokenThemeRule('bar', 5, FontStyle.bold, null, null),
        ParsedTokenThemeRule('constant', 6, FontStyle.italic, 'ff0000', null),
        ParsedTokenThemeRule(
          'constant.numeric',
          7,
          FontStyle.notSet,
          '00ff00',
          null,
        ),
        ParsedTokenThemeRule(
          'constant.numeric.hex',
          8,
          FontStyle.bold,
          null,
          null,
        ),
        ParsedTokenThemeRule(
          'constant.numeric.oct',
          9,
          FontStyle.bold | FontStyle.italic | FontStyle.underline,
          null,
          null,
        ),
        ParsedTokenThemeRule(
          'constant.numeric.dec',
          10,
          FontStyle.none,
          '0000ff',
          null,
        ),
      ];

      expect(actual, expected);
    });

    test('missing token becomes the empty default selector and non-string '
        'fields stay unset', () {
      final List<ParsedTokenThemeRule> actual = parseTokenTheme(
        const <TokenThemeRule>[TokenThemeRule()],
      );
      expect(actual, const <ParsedTokenThemeRule>[
        ParsedTokenThemeRule('', 0, FontStyle.notSet, null, null),
      ]);
    });
  });

  group('Token theme matching (upstream tokenization.test.ts)', () {
    test('gives higher priority to deeper matches', () {
      final TokenTheme theme = TokenTheme.createFromRawTokenTheme(
        const <TokenThemeRule>[
          TokenThemeRule(token: '', foreground: '100000', background: '200000'),
          TokenThemeRule(
            token: 'punctuation.definition.string.begin.html',
            foreground: '300000',
          ),
          TokenThemeRule(
            token: 'punctuation.definition.string',
            foreground: '400000',
          ),
        ],
        const <String>[],
      );

      final TokenColorMap colorMap = TokenColorMap();
      colorMap.getId('100000');
      final int colorB = colorMap.getId('200000');
      colorMap.getId('400000');
      final int colorD = colorMap.getId('300000');

      final TokenThemeTrieElementRule actual = theme.matchRule(
        'punctuation.definition.string.begin.html',
      );

      expect(actual, _rule(FontStyle.none, colorD, colorB));
    });
  });

  group('Token theme matching: can match (upstream tokenization.test.ts)', () {
    test('can match', () {
      final TokenTheme theme = TokenTheme.createFromRawTokenTheme(
        const <TokenThemeRule>[
          TokenThemeRule(token: '', foreground: 'F8F8F2', background: '272822'),
          TokenThemeRule(token: 'source', background: '100000'),
          TokenThemeRule(token: 'something', background: '100000'),
          TokenThemeRule(token: 'bar', background: '200000'),
          TokenThemeRule(token: 'baz', background: '200000'),
          TokenThemeRule(token: 'bar', fontStyle: 'bold'),
          TokenThemeRule(
            token: 'constant',
            fontStyle: 'italic',
            foreground: '300000',
          ),
          TokenThemeRule(token: 'constant.numeric', foreground: '400000'),
          TokenThemeRule(token: 'constant.numeric.hex', fontStyle: 'bold'),
          TokenThemeRule(
            token: 'constant.numeric.oct',
            fontStyle: 'bold italic underline',
          ),
          TokenThemeRule(
            token: 'constant.numeric.bin',
            fontStyle: 'bold strikethrough',
          ),
          TokenThemeRule(
            token: 'constant.numeric.dec',
            fontStyle: '',
            foreground: '500000',
          ),
          TokenThemeRule(
            token: 'storage.object.bar',
            fontStyle: '',
            foreground: '600000',
          ),
        ],
        const <String>[],
      );

      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('F8F8F2');
      final int colorB = colorMap.getId('272822');
      final int colorC = colorMap.getId('200000');
      final int colorD = colorMap.getId('300000');
      final int colorE = colorMap.getId('400000');
      final int colorF = colorMap.getId('500000');
      final int colorG = colorMap.getId('100000');
      final int colorH = colorMap.getId('600000');

      void assertMatch(String scopeName, TokenThemeTrieElementRule expected) {
        final TokenThemeTrieElementRule actual = theme.matchRule(scopeName);
        expect(actual, expected, reason: 'when matching <<$scopeName>>');
      }

      void assertSimpleMatch(
        String scopeName,
        int fontStyle,
        int foreground,
        int background,
      ) {
        assertMatch(scopeName, _rule(fontStyle, foreground, background));
      }

      void assertNoMatch(String scopeName) {
        assertMatch(scopeName, _rule(FontStyle.none, colorA, colorB));
      }

      // matches defaults
      assertNoMatch('');
      assertNoMatch('bazz');
      assertNoMatch('asdfg');

      // matches source
      assertSimpleMatch('source', FontStyle.none, colorA, colorG);
      assertSimpleMatch('source.ts', FontStyle.none, colorA, colorG);
      assertSimpleMatch('source.tss', FontStyle.none, colorA, colorG);

      // matches something
      assertSimpleMatch('something', FontStyle.none, colorA, colorG);
      assertSimpleMatch('something.ts', FontStyle.none, colorA, colorG);
      assertSimpleMatch('something.tss', FontStyle.none, colorA, colorG);

      // matches baz
      assertSimpleMatch('baz', FontStyle.none, colorA, colorC);
      assertSimpleMatch('baz.ts', FontStyle.none, colorA, colorC);
      assertSimpleMatch('baz.tss', FontStyle.none, colorA, colorC);

      // matches constant
      assertSimpleMatch('constant', FontStyle.italic, colorD, colorB);
      assertSimpleMatch('constant.string', FontStyle.italic, colorD, colorB);
      assertSimpleMatch('constant.hex', FontStyle.italic, colorD, colorB);

      // matches constant.numeric
      assertSimpleMatch('constant.numeric', FontStyle.italic, colorE, colorB);
      assertSimpleMatch(
        'constant.numeric.baz',
        FontStyle.italic,
        colorE,
        colorB,
      );

      // matches constant.numeric.hex
      assertSimpleMatch('constant.numeric.hex', FontStyle.bold, colorE, colorB);
      assertSimpleMatch(
        'constant.numeric.hex.baz',
        FontStyle.bold,
        colorE,
        colorB,
      );

      // matches constant.numeric.oct
      assertSimpleMatch(
        'constant.numeric.oct',
        FontStyle.bold | FontStyle.italic | FontStyle.underline,
        colorE,
        colorB,
      );
      assertSimpleMatch(
        'constant.numeric.oct.baz',
        FontStyle.bold | FontStyle.italic | FontStyle.underline,
        colorE,
        colorB,
      );

      // matches constant.numeric.bin
      assertSimpleMatch(
        'constant.numeric.bin',
        FontStyle.bold | FontStyle.strikethrough,
        colorE,
        colorB,
      );
      assertSimpleMatch(
        'constant.numeric.bin.baz',
        FontStyle.bold | FontStyle.strikethrough,
        colorE,
        colorB,
      );

      // matches constant.numeric.dec
      assertSimpleMatch('constant.numeric.dec', FontStyle.none, colorF, colorB);
      assertSimpleMatch(
        'constant.numeric.dec.baz',
        FontStyle.none,
        colorF,
        colorB,
      );

      // matches storage.object.bar
      assertSimpleMatch('storage.object.bar', FontStyle.none, colorH, colorB);
      assertSimpleMatch(
        'storage.object.bar.baz',
        FontStyle.none,
        colorH,
        colorB,
      );

      // does not match storage.object.bar
      assertSimpleMatch('storage.object.bart', FontStyle.none, colorA, colorB);
      assertSimpleMatch('storage.object', FontStyle.none, colorA, colorB);
      assertSimpleMatch('storage', FontStyle.none, colorA, colorB);

      assertSimpleMatch('bar', FontStyle.bold, colorA, colorC);
    });
  });

  group('TokenTheme.match: metadata bits (language id, token type)', () {
    TokenTheme theme() =>
        TokenTheme.createFromRawTokenTheme(const <TokenThemeRule>[
          TokenThemeRule(token: '', foreground: 'D4D4D4', background: '1E1E1E'),
          TokenThemeRule(token: 'comment', foreground: '608B4E'),
          TokenThemeRule(token: 'string', foreground: 'CE9178'),
          TokenThemeRule(token: 'regexp', foreground: 'B46695'),
          TokenThemeRule(token: 'keyword', foreground: '569CD6'),
        ], const <String>[]);

    test('match = rule metadata | standard token type bits | language id; '
        'no balanced-brackets bit', () {
      final TokenTheme t = theme();
      final List<String?> map = t.getColorMap();
      expect(map[1], '#D4D4D4');
      expect(map[2], '#1E1E1E');

      int expectedMetadata(String token, int languageId, int tokenType) {
        final TokenThemeTrieElementRule rule = t.matchRule(token);
        return EncodedTokenAttributes.set(
          0,
          languageId: languageId,
          tokenType: tokenType,
          fontStyle: rule.fontStyle,
          foreground: rule.foreground,
          background: rule.background,
        );
      }

      // `keyword.ts` matches the `keyword` rule by dot prefix; no standard
      // token type word -> Other.
      final int keyword = t.match(5, 'keyword.ts');
      expect(
        keyword,
        expectedMetadata('keyword.ts', 5, StandardTokenType.other),
      );
      expect(EncodedTokenAttributes.getLanguageId(keyword), 5);
      expect(
        EncodedTokenAttributes.getTokenType(keyword),
        StandardTokenType.other,
      );
      expect(
        EncodedTokenAttributes.getForeground(keyword),
        map.indexOf('#569CD6'),
      );
      expect(EncodedTokenAttributes.getBackground(keyword), 2);
      expect(EncodedTokenAttributes.getFontStyle(keyword), FontStyle.none);
      expect(EncodedTokenAttributes.containsBalancedBrackets(keyword), isFalse);

      // `comment.line.ts` -> Comment bits; `string.key.json` -> String bits;
      // `regexp.escape` -> RegEx bits (both `regex` and `regexp`).
      final int comment = t.match(7, 'comment.line.ts');
      expect(
        comment,
        expectedMetadata('comment.line.ts', 7, StandardTokenType.comment),
      );
      expect(
        EncodedTokenAttributes.getTokenType(comment),
        StandardTokenType.comment,
      );
      expect(
        EncodedTokenAttributes.getForeground(comment),
        map.indexOf('#608B4E'),
      );
      expect(EncodedTokenAttributes.getLanguageId(comment), 7);

      final int string = t.match(5, 'string.key.json');
      expect(
        string,
        expectedMetadata('string.key.json', 5, StandardTokenType.string),
      );
      expect(
        EncodedTokenAttributes.getTokenType(string),
        StandardTokenType.string,
      );
      expect(
        EncodedTokenAttributes.getForeground(string),
        map.indexOf('#CE9178'),
      );

      final int regexp = t.match(6, 'regexp.escape');
      expect(
        regexp,
        expectedMetadata('regexp.escape', 6, StandardTokenType.regEx),
      );
      expect(
        EncodedTokenAttributes.getTokenType(regexp),
        StandardTokenType.regEx,
      );
      expect(
        EncodedTokenAttributes.getForeground(regexp),
        map.indexOf('#B46695'),
      );

      final int regex = t.match(6, 'regex.foo');
      expect(
        EncodedTokenAttributes.getTokenType(regex),
        StandardTokenType.regEx,
      );
      // `regexp` rule matches `regex`? No: the trie has a `regexp` child only,
      // so `regex.foo` falls back to the defaults; the *token type* still sees
      // the `regex` word.
      expect(EncodedTokenAttributes.getForeground(regex), 1);

      // Defaults for empty / unknown scopes: Other type, default fg/bg.
      final int plain = t.match(0, '');
      expect(plain, expectedMetadata('', 0, StandardTokenType.other));
      expect(EncodedTokenAttributes.getForeground(plain), 1);
      expect(EncodedTokenAttributes.getBackground(plain), 2);
      expect(EncodedTokenAttributes.getLanguageId(plain), 0);
      expect(
        t.match(0, 'identifier.ts'),
        expectedMetadata('identifier.ts', 0, StandardTokenType.other),
      );
    });

    test('caches the language-independent metadata per token: only the '
        'language id bits differ between calls', () {
      final TokenTheme t = theme();
      final int a = t.match(5, 'keyword.ts');
      final int b = t.match(9, 'keyword.ts');
      expect(EncodedTokenAttributes.getLanguageId(a), 5);
      expect(EncodedTokenAttributes.getLanguageId(b), 9);
      expect(
        a & ~EncodedTokenAttributes.languageIdMask,
        b & ~EncodedTokenAttributes.languageIdMask,
      );

      // A different token is resolved separately.
      final int c = t.match(5, 'string.key.json');
      expect(
        c & ~EncodedTokenAttributes.languageIdMask,
        isNot(a & ~EncodedTokenAttributes.languageIdMask),
      );
    });
  });

  group('toStandardTokenType semantics', () {
    test('word-boundary matches of comment/string/regex/regexp, else Other '
        '(upstream regexp /\\b(comment|string|regex|regexp)\\b/)', () {
      expect(tokenThemeStandardTokenType('comment'), StandardTokenType.comment);
      expect(
        tokenThemeStandardTokenType('comment.line.ts'),
        StandardTokenType.comment,
      );
      expect(
        tokenThemeStandardTokenType('comment.block.documentation'),
        StandardTokenType.comment,
      );
      expect(
        tokenThemeStandardTokenType('string.key.json'),
        StandardTokenType.string,
      );
      expect(
        tokenThemeStandardTokenType('string.quoted.double'),
        StandardTokenType.string,
      );
      expect(
        tokenThemeStandardTokenType('regexp.escape'),
        StandardTokenType.regEx,
      );
      expect(tokenThemeStandardTokenType('regex.foo'), StandardTokenType.regEx);
      expect(
        tokenThemeStandardTokenType('keyword.ts'),
        StandardTokenType.other,
      );
      expect(tokenThemeStandardTokenType(''), StandardTokenType.other);
      expect(
        tokenThemeStandardTokenType('identifier'),
        StandardTokenType.other,
      );
      // \b: `comments` / `stringify` / `regexps` do not match the word.
      expect(tokenThemeStandardTokenType('comments'), StandardTokenType.other);
      expect(tokenThemeStandardTokenType('stringify'), StandardTokenType.other);
      expect(tokenThemeStandardTokenType('regexps'), StandardTokenType.other);
    });
  });

  group('Token theme resolving (upstream tokenization.test.ts)', () {
    test('strcmp works', () {
      final List<String> actual = <String>['bar', 'z', 'zu', 'a', 'ab', '']
        ..sort(tokenThemeStrcmp);
      const List<String> expected = <String>['', 'a', 'ab', 'bar', 'z', 'zu'];
      expect(actual, expected);
    });

    test('always has defaults', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('000000');
      final int colorB = colorMap.getId('ffffff');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.none, colorA, colorB)),
      );
    });

    test('respects incoming defaults 1', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, null, null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('000000');
      final int colorB = colorMap.getId('ffffff');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.none, colorA, colorB)),
      );
    });

    test('respects incoming defaults 2', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.none, null, null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('000000');
      final int colorB = colorMap.getId('ffffff');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.none, colorA, colorB)),
      );
    });

    test('respects incoming defaults 3', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.bold, null, null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('000000');
      final int colorB = colorMap.getId('ffffff');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.bold, colorA, colorB)),
      );
    });

    test('respects incoming defaults 4', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, 'ff0000', null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('ff0000');
      final int colorB = colorMap.getId('ffffff');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.none, colorA, colorB)),
      );
    });

    test('respects incoming defaults 5', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, null, 'ff0000'),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('000000');
      final int colorB = colorMap.getId('ff0000');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.none, colorA, colorB)),
      );
    });

    test('can merge incoming defaults', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, null, 'ff0000'),
          ParsedTokenThemeRule('', -1, FontStyle.notSet, '00ff00', null),
          ParsedTokenThemeRule('', -1, FontStyle.bold, null, null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('00ff00');
      final int colorB = colorMap.getId('ff0000');
      expect(actual.getColorMap(), colorMap.getColorMap());
      expect(
        actual.getThemeTrieElement(),
        ExternalTokenThemeTrieElement(_rule(FontStyle.bold, colorA, colorB)),
      );
    });

    test('defaults are inherited', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, 'F8F8F2', '272822'),
          ParsedTokenThemeRule('var', -1, FontStyle.notSet, 'ff0000', null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('F8F8F2');
      final int colorB = colorMap.getId('272822');
      final int colorC = colorMap.getId('ff0000');
      expect(actual.getColorMap(), colorMap.getColorMap());
      final ExternalTokenThemeTrieElement root = ExternalTokenThemeTrieElement(
        _rule(FontStyle.none, colorA, colorB),
        <String, ExternalTokenThemeTrieElement>{
          'var': ExternalTokenThemeTrieElement(
            _rule(FontStyle.none, colorC, colorB),
          ),
        },
      );
      expect(actual.getThemeTrieElement(), root);
    });

    test('same rules get merged', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, 'F8F8F2', '272822'),
          ParsedTokenThemeRule('var', 1, FontStyle.bold, null, null),
          ParsedTokenThemeRule('var', 0, FontStyle.notSet, 'ff0000', null),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('F8F8F2');
      final int colorB = colorMap.getId('272822');
      final int colorC = colorMap.getId('ff0000');
      expect(actual.getColorMap(), colorMap.getColorMap());
      final ExternalTokenThemeTrieElement root = ExternalTokenThemeTrieElement(
        _rule(FontStyle.none, colorA, colorB),
        <String, ExternalTokenThemeTrieElement>{
          'var': ExternalTokenThemeTrieElement(
            _rule(FontStyle.bold, colorC, colorB),
          ),
        },
      );
      expect(actual.getThemeTrieElement(), root);
    });

    test('rules are inherited 1', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, 'F8F8F2', '272822'),
          ParsedTokenThemeRule('var', -1, FontStyle.bold, 'ff0000', null),
          ParsedTokenThemeRule(
            'var.identifier',
            -1,
            FontStyle.notSet,
            '00ff00',
            null,
          ),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('F8F8F2');
      final int colorB = colorMap.getId('272822');
      final int colorC = colorMap.getId('ff0000');
      final int colorD = colorMap.getId('00ff00');
      expect(actual.getColorMap(), colorMap.getColorMap());
      final ExternalTokenThemeTrieElement root = ExternalTokenThemeTrieElement(
        _rule(FontStyle.none, colorA, colorB),
        <String, ExternalTokenThemeTrieElement>{
          'var': ExternalTokenThemeTrieElement(
            _rule(FontStyle.bold, colorC, colorB),
            <String, ExternalTokenThemeTrieElement>{
              'identifier': ExternalTokenThemeTrieElement(
                _rule(FontStyle.bold, colorD, colorB),
              ),
            },
          ),
        },
      );
      expect(actual.getThemeTrieElement(), root);
    });

    test('rules are inherited 2', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('', -1, FontStyle.notSet, 'F8F8F2', '272822'),
          ParsedTokenThemeRule('var', -1, FontStyle.bold, 'ff0000', null),
          ParsedTokenThemeRule(
            'var.identifier',
            -1,
            FontStyle.notSet,
            '00ff00',
            null,
          ),
          ParsedTokenThemeRule('constant', 4, FontStyle.italic, '100000', null),
          ParsedTokenThemeRule(
            'constant.numeric',
            5,
            FontStyle.notSet,
            '200000',
            null,
          ),
          ParsedTokenThemeRule(
            'constant.numeric.hex',
            6,
            FontStyle.bold,
            null,
            null,
          ),
          ParsedTokenThemeRule(
            'constant.numeric.oct',
            7,
            FontStyle.bold | FontStyle.italic | FontStyle.underline,
            null,
            null,
          ),
          ParsedTokenThemeRule(
            'constant.numeric.dec',
            8,
            FontStyle.none,
            '300000',
            null,
          ),
        ],
        const <String>[],
      );
      final TokenColorMap colorMap = TokenColorMap();
      final int colorA = colorMap.getId('F8F8F2');
      final int colorB = colorMap.getId('272822');
      final int colorC = colorMap.getId('100000');
      final int colorD = colorMap.getId('200000');
      final int colorE = colorMap.getId('300000');
      final int colorF = colorMap.getId('ff0000');
      final int colorG = colorMap.getId('00ff00');
      expect(actual.getColorMap(), colorMap.getColorMap());
      final ExternalTokenThemeTrieElement root = ExternalTokenThemeTrieElement(
        _rule(FontStyle.none, colorA, colorB),
        <String, ExternalTokenThemeTrieElement>{
          'var': ExternalTokenThemeTrieElement(
            _rule(FontStyle.bold, colorF, colorB),
            <String, ExternalTokenThemeTrieElement>{
              'identifier': ExternalTokenThemeTrieElement(
                _rule(FontStyle.bold, colorG, colorB),
              ),
            },
          ),
          'constant': ExternalTokenThemeTrieElement(
            _rule(FontStyle.italic, colorC, colorB),
            <String, ExternalTokenThemeTrieElement>{
              'numeric': ExternalTokenThemeTrieElement(
                _rule(FontStyle.italic, colorD, colorB),
                <String, ExternalTokenThemeTrieElement>{
                  'hex': ExternalTokenThemeTrieElement(
                    _rule(FontStyle.bold, colorD, colorB),
                  ),
                  'oct': ExternalTokenThemeTrieElement(
                    _rule(
                      FontStyle.bold | FontStyle.italic | FontStyle.underline,
                      colorD,
                      colorB,
                    ),
                  ),
                  'dec': ExternalTokenThemeTrieElement(
                    _rule(FontStyle.none, colorE, colorB),
                  ),
                },
              ),
            },
          ),
        },
      );
      expect(actual.getThemeTrieElement(), root);
    });

    test('custom colors are first in color map', () {
      final TokenTheme actual = TokenTheme.createFromParsedTokenTheme(
        const <ParsedTokenThemeRule>[
          ParsedTokenThemeRule('var', -1, FontStyle.notSet, 'F8F8F2', null),
        ],
        const <String>['000000', 'FFFFFF', '0F0F0F'],
      );
      final TokenColorMap colorMap = TokenColorMap();
      colorMap.getId('000000');
      colorMap.getId('FFFFFF');
      colorMap.getId('0F0F0F');
      colorMap.getId('F8F8F2');
      expect(actual.getColorMap(), colorMap.getColorMap());
    });

    test('createFromParsedTokenTheme does not mutate the caller list', () {
      final List<ParsedTokenThemeRule> source = <ParsedTokenThemeRule>[
        const ParsedTokenThemeRule(
          '',
          -1,
          FontStyle.notSet,
          'F8F8F2',
          '272822',
        ),
        const ParsedTokenThemeRule('var', -1, FontStyle.notSet, 'ff0000', null),
      ];
      TokenTheme.createFromParsedTokenTheme(source, const <String>[]);
      expect(source, hasLength(2));
      expect(source.first.token, '');
    });
  });

  group(
    'TokenColorMap (upstream ColorMap semantics, port table representation)',
    () {
      test(
        'null -> 0, ids are 1-based in first-use order, getColorMap is a copy',
        () {
          final TokenColorMap map = TokenColorMap();
          expect(map.getId(null), 0);
          expect(map.getColorMap(), <String?>[null]);
          final int a = map.getId('000000');
          final int b = map.getId('FFFFFF');
          final int c = map.getId('ff0000');
          expect(a, 1);
          expect(b, 2);
          expect(c, 3);
          expect(map.getId('#000000'), a); // # optional, upper-cased
          expect(map.getId('ffffff'), b);
          expect(map.getId('Ff0000'), c);
          expect(map.getColorMap(), <String?>[
            null,
            '#000000',
            '#FFFFFF',
            '#FF0000',
          ]);
        },
      );

      test('8-digit alpha is kept; shorthand #RGB / #RGBA expands (port '
          'tolerance for RawTheme shorthand); illegal values throw', () {
        final TokenColorMap map = TokenColorMap();
        expect(map.getId('#11223380'), 1);
        expect(map.getColorMap()[1], '#11223380');
        expect(map.getId('112233ff'), 2);
        expect(map.getColorMap()[2], '#112233FF');
        expect(map.getId('#abc'), 3);
        expect(map.getColorMap()[3], '#AABBCC');
        expect(map.getId('#ABCD'), 4);
        expect(map.getColorMap()[4], '#AABBCCDD');
        expect(map.getId('#aabbcc'), 3);
        expect(map.getId('#aabbccdd'), 4);

        expect(() => map.getId('#12'), throwsA(isA<ArgumentError>()));
        expect(() => map.getId('zzzzzz'), throwsA(isA<ArgumentError>()));
        expect(() => map.getId('#1234567'), throwsA(isA<ArgumentError>()));
        expect(() => map.getId(''), throwsA(isA<ArgumentError>()));
      });

      test('seeded map keeps preexisting ids and canonicalises entries; new '
          'colours append after the last seeded id', () {
        final TokenColorMap map = TokenColorMap(<String?>[
          null,
          '#000000',
          '#ffffff',
        ]);
        expect(map.getId('000000'), 1);
        expect(map.getId('#FFFFFF'), 2);
        expect(map.getColorMap(), <String?>[null, '#000000', '#FFFFFF']);
        expect(map.getId('ff0000'), 3);
        expect(map.getColorMap(), <String?>[
          null,
          '#000000',
          '#FFFFFF',
          '#FF0000',
        ]);
      });
    },
  );

  group('TokenTheme.fromRawTheme (port bridge from MonacoTheme.tokenTheme)', () {
    test('colour ids equal the TextMate theme table for every builtin theme '
        '(the table TokenizationRegistry.setColorMap receives)', () {
      for (final MonacoTheme theme in <MonacoTheme>[
        MonacoThemes.vs,
        MonacoThemes.vsDark,
        MonacoThemes.hcBlack,
        MonacoThemes.hcLight,
      ]) {
        final List<String?> textMateTable = Theme.createFromRawTheme(
          theme.tokenTheme,
        ).getColorMap();
        final TokenTheme editorTheme = TokenTheme.fromRawTheme(
          theme.tokenTheme,
        );
        expect(
          editorTheme.getColorMap(),
          _canonicalTable(textMateTable),
          reason: 'colour table of ${theme.id}',
        );
        expect(
          editorTheme.getColorMap().length,
          textMateTable.length,
          reason: 'colour count of ${theme.id}',
        );
      }
    });

    test('vs theme: keyword / string.key.json / comment / keyword.json ids '
        'come from the theme rules (dot-prefix matching)', () {
      final RawTheme raw = MonacoThemes.vs.tokenTheme;
      final TokenTheme theme = TokenTheme.fromRawTheme(raw);
      final List<String?> table = Theme.createFromRawTheme(raw).getColorMap();

      final int keyword = theme.match(5, 'keyword.ts');
      expect(
        EncodedTokenAttributes.getForeground(keyword),
        table.indexOf('#0000FF'),
      );
      expect(EncodedTokenAttributes.getBackground(keyword), 2);
      expect(
        EncodedTokenAttributes.getTokenType(keyword),
        StandardTokenType.other,
      );
      expect(EncodedTokenAttributes.getLanguageId(keyword), 5);
      expect(EncodedTokenAttributes.getFontStyle(keyword), FontStyle.none);

      final int stringKey = theme.match(5, 'string.key.json');
      expect(
        EncodedTokenAttributes.getForeground(stringKey),
        table.indexOf('#A31515'),
      );
      expect(
        EncodedTokenAttributes.getTokenType(stringKey),
        StandardTokenType.string,
      );

      final int keywordJson = theme.match(6, 'keyword.json');
      expect(
        EncodedTokenAttributes.getForeground(keywordJson),
        table.indexOf('#0451A5'),
      );

      final int comment = theme.match(5, 'comment.line.ts');
      expect(
        EncodedTokenAttributes.getForeground(comment),
        table.indexOf('#008000'),
      );
      expect(
        EncodedTokenAttributes.getTokenType(comment),
        StandardTokenType.comment,
      );

      // `keyword.flow.scss` has its own rule (#0000FF in vs) and `keyword.flow`
      // (#AF00DB) covers the deeper `keyword.flow.ts` by inheritance.
      expect(
        EncodedTokenAttributes.getForeground(
          theme.match(5, 'keyword.flow.scss'),
        ),
        table.indexOf('#0000FF'),
      );
      expect(
        EncodedTokenAttributes.getForeground(theme.match(5, 'keyword.flow.ts')),
        table.indexOf('#AF00DB'),
      );

      // Unknown scope falls back to the theme defaults: fg id 1 (#000000),
      // bg id 2 (#FFFFFE), Other type.
      final int plain = theme.match(0, '');
      expect(EncodedTokenAttributes.getForeground(plain), 1);
      expect(EncodedTokenAttributes.getBackground(plain), 2);
      expect(table[1], '#000000');
      expect(table[2], '#FFFFFE');
      expect(
        EncodedTokenAttributes.getTokenType(plain),
        StandardTokenType.other,
      );
    });

    test('vs-dark theme: font style / foreground from its own rules; default '
        'metadata matches the theme defaults', () {
      final RawTheme raw = MonacoThemes.vsDark.tokenTheme;
      final TokenTheme theme = TokenTheme.fromRawTheme(raw);
      final List<String?> table = Theme.createFromRawTheme(raw).getColorMap();

      final int keyword = theme.match(5, 'keyword.ts');
      expect(
        EncodedTokenAttributes.getForeground(keyword),
        table.indexOf('#569CD6'),
      );
      expect(
        EncodedTokenAttributes.getForeground(theme.match(5, 'string.key.json')),
        table.indexOf('#9CDCFE'),
      );
      expect(
        EncodedTokenAttributes.getForeground(
          theme.match(5, 'string.value.json'),
        ),
        table.indexOf('#CE9178'),
      );
      expect(
        EncodedTokenAttributes.getForeground(theme.match(5, 'comment.line.ts')),
        table.indexOf('#608B4E'),
      );

      // `metatag.php` is a fontStyle-only rule (bold): the trie inherits the
      // foreground of its `metatag` prefix rule and the default background.
      final int metatagPhp = theme.match(5, 'metatag.php');
      expect(EncodedTokenAttributes.getFontStyle(metatagPhp), FontStyle.bold);
      expect(
        EncodedTokenAttributes.getForeground(metatagPhp),
        table.indexOf('#DD6A6F'),
      );
      expect(EncodedTokenAttributes.getBackground(metatagPhp), 2);

      final int plain = theme.match(5, 'identifier.ts');
      expect(EncodedTokenAttributes.getForeground(plain), 1);
      expect(table[1], '#D4D4D4');
      expect(table[2], '#1E1E1E');
    });

    test('fromRawTheme is memoized per RawTheme identity', () {
      final RawTheme raw = MonacoThemes.vsDark.tokenTheme;
      expect(TokenTheme.fromRawTheme(raw), same(TokenTheme.fromRawTheme(raw)));
      // A distinct map with the same content is keyed by identity, not value;
      // it still produces an equivalent theme.
      final TokenTheme copy = TokenTheme.fromRawTheme(
        Map<String, Object?>.of(raw),
      );
      expect(copy.getColorMap(), TokenTheme.fromRawTheme(raw).getColorMap());
      expect(identical(copy, TokenTheme.fromRawTheme(raw)), isFalse);
    });

    test('a custom RawTheme with shorthand colours and a fontStyle rule keeps '
        'the TextMate colour-table ids and uses the editor rule trie', () {
      final RawTheme raw = <String, Object?>{
        'name': 'custom',
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{
              'foreground': '#112233',
              'background': '#445566',
            },
          },
          <String, Object?>{
            'scope': 'keyword',
            'settings': <String, Object?>{
              'foreground': '#FF0000',
              'fontStyle': 'bold',
            },
          },
          <String, Object?>{
            'scope': 'string',
            'settings': <String, Object?>{'foreground': '#0f0'},
          },
        ],
      };
      final TokenTheme theme = TokenTheme.fromRawTheme(raw);
      final List<String?> table = Theme.createFromRawTheme(raw).getColorMap();
      // Seeded ids keep the TextMate indices; entries are canonicalised the
      // same way `TokenColorMap.getId` canonicalises rule colours (the
      // shorthand `#0f0` the TextMate table holds becomes `#00FF00`).
      expect(theme.getColorMap().length, table.length);
      expect(table.contains('#0F0'), isTrue);
      expect(theme.getColorMap()[table.indexOf('#0F0')], '#00FF00');

      final int keyword = theme.match(3, 'keyword.ts');
      expect(
        EncodedTokenAttributes.getForeground(keyword),
        table.indexOf('#FF0000'),
      );
      expect(EncodedTokenAttributes.getFontStyle(keyword), FontStyle.bold);
      // Defaults from the raw theme: fg #112233 / bg #445566 at ids 1 / 2.
      expect(theme.getColorMap()[1], '#112233');
      expect(theme.getColorMap()[2], '#445566');

      // `string.x` matches the string rule; the foreground uses the *same id*
      // the TextMate table assigned to `#0f0`, which the canonical table
      // expands to `#00FF00`.
      final int string = theme.match(3, 'string.x');
      expect(
        EncodedTokenAttributes.getForeground(string),
        table.indexOf('#0F0'),
      );
      expect(
        EncodedTokenAttributes.getTokenType(string),
        StandardTokenType.string,
      );
    });
  });
}
