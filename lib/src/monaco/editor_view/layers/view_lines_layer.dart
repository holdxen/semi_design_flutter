// Text layer: the glyphs.
//
// 1:1 reference: `viewParts/viewLines` (`ViewLines` + `ViewLineRenderer`). This is
// where Monaco spends most of its rendering effort, and where a Flutter port has
// the biggest advantage: `TextPainter` does shaping, so the layer does not need
// per-glyph positioning.
//
// What the skeleton keeps from `ViewLines`:
//   * **Virtualisation** — only the rows inside the painted window are drawn.
//   * **Per-row cache** — a laid-out `TextPainter` is reused until the row's text
//     or style changes (Monaco caches rendered line elements; the cache here is
//     the same idea in Flutter terms).
//   * **Clip to the text area** — so a long line cannot bleed into the gutter.
//
// What it deliberately leaves out (later phases):
//   * token colours — needs the Monarch tokenizer;
//   * soft wrap — needs the view model's line projection;
//   * RTL / bidi — `TextPainter` handles it, but the column maths would need the
//     same treatment `ViewLines` gives it.

import 'package:flutter/painting.dart'
    show Offset, TextPainter, TextSpan, TextStyle;
import 'package:flutter/rendering.dart' show TextDirection;

import '../editor_layer.dart';
import '../editor_layer_stack.dart' show EditorViewLinesDisposable;

/// Paints the document text, one row per line.
class EditorViewLinesLayer extends EditorLayer
    implements EditorViewLinesDisposable {
  EditorViewLinesLayer({
    required this.textStyle,
    this.padding = 0,
    this.horizontalScrollPadding = false,
  });

  /// The base text style (colour included).
  final TextStyle textStyle;

  /// Extra horizontal padding inside the text area.
  final double padding;

  /// Whether to draw the whole line even when it starts left of the viewport.
  ///
  /// 1:1: `ViewLines` always clips; this flag is for debugging horizontal scroll.
  final bool horizontalScrollPadding;

  /// Laid-out rows, keyed by model line.
  ///
  /// Reused while `(line, version, style)` matches. Cleared wholesale when the
  /// style changes, because every entry is then stale.
  final Map<int, _CachedRow> _cache = <int, _CachedRow>{};

  TextStyle? _cachedStyle;

  /// How many rows the cache currently holds (for tests / diagnostics).
  int get cacheSize => _cache.length;

  /// Drops cached layouts (e.g. on style change or document reset).
  void invalidate() => _cache.clear();

  @override
  EditorLayerKind get kind => EditorLayerKind.viewLines;

  @override
  String get debugName => 'viewLines';

  @override
  void paint(EditorLayerContext context) {
    final EditorLayerGeometry g = context.geometry;

    if (_cachedStyle != textStyle) {
      _cache.clear();
      _cachedStyle = textStyle;
    }

    context.canvas.save();
    context.canvas.clipRect(g.textArea);
    try {
      final int lineCount = context.document.getLineCount();
      final int last = g.lastVisibleLine < lineCount
          ? g.lastVisibleLine
          : lineCount;

      for (int line = g.firstVisibleLine; line <= last; line++) {
        final String content = context.document.getLineContent(line);
        final double top = g.lineTop(line);
        final double rowHeight = g.lineHeightFor(line);
        if (top + rowHeight < 0 || top > g.viewport.height) continue;

        if (content.isEmpty) {
          _cache.remove(line);
          continue;
        }

        final TextPainter painter = _painterFor(context, line, content);
        final double left = g.contentLeft - g.scrollLeft + padding;
        painter.paint(context.canvas, Offset(left, top));
      }
    } finally {
      context.canvas.restore();
    }

    _pruneCache(g, lastLineInWindow: g.lastVisibleLine);
  }

  /// The laid-out painter for a row, reusing the cached one when possible.
  TextPainter _painterFor(
      EditorLayerContext context, int line, String content) {
    final int version = context.document.getVersionId();
    final _CachedRow? cached = _cache[line];
    if (cached != null &&
        cached.version == version &&
        cached.text == content &&
        cached.style == textStyle) {
      return cached.painter;
    }

    cached?.painter.dispose();

    final TextPainter painter = TextPainter(
      text: TextSpan(text: content, style: textStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    _cache[line] = _CachedRow(version, content, textStyle, painter);
    return painter;
  }

  /// Drops cached rows that scrolled out of the window.
  void _pruneCache(EditorLayerGeometry g, {required int lastLineInWindow}) {
    if (_cache.length <= (lastLineInWindow - g.firstVisibleLine + 1) * 2) return;
    _cache.removeWhere((int line, _CachedRow row) {
      final bool keep = line >= g.firstVisibleLine && line <= lastLineInWindow;
      if (!keep) row.painter.dispose();
      return !keep;
    });
  }

  /// Releases every cached painter.
  @override
  void disposeLayer() {
    for (final _CachedRow row in _cache.values) {
      row.painter.dispose();
    }
    _cache.clear();
  }
}

class _CachedRow {
  _CachedRow(this.version, this.text, this.style, this.painter);

  final int version;
  final String text;
  final TextStyle style;
  final TextPainter painter;
}
