// Theme `minimap.background` override (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//   * `platform/theme/common/colors/minimapColors.ts:41-43` —
//       `registerColor('minimap.background', null, "Minimap background color.")`:
//       the registration default is `null`, so the built-in themes do not set
//       it (the captured `docs/monaco_parity/reference/theme-colors.json`
//       carries `"minimap.background": null` for vs / vs-dark / hc-black /
//       hc-light);
//   * `editor/browser/viewParts/minimap/minimap.ts:158-164` —
//       `MinimapOptions._getMinimapBackground(theme, defaultBackgroundColor)`:
//       `theme.getColor(minimapBackground)` if set, else the tracker's
//       `ColorId.DefaultBackground`;
//   * `minimap.ts:1545-1550` — the DOM node background is painted only when
//       the resolved colour is opaque; a translucent `minimap.background` stays
//       translucent on the canvas so the code underneath shows through.
//
// The port resolves the theme key into `EditorLayerColors.minimapBackground`
// (`SemiCodeTheme.fromThemeColors`) and `EditorMinimap` prefers it over the
// tracker's DefaultBackground (tests under `test/monaco/editor_view/`).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/upstream_theme_colors.dart';

void main() {
  test(
    'built-in themes leave minimap.background unset (upstream default null)',
    () {
      for (final SemiCodeTheme theme in <SemiCodeTheme>[
        SemiCodeTheme.vs,
        SemiCodeTheme.vsDark,
        SemiCodeTheme.hcBlack,
        SemiCodeTheme.hcLight,
        SemiCodeTheme.light,
        SemiCodeTheme.dark,
      ]) {
        expect(theme.colors.minimapBackground, isNull);
        expect(theme.colorOrNull('minimap.background'), isNull);
      }
      // The generated upstream colour tables carry the key with a null value,
      // which is why they do not contain it at all; the generator skips nulls.
      for (final Map<String, int> table in <Map<String, int>>[
        vsThemeColors,
        vsDarkThemeColors,
        hcBlackThemeColors,
        hcLightThemeColors,
      ]) {
        expect(table.containsKey('minimap.background'), isFalse);
      }
    },
  );

  test(
    'fromThemeColors resolves minimap.background and preserves its alpha',
    () {
      final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFEEEEEE,
        'minimap.background': 0x80334455,
      }, fallback: SemiCodeTheme.vs);
      expect(theme.colors.minimapBackground, const Color(0x80334455));
      expect(theme.colorOrNull('minimap.background'), const Color(0x80334455));
      // The rest of the palette still resolves as before.
      expect(theme.colors.background, const Color(0xFF101010));
      expect(theme.colors.foreground, const Color(0xFFEEEEEE));
    },
  );

  test('fromThemeColors keeps null when neither the map nor the fallback sets '
      'minimap.background', () {
    final SemiCodeTheme noFallback = SemiCodeTheme.fromThemeColors(
      <String, int>{'editor.background': 0xFF101010},
    );
    expect(noFallback.colors.minimapBackground, isNull);

    final SemiCodeTheme fallbackWithout = SemiCodeTheme.fromThemeColors(
      <String, int>{'editor.background': 0xFF101010},
      fallback: SemiCodeTheme.vs,
    );
    expect(fallbackWithout.colors.minimapBackground, isNull);

    final SemiCodeTheme inherited = SemiCodeTheme.fromThemeColors(<String, int>{
      'minimap.background': 0xFF445566,
    }, fallback: SemiCodeTheme.vs);
    final SemiCodeTheme derived = SemiCodeTheme.fromThemeColors(<String, int>{
      'editor.background': 0xFF101010,
    }, fallback: inherited);
    expect(derived.colors.minimapBackground, const Color(0xFF445566));
  });

  test(
    'fromColors (chrome-only palette from a TextMate theme) has no override',
    () {
      final SemiCodeTheme theme = SemiCodeTheme.fromColors(
        0xFF101010,
        0xFFEEEEEE,
      );
      expect(theme.colors.minimapBackground, isNull);
      expect(theme.themeColors, isEmpty);
    },
  );

  test('MonacoThemes.defineTheme carries colors[minimap.background] into the '
      'palette and a theme derived from it inherits the override', () {
    final MonacoTheme before = MonacoThemes.currentTheme;
    addTearDown(() => MonacoThemes.setTheme(before.id));

    final MonacoTheme withMinimap = MonacoThemes.defineTheme(
      id: 'wave129-minimap-background',
      base: 'vs',
      colors: const <String, Color>{'minimap.background': Color(0x80203040)},
    );
    expect(
      withMinimap.semiTheme.colors.minimapBackground,
      const Color(0x80203040),
    );
    expect(
      withMinimap.semiTheme.colorOrNull('minimap.background'),
      const Color(0x80203040),
    );
    // Unrelated chrome colours are inherited from `vs` unchanged.
    expect(
      withMinimap.semiTheme.colors.background,
      SemiCodeTheme.vs.colors.background,
    );

    // A theme derived from it without its own key inherits the override
    // through the merged colour map.
    final MonacoTheme inherited = MonacoThemes.defineTheme(
      id: 'wave129-minimap-background-derived',
      base: 'wave129-minimap-background',
      colors: const <String, Color>{'editor.background': Color(0xFF101010)},
    );
    expect(
      inherited.semiTheme.colors.minimapBackground,
      const Color(0x80203040),
    );

    // A theme defined from `vs` without the key does not gain one.
    final MonacoTheme plain = MonacoThemes.defineTheme(
      id: 'wave129-minimap-no-background',
      base: 'vs',
      colors: const <String, Color>{'editor.background': Color(0xFF101010)},
    );
    expect(plain.semiTheme.colors.minimapBackground, isNull);
  });
}
