// Per-token minimap glyph colours (MON-F-59).
//
// Upstream reference: VS Code bfbf12b35b9 (= 1.148.0)
//
//   * `browser/viewParts/minimap/minimap.ts:2178` —
//     `const useLighterFont = tokensColorTracker.backgroundIsLight();`;
//   * `minimap.ts:2358-2385` (`InnerMinimap._renderLine`) — for every token of
//     `ViewLineData.tokens`, `const tokenColor = colorTracker.getColor(
//     tokens.getForeground(tokenIndex))` and every non-whitespace glyph is
//     rendered in that colour; spaces and tabs only advance `dx`, and reaching
//     the minimap edge stops the line (`dx > maxDx` -> `return`);
//   * `browser/viewParts/minimap/minimapCharRenderer.ts:22-24,50` — the
//     "normal" glyph bitmap is softened by `12/15`, the light-background
//     ("lighter font") bitmap by `50/60`;
//     `useLighterFont ? this.charDataLight : this.charDataNormal`;
//   * `common/viewModel/viewModelImpl.ts:933-940` -> `viewModelLines.ts:768-771,
//     1243-1255` — `ViewLineData.tokens = lineTokens.inflate()` from
//     `model.tokenization.getLineTokens(lineNumber)`, so each token carries the
//     packed `EncodedTokenAttributes` foreground colorId
//     (`common/encodedTokenAttributes.ts:29-33,169-175`).
//
// Port adaptation. The port's `TokenizedToken` carries textual `type`/`scope`
// (`keyword` + `keyword.ts`) instead of packed `EncodedTokenAttributes`, so
// there is no `tokens.getForeground(tokenIndex)` to read. This helper recovers
// the colour id the way a painted token gets its colour: it matches the token
// scope against the token-theme trie (`textmate/theme.dart` `Theme.match`, the
// same rules `SyntaxHighlighter` paints with), takes that theme's foreground
// colour, and maps it to the id of the same colour in the tracker's colour
// table (`TokenizationRegistry.getColorMap()`), because the minimap paints
// with `MinimapTokensColorTracker.getColor(id)`.
//
// For the built-in/global themes this is exact: `Theme.getColorMap()` is the
// table the editor mirrors into the registry
// (`SemiCodeEditor._syncHighlighterTokenColorMap`), so the looked-up id is the
// id the TextMate tokenizer would have packed. For a caller-owned highlighter
// whose colour table differs, the colour is matched by hex value; if that
// colour is not in the tracker's table the token falls back to the table's
// DefaultForeground entry. Scope matching is a port-only derivation; the real
// remaining gap is that `ModelLineTokens`/`TokenizedToken` does not carry
// encoded token metadata (recorded under MON-F-59).

import '../language/tokenization/tokenization_types.dart';
import '../textmate/textmate.dart'
    show RawTheme, ScopeStack, Theme, ThemeStyleAttributes;
import 'minimap_tokens_color_tracker.dart'
    show ColorId, MinimapTokensColorTracker;
import 'monaco_builtin_themes.dart' show MonacoThemes;

/// Resolves a port [TokenizedToken]'s foreground colour to an id in a
/// [MinimapTokensColorTracker]'s colour table.
///
/// Upstream reads the id straight from the token's encoded metadata
/// (`LineTokens.getForeground`, `minimap.ts:2346`); the port derives it from
/// the token scope through the TextMate theme (see the file header).
class MinimapTokenColorResolver {
  MinimapTokenColorResolver({
    required this.theme,
    required List<String?>? colorMap,
  }) : colorMap = colorMap ?? const <String?>[];

