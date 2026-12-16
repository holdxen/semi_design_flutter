// Deriving the fixed row height from the font size.
//
// 1:1 with `BareFontInfo._create` in `src/vs/editor/common/config/fontInfo.ts`,
// reduced to the line-height rules. Monaco's contract, which the whole render
// stack depends on:
//
//   * every row is exactly `lineHeight` tall, regardless of what the glyphs do;
//   * `editor.lineHeight: 0` means "pick a sensible default" — 1.5 x fontSize on
//     macOS, 1.35 x elsewhere;
//   * a non-zero value below 8 is interpreted as *ems*, i.e. a multiplier of
//     fontSize (so `lineHeight: 1.4` with fontSize 13 gives ~18px);
//   * the result is always an integer and never below 8px.
//
// Because the height is integer and fixed, the visible row range of a viewport is
// pure arithmetic — that is what makes virtualised rendering O(1).
//
// Dart difference: the platform check uses `dart:io`'s `Platform`, whereas Monaco
// checks `platform.isMacintosh` from its own platform module.

import 'dart:io' show Platform;

/// 1:1: `GOLDEN_LINE_HEIGHT_RATIO`.
double get goldenLineHeightRatio => Platform.isMacOS ? 1.5 : 1.35;

/// 1:1: `MINIMUM_LINE_HEIGHT`.
const double minimumLineHeight = 8;

/// 1:1: the line-height part of `BareFontInfo._create`.
///
/// [lineHeight] is the raw `editor.lineHeight` option; `0` (or null) selects the
/// golden ratio, and values under [minimumLineHeight] are treated as a multiple
/// of [fontSize].
double resolveLineHeight({
  required double fontSize,
  double? lineHeight,
  double zoomLevelMultiplier = 1,
}) {
  double resolved;
  if (lineHeight == null || lineHeight == 0) {
    resolved = goldenLineHeightRatio * fontSize;
  } else if (lineHeight < minimumLineHeight) {
    // Values too small to be pixel line heights are in ems.
    resolved = lineHeight * fontSize;
  } else {
    resolved = lineHeight;
  }

  // Enforce integer + minimum constraints.
  resolved = resolved.roundToDouble();
  if (resolved < minimumLineHeight) {
    resolved = minimumLineHeight;
  }

  resolved *= zoomLevelMultiplier;
  return resolved;
}

/// A resolved row height plus the metrics that go with it.
///
/// 1:1: the subset of `FontInfo` the renderer reads. Kept as a value object so a
/// font change produces a new instance (and therefore a clear "re-layout
/// everything" signal) instead of mutating shared state.
class EditorLineMetrics {
  const EditorLineMetrics({
    required this.fontSize,
    required this.lineHeight,
    required this.charWidth,
    required this.letterSpacing,
    this.paddingTop = 0,
    this.paddingBottom = 0,
  });

  /// The effective font size, after zoom.
  final double fontSize;

  /// The fixed row height, after zoom. Always integral before zoom.
  final double lineHeight;

  /// Advance width of one character. Measured by the host for proportional fonts;
  /// for a monospace font this is the digit width.
  final double charWidth;

  final double letterSpacing;

  /// `editor.padding.top` in logical pixels.
  final double paddingTop;

  /// `editor.padding.bottom` in logical pixels.
  final double paddingBottom;

  /// Builds metrics from the raw options.
  ///
  /// [measuredCharWidth] is supplied by the host (Flutter measures it with a
  /// `TextPainter`); Monaco derives it from its own font measurement pass.
  factory EditorLineMetrics.resolve({
    required double fontSize,
    required double? lineHeight,
    required double measuredCharWidth,
    double letterSpacing = 0,
    double zoomLevelMultiplier = 1,
    double paddingTop = 0,
    double paddingBottom = 0,
  }) {
    final double resolved = resolveLineHeight(
      fontSize: fontSize,
      lineHeight: lineHeight,
      zoomLevelMultiplier: zoomLevelMultiplier,
    );
    return EditorLineMetrics(
      fontSize: fontSize * zoomLevelMultiplier,
      // 1:1: `FontInfo` does `opts.lineHeight | 0` after applying zoom.
      lineHeight: resolved.floorToDouble(),
      charWidth: measuredCharWidth,
      letterSpacing: letterSpacing,
      paddingTop: paddingTop,
      paddingBottom: paddingBottom,
    );
  }

  /// The visible row range for a viewport, given a scroll offset.
  ///
  /// This is the O(1) window computation the fixed height buys. Mirrors
  /// `ViewLayout.getLinesViewportData`: the first row is the one *containing* the
  /// scroll offset, and the last is the one containing the bottom edge, both
  /// clamped to `[1, totalLines]`.
  ({int startLineNumber, int endLineNumber}) visibleRowRange({
    required double scrollTop,
    required double viewportHeight,
    required int totalLines,
  }) {
    if (totalLines <= 0) {
      return (startLineNumber: 1, endLineNumber: 1);
    }
    final double contentTop = scrollTop - paddingTop;
    int first = (contentTop / lineHeight).floor() + 1;
    int last = ((contentTop + viewportHeight) / lineHeight).ceil();

    if (first < 1) first = 1;
    if (last < first) last = first;
    if (first > totalLines) first = totalLines;
    if (last > totalLines) last = totalLines;

    return (startLineNumber: first, endLineNumber: last);
  }

  /// Total content height for [totalLines] rows.
  double contentHeight(int totalLines) =>
      paddingTop + totalLines * lineHeight + paddingBottom;

  /// The vertical offset of a row's top edge, in content coordinates.
  double rowTop(int lineNumber) => paddingTop + (lineNumber - 1) * lineHeight;

  /// The row index containing a content-space vertical offset (1-based).
  int rowAtContentY(double y) {
    final int row = ((y - paddingTop) / lineHeight).floor() + 1;
    return row < 1 ? 1 : row;
  }

  /// Whether two metrics would produce the same layout.
  ///
  /// Only [lineHeight] and [charWidth] affect the render tree's geometry;
  /// `fontSize` and `letterSpacing` feed the text style, which the row caches
  /// compare separately. Comparing just the geometry avoids needless relayouts
  /// when only the colour changes.
  bool sameGeometry(EditorLineMetrics? other) =>
      other != null &&
      other.lineHeight == lineHeight &&
      other.charWidth == charWidth &&
      other.paddingTop == paddingTop &&
      other.paddingBottom == paddingBottom;

  @override
  bool operator ==(Object other) =>
      other is EditorLineMetrics &&
      other.fontSize == fontSize &&
      other.lineHeight == lineHeight &&
      other.charWidth == charWidth &&
      other.letterSpacing == letterSpacing &&
      other.paddingTop == paddingTop &&
      other.paddingBottom == paddingBottom;

  @override
  int get hashCode => Object.hash(
    fontSize,
    lineHeight,
    charWidth,
    letterSpacing,
    paddingTop,
    paddingBottom,
  );

  @override
  String toString() =>
      'EditorLineMetrics(fontSize: $fontSize, '
      'lineHeight: $lineHeight, charWidth: $charWidth)';
}
