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

import 'options_registry.dart';
import '../textbuffer/word_character_classifier.dart' show usualWordSeparators;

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

/// Mirrors `editor.acceptSuggestionOnEnter`.
enum MonacoAcceptSuggestionOnEnter { on, smart, off }

/// Mirrors `editor.multiCursorModifier`.
enum MonacoMultiCursorModifier { altKey, ctrlCmd }

/// Mirrors `editor.cursorStyle` (numeric values follow Monaco: 1..6).
enum MonacoCursorStyle {
  line(1),
  block(2),
  underline(3),
  lineThin(4),
  blockOutline(5),
  underlineThin(6);

  const MonacoCursorStyle(this.monacoValue);
  final int monacoValue;
}

/// Mirrors `editor.cursorBlinking` (numeric values follow Monaco: 0..5).
enum MonacoCursorBlinking {
  hidden(0),
  blink(1),
  smooth(2),
  phase(3),
  expand(4),
  solid(5);

  const MonacoCursorBlinking(this.monacoValue);
  final int monacoValue;
}

/// Mirrors `editor.showFoldingControls`.
enum MonacoShowFoldingControls { mouseover, always, never }

/// Mirrors `editor.renderLineHighlight` (four modes).
enum MonacoRenderLineHighlight { none, gutter, line, all }

/// Mirrors `editor.matchBrackets`.
enum MonacoMatchBrackets { always, never, near }

/// Mirrors `editor.find.seedSearchStringFromSelection`.
enum MonacoSeedSearchStringFromSelection { never, singleSelection, always }

/// Mirrors `editor.unusualLineTerminators`.
///
/// * [auto] — remove unusual line terminators immediately;
/// * [off] — ignore them;
/// * [prompt] — ask the host before removing them (the default).
enum MonacoUnusualLineTerminators { auto, off, prompt }

/// Subset of `editor.find`.
class MonacoFindOptions {
  const MonacoFindOptions({
    this.seedSearchStringFromSelection =
        MonacoSeedSearchStringFromSelection.always,
    this.findOnType = true,
    this.loop = true,
  });

  final MonacoSeedSearchStringFromSelection seedSearchStringFromSelection;
  final bool findOnType;
  final bool loop;

  MonacoFindOptions copyWith({
    MonacoSeedSearchStringFromSelection? seedSearchStringFromSelection,
    bool? findOnType,
    bool? loop,
  }) => MonacoFindOptions(
    seedSearchStringFromSelection:
        seedSearchStringFromSelection ?? this.seedSearchStringFromSelection,
    findOnType: findOnType ?? this.findOnType,
    loop: loop ?? this.loop,
  );

  @override
  bool operator ==(Object other) =>
      other is MonacoFindOptions &&
      other.seedSearchStringFromSelection == seedSearchStringFromSelection &&
      other.findOnType == findOnType &&
      other.loop == loop;

  @override
  int get hashCode =>
      Object.hash(seedSearchStringFromSelection, findOnType, loop);
}

/// Subset of `editor.inlayHints`.
class MonacoInlayHintsOptions {
  const MonacoInlayHintsOptions({this.enabled = true, this.padding = false});

  final bool enabled;
  final bool padding;

  MonacoInlayHintsOptions copyWith({bool? enabled, bool? padding}) =>
      MonacoInlayHintsOptions(
        enabled: enabled ?? this.enabled,
        padding: padding ?? this.padding,
      );

  @override
  bool operator ==(Object other) =>
      other is MonacoInlayHintsOptions &&
      other.enabled == enabled &&
      other.padding == padding;

  @override
  int get hashCode => Object.hash(enabled, padding);
}

/// Subset of `editor.parameterHints`.
class MonacoParameterHintsOptions {
  const MonacoParameterHintsOptions({this.enabled = true, this.cycle = true});

  final bool enabled;
  final bool cycle;

  MonacoParameterHintsOptions copyWith({bool? enabled, bool? cycle}) =>
      MonacoParameterHintsOptions(
        enabled: enabled ?? this.enabled,
        cycle: cycle ?? this.cycle,
      );

  @override
  bool operator ==(Object other) =>
      other is MonacoParameterHintsOptions &&
      other.enabled == enabled &&
      other.cycle == cycle;

  @override
  int get hashCode => Object.hash(enabled, cycle);
}

