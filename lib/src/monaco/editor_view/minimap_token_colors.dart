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
// that colour id the way a painted token gets its colour: it matches the token
// scope against the token-theme trie (`textmate/theme.dart` `Theme.match`, the
// same rules `SyntaxHighlighter` paints with) and takes the theme rule's
// `foregroundId`. The minimap then paints with
// `MinimapTokensColorTracker.getColor(id)`.
//
// That id is exactly the id the TextMate tokenizer would have packed into the
// token metadata, and it indexes the registry's colour table directly. The
// registry table is `Theme.getColorMap()` or a colour-map override
// (`standaloneThemeService.ts:404,415`). An override replaces the table at the
// *same ids* — it does not renumber tokens — so the theme's `foregroundId`
// must be used as-is, not looked up by colour value: after
// `monaco.languages.setColorMap` / `MonacoThemeService.setColorMapOverride`,
// `tracker.getColor(themeId)` returns the override colour for that id, exactly
// like upstream `colorTracker.getColor(tokens.getForeground(tokenIndex))`
// (`minimap.ts:2359-2360`). A colour-hex lookup would miss changed colours and
// paint the wrong token when the override's DefaultForeground differs.
//
// The colour-hex search below is only a port fallback for a tracker table that
// is *not* indexed by this theme's ids (a shorter/foreign table, e.g. a
// caller-supplied `tokenTheme` that does not belong to the registry table):
// if the id does not index [MinimapTokenColorResolver.colorMap], the theme's
// hex is searched for elsewhere in the table; if it is absent the token falls
// back to the table's DefaultForeground entry. Scope matching is a port-only
// derivation; the real remaining gap is that
// `ModelLineTokens`/`TokenizedToken` does not carry encoded token metadata
// (recorded under MON-F-59).
//
// The theme matched against a token scope need not be the global theme:
// `SemiCodeEditor` passes the highlighter's compiled theme provider
// (`SyntaxHighlighter.tokenThemeProvider`, the grammar's resolved `Theme`
// behind `Grammar.themeProvider`) and its theme colour table through
// `MinimapTokenColorResolver.forThemeProvider` / `forTracker(
// tokenThemeProvider: ...)`, so a custom `TextMateCodeTheme`'s token rules
// (and the ids it assigns to its own colour table) drive the minimap exactly
// as they drive the painted code. `tokenTheme` / the global
// `MonacoThemes.currentTheme.tokenTheme` remain the fallback when no custom
// highlighter is supplied.

import '../language/tokenization/tokenization_types.dart';
import '../textmate/textmate.dart'
    show IThemeProvider, RawTheme, ScopeStack, Theme, ThemeStyleAttributes;
import 'minimap_tokens_color_tracker.dart'
    show ColorId, MinimapTokensColorTracker;
import 'monaco_builtin_themes.dart' show MonacoThemes;

/// Adapts a parsed [Theme] to [IThemeProvider] so the resolver can share one
/// scope-matching path for a re-parsed `RawTheme` and a highlighter's compiled
/// token theme.
class _ThemeScopeProvider implements IThemeProvider {
  _ThemeScopeProvider(this._theme);

  final Theme _theme;

  @override
  ThemeStyleAttributes? themeMatch(ScopeStack scopePath) =>
      _theme.match(scopePath);

  @override
  ThemeStyleAttributes getDefaults() => _theme.getDefaults();
}

/// Resolves a port [TokenizedToken]'s foreground colour to an id in a
/// [MinimapTokensColorTracker]'s colour table.
///
/// Upstream reads the id straight from the token's encoded metadata
/// (`LineTokens.getForeground`, `minimap.ts:2346`); the port derives it from
/// the token scope through the TextMate theme (see the file header).
class MinimapTokenColorResolver {
  MinimapTokenColorResolver({
    required Theme theme,
    required List<String?>? colorMap,
  }) : _scopeProvider = _ThemeScopeProvider(theme),
       themeColorMap = theme.getColorMap(),
       colorMap = colorMap ?? const <String?>[];

