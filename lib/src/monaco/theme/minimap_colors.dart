// `minimap.foregroundOpacity` → `MinimapOptions.foregroundAlpha` (MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `platform/theme/common/colors/minimapColors.ts:45-47` —
//       `registerColor('minimap.foregroundOpacity', Color.fromHex('#000f'),
//         'Opacity of foreground elements rendered in the minimap. ...')`.
//     The registration default is `Color.fromHex('#000f')`.
//   * `base/common/color.ts:862-915` (`Color.Format.CSS.parseHex`) — the hex
//     parser accepts only `#RGB` (4 chars), `#RGBA` (5 chars), `#RRGGBB`
//     (7 chars) and `#RRGGBBAA` (9 chars), and `Color.fromHex` falls back to
//     `Color.red` on anything else. `'#000f'` has **five** characters, so it
//     is parsed as `#RGBA` where the alpha nibble `f` is duplicated to `ff`:
//     `#000f` is **opaque black** (`rgba(0, 0, 0, 1)`), not 6% black. (The
//     port's generated `upstream_theme_colors.dart` tables carry
//     `0xFF000000` for all four built-in themes, which is therefore correct.)
//   * `base/common/color.ts:258-260` — `Color.fromHex(hex)` is
//     `parseHex(hex) || Color.red`.
//   * `browser/viewParts/minimap/minimap.ts:166-171` —
//       `MinimapOptions._getMinimapForegroundOpacity(theme)`:
//         `const themeColor = theme.getColor(minimapForegroundOpacity);`
//         `if (themeColor) return RGBA8._clamp(Math.round(255 * themeColor.rgba.a));`
//         `return 255;`
//     It feeds `MinimapOptions.foregroundAlpha` (`:155`), which
//     `InnerMinimap._renderLines` (`:2176,2208`) forwards to `_renderLine`
//     (`:2331,2339-2349`). `_renderLine` passes it to `MinimapCharRenderer`
//     (`:2382-2385`): `renderChar` blends
//     `c = (coverage / 255) * (foregroundAlpha / 255)` of the token colour
//     over the background, and writes `max(foregroundAlpha, backgroundAlpha)`
//     as the pixel alpha; `blockRenderChar` uses `0.5 * (foregroundAlpha / 255)`.
//     Decorations / selections (`_renderDecorations*`, `_renderSelections*`)
//     keep their own theme colours and do **not** read `foregroundAlpha`.
//
// Port adaptation: the port's theme palette is the `Map<String, int>` of
// ARGB values (`SemiCodeTheme.themeColors`), so the theme's
// `minimap.foregroundOpacity` is the `0xAARRGGBB` entry under
// [kMinimapForegroundOpacityColorId]. Upstream's `Color.rgba.a` is
// `alphaByte / 255`; `Math.round(255 * alpha)` round-trips every byte
// (`round(255 * (a / 255)) == a` for the integers 0..255), so the resolved
// `foregroundAlpha` is the entry's alpha byte. A theme that omits the key
// (e.g. a hand-built `SemiCodeTheme.fromColors`, or a legacy palette whose
// map is empty) falls back to `255`, exactly like `theme.getColor(...)`
// returning `undefined` upstream.

/// Theme colour id whose **alpha** is upstream's `minimap.foregroundOpacity`
/// (`platform/theme/common/colors/minimapColors.ts:45`).
const String kMinimapForegroundOpacityColorId = 'minimap.foregroundOpacity';

/// `_getMinimapForegroundOpacity`'s fallback when the theme has no
/// `minimap.foregroundOpacity` colour: `255` (fully opaque).
const int kMinimapForegroundOpacityDefault = 255;

/// `RGBA8._clamp(Math.round(255 * alpha))` for an opacity in `[0, 1]`.
///
/// Mirrors `minimap.ts:168` literally: `Math.round(255 * themeColor.rgba.a)`
/// clamped to `0..255`. A theme table stores the alpha as an 8-bit byte, so
/// `minimapForegroundAlphaFromThemeColor(a / 255)` round-trips the byte
/// unchanged (`round(255 * (a / 255)) == a`).
int minimapForegroundAlphaFromOpacity(double alpha) =>
    (255 * alpha).round().clamp(0, 255);

/// `_getMinimapForegroundOpacity` for one theme colour entry
/// (`0xAARRGGBB`), or `255` when the theme does not define the colour.
int minimapForegroundAlphaFromThemeColor(int? argb) {
  if (argb == null) return kMinimapForegroundOpacityDefault;
  final int alphaByte = (argb >> 24) & 0xFF;
  return minimapForegroundAlphaFromOpacity(alphaByte / 255);
}

/// `_getMinimapForegroundOpacity` from a theme colour table
/// (`SemiCodeTheme.themeColors` / `MonacoTheme.semiTheme.themeColors`).
///
/// An absent `minimap.foregroundOpacity` entry (the theme never sets it)
/// yields `255`.
int minimapForegroundAlphaFromThemeColors(Map<String, int>? themeColors) =>
    minimapForegroundAlphaFromThemeColor(
      themeColors?[kMinimapForegroundOpacityColorId],
    );

/// The alpha `Color.fromHex(hex)` would produce, expressed as a `0..255`
/// `foregroundAlpha` (`minimap.ts:168`).
///
/// This is the CSS hex parser of `base/common/color.ts:862-915`:
///
///   * `#RGB` — nibbles duplicated, alpha `ff` → `255`;
///   * `#RGBA` — nibbles duplicated, alpha nibble duplicated (`f` → `ff`);
///   * `#RRGGBB` — alpha `255`;
///   * `#RRGGBBAA` — the `AA` byte;
///   * anything else (empty string, missing `#`, any other length) →
///     `Color.fromHex`'s `Color.red` fallback, opaque → `255`.
///
/// In particular `'#000f'` is `#RGBA` with `r=0, g=0, b=0, a=f→ff`, so it is
/// opaque (`255`), while `'#0000000f'` is `#RRGGBBAA` with alpha `0x0f` → `15`.
int minimapForegroundAlphaFromHex(String hex) {
  if (hex.length < 2 || hex.codeUnitAt(0) != 0x23 /* # */ ) {
    return kMinimapForegroundOpacityDefault; // Color.fromHex → Color.red
  }
  int digit(int index) {
    final int c = hex.codeUnitAt(index);
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    return 0; // `_parseHexDigit`'s default
  }

  switch (hex.length) {
    case 4: // #RGB
    case 7: // #RRGGBB
      return 255;
    case 5: // #RGBA: alpha nibble duplicated (16*a + a) / 255
      final int a = digit(4);
      return minimapForegroundAlphaFromOpacity((16 * a + a) / 255);
    case 9: // #RRGGBBAA: alpha = aa / 255
      final int a = 16 * digit(7) + digit(8);
      return minimapForegroundAlphaFromOpacity(a / 255);
    default:
      return kMinimapForegroundOpacityDefault; // Color.fromHex → Color.red
  }
}
