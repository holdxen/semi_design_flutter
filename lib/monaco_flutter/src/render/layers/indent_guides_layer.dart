import 'package:flutter/rendering.dart' show Paint, Offset;

import 'layer.dart';

/// Draws vertical indentation guides at each tab-stop boundary.
class IndentGuidesLayer extends MonacoLayer {
  const IndentGuidesLayer();

  /// Number of leading indentation levels in [line] (spaces ÷ tabSize, tabs
  /// count as one level each).
  static int indentLevels(String line, int tabSize) {
    int spaces = 0;
    for (int i = 0; i < line.length; i++) {
      final int c = line.codeUnitAt(i);
      if (c == 0x20) {
        spaces++;
      } else if (c == 0x09) {
        spaces += tabSize;
      } else {
        break;
      }
    }
    return spaces ~/ tabSize;
  }

  @override
  void paint(MonacoPaintContext ctx) {
    if (!ctx.options.showIndentGuides || ctx.lastLine < ctx.firstLine) return;

    final int tabSize = ctx.options.tabSize;
    final Paint paint = Paint()
      ..color = ctx.theme.indentGuide
      ..strokeWidth = 1;

    for (int line = ctx.firstLine; line <= ctx.lastLine; line++) {
      final int levels = indentLevels(ctx.controller.lineAt(line), tabSize);
      if (levels <= 0) continue;
      final double y = ctx.lineTop(line);
      for (int lvl = 1; lvl <= levels; lvl++) {
        final double x = ctx.textLeft + lvl * tabSize * ctx.charWidth;
        ctx.canvas.drawLine(
          Offset(x, y),
          Offset(x, y + ctx.lineHeight),
          paint,
        );
      }
    }
  }
}
