import 'dart:ui' show Rect;

import 'package:flutter/painting.dart'
    show TextDirection, TextPainter, TextPosition, TextSpan, TextStyle;

/// Per-line text metrics with Monaco-style tab expansion and real shaping.
///
/// Chrome/Monaco lays text out per **view line**, expanding tabs to `tabSize`
/// columns and letting the font decide each glyph's advance (CJK is twice as
/// wide as a Latin glyph, combining marks share cells, …). The Flutter editor
/// therefore cannot use `(column - 1) * charWidth` for carets/selections; it
/// asks this class for the shaped x of every UTF-16 column instead.
class LineTextMetrics {
  LineTextMetrics({
    required this.expanded,
    required this.originalLength,
    required this.origToExpanded,
    required this.expandedToOrigColumn,
    required this.offsets,
    required this.painter,
  });

  /// Line text after tabs are expanded to spaces (`tabSize` stops).
  final String expanded;

  final int originalLength;

  /// Original UTF-16 offset → offset in [expanded] (length = originalLength+1).
  final List<int> origToExpanded;

  /// Expanded offset → 1-based original column (length = expanded.length+1).
  final List<int> expandedToOrigColumn;

  /// Shaped caret x for every [expanded] offset (length = expanded.length+1).
  final List<double> offsets;

  final TextPainter painter;

  double get width => offsets.isEmpty ? 0 : offsets.last;

  /// Shaped x (relative to the line start) of a 1-based [column].
  double xForColumn(int column) {
    final int idx = origToExpanded[(column - 1).clamp(0, originalLength)];
    return offsets[idx.clamp(0, offsets.length - 1)];
  }

  /// Nearest 1-based column for a shaped x (used by hit testing).
  int columnForX(double x) {
    if (x <= 0) return 1;
    if (x >= width) return expandedToOrigColumn.last;
    int lo = 0;
    int hi = offsets.length - 1;
    while (lo < hi) {
      final int mid = (lo + hi + 1) >> 1;
      if (offsets[mid] <= x) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    if (lo + 1 < offsets.length && x - offsets[lo] > offsets[lo + 1] - x) {
      lo++;
    }
    return expandedToOrigColumn[lo];
  }
}

/// LRU-less per-line cache of [LineTextMetrics] (cleared on edit/style/tabSize
/// changes, exactly like the plain [TextPainter] cache).
class TextMeasurementCache {
  TextMeasurementCache({required this.style, required this.tabSize});

  TextStyle style;
  int tabSize;
  final Map<int, LineTextMetrics> _cache = <int, LineTextMetrics>{};

  double? _charWidth;
  double? _maxDigitWidth;

  /// Typical half-width glyph advance (Monaco `typicalHalfwidthCharacterWidth`).
  double get charWidth => _charWidth ??= _measure('0');

  /// Widest digit advance (Monaco `maxDigitWidth`), used by gutter layout.
  double get maxDigitWidth =>
      _maxDigitWidth ??= _measure('0123456789', widest: true);

  void ensure(TextStyle nextStyle, int nextTabSize) {
    if (nextStyle == style && nextTabSize == tabSize) return;
    style = nextStyle;
    tabSize = nextTabSize;
    _charWidth = null;
    _maxDigitWidth = null;
    clear();
  }

  LineTextMetrics metricsFor(int lineNumber, String text) {
    final LineTextMetrics? cached = _cache[lineNumber];
    if (cached != null) return cached;
    final LineTextMetrics m = _measureLine(text);
    _cache[lineNumber] = m;
    return m;
  }

  double xForColumn(int lineNumber, String text, int column) =>
      metricsFor(lineNumber, text).xForColumn(column);

  int columnForX(int lineNumber, String text, double x) =>
      metricsFor(lineNumber, text).columnForX(x);

  LineTextMetrics _measureLine(String text) {
    final int n = text.length;
    final List<int> origToExpanded = List<int>.filled(n + 1, 0);
    final StringBuffer sb = StringBuffer();
    int visualColumn = 0;
    for (int i = 0; i < n; i++) {
      origToExpanded[i] = sb.length;
      final int ch = text.codeUnitAt(i);
      if (ch == 0x09) {
        // Monaco expands a tab up to the next tab stop (`tabSize` columns).
        final int spaces = tabSize - (visualColumn % tabSize);
        for (int k = 0; k < spaces; k++) {
          sb.write(' ');
        }
        visualColumn += spaces;
      } else {
        sb.writeCharCode(ch);
        visualColumn++;
      }
    }
    origToExpanded[n] = sb.length;
    final String expanded = sb.toString();

    final List<int> expandedToOrigColumn = List<int>.filled(
      expanded.length + 1,
      n + 1,
    );
    for (int i = 0; i < n; i++) {
      final int from = origToExpanded[i];
      final int to = origToExpanded[i + 1];
      for (int j = from; j < to; j++) {
        expandedToOrigColumn[j] = i + 1;
      }
    }
    expandedToOrigColumn[expanded.length] = n + 1;

    final TextPainter tp = TextPainter(
      text: TextSpan(text: expanded, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final List<double> offsets = List<double>.filled(expanded.length + 1, 0);
    for (int j = 0; j <= expanded.length; j++) {
      offsets[j] = tp.getOffsetForCaret(TextPosition(offset: j), Rect.zero).dx;
    }
    return LineTextMetrics(
      expanded: expanded,
      originalLength: n,
      origToExpanded: origToExpanded,
      expandedToOrigColumn: expandedToOrigColumn,
      offsets: offsets,
      painter: tp,
    );
  }

  double _measure(String sample, {bool widest = false}) {
    if (sample.isEmpty) return 0;
    if (!widest) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: sample, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final double w = tp.width;
      tp.dispose();
      return w;
    }
    double max = 0;
    for (int i = 0; i < sample.length; i++) {
      final TextPainter tp = TextPainter(
        text: TextSpan(text: sample[i], style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      if (tp.width > max) max = tp.width;
      tp.dispose();
    }
    return max;
  }

  void clear() {
    for (final LineTextMetrics m in _cache.values) {
      m.painter.dispose();
    }
    _cache.clear();
  }

  void dispose() => clear();
}
