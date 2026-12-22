// `minimap.foregroundOpacity` → `foregroundAlpha` (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `platform/theme/common/colors/minimapColors.ts:45-47`:
//       `registerColor('minimap.foregroundOpacity', Color.fromHex('#000f'), …)`;
//   * `base/common/color.ts:258-260,862-915` — `Color.fromHex` =
//       `parseHex(hex) || Color.red`; `parseHex` accepts only `#RGB`,
//       `#RGBA`, `#RRGGBB`, `#RRGGBBAA`. `'#000f'` has five characters, so it
//       is `#RGBA` with the alpha nibble `f` duplicated to `ff`: it is
//       **opaque black** (`#000000`), not a 6% alpha;
//   * `browser/viewParts/minimap/minimap.ts:166-171` —
//       `MinimapOptions._getMinimapForegroundOpacity`:
//       `RGBA8._clamp(Math.round(255 * themeColor.rgba.a))`, else `255`;
//   * `minimap.ts:155,2176,2208,2339-2349,2382-2385` — `foregroundAlpha`
//       scales glyph coverage (`renderChar`) and block fill
//       (`blockRenderChar`); decorations/selections do not read it.
//
// The port's `upstream_theme_colors.dart` tables carry
// `"minimap.foregroundOpacity": 0xFF000000` for all four built-in themes,
// which matches the opaque `#000f` default above.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/minimap_tokens_color_tracker.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';
import 'package:semi_design_flutter/src/monaco/theme/minimap_colors.dart';