/// Subset of `editor.suggest`.
class MonacoSuggestOptions {
  const MonacoSuggestOptions({
    this.showIcons = true,
    this.showInlineDetails = true,
    this.showStatusBar = false,
    this.preview = false,
  });

  final bool showIcons;
  final bool showInlineDetails;
  final bool showStatusBar;
  final bool preview;

  MonacoSuggestOptions copyWith({
    bool? showIcons,
    bool? showInlineDetails,
    bool? showStatusBar,
    bool? preview,
  }) => MonacoSuggestOptions(
    showIcons: showIcons ?? this.showIcons,
    showInlineDetails: showInlineDetails ?? this.showInlineDetails,
    showStatusBar: showStatusBar ?? this.showStatusBar,
    preview: preview ?? this.preview,
  );

  @override
  bool operator ==(Object other) =>
      other is MonacoSuggestOptions &&
      other.showIcons == showIcons &&
      other.showInlineDetails == showInlineDetails &&
      other.showStatusBar == showStatusBar &&
      other.preview == preview;

  @override
  int get hashCode =>
      Object.hash(showIcons, showInlineDetails, showStatusBar, preview);
}

/// Immutable editor configuration.
///
/// Defaults follow Monaco where a sensible single value exists. The existing
/// [SemiCodeView] widget keeps its own historical defaults by explicitly
/// mapping them when it creates its controller.
/// Values of `editor.colorDecoratorsActivatedOn`
/// (upstream `'clickAndHover' | 'click' | 'hover'`).
enum MonacoColorDecoratorActivatedOn {
  clickAndHover('clickAndHover'),
  click('click'),
  hover('hover');

  const MonacoColorDecoratorActivatedOn(this.key);

  /// Upstream option value string.
  final String key;

  bool get activatesOnClick => this != MonacoColorDecoratorActivatedOn.hover;

  bool get activatesOnHover => this != MonacoColorDecoratorActivatedOn.click;

  static MonacoColorDecoratorActivatedOn parse(String? value) {
    for (final MonacoColorDecoratorActivatedOn option
        in MonacoColorDecoratorActivatedOn.values) {
      if (option.key == value) return option;
    }
    return MonacoColorDecoratorActivatedOn.clickAndHover;
  }
}

class MonacoEditorOptions {
  MonacoEditorOptions({
    this.readOnly = false,
    double? fontSize,
    int zoomLevel = 0,
    double lineHeight = 0,
    double paddingTop = 0,
    double paddingBottom = 0,
    Object? fontFamily = _unset,
    double letterSpacing = 0,
    int tabSize = 4,
    this.insertSpaces = true,
    this.wordWrap = MonacoWordWrap.off,
    int wordWrapColumn = 80,
    this.wrappingIndent = MonacoWrappingIndent.none,
    this.emptySelectionClipboard = true,
    this.multiCursorPaste = MonacoMultiCursorPaste.spread,
    this.columnSelection = false,
    this.quickSuggestions = true,
    this.quickSuggestionsDelay = 10,
    this.suggestOnTriggerCharacters = true,
    this.acceptSuggestionOnCommitCharacter = true,
    this.acceptSuggestionOnEnter = MonacoAcceptSuggestionOnEnter.on,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.scrollBeyondLastLine = true,
    this.scrollBeyondLastColumn = 4,
    this.lineNumbers = true,
    this.showIndentGuides = true,
    bool? showCurrentLine,
    MonacoRenderLineHighlight renderLineHighlight =
        MonacoRenderLineHighlight.line,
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
    this.domReadOnly = false,
    this.readOnlyMessage,
    this.ariaLabel = 'Editor content',
    this.ariaRequired = false,
    this.accessibilitySupport = 0,
    this.accessibilityPageSize = 500,
    this.tabFocusMode = false,
    this.unusualLineTerminators = MonacoUnusualLineTerminators.prompt,
    this.wordSeparators = usualWordSeparators,
    this.multiCursorModifier = MonacoMultiCursorModifier.altKey,
    this.cursorStyle = MonacoCursorStyle.line,
    this.cursorBlinking = MonacoCursorBlinking.blink,
    this.cursorWidth = 0,
    this.folding = true,
    this.showFoldingControls = MonacoShowFoldingControls.mouseover,
    this.foldingMaximumRegions = 5000,
    this.matchBrackets = MonacoMatchBrackets.always,
    this.find = const MonacoFindOptions(),
    this.inlayHints = const MonacoInlayHintsOptions(),
    this.parameterHints = const MonacoParameterHintsOptions(),
    this.suggest = const MonacoSuggestOptions(),
    this.codeLens = true,
    this.colorDecorators = true,
    this.colorDecoratorActivatedOn =
        MonacoColorDecoratorActivatedOn.clickAndHover,
    int? colorDecoratorsLimit,
    this.links = true,
    this.detectIndentation = true,
    this.trimAutoWhitespace = true,
    this.largeFileOptimizations = true,
    this.independentColorPoolPerBracketType = false,
    this.extraOptions = const <String, Object?>{},
  }) : colorDecoratorsLimit = (colorDecoratorsLimit ?? 500).clamp(1, 1000000),
       fontSize = (fontSize ?? _defaultFontSize()).clamp(6, 100).toDouble(),
       zoomLevel = zoomLevel.clamp(-5, 20),
       lineHeight = lineHeight.clamp(0, 150).toDouble(),
       paddingTop = paddingTop < 0 ? 0 : paddingTop,
       paddingBottom = paddingBottom < 0 ? 0 : paddingBottom,
       letterSpacing = letterSpacing.clamp(-5, 20).toDouble(),
       tabSize = tabSize < 1 ? 1 : tabSize,
       wordWrapColumn = wordWrapColumn < 1 ? 1 : wordWrapColumn,
       renderLineHighlight = showCurrentLine == null
           ? renderLineHighlight
           : (showCurrentLine
                 ? MonacoRenderLineHighlight.line
                 : MonacoRenderLineHighlight.none),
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

