// Standalone theme-service colour-map override (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `editor/standalone/browser/standaloneThemeService.ts:237,260`:
//     `private _colorMapOverride: Color[] | null` initialised to `null`;
//   * `:337-340`:
//     `setColorMapOverride(colorMapOverride: Color[] | null)` stores it and
//     calls `this._updateThemeOrColorMap()`;
//   * `:382-416` `_updateThemeOrColorMap`:
//       `const colorMap = this._colorMapOverride || this._theme.tokenTheme.getColorMap();`
//       `TokenizationRegistry.setColorMap(colorMap);` (unconditionally, then
//       fires `_onColorThemeChange`).
//   * `editor/standalone/browser/standaloneLanguages.ts:370-386` is the public
//     `monaco.languages.setColorMap(colorMap: string[] | null)` (`src/vs/monaco.d.ts:6788`,
//     in the `languages` namespace): it builds
//       `const result: Color[] = [null!];` then
//       `result[i] = Color.fromHex(colorMap[i])` for `i = 1..len-1`
//     and calls `standaloneThemeService.setColorMapOverride(result)`; `null`
//     clears the override.
//   * `base/common/color.ts:258-260` (`Color.fromHex` = `parseHex(hex) ||
//     Color.red`), `:862-911` (`parseHex`: `#RGB`, `#RGBA`, `#RRGGBB`,
//     `#RRGGBBAA`; `_parseHexDigit` maps an unknown character to 0), `:594`
//     (`Color.red` = `#FF0000`), `:646-652` (`formatHexA(color, compact)`).
//
// Port adaptation: the port has no global `TokenizationRegistry`; each
// `Monaco` facade owns a `LanguageTokenizationRegistry`, and each facade
// follows the standalone-global theme (`MonacoThemes.current`) as wired in
// wave124. Upstream's `_colorMapOverride` lives on the single standalone
// theme service, so here it is standalone-global state too: every live facade
// recomputes `override ?? theme table` when the override changes, and a
// facade constructed while an override is active starts from that override.
// Upstream stores `Color[]`; the port's registry table is `List<String?>`
// (`Theme.getColorMap()` is uppercase `#RRGGBB[AA]` with a null at index 0),
// so the override is stored in that same table form.

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../editor_view/monaco_builtin_themes.dart' show MonacoTheme;
import '../textmate/textmate.dart' show Theme;

/// Standalone-global token colour-map override: the port counterpart of
/// `StandaloneThemeService._colorMapOverride` (`standaloneThemeService.ts:237`)
/// and `monaco.languages.setColorMap` (`standaloneLanguages.ts:370-386`).
///
/// The effective registry table is
/// `override ?? Theme.createFromRawTheme(currentTheme.tokenTheme).getColorMap()`
/// (`standaloneThemeService.ts:404`). `Monaco` facades install it at
/// construction and re-install it on every `MonacoThemes.current` change and
/// every override change; see `Monaco._applyThemeTokenColorMap`.
abstract final class MonacoThemeService {
  /// `_colorMapOverride`: the active override table, or `null` when the
  /// current theme's table is in use. Unmodifiable snapshot; index 0 is the
  /// null "no colour" sentinel like every `TokenizationRegistry` colour map.
  static List<String?>? get colorMapOverride => _colorMapOverride;
  static List<String?>? _colorMapOverride;

  /// 1:1: `StandaloneThemeService.setColorMapOverride(colorMapOverride)` /
  /// `IStandaloneThemeService.setColorMapOverride` (`standaloneThemeService.ts:337-340`,
  /// `standalone/common/standaloneTheme.ts:40`).
  ///
  /// The argument is the already-converted table (upstream `Color[]`; the
  /// port's `List<String?>`). This is the lower-level service setter:
  /// [`setColorMap`] is the string-map conversion used by
  /// `monaco.languages.setColorMap`. `null` clears the override.
  ///
  /// Like upstream, every call re-runs `_updateThemeOrColorMap`: listeners
  /// (the `Monaco` facades) are notified even when the same table is stored
  /// again, and each re-installs the effective table on its registry, which
  /// fires `changedColorMap: true` unconditionally
  /// (`tokenizationRegistry.ts:95-101` has no equality check).
  static void setColorMapOverride(List<String?>? colorMapOverride) {
    _colorMapOverride = colorMapOverride == null
        ? null
        : List<String?>.unmodifiable(colorMapOverride);
    _notifyListeners();
  }

