// Typed editor options for the Flutter Monaco port.
//
// One immutable value object owned by the controller; the widget/view layers
// read it but never keep their own copies. The initial batch covers the
// options the existing read-only viewer and the M1–M2 editing core need.
// Further batches add fields as their features land (see
// docs/monaco_editor_api.md §5); unsupported Monaco options are intentionally
// absent rather than silently ignored.

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

/// Monaco's platform-dependent default font size (macOS 12, others 14).
double _defaultFontSize() =>
    defaultTargetPlatform == TargetPlatform.macOS ? 12 : 14;

/// Monaco's default font family string for the current platform.
String _defaultFontFamily() {
  switch (defaultTargetPlatform) {
    case TargetPlatform.macOS:
      return "Menlo, Monaco, 'Courier New', monospace";
    case TargetPlatform.windows:
      return "Consolas, 'Courier New', monospace";
    case TargetPlatform.linux:
    case TargetPlatform.android:
    case TargetPlatform.iOS:
    case TargetPlatform.fuchsia:
      return "'Droid Sans Mono', monospace";
  }
}

/// How long lines are wrapped. Mirrors `editor.wordWrap`.
enum MonacoWordWrap { off, on, wordWrapColumn, bounded }

/// Mirrors `editor.wrappingIndent`.
enum MonacoWrappingIndent { none, same, indent, deepIndent }

/// Mirrors `editor.multiCursorPaste`.
enum MonacoMultiCursorPaste { spread, full }

enum MonacoAutoClosingBehavior {
  languageDefined,
  always,
  never,
  beforeWhitespace,
}

enum MonacoAutoClosingOvertype { auto, always, never }

enum MonacoAutoSurround { languageDefined, quotes, brackets, never }

/// Mirrors `editor.autoIndent`.
enum MonacoAutoIndent { none, keep, brackets, advanced, full }

/// Mirrors `editor.renderWhitespace`.
enum MonacoRenderWhitespace { none, boundary, selection, trailing, all }

/// Immutable editor configuration.
///
/// Defaults follow Monaco where a sensible single value exists. The existing
/// [SemiCodeView] widget keeps its own historical defaults by explicitly
/// mapping them when it creates its controller.
class MonacoEditorOptions {
  MonacoEditorOptions({
    this.readOnly = false,
    double? fontSize,
    this.zoomLevel = 0,
    this.lineHeight = 0,
    this.paddingTop = 0,
    this.paddingBottom = 0,
    Object? fontFamily = _unset,
    this.letterSpacing = 0,
    this.tabSize = 4,
    this.insertSpaces = true,
    this.wordWrap = MonacoWordWrap.off,
    this.wordWrapColumn = 80,
    this.wrappingIndent = MonacoWrappingIndent.none,
    this.emptySelectionClipboard = true,
    this.multiCursorPaste = MonacoMultiCursorPaste.spread,
    this.columnSelection = false,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.scrollBeyondLastLine = true,
    this.scrollBeyondLastColumn = 4,
    this.lineNumbers = true,
    this.showIndentGuides = true,
    this.showCurrentLine = true,
    this.showScrollbars = true,
    this.bracketPairColorization = true,
    this.autoIndent = MonacoAutoIndent.advanced,
    this.autoClosingBrackets = MonacoAutoClosingBehavior.languageDefined,
    this.autoClosingQuotes = MonacoAutoClosingBehavior.languageDefined,
    this.autoClosingOvertype = MonacoAutoClosingOvertype.auto,
    this.autoSurround = MonacoAutoSurround.languageDefined,
    this.placeholder,
    this.rulers = const <int>[],
    this.minimap = true,
    this.glyphMargin = false,
    this.renderWhitespace = MonacoRenderWhitespace.selection,
    this.mouseWheelZoom = false,
    this.stickyScroll = true,
    this.overtype = false,
  }) : fontSize = fontSize ?? _defaultFontSize(),
       fontFamily = identical(fontFamily, _unset)
           ? _defaultFontFamily()
           : fontFamily as String?;

  /// Default options; identical to the const constructor with no arguments.
  static final MonacoEditorOptions defaults = MonacoEditorOptions();

