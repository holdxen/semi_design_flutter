import 'package:flutter/painting.dart'
    show TextDirection, TextPainter, TextSpan, TextStyle;

/// Caches laid-out [TextPainter]s for single editor lines.
///
/// Only *visible* lines are ever lazily laid out; the cache is cleared when the
/// text style changes or when the controller bumps its content version (i.e. an
/// edit happened), so callers can keep it alive across many frames.
class LineLayoutCache {
  LineLayoutCache(this._style);

  TextStyle _style;
  final Map<int, TextPainter> _painters = <int, TextPainter>{};

  TextStyle get style => _style;

  /// Updates the measuring style, clearing cached painters when it changes.
  void ensureStyle(TextStyle style) {
    if (style == _style) return;
    _style = style;
    clear();
  }

  /// Returns a laid-out single-line [TextPainter] for [lineNumber].
  ///
  /// [text] must be the current content of that line. The caller is responsible
  /// for clearing the cache when the line's text changed (batch edits bump the
  /// controller version, which triggers [clear]).
  TextPainter painter(int lineNumber, String text) {
    final TextPainter? cached = _painters[lineNumber];
    if (cached != null) return cached;
    final TextPainter tp = TextPainter(
      text: TextSpan(text: text, style: _style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    _painters[lineNumber] = tp;
    return tp;
  }

  /// Width in logical pixels of the given line (lays it out on first use).
  double lineWidth(int lineNumber, String text) =>
      painter(lineNumber, text).width;

  /// Drops a single line (e.g. after a targeted edit).
  void invalidate(int lineNumber) {
    _painters.remove(lineNumber)?.dispose();
  }

  /// Drops every cached painter.
  void clear() {
    for (final TextPainter tp in _painters.values) {
      tp.dispose();
    }
    _painters.clear();
  }

  int get length => _painters.length;

  bool contains(int lineNumber) => _painters.containsKey(lineNumber);

  void dispose() => clear();
}