  /// `editor.quickSuggestions`.
  final bool quickSuggestions;

  /// `editor.acceptSuggestionOnEnter`.
  final MonacoAcceptSuggestionOnEnter acceptSuggestionOnEnter;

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

  /// `editor.renderLineHighlight` (four modes).
  final MonacoRenderLineHighlight renderLineHighlight;

  /// Legacy boolean view over [renderLineHighlight]; true for line/all.
  bool get showCurrentLine =>
      renderLineHighlight == MonacoRenderLineHighlight.line ||
      renderLineHighlight == MonacoRenderLineHighlight.all;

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

  /// `editor.quickSuggestionsDelay`.
  final int quickSuggestionsDelay;

  /// `editor.suggestOnTriggerCharacters`.
  final bool suggestOnTriggerCharacters;

  /// `editor.acceptSuggestionOnCommitCharacter`.
  final bool acceptSuggestionOnCommitCharacter;

  /// `editor.domReadOnly`; disconnects the platform input client without
  /// changing command-level [readOnly].
  final bool domReadOnly;

  /// `editor.readOnlyMessage`; exposed as a semantics hint when read-only.
  final String? readOnlyMessage;

  /// `editor.ariaLabel`.
  final String ariaLabel;

  /// `editor.ariaRequired` (explicit exception; stored for option parity).
  final bool ariaRequired;

  /// `editor.accessibilitySupport` (stored for option parity).
  final int accessibilitySupport;

  /// `editor.accessibilityPageSize` (stored for option parity).
  final int accessibilityPageSize;

  /// `editor.tabFocusMode` (stored for option parity).
  ///
  /// This is the per-editor override. The effective mode is
  /// `tabFocusMode || MonacoTabFocus.instance.tabFocusMode`; read it through
  /// `MonacoEditorController.tabMovesFocus`.
  final bool tabFocusMode;

  /// `editor.unusualLineTerminators`.
  final MonacoUnusualLineTerminators unusualLineTerminators;

  /// `editor.wordSeparators`.
  final String wordSeparators;

  /// `editor.multiCursorModifier`.
  final MonacoMultiCursorModifier multiCursorModifier;

  /// `editor.cursorStyle`.
  final MonacoCursorStyle cursorStyle;

  /// `editor.cursorBlinking`.
  final MonacoCursorBlinking cursorBlinking;

  /// `editor.cursorWidth`; 0 selects the 2px default.
  final double cursorWidth;

  /// `editor.folding`.
  final bool folding;