  /// Resolver for [tracker], using [tokenTheme] (the global theme's token
  /// rules when omitted).
  ///
  /// The parsed [Theme] is cached per [RawTheme] identity, because the theme
  /// trie is rebuilt from the raw rules only when the theme itself changes
  /// (a repaint of the same theme must not re-parse it).
  factory MinimapTokenColorResolver.forTracker(
    MinimapTokensColorTracker tracker, {
    RawTheme? tokenTheme,
  }) {
    final RawTheme raw = tokenTheme ?? MonacoThemes.currentTheme.tokenTheme;
    return MinimapTokenColorResolver(
      theme: themeFor(raw),
      colorMap: tracker.colorMap,
    );
  }

  /// The parsed theme for [rawTheme], cached by identity.
  static Theme themeFor(RawTheme rawTheme) =>
      _themes[rawTheme] ??= Theme.createFromRawTheme(rawTheme);

  static final Expando<Theme> _themes = Expando<Theme>('minimapTokenTheme');

  /// The theme matched against a token's scope.
  final Theme theme;

  /// The tracker colour table (`MinimapTokensColorTracker.colorMap`) the
  /// returned ids index; empty when the tracker has no table.
  final List<String?> colorMap;

  /// The tracker colour id for [token].
  ///
  /// Uses [TokenizedToken.scope] when present (`keyword.ts`,
  /// `string.key.json`, ...); a token constructed only with `type` falls back
  /// to `type`, and unscoped text (`type: 'text'`, empty scope) resolves
  /// through the theme defaults (`Theme.match(null)`), like upstream's
  /// initial scope stack.
  ///
  /// Never returns `null`: when the theme has no usable foreground colour (no
  /// matching rule and no default foreground) the tracker's
  /// [ColorId.defaultForeground] slot is returned.
  int colorIdForToken(TokenizedToken token) {
    final String scope = token.scope.isNotEmpty
        ? token.scope
        : (token.type == 'text' ? '' : token.type);
    return colorIdForScope(scope);
  }

  /// The tracker colour id for a token scope, or for unscoped text when
  /// [scope] is empty.
  int colorIdForScope(String scope) {
    final ThemeStyleAttributes? matched = scope.isEmpty
        ? theme.match(null)
        : theme.match(ScopeStack.pushList(null, <String>[scope]));
    int foregroundId = matched?.foregroundId ?? 0;
    if (foregroundId == 0) {
      // A rule that sets no foreground (or no matching rule at all) inherits
      // the parent scope's foreground; at the top of the stack that is the
      // theme's default foreground
      // (`AttributedScopeStack.acceptOverwrite` skips colour id 0).
      foregroundId = theme.getDefaults().foregroundId;
    }
    if (foregroundId > 0) {
      final List<String?> themeColors = theme.getColorMap();
      if (foregroundId < themeColors.length) {
        final String? hex = themeColors[foregroundId];
        if (hex != null) {
          for (int id = 1; id < colorMap.length; id++) {
            final String? candidate = colorMap[id];
            if (candidate != null && _sameColorHex(candidate, hex)) {
              return id;
            }
          }
        }
      }
    }
    // No colour for the scope, or the theme's colour is not in the tracker's
    // table: use that table's DefaultForeground slot. (A table too short for
    // that slot resolves to RGBA8.Empty via `getColor`.)
    return ColorId.defaultForeground;
  }

  /// Colour equality by value, ignoring case and `#RGB[A]`/`#RRGGBB[AA]`
  /// shorthand differences (the theme table may come from a different source
  /// than the registry table).
  static bool _sameColorHex(String a, String b) {
    final String left = _normalizeHex(a);
    final String right = _normalizeHex(b);
    return left.isNotEmpty && left == right;
  }

  static String _normalizeHex(String hex) {
    String body = hex.startsWith('#') ? hex.substring(1) : hex;
    body = body.toLowerCase();
    if (body.length == 3 || body.length == 4) {
      final StringBuffer expanded = StringBuffer();
      for (int i = 0; i < body.length; i++) {
        expanded
          ..write(body[i])
          ..write(body[i]);
      }
      body = expanded.toString();
    }
    return body;
  }
}
