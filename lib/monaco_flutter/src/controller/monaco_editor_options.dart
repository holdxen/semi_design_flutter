import 'dart:math' as math;

import 'package:flutter/painting.dart' show TextStyle;

/// Editor behaviour and layout options (subset for M0).
class MonacoEditorOptions {
  const MonacoEditorOptions({
    this.readOnly = false,
    this.fontSize = 14,
    this.fontFamily = 'monospace',
    this.fontFamilyFallback = const <String>[
      'Menlo',
      'Consolas',
      'Courier New',
      'monospace',
    ],
    this.lineHeight = 1.4,
    this.tabSize = 4,
    this.showLineNumbers = true,
    this.padding = 4,
    this.showMinimap = false,
    this.minimapWidth = 64,
    this.showIndentGuides = true,
    this.showOverviewRuler = false,
    this.showStickyScroll = false,
    this.showGhostText = true,
    this.showSelectionHandles = false,
    this.letterSpacing = 0,
    this.lineNumbersMinChars = 3,
    this.lineDecorationsWidth = 10,
    this.glyphMargin = false,
    this.glyphMarginWidth = 20,
    this.roundedSelection = true,
    this.showCurrentLineBorder = true,
    this.renderWhitespace = false,
    this.cursorBlinking = true,
    this.cursorSmoothCaretAnimation = false,
    this.cursorSmoothCaretAnimationDuration = const Duration(milliseconds: 120),
  });

  final bool readOnly;
  final double fontSize;
  final String fontFamily;

  /// Fallback font stack (Monaco-like) used when [fontFamily] is unavailable.
  final List<String> fontFamilyFallback;

  /// Multiplier of [fontSize] used for the line height.
  final double lineHeight;

  final int tabSize;
  final bool showLineNumbers;

  /// Uniform padding around the text content.
  final double padding;

  /// Whether to draw a minimap placeholder on the right edge.
  final bool showMinimap;

  /// Width of the minimap strip in logical pixels.
  final double minimapWidth;

  /// Whether to draw vertical indentation guides.
  final bool showIndentGuides;

  /// Whether to draw a thin overview ruler on the right edge.
  final bool showOverviewRuler;

  /// Whether to pin the enclosing scope header at the top while scrolling.
  final bool showStickyScroll;

  /// Whether to paint ghost text (inline completion preview).
  final bool showGhostText;

  /// Whether to paint touch selection handles at selection endpoints.
  final bool showSelectionHandles;

  /// Extra letter spacing (logical px), matching Monaco's `letterSpacing`.
  final double letterSpacing;

  /// Monaco `lineNumbersMinChars` (minimum gutter digits).
  final int lineNumbersMinChars;

  /// Monaco `lineDecorationsWidth`.
  final double lineDecorationsWidth;

  /// Monaco `glyphMargin` toggle.
  final bool glyphMargin;

  /// Width reserved for the glyph margin when enabled.
  final double glyphMarginWidth;

  /// Whether selection highlights use rounded corners.
  final bool roundedSelection;

  /// Whether to draw a 1px border around the current line.
  final bool showCurrentLineBorder;

  /// Whether to render whitespace (space dots / tab arrows).
  final bool renderWhitespace;

  /// Whether the caret blinks while focused.
  final bool cursorBlinking;

  /// Monaco `cursorSmoothCaretAnimation`: slide the caret to its new position
  /// instead of jumping. Off by default (matches Monaco's classic behavior).
  final bool cursorSmoothCaretAnimation;

  /// Duration of the caret slide when [cursorSmoothCaretAnimation] is on.
  final Duration cursorSmoothCaretAnimationDuration;

  /// Computes the gutter width using Monaco-style layout constants.
  double gutterWidthFor(double charWidth, int lineNumberDigits) {
    double width = (glyphMargin ? glyphMarginWidth : 0) + lineDecorationsWidth;
    if (showLineNumbers) {
      final int chars = math.max(lineNumbersMinChars, lineNumberDigits);
      width += chars * charWidth;
    }
    return width;
  }

  /// Resolved line height in logical pixels.
  double get resolvedLineHeight => fontSize * lineHeight;

  /// Base text style for painting.
  TextStyle get textStyle => TextStyle(
    fontSize: fontSize,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    height: lineHeight,
    letterSpacing: letterSpacing,
  );

  MonacoEditorOptions copyWith({
    bool? readOnly,
    double? fontSize,
    String? fontFamily,
    List<String>? fontFamilyFallback,
    double? lineHeight,
    int? tabSize,
    bool? showLineNumbers,
    double? padding,
    bool? showMinimap,
    double? minimapWidth,
    bool? showIndentGuides,
    bool? showOverviewRuler,
    bool? showStickyScroll,
    bool? showGhostText,
    bool? showSelectionHandles,
    double? letterSpacing,
    int? lineNumbersMinChars,
    double? lineDecorationsWidth,
    bool? glyphMargin,
    double? glyphMarginWidth,
    bool? roundedSelection,
    bool? showCurrentLineBorder,
    bool? renderWhitespace,
    bool? cursorBlinking,
    bool? cursorSmoothCaretAnimation,
    Duration? cursorSmoothCaretAnimationDuration,
  }) {
    return MonacoEditorOptions(
      readOnly: readOnly ?? this.readOnly,
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
      fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
      lineHeight: lineHeight ?? this.lineHeight,
      tabSize: tabSize ?? this.tabSize,
      showLineNumbers: showLineNumbers ?? this.showLineNumbers,
      padding: padding ?? this.padding,
      showMinimap: showMinimap ?? this.showMinimap,
      minimapWidth: minimapWidth ?? this.minimapWidth,
      showIndentGuides: showIndentGuides ?? this.showIndentGuides,
      showOverviewRuler: showOverviewRuler ?? this.showOverviewRuler,
      showStickyScroll: showStickyScroll ?? this.showStickyScroll,
      showGhostText: showGhostText ?? this.showGhostText,
      showSelectionHandles: showSelectionHandles ?? this.showSelectionHandles,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      lineNumbersMinChars: lineNumbersMinChars ?? this.lineNumbersMinChars,
      lineDecorationsWidth: lineDecorationsWidth ?? this.lineDecorationsWidth,
      glyphMargin: glyphMargin ?? this.glyphMargin,
      glyphMarginWidth: glyphMarginWidth ?? this.glyphMarginWidth,
      roundedSelection: roundedSelection ?? this.roundedSelection,
      showCurrentLineBorder:
          showCurrentLineBorder ?? this.showCurrentLineBorder,
      renderWhitespace: renderWhitespace ?? this.renderWhitespace,
      cursorBlinking: cursorBlinking ?? this.cursorBlinking,
      cursorSmoothCaretAnimation:
          cursorSmoothCaretAnimation ?? this.cursorSmoothCaretAnimation,
      cursorSmoothCaretAnimationDuration:
          cursorSmoothCaretAnimationDuration ??
          this.cursorSmoothCaretAnimationDuration,
    );
  }
}
