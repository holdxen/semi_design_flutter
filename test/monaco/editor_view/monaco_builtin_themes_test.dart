// Port fidelity for Monaco's two built-in themes.
//
// Reference: vscode `src/vs/editor/standalone/common/themes.ts` (`vs`, `vs_dark`).
// The chrome half must match the editor layers 1:1; the token half is replayed
// through the TextMate theme resolver, which is the same path the highlighter uses.

import 'package:flutter/widgets.dart' show Brightness, Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart'
    show FontStyle;
import 'package:semi_design_flutter/src/monaco/textmate/theme.dart';

void main() {
  group('SemiCodeTheme.vs', () {
    test('matches Monaco vs chrome colours', () {
      final EditorLayerColors c = SemiCodeTheme.vs.colors;
      expect(c.background, const Color(0xFFFFFFFE));
      expect(c.foreground, const Color(0xFF000000));
      expect(c.selection, const Color(0xFFADD6FF));
      expect(c.inactiveSelection, const Color(0xFFE5EBF1));
      expect(c.currentLine, const Color(0x00000000));
      expect(c.currentLineBorder, const Color(0xFFEEEEEE));
      expect(c.indentGuide, const Color(0xFFD3D3D3));
      expect(c.indentGuideActive, const Color(0xFF939393));
    });

    test('light is an alias', () {
      expect(identical(SemiCodeTheme.light, SemiCodeTheme.vs), isTrue);
    });
  });

  group('SemiCodeTheme.vsDark', () {
    test('matches Monaco vs-dark chrome colours', () {
      final EditorLayerColors c = SemiCodeTheme.vsDark.colors;
      expect(c.background, const Color(0xFF1E1E1E));
      expect(c.foreground, const Color(0xFFD4D4D4));
      expect(c.selection, const Color(0xFF264F78));
      expect(c.inactiveSelection, const Color(0xFF3A3D41));
      expect(c.currentLine, const Color(0x00000000));
      expect(c.currentLineBorder, const Color(0xFF282828));
      expect(c.indentGuide, const Color(0xFF404040));
      expect(c.indentGuideActive, const Color(0xFF707070));
    });

    test('dark is an alias', () {
      expect(identical(SemiCodeTheme.dark, SemiCodeTheme.vsDark), isTrue);
    });
  });

  test('upstream theme colors are addressable by key', () {
    expect(
      SemiCodeTheme.vs.colorOrNull('editorLineNumber.foreground'),
      const Color(0xFF237893),
    );
    expect(
      SemiCodeTheme.vsDark.colorOrNull('editorCursor.foreground'),
      const Color(0xFFAEAFAD),
    );
    expect(
      SemiCodeTheme.vsDark.colorOrNull('editorWidget.background'),
      const Color(0xFF252526),
    );
    expect(
      SemiCodeTheme.vsDark.colorOrNull('editorLineNumber.activeForeground'),
      const Color(0xFFC6C6C6),
    );
  });

  test('scrollbar and minimap slider colors come from the theme', () {
    expect(SemiCodeTheme.vs.colors.scrollbarSlider, const Color(0x66646464));
    expect(
      SemiCodeTheme.vsDark.colors.scrollbarSliderActive,
      const Color(0x66BFBFBF),
    );
    expect(SemiCodeTheme.hcBlack.colors.minimapSlider, const Color(0x4D6FC3DF));
  });

  test('block cursor background comes from editorCursor.background', () {
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editorCursor.foreground': 0xFF112233,
        'editorCursor.background': 0xFFAABBCC,
      },
    );
    expect(theme.colors.cursor, const Color(0xFF112233));
    expect(theme.colors.cursorBackground, const Color(0xFFAABBCC));
  });

  test('fromColors uses upstream chrome defaults', () {
    final SemiCodeTheme light = SemiCodeTheme.fromColors(
      0xFFFFFFFF,
      0xFF000000,
    );
    expect(light.colors.selection, const Color(0xFFADD6FF));
    expect(light.colors.currentLine, const Color(0x00000000));
    expect(light.colors.currentLineBorder, const Color(0xFFEEEEEE));
    expect(light.colors.indentGuide, const Color(0x33333333));

    final SemiCodeTheme dark = SemiCodeTheme.fromColors(0xFF1E1E1E, 0xFFD4D4D4);
    expect(dark.colors.selection, const Color(0xFF264F78));
    expect(dark.colors.currentLineBorder, const Color(0xFF282828));
    expect(dark.colors.indentGuide, const Color(0x29E3E4E2));
  });

  test('SemiCodeTheme.of follows brightness', () {
    expect(SemiCodeTheme.of(Brightness.light), SemiCodeTheme.vs);
    expect(SemiCodeTheme.of(Brightness.dark), SemiCodeTheme.vsDark);
    expect(SemiCodeTheme.of(Brightness.dark), SemiCodeTheme.dark);
  });

  test('SemiCodeView follows the global theme when none is passed', () {
    const SemiCodeView view = SemiCodeView(text: 'abc');
    expect(view.theme, isNull);
  });

  group('MonacoThemes', () {
    test('exposes the two high-contrast themes', () {
      expect(MonacoThemes.hcBlack.id, 'hc-black');
      expect(MonacoThemes.hcBlack.isDark, isTrue);
      expect(MonacoThemes.hcBlack.semiTheme, SemiCodeTheme.hcBlack);
      expect(MonacoThemes.hcLight.id, 'hc-light');
      expect(MonacoThemes.hcLight.isDark, isFalse);
      expect(MonacoThemes.hcLight.semiTheme, SemiCodeTheme.hcLight);
      expect(
        MonacoThemes.hcBlack.semiTheme.colorOrNull('editorCursor.foreground'),
        const Color(0xFFFFFFFF),
      );
      expect(
        MonacoThemes.hcLight.semiTheme.colorOrNull('editorCursor.foreground'),
        const Color(0xFF0F4A85),
      );
    });

    test('defineTheme derives a theme and setTheme switches it atomically', () {
      final MonacoTheme before = MonacoThemes.currentTheme;
      addTearDown(() => MonacoThemes.setTheme(before.id));

      final MonacoTheme theme = MonacoThemes.defineTheme(
        id: 'custom-test',
        base: 'vs',
        colors: const <String, Color>{
          'editor.background': Color(0xFF101010),
          'editor.foreground': Color(0xFFFFFFFF),
          'editorCursor.foreground': Color(0xFFFF0000),
        },
      );
      expect(MonacoThemes.byId('custom-test'), same(theme));
      expect(theme.semiTheme.colors.background, const Color(0xFF101010));
      expect(theme.semiTheme.colors.cursor, const Color(0xFFFF0000));
      final Theme token = Theme.createFromRawTheme(theme.tokenTheme);
      expect(token.getColorMap()[token.getDefaults().foregroundId], '#FFFFFF');

      MonacoThemes.setTheme('custom-test');
      expect(MonacoThemes.currentTheme, same(theme));
      expect(
        MonacoThemes.currentTheme.semiTheme.colors.foreground,
        const Color(0xFFFFFFFF),
      );
    });

    test('exposes both built-in themes', () {
      expect(MonacoThemes.vs.id, 'vs');
      expect(MonacoThemes.vs.isDark, isFalse);
      expect(MonacoThemes.vs.semiTheme, SemiCodeTheme.vs);

      expect(MonacoThemes.vsDark.id, 'vs-dark');
      expect(MonacoThemes.vsDark.isDark, isTrue);
      expect(MonacoThemes.vsDark.semiTheme, SemiCodeTheme.vsDark);

      expect(MonacoThemes.of(Brightness.light), MonacoThemes.vs);
      expect(MonacoThemes.of(Brightness.dark), MonacoThemes.vsDark);
    });

    test('vs token theme resolves defaults and token rules', () {
      final Theme theme = Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme);
      final List<String?> colors = theme.getColorMap();
      final ThemeStyleAttributes defaults = theme.getDefaults();

      expect(colors[defaults.backgroundId], '#FFFFFE');
      expect(colors[defaults.foregroundId], '#000000');

      final ScopeStack keyword = ScopeStack.from(<String>[
        'source.dart',
        'keyword.control.dart',
      ])!;
      expect(colors[theme.match(keyword)!.foregroundId], '#0000FF');

      final ScopeStack comment = ScopeStack.from(<String>[
        'source.dart',
        'comment.line.dart',
      ])!;
      expect(colors[theme.match(comment)!.foregroundId], '#008000');

      final ScopeStack string = ScopeStack.from(<String>[
        'source.dart',
        'string.quoted.dart',
      ])!;
      expect(colors[theme.match(string)!.foregroundId], '#A31515');

      final ScopeStack number = ScopeStack.from(<String>[
        'source.dart',
        'constant.numeric.dart',
      ])!;
      // Monaco's standalone `vs` rules are short token names: a TextMate
      // `constant.numeric.*` scope matches `constant`, not `number`.
      expect(colors[theme.match(number)!.foregroundId], '#DD0000');

      // No standalone rule matches a TextMate `entity.name.tag` scope; the
      // tokenizer falls back to the default foreground.
      final ScopeStack tag = ScopeStack.from(<String>[
        'source.dart',
        'entity.name.tag.dart',
      ])!;
      expect(theme.match(tag)!.foregroundId, 0);
    });

    test('vs-dark token theme resolves defaults and token rules', () {
      final Theme theme = Theme.createFromRawTheme(
        MonacoThemes.vsDark.tokenTheme,
      );
      final List<String?> colors = theme.getColorMap();
      final ThemeStyleAttributes defaults = theme.getDefaults();

      expect(colors[defaults.backgroundId], '#1E1E1E');
      expect(colors[defaults.foregroundId], '#D4D4D4');

      final ScopeStack keyword = ScopeStack.from(<String>[
        'source.dart',
        'keyword.control.dart',
      ])!;
      expect(colors[theme.match(keyword)!.foregroundId], '#569CD6');

      final ScopeStack comment = ScopeStack.from(<String>[
        'source.dart',
        'comment.line.dart',
      ])!;
      expect(colors[theme.match(comment)!.foregroundId], '#608B4E');

      final ScopeStack string = ScopeStack.from(<String>[
        'source.dart',
        'string.quoted.dart',
      ])!;
      expect(colors[theme.match(string)!.foregroundId], '#CE9178');

      final ScopeStack number = ScopeStack.from(<String>[
        'source.dart',
        'constant.numeric.dart',
      ])!;
      expect(colors[theme.match(number)!.foregroundId], '#569CD6');
    });

    test('font style rules are ported', () {
      final Theme theme = Theme.createFromRawTheme(MonacoThemes.vs.tokenTheme);
      final ScopeStack strong = ScopeStack.from(<String>[
        'source.dart',
        'strong',
      ])!;
      final ScopeStack emphasis = ScopeStack.from(<String>[
        'source.dart',
        'emphasis',
      ])!;

      expect(theme.match(strong)!.fontStyle & FontStyle.bold, FontStyle.bold);
      expect(
        theme.match(emphasis)!.fontStyle & FontStyle.italic,
        FontStyle.italic,
      );
    });
  });

  test(
    'bracket palette drops transparent levels so deep nesting keeps cycling',
    () {
      for (final SemiCodeTheme theme in <SemiCodeTheme>[
        SemiCodeTheme.vs,
        SemiCodeTheme.vsDark,
        SemiCodeTheme.hcBlack,
        SemiCodeTheme.hcLight,
      ]) {
        final List<int> palette = theme.bracketPalette;
        expect(palette.length, 3);
        expect(palette.every((int c) => (c >>> 24) != 0), isTrue);
      }
      expect(SemiCodeTheme.vs.bracketPalette[0], 0xFF0431FA);
    },
  );

  test(
    'defineTheme keeps scrollbar colors and editor.foreground token default',
    () {
      final MonacoTheme theme = MonacoThemes.defineTheme(
        id: 'custom-test-theme',
        base: 'vs-dark',
        colors: <String, Color>{
          'editor.foreground': const Color(0xFF112233),
          'scrollbarSlider.background': const Color(0x80AABBCC),
          'minimapSlider.background': const Color(0x80DDEEFF),
        },
      );
      expect(theme.semiTheme.colors.scrollbarSlider, const Color(0x80AABBCC));
      expect(theme.semiTheme.colors.minimapSlider, const Color(0x80DDEEFF));
      final Theme token = Theme.createFromRawTheme(theme.tokenTheme);
      final List<String?> colors = token.getColorMap();
      expect(colors[token.getDefaults().foregroundId], '#112233');
    },
  );

  test('setTheme falls back to vs for an unknown id', () {
    addTearDown(() => MonacoThemes.setTheme('vs'));
    MonacoThemes.setTheme('does-not-exist');
    expect(MonacoThemes.currentTheme.id, 'vs');
  });
}
