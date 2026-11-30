import 'dart:ui' show Color;

import '../../../src/monaco/editor/standalone/common/standalone_theme.dart'
    show IStandaloneThemeData;
import '../../../src/monaco/editor/standalone/common/themes.dart'
    show vs, vs_dark;
import '../../../src/monaco/editor/common/languages/supports/tokenization.dart'
    show ITokenThemeRule;

import '../controller/monaco_theme.dart';

/// Bridges Monaco's real standalone themes (`vs` / `vs-dark` from the 1:1 ported
/// engine) into the Flutter [MonacoTheme], including token colors.
class MonacoThemeBridge {
  const MonacoThemeBridge._();

  static MonacoTheme light() => fromStandalone(vs);
  static MonacoTheme dark() => fromStandalone(vs_dark);

  static MonacoTheme fromStandalone(IStandaloneThemeData data) {
    final bool light = data.base == 'vs' || data.base == 'hc-light';
    final Map<String, String> colors = data.colors;

    Color? get(String id) => _parseColor(colors[id]);

    final Color background =
        get('editor.background') ?? (light ? const Color(0xFFFFFFFF) : const Color(0xFF1E1E1E));
    final Color foreground =
        get('editor.foreground') ?? (light ? const Color(0xFF000000) : const Color(0xFFD4D4D4));

    // Token colors from theme rules (scope → colour).
    final Map<String, Color> tokenColors = <String, Color>{};
    for (final ITokenThemeRule rule in data.rules) {
      final String? fg = rule.foreground;
      if (rule.token.isEmpty || fg == null) continue;
      final Color? c = _parseColor(fg);
      if (c != null) tokenColors[rule.token] = c;
    }

    return MonacoTheme(
      background: background,
      foreground: foreground,
      lineNumberForeground:
          get('editorLineNumber.foreground') ?? foreground.withValues(alpha: 0.5),
      gutterBackground: background,
      cursor: get('editorCursor.foreground') ?? foreground,
      selection:
          get('editor.selectionBackground') ?? foreground.withValues(alpha: 0.25),
      activeLine:
          get('editor.lineHighlightBackground') ?? foreground.withValues(alpha: 0.04),
      findMatch: const Color(0x55FFD700),
      findMatchCurrent: const Color(0x99FF9632),
      indentGuide:
          get('editorIndentGuide.background1') ?? foreground.withValues(alpha: 0.15),
      bracketMatch: const Color(0x5533AAFF),
      tokenKeyword:
          tokenColors['keyword'] ?? (light ? const Color(0xFF0000FF) : const Color(0xFF569CD6)),
      tokenString:
          tokenColors['string'] ?? (light ? const Color(0xFFA31515) : const Color(0xFFCE9178)),
      tokenComment:
          tokenColors['comment'] ?? (light ? const Color(0xFF008000) : const Color(0xFF608B4E)),
      tokenNumber:
          tokenColors['number'] ?? (light ? const Color(0xFF098658) : const Color(0xFFB5CEA8)),
      tokenColors: tokenColors,
    );
  }

  /// Parses `#RRGGBB`, `#RRGGBBAA` or `RRGGBB` into a [Color].
  static Color? _parseColor(String? raw) {
    if (raw == null) return null;
    String hex = raw.startsWith('#') ? raw.substring(1) : raw;
    if (hex.length == 6) hex = 'FF$hex';
    if (hex.length != 8) return null;
    final int? value = int.tryParse(hex, radix: 16);
    return value == null ? null : Color(value);
  }
}
