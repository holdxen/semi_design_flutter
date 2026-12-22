// Token CSS generated from the effective token colour map (MON-F-59 residual
// "token CSS").
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `editor/standalone/browser/standaloneThemeService.ts:404-405`
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `ruleCollector.addRule(generateTokensCSSForColorMap(colorMap));`
//     inside `_updateThemeOrColorMap` (`:382-416`), which runs on construction,
//     on every `setTheme` and on every `setColorMapOverride`
//     (`:337-340`); the rules end up in the injected `<style>` elements
//     (`_updateCSS`, `:418-421`).
//   * `editor/common/languages/supports/tokenization.ts:414-428`
//       `generateTokensCSSForColorMap(colorMap: readonly Color[])`:
//       `rules[i] = `.mtk${i} { color: ${color}; }`` for `i = 1..len-1`
//       (index 0 is never written, so joining starts with an empty line), then
//       the five font-style rules `.mtki`, `.mtkb`, `.mtku`, `.mtks`,
//       `.mtks.mtku`.
//   * `base/common/color.ts:550-555` (`Color.toString`), `:614-616`
//     (`formatRGBA`), `:646-652` (`formatHexA`), `:656-663` (`format`),
//     `:36-41` + `:10-14` (`RGBA` alpha rounded to 3 decimals): opaque colours
//     render lowercase `#rrggbb`; translucent ones render
//     `rgba(r, g, b, a)` with `+(a).toFixed(2)`.
//   * `editor/common/encodedTokenAttributes.ts:125-144`
//     `TokenMetadata.getClassNameFromMetadata`: `mtk<foreground>` plus
//     `mtki`/`mtkb`/`mtku`/`mtks`; the CSS selectors above are exactly the
//     classes that method emits.
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386`:
//     `monaco.languages.setColorMap` parses each entry with `Color.fromHex`.
//
// Oracle: the expected strings in this file were cross-checked against the
// upstream JS implementation (`monaco-editor-core` 0.57.0 `tokenization.js` +
// `standalone/common/themes.js`) in Node: the generated CSS for vs, vs-dark,
// hc-black and hc-light matched byte-for-byte, as did the mixed-colour and
// invalid-input tables below.

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/language/tokenization/encoded_line_tokens.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart';
import 'package:semi_design_flutter/src/monaco/theme/monaco_theme_service.dart';

/// The five rules `generateTokensCSSForColorMap` always appends
/// (`tokenization.ts:419-423`), in order.
const List<String> _fontStyleRules = <String>[
  '.mtki { font-style: italic; }',
  '.mtkb { font-weight: bold; }',
  '.mtku { text-decoration: underline; text-underline-position: under; }',
  '.mtks { text-decoration: line-through; }',
  '.mtks.mtku { text-decoration: underline line-through; text-underline-position: under; }',
];

const List<MonacoTheme> _builtins = <MonacoTheme>[
  MonacoThemes.vs,
  MonacoThemes.vsDark,
  MonacoThemes.hcBlack,
  MonacoThemes.hcLight,
];

/// What upstream produces for an opaque table: every slot `i >= 1` is one
/// `.mtk<i> { color: #rrggbb; }` (lowercase, `Color.Format.CSS.formatHex`),
/// preceded by the empty index-0 line and followed by the font-style rules.
String _expectedOpaqueCss(List<String?> colorMap) {
  final List<String> rules = <String>[''];
  for (int i = 1; i < colorMap.length; i++) {
    final String? color = colorMap[i];
    expect(color, isNotNull, reason: 'built-in tables have no null slot at $i');
    rules.add('.mtk$i { color: ${color!.toLowerCase()}; }');
  }
  rules.addAll(_fontStyleRules);
  return rules.join('\n');
}

/// Same theme shape as the existing colour-map override tests: differs from
/// every built-in table so a restored map can be told apart from vs/vs-dark.
const Map<String, Object?> _customTokenTheme = <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#123456',
        'background': '#010203',
      },
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#abcdef'},
    },
  ],
};

/// A redefinition of the active custom theme with different colours.
const Map<String, Object?> _redefinedTokenTheme = <String, Object?>{
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#654321',
        'background': '#020304',
      },
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#fedcba'},
    },
  ],
};

