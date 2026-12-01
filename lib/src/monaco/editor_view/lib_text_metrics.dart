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

/// The sample string used to derive the average advance.
///
/// Monaco measures `"abcdefghijklmnopqrstuvwxyz"` plus digits for its "typical"
/// widths; the same idea here, kept short because each character is measured.
const String _sampleText = 'abcdefghijklmnopqrstuvwxyz0123456789';

/// Memoised measurements, keyed by `family|size`.
final Map<String, double> _charWidthCache = <String, double>{};
final Map<String, double> _digitWidthCache = <String, double>{};

String _key(String? family, double size) => '${family ?? ''}|$size';

/// The advance width of one average character.
///
/// Uses a proportional sample so proportional fonts still give a sensible number
/// (it is only used for horizontal scrolling and caret widths, never for column
/// mapping — that goes through the row's own `TextPainter`).
double measureCharWidth({
  required double fontSize,
  String? fontFamily,
}) {
  final String key = _key(fontFamily, fontSize);
  final double? cached = _charWidthCache[key];
  if (cached != null) return cached;

  final double width = _measure(_sampleText, fontSize, fontFamily) /
      _sampleText.length;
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
}) {
  final String key = _key(fontFamily, fontSize);
  final double? cached = _digitWidthCache[key];
  if (cached != null) return cached;

  double widest = 0;
  for (int code = 0x30; code <= 0x39; code++) {
    final double width =
        _measure(String.fromCharCode(code), fontSize, fontFamily);
    if (width > widest) widest = width;
  }
  _digitWidthCache[key] = widest;
  return widest;
}

/// The advance width of one space, used for tab expansion and indentation.
double measureSpaceWidth({
  required double fontSize,
  String? fontFamily,
}) =>
    _measure(' ', fontSize, fontFamily);

double _measure(String text, double fontSize, String? fontFamily) {
  final TextPainter painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: fontFamily,
        fontSize: fontSize,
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
