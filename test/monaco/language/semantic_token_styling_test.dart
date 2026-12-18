// Upstream-derived tests for semantic-token styling: legend/modifier bit-mask
// resolution, selector scoring, metadata packing and the `toMultilineTokens2`
// validation rules.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/services/semanticTokensProviderStyling.ts` —
//    `getMetadata`, `NO_STYLING`, `warnOverlappingSemanticTokens`,
//    `warnInvalidLengthSemanticTokens`;
//  * `src/vs/editor/test/common/services/semanticTokensProviderStyling.test.ts`
//    (issues #134973 / #148651) — invalid and negative token data are dropped
//    instead of producing a broken token line;
//  * `src/vs/platform/theme/common/tokenClassificationRegistry.ts` —
//    `parseClassifierString` and `parseTokenSelector`'s score;
//  * `src/vs/workbench/services/themes/common/colorThemeData.ts` — `getTokenStyle`'s
//    per-property "highest score wins, later rule breaks ties" resolution and the
//    token-style defaults that probe TextMate scopes (`resolveScopes`).
//
// Dart target: `lib/src/monaco/language/semantic_token_styling.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['namespace', 'type', 'class', 'keyword', 'variable'],
  tokenModifiers: <String>['declaration', 'static', 'readonly'],
);

/// 1:1: `parseClassifierString` splits from the right, so modifiers and the
/// language segment may not contain `.`/`:`.
void main() {
  group('parseClassifierString (tokenClassificationRegistry.ts:496)', () {
    test('type only', () {
      final ({String type, List<String> modifiers, String? language}) parsed =
          parseSemanticTokenSelector('class');
      expect(parsed.type, 'class');
      expect(parsed.modifiers, isEmpty);
      expect(parsed.language, isNull);
    });

    test('type + modifiers, collected right-to-left', () {
      final ({String type, List<String> modifiers, String? language}) parsed =
          parseSemanticTokenSelector('variable.readonly.static');
      expect(parsed.type, 'variable');
      // Collected from the right: 'static' then 'readonly'.
      expect(parsed.modifiers, <String>['static', 'readonly']);
      expect(parsed.language, isNull);
    });

    test('language suffix between type/modifiers and the end', () {
      final ({String type, List<String> modifiers, String? language}) parsed =
          parseSemanticTokenSelector('class.declaration:typescript');
      expect(parsed.type, 'class');
      expect(parsed.modifiers, <String>['declaration']);
      expect(parsed.language, 'typescript');
    });

    test('the default language is kept when no suffix is present', () {
      expect(
        parseSemanticTokenSelector('class', defaultLanguage: 'dart').language,
        'dart',
      );
      expect(
        parseSemanticTokenSelector('class.declaration', defaultLanguage: 'dart')
            .language,
        'dart',
      );
    });
  });

  group('parseTokenSelector match score (tokenClassificationRegistry.ts:369)', () {
    int score(String selector, String type, List<String> modifiers, String language) =>
        SemanticTokenSelector.parse(selector)
            .match(type, modifiers, language);

    test('a bare type scores 100 - hierarchy level', () {
      expect(score('class', 'class', const <String>[], 'dart'), 100);
      // `member`'s super type is `method`, so `member` scores lower for it.
      expect(score('method', 'member', const <String>[], 'dart'), 99);
    });

    test('a modifier scores +100 each and must be present', () {
      expect(score('variable.readonly', 'variable', <String>['readonly'], 'dart'), 200);
      expect(score('variable.readonly', 'variable', const <String>[], 'dart'), -1);
      expect(
        score(
          'variable.readonly.static',
          'variable',
          <String>['readonly', 'static'],
          'dart',
        ),
        300,
      );
    });

    test('a language selector scores +10 and must match', () {
      expect(score('class:typescript', 'class', const <String>[], 'typescript'), 110);
      expect(score('class:typescript', 'class', const <String>[], 'dart'), -1);
    });

    test('the wildcard type matches any type but scores 0', () {
      expect(score('*', 'anything', const <String>[], 'dart'), 0);
      expect(score('*.readonly', 'anything', <String>['readonly'], 'dart'), 100);
    });

    test('an unknown type does not match a concrete selector', () {
      expect(score('class', 'notARealType', const <String>[], 'dart'), -1);
    });

    test('an empty selector never matches', () {
      expect(score('', 'class', const <String>[], 'dart'), -1);
    });
  });

  group('getTokenStyle (colorThemeData.ts:173-251)', () {
    test('the most specific rule wins per property', () {
      final SemanticTokenStyle style = resolveSemanticTokenStyle(
        tokenType: 'variable',
        tokenModifiers: <String>['readonly'],
        language: 'dart',
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('variable', 0xFF0000FF),
          SemanticTokenStyleRule.fromColorEntry('variable.readonly', 0xFF00FF00),
        ],
      );
      // `variable.readonly` scores 200, `variable` scores 100.
      expect(style.foreground, 0xFF00FF00);
    });

    test('properties are resolved independently', () {
      final SemanticTokenStyle style = resolveSemanticTokenStyle(
        tokenType: 'variable',
        tokenModifiers: const <String>[],
        language: 'dart',
        rules: <SemanticTokenStyleRule>[
          const SemanticTokenStyleRule(
            selector: SemanticTokenSelector(
              type: 'variable',
              modifiers: <String>[],
              id: 'variable',
            ),
            style: SemanticTokenStyle(
              foreground: 0xFF112233,
              italic: true,
            ),
          ),
          const SemanticTokenStyleRule(
            selector: SemanticTokenSelector(
              type: 'class',
              modifiers: <String>[],
              id: 'class',
            ),
            style: SemanticTokenStyle(bold: true),
          ),
        ],
      );
      expect(style.foreground, 0xFF112233);
      expect(style.italic, isTrue);
      // The `class` rule does not match, so `bold` stays undefined.
      expect(style.bold, isNull);
    });

    test('a later rule with the same score breaks the tie', () {
      final SemanticTokenStyle style = resolveSemanticTokenStyle(
        tokenType: 'class',
        tokenModifiers: const <String>[],
        language: 'dart',
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF111111),
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF222222),
        ],
      );
      expect(style.foreground, 0xFF222222);
    });

    test('no matching rule yields an empty style', () {
      final SemanticTokenStyle style = resolveSemanticTokenStyle(
        tokenType: 'namespace',
        tokenModifiers: const <String>[],
        language: 'dart',
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF111111),
        ],
      );
      expect(style.isEmpty, isTrue);
    });

    test('unset properties fall back to the TextMate scope probe', () {
      final SemanticTokenStyle probed = resolveSemanticTokenStyle(
        tokenType: 'class',
        tokenModifiers: const <String>['defaultLibrary'],
        language: 'dart',
        scopeResolver: (List<String> scopes) => scopes.contains('support.class')
            ? const SemanticTokenStyle(foreground: 0xFF00AAFF)
            : null,
      );
      expect(probed.foreground, 0xFF00AAFF);
    });

    test('a resolved property is not overwritten by the default probe', () {
      final SemanticTokenStyle style = resolveSemanticTokenStyle(
        tokenType: 'class',
        tokenModifiers: const <String>['defaultLibrary'],
        language: 'dart',
        rules: <SemanticTokenStyleRule>[
          const SemanticTokenStyleRule(
            selector: SemanticTokenSelector(
              type: 'class',
              modifiers: <String>['defaultLibrary'],
              id: 'class.defaultLibrary',
            ),
            style: SemanticTokenStyle(foreground: 0xFF123456),
          ),
        ],
        scopeResolver: (List<String> scopes) =>
            const SemanticTokenStyle(foreground: 0xFF00AAFF),
      );
      expect(style.foreground, 0xFF123456);
    });
  });

  group('SemanticTokensProviderStyling.getMetadata', () {
    test('resolves the legend indices and the modifier bit mask', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('variable.readonly', 0xFF00FF00),
          SemanticTokenStyleRule.fromColorEntry('variable', 0xFF0000FF),
        ],
      );
      // tokenType 4 == 'variable'; modifiers 0x05 == declaration | readonly.
      final int metadata = styling.getMetadata(4, 0x05, 'dart');
      expect(metadata & SemanticTokenMetadata.useForeground != 0, isTrue);
      expect(metadata, isNot(SemanticTokenMetadata.noStyling));
      // `variable.readonly` matched, so it used the greener rule.
      expect(styling.getStyle(4, 0x05, 'dart').foreground, 0xFF00FF00);
    });

    test('an unknown token type index resolves to NO_STYLING', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('*', 0xFFFFFFFF),
        ],
      );
      expect(styling.getMetadata(99, 0, 'dart'), SemanticTokenMetadata.noStyling);
      expect(styling.getMetadata(-1, 0, 'dart'), SemanticTokenMetadata.noStyling);
    });

    test('modifier bits beyond the legend are ignored', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('variable.readonly', 0xFF00FF00),
        ],
      );
      // Bit 8 is outside the 3-entry legend and must not be read as `readonly`.
      expect(styling.getMetadata(4, 0x08, 'dart'), SemanticTokenMetadata.noStyling);
      expect(styling.getMetadata(4, 0x04, 'dart'), isNot(SemanticTokenMetadata.noStyling));
    });

    test('an empty style packs to NO_STYLING and is cached', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
      );
      expect(styling.getMetadata(3, 0, 'dart'), SemanticTokenMetadata.noStyling);
      expect(styling.cacheSize, 1);
      expect(styling.getMetadata(3, 0, 'dart'), SemanticTokenMetadata.noStyling);
      // A cache hit does not add an entry.
      expect(styling.cacheSize, 1);
    });

    test('the cache is keyed by type/modifier set/language', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('class:typescript', 0xFF111111),
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF222222),
        ],
      );
      expect(styling.getMetadata(2, 0, 'typescript'), isNot(SemanticTokenMetadata.noStyling));
      expect(styling.getMetadata(2, 0, 'dart'), isNot(SemanticTokenMetadata.noStyling));
      expect(styling.getStyle(2, 0, 'typescript').foreground, 0xFF111111);
      expect(styling.getStyle(2, 0, 'dart').foreground, 0xFF222222);
      styling.clearCache();
      expect(styling.cacheSize, 0);
    });

    test('the packed metadata carries the SEMANTIC_USE_* bits', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          const SemanticTokenStyleRule(
            selector: SemanticTokenSelector(
              type: 'class',
              modifiers: <String>[],
              id: 'class',
            ),
            style: SemanticTokenStyle(italic: true, bold: false),
          ),
        ],
      );
      final int metadata = styling.getMetadata(2, 0, 'dart');
      expect(metadata & SemanticTokenMetadata.useItalic != 0, isTrue);
      expect(metadata & SemanticTokenMetadata.useBold != 0, isTrue);
      // italic -> the FontStyle bit at FONT_STYLE_OFFSET.
      expect(
        (metadata >> SemanticTokenMetadata.fontStyleOffset) & 1,
        1,
      );
      // bold: false clears the bit.
      expect(
        (metadata >> SemanticTokenMetadata.fontStyleOffset) & 2,
        0,
      );
    });
  });

  group('toMultilineTokens2 validation (semanticTokensProviderStyling.test.ts)',
      () {
    test('accumulates line/character and drops invalid-length tokens', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('*', 0xFF00FF00),
        ],
      );
      final SemanticTokenDiagnostics diagnostics = SemanticTokenDiagnostics();
      // Upstream issue #134973: a negative length (4294967292 as uint32) must be
      // dropped, and its delta still advances the cursor for the next token.
      final List<SemanticTokenLine> lines = toSemanticTokenLines(
        const SemanticTokens(
          data: <SemanticToken>[],
          rawData: <int>[
            // line 1, [0,3) -> class
            0, 0, 3, 2, 0,
            // still line 1, [4,6)
            0, 4, 2, 2, 0,
            // still line 1, [6,9)
            0, 2, 3, 3, 0,
            // still line 1, [9,5): negative length, dropped
            0, 3, 4294967292, 4, 0,
            // still line 1, [10,11)
            0, 1, 1, 0, 0,
          ],
        ),
        styling,
        'dart',
        diagnostics: diagnostics,
      );
      // The whole data belongs to one line (`lastLineNumber` starts at 1).
      expect(lines, hasLength(1));
      final SemanticTokenLine line = lines.single;
      expect(line.lineNumber, 1);
      expect(line.spans, hasLength(4));
      expect(line.spans[0].startCharacter, 0);
      expect(line.spans[0].endCharacter, 3);
      expect(line.spans[1].startCharacter, 4);
      expect(line.spans[1].endCharacter, 6);
      expect(line.spans[2].startCharacter, 6);
      expect(line.spans[2].endCharacter, 9);
      expect(line.spans[3].startCharacter, 10);
      expect(line.spans[3].endCharacter, 11);
      expect(diagnostics.warnings, hasLength(1));
      expect(diagnostics.warnings.single, contains('invalid length'));
      expect(diagnostics.warnings.single, contains('lineNumber 1'));
      // Upstream reports `startCharacter + 1` (a 1-based column).
      expect(diagnostics.warnings.single, contains('column 10'));
    });

    test('a token overlapping the previous one is dropped and warned once', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('*', 0xFF00FF00),
        ],
      );
      final SemanticTokenDiagnostics diagnostics = SemanticTokenDiagnostics();
      final List<SemanticTokenLine> lines = toSemanticTokenLines(
        const SemanticTokens(
          data: <SemanticToken>[],
          rawData: <int>[
            1, 0, 5, 2, 0,
            0, 2, 2, 2, 0, // starts at 2 while the previous ends at 5
            0, 1, 2, 2, 0, // also overlapping
          ],
        ),
        styling,
        'dart',
        diagnostics: diagnostics,
      );
      expect(lines.single.spans, hasLength(1));
      expect(lines.single.spans.single.endCharacter, 5);
      // One-shot: the second overlap is not logged again.
      expect(diagnostics.warnings, hasLength(1));
      expect(diagnostics.warnings.single, contains('Overlapping'));
    });

    test('tokens with no styling are dropped entirely', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
        ],
      );
      final List<SemanticTokenLine> lines = toSemanticTokenLines(
        const SemanticTokens(
          data: <SemanticToken>[],
          rawData: <int>[
            1, 0, 3, 2, 0, // class -> styled
            0, 4, 3, 0, 0, // namespace -> no rule
          ],
        ),
        styling,
        'dart',
      );
      expect(lines.single.spans, hasLength(1));
      expect(lines.single.spans.single.startCharacter, 0);
    });

    test('a decoded-only result is re-encoded before styling', () {
      final SemanticTokenStyling styling = SemanticTokenStyling(
        legend: _legend,
        rules: <SemanticTokenStyleRule>[
          SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
        ],
      );
      final List<SemanticTokenLine> lines = toSemanticTokenLines(
        const SemanticTokens(
          data: <SemanticToken>[
            SemanticToken(line: 0, character: 0, length: 2, tokenType: 'class'),
            SemanticToken(line: 1, character: 3, length: 4, tokenType: 'class'),
          ],
        ),
        styling,
        'dart',
      );
      expect(lines, hasLength(2));
      expect(lines[0].lineNumber, 1);
      expect(lines[0].spans.single.startCharacter, 0);
      expect(lines[1].lineNumber, 2);
      expect(lines[1].spans.single.startCharacter, 3);
      expect(lines[1].spans.single.endCharacter, 7);
    });
  });

  // Upstream: `MetadataConsts` in `encodedTokenAttributes.ts` — the four
  // `FontStyle` masks sit inside `FONT_STYLE_MASK` at `FONT_STYLE_OFFSET`
  // (bits 11-14), and `TokenMetadata.getFontStyle` shifts them back to the
  // `FontStyle` 1/2/4/8 values.
  group('font-style bit masks (encodedTokenAttributes.ts MetadataConsts)', () {
    test('the four masks sit at FONT_STYLE_OFFSET and compose FONT_STYLE_MASK', () {
      // Upstream literals: ITALIC_MASK 0b...1000_0000_0000 (0x800),
      // BOLD_MASK 0x1000, UNDERLINE_MASK 0x2000, STRIKETHROUGH_MASK 0x4000,
      // FONT_STYLE_MASK 0b0111_1000_0000_0000 (0x7800).
      expect(SemanticTokenMetadata.italicMask, 0x800);
      expect(SemanticTokenMetadata.boldMask, 0x1000);
      expect(SemanticTokenMetadata.underlineMask, 0x2000);
      expect(SemanticTokenMetadata.strikethroughMask, 0x4000);
      expect(SemanticTokenMetadata.fontStyleMask, 0x7800);
      expect(
        SemanticTokenMetadata.italicMask |
            SemanticTokenMetadata.boldMask |
            SemanticTokenMetadata.underlineMask |
            SemanticTokenMetadata.strikethroughMask,
        SemanticTokenMetadata.fontStyleMask,
      );
    });

    test('encode puts each FontStyle bit under its mask', () {
      final int italic = SemanticTokenMetadata.encode(
        const SemanticTokenStyle(italic: true),
      );
      expect(
        italic & SemanticTokenMetadata.italicMask,
        SemanticTokenMetadata.italicMask,
      );
      expect(italic & SemanticTokenMetadata.boldMask, 0);
      expect(italic & SemanticTokenMetadata.useItalic, isNot(0));
      // `TokenMetadata.getFontStyle` would return FontStyle.italic.
      expect(
        (italic & SemanticTokenMetadata.fontStyleMask) >>
            SemanticTokenMetadata.fontStyleOffset,
        1,
      );

      final int bold = SemanticTokenMetadata.encode(
        const SemanticTokenStyle(bold: true),
      );
      expect(
        bold & SemanticTokenMetadata.boldMask,
        SemanticTokenMetadata.boldMask,
      );
      expect(
        (bold & SemanticTokenMetadata.fontStyleMask) >>
            SemanticTokenMetadata.fontStyleOffset,
        2,
      );

      final int underlineAndStrikethrough = SemanticTokenMetadata.encode(
        const SemanticTokenStyle(underline: true, strikethrough: true),
      );
      expect(
        underlineAndStrikethrough & SemanticTokenMetadata.underlineMask,
        SemanticTokenMetadata.underlineMask,
      );
      expect(
        underlineAndStrikethrough & SemanticTokenMetadata.strikethroughMask,
        SemanticTokenMetadata.strikethroughMask,
      );
      expect(
        (underlineAndStrikethrough & SemanticTokenMetadata.fontStyleMask) >>
            SemanticTokenMetadata.fontStyleOffset,
        4 | 8,
      );
    });

    test('an explicit false sets the use bit but leaves the mask clear', () {
      final int metadata = SemanticTokenMetadata.encode(
        const SemanticTokenStyle(italic: false),
      );
      expect(metadata & SemanticTokenMetadata.italicMask, 0);
      expect(
        metadata & SemanticTokenMetadata.useItalic,
        SemanticTokenMetadata.useItalic,
      );
    });
  });
}
