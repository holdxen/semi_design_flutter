// Font measurement, the one thing the engine cannot compute itself.
//
// Monaco runs a measurement pass (`fontMeasurements.ts`) that lays out sample
// strings in the browser and caches the results. Flutter has no synchronous text
// measurement outside a `TextPainter`, so this file wraps that and memoises by
// `(fontFamily, fontSize)`: measuring on every build would shape text dozens of
// times per frame.
//
// Why the *host* measures rather than the engine: character advance depends on the
// resolved font file, and only Flutter knows which one the platform picked.

import 'dart:ui' show TextDirection;

import 'package:flutter/painting.dart' show TextPainter, TextSpan, TextStyle;

/// Monaco's `typicalHalfwidthCharacterWidth` sample: a single `'n'`.
const String _sampleText = 'n';

/// Memoised measurements, keyed by `family|size`.
final Map<String, double> _charWidthCache = <String, double>{};
final Map<String, double> _digitWidthCache = <String, double>{};

/// The cache key includes the fallback list.
///
/// Two calls that resolve to different fonts must not share a measurement: the fallback
/// list changes which font the platform actually picks, and therefore the advance.
String _key(
  String? family,
  double size,
  List<String>? fallback,
  double letterSpacing,
) => '${family ?? ''}|$size|${fallback?.join(',') ?? ''}|$letterSpacing';

/// The advance width of one average character.
///
/// Uses a proportional sample so proportional fonts still give a sensible number
/// (it is only used for horizontal scrolling and caret widths, never for column
/// mapping — that goes through the row's own `TextPainter`).
double measureCharWidth({
  required double fontSize,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  double letterSpacing = 0,
}) {
  final String key = _key(
    fontFamily,
    fontSize,
    fontFamilyFallback,
    letterSpacing,
  );
  final double? cached = _charWidthCache[key];
  if (cached != null) return cached;

  final double width = _measure(
    _sampleText,
    fontSize,
    fontFamily,
    fontFamilyFallback,
    letterSpacing,
  );
  _charWidthCache[key] = width;
  return width;
}

/// The advance width of a digit.
///
/// 1:1: `FontInfo.maxDigitWidth` — the line-number gutter is sized from this, so
/// it must be the *widest* digit, not the average.
double measureDigitWidth({
  required double fontSize,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  double letterSpacing = 0,
}) {
  final String key = _key(
    fontFamily,
    fontSize,
    fontFamilyFallback,
    letterSpacing,
  );
  final double? cached = _digitWidthCache[key];
  if (cached != null) return cached;

  double widest = 0;
  for (int code = 0x30; code <= 0x39; code++) {
    final double width = _measure(
      String.fromCharCode(code),
      fontSize,
      fontFamily,
      fontFamilyFallback,
      letterSpacing,
    );
    if (width > widest) widest = width;
  }
  _digitWidthCache[key] = widest;
  return widest;
}

/// The advance width of one space, used for tab expansion and indentation.
double measureSpaceWidth({
  required double fontSize,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  double letterSpacing = 0,
}) => _measure(' ', fontSize, fontFamily, fontFamilyFallback, letterSpacing);

double _measure(
  String text,
  double fontSize,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  double letterSpacing,
) {
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        // The fallback list must match the one the rows render with. Without it a
        // `fontFamily: null` measurement resolves to the ambient font (a proportional one)
        // while the rows resolve to the monospace fallback — two different fonts, so every
        // `charWidth * n` the layers compute drifts from the glyphs actually drawn.
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        fontSize: fontSize,
        letterSpacing: letterSpacing,
        height: 1.0,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

/// Drops the cache. Call when the platform font set changes (rare; mainly useful
/// in tests, which run many independent layouts in one process).
void clearFontMeasurementCache() {
  _charWidthCache.clear();
  _digitWidthCache.clear();
}
