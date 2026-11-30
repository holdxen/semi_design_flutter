import 'package:flutter/painting.dart' show Color;

/// Flutter-side theme for the Monaco editor.
///
/// M1 will map the engine's `IThemeService` tokens onto this; M0 ships a small
/// explicit palette so rendering can be validated with golden tests.
class MonacoTheme {
  const MonacoTheme({
    required this.background,
    required this.foreground,
    required this.lineNumberForeground,
    required this.gutterBackground,
    required this.cursor,
    required this.selection,
    required this.activeLine,
    this.findMatch = const Color(0x55FFD700),
    this.findMatchCurrent = const Color(0x99FF9632),
    this.indentGuide = const Color(0x22000000),
    this.bracketMatch = const Color(0x5533AAFF),
    this.activeLineBorder = const Color(0x22000000),
    this.tokenKeyword = const Color(0xFF0000CC),
    this.tokenString = const Color(0xFFA31515),
    this.tokenComment = const Color(0xFF008000),
    this.tokenNumber = const Color(0xFF098658),
    this.tokenColors = const <String, Color>{},
  });

  final Color background;
  final Color foreground;
  final Color lineNumberForeground;
  final Color gutterBackground;
  final Color cursor;
  final Color selection;
  final Color activeLine;

  /// Background colour for (non-current) search matches.
  final Color findMatch;

  /// Background colour for the current search match.
  final Color findMatchCurrent;

  /// Colour of indentation guides.
  final Color indentGuide;

  /// Border colour around the current line.
  final Color activeLineBorder;

  /// Background colour for matched bracket pairs.
  final Color bracketMatch;

  final Color tokenKeyword;
  final Color tokenString;
  final Color tokenComment;
  final Color tokenNumber;

  /// Exact scope → colour overrides sourced from a Monaco theme's token rules
  /// (e.g. `keyword`, `string`, `type`, `variable`, `constant`).
  final Map<String, Color> tokenColors;

  static const MonacoTheme light = MonacoTheme(
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF1E1E1E),
    lineNumberForeground: Color(0xFF237893),
    gutterBackground: Color(0xFFFFFFFF),
    cursor: Color(0xFF000000),
    selection: Color(0x66264F78),
    activeLine: Color(0x0A000000),
  );

  static const MonacoTheme dark = MonacoTheme(
    background: Color(0xFF1E1E1E),
    foreground: Color(0xFFD4D4D4),
    lineNumberForeground: Color(0xFF858585),
    gutterBackground: Color(0xFF1E1E1E),
    cursor: Color(0xFFAEAFAD),
    selection: Color(0x66264F78),
    activeLine: Color(0x0AFFFFFF),
    indentGuide: Color(0x33FFFFFF),
    activeLineBorder: Color(0x22FFFFFF),
  );
}
