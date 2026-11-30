import 'dart:ui' show Color;

/// A rendering decoration over a line/range.
///
/// Kept independent of the controller types (plain ints + [Color]) so both the
/// controller and render layers can depend on it without a cycle.
class MonacoDecoration {
  const MonacoDecoration({
    required this.startLine,
    this.startColumn = 1,
    required this.endLine,
    this.endColumn = 1,
    this.inlineBackground,
    this.wholeLineBackground,
    this.overviewRuler,
  });

  final int startLine;
  final int startColumn;
  final int endLine;
  final int endColumn;

  /// Background painted behind the character range.
  final Color? inlineBackground;

  /// Background painted across the full line width.
  final Color? wholeLineBackground;

  /// Marker colour on the overview ruler.
  final Color? overviewRuler;

  bool get isWholeLine => wholeLineBackground != null;
}
