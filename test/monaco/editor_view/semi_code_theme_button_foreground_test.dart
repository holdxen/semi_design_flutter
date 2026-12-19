// `SemiCodeTheme.fromThemeColors` resolves `.mtkoverflow`'s `button.foreground`
// from the theme's own key (MON-F-40): a TextMate theme that overrides
// `button.foreground` wins over the layer foreground fallback. This pins the
// resolution (and the fallback when the key is absent).
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart';

void main() {
  test('button.foreground resolves from the theme key', () {
    final theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFFFFFFFF,
        'editor.foreground': 0xFF000000,
        'button.foreground': 0xFFFF0000,
      },
    );
    expect(theme.colors.buttonForeground, const Color(0xFFFF0000));
  });

  test('a missing button.foreground falls back to null (layer foreground)', () {
    final theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFFFFFFFF,
        'editor.foreground': 0xFF000000,
      },
    );
    // No `button.foreground` key: the palette carries null, and the view falls
    // back to the layer foreground.
    expect(theme.colors.buttonForeground, isNull);
  });

  test('a fallback theme keeps its own buttonForeground', () {
    final fallback = SemiCodeTheme.fromColors(0xFFFFFFFF, 0xFF000000);
    final theme = SemiCodeTheme.fromThemeColors(
      const <String, int>{
        'editor.background': 0xFFEEEEEE,
        'editor.foreground': 0xFF111111,
      },
      fallback: fallback,
    );
    // No `button.foreground` in the new theme: the fallback's value wins.
    expect(theme.colors.buttonForeground, fallback.colors.buttonForeground);
  });
}