  /// `editor.showFoldingControls`.
  final MonacoShowFoldingControls showFoldingControls;

  /// `editor.foldingMaximumRegions`.
  final int foldingMaximumRegions;

  /// `editor.matchBrackets`.
  final MonacoMatchBrackets matchBrackets;

  /// `editor.find` subset.
  final MonacoFindOptions find;

  /// `editor.inlayHints` subset.
  final MonacoInlayHintsOptions inlayHints;

  /// `editor.parameterHints` subset.
  final MonacoParameterHintsOptions parameterHints;

  /// `editor.suggest` subset.
  final MonacoSuggestOptions suggest;

  /// `editor.codeLens`.
  final bool codeLens;

  /// `editor.colorDecorators`.
  final bool colorDecorators;

  /// `editor.colorDecoratorsActivatedOn` (upstream `EditorOption.
  /// colorDecoratorActivatedOn`): whether the picker opens on click, hover or
  /// both.
  final MonacoColorDecoratorActivatedOn colorDecoratorActivatedOn;

  /// `editor.colorDecoratorsLimit`: maximum number of inline color decorators
  /// (upstream default 500, range `1..1000000`).
  final int colorDecoratorsLimit;

  /// `editor.links`.
  final bool links;

  /// Model option `detectIndentation` (default true).
  final bool detectIndentation;

  /// Model option `trimAutoWhitespace` (explicit exception; not implemented).
  final bool trimAutoWhitespace;

  /// Model option `largeFileOptimizations` (explicit exception).
  final bool largeFileOptimizations;

  /// `editor.bracketPairColorization.independentColorPoolPerBracketType`
  /// (explicit exception; stored for option parity).
  final bool independentColorPoolPerBracketType;