  /// `editor.readOnly`. The controller refuses editing commands and the input
  /// layer stays disconnected when true.
  final bool readOnly;

  /// `editor.fontSize` in logical pixels.
  final double fontSize;

  /// Monaco `EditorZoom` level (-5..20); effective font size is
  /// `fontSize * (1 + zoomLevel * 0.1)`.
  final int zoomLevel;

  /// `editor.lineHeight`; `0` means the platform's golden ratio.
  final double lineHeight;

  /// `editor.padding.top` in logical pixels.
  final double paddingTop;

  /// `editor.padding.bottom` in logical pixels.
  final double paddingBottom;

  /// `editor.fontFamily`; null uses the editor's default monospace stack.
  final String? fontFamily;

  /// `editor.letterSpacing` in logical pixels.
  final double letterSpacing;

  /// `editor.tabSize`.
  final int tabSize;

  /// `editor.insertSpaces`; only meaningful once indentation lands (M3).
  final bool insertSpaces;

  /// `editor.wordWrap`.
  final MonacoWordWrap wordWrap;

  /// `editor.wordWrapColumn`; used when [wordWrap] is
  /// [MonacoWordWrap.wordWrapColumn].
  final int wordWrapColumn;

  /// `editor.wrappingIndent`.
  final MonacoWrappingIndent wrappingIndent;

  /// `editor.emptySelectionClipboard`.
  final bool emptySelectionClipboard;

  /// `editor.multiCursorPaste`.
  final MonacoMultiCursorPaste multiCursorPaste;

  /// `editor.columnSelection`.
  final bool columnSelection;

  /// `editor.mouseWheelScrollSensitivity`.
  final double mouseWheelScrollSensitivity;

  /// `editor.fastScrollSensitivity`.
  final double fastScrollSensitivity;

  /// `editor.scrollPredominantAxis`.
  final bool scrollPredominantAxis;

  /// `editor.scrollBeyondLastLine`.
  final bool scrollBeyondLastLine;

  /// `editor.scrollBeyondLastColumn`.
  final int scrollBeyondLastColumn;

  /// `editor.lineNumbers` (boolean subset for now; relative/interval later).
  final bool lineNumbers;

  /// Indentation guide rendering (M6 folds this into a nested guides option).
  final bool showIndentGuides;

  /// Current-line highlight rendering.
  final bool showCurrentLine;

  /// Overlay scrollbar rendering.
  final bool showScrollbars;

  /// `editor.bracketPairColorization.enabled`.
  final bool bracketPairColorization;

  /// Whether Enter applies the language indentation rules (M3/M6).
  final MonacoAutoIndent autoIndent;

  /// Whether typing an opening bracket/quote inserts its closing pair (M3/M6).
  final MonacoAutoClosingBehavior autoClosingBrackets;

  /// `editor.autoClosingQuotes`.
  final MonacoAutoClosingBehavior autoClosingQuotes;

  /// `editor.autoClosingOvertype`.
  final MonacoAutoClosingOvertype autoClosingOvertype;

  /// `editor.autoSurround`.
  final MonacoAutoSurround autoSurround;

  /// `editor.placeholder`: shown while the document is empty (M6).
  final String? placeholder;

  /// Vertical ruler columns, 1-based character columns (M6).
  final List<int> rulers;

  /// Whether the editor shows a minimap on the right (M6).
  final bool minimap;

  /// Whether the editor shows a glyph margin left of the line numbers (M6).
  final bool glyphMargin;

  /// `editor.renderWhitespace`; full five-mode rendering is M3 (G-2.6).
  final MonacoRenderWhitespace renderWhitespace;

  /// Whether Ctrl/Cmd + mouse wheel changes the font size (M6).
  final bool mouseWheelZoom;

  /// Whether enclosing scopes are pinned at the top while scrolling (M6).
  final bool stickyScroll;

  /// Overtype (insert vs overwrite) input mode (M6).
  final bool overtype;

