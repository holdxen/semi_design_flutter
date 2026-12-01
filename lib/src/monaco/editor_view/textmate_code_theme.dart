// Convenience: grammar + theme → `SyntaxHighlighter`, in one call.
//
// `textmate` needs a grammar, a theme, and a regex engine, and assembling those by
// hand is four objects and a colour map. This file is the one-stop entry point the
// rest of the app uses, so a caller writes:
//
// ```dart
// final TextMateCodeTheme tm = await TextMateCodeTheme.load(language: 'dart');
// SemiCodeView(text: code, highlighter: tm.highlighter, theme: tm.semiTheme)
// ```
//
// What it deliberately does not do: fetch grammars from the network or ship a
// registry of them. Grammar files are ~100KB each and which ones an app wants is its
// decision; `TextMateCodeTheme.fromGrammar` takes the already-parsed map.

import 'dart:convert';
import 'dart:ui' show Color;

import '../textmate/textmate.dart';
import 'semi_code_view.dart';
import 'syntax_highlighter.dart';

/// A grammar, a theme, and the highlighter that joins them.
///
/// Instances are immutable except for the highlighter's internal cache, which is why
/// [dispose] exists: the grammar holds compiled scanners that wrap native-ish
/// resources in a real engine.
class TextMateCodeTheme {
  TextMateCodeTheme._({
    required Grammar grammar,
    required SyncRegistry registry,
    required this.semiTheme,
    required this.colorMap,
  })  : _grammar = grammar,
        _registry = registry,
        highlighter = SyntaxHighlighter(
          grammar: grammar,
          colorMap: registry.getColorMap(),
          defaultForeground: _argbOf(registry.getDefaults().foregroundId,
              registry.getColorMap(), _fallbackForeground),
        );

  /// Builds a theme from an already-parsed grammar and theme.
  ///
  /// [rawGrammar] comes from `parseRawGrammar`; [rawTheme] from `jsonDecode` or
  /// `parseRawGrammar` (a `.tmTheme` plist works, since it is just a dictionary).
  ///
  /// [semiTheme] supplies the editor chrome colours (background, gutter, selection).
  /// When omitted, a palette is derived from the TextMate theme's own default
  /// foreground/background, so the editor frame matches the code.
  factory TextMateCodeTheme.fromGrammar({
    required RawGrammar rawGrammar,
    required RawTheme rawTheme,
    String? scopeName,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
  }) {
    final String scope = scopeName ?? rawScopeName(rawGrammar);
    final Theme theme = Theme.createFromRawTheme(rawTheme);

    final SyncRegistry registry =
        SyncRegistry(theme, onigLib ?? const OnigurumaDartOnigLib());
    registry.addGrammar(rawGrammar);

    final Grammar? grammar = registry.grammarForScopeName(scope, 1);
    if (grammar == null) {
      throw StateError('Grammar for scope "$scope" could not be compiled');
    }

    final List<String?> colorMap = registry.getColorMap();
    final ThemeStyleAttributes defaults = theme.getDefaults();
    final int background = _argbOf(
        defaults.backgroundId, colorMap, 0xFFFFFFFF);
    final int foreground = _argbOf(
        defaults.foregroundId, colorMap, 0xFF000000);

    return TextMateCodeTheme._(
      grammar: grammar,
      registry: registry,
      semiTheme: semiTheme ?? SemiCodeTheme.fromColors(background, foreground),
      colorMap: colorMap,
    );
  }

  /// Builds a theme from grammar and theme *files*.
  ///
  /// [grammarPath] decides the parser by extension (`.json` vs plist); [themePath]
  /// likewise. Both are read synchronously — this runs once at startup, and making it
  /// async would push an `await` into every caller for no benefit.
  factory TextMateCodeTheme.fromFiles({
    required String grammarText,
    required String grammarPath,
    required String themeText,
    required String themePath,
    String? scopeName,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
  }) =>
      TextMateCodeTheme.fromGrammar(
        rawGrammar: parseRawGrammar(grammarText, grammarPath),
        rawTheme: parseRawGrammar(themeText, themePath),
        scopeName: scopeName,
        semiTheme: semiTheme,
        onigLib: onigLib,
      );

