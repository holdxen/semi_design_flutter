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

import 'package:flutter/widgets.dart' show Brightness;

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

  /// The built-in theme matching a [Brightness].
  static MonacoTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;
}