  /// Returns a copy with the given fields replaced.
  MonacoEditorOptions copyWith({
    bool? readOnly,
    double? fontSize,
    int? zoomLevel,
    double? lineHeight,
    double? paddingTop,
    double? paddingBottom,
    Object? fontFamily = _unset,
    double? letterSpacing,
    int? tabSize,
    bool? insertSpaces,
    MonacoWordWrap? wordWrap,
    int? wordWrapColumn,
    MonacoWrappingIndent? wrappingIndent,
    bool? emptySelectionClipboard,
    MonacoMultiCursorPaste? multiCursorPaste,
    bool? columnSelection,
    double? mouseWheelScrollSensitivity,
    double? fastScrollSensitivity,
    bool? scrollPredominantAxis,
    bool? scrollBeyondLastLine,
    int? scrollBeyondLastColumn,
    bool? lineNumbers,
    bool? showIndentGuides,
    bool? showCurrentLine,
    bool? showScrollbars,
    bool? bracketPairColorization,
    MonacoAutoIndent? autoIndent,
    MonacoAutoClosingBehavior? autoClosingBrackets,
    MonacoAutoClosingBehavior? autoClosingQuotes,
    MonacoAutoClosingOvertype? autoClosingOvertype,
    MonacoAutoSurround? autoSurround,
    Object? placeholder = _unset,
    List<int>? rulers,
    bool? minimap,
    bool? glyphMargin,
    MonacoRenderWhitespace? renderWhitespace,
    bool? mouseWheelZoom,
    bool? stickyScroll,
    bool? overtype,
  }) {
    return MonacoEditorOptions(
      readOnly: readOnly ?? this.readOnly,
      fontSize: fontSize ?? this.fontSize,
      zoomLevel: zoomLevel ?? this.zoomLevel,
      lineHeight: lineHeight ?? this.lineHeight,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      fontFamily: identical(fontFamily, _unset)
          ? this.fontFamily
          : fontFamily as String?,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      tabSize: tabSize ?? this.tabSize,
      insertSpaces: insertSpaces ?? this.insertSpaces,
      wordWrap: wordWrap ?? this.wordWrap,
      wordWrapColumn: wordWrapColumn ?? this.wordWrapColumn,
      wrappingIndent: wrappingIndent ?? this.wrappingIndent,
      emptySelectionClipboard:
          emptySelectionClipboard ?? this.emptySelectionClipboard,
      multiCursorPaste: multiCursorPaste ?? this.multiCursorPaste,
      columnSelection: columnSelection ?? this.columnSelection,
      mouseWheelScrollSensitivity:
          mouseWheelScrollSensitivity ?? this.mouseWheelScrollSensitivity,
      fastScrollSensitivity:
          fastScrollSensitivity ?? this.fastScrollSensitivity,
      scrollPredominantAxis:
          scrollPredominantAxis ?? this.scrollPredominantAxis,
      scrollBeyondLastLine: scrollBeyondLastLine ?? this.scrollBeyondLastLine,
      scrollBeyondLastColumn:
          scrollBeyondLastColumn ?? this.scrollBeyondLastColumn,
      lineNumbers: lineNumbers ?? this.lineNumbers,
      showIndentGuides: showIndentGuides ?? this.showIndentGuides,
      showCurrentLine: showCurrentLine ?? this.showCurrentLine,
      showScrollbars: showScrollbars ?? this.showScrollbars,
      bracketPairColorization:
          bracketPairColorization ?? this.bracketPairColorization,
      autoIndent: autoIndent ?? this.autoIndent,
      autoClosingBrackets: autoClosingBrackets ?? this.autoClosingBrackets,
      autoClosingQuotes: autoClosingQuotes ?? this.autoClosingQuotes,
      autoClosingOvertype: autoClosingOvertype ?? this.autoClosingOvertype,
      autoSurround: autoSurround ?? this.autoSurround,
      placeholder: identical(placeholder, _unset)
          ? this.placeholder
          : placeholder as String?,
      rulers: rulers ?? this.rulers,
      minimap: minimap ?? this.minimap,
      glyphMargin: glyphMargin ?? this.glyphMargin,
      renderWhitespace: renderWhitespace ?? this.renderWhitespace,
      mouseWheelZoom: mouseWheelZoom ?? this.mouseWheelZoom,
      stickyScroll: stickyScroll ?? this.stickyScroll,
      overtype: overtype ?? this.overtype,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MonacoEditorOptions &&
        other.readOnly == readOnly &&
        other.fontSize == fontSize &&
        other.zoomLevel == zoomLevel &&
        other.lineHeight == lineHeight &&
        other.paddingTop == paddingTop &&
        other.paddingBottom == paddingBottom &&
        other.fontFamily == fontFamily &&
        other.letterSpacing == letterSpacing &&
        other.tabSize == tabSize &&
        other.insertSpaces == insertSpaces &&
        other.wordWrap == wordWrap &&
        other.wordWrapColumn == wordWrapColumn &&
        other.wrappingIndent == wrappingIndent &&
        other.emptySelectionClipboard == emptySelectionClipboard &&
        other.multiCursorPaste == multiCursorPaste &&
        other.columnSelection == columnSelection &&
        other.mouseWheelScrollSensitivity == mouseWheelScrollSensitivity &&
        other.fastScrollSensitivity == fastScrollSensitivity &&
        other.scrollPredominantAxis == scrollPredominantAxis &&
        other.scrollBeyondLastLine == scrollBeyondLastLine &&
        other.scrollBeyondLastColumn == scrollBeyondLastColumn &&
        other.lineNumbers == lineNumbers &&
        other.showIndentGuides == showIndentGuides &&
        other.showCurrentLine == showCurrentLine &&
        other.showScrollbars == showScrollbars &&
        other.bracketPairColorization == bracketPairColorization &&
        other.autoIndent == autoIndent &&
        other.autoClosingBrackets == autoClosingBrackets &&
        other.autoClosingQuotes == autoClosingQuotes &&
        other.autoClosingOvertype == autoClosingOvertype &&
        other.autoSurround == autoSurround &&
        other.placeholder == placeholder &&
        _sameIntList(other.rulers, rulers) &&
        other.minimap == minimap &&
        other.glyphMargin == glyphMargin &&
        other.renderWhitespace == renderWhitespace &&
        other.mouseWheelZoom == mouseWheelZoom &&
        other.stickyScroll == stickyScroll &&
        other.overtype == overtype;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    readOnly,
    fontSize,
    lineHeight,
    fontFamily,
    letterSpacing,
    tabSize,
    insertSpaces,
    wordWrap,
    wordWrapColumn,
    scrollBeyondLastLine,
    scrollBeyondLastColumn,
    lineNumbers,
    showIndentGuides,
    showCurrentLine,
    showScrollbars,
    bracketPairColorization,
    autoIndent,
    autoClosingBrackets,
    placeholder,
    Object.hashAll(rulers),
    minimap,
    glyphMargin,
    renderWhitespace,
    mouseWheelZoom,
    stickyScroll,
    overtype,
  ]);

