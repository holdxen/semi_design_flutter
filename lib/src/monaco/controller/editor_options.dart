// Typed editor options for the Flutter Monaco port.
//
// One immutable value object owned by the controller; the widget/view layers
// read it but never keep their own copies. The initial batch covers the
// options the existing read-only viewer and the M1–M2 editing core need.
// Further batches add fields as their features land (see
// docs/monaco_editor_api.md §5); unsupported Monaco options are intentionally
// absent rather than silently ignored.

/// How long lines are wrapped. Mirrors `editor.wordWrap`.
enum MonacoWordWrap {
  off,
  on,
  wordWrapColumn,
  bounded,
}

/// Immutable editor configuration.
///
/// Defaults follow Monaco where a sensible single value exists. The existing
/// [SemiCodeView] widget keeps its own historical defaults by explicitly
/// mapping them when it creates its controller.
class MonacoEditorOptions {
  const MonacoEditorOptions({
    this.readOnly = false,
    this.fontSize = 14,
    this.lineHeight = 0,
    this.fontFamily,
    this.letterSpacing = 0,
    this.tabSize = 4,
    this.insertSpaces = true,
    this.wordWrap = MonacoWordWrap.off,
    this.wordWrapColumn = 80,
    this.scrollBeyondLastLine = true,
    this.lineNumbers = true,
    this.showIndentGuides = true,
    this.showCurrentLine = true,
    this.showScrollbars = true,
    this.bracketPairColorization = false,
  });

  /// Default options; identical to the const constructor with no arguments.
  static const MonacoEditorOptions defaults = MonacoEditorOptions();

  /// `editor.readOnly`. The controller refuses editing commands and the input
  /// layer stays disconnected when true.
  final bool readOnly;

  /// `editor.fontSize` in logical pixels.
  final double fontSize;

  /// `editor.lineHeight`; `0` means the platform's golden ratio.
  final double lineHeight;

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

  /// `editor.scrollBeyondLastLine`.
  final bool scrollBeyondLastLine;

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

  /// Returns a copy with the given fields replaced.
  MonacoEditorOptions copyWith({
    bool? readOnly,
    double? fontSize,
    double? lineHeight,
    Object? fontFamily = _unset,
    double? letterSpacing,
    int? tabSize,
    bool? insertSpaces,
    MonacoWordWrap? wordWrap,
    int? wordWrapColumn,
    bool? scrollBeyondLastLine,
    bool? lineNumbers,
    bool? showIndentGuides,
    bool? showCurrentLine,
    bool? showScrollbars,
    bool? bracketPairColorization,
  }) {
    return MonacoEditorOptions(
      readOnly: readOnly ?? this.readOnly,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      fontFamily:
          identical(fontFamily, _unset) ? this.fontFamily : fontFamily as String?,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      tabSize: tabSize ?? this.tabSize,
      insertSpaces: insertSpaces ?? this.insertSpaces,
      wordWrap: wordWrap ?? this.wordWrap,
      wordWrapColumn: wordWrapColumn ?? this.wordWrapColumn,
      scrollBeyondLastLine: scrollBeyondLastLine ?? this.scrollBeyondLastLine,
      lineNumbers: lineNumbers ?? this.lineNumbers,
      showIndentGuides: showIndentGuides ?? this.showIndentGuides,
      showCurrentLine: showCurrentLine ?? this.showCurrentLine,
      showScrollbars: showScrollbars ?? this.showScrollbars,
      bracketPairColorization:
          bracketPairColorization ?? this.bracketPairColorization,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is MonacoEditorOptions &&
        other.readOnly == readOnly &&
        other.fontSize == fontSize &&
        other.lineHeight == lineHeight &&
        other.fontFamily == fontFamily &&
        other.letterSpacing == letterSpacing &&
        other.tabSize == tabSize &&
        other.insertSpaces == insertSpaces &&
        other.wordWrap == wordWrap &&
        other.wordWrapColumn == wordWrapColumn &&
        other.scrollBeyondLastLine == scrollBeyondLastLine &&
        other.lineNumbers == lineNumbers &&
        other.showIndentGuides == showIndentGuides &&
        other.showCurrentLine == showCurrentLine &&
        other.showScrollbars == showScrollbars &&
        other.bracketPairColorization == bracketPairColorization;
  }

  @override
  int get hashCode => Object.hash(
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
        lineNumbers,
        showIndentGuides,
        showCurrentLine,
        showScrollbars,
        bracketPairColorization,
      );

  @override
  String toString() => 'MonacoEditorOptions('
      'readOnly: $readOnly, fontSize: $fontSize, lineHeight: $lineHeight, '
      'fontFamily: $fontFamily, letterSpacing: $letterSpacing, '
      'tabSize: $tabSize, insertSpaces: $insertSpaces, wordWrap: $wordWrap, '
      'wordWrapColumn: $wordWrapColumn, '
      'scrollBeyondLastLine: $scrollBeyondLastLine, lineNumbers: $lineNumbers, '
      'showIndentGuides: $showIndentGuides, '
      'showCurrentLine: $showCurrentLine, showScrollbars: $showScrollbars, '
      'bracketPairColorization: $bracketPairColorization)';
}

const Object _unset = Object();