void main() {
  setUp(() {
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });
  tearDown(() {
    MonacoThemeService.resetForTesting();
    MonacoThemes.resetForTesting();
  });

  test('generateTokensCSSForColorMap matches the upstream CSS byte-for-byte for '
      'opaque, translucent, transparent and shorthand colours', () {
    final List<String?> colorMap = <String?>[
      null,
      '#569CD6', // opaque -> lowercase #rrggbb
      '#ABCDEF',
      '#11223380', // alpha 0x80 -> 0.5 after round(…,3) + toFixed(2) + unary +
      '#112233FE', // alpha 0xfe -> rgba(…, 1), still not opaque
      '#11223300', // fully transparent: emitted, not skipped
      '#abc', // Color.fromHex shorthand -> #aabbcc
      '#123456', // opaque #RRGGBBAA drops its alpha at parse time
      '#1234', // shorthand alpha -> rgba(…, 0.27)
    ];
    const String expected =
        '\n'
        '.mtk1 { color: #569cd6; }\n'
        '.mtk2 { color: #abcdef; }\n'
        '.mtk3 { color: rgba(17, 34, 51, 0.5); }\n'
        '.mtk4 { color: rgba(17, 34, 51, 1); }\n'
        '.mtk5 { color: rgba(17, 34, 51, 0); }\n'
        '.mtk6 { color: #aabbcc; }\n'
        '.mtk7 { color: #123456; }\n'
        '.mtk8 { color: rgba(17, 34, 51, 0.27); }\n'
        '.mtki { font-style: italic; }\n'
        '.mtkb { font-weight: bold; }\n'
        '.mtku { text-decoration: underline; text-underline-position: under; }\n'
        '.mtks { text-decoration: line-through; }\n'
        '.mtks.mtku { text-decoration: underline line-through; text-underline-position: under; }';

    expect(MonacoThemeService.generateTokensCSSForColorMap(colorMap), expected);
    // The first line is the empty `rules[0]` slot: no `.mtk0` rule is emitted.
    expect(expected.startsWith('\n.mtk1 '), isTrue);
    expect(expected, isNot(contains('.mtk0')));
  });

  test(
    'generateTokensCSSForColorMap applies the Color.fromHex fallbacks before '
    'formatting (invalid -> #ff0000, invalid digits -> 0)',
    () {
      final String css = MonacoThemeService.generateTokensCSSForColorMap(
        <String?>[
          null,
          'red', // wrong shape -> Color.red
          '#gggggg', // supported shape, invalid digits read as 0
          '#1234', // shorthand with alpha
          '#123456ff', // opaque alpha pair dropped
          '', // empty -> Color.red
          ' #112233', // length 8 with leading space -> Color.red
          '#abcd', // shorthand with alpha -> 0.87
        ],
      );
      expect(
        css,
        '\n'
        '.mtk1 { color: #ff0000; }\n'
        '.mtk2 { color: #000000; }\n'
        '.mtk3 { color: rgba(17, 34, 51, 0.27); }\n'
        '.mtk4 { color: #123456; }\n'
        '.mtk5 { color: #ff0000; }\n'
        '.mtk6 { color: #ff0000; }\n'
        '.mtk7 { color: rgba(170, 187, 204, 0.87); }\n'
        '${_fontStyleRules.join('\n')}',
      );
    },
  );

  test(
    'an empty or single-slot table emits only the five font-style rules and no '
    'leading newline',
    () {
      final String expected = _fontStyleRules.join('\n');
      expect(
        MonacoThemeService.generateTokensCSSForColorMap(<String?>[]),
        expected,
      );
      expect(
        MonacoThemeService.generateTokensCSSForColorMap(<String?>[null]),
        expected,
      );
      expect(
        MonacoThemeService.generateTokensCSSForColorMap(<String?>[null, null]),
        expected,
      );

      // `setColorMap([])` installs a `[null]` override (upstream truthiness),
      // so the effective CSS is still just the font-style rules.
      MonacoThemeService.setColorMap(<String?>[]);
      expect(MonacoThemeService.tokensCss, expected);
      expect(MonacoThemeService.colorMapFor(MonacoThemes.vs), <String?>[null]);
    },
  );

  test(
    'each built-in theme uses its own table: one .mtkN rule per colour id, in '
    'order, followed by the font-style rules',
    () {
      for (final MonacoTheme theme in _builtins) {
        final List<String?> map = MonacoThemeService.themeColorMapFor(theme);
        expect(MonacoThemeService.colorMapFor(theme), map, reason: theme.id);
        final String css = MonacoThemeService.tokensCssFor(theme);
        expect(css, _expectedOpaqueCss(map), reason: theme.id);
        expect(
          css,
          MonacoThemeService.generateTokensCSSForColorMap(map),
          reason: theme.id,
        );

        final List<RegExpMatch> rules = RegExp(
          r'^\.mtk(\d+) \{ color: (#[0-9a-f]{6}); \}$',
          multiLine: true,
        ).allMatches(css).toList();
        expect(rules.length, map.length - 1, reason: theme.id);
        expect(
          rules.map((RegExpMatch m) => int.parse(m.group(1)!)).toList(),
          <int>[for (int i = 1; i < map.length; i++) i],
          reason: theme.id,
        );
        expect(css, isNot(contains('.mtk0')), reason: theme.id);
        expect(css, startsWith('\n.mtk1 { color: #'), reason: theme.id);
        expect(css, endsWith(_fontStyleRules.join('\n')), reason: theme.id);
      }

      // The table really is per-theme, not one shared table.
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.vs),
        isNot(MonacoThemeService.tokensCssFor(MonacoThemes.vsDark)),
      );
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.vs),
        contains('.mtk1 { color: #000000; }'),
      );
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.vsDark),
        contains('.mtk8 { color: #569cd6; }'),
      );
      // No override: `tokensCss` is the current (default vs) theme's CSS.
      expect(MonacoThemes.currentTheme, MonacoThemes.vs);
      expect(
        MonacoThemeService.tokensCss,
        MonacoThemeService.tokensCssFor(MonacoThemes.vs),
      );
    },
  );

  test(
    'override CSS uses the override colours for the effective table; a theme '
    'switch under override keeps it, and clear restores the new theme table',
    () {
      final String vsCss = MonacoThemeService.tokensCss;
      expect(
        vsCss,
        _expectedOpaqueCss(
          MonacoThemeService.themeColorMapFor(MonacoThemes.vs),
        ),
      );
      final String vsDarkCss = _expectedOpaqueCss(
        MonacoThemeService.themeColorMapFor(MonacoThemes.vsDark),
      );
      expect(vsDarkCss, isNot(vsCss));
      expect(vsDarkCss, contains('.mtk2 { color: #1e1e1e; }'));

      // `monaco.languages.setColorMap([null, '#112233', '#ABCDEF'])`.
      MonacoThemeService.setColorMap(<String?>[null, '#112233', '#ABCDEF']);
      final String overrideCss =
          '\n.mtk1 { color: #112233; }\n.mtk2 { color: #abcdef; }\n'
          '${_fontStyleRules.join('\n')}';
      expect(MonacoThemeService.tokensCss, overrideCss);
      // `_updateThemeOrColorMap`: `_colorMapOverride || theme.getColorMap()` —
      // the override table is used whatever theme is asked for.
      expect(MonacoThemeService.tokensCssFor(MonacoThemes.vsDark), overrideCss);
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.hcBlack),
        overrideCss,
      );
      expect(MonacoThemeService.colorMapFor(MonacoThemes.vsDark), <String?>[
        null,
        '#112233',
        '#ABCDEF',
      ]);
      expect(
        MonacoThemeService.generateTokensCSSForColorMap(
          MonacoThemeService.colorMapFor(MonacoThemes.vsDark),
        ),
        overrideCss,
      );
      expect(overrideCss, isNot(contains('#569cd6')));
      expect(overrideCss, isNot(contains('color: #000000')));

      // A theme switch while the override is active keeps the override CSS and
      // the registry table (the theme's CLI still changes).
      MonacoThemes.setTheme('vs-dark');
      expect(MonacoThemes.currentTheme, MonacoThemes.vsDark);
      expect(MonacoThemeService.tokensCss, overrideCss);
      expect(
        MonacoThemeService.colorMapFor(MonacoThemes.currentTheme),
        <String?>[null, '#112233', '#ABCDEF'],
      );
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.currentTheme),
        overrideCss,
      );

      // Clearing restores the *currently active* theme table, not vs.
      MonacoThemeService.setColorMap(null);
      expect(MonacoThemeService.tokensCss, vsDarkCss);
      expect(
        MonacoThemeService.tokensCssFor(MonacoThemes.currentTheme),
        vsDarkCss,
      );
      expect(vsDarkCss, isNot(vsCss));
      expect(MonacoThemeService.tokensCss, isNot(contains('#112233')));
    },
  );

  test('a null slot after index 0 emits no rule (port tolerance); setColorMapOverride '
      'stores its table verbatim; a transparent colour is still emitted', () {
    // `setColorMap` keeps null entries from index 1 as "no colour" slots.
    MonacoThemeService.setColorMap(<String?>[null, '#112233', null, '#445566']);
    final String css = MonacoThemeService.tokensCss;
    // The skipped slot is a hole between the emitted rules, like upstream's
    // `rules[i] = ...` array hole: an empty line, no `.mtk2` rule.
    expect(
      css,
      '\n.mtk1 { color: #112233; }\n\n.mtk3 { color: #445566; }\n'
      '${_fontStyleRules.join('\n')}',
    );
    expect(css, isNot(contains('.mtk2')));
    expect(css, isNot(contains('null')));

    // Lower-level service setter: verbatim table, index 0 still the sentinel.
    MonacoThemeService.setColorMapOverride(<String?>[null, null, '#ABCDEF']);
    expect(
      MonacoThemeService.tokensCss,
      '\n\n.mtk2 { color: #abcdef; }\n${_fontStyleRules.join('\n')}',
    );
    expect(MonacoThemeService.tokensCss, isNot(contains('.mtk1')));

    // Fully transparent: upstream formats it as rgba(..., 0), it is not skipped.
    MonacoThemeService.setColorMap(<String?>[null, '#11223300']);
    expect(
      MonacoThemeService.tokensCss,
      '\n.mtk1 { color: rgba(17, 34, 51, 0); }\n${_fontStyleRules.join('\n')}',
    );
    expect(
      MonacoThemeService.tokensCss,
      contains('.mtk1 { color: rgba(17, 34, 51, 0); }'),
    );
  });

  test(
    'the active custom theme table is the CSS source; defineTheme under an '
    'override keeps the override, and clear restores the redefined table',
    () {
      MonacoThemes.defineTheme(
        id: 'wave139-tokens-css',
        base: 'vs',
        tokenTheme: _customTokenTheme,
        inherit: false,
      );
      MonacoThemes.setTheme('wave139-tokens-css');
      expect(MonacoThemes.currentTheme.id, 'wave139-tokens-css');

      final String customCss = MonacoThemeService.tokensCss;
      expect(
        customCss,
        _expectedOpaqueCss(
          MonacoThemeService.themeColorMapFor(MonacoThemes.currentTheme),
        ),
      );
      expect(customCss, contains('.mtk1 { color: #123456; }'));
      expect(customCss, contains('.mtk2 { color: #010203; }'));
      expect(customCss, contains('color: #abcdef;'));

      MonacoThemeService.setColorMap(<String?>[null, '#112233', '#445566']);
      final String overrideCss =
          '\n.mtk1 { color: #112233; }\n.mtk2 { color: #445566; }\n'
          '${_fontStyleRules.join('\n')}';
      expect(MonacoThemeService.tokensCss, overrideCss);

      // `defineTheme` on the active theme calls `setTheme` again
      // (`standaloneThemeService.ts:330-334`); `_updateThemeOrColorMap` still
      // prefers the override.
      MonacoThemes.defineTheme(
        id: 'wave139-tokens-css',
        base: 'vs',
        tokenTheme: _redefinedTokenTheme,
        inherit: false,
      );
      expect(MonacoThemeService.tokensCss, overrideCss);

      MonacoThemeService.setColorMap(null);
      final String redefinedCss = MonacoThemeService.tokensCss;
      expect(
        redefinedCss,
        _expectedOpaqueCss(
          MonacoThemeService.themeColorMapFor(MonacoThemes.currentTheme),
        ),
      );
      expect(redefinedCss, contains('.mtk1 { color: #654321; }'));
      expect(redefinedCss, contains('.mtk2 { color: #020304; }'));
      expect(redefinedCss, contains('color: #fedcba;'));
      expect(redefinedCss, isNot(customCss));
    },
  );

  test('tokensCssListenable mirrors tokensCss and recomputes on override and theme '
      'changes; it notifies only when the CSS text changes', () {
    final ValueListenable<String> css = MonacoThemeService.tokensCssListenable;
    expect(identical(css, MonacoThemeService.tokensCssListenable), isTrue);
    expect(css.value, MonacoThemeService.tokensCss);
    expect(css.value, MonacoThemeService.tokensCssFor(MonacoThemes.vs));

    final List<String> seen = <String>[];
    void listener() => seen.add(css.value);
    css.addListener(listener);
    addTearDown(() => css.removeListener(listener));

    // Override -> override CSS.
    MonacoThemeService.setColorMap(<String?>[null, '#112233', '#ABCDEF']);
    final String overrideCss = MonacoThemeService.tokensCss;
    expect(css.value, overrideCss);
    expect(seen, <String>[overrideCss]);

    // Same override again: `_updateThemeOrColorMap` re-runs but the CSS text
    // is identical, so the notifier does not fire a duplicate event.
    MonacoThemeService.setColorMap(<String?>[null, '#112233', '#ABCDEF']);
    expect(seen, hasLength(1));

    // Theme switch under override: still the override CSS, no event.
    MonacoThemes.setTheme('vs-dark');
    expect(css.value, overrideCss);
    expect(seen, hasLength(1));

    // Clear -> the now-current vs-dark theme table.
    MonacoThemeService.setColorMap(null);
    final String vsDarkCss = MonacoThemeService.tokensCssFor(
      MonacoThemes.vsDark,
    );
    expect(css.value, vsDarkCss);
    expect(seen, hasLength(2));
    expect(seen.last, vsDarkCss);

    // Theme switch with no override -> the new theme's CSS.
    MonacoThemes.setTheme('hc-black');
    final String hcBlackCss = MonacoThemeService.tokensCssFor(
      MonacoThemes.hcBlack,
    );
    expect(css.value, hcBlackCss);
    expect(seen, hasLength(3));
    expect(seen.last, hcBlackCss);

    // `setColorMap(null)` with no override: CSS unchanged, no event.
    MonacoThemeService.setColorMap(null);
    expect(seen, hasLength(3));

    // Override again, then clear back to the still-active hc-black table.
    MonacoThemeService.setColorMap(<String?>[null, '#445566']);
    expect(css.value, contains('.mtk1 { color: #445566; }'));
    expect(seen, hasLength(4));
    MonacoThemeService.setColorMapOverride(null);
    expect(css.value, hcBlackCss);
    expect(seen, hasLength(5));

    // Removing the listener stops notifications.
    css.removeListener(listener);
    MonacoThemes.setTheme('vs');
    expect(css.value, MonacoThemeService.tokensCssFor(MonacoThemes.vs));
    expect(seen, hasLength(5));
  });

  test('CSS selectors cover the classes encoded token metadata emits '
      '(mtk<foreground> + mtki/mtkb/mtku/mtks), including under an override', () {
    const int allFontStyles =
        FontStyle.italic |
        FontStyle.bold |
        FontStyle.underline |
        FontStyle.strikethrough;

    for (final MonacoTheme theme in _builtins) {
      final String css = MonacoThemeService.tokensCssFor(theme);
      final int length = MonacoThemeService.themeColorMapFor(theme).length;
      for (int foreground = 1; foreground < length; foreground++) {
        final int metadata = EncodedTokenAttributes.set(
          0,
          foreground: foreground,
          fontStyle: allFontStyles,
          background: 1,
        );
        final List<String> classes = EncodedLineTokens.classNameFromMetadata(
          metadata,
        ).split(' ');
        expect(classes, <String>[
          'mtk$foreground',
          'mtki',
          'mtkb',
          'mtku',
          'mtks',
        ], reason: '${theme.id} fg=$foreground');
        for (final String className in classes) {
          expect(
            css,
            contains('.$className'),
            reason: '${theme.id}: $className',
          );
        }
        expect(css, contains('.mtk$foreground { color: '), reason: theme.id);
      }
      expect(css, contains('.mtki { font-style: italic; }'));
      expect(css, contains('.mtkb { font-weight: bold; }'));
      expect(
        css,
        contains(
          '.mtku { text-decoration: underline; text-underline-position: under; }',
        ),
      );
      expect(css, contains('.mtks { text-decoration: line-through; }'));
      expect(
        css,
        contains(
          '.mtks.mtku { text-decoration: underline line-through; text-underline-position: under; }',
        ),
      );
    }

    // Default metadata: foreground 0 -> `mtk0`; index 0 is the sentinel and
    // has no CSS rule (`rules[0]` is never written) — the text inherits the
    // default foreground instead.
    expect(
      EncodedLineTokens.classNameFromMetadata(
        EncodedTokenAttributes.set(0, fontStyle: FontStyle.none),
      ),
      'mtk0',
    );
    expect(MonacoThemeService.tokensCss, isNot(contains('.mtk0')));

    // Under an override the metadata still indexes the foreground ids; the
    // ids the override provides get rules, and the font classes are unchanged.
    MonacoThemeService.setColorMap(<String?>[null, '#AABBCC', '#DDEEFF']);
    final String overrideCss = MonacoThemeService.tokensCss;
    for (int foreground = 1; foreground <= 2; foreground++) {
      final int metadata = EncodedTokenAttributes.set(
        0,
        foreground: foreground,
        fontStyle: FontStyle.italic | FontStyle.bold,
      );
      expect(
        EncodedLineTokens.classNameFromMetadata(metadata),
        'mtk$foreground mtki mtkb',
      );
      expect(
        overrideCss,
        contains(
          '.mtk$foreground { color: #${foreground == 1 ? 'aabbcc' : 'ddeeff'}; }',
        ),
      );
    }
    expect(overrideCss, isNot(contains('.mtk3')));
  });
}
