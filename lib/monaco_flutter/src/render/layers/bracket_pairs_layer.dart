import 'package:flutter/rendering.dart' show Paint, Rect;

import '../../controller/monaco_editor_controller.dart';
import 'layer.dart';

/// Highlights the bracket pair adjacent to the caret.
class BracketPairsLayer extends MonacoLayer {
  const BracketPairsLayer();

  static const String _open = '([{';
  static const String _close = ')]}';
  static const Map<String, String> _pairs = <String, String>{
    '(': ')',
    '[': ']',
    '{': '}',
  };

  static String? _openFor(String close) {
    for (final MapEntry<String, String> e in _pairs.entries) {
      if (e.value == close) return e.key;
    }
    return null;
  }

  static bool _isBracket(String c) => _open.contains(c) || _close.contains(c);

  /// Returns the matched bracket offsets surrounding [offset], or null.
  static ({int open, int close})? matchBrackets(String text, int offset) {
    int idx = -1;
    if (offset >= 0 && offset < text.length && _isBracket(text[offset])) {
      idx = offset;
    } else if (offset - 1 >= 0 && _isBracket(text[offset - 1])) {
      idx = offset - 1;
    }
    if (idx < 0) return null;

    final String ch = text[idx];
    if (_open.contains(ch)) {
      final String match = _pairs[ch]!;
      int depth = 0;
      for (int i = idx; i < text.length; i++) {
        if (text[i] == ch) {
          depth++;
        } else if (text[i] == match) {
          depth--;
          if (depth == 0) return (open: idx, close: i);
        }
      }
    } else {
      final String? match = _openFor(ch);
      if (match == null) return null;
      int depth = 0;
      for (int i = idx; i >= 0; i--) {
        if (text[i] == ch) {
          depth++;
        } else if (text[i] == match) {
          depth--;
          if (depth == 0) return (open: i, close: idx);
        }
      }
    }
    return null;
  }

  @override
  void paint(MonacoPaintContext ctx) {
    final MonacoPosition active = ctx.controller.selection.active;
    final int offset = ctx.controller.offsetAt(active);
    final ({int open, int close})? pair =
        matchBrackets(ctx.controller.text, offset);
    if (pair == null) return;

    final Paint paint = Paint()..color = ctx.theme.bracketMatch;
    for (final int off in <int>[pair.open, pair.close]) {
      final MonacoPosition p = ctx.controller.positionAt(off);
      if (!ctx.isVisible(p.lineNumber)) continue;
      final double y = ctx.lineTop(p.lineNumber);
      final double x = ctx.textLeft + (p.column - 1) * ctx.charWidth;
      ctx.canvas.drawRect(
        Rect.fromLTWH(x, y, ctx.charWidth, ctx.lineHeight),
        paint,
      );
    }
  }
}
