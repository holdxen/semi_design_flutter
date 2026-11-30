import 'package:flutter/rendering.dart'
    show Canvas, Offset, Rect, Size, TextStyle;

import '../../controller/monaco_editor_controller.dart';
import '../../controller/monaco_editor_options.dart';
import '../../controller/monaco_theme.dart';
import '../line_layout_cache.dart';

/// Shared, immutable state handed to every render layer for a single frame.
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
    required this.firstLine,
    required this.lastLine,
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

  /// Visible line window `[firstLine, lastLine]` (1-based, inclusive).
  final int firstLine;
  final int lastLine;

  TextStyle get textStyle =>
      options.textStyle.copyWith(color: theme.foreground);

  TextStyle get gutterTextStyle => options.textStyle.copyWith(
        color: theme.lineNumberForeground,
        fontSize: options.fontSize * 0.85,
      );

  /// Viewport-relative y of the top of [lineNumber].
  double lineTop(int lineNumber) =>
      padding + (lineNumber - 1) * lineHeight - scrollOffset.dy;

  /// Viewport-relative x where text of column 1 begins.
  double get textLeft => padding + gutterWidth - scrollOffset.dx;

  /// The text drawing area, excluding the gutter.
  Rect get textArea =>
      Rect.fromLTRB(padding + gutterWidth, 0, size.width, size.height);

  /// Whether [lineNumber] is inside the visible window.
  bool isVisible(int lineNumber) =>
      lineNumber >= firstLine && lineNumber <= lastLine;
}

/// A single painting pass over the editor viewport (gutter, text, selection…).
abstract class MonacoLayer {
  const MonacoLayer();

  void paint(MonacoPaintContext ctx);
}
