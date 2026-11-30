import 'package:flutter/painting.dart' show TextStyle;

/// Editor behaviour and layout options (subset for M0).
class MonacoEditorOptions {
  const MonacoEditorOptions({
    this.readOnly = false,
    this.fontSize = 14,
    this.fontFamily = 'monospace',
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
  });

  final bool readOnly;
  final double fontSize;
  final String fontFamily;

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

  /// Resolved line height in logical pixels.
  double get resolvedLineHeight => fontSize * lineHeight;

  /// Base text style for painting.
  TextStyle get textStyle => TextStyle(
        fontSize: fontSize,
        fontFamily: fontFamily,
        height: lineHeight,
      );

  MonacoEditorOptions copyWith({
    bool? readOnly,
    double? fontSize,
    String? fontFamily,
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
  }) {
    return MonacoEditorOptions(
      readOnly: readOnly ?? this.readOnly,
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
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
    );
  }
}
