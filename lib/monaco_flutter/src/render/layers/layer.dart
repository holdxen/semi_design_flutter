import 'package:flutter/rendering.dart'
    show Canvas, Offset, Rect, Size, TextStyle;

import '../../controller/monaco_editor_controller.dart';
import '../../controller/monaco_editor_options.dart';
import '../../controller/monaco_theme.dart';
import '../line_layout_cache.dart';

/// Shared, immutable state handed to every render layer for a single frame.
///
/// With folding, painting is driven by [visibleLines] (document line numbers in
/// visual order) rather than a contiguous document range; [rowOfLine] maps a
/// document line to its visual row so vertical positions stay correct.
class MonacoPaintContext {
  MonacoPaintContext({
    required this.canvas,
    required this.size,
    required this.controller,
    required this.theme,
    required this.options,
    required this.cache,
    required this.scrollOffset,
    required this.charWidth,
    required this.lineHeight,
    required this.gutterWidth,
    required this.padding,
    required this.visibleLines,
    required this.rowOfLine,
    required this.firstRow,
    required this.lastRow,
    required this.cursorVisible,
    this.animatedCaretRect,
  });

  final Canvas canvas;
  final Size size;
  final MonacoEditorController controller;
  final MonacoTheme theme;
  final MonacoEditorOptions options;
  final LineLayoutCache cache;

  /// 2-D scroll offset in logical pixels (content space).
  final Offset scrollOffset;

  final double charWidth;
  final double lineHeight;
  final double gutterWidth;
  final double padding;

  /// Document line numbers visible in the current viewport slice, in order.
  final List<int> visibleLines;

  /// Document line → global visual row (0-based) for the whole document.
  final Map<int, int> rowOfLine;

  /// Visible row window (0-based, inclusive).
  final int firstRow;
  final int lastRow;

  /// Whether the caret is currently visible (blink phase).
  final bool cursorVisible;

  /// Interpolated caret rect while `cursorSmoothCaretAnimation` is running.
  /// Applies to the primary selection only; null means paint statically.
  final Rect? animatedCaretRect;

  TextStyle get textStyle =>
      options.textStyle.copyWith(color: theme.foreground);

  TextStyle get gutterTextStyle => options.textStyle.copyWith(
    color: theme.lineNumberForeground,
    fontSize: options.fontSize * 0.85,
  );

  /// Viewport-relative y of the top of [lineNumber] (uses the visual row).
  double lineTop(int lineNumber) {
    final int? row = rowOfLine[lineNumber];
    if (row == null) return -1e9;
    return padding + row * lineHeight - scrollOffset.dy;
  }

  /// Viewport-relative x where text of column 1 begins.
  double get textLeft => padding + gutterWidth - scrollOffset.dx;

  /// The text drawing area, excluding the gutter.
  Rect get textArea =>
      Rect.fromLTRB(padding + gutterWidth, 0, size.width, size.height);

  /// Whether [lineNumber] is inside the visible window.
  bool isVisible(int lineNumber) {
    final int? row = rowOfLine[lineNumber];
    return row != null && row >= firstRow && row <= lastRow;
  }
}

/// A single painting pass over the editor viewport (gutter, text, selection…).
abstract class MonacoLayer {
  const MonacoLayer();

  void paint(MonacoPaintContext ctx);
}