  /// Explicit-exception option overrides for keys not yet modelled as fields.
  final Map<String, Object?> extraOptions;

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
    bool? quickSuggestions,
    int? quickSuggestionsDelay,
    bool? suggestOnTriggerCharacters,
    bool? acceptSuggestionOnCommitCharacter,
    MonacoAcceptSuggestionOnEnter? acceptSuggestionOnEnter,
    double? mouseWheelScrollSensitivity,
    double? fastScrollSensitivity,
    bool? scrollPredominantAxis,
    bool? scrollBeyondLastLine,
    int? scrollBeyondLastColumn,
    bool? lineNumbers,
    bool? showIndentGuides,
    bool? showCurrentLine,
    MonacoRenderLineHighlight? renderLineHighlight,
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
    bool? domReadOnly,
    Object? readOnlyMessage = _unset,
    String? ariaLabel,
    bool? ariaRequired,
    int? accessibilitySupport,
    int? accessibilityPageSize,
    bool? tabFocusMode,
    MonacoUnusualLineTerminators? unusualLineTerminators,
    String? wordSeparators,
    MonacoMultiCursorModifier? multiCursorModifier,
    MonacoCursorStyle? cursorStyle,
    MonacoCursorBlinking? cursorBlinking,
    double? cursorWidth,
    bool? folding,
    MonacoShowFoldingControls? showFoldingControls,
    int? foldingMaximumRegions,
    MonacoMatchBrackets? matchBrackets,
    MonacoFindOptions? find,
    MonacoInlayHintsOptions? inlayHints,
    MonacoParameterHintsOptions? parameterHints,
    MonacoSuggestOptions? suggest,
    bool? codeLens,
    bool? colorDecorators,
    MonacoColorDecoratorActivatedOn? colorDecoratorActivatedOn,
    int? colorDecoratorsLimit,
    bool? links,
    bool? detectIndentation,
    bool? trimAutoWhitespace,
    bool? largeFileOptimizations,
    bool? independentColorPoolPerBracketType,
    Map<String, Object?>? extraOptions,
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
      quickSuggestions: quickSuggestions ?? this.quickSuggestions,
      quickSuggestionsDelay:
          quickSuggestionsDelay ?? this.quickSuggestionsDelay,
      suggestOnTriggerCharacters:
          suggestOnTriggerCharacters ?? this.suggestOnTriggerCharacters,
      acceptSuggestionOnCommitCharacter:
          acceptSuggestionOnCommitCharacter ??
          this.acceptSuggestionOnCommitCharacter,
      acceptSuggestionOnEnter:
          acceptSuggestionOnEnter ?? this.acceptSuggestionOnEnter,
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
      renderLineHighlight:
          renderLineHighlight ??
          (showCurrentLine == null
              ? this.renderLineHighlight
              : (showCurrentLine
                    ? MonacoRenderLineHighlight.line
                    : MonacoRenderLineHighlight.none)),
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
      domReadOnly: domReadOnly ?? this.domReadOnly,
      readOnlyMessage: identical(readOnlyMessage, _unset)
          ? this.readOnlyMessage
          : readOnlyMessage as String?,
      ariaLabel: ariaLabel ?? this.ariaLabel,
      ariaRequired: ariaRequired ?? this.ariaRequired,
      accessibilitySupport: accessibilitySupport ?? this.accessibilitySupport,
      accessibilityPageSize:
          accessibilityPageSize ?? this.accessibilityPageSize,
      tabFocusMode: tabFocusMode ?? this.tabFocusMode,
      unusualLineTerminators:
          unusualLineTerminators ?? this.unusualLineTerminators,
      wordSeparators: wordSeparators ?? this.wordSeparators,
      multiCursorModifier: multiCursorModifier ?? this.multiCursorModifier,
      cursorStyle: cursorStyle ?? this.cursorStyle,
      cursorBlinking: cursorBlinking ?? this.cursorBlinking,
      cursorWidth: cursorWidth ?? this.cursorWidth,
      folding: folding ?? this.folding,
      showFoldingControls: showFoldingControls ?? this.showFoldingControls,
      foldingMaximumRegions:
          foldingMaximumRegions ?? this.foldingMaximumRegions,
      matchBrackets: matchBrackets ?? this.matchBrackets,
      find: find ?? this.find,
      inlayHints: inlayHints ?? this.inlayHints,
      parameterHints: parameterHints ?? this.parameterHints,
      suggest: suggest ?? this.suggest,
      codeLens: codeLens ?? this.codeLens,
      colorDecorators: colorDecorators ?? this.colorDecorators,
      colorDecoratorActivatedOn:
          colorDecoratorActivatedOn ?? this.colorDecoratorActivatedOn,
      colorDecoratorsLimit: colorDecoratorsLimit ?? this.colorDecoratorsLimit,
      links: links ?? this.links,
      detectIndentation: detectIndentation ?? this.detectIndentation,
      trimAutoWhitespace: trimAutoWhitespace ?? this.trimAutoWhitespace,
      largeFileOptimizations:
          largeFileOptimizations ?? this.largeFileOptimizations,
      independentColorPoolPerBracketType:
          independentColorPoolPerBracketType ??
          this.independentColorPoolPerBracketType,
      extraOptions: extraOptions ?? this.extraOptions,
    );
  }

  /// The upstream-shaped value of an editor option key.
  ///
  /// Implemented keys are derived from the typed fields (so a mismatch with the
  /// captured upstream default is a real bug); keys marked as explicit
  /// exceptions return [extraOptions] when set, otherwise the captured default.
  Object? optionValue(String key) {
    Map<String, Object?> sub(String baseKey) => <String, Object?>{
      ...(monacoOptionDefaults[baseKey]! as Map<String, Object?>),
    };
    switch (key) {
      case 'readOnly':
        return readOnly;
      case 'domReadOnly':
        return domReadOnly;
      case 'readOnlyMessage':
        return readOnlyMessage;
      case 'ariaLabel':
        return ariaLabel;
      case 'ariaRequired':
        return ariaRequired;
      case 'accessibilitySupport':
        return accessibilitySupport;
      case 'accessibilityPageSize':
        return accessibilityPageSize;
      case 'tabFocusMode':
        return tabFocusMode;
      case 'unusualLineTerminators':
        return unusualLineTerminators.name;
      case 'fontSize':
        return fontSize;
      case 'lineHeight':
        return lineHeight;
      case 'fontFamily':
        return fontFamily;
      case 'letterSpacing':
        return letterSpacing;
      case 'padding':
        return <String, Object?>{'top': paddingTop, 'bottom': paddingBottom};
      case 'wordWrap':
        return wordWrap.name;
      case 'wordWrapColumn':
        return wordWrapColumn;
      case 'wrappingIndent':
        return wrappingIndent.index;
      case 'emptySelectionClipboard':
        return emptySelectionClipboard;
      case 'multiCursorPaste':
        return multiCursorPaste.name;
      case 'columnSelection':
        return columnSelection;
      case 'quickSuggestions':
        return quickSuggestions
            ? <String, Object?>{
                'other': 'offWhenInlineCompletions',
                'comments': 'off',
                'strings': 'off',
              }
            : <String, Object?>{
                'other': 'off',
                'comments': 'off',
                'strings': 'off',
              };
      case 'quickSuggestionsDelay':
        return quickSuggestionsDelay;
      case 'suggestOnTriggerCharacters':
        return suggestOnTriggerCharacters;
      case 'acceptSuggestionOnCommitCharacter':
        return acceptSuggestionOnCommitCharacter;
      case 'acceptSuggestionOnEnter':
        return acceptSuggestionOnEnter.name;
      case 'mouseWheelScrollSensitivity':
        return mouseWheelScrollSensitivity;
      case 'fastScrollSensitivity':
        return fastScrollSensitivity;
      case 'scrollPredominantAxis':
        return scrollPredominantAxis;
      case 'scrollBeyondLastLine':
        return scrollBeyondLastLine;
      case 'scrollBeyondLastColumn':
        return scrollBeyondLastColumn;
      case 'lineNumbers':
        return <String, Object?>{
          'renderType': lineNumbers ? 1 : 0,
          'renderFn': null,
        };
      case 'bracketPairGuides':
        return <String, Object?>{
          ...sub('bracketPairGuides'),
          'indentation': showIndentGuides,
        };
      case 'renderLineHighlight':
        return renderLineHighlight.name;
      case 'scrollbar':
        return <String, Object?>{
          ...sub('scrollbar'),
          'vertical': showScrollbars ? 1 : 0,
          'horizontal': showScrollbars ? 1 : 0,
        };
      case 'bracketPairColorization':
        return <String, Object?>{
          ...sub('bracketPairColorization'),
          'enabled': bracketPairColorization,
          'independentColorPoolPerBracketType':
              independentColorPoolPerBracketType,
        };
      case 'autoIndent':
        return autoIndent.index;
      case 'autoClosingBrackets':
        return autoClosingBrackets.name;
      case 'autoClosingQuotes':
        return autoClosingQuotes.name;
      case 'autoClosingOvertype':
        return autoClosingOvertype.name;
      case 'autoSurround':
        return autoSurround.name;
      case 'placeholder':
        return placeholder;
      case 'rulers':
        return rulers;
      case 'minimap':
        return <String, Object?>{...sub('minimap'), 'enabled': minimap};
      case 'glyphMargin':
        return glyphMargin;
      case 'renderWhitespace':
        return renderWhitespace.name;
      case 'mouseWheelZoom':
        return mouseWheelZoom;
      case 'stickyScroll':
        return <String, Object?>{
          ...sub('stickyScroll'),
          'enabled': stickyScroll,
        };
      case 'wordSeparators':
        return wordSeparators;
      case 'multiCursorModifier':
        return multiCursorModifier.name;
      case 'cursorStyle':
        return cursorStyle.monacoValue;
      case 'cursorBlinking':
        return cursorBlinking.monacoValue;
      case 'cursorWidth':
        return cursorWidth;
      case 'folding':
        return folding;
      case 'showFoldingControls':
        return showFoldingControls.name;
      case 'foldingMaximumRegions':
        return foldingMaximumRegions;
      case 'matchBrackets':
        return matchBrackets.name;
      case 'find':
        return <String, Object?>{
          ...sub('find'),
          'seedSearchStringFromSelection':
              find.seedSearchStringFromSelection.name,
          'findOnType': find.findOnType,
          'loop': find.loop,
        };
      case 'inlayHints':
        return <String, Object?>{
          ...sub('inlayHints'),
          'enabled': inlayHints.enabled ? 'on' : 'off',
          'padding': inlayHints.padding,
        };
      case 'parameterHints':
        return <String, Object?>{
          ...sub('parameterHints'),
          'enabled': parameterHints.enabled,
          'cycle': parameterHints.cycle,
        };
      case 'suggest':
        return <String, Object?>{
          ...sub('suggest'),
          'showIcons': suggest.showIcons,
          'showInlineDetails': suggest.showInlineDetails,
          'showStatusBar': suggest.showStatusBar,
          'preview': suggest.preview,
        };
      case 'codeLens':
        return codeLens;
      case 'colorDecorators':
        return colorDecorators;
      case 'colorDecoratorActivatedOn':
        return colorDecoratorActivatedOn.key;
      case 'colorDecoratorsLimit':
        return colorDecoratorsLimit;
      case 'links':
        return links;
      default:
        return extraOptions.containsKey(key)
            ? extraOptions[key]
            : monacoOptionDefaults[key];
    }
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
        other.quickSuggestions == quickSuggestions &&
        other.acceptSuggestionOnEnter == acceptSuggestionOnEnter &&
        other.mouseWheelScrollSensitivity == mouseWheelScrollSensitivity &&
        other.fastScrollSensitivity == fastScrollSensitivity &&
        other.scrollPredominantAxis == scrollPredominantAxis &&
        other.scrollBeyondLastLine == scrollBeyondLastLine &&
        other.scrollBeyondLastColumn == scrollBeyondLastColumn &&
        other.lineNumbers == lineNumbers &&
        other.showIndentGuides == showIndentGuides &&
        other.renderLineHighlight == renderLineHighlight &&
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
        other.overtype == overtype &&
        other.quickSuggestionsDelay == quickSuggestionsDelay &&
        other.suggestOnTriggerCharacters == suggestOnTriggerCharacters &&
        other.acceptSuggestionOnCommitCharacter ==
            acceptSuggestionOnCommitCharacter &&
        other.domReadOnly == domReadOnly &&
        other.readOnlyMessage == readOnlyMessage &&
        other.ariaLabel == ariaLabel &&
        other.ariaRequired == ariaRequired &&
        other.accessibilitySupport == accessibilitySupport &&
        other.accessibilityPageSize == accessibilityPageSize &&
        other.tabFocusMode == tabFocusMode &&
        other.unusualLineTerminators == unusualLineTerminators &&
        other.wordSeparators == wordSeparators &&
        other.multiCursorModifier == multiCursorModifier &&
        other.cursorStyle == cursorStyle &&
        other.cursorBlinking == cursorBlinking &&
        other.cursorWidth == cursorWidth &&
        other.folding == folding &&
        other.showFoldingControls == showFoldingControls &&
        other.foldingMaximumRegions == foldingMaximumRegions &&
        other.matchBrackets == matchBrackets &&
        other.find == find &&
        other.inlayHints == inlayHints &&
        other.parameterHints == parameterHints &&
        other.suggest == suggest &&
        other.codeLens == codeLens &&
        other.colorDecorators == colorDecorators &&
        other.colorDecoratorActivatedOn == colorDecoratorActivatedOn &&
        other.colorDecoratorsLimit == colorDecoratorsLimit &&
        other.links == links &&
        other.detectIndentation == detectIndentation &&
        other.trimAutoWhitespace == trimAutoWhitespace &&
        other.largeFileOptimizations == largeFileOptimizations &&
        other.independentColorPoolPerBracketType ==
            independentColorPoolPerBracketType &&
        _sameObjectMap(other.extraOptions, extraOptions);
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
    quickSuggestionsDelay,
    suggestOnTriggerCharacters,
    acceptSuggestionOnCommitCharacter,
    domReadOnly,
    readOnlyMessage,
    ariaLabel,
    ariaRequired,
    accessibilitySupport,
    accessibilityPageSize,
    tabFocusMode,
    unusualLineTerminators,
    wordSeparators,
    multiCursorModifier,
    cursorStyle,
    cursorBlinking,
    cursorWidth,
    folding,
    showFoldingControls,
    foldingMaximumRegions,
    matchBrackets,
    find,
    inlayHints,
    parameterHints,
    suggest,
    codeLens,
    colorDecorators,
    colorDecoratorActivatedOn,
    colorDecoratorsLimit,
    links,
    detectIndentation,
    trimAutoWhitespace,
    largeFileOptimizations,
    independentColorPoolPerBracketType,
    Object.hashAll(extraOptions.entries.map((e) => '${e.key}:${e.value}')),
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

bool _sameObjectMap(Map<String, Object?> a, Map<String, Object?> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry<String, Object?> entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) return false;
  }
  return true;
}

const Object _unset = Object();
