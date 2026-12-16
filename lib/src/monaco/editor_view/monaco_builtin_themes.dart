// Monaco's two built-in themes.
//
// Reference: `src/vs/editor/standalone/common/themes.ts` (the `vs` and `vs_dark`
// exports) for chrome, and VS Code's default TextMate themes (`light_vs` /
// `dark_vs`, generated into upstream_textmate_themes.dart) for token colours.
// Each theme has two halves:
//
//   * chrome — background, foreground, selection, current line, indent guides;
//     these live in [SemiCodeTheme] and drive the editor's own layers;
//   * tokens — `rules[]`, the colours the tokenizer paints scopes with.
//
// The chrome half is what [SemiCodeView] uses by default (see
// [SemiCodeTheme.vs]); the token half is exposed as a [RawTheme] so it can be fed
// straight to the TextMate pipeline via [MonacoTheme.textMateTheme].
//
// Note on the token rules: Monaco's rules are keyed by *Monaco token names*
// (`string`, `keyword.flow`, `type`, …), not full TextMate scope paths. They are
// translated to TextMate selectors verbatim, and TextMate's own prefix matching
// (`string` matches `string.quoted.double`) makes the common cases line up.

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart' show Brightness, Color;

import '../textmate/textmate.dart' show IOnigLib, RawGrammar, RawTheme;
import 'semi_code_view.dart';
import 'upstream_textmate_themes.dart';
import 'textmate_code_theme.dart';

/// A complete Monaco theme: editor chrome plus token colours.
class MonacoTheme {
  const MonacoTheme({
    required this.id,
    required this.isDark,
    required this.semiTheme,
    required this.tokenTheme,
  });

  /// Monaco's theme id: `'vs'` or `'vs-dark'`.
  final String id;

  /// Whether the theme belongs to the dark base.
  final bool isDark;

  /// Background / selection / current-line colours for the editor frame.
  final SemiCodeTheme semiTheme;

  /// `rules[]` translated to a TextMate `IRawTheme`.
  final RawTheme tokenTheme;

  /// Builds the highlighter for [rawGrammar] with this theme's token colours and
  /// matching editor chrome.
  ///
  /// The caller owns the returned instance and must [TextMateCodeTheme.dispose] it.
  TextMateCodeTheme textMateTheme(
    RawGrammar rawGrammar, {
    String? scopeName,
    IOnigLib? onigLib,
  }) => TextMateCodeTheme.fromGrammar(
    rawGrammar: rawGrammar,
    rawTheme: tokenTheme,
    scopeName: scopeName,
    semiTheme: semiTheme,
    onigLib: onigLib,
    followGlobalTheme: true,
  );

  @override
  String toString() => 'MonacoTheme($id)';
}

/// VSCode / Monaco's built-in themes.
abstract final class MonacoThemes {
  /// 1:1: `vs`.
  static const MonacoTheme vs = MonacoTheme(
    id: 'vs',
    isDark: false,
    semiTheme: SemiCodeTheme.vs,
    tokenTheme: vsTextMateTheme,
  );

  /// 1:1: `vs_dark` (Monaco id `vs-dark`).
  static const MonacoTheme vsDark = MonacoTheme(
    id: 'vs-dark',
    isDark: true,
    semiTheme: SemiCodeTheme.vsDark,
    tokenTheme: vsDarkTextMateTheme,
  );

  /// 1:1: `hc-black`.
  static const MonacoTheme hcBlack = MonacoTheme(
    id: 'hc-black',
    isDark: true,
    semiTheme: SemiCodeTheme.hcBlack,
    tokenTheme: hcBlackTextMateTheme,
  );

  /// 1:1: `hc-light`.
  static const MonacoTheme hcLight = MonacoTheme(
    id: 'hc-light',
    isDark: false,
    semiTheme: SemiCodeTheme.hcLight,
    tokenTheme: hcLightTextMateTheme,
  );

  static final Map<String, MonacoTheme> _themes = <String, MonacoTheme>{
    'vs': vs,
    'vs-dark': vsDark,
    'hc-black': hcBlack,
    'hc-light': hcLight,
  };

  static final ValueNotifier<MonacoTheme> _current = ValueNotifier<MonacoTheme>(
    vs,
  );

  /// The current global theme. Widgets or hosts can listen to this to switch
  /// both editor chrome and token colors together.
  static ValueListenable<MonacoTheme> get current => _current;

  static MonacoTheme get currentTheme => _current.value;

  static MonacoTheme? byId(String id) => _themes[id];

  /// Equivalent of Monaco's `defineTheme`: derives a theme from [base] and
  /// registers it, optionally overriding colors and token rules.
  static MonacoTheme defineTheme({
    required String id,
    required String base,
    Map<String, Color> colors = const <String, Color>{},
    Map<String, Color> semanticTokenColors = const <String, Color>{},
    RawTheme? tokenTheme,
  }) {
    final MonacoTheme? baseTheme = _themes[base];
    if (baseTheme == null) {
      throw ArgumentError.value(base, 'base', 'Unknown base theme');
    }
    final Map<String, int> merged = Map<String, int>.of(
      baseTheme.semiTheme.themeColors,
    );
    colors.forEach((String key, Color color) {
      merged[key] = color.toARGB32();
    });
    final Map<String, int> mergedSemantic = Map<String, int>.of(
      baseTheme.semiTheme.semanticTokenColors,
    );
    semanticTokenColors.forEach((String key, Color color) {
      mergedSemantic[key] = color.toARGB32();
    });
    final MonacoTheme theme = MonacoTheme(
      id: id,
      isDark: baseTheme.isDark,
      semiTheme: SemiCodeTheme.fromThemeColors(
        merged,
        fallback: baseTheme.semiTheme,
        semanticTokenColors: mergedSemantic,
      ),
      tokenTheme: tokenTheme ?? baseTheme.tokenTheme,
    );
    _themes[id] = theme;
    if (_current.value.id == id) _current.value = theme;
    return theme;
  }

  /// Equivalent of Monaco's `setTheme`: makes a registered theme current and
  /// notifies listeners, so chrome and token colors switch atomically.
  static void setTheme(String id) {
    final MonacoTheme? theme = _themes[id];
    if (theme == null) {
      throw ArgumentError.value(id, 'id', 'Unknown theme');
    }
    if (_current.value != theme) _current.value = theme;
  }

  /// The built-in theme matching a [Brightness].
  static MonacoTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;
}
