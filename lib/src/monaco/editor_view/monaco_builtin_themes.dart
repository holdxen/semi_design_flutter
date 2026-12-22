// Monaco's two built-in themes.
//
// Reference: `src/vs/editor/standalone/common/themes.ts` (the `vs` and `vs_dark`
// exports) for chrome and token rules. The token half is generated from the
// captured Monaco 0.57 theme data (monaco_standalone_token_themes.dart), so the
// TextMate matching semantics equal what Monaco 0.57 renders for a TextMate
// grammar. VS Code's richer `light_vs`/`dark_vs` TextMate themes remain in
// upstream_textmate_themes.dart as optional named themes.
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
// (`string`, `keyword.flow`, `type`, …). They are used verbatim as TextMate
// selectors, which is exactly how Monaco's TokenTheme matches them against
// TextMate scope stacks (prefix matching at dot boundaries).

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/widgets.dart' show Brightness, Color, WidgetsBinding;

import '../textmate/textmate.dart'
    show IOnigLib, LanguageIdEncoder, RawGrammar, RawTheme;
import 'semi_code_view.dart';
import 'monaco_standalone_token_themes.dart';
import 'textmate_code_theme.dart';

/// A complete Monaco theme: editor chrome plus token colours.
class MonacoTheme {
  const MonacoTheme({
    required this.id,
    required this.isDark,
    this.isHighContrast = false,
    required this.semiTheme,
    required this.tokenTheme,
  });

  /// Monaco's theme id: `'vs'`, `'vs-dark'`, `'hc-black'`, `'hc-light'`, or a
  /// custom id registered through [MonacoThemes.defineTheme].
  final String id;

  /// Whether the theme belongs to the dark base (`vs-dark` / `hc-black`).
  final bool isDark;

  /// Whether the theme belongs to a high-contrast base (`hc-black` /
  /// `hc-light`), i.e. upstream's `isHighContrast(theme.type)`.
  ///
  /// Like upstream `StandaloneTheme.type`, this follows the theme's `base`:
  /// a custom theme defined on `hc-black` is high contrast even though its id
  /// is not one of the built-in ids.
  final bool isHighContrast;

  /// Background / selection / current-line colours for the editor frame.
  final SemiCodeTheme semiTheme;

  /// `rules[]` translated to a TextMate `IRawTheme`.
  final RawTheme tokenTheme;

  /// Builds the highlighter for [rawGrammar] with this theme's token colours and
  /// matching editor chrome.
  ///
  /// The caller owns the returned instance and must [TextMateCodeTheme.dispose] it.
  ///
  /// [languageId], [encodeLanguageId], [embeddedLanguages] and
  /// [isRegisteredLanguageId] are the TextMate language-id configuration
  /// forwarded to [TextMateCodeTheme.fromGrammar]:
  ///
  ///  * The grammar is compiled for [languageId] with
  ///    `encodedLanguageId = encodeLanguageId(languageId)` before tokenization,
  ///    so every host token carries that id in the 8-bit metadata language slot
  ///    — upstream `textMateTokenizationFeatureImpl.ts:300-301`
  ///    (`languageIdCodec.encodeLanguageId(languageId)`, then
  ///    `grammarFactory.createGrammar(languageId, encodedLanguageId)`).
  ///  * [embeddedLanguages] is the grammar contribution's
  ///    `{scopeName: languageId}` map; the same encoder turns each target into
  ///    its numeric id. [isRegisteredLanguageId] optionally filters out targets
  ///    that are not registered, matching upstream
  ///    `_validateGrammarDefinition` (`textMateTokenizationFeatureImpl.ts:153-166`).
  ///
  /// Defaults preserve the historical plaintext behaviour: [languageId] is
  /// `'plaintext'` (encoded to `LanguageId.PlainText = 1`) and, when
  /// [encodeLanguageId] is omitted, [TextMateCodeTheme.fromGrammar] falls back
  /// to the shared codec `Monaco.instance.languages.getEncodedLanguageId` (the
  /// same table the built-ins use: `plaintext=1`, `json=2`, …, `html=7`). A
  /// dynamic language registered on `Monaco.instance` therefore resolves
  /// through the default; a caller using its own `Monaco` facade should pass
  /// that facade's `languages.getEncodedLanguageId` (or
  /// `languageIdCodec.encodeLanguageId`) so its registrations are visible.
  /// Unknown or empty language ids encode to `0` (`LanguageId.Null`), never to
  /// plaintext.
  ///
  /// The token theme still follows the global theme ([MonacoThemes.current]);
  /// switching themes recompiles the grammar with this same language-id
  /// configuration, so the encoded language slot is preserved.
  TextMateCodeTheme textMateTheme(
    RawGrammar rawGrammar, {
    String? scopeName,
    IOnigLib? onigLib,
    String languageId = 'plaintext',
    LanguageIdEncoder? encodeLanguageId,
    Map<String, String> embeddedLanguages = const <String, String>{},
    bool Function(String languageId)? isRegisteredLanguageId,
  }) => TextMateCodeTheme.fromGrammar(
    rawGrammar: rawGrammar,
    rawTheme: tokenTheme,
    scopeName: scopeName,
    semiTheme: semiTheme,
    onigLib: onigLib,
    followGlobalTheme: true,
    languageId: languageId,
    encodeLanguageId: encodeLanguageId,
    embeddedLanguages: embeddedLanguages,
    isRegisteredLanguageId: isRegisteredLanguageId,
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
    tokenTheme: monacoVsTokenTheme,
  );