  /// Resolver using an already-compiled token theme provider (the grammar's
  /// `themeProvider`, `IThemeProvider.themeMatch` /
  /// `IThemeProvider.getDefaults`) instead of re-parsing a [RawTheme].
  ///
  /// `SemiCodeEditor` passes its caller-owned highlighter's parsed token theme
  /// this way, so the minimap resolves scopes against the *custom*
  /// `TextMateCodeTheme` the code is painted with, not only the global
  /// `MonacoThemes.currentTheme.tokenTheme` (the port's `RawTheme` is not
  /// retained by `TextMateCodeTheme`; the highlighter's grammar keeps the
  /// parsed theme provider). [themeColorMap] is the highlighter's own colour
  /// table, used only by the foreign-table hex fallback below.
  MinimapTokenColorResolver.forThemeProvider({
    required IThemeProvider themeProvider,
    required List<String?>? colorMap,
    this.themeColorMap,
  }) : _scopeProvider = themeProvider,
       colorMap = colorMap ?? const <String?>[];

  /// Resolver for [tracker], using [tokenTheme] (the global theme's token
  /// rules when omitted), or [tokenThemeProvider] when the caller has an
  /// already-compiled token theme (e.g. a custom highlighter's grammar).
  ///
  /// The parsed [Theme] is cached per [RawTheme] identity, because the theme
  /// trie is rebuilt from the raw rules only when the theme itself changes
  /// (a repaint of the same theme must not re-parse it).
  factory MinimapTokenColorResolver.forTracker(
    MinimapTokensColorTracker tracker, {
    RawTheme? tokenTheme,
    IThemeProvider? tokenThemeProvider,
    List<String?>? themeColorMap,
  }) {
    if (tokenThemeProvider != null) {
      return MinimapTokenColorResolver.forThemeProvider(
        themeProvider: tokenThemeProvider,
        colorMap: tracker.colorMap,
        themeColorMap: themeColorMap,
      );
    }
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

  /// The token theme matched against a token's scope.
  final IThemeProvider _scopeProvider;

  /// The theme's own colour table for the foreign-table hex fallback, or null
  /// when the resolver was built from a highlighter without its theme table.
  final List<String?>? themeColorMap;

  /// The tracker colour table (`MinimapTokensColorTracker.colorMap`) the
  /// returned ids index; empty when the tracker has no table.
  final List<String?> colorMap;

  /// The tracker colour id for [token].
  ///
  /// Uses [TokenizedToken.scope] when present (`keyword.ts`,
  /// `string.key.json`, ...); a token constructed only with `type` falls back
  /// to `type`, and unscoped text (`type: 'text'`, empty scope) resolves
  /// through the theme defaults (`IThemeProvider.getDefaults()`; the parsed
  /// `Theme.match(null)` path), like upstream's initial scope stack.
  ///
  /// The returned id is the TextMate token theme's foreground id
  /// (`EncodedTokenAttributes.getForeground`'s value upstream), so it indexes
  /// the registry table — the theme table or the active colour-map override —
  /// directly. Never returns `null`: when the theme has no usable foreground
  /// colour (no matching rule and no default foreground) the tracker's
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
        ? _scopeProvider.getDefaults()
        : _scopeProvider.themeMatch(
            ScopeStack.pushList(null, <String>[scope])!,
          );
    int foregroundId = matched?.foregroundId ?? 0;
    if (foregroundId == 0) {
      // A rule that sets no foreground (or no matching rule at all) inherits
      // the parent scope's foreground; at the top of the stack that is the
      // theme's default foreground
      // (`AttributedScopeStack.acceptOverwrite` skips colour id 0).
      foregroundId = _scopeProvider.getDefaults().foregroundId;
    }
    if (foregroundId > 0) {
      // Upstream `tokens.getForeground(tokenIndex)` is the token theme's colour
      // id; `TokenizationRegistry.getColorMap()` (theme table, or the override
      // installed by `standaloneThemeService.ts:404,415`) is indexed by it.
      // Use the id directly whenever the tracker table has that slot: an
      // override replaces the table at the same ids while keeping the token
      // metadata unchanged, so colour lookups follow the override.
      if (foregroundId < colorMap.length) return foregroundId;

      // Port fallback for a tracker table whose ids are not this theme's:
      // locate the same colour by hex value. (Not reached for a normal
      // theme/override table at this id.)
      final List<String?>? themeColors = themeColorMap;
      if (themeColors != null && foregroundId < themeColors.length) {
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