  /// 1:1: `monaco.languages.setColorMap(colorMap: string[] | null)`
  /// (`standaloneLanguages.ts:374-385`, `monaco.d.ts:6788`).
  ///
  /// ```ts
  /// const result: Color[] = [null!];
  /// for (let i = 1, len = colorMap.length; i < len; i++) {
  ///   result[i] = Color.fromHex(colorMap[i]);
  /// }
  /// standaloneThemeService.setColorMapOverride(result);
  /// ```
  ///
  /// * `null` clears the override (`setColorMapOverride(null)`), so the
  ///   current theme's table is re-installed; it does not leave an empty
  ///   override behind.
  /// * An empty list (or a one-element list) is still a truthy value upstream,
  ///   so it installs a one-slot `[null]` override rather than clearing:
  ///   `getColorMap()` becomes `[null]` and `getDefaultBackground()` `null`.
  /// * Index 0 of [colorMap] is ignored (the result always has `null` there).
  /// * Entries from index 1 are parsed by the `Color.fromHex` equivalent:
  ///   `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA` are accepted, with invalid
  ///   hex digits inside one of those shapes read as 0 and any other shape
  ///   (including an empty string or a missing `#`) falling back to
  ///   `Color.red` = `#FF0000`. The result is canonical uppercase
  ///   `#RRGGBB` when opaque and `#RRGGBBAA` otherwise, matching the port's
  ///   `Theme.getColorMap()` (`ColorMap.getId` uppercases; upstream
  ///   `Color` objects are rendered from `formatHexA(color, compact: true)`).
  ///
  /// Port tolerance: the Dart signature accepts `List<String?>` (the port's
  /// table shape), so a `null` slot after index 0 is preserved as a
  /// "no colour" entry of the override table; upstream `Color.fromHex(null)`
  /// would throw. Index 0 is always the null sentinel regardless of the
  /// input's first entry.
  static void setColorMap(List<String?>? colorMap) {
    if (colorMap == null) {
      setColorMapOverride(null);
      return;
    }
    final List<String?> result = List<String?>.filled(
      colorMap.isEmpty ? 1 : colorMap.length,
      null,
    );
    for (int i = 1; i < colorMap.length; i++) {
      final String? value = colorMap[i];
      result[i] = value == null ? null : canonicalHexColor(value);
    }
    setColorMapOverride(result);
  }

  /// `this._theme.tokenTheme.getColorMap()` (`standaloneThemeService.ts:404`):
  /// the colour table compiled from [theme]'s token theme, as the port's
  /// `List<String?>`.
  static List<String?> themeColorMapFor(MonacoTheme theme) =>
      Theme.createFromRawTheme(theme.tokenTheme).getColorMap();

  /// `_updateThemeOrColorMap`'s table choice
  /// (`standaloneThemeService.ts:404`):
  /// `this._colorMapOverride || this._theme.tokenTheme.getColorMap()`.
  ///
  /// Note the upstream truthiness: an empty override list would also be
  /// "truthy" in JS (arrays are objects), and the port's override is never
  /// null-vs-empty ambiguous because `setColorMap([])` stores `[null]`.
  static List<String?> colorMapFor(MonacoTheme theme) =>
      _colorMapOverride ?? themeColorMapFor(theme);