  /// 1:1: `vs_dark` (Monaco id `vs-dark`).
  static const MonacoTheme vsDark = MonacoTheme(
    id: 'vs-dark',
    isDark: true,
    semiTheme: SemiCodeTheme.vsDark,
    tokenTheme: monacoVsDarkTokenTheme,
  );

  /// 1:1: `hc-black`.
  static const MonacoTheme hcBlack = MonacoTheme(
    id: 'hc-black',
    isDark: true,
    isHighContrast: true,
    semiTheme: SemiCodeTheme.hcBlack,
    tokenTheme: monacoHcBlackTokenTheme,
  );

  /// 1:1: `hc-light`.
  static const MonacoTheme hcLight = MonacoTheme(
    id: 'hc-light',
    isDark: false,
    isHighContrast: true,
    semiTheme: SemiCodeTheme.hcLight,
    tokenTheme: monacoHcLightTokenTheme,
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
    bool inherit = true,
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

    RawTheme? token = tokenTheme;
    if (token != null && inherit) {
      token = _mergeTokenThemes(baseTheme.tokenTheme, token);
    }
    token ??= baseTheme.tokenTheme;
    // 1:1: `standaloneThemeService` writes `colors['editor.foreground']` into
    // the token theme's default rule, so unscoped text follows the theme color.
    final Color? foreground = colors['editor.foreground'];
    if (foreground != null) {
      token = _withTokenDefaultForeground(token, foreground);
    }

    final MonacoTheme theme = MonacoTheme(
      id: id,
      isDark: baseTheme.isDark,
      isHighContrast: baseTheme.isHighContrast,
      semiTheme: SemiCodeTheme.fromThemeColors(
        merged,
        fallback: baseTheme.semiTheme,
        semanticTokenColors: mergedSemantic,
      ),
      tokenTheme: token,
    );
    _themes[id] = theme;
    if (_current.value.id == id) _current.value = theme;
    return theme;
  }

  static RawTheme _mergeTokenThemes(RawTheme base, RawTheme overlay) {
    final Map<String, Object?> merged = Map<String, Object?>.of(base);
    final List<Object?> settings = <Object?>[
      ...((base['settings'] as List<Object?>?) ?? const <Object?>[]),
      ...((overlay['settings'] as List<Object?>?) ?? const <Object?>[]),
    ];
    merged['settings'] = settings;
    return merged;
  }

  static RawTheme _withTokenDefaultForeground(RawTheme theme, Color color) {
    final String hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final List<Object?> settings = List<Object?>.of(
      (theme['settings'] as List<Object?>?) ?? const <Object?>[],
    );
    if (settings.isEmpty) {
      settings.add(<String, Object?>{
        'settings': <String, Object?>{'foreground': hex},
      });
    } else if (settings.first is Map) {
      final Map<String, Object?> first = Map<String, Object?>.of(
        (settings.first as Map).cast<String, Object?>(),
      );
      final Map<String, Object?> values = Map<String, Object?>.of(
        ((first['settings'] as Map?) ?? const <String, Object?>{})
            .cast<String, Object?>(),
      );
      values['foreground'] = hex;
      first['settings'] = values;
      settings[0] = first;
    }
    final Map<String, Object?> result = Map<String, Object?>.of(theme);
    result['settings'] = settings;
    return result;
  }

  /// Equivalent of Monaco's `setTheme`: makes a registered theme current and
  /// notifies listeners, so chrome and token colors switch atomically.
  static void setTheme(String id) {
    // 1:1: an unknown theme id falls back to `vs` instead of throwing.
    final MonacoTheme theme = _themes[id] ?? vs;
    if (_current.value != theme) _current.value = theme;
  }

