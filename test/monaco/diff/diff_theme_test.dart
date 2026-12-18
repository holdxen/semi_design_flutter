import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

SemiCodeTheme _theme(Map<String, int> colors) =>
    SemiCodeTheme.fromThemeColors(<String, int>{
      'editor.background': 0xFFFFFFFF,
      'editor.foreground': 0xFF000000,
      ...colors,
    });

void main() {
  test('diff theme resolves Monaco diff color ids from the active theme', () {
    final SemiCodeTheme editorTheme = SemiCodeTheme.fromThemeColors(
      <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'diffEditor.insertedLineBackground': 0x33223344,
        'diffEditor.removedLineBackground': 0x33445566,
        'diffEditor.insertedTextBackground': 0x55778899,
        'diffEditor.removedTextBackground': 0x55AABBCC,
        'diffEditor.diagonalFill': 0x11334455,
        'diffEditor.border': 0xFF998877,
        'diffEditor.unchangedRegionBackground': 0xFF202122,
        'diffEditor.unchangedRegionForeground': 0xFFADBEEF,
        'diffEditor.unchangedRegionShadow': 0x66010203,
        'diffEditorGutter.insertedLineBackground': 0x33456789,
        'diffEditorGutter.removedLineBackground': 0x33432109,
        'diffEditorOverview.insertedForeground': 0xFF123456,
        'diffEditorOverview.removedForeground': 0xFF654321,
      },
    );

    final SemiDiffTheme resolved = SemiDiffTheme.of(editorTheme);
    expect(resolved.insertedLine, const Color(0x33223344));
    expect(resolved.removedLine, const Color(0x33445566));
    expect(resolved.insertedText, const Color(0x55778899));
    expect(resolved.removedText, const Color(0x55AABBCC));
    expect(resolved.diagonalFill, const Color(0x11334455));
    expect(resolved.border, const Color(0xFF998877));
    expect(resolved.unchangedRegionBackground, const Color(0xFF202122));
    expect(resolved.unchangedRegionForeground, const Color(0xFFADBEEF));
    expect(resolved.unchangedRegionShadow, const Color(0x66010203));
    expect(resolved.gutterInserted, const Color(0x33456789));
    expect(resolved.gutterRemoved, const Color(0x33432109));
    expect(resolved.overviewInserted, const Color(0xFF123456));
    expect(resolved.overviewRemoved, const Color(0xFF654321));
  });

  test(
    'the zone selection tint resolves editor.selectionBackground / '
    'editor.inactiveSelectionBackground',
    () {
      // The inline deleted-code zone is `line-delete-selectable` text, i.e.
      // ordinary selectable DOM text under the browser's native
      // `::selection`, which the workbench maps to these two editor ids
      // (`editorColors.ts`), not to a `diffEditor.*` id.
      final SemiCodeTheme editorTheme = SemiCodeTheme.fromThemeColors(
        <String, int>{
          'editor.background': 0xFFFFFFFF,
          'editor.foreground': 0xFF000000,
          'editor.selectionBackground': 0xFF112233,
          'editor.inactiveSelectionBackground': 0xFF445566,
        },
      );
      final SemiDiffTheme resolved = SemiDiffTheme.of(editorTheme);
      expect(resolved.selection, const Color(0xFF112233));
      expect(resolved.inactiveSelection, const Color(0xFF445566));

      // `vs` / `vs-dark` register exactly these values.
      expect(SemiDiffTheme.light.selection, const Color(0xFFADD6FF));
      expect(SemiDiffTheme.light.inactiveSelection, const Color(0xFFE5EBF1));
      expect(SemiDiffTheme.dark.selection, const Color(0xFF264F78));
      expect(SemiDiffTheme.dark.inactiveSelection, const Color(0xFF3A3D41));
    },
  );

  test(
    'a theme with only editor.selectionBackground derives the inactive tint',
    () {
      // `editorColors.ts` registers `editor.inactiveSelectionBackground` as
      // `transparent(editorSelectionBackground, 0.5)` for both non-HC bases.
      final SemiDiffTheme resolved = SemiDiffTheme.of(
        _theme(<String, int>{'editor.selectionBackground': 0xFF336699}),
      );
      expect(resolved.selection, const Color(0xFF336699));
      expect(
        SemiDiffTheme.of(_theme(const <String, int>{})).selection,
        const Color(0xFFADD6FF),
        reason: 'an untouched light theme keeps the vs selection colour',
      );
    },
  );

  test('built-in palettes match the upstream vs / vs-dark defaults', () {
    // `editorColors.ts`: diffEditor.unchangedRegionForeground resolves to
    // `foreground` (#616161 light, #cccccc dark); overview keys are null and
    // fall back to the text colours with doubled alpha.
    expect(
      SemiDiffTheme.light.unchangedRegionForeground,
      const Color(0xFF616161),
    );
    expect(
      SemiDiffTheme.dark.unchangedRegionForeground,
      const Color(0xFFCCCCCC),
    );
    expect(
      SemiDiffTheme.light.unchangedRegionBackground,
      const Color(0xFFF3F3F3),
    );
    expect(
      SemiDiffTheme.dark.unchangedRegionBackground,
      const Color(0xFF252526),
    );
    expect(SemiDiffTheme.light.overviewInserted, const Color(0x809CCC2C));
    expect(SemiDiffTheme.light.overviewRemoved, const Color(0x66FF0000));
    expect(SemiDiffTheme.dark.overviewInserted, const Color(0x669CCC2C));
    expect(SemiDiffTheme.dark.overviewRemoved, const Color(0x66FF0000));

    // `registrations.contribution.ts` `diffEditorUnchangedRegionShadow`:
    // `{ dark: '#000000', light: '#737373BF', hcDark: '#000000',
    //   hcLight: '#737373BF' }`.
    expect(SemiDiffTheme.light.unchangedRegionShadow, const Color(0xBF737373));
    expect(SemiDiffTheme.dark.unchangedRegionShadow, const Color(0xFF000000));
  });

  test('a theme without diff keys falls back to the light/dark defaults', () {
    final SemiDiffTheme light = SemiDiffTheme.of(_theme(const <String, int>{}));
    expect(light.unchangedRegionForeground, const Color(0xFF616161));
    expect(light.unchangedRegionBackground, const Color(0xFFF3F3F3));
    expect(light.unchangedRegionShadow, const Color(0xBF737373));
    expect(light.overviewInserted, const Color(0x809CCC2C));
    expect(light.overviewRemoved, const Color(0x66FF0000));

    final SemiDiffTheme dark = SemiDiffTheme.of(
      _theme(<String, int>{'editor.background': 0xFF1E1E1E}),
    );
    expect(dark.unchangedRegionForeground, const Color(0xFFCCCCCC));
    expect(dark.unchangedRegionBackground, const Color(0xFF252526));
    expect(dark.unchangedRegionShadow, const Color(0xFF000000));
    expect(dark.overviewInserted, const Color(0x669CCC2C));
    expect(dark.overviewRemoved, const Color(0x66FF0000));
  });

  test(
    'overview and unchanged-region fallbacks derive from resolved colors',
    () {
      // A theme that customises the text background but not the overview keys:
      // upstream derives the overview colour from the resolved text background
      // with `transparent(2)` (alpha * 2). `sideBar.background` feeds the
      // unchanged-region band background when the diff key is absent.
      final SemiDiffTheme resolved = SemiDiffTheme.of(
        _theme(<String, int>{
          'diffEditor.insertedTextBackground': 0x4000FF00,
          'diffEditor.removedTextBackground': 0x200000FF,
          'sideBar.background': 0xFFABCDEF,
        }),
      );
      expect(resolved.insertedText, const Color(0x4000FF00));
      expect(resolved.removedText, const Color(0x200000FF));
      expect(resolved.overviewInserted, const Color(0x8000FF00));
      expect(resolved.overviewRemoved, const Color(0x400000FF));
      expect(resolved.unchangedRegionBackground, const Color(0xFFABCDEF));

      // `diffEditor.unchangedRegionForeground` falls back to the theme's global
      // `foreground` before the built-in default.
      final SemiDiffTheme withForeground = SemiDiffTheme.of(
        _theme(<String, int>{'foreground': 0xFF123456}),
      );
      expect(withForeground.unchangedRegionForeground, const Color(0xFF123456));

      // Doubling saturates at fully opaque.
      final SemiDiffTheme opaque = SemiDiffTheme.of(
        _theme(<String, int>{'diffEditor.insertedTextBackground': 0xFF00FF00}),
      );
      expect(opaque.overviewInserted, const Color(0xFF00FF00));
    },
  );

  test('high-contrast themes resolve contrast border and foreground keys', () {
    // upstream_theme_colors.dart: hc-black / hc-light set diffEditor.border to
    // contrastBorder and diffEditor.unchangedRegionForeground explicitly.
    final SemiDiffTheme hcBlack = SemiDiffTheme.of(SemiCodeTheme.hcBlack);
    expect(hcBlack.border, const Color(0xFF6FC3DF));
    expect(hcBlack.unchangedRegionForeground, const Color(0xFFFFFFFF));
    expect(hcBlack.unchangedRegionShadow, const Color(0xFF000000));

    final SemiDiffTheme hcLight = SemiDiffTheme.of(SemiCodeTheme.hcLight);
    expect(hcLight.border, const Color(0xFF0F4A85));
    expect(hcLight.unchangedRegionForeground, const Color(0xFF292929));
    expect(hcLight.unchangedRegionShadow, const Color(0xBF737373));
  });

  test('HC text borders are registered only by high-contrast themes', () {
    // `editorColors.ts`: diffEditor.insertedTextBorder / removedTextBorder are
    // `null` for vs/vs-dark and concrete colours for hcDark/hcLight.
    expect(SemiDiffTheme.light.insertedTextBorder, isNull);
    expect(SemiDiffTheme.light.removedTextBorder, isNull);
    expect(SemiDiffTheme.dark.insertedTextBorder, isNull);
    expect(SemiDiffTheme.dark.removedTextBorder, isNull);

    final SemiDiffTheme hcBlack = SemiDiffTheme.of(SemiCodeTheme.hcBlack);
    expect(hcBlack.insertedTextBorder, const Color(0xFF33FF2E));
    expect(hcBlack.removedTextBorder, const Color(0xFFFF008F));

    final SemiDiffTheme hcLight = SemiDiffTheme.of(SemiCodeTheme.hcLight);
    expect(hcLight.insertedTextBorder, const Color(0xFF374E06));
    expect(hcLight.removedTextBorder, const Color(0xFFAD0707));

    // vs/vs-dark carry no such keys -> no outline.
    expect(SemiDiffTheme.of(SemiCodeTheme.vs).insertedTextBorder, isNull);
    expect(SemiDiffTheme.of(SemiCodeTheme.vsDark).removedTextBorder, isNull);

    // An explicit key in a custom theme is honoured.
    final SemiDiffTheme custom = SemiDiffTheme.of(
      _theme(<String, int>{
        'diffEditor.insertedTextBorder': 0xFF112233,
        'diffEditor.removedTextBorder': 0xFF445566,
      }),
    );
    expect(custom.insertedTextBorder, const Color(0xFF112233));
    expect(custom.removedTextBorder, const Color(0xFF445566));
  });
}