  /// 1:1: `Color.fromHex` + `Color.Format.CSS.formatHexA(color, true)`
  /// (`base/common/color.ts:258-260,646-652,862-911`) in the port's canonical
  /// uppercase table form.
  ///
  /// Supported shapes are `#RGB`, `#RGBA`, `#RRGGBB` and `#RRGGBBAA`. For a
  /// supported shape, a character that is not a hex digit contributes 0
  /// (`_parseHexDigit`'s default branch); any other length or a missing `#`
  /// makes `parseHex` return null, which `Color.fromHex` turns into
  /// `Color.red` (`#FF0000`). `#RGB`/`#RGBA` expand each digit to `dd`, and
  /// opaque colours drop the alpha pair (`#RRGGBB`), transparent ones keep
  /// `#RRGGBBAA`.
  ///
  /// Exposed for tests and for callers building an override table by hand;
  /// [`setColorMap`] applies it to entries from index 1.
  static String canonicalHexColor(String hex) {
    final int length = hex.length;
    int r;
    int g;
    int b;
    int a;
    if (length == 0 || hex.codeUnitAt(0) != 0x23 /* # */ ) {
      // `parseHex`: invalid colour -> `Color.fromHex` falls back to Color.red.
      return '#FF0000';
    }
    switch (length) {
      case 7: // #RRGGBB
        r = _hexPair(hex, 1);
        g = _hexPair(hex, 3);
        b = _hexPair(hex, 5);
        a = 0xFF;
      case 9: // #RRGGBBAA
        r = _hexPair(hex, 1);
        g = _hexPair(hex, 3);
        b = _hexPair(hex, 5);
        a = _hexPair(hex, 7);
      case 4: // #RGB
        r = _hexDigit(hex.codeUnitAt(1)) * 0x11;
        g = _hexDigit(hex.codeUnitAt(2)) * 0x11;
        b = _hexDigit(hex.codeUnitAt(3)) * 0x11;
        a = 0xFF;
      case 5: // #RGBA
        r = _hexDigit(hex.codeUnitAt(1)) * 0x11;
        g = _hexDigit(hex.codeUnitAt(2)) * 0x11;
        b = _hexDigit(hex.codeUnitAt(3)) * 0x11;
        a = _hexDigit(hex.codeUnitAt(4)) * 0x11;
      default:
        // `parseHex` returns null for any other length -> Color.red.
        return '#FF0000';
    }
    final String rgb = '${_twoDigitHex(r)}${_twoDigitHex(g)}${_twoDigitHex(b)}';
    return a == 0xFF ? '#$rgb' : '#$rgb${_twoDigitHex(a)}';
  }

  /// `_parseHexDigit` (`color.ts:913-940`): an unknown character yields 0.
  static int _hexDigit(int charCode) {
    if (charCode >= 0x30 && charCode <= 0x39) return charCode - 0x30;
    if (charCode >= 0x61 && charCode <= 0x66) return charCode - 0x61 + 10;
    if (charCode >= 0x41 && charCode <= 0x46) return charCode - 0x41 + 10;
    return 0;
  }

  static int _hexPair(String hex, int offset) =>
      (_hexDigit(hex.codeUnitAt(offset)) << 4) |
      _hexDigit(hex.codeUnitAt(offset + 1));

  static String _twoDigitHex(int value) =>
      value.toRadixString(16).padLeft(2, '0').toUpperCase();

  static final List<void Function()> _listeners = <void Function()>[];

  /// Registers [listener] for override changes (`setColorMapOverride`,
  /// including `setColorMap` and clears). A `Monaco` facade uses this to
  /// mirror its registry table like it follows `MonacoThemes.current`.
  static void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  /// Removes a listener added with [addListener] (no-op if absent).
  static void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  static void _notifyListeners() {
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
  }

  /// Clears the override and notifies listeners so live facades return to the
  /// current theme's table. Test helper: upstream's override belongs to the
  /// singleton standalone environment, which tests recreate instead of reset.
  @visibleForTesting
  static void resetForTesting() {
    if (_colorMapOverride == null) return;
    setColorMapOverride(null);
  }
}