  @override
  String toString() =>
      'MonacoEditorOptions('
      'readOnly: $readOnly, fontSize: $fontSize, lineHeight: $lineHeight, '
      'zoomLevel: $zoomLevel, '
      'paddingTop: $paddingTop, paddingBottom: $paddingBottom, '
      'fontFamily: $fontFamily, letterSpacing: $letterSpacing, '
      'tabSize: $tabSize, insertSpaces: $insertSpaces, wordWrap: $wordWrap, '
      'wordWrapColumn: $wordWrapColumn, '
      'scrollBeyondLastLine: $scrollBeyondLastLine, lineNumbers: $lineNumbers, '
      'scrollBeyondLastColumn: $scrollBeyondLastColumn, '
      'showIndentGuides: $showIndentGuides, '
      'showCurrentLine: $showCurrentLine, showScrollbars: $showScrollbars, '
      'bracketPairColorization: $bracketPairColorization, '
      'autoIndent: $autoIndent, autoClosingBrackets: $autoClosingBrackets, '
      'placeholder: $placeholder, rulers: $rulers, minimap: $minimap, '
      'glyphMargin: $glyphMargin, renderWhitespace: $renderWhitespace, '
      'mouseWheelZoom: $mouseWheelZoom, stickyScroll: $stickyScroll, '
      'overtype: $overtype)';
}

bool _sameIntList(List<int> a, List<int> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

const Object _unset = Object();