  /// Builds a theme from a JSON grammar and JSON theme.
  factory TextMateCodeTheme.fromJson({
    required String grammarJson,
    required String themeJson,
    String? scopeName,
    SemiCodeTheme? semiTheme,
    IOnigLib? onigLib,
  }) =>
      TextMateCodeTheme.fromGrammar(
        rawGrammar: parseRawGrammar(grammarJson, 'grammar.json'),
        rawTheme: jsonDecode(themeJson) as RawTheme,
        scopeName: scopeName,
        semiTheme: semiTheme,
        onigLib: onigLib,
      );

  final Grammar _grammar;
  final SyncRegistry _registry;

  /// The highlighter to pass to `SemiCodeView.highlighter`.
  final SyntaxHighlighter highlighter;

  /// The editor chrome palette matching this grammar theme.
  final SemiCodeTheme semiTheme;

  /// The theme's colour table, index 0 being the "no colour" sentinel.
  final List<String?> colorMap;

  /// The scope name this theme highlights.
  String get scopeName => _grammar.scopeName;

  /// Releases compiled scanners.
  void dispose() => _registry.dispose();

  /// The foreground colour the theme assigns to [scopePath], or null.
  ///
  /// A convenience for callers that want to style a gutter or an overlay the same way
  /// the code is styled. Builds the scope stack itself.
  Color? colorForScope(List<String> scopePath) {
    final ScopeStack? stack = _stackOf(scopePath);
    if (stack == null) return null;
    final ThemeStyleAttributes? attributes =
        _grammar.themeProvider.themeMatch(stack);
    if (attributes == null) return null;

    final int id = attributes.foregroundId;
    if (id <= 0 || id >= colorMap.length) return null;
    final String? hex = colorMap[id];
    if (hex == null) return null;
    return Color(_argbOf(id, colorMap, _fallbackForeground));
  }

  static ScopeStack? _stackOf(List<String> scopePath) {
    ScopeStack? stack;
    for (final String scope in scopePath) {
      stack = stack == null ? ScopeStack(null, scope) : stack.push(scope);
    }
    return stack;
  }

  static const int _fallbackForeground = 0xFF000000;

  /// Resolves a colour id to ARGB, falling back when the id is unset.
  ///
  /// Colour id 0 is the "no colour" sentinel and the table's index 0 is null, so the
  /// fallback covers both the sentinel and a malformed theme.
  static int _argbOf(int colorId, List<String?> colorMap, int fallback) {
    if (colorId <= 0 || colorId >= colorMap.length) return fallback;
    final String? hex = colorMap[colorId];
    if (hex == null) return fallback;
    return _parseHex(hex) ?? fallback;
  }

  /// `#rgb` / `#rgba` / `#rrggbb` / `#rrggbbaa` to ARGB.
  static int? _parseHex(String hex) {
    if (hex.isEmpty || hex.codeUnitAt(0) != 0x23) return null;
    final String body = hex.substring(1);
    int digit(int i) {
      final int c = body.codeUnitAt(i);
      if (c >= 0x30 && c <= 0x39) return c - 0x30;
      if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
      if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
      return -1;
    }

    switch (body.length) {
      case 3:
        final int r = digit(0), g = digit(1), b = digit(2);
        if (r < 0 || g < 0 || b < 0) return null;
        return 0xFF000000 | (r << 20) | (r << 16) | (g << 12) | (g << 8) |
            (b << 4) | b;
      case 4:
        final int r = digit(0), g = digit(1), b = digit(2), a = digit(3);
        if (r < 0 || g < 0 || b < 0 || a < 0) return null;
        return (a << 28) | (a << 24) | (r << 20) | (r << 16) | (g << 12) |
            (g << 8) | (b << 4) | b;
      case 6:
        final int rgb = int.tryParse(body, radix: 16) ?? -1;
        return rgb < 0 ? null : 0xFF000000 | rgb;
      case 8: // #rrggbbaa — alpha is the low pair in the string, the high byte in ARGB.
        final int rgb = int.tryParse(body.substring(0, 6), radix: 16) ?? -1;
        final int a = int.tryParse(body.substring(6), radix: 16) ?? -1;
        if (rgb < 0 || a < 0) return null;
        return (a << 24) | rgb;
      default:
        return null;
    }
  }
}