void main() {
  group('minimapForegroundAlphaFromThemeColors', () {
    test(
      'absent key falls back to 255 (upstream _getMinimapForegroundOpacity)',
      () {
        expect(minimapForegroundAlphaFromThemeColors(null), 255);
        expect(
          minimapForegroundAlphaFromThemeColors(const <String, int>{}),
          255,
        );
        expect(
          minimapForegroundAlphaFromThemeColors(const <String, int>{
            'editor.foreground': 0xFF000000,
          }),
          255,
        );
      },
    );

    test('returns the theme colour alpha byte (round(255 * alpha))', () {
      expect(
        minimapForegroundAlphaFromThemeColors(const <String, int>{
          'minimap.foregroundOpacity': 0xFF000000,
        }),
        255,
      );
      expect(
        minimapForegroundAlphaFromThemeColors(const <String, int>{
          'minimap.foregroundOpacity': 0x80000000,
        }),
        128,
      );
      expect(
        minimapForegroundAlphaFromThemeColors(const <String, int>{
          'minimap.foregroundOpacity': 0xC0000000,
        }),
        192,
      );
      expect(
        minimapForegroundAlphaFromThemeColors(const <String, int>{
          'minimap.foregroundOpacity': 0x0F000000,
        }),
        15,
      );
      expect(
        minimapForegroundAlphaFromThemeColors(const <String, int>{
          'minimap.foregroundOpacity': 0x00000000,
        }),
        0,
      );
      // Every alpha byte round-trips: round(255 * (a / 255)) == a.
      for (int a = 0; a <= 255; a++) {
        expect(
          minimapForegroundAlphaFromThemeColor((a << 24) | 0x123456),
          a,
          reason: 'alpha byte $a',
        );
      }
      expect(minimapForegroundAlphaFromThemeColor(null), 255);
    });

    test('opacity helper clamps like RGBA8._clamp(Math.round(255 * a))', () {
      expect(minimapForegroundAlphaFromOpacity(0), 0);
      expect(minimapForegroundAlphaFromOpacity(0.5), 128);
      expect(minimapForegroundAlphaFromOpacity(1), 255);
      expect(minimapForegroundAlphaFromOpacity(1.5), 255);
      expect(minimapForegroundAlphaFromOpacity(-0.2), 0);
    });
  });

  group('minimapForegroundAlphaFromHex — Color.fromHex semantics', () {
    test("'#000f' is #RGBA (alpha nibble f → ff): opaque, foregroundAlpha 255", () {
      // VS Code `parseHex` length 5 branch: r=0, g=0, b=0, a=(16*15+15)/255=1.
      expect(minimapForegroundAlphaFromHex('#000f'), 255);
      // The same value through the port's `Color.fromHex` port:
      expect(Rgba8.fromHexColor('#000f').argb, 0xFF000000);
      expect(Rgba8.fromHexColor('#000f').a, 255);
      // Contrast: '#RRGGBBAA' with alpha 0x0f is 15.
      expect(minimapForegroundAlphaFromHex('#0000000f'), 15);
      expect(Rgba8.fromHexColor('#0000000f').a, 15);
    });

    test('accepts #RGB, #RGBA, #RRGGBB and #RRGGBBAA only', () {
      expect(minimapForegroundAlphaFromHex('#fff'), 255); // #RGB
      expect(minimapForegroundAlphaFromHex('#abc'), 255);
      expect(minimapForegroundAlphaFromHex('#0000'), 0); // #RGBA
      expect(minimapForegroundAlphaFromHex('#fff8'), 0x88); // 0x8→0x88=136
      expect(minimapForegroundAlphaFromHex('#abcd'), 0xdd); // 0xd→0xdd=221
      expect(minimapForegroundAlphaFromHex('#123456'), 255); // #RRGGBB
      expect(minimapForegroundAlphaFromHex('#000000c0'), 192); // #RRGGBBAA
      expect(minimapForegroundAlphaFromHex('#ffffff80'), 128);
      // `_parseHexDigit` maps unknown hex digits to 0.
      expect(minimapForegroundAlphaFromHex('#000000zz'), 0);
    });

    test('invalid shapes fall back to Color.red (alpha 255)', () {
      expect(minimapForegroundAlphaFromHex(''), 255);
      expect(minimapForegroundAlphaFromHex('#'), 255);
      expect(minimapForegroundAlphaFromHex('#00'), 255);
      expect(minimapForegroundAlphaFromHex('#12345'), 255);
      expect(minimapForegroundAlphaFromHex('#1234567'), 255);
      expect(minimapForegroundAlphaFromHex('000f'), 255); // no leading #
      expect(minimapForegroundAlphaFromHex('red'), 255);
    });
  });

  group('theme tables', () {
    test('built-in upstream theme tables carry 0xFF000000 (opaque #000f)', () {
      for (final Map<String, int> table in <Map<String, int>>[
        vsThemeColors,
        vsDarkThemeColors,
        hcBlackThemeColors,
        hcLightThemeColors,
      ]) {
        expect(
          table[kMinimapForegroundOpacityColorId],
          0xFF000000,
          reason: kMinimapForegroundOpacityColorId,
        );
        expect(minimapForegroundAlphaFromThemeColors(table), 255);
      }
    });

    test('built-in SemiCodeTheme palettes resolve to 255', () {
      for (final SemiCodeTheme theme in <SemiCodeTheme>[
        SemiCodeTheme.vs,
        SemiCodeTheme.vsDark,
        SemiCodeTheme.hcBlack,
        SemiCodeTheme.hcLight,
      ]) {
        expect(
          theme.themeColors.containsKey(kMinimapForegroundOpacityColorId),
          isTrue,
        );
        expect(minimapForegroundAlphaFromThemeColors(theme.themeColors), 255);
      }
    });

    test('a legacy palette without a theme colour table falls back to 255', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromColors(
        0xFF101010,
        0xFFEEEEEE,
      );
      expect(theme.themeColors, isEmpty);
      expect(minimapForegroundAlphaFromThemeColors(theme.themeColors), 255);
    });

    test('fromThemeColors keeps a translucent minimap.foregroundOpacity', () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFEEEEEE,
        'minimap.foregroundOpacity': 0x80000000,
      }, fallback: SemiCodeTheme.vs);
      expect(
        theme.colorOrNull(kMinimapForegroundOpacityColorId),
        const Color(0x80000000),
      );
      expect(minimapForegroundAlphaFromThemeColors(theme.themeColors), 128);

      // No key and no fallback → 255.
      final SemiCodeTheme bare = SemiCodeTheme.fromThemeColors(<String, int>{
        'editor.background': 0xFF101010,
      });
      expect(minimapForegroundAlphaFromThemeColors(bare.themeColors), 255);
    });

    test('MonacoThemes.defineTheme carries colors[minimap.foregroundOpacity] '
        'into the palette and a derived theme inherits it', () {
      final MonacoTheme before = MonacoThemes.currentTheme;
      addTearDown(() => MonacoThemes.setTheme(before.id));

      final MonacoTheme withOpacity = MonacoThemes.defineTheme(
        id: 'wave142-minimap-opacity',
        base: 'vs',
        colors: const <String, Color>{
          'minimap.foregroundOpacity': Color(0x80000000),
        },
      );
      expect(
        withOpacity.semiTheme.themeColors[kMinimapForegroundOpacityColorId],
        0x80000000,
      );
      expect(
        minimapForegroundAlphaFromThemeColors(
          withOpacity.semiTheme.themeColors,
        ),
        128,
      );

      final MonacoTheme derived = MonacoThemes.defineTheme(
        id: 'wave142-minimap-opacity-derived',
        base: 'wave142-minimap-opacity',
        colors: const <String, Color>{'editor.foreground': Color(0xFFEEEEEE)},
      );
      expect(
        minimapForegroundAlphaFromThemeColors(derived.semiTheme.themeColors),
        128,
      );
      // The built-in `vs` base itself is opaque.
      expect(
        minimapForegroundAlphaFromThemeColors(SemiCodeTheme.vs.themeColors),
        255,
      );
    });
  });
}