  // High-contrast support.
  //
  // Reference: `src/vs/editor/standalone/browser/standaloneThemeService.ts`
  // (`_autoDetectHighContrast`, `_onOSSchemeChanged`,
  // `setAutoDetectHighContrast`) and
  // `src/vs/editor/standalone/browser/toggleHighContrast/toggleHighContrast.ts`
  // (`editor.action.toggleHighContrast`).
  //
  // Upstream reads the OS state through the `(forced-colors: active)` media
  // query. Flutter exposes the equivalent as an accessibility flag, so the
  // host feeds that state in explicitly with [setHighContrastActive] (or
  // [syncHighContrastFromPlatform]); nothing here needs a `BuildContext`.

  /// Upstream `_autoDetectHighContrast`: whether a host/platform high-contrast
  /// signal switches the theme automatically. Defaults to `true`.
  static bool get autoDetectHighContrast => _autoDetectHighContrast;

  /// Upstream `(forced-colors: active)` state as last reported by the host.
  /// Remembered even while [autoDetectHighContrast] is off.
  static bool get highContrastActive => _highContrastActive;

  /// Reports the host/platform high-contrast state, e.g. from
  /// `WidgetsBindingObserver.didChangeAccessibilityFeatures` or
  /// `MediaQuery.highContrastOf(context)`.
  ///
  /// While [autoDetectHighContrast] is on this behaves like upstream
  /// `_onOSSchemeChanged`: it switches between the high-contrast and
  /// non-high-contrast theme that match the current theme's dark/light base
  /// (`vs-dark` <-> `hc-black`, `vs` <-> `hc-light`). A call that repeats the
  /// current value is a no-op, mirroring the fact that the upstream listener
  /// only fires when the media query changes.
  static void setHighContrastActive(bool active) {
    if (_highContrastActive == active) return;
    _highContrastActive = active;
    _reconcileHighContrastTheme();
  }

  /// Equivalent of upstream `setAutoDetectHighContrast`: stores the flag and
  /// immediately reconciles the current theme with [highContrastActive].
  static void setAutoDetectHighContrast(bool autoDetect) {
    _autoDetectHighContrast = autoDetect;
    _reconcileHighContrastTheme();
  }

  /// Reads Flutter's platform accessibility flag
  /// (`PlatformDispatcher.accessibilityFeatures.highContrast`) and feeds it
  /// into [setHighContrastActive].
  ///
  /// This is a `BuildContext`-free convenience for hosts: call it once after
  /// the binding is initialized and whenever accessibility features change.
  /// Returns the platform's current high-contrast flag.
  static bool syncHighContrastFromPlatform() {
    final bool active = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .highContrast;
    setHighContrastActive(active);
    return active;
  }

  static void _reconcileHighContrastTheme() {
    if (!_autoDetectHighContrast) return;
    final MonacoTheme current = _current.value;
    final bool wantsHighContrast = _highContrastActive;
    if (wantsHighContrast == current.isHighContrast) return;
    // 1:1: "switch to high contrast or non-high contrast but stick to dark or
    // light". `isDark` is true for both `vs-dark` and `hc-black`.
    final String targetId = current.isDark
        ? (wantsHighContrast ? hcBlack.id : vsDark.id)
        : (wantsHighContrast ? hcLight.id : vs.id);
    setTheme(targetId);
  }

  /// Equivalent of the `editor.action.toggleHighContrast` command.
  ///
  /// Entering high contrast saves the current theme id and switches to
  /// `hc-black` (dark base) or `hc-light` (light base). Toggling again restores
  /// the saved theme. When no theme was saved (the HC theme was selected
  /// directly or by auto-detection), the non-HC theme matching the current HC
  /// base is used, as upstream does.
  static void toggleHighContrast() {
    final MonacoTheme current = _current.value;
    if (current.isHighContrast) {
      // "We must toggle back to the integrator's theme."
      setTheme(
        _themeBeforeHighContrast ?? (current.isDark ? vsDark.id : vs.id),
      );
      _themeBeforeHighContrast = null;
    } else {
      _themeBeforeHighContrast = current.id;
      setTheme(current.isDark ? hcBlack.id : hcLight.id);
    }
  }

  /// Restores the global high-contrast state to its initial values and makes
  /// [vs] current. Registered custom themes are kept.
  @visibleForTesting
  static void resetForTesting() {
    _autoDetectHighContrast = true;
    _highContrastActive = false;
    _themeBeforeHighContrast = null;
    _current.value = vs;
  }

  /// The built-in theme matching a [Brightness].
  static MonacoTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;

  static bool _autoDetectHighContrast = true;
  static bool _highContrastActive = false;
  static String? _themeBeforeHighContrast;
}
