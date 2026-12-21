// The editable editor widget. M1 provides the controller-backed skeleton:
// selection, navigation commands, programmatic edits and undo/redo work;
// text input/IME/clipboard arrive in M2 and plug into the same controller.
//
// Public API follows docs/monaco_editor_api.md §3. Ownership rules:
//  * an external controller is never disposed by this widget;
//  * focusNode / scrollState are created and disposed only when omitted;
//  * the syntax highlighter is always owned by the caller.
import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:math' as math;
import 'dart:ui' show FlutterView, SemanticsRole;

import 'package:flutter/gestures.dart'
    show
        PointerEnterEvent,
        PointerExitEvent,
        PointerHoverEvent,
        PointerSignalEvent,
        kSecondaryButton;
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart'
    show
        Icons,
        InkWell,
        InputBorder,
        InputDecoration,
        Material,
        MaterialLocalizations,
        SelectionArea,
        TextField,
        Tooltip,
        UnderlineInputBorder;
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        KeyDownEvent,
        KeyRepeatEvent,
        KeyUpEvent,
        LogicalKeyboardKey;
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsService;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        RenderBox,
        RenderBoxContainerDefaultsMixin,
        SelectedContent;
import 'package:flutter/widgets.dart';

import '../commands/command_catalog.dart';
import '../commands/command_history.dart';
import '../commands/command_match.dart';
import '../commands/context_key_service.dart';
import '../commands/default_keybindings.dart';
import '../commands/keybinding.dart';
import '../commands/keybinding_label.dart';
import '../commands/quick_access.dart';
import '../codicon/codicon_modifier.dart';
import '../codicon/codicon_widget.dart';
import '../controller/clipboard.dart';
import '../controller/cursor_movement.dart';
import '../controller/editor_options.dart';
import '../controller/editor_zoom.dart';
import '../controller/floating_menu.dart';
import '../controller/goto_line.dart';
import '../controller/inline_progress.dart';
import '../controller/inspect_tokens.dart';
import '../controller/marker_navigation.dart';
import '../controller/monaco_editor_controller.dart';
import '../controller/read_only_message.dart';
import '../controller/tab_focus_mode.dart';
import '../controller/unusual_line_terminators.dart';
import '../find/find_controller.dart';
import '../find/find_commands.dart';
import '../find/find_start.dart';
import '../input/flutter_keymap.dart';
import '../input/tab_key_bridge.dart';
import '../language/code_action.dart';
import '../language/code_lens.dart';
import '../language/language_features.dart'
    show CancellationToken, CancellationTokenSource, MonacoDisposable;
import '../language/color.dart';
import '../language/completion.dart';
import '../language/suggest_memory_codec.dart';
import '../language/document_highlight.dart';
import '../language/document_link.dart';
import '../language/document_range_semantic_tokens.dart';
import '../language/document_symbol.dart';
import '../language/sticky_scroll_model.dart';
import '../diff/string_edit.dart' show TextReplacement;
import '../language/formatting.dart' show MonacoTextEdit;
import '../language/ghost_text.dart'
    show GhostText, GhostTextPart, computeGhostText;
import '../language/folding_range.dart';
import '../language/hover.dart';
import '../language/fuzzy_match.dart';
import '../language/inlay_hint.dart';
import '../language/inlay_hint_hover.dart' show InlayHintsHover;
import '../language/inlay_hint_locations.dart'
    show InlayHintPartAction, InlayHintPartActivation;
import '../language/inline_completion.dart';
import '../language/linked_editing.dart';
import '../language/marker_service.dart';
import '../language/navigation.dart';
import '../language/references_model.dart'
    show OneReference, ReferenceLocation, ReferencesModel;
import 'reference_peek_widget.dart';
import '../language/rename.dart';
import '../language/workspace_edit.dart' show BulkEditResult;
import '../language/new_symbol_name.dart';
import '../language/workspace_symbol.dart';
import '../language/semantic_tokens.dart';
import '../language/semantic_tokens_config.dart';
import '../language/semantic_tokens_rendering.dart';
import '../language/semantic_tokens_viewport_rendering.dart';
import '../language/semantic_token_styling.dart';
import '../language/signature_help.dart';
import '../language/snippet.dart';
import '../language/snippet_session.dart';
import '../language/tokenization/tokenization.dart';
import '../language/unicode_highlighter.dart';
import '../language/unicode_highlighter_commands.dart';
import '../standalone/monaco.dart' show Monaco;
import '../input/flutter_clipboard.dart';
import '../input/text_input_bridge.dart';
import '../textbuffer/document.dart';
import '../textbuffer/folding_model.dart' show FoldingRegionKind;
import '../textbuffer/model_types.dart' show firstNonWhitespaceIndex;
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../textbuffer/strings.dart' show escapeRegExpCharacters;
import 'bracket_pair_colorizer.dart';
import 'bracket_matcher.dart';
import 'color_picker.dart';
import 'color_picker_session.dart';
import 'display_text.dart';
import 'editor_decoration.dart';
import 'editor_cursor_style.dart';
import 'editor_glyph_margin.dart';
import 'editor_gutter.dart';
import 'goto_error_widget.dart';
import 'inlay_hints_layer.dart';
import 'editor_inlay_hint.dart';
import 'editor_scrollbar.dart' show EditorRulerMarker;
import 'editor_line_metrics.dart';
import 'monaco_content_widget.dart';
import 'monaco_builtin_themes.dart' show MonacoTheme, MonacoThemes;
import 'monaco_markdown.dart';
import 'monaco_overlay_widget.dart';
import 'editor_minimap.dart';
import 'editor_scroll_state.dart';
import 'section_headers.dart';
import 'font_family.dart';
import 'lib_text_metrics.dart';
import 'line_heights.dart';
import 'long_lines_helper.dart';
import 'monaco_editor_view.dart';
import 'drop_into_editor.dart';
import 'drag_and_drop.dart';
import 'find_widget_view_zone.dart';
import 'post_edit_widget.dart';
import 'quick_command.dart';
import 'semi_code_view.dart' show SemiCodeTheme;
import 'syntax_highlighter.dart';
import 'text_model.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

export 'color_picker.dart';

// ---------------------------------------------------------------------------
// Suggest widget width measurement (MON-F-56).
//
// `SuggestWidget._measureContentWidth` (`suggestWidget.ts:947-988`) measures
// the widest `label + inline detail` string with the canvas 2D context and adds
// the chrome `2 * itemHeight + 2 * horizontalPadding + 20`; its `_layout`
// (`:856-869`) expands the default width to that measurement when
// `editor.suggest.fitWidthToDetails` is on (`editorOptions.ts:5278`, default
// false), capped at `min(maxWidth, editorLayoutInfo.width)`.
//
// Flutter has no canvas `measureText`; the port measures through a one-line
// `TextPainter` with the same style the suggestion row renders with (editor
// font family/fallback + `suggestFontSize || fontInfo.fontSize` + letter
// spacing). When the painter cannot run, the helper falls back to a char-count
// estimate scaled by the measured `fontInfo.typicalHalfwidthCharacterWidth`
// (`_metrics.charWidth`), i.e. upstream's own canvas-unavailable branch
// (`suggestWidget.ts:975-977`).
// ---------------------------------------------------------------------------

/// `SuggestWidget.getLayoutInfo()` (`suggestWidget.ts:992-1003`) constants that
/// shape the measured content: `horizontalPadding = 14` and
/// `minSize.width = 220`; the details border is 1px
/// (`suggestWidgetDetails.ts:112`).
const double _kSuggestHorizontalPadding = 14.0;
const double _kSuggestMinWidth = 220.0;
const double _kSuggestDetailsBorderWidth = 1.0;

/// Measures one line of suggestion text with a [TextPainter] — the Flutter
/// equivalent of the canvas `measureText` call in
/// `SuggestWidget._measureContentWidth` (`suggestWidget.ts:961-973`).
///
/// [measure] is an injectable seam for tests; when omitted, a real one-line
/// [TextPainter] lays the text out with [style]. If measurement is unavailable
/// or fails (no layout/engine context), the result falls back to
/// `text.length * fallbackAdvance` — upstream's canvas-unavailable branch
/// (`suggestWidget.ts:975-977`) uses `pLabelLen * typicalHalfwidthCharacterWidth`.
double measureSuggestTextWidth({
  required String text,
  required TextStyle style,
  required double fallbackAdvance,
  double Function(String text, TextStyle style)? measure,
}) {
  if (text.isEmpty) return 0.0;
  try {
    final double width = measure != null
        ? measure(text, style)
        : _layoutSuggestText(text, style);
    if (width.isFinite && width > 0) return width;
  } catch (_) {
    // Fall through to the character-count estimate below.
  }
  return text.length * fallbackAdvance;
}

double _layoutSuggestText(String text, TextStyle style) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

/// The widest label and the widest `label + inline detail` text (logical
/// pixels, without chrome) of [items], measured with the suggestion row [style].
///
/// Upstream `_measureContentWidth` (`suggestWidget.ts:966-973`) concatenates
/// `item.textLabel` with the string label's `completion.detail` (or the
/// `CompletionItemLabel` object's `detail + description`); the port's
/// `CompletionItem.label` is always the string form and has no `description`
/// field, so the text is `label + (detail ?? '')`.
({double label, double detail}) measureSuggestContentText({
  required List<CompletionItem> items,
  required TextStyle style,
  required double fallbackAdvance,
  double Function(String text, TextStyle style)? measure,
}) {
  double maxLabel = 0.0;
  double maxDetail = 0.0;
  for (final CompletionItem item in items) {
    final double labelWidth = measureSuggestTextWidth(
      text: item.label,
      style: style,
      fallbackAdvance: fallbackAdvance,
      measure: measure,
    );
    final double detailWidth = measureSuggestTextWidth(
      text: item.label + (item.detail ?? ''),
      style: style,
      fallbackAdvance: fallbackAdvance,
      measure: measure,
    );
    if (labelWidth > maxLabel) maxLabel = labelWidth;
    if (detailWidth > maxDetail) maxDetail = detailWidth;
  }
  return (label: maxLabel, detail: maxDetail);
}

/// The main-panel width (logical pixels) of the suggest widget.
///
/// Mirrors `SuggestWidget._layout`'s width arithmetic (`suggestWidget.ts:856-869`)
/// fed by `_measureContentWidth` (`:947-988`):
///
///  * the chrome around the widest text is
///    `2 * itemHeight + 2 * horizontalPadding + 20` (`:985`);
///  * the base width is the measured widest label + chrome. Upstream's
///    `preferredWidth` uses `pLabelLen * typicalHalfwidthCharacterWidth`
///    (`:862`), and `pLabelLen` is the `quickSelect(n - .85)` of the label
///    lengths (`completionModel.ts:238`), i.e. effectively the maximum label
///    length; measuring each label with the row font is the closer Flutter
///    equivalent and also follows `editor.suggestFontSize`;
///  * when [fitWidthToDetails] is on, the width expands to
///    `min(maxWidth, widest(label + detail) + chrome)` (`:864-869`); when off,
///    inline details never widen the panel;
///  * `maxWidth = viewportWidth - borderHeight - 2 * horizontalPadding`
///    (`:856`, `borderHeight = 2 * borderWidth` `:944`) caps the result and a
///    220px minimum matches `_layout`'s `minSize` (`:908`).
///
/// The port has no persisted sash size, so unlike upstream there is no
/// `restore()` bypass for [fitWidthToDetails]. When the widget has not been laid
/// out yet ([viewportWidth] <= 0) there is no cap; the measured width is
/// returned unclamped (with the minimum applied) so the next layout pass can
/// clamp it.
double suggestPanelMainWidth({
  required ({double label, double detail}) measured,
  required double itemHeight,
  required double viewportWidth,
  required bool fitWidthToDetails,
  double borderWidth = _kSuggestDetailsBorderWidth,
  double horizontalPadding = _kSuggestHorizontalPadding,
  double minWidth = _kSuggestMinWidth,
}) {
  final double chrome = 2 * itemHeight + 2 * horizontalPadding + 20;
  double width = measured.label + chrome;
  if (fitWidthToDetails && measured.detail + chrome > width) {
    width = measured.detail + chrome;
  }
  final double available =
      viewportWidth - 2 * borderWidth - 2 * horizontalPadding;
  if (available <= 0) {
    return math.max(width, minWidth);
  }
  final double cap = math.min(available, viewportWidth);
  final double lower = math.min(minWidth, cap);
  return width.clamp(lower, cap).toDouble();
}

enum _QuickAccessMode { command, help }

/// Vertical reveal modes for the imperative view handle.
///
/// Mirrors upstream `VerticalRevealType` (`common/viewEvents.ts`) and the
/// `ICodeEditor.revealLine*` / `revealPosition*` / `revealRange*` family:
///
///  * [simple] / [bottom] scroll the minimum needed (the default for
///    `revealLine`/`revealPosition`/`revealRange`);
///  * [center] always centres the target; [centerIfOutsideViewport] does so
///    only when it is not already fully visible;
///  * [nearTop] leaves a 20% (minimum 5 lines) gap above the target;
///    [nearTopIfOutsideViewport] does so only when needed;
///  * [top] puts the target's top edge at the viewport top;
///  * [bottom] puts the target's bottom edge at the viewport bottom when it is
///    below the viewport.
enum MonacoRevealType {
  simple,
  center,
  centerIfOutsideViewport,
  top,
  bottom,
  nearTop,
  nearTopIfOutsideViewport,
}

/// A serializable snapshot of the view state, mirroring upstream
/// `ICodeEditorViewState` in capability terms.
///
/// Upstream stores `cursorState`, `viewState` (scroll offsets + first visible
/// position) and contribution state. The Dart port stores the equivalent
/// observable state: every cursor's selection, the vertical/horizontal scroll
/// offsets, and the collapsed folding regions (the folding contribution's
/// state). Hosts pass the result of [SemiCodeEditorHandle.saveViewState] back
/// to [SemiCodeEditorHandle.restoreViewState] after switching models or
/// switching between editors/tabs.
class MonacoEditorViewState {
  const MonacoEditorViewState({
    required this.selections,
    required this.scrollTop,
    required this.scrollLeft,
    this.collapsedFoldStartLines = const <int>[],
    this.foldedImports = false,
  });

  /// Cursor states, primary first. Empty means "leave the cursor alone".
  final List<Selection> selections;

  /// Vertical scroll offset in pixels.
  final double scrollTop;

  /// Horizontal scroll offset in pixels.
  final double scrollLeft;

  /// Start lines of the collapsed folds at save time.
  final List<int> collapsedFoldStartLines;

  /// `FoldingController._currentModelHasFoldedImports` (`folding.ts:199,216`):
  /// whether the model's `imports` ranges were folded by `foldingImportsByDefault`
  /// at save time, so a restore does not re-fold them.
  final bool foldedImports;

  @override
  String toString() =>
      'MonacoEditorViewState(selections: $selections, '
      'scrollTop: $scrollTop, scrollLeft: $scrollLeft, '
      'collapsedFoldStartLines: $collapsedFoldStartLines, '
      'foldedImports: $foldedImports)';
}

/// Imperative view-level handle for a [SemiCodeEditor].
///
/// [MonacoEditorController] owns the document, cursors, options and command
/// registry (the pure-Dart model layer). Several `ICodeEditor` capabilities
/// are inherently view-level — scrolling/reveal, layout queries, the saved
/// view state, and content/overlay/glyph widgets — so they live here instead:
///
///  * attach a handle to exactly one mounted editor (`SemiCodeEditor(handle:)`);
///  * reveal lines/positions/ranges with [MonacoRevealType];
///  * read back scroll/layout geometry ([scrollTop], [visibleRanges],
///    [getTopForLineNumber], ...);
///  * [saveViewState] / [restoreViewState] across model or tab switches;
///  * [focus] and [hasFocus];
///  * add/remove/layout content widgets, overlay widgets and glyph markers at
///    runtime without rebuilding the editor from above.
///
/// Calling view methods while the handle is detached is a safe no-op (queries
/// return null/zero/empty), matching an editor whose widget is not mounted.
class SemiCodeEditorHandle extends ChangeNotifier {
  _SemiCodeEditorState? _state;
  final Map<String, MonacoContentWidget> _contentWidgets =
      <String, MonacoContentWidget>{};
  final Map<String, MonacoOverlayWidget> _overlayWidgets =
      <String, MonacoOverlayWidget>{};
  final List<EditorGlyphMarker> _glyphMarkers = <EditorGlyphMarker>[];

  bool get isAttached => _state != null;

  // --- Focus / accessibility ------------------------------------------------

  bool get hasFocus => _state?._focus.hasFocus ?? false;

  /// Requests focus for the editor's focus node.
  void focus() => _state?._focus.requestFocus();

  /// Releases focus from the editor's focus node.
  void unfocus() => _state?._focus.unfocus();

  // --- Content / overlay / glyph widgets ------------------------------------

  /// Adds (or replaces, by id) a content widget anchored at a model position.
  void addContentWidget(MonacoContentWidget widget) {
    _contentWidgets[widget.id] = widget;
    notifyListeners();
  }

  /// Removes the content widget with [id]. Returns whether one was removed.
  bool removeContentWidget(String id) {
    final bool removed = _contentWidgets.remove(id) != null;
    if (removed) notifyListeners();
    return removed;
  }

  /// Re-lays out an existing content widget (re-reads its anchor/offset).
  void layoutContentWidget(String id) {
    if (_contentWidgets.containsKey(id)) notifyListeners();
  }

  List<MonacoContentWidget> get contentWidgets =>
      List<MonacoContentWidget>.unmodifiable(_contentWidgets.values);

  /// Adds (or replaces, by id) a viewport-fixed overlay widget.
  void addOverlayWidget(MonacoOverlayWidget widget) {
    _overlayWidgets[widget.id] = widget;
    notifyListeners();
  }

  /// Removes the overlay widget with [id]. Returns whether one was removed.
  bool removeOverlayWidget(String id) {
    final bool removed = _overlayWidgets.remove(id) != null;
    if (removed) notifyListeners();
    return removed;
  }

  /// Re-lays out an existing overlay widget.
  void layoutOverlayWidget(String id) {
    if (_overlayWidgets.containsKey(id)) notifyListeners();
  }

  List<MonacoOverlayWidget> get overlayWidgets =>
      List<MonacoOverlayWidget>.unmodifiable(_overlayWidgets.values);

  /// Adds a glyph margin marker. [EditorGlyphMarker] has no id; remove it with
  /// the same instance through [removeGlyphMarker].
  void addGlyphMarker(EditorGlyphMarker marker) {
    _glyphMarkers.add(marker);
    notifyListeners();
  }

  /// Removes [marker] (by identity). Returns whether it was present.
  bool removeGlyphMarker(EditorGlyphMarker marker) {
    final bool removed = _glyphMarkers.remove(marker);
    if (removed) notifyListeners();
    return removed;
  }

  /// Removes every handle-owned glyph marker (prop markers are untouched).
  void clearGlyphMarkers() {
    if (_glyphMarkers.isEmpty) return;
    _glyphMarkers.clear();
    notifyListeners();
  }

  List<EditorGlyphMarker> get glyphMarkers =>
      List<EditorGlyphMarker>.unmodifiable(_glyphMarkers);

  // --- View state -----------------------------------------------------------

  /// Saves selections, scroll offsets and collapsed folds.
  MonacoEditorViewState? saveViewState() => _state?.saveViewState();

  /// Restores a state produced by [saveViewState]. A null state is a no-op,
  /// matching upstream `restoreViewState(null)`.
  void restoreViewState(MonacoEditorViewState? state) =>
      _state?.restoreViewState(state);

  // --- Reveal / scroll ------------------------------------------------------

  void revealLine(
    int lineNumber, {
    MonacoRevealType revealType = MonacoRevealType.simple,
  }) => _state?.revealLine(lineNumber, revealType: revealType);

  void revealLines(
    int startLineNumber,
    int endLineNumber, {
    MonacoRevealType revealType = MonacoRevealType.simple,
  }) => _state?.revealLines(
    startLineNumber,
    endLineNumber,
    revealType: revealType,
  );

  void revealPosition(
    Position position, {
    MonacoRevealType revealType = MonacoRevealType.simple,
    bool revealHorizontal = true,
  }) => _state?.revealPosition(
    position,
    revealType: revealType,
    revealHorizontal: revealHorizontal,
  );

  void revealRange(
    Range range, {
    MonacoRevealType revealType = MonacoRevealType.simple,
    bool revealHorizontal = true,
  }) => _state?.revealRange(
    range,
    revealType: revealType,
    revealHorizontal: revealHorizontal,
  );

  /// Sets the scroll offset in pixels (clamped to the current content).
  void setScrollPosition({double? top, double? left}) =>
      _state?.setScrollPosition(top: top, left: left);

  double get scrollTop => _state?._scroll.scrollTop ?? 0;
  double get scrollLeft => _state?._scroll.scrollLeft ?? 0;
  double get viewportWidth => _state?._scroll.viewportWidth ?? 0;
  double get viewportHeight => _state?._scroll.viewportHeight ?? 0;
  double get contentWidth => _state?._scroll.contentWidth ?? 0;
  double get contentHeight => _state?._scroll.contentHeight ?? 0;
  double get maxScrollTop => _state?._scroll.maxScrollTop ?? 0;

  // --- Layout queries -------------------------------------------------------

  /// Model ranges currently visible in the viewport, grouped per contiguous
  /// run of visible model lines (folded hidden lines split the list).
  List<Range> get visibleRanges => _state?.visibleRanges ?? const <Range>[];

  /// Content-space top edge of a model line, or null when detached.
  double? getTopForLineNumber(int lineNumber) =>
      _state?.getTopForLineNumber(lineNumber);

  /// Content-space bottom edge of a model line, or null when detached.
  double? getBottomForLineNumber(int lineNumber) =>
      _state?.getBottomForLineNumber(lineNumber);

  /// Viewport-relative visible box of [position], or null when detached.
  ({double top, double left, double height})? getScrolledVisiblePosition(
    Position position,
  ) => _state?.getScrolledVisiblePosition(position);

  void _attach(_SemiCodeEditorState state) {
    _state = state;
  }

  void _detach(_SemiCodeEditorState state) {
    if (identical(_state, state)) _state = null;
  }

  @override
  void dispose() {
    _state = null;
    super.dispose();
  }
}

/// Command ids of the rename input widget's commands
/// (`contrib/rename/browser/rename.ts`, commit bfbf12b35b9).
///
/// They live here because the widget owns the rename input: upstream registers
/// them as editor commands bound to `RenameController`, and this widget is the
/// port's controller. The ids are only meaningful while this widget's rename
/// input is open, exactly like upstream's `CONTEXT_RENAME_INPUT_VISIBLE`
/// precondition.
abstract final class MonacoRenameCommands {
  /// `acceptRenameInput`: Enter, precondition `renameInputVisible`.
  static const String acceptRenameInput = 'acceptRenameInput';

  /// `acceptRenameInputWithPreview`: Ctrl/Cmd+Enter, precondition
  /// `renameInputVisible && config.editor.rename.enablePreview`.
  static const String acceptRenameInputWithPreview =
      'acceptRenameInputWithPreview';

  /// `cancelRenameInput`: Escape (secondary Shift+Escape), precondition
  /// `renameInputVisible`.
  static const String cancelRenameInput = 'cancelRenameInput';

  /// `focusNextRenameSuggestion`: Down arrow, precondition
  /// `renameInputVisible`.
  static const String focusNextRenameSuggestion = 'focusNextRenameSuggestion';

  /// `focusPreviousRenameSuggestion`: Up arrow, precondition
  /// `renameInputVisible`.
  static const String focusPreviousRenameSuggestion =
      'focusPreviousRenameSuggestion';

  static const List<String> allIds = <String>[
    acceptRenameInput,
    acceptRenameInputWithPreview,
    cancelRenameInput,
    focusNextRenameSuggestion,
    focusPreviousRenameSuggestion,
  ];
}

class SemiCodeEditor extends StatefulWidget {
  const SemiCodeEditor({
    super.key,
    this.controller,
    this.text,
    this.languageId = 'plaintext',
    this.options,
    this.theme,
    this.highlighter,
    this.focusNode,
    this.autofocus = false,
    this.scrollState,
    this.gotoLinePreferences,
    this.lineHeights,
    this.lineHeightDecorations = const <EditorLineHeightDecoration>[],
    this.viewZoneController,
    this.semanticLabel,
    this.onChanged,
    this.onSelectionChanged,
    this.onSelectionsChanged,
    this.onFocusChanged,
    this.glyphMarkers = const <EditorGlyphMarker>[],
    this.contentWidgets = const <MonacoContentWidget>[],
    this.overlayWidgets = const <MonacoOverlayWidget>[],
    this.markers,
    this.inlineProgressManagers = const <InlineProgressManager>[],
    this.floatingMenu = const FloatingMenuConfig(),
    this.monaco,
    this.handle,
    this.decorationCollections = const <EditorDecorationCollection>[],
    this.hoverService,
    this.completionService,
    this.signatureHelpService,
    this.documentSymbolService,
    this.openSymbolToSideDirection,
    this.onOpenSymbolToSide,
    this.definitionService,
    this.declarationService,
    this.referenceService,
    this.codeActionService,
    this.renameService,
    this.onSuggestMemorySave,
    this.onSuggestMemoryLoad,
    this.newSymbolNameService,
    this.onOpenLocation,
    this.workspaceSymbolService,
    this.inlineCompletionService,
    this.documentLinkService,
    this.onOpenLink,
    this.onShare,
    this.onCopyAsHtml,
    this.inlayHintService,
    this.documentColorService,
    this.colorPickerHost,
    this.commandHistory,
    this.suggestedCommandIds,
    this.codeLensService,
    this.foldingRangeService,
    this.onCodeLensCommand,
    this.semanticTokensService,
    this.rangeSemanticTokensService,
    this.documentHighlightService,
    this.linkedEditingRangeService,
    this.unicodeHighlighter,
    this.unicodeHighlightLocale,
    this.unusualLineTerminatorsConfirmationService,
    this.onUnusualLineTerminatorsConfirm,
    this.onUnusualLineTerminatorsPrompt,
    this.onMoveFocus,
    this.onAnnounce,
    this.extraKeybindings = const <KeybindingRule>[],
    this.decorations = const <EditorDecoration>[],
    this.collapsedRegions = const <FoldingRegion>[],
    this.foldingRegions = const <FoldingRegion>[],
    this.revealLine,
    this.dropIntoEditor,
    this.dropIntoEditorEnabled = true,
  }) : assert(
         controller == null || (text == null && options == null),
         'Pass either a controller or text/options to SemiCodeEditor, not both.',
       );

  /// External controller. When omitted the widget owns one built from [text],
  /// [languageId] and [options].
  final MonacoEditorController? controller;

  /// Optional imperative view handle ([SemiCodeEditorHandle]).
  ///
  /// While this editor is mounted the handle is attached to it: reveal/scroll,
  /// layout queries, save/restore view state, focus and runtime content/overlay
  /// widgets all delegate here. The handle is host-owned and never disposed by
  /// the widget; detach happens automatically when the widget is disposed or
  /// replaced.
  final SemiCodeEditorHandle? handle;

  /// Initial/updated text for the internally owned controller.
  final String? text;

  final String languageId;

  /// Initial/updated options for the internally owned controller. With an
  /// external controller, edit `controller.options` instead.
  final MonacoEditorOptions? options;

  final SemiCodeTheme? theme;

  /// Caller-owned syntax highlighter.
  final SyntaxHighlighter? highlighter;

  final FocusNode? focusNode;
  final bool autofocus;
  final EditorScrollState? scrollState;

  /// Application-scoped goto-line preferences (upstream
  /// `gotoLine.useZeroBasedOffset` storage). Defaults to
  /// [GotoLinePreferences.instance].
  final GotoLinePreferences? gotoLinePreferences;

  /// Optional custom row heights (WP3 P2), expressed in model space.
  ///
  /// The manager is shared with the internal `MonacoEditorView`, the gutter and
  /// this widget's own overlay positioning. Like `MonacoEditorView`, the
  /// manager is a value holder rather than a `Listenable`: the host owns it and
  /// triggers a rebuild after changing decorations. When omitted and
  /// [lineHeightDecorations] is non-empty, the editor owns one internally.
  final LineHeightsManager? lineHeights;

  /// Convenience channel for [lineHeights]: decorations applied to an
  /// internally owned [LineHeightsManager]. Ignored when [lineHeights] is
  /// supplied.
  final List<EditorLineHeightDecoration> lineHeightDecorations;

  /// Optional host-owned view zones (WP3 P3/P4): diff spacers, custom bands.
  ///
  /// The editor merges these with its own zones (the per-line CodeLens zones)
  /// and feeds the result to the internal `MonacoEditorView`, the gutter and
  /// layout-aware overlay/reveal positioning. Host zones may be submitted with
  /// `setZones`/`addOrUpdate`; ids starting with `codeLens:` are reserved for
  /// the editor's own zones (a colliding host zone is ignored).
  final ViewZoneController? viewZoneController;
  final String? semanticLabel;

  /// Called only for user-initiated edits (commands), not programmatic
  /// `controller.value` updates.
  final ValueChanged<String>? onChanged;

  /// Called when the primary selection changes.
  final ValueChanged<Selection>? onSelectionChanged;

  /// Called when any cursor in the selection collection changes.
  final ValueChanged<List<Selection>>? onSelectionsChanged;

  final ValueChanged<bool>? onFocusChanged;

  /// Markers drawn in the glyph margin when `options.glyphMargin` is true.
  final List<EditorGlyphMarker> glyphMarkers;

  /// Host-supplied widgets anchored at model positions (M6).
  final List<MonacoContentWidget> contentWidgets;

  /// Host-supplied widgets fixed to the viewport (M6).
  final List<MonacoOverlayWidget> overlayWidgets;

  /// Optional marker service; its markers are drawn as underlines and overview
  /// marks for this editor's model (M7).
  final MarkerService? markers;

  /// Standalone facade supplying global commands, keybindings and markers.
  /// An explicit [markers] service takes priority over its marker service.
  final Monaco? monaco;

  /// `contrib/inlineProgress` managers whose progress widgets this editor
  /// renders. One manager is typically shared by a host feature (rename,
  /// format, ...); the editor shows at most one clickable spinner per manager
  /// once the manager's show delay elapsed, and cancels the operation when the
  /// spinner is clicked. Managers stay caller-owned and are never disposed by
  /// the widget.
  final List<InlineProgressManager> inlineProgressManagers;

  /// Configuration for the floating editor toolbar
  /// (`contrib/floatingMenu`, MON-F-19).
  ///
  /// Upstream renders `MenuId.EditorContent`'s primary actions at the bottom
  /// right corner whenever the menu has any. This port has no workbench menu
  /// service, so the toolbar is configured through [FloatingMenuConfig]:
  /// `actions == null` (the default) uses the editor's default action list
  /// (Format Document when a formatter is registered, Inspect Tokens and Quick
  /// Command); an explicit list replaces it, and [FloatingMenuConfig.disabled]
  /// hides the toolbar. Per-action `when` / `enablement` expressions are
  /// evaluated against the editor's context keys, and the toolbar re-evaluates
  /// them on every rebuild. See `lib/src/monaco/controller/floating_menu.dart`
  /// for the full list of differences from upstream's menu service.
  final FloatingMenuConfig floatingMenu;

  /// Optional hover service; results are shown in a small overlay (M7).
  ///
  /// The service also owns the `editor.hover.*` options
  /// ([MonacoHoverOptions]): `delay`, `hidingDelay`, `sticky`, `above` and
  /// `enabled` are read from `hoverService.options` (upstream defaults when
  /// omitted).
  final HoverService? hoverService;

  /// Optional completion service; a basic suggest list is shown while typing (M8).
  final CompletionService? completionService;

  /// Optional signature-help service; a basic signature overlay is shown (M8).
  final SignatureHelpService? signatureHelpService;

  /// Optional document-symbol service; Ctrl/Cmd+Shift+O opens a symbol picker (M9).
  final DocumentSymbolService? documentSymbolService;

  /// Quick-outline side-by-side direction (`'right'` or `'down'`) mirroring
  /// upstream `openSideBySideDirection`. When set together with
  /// [onOpenSymbolToSide], every symbol row gets an "Open to the Side/Bottom"
  /// button; activating it calls [onOpenSymbolToSide] instead of navigating in
  /// place.
  final String? openSymbolToSideDirection;

  /// Host hook invoked by the quick-outline side-by-side button. The host opens
  /// [symbol]'s selection range in another pane; the picker closes without
  /// moving the current editor's selection.
  final ValueChanged<DocumentSymbol>? onOpenSymbolToSide;

  /// Optional definition service; F12 opens a definition picker (M9).
  final DefinitionService? definitionService;

  /// Optional declaration service
  /// (`contrib/gotoSymbol/browser/goToCommands.ts` `DeclarationAction`).
  ///
  /// `editor.action.peekDeclaration` queries it when it has providers for the
  /// current language and otherwise falls back to [definitionService] (the
  /// port's documented fallback, because hosts rarely register a declaration
  /// provider upstream either).
  final DeclarationService? declarationService;

  /// Optional reference service; Shift+F12 opens a reference picker (M9).
  final ReferenceService? referenceService;

  /// Optional code-action service; Ctrl/Cmd+. opens a code-action picker (M9).
  final CodeActionService? codeActionService;

  /// Optional rename service; F2 opens a rename input (M9).
  final RenameService? renameService;

  /// Host storage for accepted-suggestion memory (`editor.suggest.
  /// shareSuggestSelections`). Upstream `SuggestMemoryService` persists the
  /// strategy JSON to `StorageScope.PROFILE` when sharing is on and
  /// `StorageScope.WORKSPACE` otherwise (`suggestMemory.ts:293-312`); the
  /// port keeps the memory in widgets, so the host supplies the two halves.
  /// [save] is called when the memory is stored for a mode and when the
  /// widget disposes; [load] returns the stored JSON for a mode (null =
  /// nothing stored).
  final void Function(String mode, String json)? onSuggestMemorySave;
  final String? Function(String mode)? onSuggestMemoryLoad;

  /// Optional new-symbol-name service; the rename input lists its suggestions
  /// (`renameWidget.ts` `RenameCandidateListView`).
  final NewSymbolNameService? newSymbolNameService;

  /// Called for a definition/reference location that carries another URI; the
  /// host is responsible for opening it (M9).
  final ValueChanged<MonacoLocation>? onOpenLocation;

  /// Optional workspace-symbol service; Ctrl/Cmd+T opens a picker (M9).
  final WorkspaceSymbolService? workspaceSymbolService;

  /// Optional inline-completion service; ghost text is shown at the caret (M10).
  final InlineCompletionService? inlineCompletionService;

  /// Optional document-link service; links are drawn as underlines (M10).
  final DocumentLinkService? documentLinkService;

  /// Called when a link is Ctrl/Cmd+clicked (M10).
  final ValueChanged<String>? onOpenLink;

  /// Context-menu "Share…" hook. When supplied, the menu offers a Share item
  /// that receives the selected text (or the whole document when the selection
  /// is empty). Upstream gets this from workbench share contributions.
  final ValueChanged<String>? onShare;

  /// Context-menu "Copy As → HTML" hook. When supplied, the menu offers a
  /// "Copy as HTML" item that receives the selected text (or the whole
  /// document); the host writes the syntax-highlighted clipboard payload.
  final ValueChanged<String>? onCopyAsHtml;

  /// Optional inlay-hint service; hints are drawn inline (M10).
  final InlayHintService? inlayHintService;

  /// Optional document-color service; colors are drawn as underlines (M10).
  final DocumentColorService? documentColorService;

  /// Optional host handle for opening the color picker at a decoration
  /// position or an explicit range (the
  /// `editor.action.showOrFocusStandaloneColorPicker` entry point of upstream's
  /// colorPicker contribution).
  final ColorPickerHost? colorPickerHost;

  /// Optional command palette MRU history (`CommandsHistory`, upstream
  /// `CommandsHistory`). When supplied the host owns persistence
  /// (`CommandsHistory.storage`) and the same history is shared by several
  /// editors; otherwise the widget keeps an in-memory one that is saved on
  /// dispose when a storage was attached.
  final CommandsHistory? commandHistory;

  /// Command ids to present as "commonly used" in the command palette.
  ///
  /// Mirrors upstream `ICommandsQuickAccessOptions.suggestedCommandIds`
  /// (`src/vs/platform/quickinput/browser/commandsQuickAccess.ts`), which the
  /// workbench fills from `commandPaletteSuggestedCommandIds` when
  /// `experimental.suggestCommands` is on. The standalone Monaco provider is
  /// constructed without that option, so the default (`null`) keeps the plain
  /// command list; a host can opt in by supplying ids the palette sorts first
  /// and groups under the "commonly used" separator (upstream
  /// `localize('commonlyUsed', "commonly used")`).
  final Set<String>? suggestedCommandIds;

  /// Optional code-lens service; lenses are drawn at line starts (M10).
  final CodeLensService? codeLensService;

  /// Optional folding-range service (`contrib/folding/browser/folding.ts` +
  /// `FoldingController.getRangeProvider`): when supplied, the editor computes
  /// its foldable ranges from the registered [FoldingRangeProvider]s.
  ///
  /// The service is only consulted when neither [foldingRegions] nor
  /// [collapsedRegions] is given: an explicit range list is the host's own
  /// folding model and is never overwritten. Provider results refresh on
  /// content, model, language and provider-registry changes, are version
  /// guarded, and are truncated by `editor.foldingMaximumRegions`.
  final FoldingRangeService? foldingRangeService;

  /// Called when a code lens is clicked; the host resolves the command id.
  final ValueChanged<MonacoCommand>? onCodeLensCommand;

  /// Optional semantic-token service; tokens are drawn as coloured underlines (M10).
  final SemanticTokensService? semanticTokensService;

  /// Optional document-range semantic-token service
  /// (`contrib/semanticTokens/browser/viewportSemanticTokens.ts` —
  /// `ViewportSemanticTokensContribution`).
  ///
  /// While the document-wide provider has not produced complete tokens and a
  /// range provider matches the language, the editor requests the tokens of the
  /// visible ranges (100ms debounced) and merges them per line; a completed
  /// document-wide token set suppresses those requests and clears what the
  /// range pass had applied (`hasCompleteSemanticTokens()` upstream).
  final DocumentRangeSemanticTokensService? rangeSemanticTokensService;

  /// Optional occurrence-highlight service used by the word highlighter
  /// (`contrib/wordHighlighter`). When set it replaces the controller's
  /// default service; when omitted the controller's own
  /// `documentHighlightService` is used (providers can be registered on it).
  final DocumentHighlightService? documentHighlightService;

  /// Optional linked-editing range service (`contrib/linkedEditing`). When set
  /// it replaces the controller's default service; when omitted the
  /// controller's own `linkedEditingRangeService` is used (providers can be
  /// registered on it).
  final LinkedEditingRangeService? linkedEditingRangeService;

  /// Optional unicode highlighter service (`contrib/unicodeHighlighter`).
  ///
  /// When set its options/workspace-trust/locale configuration are used as-is
  /// and the editor renders its highlights through [EditorDecoration]s. When
  /// omitted the editor owns one configured from the `unicodeHighlight`
  /// editor option merged with the upstream per-language defaults
  /// (plaintext/diff disable ambiguous and invisible-character highlighting).
  final UnicodeHighlighter? unicodeHighlighter;

  /// Locale sources for the `_os` / `_vscode` placeholders of
  /// `editor.unicodeHighlight.allowedLocales` when the editor owns its
  /// highlighter ([unicodeHighlighter] is null).
  ///
  /// Upstream resolves them inside the contribution
  /// (`UnicodeHighlighter._updateHighlighter`): `_os` from
  /// `safeIntl.NumberFormat().resolvedOptions().locale` and `_vscode` from
  /// `platform.language` (`(_locale || navigator.language || 'en')`). A Dart
  /// widget has neither `Intl` nor `navigator`, so the host injects them here;
  /// see [MonacoUnicodeLocaleDetection.platformLocale], which applies the same
  /// chain to the host's platform locale.
  ///
  /// When omitted *and* no [unicodeHighlighter] is supplied, `_vscode` falls
  /// back to the upstream `'en'` (the documented "no `navigator.language`"
  /// deviation) and `_os` is dropped, exactly like a
  /// `UnicodeHighlighter` without locales. A host [unicodeHighlighter] keeps
  /// its own locale configuration.
  final MonacoUnicodeLocaleDetection? unicodeHighlightLocale;

  /// Host confirmation service for `unusualLineTerminators: prompt`,
  /// equivalent to upstream's `IDialogService.confirm`.
  ///
  /// When set the editor forwards it to the controller and never shows its
  /// built-in prompt dialog. When omitted (and no [onUnusualLineTerminatorsConfirm]
  /// is provided) the editor shows the built-in dialog; see
  /// [onUnusualLineTerminatorsPrompt] to take over the prompt UI instead.
  final UnusualLineTerminatorsConfirmationService?
  unusualLineTerminatorsConfirmationService;

  /// Callback form of [unusualLineTerminatorsConfirmationService]: returns
  /// true for "Remove Unusual Line Terminators" and false for "Ignore".
  ///
  /// Ignored when [unusualLineTerminatorsConfirmationService] is set.
  final UnusualLineTerminatorsConfirmCallback? onUnusualLineTerminatorsConfirm;

  /// Called when the controller raises an unusual-line-terminators prompt and
  /// no confirmation service/callback is attached.
  ///
  /// When set the host owns the prompt UI; the editor does not show its
  /// built-in dialog and the host resolves the prompt through
  /// `controller.confirmUnusualLineTerminators()` /
  /// `controller.ignoreUnusualLineTerminators()`.
  final void Function(UnusualLineTerminatorsPrompt prompt)?
  onUnusualLineTerminatorsPrompt;

  /// Moves Flutter focus when Tab focus mode is on (`editorTabMovesFocus`) or
  /// the model is read-only. See [MonacoEditorView.onMoveFocus].
  ///
  /// When omitted the editor moves focus through the enclosing
  /// `FocusTraversalGroup` (`nextFocus`/`previousFocus`); returning false lets
  /// the event continue to Flutter's own traversal.
  final MonacoTabFocusMover? onMoveFocus;

  /// Accessibility announcement hook. When set, controller announcements
  /// (for example anchorSelect's "Anchor set at 2:3") are delivered here
  /// instead of `SemanticsService.announce`. Headless callers can also listen
  /// on [MonacoEditorController.addAnnouncementListener].
  final ValueChanged<String>? onAnnounce;

  /// Extra keybinding rules merged with the platform defaults.
  final List<KeybindingRule> extraKeybindings;

  /// Optional host decorations merged with built-in markers/find/links.
  final List<EditorDecoration> decorations;

  /// Optional mutable decoration collections merged with [decorations].
  ///
  /// Each [EditorDecorationCollection] is a host-owned [ChangeNotifier]: the
  /// editor listens to it and repaints when the host calls `set`/`append`/
  /// `clear`/`remove`, without the host rebuilding the widget. Listener
  /// bookkeeping follows widget updates and disposal.
  final List<EditorDecorationCollection> decorationCollections;

  /// Host-provided collapsed fold regions (e.g. editable diff hiding unchanged lines).
  final List<FoldingRegion> collapsedRegions;

  /// All foldable regions (collapsed or expanded) for gutter fold controls.
  /// When empty, [collapsedRegions] is used as the region list.
  final List<FoldingRegion> foldingRegions;

  /// Model line the editor should scroll minimally into view when it changes.
  ///
  /// Used by the editable diff's hunk navigation; hosts normally drive scrolling
  /// through the controller selection instead.
  final int? revealLine;

  /// Drop/paste edit provider controller (`contrib/dropOrPasteInto`).
  ///
  /// When omitted the widget owns a default one with the upstream default
  /// providers (plain text, absolute path, workspace-relative path, HTML on
  /// paste). The same instance is forwarded to the inner `MonacoEditorView` so
  /// its drag target and this widget's paste-as chooser share the registry.
  /// Pass your own controller to register providers, or to call
  /// [DropIntoEditorController.pasteInto] / [DropIntoEditorController.pasteAs].
  final DropIntoEditorController? dropIntoEditor;

  /// Whether drag-and-drop into the editor runs the drop providers
  /// (`editor.dropIntoEditor.enabled`). When false the inner view does not
  /// accept drags at all (upstream disables the contribution).
  final bool dropIntoEditorEnabled;

  @override
  @visibleForTesting
  State<SemiCodeEditor> createState() => _SemiCodeEditorState();
}

/// Public typed facade of [SemiCodeEditor]'s state, for tests.
///
/// The production state class is private; a test obtains this facade with
/// `tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))` and uses
/// it to observe hover plumbing that upstream exposes through DOM
/// (`hoverElement.innerText`) or through the accessible view providers.
@visibleForTesting
abstract class SemiCodeEditorStateOf extends State<SemiCodeEditor> {
  SemiCodeEditorStateOf();

  /// `SuggestWidget.isFrozen()` (`suggestWidget.ts:803-805`): the widget keeps
  /// the last completion model after typing filtered everything out of a
  /// manually triggered session.
  bool get suggestWidgetFrozenForTest;

  /// The text the hover accessible view / accessibility help presents for the
  /// open hover (`contrib/hover/browser/hoverAccessibleViews.ts`).
  ///
  /// [includeVerbosityActions] selects
  /// `HoverAccessibilityHelpProvider.provideContent` (which prefixes the
  /// focused row's supported verbosity action lines) instead of
  /// `HoverAccessibleViewProvider.provideContent`. Null while no hover is open.
  String? hoverAccessibleViewContentForTest({
    bool includeVerbosityActions = false,
  });

  /// The `innerText`-equivalent of rendered hover row [index] (the text
  /// `HoverCopyButton` copies), or null when that row is not rendered.
  String? hoverRowInnerTextForTest(int index);

  /// The find contribution's context keys, for tests: the values
  /// `_buildKeyContext` publishes (`contrib/find/browser/findModel.ts`
  /// `CONTEXT_FIND_WIDGET_VISIBLE` / `CONTEXT_FIND_INPUT_FOCUSED` /
  /// `CONTEXT_REPLACE_INPUT_FOCUSED` / `CONTEXT_FIND_WIDGET_FOCUSED`).
  Map<String, bool> findContextKeysForTest();

  /// The context keys the inline suggestion keybinding `when` clauses read
  /// (`InlineCompletionContextKeys` + `editorHoverFocused` +
  /// `accessibilityModeEnabled` + `editor.hasSelection`), as published by
  /// `_buildKeyContext`.
  Map<String, Object?> inlineSuggestionContextKeysForTest();

  /// The suggest contribution's item/state context keys, for tests: the values
  /// `_buildKeyContext` publishes for `contrib/suggest/browser/suggest.ts`
  /// `Context` — `suggestWidgetDetailsVisible`, `suggestWidgetDetailsFocused`,
  /// `suggestionMakesTextEdit`, `suggestionHasInsertAndReplaceRange`,
  /// `suggestionInsertMode` and `suggestionCanResolve`.
  Map<String, Object?> suggestContextKeysForTest();

  /// Moves focus into the visible suggest details pane (`focused: true`) or
  /// back out of it (`focused: false`), mirroring what
  /// `SuggestWidget.toggleDetailsFocus` / `SuggestDetailsWidget.focus` do for
  /// the `suggestWidgetDetailsFocused` context key. The details pane is only
  /// focusable while it is rendered (details visible + focused item).
  void focusSuggestDetailsForTest({required bool focused});

  /// `SectionHeaderDetector.computeSectionHeaders.isScheduled()` — whether a
  /// minimap section-header recompute is pending in the `RunOnceScheduler`.
  bool get minimapSectionHeadersScheduledForTest;

  /// Lowers/restores the `TextModel._MODEL_SYNC_LIMIT` used by the
  /// section-header detector's `isTooLargeForSyncing()` guard, so tests can
  /// exercise the guard without building a 50 MB document.
  set minimapSectionHeaderModelSyncLimitForTest(int value);
}

class _SemiCodeEditorState extends SemiCodeEditorStateOf
    with WidgetsBindingObserver {
  Monaco get _monaco => widget.monaco ?? Monaco.instance;
  MarkerService get _markerService => widget.markers ?? _monaco.markers;
  MonacoEditorController? _ownedController;
  MonacoEditorController get _controller =>
      widget.controller ?? _ownedController!;

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  FocusNode? _ownedFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  DropIntoEditorController? _ownedDropController;

  /// The drop/paste controller backing the inner view's drag target and this
  /// widget's paste-as commands; defaults to a lazily created one.
  DropIntoEditorController get _dropController =>
      widget.dropIntoEditor ??
      (_ownedDropController ??= DropIntoEditorController());

  // `contrib/inlineProgress` managers created by upstream's built-in
  // contributions: `dropIntoEditorController.ts` owns
  // `InlineProgressManager('dropIntoEditor')`, `copyPasteController.ts` owns
  // `InlineProgressManager('pasteIntoEditor')`. They are editor-owned, always
  // subscribed, and render next to the host-supplied managers.
  final InlineProgressManager _dropProgressManager =
      InlineProgressManager.dropIntoEditor();
  final InlineProgressManager _pasteProgressManager =
      InlineProgressManager.pasteIntoEditor();

  /// All managers whose progress widgets this editor renders: the
  /// host-supplied [SemiCodeEditor.inlineProgressManagers] plus the built-in
  /// drop/paste managers.
  List<InlineProgressManager> get _inlineProgressManagersForView =>
      <InlineProgressManager>[
        ...widget.inlineProgressManagers,
        _dropProgressManager,
        _pasteProgressManager,
      ];

  /// The open post-edit chooser, mirrored from the controller's selector.
  DropPasteSelectorRequest? _dropPasteSelector;
  void Function()? _dropSelectorListener;

  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;
  late ViewModel _viewModel;
  LineHeightsManager? _ownedLineHeights;

  /// CodeLens zones owned by this editor (one zone per model line with lenses).
  late final ViewZoneController _codeLensZones;

  /// Effective zone set handed to the internal view, the gutter and overlays:
  /// this editor's CodeLens zones plus any host-supplied
  /// [SemiCodeEditor.viewZoneController] zones. Always non-null so the layout
  /// path is one code path whether or not zones are in use.
  late final ViewZoneController _mergedViewZones;
  BracketColorizer? _bracketColorizer;
  EditorInputBridge? _inputBridge;
  FindController? _findController;
  final TextEditingController _findSearchController = TextEditingController();
  final TextEditingController _findReplaceController = TextEditingController();
  final FocusNode _findFocus = FocusNode();
  final FocusNode _replaceFocus = FocusNode();

  /// `findWidget.ts` `dom.trackFocus(this._domNode)` — the whole find widget,
  /// the source of `CONTEXT_FIND_WIDGET_FOCUSED`. `FocusNode.hasFocus` is true
  /// for an ancestor of the primary focus, so wrapping the bar in a `Focus`
  /// with this node makes it true while any element inside the bar (either
  /// input or a button) has focus.
  final FocusNode _findWidgetFocus = FocusNode(debugLabel: 'monaco-find');

  bool _findVisible = false;

  /// `FindOptionsWidget` visibility (`findOptionsWidget.ts` `_revealTemporarily`):
  /// shown for 2000ms when a multicursor action asks the Find widget which
  /// options the occurrence search used.
  bool _findOptionsWidgetVisible = false;
  Timer? _findOptionsWidgetHideTimer;
  bool _findReplaceVisible = false;
  bool _findMatchCase = false;
  bool _findWholeWord = false;
  bool _findRegex = false;
  bool _findPreserveCase = false;
  bool _findInSelection = false;
  List<Range> _findSelectionSeeds = const <Range>[];
  final List<String> _findHistory = <String>[];
  int _findHistoryIndex = -1;
  final List<String> _replaceHistory = <String>[];
  int _replaceHistoryIndex = -1;

  /// `MoveToMatchFindAction.run`'s `quickInputService.createInputBox()`:
  /// the port renders a minimal inline input box for the match number.
  bool _findGotoMatchVisible = false;
  String? _findGotoMatchValidation;
  final TextEditingController _findGotoMatchController =
      TextEditingController();
  final FocusNode _findGotoMatchFocus = FocusNode(
    debugLabel: 'monaco-find-goto-match',
  );
  Offset? _contextMenuPosition;
  int _contextMenuIndex = 0;

  /// First chord of a two-chord command (`Ctrl+K ...`) consumed by the preview
  /// handler so it resolves against the widget's full context (focus plus the
  /// controller-owned keys `selectionAnchorSet` / `hasWordHighlights` /
  /// `LinkedEditingInputVisible`). The bare `MonacoEditorView` also gets those
  /// keys through `controller.applyContextKeys`, so both paths agree.
  EditorKeyChord? _pendingSequenceChord;
  Timer? _hoverTimer;
  Timer? _hoverHideTimer;
  Timer? _hoverLoadingTimer;
  Position? _hoverPosition;

  /// Upstream `HoverRangeAnchor.range`: the range the content hover answers
  /// for. A mouse hover anchors at the range of the word/line under the
  /// pointer (`MouseTargetRange`), the caret hover at the collapsed caret
  /// range; every hover participant filters on it. Null while no hover is
  /// anchored (a null anchor is upstream's other `HoverAnchor` type, the
  /// foreign-element one, which no content participant answers for).
  Range? _hoverAnchorRange;

  /// The position the last completed hover operation answered for, so an
  /// inlay-hint hover part is only merged once the delay (`editor.hover.delay`)
  /// elapsed — upstream's hover participant runs inside the hover operation.
  Position? _hoverAnswerPosition;
  MonacoHover? _hover;
  bool _hoverLoading = false;
  bool _hoverPointerOver = false;

  /// 1:1: `ContentHoverRendered._focusedHoverPartIndex`: the rendered hover row
  /// (`RenderedMarkdownHoverPart`) the verbosity actions target when their
  /// command runs without an `index` argument. -1 while no row has focus.
  int _hoverFocusedPartIndex = -1;

  /// `innerText` of each rendered hover row, captured from the spans the last
  /// paint laid out with [parseMonacoMarkdown] (`markdownHoverParticipant.ts`
  /// `getAccessibleContent` reads `hoverElement.innerText`; the port has no DOM
  /// and therefore reads the painted span tree). Indexed like the rendered
  /// rows, so `_hoverRowAccessibleContent` sees exactly what is on screen.
  final Map<int, String> _hoverRowInnerText = <int, String>{};

  /// The rendered hover row the pointer is over (`.hover-row-with-copy:hover`
  /// upstream: hovering a row reveals its copy button), -1 when none.
  int _hoverRowUnderPointer = -1;

  /// The anchor the hover last had, kept across the pointer leaving the
  /// editor's text for the hover widget itself (`ContentHoverController` keeps
  /// showing the hover while the pointer is over it).
  Position? _hoverPointerLeavePosition;

  /// Whether [_buildHoverOverlay] painted a hover in the last frame.
  ///
  /// A mouse move can arrive in a frame where the hover state has already been
  /// cleared but the overlay was still painted; the port keeps the hover open
  /// for the pointer until the next frame decides, exactly as a DOM widget the
  /// pointer is resting on would (`editor.hover.sticky`).
  bool _hoverOverlayOnScreen = false;

  /// Whether the pointer is currently over a hover copy button. A press while
  /// it is must run the button instead of dismissing the hover (upstream
  /// `HoverCopyButton` is a `ClickAction`, which stops the event).
  bool _copyButtonUnderPointer = false;

  /// 1:1: `GotoDefinitionAtPositionEditorContribution`'s `_lastHover`
  /// (`contrib/gotoSymbol/browser/link/goToDefinitionAtPosition.ts`), which is
  /// also a hover participant upstream: while it is set, the definition
  /// preview hover is open at the caret. It is the dedicated path behind
  /// `editor.action.showDefinitionPreviewHover`
  /// (`ShowDefinitionPreviewHoverAction`).
  ({
    Position position,
    Range range,
    List<MonacoLocation> locations,
    int selectedIndex,
  })?
  _definitionPreview;
  int _hoverRequest = 0;
  int _hoveredLinkIndex = -1;

  /// The anchor of the content hover, for tests (upstream has no such getter;
  /// `ContentHoverController.isHoverVisible` is the closest counterpart).
  @visibleForTesting
  Position? get hoverPositionForTest => _hoverPosition;

  /// Upstream `HoverRangeAnchor.range` of the open content hover, for tests
  /// (null while no range-anchored hover is open: the foreign-element anchor).
  @visibleForTesting
  Range? get hoverAnchorRangeForTest => _hoverAnchorRange;

  /// The unicode decorations currently published, for tests.
  @visibleForTesting
  List<UnicodeHighlight> get unicodeHighlightsForTest =>
      List<UnicodeHighlight>.unmodifiable(_unicodeHighlights);

  /// The participant rows for the current hover anchor, for tests.
  @visibleForTesting
  List<UnicodeHighlightHoverEntry> get unicodeHoverEntriesForTest {
    final Position? position = _hoverPosition;
    if (position == null) return const <UnicodeHighlightHoverEntry>[];
    return _unicodeHoverEntriesAt(_hoverAnchorRangeFor(position));
  }

  /// The position the last hover operation answered for, for tests.
  @visibleForTesting
  Position? get hoverAnswerPositionForTest => _hoverAnswerPosition;

  /// The user-level `editor.unicodeHighlight` values the
  /// `editor.action.unicodeHighlight.*` commands recorded (the port's stand-in
  /// for the configuration service), for tests.
  @visibleForTesting
  Map<String, Object?> get unicodeRuntimeOverridesForTest =>
      Map<String, Object?>.unmodifiable(_unicodeRuntimeOverrides);

  /// `SectionHeaderDetector.computeSectionHeaders.isScheduled()`.
  @visibleForTesting
  @override
  bool get minimapSectionHeadersScheduledForTest =>
      _minimapSectionHeaderTimer != null;

  /// Lowers/restores the `isTooLargeForSyncing()` limit for the section-header
  /// detector (see the state facade's
  /// `minimapSectionHeaderModelSyncLimitForTest`).
  @visibleForTesting
  @override
  set minimapSectionHeaderModelSyncLimitForTest(int value) {
    _minimapSectionHeaderModelSyncLimit = value;
  }

  /// Whether the link trigger modifier (Ctrl/Cmd) was held during the last
  /// hover sample. Upstream `LinkDetector._onEditorMouseMove` only activates
  /// `detected-link-active` while the trigger modifier (or a relevant key
  /// down) is active; plain hover still shows the hover message.
  bool _linkHoverActive = false;
  Timer? _suggestTimer;
  CompletionList? _suggestList;

  /// Selected row index; `-1` when the list has no focused suggestion
  /// (`SuggestContext.HasFocusedSuggestion` false, e.g.
  /// `editor.suggest.selectionMode: 'never'`).
  int _suggestIndex = 0;
  bool _suggestVisible = false;

  /// `SuggestWidget.State.Loading` (`suggestWidget.ts:57`): `showTriggered`
  /// (`:540-550`) only arms this for an *explicit* trigger (`editor.action.
  /// triggerSuggest`, `_isAuto == false`) and clears it again once the first
  /// completion model arrives (`showSuggestions`); the widget then shows
  /// `Loading...` until the providers answer.
  bool _suggestLoading = false;
  Timer? _suggestLoadingTimer;

  /// `SuggestWidget.State.Empty` (`suggestWidget.ts:57-59`): `showSuggestions`
  /// enters it when the completion model has no visible items and the trigger
  /// was explicit (`isAuto == false`; an automatic trigger hides instead). The
  /// widget then shows `No suggestions.` (`NO_SUGGESTIONS_MESSAGE`, `:108`).
  bool _suggestEmpty = false;

  /// `SuggestWidget.State.Frozen` (`suggestWidget.ts:61`): the widget keeps the
  /// previous completion model visible after typing filtered every item out,
  /// but only when IntelliSense was *manually* requested
  /// (`suggestModel.ts:818-826`: `!this._context.triggerOptions.auto` restores
  /// the old line context and freezes when it still has items; an automatic
  /// trigger cancels instead).
  bool _suggestFrozen = false;

  /// Whether the visible suggestion session was started by an automatic
  /// trigger (`triggerOptions.auto`), which decides the Empty/Frozen split.
  bool _suggestSessionAuto = true;

  /// `SuggestContext.DetailsVisible` (`suggestWidget.ts`
  /// `_ctxSuggestWidgetDetailsVisible`, backed by the `expandSuggestionDocs`
  /// storage key upstream): whether the user asked for the details side panel.
  /// It is a user preference that survives retriggers, so removing the list
  /// does not reset it.
  bool _suggestDetailsVisible = false;

  /// The text currently selected inside the details pane, from the pane's
  /// `SelectionArea` (`SelectedContent.plainText`), or null when nothing is
  /// selected. `suggestWidgetCopy` mirrors upstream's
  /// `document.execCommand('copy')` (`suggestController.ts:1133`), which
  /// copies the details DOM's current text selection; with no selection the
  /// clipboard is left untouched.
  String? _suggestDetailsSelectionText;

  /// Focus state of the details pane. Upstream binds
  /// `SuggestContext.DetailsFocused` (`suggestWidgetDetailsFocused`) from
  /// `dom.trackFocus(this._details.widget.domNode)` (`suggestWidget.ts:307-310`),
  /// true while any element inside the details widget has DOM focus. The
  /// details pane is only built while it is visible, so detaching it also
  /// clears `hasFocus`.
  final FocusNode _suggestDetailsFocus = FocusNode(
    debugLabel: 'monaco-suggest-details',
  );

  /// `SuggestContext.InsertMode`: the `editor.suggest.insertMode` option as
  /// read at controller construction and again on every `model.onDidTrigger`
  /// (`suggestController.ts:157-159`), so a mid-session option change reaches
  /// the key with the next trigger. It is an editor option, not a
  /// `CompletionItem` field.
  String _suggestInsertMode = 'insert';
  int _suggestRequest = 0;
  String _suggestBaseValue = '';
  bool _acceptingSuggest = false;
  final ScrollController _suggestScrollController = ScrollController();

  /// Scroll position of the details body (`SuggestDetailsWidget._body`),
  /// driven by the browser-default scrolling keys while the details pane owns
  /// focus.
  final ScrollController _suggestDetailsScrollController = ScrollController();
  bool _suppressSuggest = false;

  /// Cancels the in-flight suggest request (`SuggestModel.cancel`).
  CancellationTokenSource? _suggestToken;

  /// Per filtered item, the character indices of the label matched by the
  /// typed word (`CompletionModel` / `IconLabel` highlights).
  List<List<int>> _suggestMatches = const <List<int>>[];

  /// Accepted-suggestion memory for `editor.suggestSelection:
  /// recentlyUsed` (`LRUMemory`) and `recentlyUsedByPrefix` (`PrefixMemory`).
  final Map<String, ({int touch, CompletionItemKind kind, String insertText})>
  _suggestRecency =
      <String, ({int touch, CompletionItemKind kind, String insertText})>{};
  final Map<String, ({int touch, CompletionItemKind kind, String insertText})>
  _suggestPrefixRecency =
      <String, ({int touch, CompletionItemKind kind, String insertText})>{};
  int _suggestTouch = 0;

  /// The strategy the loaded memory belongs to (`editor.suggestSelection`).
  /// Upstream swaps and re-loads the strategy on mode change
  /// (`SuggestMemoryService._withStrategy`); the port does the same with its
  /// in-memory maps.
  String? _loadedSuggestSelectionMode;

  /// `shareSuggestSelections` scope prefix (upstream `StorageScope.PROFILE`
  /// vs `WORKSPACE`).
  String _suggestMemoryScope() {
    final Object? suggest = _options.optionValue('suggest');
    final Object? share =
        suggest is Map<String, Object?> ? suggest['shareSuggestSelections'] : false;
    return share == true ? 'profile:' : 'workspace:';
  }

  Timer? _signatureTimer;
  SignatureHelp? _signatureHelp;
  Position? _signaturePosition;
  int _signatureRequest = 0;
  bool _signaturePending = false;
  CancellationTokenSource? _signatureToken;
  SignatureHelpTriggerKind? _pendingSignatureKind;
  String? _pendingSignatureTriggerCharacter;
  SnippetSession? _snippetSession;
  bool _symbolPickerVisible = false;
  List<({DocumentSymbol symbol, String? container})> _symbolEntries =
      const <({DocumentSymbol symbol, String? container})>[];
  final TextEditingController _symbolFilterController = TextEditingController();
  final FocusNode _symbolFilterFocus = FocusNode();
  int _symbolIndex = 0;
  int _symbolRequest = 0;
  bool _locationPickerVisible = false;

  /// `ReferencesController._widget`: the references peek session, or `null`
  /// when no peek is open. `referenceSearchVisible` follows this.
  ReferencePeekController? _referencePeek;
  List<MonacoLocation> _locations = const <MonacoLocation>[];
  String _locationEmptyMessage = '未找到结果';
  int _locationIndex = 0;
  int _locationRequest = 0;
  String _locationPickerTitle = '定义';
  bool _codeActionPickerVisible = false;
  List<CodeAction> _codeActions = const <CodeAction>[];
  int _codeActionIndex = 0;
  int _codeActionPreviewIndex = -1;
  int _codeActionRequest = 0;
  CancellationTokenSource? _codeActionToken;
  Timer? _lightbulbTimer;
  CancellationTokenSource? _lightbulbToken;
  int _lightbulbRequest = 0;
  bool _lightbulbVisible = false;
  List<CodeAction> _lightbulbActions = const <CodeAction>[];
  bool _renameVisible = false;
  final TextEditingController _renameController = TextEditingController();
  final FocusNode _renameFocus = FocusNode();
  int _renameRequest = 0;
  String? _renameError;
  String? _renamePreview;
  String _renameOriginalName = '';
  Position? _renamePosition;
  Timer? _renamePreviewTimer;
  int _renamePreviewRequest = 0;

  /// Range resolved by `resolveRenameLocation` (upstream `loc.range`): the
  /// range the new-symbol-name providers are asked about.
  Range? _renameRange;

  /// `RenameWidget._candidates` + the rendered list
  /// (`RenameCandidateListView`).
  NewSymbolNameCandidateList? _renameCandidates;
  List<NewSymbolName> _renameSuggestions = const <NewSymbolName>[];

  /// Focused suggestion index; -1 means the input field owns the name
  /// (upstream `focusedCandidate === undefined`).
  int _renameSuggestionIndex = -1;
  CancellationTokenSource? _renameCandidateToken;
  bool _workspaceQueryVisible = false;
  final TextEditingController _workspaceQueryController =
      TextEditingController();
  final FocusNode _workspaceQueryFocus = FocusNode();
  int _workspaceQueryRequest = 0;
  List<WorkspaceSymbol> _workspaceSymbols = const <WorkspaceSymbol>[];
  int _workspaceSymbolIndex = 0;
  Timer? _inlineTimer;
  MonacoInlineCompletion? _inlineCompletion;
  int _inlineRequest = 0;
  bool _suppressInline = false;
  String _inlineBaseValue = '';

  /// The provider's candidates of the current inline completion request and
  /// the index of the selected one (`InlineCompletionsModel.
  /// _inlineCompletionItems` / `_selectedInlineCompletionId`). Empty once the
  /// ghost text is a derived remainder (typing, partial accept) or an inline
  /// quick suggestion.
  List<MonacoInlineCompletion> _inlineCompletionItems =
      const <MonacoInlineCompletion>[];
  int _inlineCompletionIndex = 0;

  /// Whether the candidate list was fetched explicitly and still describes the
  /// current document (`UpdateRequest.satisfies`,
  /// `inlineCompletionsSource.ts:577-584`: same position and model version);
  /// only such a list answers `next()` / `previous()` without asking the
  /// providers again.
  bool _inlineCompletionListExplicit = false;
  bool _inlineCompletionListCurrent = false;

  /// The explicit request a cycling action (`showNext` / `showPrevious`) is
  /// waiting on; a second one while it is in flight joins it instead of
  /// superseding it (`_updateOperation.value?.request.satisfies(request)`).
  Future<void>? _inlineCycleRequest;

  /// Whether the latest request answered with no items (`next()` /
  /// `previous()` then drop the suggestion).
  bool _inlineRequestEmpty = false;

  /// True while an inline completion request is in flight; the
  /// `offWhenInlineCompletions` quick-suggest path waits for it to settle
  /// (`_waitForInlineCompletionsAndTrigger`).
  bool _inlinePending = false;

  /// Cancels the in-flight inline completion request.
  CancellationTokenSource? _inlineToken;
  Timer? _linkTimer;
  List<MonacoDocumentLink> _documentLinks = const <MonacoDocumentLink>[];
  int _linkRequest = 0;
  CancellationTokenSource? _linkToken;
  MonacoDisposable? _linkRegistrySubscription;
  Timer? _inlayTimer;
  List<MonacoInlayHint> _inlayHints = const <MonacoInlayHint>[];
  int _inlayRequest = 0;
  CancellationTokenSource? _inlayToken;
  MonacoDisposable? _inlayChangeSubscription;
  String? _inlayChangeLanguage;
  InlayHintsFragments? _inlayFragments;
  InlayHintsInjectionLayer? _inlayLayer;

  /// The last seen `editor.inlayHints` group, for the configuration-change
  /// trigger (`InlayHintsController`'s `onDidChangeConfiguration` →
  /// `scheduler.schedule()` when `EditorOption.inlayHints` changed).
  MonacoInlayHintsOptions? _lastInlayHints;

  /// 1:1: `InlayHintsController._activeInlayHintPart` — the label part under
  /// the pointer, which drives the hover contents and the link gesture.
  InlayHintInjectedTextHit? _inlayHoveredHit;

  /// Cancels the lazily started `InlayHintItem.resolve` of the hovered part
  /// (`_installLinkGesture`'s `sessionStore` cancellation token).
  CancellationTokenSource? _inlayHoverResolveToken;
  Timer? _colorTimer;
  List<MonacoColorInformation> _documentColors =
      const <MonacoColorInformation>[];
  int _colorRequest = 0;
  MonacoDisposable? _colorRegistrySubscription;
  ColorPickerModel? _colorPickerModel;

  /// Last seen color-decorator options, used to detect the configuration
  /// changes `ColorDetector` reacts to.
  bool _lastColorDecorators = true;
  int _lastColorDecoratorsLimit = 500;
  MonacoDefaultColorDecorators _lastDefaultColorDecorators =
      MonacoDefaultColorDecorators.auto;

  /// Open editing session behind [_colorPickerModel] (`ColorPickerSession`).
  ///
  /// Owns the provider presentations and the document edits: the hover picker
  /// writes on every flush, the standalone picker only on apply/cancel.
  ColorPickerSession? _colorPickerSession;

  /// True while the picker's own edit is being applied
  /// (`editorUpdatedByColorPicker` upstream): the model-content listener must
  /// not treat that change as an external one and hide the picker.
  bool _colorPickerEditingModel = false;
  final FocusNode _colorPickerFocus = FocusNode(
    debugLabel: 'monaco-color-picker',
  );
  Timer? _lensTimer;
  List<MonacoCodeLens> _codeLenses = const <MonacoCodeLens>[];
  int _lensRequest = 0;
  CancellationTokenSource? _lensToken;
  CancellationTokenSource? _lensResolveToken;
  Timer? _lensResolveTimer;
  Timer? _lensExpiryTimer;
  MonacoDisposable? _codeLensRegistrySubscription;
  bool _lastCodeLensEnabled = true;
  bool _codeLensPickerVisible = false;
  List<({int index, MonacoCodeLens lens})> _codeLensPickerItems =
      const <({int index, MonacoCodeLens lens})>[];
  int _codeLensPickerIndex = 0;
  // `MessageController` bounds for the mouse-move dismissal: the anchor line
  // is learned when the message is shown, the first move fixes the bottom.
  ({int startLine, int endLine})? _messageMouseBounds;

  /// 1:1: `ModelSemanticColoring` — the document semantic-token driver.
  ///
  /// Holds the request lifecycle (debounce, single in-flight request,
  /// version-guarded stale responses, theme/provider refreshes) that used to be
  /// re-implemented inline here with a 150ms timer; `SemanticTokenRendering`
  /// owns it now so the widget only forwards events.
  SemanticTokenRendering? _semanticRendering;

  /// 1:1: `ViewportSemanticTokensContribution` — the document-range token
  /// driver, created only when [SemiCodeEditor.rangeSemanticTokensService] is
  /// supplied (the port has no services registry to pull it from).
  SemanticTokensViewportRendering? _semanticViewportRendering;

  /// `_rangeProvidersChangeListeners` upstream: the `onDidChange`
  /// subscriptions of the range providers selected for the language.
  final List<MonacoDisposable> _rangeProviderChangeListeners =
      <MonacoDisposable>[];

  /// `getDocumentRangeSemanticTokensProviderRegistry().onDidChange(...)`.
  MonacoDisposable? _rangeSemanticRegistrySubscription;

  // `contrib/unicodeHighlighter`: view-owned highlighter when the host did not
  // supply one, plus the last scan's decorations.
  UnicodeHighlighter? _ownedUnicodeHighlighter;
  List<UnicodeHighlight> _unicodeHighlights = const <UnicodeHighlight>[];

  /// Last scan's counts/`hasMore`, kept for the "many characters" banner.
  UnicodeHighlightsResult _unicodeResult = UnicodeHighlightsResult.empty;

  /// The banner `UnicodeHighlighter._updateState` shows when `hasMore` is set
  /// (null when hidden).
  UnicodeHighlighterBanner? _unicodeBanner;

  /// `_bannerClosed`: a banner the user dismissed stays closed until the model
  /// changes (`onDidChangeModel` resets it upstream).
  bool _unicodeBannerClosed = false;

  /// Widget-owned runtime overrides written by the unicode disable commands.
  ///
  /// Upstream writes them through `IConfigurationService.updateValue(...,
  /// ConfigurationTarget.USER)`, which the editor reads back. The port has no
  /// configuration service for these keys, so they stand in for the user-level
  /// `editor.unicodeHighlight` values.
  final Map<String, Object?> _unicodeRuntimeOverrides = <String, Object?>{};
  final Set<String> _registeredUnicodeCommandIds = <String>{};

  /// Rows of a running show-exclude-options pick, keyed by the temporary
  /// command id the quick access row carries.
  final Map<String, UnicodeExcludeOption> _pendingUnicodeExcludeOptions =
      <String, UnicodeExcludeOption>{};

  /// While a show-exclude-options pick runs, the quick-access command provider
  /// lists exactly these rows (`IQuickInputService.pick(options, ...)` is its
  /// own picker upstream).
  List<MonacoCommandMetadata>? _quickAccessEntriesOverride;
  Timer? _unicodeTimer;
  int _unicodeRequest = 0;

  /// Cancels the in-flight chunked scan when a newer one starts / on dispose.
  UnicodeHighlightCancellationToken? _unicodeCancel;

  // `contrib/unusualLineTerminators`: built-in prompt dialog state.
  UnusualLineTerminatorsPrompt? _unusualPrompt;
  bool _unusualPromptBusy = false;
  bool _unusualPromptReturnFocus = false;
  final FocusScopeNode _unusualDialogFocus = FocusScopeNode(
    debugLabel: 'monaco-unusual-line-terminators',
  );
  UnusualLineTerminatorsConfirmationService? _attachedUnusualService;
  bool _resolvingPendingUnusualPrompt = false;
  void Function(UnusualLineTerminatorsPrompt prompt)?
  _controllerUnusualPromptCallback;
  bool _unusualPromptCallbackOverridden = false;

  // `contrib/inlineProgress`: managers currently subscribed to. Host-owned;
  // listeners are attached on init/update and removed on dispose.
  final Set<InlineProgressManager> _inlineProgressManagers =
      Set<InlineProgressManager>.identity();

  bool _gotoLineVisible = false;
  String? _gotoLinePreview;
  final TextEditingController _gotoLineController = TextEditingController();
  final FocusNode _gotoLineFocus = FocusNode();
  bool _quickAccessVisible = false;
  _QuickAccessMode _quickAccessMode = _QuickAccessMode.command;
  final TextEditingController _quickAccessController = TextEditingController();
  final FocusNode _quickAccessFocus = FocusNode();
  final ScrollController _quickAccessScrollController = ScrollController();
  /// Focus owner of the modal error report; the palette filter keeps its own
  /// node so the dialog can be dismissed (`Escape`/`Enter`/OK) without
  /// closing the picker.
  final FocusNode _quickAccessErrorDialogFocus = FocusNode();
  int _quickAccessIndex = 0;
  String? _quickAccessError;
  /// Modal error shown for a command that rejected (`dialogService.error` in
  /// upstream `toCommandPick.accept`); `null` when nothing failed.
  ({String message, String? detail})? _quickAccessErrorDialog;

  /// Recently-used command ids whose row button was pressed in the current
  /// palette session. Upstream `TriggerAction.REMOVE_ITEM` drops the pick from
  /// the open picker; the Dart port filters those rows out of the rebuilt list
  /// until the filter changes (a new upstream `_getPicks` run), when the
  /// command returns under its normal group.
  final Set<String> _quickAccessRemovedIds = <String>{};
  late CommandsHistory _commandHistory;
  late KeybindingResolver _quickAccessKeyResolver;

  List<Selection> _lastSelections = const <Selection>[];
  Selection? _lastPrimary;
  bool _hadFocus = false;
  bool _mediaQueryHighContrast = false;
  bool _mediaQueryAccessibleNavigation = false;

  List<FoldingRegion> _foldingRegionsValue = const <FoldingRegion>[];

  /// Every replacement of the fold range set bumps this revision, so the
  /// sticky-scroll caches (sorted regions, start-line lookup, folding-model
  /// candidate) are rebuilt once per change instead of once per rebuild.
  int _foldingRegionsRevision = 0;

  List<FoldingRegion>? _sortedFoldRegionsValue;
  int _sortedFoldRegionsRevision = -1;
  Map<int, FoldingRegion>? _stickyFoldByStartValue;
  int _stickyFoldByStartRevision = -1;

  List<FoldingRegion> get _foldingRegions => _foldingRegionsValue;

  set _foldingRegions(List<FoldingRegion> value) {
    if (identical(value, _foldingRegionsValue)) return;
    _foldingRegionsValue = value;
    _foldingRegionsRevision++;
    _sortedFoldRegionsValue = null;
    _stickyFoldByStartValue = null;
    _stickyFoldingModelSource = null;
    _stickyRowsCacheKey = null;
    _stickyRowsCache = null;
  }

  /// The minimap section headers currently shown to the painter — the result
  /// of the last `RunOnceScheduler` run (`updateDecorations` in upstream
  /// terms). Content changes keep the previous list visible until the 250 ms
  /// debounce expires; model/language/language-configuration/minimap changes
  /// stop pending work and schedule a 0 ms run.
  List<SectionHeader> _minimapSectionHeaderCache = const <SectionHeader>[];

  /// The `RunOnceScheduler` of `SectionHeaderDetector`
  /// (`sectionHeaders.ts:25, 92-96`): a pending run, or null when none is
  /// scheduled (`isScheduled()` upstream).
  Timer? _minimapSectionHeaderTimer;

  /// The `editor.minimap` option snapshot last seen, so configuration changes
  /// can model `e.hasChanged(EditorOption.minimap)` (`sectionHeaders.ts:65-80`).
  Map<String, Object?>? _lastMinimapOptions;

  /// Whether `SectionHeaderDetector.createOptions` produced options at the
  /// last snapshot (`this.options !== undefined` upstream). While false, an
  /// option change does not take the `!e.hasChanged(minimap)` early return.
  bool _minimapSectionHeaderHasOptions = false;

  /// Model length limit used by the `model.isTooLargeForSyncing()` guard of
  /// `findSectionHeaders`; overridable through
  /// [SemiCodeEditorStateOf.minimapSectionHeaderModelSyncLimitForTest].
  int _minimapSectionHeaderModelSyncLimit = kSectionHeaderModelSyncLimit;

  /// `TokenizationRegistry.onDidChange` listener — the counterpart of
  /// `editor.onDidChangeModelTokens` (`sectionHeaders.ts:86-90`).
  void Function(TokenizationSupportChangedEvent)? _minimapTokenChangeListener;
  LanguageTokenizationRegistry? _minimapTokenRegistry;

  /// Language-configuration identity and language id the current scheduler
  /// snapshot was taken for. `LanguageConfigurationRegistry` has no change
  /// notification yet, so a replaced configuration is noticed on the next
  /// build and treated like `languageConfigurationService.onDidChange`.
  int? _minimapSectionHeaderConfigIdentity;
  String? _minimapSectionHeaderLanguageId;

  /// Whether the view computes [_foldingRegions] itself (upstream
  /// `FoldingController.getRangeProvider`) instead of using a host-supplied
  /// list: the [SemiCodeEditor.foldingRangeService] providers when the host
  /// supplied a service, and the [IndentRangeProvider] fallback when
  /// `editor.foldingStrategy` is `indentation` or no provider matches.
  bool _foldingFromComputed = false;

  /// The untruncated computed result (provider or indentation fallback) for
  /// the current document, so a
  /// `editor.foldingMaximumRegions` change re-truncates without re-querying
  /// (upstream re-runs `onModelChanged`; the stored ranges make that cheap and
  /// keep the request/version guard state intact).
  List<MonacoFoldingRange> _lastComputedFoldingRanges =
      const <MonacoFoldingRange>[];

  /// Guards async provider results: incremented per request, so a stale
  /// provider answer can never repopulate the fold model.
  int _foldingRequest = 0;
  CancellationTokenSource? _foldingToken;
  Timer? _foldingTimer;
  MonacoDisposable? _foldingRegistrySubscription;

  /// Last `editor.foldingMaximumRegions` applied, to detect option changes.
  int _lastFoldingMaximumRegions = 0;

  /// Last `editor.folding` value, to re-apply the projection when it toggles.
  bool _lastFoldingEnabled = true;

  /// Last `editor.foldingStrategy` value, to re-select the range provider
  /// (upstream `onFoldingStrategyChanged`).
  MonacoFoldingStrategy _lastFoldingStrategy = MonacoFoldingStrategy.auto;

  /// Upstream `foldingDecorations.ts`: expanded fold icons stay hidden until
  /// the pointer is over the gutter (`mouseover`), collapsed icons are always
  /// visible, `always` shows everything and `never` shows no icons.
  bool _foldControlsHovered = false;

  /// Collapsed start lines restored through
  /// [SemiCodeEditorHandle.restoreViewState] while the computed fold ranges are
  /// still being produced (upstream `FoldingController.restoreViewState` applies
  /// the memento to the folding model, which exists before the ranges arrive).
  /// Consumed by the next computed apply.
  Set<int>? _pendingFoldingRestore;

  /// Upstream `FoldingController._currentModelHasFoldedImports`: whether the
  /// current folding model already collapsed its `imports`-typed ranges for
  /// `editor.foldingImportsByDefault`.
  ///
  /// The option folds imports once per folding model: after the first pass,
  /// a user who expands the import block keeps it open across provider
  /// refreshes. Upstream resets the flag in `onModelChanged`, so this view
  /// clears it wherever it rebuilds the provider fold set.
  bool _currentModelHasFoldedImports = false;

  /// Index into the current sticky rows of the row under the pointer.
  ///
  /// Upstream highlights only the sticky line content
  /// (`editorStickyScrollHover.background` on `.sticky-line-content:hover`);
  /// this view paints the whole row so the hit target and the highlight agree.
  /// The index (not the model line) is what upstream's
  /// `StickyScrollController._showEndForLine` stores, so the Shift end-line
  /// preview keeps pointing at the same stack slot when the row it labels is
  /// re-rendered with the scope's end line.
  int? _stickyHoveredIndex;

  /// Index into the current sticky rows of the row that owns keyboard focus, or
  /// null when the sticky scroll widget is not focused.
  ///
  /// Upstream `StickyScrollController._focusedStickyElementIndex` is `-1` when
  /// unfocused; the port uses null so the "not focused" case cannot collide with
  /// the first row. `stickyScrollFocused` is published from this value.
  int? _stickyFocusedIndex;

  // --- Sticky model state (`StickyScrollController` / `StickyModelProvider`) --

  /// Async candidate-provider chain for the current
  /// `editor.stickyScroll.defaultModel` and symbol service. Null while the
  /// editor has no document-symbol providers, in which case the synchronous
  /// folding / indentation models below are the whole model.
  StickyModelProvider? _stickyModelProvider;
  String? _stickyModelProviderDefaultModel;

  /// Last model the provider chain produced, and whether the chain finished
  /// for the current configuration (so "no model" is distinguishable from
  /// "still computing").
  StickyModel? _stickyModel;
  bool _stickyModelResolved = false;
  int _stickyModelGeneration = 0;
  CancellationTokenSource? _stickyModelToken;
  Timer? _stickyModelTimer;
  final List<MonacoDisposable> _stickySymbolRegistrySubscriptions =
      <MonacoDisposable>[];

  /// Synchronous folding / indentation models and the inputs they were built
  /// from. They back the sticky widget while the async chain is pending and
  /// are the whole model when no symbol service is configured.
  StickyModel? _stickyFoldingModel;
  List<FoldingRegion>? _stickyFoldingModelSource;
  StickyModel? _stickyIndentationModel;
  List<StickyRange>? _stickyIndentationModelSource;
  List<StickyRange>? _stickyIndentationScopesCache;
  int? _stickyIndentationScopesVersion;
  String? _stickyIndentationScopesLanguageId;
  int? _stickyIndentationScopesTabSize;

  /// Per-build cache of the rendered sticky rows: `_stickyLines()` is called
  /// from the build method and from the sticky focus commands, and the model
  /// walk, the fold-region scan and the hidden-range filter are only valid for
  /// one scroll position and model version.
  Object? _stickyRowsCacheKey;
  List<({int line, String content, FoldingRegion? fold, int endLine})>?
  _stickyRowsCache;

  /// View-level commands this widget registered on [_controller]. They are
  /// removed on dispose or controller swap (the handler closes over this state
  /// and must not outlive the widget).
  final Set<String> _registeredViewCommandIds = <String>{};

  /// Decoration collections currently subscribed to.
  final Set<EditorDecorationCollection> _decorationCollections =
      Set<EditorDecorationCollection>.identity();

  /// lineDecorationsWidth (10) + folding controls (16).
  static const double _lineNumberPadding = 26;
  static const double _minGutterWidth = 40;
  static const String _codeLensZoneIdPrefix = 'codeLens:';

  /// Custom row heights in use: the host's manager or one owned by this editor
  /// when only [SemiCodeEditor.lineHeightDecorations] was supplied.
  LineHeightsManager? get _lineHeights =>
      widget.lineHeights ?? _ownedLineHeights;

  /// The vertical layout for the current state, resolving model-space line
  /// heights and view zones through the projection. Every vertical query in
  /// this widget (gutter, reveal, overlays, fold controls, ruler, sticky
  /// scroll) reads it instead of the fixed-height `EditorLineMetrics` helpers.
  ViewLayout _viewLayout({double? scrollTop, double? viewportHeight}) {
    return ViewLayout.compute(
      metrics: _metrics,
      viewModel: _viewModel,
      scrollTop: scrollTop ?? _scroll.scrollTop,
      viewportHeight: viewportHeight ?? _scroll.viewportHeight,
      overscanRows: 1,
      lineHeights: _lineHeights,
      viewZoneController: _mergedViewZones,
    );
  }

  /// Keeps the internally owned line-height manager in step with
  /// [SemiCodeEditor.lineHeightDecorations]. A host-supplied manager is never
  /// touched; the host owns its lifecycle and decoration set.
  void _syncLineHeightDecorations() {
    if (widget.lineHeights != null) return;
    final List<EditorLineHeightDecoration> decorations =
        widget.lineHeightDecorations;
    if (decorations.isEmpty) {
      _ownedLineHeights?.clear();
      return;
    }
    (_ownedLineHeights ??= LineHeightsManager()).apply(decorations, _viewModel);
  }

  /// Rebuilds [_mergedViewZones] after either zone source changes.
  ///
  /// CodeLens ids win on a collision: host zones whose id is reserved are
  /// skipped rather than throwing from `ViewZoneController.setZones`.
  void _syncMergedZones() {
    final List<ViewZoneSpec> next = <ViewZoneSpec>[..._codeLensZones.zones];
    final ViewZoneController? external = widget.viewZoneController;
    if (external != null) {
      for (final ViewZoneSpec zone in external.zones) {
        if (_codeLensZones.zoneById(zone.id) == null) next.add(zone);
      }
    }
    _mergedViewZones.setZones(next);
  }

  void _onViewZonesChanged() {
    if (mounted) setState(() {});
  }

  /// Scrolls so [viewLine] is visible, using the shared layout so padding,
  /// custom row heights and view zones above the line are included.
  void _revealViewLine(int viewLine) {
    _scroll.revealLineMinimalInLayout(viewLine, _viewLayout());
  }

  // -------------------------------------------------------------------------
  // Imperative view API (`ICodeEditor`): view state, reveal, geometry queries
  // -------------------------------------------------------------------------

  /// Maps a model line to a view line, clamped into the current view model.
  int _clampViewLine(int modelLine) {
    final int maxView = math.max(1, _viewModel.viewLineCount);
    return _viewModel.modelToViewLine(modelLine, 1).clamp(1, maxView);
  }

  /// Vertical scroll offset that brings the view line into the requested
  /// position, mirroring upstream `VerticalRevealType`.
  double _scrollOffsetForReveal(
    ViewLayout layout,
    int viewLine,
    MonacoRevealType revealType,
  ) {
    final double lineTop = layout.lineTop(viewLine);
    final double lineBottom = layout.lineBottomIncludingAdjacentZone(viewLine);
    final double lineHeight = math.max(1, lineBottom - lineTop);
    final double viewportHeight = layout.viewportHeight;
    final double scrollTop = layout.scrollTop;
    final double viewportBottom = scrollTop + viewportHeight;
    final bool fullyVisible =
        lineTop >= scrollTop && lineBottom <= viewportBottom;

    switch (revealType) {
      case MonacoRevealType.simple:
      case MonacoRevealType.bottom:
        // Minimal scroll: only move when the line is outside the viewport.
        if (lineTop < scrollTop) return lineTop;
        if (lineBottom > viewportBottom) {
          return math.max(0, lineBottom - viewportHeight);
        }
        return scrollTop;
      case MonacoRevealType.center:
        return math.max(0, lineTop - (viewportHeight - lineHeight) / 2);
      case MonacoRevealType.centerIfOutsideViewport:
        if (fullyVisible) return scrollTop;
        return math.max(0, lineTop - (viewportHeight - lineHeight) / 2);
      case MonacoRevealType.top:
        return lineTop;
      case MonacoRevealType.nearTop:
        // Leave a ~20% (min 5 lines) gap above the target.
        final double gap = math.max(
          layout.lineHeight * 5,
          viewportHeight * 0.2,
        );
        return math.max(0, lineTop - gap);
      case MonacoRevealType.nearTopIfOutsideViewport:
        if (fullyVisible) return scrollTop;
        final double gap = math.max(
          layout.lineHeight * 5,
          viewportHeight * 0.2,
        );
        return math.max(0, lineTop - gap);
    }
  }

  void _applyReveal(
    int startModelLine,
    int endModelLine,
    MonacoRevealType revealType,
  ) {
    final ViewLayout layout = _viewLayout();
    final int startView = _clampViewLine(startModelLine);
    final int endView = _clampViewLine(endModelLine);
    final int firstView = math.min(startView, endView);
    final int lastView = math.max(startView, endView);
    double target;
    if (revealType == MonacoRevealType.simple ||
        revealType == MonacoRevealType.bottom) {
      // Range-aware minimal scroll.
      final double? offset = layout.scrollOffsetToRevealRange(
        firstView,
        lastView,
      );
      if (offset == null) return;
      target = offset;
    } else {
      target = _scrollOffsetForReveal(layout, firstView, revealType);
    }
    _scroll.setScrollPosition(top: target.clamp(0, layout.maxScrollTop));
  }

  void revealLine(
    int lineNumber, {
    MonacoRevealType revealType = MonacoRevealType.simple,
  }) {
    _applyReveal(lineNumber, lineNumber, revealType);
  }

  void revealLines(
    int startLineNumber,
    int endLineNumber, {
    MonacoRevealType revealType = MonacoRevealType.simple,
  }) {
    _applyReveal(startLineNumber, endLineNumber, revealType);
  }

  void revealPosition(
    Position position, {
    MonacoRevealType revealType = MonacoRevealType.simple,
    bool revealHorizontal = true,
  }) {
    _applyReveal(position.lineNumber, position.lineNumber, revealType);
    if (revealHorizontal) {
      final double x = (position.column - 1) * _metrics.charWidth;
      final double viewportWidth = _scroll.viewportWidth;
      final double scrollLeft = _scroll.scrollLeft;
      double target = scrollLeft;
      if (x < scrollLeft) {
        target = x;
      } else if (x > scrollLeft + viewportWidth) {
        target = x - viewportWidth + _metrics.charWidth;
      }
      if (target != scrollLeft) {
        _scroll.setScrollPosition(left: math.max(0, target));
      }
    }
  }

  void revealRange(
    Range range, {
    MonacoRevealType revealType = MonacoRevealType.simple,
    bool revealHorizontal = true,
  }) {
    _applyReveal(range.startLineNumber, range.endLineNumber, revealType);
    if (revealHorizontal) {
      final double x = (range.startColumn - 1) * _metrics.charWidth;
      final double viewportWidth = _scroll.viewportWidth;
      final double scrollLeft = _scroll.scrollLeft;
      double target = scrollLeft;
      if (x < scrollLeft) {
        target = x;
      } else if (x > scrollLeft + viewportWidth) {
        target = x - viewportWidth + _metrics.charWidth;
      }
      if (target != scrollLeft) {
        _scroll.setScrollPosition(left: math.max(0, target));
      }
    }
  }

  void setScrollPosition({double? top, double? left}) {
    _scroll.setScrollPosition(top: top, left: left);
  }

  MonacoEditorViewState saveViewState() {
    final List<int> collapsed = <int>[
      for (final FoldingRegion region in _foldingRegions)
        if (region.isCollapsed) region.startLine,
    ];
    return MonacoEditorViewState(
      selections: List<Selection>.unmodifiable(_controller.selections),
      scrollTop: _scroll.scrollTop,
      scrollLeft: _scroll.scrollLeft,
      collapsedFoldStartLines: List<int>.unmodifiable(collapsed),
      foldedImports: _currentModelHasFoldedImports,
    );
  }

  void restoreViewState(MonacoEditorViewState? state) {
    if (state == null) return;
    // Selections first: an empty list leaves the cursor alone (upstream).
    if (state.selections.isNotEmpty) {
      _controller.setSelections(state.selections);
    }
    // `foldedImports` (`folding.ts:216`): a model whose imports were folded by
    // the option keeps that flag so the restore does not re-fold them.
    _currentModelHasFoldedImports = state.foldedImports;
    // Folds: mark the matching regions collapsed, mirroring `_toggleFold`.
    final Set<int> collapsed = state.collapsedFoldStartLines.toSet();
    if (collapsed.isNotEmpty &&
        _foldingFromComputed &&
        _foldingRegions.isEmpty) {
      // The provider ranges are computed asynchronously; remember the memento
      // so the refresh can apply it (upstream applies it to the folding model,
      // which exists before the ranges do).
      _pendingFoldingRestore = collapsed;
    }
    final List<FoldingRegion> next = <FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        fold.copyWith(isCollapsed: collapsed.contains(fold.startLine)),
    ];
    if (!_sameFoldingRegions(next, _foldingRegions)) {
      setState(() => _foldingRegions = next);
      _viewModel.setCollapsedRegions(
        next.where((FoldingRegion fold) => fold.isCollapsed),
      );
    }
    // Scroll last: fold changes rebuild the view model, so apply the offset
    // against the fresh layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scroll.setScrollPosition(top: state.scrollTop, left: state.scrollLeft);
    });
  }

  List<Range> get visibleRanges {
    final ViewLayout layout = _viewLayout();
    final int first = layout.firstVisibleLine;
    final int last = layout.lastVisibleLine;
    final Document document = _controller.model;
    final int lineCount = document.getLineCount();
    final List<Range> ranges = <Range>[];
    int? runStart;
    int? runEnd;
    for (int viewLine = first; viewLine <= last; viewLine++) {
      final int modelLine = _viewModel.getModelLineNumber(viewLine);
      if (modelLine < 1 || modelLine > lineCount) continue;
      if (runStart == null) {
        runStart = modelLine;
        runEnd = modelLine;
      } else if (modelLine == runEnd! + 1) {
        runEnd = modelLine;
      } else {
        ranges.add(_lineRange(document, runStart, runEnd));
        runStart = modelLine;
        runEnd = modelLine;
      }
    }
    if (runStart != null) {
      ranges.add(_lineRange(document, runStart, runEnd!));
    }
    return ranges;
  }

  Range _lineRange(Document document, int startLine, int endLine) {
    return Range(startLine, 1, endLine, document.getLineMaxColumn(endLine));
  }

  double? getTopForLineNumber(int lineNumber) {
    if (!mounted) return null;
    final ViewLayout layout = _viewLayout();
    if (lineNumber <= 0) return _metrics.paddingTop;
    final int viewLine = _clampViewLine(lineNumber);
    return layout.lineTop(viewLine);
  }

  double? getBottomForLineNumber(int lineNumber) {
    if (!mounted) return null;
    final ViewLayout layout = _viewLayout();
    if (lineNumber <= 0) return _metrics.paddingTop;
    final int viewLine = _clampViewLine(lineNumber);
    return layout.lineBottomIncludingAdjacentZone(viewLine);
  }

  ({double top, double left, double height})? getScrolledVisiblePosition(
    Position position,
  ) {
    if (!mounted) return null;
    final Position viewPosition = _viewModel.modelToViewPosition(position);
    final ViewLayout layout = _viewLayout();
    final double top =
        layout.lineTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    return (top: top, left: left, height: layout.lineHeight);
  }

  /// Registers the view-level commands this widget owns (fold/unfold and the
  /// pickers/actions that only exist while the editor is mounted). Ids are
  /// tracked so a host-owned controller stops advertising them on dispose or
  /// controller swap, matching upstream disposable command registrations.
  void _registerViewCommands() {
    final Set<String> ids = <String>{
      ...MonacoViewCommands.allIds,
      ...MonacoQuickAccessCommands.uiActionIds,
      ...MonacoRenameCommands.allIds,
      // `referencesController.ts` / `goToCommands.ts`: the references peek
      // family is registered by the widget that owns the peek session (the
      // `referencePeekIds` list is deliberately excluded from `allIds`, which
      // is also consumed by hosts that have no peek).
      ...MonacoViewCommands.referencePeekIds,
    };
    for (final String id in ids) {
      _registerViewCommand(
        id,
        (Object? argument) => _runViewCommand(id, argument),
      );
    }
    // `contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`: the three
    // `registerAction2` disable actions plus the argument-only
    // `ShowExcludeOptions`. Upstream registers them at module scope; the port
    // registers them while the editor is mounted and they are read-only safe
    // (upstream precondition `undefined`; they only write configuration).
    for (final String id in MonacoUnicodeHighlightCommands.allIds) {
      _registerViewCommand(
        id,
        (Object? argument) => _runUnicodeHighlightCommand(id, argument),
      );
      _registeredUnicodeCommandIds.add(id);
    }
  }

  void _registerViewCommand(
    String id,
    void Function(Object? argument) handler,
  ) {
    _controller.registerCommand(
      id,
      handler,
      allowReadOnly: _viewCommandAllowsReadOnly(id),
      metadata: MonacoCommandCatalog.builtIn.metadataFor(id),
    );
    _registeredViewCommandIds.add(id);
  }

  /// Commands whose action edits the document or opens a writable suggestion
  /// session are blocked on read-only models by the controller, mirroring
  /// upstream's `writable` precondition. Everything else (folding, pickers,
  /// hover, context menu, palette, ...) stays available on read-only models.
  bool _viewCommandAllowsReadOnly(String id) {
    switch (id) {
      case MonacoViewCommands.insertColorWithStandaloneColorPicker:
      case MonacoViewCommands.rename:
      case MonacoViewCommands.triggerSuggest:
      case MonacoQuickAccessCommands.quickFix:
      case MonacoQuickAccessCommands.refactor:
      case MonacoQuickAccessCommands.sourceAction:
      case MonacoQuickAccessCommands.organizeImports:
      case MonacoViewCommands.replaceOne:
      case MonacoViewCommands.replaceAll:
      // `contrib/inlineCompletions/browser/controller/commands.ts`: every
      // inline suggestion action but `hide` has the `writable` precondition.
      case MonacoViewCommands.inlineSuggestTrigger:
      case MonacoViewCommands.inlineSuggestAccept:
      case MonacoViewCommands.inlineSuggestAcceptNextWord:
      case MonacoViewCommands.inlineSuggestAcceptNextLine:
      case MonacoViewCommands.inlineSuggestShowNext:
      case MonacoViewCommands.inlineSuggestShowPrevious:
      // `editor.action.pasteAs` / `editor.action.pasteAsText` edit the
      // document; upstream preconditions are `writable`.
      case MonacoDropOrPasteCommands.pasteAs:
      case MonacoDropOrPasteCommands.pasteAsText:
        return false;
      default:
        return true;
    }
  }

  /// Runs a view-level command registered in [_registerViewCommands].
  bool _runViewCommand(String id, Object? argument) {
    if (_runEditorUiAction(id, argument)) return true;
    switch (id) {
      // `contrib/rename/browser/rename.ts` editor commands. Their upstream
      // preconditions are `renameInputVisible` (and
      // `config.editor.rename.enablePreview` for the preview variant); a
      // command whose input is not open does nothing and reports false so a
      // keybinding falls through, like an unsatisfied precondition.
      // `contrib/inlineCompletions/browser/controller/commands.ts`.
      case MonacoViewCommands.inlineSuggestTrigger:
        _scheduleInlineCompletion(explicit: true);
        return true;
      case MonacoViewCommands.inlineSuggestAccept:
        _acceptInlineCompletion();
        return true;
      case MonacoViewCommands.inlineSuggestAcceptNextWord:
        _acceptInlineCompletionPartial();
        return true;
      case MonacoViewCommands.inlineSuggestAcceptNextLine:
        _acceptInlineCompletionPartial(line: true);
        return true;
      // `precondition: ContextKeyExpr.and(EditorContextKeys.writable,
      // InlineCompletionContextKeys.inlineSuggestionVisible)`: without a
      // suggestion the action is disabled and the key falls through.
      case MonacoViewCommands.inlineSuggestShowNext:
        if (_inlineCompletion == null) return false;
        unawaited(_deltaInlineCompletionIndex(1));
        return true;
      case MonacoViewCommands.inlineSuggestShowPrevious:
        if (_inlineCompletion == null) return false;
        unawaited(_deltaInlineCompletionIndex(-1));
        return true;
      case MonacoViewCommands.inlineSuggestHide:
        _hideInlineCompletion();
        return true;
      case MonacoRenameCommands.acceptRenameInput:
        if (!_renameVisible) return false;
        _acceptRenameInput();
        return true;
      case MonacoRenameCommands.acceptRenameInputWithPreview:
        if (!_renameVisible || !_renamePreviewEnabled) return false;
        _acceptRenameInput(wantsPreview: true);
        return true;
      case MonacoRenameCommands.cancelRenameInput:
        if (!_renameVisible) return false;
        _cancelRenameInput();
        return true;
      case MonacoRenameCommands.focusNextRenameSuggestion:
        if (!_renameVisible) return false;
        _focusNextRenameSuggestion();
        return true;
      case MonacoRenameCommands.focusPreviousRenameSuggestion:
        if (!_renameVisible) return false;
        _focusPreviousRenameSuggestion();
        return true;
      case MonacoQuickAccessCommands.quickCommand:
        _openQuickCommand();
        return true;
      case MonacoQuickAccessCommands.quickHelp:
        _openQuickHelp();
        return true;
      case MonacoViewCommands.fold:
        _foldAtCursor(collapse: true);
        return true;
      case MonacoViewCommands.unfold:
        _foldAtCursor(collapse: false);
        return true;
      case MonacoViewCommands.toggleFold:
        _foldAtCursor(collapse: null);
        return true;
      case MonacoViewCommands.foldRecursively:
        _foldAtCursor(collapse: true, recursive: true);
        return true;
      case MonacoViewCommands.unfoldRecursively:
        _foldAtCursor(collapse: false, recursive: true);
        return true;
      case MonacoViewCommands.toggleFoldRecursively:
        _foldAtCursor(collapse: null, recursive: true);
        return true;
      case MonacoViewCommands.foldAll:
        _foldAll(collapse: true);
        return true;
      case MonacoViewCommands.unfoldAll:
        _foldAll(collapse: false);
        return true;
      case MonacoViewCommands.gotoParentFold:
        _gotoFoldLine(_parentFoldLine());
        return true;
      case MonacoViewCommands.gotoPreviousFold:
        _gotoFoldLine(_previousFoldLine());
        return true;
      case MonacoViewCommands.gotoNextFold:
        _gotoFoldLine(_nextFoldLine());
        return true;
      case MonacoViewCommands.foldAllBlockComments:
        _foldAllBlockComments();
        return true;
      case MonacoViewCommands.foldAllMarkerRegions:
        _setMarkerRegionsCollapsed(collapse: true);
        return true;
      case MonacoViewCommands.unfoldAllMarkerRegions:
        _setMarkerRegionsCollapsed(collapse: false);
        return true;
      case MonacoViewCommands.foldAllExcept:
        _setCollapseStateForRest(collapse: true);
        return true;
      case MonacoViewCommands.unfoldAllExcept:
        _setCollapseStateForRest(collapse: false);
        return true;
      case MonacoViewCommands.toggleImportFold:
        _toggleImportFold();
        return true;
      case MonacoViewCommands.createFoldingRangeFromSelection:
        _createFoldingRangeFromSelection();
        return true;
      case MonacoViewCommands.removeManualFoldingRanges:
        _removeManualFoldingRanges();
        return true;
      case MonacoViewCommands.quickOutline:
        unawaited(_openSymbolPicker());
        return true;
      case MonacoViewCommands.revealDefinition:
        unawaited(_openDefinitionPicker());
        return true;
      case MonacoViewCommands.peekDefinition:
        unawaited(_openDefinitionPicker(forcePicker: true));
        return true;
      // `contrib/gotoSymbol/browser/goToCommands.ts:447` PeekDeclarationAction.
      case MonacoViewCommands.peekDeclaration:
        unawaited(_openDeclarationPicker());
        return true;
      // `contrib/gotoSymbol/browser/goToCommands.ts:403` GoToDeclarationAction
      // (`DeclarationAction`, `openInPeek: false`): the jump variant.
      case MonacoViewCommands.revealDeclaration:
        unawaited(_revealDeclaration());
        return true;
      // `contrib/gotoSymbol/browser/goToCommands.ts:743`
      // `GenericGoToLocationAction`: navigate to the location(s) the caller
      // passes as the command argument.
      case MonacoViewCommands.goToLocation:
        return _runGoToLocation(argument);
      case MonacoViewCommands.goToReferences:
        unawaited(_openReferencesPeek());
        return true;
      case MonacoViewCommands.peekReferences:
        unawaited(_openReferencesPeek(forcePeek: true));
        return true;
      // `MonacoViewCommands.referencePeekIds` (upstream `references.ts` /
      // `goToCommands.ts`). `findReferences`/`goToLocations`/`peekLocations`
      // are command-registry commands with arguments upstream; without an
      // argument the port resolves the position from the cursor.
      case MonacoViewCommands.findReferences:
        unawaited(_openReferencesPeek());
        return true;
      // `editor.action.peekLocations` (`goToCommands.ts`): the peek variant of
      // `goToLocations`. Both take `(uri, position, locations, multiple)`; the
      // port resolves the position from the cursor and the locations from the
      // reference provider, and `peekLocations` always opens the peek
      // (`openInPeek: true`) while `goToLocations` honours `multiple`
      // (`goto` jumps to the first location, `peek` opens the peek).
      case MonacoViewCommands.goToLocations:
        return _goToLocations(multiple: _goToLocationsMultiple());
      case MonacoViewCommands.peekLocations:
        unawaited(_openReferencesPeek(forcePeek: true));
        return true;
      case MonacoViewCommands.closeReferenceSearch:
        return _closeReferencesPeek();
      case MonacoViewCommands.goToNextReference:
        return _navigateReferencePeek(next: true);
      case MonacoViewCommands.goToPreviousReference:
        return _navigateReferencePeek(next: false);
      case MonacoViewCommands.gotoNextSymbolFromResult:
        return _navigateReferencePeek(next: true);
      case MonacoViewCommands.gotoNextSymbolFromResultCancel:
        return _closeReferencesPeek();
      case MonacoViewCommands.showContextMenu:
        _openContextMenuAtCaret();
        return true;
      case MonacoViewCommands.rename:
        unawaited(_openRename());
        return true;
      case MonacoViewCommands.gotoOffset:
        _openGotoLine(initialText: gotoLineOffsetPrefix);
        return true;
      case MonacoViewCommands.gotoLine:
        _openGotoLine();
        return true;
      case MonacoViewCommands.showHover:
        _showHoverAtCaret();
        return true;
      // `hoverActions.ts`: both verbosity actions carry the `hoverVisible`
      // precondition; an unsatisfied precondition means the action does
      // nothing, so the command runs but leaves the (hidden) hover alone.
      case MonacoViewCommands.increaseHoverVerbosity:
        return _handleHoverVerbosityCommand(
          MonacoHoverVerbosityAction.increase,
          argument,
        );
      case MonacoViewCommands.decreaseHoverVerbosity:
        return _handleHoverVerbosityCommand(
          MonacoHoverVerbosityAction.decrease,
          argument,
        );
      case MonacoViewCommands.showDefinitionPreviewHover:
        unawaited(_showDefinitionPreviewHover());
        return true;
      // `hoverAccessibleViews.ts` `HoverAccessibleViewProvider._getActionFor`:
      // these are the accessible view's own `Action`s; the handler is
      // `editor.getAction(INCREASE/DECREASE_HOVER_VERBOSITY_ACTION_ID).run({
      // index: focusedHoverPartIndex, focus: false })`. The port has no
      // accessible view surface to host them, so they run that same body
      // directly against the open hover.
      case MonacoViewCommands.increaseHoverVerbosityFromAccessibleView:
        return _handleHoverVerbosityFromAccessibleView(
          MonacoHoverVerbosityAction.increase,
        );
      case MonacoViewCommands.decreaseHoverVerbosityFromAccessibleView:
        return _handleHoverVerbosityFromAccessibleView(
          MonacoHoverVerbosityAction.decrease,
        );
      case MonacoViewCommands.triggerSuggest:
        _triggerSuggest();
        return true;
      case MonacoViewCommands.toggleSuggestionDetails:
        // `toggleSuggestionDetails` (`suggestController.ts`):
        // `if (SuggestContext.Visible && SuggestContext.HasFocusedSuggestion)`
        // then `widget.toggleDetails()`; otherwise the precondition fails and
        // the command is a no-op (reported as not run).
        if (_focusedSuggestItem == null) return false;
        _toggleSuggestionDetails();
        return true;
      case MonacoViewCommands.toggleSuggestionFocus:
        // `toggleSuggestionFocus` (`suggestController.ts:1050-1062`):
        // precondition `SuggestContext.Visible` (`suggestWidgetVisible`);
        // handler `widget.toggleDetailsFocus()`.
        if (!_suggestVisible) return false;
        _toggleSuggestionFocus();
        return true;
      case MonacoViewCommands.suggestWidgetCopy:
        // `suggestWidgetCopy` (`suggestController.ts:1119-1135`): precondition
        // `SuggestContext.DetailsFocused`; run body
        // `document.execCommand('copy')`, i.e. copy the details text
        // selection.
        if (!_suggestDetailsVisible || !_suggestDetailsFocus.hasFocus) {
          return false;
        }
        _copySuggestDetailsSelection();
        return true;
      case MonacoViewCommands.showOrFocusStandaloneColorPicker:
        // The color lookup re-runs the providers (upstream
        // `createColorHover`), so the command returns before the picker opens.
        unawaited(_showOrFocusStandaloneColorPicker());
        return true;
      case MonacoViewCommands.hideColorPicker:
        _closeColorPicker();
        return true;
      case MonacoViewCommands.insertColorWithStandaloneColorPicker:
        _applyColorPicker();
        return true;
      case MonacoViewCommands.toggleStickyScroll:
        // Upstream `ToggleStickyScroll.runEditorCommand`: when the sticky scroll
        // had focus, the editor takes it back after the toggle
        // (`if (isFocused) editor.focus()`).
        final bool stickyWasFocused = _stickyFocusedIndex != null;
        if (stickyWasFocused) {
          setState(() => _stickyFocusedIndex = null);
        }
        _controller.options = _options.copyWith(
          stickyScroll: !_options.stickyScroll,
        );
        if (stickyWasFocused) _focus.requestFocus();
        return true;
      // `contrib/stickyScroll/browser/stickyScrollActions.ts` focus family.
      case MonacoViewCommands.focusStickyScroll:
        return _focusStickyScroll();
      case MonacoViewCommands.selectNextStickyScrollLine:
        return _focusNextStickyScrollLine();
      case MonacoViewCommands.selectPreviousStickyScrollLine:
        return _focusPreviousStickyScrollLine();
      case MonacoViewCommands.goToFocusedStickyScrollLine:
        return _goToFocusedStickyScrollLine();
      case MonacoViewCommands.selectEditor:
        return _selectEditorFromStickyScroll();
      case MonacoViewCommands.find:
        _openFind();
        return true;
      case MonacoViewCommands.findWithSelection:
        _openFind(forceSelectionSeed: true);
        return true;
      case MonacoViewCommands.startFindReplace:
        _openFind(focusReplace: true);
        return true;
      case MonacoViewCommands.nextMatchFind:
        _findNext();
        return true;
      case MonacoViewCommands.previousMatchFind:
        _findPrevious();
        return true;
      case MonacoViewCommands.replaceOne:
        _replaceCurrent();
        return true;
      case MonacoViewCommands.replaceAll:
        _replaceAll();
        return true;
      case MonacoViewCommands.selectAllMatches:
        _selectAllMatches();
        return true;
      case MonacoViewCommands.closeFindWidget:
        _closeFind();
        return true;
      case MonacoViewCommands.toggleFindCaseSensitive:
        _toggleFindOption(matchCase: true);
        return true;
      case MonacoViewCommands.toggleFindWholeWord:
        _toggleFindOption(wholeWord: true);
        return true;
      case MonacoViewCommands.toggleFindRegex:
        _toggleFindOption(regex: true);
        return true;
      case MonacoViewCommands.toggleFindInSelection:
        _toggleFindInSelection();
        return true;
      case MonacoViewCommands.findWithArgs:
        return _findWithArgs(argument);
      case MonacoViewCommands.goToMatchFind:
        return _goToMatchFind(argument);
      case MonacoViewCommands.nextSelectionMatchFind:
        return _selectionMatchFind(next: true);
      case MonacoViewCommands.previousSelectionMatchFind:
        return _selectionMatchFind(next: false);
      case MonacoViewCommands.togglePreserveCase:
        return _togglePreserveCase();
      default:
        final int? foldLevel = _foldLevelOfCommand(id);
        if (foldLevel != null) {
          _foldAtLevel(foldLevel);
          return true;
        }
        if (_registeredUnicodeCommandIds.contains(id)) {
          return _runUnicodeHighlightCommand(id, argument);
        }
        return false;
    }
  }

  /// `editor.foldLevel1..editor.foldLevel7` (upstream registers these
  /// instantiated actions in a loop, so the id carries the level).
  static int? _foldLevelOfCommand(String id) =>
      MonacoViewCommands.foldLevelOf(id);

  /// Fold regions sorted by start line (outer before inner).
  List<FoldingRegion> get _sortedFoldRegions {
    // Sticky scroll queries this for every row it renders, so the sort is
    // cached until the fold range set changes (`_foldingRegionsRevision`).
    final List<FoldingRegion>? cached = _sortedFoldRegionsValue;
    if (cached != null &&
        _sortedFoldRegionsRevision == _foldingRegionsRevision) {
      return cached;
    }
    final List<FoldingRegion> sorted = _foldingRegions
        .where((FoldingRegion region) => region.isFoldable)
        .toList();
    sorted.sort((FoldingRegion a, FoldingRegion b) {
      final int byStart = a.startLine.compareTo(b.startLine);
      if (byStart != 0) return byStart;
      return b.endLine.compareTo(a.endLine);
    });
    _sortedFoldRegionsValue = sorted;
    _sortedFoldRegionsRevision = _foldingRegionsRevision;
    return sorted;
  }

  /// The innermost foldable region containing [line], or null.
  FoldingRegion? _foldRegionAt(int line) {
    FoldingRegion? target;
    for (final FoldingRegion region in _sortedFoldRegions) {
      if (line < region.startLine || line > region.endLine) continue;
      if (target == null ||
          region.startLine > target.startLine ||
          (region.startLine == target.startLine &&
              region.endLine < target.endLine)) {
        target = region;
      }
    }
    return target;
  }

  /// Every foldable region strictly inside [region] (nested folds).
  List<FoldingRegion> _foldRegionsInside(FoldingRegion region) {
    return <FoldingRegion>[
      for (final FoldingRegion candidate in _sortedFoldRegions)
        if (candidate.startLine >= region.startLine &&
            candidate.endLine <= region.endLine &&
            !(candidate.startLine == region.startLine &&
                candidate.endLine == region.endLine))
          candidate,
    ];
  }

  /// Collapses or expands the innermost foldable region containing the primary
  /// cursor. With [recursive] every nested region is set to the same state.
  /// [collapse] null toggles.
  void _foldAtCursor({required bool? collapse, bool recursive = false}) {
    if (!_options.folding) return;
    final int line = _controller.primarySelection.positionLineNumber;
    final FoldingRegion? target = _foldRegionAt(line);
    if (target == null) return;
    final bool nextCollapsed = collapse ?? !target.isCollapsed;
    final Set<int> starts = <int>{
      if (nextCollapsed != target.isCollapsed) target.startLine,
      if (recursive)
        for (final FoldingRegion inner in _foldRegionsInside(target))
          if (nextCollapsed != inner.isCollapsed) inner.startLine,
    };
    if (starts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: nextCollapsed)
        else
          fold,
    ]);
  }

  /// Replaces the folding state and pushes the collapsed set into the view
  /// projection. Shared by the commands and the gutter controls.
  void _setFoldingRegions(List<FoldingRegion> next) {
    setState(() => _foldingRegions = next);
    _viewModel.setCollapsedRegions(
      _options.folding
          ? next.where((FoldingRegion fold) => fold.isCollapsed)
          : const <FoldingRegion>[],
    );
    // The folding-model candidate provider reads the live range list, so a
    // fold change re-runs the sticky model chain (upstream
    // `FoldingController.getFoldingModel` feeds a fresh model to
    // `findScrollWidgetState` after every folding update).
    _scheduleStickyModelRefresh();
  }

  /// Parent fold of the innermost region containing the primary cursor.
  FoldingRegion? _parentFoldRegion(FoldingRegion region) {
    FoldingRegion? parent;
    for (final FoldingRegion candidate in _sortedFoldRegions) {
      if (candidate.startLine > region.startLine) break;
      if (candidate.endLine < region.endLine) continue;
      if (candidate.startLine == region.startLine &&
          candidate.endLine == region.endLine) {
        continue;
      }
      if (parent == null ||
          candidate.startLine > parent.startLine ||
          (candidate.startLine == parent.startLine &&
              candidate.endLine < parent.endLine)) {
        parent = candidate;
      }
    }
    return parent;
  }

  /// The fold siblings of [region] (same parent), in document order.
  List<FoldingRegion> _foldSiblings(FoldingRegion region) {
    final FoldingRegion? parent = _parentFoldRegion(region);
    return <FoldingRegion>[
      for (final FoldingRegion candidate in _sortedFoldRegions)
        if (candidate.startLine != region.startLine &&
            _sameFoldParent(candidate, parent))
          candidate,
    ];
  }

  bool _sameFoldParent(FoldingRegion candidate, FoldingRegion? parent) {
    final FoldingRegion? candidateParent = _parentFoldRegion(candidate);
    if (parent == null) return candidateParent == null;
    return candidateParent != null &&
        candidateParent.startLine == parent.startLine &&
        candidateParent.endLine == parent.endLine;
  }

  int? _parentFoldLine() {
    final int line = _controller.primarySelection.positionLineNumber;
    final FoldingRegion? region = _foldRegionAt(line);
    if (region == null) return null;
    if (line != region.startLine) return region.startLine;
    return _parentFoldRegion(region)?.startLine;
  }

  int? _previousFoldLine() {
    final int line = _controller.primarySelection.positionLineNumber;
    final FoldingRegion? region = _foldRegionAt(line);
    if (region != null && region.startLine == line) {
      int? best;
      for (final FoldingRegion sibling in _foldSiblings(region)) {
        if (sibling.startLine >= line) continue;
        if (best == null || sibling.startLine > best) best = sibling.startLine;
      }
      return best;
    }
    if (region != null) return region.startLine;
    int? best;
    for (final FoldingRegion candidate in _sortedFoldRegions) {
      if (candidate.startLine < line &&
          (best == null || candidate.startLine > best)) {
        best = candidate.startLine;
      }
    }
    return best;
  }

  int? _nextFoldLine() {
    final int line = _controller.primarySelection.positionLineNumber;
    final FoldingRegion? region = _foldRegionAt(line);
    if (region != null && region.startLine == line) {
      int? best;
      for (final FoldingRegion sibling in _foldSiblings(region)) {
        if (sibling.startLine <= line) continue;
        if (best == null || sibling.startLine < best) best = sibling.startLine;
      }
      return best;
    }
    int? best;
    for (final FoldingRegion candidate in _sortedFoldRegions) {
      if (candidate.startLine > line &&
          (best == null || candidate.startLine < best)) {
        best = candidate.startLine;
      }
    }
    return best;
  }

  /// Moves the primary cursor to a fold navigation target (1-based line).
  void _gotoFoldLine(int? line) {
    if (line == null || line < 1 || line > _controller.model.getLineCount()) {
      return;
    }
    _controller.setSelections(<Selection>[
      Selection.collapsed(Position(line, 1)),
    ]);
    _revealViewLine(_clampViewLine(line));
  }

  void _showHoverAtCaret() {
    final Position position = _controller.primarySelection.getPosition();
    // `ShowHoverAction` -> `controller.showContentHover(range, ...)`: the
    // keyboard path collapses the *caret* into a `HoverRangeAnchor` range.
    //
    // `_hoverAnchorRangeAtPosition` also widens the anchor over a zero-width
    // character that shares this caret offset, which is what makes the caret
    // right after an invisible character answer its decoration
    // (`isValidForHoverAnchor` wants the anchor inside the highlight).
    final Range anchor = _hoverAnchorRangeAtPosition(position);
    // `ShowHoverAction` needs no provider: `ContentHoverComputer.computeSync`
    // runs the synchronous participants (the unicode one answers when the
    // caret touches a highlight), so the command only bails out when neither a
    // provider nor a participant can answer.
    if (widget.hoverService == null && !_hasHoverPartsAt(anchor)) return;
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _hoverPointerOver = false;
    setState(() {
      _hoverPosition = position;
      _hoverAnchorRange = anchor;
    });
    unawaited(_requestHover(position, anchor));
  }

  void _triggerSuggest() {
    if (widget.completionService == null || _controller.readOnly) return;
    // `TriggerSuggestAction` is an explicit invocation (`auto: false`).
    unawaited(_requestSuggestions(auto: false));
  }

  /// `SuggestWidget.toggleDetails` (`suggestWidget.ts:727`): flips
  /// `DetailsVisible`; turning it on is only possible when the focused item
  /// can expand (`canExpandCompletionItem` = the port's
  /// [CompletionItem.detail]/[CompletionItem.documentation] payload) or
  /// explain mode is on, and turning it off always works.
  void _toggleSuggestionDetails() {
    // `SuggestWidget.toggleDetails` (`suggestWidget.ts:727-741`): hiding is
    // unconditional; showing requires a focused expandable item (or explain
    // mode) and the widget in `Open`/`Details`/`Frozen` state.
    if (!_suggestVisible && !_suggestFrozen) return;
    final bool openState =
        _suggestVisible && !_suggestLoading && !_suggestEmpty;
    setState(() {
      if (_suggestDetailsVisible) {
        _suggestDetailsVisible = false;
        _suggestDetailsSelectionText = null;
        return;
      }
      if (!openState && !_suggestFrozen) return;
      final CompletionItem? focused = _focusedSuggestItem;
      if (focused != null && _suggestionCanExpand(focused)) {
        _suggestDetailsVisible = true;
      }
    });
  }

  /// `SuggestWidget.toggleDetailsFocus` (`suggestWidget.ts:712-725`), called
  /// by `toggleSuggestionFocus` (`suggestController.ts:1050-1062`).
  ///
  /// In `State.Details` it returns focus to the list item
  /// (`_list.setFocus(this._list.getFocus())`, state `Open`); in `State.Open`
  /// it enters `State.Details` and focuses the details pane — first calling
  /// `toggleDetails(true)` when `_isDetailsVisible()` is false, else
  /// `_details.widget.focus()`. `Frozen` / `Loading` / `Empty` / `Hidden`
  /// have no branch. The port's list has no focus node of its own (the
  /// editor's [_focus] carries the list's keyboard focus), so returning to
  /// the list means focusing [_focus]; entering details is only possible
  /// while the pane is actually rendered (an expandable item).
  void _toggleSuggestionFocus() {
    if (_suggestDetailsFocus.hasFocus) {
      _focus.requestFocus();
      return;
    }
    final bool openState =
        _suggestVisible &&
        !_suggestLoading &&
        !_suggestEmpty &&
        !_suggestFrozen;
    if (!openState) return;
    final CompletionItem? focused = _focusedSuggestItem;
    if (focused == null || !_suggestionCanExpand(focused)) return;
    if (_suggestDetailsVisible) {
      _suggestDetailsFocus.requestFocus();
      return;
    }
    setState(() {
      _suggestDetailsVisible = true;
      _suggestDetailsSelectionText = null;
    });
    // `_setState(State.Details)` builds the pane's Focus on the next frame;
    // focus it then (upstream focuses the DOM node synchronously).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_suggestVisible || !_suggestDetailsVisible) return;
      _suggestDetailsFocus.requestFocus();
    });
  }

  /// `suggestWidgetCopy`'s run body (`suggestController.ts:1119-1135`):
  /// `document.execCommand('copy')`. Browsers copy the current text selection
  /// of the details widget (`.suggest-details` is `userSelect = 'text'`,
  /// `suggestWidgetDetails.ts:194-195`); with no selection the clipboard is
  /// unchanged. The Flutter pane tracks the same selection through its
  /// `SelectionArea`.
  void _copySuggestDetailsSelection() {
    final String? text = _suggestDetailsSelectionText;
    if (text == null || text.isEmpty) return;
    unawaited(Clipboard.setData(ClipboardData(text: text)));
  }

  /// `this._list.getFocusedElements()[0]` (`suggestWidget.ts`); `null` while
  /// `SuggestContext.HasFocusedSuggestion` is false.
  CompletionItem? get _focusedSuggestItem {
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) return null;
    if (_suggestIndex < 0 || _suggestIndex >= list.items.length) return null;
    return list.items[_suggestIndex];
  }

  void _foldAll({required bool collapse}) {
    if (!_options.folding) return;
    final List<FoldingRegion> next = <FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (!fold.isFoldable) fold else fold.copyWith(isCollapsed: collapse),
    ];
    if (_sameFoldingRegions(next, _foldingRegions)) return;
    _setFoldingRegions(next);
  }

  // -------------------------------------------------------------------------
  // Folding ranges from providers (`contrib/folding/browser/folding.ts`)
  // -------------------------------------------------------------------------

  /// Upstream `onModelChanged` / `restoreViewState`: an explicit host range
  /// list is that host's folding model and always wins; otherwise the
  /// `FoldingRangeService` providers own the range set
  /// (`FoldingController.getRangeProvider` -> `SyntaxRangeProvider`).
  ///
  /// When the host wants computed folds (`foldingRangeService` supplied, or
  /// `editor.foldingStrategy` set to `indentation`), `_refreshFoldingRanges`
  /// picks the provider path or the `IndentRangeProvider` fallback exactly
  /// like upstream. An editor with neither explicit ranges nor a service keeps
  /// no foldable regions (deviation: upstream always has the indentation
  /// fallback; the port requires the host to opt in).
  void _syncFoldingSourceFromWidget() {
    final bool explicit =
        widget.foldingRegions.isNotEmpty || widget.collapsedRegions.isNotEmpty;
    _foldingFromComputed = !explicit && _computedFoldingSourceEnabled;
    _foldingRegions = explicit
        ? (widget.foldingRegions.isNotEmpty
              ? widget.foldingRegions
              : widget.collapsedRegions)
        : const <FoldingRegion>[];
  }

  /// Whether the host opted into computed folds: a provider service or the
  /// explicit `indentation` strategy (which needs no providers at all).
  bool get _computedFoldingSourceEnabled =>
      widget.foldingRangeService != null ||
      _options.foldingStrategy == MonacoFoldingStrategy.indentation;

  /// Upstream `FoldingController.onFoldingStrategyChanged`: the
  /// `editor.foldingStrategy` option re-selects `getRangeProvider`
  /// (`SyntaxRangeProvider` vs the `IndentRangeProvider` fallback) and
  /// re-computes the fold set.
  ///
  /// An explicit host range list keeps owning the model either way.
  void _selectFoldingSource() {
    final bool explicit =
        widget.foldingRegions.isNotEmpty || widget.collapsedRegions.isNotEmpty;
    final bool computed = !explicit && _computedFoldingSourceEnabled;
    if (computed == _foldingFromComputed) return;
    _foldingFromComputed = computed;
    _lastComputedFoldingRanges = const <MonacoFoldingRange>[];
    if (computed) {
      _currentModelHasFoldedImports = false;
      _scheduleFoldingRanges();
      return;
    }
    // The host opted back into its own list (or removed the service): drop the
    // computed ranges and return to the host model.
    _foldingRegions = widget.collapsedRegions;
    _viewModel.setCollapsedRegions(
      _foldingRegions.where((FoldingRegion region) => region.isCollapsed),
    );
    setState(() {});
  }

  /// Mirrors upstream `foldingRangeProvider.onDidChange`: a provider
  /// registration/removal re-computes the folding model for the current
  /// language.
  void _subscribeFoldingProviderChanges() {
    _foldingRegistrySubscription?.call();
    _foldingRegistrySubscription = null;
    final FoldingRangeService? service = widget.foldingRangeService;
    if (service == null) return;
    _foldingRegistrySubscription = service.registry.onDidChange(() {
      if (!mounted) return;
      _scheduleFoldingRanges();
    });
  }

  /// Upstream runs the computation through a delayer; the port schedules it on
  /// the next event-loop turn, which keeps one refresh point per change without
  /// the upstream feature-debounce timer.
  void _scheduleFoldingRanges() {
    _foldingTimer?.cancel();
    _foldingTimer = Timer(Duration.zero, () {
      if (mounted) unawaited(_refreshFoldingRanges());
    });
  }

  /// Computes the fold set and applies it: every provider for the current
  /// language (upstream `SyntaxRangeProvider`), or the `IndentRangeProvider`
  /// fallback when `editor.foldingStrategy` is `indentation` or no provider
  /// matches (upstream `FoldingController.getRangeProvider`).
  ///
  /// Provider results are guarded three ways, mirroring
  /// `SyntaxRangeProvider`'s cancelable promise: a newer request supersedes
  /// this one, a cancelled token drops it, and a document/language change in
  /// the meantime drops it (`foldingRegionPromise === this.foldingRegionPromise`
  /// upstream).
  Future<void> _refreshFoldingRanges() async {
    if (!_foldingFromComputed) return;
    // Upstream `onModelChanged` returns early when folding is disabled, so the
    // providers are not queried at all.
    if (!_options.folding) return;
    final FoldingRangeService? service = widget.foldingRangeService;
    final bool indentationStrategy =
        _options.foldingStrategy == MonacoFoldingStrategy.indentation;
    if (indentationStrategy ||
        service == null ||
        service.registry.providersFor(_controller.languageId).isEmpty) {
      // `FoldingController.getRangeProvider`: `_useFoldingProviders` is false
      // for `indentation`, and the `IndentRangeProvider` is also the fallback
      // when no provider matches the model.
      _applyIndentFoldingRanges();
      return;
    }
    final int request = ++_foldingRequest;
    final int version = _controller.model.getVersionId();
    final String languageId = _controller.languageId;
    _foldingToken?.cancel();
    final CancellationTokenSource source = CancellationTokenSource();
    _foldingToken = source;
    final CancellationToken token = source.token;
    final List<MonacoFoldingRange> ranges;
    try {
      ranges = await service.provideFoldingRanges(
        controller: _controller,
        token: token,
      );
    } catch (_) {
      // `provideFoldingRanges` isolates provider failures; an unexpected
      // failure must not keep a stale fold set on screen.
      return;
    }
    if (!mounted || request != _foldingRequest || token.isCancelled) return;
    if (version != _controller.model.getVersionId() ||
        languageId != _controller.languageId) {
      return;
    }
    _lastComputedFoldingRanges = ranges;
    _applyComputedFoldingRanges(ranges);
  }

  /// Upstream `IndentRangeProvider.compute`: derives the fold set from the
  /// document's indentation (`computeIndentRanges`) and applies it through the
  /// same merge rules as provider ranges.
  ///
  /// The computation is synchronous, so it also supersedes any provider answer
  /// still in flight (`_foldingRequest` / `_foldingToken`).
  void _applyIndentFoldingRanges() {
    _foldingToken?.cancel();
    _foldingToken = null;
    _foldingRequest++;
    final List<MonacoFoldingRange> ranges = computeIndentRanges(
      _controller.model,
      tabSize: _controller.tabSize,
      foldingRules: _controller.languageConfiguration?.foldingRules,
    );
    _lastComputedFoldingRanges = ranges;
    _applyComputedFoldingRanges(ranges);
  }

  /// Applies computed ranges, mirroring upstream `FoldingModel.update` +
  /// `RangesCollector.toIndentRanges`:
  ///
  ///  * `editor.foldingMaximumRegions` truncates by nesting level;
  ///  * ranges the user created manually survive the refresh (a user-defined
  ///    range wins over computed ranges it overlaps);
  ///  * a collapsed computed range stays collapsed unless its span changed and
  ///    a selection now starts inside its hidden area (upstream
  ///    `sanitizeAndMerge`'s `startsInside(start + 1, end + 1)` rule).
  void _applyComputedFoldingRanges(List<MonacoFoldingRange> ranges) {
    final List<MonacoFoldingRange> provider = limitFoldingRanges(
      ranges,
      _options.foldingMaximumRegions,
    );
    final List<FoldingRegion> previous = _foldingRegions;
    final List<FoldingRegion> manual = <FoldingRegion>[
      for (final FoldingRegion region in previous)
        if (region.isManual && region.isFoldable) region,
    ];
    final List<Selection> selections = _controller.selections;
    final Set<int>? pendingRestore = _pendingFoldingRestore;
    final List<FoldingRegion> next = <FoldingRegion>[];
    for (final MonacoFoldingRange range in provider) {
      // Upstream `sanitizeAndMerge`: the user's manual range wins.
      if (manual.any(
        (FoldingRegion fold) => _foldRangesOverlap(
          fold,
          FoldingRegion(startLine: range.startLine, endLine: range.endLine),
        ),
      )) {
        continue;
      }
      bool collapsed = pendingRestore?.contains(range.startLine) ?? false;
      if (!collapsed) {
        for (final FoldingRegion before in previous) {
          if (!before.isCollapsed || before.startLine != range.startLine) {
            continue;
          }
          if (before.endLine == range.endLine ||
              !_selectionStartsInside(
                selections,
                range.startLine + 1,
                range.endLine + 1,
              )) {
            collapsed = true;
          }
          break;
        }
      }
      next.add(
        FoldingRegion(
          startLine: range.startLine,
          endLine: range.endLine,
          isCollapsed: collapsed,
          kind: foldingRegionKindOf(range.kind),
        ),
      );
    }
    // Upstream `triggerFoldingModelChanged`:
    // `if (this._foldingImportsByDefault && !this._currentModelHasFoldedImports) {
    //   const hasChanges = foldingRanges.setCollapsedAllOfType(FoldingRangeKind.Imports.value, true); ... }`
    // The option folds the computed `imports` ranges once per folding model; a
    // user expanding them later keeps them open across provider refreshes.
    if (_options.foldingImportsByDefault && !_currentModelHasFoldedImports) {
      bool hasImports = false;
      for (int i = 0; i < next.length; i++) {
        final FoldingRegion region = next[i];
        if (region.kind != FoldingRegionKind.imports) continue;
        hasImports = true;
        if (!region.isCollapsed) {
          next[i] = region.copyWith(isCollapsed: true);
        }
      }
      if (hasImports) _currentModelHasFoldedImports = true;
    }
    _pendingFoldingRestore = null;
    next.addAll(manual);
    next.sort(
      (FoldingRegion a, FoldingRegion b) => a.startLine.compareTo(b.startLine),
    );
    if (_sameFoldingRegions(next, previous)) return;
    _setFoldingRegions(next);
  }

  /// Whether two fold spans share a line (upstream `sanitizeAndMerge`'s
  /// overlap test).
  bool _foldRangesOverlap(FoldingRegion a, FoldingRegion b) =>
      !(a.startLine > b.endLine || b.startLine > a.endLine);

  /// Upstream `toSelectedLines(...).startsInside`.
  bool _selectionStartsInside(
    List<Selection> selections,
    int startLine,
    int endLine,
  ) {
    for (final Selection selection in selections) {
      final int line = selection.startLineNumber;
      if (line >= startLine && line <= endLine) return true;
    }
    return false;
  }

  /// Collapses/expands the regions matching [filter] and not already in the
  /// requested state (upstream `setCollapseStateForType` /
  /// `setCollapseStateForMatchingLines`).
  void _setFoldCollapseState({
    required bool collapse,
    bool Function(FoldingRegion region)? filter,
  }) {
    if (!_options.folding) return;
    final Set<int> starts = <int>{};
    for (final FoldingRegion region in _foldingRegions) {
      if (!region.isFoldable || region.isCollapsed == collapse) continue;
      if (filter != null && !filter(region)) continue;
      starts.add(region.startLine);
    }
    if (starts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: collapse)
        else
          fold,
    ]);
  }

  /// `editor.foldAllBlockComments`: fold ranges typed `comment`; when the
  /// provider supplied no types, fall back to the language configuration's
  /// block-comment start token (upstream `FoldAllBlockCommentsAction`).
  void _foldAllBlockComments() {
    if (!_options.folding) return;
    if (_foldingRegions.any((FoldingRegion region) => region.kind != null)) {
      _setFoldCollapseState(
        collapse: true,
        filter: (FoldingRegion region) =>
            region.kind == FoldingRegionKind.comment,
      );
      return;
    }
    final String? start =
        _controller.languageConfiguration?.comments?.blockComment?.start;
    if (start == null || start.isEmpty) return;
    final RegExp pattern = RegExp('^\\s*${escapeRegExpCharacters(start)}');
    final Document document = _controller.model;
    _setFoldCollapseState(
      collapse: true,
      filter: (FoldingRegion region) =>
          pattern.hasMatch(document.getLineContent(region.startLine)),
    );
  }

  /// `editor.foldAllMarkerRegions` / `editor.unfoldAllMarkerRegions`: fold or
  /// expand the ranges typed `region` (upstream `FoldAllRegionsAction`).
  void _setMarkerRegionsCollapsed({required bool collapse}) {
    if (!_options.folding) return;
    _setFoldCollapseState(
      collapse: collapse,
      filter: (FoldingRegion region) => region.kind == FoldingRegionKind.region,
    );
  }

  /// `editor.toggleImportFold`: toggle every `imports`-typed range (upstream
  /// `ToggleImportFoldAction`, which toggles rather than sets).
  void _toggleImportFold() {
    if (!_options.folding) return;
    final Set<int> starts = <int>{
      for (final FoldingRegion region in _foldingRegions)
        if (region.isFoldable && region.kind == FoldingRegionKind.imports)
          region.startLine,
    };
    if (starts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: !fold.isCollapsed)
        else
          fold,
    ]);
  }

  /// `editor.foldAllExcept` / `editor.unfoldAllExcept`: set every region
  /// except the ones containing (or contained by) a region at a selection
  /// (upstream `setCollapseStateForRest`).
  void _setCollapseStateForRest({required bool collapse}) {
    if (!_options.folding) return;
    final List<FoldingRegion> blocked = <FoldingRegion>[];
    for (final Selection selection in _controller.selections) {
      final FoldingRegion? region = _foldRegionAt(selection.startLineNumber);
      if (region != null) blocked.add(region);
    }
    final Set<int> starts = <int>{};
    for (final FoldingRegion region in _foldingRegions) {
      if (!region.isFoldable || region.isCollapsed == collapse) continue;
      if (blocked.any(
        (FoldingRegion other) =>
            other.containedBy(region) || region.containedBy(other),
      )) {
        continue;
      }
      starts.add(region.startLine);
    }
    if (starts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: collapse)
        else
          fold,
    ]);
  }

  /// `editor.foldLevel1..N`: collapse the regions whose nesting level equals
  /// [level] (1 = top level) and that do not contain a selection (upstream
  /// `setCollapseStateAtLevel` + `FoldingModel.getRegionsInside` level stack).
  void _foldAtLevel(int level) {
    if (!_options.folding) return;
    final List<Selection> selections = _controller.selections;
    final List<FoldingRegion> stack = <FoldingRegion>[];
    final Set<int> starts = <int>{};
    for (final FoldingRegion region in _sortedFoldRegions) {
      while (stack.isNotEmpty) {
        final FoldingRegion parent = stack.last;
        if (parent.startLine <= region.startLine &&
            parent.endLine >= region.endLine) {
          break;
        }
        stack.removeLast();
      }
      final int regionLevel = stack.length + 1;
      stack.add(region);
      if (regionLevel != level || region.isCollapsed) continue;
      if (selections.any(
        (Selection selection) => region.containsLine(selection.startLineNumber),
      )) {
        continue;
      }
      starts.add(region.startLine);
    }
    if (starts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: true)
        else
          fold,
    ]);
  }

  /// `editor.createFoldingRangeFromSelection`: adds a collapsed manual range
  /// for every multi-line selection and snaps the selections to the fold heads
  /// (upstream `FoldRangeFromSelectionAction`).
  void _createFoldingRangeFromSelection() {
    if (!_options.folding) return;
    final List<FoldingRegion> created = <FoldingRegion>[];
    final List<Selection> selections = _controller.selections;
    for (final Selection selection in selections) {
      int endLine = selection.endLineNumber;
      if (selection.endColumn == 1) endLine--;
      if (endLine <= selection.startLineNumber) continue;
      created.add(
        FoldingRegion(
          startLine: selection.startLineNumber,
          endLine: endLine,
          isCollapsed: true,
          isManual: true,
        ),
      );
    }
    if (created.isEmpty) return;
    created.sort(
      (FoldingRegion a, FoldingRegion b) => a.startLine.compareTo(b.startLine),
    );
    _controller.setSelections(<Selection>[
      for (final Selection selection in selections)
        Selection.collapsed(Position(selection.startLineNumber, 1)),
    ]);
    // Upstream `FoldingRegions.sanitizeAndMerge`: merge the manual ranges into
    // the computed set, discarding computed ranges they overlap.
    final List<FoldingRegion> merged = <FoldingRegion>[
      for (final FoldingRegion region in _foldingRegions)
        if (!created.any(
          (FoldingRegion manual) => _foldRangesOverlap(region, manual),
        ))
          region,
      ...created,
    ];
    merged.sort(
      (FoldingRegion a, FoldingRegion b) => a.startLine.compareTo(b.startLine),
    );
    _setFoldingRegions(merged);
  }

  /// `editor.removeManualFoldingRanges`: remove the manual ranges at/around the
  /// selections (upstream `FoldingModel.removeManualRanges`).
  ///
  /// A collapsed selection removes the innermost manual ancestor of its line;
  /// when the line has no manual ancestor, every manual range is removed. A
  /// non-empty selection removes manual ranges it intersects.
  void _removeManualFoldingRanges() {
    if (!_options.folding) return;
    final Set<int> removeStarts = <int>{};
    bool removeAll = false;
    for (final Selection selection in _controller.selections) {
      final bool collapsed =
          selection.startLineNumber == selection.endLineNumber &&
          selection.startColumn == selection.endColumn;
      if (collapsed) {
        FoldingRegion? region = _foldRegionAt(selection.startLineNumber);
        if (region == null) {
          removeAll = true;
          continue;
        }
        while (region != null && !region.isManual) {
          region = _parentFoldRegion(region);
        }
        if (region == null) {
          removeAll = true;
        } else {
          removeStarts.add(region.startLine);
        }
        continue;
      }
      for (final FoldingRegion region in _foldingRegions) {
        if (!region.isManual) continue;
        if (region.startLine > selection.endLineNumber ||
            selection.startLineNumber > region.endLine) {
          continue;
        }
        removeStarts.add(region.startLine);
      }
    }
    if (!removeAll && removeStarts.isEmpty) return;
    _setFoldingRegions(<FoldingRegion>[
      for (final FoldingRegion region in _foldingRegions)
        if (removeAll
            ? !region.isManual
            : !removeStarts.contains(region.startLine))
          region,
    ]);
  }

  MonacoEditorOptions get _options => _controller.options;

  GotoLinePreferences get _gotoLinePreferences =>
      widget.gotoLinePreferences ?? GotoLinePreferences.instance;

  SemiCodeTheme get _theme =>
      widget.theme ?? MonacoThemes.currentTheme.semiTheme;

  /// `editorGutter.foldingControlForeground` (`foldingDecorations.ts`),
  /// which defaults to `iconForeground` (`icon.foreground`). Palettes that
  /// omit both keys fall back to the editor foreground.
  Color get _foldingControlColor =>
      _theme.colorOrNull('editorGutter.foldingControlForeground') ??
      _theme.colorOrNull('icon.foreground') ??
      _theme.colors.foreground;

  Color get _widgetBackground => _theme.color(
    'editorWidget.background',
    fallback: _theme.colors.background,
  );

  /// `dnd.css` keys the `.dnd-target` border off the theme base: black on light
  /// themes, `#AEAFAD` on dark ones, white on `hc-black` (see
  /// [dragAndDropTargetBorderColor]).
  ///
  /// A host-supplied [SemiCodeTheme] carries a chrome palette but not the base
  /// theme, so that case falls back to the palette's polarity.
  Color get _dragAndDropTargetColor {
    if (widget.theme == null) {
      final MonacoTheme theme = MonacoThemes.currentTheme;
      return dragAndDropTargetBorderColor(
        isDark: theme.isDark,
        isHighContrast: theme.isHighContrast,
      );
    }
    return dragAndDropTargetBorderColor(
      isDark: _theme.colors.background.computeLuminance() < 0.5,
    );
  }

  Color get _menuBackground =>
      _theme.color('menu.background', fallback: _widgetBackground);

  Color get _selectedWidgetBackground => _theme.color(
    'list.activeSelectionBackground',
    fallback: _theme.colors.selection,
  );

  Color get _widgetBorder => _theme.color(
    'editorWidget.border',
    fallback: _theme.colors.foreground.withValues(alpha: 0.2),
  );

  Color get _suggestBackground => _theme.color(
    'editorSuggestWidget.background',
    fallback: _widgetBackground,
  );

  /// `editorSuggestWidget.foreground` (`suggestWidget.ts:45`; registered
  /// default is `editorForeground`). Upstream rows inherit this colour, and
  /// the non-focused kind codicon inherits it too.
  Color get _suggestForeground => _theme.color(
    'editorSuggestWidget.foreground',
    fallback: _theme.colors.foreground,
  );

  Color get _suggestBorder =>
      _theme.color('editorSuggestWidget.border', fallback: _widgetBorder);

  Color get _suggestSelectedBackground => _theme.color(
    'editorSuggestWidget.selectedBackground',
    fallback: _selectedWidgetBackground,
  );

  Color get _suggestSelectedForeground => _theme.color(
    'editorSuggestWidget.selectedForeground',
    fallback: _theme.colors.foreground,
  );

  /// `editorSuggestWidget.highlightForeground`: match highlights in the
  /// suggest list (`listHighlightForeground`).
  Color get _suggestHighlightForeground => _theme.color(
    'editorSuggestWidget.highlightForeground',
    fallback: _theme.colors.foreground,
  );

  /// `editorSuggestWidget.focusHighlightForeground`: match highlights on the
  /// focused row.
  Color get _suggestFocusHighlightForeground => _theme.color(
    'editorSuggestWidget.focusHighlightForeground',
    fallback: _suggestSelectedForeground,
  );

  Color get _hoverBackground =>
      _theme.color('editorHoverWidget.background', fallback: _widgetBackground);

  Color get _hoverBorder =>
      _theme.color('editorHoverWidget.border', fallback: _widgetBorder);

  Color get _hoverForeground => _theme.color(
    'editorHoverWidget.foreground',
    fallback: _theme.colors.foreground,
  );

  /// `hover.css`: `.monaco-hover .hover-copy-button:hover {
  /// background-color: var(--vscode-toolbar-hoverBackground); }`. The base
  /// state is transparent (the button is only revealed on row hover).
  Color? get _hoverCopyButtonBackground =>
      _theme.colorOrNull('toolbar.hoverBackground');

  /// `editor.hover.*` (upstream `EditorHover`) backing values. The hover
  /// service owns them; a host that omits a service gets the upstream defaults.
  MonacoHoverOptions get _hoverOptions =>
      widget.hoverService?.options ?? const MonacoHoverOptions();

  /// 1:1: `hoverUtils.shouldShowHover` for the current pointer modifiers.
  bool _hoverShouldShow() {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return _hoverOptions.shouldShowHover(
      multiCursorModifier: _options.multiCursorModifier,
      ctrlKey:
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight),
      metaKey:
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight),
      altKey:
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight),
    );
  }

  Color get _menuBorder => _theme.color('menu.border', fallback: _widgetBorder);

  Color get _menuSelectedBackground => _theme.color(
    'menu.selectionBackground',
    fallback: _selectedWidgetBackground,
  );

  Color get _menuSelectedForeground => _theme.color(
    'menu.selectionForeground',
    fallback: _theme.colors.foreground,
  );

  /// `common/languages` indentation consumers read `model.tokenization`.
  ///
  /// The view model tokenizes through `TextModelTokens`, bound to
  /// `_monaco.tokenizers` in [_rebuildViewModel]; the controller's
  /// `editor.action.reindentlines` / `AutoIndentOnPaste` paths read the same
  /// registry (through the safe tokenization API) so brackets inside
  /// strings/comments do not affect indentation and pastes inside a string can
  /// be detected. A controller created elsewhere keeps its own registry until
  /// it is attached here, matching upstream's single model tokenization.
  void _wireControllerTokenization() {
    _controller.tokenizationRegistry = _monaco.tokenizers;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachDropSelectorListener();
    _commandHistory = widget.commandHistory ?? CommandsHistory();
    if (widget.controller == null) {
      _ownedController = MonacoEditorController(
        text: widget.text ?? '',
        languageId: widget.languageId,
        options: widget.options ?? MonacoEditorOptions(),
        clipboard: const FlutterMonacoClipboard(),
        documentHighlightService: widget.documentHighlightService,
        linkedEditingRangeService: widget.linkedEditingRangeService,
        renameService: widget.renameService,
      );
    }
    if (widget.controller != null && widget.documentHighlightService != null) {
      _controller.attachDocumentHighlightService(
        widget.documentHighlightService,
      );
    }
    if (widget.controller != null && widget.linkedEditingRangeService != null) {
      _controller.attachLinkedEditingRangeService(
        widget.linkedEditingRangeService,
      );
    }
    if (widget.controller != null && widget.renameService != null) {
      // `editorHasRenameProvider` is computed from the controller's rename
      // service; a host-supplied controller may also carry its own.
      _controller.renameService = widget.renameService;
    }
    _lastSelections = _controller.selections;
    _lastPrimary = _controller.primarySelection;
    _suggestBaseValue = _controller.value;
    _suggestInsertMode = _options.suggest.insertMode.name;
    _controller.addListener(_onControllerChanged);
    _controller.addAnnouncementListener(_onControllerAnnouncement);
    // `contrib/message`: the view renders the inline message the controller
    // owns (`ReadOnlyMessageController` -> `MessageController`).
    _controller.messageController.addListener(_onMessageChanged);
    _monaco.attachEditor(_controller);
    _wireControllerTokenization();
    _attachMinimapTokenChangeListener();
    _syncMinimapSectionHeaderSnapshot();
    // `SectionHeaderDetector`'s constructor ends with `schedule(0)`.
    _scheduleMinimapSectionHeaderDetection(Duration.zero);
    _attachMarkerNavigationHooks();
    _attachFindHighlightHook();
    _attachCursorRevealHook();
    _attachWordHighlighterHooks();
    _registerViewCommands();
    _syncDecorationCollections();
    widget.handle?._attach(this);
    widget.handle?.addListener(_onHandleChanged);
    _syncInlineProgressManagers();
    unawaited(_controller.refreshWordHighlights());
    _monaco.keybindingRevision.addListener(_onGlobalKeybindingsChanged);
    MonacoThemes.current.addListener(_onGlobalThemeChanged);
    EditorZoom.instance.onDidChangeZoomLevel.addListener(_onEditorZoomChanged);
    _focus.addListener(_onFocusChanged);
    _suggestDetailsFocus.addListener(_onSuggestDetailsFocusChanged);
    // The details pane is outside the editor text Focus subtree, so its keys
    // do not pass through `_handlePreviewKeyEvent`; the node owns the
    // details-focused key handling (`suggestWidgetCopy`).
    _suggestDetailsFocus.onKeyEvent = (FocusNode node, KeyEvent event) =>
        _handleSuggestDetailsKeyEvent(event);
    _scroll.addListener(_onScrollForHover);
    _scroll.addListener(_onScrollForCodeLens);
    _scroll.addListener(_onScrollForSemanticTokens);
    HardwareKeyboard.instance.addHandler(_onHardwareKeyForLinkHover);
    _attachCursorHistoryScroll();
    _hadFocus = _focus.hasFocus;
    _syncFoldingSourceFromWidget();
    _measureMetrics();
    _syncBracketColorizer();
    _rebuildViewModel();
    _subscribeFoldingProviderChanges();
    _subscribeStickySymbolProviders();
    _scheduleStickyModelRefresh(immediate: true);
    _lastFoldingMaximumRegions = _options.foldingMaximumRegions;
    _lastFoldingEnabled = _options.folding;
    _lastFoldingStrategy = _options.foldingStrategy;
    if (_foldingFromComputed) _scheduleFoldingRanges();
    // `contrib/gotoError`: the editor supplies the marker service the
    // controller's navigation commands read from. Attached after the view
    // model exists so a reset notification can map positions safely.
    _controller.attachMarkerService(_markerService);
    _codeLensZones = ViewZoneController();
    _mergedViewZones = ViewZoneController();
    _codeLensZones.addListener(_syncMergedZones);
    widget.viewZoneController?.addListener(_syncMergedZones);
    _syncMergedZones();
    _mergedViewZones.addListener(_onViewZonesChanged);
    _lastCodeLensEnabled = _options.codeLens;
    _lastInlayHints = _options.inlayHints;
    _lastColorDecorators = _options.colorDecorators;
    _lastColorDecoratorsLimit = _options.colorDecoratorsLimit;
    _lastDefaultColorDecorators = _options.defaultColorDecorators;
    _subscribeCodeLensProviderChanges();
    _subscribeDocumentLinkProviderChanges();
    _scheduleLightbulb();
    _createInputBridge();
    _createFindController();
    _markerService.addListener(_onMarkersChanged);
    _renameFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      // The rename input's keys are the upstream commands
      // (`contrib/rename/browser/rename.ts` keybindings); the field handles them
      // itself so they work whether or not the host's keybinding resolver sees
      // the editor as focused.
      switch (event.logicalKey) {
        case LogicalKeyboardKey.escape:
          _cancelRenameInput();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowDown:
          _focusNextRenameSuggestion();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowUp:
          _focusPreviousRenameSuggestion();
          return KeyEventResult.handled;
        case LogicalKeyboardKey.enter:
        case LogicalKeyboardKey.numpadEnter:
          final bool preview =
              HardwareKeyboard.instance.isControlPressed ||
              HardwareKeyboard.instance.isMetaPressed;
          _acceptRenameInput(wantsPreview: preview);
          return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _quickAccessFocus.onKeyEvent = (FocusNode node, KeyEvent event) =>
        _handleQuickAccessKey(event);
    // The modal error dialog owns its own focus node (so the filter can be
    // unfocused while it is open); its keys still go through the same palette
    // key handler.
    _quickAccessErrorDialogFocus.onKeyEvent =
        (FocusNode node, KeyEvent event) => _quickAccessErrorDialog != null
        ? _handleQuickAccessKey(event)
        : KeyEventResult.ignored;
    _quickAccessFocus.addListener(_onQuickAccessFocusChanged);
    _quickAccessKeyResolver = _buildQuickAccessKeyResolver();
    _workspaceQueryFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeWorkspaceQuery();
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex + 1) % _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex - 1 + _workspaceSymbols.length) %
                _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _acceptWorkspaceSymbol(
            _workspaceSymbols[_workspaceSymbolIndex.clamp(
              0,
              _workspaceSymbols.length - 1,
            )],
          );
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    _symbolFilterFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideSymbolPicker();
          _focus.requestFocus();
          return KeyEventResult.handled;
        }
        final List<({DocumentSymbol symbol, String? container})> visible =
            _visibleSymbols();
        if (visible.isEmpty) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _selectSymbolIndex((_symbolIndex + 1) % visible.length);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _selectSymbolIndex(
            (_symbolIndex - 1 + visible.length) % visible.length,
          );
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          final Set<LogicalKeyboardKey> pressed =
              HardwareKeyboard.instance.logicalKeysPressed;
          final bool background =
              pressed.contains(LogicalKeyboardKey.controlLeft) ||
              pressed.contains(LogicalKeyboardKey.controlRight) ||
              pressed.contains(LogicalKeyboardKey.metaLeft) ||
              pressed.contains(LogicalKeyboardKey.metaRight);
          // Ctrl/Cmd+Enter accepts in the background: navigate while keeping
          // the picker open and the filter focused.
          _acceptSymbol(
            visible[_symbolIndex.clamp(0, visible.length - 1)].symbol,
            inBackground: background,
          );
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    };
    _colorPickerFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _closeColorPicker();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _colorPickerFocus.addListener(_onColorPickerFocusChanged);
    _gotoLineController.addListener(_updateGotoLinePreview);
    _gotoLineFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        // Upstream `editorNavigationQuickAccess.ts`: Esc restores the saved
        // view state (the preview reveal is undone).
        _closeGotoLine(restoreView: true);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    // `quickInputService.createInputBox()` closes on Esc (cancellation).
    _findGotoMatchFocus.onKeyEvent = (FocusNode node, KeyEvent event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _closeFindGotoMatch();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    widget.colorPickerHost?.attach(
      openAt: _openColorPickerAtPosition,
      openRange: _openColorPickerForRange,
    );
    _subscribeColorProviders();
    _scheduleDocumentLinks();
    _scheduleInlayHints();
    _scheduleDocumentColors();
    _scheduleCodeLenses();
    _scheduleSemanticTokens();
    _syncUnusualLineTerminatorsHost();
    _syncUnusualLineTerminatorsPromptFromController();
    _scheduleUnicodeHighlights();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // High-contrast auto-detection: a host may drive it through the platform
    // accessibility flag (`WidgetsBindingObserver.didChangeAccessibilityFeatures`)
    // or through an ancestor `MediaQuery.highContrast`. Both feed
    // `MonacoThemes.setHighContrastActive`, which switches between the
    // high-contrast and non-high-contrast theme matching the current dark/light
    // base exactly like upstream's `_onOSSchemeChanged`.
    _mediaQueryHighContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    _mediaQueryAccessibleNavigation =
        MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
    _syncHighContrastFromHost();
  }

  @override
  void didChangeAccessibilityFeatures() {
    _syncHighContrastFromHost();
  }

  /// Reports the platform's high-contrast flag (and any `MediaQuery` override)
  /// to [MonacoThemes]. `syncHighContrastFromPlatform` reads the platform side;
  /// the `MediaQuery` value covers hosts/tests that inject the signal through
  /// the widget tree instead of the platform dispatcher.
  void _syncHighContrastFromHost() {
    final bool platformHighContrast = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .highContrast;
    MonacoThemes.setHighContrastActive(
      platformHighContrast || _mediaQueryHighContrast,
    );
  }

  @override
  void didUpdateWidget(SemiCodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _quickAccessKeyResolver = _buildQuickAccessKeyResolver();
    _syncInlineProgressManagers();
    _syncDecorationCollections();
    if (!identical(oldWidget.dropIntoEditor, widget.dropIntoEditor)) {
      // Move the selector listener to the new controller; a controller the
      // widget owned is disposed, a host-supplied one never is.
      _detachDropSelectorListener();
      _ownedDropController?.dispose();
      _ownedDropController = null;
      _attachDropSelectorListener();
      if (mounted) {
        setState(() => _dropPasteSelector = _dropController.selector);
      }
    }
    if (!identical(oldWidget.handle, widget.handle)) {
      oldWidget.handle?._detach(this);
      oldWidget.handle?.removeListener(_onHandleChanged);
      widget.handle?._attach(this);
      widget.handle?.addListener(_onHandleChanged);
    }
    if (!identical(oldWidget.colorPickerHost, widget.colorPickerHost)) {
      oldWidget.colorPickerHost?.detach();
      widget.colorPickerHost?.attach(
        openAt: _openColorPickerAtPosition,
        openRange: _openColorPickerForRange,
      );
    }
    if (!identical(oldWidget.commandHistory, widget.commandHistory)) {
      _commandHistory.save();
      _commandHistory = widget.commandHistory ?? CommandsHistory();
    }
    if (!identical(
      oldWidget.documentColorService,
      widget.documentColorService,
    )) {
      _subscribeColorProviders();
      _scheduleDocumentColors();
    }
    final bool stickyInputsChanged =
        !identical(
          oldWidget.documentSymbolService,
          widget.documentSymbolService,
        ) ||
        !identical(oldWidget.foldingRegions, widget.foldingRegions) ||
        !identical(oldWidget.collapsedRegions, widget.collapsedRegions) ||
        !identical(oldWidget.foldingRangeService, widget.foldingRangeService) ||
        oldWidget.languageId != widget.languageId;
    if (stickyInputsChanged) {
      // `documentSymbolProvider.onDidChange` / model-switch counterpart: a
      // different symbol service, language or folding source needs a fresh
      // sticky model.
      _subscribeStickySymbolProviders();
      _invalidateStickyModel();
      _scheduleStickyModelRefresh(immediate: true);
    }
    final bool controllerChanged = !identical(
      oldWidget.controller,
      widget.controller,
    );
    final bool monacoChanged = !identical(oldWidget.monaco, widget.monaco);
    final Monaco oldMonaco = oldWidget.monaco ?? Monaco.instance;
    final MonacoEditorController? previousController =
        oldWidget.controller ?? _ownedController;
    if (controllerChanged) {
      _pendingSequenceChord = null;
      _unusualPrompt = null;
      _unusualPromptBusy = false;
      _attachedUnusualService = null;
      _resolvingPendingUnusualPrompt = false;
      _controllerUnusualPromptCallback = null;
      _unusualPromptCallbackOverridden = false;
      _findController?.dispose();
      _findController = null;
      _controller.findController = null;
      (oldWidget.controller ?? _ownedController)?.removeListener(
        _onControllerChanged,
      );
      (oldWidget.controller ?? _ownedController)?.removeAnnouncementListener(
        _onControllerAnnouncement,
      );
      (oldWidget.controller ?? _ownedController)?.messageController
          .removeListener(_onMessageChanged);
      (oldWidget.controller ?? _ownedController)?.messageController
          .closeMessage();
      (oldWidget.controller ?? _ownedController)?.attachViewModel(null);
      (oldWidget.controller ?? _ownedController)?.attachCursorHistoryScroll();
      previousController?.stopWordHighlighting();
      // Linked editing is a view contribution upstream too: switching the
      // controller ends the previous editor's session.
      previousController?.stopLinkedEditing();
      // `InspectTokensController` stops on `onDidChangeModel`; the widget
      // owns the inspector overlay, so a controller swap closes it on the
      // previous controller too.
      previousController?.hideInspectTokens();
      if (previousController != null) {
        for (final String id in _registeredViewCommandIds) {
          previousController.unregisterCommand(id);
        }
        _registeredViewCommandIds.clear();
        // The rich-text clipboard context points into this view's
        // highlighter/theme; drop it from the detached controller.
        previousController.richTextCopyStyle = null;
        // The indentation consumers' tokenization follows the view's Monaco
        // instance, so detach it with the editor.
        if (identical(
          previousController.tokenizationRegistry,
          oldMonaco.tokenizers,
        )) {
          previousController.tokenizationRegistry = null;
        }
        oldMonaco.detachEditor(previousController);
      }
      if (oldWidget.controller == null && widget.controller != null) {
        // Moving from an owned controller to an external one: release ours.
        _ownedController?.dispose();
        _ownedController = null;
      } else if (oldWidget.controller != null && widget.controller == null) {
        // Moving from an external controller to an owned one.
        _ownedController = MonacoEditorController(
          text: widget.text ?? '',
          languageId: widget.languageId,
          options: widget.options ?? MonacoEditorOptions(),
          clipboard: const FlutterMonacoClipboard(),
          linkedEditingRangeService: widget.linkedEditingRangeService,
          renameService: widget.renameService,
        );
      }
      _controller.addListener(_onControllerChanged);
      _controller.addAnnouncementListener(_onControllerAnnouncement);
      _controller.messageController.addListener(_onMessageChanged);
      _monaco.attachEditor(_controller);
      _wireControllerTokenization();
      _attachMinimapTokenChangeListener();
      // A controller swap is an `onDidChangeModel`: drop the previous
      // model's headers, rebuild the options snapshot and schedule(0).
      _minimapSectionHeaderCache = const <SectionHeader>[];
      _syncMinimapSectionHeaderSnapshot();
      _scheduleMinimapSectionHeaderDetection(Duration.zero);
      _attachMarkerNavigationHooks();
      _attachFindHighlightHook();
    _attachCursorRevealHook();
    _attachWordHighlighterHooks();
      _registerViewCommands();
      unawaited(_controller.refreshWordHighlights());
      _lastSelections = _controller.selections;
      _lastPrimary = _controller.primarySelection;
      _suggestInsertMode = _options.suggest.insertMode.name;
      _viewModel.dispose();
      _rebuildViewModel();
      // Attach after the new view model exists (a reset may notify listeners
      // and the handler maps the marker position through `_viewModel`).
      _controller.attachMarkerService(_markerService);
      _attachCursorHistoryScroll();
      // A different model/language may have different CodeLens providers;
      // upstream `_onModelChange` re-queries the lenses for the new model.
      _lastCodeLensEnabled = _options.codeLens;
      _clearCodeLenses();
      _subscribeCodeLensProviderChanges();
      _scheduleCodeLenses();
    }

    if (controllerChanged ||
        !identical(
          oldWidget.documentHighlightService,
          widget.documentHighlightService,
        )) {
      if (widget.documentHighlightService != null) {
        _controller.attachDocumentHighlightService(
          widget.documentHighlightService,
        );
      } else if (!controllerChanged) {
        // Drop the widget-supplied service and fall back to the controller's
        // default one. On a controller swap the new controller keeps its own.
        _controller.attachDocumentHighlightService(null);
      }
    }

    if (controllerChanged ||
        !identical(
          oldWidget.linkedEditingRangeService,
          widget.linkedEditingRangeService,
        )) {
      if (widget.linkedEditingRangeService != null) {
        _controller.attachLinkedEditingRangeService(
          widget.linkedEditingRangeService,
        );
      } else if (!controllerChanged) {
        // Drop the widget-supplied service and fall back to the controller's
        // default one. On a controller swap the new controller keeps its own.
        _controller.attachLinkedEditingRangeService(null);
      }
    }

    if (controllerChanged ||
        !identical(oldWidget.renameService, widget.renameService)) {
      if (widget.renameService != null) {
        _controller.renameService = widget.renameService;
      } else if (!controllerChanged &&
          oldWidget.renameService != null &&
          identical(_controller.renameService, oldWidget.renameService)) {
        // Drop the widget-supplied service only when it is the one we attached;
        // on a controller swap the new controller keeps its own.
        _controller.renameService = null;
      }
    }

    if (monacoChanged && !controllerChanged && previousController != null) {
      oldMonaco.detachEditor(previousController);
      _monaco.attachEditor(previousController);
      _wireControllerTokenization();
      _registerViewCommands();
    }
    if (monacoChanged) {
      oldMonaco.keybindingRevision.removeListener(_onGlobalKeybindingsChanged);
      _monaco.keybindingRevision.addListener(_onGlobalKeybindingsChanged);
      // The token registry follows the Monaco instance; move the
      // `onDidChangeModelTokens` listener with it.
      _attachMinimapTokenChangeListener();
    }
    if (!identical(oldWidget.codeLensService, widget.codeLensService)) {
      _subscribeCodeLensProviderChanges();
      _scheduleCodeLenses();
    }
    if (!identical(oldWidget.documentLinkService, widget.documentLinkService)) {
      _subscribeDocumentLinkProviderChanges();
      _scheduleDocumentLinks();
    }
    if (!identical(oldWidget.codeActionService, widget.codeActionService)) {
      _scheduleLightbulb();
    }

    if (!identical(oldWidget.focusNode, widget.focusNode)) {
      (oldWidget.focusNode ?? _ownedFocus)?.removeListener(_onFocusChanged);
      _focus.addListener(_onFocusChanged);
      _hadFocus = _focus.hasFocus;
    }
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      _ownedScroll?.dispose();
      _ownedScroll = null;
    }
    if (!identical(oldWidget.viewZoneController, widget.viewZoneController)) {
      oldWidget.viewZoneController?.removeListener(_syncMergedZones);
      widget.viewZoneController?.addListener(_syncMergedZones);
      _syncMergedZones();
    }

    if (widget.controller == null) {
      final MonacoEditorController owned = _ownedController!;
      if (oldWidget.text != widget.text) {
        owned.value = widget.text ?? '';
      }
      if (oldWidget.languageId != widget.languageId) {
        owned.languageId = widget.languageId;
      }
      if (oldWidget.options != widget.options) {
        owned.options = widget.options ?? MonacoEditorOptions();
      }
    }

    final MonacoEditorOptions previous = oldWidget.controller == null
        ? (oldWidget.options ?? MonacoEditorOptions())
        : oldWidget.controller!.options;
    if (previous != _options || oldWidget.theme != _theme) {
      if (oldWidget.theme != _theme) {
        // `onDidColorThemeChange`: the styling rules are derived from the
        // theme, so both semantic drivers are rebuilt with the new rules
        // (upstream `handleSettingOrThemeChange(true)`).
        _syncSemanticRendering();
      } else {
        // A plain option change only drops the tokens and refetches
        // (`handleThemeChange` → `setSemanticTokens(null, false)` + schedule).
        _semanticRendering?.handleThemeChange();
      }
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
      _createInputBridge();
      // Lens row height/font follow the resolved editor metrics upstream
      // (`_updateLensStyle` on fontInfo/codeLensFont* changes).
      if (_options.codeLens) _syncCodeLensZones();
      if (previous.codeLens != _options.codeLens) {
        _lastCodeLensEnabled = _options.codeLens;
        _scheduleCodeLenses();
      }
      if (previous.folding != _options.folding) {
        _viewModel.setCollapsedRegions(
          _options.folding
              ? _foldingRegions.where(
                  (FoldingRegion region) => region.isCollapsed,
                )
              : const <FoldingRegion>[],
        );
      }
      if (previous != _options) _scheduleUnicodeHighlights();
    }
    if (controllerChanged) {
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
      if (_options.codeLens) _syncCodeLensZones();
    }
    if (controllerChanged ||
        !identical(oldWidget.focusNode, widget.focusNode)) {
      _createInputBridge();
    }
    if (controllerChanged) {
      _createFindController();
    }
    if (controllerChanged ||
        !identical(
          oldWidget.unusualLineTerminatorsConfirmationService,
          widget.unusualLineTerminatorsConfirmationService,
        ) ||
        oldWidget.onUnusualLineTerminatorsConfirm !=
            widget.onUnusualLineTerminatorsConfirm ||
        oldWidget.onUnusualLineTerminatorsPrompt !=
            widget.onUnusualLineTerminatorsPrompt) {
      _syncUnusualLineTerminatorsHost();
      // Pick up a prompt that is pending on the (possibly swapped) controller
      // after the rebuild rather than calling setState during didUpdateWidget.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncUnusualLineTerminatorsPromptFromController();
      });
    }
    if (controllerChanged ||
        !identical(oldWidget.unicodeHighlighter, widget.unicodeHighlighter) ||
        // A new locale detection is a configuration change upstream
        // (`onDidChangeConfiguration` -> `_updateHighlighter`), so the owned
        // highlighter is rebuilt and the document rescanned.
        !identical(
          oldWidget.unicodeHighlightLocale,
          widget.unicodeHighlightLocale,
        )) {
      _scheduleUnicodeHighlights();
    }
    final MarkerService oldMarkerService =
        oldWidget.markers ?? (oldWidget.monaco ?? Monaco.instance).markers;
    if (!identical(oldMarkerService, _markerService)) {
      oldMarkerService.removeListener(_onMarkersChanged);
      _markerService.addListener(_onMarkersChanged);
      _controller.attachMarkerService(_markerService);
      setState(() {});
    }
    final bool foldingChanged = !_sameFoldingRegions(
      oldWidget.foldingRegions,
      widget.foldingRegions,
    );
    final bool collapsedChanged = !_sameFoldingRegions(
      oldWidget.collapsedRegions,
      widget.collapsedRegions,
    );
    final bool serviceChanged = !identical(
      oldWidget.foldingRangeService,
      widget.foldingRangeService,
    );
    final bool explicitRanges =
        widget.foldingRegions.isNotEmpty || widget.collapsedRegions.isNotEmpty;
    bool foldingStateChanged = false;
    bool scheduleProviderRefresh = false;
    if (explicitRanges) {
      // An explicit range list is the host's folding model (upstream
      // `restoreViewState`); it replaces a provider-driven set.
      if (_foldingFromComputed) {
        _foldingFromComputed = false;
        foldingStateChanged = true;
      }
      if (foldingChanged && widget.foldingRegions.isNotEmpty) {
        _foldingRegions = widget.foldingRegions;
        foldingStateChanged = true;
      } else if (collapsedChanged) {
        if (widget.foldingRegions.isEmpty) {
          _foldingRegions = widget.collapsedRegions;
        } else {
          final Set<int> collapsedStarts = <int>{
            for (final FoldingRegion region in widget.collapsedRegions)
              if (region.isCollapsed) region.startLine,
          };
          _foldingRegions = <FoldingRegion>[
            for (final FoldingRegion region in _foldingRegions)
              region.copyWith(
                isCollapsed: collapsedStarts.contains(region.startLine),
              ),
          ];
        }
        foldingStateChanged = true;
      }
    } else if (!_foldingFromComputed || serviceChanged) {
      // No explicit list: the computed source owns the ranges. A service swap
      // (or a host dropping its explicit list) re-computes; an unrelated
      // rebuild keeps the current computed set.
      _foldingFromComputed = _computedFoldingSourceEnabled;
      if (_foldingFromComputed) {
        _lastComputedFoldingRanges = const <MonacoFoldingRange>[];
        _currentModelHasFoldedImports = false;
        scheduleProviderRefresh = true;
      } else {
        _foldingRegions = widget.collapsedRegions;
        foldingStateChanged = true;
      }
    }
    if (serviceChanged) _subscribeFoldingProviderChanges();
    if (foldingStateChanged) {
      _viewModel.setCollapsedRegions(
        _foldingRegions.where((FoldingRegion region) => region.isCollapsed),
      );
      setState(() {});
    }
    if (scheduleProviderRefresh) _scheduleFoldingRanges();
    if (widget.revealLine != null &&
        widget.revealLine != oldWidget.revealLine) {
      final int viewLine = _viewModel
          .modelToViewLine(widget.revealLine!, 1)
          .clamp(1, math.max(1, _viewModel.viewLineCount));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealViewLine(viewLine);
      });
    }
  }

  bool _sameFoldingRegions(List<FoldingRegion> a, List<FoldingRegion> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onMarkersChanged() {
    // `gotoError.ts`'s marker-change handler looks the marker up at
    // `this._widget.position` (the tracked anchor) and returns early when the
    // widget is gone; the view must not recreate the anchor decoration for a
    // popup that is not shown.
    _syncMarkerNavigationAnchor(popupVisited: false);
    if (mounted) setState(() {});
  }

  // -------------------------------------------------------------------------
  // Inline progress (`contrib/inlineProgress`)
  // -------------------------------------------------------------------------

  void _syncInlineProgressManagers() {
    final Set<InlineProgressManager> next =
        Set<InlineProgressManager>.identity()
          ..addAll(widget.inlineProgressManagers)
          ..add(_dropProgressManager)
          ..add(_pasteProgressManager);
    for (final InlineProgressManager manager
        in _inlineProgressManagers.toList()) {
      if (!next.contains(manager)) {
        manager.removeListener(_onInlineProgressChanged);
        _inlineProgressManagers.remove(manager);
      }
    }
    for (final InlineProgressManager manager in next) {
      if (_inlineProgressManagers.add(manager)) {
        manager.addListener(_onInlineProgressChanged);
      }
    }
  }

  void _onInlineProgressChanged() {
    if (mounted) setState(() {});
  }

  /// Keeps the subscribed decoration collections in step with the widget
  /// parameter. A collection is a host-owned [ChangeNotifier]; the editor
  /// listens while mounted and repaints on every change.
  void _syncDecorationCollections() {
    final Set<EditorDecorationCollection> next =
        Set<EditorDecorationCollection>.identity()
          ..addAll(widget.decorationCollections);
    for (final EditorDecorationCollection collection
        in _decorationCollections.toList()) {
      if (!next.contains(collection)) {
        collection.removeListener(_onDecorationCollectionChanged);
        _decorationCollections.remove(collection);
      }
    }
    for (final EditorDecorationCollection collection in next) {
      if (_decorationCollections.add(collection)) {
        collection.addListener(_onDecorationCollectionChanged);
      }
    }
  }

  void _onDecorationCollectionChanged() {
    if (mounted) setState(() {});
  }

  /// Runtime content widgets from [SemiCodeEditor.handle], merged with the
  /// declarative [SemiCodeEditor.contentWidgets] prop (handle entries win by
  /// id, matching upstream "unique ids are overwritten").
  List<MonacoContentWidget> get _effectiveContentWidgets {
    if (widget.handle == null && widget.contentWidgets.isEmpty) {
      return const <MonacoContentWidget>[];
    }
    final Map<String, MonacoContentWidget> merged =
        <String, MonacoContentWidget>{
          for (final MonacoContentWidget contentWidget in widget.contentWidgets)
            contentWidget.id: contentWidget,
          ...?widget.handle?._contentWidgets,
        };
    return merged.values.toList(growable: false);
  }

  /// Runtime overlay widgets from [SemiCodeEditor.handle], merged with the
  /// declarative [SemiCodeEditor.overlayWidgets] prop.
  List<MonacoOverlayWidget> get _effectiveOverlayWidgets {
    if (widget.handle == null && widget.overlayWidgets.isEmpty) {
      return const <MonacoOverlayWidget>[];
    }
    final Map<String, MonacoOverlayWidget> merged =
        <String, MonacoOverlayWidget>{
          for (final MonacoOverlayWidget overlayWidget in widget.overlayWidgets)
            overlayWidget.id: overlayWidget,
          ...?widget.handle?._overlayWidgets,
        };
    return merged.values.toList(growable: false);
  }

  /// Glyph margin markers from the declarative prop plus the handle's runtime
  /// markers.
  List<EditorGlyphMarker> get _effectiveGlyphMarkers {
    if (widget.handle == null || widget.handle!._glyphMarkers.isEmpty) {
      return widget.glyphMarkers;
    }
    return <EditorGlyphMarker>[
      ...widget.glyphMarkers,
      ...widget.handle!._glyphMarkers,
    ];
  }

  void _onHandleChanged() {
    if (mounted) setState(() {});
  }

  /// Mirrors the widget's visibility into `FindController`'s
  /// `isRevealed`/`isReplaceRevealed` (`FindReplaceState` upstream), so the
  /// service layer exposes the same state the view renders.
  void _mirrorFindState() {
    final FindController? find = _findController;
    if (find == null) return;
    find.setRevealed(_findVisible);
    find.setReplaceRevealed(_findReplaceVisible);
  }

  void _createFindController() {
    _hideFindOptionsWidget();
    _findController = FindController(
      _controller,
      options: FindOptions(
        searchString: _findSearchController.text,
        replaceString: _findReplaceController.text,
        matchCase: _findMatchCase,
        wholeWord: _findWholeWord,
        regex: _findRegex,
        preserveCase: _findPreserveCase,
      ),
      loop: _options.find.loop,
    )..addListener(_onFindChanged);
    // `CommonFindController.get(editor)` upstream; hosts drive find through it.
    _controller.findController = _findController;
  }

  /// `CommonFindController.highlightFindOptions(ignoreWhenVisible)` —
  /// `contrib/find/browser/findController.ts:525-532`:
  ///
  /// ```ts
  /// if (!this._widget) this._createFindWidget();
  /// if (this._state.isRevealed && !ignoreWhenVisible) {
  ///   this._widget.highlightFindOptions();      // pulse the in-widget toggles
  /// } else {
  ///   this._findOptionsWidget.highlightFindOptions();  // show the overlay
  /// }
  /// ```
  ///
  /// `FindOptionsWidget.highlightFindOptions` is `_revealTemporarily()`:
  /// show the options overlay, hide it 2000ms later
  /// (`findOptionsWidget.ts:147-156`). The port has no in-widget pulse
  /// animation, so a revealed find bar simply keeps the overlay hidden (the
  /// toggles are already visible there) and the overlay path matches upstream.
  void _highlightFindOptions() {
    if (_findVisible) return;
    _findOptionsWidgetHideTimer?.cancel();
    if (!mounted) {
      _findOptionsWidgetVisible = true;
      return;
    }
    setState(() => _findOptionsWidgetVisible = true);
    _findOptionsWidgetHideTimer = Timer(const Duration(milliseconds: 2000), () {
      if (!mounted) return;
      setState(() => _findOptionsWidgetVisible = false);
    });
  }

  void _hideFindOptionsWidget() {
    _findOptionsWidgetHideTimer?.cancel();
    _findOptionsWidgetHideTimer = null;
    if (!mounted || !_findOptionsWidgetVisible) return;
    setState(() => _findOptionsWidgetVisible = false);
  }

  /// `contrib/multicursor/browser/multicursor.ts:471-475`
  /// `MultiCursorSession._highlightFindOptions`: only a session driven by the
  /// Find widget's options tells the Find controller to highlight them
  /// (`usesFindOptions` is true for `selectedTextMatchMode: 'findOptions'`).
  void _highlightFindOptionsForSession() {
    if (_options.selectedTextMatchMode !=
        MonacoSelectedTextMatchMode.findOptions) {
      return;
    }
    _highlightFindOptions();
  }

  void _createInputBridge() {
    _inputBridge?.dispose();
    _inputBridge = null;
    if (_options.domReadOnly) return;
    _inputBridge = EditorInputBridge(
      controller: _controller,
      focusNode: _focus,
      onCompositionChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Stop reacting to controller notifications before any teardown mutates
    // the document (snippet sessions and contribution cleanup remove tracked
    // decorations, which would otherwise call setState on a defunct element).
    _detachFindHighlightHook();
    _detachCursorRevealHook();
    _controller.removeListener(_onControllerChanged);
    _controller.removeAnnouncementListener(_onControllerAnnouncement);
    _controller.messageController.removeListener(_onMessageChanged);
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _hoverLoadingTimer?.cancel();
    _suggestLoadingTimer?.cancel();
    _scroll.removeListener(_onScrollForHover);
    _scroll.removeListener(_onScrollForCodeLens);
    _scroll.removeListener(_onScrollForSemanticTokens);
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyForLinkHover);
    _stickyModelTimer?.cancel();
    _stickyModelTimer = null;
    _stickyModelToken?.cancel();
    _stickyModelToken = null;
    _stickyModelProvider?.dispose();
    _stickyModelProvider = null;
    for (final MonacoDisposable subscription
        in _stickySymbolRegistrySubscriptions) {
      subscription();
    }
    _stickySymbolRegistrySubscriptions.clear();
    _suggestTimer?.cancel();
    _suggestScrollController.dispose();
    _suggestDetailsScrollController.dispose();
    _suggestDetailsFocus.dispose();
    _signatureTimer?.cancel();
    _signatureToken?.cancel();
    _signatureToken = null;
    _codeActionToken?.cancel();
    _codeActionToken = null;
    _lightbulbTimer?.cancel();
    _lightbulbToken?.cancel();
    _lightbulbToken = null;
    _snippetSession?.dispose();
    _semanticRendering?.dispose();
    _semanticRendering = null;
    _semanticViewportRendering?.dispose();
    _semanticViewportRendering = null;
    _clearRangeProviderChangeListeners();
    _rangeSemanticRegistrySubscription?.call();
    _rangeSemanticRegistrySubscription = null;
    // `ReferencesController.dispose`: drop the peek session, its model and the
    // listener (`_referenceSearchVisible.reset()` in upstream terms). Safe to
    // run before the build-locked contributor cleanup below because the peek is
    // view-owned state, not a controller contribution.
    _referencePeek?.removeListener(_onReferencePeekChanged);
    _referencePeek?.close();
    _referencePeek = null;
    _markerService.removeListener(_onMarkersChanged);
    // `ZoneWidget.dispose`: `this._positionMarkerId.clear()`.
    _markerNavigationAnchorDeco?.clear();
    _markerNavigationAnchorDeco = null;
    for (final InlineProgressManager manager
        in _inlineProgressManagers.toList()) {
      manager.removeListener(_onInlineProgressChanged);
    }
    _inlineProgressManagers.clear();
    // The built-in drop/paste managers are owned by this editor
    // (`registerEditorContribution` disposables upstream).
    _dropProgressManager.dispose();
    _pasteProgressManager.dispose();
    for (final EditorDecorationCollection collection
        in _decorationCollections.toList()) {
      collection.removeListener(_onDecorationCollectionChanged);
    }
    _decorationCollections.clear();
    widget.handle?._detach(this);
    widget.handle?.removeListener(_onHandleChanged);
    _inputBridge?.dispose();
    _findController?.dispose();
    _findSearchController.dispose();
    _findReplaceController.dispose();
    _detachDropSelectorListener();
    _ownedDropController?.dispose();
    _ownedDropController = null;
    _findFocus.dispose();
    _replaceFocus.dispose();
    _findWidgetFocus.dispose();
    _findGotoMatchController.dispose();
    _findGotoMatchFocus.dispose();
    _gotoLineController.dispose();
    _gotoLineFocus.dispose();
    _quickAccessFocus.removeListener(_onQuickAccessFocusChanged);
    _quickAccessController.dispose();
    _quickAccessFocus.dispose();
    _quickAccessErrorDialogFocus.dispose();
    _findOptionsWidgetHideTimer?.cancel();
    _findOptionsWidgetHideTimer = null;
    _quickAccessScrollController.dispose();
    // `SuggestMemoryService` saves the strategy on dispose
    // (`suggestMemory.ts:301-310`).
    _saveSuggestMemory(
      mode: _loadedSuggestSelectionMode ?? _options.suggestSelection.name,
      replace: true,
    );
    _commandHistory.save();
    _colorRegistrySubscription?.call();
    _colorRegistrySubscription = null;
    _renameController.dispose();
    _renameFocus.dispose();
    _renamePreviewTimer?.cancel();
    _workspaceQueryController.dispose();
    _workspaceQueryFocus.dispose();
    _symbolFilterController.dispose();
    _symbolFilterFocus.dispose();
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _linkToken?.cancel();
    _linkToken = null;
    _linkRegistrySubscription?.call();
    _linkRegistrySubscription = null;
    _inlayTimer?.cancel();
    _inlayToken?.cancel();
    _inlayToken = null;
    _inlayChangeSubscription?.call();
    _inlayChangeSubscription = null;
    _inlayFragments?.dispose();
    _inlayFragments = null;
    _inlayLayer?.removeAllDecorations();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    _lensToken?.cancel();
    _lensToken = null;
    _lensResolveTimer?.cancel();
    _lensResolveToken?.cancel();
    _lensResolveToken = null;
    _lensExpiryTimer?.cancel();
    _lensExpiryTimer = null;
    _codeLensRegistrySubscription?.call();
    _codeLensRegistrySubscription = null;
    _foldingTimer?.cancel();
    _foldingTimer = null;
    _foldingToken?.cancel();
    _foldingToken = null;
    _foldingRegistrySubscription?.call();
    _foldingRegistrySubscription = null;
    // `SectionHeaderDetector.dispose`: stop the RunOnceScheduler and drop the
    // token listener; the displayed headers go with the widget.
    _stopMinimapSectionHeaderDetection();
    _detachMinimapTokenChangeListener();
    _minimapSectionHeaderCache = const <SectionHeader>[];
    _unicodeTimer?.cancel();
    _unicodeCancel?.cancel();
    _unicodeCancel = null;
    _clearUnicodeExcludeOptions();
    _detachUnusualLineTerminatorsHost();
    _unusualDialogFocus.dispose();
    widget.colorPickerHost?.detach();
    _colorPickerFocus.removeListener(_onColorPickerFocusChanged);
    _colorPickerFocus.dispose();
    _colorPickerModel?.dispose();
    _colorPickerModel = null;
    _colorPickerSession?.dispose();
    _colorPickerSession = null;
    widget.viewZoneController?.removeListener(_syncMergedZones);
    _codeLensZones.removeListener(_syncMergedZones);
    _mergedViewZones.removeListener(_onViewZonesChanged);
    _codeLensZones.dispose();
    _mergedViewZones.dispose();
    // The word highlighter is a view contribution upstream: disposing the
    // editor drops its decorations even when the controller is host-owned.
    // Same for linked editing (`LinkedEditingContribution.dispose`) and
    // `InspectTokensController.dispose`. These calls emit controller events;
    // when the widget tree is locked (the editor is being disposed during a
    // build/finalize pass) a still-mounted editor sharing this controller
    // would call `setState` too early, so defer the cleanup to the next frame
    // in that case.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      final MonacoEditorController controller = _controller;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _disposeSharedViewContributions(controller);
      });
    } else {
      _disposeSharedViewContributions(_controller);
    }
    for (final String id in _registeredViewCommandIds) {
      _controller.unregisterCommand(id);
    }
    _registeredViewCommandIds.clear();
    // The rich-text clipboard context points into this view's
    // highlighter/theme; a host-owned controller must not keep it after the
    // view is gone.
    _controller.richTextCopyStyle = null;
    _monaco.detachEditor(_controller);
    _monaco.keybindingRevision.removeListener(_onGlobalKeybindingsChanged);
    MonacoThemes.current.removeListener(_onGlobalThemeChanged);
    EditorZoom.instance.onDidChangeZoomLevel.removeListener(
      _onEditorZoomChanged,
    );
    _focus.removeListener(_onFocusChanged);
    _suggestDetailsFocus.removeListener(_onSuggestDetailsFocusChanged);
    _controller.attachViewModel(null);
    _controller.attachCursorHistoryScroll();
    _viewModel.dispose();
    _ownedController?.dispose();
    _ownedFocus?.dispose();
    _ownedScroll?.dispose();
    super.dispose();
  }

  /// Clears the view contributions a host-owned controller outlives
  /// (`contrib/wordHighlighter`, `contrib/linkedEditing`,
  /// `contrib/inspectTokens`). Shared by [dispose]; runs after the current
  /// frame when the widget tree was locked during disposal.
  void _disposeSharedViewContributions(MonacoEditorController controller) {
    controller.stopWordHighlighting();
    controller.stopLinkedEditing();
    controller.hideInspectTokens();
  }

  EditorCursorStyle _editorCursorStyle(MonacoCursorStyle style) {
    switch (style) {
      case MonacoCursorStyle.line:
        return EditorCursorStyle.line;
      case MonacoCursorStyle.block:
        return EditorCursorStyle.block;
      case MonacoCursorStyle.underline:
        return EditorCursorStyle.underline;
      case MonacoCursorStyle.lineThin:
        return EditorCursorStyle.lineThin;
      case MonacoCursorStyle.blockOutline:
        return EditorCursorStyle.blockOutline;
      case MonacoCursorStyle.underlineThin:
        return EditorCursorStyle.underlineThin;
    }
  }

  EditorCursorBlinking _editorCursorBlinking(MonacoCursorBlinking blinking) {
    switch (blinking) {
      case MonacoCursorBlinking.hidden:
        return EditorCursorBlinking.hidden;
      case MonacoCursorBlinking.blink:
        return EditorCursorBlinking.blink;
      case MonacoCursorBlinking.smooth:
        return EditorCursorBlinking.smooth;
      case MonacoCursorBlinking.phase:
        return EditorCursorBlinking.phase;
      case MonacoCursorBlinking.expand:
        return EditorCursorBlinking.expand;
      case MonacoCursorBlinking.solid:
        return EditorCursorBlinking.solid;
    }
  }

  void _measureMetrics() {
    final MonacoEditorOptions options = _options;
    final double zoomMultiplier = EditorZoom.effectiveZoomMultiplier(
      options.zoomLevel,
    );
    final double effectiveFontSize = options.fontSize * zoomMultiplier;
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(options.fontFamily);
    final String family = resolved.family;
    final List<String>? fallback = resolved.fallback.isEmpty
        ? null
        : resolved.fallback;
    final double charWidth = measureCharWidth(
      fontSize: effectiveFontSize,
      fontFamily: family,
      fontFamilyFallback: fallback,
      letterSpacing: options.letterSpacing,
    );
    _metrics = EditorLineMetrics.resolve(
      fontSize: options.fontSize,
      lineHeight: options.lineHeight == 0 ? null : options.lineHeight,
      measuredCharWidth: charWidth,
      letterSpacing: options.letterSpacing,
      zoomLevelMultiplier: zoomMultiplier,
      paddingTop: options.paddingTop,
      paddingBottom: options.paddingBottom,
    );
    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: effectiveFontSize,
      // CSS line-height semantics: the line box is `lineHeight`, and the font
      // content area is centred inside it by half-leading.
      height: _metrics.lineHeight / effectiveFontSize,
      letterSpacing: options.letterSpacing,
      color: _theme.colors.foreground,
    );
    _installRichTextCopyStyle();
  }

  /// Installs the theme/font/colour context the controller needs for
  /// `editor.action.clipboardCopyWithSyntaxHighlightingAction`
  /// (`contrib/clipboard/browser/clipboard.ts`).
  ///
  /// Upstream `getRichTextToCopy` (`viewModelImpl.ts:1058`) reads the model
  /// tokenization, `TokenizationRegistry.getColorMap()` (the theme's token
  /// colour table) and `EditorOption.fontInfo`. The controller is
  /// theme-agnostic, so the view translates its TextMate `SyntaxSpan`s, theme
  /// colours and measured font metrics into the
  /// [MonacoRichTextCopyStyle] the controller consumes.
  ///
  /// Without a highlighter there is no tokenization/colour source; the style is
  /// then left null and the command stays a plain-text copy (documented
  /// deviation: upstream always resolves a colour map).
  void _installRichTextCopyStyle() {
    final SyntaxHighlighter? highlighter = widget.highlighter;
    if (highlighter == null) {
      _controller.richTextCopyStyle = null;
      return;
    }
    final int foreground = _theme.colors.foreground.toARGB32();
    _controller.richTextCopyStyle = MonacoRichTextCopyStyle(
      defaultForeground: foreground,
      defaultBackground: _theme.colors.background.toARGB32(),
      fontFamily: _options.fontFamily,
      defaultFontFamily: _defaultClipboardFontFamily(),
      fontSize: _metrics.fontSize,
      lineHeight: _metrics.lineHeight,
      tabSize: _controller.tabSize,
      useNbsp: currentMonacoOperatingSystem() == MonacoOperatingSystem.windows,
      tokensForLine: (int lineNumber, String lineText) {
        // Resolve the model per call: `setModel` can swap it after installation.
        final Document doc = _controller.model;
        final List<SyntaxSpan> spans = highlighter.spansFor(
          lineNumber,
          (int line) => doc.getLineContent(line),
          totalLines: doc.getLineCount(),
        );
        if (spans.isEmpty) {
          return <MonacoClipboardToken>[
            MonacoClipboardToken(
              endOffset: lineText.length,
              foreground: foreground,
            ),
          ];
        }
        final List<MonacoClipboardToken> tokens = <MonacoClipboardToken>[
          for (final SyntaxSpan span in spans)
            MonacoClipboardToken(
              endOffset: span.end,
              foreground: span.foreground,
              fontStyle: span.fontStyle,
            ),
        ];
        final MonacoClipboardToken last = tokens.last;
        if (last.endOffset < lineText.length) {
          // TextMate spans do not always reach the end of the line (trailing
          // unscoped text); upstream's inflated line tokens always cover it.
          tokens.add(
            MonacoClipboardToken(
              endOffset: lineText.length,
              foreground: last.foreground,
              fontStyle: last.fontStyle,
            ),
          );
        }
        return tokens;
      },
    );
  }

  /// Upstream `EDITOR_FONT_DEFAULTS.fontFamily` (`common/config/fontInfo.ts`).
  static String _defaultClipboardFontFamily() {
    switch (currentMonacoOperatingSystem()) {
      case MonacoOperatingSystem.mac:
        return "Menlo, Monaco, 'Courier New', monospace";
      case MonacoOperatingSystem.windows:
        return "Consolas, 'Courier New', monospace";
      case MonacoOperatingSystem.linux:
        return "'Droid Sans Mono', monospace";
    }
  }

  void _syncBracketColorizer() {
    if (_options.bracketPairColorization) {
      _bracketColorizer ??= BracketColorizer();
    } else {
      _bracketColorizer = null;
    }
  }

  void _rebuildViewModel() {
    _viewModel = ViewModel(TextModel.wrap(_controller.model));
    // 1:1: `TokenizerSyntaxTokenBackend` (`common/model/tokens/`): the model's
    // tokenization part subscribes to `TokenizationRegistry.onDidChange` and
    // re-tokenizes when the language's support is registered, replaced or
    // removed. Without this binding the editor keeps whatever tokenizer state
    // it captured when the view was built.
    _viewModel.model.tokenization.bindTokenizationRegistry(_monaco.tokenizers);
    // 1:1: the view parts listen to `textModel.onDidChangeTokens`
    // (`viewModel.handleModelTokensChanged` -> re-render). Without a listener the
    // model would drop and recompute tokens after a registry change while the
    // painted spans stayed stale.
    _viewModel.model.tokenization.addListener(_onModelTokensChanged);
    _syncSemanticRendering();
    _viewModel.setCollapsedRegions(
      // Upstream `onModelChanged` returns early when `editor.folding` is off,
      // so there is no folding model and nothing is hidden.
      _options.folding
          ? _foldingRegions.where((FoldingRegion region) => region.isCollapsed)
          : const <FoldingRegion>[],
    );
    _applyWrap();
    _controller.attachViewModel(_viewModel);
  }

  /// Repaints after `onDidChangeTokens` (`viewModel.handleModelTokensChanged`).
  void _onModelTokensChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _applyWrap() {
    _viewModel.setTabSize(_controller.tabSize);
    _viewModel.setWrappingIndent(_options.wrappingIndent);
    _viewModel.setWrapColumn(
      _options.wordWrap == MonacoWordWrap.off ? 0 : _options.wordWrapColumn,
    );
  }

  /// `FoldingController.onEditorMouseDown` (`folding.ts:493-502`): a gutter
  /// click with `recursive` (`e.event.middleButton || e.event.shiftKey`)
  /// first collects the children sharing the target's state; if the target is
  /// collapsed, or not recursive, or no children were collected, the target is
  /// toggled too. `toggleCollapseState(toToggle)` then flips every collected
  /// region.
  void _toggleFold(FoldingRegion region, {bool recursive = false}) {
    final bool targetCollapsed = region.isCollapsed;
    final List<FoldingRegion> toToggle = <FoldingRegion>[];
    if (recursive) {
      for (final FoldingRegion inner in _foldRegionsInside(region)) {
        if (inner.isCollapsed == targetCollapsed) {
          toToggle.add(inner);
        }
      }
    }
    if (targetCollapsed || !recursive || toToggle.isEmpty) {
      toToggle.add(region);
    }
    final Set<int> starts = <int>{
      for (final FoldingRegion fold in toToggle) fold.startLine,
    };
    final List<FoldingRegion> next = <FoldingRegion>[
      for (final FoldingRegion fold in _foldingRegions)
        if (starts.contains(fold.startLine))
          fold.copyWith(isCollapsed: !fold.isCollapsed)
        else
          fold,
    ];
    _setFoldingRegions(next);
  }

  /// `editor.unfoldOnClickAfterEndOfLine` reached from the view's click mapping.
  ///
  /// 1:1: `FoldingController.onEditorMouseUp` -> `foldingModel.toggleCollapseState`
  /// only for a plain click (`iconClicked || isCollapsed`), so this expands the
  /// collapsed head it was called for and never collapses an expanded one.
  void _unfoldFoldAtHead(int startLine) {
    if (!_options.folding || !_options.unfoldOnClickAfterEndOfLine) return;
    for (final FoldingRegion region in _foldingRegions) {
      if (region.startLine != startLine || !region.isCollapsed) continue;
      _toggleFold(region);
      return;
    }
  }

  Widget _buildFoldControls({
    required double glyphWidth,
    required double gutterWidth,
  }) {
    if (!_options.folding) {
      return const SizedBox.shrink();
    }
    final MonacoShowFoldingControls showControls = _options.showFoldingControls;
    // `foldingDecorations.ts`: `never` renders collapsed ranges with no
    // controls at all, so no icon is materialised here.
    if (showControls == MonacoShowFoldingControls.never) {
      return const SizedBox.shrink();
    }
    final int limit = _options.foldingMaximumRegions <= 0
        ? 0
        : _options.foldingMaximumRegions;
    final List<FoldingRegion> folds = _foldingRegions
        .where((FoldingRegion region) => region.isFoldable)
        .take(limit)
        .toList();
    if (folds.isEmpty) return const SizedBox.shrink();
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: _scroll,
        builder: (BuildContext context, Widget? child) {
          final ViewLayout layout = _viewLayout();
          final int viewCount = layout.viewLineCount;
          // `Tooltip` needs an `Overlay` (RawTooltip asserts on it). Hosts
          // that mount the editor bare still get the same semantics label;
          // the hover tooltip is added whenever an overlay exists.
          final bool hasOverlay = Overlay.maybeOf(context) != null;
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: <Widget>[
              for (final FoldingRegion fold in folds)
                () {
                  final int viewLine = _viewModel.modelToViewLine(
                    fold.startLine,
                    1,
                  );
                  if (viewLine < 1 || viewLine > viewCount) {
                    return const SizedBox.shrink();
                  }
                  final double rowHeight = layout.lineHeightFor(viewLine);
                  final double top =
                      layout.lineTop(viewLine) - _scroll.scrollTop;
                  if (top < -rowHeight || top > _scroll.viewportHeight) {
                    return const SizedBox.shrink();
                  }
                  // Upstream CSS: collapsed icons are always opaque, expanded
                  // icons only while `.margin-view-overlays` is hovered
                  // (`mouseover`) or always (`always`). The widget stays in the
                  // tree (opacity 0 still hit-tests), which keeps tap-driven
                  // folding working exactly like the visible icon.
                  final bool visible =
                      showControls == MonacoShowFoldingControls.always ||
                      fold.isCollapsed ||
                      _foldControlsHovered;
                  // `foldingDecorations.ts` `linesDecorationsTooltip`:
                  // `localize('linesCollapsed', "Click to expand the range.")`
                  // for a collapsed range, `linesExpanded` ("Click to collapse
                  // the range.") for an expanded one.
                  final String tooltip = fold.isCollapsed
                      ? 'Click to expand the range.'
                      : 'Click to collapse the range.';
                  final Widget control = GestureDetector(
                    key: ValueKey<String>(
                      'monaco-fold-toggle-${fold.startLine}',
                    ),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleFold(
                      fold,
                      recursive: _isStickyShiftHeld,
                    ),
                    child: Semantics(
                      container: true,
                      button: true,
                      label: tooltip,
                      child: Center(
                        // `foldingDecorations.ts`: the gutter control is
                        // `ThemeIcon.asClassName(foldingCollapsedIcon)`
                        // (`Codicon.chevronRight`) or
                        // `foldingExpandedIcon` (`Codicon.chevronDown`),
                        // coloured with `editorGutter.foldingControlForeground`.
                        child: CodiconIcon.byName(
                          fold.isCollapsed ? 'chevron-right' : 'chevron-down',
                          color: _foldingControlColor,
                        ),
                      ),
                    ),
                  );
                  return Positioned(
                    left: glyphWidth + gutterWidth - 16,
                    top: top,
                    width: 16,
                    height: rowHeight,
                    child: Opacity(
                      key: ValueKey<String>(
                        'monaco-fold-toggle-visible-${fold.startLine}',
                      ),
                      opacity: visible ? 1 : 0,
                      child: hasOverlay
                          ? Tooltip(
                              message: tooltip,
                              excludeFromSemantics: true,
                              child: control,
                            )
                          : control,
                    ),
                  );
                }(),
              // Upstream `.margin-view-overlays:hover .codicon`: hovering the
              // gutter (glyph margin + line numbers + line decorations) reveals
              // the expanded icons. `opaque: false` keeps the region from
              // blocking gutter taps while still tracking the pointer.
              Positioned(
                left: glyphWidth,
                top: 0,
                width: gutterWidth,
                bottom: 0,
                child: MouseRegion(
                  key: const ValueKey<String>('monaco-fold-controls-hover'),
                  opaque: false,
                  onEnter: (_) {
                    if (!_foldControlsHovered) {
                      setState(() => _foldControlsHovered = true);
                    }
                  },
                  onExit: (_) {
                    if (_foldControlsHovered) {
                      setState(() => _foldControlsHovered = false);
                    }
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// `wordWrap: on` wraps at the viewport width and `bounded` takes the
  /// smaller of the viewport and `wordWrapColumn` (Monaco's
  /// `isViewportWrapping` / `wrappingColumn` split).
  void _syncViewportWrapWidth(double width) {
    final MonacoEditorOptions options = _options;
    if (options.wordWrap != MonacoWordWrap.on &&
        options.wordWrap != MonacoWordWrap.bounded) {
      return;
    }
    if (width <= 0 || _metrics.charWidth <= 0) return;
    final int fit = math.max(1, (width / _metrics.charWidth).floor());
    final int target = options.wordWrap == MonacoWordWrap.bounded
        ? math.min(fit, options.wordWrapColumn)
        : fit;
    if (target == _viewModel.wrapColumn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _viewModel.setWrapColumn(target);
      setState(() {});
    });
  }

  /// `MessageController.showMessage` / `closeMessage` notify listeners; the
  /// view rebuilds the inline message overlay from the controller state.
  void _onMessageChanged() {
    if (!_controller.messageController.isVisible) {
      _messageMouseBounds = null;
    }
    if (mounted) setState(() {});
  }

  /// `MessageController` closes the message when the mouse moves outside a
  /// band around the anchor: the first move fixes the bounds as
  /// `[anchor.line - 3, firstMove.line + 3]`, later moves outside close it.
  void _onMessagePointerMove(PointerEvent event) {
    final MonacoMessageController messages = _controller.messageController;
    if (!messages.isVisible) return;
    final Position? position = _modelPositionAtLocal(event.localPosition);
    if (position == null) return;
    final Position anchor = messages.position ?? position;
    final ({int startLine, int endLine})? bounds = _messageMouseBounds;
    if (bounds == null) {
      _messageMouseBounds = (
        startLine: anchor.lineNumber - 3,
        endLine: position.lineNumber + 3,
      );
      return;
    }
    if (position.lineNumber < bounds.startLine ||
        position.lineNumber > bounds.endLine) {
      _messageMouseBounds = null;
      messages.closeMessage();
    }
  }

  void _onFocusChanged() {
    if (_focus.hasFocus == _hadFocus) return;
    _hadFocus = _focus.hasFocus;
    if (!_hadFocus && mounted) {
      // 1:1: the editor hides suggest / signature help / inline completion /
      // rename / hover / context menu when it loses text focus.
      _pendingSequenceChord = null;
      // `MessageController` closes on `onDidBlurEditorText` (upstream allows a
      // click into the message via a mouse-over/focus exemption; this overlay
      // is informational and does not take focus, so blur always closes it).
      if (_controller.messageController.isVisible) {
        _controller.messageController.closeMessage();
      }
      // Upstream `WordHighlighter` stops occurrence highlighting on
      // `onDidBlurEditorWidget` and re-runs when text focus returns.
      _controller.stopWordHighlighting();
      // `SuggestDetailsOverlay` is an overlay widget inside the editor DOM
      // (`suggestWidgetDetails.ts:270-350`), so focusing the details pane
      // (`toggleDetailsFocus` -> `SuggestDetailsWidget.focus`,
      // `suggestWidget.ts:712-725`, `:260-262`) keeps *widget* focus and
      // `onDidBlurEditorWidget` (`suggestController.ts:282-287`) does not
      // cancel the suggest session; only `editorTextFocus` turns off, which is
      // what `suggestWidgetDetailsFocused` (`suggestWidget.ts:307-310`)
      // observes. Do not close the list when focus moved into the details.
      if (!_suggestDetailsFocus.hasFocus) {
        _hideSuggest();
      }
      _hideSignatureHelp();
      // `editor.inlineSuggest.keepOnBlur: true` keeps the ghost text.
      if (!_options.inlineSuggest.keepOnBlur) _hideInlineCompletion();
      // Rename owns its own text field and intentionally takes focus away
      // from the editor. Wait until the focus manager has resolved that move;
      // only close the widget if focus really left both the editor and rename
      // input (for example, the user clicked elsewhere).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_focus.hasFocus &&
            !_renameFocus.hasFocus &&
            _renameVisible) {
          _closeRenameInternal(restoreFocus: false);
        }
      });
      _hideHover();
      _closeContextMenu();
      _hideCodeLensPicker();
    } else if (_hadFocus && mounted) {
      unawaited(_controller.refreshWordHighlights());
      // 1:1: `findWidget.ts:235-243` (`onDidFocusEditorWidget`): while the find
      // widget is visible and the shared find clipboard is on, a focus return
      // reads `getGlobalBufferTerm()` into the search input when it differs.
      if (_findVisible && _options.find.globalFindClipboard) {
        final String globalBufferTerm = _readFindClipboard();
        if (globalBufferTerm.isNotEmpty &&
            globalBufferTerm != _findSearchController.text) {
          _findSearchController.value = TextEditingValue(
            text: globalBufferTerm,
            selection: TextSelection(
              baseOffset: 0,
              extentOffset: globalBufferTerm.length,
            ),
          );
          _applyFindOptions(selectFirst: false);
          _mirrorFindState();
        }
      }
    }
    // Upstream `LightBulbWidget.update`: the bulb hides while the editor has no
    // text focus and re-evaluates when focus returns.
    _scheduleLightbulb();
    widget.onFocusChanged?.call(_hadFocus);
    // Context-key driven overlays (the floating menu's default actions use
    // `editorTextFocus`) re-evaluate when focus enters or leaves the editor.
    if (mounted) setState(() {});
  }

  /// `suggestWidgetDetailsFocused` companion to `_onFocusChanged`: upstream
  /// tracks DOM focus inside the details pane
  /// (`dom.trackFocus(this._details.widget.domNode)`,
  /// `suggestWidget.ts:307-310`). Losing details focus back to the editor
  /// keeps the suggest list; losing it to anything else is
  /// `onDidBlurEditorWidget` (`suggestController.ts:282-287`), which cancels
  /// the suggest session and hides the widget.
  void _onSuggestDetailsFocusChanged() {
    if (!mounted) return;
    if (!_suggestDetailsFocus.hasFocus && !_focus.hasFocus) {
      _hideSuggest();
    }
    setState(() {});
  }

  void _handleGutterLineTap(int lineNumber, {bool extend = false}) {
    final int lineCount = _controller.model.getLineCount();
    final int line = lineNumber.clamp(1, lineCount);
    final Position start = Position(line, 1);
    final Position end = line < lineCount
        ? Position(line + 1, 1)
        : Position(line, _controller.model.getLineMaxColumn(line));
    if (extend) {
      final Selection primary = _controller.primarySelection;
      final Position anchor = primary.getStartPosition();
      _controller.setSelections(<Selection>[
        Selection(anchor.lineNumber, anchor.column, end.lineNumber, end.column),
      ]);
    } else {
      _controller.setSelections(<Selection>[
        Selection(start.lineNumber, start.column, end.lineNumber, end.column),
      ]);
    }
  }

  /// Upstream's `EditorZoom.onDidChangeZoomLevel` makes every editor recompute
  /// its font info, so `contrib/fontZoom` reaches all mounted editors.
  void _onEditorZoomChanged() {
    if (!mounted) return;
    _measureMetrics();
    setState(() {});
  }

  void _onGlobalThemeChanged() {
    if (widget.theme != null || !mounted) return;
    // The global theme's `semanticTokenColors` feed the semantic styling
    // rules, so the drivers are rebuilt with the new theme
    // (`onDidColorThemeChange` in `DocumentSemanticTokensFeature` /
    // `ViewportSemanticTokensContribution`).
    _syncSemanticRendering();
    _measureMetrics();
    setState(() {});
  }

  void _onGlobalKeybindingsChanged() {
    if (!mounted) return;
    _quickAccessKeyResolver = _buildQuickAccessKeyResolver();
    setState(() {});
  }

  void _onControllerAnnouncement(String message) {
    final ValueChanged<String>? handler = widget.onAnnounce;
    if (handler != null) {
      handler(message);
      return;
    }
    if (!mounted) return;
    // Upstream `aria.alert`; the view is the only place that knows the
    // current text direction.
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        Directionality.maybeOf(context) ?? TextDirection.ltr,
      ),
    );
  }

  void _onControllerChanged(MonacoEditorChange change) {
    if (!mounted) return;
    // A prompt resolved outside the built-in dialog (a host confirmation
    // service, the host callback, or the option switching to `auto`/`off`)
    // must not leave the dialog on screen.
    if (_unusualPrompt != null &&
        _controller.unusualLineTerminatorsPrompt == null) {
      _closeUnusualLineTerminatorsPrompt(restoreFocus: true);
    }
    if (change.model) {
      // `onDidChangeModel`: the projection and every model-bound overlay belong
      // to the previous document. The controller already reset the anchor,
      // cursor and sessions; the view rebuilds the ViewModel and re-schedules
      // model-derived features (CodeLens, links) below via the content flag.
      _pendingSequenceChord = null;
      // `SectionHeaderDetector.onDidChangeModel` (`sectionHeaders.ts:41-46`):
      // drop the previous model's decorations, rebuild the options, stop
      // pending work and schedule(0). The old headers belong to the old model,
      // so they are cleared immediately (upstream decorations live on the
      // model that was just detached).
      _minimapSectionHeaderCache = const <SectionHeader>[];
      _syncMinimapSectionHeaderSnapshot();
      _scheduleMinimapSectionHeaderDetection(Duration.zero);
      // `gotoError.ts` closes its session (= disposes `MarkerNavigationWidget`,
      // which clears `_positionMarkerId`) on `onDidChangeModel`; a tracked
      // range belongs to the previous model.
      _markerNavigationAnchorDeco?.clear();
      _markerNavigationAnchorDeco = null;
      _findController?.dispose();
      _findController = null;
      _controller.findController = null;
      _hideCodeLensPicker();
      _hideCodeActionPicker();
      _hideSymbolPicker();
      _hideLocationPicker();
      // `referencesController.ts` `toggleWidget` registers
      // `onDidChangeModel`/`onDidChangeModelLanguage` handlers that call
      // `closeWidget()`, so the peek never survives a document or language
      // switch.
      _closeReferencesPeek();
      _hideSignatureHelp();
      _hideSuggest();
      _hideHover();
      _closeContextMenu();
      // `contrib/unicodeHighlighter`: `onDidChangeModel` resets `_bannerClosed`
      // so the many-characters banner can show for the new document again.
      _unicodeBannerClosed = false;
      _lastSelections = _controller.selections;
      _lastPrimary = _controller.primarySelection;
      _suggestBaseValue = _controller.value;
      // `FoldingController.onModelChanged`: the computed fold model
      // belongs to the previous document, so drop it before the projection is
      // rebuilt (otherwise the old collapsed lines would hide new text).
      final bool computedFolding = _foldingFromComputed;
      if (computedFolding) {
        _lastComputedFoldingRanges = const <MonacoFoldingRange>[];
        _foldingRegions = const <FoldingRegion>[];
      }
      // `FoldingController.onModelChanged` rebuilds the folding model, which
      // also clears the once-per-model `foldingImportsByDefault` guard.
      _currentModelHasFoldedImports = false;
      _viewModel.dispose();
      _rebuildViewModel();
      _controller.attachMarkerService(_markerService);
      _attachCursorHistoryScroll();
      _clearCodeLenses();
      _scheduleCodeLenses();
      _scheduleDocumentLinks();
      if (computedFolding) {
        _scheduleFoldingRanges();
      }
    }
    if (change.model || change.language) {
      // `onDidChangeModel` / `onDidChangeModelLanguage`: the sticky model
      // belongs to the previous document, so `updateStickyModelProvider`
      // rebuilds the chain and `update()` re-queries it.
      _invalidateStickyModel();
      _scheduleStickyModelRefresh(immediate: true);
    } else if (change.content) {
      // `onDidChangeModelContent` (`contentHoverController.ts:111`) ->
      // `_cancelScheduler()`: a pending hover request is cancelled, so a
      // hover never opens for text that has since changed. The 300 ms delayer
      // inside `StickyModelProvider.update` still refreshes the sticky model.
      _hoverTimer?.cancel();
      _invalidateStickyModel();
      _scheduleStickyModelRefresh();
    }
    if (change.options &&
        _stickyModelProviderDefaultModel != _stickyScrollDefaultModel) {
      // `StickyLineCandidateProvider.readConfiguration`: a different
      // `defaultModel` selects a different candidate chain.
      _invalidateStickyModel();
      _scheduleStickyModelRefresh(immediate: true);
    }
    if (change.content && _colorPickerModel != null) {
      if (_colorPickerEditingModel) {
        // `editorUpdatedByColorPicker`: the hover picker's own live edit.
        _colorPickerEditingModel = false;
      } else {
        // Upstream hides the color picker hover when the model changes outside
        // the picker. Apply closes the picker before issuing its edit.
        _closeColorPicker(restoreFocus: false);
      }
    } else if (change.options &&
        _colorPickerModel != null &&
        !_options.colorDecorators) {
      _closeColorPicker(restoreFocus: false);
    }
    if (change.markers) {
      // `MarkerNavigationWidget.showAtMarker` reveals the marker. The view
      // already reveals caret changes; this covers the case where the cursor
      // was already inside the marker (selection unchanged) or the popup was
      // updated without moving the cursor.
      // `ZoneWidget.show` re-points `_positionMarkerId` at the anchor of the
      // popup that was just (re)shown; a closed popup clears it.
      _syncMarkerNavigationAnchor();
      final MarkerNavigationState? navigation = _controller.markerNavigation;
      if (navigation != null) {
        final int viewLine = _viewModel.modelToViewLine(
          _markerNavigationAnchorPosition(navigation).lineNumber,
          _markerNavigationAnchorPosition(navigation).column,
        );
        _revealViewLine(viewLine);
      }
    }
    if (change.options) {
      // `SectionHeaderDetector.onDidChangeConfiguration`
      // (`sectionHeaders.ts:65-80`): only an `editor.minimap` change (or any
      // configuration change while `this.options` was undefined) clears the
      // decorations, stops pending work and schedules(0). Other option
      // changes leave a pending 250 ms content run alone.
      final Map<String, Object?> minimapOptions = _minimapOptionsSnapshot();
      if (!mapEquals(_lastMinimapOptions, minimapOptions) ||
          !_minimapSectionHeaderHasOptions) {
        _lastMinimapOptions = minimapOptions;
        _minimapSectionHeaderHasOptions = _minimapSectionHeaderOptionsAvailable;
        // `updateDecorations([])` (for the getting-disabled case).
        _minimapSectionHeaderCache = const <SectionHeader>[];
        _scheduleMinimapSectionHeaderDetection(Duration.zero);
      }
      _measureMetrics();
      _syncBracketColorizer();
      _applyWrap();
      // `InlineEditorSuggest`: disabling `editor.inlineSuggest.enabled` drops
      // the visible ghost text; a fully disabled `editor.quickSuggestions`
      // cancels the pending quick suggest (`SuggestModel._doTriggerQuickSuggest`).
      if (!_options.inlineSuggest.enabled) _hideInlineCompletion();
      if (_options.quickSuggestions.isAllOff) _hideSuggest();
      // Upstream `ParameterHintsModel.onEditorConfigurationChange`: disabling
      // `editor.parameterHints.enabled` cancels the active/pending hints.
      if (!_options.parameterHints.enabled) _hideSignatureHelp();
      // `InlayHintsController`'s `onDidChangeConfiguration`:
      // `e.hasChanged(EditorOption.inlayHints)` re-runs the provide pass, so
      // `maximumLength` / `padding` / `fontSize` / `fontFamily` changes
      // re-decorate without waiting for a content change.
      if (_lastInlayHints != _options.inlayHints) {
        _lastInlayHints = _options.inlayHints;
        _scheduleInlayHints();
      }
      if (_lastCodeLensEnabled != _options.codeLens) {
        _lastCodeLensEnabled = _options.codeLens;
        _scheduleCodeLenses();
      }
      // `_updateLensStyle`: font/line-height changes resize the lens zone.
      if (_options.codeLens) _syncCodeLensZones();
      // Upstream `onDidChangeConfiguration`: `editor.folding` enables/disables
      // the folding model, `editor.foldingStrategy` re-selects the range
      // provider (`onFoldingStrategyChanged`), `editor.foldingMaximumRegions`
      // re-runs `onModelChanged` (here: re-truncates the cached computed
      // result), and `editor.showFoldingControls` only changes icon visibility
      // (the view rebuilds below).
      final bool foldingEnabledChanged =
          _lastFoldingEnabled != _options.folding;
      final bool foldingLimitChanged =
          _lastFoldingMaximumRegions != _options.foldingMaximumRegions;
      final bool foldingStrategyChanged =
          _lastFoldingStrategy != _options.foldingStrategy;
      _lastFoldingEnabled = _options.folding;
      _lastFoldingMaximumRegions = _options.foldingMaximumRegions;
      _lastFoldingStrategy = _options.foldingStrategy;
      if (foldingStrategyChanged) _selectFoldingSource();
      if (foldingEnabledChanged) {
        _viewModel.setCollapsedRegions(
          _options.folding
              ? _foldingRegions.where(
                  (FoldingRegion region) => region.isCollapsed,
                )
              : const <FoldingRegion>[],
        );
        // Upstream `onModelChanged` (re)builds the folding model on an
        // `editor.folding` change, resetting the imports-folded guard.
        _currentModelHasFoldedImports = false;
      }
      if (_foldingFromComputed && _options.folding) {
        if (foldingEnabledChanged || foldingStrategyChanged) {
          _scheduleFoldingRanges();
        } else if (foldingLimitChanged &&
            _lastComputedFoldingRanges.isNotEmpty) {
          // `editor.foldingMaximumRegions` changes re-run `onModelChanged`
          // upstream, which resets the guard before the fresh range set is
          // applied.
          _currentModelHasFoldedImports = false;
          _applyComputedFoldingRanges(_lastComputedFoldingRanges);
        }
      }
      // `ColorDetector`'s `onDidChangeConfiguration` handler: a change of
      // `editor.colorDecorators`, `editor.colorDecoratorsLimit` or
      // `editor.defaultColorDecorators` re-runs `updateColors` (and removes
      // every decoration when the feature was switched off).
      final bool colorDecoratorsChanged =
          _lastColorDecorators != _options.colorDecorators ||
          _lastColorDecoratorsLimit != _options.colorDecoratorsLimit ||
          _lastDefaultColorDecorators != _options.defaultColorDecorators;
      _lastColorDecorators = _options.colorDecorators;
      _lastColorDecoratorsLimit = _options.colorDecoratorsLimit;
      _lastDefaultColorDecorators = _options.defaultColorDecorators;
      if (colorDecoratorsChanged) _scheduleDocumentColors();
    }
    if (change.content && change.userInitiated) {
      widget.onChanged?.call(_controller.value);
    }
    if (change.selection || change.content) {
      final List<Selection> selections = _controller.selections;
      final Selection primary = _controller.primarySelection;
      final bool primaryChanged =
          _lastPrimary == null || !primary.equalsSelection(_lastPrimary!);
      final bool selectionsChanged = !Selection.selectionsArrEqual(
        _lastSelections,
        selections,
      );
      _lastSelections = selections;
      _lastPrimary = primary;
      if (primaryChanged) widget.onSelectionChanged?.call(primary);
      if (selectionsChanged) widget.onSelectionsChanged?.call(selections);
      if (change.selection &&
          !change.content &&
          _findVisible &&
          _findInSelection) {
        _syncFindScopeFromSelections();
      }
    }
    if (change.content) {
      final String previous = _suggestBaseValue;
      final String current = _controller.value;
      _suggestBaseValue = current;
      if (!_suppressSuggest) {
        final String inserted = _insertedText(previous, current);
        bool accepted = false;
        if (_suggestVisible &&
            _suggestList != null &&
            !_acceptingSuggest &&
            change.userInitiated) {
          accepted = _maybeAcceptOnCommitCharacter(inserted);
        }
        if (!accepted) {
          _scheduleSuggest(
            inserted: inserted,
            userInitiated: change.userInitiated,
          );
        }
        if (change.userInitiated) _scheduleSignatureHelp(inserted: inserted);
      }
    } else if (change.selection && !change.content) {
      _hideSuggest();
      // Upstream `ParameterHintsModel.onCursorChange`: keyboard cursor moves
      // (`e.source !== 'mouse'`) re-request with `ContentChange` while hints
      // are triggered; a mouse cursor change (`e.source === 'mouse'`) cancels
      // the widget instead. The controller marks command/keyboard selection
      // changes `userInitiated`; pointer selections go through
      // `setSelections`, which emits without that flag.
      if (change.userInitiated) {
        _scheduleSignatureHelpOnCursorChange();
      } else {
        _hideSignatureHelp();
      }
    }
    if (change.content && !_suppressInline) {
      if (!_consumeInlineGhostOnTyping()) {
        _hideInlineCompletion();
        _scheduleInlineCompletion();
      }
    } else if (change.selection && !change.content) {
      _hideInlineCompletion();
    }
    if (change.content) {
      _scheduleDocumentLinks();
      _scheduleInlayHints();
      _scheduleDocumentColors();
      _scheduleCodeLenses();
      _scheduleSemanticTokens();
      // `onDidChangeModelContent` -> `triggerFoldingModelChanged`.
      if (_foldingFromComputed) _scheduleFoldingRanges();
      // `SectionHeaderDetector.onDidChangeModelContent` (`sectionHeaders.ts:82-84`):
      // `schedule()` uses the scheduler's 250 ms timeout and cancels a pending
      // run. A model switch also emits `content` in this port but handled by
      // `onDidChangeModel` above, which schedules(0) instead.
      if (!change.model) {
        _scheduleMinimapSectionHeaderDetection(
          const Duration(milliseconds: 250),
        );
      }
    } else if (change.language || change.options) {
      // Upstream `LinkDetector` re-computes on model-language and
      // configuration (`editor.links`) changes, and clears decorations when
      // the feature is disabled.
      _scheduleDocumentLinks();
    }
    if (change.language) {
      // `SectionHeaderDetector.onDidChangeModelLanguage`
      // (`sectionHeaders.ts:48-53`): rebuild the options, stop pending work
      // and schedule(0). The previous headers stay visible until that run.
      _syncMinimapSectionHeaderSnapshot();
      _scheduleMinimapSectionHeaderDetection(Duration.zero);
      // Upstream `onDidChangeModelLanguage` -> `_onModelChange`, which
      // re-queries the providers selected for the new language id.
      // `referencesController.ts` also closes the references peek on a
      // language change (`onDidChangeModelLanguage -> closeWidget`).
      _closeReferencesPeek();
      _clearCodeLenses();
      _scheduleCodeLenses();
      // `onDidChangeModelLanguage` re-selects the document and range token
      // providers for the new language (`bindRangeProvidersChangeListeners` +
      // `_cancelAll()` + `scheduleTokenizeViewport()` upstream).
      _syncSemanticRendering();
      // `onDidChangeModelLanguageConfiguration` -> `onFoldingStrategyChanged`.
      if (_foldingFromComputed) _scheduleFoldingRanges();
    }
    if (change.content || change.language || change.options) {
      _scheduleUnicodeHighlights();
    }
    // `CodeActionOracle`: cursor moves, content/language changes and option
    // changes re-evaluate the lightbulb after a 250 ms debounce.
    if (change.content ||
        change.selection ||
        change.language ||
        change.options ||
        change.model) {
      _scheduleLightbulb();
    }
    if (change.content ||
        change.options ||
        change.language ||
        change.selection ||
        change.decorations ||
        change.markers ||
        change.inspectTokens) {
      setState(() {});
    }
  }

  // -------------------------------------------------------------------------
  // Unicode highlighter (`contrib/unicodeHighlighter`)
  // -------------------------------------------------------------------------

  /// Builds the widget-owned highlighter from the `unicodeHighlight` editor
  /// option merged with the upstream per-language defaults.
  ///
  /// The `_os` / `_vscode` locale placeholders come from
  /// [SemiCodeEditor.unicodeHighlightLocale] (upstream reads them from
  /// `Intl` / `navigator.language` inside the contribution; see
  /// [MonacoUnicodeLocaleDetection.platformLocale]). Without an injected
  /// detection the highlighter keeps the documented fallbacks: `_os` dropped
  /// and `_vscode` = `'en'`.
  UnicodeHighlighter _buildOwnedUnicodeHighlighter() {
    final MonacoUnicodeLocaleDetection? detection =
        widget.unicodeHighlightLocale;
    return UnicodeHighlighter(
      options: UnicodeHighlightOptions.fromOptionValue(
        _options.optionValue('unicodeHighlight'),
        languageId: _controller.languageId,
      ),
      osLocale: detection?.osLocale,
      vscodeLocale: detection?.vscodeLocale,
    );
  }

  UnicodeHighlighter? _effectiveUnicodeHighlighter() {
    final UnicodeHighlighter? host = widget.unicodeHighlighter;
    if (host != null) return host;
    return _ownedUnicodeHighlighter;
  }

  /// The options the current scan must use.
  ///
  /// Upstream's contribution resolves `unicodeHighlight` once
  /// (`_updateHighlighter`) but *reads* `includeComments` / `includeStrings`
  /// on every decoration update (`Decorations.getDecorationFromOptions`), so
  /// disabling highlighting in comments/strings takes effect without
  /// rebuilding the highlighter. This view mirrors that: the base is the
  /// service's resolved options, with the unicode-command overrides on top.
  ResolvedUnicodeHighlightOptions _effectiveUnicodeOptions() {
    final UnicodeHighlighter? host = widget.unicodeHighlighter;
    if (host != null) {
      // A host-supplied service owns its options; only the widget's own
      // unicode-command overrides are layered on top. `resolveUncached` keeps a
      // configuration/locale change from being masked by the service's cache
      // when the hover render runs before the next rescan.
      return host.resolveUncached().applyOverrides(_unicodeRuntimeOverrides);
    }
    final UnicodeHighlighter owned =
        _ownedUnicodeHighlighter ?? _buildOwnedUnicodeHighlighter();
    return owned.resolveUncached().applyOverrides(_unicodeRuntimeOverrides);
  }

  /// Rebuilds the owned highlighter (option/language changes), mirrors
  /// `UnicodeHighlighter._updateState(null)` / `_updateHighlighter` and
  /// schedules the upstream `DocumentUnicodeHighlighter` 250ms debounce.
  void _scheduleUnicodeHighlights() {
    _unicodeTimer?.cancel();
    _unicodeTimer = null;
    final UnicodeHighlighter? host = widget.unicodeHighlighter;
    if (host != null) {
      _ownedUnicodeHighlighter = null;
    } else {
      _ownedUnicodeHighlighter = _buildOwnedUnicodeHighlighter();
    }
    // `_updateHighlighter` first clears the state (`_updateState(null)`), which
    // hides the banner, but keeps `_bannerClosed` as it is (only a model change
    // resets it).
    if ((_unicodeHighlights.isNotEmpty ||
            _unicodeResult.hasMore ||
            _unicodeBanner != null) &&
        mounted) {
      setState(() {
        _unicodeHighlights = const <UnicodeHighlight>[];
        _unicodeResult = UnicodeHighlightsResult.empty;
        _unicodeBanner = null;
      });
    }
    // Disabling the feature stops the contribution (`every(option === false)`);
    // the widget-owned runtime overrides can re-enable it, so check the
    // effective options rather than the service's own.
    if (!_effectiveUnicodeOptions().isEnabled) return;
    _unicodeTimer = Timer(const Duration(milliseconds: 250), () {
      _refreshUnicodeHighlights();
    });
  }

  /// Upstream `DocumentUnicodeHighlighter._update`, adapted to a UI-isolate
  /// scan: the same `mightContainNonBasicASCII` pre-check, the same
  /// version-guarded async answer, but the scan itself is chunked and
  /// cancellable ([UnicodeHighlightScanner.runAsync]) so a large document never
  /// blocks the frame and a superseded scan stops at its next chunk.
  Future<void> _refreshUnicodeHighlights() async {
    if (!mounted) return;
    final UnicodeHighlighter? highlighter = _effectiveUnicodeHighlighter();
    if (highlighter == null) return;
    final ResolvedUnicodeHighlightOptions resolved = _effectiveUnicodeOptions();
    if (!resolved.isEnabled) return;
    final int request = ++_unicodeRequest;
    _unicodeCancel?.cancel();
    final UnicodeHighlightCancellationToken cancel =
        UnicodeHighlightCancellationToken();
    _unicodeCancel = cancel;
    final int version = _controller.model.getVersionId();
    final String languageId = _controller.languageId;
    final Document document = _controller.model;
    // Upstream's decoration layer hides ranges in comments/strings through
    // token metadata; the core applies the same rule through a context
    // provider. Only tokenize when one of the two filters is active.
    TokenizedUnicodeHighlightContext? context;
    if (!resolved.includeComments || !resolved.includeStrings) {
      final TokenizedDocument? tokenized = _monaco.tokenizers.tokenize(
        _controller.value,
        languageId: languageId,
      );
      if (tokenized != null) {
        context = TokenizedUnicodeHighlightContext.fromDocument(tokenized);
      }
    }
    final UnicodeHighlightsResult result = await UnicodeHighlightScanner(
      DocumentUnicodeCharacterSearcherTarget(document),
      resolved,
      contextProvider: context?.contextAt,
      offsetAt: document.getOffsetAt,
    ).runAsync(cancel: cancel);
    if (!mounted || request != _unicodeRequest || cancel.isCancelled) return;
    if (version != _controller.model.getVersionId()) return;
    if (languageId != _controller.languageId) return;
    // Upstream hides every decoration when a 1001st highlight is found and
    // shows the "many characters" banner instead (`_updateState`).
    final UnicodeHighlighterBanner? banner = UnicodeHighlighterBanner.forResult(
      result,
    );
    final List<UnicodeHighlight> next = result.hasMore
        ? const <UnicodeHighlight>[]
        : result.highlights;
    setState(() {
      _unicodeHighlights = next;
      _unicodeResult = result;
      // `_updateState`: a dismissed banner stays closed (`_bannerClosed`)
      // until the model changes.
      _unicodeBanner = (banner != null && !_unicodeBannerClosed)
          ? banner
          : null;
    });
  }

  // -------------------------------------------------------------------------
  // Unicode highlighter commands (`contrib/unicodeHighlighter`)
  // -------------------------------------------------------------------------

  /// Runs one of [MonacoUnicodeHighlightCommands.allIds].
  ///
  /// Upstream's disable actions call
  /// `configurationService.updateValue(unicodeHighlightConfigKeys[KEY], false,
  /// ConfigurationTarget.USER)` and the contribution's
  /// `onDidChangeConfiguration` re-creates the highlighter. The port records the
  /// user-level value in [_unicodeRuntimeOverrides] and reschedules, which is
  /// the same observable effect (the missing configuration service is a
  /// documented gap).
  bool _runUnicodeHighlightCommand(String id, Object? argument) {
    switch (id) {
      case MonacoUnicodeHighlightCommands
          .disableHighlightingOfAmbiguousCharacters:
        return _disableUnicodeHighlightProperty('ambiguousCharacters');
      case MonacoUnicodeHighlightCommands
          .disableHighlightingOfInvisibleCharacters:
        return _disableUnicodeHighlightProperty('invisibleCharacters');
      case MonacoUnicodeHighlightCommands
          .disableHighlightingOfNonBasicAsciiCharacters:
        return _disableUnicodeHighlightProperty('nonBasicASCII');
      case MonacoUnicodeHighlightCommands.showExcludeOptions:
        // `ShowExcludeOptions.run(accessor, args)`: `const { codePoint,
        // reason, inString, inComment } = args` — a pick without the hover
        // argument would throw upstream (the command is `f1: false` and only
        // reachable through the hover's `command:` URI). The port keeps a
        // malformed/unexpected argument from crashing the command path and
        // tolerates a missing one (an empty pick), but reports `false` only
        // for arguments of a wrong shape.
        if (argument != null && argument is! UnicodeShowExcludeOptionsArgs) {
          return false;
        }
        _showUnicodeExcludeOptions(
          argument is UnicodeShowExcludeOptionsArgs
              ? argument
              : const UnicodeShowExcludeOptionsArgs(
                  codePoint: 0x20,
                  reason: UnicodeInvisibleReason(),
                  inComment: false,
                  inString: false,
                ),
        );
        return true;
      default:
        return false;
    }
  }

  /// `configurationService.updateValue(key, false, ConfigurationTarget.USER)`
  /// for one `editor.unicodeHighlight` boolean option.
  bool _disableUnicodeHighlightProperty(String property) {
    _unicodeRuntimeOverrides[property] = false;
    _scheduleUnicodeHighlights();
    return true;
  }

  /// `ShowExcludeOptions.run`: builds the rows ([unicodeShowExcludeOptions])
  /// and runs the pick through the editor's command quick access
  /// (`IQuickInputService.pick(options, { title:
  /// configureUnicodeHighlightOptionsStr })`).
  ///
  /// The port's picker is the `>` quick-access overlay, so the rows are exposed
  /// as command entries whose ids are
  /// `editor.action.unicodeHighlight.showExcludeOptions.apply.<index>` for the
  /// duration of the pick; selecting one applies it through the row's [id].
  void _showUnicodeExcludeOptions(UnicodeShowExcludeOptionsArgs args) {
    final List<UnicodeExcludeOption> options = unicodeShowExcludeOptions(args);
    final List<MonacoCommandMetadata> rows = <MonacoCommandMetadata>[];
    for (int i = 0; i < options.length; i++) {
      final UnicodeExcludeOption option = options[i];
      final String id =
          '${MonacoUnicodeHighlightCommands.showExcludeOptions}.apply.$i';
      _pendingUnicodeExcludeOptions[id] = option;
      _controller.registerCommand(id, (Object? argument) {
        _applyUnicodeExcludeOption(option);
        _closeQuickAccess();
        _clearUnicodeExcludeOptions();
      }, allowReadOnly: true);
      rows.add(
        MonacoCommandMetadata(
          id: id,
          title: option.label,
          category: configureUnicodeHighlightOptionsStr,
        ),
      );
    }
    _quickAccessEntriesOverride = rows;
    _openQuickCommand();
  }

  void _clearUnicodeExcludeOptions() {
    for (final String id in _pendingUnicodeExcludeOptions.keys) {
      _controller.unregisterCommand(id);
    }
    _pendingUnicodeExcludeOptions.clear();
    _quickAccessEntriesOverride = null;
  }

  /// Runs one show-exclude-options row (`result.run()` upstream).
  void _applyUnicodeExcludeOption(UnicodeExcludeOption option) {
    switch (option.id) {
      case UnicodeExcludeOption.excludeCharacter:
        _unicodeRuntimeOverrides['allowedCharacters'] = <String, bool>{
          ..._unicodeStringKeyMap('allowedCharacters'),
          option.argument!: true,
        };
      case UnicodeExcludeOption.excludeLocale:
        _unicodeRuntimeOverrides['allowedLocales'] = <String, bool>{
          ..._unicodeStringKeyMap('allowedLocales'),
          option.argument!: true,
        };
      case UnicodeExcludeOption.disableInComments:
        _unicodeRuntimeOverrides['includeComments'] = false;
      case UnicodeExcludeOption.disableInStrings:
        _unicodeRuntimeOverrides['includeStrings'] = false;
      case UnicodeExcludeOption.disableAmbiguousCharacters:
        _unicodeRuntimeOverrides['ambiguousCharacters'] = false;
      case UnicodeExcludeOption.disableInvisibleCharacters:
        _unicodeRuntimeOverrides['invisibleCharacters'] = false;
      case UnicodeExcludeOption.disableNonBasicAsciiCharacters:
        _unicodeRuntimeOverrides['nonBasicASCII'] = false;
      default:
        return;
    }
    _scheduleUnicodeHighlights();
  }

  /// The user-level map an exclude row extends (`configurationService
  /// .inspect(key).user?.value` upstream; empty when nothing was written yet).
  Map<String, bool> _unicodeStringKeyMap(String key) {
    final Object? existing = _unicodeRuntimeOverrides[key];
    if (existing is Map) {
      return <String, bool>{
        for (final MapEntry<Object?, Object?> entry in existing.entries)
          if (entry.key is String) entry.key! as String: true,
      };
    }
    return <String, bool>{};
  }

  /// The many-characters banner (`UnicodeHighlighter._updateState` +
  /// `BannerController`): 26px tall (`BANNER_ELEMENT_HEIGHT`) with the
  /// `.editor-banner` colours, an icon, the message, the action link and a
  /// close button.
  Widget _buildUnicodeHighlighterBanner() {
    final TextStyle textStyle = TextStyle(
      color: _theme.color(
        'banner.foreground',
        fallback: _theme.colors.foreground,
      ),
      fontSize: 12,
    );
    final Color? linkColor = _theme.colorOrNull('textLink.foreground');
    return SizedBox(
      height: 26,
      child: ColoredBox(
        key: const ValueKey<String>('unicode-highlight-banner'),
        color:
            _theme.colorOrNull('banner.background') ?? _theme.colors.background,
        child: Row(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(left: 10, right: 6),
              child: Icon(
                Icons.warning_amber_outlined,
                size: 16,
                color:
                    _theme.colorOrNull('banner.iconForeground') ??
                    _unicodeHighlightBorderColor(
                      UnicodeHighlightSeverity.warning,
                    ),
              ),
            ),
            Expanded(
              child: Text(
                _unicodeBanner!.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textStyle,
              ),
            ),
            // `message-actions-container a`: a text link that runs the
            // banner's `command:` target (`data.command.desc.id`). A plain
            // `GestureDetector`: the editor must not depend on a Material
            // ancestor.
            GestureDetector(
              key: const ValueKey<String>('unicode-highlight-banner-action'),
              behavior: HitTestBehavior.opaque,
              onTap: () =>
                  _runUnicodeHighlightCommand(_unicodeBanner!.actionId, null),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  _unicodeBanner!.actionLabel,
                  style: TextStyle(
                    fontSize: 12,
                    decoration: TextDecoration.underline,
                    color: linkColor ?? textStyle.color,
                  ),
                ),
              ),
            ),
            // `action-container` close button (`widgetClose`).
            GestureDetector(
              key: const ValueKey<String>('unicode-highlight-banner-close'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                // `BannerController.show` wraps `onClose` into `hide()` then
                // the item's `onClose`, which sets `_bannerClosed`; only an
                // `onDidChangeModel` resets it.
                setState(() {
                  _unicodeBanner = null;
                  _unicodeBannerClosed = true;
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Icon(Icons.close, size: 16, color: textStyle.color),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Border color for a unicode highlight: the theme's
  /// `editorUnicodeHighlight.border` (upstream CSS), falling back to a
  /// severity-specific editor color (`editorWarning.foreground` default) for
  /// themes that do not carry the unicode key.
  Color _unicodeHighlightBorderColor(UnicodeHighlightSeverity severity) {
    final int? themed = _theme.themeColors['editorUnicodeHighlight.border'];
    if (themed != null) return Color(themed);
    final int fallback = switch (severity) {
      UnicodeHighlightSeverity.error =>
        _theme.themeColors['editorError.foreground'] ?? 0xFFF48771,
      UnicodeHighlightSeverity.warning =>
        _theme.themeColors['editorWarning.foreground'] ?? 0xFFCCA700,
      UnicodeHighlightSeverity.info =>
        _theme.themeColors['editorInfo.foreground'] ?? 0xFF75BEFF,
      UnicodeHighlightSeverity.hint =>
        _theme.themeColors['editorInfo.foreground'] ?? 0xFF75BEFF,
    };
    return Color(fallback);
  }

  /// Background color for a unicode highlight: `editorUnicodeHighlight.background`
  /// when themed; upstream's default is null (transparent). The severity
  /// fallback is a Dart extension for themes without the unicode key.
  Color _unicodeHighlightBackgroundColor(UnicodeHighlightSeverity severity) {
    final int? themed = _theme.themeColors['editorUnicodeHighlight.background'];
    if (themed != null) return Color(themed);
    final int? fallback = switch (severity) {
      UnicodeHighlightSeverity.error =>
        _theme.themeColors['editorError.background'],
      UnicodeHighlightSeverity.warning =>
        _theme.themeColors['editorWarning.background'],
      UnicodeHighlightSeverity.info || UnicodeHighlightSeverity.hint =>
        _theme.themeColors['editorInfo.background'],
    };
    return Color(fallback ?? 0x00000000);
  }

  // -------------------------------------------------------------------------
  // Unusual line terminators (`contrib/unusualLineTerminators`)
  // -------------------------------------------------------------------------

  UnusualLineTerminatorsConfirmationService? _widgetUnusualService() {
    final UnusualLineTerminatorsConfirmationService? explicit =
        widget.unusualLineTerminatorsConfirmationService;
    if (explicit != null) return explicit;
    final UnusualLineTerminatorsConfirmCallback? callback =
        widget.onUnusualLineTerminatorsConfirm;
    if (callback != null) {
      return CallbackUnusualLineTerminatorsConfirmationService(callback);
    }
    return null;
  }

  /// Wires the host's confirmation service/callback and the prompt callback
  /// into the controller. The widget owns prompt presentation; a host service
  /// or callback takes precedence over the built-in dialog.
  void _syncUnusualLineTerminatorsHost() {
    final UnusualLineTerminatorsConfirmationService? service =
        _widgetUnusualService();
    if (service != null) {
      if (!identical(
        _controller.unusualLineTerminatorsConfirmationService,
        service,
      )) {
        _controller.attachUnusualLineTerminatorsConfirmationService(service);
      }
      _attachedUnusualService = service;
    } else if (_attachedUnusualService != null) {
      if (identical(
        _controller.unusualLineTerminatorsConfirmationService,
        _attachedUnusualService,
      )) {
        _controller.attachUnusualLineTerminatorsConfirmationService(null);
      }
      _attachedUnusualService = null;
    }
    if (!_unusualPromptCallbackOverridden) {
      // Remember a callback the host configured directly on the controller so
      // it keeps receiving prompts instead of losing them to the built-in UI.
      final void Function(UnusualLineTerminatorsPrompt prompt)? current =
          _controller.onUnusualLineTerminatorsPrompt;
      if (current != _handleUnusualLineTerminatorsPrompt) {
        _controllerUnusualPromptCallback = current;
      }
      _unusualPromptCallbackOverridden = true;
    }
    _controller.onUnusualLineTerminatorsPrompt =
        _handleUnusualLineTerminatorsPrompt;
  }

  void _detachUnusualLineTerminatorsHost() {
    try {
      if (_attachedUnusualService != null &&
          identical(
            _controller.unusualLineTerminatorsConfirmationService,
            _attachedUnusualService,
          )) {
        _controller.attachUnusualLineTerminatorsConfirmationService(null);
      }
      if (_controller.onUnusualLineTerminatorsPrompt ==
          _handleUnusualLineTerminatorsPrompt) {
        _controller.onUnusualLineTerminatorsPrompt =
            _controllerUnusualPromptCallback;
      }
    } on StateError {
      // A host-owned controller may already be disposed; nothing to detach.
    }
    _attachedUnusualService = null;
    _controllerUnusualPromptCallback = null;
    _unusualPromptCallbackOverridden = false;
  }

  void _handleUnusualLineTerminatorsPrompt(
    UnusualLineTerminatorsPrompt prompt,
  ) {
    if (!mounted) return;
    final void Function(UnusualLineTerminatorsPrompt prompt)? host =
        widget.onUnusualLineTerminatorsPrompt ??
        _controllerUnusualPromptCallback;
    if (host != null) {
      // The host owns the prompt UI; it resolves the pending prompt through
      // `confirmUnusualLineTerminators()` / `ignoreUnusualLineTerminators()`.
      host(prompt);
      return;
    }
    _showUnusualLineTerminatorsPrompt(prompt);
  }

  /// Picks up a prompt that was already pending when the widget mounted (or
  /// when an external controller was swapped in).
  void _syncUnusualLineTerminatorsPromptFromController() {
    final UnusualLineTerminatorsPrompt? prompt =
        _controller.unusualLineTerminatorsPrompt;
    if (prompt == null || _unusualPrompt == prompt) return;
    // An external controller may have raised the prompt before the widget
    // attached its host service/callback. Resolve it through that service
    // instead of showing the built-in dialog.
    final UnusualLineTerminatorsConfirmationService? service =
        _widgetUnusualService();
    if (service != null) {
      if (_resolvingPendingUnusualPrompt) return;
      _resolvingPendingUnusualPrompt = true;
      unawaited(_resolvePendingUnusualPrompt(prompt, service));
      return;
    }
    if (widget.onUnusualLineTerminatorsPrompt != null) {
      widget.onUnusualLineTerminatorsPrompt!(prompt);
      return;
    }
    // A controller-level callback was already notified when the detector
    // raised the prompt; keep the host in charge instead of showing the dialog.
    if (_controllerUnusualPromptCallback != null) return;
    _handleUnusualLineTerminatorsPrompt(prompt);
  }

  Future<void> _resolvePendingUnusualPrompt(
    UnusualLineTerminatorsPrompt prompt,
    UnusualLineTerminatorsConfirmationService service,
  ) async {
    bool confirmed;
    try {
      confirmed = await service.confirm(prompt);
    } catch (_) {
      _resolvingPendingUnusualPrompt = false;
      if (mounted && _controller.unusualLineTerminatorsPrompt == prompt) {
        _showUnusualLineTerminatorsPrompt(prompt);
      }
      return;
    }
    _resolvingPendingUnusualPrompt = false;
    if (!mounted) return;
    if (_controller.unusualLineTerminatorsPrompt != prompt) return;
    await _controller.resolveUnusualLineTerminatorsPrompt(confirmed: confirmed);
  }

  void _showUnusualLineTerminatorsPrompt(UnusualLineTerminatorsPrompt prompt) {
    if (!mounted) return;
    _unusualPromptReturnFocus = _focus.hasFocus;
    setState(() {
      _unusualPrompt = prompt;
      _unusualPromptBusy = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _unusualPrompt != prompt) return;
      _unusualDialogFocus.requestFocus();
      // ARIA: announce the dialog title/message like a native modal dialog.
      _announce('${prompt.title}. ${prompt.message}');
    });
  }

  Future<void> _confirmUnusualLineTerminators() async {
    if (_unusualPromptBusy || _unusualPrompt == null) return;
    setState(() => _unusualPromptBusy = true);
    await _controller.confirmUnusualLineTerminators();
    if (!mounted) return;
    _closeUnusualLineTerminatorsPrompt(restoreFocus: true);
  }

  void _ignoreUnusualLineTerminators() {
    if (_unusualPromptBusy || _unusualPrompt == null) return;
    _controller.ignoreUnusualLineTerminators();
    _closeUnusualLineTerminatorsPrompt(restoreFocus: true);
  }

  void _closeUnusualLineTerminatorsPrompt({required bool restoreFocus}) {
    if (_unusualPrompt == null) return;
    final bool shouldRestore =
        restoreFocus &&
        (_unusualPromptReturnFocus || _unusualDialogFocus.hasFocus);
    setState(() {
      _unusualPrompt = null;
      _unusualPromptBusy = false;
    });
    if (shouldRestore) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  // -------------------------------------------------------------------------
  // Tab focus mode (`contrib/toggleTabFocusMode`)
  // -------------------------------------------------------------------------

  /// Moves Flutter focus for Tab/Shift+Tab; see [MonacoEditorView.onMoveFocus].
  bool _moveFocus({required bool forward}) {
    final MonacoTabFocusMover? override = widget.onMoveFocus;
    if (override != null) return override(forward: forward);
    final FocusTraversalPolicy? policy = FocusTraversalGroup.maybeOfNode(
      _focus,
    );
    if (policy == null) return false;
    return forward ? policy.next(_focus) : policy.previous(_focus);
  }

  /// ARIA announcement for commands whose upstream action calls `alert()`
  /// (`toggleTabFocusMode`), forwarded to `SemanticsService`.
  void _announceCommand(String commandId) {
    if (commandId != 'editor.action.toggleTabFocusMode') return;
    _announce(
      MonacoTabFocus.announcementFor(MonacoTabFocus.instance.tabFocusMode),
    );
  }

  void _announce(String message) {
    if (message.isEmpty || !mounted) return;
    // `aria.status` is the editor's live region: the controller's announcement
    // listeners observe it even when the host has no `View` (`_announceCommand`
    // forwards `alert()` texts the same way).
    _controller.announceStatus(message);
    final FlutterView? view = View.maybeOf(context);
    if (view == null) return;
    final TextDirection direction =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    unawaited(SemanticsService.sendAnnouncement(view, message, direction));
  }

  List<EditorDecoration> _decorations() {
    final List<EditorDecoration> decorations = <EditorDecoration>[
      ...widget.decorations,
      for (final EditorDecorationCollection collection
          in widget.decorationCollections)
        ...collection.decorations,
    ];
    // `contrib/folding` `FoldingDecorationProvider`: `editor.foldingHighlight`
    // decides whether a *collapsed* range carries the `folded-background`
    // decoration (`className: 'folded-background'`, `minimap: foldBackground`).
    // The provider only picks the highlighted variants for collapsed ranges
    // (`getDecorationOption(isCollapsed, …)`); expanded ranges never get one.
    // The decoration covers the whole fold range, but a collapsed range hides
    // every line after its head, so only the head line's full-width strip is
    // visible. `editor.folding` off means there is no folding model at all.
    if (_options.folding && _options.foldingHighlight) {
      // `editor.foldBackground` is registered as
      // `transparent(editorSelectionBackground, 0.3)` for light/dark and `null`
      // for the high-contrast themes, so a theme without the key paints nothing.
      // Legacy hand-built palettes carry no color map; derive the same value
      // from their selection color instead (like the hover-highlight fallback).
      final Color? foldBackground =
          _theme.colorOrNull('editor.foldBackground') ??
          (_theme.themeColors.isEmpty
              ? _theme.colors.selection.withValues(alpha: 0.3)
              : null);
      if (foldBackground != null) {
        for (final FoldingRegion region in _viewModel.collapsedRegions) {
          decorations.add(
            EditorDecoration.line(
              range: Range(region.startLine, 1, region.endLine, 1),
              color: foldBackground,
            ),
          );
        }
      }
    }
    // 1:1: `RenderedContentHoverParts._createEditorDecorations`
    // (`contentHoverRendered.ts`): while the content hover is visible, every
    // hover-part range is covered by one `hoverHighlight` decoration whose
    // background is `editor.hoverHighlightBackground`. The inlay-hint hover
    // participant contributes its anchor range too (`Range.plusRange`).
    Range? hoverHighlight = _hover?.highlightRange;
    if (_inlayHoverVisible) {
      final Range? inlayAnchor = _inlayHoveredHit?.item.anchor.range;
      if (inlayAnchor != null) {
        hoverHighlight = hoverHighlight == null
            ? inlayAnchor
            : hoverHighlight.plus(inlayAnchor);
      }
    }
    // `editor.hoverHighlightBackground` is registered as `null` for the
    // high-contrast light theme, so a resolved theme color map that omits the
    // key means "no highlight"; legacy hand-built palettes have no color map
    // and fall back to the light default.
    final Map<String, int> hoverThemeColors = _theme.themeColors;
    final Color? hoverHighlightColor = hoverThemeColors.isEmpty
        ? const Color(0x26ADD6FF)
        : (hoverThemeColors['editor.hoverHighlightBackground'] == null
              ? null
              : Color(hoverThemeColors['editor.hoverHighlightBackground']!));
    if (hoverHighlight != null &&
        hoverHighlightColor != null &&
        !hoverHighlight.isEmptyRange()) {
      decorations.add(
        EditorDecoration.inline(
          range: hoverHighlight,
          color: hoverHighlightColor,
        ),
      );
    }
    // `contrib/anchorSelect`: the tracked `selection-anchor` decoration is
    // painted as the 2px bar, whether or not the anchor is the current cursor.
    final Position? selectionAnchor = _controller.selectionAnchor;
    if (selectionAnchor != null) {
      decorations.add(
        EditorDecoration.anchor(
          range: Range(
            selectionAnchor.lineNumber,
            selectionAnchor.column,
            selectionAnchor.lineNumber,
            selectionAnchor.column,
          ),
        ),
      );
    }
    // `contrib/inPlaceReplace`: the `valueSetReplacement` 2px outline shown
    // for 350 ms after a replacement. The controller owns the range and its
    // removal timer; the view only paints it with the theme's
    // `editorBracketMatch.border` colour (upstream's
    // `.valueSetReplacement { outline: solid 2px ... }`).
    final Range? replacementHighlight = _controller.inPlaceReplaceHighlight;
    if (replacementHighlight != null) {
      decorations.add(
        EditorDecoration.valueSetReplacement(
          range: replacementHighlight,
          color: _theme.color(
            'editorBracketMatch.border',
            fallback: const Color(0xFFB9B9B9),
          ),
        ),
      );
    }
    final TextRange? composing = _inputBridge?.composingRange;
    if (composing != null &&
        composing.isValid &&
        !composing.isCollapsed &&
        !(_inputBridge?.isDeferredComposition ?? false)) {
      final String text = _controller.value;
      final int length = text.length;
      final Position start = _controller.model.getPositionAt(
        composing.start.clamp(0, length),
      );
      final Position end = _controller.model.getPositionAt(
        composing.end.clamp(0, length),
      );
      decorations.add(
        EditorDecoration.inline(
          range: Range(
            start.lineNumber,
            start.column,
            end.lineNumber,
            end.column,
          ),
          color: _theme.colors.selection.withValues(alpha: 0.5),
        ),
      );
    }
    // `matchBrackets`: `near` (default `always` is resolved below) only
    // highlights when the cursor sits next to a bracket, while `always` also
    // highlights the enclosing pair (upstream `BracketMatchingController`).
    final ({Position open, Position close})? bracket =
        matchingBracketsForHighlight(
          _controller.model,
          _controller.primarySelection.getPosition(),
          _options.matchBrackets,
        );
    if (bracket != null) {
      final Color matchBackground = _theme.color(
        'editorBracketMatch.background',
        fallback: const Color(0x1A006400),
      );
      final Color matchBorder = _theme.color(
        'editorBracketMatch.border',
        fallback: const Color(0xFFB9B9B9),
      );
      for (final Position bracketPosition in <Position>[
        bracket.open,
        bracket.close,
      ]) {
        decorations.add(
          EditorDecoration.bracketMatch(
            range: Range(
              bracketPosition.lineNumber,
              bracketPosition.column,
              bracketPosition.lineNumber,
              bracketPosition.column + 1,
            ),
            color: matchBackground,
            borderColor: matchBorder,
          ),
        );
      }
    }
    for (final MarkerData marker in _markerService.markersFor(
      _controller.model,
    )) {
      decorations.add(
        EditorDecoration.underline(
          range: marker.range,
          color: _markerColor(marker.severity),
        ),
      );
    }
    if (_options.colorDecorators) {
      for (final MonacoColorInformation info in _documentColors) {
        decorations.add(
          EditorDecoration.underline(
            range: info.range,
            color: Color(info.color.argb),
          ),
        );
      }
    }
    for (int i = 0; i < _documentLinks.length && _options.links; i++) {
      final MonacoDocumentLink link = _documentLinks[i];
      final Color linkColor = _theme.color(
        'editorLink.activeForeground',
        fallback: const Color(0xFF4DA3FF),
      );
      decorations.add(
        EditorDecoration.underline(range: link.range, color: linkColor),
      );
      // `detected-link-active`: only while the trigger modifier is held
      // (upstream `LinkDetector._onEditorMouseMove` -> `isEnabled`); a plain
      // hover shows the hover message without highlighting the link.
      if (i == _hoveredLinkIndex && _linkHoverActive) {
        decorations.add(
          EditorDecoration.inline(
            range: link.range,
            color: linkColor.withValues(alpha: 0.14),
          ),
        );
      }
    }
    // `editorNavigationQuickAccess.addDecorations`: the active quick-pick item
    // highlights its whole range with `rangeHighlight` while the picker is
    // open. Here the active Go to Symbol entry is previewed.
    if (_symbolPickerVisible) {
      final List<({DocumentSymbol symbol, String? container})> visible =
          _visibleSymbols();
      if (visible.isNotEmpty) {
        final DocumentSymbol active =
            visible[_symbolIndex.clamp(0, visible.length - 1)].symbol;
        decorations.add(
          EditorDecoration.line(
            range: active.range,
            color: _theme.color(
              'editor.rangeHighlightBackground',
              fallback: const Color(0x33F2D8A1),
            ),
          ),
        );
      }
    }
    // `gotoLineQuickAccess.ts` `addDecorations`: while the goto-line picker is
    // open, the target line is highlighted with a whole-line `rangeHighlight`
    // decoration (and an overview-ruler mark upstream).
    if (_gotoLineVisible) {
      final GotoLineResult gotoResult = _parseGotoLineText(
        _gotoLineController.text,
      );
      final int? targetLine = gotoResult.lineNumber;
      if (targetLine != null &&
          targetLine >= 1 &&
          targetLine <= _controller.model.getLineCount()) {
        decorations.add(
          EditorDecoration.line(
            range: Range(
              targetLine,
              1,
              targetLine,
              _controller.model.getLineMaxColumn(targetLine),
            ),
            color: _theme.color(
              'editor.rangeHighlightBackground',
              fallback: const Color(0x33F2D8A1),
            ),
          ),
        );
      }
    }
    // `contrib/wordHighlighter`: occurrence highlights use the theme's
    // wordHighlight* colours, selected by `DocumentHighlightKind` the same way
    // upstream `getHighlightDecorationOptions` does.
    for (final DocumentHighlight highlight in _controller.wordHighlights) {
      final String backgroundKey;
      final String borderKey;
      final int fallbackBackground;
      switch (highlight.kind) {
        case DocumentHighlightKind.write:
          backgroundKey = 'editor.wordHighlightStrongBackground';
          borderKey = 'editor.wordHighlightStrongBorder';
          fallbackBackground = 0x400E639C;
          break;
        case DocumentHighlightKind.text:
          backgroundKey = 'editor.wordHighlightTextBackground';
          borderKey = 'editor.wordHighlightTextBorder';
          fallbackBackground = 0x40575757;
          break;
        case DocumentHighlightKind.read:
          backgroundKey = 'editor.wordHighlightBackground';
          borderKey = 'editor.wordHighlightBorder';
          fallbackBackground = 0x40575757;
          break;
      }
      final int? background =
          _theme.themeColors[backgroundKey] ??
          _theme.themeColors['editor.wordHighlightBackground'];
      final int? border =
          _theme.themeColors[borderKey] ??
          _theme.themeColors['editor.wordHighlightBorder'];
      if (background == null && border != null) {
        // High-contrast themes only define the border.
        decorations.add(
          EditorDecoration.bracketMatch(
            range: highlight.range,
            color: const Color(0x00000000),
            borderColor: Color(border),
          ),
        );
      } else if (background != null && border != null) {
        decorations.add(
          EditorDecoration.bracketMatch(
            range: highlight.range,
            color: Color(background),
            borderColor: Color(border),
          ),
        );
      } else {
        decorations.add(
          EditorDecoration.inline(
            range: highlight.range,
            color: Color(background ?? fallbackBackground),
          ),
        );
      }
    }
    // `contrib/linkedEditing`: every linked range is painted with the theme's
    // `editor.linkedEditingBackground` (upstream's `.linked-editing-decoration`
    // background). The default theme value is `#f00` at 0.3 alpha.
    final int? linkedEditingBackground =
        _theme.themeColors['editor.linkedEditingBackground'];
    final Color linkedEditingColor = Color(
      linkedEditingBackground ?? 0x4CFF0000,
    );
    for (final Range range in _controller.linkedEditingRanges) {
      decorations.add(
        EditorDecoration.linkedEditing(range: range, color: linkedEditingColor),
      );
    }
    // `contrib/unicodeHighlighter`: ranges come from the unicode highlighter
    // core (or a host-provided `UnicodeHighlighter`), with comment/string
    // filtering applied before they reach this list. Upstream paints them with
    // a 1px `editorUnicodeHighlight.border` and optional background.
    for (final UnicodeHighlight highlight in _unicodeHighlights) {
      decorations.add(
        EditorDecoration.unicodeHighlight(
          range: highlight.range,
          color: _unicodeHighlightBackgroundColor(highlight.severity),
          borderColor: _unicodeHighlightBorderColor(highlight.severity),
        ),
      );
    }
    final FindController? find = _findController;
    if (_findVisible && find != null && find.matches.isNotEmpty) {
      final int current = find.currentIndex;
      const int limit = 1000;
      for (int i = 0; i < find.matches.length && i < limit; i++) {
        final FindMatch match = find.matches[i];
        if (match.range.startLineNumber == match.range.endLineNumber &&
            match.range.startColumn == match.range.endColumn) {
          continue;
        }
        final bool isCurrent = i == current;
        final int? background =
            _theme.themeColors[isCurrent
                ? 'editor.findMatchBackground'
                : 'editor.findMatchHighlightBackground'];
        final int? border =
            _theme.themeColors[isCurrent
                ? 'editor.findMatchBorder'
                : 'editor.findMatchHighlightBorder'] ??
            _theme.themeColors['editor.findMatchBorder'];
        if (background == null && border != null) {
          // High-contrast themes only define the border (`editor.findMatchBorder`).
          decorations.add(
            EditorDecoration.bracketMatch(
              range: match.range,
              color: const Color(0x00000000),
              borderColor: Color(border),
            ),
          );
        } else if (background != null && border != null) {
          decorations.add(
            EditorDecoration.bracketMatch(
              range: match.range,
              color: Color(background),
              borderColor: Color(border),
            ),
          );
        } else {
          decorations.add(
            EditorDecoration.inline(
              range: match.range,
              color: Color(background ?? (isCurrent ? 0x99FFB74D : 0x55FFD54F)),
            ),
          );
        }
      }
    }
    // `contrib/inlineProgress`: the placeholder decoration shown while an
    // operation is visible. Positional only — the spinner itself is rendered
    // as an overlay at the same anchor.
    for (final InlineProgressManager manager
        in _inlineProgressManagersForView) {
      final InlineProgressOperation? operation = manager.current;
      if (operation == null || !operation.isVisible) continue;
      decorations.add(
        EditorDecoration.inlineProgress(
          range: operation.range,
          color: _theme.color(
            'progressBar.background',
            fallback: const Color(0xFF0E70C0),
          ),
        ),
      );
    }
    return decorations;
  }

  Color _markerColor(MarkerSeverity severity) {
    switch (severity) {
      case MarkerSeverity.error:
        return _theme.color(
          'editorError.foreground',
          fallback: const Color(0xFFE51400),
        );
      case MarkerSeverity.warning:
        return _theme.color(
          'editorWarning.foreground',
          fallback: const Color(0xFFBF8803),
        );
      case MarkerSeverity.info:
        return _theme.color(
          'editorInfo.foreground',
          fallback: const Color(0xFF1A85FF),
        );
      case MarkerSeverity.hint:
        return _theme.color(
          'editorHint.foreground',
          fallback: const Color(0xFF6A9955),
        );
    }
  }

  /// Overview-ruler marker colors (`editorOverviewRuler.*Foreground`), which
  /// are distinct from the inline diagnostic colors used by [_markerColor].
  Color _overviewMarkerColor(MarkerSeverity severity) {
    switch (severity) {
      case MarkerSeverity.error:
        return _theme.color(
          'editorOverviewRuler.errorForeground',
          fallback: const Color(0xB2FF1212),
        );
      case MarkerSeverity.warning:
        return _theme.color(
          'editorOverviewRuler.warningForeground',
          fallback: const Color(0xFFBF8803),
        );
      case MarkerSeverity.info:
        return _theme.color(
          'editorOverviewRuler.infoForeground',
          fallback: const Color(0xFF0063D3),
        );
      case MarkerSeverity.hint:
        return _theme.color(
          'editorOverviewRuler.infoForeground',
          fallback: const Color(0xFF0063D3),
        );
    }
  }

  List<EditorRulerMarker> _rulerMarkers() {
    final List<EditorRulerMarker> result = <EditorRulerMarker>[];
    final int lineCount = _controller.model.getLineCount();
    if (lineCount <= 0) return result;
    final ViewLayout layout = _viewLayout();
    final double contentHeight = layout.contentHeight;
    if (contentHeight <= 0) return result;
    double fractionForLine(int modelLine) {
      final int viewLine = _viewModel
          .modelToViewLine(modelLine, 1)
          .clamp(1, math.max(1, _viewModel.viewLineCount));
      return ((layout.lineTop(viewLine) + layout.lineHeightFor(viewLine) / 2) /
              contentHeight)
          .clamp(0.0, 1.0);
    }

    for (final MarkerData marker in _markerService.markersFor(
      _controller.model,
    )) {
      result.add(
        EditorRulerMarker(
          fraction: fractionForLine(marker.range.startLineNumber),
          color: _overviewMarkerColor(marker.severity),
        ),
      );
    }
    final FindController? find = _findController;
    if (_findVisible && find != null && find.matches.isNotEmpty) {
      final int current = find.currentIndex;
      for (int i = 0; i < find.matches.length && i < 1000; i++) {
        final int line = find.matches[i].range.startLineNumber;
        result.add(
          EditorRulerMarker(
            fraction: fractionForLine(line),
            color: i == current
                ? _theme.color(
                    'editorOverviewRuler.findMatchForeground',
                    fallback: const Color(0xCCFFB74D),
                  )
                : _theme.color(
                    'editorOverviewRuler.findMatchForeground',
                    fallback: const Color(0x88FFD54F),
                  ),
          ),
        );
      }
    }
    return result;
  }

  void _onFindChanged() {
    if (!mounted || !_findVisible) return;
    final FindMatch? match = _findController?.currentMatch;
    if (match != null) _revealMatch(match);
    setState(() {});
  }

  void _revealMatch(FindMatch match) {
    final int viewLine = _viewModel.modelToViewLine(
      match.range.startLineNumber,
      match.range.startColumn,
    );
    _revealViewLine(viewLine);
  }

  void _syncFindScopeFromSelections() {
    final List<Range> ranges = <Range>[
      for (final Selection selection in _controller.selections)
        if (!selection.getRange().isEmptyRange()) selection.getRange(),
    ];
    if (ranges.isEmpty) return;
    final FindMatch? current = _findController?.currentMatch;
    if (ranges.length == 1 &&
        current != null &&
        current.range == ranges.first) {
      return;
    }
    _findController?.setSearchScopes(ranges);
  }

  void _openFind({bool focusReplace = false, bool forceSelectionSeed = false}) {
    final bool wasVisible = _findVisible;
    String seed = '';
    final Selection selection = _controller.primarySelection;
    final List<Range> selectionRanges = <Range>[
      for (final Selection s in _controller.selections)
        if (!s.getRange().isEmptyRange()) s.getRange(),
    ];
    final int start = _controller.model.getOffsetAt(
      selection.startLineNumber,
      selection.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      selection.endLineNumber,
      selection.endColumn,
    );
    final MonacoSeedSearchStringFromSelection seedMode =
        _options.find.seedSearchStringFromSelection;
    if ((forceSelectionSeed ||
            seedMode != MonacoSeedSearchStringFromSelection.never) &&
        start != end &&
        (forceSelectionSeed ||
            seedMode == MonacoSeedSearchStringFromSelection.always ||
            _controller.selections.length == 1)) {
      final String selected = _controller.value.substring(start, end);
      if (!selected.contains('\n')) seed = selected;
    }
    if (seed.isEmpty &&
        !forceSelectionSeed &&
        seedMode == MonacoSeedSearchStringFromSelection.always &&
        start == end) {
      final Position caret = selection.getPosition();
      PositionRange? word = wordRangeAt(
        _controller.model,
        caret,
        wordSeparators: _options.wordSeparators,
      );
      if (word == null && caret.column > 1) {
        word = wordRangeAt(
          _controller.model,
          Position(caret.lineNumber, caret.column - 1),
          wordSeparators: _options.wordSeparators,
        );
      }
      if (word != null) {
        final String candidate = _controller.model.getValueInRange(
          Range(
            word.start.lineNumber,
            word.start.column,
            word.end.lineNumber,
            word.end.column,
          ),
        );
        if (!candidate.contains('\n')) seed = candidate;
      }
    }
    // 1:1: `CommonFindController._start` (`findController.ts:347-359`): when
    // no selection seed was found and the shared find clipboard is enabled
    // (`editor.find.globalFindClipboard`), the global find term seeds the
    // search string. `StartFindAction` / `StartFindReplaceAction` pass
    // `seedSearchStringFromGlobalClipboard: editor.getOption(...)` and
    // `StartFindAction` writes the resulting state back (`:662`).
    if (seed.isEmpty && _options.find.globalFindClipboard) {
      seed = _readFindClipboard();
    }
    // `CommonFindController._start` auto-escapes a seeded string when the
    // find state is a regex (`issue #6149: Auto-escape highlighted text for
    // search and replace regex mode`).
    if (seed.isNotEmpty && _findRegex) {
      seed = escapeRegExpCharacters(seed);
    }
    // `FindController._start` (`editor.find.autoFindInSelection`): decide
    // whether the current selections become the find scope before the widget
    // researches. Upstream then applies `opts.updateSearchScope =
    // opts.updateSearchScope || updateSearchScope` and only sets the scope when
    // some selection is non-empty (`CommonFindController._start`).
    final bool autoScope = autoFindInSelectionUpdatesScope(
      _options.find.autoFindInSelection,
      selection,
    );
    setState(() {
      _findVisible = true;
      _findReplaceVisible = focusReplace || (wasVisible && _findReplaceVisible);
      _findSelectionSeeds = selectionRanges;
      if (autoScope && selectionRanges.isNotEmpty) _findInSelection = true;
      if (seed.isNotEmpty) {
        _findSearchController.value = TextEditingValue(
          text: seed,
          selection: TextSelection(baseOffset: 0, extentOffset: seed.length),
        );
      }
    });
    if (autoScope && selectionRanges.isNotEmpty) {
      _findController?.setSearchScopes(selectionRanges);
    }
    _applyFindOptions(selectFirst: seed.isNotEmpty, forceMoveCursor: true);
    // 1:1: `StartFindAction` / `StartFindReplaceAction` end with
    // `controller.setGlobalBufferTerm(controller.getState().searchString)`
    // (`findController.ts:662,699`).
    _writeFindClipboard(_findSearchController.text);
    _mirrorFindState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      (focusReplace ? _replaceFocus : _findFocus).requestFocus();
    });
  }

  /// 1:1: `FindController.getGlobalBufferTerm()` (`findController.ts:441-448`)
  /// through the controller's host seam (`readFindText`) or the shared default
  /// buffer when no host is attached.
  String _readFindClipboard() {
    if (!_options.find.globalFindClipboard) return '';
    if (_controller.value.length > 50 * 1024 * 1024) return '';
    final String Function()? read = _controller.readFindText;
    return read != null ? read() : findTextClipboard.text;
  }

  /// 1:1: `FindController.setGlobalBufferTerm(text)` (`findController.ts:451-459`).
  void _writeFindClipboard(String text) {
    if (!_options.find.globalFindClipboard) return;
    if (_controller.value.length > 50 * 1024 * 1024) return;
    final void Function(String text)? write = _controller.writeFindText;
    if (write != null) {
      write(text);
    } else {
      findTextClipboard.text = text;
    }
  }

  void _toggleFindInSelection() {
    if (_findInSelection) {
      setState(() {
        _findInSelection = false;
      });
      _findController?.setSearchScopes(null, moveCursor: true);
      _applyFindOptions(selectFirst: false);
      return;
    }
    List<Range> ranges = <Range>[
      for (final Selection selection in _controller.selections)
        if (!selection.getRange().isEmptyRange()) selection.getRange(),
    ];
    final FindMatch? match = _findController?.currentMatch;
    if (_findSelectionSeeds.isNotEmpty &&
        ranges.length == 1 &&
        match != null &&
        match.range == ranges.first) {
      ranges = List<Range>.of(_findSelectionSeeds);
    }
    if (ranges.isEmpty) return;
    setState(() {
      _findInSelection = true;
    });
    _findController?.setSearchScopes(ranges, moveCursor: true);
    _applyFindOptions(selectFirst: false);
  }

  void _closeFind() {
    if (!_findVisible) return;
    if (_findGotoMatchVisible) {
      _findGotoMatchFocus.unfocus();
    }
    setState(() {
      _findVisible = false;
      _findReplaceVisible = false;
      _findInSelection = false;
      _findSelectionSeeds = const <Range>[];
      _findGotoMatchVisible = false;
      _findGotoMatchValidation = null;
    });
    _mirrorFindState();
    _findController?.setSearchScopes(null);
    _findFocus.unfocus();
    _focus.requestFocus();
  }

  void _applyFindOptions({
    required bool selectFirst,
    bool forceMoveCursor = false,
  }) {
    final FindController? find = _findController;
    if (find == null) return;
    find.loop = _options.find.loop;
    // Upstream `findWidget.ts` `state.change({searchString}, cursorMoveOnType)`
    // and `findController.ts` `updateOptions`: the find model researches with
    // `moveCursor` rather than an extra explicit `findNext`. Find-on-type
    // (default on) is the `cursorMoveOnType` flag.
    final bool moveCursor =
        forceMoveCursor || (selectFirst && _options.find.findOnType);
    find.updateOptions(
      FindOptions(
        searchString: _findSearchController.text,
        replaceString: _findReplaceController.text,
        matchCase: _findMatchCase,
        wholeWord: _findWholeWord,
        regex: _findRegex,
        preserveCase: _findPreserveCase,
      ),
      moveCursor: moveCursor,
    );
  }

  /// 1:1: `matchFindAction(editor, next)` in `findController.ts` — the
  /// implementation shared by `NextMatchFindAction` (F3, and Cmd+G on macOS)
  /// and `PreviousMatchFindAction` (Shift+F3 / Cmd+Shift+G).
  ///
  /// While the find widget is revealed this only navigates the current find
  /// state. While it is hidden, upstream's find model does not exist
  /// (`_onStateChanged` disposes it when `isRevealed` becomes false), so
  /// navigation cannot land and the action starts a find first: the widget is
  /// revealed, the search string is seeded only while it is empty
  /// (`matchFindSeedOptions`) and focus stays in the editor
  /// (`FindStartFocusAction.NoFocusChange`). It then navigates with the fresh
  /// find state. A landed match optionally hides the widget again
  /// (`editor.find.closeOnResult`, upstream `matchFindAction`'s
  /// `shouldCloseOnResult` branch).
  void _findNext() => _matchFind(next: true);

  void _findPrevious() => _matchFind(next: false);

  void _matchFind({required bool next}) {
    final FindController? find = _findController;
    if (find == null) return;
    // 1:1: `matchFindAction`'s `wasFindWidgetVisible` is captured before the
    // `controller.start(...)` reveal fallback; `closeOnResult` only closes a
    // widget that was already revealed.
    final bool wasFindWidgetVisible = _findVisible;
    _rememberFind();
    _applyFindOptions(selectFirst: false);
    if (!_findVisible) {
      _startFindForMatchFind(
        seedOptions: matchFindSeedOptions(
          _options.find.seedSearchStringFromSelection,
          searchStringIsEmpty: _findSearchController.text.isEmpty,
        ),
      );
    }
    // 1:1: `runMatch()`'s `landedOnMatch`: a navigation that does not change
    // the editor selection is not a match hit, so upstream starts the find
    // again and retries. The retry is folded into the start above (a second
    // start with the same state cannot change anything), so the result alone
    // decides whether the movement is a landed match.
    final Range previousSelection = _controller.primarySelection.getRange();
    final bool moved = next ? find.findNext() : find.findPrevious();
    final bool landedOnMatch =
        moved &&
        !Range.equalsRange(
          previousSelection,
          _controller.primarySelection.getRange(),
        );
    if (landedOnMatch) {
      _controller.pushUndoStop();
      // 1:1: `matchFindAction`'s `shouldCloseOnResult` branch —
      // `editor.find.closeOnResult && wasFindWidgetVisible &&
      // controller.isFindInputFocused()` (`isFindInputFocused` is the
      // `findInputFocussed` context key, i.e. `_findFocus.hasFocus`).
      if (_options.find.closeOnResult &&
          wasFindWidgetVisible &&
          _findFocus.hasFocus) {
        _closeFind();
      }
    }
  }

  /// The `controller.start(...)` half of `matchFindAction` /
  /// `SelectionMatchFindAction.run`: reveal the find widget, seed its search
  /// string from [seedOptions] (null means upstream's `'none'` — keep the
  /// current search string) and keep editor focus.
  void _startFindForMatchFind({FindStartSeedOptions? seedOptions}) {
    final bool wasVisible = _findVisible;
    final Selection selection = _controller.primarySelection;
    final List<Range> selectionRanges = <Range>[
      for (final Selection s in _controller.selections)
        if (!s.getRange().isEmptyRange()) s.getRange(),
    ];
    String seed = seedOptions == null
        ? ''
        : (seedSearchStringForFindStart(
                _controller,
                seedOptions,
                isRegex: _findRegex,
              ) ??
              '');
    // 1:1: `matchFindAction`'s `controller.start` passes
    // `seedSearchStringFromGlobalClipboard: editor.getOption(
    // EditorOption.find).globalFindClipboard` (`findController.ts:592`): with
    // no selection seed (or a 'none' seed mode) the shared find clipboard seeds
    // the search string.
    if (seed.isEmpty &&
        _options.find.globalFindClipboard &&
        seedOptions?.seedSearchStringFromSelection !=
            FindSeedSearchString.multiple) {
      seed = _readFindClipboard();
      if (seed.isNotEmpty && _findRegex) seed = escapeRegExpCharacters(seed);
    }
    // `FindController._start` (`editor.find.autoFindInSelection`): the option
    // ORs its own scope update into `opts.updateSearchScope`.
    final bool autoScope = autoFindInSelectionUpdatesScope(
      _options.find.autoFindInSelection,
      selection,
    );
    setState(() {
      _findVisible = true;
      // `forceRevealReplace: false` upstream: a collapsed replace row stays
      // collapsed (`_findReplaceVisible = focusReplace || (wasVisible && ...)`).
      _findReplaceVisible = wasVisible && _findReplaceVisible;
      _findSelectionSeeds = selectionRanges;
      if (autoScope && selectionRanges.isNotEmpty) _findInSelection = true;
      if (seed.isNotEmpty) {
        _findSearchController.value = TextEditingValue(
          text: seed,
          selection: TextSelection(baseOffset: 0, extentOffset: seed.length),
        );
      }
    });
    if (autoScope && selectionRanges.isNotEmpty) {
      _findController?.setSearchScopes(selectionRanges);
    }
    _mirrorFindState();
    // `shouldFocus: FindStartFocusAction.NoFocusChange` — no requestFocus.
    _applyFindOptions(selectFirst: false);
    // `CommonFindController._start` disposes and recreates the find model, so
    // its `matchesPosition` is recomputed from the current editor selection
    // (`research(false)`). The port keeps one FindController alive while the
    // widget is hidden, so refresh it to the same state before navigating.
    _findController?.refresh();
  }

  /// 1:1: `SelectionMatchFindAction.run` — the shared implementation of
  /// `NextSelectionMatchFindAction` / `PreviousSelectionMatchFindAction`
  /// (`editor.action.nextSelectionMatchFindAction` /
  /// `editor.action.previousSelectionMatchFindAction`; Cmd+F3 /
  /// Cmd+Shift+F3 on macOS, Ctrl+F3 / Ctrl+Shift+F3 on Windows/Linux).
  ///
  /// The action first seeds the find state with
  /// `getSelectionSearchString(editor, 'single', false)` (the selection, or
  /// the word at a collapsed caret), then runs the match. While the widget is
  /// hidden the upstream find model is gone, so it starts the find
  /// (`seedSearchStringFromSelection: 'none'`, `shouldFocus: NoFocusChange`)
  /// and runs the match again.
  bool _selectionMatchFind({required bool next}) {
    final FindController? find = _findController;
    if (find == null) return false;
    final String? selectionSearchString = getSelectionSearchString(_controller);
    if (selectionSearchString != null && selectionSearchString.isNotEmpty) {
      // `CommonFindController.setSearchString` escapes a seeded string in
      // regex mode; upstream the widget then shows the escaped state value.
      find.setSearchString(selectionSearchString);
      final String searchString = find.options.searchString;
      if (searchString.isNotEmpty &&
          searchString != _findSearchController.text) {
        _findSearchController.value = TextEditingValue(
          text: searchString,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: searchString.length,
          ),
        );
      }
    }
    bool runMatch() => next ? find.findNext() : find.findPrevious();
    if (!_findVisible || !runMatch()) {
      _startFindForMatchFind();
      runMatch();
    }
    return true;
  }

  /// 1:1: `MoveToMatchFindAction.run` (`editor.action.goToMatchFindAction`,
  /// precondition `findWidgetVisible`): upstream always opens its quick input
  /// (`quickInputService.createInputBox()`) and jumps to the typed match
  /// number (1-based, negative counts from the end — `findMatchIndexOfTerm`).
  ///
  /// The port keeps the earlier direct-jump extension for a match-number
  /// command argument; without an argument it opens the minimal input box.
  /// Gaps vs upstream: the `rangeHighlight` decorations of the current match
  /// are not modeled (the selection jump is).
  bool _goToMatchFind(Object? argument) {
    final FindController? find = _findController;
    if (find == null) return false;
    if (argument == null) {
      _openFindGotoMatch();
      return true;
    }
    if (find.matchesCount < 1) return true;
    final int? index = findMatchIndexOfTerm(argument, find.matchesCount);
    if (index == null) return true;
    // 1:1: `CommonFindController.goToMatch(index)` → `moveToMatch(index)`.
    find.goToMatch(index);
    return true;
  }

  /// The first half of `MoveToMatchFindAction.run`: `matchesCount < 1`
  /// notifies ("No matches. Try searching for something else.") instead of
  /// opening the input box; otherwise the box opens with upstream's
  /// placeholder (`"Type a number to go to a specific match (between 1 and
  /// {0})"`).
  void _openFindGotoMatch() {
    final FindController? find = _findController;
    if (find == null) return;
    if (find.matchesCount < 1) {
      // Upstream `INotificationService.notify({ severity: Severity.Warning,
      // message: findMatchAction.noResults })`; the port renders the inline
      // message surface for notifications.
      _controller.messageController.showMessage(
        '无匹配项。请尝试搜索其他内容。',
        _controller.primarySelection.getPosition(),
      );
      return;
    }
    _findGotoMatchController.value = const TextEditingValue();
    setState(() {
      _findGotoMatchVisible = true;
      _findGotoMatchValidation = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findGotoMatchFocus.requestFocus();
    });
  }

  /// `updatePickerAndEditor(value)` (`MoveToMatchFindAction.run`): a valid
  /// number clears `validationMessage` and calls `controller.goToMatch(index)`
  /// immediately; an invalid one sets the upstream validation message
  /// (`"Please type a number between 1 and {0}"`) and leaves the editor alone.
  void _updateFindGotoMatch(String value) {
    final FindController? find = _findController;
    if (find == null) return;
    final int count = find.matchesCount;
    final int? index = findMatchIndexOfTerm(value, count);
    if (index == null) {
      setState(() {
        _findGotoMatchValidation = '请输入 1 到 $count 之间的数字';
      });
      return;
    }
    setState(() {
      _findGotoMatchValidation = null;
    });
    find.goToMatch(index);
  }

  /// Accept handler of the input box: an invalid number keeps the box open
  /// (upstream's accept handler returns early), a valid one closes it.
  void _submitFindGotoMatch(String value) {
    final FindController? find = _findController;
    if (find == null) return;
    if (findMatchIndexOfTerm(value, find.matchesCount) == null) return;
    _closeFindGotoMatch();
  }

  void _closeFindGotoMatch({bool restoreFindFocus = true}) {
    if (!_findGotoMatchVisible) return;
    setState(() {
      _findGotoMatchVisible = false;
      _findGotoMatchValidation = null;
    });
    _findGotoMatchFocus.unfocus();
    if (restoreFindFocus) {
      if (_findVisible) {
        _findFocus.requestFocus();
      } else {
        _focus.requestFocus();
      }
    }
  }

  /// 1:1: `CommonFindController.togglePreserveCase()` — flip the find state's
  /// `preserveCase` (`_state.change({ preserveCase: !preserveCase }, false)`
  /// re-researches without moving the cursor).
  bool _togglePreserveCase() {
    setState(() {
      _findPreserveCase = !_findPreserveCase;
    });
    _applyFindOptions(selectFirst: false);
    return true;
  }

  /// 1:1: `StartFindWithArgsAction.run` (`editor.actions.findWithArgs`) — start
  /// a find/replace from the optional [FindWithArgsArguments] command argument.
  ///
  /// Upstream fields map as follows: `searchString` / `replaceString` become
  /// the new state's strings (`isReplaceRevealed: replaceString !== undefined`),
  /// `isRegex` / `matchWholeWord` / `isCaseSensitive` / `preserveCase` replace
  /// the corresponding options and `findInSelection` is ORed into
  /// `updateSearchScope`. The search string is seeded from the selection only
  /// when no `searchString` argument was given and the current one is empty.
  bool _findWithArgs(Object? argument) {
    final FindController? find = _findController;
    if (find == null) return false;
    final FindWithArgsArguments args =
        FindWithArgsArguments.fromCommandArgument(argument);
    final bool wasVisible = _findVisible;
    final Selection selection = _controller.primarySelection;
    final List<Range> selectionRanges = <Range>[
      for (final Selection s in _controller.selections)
        if (!s.getRange().isEmptyRange()) s.getRange(),
    ];
    // 1:1: `seedSearchStringFromSelection: args?.searchString === undefined &&
    // controller.getState().searchString.length === 0 &&
    // option !== 'never' ? 'single' : 'none'`.
    final FindStartSeedOptions? seedOptions = matchFindSeedOptions(
      _options.find.seedSearchStringFromSelection,
      searchStringIsEmpty:
          args.searchString == null && _findSearchController.text.isEmpty,
    );
    // Upstream `_start` escapes the seeded string with the *current* state's
    // `isRegex` (before the new state is applied).
    final String seed = seedOptions == null
        ? ''
        : (seedSearchStringForFindStart(
                _controller,
                seedOptions,
                isRegex: _findRegex,
              ) ??
              '');
    final bool isRegex = args.isRegex ?? _findRegex;
    final bool autoScope = autoFindInSelectionUpdatesScope(
      _options.find.autoFindInSelection,
      selection,
    );
    final bool updateSearchScope = (args.findInSelection ?? false) || autoScope;
    setState(() {
      _findVisible = true;
      _findReplaceVisible =
          args.replaceString != null || (wasVisible && _findReplaceVisible);
      _findMatchCase = args.isCaseSensitive ?? _findMatchCase;
      _findWholeWord = args.matchWholeWord ?? _findWholeWord;
      _findRegex = isRegex;
      _findPreserveCase = args.preserveCase ?? _findPreserveCase;
      _findSelectionSeeds = selectionRanges;
      if (updateSearchScope && selectionRanges.isNotEmpty) {
        _findInSelection = true;
      }
      final String? searchString = args.searchString;
      if (searchString != null) {
        _findSearchController.value = TextEditingValue(
          text: searchString,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: searchString.length,
          ),
        );
      } else if (seed.isNotEmpty) {
        _findSearchController.value = TextEditingValue(
          text: seed,
          selection: TextSelection(baseOffset: 0, extentOffset: seed.length),
        );
      }
      final String? replaceString = args.replaceString;
      if (replaceString != null) {
        _findReplaceController.value = TextEditingValue(
          text: replaceString,
          selection: TextSelection(
            baseOffset: 0,
            extentOffset: replaceString.length,
          ),
        );
      }
    });
    if (updateSearchScope && selectionRanges.isNotEmpty) {
      find.setSearchScopes(selectionRanges);
    }
    _applyFindOptions(selectFirst: false);
    _mirrorFindState();
    // `shouldFocus: FindStartFocusAction.FocusFindInput`.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _findFocus.requestFocus();
    });
    return true;
  }

  void _replaceCurrent() {
    _rememberFind();
    _rememberReplace();
    final FindController? find = _findController;
    if (find == null) return;
    find.setReplaceString(_findReplaceController.text);
    if (find.currentIndex < 0) find.findNext();
    find.replace();
  }

  void _replaceAll() {
    _rememberFind();
    _rememberReplace();
    final FindController? find = _findController;
    if (find == null) return;
    find.setReplaceString(_findReplaceController.text);
    find.replaceAll();
  }

  void _rememberFind() {
    // 1:1: `findWidget.ts:988-1016` — the find input's history is the
    // workspace history only while `editor.find.history === 'workspace'`
    // (`history: findSearchHistoryConfig === 'workspace' ? ... : new Set([])`).
    if (_options.find.history != MonacoFindHistory.workspace) return;
    final String text = _findSearchController.text;
    if (text.isEmpty) return;
    if (_findHistory.isEmpty || _findHistory.last != text) {
      _findHistory.add(text);
      if (_findHistory.length > 20) _findHistory.removeAt(0);
    }
    _findHistoryIndex = _findHistory.length - 1;
  }

  void _rememberReplace() {
    // 1:1: `findWidget.ts:1017` — `replaceHistory === 'workspace'` gates the
    // replace input's history the same way.
    if (_options.find.replaceHistory != MonacoFindHistory.workspace) return;
    final String text = _findReplaceController.text;
    if (text.isEmpty) return;
    if (_replaceHistory.isEmpty || _replaceHistory.last != text) {
      _replaceHistory.add(text);
      if (_replaceHistory.length > 20) _replaceHistory.removeAt(0);
    }
    _replaceHistoryIndex = _replaceHistory.length - 1;
  }

  void _cycleReplaceHistory() {
    if (_replaceHistory.isEmpty) return;
    int next;
    if (_replaceHistoryIndex < 0) {
      next = _replaceHistory.length - 1;
    } else {
      next =
          (_replaceHistoryIndex - 1 + _replaceHistory.length) %
          _replaceHistory.length;
    }
    _replaceHistoryIndex = next;
    final String value = _replaceHistory[next];
    _findReplaceController.value = TextEditingValue(
      text: value,
      selection: TextSelection(baseOffset: 0, extentOffset: value.length),
    );
    _findController?.setReplaceString(value);
  }

  void _selectAllMatches() {
    // Upstream `FindModelBoundToEditorModel.selectAllMatches()`: selects every
    // match while keeping the editor selection as the primary selection
    // (issue #14143).
    _findController?.selectAllMatches();
  }

  void _cycleFindHistory() {
    if (_findHistory.isEmpty) return;
    int next;
    if (_findHistoryIndex < 0) {
      next = _findHistory.length - 1;
      if (_findHistory[next] == _findSearchController.text &&
          _findHistory.length > 1) {
        next--;
      }
    } else {
      next =
          (_findHistoryIndex - 1 + _findHistory.length) % _findHistory.length;
    }
    _findHistoryIndex = next;
    final String text = _findHistory[next];
    _findSearchController.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    _applyFindOptions(selectFirst: true);
  }

  void _onSearchSubmitted(String _) {
    _rememberFind();
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (alt) {
      _selectAllMatches();
      return;
    }
    if (shift) {
      _findPrevious();
    } else {
      _findNext();
    }
  }

  void _onReplaceSubmitted(String _) {
    _rememberReplace();
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    if (alt && (ctrl || meta)) {
      _replaceAll();
      return;
    }
    _replaceCurrent();
  }

  Position? _modelPositionAtLocal(Offset local) {
    if (_metrics.charWidth <= 0) return null;
    final int totalRows = _viewModel.viewLineCount;
    if (totalRows <= 0) return null;
    final int row = _viewLayout()
        .lineNumberAtContentY(_scroll.scrollTop + local.dy)
        .clamp(1, totalRows);
    final ViewLine line = _viewModel.getLine(row);
    final int tabSize = _controller.tabSize;
    final int maxDisplay =
        line.indent +
        visualColumnForRawIndex(line.content, line.content.length, tabSize);
    final int display = ((local.dx + _scroll.scrollLeft) / _metrics.charWidth)
        .floor()
        .clamp(0, maxDisplay);
    final int rawIndex = rawIndexForVisualColumn(
      line.content,
      (display - line.indent).clamp(0, maxDisplay),
      tabSize,
    );
    return _viewModel.viewToModelPosition(Position(row, rawIndex + 1));
  }

  bool _positionInSelections(Position position) {
    final int offset = _controller.model.getOffsetAt(
      position.lineNumber,
      position.column,
    );
    for (final Selection selection in _controller.selections) {
      final int start = _controller.model.getOffsetAt(
        selection.startLineNumber,
        selection.startColumn,
      );
      final int end = _controller.model.getOffsetAt(
        selection.endLineNumber,
        selection.endColumn,
      );
      if (offset >= start && offset <= end) return true;
    }
    return false;
  }

  bool _positionInRange(Range range, Position position) {
    final int offset = _controller.model.getOffsetAt(
      position.lineNumber,
      position.column,
    );
    final int start = _controller.model.getOffsetAt(
      range.startLineNumber,
      range.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      range.endLineNumber,
      range.endColumn,
    );
    return offset >= start && offset <= end;
  }

  void _showContextMenu(Offset position) {
    final Position? target = _modelPositionAtLocal(position);
    if (target != null && !_positionInSelections(target)) {
      _controller.setSelections(<Selection>[Selection.collapsed(target)]);
    }
    // Upstream `ContextMenuController._onContextMenu`: when the
    // `editor.contextmenu` option is off the menu is suppressed, but the
    // cursor still moves to the click position and the editor keeps focus.
    if (!_contextMenuEnabled) return;
    setState(() {
      _contextMenuPosition = position;
      _contextMenuIndex = 0;
    });
  }

  /// Mirrors `EditorOption.contextmenu` (default true). The option is stored
  /// through the generic `extraOptions` map until it gets a typed field.
  bool get _contextMenuEnabled => _options.optionValue('contextmenu') != false;

  /// The scrollbar / overview-ruler branch of upstream
  /// `ContextMenuController._onContextMenu`:
  ///
  /// ```ts
  /// if (e.target.type === MouseTargetType.SCROLLBAR) {
  ///   return this._showScrollbarContextMenu(e.event);
  /// }
  /// ```
  ///
  /// Both scrollbars are `MouseTargetType.SCROLLBAR` targets upstream
  /// (`mouseTarget.ts` `_hitTestScrollbar`), and so is the overview ruler: the
  /// ruler is drawn on the scrollbar in this port. [contentY] is the pointer's
  /// vertical offset in content coordinates.
  ///
  /// Two upstream behaviours apply, in this order:
  ///
  ///  * `editor.contextmenu: false` — the option check runs *before* the
  ///    target-type dispatch, so the editor takes focus and the cursor moves to
  ///    the scrollbar target position unless the selection contains it;
  ///  * otherwise — `_showScrollbarContextMenu(anchor)`, which returns
  ///    immediately for a standalone editor (`isStandaloneEditorWorkspace`,
  ///    upstream commit d2f8c4f7bc7 "Do not show minimap context menu in
  ///    standalone editor", also in Monaco's bundled
  ///    `monaco-editor-core` contextmenu). This widget is the standalone
  ///    editor (it has no workspace or configuration service, and the minimap
  ///    settings that menu would write are not part of the standalone widget),
  ///    so no menu is shown and a scrollbar press never opens
  ///    `MenuId.EditorContext`.
  ///
  /// An already open menu closes first: upstream's context view hides on an
  /// outside click, and the scrollbar is outside the open menu.
  void _showScrollbarContextMenu(Offset contentPosition) {
    _closeContextMenu();
    final Position? target = _scrollbarTargetPosition(contentPosition.dy);
    if (_contextMenuEnabled) return;
    _focus.requestFocus();
    if (target != null && !_positionInSelections(target)) {
      _controller.setSelections(<Selection>[Selection.collapsed(target)]);
    }
  }

  /// `MouseTarget.createScrollbar`'s position (`mouseTarget.ts`): the model line
  /// at the pointer's vertical offset, at that line's max column. The scrollbar
  /// hit tests pass `getLineNumberAtVerticalOffset(mouseVerticalOffset)` and
  /// `getLineMaxColumn(lineNumber)`.
  Position? _scrollbarTargetPosition(double contentY) {
    final int totalRows = _viewModel.viewLineCount;
    if (totalRows <= 0) return null;
    final int row = _viewLayout()
        .lineNumberAtContentY(_scroll.scrollTop + contentY)
        .clamp(1, totalRows);
    final int modelLine = _viewModel.getLine(row).modelLineNumber;
    final int lineCount = _controller.model.getLineCount();
    final int line = modelLine.clamp(1, lineCount);
    return Position(line, _controller.model.getLineMaxColumn(line));
  }

  void _openContextMenuAtCaret() {
    if (!_contextMenuEnabled) return;
    final Position caret = _controller.primarySelection.getPosition();
    final Position viewPosition = _viewModel.modelToViewPosition(caret);
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final ViewLayout layout = _viewLayout();
    final double top =
        layout.lineTop(viewPosition.lineNumber) - _scroll.scrollTop;
    _showContextMenu(
      Offset(left.clamp(0, double.infinity), top.clamp(0, double.infinity)),
    );
  }

  void _closeContextMenu() {
    if (_contextMenuPosition == null) return;
    setState(() {
      _contextMenuPosition = null;
      _contextMenuIndex = 0;
    });
  }

  List<({String label, String? shortcut, bool enabled, VoidCallback onTap})>
  _contextMenuItems() {
    final bool readOnly = _controller.readOnly;
    final String languageId = _controller.languageId;
    final bool hasDefinitionProvider =
        widget.definitionService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasReferenceProvider =
        widget.referenceService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasRenameProvider =
        widget.renameService != null && _controller.hasRenameProvider;
    final bool hasCodeActionProvider =
        widget.codeActionService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasFormatting =
        _controller.isCommandRegistered('editor.action.formatDocument') &&
        _controller.hasDocumentFormattingProvider;
    final String selected = _selectedText();
    final String selectedOrAll = selected.isEmpty
        ? _controller.value
        : selected;
    // Upstream `ContextMenuController._getMenuActions` reads `MenuId.EditorContext`
    // and drops items whose `when` clause fails. The relevant predicates are:
    // `hasDefinitionProvider`, `writable && hasRenameProvider`,
    // `writable && hasCodeActionsProvider`, `writable && hasDocumentFormattingProvider`
    // and `writable` for Change All Occurrences. Items are appended in the
    // same relative order; the port's Undo/Redo entries stay at the top.
    return <
      ({String label, String? shortcut, bool enabled, VoidCallback onTap})
    >[
      (
        label: '撤销',
        shortcut: 'Ctrl+Z',
        enabled: _controller.canUndo,
        onTap: () => _controller.executeCommand('undo'),
      ),
      (
        label: '重做',
        shortcut: 'Ctrl+Shift+Z',
        enabled: _controller.canRedo,
        onTap: () => _controller.executeCommand('redo'),
      ),
      (
        label: '剪切',
        shortcut: 'Ctrl+X',
        enabled: !readOnly,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardCutAction'),
      ),
      (
        label: '复制',
        shortcut: 'Ctrl+C',
        enabled: true,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardCopyAction'),
      ),
      (
        label: '粘贴',
        shortcut: 'Ctrl+V',
        enabled: !readOnly,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardPasteAction'),
      ),
      // Copy As / Share submenus (`MenuId.EditorContextCopy` /
      // `EditorContextShare`): upstream fills them from workbench/extension
      // contributions; the standalone port exposes plain-text copy and the
      // host hooks for syntax-highlighted HTML and share.
      (
        label: '复制为纯文本',
        shortcut: null,
        enabled: true,
        onTap: () =>
            _controller.executeCommand('editor.action.clipboardCopyAction'),
      ),
      if (widget.onCopyAsHtml != null)
        (
          label: '复制为 HTML',
          shortcut: null,
          enabled: true,
          onTap: () => widget.onCopyAsHtml!(selectedOrAll),
        ),
      (
        label: '全选',
        shortcut: 'Ctrl+A',
        enabled: true,
        onTap: () => _controller.executeCommand('editor.action.selectAll'),
      ),
      if (hasDefinitionProvider)
        (
          label: '转到定义',
          shortcut: 'F12',
          enabled: true,
          onTap: () => unawaited(_openDefinitionPicker()),
        ),
      // `MenuId.EditorContextPeek` submenu (gotoSymbol/goToCommands.ts).
      if (hasDefinitionProvider)
        (
          label: '速览定义',
          shortcut: 'Alt+F12',
          enabled: true,
          // Peek always opens the preview list, even for a single target
          // (upstream `openInPeek`).
          onTap: () => unawaited(_openDefinitionPicker(forcePicker: true)),
        ),
      if (hasReferenceProvider)
        (
          label: '速览引用',
          shortcut: 'Shift+Alt+F12',
          enabled: true,
          // `MenuId.EditorContextPeek` item for `editor.action.referenceSearch
          // .trigger` (`PeekReferencesAction`, `openInPeek: true`): always the
          // references peek.
          onTap: () => unawaited(_openReferencesPeek(forcePeek: true)),
        ),
      if (hasRenameProvider)
        (
          label: '重命名符号',
          shortcut: 'F2',
          enabled: !readOnly,
          onTap: _openRename,
        ),
      if (!readOnly && hasFormatting)
        (
          label: _commandTitle('editor.action.formatDocument', '格式化文档'),
          shortcut: 'Shift+Alt+F',
          enabled: true,
          onTap: () =>
              _controller.executeCommand('editor.action.formatDocument'),
        ),
      if (!readOnly && hasCodeActionProvider)
        (
          label: '源代码操作…',
          shortcut: 'Ctrl+.',
          enabled: true,
          onTap: () => unawaited(
            _openCodeActionPicker(
              onlyKind: 'source',
              includeSourceActions: true,
            ),
          ),
        ),
      // `RefactorAction` context-menu entry (`editor.action.refactor`,
      // `CodeActionKind.Refactor`).
      if (!readOnly && hasCodeActionProvider)
        (
          label: '重构…',
          shortcut: 'Ctrl+Shift+R',
          enabled: true,
          onTap: () => unawaited(_openCodeActionPicker(onlyKind: 'refactor')),
        ),
      if (!readOnly && hasCodeActionProvider)
        (
          label: '组织导入',
          shortcut: 'Shift+Alt+O',
          enabled: true,
          onTap: () => unawaited(_organizeImports()),
        ),
      if (!readOnly &&
          _controller.isCommandRegistered('editor.action.selectHighlights'))
        (
          label: '更改所有匹配项',
          shortcut: 'Ctrl+F2',
          enabled: true,
          onTap: () =>
              _controller.executeCommand('editor.action.selectHighlights'),
        ),
      if (widget.onShare != null)
        (
          label: '分享…',
          shortcut: null,
          enabled: true,
          onTap: () => widget.onShare!(selectedOrAll),
        ),
      (
        label: _commandTitle(MonacoQuickAccessCommands.quickCommand, '显示并运行命令'),
        shortcut: 'F1',
        enabled: true,
        onTap: _openQuickCommand,
      ),
    ];
  }

  Widget _contextMenuItem(
    ({String label, String? shortcut, bool enabled, VoidCallback onTap}) item,
    int index,
  ) {
    final Color fg = _theme.colors.foreground;
    final bool active = index == _contextMenuIndex;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      button: true,
      excludeSemantics: true,
      enabled: item.enabled,
      label: item.label,
      child: InkWell(
        canRequestFocus: item.enabled,
        focusColor: focusColor.withValues(alpha: 0.25),
        hoverColor: fg.withValues(alpha: 0.08),
        onTap: item.enabled
            ? () {
                item.onTap();
                _closeContextMenu();
              }
            : null,
        child: Container(
          height: 28,
          color: active ? _menuSelectedBackground : null,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  item.label,
                  style: TextStyle(
                    color: active
                        ? _menuSelectedForeground.withValues(
                            alpha: item.enabled ? 1 : 0.32,
                          )
                        : fg.withValues(alpha: item.enabled ? 0.88 : 0.32),
                    fontSize: 12,
                  ),
                ),
              ),
              if (item.shortcut != null)
                Text(
                  item.shortcut!,
                  style: TextStyle(
                    color: fg.withValues(alpha: item.enabled ? 0.45 : 0.2),
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContextMenu() {
    final List<
      ({String label, String? shortcut, bool enabled, VoidCallback onTap})
    >
    items = _contextMenuItems();
    // A tall menu (many providers + formatting + source actions) must stay
    // inside the editor viewport; upstream's context view scrolls when it
    // cannot fit, so the port scrolls the item column instead of clipping the
    // trailing actions.
    // 10 = 2px border + 8px viewport margin reserved for the scrollable child.
    final double menuMaxHeight = math.max(56, _scroll.viewportHeight - 10);
    return Material(
      color: _menuBackground,
      elevation: 4,
      child: Container(
        key: const ValueKey<String>('monaco-context-menu'),
        width: 196,
        decoration: BoxDecoration(
          border: Border.all(color: _menuBorder),
          borderRadius: BorderRadius.circular(4),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: menuMaxHeight),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (int i = 0; i < items.length; i++) ...<Widget>[
                  if (i == 2 || i == 5)
                    Container(
                      height: 1,
                      color: _theme.colors.foreground.withValues(alpha: 0.12),
                    ),
                  _contextMenuItem(items[i], i),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _positionedContextMenu() {
    final Offset? position = _contextMenuPosition;
    if (position == null) return const SizedBox.shrink();
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final int itemCount = _contextMenuItems().length;
    // Divider lines sit above item 2 and item 5 (`_buildContextMenu`).
    final double naturalHeight =
        itemCount * 28.0 +
        (itemCount > 2 ? 1.0 : 0.0) +
        (itemCount > 5 ? 1.0 : 0.0);
    // The constrained scrollable child plus the 1px border on each side.
    final double menuHeight =
        math.min(naturalHeight, math.max(56, viewportHeight - 10)) + 2;
    final double left = position.dx.clamp(0, math.max(0, viewportWidth - 196));
    final double top = position.dy.clamp(
      0,
      math.max(0, viewportHeight - menuHeight),
    );
    return Positioned(left: left, top: top, child: _buildContextMenu());
  }

  Future<void> _openRename() async {
    final RenameService? service = widget.renameService;
    if (service == null || !_controller.hasRenameProvider) return;
    final int request = ++_renameRequest;
    final Selection selection = _controller.primarySelection;
    final Position position = selection.getPosition();
    RenamePrepareResult? prepared;
    try {
      prepared = await service.prepareRename(
        controller: _controller,
        position: position,
      );
    } catch (_) {
      prepared = null;
    }
    if (!mounted || request != _renameRequest) return;
    String prefill = '';
    String? error = prepared?.rejectReason;
    if (error == null) {
      final Range? preparedRange = prepared?.range;
      if (prepared?.placeholder != null && prepared!.placeholder!.isNotEmpty) {
        prefill = prepared.placeholder!;
      } else if (preparedRange != null) {
        prefill = _controller.model.getValueInRange(preparedRange);
      } else {
        final Range selectionRange = selection.getRange();
        if (!selectionRange.isEmptyRange()) {
          prefill = _controller.model.getValueInRange(selectionRange);
        } else {
          PositionRange? word = wordRangeAt(_controller.model, position);
          final String wordText = word == null
              ? ''
              : _controller.model.getValueInRange(
                  Range(
                    word.start.lineNumber,
                    word.start.column,
                    word.end.lineNumber,
                    word.end.column,
                  ),
                );
          if ((word == null || wordText.trim().isEmpty) &&
              position.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(position.lineNumber, position.column - 1),
            );
          }
          if (word != null) {
            prefill = _controller.model.getValueInRange(
              Range(
                word.start.lineNumber,
                word.start.column,
                word.end.lineNumber,
                word.end.column,
              ),
            );
          }
        }
      }
    }
    _renamePreviewTimer?.cancel();
    // `RenameWidget.getInput`: the widget remembers the current name and resets
    // its candidate bookkeeping for the new session (`_candidates.clear()`),
    // then asks the providers once automatically when they exist.
    final Range renameRange = prepared?.range ?? selection.getRange();
    setState(() {
      _renameVisible = true;
      _renameError = error;
      _renamePreview = null;
      _renameOriginalName = prefill;
      _renamePosition = position;
      _renameRange = renameRange;
      _renameCandidates = NewSymbolNameCandidateList(currentName: prefill);
      _renameSuggestions = const <NewSymbolName>[];
      _renameSuggestionIndex = -1;
      _renameController.value = TextEditingValue(
        text: prefill,
        selection: TextSelection(baseOffset: 0, extentOffset: prefill.length),
      );
    });
    // `getInput` -> `_requestRenameCandidates(currentName, false)`: the initial
    // batch is the automatic trigger, so only providers that opted into
    // `NewSymbolNameTriggerKind.automatic` are asked.
    _requestRenameCandidates();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _renameFocus.requestFocus();
      _renameController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _renameController.text.length,
      );
    });
  }

  void _closeRename() => _closeRenameInternal(restoreFocus: true);

  /// `RenameWidget._requestRenameCandidates`.
  ///
  /// [manual] selects the trigger kind: the sparkle button (and the widget's
  /// keybinding) ask with [NewSymbolNameTriggerKind.invoke], the initial batch
  /// with [NewSymbolNameTriggerKind.automatic] (only providers that opted in).
  Future<void> _requestRenameCandidates({bool manual = false}) async {
    final NewSymbolNameService? service = widget.newSymbolNameService;
    final Range? range = _renameRange;
    if (service == null || range == null || !_renameVisible) return;
    _renameCandidateToken?.cancel();
    final CancellationTokenSource token = CancellationTokenSource();
    _renameCandidateToken = token;
    final List<NewSymbolName> names = await service.provideNewSymbolNames(
      controller: _controller,
      range: range,
      triggerKind: manual
          ? NewSymbolNameTriggerKind.invoke
          : NewSymbolNameTriggerKind.automatic,
      token: token.token,
    );
    if (!mounted ||
        !_renameVisible ||
        token.isCancelled ||
        !identical(_renameCandidateToken, token)) {
      return;
    }
    // `_updateRenameCandidates`: deduplicate, drop blank/current names and the
    // ones already offered, then show whatever is left (`< 1` -> no update).
    final NewSymbolNameCandidateList? candidates = _renameCandidates;
    if (candidates == null) return;
    final List<NewSymbolName> valid = candidates.update(
      providerResults: names,
      currentInput: _renameController.text,
    );
    if (valid.isEmpty) return;
    setState(() {
      _renameSuggestions = <NewSymbolName>[..._renameSuggestions, ...valid];
    });
  }

  /// `RenameCandidateListView.focusNext`.
  void _focusNextRenameSuggestion() {
    if (_renameSuggestions.isEmpty) return;
    if (_renameSuggestionIndex < _renameSuggestions.length - 1) {
      _setRenameSuggestionIndex(_renameSuggestionIndex + 1);
    } else {
      // Last candidate -> clear the focus and restore the current name.
      _setRenameSuggestionIndex(-1);
    }
  }

  /// `RenameCandidateListView.focusPrevious`.
  void _focusPreviousRenameSuggestion() {
    if (_renameSuggestions.isEmpty) return;
    if (_renameSuggestionIndex > 0) {
      _setRenameSuggestionIndex(_renameSuggestionIndex - 1);
    } else if (_renameSuggestionIndex == 0) {
      _setRenameSuggestionIndex(-1);
    } else {
      _setRenameSuggestionIndex(_renameSuggestions.length - 1);
    }
  }

  /// Applies a candidate selection: the list's `onFocusChange` copies the name
  /// into the input, and no candidate focus means the current name.
  void _setRenameSuggestionIndex(int index) {
    final String name = index >= 0 && index < _renameSuggestions.length
        ? _renameSuggestions[index].newSymbolName
        : _renameOriginalName;
    setState(() {
      _renameSuggestionIndex = index;
      _renameController.value = TextEditingValue(
        text: name,
        selection: TextSelection(baseOffset: 0, extentOffset: name.length),
      );
    });
  }

  /// `acceptRenameInput(wantsPreview)`.
  ///
  /// Upstream takes the focused suggestion when there is one, otherwise the
  /// input's text, and cancels when the name is unchanged or blank.
  void _acceptRenameInput({bool wantsPreview = false}) {
    if (!_renameVisible) return;
    final String newName =
        _renameSuggestionIndex >= 0 &&
            _renameSuggestionIndex < _renameSuggestions.length
        ? _renameSuggestions[_renameSuggestionIndex].newSymbolName
        : _renameController.text;
    if (newName == _renameOriginalName || newName.trim().isEmpty) {
      _closeRename();
      return;
    }
    unawaited(_submitRename(newName, wantsPreview: wantsPreview));
  }

  /// `cancelRenameInput`.
  void _cancelRenameInput() => _closeRename();

  /// `editor.rename.enablePreview` (`rename.ts` registers the configuration with
  /// default `true`); it is the precondition of
  /// `acceptRenameInputWithPreview`.
  bool get _renamePreviewEnabled => true;

  /// `supportPreview` in `rename.ts`:
  /// `bulkEditService.hasPreviewHandler() && config.editor.rename.enablePreview`.
  ///
  /// The port applies rename edits through `editor.action.applyTextEdits` and
  /// has no bulk-edit preview handler, so `hasPreviewHandler()` is false and
  /// `wantsPreview` never reaches the apply step — the preview command behaves
  /// like the plain accept, exactly as upstream does without a preview handler.
  bool get _renamePreviewSupported => false;

  void _closeRenameInternal({required bool restoreFocus}) {
    _renamePreviewTimer?.cancel();
    _renamePreviewRequest++;
    _renameRequest++;
    // `RenameWidget` session cleanup: cancel the pending candidate request and
    // clear the list (`_renameCandidateListView.clearCandidates()`).
    _renameCandidateToken?.cancel();
    _renameCandidateToken = null;
    if (!_renameVisible) return;
    setState(() {
      _renameVisible = false;
      _renameError = null;
      _renamePreview = null;
      _renameOriginalName = '';
      _renamePosition = null;
      _renameRange = null;
      _renameCandidates = null;
      _renameSuggestions = const <NewSymbolName>[];
      _renameSuggestionIndex = -1;
    });
    _renameFocus.unfocus();
    if (restoreFocus) _focus.requestFocus();
  }

  void _scheduleRenamePreview(String value) {
    _renamePreviewTimer?.cancel();
    // `RenameWidget`'s `onDidInputChange`: editing the input while a candidate
    // was focused marks the name as user-edited and clears the candidate focus
    // (`_renameCandidateListView.clearFocus()`).
    if (_renameSuggestionIndex >= 0) {
      setState(() => _renameSuggestionIndex = -1);
    }
    final String name = value.trim();
    if (name.isEmpty || name == _renameOriginalName) {
      setState(() => _renamePreview = null);
      return;
    }
    _renamePreviewTimer = Timer(const Duration(milliseconds: 150), () async {
      final RenameService? service = widget.renameService;
      final Position? position = _renamePosition;
      if (service == null || position == null) return;
      final int request = ++_renamePreviewRequest;
      final List<MonacoTextEdit>? edits = await service.provideRename(
        controller: _controller,
        position: position,
        newName: name,
      );
      if (!mounted ||
          request != _renamePreviewRequest ||
          _renameController.text.trim() != name) {
        return;
      }
      setState(() {
        _renamePreview = edits == null || edits.isEmpty
            ? '无可用重命名'
            : '将修改 ${edits.length} 处';
        if (edits != null && edits.isNotEmpty) _renameError = null;
      });
    });
  }

  Future<void> _submitRename(
    String newName, {
    bool wantsPreview = false,
  }) async {
    final RenameService? service = widget.renameService;
    final String name = newName.trim();
    if (service == null) {
      _closeRename();
      return;
    }
    // `wantsPreview` only reaches `bulkEditService.apply({showPreview: true})`,
    // which needs a preview handler; without one it has no effect upstream
    // either (`supportPreview` gates it in `RenameWidget.getInput`).
    final bool showPreview = wantsPreview && _renamePreviewSupported;
    assert(
      !showPreview || _renamePreviewEnabled,
      'acceptRenameInputWithPreview requires editor.rename.enablePreview',
    );
    if (name.isEmpty) {
      setState(() => _renameError = '名称不能为空');
      return;
    }
    if (name == _renameOriginalName) {
      setState(() => _renameError = '新名称与原名称相同');
      return;
    }
    final int request = ++_renameRequest;
    final String originalName = _renameOriginalName;
    final Position position =
        _renamePosition ?? _controller.primarySelection.getPosition();
    // Upstream `rename.ts` requests `skeleton.provideRenameEdits(...)` and then
    // hands the whole `WorkspaceEdit & Rejection` to `bulkEditService.apply`;
    // the service owns that apply step (`RenameService.applyRenameEdits`), which
    // applies text edits for this editor and for other resources and routes
    // resource operations (file rename/delete/create) to the registered host.
    final RenameWorkspaceResult result = await service.rawRename(
      controller: _controller,
      position: position,
      newName: name,
    );
    if (!mounted || request != _renameRequest) return;
    final BulkEditResult applied = await service.applyRenameEdits(
      controller: _controller,
      result: result,
      oldName: originalName,
      newName: name,
    );
    if (!mounted || request != _renameRequest) return;
    if (!applied.isApplied || result.edit.isEmpty) {
      // Upstream `rename.ts`'s `renameResult.rejectReason` branch informs
      // through `INotificationService.info` (the service announces it); the
      // rename bar keeps showing a failure hint.
      setState(() => _renameError = result.rejectReason ?? '无法重命名');
      return;
    }
    _closeRename();
  }

  /// `RenameCandidateListView`: the rename suggestions under the input.
  ///
  /// Upstream renders them in a virtualized list with at most
  /// `MAX_N_CANDIDATES = 7` rows visible (`_pickListHeight`); the focused row
  /// is the one `focusNextRenameSuggestion` / `focusPreviousRenameSuggestion`
  /// move through, and clicking a row accepts it
  /// (`onSelectionChange` -> `acceptInput(false)`).
  Widget _buildRenameCandidates(Color fg) {
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    const int maxVisibleCandidates = 7;
    final int visible = _renameSuggestions.length > maxVisibleCandidates
        ? maxVisibleCandidates
        : _renameSuggestions.length;
    return Container(
      key: const ValueKey<String>('monaco-rename-candidates'),
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        border: Border.all(color: _widgetBorder),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (int i = 0; i < visible; i++)
            Semantics(
              button: true,
              selected: i == _renameSuggestionIndex,
              child: GestureDetector(
                key: ValueKey<String>('monaco-rename-candidate-$i'),
                behavior: HitTestBehavior.opaque,
                // `onSelectionChange` -> `acceptInput(false)` (no preview).
                onTap: () {
                  _setRenameSuggestionIndex(i);
                  _acceptRenameInput();
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  color: i == _renameSuggestionIndex
                      ? focusColor.withValues(alpha: 0.25)
                      : null,
                  child: Text(
                    _renameSuggestions[i].newSymbolName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: i == _renameSuggestionIndex
                          ? fg
                          : fg.withValues(alpha: 0.8),
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRenameBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '重命名',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 300,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '重命名',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-rename-input'),
                      controller: _renameController,
                      focusNode: _renameFocus,
                      style: TextStyle(color: fg, fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: fg.withValues(alpha: 0.15),
                          ),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: focusColor, width: 1.5),
                        ),
                        hintText: '新名称',
                        hintStyle: TextStyle(
                          color: fg.withValues(alpha: 0.4),
                          fontSize: 12,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                      ),
                      onChanged: _scheduleRenamePreview,
                      onSubmitted: _submitRename,
                    ),
                  ),
                ],
              ),
              if (_renameSuggestions.isNotEmpty) _buildRenameCandidates(fg),
              if (_renameError != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _renameError!,
                      key: const ValueKey<String>('monaco-rename-error'),
                      style: TextStyle(
                        color: _theme.color(
                          'editorError.foreground',
                          fallback: const Color(0xFFE51400),
                        ),
                        fontSize: 11,
                      ),
                    ),
                  ),
                )
              else if (_renamePreview != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _renamePreview!,
                      key: const ValueKey<String>('monaco-rename-preview'),
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Quick command (F1) and quick help (`?`)
  // -------------------------------------------------------------------------

  static const double _quickAccessWidth = 420;
  static const double _quickAccessItemExtent = 32;

  /// Upstream `quickInput.css`: the picker list is
  /// `max-height: calc(20 * 22px)` — it scrolls only past twenty rows. The
  /// port's rows are 32px tall, so the row budget is what is preserved (the
  /// pixel value would show the same eight rows and silently hide matches).
  static const double _quickAccessMaxListHeight = 20 * _quickAccessItemExtent;

  KeybindingResolver _buildQuickAccessKeyResolver() =>
      KeybindingResolver(<KeybindingRule>[
        ...defaultMonacoKeybindings(os: currentMonacoOperatingSystem()),
        ..._quickAccessExtraKeybindings(),
      ]);

  List<KeybindingRule> _quickAccessExtraKeybindings() => <KeybindingRule>[
    ...widget.extraKeybindings,
    ..._monaco.keybindingRules,
  ];

  /// Context keys mirroring `MonacoEditorView._keyContext`. The keybinding
  /// resolver needs the real focus state; quick command/help always evaluate
  /// availability as if the editor were focused, because the palette opened
  /// from the editor and its filter field now owns keyboard focus.
  ContextKeyService _buildKeyContext({required bool editorFocused}) {
    final ContextKeyService context = ContextKeyService(<String, Object?>{
      'editorTextFocus': editorFocused,
      'textInputFocus': editorFocused,
      'editorFocus': editorFocused,
    });
    // Controller-owned keys (read-only/writable, selections, tab focus mode,
    // language and feature context keys such as `selectionAnchorSet`,
    // `hasWordHighlights` and `LinkedEditingInputVisible`) come from the
    // controller's single source of truth. Focus keys stay owned by the widget.
    _controller.applyContextKeys(context);
    // View-owned feature keys (the controller does not own provider registries
    // or overlay state).
    final String languageId = _controller.languageId;
    final bool hasCodeLensProvider =
        widget.codeLensService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasSignatureHelpProvider =
        widget.signatureHelpService?.registry.hasProvidersFor(languageId) ??
        false;
    final bool hasCodeActionsProvider =
        widget.codeActionService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasDocumentSymbolProvider =
        widget.documentSymbolService?.registry.hasProvidersFor(languageId) ??
        false;
    final bool hasDefinitionProvider =
        widget.definitionService?.registry.hasProvidersFor(languageId) ?? false;
    // `EditorContextKeys.hasDeclarationProvider`. The port's
    // `editor.action.peekDeclaration` falls back to the definition provider
    // when no declaration service is configured, so the key mirrors the
    // provider the command would actually query.
    final bool hasDeclarationProvider =
        (widget.declarationService?.registry.hasProvidersFor(languageId) ??
            false) ||
        hasDefinitionProvider;
    final bool hasReferenceProvider =
        widget.referenceService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasHoverProvider =
        widget.hoverService?.registry.hasProvidersFor(languageId) ?? false;
    final bool hasCompletionItemProvider =
        widget.completionService?.registry.hasProvidersFor(languageId) ?? false;
    final bool stickyScrollEnabled = _options.stickyScroll;
    final bool stickyScrollVisible =
        stickyScrollEnabled && _stickyLines().isNotEmpty;
    final bool hintsVisible = _signatureHelp != null;
    final bool multipleSignatures =
        hintsVisible && _signatureHelp!.signatures.length > 1;
    final ({bool startsWithIndentation, bool startsWithIndentationLessThanTabSize})
    inlineIndentation = _inlineIndentationInfo();
    context.setAll(<String, Object?>{
      // `EditorContextKeys.hasCodeLensProvider` / `hasSignatureHelpProvider`.
      'editorHasCodeLensProvider': hasCodeLensProvider,
      'hasCodeLensProvider': hasCodeLensProvider,
      'editorHasSignatureHelpProvider': hasSignatureHelpProvider,
      'hasSignatureHelpProvider': hasSignatureHelpProvider,
      'editorHasCodeActionsProvider': hasCodeActionsProvider,
      'hasCodeActionsProvider': hasCodeActionsProvider,
      // `EditorContextKeys.hasDocumentSymbolProvider` / hasDefinitionProvider /
      // hasReferenceProvider / hasHoverProvider / hasCompletionItemProvider.
      'editorHasDocumentSymbolProvider': hasDocumentSymbolProvider,
      'hasDocumentSymbolProvider': hasDocumentSymbolProvider,
      'editorHasDefinitionProvider': hasDefinitionProvider,
      'hasDefinitionProvider': hasDefinitionProvider,
      'editorHasDeclarationProvider': hasDeclarationProvider,
      'hasDeclarationProvider': hasDeclarationProvider,
      'editorHasReferenceProvider': hasReferenceProvider,
      'hasReferenceProvider': hasReferenceProvider,
      // `contrib/stickyScroll/browser/stickyScrollActions.ts`:
      //   * `config.editor.stickyScroll.enabled` + `stickyScrollVisible` gate
      //     `editor.action.focusStickyScroll`;
      //   * `stickyScrollFocused` gates the four focus-navigation commands
      //     (`stickyScrollFocused == true` upstream).
      'config.editor.stickyScroll.enabled': stickyScrollEnabled,
      'stickyScrollVisible': stickyScrollVisible,
      'stickyScrollFocused': stickyScrollEnabled && _stickyFocusedIndex != null,
      // `contrib/gotoSymbol/browser/referencesController.ts`:
      // `referenceSearchVisible` is true while the peek widget exists.
      referenceSearchVisibleContextKey: _referencePeek?.isOpen ?? false,
      'editorHasHoverProvider': hasHoverProvider,
      'hasHoverProvider': hasHoverProvider,
      // `EditorContextKeys.hoverVisible` (`editorHoverVisible`): the
      // precondition of `editor.action.increaseHoverVerbosityLevel` /
      // `decreaseHoverVerbosityLevel` (`hoverActions.ts`). Upstream binds it
      // from `ContentHoverController.isHoverVisible`; the port's equivalent is
      // the overlay's own visibility rule.
      'hoverVisible': _hoverIsVisible,
      'editorHasCompletionItemProvider': hasCompletionItemProvider,
      'hasCompletionItemProvider': hasCompletionItemProvider,
      // `contrib/parameterHints/browser/provideSignatureHelp.ts` `Context`.
      'parameterHintsVisible': hintsVisible,
      'parameterHintsMultipleSignatures': multipleSignatures,
      // `contrib/suggest/browser/suggest.ts` `Context`: `Visible` is the
      // upstream `suggestWidgetVisible` context key
      // (`historyNavigationVisible` in `contextScopedHistoryWidget.ts`).
      'suggestWidgetVisible': _suggestVisible,
      'suggestWidgetHasFocusedSuggestion':
          _suggestVisible && _suggestIndex >= 0,
      'suggestWidgetMultipleSuggestions':
          _suggestVisible && (_suggestList?.items.length ?? 0) > 1,
      // The remaining `SuggestContext` keys: `DetailsVisible` / `DetailsFocused`
      // (bound by `SuggestWidget`) and `MakesTextEdit` / `HasInsertAndReplaceRange`
      // / `InsertMode` / `CanResolve` (bound by `SuggestController`). See
      // `_suggestContextKeys` for the exact upstream bindings.
      ..._suggestContextKeys(),
      // `SuggestContext.AcceptSuggestionsOnEnter` (on/smart -> true).
      'acceptSuggestionOnEnter':
          _options.acceptSuggestionOnEnter != MonacoAcceptSuggestionOnEnter.off,
      // `InlineCompletionContextKeys.inlineSuggestionVisible` /
      // `inlineSuggestionSuppressSuggestions` / `cursorBeforeGhostText` /
      // `inlineSuggestionHasIndentation` /
      // `inlineSuggestionHasIndentationLessThanTabSize` / `hasSelection`
      // (`editor.hasSelection`), plus `EditorContextKeys.hoverFocused`
      // (`editorHoverFocused`) and `CONTEXT_ACCESSIBILITY_MODE_ENABLED`
      // (`accessibilityModeEnabled`): the `when` clauses of the inline
      // suggestion keybindings in `defaultMonacoKeybindings`.
      'inlineSuggestionVisible': _inlineCompletion != null,
      if (_inlineCompletion != null)
        'inlineSuggestionSuppressSuggestions':
            _inlineCompletion!.suppressSuggestions ||
            _options.inlineSuggest.suppressSuggestions,
      'cursorBeforeGhostText': _cursorBeforeGhostText,
      'inlineSuggestionHasIndentation': inlineIndentation.startsWithIndentation,
      'inlineSuggestionHasIndentationLessThanTabSize':
          inlineIndentation.startsWithIndentationLessThanTabSize,
      'editor.hasSelection': _hasNonEmptySelection,
      'editorHoverFocused': _hoverIsVisible && _hoverFocusedPartIndex >= 0,
      'accessibilityModeEnabled': _accessibilityModeEnabled,
      // `contrib/find/browser/findModel.ts` find context keys.
      ..._findContextKeys(),
      // `editor/common/editorContextKeys.ts` `standaloneColorPickerVisible` /
      // `standaloneColorPickerFocused`, bound by
      // `StandaloneColorPickerController` and used as preconditions by
      // `editor.action.hideColorPicker` / `insertColorWithStandaloneColorPicker`.
      'standaloneColorPickerVisible': _colorPickerModel != null,
      'standaloneColorPickerFocused': _colorPickerFocus.hasFocus,
      // `contrib/rename/browser/renameWidget.ts` `CONTEXT_RENAME_INPUT_VISIBLE`
      // / `CONTEXT_RENAME_INPUT_FOCUSED`: the preconditions of
      // `acceptRenameInput`, `acceptRenameInputWithPreview`,
      // `cancelRenameInput`, `focusNextRenameSuggestion` and
      // `focusPreviousRenameSuggestion`.
      renameInputVisibleContextKey: _renameVisible,
      renameInputFocusedContextKey: _renameVisible && _renameFocus.hasFocus,
      // `contrib/dropOrPasteInto`: the post-edit chooser's visible context keys
      // (`dropWidgetVisible` / `pasteWidgetVisible`), the preconditions of
      // `editor.changeDropType` / `editor.changePasteType` and the Escape
      // hide commands.
      'pasteWidgetVisible':
          _dropPasteSelector?.mode == DropPasteSelectorMode.paste,
      'dropWidgetVisible':
          _dropPasteSelector?.mode == DropPasteSelectorMode.drop,
    });
    return context;
  }

  /// The find contribution's context keys (`contrib/find/browser/findModel.ts`):
  ///   * `CONTEXT_FIND_WIDGET_VISIBLE` (`findWidgetVisible`) — set by
  ///     `findController.ts` `_onStateChanged` when the state is revealed and
  ///     reset when the widget is hidden;
  ///   * `CONTEXT_FIND_INPUT_FOCUSED` (`findInputFocussed`) /
  ///     `CONTEXT_REPLACE_INPUT_FOCUSED` (`replaceInputFocussed`) — the
  ///     `findWidget.ts` focus trackers on the two inputs. Upstream spells
  ///     these with "Focussed" and keeps that spelling for `when` clauses;
  ///   * `CONTEXT_FIND_WIDGET_FOCUSED` (`findWidgetFocused`) — true while any
  ///     element within the find widget has focus.
  ///
  /// The values are derived from the live widget/focus state, so opening or
  /// closing the find widget, collapsing the replace row and moving focus in or
  /// out of either input are reflected without extra bookkeeping.
  Map<String, bool> _findContextKeys() => <String, bool>{
    'findWidgetVisible': _findVisible,
    'findInputFocussed': _findFocus.hasFocus,
    'replaceInputFocussed': _replaceFocus.hasFocus,
    'findWidgetFocused': _findWidgetFocus.hasFocus,
  };

  ContextKeyService _keyContext() =>
      _buildKeyContext(editorFocused: _focus.hasFocus);

  ContextKeyService _quickAccessContext() =>
      _buildKeyContext(editorFocused: true);

  String? _quickAccessKeybindingLabel(MonacoCommandMetadata descriptor) =>
      _quickAccessKeybindingLabelForId(descriptor.id);

  String? _quickAccessKeybindingLabelForId(String id) =>
      monacoCommandKeybindingLabel(
        id,
        os: currentMonacoOperatingSystem(),
        extraKeybindings: _quickAccessExtraKeybindings(),
        overrideLabel: MonacoCommandCatalog.builtIn
            .metadataFor(id)
            ?.keybindingLabel,
      );

  void _openQuickCommand() {
    if (_contextMenuPosition != null) _closeContextMenu();
    _hideSuggest();
    _hideSignatureHelp();
    setState(() {
      _quickAccessMode = _QuickAccessMode.command;
      _quickAccessVisible = true;
      _quickAccessIndex = 0;
      _quickAccessError = null;
      _quickAccessErrorDialog = null;
      _quickAccessRemovedIds.clear();
      _quickAccessController.value = const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    });
    _requestQuickAccessFocus();
  }

  void _openQuickHelp({String query = ''}) {
    if (_contextMenuPosition != null) _closeContextMenu();
    _hideSuggest();
    _hideSignatureHelp();
    setState(() {
      _quickAccessMode = _QuickAccessMode.help;
      _quickAccessVisible = true;
      _quickAccessIndex = 0;
      _quickAccessError = null;
      _quickAccessErrorDialog = null;
      _quickAccessRemovedIds.clear();
      _quickAccessController.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    });
    _requestQuickAccessFocus();
  }

  void _requestQuickAccessFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_quickAccessVisible) return;
      _quickAccessFocus.requestFocus();
      _quickAccessController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _quickAccessController.text.length,
      );
    });
  }

  /// Closes the overlay. `restoreFocus` is false when the close is caused by
  /// focus moving elsewhere, so the overlay does not steal focus back.
  void _closeQuickAccess({bool restoreFocus = true}) {
    if (_quickAccessVisible) {
      setState(() {
        _quickAccessVisible = false;
        _quickAccessMode = _QuickAccessMode.command;
        _quickAccessIndex = 0;
        _quickAccessError = null;
        _quickAccessErrorDialog = null;
        _quickAccessRemovedIds.clear();
      });
      _quickAccessFocus.unfocus();
    }
    if (restoreFocus) {
      _focus.requestFocus();
      // When the close comes from a pointer tap, the focused filter field is
      // removed in the same frame and Flutter can move primary focus back to
      // the enclosing scope. Re-assert the editor focus after the rebuild so
      // both Escape and row clicks leave the caret ready for typing.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_quickAccessVisible) _focus.requestFocus();
      });
    }
  }

  /// Shows the modal error report for a command that could not run.
  ///
  /// Upstream `toCommandPick.accept` catches the rejected
  /// `commandService.executeCommand` call and calls
  /// `dialogService.error(localize('canNotRun', ...), toErrorMessage(error))`;
  /// the dialog is modal (the picker keeps its state behind it) and the port
  /// mirrors that inside the editor overlay.
  void _showQuickAccessErrorDialog(String message, String? detail) {
    setState(() {
      _quickAccessErrorDialog = (message: message, detail: detail);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _quickAccessErrorDialog == null) return;
      _quickAccessErrorDialogFocus.requestFocus();
    });
  }

  /// Dismisses the modal error report and hands focus back to the palette
  /// filter, like upstream closing a `dialogService.error` dialog.
  void _dismissQuickAccessErrorDialog() {
    if (_quickAccessErrorDialog == null) {
      return;
    }
    setState(() => _quickAccessErrorDialog = null);
    if (!_quickAccessVisible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_quickAccessVisible) return;
      _quickAccessFocus.requestFocus();
    });
  }

  void _onQuickAccessFocusChanged() {
    if (!mounted || !_quickAccessVisible) return;
    // The modal error report owns focus while it is open; losing the filter
    // focus to it is not a picker dismissal.
    if (_quickAccessErrorDialog != null) return;
    if (_quickAccessFocus.hasFocus) return;
    // Focus moved to the editor or another widget: close like a Monaco quick
    // input. If the tap landed on a non-focusable area, primary focus falls
    // back to the enclosing scope; in that case hand focus back to the editor.
    // When another widget took focus, leave it there.
    final FocusNode? primary = FocusManager.instance.primaryFocus;
    final bool lostToScope = primary == null || primary is FocusScopeNode;
    _closeQuickAccess(restoreFocus: lostToScope);
  }

  void _onQuickAccessChanged(String value) {
    // `src/vs/platform/quickinput/browser/quickAccess.ts` `registerPicker
    // Listeners.onDidChangeValue`: whenever the typed value resolves to a
    // different provider, the picker is re-created for that provider with the
    // remainder as its filter. `?` selects the default provider (quick help);
    // `:` / `@` switch to Go to Line / Go to Symbol; `>` is the command
    // provider's own prefix and stays part of the raw value (upstream
    // `filterValue` strips it for filtering only).
    // `?` is `HelpQuickAccessProvider.PREFIX`; the registry has no `?`
    // descriptor (help is the default provider), so it stays explicit.
    if (value.startsWith('?')) {
      _openQuickHelp(query: value.substring(1));
      return;
    }
    // The `>` command prefix is the command picker's own prefix and stays part
    // of the raw value (its `filterValue` strips it for filtering only), so it
    // never switches providers.
    if (value.startsWith('>')) {
      if (_quickAccessMode != _QuickAccessMode.command) {
        _openQuickCommand();
        return;
      }
    } else {
      final String providerPrefix = quickAccessProviderPrefix(value);
      if (providerPrefix.isNotEmpty) {
        _switchToQuickAccessProvider(
          providerPrefix,
          value.substring(providerPrefix.length),
        );
        return;
      }
    }
    setState(() {
      _quickAccessIndex = 0;
      _quickAccessError = null;
      _quickAccessErrorDialog = null;
      _quickAccessRemovedIds.clear();
    });
  }

  /// Closes quick access and opens the overlay that owns [prefix].
  ///
  /// `quickAccessProviderPrefix(value)` resolves the prefix with upstream
  /// `QuickAccessRegistry.getQuickAccessProvider` rules (longest registered
  /// prefix wins), so `::` reaches the Go to Offset provider
  /// (`standaloneGotoLineQuickAccess.ts` registers the goto-line provider twice,
  /// for `GO_TO_LINE_PREFIX` `:` and `GO_TO_OFFSET_PREFIX` `::`).
  void _switchToQuickAccessProvider(String prefix, String query) {
    _closeQuickAccess(restoreFocus: false);
    switch (prefix) {
      case gotoLinePrefix:
        _openGotoLine(initialText: query.isEmpty ? null : query);
        return;
      case gotoLineOffsetPrefix:
        // Upstream's provider keeps the offset prefix in the picker value and
        // strips only one `:` (`updatePickerAndEditor`'s
        // `picker.value.trim().substring(GO_TO_LINE_PREFIX.length)`), so the
        // remainder must be typed after `::` for `parsePosition` to see it in
        // offset mode. `GotoOffsetAction` opens the picker with `::` alone.
        _openGotoLine(
          initialText: query.isEmpty ? gotoLineOffsetPrefix : prefix + query,
        );
        return;
      case '@':
        unawaited(_openSymbolPicker(initialQuery: query));
        return;
    }
  }

  /// The provider prefix [value] resolves to, mirroring
  /// `QuickAccessRegistry.getQuickAccessProvider(value, context)`: the longest
  /// registered provider prefix the value starts with, or `''` (the default
  /// provider) when none matches.
  ///
  /// This is what `registerPickerListeners`'s `onDidChangeValue` compares to
  /// decide whether the picker has to be re-created for another provider.
  String quickAccessProviderPrefix(String value) =>
      QuickAccessRegistry.standalone
          .providerForValue(value, _quickAccessContext())
          ?.prefix ??
      '';

  /// Filter value seen by the active provider.
  ///
  /// Mirrors upstream `picker.filterValue`, which strips the provider prefix:
  /// the command provider's `>` is not part of the command filter.
  String get _quickAccessFilterText {
    final String raw = _quickAccessController.text;
    if (_quickAccessMode == _QuickAccessMode.command && raw.startsWith('>')) {
      return raw.substring(1);
    }
    // Help mode is opened by `?` with the remainder already stripped, but a `?`
    // typed into help mode appends to the filter, so strip it here too.
    if (_quickAccessMode == _QuickAccessMode.help && raw.startsWith('?')) {
      return raw.substring(1);
    }
    return raw;
  }

  /// Every command the controller registered (metadata descriptors) plus the
  /// editor UI actions that the widget dispatches itself.
  ///
  /// Mirrors upstream `AbstractEditorCommandsQuickAccessProvider.
  /// getCodeEditorCommandPicks`, which asks the focused editor for its
  /// *supported* actions: only commands with a present handler and a satisfied
  /// precondition are listed, so unregistered commands never appear.
  List<MonacoCommandMetadata> _quickAccessCandidates() {
    // A running show-exclude-options pick lists exactly its rows (upstream's
    // own `IQuickInputService.pick(options)` list) instead of every command.
    final List<MonacoCommandMetadata>? override = _quickAccessEntriesOverride;
    if (override != null) return List<MonacoCommandMetadata>.of(override);
    final MonacoCommandCatalog catalog = MonacoCommandCatalog.builtIn;
    final List<MonacoCommandMetadata> all = <MonacoCommandMetadata>[];
    final Set<String> seen = <String>{};
    void add(MonacoCommandMetadata? descriptor) {
      if (descriptor != null && seen.add(descriptor.id)) all.add(descriptor);
    }

    for (final MonacoCommandMetadata descriptor
        in _controller.commandMetadata) {
      add(descriptor);
    }
    for (final String id in MonacoQuickAccessCommands.uiActionIds) {
      add(catalog.metadataFor(id));
    }
    return all;
  }

  /// Rows of the command provider (including upstream's group separators).
  List<MonacoCommandQuickPick> _quickAccessCommandPicks() {
    final Set<String> availableIds = <String>{
      ..._controller.registeredCommandIds,
      ...MonacoQuickAccessCommands.uiActionIds,
    };
    final List<MonacoCommandMetadata> candidates =
        MonacoCommandCatalog.availableCommands(
          _quickAccessCandidates(),
          availableIds: availableIds,
          context: _quickAccessContext(),
        );
    final List<MonacoCommandQuickPick> rows = MonacoCommandCatalog.builtIn
        .quickAccessEntries(
          _quickAccessFilterText,
          candidates: candidates,
          history: _commandHistory,
          suggestedCommandIds: widget.suggestedCommandIds,
        );
    // Upstream `TriggerAction.REMOVE_ITEM` takes the triggered pick out of the
    // open picker; the port rebuilds the rows on every frame, so removed ids
    // are filtered out until the filter changes.
    if (_quickAccessRemovedIds.isEmpty) return rows;
    return <MonacoCommandQuickPick>[
      for (final MonacoCommandQuickPick pick in rows)
        if (pick.descriptor == null ||
            !_quickAccessRemovedIds.contains(pick.descriptor!.id))
          pick,
    ];
  }

  /// Rows of the `?` help provider, which lists quick access providers.
  ///
  /// Mirrors `HelpQuickAccessProvider.getQuickAccessProviders`: providers
  /// sorted by prefix and flattened over their help entries. Typing filters
  /// them by prefix/description (port adaptation of upstream's prefix-only
  /// provider list).
  List<QuickAccessHelpPick> _quickAccessHelpPicks() {
    final List<QuickAccessHelpPick> all = QuickAccessRegistry.standalone
        .helpPicks(_quickAccessContext());
    final String query = _quickAccessFilterText.trim().toLowerCase();
    if (query.isEmpty) return all;
    return <QuickAccessHelpPick>[
      for (final QuickAccessHelpPick pick in all)
        if (pick.label.toLowerCase().contains(query) ||
            pick.prefix.toLowerCase().contains(query) ||
            pick.description.toLowerCase().contains(query))
          pick,
    ];
  }

  /// Number of selectable rows (separators are not selectable).
  int get _quickAccessVisibleCount {
    if (_quickAccessMode == _QuickAccessMode.help) {
      return _quickAccessHelpPicks().length;
    }
    return _quickAccessCommandPicks()
        .where((MonacoCommandQuickPick pick) => pick.descriptor != null)
        .length;
  }

  /// List row index of the [selectionIndex]th selectable row.
  int _quickAccessRowIndexForSelection(int selectionIndex) {
    if (_quickAccessMode == _QuickAccessMode.help) return selectionIndex;
    final List<MonacoCommandQuickPick> picks = _quickAccessCommandPicks();
    int selectable = 0;
    for (int i = 0; i < picks.length; i++) {
      if (picks[i].descriptor == null) continue;
      if (selectable == selectionIndex) return i;
      selectable++;
    }
    return 0;
  }

  int _selectedQuickAccessIndex(int count) {
    if (count <= 0) return 0;
    return _quickAccessIndex.clamp(0, count - 1);
  }

  void _moveQuickAccess(int step) {
    final int count = _quickAccessVisibleCount;
    if (count == 0) return;
    final int current = _selectedQuickAccessIndex(count);
    final int next = (current + step + count) % count;
    setState(() {
      _quickAccessIndex = next;
      _quickAccessError = null;
    });
    _revealQuickAccessIndex(_quickAccessRowIndexForSelection(next));
  }

  void _revealQuickAccessIndex(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_quickAccessScrollController.hasClients) return;
      final ScrollPosition position = _quickAccessScrollController.position;
      final double top = index * _quickAccessItemExtent;
      final double bottom = top + _quickAccessItemExtent;
      final double viewport = position.viewportDimension;
      double? target;
      if (top < position.pixels) {
        target = top;
      } else if (bottom > position.pixels + viewport) {
        target = bottom - viewport;
      }
      if (target != null) {
        _quickAccessScrollController.jumpTo(
          target.clamp(position.minScrollExtent, position.maxScrollExtent),
        );
      }
    });
  }

  void _acceptQuickAccess() {
    if (_quickAccessMode == _QuickAccessMode.help) {
      final List<QuickAccessHelpPick> picks = _quickAccessHelpPicks();
      if (picks.isEmpty) return;
      _openQuickAccessProvider(picks[_selectedQuickAccessIndex(picks.length)]);
      return;
    }
    final List<MonacoCommandQuickPick> picks = _quickAccessCommandPicks();
    final List<MonacoCommandMetadata> commands = <MonacoCommandMetadata>[
      for (final MonacoCommandQuickPick pick in picks)
        if (pick.descriptor != null) pick.descriptor!,
    ];
    if (commands.isEmpty) return;
    _runQuickAccessCommand(
      commands[_selectedQuickAccessIndex(commands.length)],
    );
  }

  /// Opens the provider of a `?` help row, mirroring
  /// `quickAccess.show(item.prefix, { preserveValue: true })`.
  void _openQuickAccessProvider(QuickAccessHelpPick pick) {
    switch (pick.prefix) {
      case '>':
        _openQuickCommand();
        return;
      case ':':
        _closeQuickAccess(restoreFocus: false);
        _openGotoLine();
        return;
      case gotoLineOffsetPrefix:
        // `GotoOffsetAction.run` shows the picker with `GO_TO_OFFSET_PREFIX`:
        // accepting the `::` help row opens Go to Offset, not Go to Line.
        _closeQuickAccess(restoreFocus: false);
        _openGotoLine(initialText: gotoLineOffsetPrefix);
        return;
      case '@':
        _closeQuickAccess(restoreFocus: false);
        unawaited(_openSymbolPicker());
        return;
      case '':
        // The default provider is quick help itself; accepting it keeps the
        // help picker open, like upstream reopening the same provider.
        _openQuickHelp();
        return;
      default:
        _closeQuickAccess();
    }
  }

  void _runQuickAccessCommand(MonacoCommandMetadata descriptor) {
    final String id = descriptor.id;
    if (id == MonacoQuickAccessCommands.quickCommand) {
      _openQuickCommand();
      return;
    }
    if (id == MonacoQuickAccessCommands.quickHelp) {
      _openQuickHelp();
      return;
    }
    // Upstream `AbstractCommandsQuickAccessProvider.toCommandPick.accept`
    // pushes the MRU entry before running the command, whichever path runs it.
    _commandHistory.push(id);
    if (_runEditorUiAction(id)) {
      _announceCommand(id);
      _closeQuickAccess();
      return;
    }
    bool ran = false;
    String? errorDetail;
    try {
      ran = _controller.executeCommand(id);
    } catch (error) {
      // Upstream `toCommandPick.accept` catches the rejected promise and
      // reports it through `dialogService.error(..., toErrorMessage(error))`.
      errorDetail = error.toString();
    }
    if (!ran) {
      // Upstream surfaces an error for a command that disappeared or is
      // blocked; keep the palette open and explain instead of closing with no
      // feedback.
      final String inlineError =
          '无法执行命令：${descriptor.title}（${descriptor.id}）';
      setState(() {
        _quickAccessError = inlineError;
      });
      // `localize('canNotRun', "Command '{0}' resulted in an error")` plus the
      // error message; an unavailable command has no error object, so the
      // detail says why the handler refused it.
      _showQuickAccessErrorDialog(
        '命令“${descriptor.title}”执行失败',
        errorDetail ?? '命令 ${descriptor.id} 未注册或当前上下文不满足执行条件。',
      );
      return;
    }
    _announceCommand(id);
    _closeQuickAccess();
  }

  /// Recently-used row remove button (`toCommandPick.trigger`).
  ///
  /// Upstream removes the MRU entry (`commandsHistory.remove`) and returns
  /// `TriggerAction.REMOVE_ITEM`, so the command is not run and the row
  /// disappears from the open picker.
  void _removeQuickAccessRecentlyUsed(String commandId) {
    _commandHistory.remove(commandId);
    setState(() {
      _quickAccessRemovedIds.add(commandId);
      _quickAccessError = null;
    });
  }

  // -------------------------------------------------------------------------
  // Drop/paste chooser (`contrib/dropOrPasteInto`)
  // -------------------------------------------------------------------------

  /// Listens for selector changes so the chooser overlay rebuilds.
  void _attachDropSelectorListener() {
    _dropSelectorListener = _dropController.addSelectorListener(
      _onDropSelectorChanged,
    );
    _dropPasteSelector = _dropController.selector;
  }

  void _detachDropSelectorListener() {
    final void Function()? listener = _dropSelectorListener;
    _dropSelectorListener = null;
    listener?.call();
  }

  void _onDropSelectorChanged() {
    if (!mounted) return;
    setState(() => _dropPasteSelector = _dropController.selector);
    if (_dropPasteSelector == null) {
      // `PostEditWidget` calls `editor.focus()` when the chooser hides; move
      // focus back once the panel is gone.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _dropPasteSelector == null) _focus.requestFocus();
      });
    }
  }

  void _selectDropPasteEdit(int index) {
    unawaited(_dropController.selectSelectorItem(index));
  }

  void _dismissDropPasteSelector() {
    _dropController.clearWidgets();
  }

  double _dropPasteSelectorLeft(double maxWidth) {
    final Position caret = _controller.primarySelection.getPosition();
    final double charWidth = _metrics.charWidth <= 0 ? 8.0 : _metrics.charWidth;
    final double left = charWidth * (caret.column - 1) - _scroll.scrollLeft;
    return left.clamp(8.0, math.max(8.0, maxWidth - 440.0));
  }

  double _dropPasteSelectorTop(double maxHeight) {
    final Position caret = _controller.primarySelection.getPosition();
    final ViewLayout layout = _viewLayout();
    final int viewLine = _clampViewLine(caret.lineNumber);
    final double top =
        layout.lineTop(viewLine) - _scroll.scrollTop + layout.lineHeight + 4;
    return top.clamp(8.0, math.max(8.0, maxHeight - 48.0));
  }

  DropPasteSelectorColors _dropPasteSelectorColors() => DropPasteSelectorColors(
    background: _theme.color(
      'editorWidget.background',
      fallback: _theme.colors.background,
    ),
    foreground: _theme.color(
      'editorWidget.foreground',
      fallback: _theme.colors.foreground,
    ),
    description: _theme.color(
      'descriptionForeground',
      fallback: _theme.colors.foreground.withValues(alpha: 0.7),
    ),
    activeBackground: _theme.color(
      'editorSuggestWidget.selectedBackground',
      fallback: const Color(0xFF094771),
    ),
    activeForeground: _theme.color(
      'list.activeSelectionForeground',
      fallback: _theme.colors.foreground,
    ),
    border: _theme.color(
      'editorWidget.border',
      fallback: const Color(0xFF454545),
    ),
  );

  /// Handles a plain-string drop received by this widget's
  /// `DragTarget<String>`.
  ///
  /// `MonacoEditorView` defers plain strings to an ancestor `DragTarget<String>`
  /// (see its `_ancestorDragTargetHandlesStrings`), and this widget keeps the
  /// port's documented "drop at the caret" behaviour there (a plain
  /// `DragTargetDetails` carries the feedback offset, not the pointer). The
  /// payload still runs through the shared provider registry, so several
  /// providers open the "Drop as…" chooser; richer payloads (`Uri`, MIME maps,
  /// `EditorDataTransfer`) are handled by the inner view at the pointer.
  void _handleStringDrop(String data) {
    if (data.isEmpty) return;
    final EditorDataTransfer? transfer = EditorDataTransfer.tryFrom(data);
    if (transfer == null || transfer.isEmpty) return;
    if (!widget.dropIntoEditorEnabled) {
      _controller.executeCommand('editor.action.dropText', data);
      return;
    }
    if (_controller.readOnly) {
      _controller.reportReadOnlyEditAttempt();
      return;
    }
    final Position position = _controller.selections.isNotEmpty
        ? _controller.primarySelection.getPosition()
        : const Position(1, 1);
    _focus.requestFocus();
    // `dropIntoEditorController.ts`: `_dropProgressManager.showWhile(position,
    // "Running drop handlers. Click to cancel", p, {cancel: () =>
    // p.cancel()})` — the drop widget's X cancels the resolving drop, which
    // is the port's `DropIntoEditorController.cancelPending()`.
    unawaited(
      _dropProgressManager
          .showWhile<DropOrPasteEditResult>(
            position: position,
            title: BuiltInInlineProgress.dropIntoEditorTitle,
            onCancel: _dropController.cancelPending,
            future: _dropController.dropAt(
              controller: _controller,
              position: position,
              dataTransfer: transfer,
            ),
          )
          .then<void>((DropOrPasteEditResult _) {}),
    );
  }

  /// Upstream `editor.action.pasteAs` / `editor.action.pasteAsText`
  /// (`copyPasteContribution.ts`).
  ///
  /// The clipboard only exposes `text/plain` on every Flutter platform, so a
  /// host that needs richer MIME types (for example `text/html` for
  /// `PasteHtmlProvider`) passes an [EditorDataTransfer] as the command
  /// argument. Upstream's `args` schema (`{kind}` / `{preferences}`) is also
  /// accepted.
  Future<void> _pasteAs(PastePreference? preference, Object? argument) async {
    EditorDataTransfer? transfer;
    if (argument is EditorDataTransfer) transfer = argument;
    if (argument is Map) {
      final Object? data = argument['dataTransfer'] ?? argument['data'];
      if (data != null) transfer = EditorDataTransfer.tryFrom(data);
    }
    if (transfer == null) {
      final ClipboardData? clipboardData = await Clipboard.getData(
        Clipboard.kTextPlain,
      );
      final String? text = clipboardData?.text;
      if (text == null) return;
      transfer = EditorDataTransfer.text(text);
    }
    if (!mounted) return;
    // `CopyPasteController.pasteAs`: the controller focuses the editor first.
    _focus.requestFocus();
    // `copyPasteController.ts`: `_pasteProgressManager.showWhile(
    // selections[0].getEndPosition(), "Running paste handlers. Click to
    // cancel and do basic paste", p, {cancel: () => p.cancel()})` — the X
    // cancels the resolving paste operation.
    final Position pasteEnd = _controller.selections.isNotEmpty
        ? _controller.primarySelection.getEndPosition()
        : const Position(1, 1);
    await _pasteProgressManager.showWhile<DropOrPasteEditResult>(
      position: pasteEnd,
      title: BuiltInInlineProgress.pasteIntoEditorTitle,
      onCancel: _dropController.cancelPending,
      future: _dropController.pasteAs(
        controller: _controller,
        dataTransfer: transfer,
        preference: preference,
      ),
    );
  }

  PastePreference? _pasteAsPreferenceFromArgument(Object? argument) {
    if (argument is PastePreference) return argument;
    if (argument is Map) {
      final Object? kind = argument['kind'];
      if (kind is String) return PastePreference.only(kind);
      final Object? preferences = argument['preferences'];
      if (preferences is Iterable) {
        return PastePreference.preferences(<String>[
          for (final Object? value in preferences) value.toString(),
        ]);
      }
    }
    return null;
  }

  /// Runs an action that belongs to the editor view rather than to the
  /// controller (the controller has no provider registry or overlay state).
  /// Returns whether [id] was one of those actions.
  bool _runEditorUiAction(String id, [Object? argument]) {
    switch (id) {
      case MonacoQuickAccessCommands.showLensesInCurrentLine:
        unawaited(_openCodeLensPicker());
        return true;
      case MonacoQuickAccessCommands.openLink:
        _openLinkAtCaret();
        return true;
      case MonacoQuickAccessCommands.triggerParameterHints:
        _invokeSignatureHelpExplicitly();
        return true;
      case MonacoQuickAccessCommands.closeParameterHints:
        _hideSignatureHelp();
        return true;
      case MonacoQuickAccessCommands.showPrevParameterHint:
        _cycleSignature(-1);
        return true;
      case MonacoQuickAccessCommands.showNextParameterHint:
        _cycleSignature(1);
        return true;
      case MonacoQuickAccessCommands.quickFix:
        unawaited(_openCodeActionPicker());
        return true;
      case MonacoQuickAccessCommands.refactor:
        unawaited(_openCodeActionPicker(onlyKind: 'refactor'));
        return true;
      case MonacoQuickAccessCommands.sourceAction:
        unawaited(
          _openCodeActionPicker(onlyKind: 'source', includeSourceActions: true),
        );
        return true;
      case MonacoQuickAccessCommands.organizeImports:
        unawaited(_organizeImports());
        return true;
      // `contrib/dropOrPasteInto` paste-as / chooser commands.
      case MonacoDropOrPasteCommands.pasteAs:
        unawaited(_pasteAs(_pasteAsPreferenceFromArgument(argument), argument));
        return true;
      case MonacoDropOrPasteCommands.pasteAsText:
        unawaited(
          _pasteAs(
            const PastePreference.provider(
              DefaultTextPasteOrDropEditProvider.providerId,
            ),
            argument,
          ),
        );
        return true;
      case MonacoDropOrPasteCommands.changePasteType:
        // `editor.changePasteType`: only meaningful while the paste chooser is
        // (or was) open; a false return lets a keybinding fall through.
        return _dropController.changePasteType();
      case MonacoDropOrPasteCommands.changeDropType:
        return _dropController.changeDropType();
      case MonacoDropOrPasteCommands.hidePasteWidget:
      case MonacoDropOrPasteCommands.hideDropWidget:
        return _dropController.clearWidgets();
      default:
        return false;
    }
  }

  KeyEventResult _handleQuickAccessKey(KeyEvent event) {
    if (event is! KeyDownEvent || !_quickAccessVisible) {
      return KeyEventResult.ignored;
    }
    // While the modal error report is open it swallows the palette keys:
    // Escape/Enter/OK close it, everything else stays inert (upstream's
    // dialog is modal).
    if (_quickAccessErrorDialog != null) {
      if (event.logicalKey == LogicalKeyboardKey.escape ||
          event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter) {
        _dismissQuickAccessErrorDialog();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _closeQuickAccess();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveQuickAccess(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveQuickAccess(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _acceptQuickAccess();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _buildQuickAccessOverlay() {
    if (!_quickAccessVisible) return const SizedBox.shrink();
    final bool commandMode = _quickAccessMode == _QuickAccessMode.command;
    final String modeKey = commandMode ? 'quick-command' : 'quick-help';
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final Color errorColor = _theme.color(
      'errorForeground',
      fallback: const Color(0xFFF48771),
    );
    // Command mode renders the command provider rows (commands + separators);
    // help mode renders the quick access provider rows (`?` provider).
    final List<MonacoCommandQuickPick> commandPicks = commandMode
        ? _quickAccessCommandPicks()
        : const <MonacoCommandQuickPick>[];
    final List<QuickAccessHelpPick> helpPicks = commandMode
        ? const <QuickAccessHelpPick>[]
        : _quickAccessHelpPicks();
    final bool hasRows = commandMode
        ? commandPicks.isNotEmpty
        : helpPicks.isNotEmpty;
    final int visibleCount = commandMode
        ? commandPicks
              .where((MonacoCommandQuickPick pick) => pick.descriptor != null)
              .length
        : helpPicks.length;
    final int selectedIndex = _selectedQuickAccessIndex(visibleCount);
    final int selectedRow = commandMode
        ? _quickAccessRowIndexForSelection(selectedIndex)
        : selectedIndex;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: ValueKey<String>('monaco-$modeKey'),
            width: _quickAccessWidth,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: ListenableBuilder(
                    listenable: _quickAccessFocus,
                    builder: (BuildContext context, Widget? child) {
                      final bool focused = _quickAccessFocus.hasFocus;
                      return Container(
                        height: 26,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: focused
                                  ? focusColor
                                  : fg.withValues(alpha: 0.15),
                              width: focused ? 1.5 : 1,
                            ),
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Text(
                              commandMode ? '>' : '?',
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.65),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Stack(
                                alignment: Alignment.centerLeft,
                                children: <Widget>[
                                  if (_quickAccessController.text.isEmpty)
                                    IgnorePointer(
                                      child: Text(
                                        commandMode ? '输入命令名称' : '筛选帮助',
                                        style: TextStyle(
                                          color: fg.withValues(alpha: 0.4),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  EditableText(
                                    key: ValueKey<String>(
                                      'monaco-$modeKey-input',
                                    ),
                                    controller: _quickAccessController,
                                    focusNode: _quickAccessFocus,
                                    style: TextStyle(color: fg, fontSize: 12),
                                    cursorColor: fg,
                                    backgroundCursorColor: fg,
                                    onChanged: _onQuickAccessChanged,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (_quickAccessError != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _quickAccessError!,
                        key: const ValueKey<String>(
                          'monaco-quick-access-error',
                        ),
                        style: TextStyle(color: errorColor, fontSize: 12),
                      ),
                    ),
                  ),
                if (!hasRows)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        commandMode ? '无匹配命令' : '无匹配快速访问提供器',
                        key: ValueKey<String>('monaco-$modeKey-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxHeight: _quickAccessMaxListHeight,
                    ),
                    child: ListView.builder(
                      key: ValueKey<String>('monaco-$modeKey-list'),
                      controller: _quickAccessScrollController,
                      shrinkWrap: true,
                      itemExtent: _quickAccessItemExtent,
                      itemCount: commandMode
                          ? commandPicks.length
                          : helpPicks.length,
                      itemBuilder: (BuildContext context, int index) =>
                          commandMode
                          ? _buildQuickAccessCommandRow(
                              commandPicks,
                              index,
                              selectedRow,
                              modeKey,
                            )
                          : _buildQuickHelpRow(
                              helpPicks,
                              index,
                              selectedRow,
                              modeKey,
                            ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          commandMode ? '输入 ? 打开快速帮助' : '快速帮助（快速访问提供器）',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: fg.withValues(alpha: 0.45),
                            fontSize: 11,
                          ),
                        ),
                      ),
                      Text(
                        '↑↓ 选择 · Enter 执行 · Esc 关闭',
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.45),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickAccessCommandRow(
    List<MonacoCommandQuickPick> picks,
    int index,
    int selectedRow,
    String modeKey,
  ) {
    final MonacoCommandQuickPick pick = picks[index];
    final Color fg = _theme.colors.foreground;
    final Color highlight = _theme.color(
      'editorSuggestWidget.highlightForeground',
      fallback: const Color(0xFF18A3FF),
    );
    if (pick.isSeparator) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            pick.separatorLabel!,
            key: ValueKey<String>('monaco-$modeKey-separator-$index'),
            style: TextStyle(
              color: fg.withValues(alpha: 0.45),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    final MonacoCommandMetadata descriptor = pick.descriptor!;
    final bool selected = index == selectedRow;
    final String secondary = pick.detail ?? descriptor.category;
    final String? shortcut = _quickAccessKeybindingLabel(descriptor);
    final Color foreground = selected ? _menuSelectedForeground : fg;
    final bool isRecentlyUsed = _commandHistory.peek(descriptor.id) != null;
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: shortcut == null
          ? '${descriptor.title}，${descriptor.category}'
          : '${descriptor.title}，${descriptor.category}，$shortcut',
      // `excludeSemantics` hides the row button's own semantics; upstream's
      // picker exposes each button as a labelled action, so the remove action
      // is offered on the row node itself.
      customSemanticsActions: isRecentlyUsed
          ? <CustomSemanticsAction, VoidCallback>{
              const CustomSemanticsAction(
                label: quickCommandRemoveTooltip,
              ): () =>
                  _removeQuickAccessRecentlyUsed(descriptor.id),
            }
          : null,
      child: GestureDetector(
        key: ValueKey<String>('monaco-$modeKey-item-${descriptor.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _runQuickAccessCommand(descriptor),
        child: Container(
          color: selected ? _selectedWidgetBackground : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: _buildQuickAccessLabel(
                        descriptor.title,
                        pick.labelHighlights,
                        foreground,
                        highlight,
                        key: ValueKey<String>(
                          'monaco-$modeKey-label-${descriptor.id}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        secondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg.withValues(alpha: selected ? 0.7 : 0.45),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (shortcut != null) ...<Widget>[
                const SizedBox(width: 8),
                _buildQuickAccessShortcut(shortcut, modeKey, descriptor.id, fg),
              ],
              // Upstream `toCommandPick` appends the "Remove from Recently
              // Used" button to every pick that has a MRU entry
              // (`isInHistory`), as the last button of the row.
              if (isRecentlyUsed)
                QuickCommandRemoveButton(
                  key: quickCommandRemoveButtonKey(descriptor.id),
                  color: fg.withValues(alpha: selected ? 0.85 : 0.6),
                  onPressed: () =>
                      _removeQuickAccessRecentlyUsed(descriptor.id),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Label with upstream `highlights.label` match ranges rendered highlighted.
  Widget _buildQuickAccessLabel(
    String text,
    List<MonacoCommandMatch> matches,
    Color color,
    Color highlightColor, {
    Key? key,
  }) {
    final TextStyle base = TextStyle(color: color, fontSize: 13);
    if (matches.isEmpty) {
      return Text(
        text,
        key: key,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: base,
      );
    }
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final MonacoCommandMatch match in matches) {
      final int start = match.start.clamp(0, text.length);
      final int end = match.end.clamp(start, text.length);
      if (start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(color: highlightColor, fontWeight: FontWeight.w600),
        ),
      );
      cursor = end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(
      TextSpan(children: spans),
      key: key,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base,
    );
  }

  Widget _buildQuickAccessShortcut(
    String shortcut,
    String modeKey,
    String id,
    Color fg,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        shortcut,
        key: ValueKey<String>('monaco-$modeKey-shortcut-$id'),
        style: TextStyle(color: fg.withValues(alpha: 0.75), fontSize: 11),
      ),
    );
  }

  /// One `Image.network` row per image of [contents], below the text row
  /// (upstream renders the `<img>` inline; the port composites pixels as
  /// their own rows because `Text.rich` cannot paint images).
  List<Widget> _hoverImageRowsFor(String contents, TextStyle textStyle) {
    final List<({String alt, String src})> images = _hoverImagesFor(contents);
    if (images.isEmpty) return const <Widget>[];
    return <Widget>[
      for (final ({String alt, String src}) image in images)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Image.network(
            image.src,
            // The alt text is the accessible label (upstream `getAccessibleContent`
            // for an image contributes the alt text).
            semanticLabel: image.alt.isEmpty ? null : image.alt,
            fit: BoxFit.contain,
            errorBuilder: (BuildContext context, Object error, StackTrace? stackTrace) =>
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    image.alt.isEmpty ? image.src : image.alt,
                    style: textStyle,
                  ),
                ),
          ),
        ),
    ];
  }

  /// One row of the `?` quick help provider list.
  Widget _buildQuickHelpRow(
    List<QuickAccessHelpPick> picks,
    int index,
    int selectedRow,
    String modeKey,
  ) {
    final QuickAccessHelpPick pick = picks[index];
    final bool selected = index == selectedRow;
    final Color fg = _theme.colors.foreground;
    final Color foreground = selected ? _menuSelectedForeground : fg;
    final String rowKey = pick.prefix.isEmpty ? 'default' : pick.prefix;
    final String? shortcut = pick.commandId == null
        ? null
        : _quickAccessKeybindingLabelForId(pick.commandId!);
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: shortcut == null
          ? '${pick.label}，${pick.description}'
          : '${pick.label}，${pick.description}，$shortcut',
      child: GestureDetector(
        key: ValueKey<String>('monaco-$modeKey-item-$rowKey'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _openQuickAccessProvider(pick),
        child: Container(
          color: selected ? _selectedWidgetBackground : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 28,
                child: Text(
                  pick.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        pick.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: foreground, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        pick.prefix.isEmpty ? '默认提供器' : '前缀 ${pick.prefix}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: fg.withValues(alpha: selected ? 0.7 : 0.45),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (shortcut != null) ...<Widget>[
                const SizedBox(width: 8),
                _buildQuickAccessShortcut(shortcut, modeKey, rowKey, fg),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openGotoLine({String? initialText}) {
    final int line = _controller.primarySelection.getPosition().lineNumber;
    final String text = initialText ?? '$line';
    _gotoLineController.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    _gotoLineSavedViewState = saveViewState();
    setState(() {
      _gotoLineVisible = true;
      _gotoLinePreview = null;
    });
    _updateGotoLinePreview();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _gotoLineFocus.requestFocus();
      _gotoLineController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _gotoLineController.text.length,
      );
    });
  }

  void _closeGotoLine({bool restoreView = false}) {
    if (!_gotoLineVisible) return;
    final MonacoEditorViewState? saved = _gotoLineSavedViewState;
    _gotoLineSavedViewState = null;
    setState(() {
      _gotoLineVisible = false;
      _gotoLinePreview = null;
    });
    if (restoreView && saved != null) restoreViewState(saved);
    _gotoLineFocus.unfocus();
    _focus.requestFocus();
  }

  /// Parses the bar's text exactly like upstream `parsePosition` after the
  /// quick-access prefix was consumed: one leading `:` is the goto-line prefix
  /// (`:line:col`), so `::offset` selects offset mode.
  /// `editorNavigationQuickAccess.ts` saves the editor view state when the
  /// picker opens and restores it when the picker is cancelled (Esc).
  MonacoEditorViewState? _gotoLineSavedViewState;

  GotoLineResult _parseGotoLineText(String text) {
    final String trimmed = text.trim();
    final String value = trimmed.startsWith(':')
        ? trimmed.substring(1)
        : trimmed;
    return GotoLineParser.parse(
      _controller.model,
      value,
      tabSize: _controller.tabSize,
      useZeroBasedOffset: _gotoLinePreferences.useZeroBasedOffset,
    );
  }

  /// Upstream reveals the target range and decorates it while typing. The
  /// viewport reveal is the observable preview here; the picker item prompt
  /// (target line/column or the invalid-input prompt) is rendered below the
  /// input.
  void _updateGotoLinePreview() {
    if (!_gotoLineVisible) return;
    final GotoLineResult result = _parseGotoLineText(_gotoLineController.text);
    if (mounted) {
      setState(() => _gotoLinePreview = result.label);
    }
    // `editorNavigationQuickAccess.ts:147` `revealRangeInCenter`.
    final Range? range = result.range;
    if (range != null) {
      revealRange(range, revealType: MonacoRevealType.center);
    }
  }

  /// Upstream `offsetButton`: toggles `gotoLine.useZeroBasedOffset` and
  /// re-parses the current input.
  void _toggleGotoLineZeroBased() {
    _gotoLinePreferences.useZeroBasedOffset =
        !_gotoLinePreferences.useZeroBasedOffset;
    _updateGotoLinePreview();
  }

  void _submitGotoLine(String text) {
    final GotoLineResult result = _parseGotoLineText(text);
    final Position? target = result.position;
    // Upstream's accept handler returns early for an invalid item: Enter does
    // nothing and the picker stays open.
    if (target == null) return;
    _controller.setSelections(<Selection>[Selection.collapsed(target)]);
    final Range? range = result.range;
    if (range != null) {
      revealRange(range, revealType: MonacoRevealType.center);
    }
    _closeGotoLine();
  }

  Widget _buildGotoLineBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final GotoLineResult gotoResult = _parseGotoLineText(
      _gotoLineController.text,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '转到行',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 280,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '转到行',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-goto-line'),
                      controller: _gotoLineController,
                      focusNode: _gotoLineFocus,
                      style: TextStyle(color: fg, fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: fg.withValues(alpha: 0.15),
                          ),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: focusColor, width: 1.5),
                        ),
                        hintText: '行号[:列]',
                        hintStyle: TextStyle(
                          color: fg.withValues(alpha: 0.4),
                          fontSize: 12,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                      ),
                      onSubmitted: _submitGotoLine,
                    ),
                  ),
                ],
              ),
              if (_gotoLinePreview != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    _gotoLinePreview!,
                    key: const ValueKey<String>('monaco-goto-line-preview'),
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.6),
                      fontSize: 11,
                    ),
                  ),
                ),
              // Upstream `picker.buttons = inOffsetMode ? [offsetButton] : []`:
              // the zero-based toggle is only offered for `::<offset>` input.
              if (gotoResult.inOffsetMode)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      button: true,
                      toggled: _gotoLinePreferences.useZeroBasedOffset,
                      label: '切换 0 基偏移',
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          key: const ValueKey<String>(
                            'monaco-goto-line-zero-based-toggle',
                          ),
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggleGotoLineZeroBased,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: _gotoLinePreferences.useZeroBasedOffset
                                  ? focusColor.withValues(alpha: 0.2)
                                  : fg.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: Text(
                              _gotoLinePreferences.useZeroBasedOffset
                                  ? '0 基偏移：开'
                                  : '0 基偏移：关',
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.8),
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Minimal `IQuickInputService.createInputBox()` for
  /// `MoveToMatchFindAction`: placeholder + validation message. Upstream's
  /// `inputBox.validationMessage` is the line under the input.
  Widget _buildFindGotoMatchBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final FindController? find = _findController;
    final int count = find?.matchesCount ?? 0;
    final String? validation = _findGotoMatchValidation;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '转到匹配',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 360,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '转到匹配',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-find-goto-match'),
                      controller: _findGotoMatchController,
                      focusNode: _findGotoMatchFocus,
                      style: TextStyle(color: fg, fontSize: 12),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: UnderlineInputBorder(
                          borderSide: BorderSide(
                            color: fg.withValues(alpha: 0.15),
                          ),
                        ),
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: focusColor, width: 1.5),
                        ),
                        hintText: '输入数字跳转到指定匹配（1 到 $count）',
                        hintStyle: TextStyle(
                          color: fg.withValues(alpha: 0.4),
                          fontSize: 12,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                      ),
                      onChanged: _updateFindGotoMatch,
                      onSubmitted: _submitFindGotoMatch,
                    ),
                  ),
                ],
              ),
              if (validation != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    validation,
                    key: const ValueKey<String>(
                      'monaco-find-goto-match-validation',
                    ),
                    style: TextStyle(
                      color: _theme.color(
                        'editorError.foreground',
                        fallback: const Color(0xFFE51400),
                      ),
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  KeyEventResult _handleFindKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool mac =
        currentMonacoOperatingSystem() == MonacoOperatingSystem.mac;
    final bool primary = mac ? meta : ctrl;
    if (primary && event.logicalKey == LogicalKeyboardKey.keyF && !alt) {
      _openFind();
      return KeyEventResult.handled;
    }
    // Replace: Ctrl+H on Windows/Linux, Cmd+Alt+F on macOS.
    if ((!mac && ctrl && !alt && event.logicalKey == LogicalKeyboardKey.keyH) ||
        (mac && meta && alt && event.logicalKey == LogicalKeyboardKey.keyF)) {
      _openFind(focusReplace: true);
      return KeyEventResult.handled;
    }
    // Go to line: Ctrl+G on every platform (Cmd+G is Find Next on macOS).
    if (ctrl && !alt && event.logicalKey == LogicalKeyboardKey.keyG) {
      _openGotoLine();
      return KeyEventResult.handled;
    }
    if (mac && meta && event.logicalKey == LogicalKeyboardKey.keyG) {
      if (shift) {
        _findPrevious();
      } else {
        _findNext();
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.f3) {
      // `NextMatchFindAction` / `PreviousMatchFindAction` are F3 / Shift+F3;
      // `NextSelectionMatchFindAction` / `PreviousSelectionMatchFindAction`
      // add the primary modifier (Cmd+F3 on macOS, Ctrl+F3 elsewhere).
      if (primary) {
        _selectionMatchFind(next: !shift);
      } else {
        _matchFind(next: !shift);
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_contextMenuPosition != null) {
        _closeContextMenu();
        return KeyEventResult.handled;
      }
      if (_findGotoMatchVisible) {
        _closeFindGotoMatch();
        return KeyEventResult.handled;
      }
      if (_gotoLineVisible) {
        _closeGotoLine(restoreView: true);
        return KeyEventResult.handled;
      }
      if (_findVisible) {
        _closeFind();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// `FindOptionsWidget` toggles call `this._state.change({ matchCase: ... },
  /// false)` on the *shared* find state, so the multicursor session (which
  /// reads `findState.matchCase`/`wholeWord` for `selectedTextMatchMode:
  /// 'findOptions'`) sees the change. The port keeps the find widget on the
  /// view, so the change is mirrored into the controller
  /// (`setFindSelectionMatchOptions`). Also toggles one find option
  /// (`toggleFindCaseSensitive` / `WholeWord` / `Regex`) and re-runs the
  /// current search, matching the find widget's option buttons.
  void _toggleFindOption({
    bool matchCase = false,
    bool wholeWord = false,
    bool regex = false,
  }) {
    setState(() {
      if (matchCase) _findMatchCase = !_findMatchCase;
      if (wholeWord) _findWholeWord = !_findWholeWord;
      if (regex) _findRegex = !_findRegex;
    });
    _controller.setFindSelectionMatchOptions(
      matchCase: _findMatchCase,
      wholeWord: _findWholeWord,
    );
    _applyFindOptions(selectFirst: true);
  }

  /// `FindOptionsWidget` (`contrib/find/browser/findOptionsWidget.ts`):
  /// the case-sensitive / whole-word / regex toggles shown by
  /// `highlightFindOptions()` for `FindOptionsWidget.POSITION` (top: 10px,
  /// right: 8px) and styled like `.findOptionsWidget` in
  /// `findOptionsWidget.css` (editor widget background/foreground, large
  /// shadow, contrast border).
  Widget _buildFindOptionsWidget() {
    final Color fg = _theme.colors.foreground;
    final Color background = _theme.color(
      'editorWidget.background',
      fallback: _widgetBackground,
    );
    final Color border = _theme.color(
      'contrastBorder',
      fallback: fg.withValues(alpha: 0.15),
    );
    return Material(
      color: background,
      elevation: 8,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        key: const ValueKey<String>('monaco-find-options-widget'),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: border, width: 2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _findButton(
              'Aa',
              () => _toggleFindOption(matchCase: true),
              key: const ValueKey<String>('monaco-find-options-case'),
              active: _findMatchCase,
              semanticLabel: '区分大小写',
            ),
            _findButton(
              '全词',
              () => _toggleFindOption(wholeWord: true),
              key: const ValueKey<String>('monaco-find-options-whole-word'),
              active: _findWholeWord,
              semanticLabel: '全词匹配',
            ),
            _findButton(
              '.*',
              () => _toggleFindOption(regex: true),
              key: const ValueKey<String>('monaco-find-options-regex'),
              active: _findRegex,
              semanticLabel: '使用正则表达式',
            ),
          ],
        ),
      ),
    );
  }

  Widget _findButton(
    String label,
    VoidCallback onTap, {
    Key? key,
    bool active = false,
    String? semanticLabel,
    Widget? icon,
    bool? toggled,
  }) {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Semantics(
      button: true,
      toggled: toggled,
      excludeSemantics: true,
      label: semanticLabel ?? label,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        focusColor: focusColor.withValues(alpha: 0.25),
        hoverColor: fg.withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: active ? _selectedWidgetBackground : null,
            borderRadius: BorderRadius.circular(3),
          ),
          child:
              icon ??
              Text(
                label,
                style: TextStyle(
                  color: fg.withValues(alpha: active ? 0.95 : 0.72),
                  fontSize: 12,
                ),
              ),
        ),
      ),
    );
  }

  Widget _buildFindBar() {
    final FindController? find = _findController;
    final int total = find?.matchCount ?? 0;
    final int current = find?.currentIndex ?? -1;
    final String count = _findSearchController.text.isEmpty
        ? ''
        : (total == 0 ? '无结果' : '${current < 0 ? 0 : current + 1}/$total');
    final bool noResult = _findSearchController.text.isNotEmpty && total == 0;
    final Color fg = _theme.colors.foreground;
    final TextStyle fieldStyle = TextStyle(color: fg, fontSize: 12);
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final InputDecoration decoration = InputDecoration(
      isDense: true,
      border: InputBorder.none,
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: fg.withValues(alpha: 0.15)),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: focusColor, width: 1.5),
      ),
      hintText: '查找',
      hintStyle: TextStyle(color: fg.withValues(alpha: 0.4), fontSize: 12),
      contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '查找',
      child: Material(
        color: _widgetBackground,
        elevation: 2,
        child: Container(
          width: 419,
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('monaco-find-search'),
                      controller: _findSearchController,
                      focusNode: _findFocus,
                      style: fieldStyle,
                      decoration: decoration,
                      onChanged: (_) {
                        _findHistoryIndex = -1;
                        _applyFindOptions(
                          selectFirst: _options.find.findOnType,
                        );
                      },
                      onSubmitted: _onSearchSubmitted,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      count,
                      key: const ValueKey<String>('monaco-find-count'),
                      style: TextStyle(
                        color: noResult
                            ? _theme.color(
                                'editorError.foreground',
                                fallback: const Color(0xFFE51400),
                              )
                            : fg.withValues(alpha: 0.6),
                        fontSize: 11,
                      ),
                    ),
                  ),
                  _findButton(
                    _findReplaceVisible ? '▾' : '▸',
                    () {
                      setState(() => _findReplaceVisible = !_findReplaceVisible);
                      // `isReplaceRevealed` follows the replace row exactly like
                      // upstream's `state.change({ isReplaceRevealed }, …)`.
                      _mirrorFindState();
                    },
                    key: const ValueKey<String>('monaco-find-toggle-replace'),
                    semanticLabel: _findReplaceVisible ? '折叠替换' : '展开替换',
                  ),
                  _findButton('↑', _findPrevious, semanticLabel: '上一个匹配'),
                  _findButton('↓', _findNext, semanticLabel: '下一个匹配'),
                  _findButton('历史', _cycleFindHistory, semanticLabel: '查找历史'),
                  _findButton(
                    '选区',
                    _toggleFindInSelection,
                    active: _findInSelection,
                    semanticLabel: '在选区中查找',
                  ),
                  _findButton(
                    'Aa',
                    () {
                      setState(() => _findMatchCase = !_findMatchCase);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findMatchCase,
                    semanticLabel: '区分大小写',
                  ),
                  _findButton(
                    '全词',
                    () {
                      setState(() => _findWholeWord = !_findWholeWord);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findWholeWord,
                    semanticLabel: '全词匹配',
                  ),
                  _findButton(
                    '.*',
                    () {
                      setState(() => _findRegex = !_findRegex);
                      _applyFindOptions(selectFirst: true);
                    },
                    active: _findRegex,
                    semanticLabel: '使用正则表达式',
                  ),
                  _findButton('×', _closeFind, semanticLabel: '关闭查找'),
                ],
              ),
              if (_findReplaceVisible) ...<Widget>[
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('monaco-find-replace'),
                        controller: _findReplaceController,
                        focusNode: _replaceFocus,
                        style: fieldStyle,
                        decoration: decoration.copyWith(hintText: '替换'),
                        onChanged: (String value) =>
                            _findController?.setReplaceString(value),
                        onSubmitted: _onReplaceSubmitted,
                      ),
                    ),
                    // `findWidget.ts` `_replaceInput =
                    // ContextScopedReplaceInput(...)` -> `replaceInput.ts`
                    // `PreserveCaseToggle` (icon `Codicon.preserveCase`,
                    // title "Preserve Case"): the toggle lives in the replace
                    // input's controls and flips the find state's
                    // `preserveCase` (`onDidOptionChange` ->
                    // `state.change({ preserveCase }, true)`).
                    _findButton(
                      '',
                      _togglePreserveCase,
                      key: const ValueKey<String>('monaco-find-preserve-case'),
                      active: _findPreserveCase,
                      toggled: _findPreserveCase,
                      semanticLabel: '保留大小写',
                      icon: CodiconIcon.byName(
                        'preserve-case',
                        size: 12,
                        color: fg.withValues(
                          alpha: _findPreserveCase ? 0.95 : 0.72,
                        ),
                      ),
                    ),
                    _findButton('替换', _replaceCurrent, semanticLabel: '替换当前'),
                    _findButton('全部', _replaceAll, semanticLabel: '全部替换'),
                    _findButton(
                      '替换历史',
                      _cycleReplaceHistory,
                      semanticLabel: '替换历史',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// `editor.action.quickFix` (Ctrl+.) requests every non-source action;
  /// `editor.action.sourceAction` (context menu "Source Action...") requests
  /// `source` actions explicitly (`CodeActionCommands.SourceAction`).
  Future<void> _openCodeActionPicker({
    String? onlyKind,
    bool includeSourceActions = false,
  }) async {
    final CodeActionService? service = widget.codeActionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_codeActionRequest;
    _codeActionToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _codeActionToken = tokenSource;
    final Selection selection = _controller.primarySelection;
    final List<CodeAction> actions = await service.provideCodeActions(
      controller: _controller,
      range: Range(
        selection.startLineNumber,
        selection.startColumn,
        selection.endLineNumber,
        selection.endColumn,
      ),
      token: tokenSource.token,
      onlyKind: onlyKind,
      includeSourceActions: includeSourceActions,
    );
    if (!mounted || request != _codeActionRequest) return;
    if (tokenSource.token.isCancelled) return;
    // Upstream menu order: fixed group order, then diagnostics / preferred
    // sorting (`compareCodeActions`) with provider order as the tie-breaker.
    final List<CodeAction> sorted = sortCodeActionsForMenu(actions);
    int firstEnabled = 0;
    for (int i = 0; i < sorted.length; i++) {
      if (sorted[i].disabled == null) {
        firstEnabled = i;
        break;
      }
    }
    setState(() {
      _codeActions = sorted;
      _codeActionIndex = firstEnabled;
      _codeActionPreviewIndex = -1;
      _codeActionPickerVisible = true;
    });
  }

  void _hideCodeActionPicker() {
    _codeActionToken?.cancel();
    _codeActionToken = null;
    _codeActionPreviewIndex = -1;
    if (!_codeActionPickerVisible) return;
    _codeActionRequest++;
    if (!mounted) return;
    setState(() => _codeActionPickerVisible = false);
  }

  void _runCodeAction(CodeAction action) {
    if (action.disabled != null) return;
    if (action.edit.isNotEmpty) {
      _controller.executeCommand('editor.action.applyTextEdits', action.edit);
    }
    if (action.command != null && action.command!.isNotEmpty) {
      _controller.executeCommand(
        action.command!,
        action.commandArguments.isEmpty ? null : action.commandArguments,
      );
    }
    _hideCodeActionPicker();
    _focus.requestFocus();
  }

  void _moveCodeAction(int step) {
    if (_codeActions.isEmpty) return;
    int next = _codeActionIndex;
    for (int i = 0; i < _codeActions.length; i++) {
      next = (next + step + _codeActions.length) % _codeActions.length;
      if (_codeActions[next].disabled == null) break;
    }
    setState(() => _codeActionIndex = next);
  }

  /// Upstream `editor.action.organizeImports`:
  /// `CodeActionAutoApply.IfSingle` over `source.organizeImports` source
  /// actions. One valid action is applied directly; none reports the upstream
  /// "No organize imports action available" message; several open the picker.
  Future<void> _organizeImports() async {
    final CodeActionService? service = widget.codeActionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_codeActionRequest;
    _codeActionToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _codeActionToken = tokenSource;
    final Selection selection = _controller.primarySelection;
    final List<CodeAction> actions = await service.provideCodeActions(
      controller: _controller,
      range: Range(
        selection.startLineNumber,
        selection.startColumn,
        selection.endLineNumber,
        selection.endColumn,
      ),
      token: tokenSource.token,
      onlyKind: 'source.organizeImports',
      includeSourceActions: true,
    );
    if (!mounted ||
        request != _codeActionRequest ||
        tokenSource.token.isCancelled) {
      return;
    }
    final List<CodeAction> sorted = sortCodeActionsForMenu(actions);
    final List<CodeAction> valid = sorted
        .where((CodeAction action) => action.disabled == null)
        .toList();
    final Position position = _controller.primarySelection.getPosition();
    if (valid.isEmpty) {
      String message = '没有可用的组织导入操作';
      for (final CodeAction action in sorted) {
        if (action.disabled != null) {
          message = action.disabled!;
          break;
        }
      }
      setState(() {
        _codeActionPickerVisible = false;
        _codeActions = const <CodeAction>[];
      });
      _controller.messageController.showMessage(message, position);
      return;
    }
    if (valid.length == 1) {
      _runCodeAction(valid.single);
      return;
    }
    setState(() {
      _codeActions = sorted;
      _codeActionIndex = 0;
      _codeActionPreviewIndex = -1;
      _codeActionPickerVisible = true;
    });
  }

  // --- Lightbulb (`contrib/codeAction/browser/lightBulbWidget.ts`) ---------

  /// `editor.lightbulb.enabled`: `off`, `on` or `onCode` (default). The
  /// option is stored through the generic `extraOptions` map.
  String get _lightbulbMode {
    final Object? value = _options.optionValue('lightbulb');
    if (value is Map) {
      final Object? enabled = value['enabled'];
      if (enabled is String) return enabled;
    }
    return 'onCode';
  }

  /// Upstream `CodeActionOracle._getRangeOfSelectionUnlessWhitespaceEnclosed`:
  /// `onCode` only triggers for a non-empty selection or a caret next to
  /// non-whitespace (looking only left/right at the line edges).
  bool _lightbulbAllowedForSelection(Selection selection) {
    final String mode = _lightbulbMode;
    if (mode == 'off') return false;
    if (mode == 'on') return true;
    final bool empty =
        selection.startLineNumber == selection.endLineNumber &&
        selection.startColumn == selection.endColumn;
    if (!empty) return true;
    final Document model = _controller.model;
    final int lineNumber = selection.positionLineNumber;
    if (lineNumber < 1 || lineNumber > model.getLineCount()) return false;
    final String line = model.getLineContent(lineNumber);
    if (line.isEmpty) return false;
    bool isSpace(String character) => character.trim().isEmpty;
    final int column = selection.positionColumn;
    if (column <= 1) return !isSpace(line[0]);
    if (column >= line.length + 1) {
      return !isSpace(line[line.length - 1]);
    }
    return !(isSpace(line[column - 2]) && isSpace(line[column - 1]));
  }

  void _scheduleLightbulb() {
    _lightbulbTimer?.cancel();
    _lightbulbToken?.cancel();
    _lightbulbToken = null;
    final CodeActionService? service = widget.codeActionService;
    if (service == null ||
        !_focus.hasFocus ||
        _lightbulbMode == 'off' ||
        !_lightbulbAllowedForSelection(_controller.primarySelection)) {
      _hideLightbulb();
      return;
    }
    _lightbulbTimer = Timer(const Duration(milliseconds: 250), () {
      _refreshLightbulb();
    });
  }

  void _hideLightbulb() {
    _lightbulbTimer?.cancel();
    _lightbulbToken?.cancel();
    _lightbulbToken = null;
    _lightbulbRequest++;
    if (!_lightbulbVisible && _lightbulbActions.isEmpty) return;
    if (!mounted) {
      _lightbulbVisible = false;
      _lightbulbActions = const <CodeAction>[];
      return;
    }
    setState(() {
      _lightbulbVisible = false;
      _lightbulbActions = const <CodeAction>[];
    });
  }

  Future<void> _refreshLightbulb() async {
    final CodeActionService? service = widget.codeActionService;
    if (service == null || !_focus.hasFocus || _lightbulbMode == 'off') {
      _hideLightbulb();
      return;
    }
    final Selection selection = _controller.primarySelection;
    if (!_lightbulbAllowedForSelection(selection)) {
      _hideLightbulb();
      return;
    }
    final int request = ++_lightbulbRequest;
    final int version = _controller.model.getVersionId();
    _lightbulbToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _lightbulbToken = tokenSource;
    List<CodeAction> actions;
    try {
      actions = await service.provideCodeActions(
        controller: _controller,
        range: Range(
          selection.startLineNumber,
          selection.startColumn,
          selection.endLineNumber,
          selection.endColumn,
        ),
        token: tokenSource.token,
        includeSourceActions: false,
      );
    } catch (_) {
      return;
    }
    if (!mounted ||
        request != _lightbulbRequest ||
        tokenSource.token.isCancelled ||
        _controller.model.getVersionId() != version ||
        !_focus.hasFocus) {
      return;
    }
    // `CodeActionSet.validActions`: disabled actions never show the bulb.
    final List<CodeAction> valid = actions
        .where((CodeAction action) => action.disabled == null)
        .toList();
    setState(() {
      _lightbulbActions = valid;
      _lightbulbVisible = valid.isNotEmpty;
    });
  }

  Widget _buildLightbulbOverlay() {
    if (!_lightbulbVisible || _lightbulbActions.isEmpty) {
      return const SizedBox.shrink();
    }
    final Position caret = _controller.primarySelection.getPosition();
    final int viewLine = _viewModel.modelToViewLine(
      caret.lineNumber,
      caret.column,
    );
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double top = (rowTop + (layout.lineHeightFor(viewLine) - 18) / 2)
        .clamp(0.0, math.max(0.0, _scroll.viewportHeight - 18));
    final Color color = _theme.color(
      'editorLightBulb.foreground',
      fallback: const Color(0xFFD7BA7D),
    );
    final String title = _lightbulbActions.first.title;
    return Positioned(
      left: 2,
      top: top,
      child: Semantics(
        button: true,
        label: '代码操作：$title',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            key: const ValueKey<String>('monaco-lightbulb'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              unawaited(_openCodeActionPicker());
            },
            child: Icon(Icons.lightbulb_outline, size: 16, color: color),
          ),
        ),
      ),
    );
  }

  /// Preview panel for the hovered code action (upstream `canPreview` /
  /// action-list preview): lists the edits the action would apply without
  /// applying them.
  Widget _codeActionPreviewPanel(CodeAction action) {
    final Color fg = _theme.colors.foreground;
    String previewText(String text) {
      final String single = text.replaceAll('\n', r'\n');
      return single.length <= 60 ? single : '${single.substring(0, 57)}...';
    }

    return Container(
      key: const ValueKey<String>('monaco-code-action-preview'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 7),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: fg.withValues(alpha: 0.12))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('预览：${action.title}', style: TextStyle(color: fg, fontSize: 11)),
          if (action.edit.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '（无文本编辑，执行命令）',
                style: TextStyle(
                  color: fg.withValues(alpha: 0.55),
                  fontSize: 10,
                ),
              ),
            )
          else
            for (final MonacoTextEdit edit in action.edit)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${edit.range.startLineNumber}:${edit.range.startColumn}-'
                  '${edit.range.endLineNumber}:${edit.range.endColumn} → '
                  '"${previewText(edit.newText)}"',
                  style: TextStyle(
                    color: fg.withValues(alpha: 0.7),
                    fontSize: 10,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildCodeActionPickerOverlay() {
    if (!_codeActionPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-code-action-picker'),
            width: 340,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_codeActions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 5, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'No code actions available',
                        key: const ValueKey<String>('monaco-code-action-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.55),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _codeActions.length,
                      itemBuilder: (BuildContext context, int i) {
                        final CodeAction action = _codeActions[i];
                        final bool disabled = action.disabled != null;
                        final bool showGroup =
                            i == 0 ||
                            (_codeActions[i - 1].kind ?? '其他') !=
                                (action.kind ?? '其他');
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (showGroup)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  4,
                                  10,
                                  2,
                                ),
                                child: Text(
                                  action.kind ?? '其他',
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.45),
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            Semantics(
                              button: true,
                              excludeSemantics: true,
                              enabled: !disabled,
                              selected: !disabled && i == _codeActionIndex,
                              label: action.title,
                              child: MouseRegion(
                                onEnter: (_) {
                                  if (_codeActionPreviewIndex != i) {
                                    setState(() => _codeActionPreviewIndex = i);
                                  }
                                },
                                onExit: (_) {
                                  if (_codeActionPreviewIndex == i) {
                                    setState(
                                      () => _codeActionPreviewIndex = -1,
                                    );
                                  }
                                },
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: disabled
                                      ? null
                                      : () => _runCodeAction(action),
                                  child: Container(
                                    color: !disabled && i == _codeActionIndex
                                        ? _selectedWidgetBackground
                                        : null,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        if (action.isPreferred)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              right: 4,
                                            ),
                                            child: Text(
                                              '★',
                                              style: TextStyle(
                                                color: fg.withValues(
                                                  alpha: 0.6,
                                                ),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                        Expanded(
                                          child: Text(
                                            action.title,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: fg.withValues(
                                                alpha: disabled ? 0.35 : 1,
                                              ),
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                        if (action.disabled != null)
                                          Flexible(
                                            child: Text(
                                              action.disabled!,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: fg.withValues(
                                                  alpha: 0.4,
                                                ),
                                                fontSize: 11,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                if (_codeActionPreviewIndex >= 0 &&
                    _codeActionPreviewIndex < _codeActions.length &&
                    _codeActions[_codeActionPreviewIndex].edit.isNotEmpty)
                  _codeActionPreviewPanel(
                    _codeActions[_codeActionPreviewIndex],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openWorkspaceQuery() {
    if (widget.workspaceSymbolService == null) return;
    final String selected = _selectedText();
    setState(() {
      _workspaceQueryVisible = true;
      _workspaceSymbols = const <WorkspaceSymbol>[];
      _workspaceSymbolIndex = 0;
      _workspaceQueryController.value = TextEditingValue(
        text: selected,
        selection: TextSelection(baseOffset: 0, extentOffset: selected.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _workspaceQueryFocus.requestFocus();
      _workspaceQueryController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _workspaceQueryController.text.length,
      );
    });
  }

  String _selectedText() {
    final int start = _controller.model.getOffsetAt(
      _controller.primarySelection.startLineNumber,
      _controller.primarySelection.startColumn,
    );
    final int end = _controller.model.getOffsetAt(
      _controller.primarySelection.endLineNumber,
      _controller.primarySelection.endColumn,
    );
    return start <= end ? _controller.value.substring(start, end) : '';
  }

  void _closeWorkspaceQuery() {
    if (!_workspaceQueryVisible) return;
    _workspaceQueryRequest++;
    setState(() {
      _workspaceQueryVisible = false;
      _workspaceSymbols = const <WorkspaceSymbol>[];
      _workspaceSymbolIndex = 0;
    });
    _workspaceQueryFocus.unfocus();
    _focus.requestFocus();
  }

  Future<void> _queryWorkspaceSymbols(String query) async {
    final WorkspaceSymbolService? service = widget.workspaceSymbolService;
    if (service == null) {
      return;
    }
    final int request = ++_workspaceQueryRequest;
    final List<WorkspaceSymbol> symbols = await service.provideSymbols(
      controller: _controller,
      query: query,
    );
    if (!mounted || request != _workspaceQueryRequest) return;
    setState(() {
      _workspaceSymbols = symbols;
      _workspaceSymbolIndex = 0;
    });
  }

  Future<void> _submitWorkspaceQuery(String query) async {
    if (_workspaceSymbols.isNotEmpty) {
      _acceptWorkspaceSymbol(
        _workspaceSymbols[_workspaceSymbolIndex.clamp(
          0,
          _workspaceSymbols.length - 1,
        )],
      );
      return;
    }
    await _queryWorkspaceSymbols(query);
  }

  void _acceptWorkspaceSymbol(WorkspaceSymbol symbol) {
    _closeWorkspaceQuery();
    _acceptLocation(symbol.location);
  }

  Widget _buildWorkspaceQueryBar() {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    final List<WorkspaceSymbol> results = _workspaceSymbols;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '工作区符号',
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          width: 360,
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  children: <Widget>[
                    Text(
                      '工作区符号',
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey<String>('monaco-workspace-query'),
                        controller: _workspaceQueryController,
                        focusNode: _workspaceQueryFocus,
                        style: TextStyle(color: fg, fontSize: 12),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: fg.withValues(alpha: 0.15),
                            ),
                          ),
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                              color: focusColor,
                              width: 1.5,
                            ),
                          ),
                          hintText: '查询',
                          hintStyle: TextStyle(
                            color: fg.withValues(alpha: 0.4),
                            fontSize: 12,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 5,
                          ),
                        ),
                        onChanged: _queryWorkspaceSymbols,
                        onSubmitted: _submitWorkspaceQuery,
                      ),
                    ),
                  ],
                ),
              ),
              if (results.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '未找到符号',
                      key: const ValueKey<String>('monaco-workspace-empty'),
                      style: TextStyle(
                        color: fg.withValues(alpha: 0.5),
                        fontSize: 12,
                      ),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: Container(
                    key: const ValueKey<String>('monaco-location-picker'),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: fg.withValues(alpha: 0.12)),
                      ),
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: results.length,
                      itemBuilder: (BuildContext context, int i) {
                        final WorkspaceSymbol symbol = results[i];
                        final String detail = <String>[
                          if (symbol.containerName != null &&
                              symbol.containerName!.isNotEmpty)
                            symbol.containerName!,
                          if (symbol.kind != null && symbol.kind!.isNotEmpty)
                            symbol.kind!,
                        ].join(' · ');
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == _workspaceSymbolIndex,
                          label: detail.isEmpty
                              ? symbol.name
                              : '${symbol.name} $detail',
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptWorkspaceSymbol(symbol),
                            child: Container(
                              color: i == _workspaceSymbolIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Text(
                                      symbol.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: fg, fontSize: 12),
                                    ),
                                  ),
                                  if (detail.isNotEmpty)
                                    Text(
                                      detail,
                                      style: TextStyle(
                                        color: fg.withValues(alpha: 0.55),
                                        fontSize: 11,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openDefinitionPicker({
    Position? position,
    bool forcePicker = false,
  }) async {
    final DefinitionService? service = widget.definitionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final List<MonacoLocation> locations = await service.findDefinitions(
      controller: _controller,
      position: position ?? _controller.primarySelection.getPosition(),
    );
    if (!mounted || request != _locationRequest) return;
    if (locations.length == 1 && !forcePicker) {
      _acceptLocation(locations.first);
      return;
    }
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = '定义';
      _locationEmptyMessage = '未找到定义';
      _locationPickerVisible = true;
    });
  }

  /// `editor.action.peekDeclaration`
  /// (`contrib/gotoSymbol/browser/goToCommands.ts:447`).
  ///
  /// Upstream `PeekDeclarationAction` extends `DeclarationAction`
  /// (`openInPeek: true`) and resolves `getDeclarationsAtPosition(...)`; with no
  /// declaration found it shows
  /// "No declaration found for '{0}'" / "No declaration found".
  ///
  /// The port asks the injected [SemiCodeEditor.declarationService] when it has
  /// providers for the current language and otherwise falls back to the
  /// definition provider — a documented deviation, because the port's hosts
  /// usually register only a definition provider (upstream's precondition
  /// `hasDeclarationProvider` is published as `editorHasDeclarationProvider`
  /// and mirrors that service).
  /// `editor.action.revealDeclaration` (`goToCommands.ts:403`).
  ///
  /// `DeclarationAction` + `SymbolNavigationAction._onResult`
  /// (`goToCommands.ts:177-199`):
  /// * the peek opens only when `openInPeek` is set (it is not for this action)
  ///   or when `editor.gotoLocation.multipleDeclarations` is `'peek'` **and**
  ///   there is more than one result;
  /// * otherwise the action jumps to the first result, and for
  ///   `'gotoAndPeek'` with several results it also opens the peek.
  ///
  /// The port's declaration service falls back to the definition providers
  /// (`_openDeclarationPicker`'s documented deviation), so this action keeps
  /// the same resolution order.
  Future<void> _revealDeclaration() async {
    final DeclarationService? declarationService = widget.declarationService;
    final DefinitionService? definitionService = widget.definitionService;
    final bool useDeclarations =
        declarationService != null &&
        declarationService.registry.hasProvidersFor(_controller.languageId);
    if (!useDeclarations && definitionService == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final Position position = _controller.primarySelection.getPosition();
    final List<MonacoLocation> locations = useDeclarations
        ? await declarationService.findDeclarations(
            controller: _controller,
            position: position,
          )
        : await definitionService!.findDefinitions(
            controller: _controller,
            position: position,
          );
    if (!mounted || request != _locationRequest) return;
    if (locations.isEmpty) {
      final String? word = getWordAtPosition(_controller.model, position)?.word;
      _controller.messageController.showMessage(
        word == null || word.isEmpty
            ? 'No declaration found'
            : "No declaration found for '$word'",
        position,
      );
      return;
    }
    final String multiple = _declarationGoToMultiple();
    final bool peek = multiple == 'peek' && locations.length > 1;
    if (!peek) {
      _acceptLocation(locations.first);
      // `'gotoAndPeek'`: jump first, then show the peek with the same model.
      if (multiple == 'gotoAndPeek' && locations.length > 1) {
        _openLocationPicker(locations, title: '声明', emptyMessage: '未找到声明');
      }
      return;
    }
    _openLocationPicker(locations, title: '声明', emptyMessage: '未找到声明');
  }

  /// `editor.gotoLocation.multipleDeclarations`
  /// (`EditorOption.gotoLocation`), used by `GoToDeclarationAction
  /// ._getGoToPreference`. The captured upstream default is `'peek'`.
  String _declarationGoToMultiple() {
    final Object? value = _options.optionValue('gotoLocation');
    if (value is Map<String, Object?>) {
      final Object? multiple = value['multipleDeclarations'];
      if (multiple is String &&
          (multiple == 'peek' ||
              multiple == 'goto' ||
              multiple == 'gotoAndPeek')) {
        return multiple;
      }
    }
    return 'peek';
  }

  /// Shows the location picker (`_openDeclarationPicker`'s peek surface).
  void _openLocationPicker(
    List<MonacoLocation> locations, {
    required String title,
    required String emptyMessage,
  }) {
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = title;
      _locationEmptyMessage = emptyMessage;
      _locationPickerVisible = true;
    });
  }

  Future<void> _openDeclarationPicker() async {
    final DeclarationService? declarationService = widget.declarationService;
    final DefinitionService? definitionService = widget.definitionService;
    final bool useDeclarations =
        declarationService != null &&
        declarationService.registry.hasProvidersFor(_controller.languageId);
    if (!useDeclarations && definitionService == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final Position position = _controller.primarySelection.getPosition();
    final List<MonacoLocation> locations = useDeclarations
        ? await declarationService.findDeclarations(
            controller: _controller,
            position: position,
          )
        : await definitionService!.findDefinitions(
            controller: _controller,
            position: position,
          );
    if (!mounted || request != _locationRequest) return;
    // `SymbolNavigationAction.run` shows `_getNoResultFoundMessage` when the
    // provider list is empty (`DeclarationAction._getNoResultFoundMessage`).
    if (locations.isEmpty) {
      final String? word = getWordAtPosition(_controller.model, position)?.word;
      _controller.messageController.showMessage(
        word == null || word.isEmpty
            ? 'No declaration found'
            : "No declaration found for '$word'",
        position,
      );
      return;
    }
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = '声明';
      _locationEmptyMessage = '未找到声明';
      _locationPickerVisible = true;
    });
  }

  /// `editor.action.goToLocation`
  /// (`contrib/gotoSymbol/browser/goToCommands.ts:743`).
  ///
  /// Upstream registers `GenericGoToLocationAction` with an explicit
  /// `Location[]` reference list (`_references`) and a `multiple` preference
  /// (`goto | peek | gotoAndPeek`, defaulting to `editor.gotoLocation.
  /// multipleReferences`). Its `_onResult` opens the peek when the preference is
  /// `peek` and there is more than one result, and otherwise jumps to
  /// `firstReference`. The port receives the locations as the command argument
  /// (there is nothing to resolve without one), jumps directly for a single
  /// location and opens the location picker for several (the port's peek
  /// surface for locations).
  bool _runGoToLocation(Object? argument) {
    final List<MonacoLocation> locations = switch (argument) {
      final MonacoLocation location => <MonacoLocation>[location],
      final List<MonacoLocation> list => list,
      _ => const <MonacoLocation>[],
    };
    if (locations.isEmpty) return false;
    if (locations.length == 1) {
      _acceptLocation(locations.first);
      return true;
    }
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    setState(() {
      _locations = locations;
      _locationIndex = 0;
      _locationPickerTitle = '位置';
      _locationEmptyMessage = '未找到位置';
      _locationPickerVisible = true;
    });
    return true;
  }

  /// Opens the references peek (`referencesController.ts` `_openWidget`).
  ///
  /// Upstream asks `getReferencesAtPosition(..., compact = true)` and builds a
  /// `ReferencesModel`; the port does the same and hands the model to a
  /// [ReferencePeekController], which owns selection/navigation state.
  Future<void> _openReferencesPeek({bool forcePeek = false}) async {
    final ReferenceService? service = widget.referenceService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final Position position = _controller.primarySelection.getPosition();
    final int request = ++_referencePeekRequest;
    final List<ReferenceLocation> links = await service.findReferenceLinks(
      controller: _controller,
      position: position,
      compact: true,
      sourceUri: _documentUri,
    );
    if (!mounted || request != _referencePeekRequest) return;
    // `SymbolNavigationAction.run`: `referenceCount === 0` shows
    // `_getNoResultFoundMessage` in the inline message controller instead of
    // opening the widget (`ReferencesAction._getNoResultFoundMessage`:
    // "No references found for '{0}'" / "No references found").
    if (links.isEmpty) {
      final String? word = getWordAtPosition(_controller.model, position)?.word;
      _controller.messageController.showMessage(
        word == null || word.isEmpty
            ? 'No references found'
            : "No references found for '$word'",
        position,
      );
      return;
    }
    // `ReferencesController.toggleWidget`: a single location opens directly
    // unless the caller forced the peek.
    if (links.length == 1 && !forcePeek) {
      _acceptReferenceLocation(links.first);
      return;
    }
    final ReferencesModel model = ReferencesModel(
      links,
      // `nls.localize('ref.title', 'References')`.
      'References',
    );
    final ReferencePeekController controller = ReferencePeekController(
      model: model,
      anchor: _controller.primarySelection.getRange(),
      selected: model.nearestReference(_documentUri, position),
    );
    setState(() {
      _referencePeek?.close();
      _referencePeek = controller;
    });
    controller.addListener(_onReferencePeekChanged);
  }

  /// The requesting document's uri, used for
  /// `ReferencesModel.nearestReference(uri, position)` and
  /// `shouldIncludeLocationLink(sourceUri)`.
  ///
  /// Upstream uses `model.uri`; the port's `MonacoEditorController` carries a
  /// `documentName`, so a `file://` uri is synthesised from it. Without a name
  /// the uri is empty, which makes `nearestReference` fall back to the nearest
  /// offset and disables the scheme filter (documented port difference).
  String get _documentUri {
    final String name = _controller.documentBaseName;
    if (name.isEmpty || name == 'Untitled') return '';
    return name.contains('://') ? name : 'file:///$name';
  }

  void _onReferencePeekChanged() {
    if (!mounted) return;
    setState(() {});
  }

  /// `ReferencesController.closeWidget`: drops the peek and republishes
  /// `referenceSearchVisible`.
  bool _closeReferencesPeek() {
    final ReferencePeekController? controller = _referencePeek;
    if (controller == null) return false;
    controller.removeListener(_onReferencePeekChanged);
    controller.close();
    // `ReferencesController.closeWidget`: `this._requestIdPool += 1` cancels
    // the pending model request so a late response cannot reopen the widget.
    _referencePeekRequest++;
    setState(() => _referencePeek = null);
    _focus.requestFocus();
    return true;
  }

  /// `ReferencesController.goToNextOrPreviousReference(fwd)`: selects the next
  /// reference in the peek and reveals it.
  bool _navigateReferencePeek({required bool next}) {
    final ReferencePeekController? controller = _referencePeek;
    if (controller == null) return false;
    final OneReference? target = controller.nextOrPrevious(next: next);
    if (target != null) _acceptReferenceLocation(target.link);
    return true;
  }

  /// Opens the reference at [location] in this editor (or hands a foreign URI
  /// to the host, exactly like `_acceptLocation`).
  void _acceptReferenceLocation(ReferenceLocation location) {
    // `navigation.dart` normalises a missing `MonacoLocation.uri` to `''`
    // (`_referenceLocations`), so an empty uri means "in this document" and
    // maps back to `_acceptLocation`'s `uri: null` (select + reveal) path.
    _acceptLocation(
      MonacoLocation(
        range: location.selectionRange,
        uri: location.uri.isEmpty ? null : location.uri,
      ),
    );
  }

  /// `editor.gotoLocation.multiple` (`editorOptions.ts`
  /// `EditorGoToLocation`), used by `editor.action.goToLocations` when the
  /// caller passes no `multiple` argument (`GenericGoToLocationAction
  /// ._getGoToPreference`). The captured upstream default is `'peek'`.
  String _goToLocationsMultiple() {
    final Object? value = _options.optionValue('gotoLocation');
    if (value is Map<String, Object?>) {
      final Object? multiple = value['multiple'];
      if (multiple is String &&
          (multiple == 'peek' ||
              multiple == 'goto' ||
              multiple == 'gotoAndPeek')) {
        return multiple;
      }
    }
    return 'peek';
  }

  /// `editor.action.goToLocations` (`goToCommands.ts`): resolves the reference
  /// locations at the cursor and either jumps to the first one (`multiple:
  /// 'goto'`) or opens the peek (`'peek'`, `'gotoAndPeek'`).
  bool _goToLocations({required String multiple}) {
    if (multiple == 'goto') {
      unawaited(_goToFirstReferenceLocation());
      return true;
    }
    unawaited(_openReferencesPeek(forcePeek: multiple == 'gotoAndPeek'));
    return true;
  }

  /// `GenericGoToLocationAction._onResult` in `goto` mode: open the model's
  /// first reference (`model.firstReference()`).
  Future<void> _goToFirstReferenceLocation() async {
    final ReferenceService? service = widget.referenceService;
    if (service == null) return;
    final int request = ++_referencePeekRequest;
    final List<ReferenceLocation> links = await service.findReferenceLinks(
      controller: _controller,
      position: _controller.primarySelection.getPosition(),
      compact: true,
      sourceUri: _controller.documentBaseName,
    );
    if (!mounted || request != _referencePeekRequest || links.isEmpty) return;
    final ReferencesModel model = ReferencesModel(
      links,
      _controller.documentBaseName,
    );
    final OneReference? first = model.firstReference();
    if (first == null) return;
    _acceptReferenceLocation(first.link);
  }

  int _referencePeekRequest = 0;

  void _hideLocationPicker() {
    if (!_locationPickerVisible) return;
    _locationRequest++;
    if (!mounted) return;
    setState(() => _locationPickerVisible = false);
  }

  void _acceptLocation(MonacoLocation location) {
    if (location.uri != null) {
      widget.onOpenLocation?.call(location);
    } else {
      final Range range = location.range;
      _controller.setSelections(<Selection>[
        Selection(
          range.startLineNumber,
          range.startColumn,
          range.endLineNumber,
          range.endColumn,
        ),
      ]);
      final int viewLine = _viewModel.modelToViewLine(
        range.startLineNumber,
        range.startColumn,
      );
      _revealViewLine(viewLine);
    }
    _hideLocationPicker();
    _focus.requestFocus();
  }

  Widget _buildLocationPickerOverlay() {
    if (!_locationPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-location-picker'),
            width: 360,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 4),
                  child: Text(
                    _locationPickerTitle,
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.6),
                      fontSize: 11,
                    ),
                  ),
                ),
                if (_locations.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _locationEmptyMessage,
                        key: const ValueKey<String>('monaco-location-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _locations.length,
                      itemBuilder: (BuildContext context, int i) {
                        final String label = _locations[i].uri == null
                            ? '第 ${_locations[i].range.startLineNumber} 行，'
                                  '第 ${_locations[i].range.startColumn} 列'
                            : '${_locations[i].uri}:${_locations[i].range.startLineNumber}';
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == _locationIndex,
                          label: label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptLocation(_locations[i]),
                            child: Container(
                              color: i == _locationIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                label,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: fg, fontSize: 12),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSymbolPicker({String initialQuery = ''}) async {
    final DocumentSymbolService? service = widget.documentSymbolService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_symbolRequest;
    final List<DocumentSymbol> symbols = await service.provideSymbols(
      controller: _controller,
    );
    if (!mounted || request != _symbolRequest) return;
    final List<({DocumentSymbol symbol, String? container})> flattened =
        _flattenSymbols(symbols);
    // Upstream selects the innermost symbol containing the cursor when the
    // picker opens (`findLast(items, Range.containsPosition(decoration, pos))`).
    final Position caret = _controller.primarySelection.getPosition();
    int initialIndex = 0;
    for (int i = 0; i < flattened.length; i++) {
      if (_positionInRange(flattened[i].symbol.range, caret)) {
        // `findLast`: later entries overwrite earlier ones.
        initialIndex = i;
      }
    }
    setState(() {
      _symbolEntries = flattened;
      _symbolFilterController.value = TextEditingValue(
        text: initialQuery,
        selection: TextSelection.collapsed(offset: initialQuery.length),
      );
      _symbolIndex = initialIndex;
      _symbolPickerVisible = true;
    });
    if (flattened.isNotEmpty) {
      final Range preview = flattened[initialIndex].symbol.range;
      _revealViewLine(
        _viewModel.modelToViewLine(
          preview.startLineNumber,
          preview.startColumn,
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _symbolPickerVisible) {
        _symbolFilterFocus.requestFocus();
      }
    });
  }

  List<({DocumentSymbol symbol, String? container})> _flattenSymbols(
    List<DocumentSymbol> symbols, [
    String? container,
  ]) {
    final List<({DocumentSymbol symbol, String? container})> result =
        <({DocumentSymbol symbol, String? container})>[];
    for (final DocumentSymbol symbol in symbols) {
      result.add((symbol: symbol, container: container));
      if (symbol.children.isNotEmpty) {
        result.addAll(
          _flattenSymbols(
            symbol.children,
            container == null || container.isEmpty
                ? symbol.name
                : '$container.${symbol.name}',
          ),
        );
      }
    }
    return result;
  }

  List<({DocumentSymbol symbol, String? container})> _visibleSymbols() {
    final String raw = _symbolFilterController.text.trim();
    if (raw.isEmpty) return _symbolEntries;
    // Upstream `AbstractGotoSymbolQuickAccessProvider.doGetSymbolPicks`:
    // `:query` filters by symbol kind; a plain query is whitespace split into
    // `symbolQuery` (matched against the symbol name) and `containerQuery`
    // (matched against the container), scored with `scoreFuzzy2` and sorted by
    // score (ties keep document order).
    final bool kindFilter = raw.startsWith(':');
    final String query = kindFilter ? raw.substring(1).trim() : raw;
    if (query.isEmpty) return _symbolEntries;
    final List<({int index, int score})> scored = <({int index, int score})>[];
    if (kindFilter) {
      for (int i = 0; i < _symbolEntries.length; i++) {
        final ({DocumentSymbol symbol, String? container}) entry =
            _symbolEntries[i];
        final String kind = entry.symbol.kind ?? '';
        final int? score = quickOutlineMatchScore(query, kind);
        if (score != null) scored.add((index: i, score: score));
      }
      scored.sort((({int index, int score}) a, ({int index, int score}) b) {
        // Upstream `compareByKindAndScore`: sorts by the localized kind group
        // label (`classes`, `enumeration members`, `enumerations`, ...), not by
        // the raw enum name, then by score and document order.
        final int kindCompare = symbolKindGroupLabel(
          _symbolEntries[a.index].symbol.kind,
        ).compareTo(symbolKindGroupLabel(_symbolEntries[b.index].symbol.kind));
        if (kindCompare != 0) return kindCompare;
        final int scoreCompare = b.score.compareTo(a.score);
        return scoreCompare != 0 ? scoreCompare : a.index.compareTo(b.index);
      });
    } else {
      final List<String> parts = query.split(RegExp(r'\s+'));
      final String symbolQuery = parts.first;
      final String containerQuery = parts.skip(1).join(' ');
      for (int i = 0; i < _symbolEntries.length; i++) {
        final ({DocumentSymbol symbol, String? container}) entry =
            _symbolEntries[i];
        final String name = entry.symbol.name.trim();
        int? score = quickOutlineMatchScore(symbolQuery, name);
        if (score == null) continue;
        if (containerQuery.isNotEmpty) {
          final int? containerScore = quickOutlineMatchScore(
            containerQuery,
            entry.container ?? '',
          );
          if (containerScore == null) continue;
          score += containerScore;
        }
        scored.add((index: i, score: score));
      }
      scored.sort((({int index, int score}) a, ({int index, int score}) b) {
        final int scoreCompare = b.score.compareTo(a.score);
        return scoreCompare != 0 ? scoreCompare : a.index.compareTo(b.index);
      });
    }
    return <({DocumentSymbol symbol, String? container})>[
      for (final ({int index, int score}) hit in scored)
        _symbolEntries[hit.index],
    ];
  }

  /// Rows of the quick-outline list: separator headers interleaved with symbol
  /// entries, mirroring upstream `doGetSymbolPicks`:
  ///   * plain query -> one `symbols (N)` separator followed by the entries;
  ///   * `:kind` query -> entries grouped by symbol kind, each group prefixed by
  ///     its kind separator (`methods (2)`, ...).
  List<({String? header, int? symbolIndex})> _symbolPickerRows(
    List<({DocumentSymbol symbol, String? container})> visible,
  ) {
    final List<({String? header, int? symbolIndex})> rows =
        <({String? header, int? symbolIndex})>[];
    if (visible.isEmpty) return rows;
    final bool kindFilter = _symbolFilterController.text.trim().startsWith(':');
    if (kindFilter) {
      int i = 0;
      while (i < visible.length) {
        final String? kind = visible[i].symbol.kind;
        int j = i + 1;
        while (j < visible.length &&
            (visible[j].symbol.kind ?? '') == (kind ?? '')) {
          j++;
        }
        rows.add((
          header: symbolKindGroupTitle(kind, j - i),
          symbolIndex: null,
        ));
        for (int k = i; k < j; k++) {
          rows.add((header: null, symbolIndex: k));
        }
        i = j;
      }
    } else {
      rows.add((header: 'symbols (${visible.length})', symbolIndex: null));
      for (int i = 0; i < visible.length; i++) {
        rows.add((header: null, symbolIndex: i));
      }
    }
    return rows;
  }

  /// Moves the symbol-picker selection to [index] (clamped), previews the
  /// target by revealing it and updates the range highlight decoration.
  void _selectSymbolIndex(int index) {
    final List<({DocumentSymbol symbol, String? container})> visible =
        _visibleSymbols();
    if (visible.isEmpty) {
      // Always rebuild: the filter may have just become empty without the
      // index changing (the empty state must replace the old list).
      if (mounted) setState(() => _symbolIndex = 0);
      return;
    }
    final int next = index.clamp(0, visible.length - 1);
    setState(() => _symbolIndex = next);
    final Range range = visible[next].symbol.range;
    _revealViewLine(
      _viewModel.modelToViewLine(range.startLineNumber, range.startColumn),
    );
  }

  void _hideSymbolPicker() {
    if (!_symbolPickerVisible) return;
    _symbolRequest++;
    if (!mounted) return;
    setState(() => _symbolPickerVisible = false);
    _symbolFilterFocus.unfocus();
  }

  void _acceptSymbol(
    DocumentSymbol symbol, {
    bool toSide = false,
    bool inBackground = false,
  }) {
    // Side-by-side button (`onDidTriggerItemButton`): the host opens the target
    // in another pane and the current editor's selection stays untouched.
    if (toSide && widget.onOpenSymbolToSide != null) {
      widget.onOpenSymbolToSide!(symbol);
      _hideSymbolPicker();
      _focus.requestFocus();
      return;
    }
    final Range range = symbol.selectionRange;
    // Upstream `gotoLocation`: `Range.collapseToStart(item.range.selection)`.
    _controller.setSelections(<Selection>[
      Selection.collapsed(range.getStartPosition()),
    ]);
    final int viewLine = _viewModel.modelToViewLine(
      range.startLineNumber,
      range.startColumn,
    );
    _revealViewLine(viewLine);
    // `canAcceptInBackground`: Ctrl/Cmd+Enter navigates while keeping the
    // picker open and the filter focused (`preserveFocus`).
    if (inBackground) return;
    _hideSymbolPicker();
    _focus.requestFocus();
  }

  Widget _buildSymbolPickerOverlay() {
    if (!_symbolPickerVisible) {
      return const SizedBox.shrink();
    }
    final Color fg = _theme.colors.foreground;
    final List<({DocumentSymbol symbol, String? container})> visible =
        _visibleSymbols();
    final List<({String? header, int? symbolIndex})> rows = _symbolPickerRows(
      visible,
    );
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-symbol-picker'),
            width: 360,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: ListenableBuilder(
                    listenable: _symbolFilterFocus,
                    builder: (BuildContext context, Widget? child) {
                      final Color focusColor = _theme.color(
                        'focusBorder',
                        fallback: const Color(0xFF007ACC),
                      );
                      return Container(
                        height: 24,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _symbolFilterFocus.hasFocus
                                  ? focusColor
                                  : fg.withValues(alpha: 0.15),
                              width: _symbolFilterFocus.hasFocus ? 1.5 : 1,
                            ),
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: <Widget>[
                            if (_symbolFilterController.text.isEmpty)
                              IgnorePointer(
                                child: Text(
                                  '筛选符号',
                                  style: TextStyle(
                                    color: fg.withValues(alpha: 0.4),
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            EditableText(
                              key: const ValueKey<String>(
                                'monaco-symbol-filter',
                              ),
                              controller: _symbolFilterController,
                              focusNode: _symbolFilterFocus,
                              style: TextStyle(color: fg, fontSize: 12),
                              cursorColor: fg,
                              backgroundCursorColor: fg,
                              onChanged: (_) {
                                _selectSymbolIndex(0);
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (visible.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '无匹配符号',
                        key: const ValueKey<String>('monaco-symbol-empty'),
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.5),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: rows.length,
                      itemBuilder: (BuildContext context, int i) {
                        final ({String? header, int? symbolIndex}) row =
                            rows[i];
                        final String? header = row.header;
                        if (header != null) {
                          return Container(
                            key: ValueKey<String>(
                              'monaco-symbol-group-$header',
                            ),
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(10, 5, 10, 2),
                            child: Text(
                              header,
                              style: TextStyle(
                                color: fg.withValues(alpha: 0.5),
                                fontSize: 11,
                              ),
                            ),
                          );
                        }
                        final int index = row.symbolIndex!;
                        final DocumentSymbol symbol = visible[index].symbol;
                        final String? container = visible[index].container;
                        final String symbolLabel = container == null
                            ? symbol.name
                            : '$container › ${symbol.name}';
                        final String? sideDirection =
                            widget.openSymbolToSideDirection;
                        final bool showSideButton =
                            widget.onOpenSymbolToSide != null &&
                            (sideDirection == 'right' ||
                                sideDirection == 'down');
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: index == _symbolIndex,
                          // Upstream `getAriaLabelForSymbol`: "name (kind)".
                          label:
                              '${symbol.name} '
                              '(${symbolKindDisplayName(symbol.kind)})',
                          child: GestureDetector(
                            key: ValueKey<String>('monaco-symbol-item-$index'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptSymbol(symbol),
                            child: Container(
                              color: index == _symbolIndex
                                  ? _selectedWidgetBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                children: <Widget>[
                                  // Upstream `$(symbol-kind-icon) name`.
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: CodiconIcon.byName(
                                      symbolKindIconName(symbol.kind) ??
                                          'symbol-property',
                                      size: 14,
                                      color: fg.withValues(alpha: 0.8),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      symbolLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 12,
                                        // Upstream `strikethrough: deprecated`.
                                        decoration: symbol.isDeprecated
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                  if (symbol.kind != null)
                                    Text(
                                      symbol.kind!,
                                      style: TextStyle(
                                        color: fg.withValues(alpha: 0.55),
                                        fontSize: 11,
                                      ),
                                    ),
                                  if (showSideButton)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: Semantics(
                                        button: true,
                                        label: sideDirection == 'down'
                                            ? 'Open to the Bottom'
                                            : 'Open to the Side',
                                        child: MouseRegion(
                                          cursor: SystemMouseCursors.click,
                                          child: GestureDetector(
                                            key: ValueKey<String>(
                                              'monaco-symbol-side-by-side-$index',
                                            ),
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => _acceptSymbol(
                                              symbol,
                                              toSide: true,
                                            ),
                                            child: CodiconIcon.byName(
                                              sideDirection == 'down'
                                                  ? 'split-vertical'
                                                  : 'split-horizontal',
                                              size: 14,
                                              color: fg.withValues(alpha: 0.7),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// True while hints are visible, a request is in flight, or a trigger is
  /// waiting for the debounce timer (upstream `isTriggered`).
  bool get _signatureTriggered =>
      _signatureHelp != null ||
      _signaturePending ||
      (_signatureTimer?.isActive ?? false);

  /// Upstream `ParameterHintsModel.trigger`/`mergeTriggerContexts`: Invoke
  /// overrides previous triggers, TriggerCharacter overrides ContentChange, and
  /// ContentChange never downgrades a pending Invoke/TriggerCharacter.
  void _queueSignatureRequest({
    required SignatureHelpTriggerKind kind,
    String? triggerCharacter,
  }) {
    final SignatureHelpTriggerKind? pending = _pendingSignatureKind;
    if (kind == SignatureHelpTriggerKind.contentChange &&
        pending != null &&
        pending != SignatureHelpTriggerKind.contentChange) {
      return;
    }
    _pendingSignatureKind = kind;
    _pendingSignatureTriggerCharacter = triggerCharacter;
    _signatureTimer?.cancel();
    // Upstream `ParameterHintsModel.DEFAULT_DELAY` is 120 ms.
    _signatureTimer = Timer(const Duration(milliseconds: 120), () {
      _requestSignatureHelp();
    });
  }

  /// Trigger-on-type (`ParameterHintsModel.onDidType`): with provider trigger
  /// metadata only trigger/retrigger characters reopen the widget (or any
  /// content change while already visible); providers without metadata keep
  /// the legacy trigger-on-any-character behaviour.
  void _scheduleSignatureHelp({String? inserted}) {
    final SignatureHelpService? service = widget.signatureHelpService;
    if (service == null || !_options.parameterHints.enabled) return;
    final String languageId = _controller.languageId;
    final Set<String> triggerCharacters = service.triggerCharactersFor(
      languageId,
    );
    final Set<String> retriggerCharacters = service.retriggerCharactersFor(
      languageId,
    );
    final bool strict =
        triggerCharacters.isNotEmpty || retriggerCharacters.isNotEmpty;
    final bool active = _signatureTriggered;
    if (inserted == null || inserted.isEmpty) {
      if (active) {
        _queueSignatureRequest(kind: SignatureHelpTriggerKind.contentChange);
      }
      return;
    }
    final String character = inserted.substring(inserted.length - 1);
    if (strict) {
      if (triggerCharacters.contains(character) ||
          (active && retriggerCharacters.contains(character))) {
        _queueSignatureRequest(
          kind: SignatureHelpTriggerKind.triggerCharacter,
          triggerCharacter: character,
        );
      } else if (active) {
        _queueSignatureRequest(kind: SignatureHelpTriggerKind.contentChange);
      }
      return;
    }
    _queueSignatureRequest(
      kind: SignatureHelpTriggerKind.triggerCharacter,
      triggerCharacter: character,
    );
  }

  /// Cursor-only change while hints are triggered: re-query with
  /// `ContentChange` (upstream `onCursorChange`; a mouse click would cancel
  /// upstream, but the change event does not carry the cursor source).
  void _scheduleSignatureHelpOnCursorChange() {
    if (!_signatureTriggered) return;
    if (_pendingSignatureKind == SignatureHelpTriggerKind.invoke ||
        _pendingSignatureKind == SignatureHelpTriggerKind.triggerCharacter) {
      return;
    }
    _queueSignatureRequest(kind: SignatureHelpTriggerKind.contentChange);
  }

  /// Explicit trigger (Ctrl+Shift+Space / `editor.action.triggerParameterHints`):
  /// bypasses the trigger-character filter and the debounce; upstream binds
  /// the action on `hasSignatureHelpProvider`, not on `parameterHints.enabled`.
  void _invokeSignatureHelpExplicitly() {
    if (widget.signatureHelpService == null) return;
    _signatureTimer?.cancel();
    _pendingSignatureKind = SignatureHelpTriggerKind.invoke;
    _pendingSignatureTriggerCharacter = null;
    unawaited(_requestSignatureHelp());
  }

  Future<void> _requestSignatureHelp() async {
    final SignatureHelpService? service = widget.signatureHelpService;
    if (service == null) return;
    final SignatureHelpTriggerKind kind =
        _pendingSignatureKind ?? SignatureHelpTriggerKind.invoke;
    final String? triggerCharacter = _pendingSignatureTriggerCharacter;
    _pendingSignatureKind = null;
    _pendingSignatureTriggerCharacter = null;
    final bool isRetrigger = _signatureHelp != null || _signaturePending;
    final SignatureHelp? activeSignatureHelp = _signatureHelp;
    final int request = ++_signatureRequest;
    _signatureToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _signatureToken = tokenSource;
    _signaturePending = true;
    final Position position = _controller.primarySelection.getPosition();
    SignatureHelp? result;
    try {
      result = await service.provideSignatureHelp(
        controller: _controller,
        position: position,
        token: tokenSource.token,
        context: SignatureHelpContext(
          triggerKind: kind,
          triggerCharacter: triggerCharacter,
          isRetrigger: isRetrigger,
          activeSignatureHelp: activeSignatureHelp,
        ),
      );
    } catch (_) {
      result = null;
    }
    if (!mounted || request != _signatureRequest) return;
    _signaturePending = false;
    if (result == null || result.signatures.isEmpty) {
      _hideSignatureHelp();
      return;
    }
    setState(() {
      _signatureHelp = result;
      _signaturePosition = position;
    });
  }

  void _hideSignatureHelp() {
    _signatureTimer?.cancel();
    _signatureToken?.cancel();
    _signatureToken = null;
    _pendingSignatureKind = null;
    _pendingSignatureTriggerCharacter = null;
    _signaturePending = false;
    // Invalidate any in-flight request so its late result cannot reopen the
    // overlay after Escape/blur/disable.
    _signatureRequest++;
    if (_signatureHelp == null) return;
    if (!mounted) return;
    setState(() {
      _signatureHelp = null;
      _signaturePosition = null;
    });
  }

  /// Upstream `ParameterHintsWidget.next`/`previous` and
  /// `showNextParameterHint`/`showPrevParameterHint`: cycles the active
  /// signature; moving past an edge cancels the widget when
  /// `parameterHints.cycle` is off.
  void _cycleSignature(int step) {
    final SignatureHelp? help = _signatureHelp;
    if (help == null || help.signatures.length <= 1) return;
    int next = help.activeSignature + step;
    if (next < 0 || next >= help.signatures.length) {
      if (!_options.parameterHints.cycle) {
        _hideSignatureHelp();
        return;
      }
      next = (next + help.signatures.length) % help.signatures.length;
    }
    setState(() {
      _signatureHelp = SignatureHelp(
        signatures: help.signatures,
        activeSignature: next,
        activeParameter: help.activeParameter,
      );
    });
  }

  InlineSpan _signatureLabelSpan(
    SignatureInformation signature,
    int activeParameter,
    Color fg,
  ) {
    final String label = signature.label;
    final List<ParameterInformation> parameters = signature.parameters;
    if (parameters.isEmpty) return TextSpan(text: label);
    final List<({int start, int end})> ranges = <({int start, int end})>[];
    int cursor = 0;
    for (final ParameterInformation parameter in parameters) {
      final int index = label.indexOf(parameter.label, cursor);
      if (index < 0) {
        ranges.add((start: -1, end: -1));
        continue;
      }
      ranges.add((start: index, end: index + parameter.label.length));
      cursor = index + parameter.label.length;
    }
    if (activeParameter < 0 || activeParameter >= ranges.length) {
      return TextSpan(text: label);
    }
    final ({int start, int end}) active = ranges[activeParameter];
    if (active.start < 0) return TextSpan(text: label);
    return TextSpan(
      children: <InlineSpan>[
        if (active.start > 0) TextSpan(text: label.substring(0, active.start)),
        TextSpan(
          text: label.substring(active.start, active.end),
          style: TextStyle(color: fg, fontWeight: FontWeight.bold),
        ),
        if (active.end < label.length)
          TextSpan(text: label.substring(active.end)),
      ],
    );
  }

  Widget _buildSignatureHelpOverlay() {
    final SignatureHelp? help = _signatureHelp;
    final Position? position = _signaturePosition;
    if (help == null || position == null || help.signatures.isEmpty) {
      return const SizedBox.shrink();
    }
    final SignatureInformation signature = help.activeSignatureInfo!;
    final int activeParameterIndex = help.effectiveActiveParameter;
    final ParameterInformation? activeParameter = signature.parameters.isEmpty
        ? null
        : signature.parameters[activeParameterIndex];
    final int viewLine = _viewModel.modelToViewLine(
      position.lineNumber,
      position.column,
    );
    final ViewLayout layout = _viewLayout();
    final double left =
        (position.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double top =
        layout.lineTop(viewLine) -
        _scroll.scrollTop -
        layout.lineHeightFor(viewLine) -
        44;
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left < 0 ? 0 : left,
      top: top < 0 ? 0 : top,
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          key: const ValueKey<String>('monaco-signature-help'),
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Flexible(
                    child: Text.rich(
                      _signatureLabelSpan(signature, activeParameterIndex, fg),
                      style: TextStyle(color: fg, fontSize: 12),
                    ),
                  ),
                  if (help.signatures.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        '${help.activeSignature + 1}/${help.signatures.length}',
                        style: TextStyle(
                          color: fg.withValues(alpha: 0.55),
                          fontSize: 11,
                        ),
                      ),
                    ),
                  if (help.signatures.length > 1) ...<Widget>[
                    const SizedBox(width: 6),
                    _signatureHintButton(
                      key: const ValueKey<String>('monaco-signature-help-prev'),
                      icon: Icons.keyboard_arrow_up,
                      tooltip: 'Previous signature (Up)',
                      onTap: () => _cycleSignature(-1),
                    ),
                    _signatureHintButton(
                      key: const ValueKey<String>('monaco-signature-help-next'),
                      icon: Icons.keyboard_arrow_down,
                      tooltip: 'Next signature (Down)',
                      onTap: () => _cycleSignature(1),
                    ),
                  ],
                ],
              ),
              if (signature.documentation != null &&
                  signature.documentation!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text.rich(
                    parseMonacoMarkdown(
                      signature.documentation!,
                      baseStyle: TextStyle(
                        color: fg.withValues(alpha: 0.7),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
              if (activeParameter?.documentation != null &&
                  activeParameter!.documentation!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text.rich(
                    parseMonacoMarkdown(
                      activeParameter.documentation!,
                      baseStyle: TextStyle(
                        color: fg.withValues(alpha: 0.75),
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _signatureHintButton({
    required Key key,
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Icon(
            icon,
            size: 16,
            color: _theme.colors.foreground.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }

  KeyEventResult _handlePreviewKeyEvent(KeyEvent event) {
    // While the post-edit chooser owns focus its own handler drives
    // Up/Down/Home/End/Enter/Escape. The editor keymap must not turn those into
    // cursor moves or edits that would invalidate the chooser's stored ranges.
    if (_dropPasteSelector != null) return KeyEventResult.ignored;
    // `contrib/unusualLineTerminators`: while the modal prompt is open the
    // editor must not process editing keys. The dialog owns focus; handling
    // Escape/Enter here as well keeps the prompt operable if focus has not
    // moved to the dialog yet.
    if (_unusualPrompt != null) {
      if (event is KeyDownEvent) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _ignoreUnusualLineTerminators();
        } else if (event.logicalKey == LogicalKeyboardKey.enter) {
          unawaited(_confirmUnusualLineTerminators());
        }
      }
      return KeyEventResult.handled;
    }
    // `contrib/stickyScroll/browser/stickyScrollActions.ts`: while the sticky
    // scroll widget owns focus, Down/Up select the next/previous sticky line,
    // Enter goes to the focused line and Escape selects the editor again
    // (precondition `stickyScrollFocused == true`, weight EditorContrib, so
    // they outrank the core cursor/Enter/Escape rules upstream). The port has no
    // DOM node per sticky row, so Flutter focus stays on the editor and the
    // view resolves those four chords here, using the same commands the
    // keybindings declare in `default_keybindings.dart`.
    if (event is KeyDownEvent && _stickyFocusedIndex != null) {
      final KeyEventResult sticky = _handleStickyScrollFocusKey(event);
      if (sticky != KeyEventResult.ignored) return sticky;
    }
    if (event is KeyDownEvent) {
      if (_colorPickerModel != null &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _closeColorPicker();
        return KeyEventResult.handled;
      }
      if (_quickAccessVisible) {
        final KeyEventResult quickAccess = _handleQuickAccessKey(event);
        if (quickAccess != KeyEventResult.ignored) return quickAccess;
      }
      if (_contextMenuPosition != null) {
        final List<
          ({String label, String? shortcut, bool enabled, VoidCallback onTap})
        >
        items = _contextMenuItems();
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeContextMenu();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          final int step = event.logicalKey == LogicalKeyboardKey.arrowDown
              ? 1
              : -1;
          int next = _contextMenuIndex;
          for (int i = 0; i < items.length; i++) {
            next = (next + step + items.length) % items.length;
            if (items[next].enabled) break;
          }
          setState(() => _contextMenuIndex = next);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter) {
          if (_contextMenuIndex >= 0 &&
              _contextMenuIndex < items.length &&
              items[_contextMenuIndex].enabled) {
            items[_contextMenuIndex].onTap();
          }
          _closeContextMenu();
          return KeyEventResult.handled;
        }
      }
      final Set<LogicalKeyboardKey> menuPressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool menuShift =
          menuPressed.contains(LogicalKeyboardKey.shiftLeft) ||
          menuPressed.contains(LogicalKeyboardKey.shiftRight);
      if (_contextMenuEnabled &&
          ((event.logicalKey == LogicalKeyboardKey.f10 && menuShift) ||
              event.logicalKey == LogicalKeyboardKey.contextMenu)) {
        _openContextMenuAtCaret();
        return KeyEventResult.handled;
      }
      if (_workspaceQueryVisible) {
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _closeWorkspaceQuery();
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex + 1) % _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp) {
          setState(() {
            _workspaceSymbolIndex =
                (_workspaceSymbolIndex - 1 + _workspaceSymbols.length) %
                _workspaceSymbols.length;
          });
          return KeyEventResult.handled;
        }
        if (_workspaceSymbols.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter) {
          _acceptWorkspaceSymbol(
            _workspaceSymbols[_workspaceSymbolIndex.clamp(
              0,
              _workspaceSymbols.length - 1,
            )],
          );
          return KeyEventResult.handled;
        }
      }
    }
    final SnippetSession? snippet = _snippetSession;
    if (snippet != null && snippet.isActive && event is KeyDownEvent) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      final bool alt =
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      if (event.logicalKey == LogicalKeyboardKey.tab &&
          !alt &&
          !ctrl &&
          !meta) {
        if (shift) {
          snippet.previous();
        } else {
          snippet.next();
        }
        if (!snippet.isActive) {
          snippet.dispose();
          _snippetSession = null;
        }
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        snippet.dispose();
        _snippetSession = null;
        return KeyEventResult.handled;
      }
    }
    if (event is KeyDownEvent) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      // Resolve F1 (and any host binding to the quick-access actions) through
      // the same keymap the editor view uses, so the default `F1` rule in
      // `defaultMonacoKeybindings` is what actually drives the palette.
      final EditorKeyChord? quickAccessChord = chordForKeyboardEvent(event);
      if (quickAccessChord != null) {
        final ContextKeyService chordContext = _keyContext();
        final EditorKeyChord? pendingSequence = _pendingSequenceChord;
        if (pendingSequence != null) {
          _pendingSequenceChord = null;
          final String? chained = _quickAccessKeyResolver.resolveSequence(
            <EditorKeyChord>[pendingSequence, quickAccessChord],
            chordContext,
          );
          if (chained != null && _controller.executeCommand(chained)) {
            return KeyEventResult.handled;
          }
        }
        if (_quickAccessKeyResolver.startsSequence(
          quickAccessChord,
          chordContext,
        )) {
          _pendingSequenceChord = quickAccessChord;
          return KeyEventResult.handled;
        }
        final String? quickAccessCommand = _quickAccessKeyResolver.resolve(
          quickAccessChord,
          chordContext,
        );
        if (quickAccessCommand == MonacoQuickAccessCommands.quickCommand) {
          _openQuickCommand();
          return KeyEventResult.handled;
        }
        if (quickAccessCommand == MonacoQuickAccessCommands.quickHelp) {
          _openQuickHelp();
          return KeyEventResult.handled;
        }
        if (quickAccessCommand == MonacoViewCommands.triggerSuggest) {
          _triggerSuggest();
          return KeyEventResult.handled;
        }
        if (quickAccessCommand != null &&
            _runEditorUiAction(quickAccessCommand)) {
          return KeyEventResult.handled;
        }
        // The references-peek family (`closeReferenceSearch` / `goToNext
        // Reference` / `goToPreviousReference` / `editor.gotoNextSymbolFrom
        // Result`) is gated on the *view-owned* `referenceSearchVisible` /
        // `hasSymbols` keys that only `_buildKeyContext` publishes, so the
        // keymap resolves it here and not in `MonacoEditorView` (whose context
        // comes from `MonacoEditorController.applyContextKeys`). Dispatch the
        // resolved id through this widget's command router, exactly like the
        // quick-access palette does (`referencesController.ts` /
        // `symbolNavigation.ts` handlers).
        if (quickAccessCommand != null &&
            _isReferencePeekCommand(quickAccessCommand) &&
            _runViewCommand(quickAccessCommand, null)) {
          return KeyEventResult.handled;
        }
        // The inline suggestion cycling actions
        // (`contrib/inlineCompletions/browser/controller/commands.ts`) are
        // gated on the view-owned `inlineSuggestionVisible` key, so the keymap
        // resolves them here (default Alt+] / Alt+[). Acceptance and hiding
        // (Tab / CtrlCmd+Right / Escape) resolve in the inline block below,
        // after the suggest widget's key handler and the overlay Escape
        // handlers, so overlays keep those keys.
        if (quickAccessCommand != null &&
            _isInlineSuggestEarlyCommand(quickAccessCommand) &&
            _runViewCommand(quickAccessCommand, null)) {
          return KeyEventResult.handled;
        }
        if (quickAccessCommand != null &&
            _isAnchorOrWordHighlightCommand(quickAccessCommand) &&
            _controller.executeCommand(quickAccessCommand)) {
          return KeyEventResult.handled;
        }
      }
      if ((ctrl || meta) &&
          shift &&
          event.logicalKey == LogicalKeyboardKey.keyO &&
          widget.documentSymbolService != null) {
        _openSymbolPicker();
        return KeyEventResult.handled;
      }
      if (_symbolPickerVisible) {
        final List<({DocumentSymbol symbol, String? container})> visible =
            _visibleSymbols();
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowDown &&
            !shift) {
          _selectSymbolIndex((_symbolIndex + 1) % visible.length);
          return KeyEventResult.handled;
        }
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.arrowUp &&
            !shift) {
          _selectSymbolIndex(
            (_symbolIndex - 1 + visible.length) % visible.length,
          );
          return KeyEventResult.handled;
        }
        if (visible.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !shift) {
          // Ctrl/Cmd+Enter accepts in the background (`canAcceptInBackground`):
          // navigate without closing the picker or moving focus.
          if (ctrl || meta) {
            _acceptSymbol(
              visible[_symbolIndex.clamp(0, visible.length - 1)].symbol,
              inBackground: true,
            );
            return KeyEventResult.handled;
          }
          _acceptSymbol(
            visible[_symbolIndex.clamp(0, visible.length - 1)].symbol,
          );
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideSymbolPicker();
          return KeyEventResult.handled;
        }
      }
      if (event.logicalKey == LogicalKeyboardKey.f12 &&
          !ctrl &&
          !meta &&
          !shift &&
          widget.definitionService != null) {
        _openDefinitionPicker();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.f12 &&
          shift &&
          !ctrl &&
          !meta &&
          widget.referenceService != null) {
        // `editor.action.goToReferences` (`goToCommands.ts`): Shift+F12 opens
        // the references peek (`openInPeek: false`, but `_onResult` peeks when
        // `multipleReferences` is `'peek'`, the upstream default).
        unawaited(_openReferencesPeek());
        return KeyEventResult.handled;
      }
      if ((ctrl || meta) &&
          !shift &&
          event.logicalKey == LogicalKeyboardKey.period &&
          widget.codeActionService != null &&
          !_controller.readOnly) {
        _openCodeActionPicker();
        return KeyEventResult.handled;
      }
      // `editor.action.linkedEditing` is CtrlCmd+Shift+F2 upstream. F2 is in
      // the shared hardware key map and the rule in `defaultMonacoKeybindings`
      // carries `writable && editorHasRenameProvider`, so the preview chord
      // resolver above dispatches it with the real context keys. Plain F2 is
      // the rename action, which upstream also gates on `hasRenameProvider`.
      if (event.logicalKey == LogicalKeyboardKey.f2 &&
          !ctrl &&
          !meta &&
          !shift &&
          widget.renameService != null &&
          _controller.hasRenameProvider) {
        _openRename();
        return KeyEventResult.handled;
      }
      if ((ctrl || meta) &&
          !shift &&
          event.logicalKey == LogicalKeyboardKey.keyT &&
          widget.workspaceSymbolService != null) {
        _openWorkspaceQuery();
        return KeyEventResult.handled;
      }
      if (_codeActionPickerVisible) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && !shift) {
          _moveCodeAction(1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp && !shift) {
          _moveCodeAction(-1);
          return KeyEventResult.handled;
        }
        if (_codeActions.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !shift) {
          _runCodeAction(_codeActions[_codeActionIndex]);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideCodeActionPicker();
          return KeyEventResult.handled;
        }
      }
      if (_codeLensPickerVisible) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && !shift) {
          _moveCodeLens(1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp && !shift) {
          _moveCodeLens(-1);
          return KeyEventResult.handled;
        }
        if (_codeLensPickerItems.isNotEmpty &&
            event.logicalKey == LogicalKeyboardKey.enter &&
            !shift) {
          final int index = _codeLensPickerIndex.clamp(
            0,
            _codeLensPickerItems.length - 1,
          );
          _runCodeLens(_codeLensPickerItems[index].lens);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideCodeLensPicker();
          return KeyEventResult.handled;
        }
      }
      if (_locationPickerVisible) {
        if (event.logicalKey == LogicalKeyboardKey.arrowDown && !shift) {
          setState(() {
            _locationIndex = (_locationIndex + 1) % _locations.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowUp && !shift) {
          setState(() {
            _locationIndex =
                (_locationIndex - 1 + _locations.length) % _locations.length;
          });
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.enter && !shift) {
          _acceptLocation(_locations[_locationIndex]);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          _hideLocationPicker();
          return KeyEventResult.handled;
        }
      }
      if (_controller.inspectTokensVisible &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        // `InspectTokensController`: `editor.onKeyUp` stops the widget on
        // Escape. Placed after the other overlay handlers so Escape closes the
        // topmost overlay first (quick access, snippet, symbol/code-action/
        // location pickers, ...).
        _controller.hideInspectTokens();
        return KeyEventResult.handled;
      }
    }
    if (widget.completionService != null) {
      final KeyEventResult suggestResult = _handleSuggestKeyEvent(event);
      if (suggestResult != KeyEventResult.ignored) return suggestResult;
    }
    // Inline suggestion acceptance and hiding
    // (`contrib/inlineCompletions/browser/controller/commands.ts`): the
    // default Tab / CtrlCmd+Right / Escape rules and their `when` clauses live
    // in `defaultMonacoKeybindings` (`editor.action.inlineSuggest.commit`,
    // `.acceptNextWord`, `.hide`). They are resolved here — after the suggest
    // widget's key handler (which owns those keys while the widget is
    // visible, matching upstream's equal-weight tie-break) and after the
    // overlay Escape handlers — and only inline commands are dispatched so
    // core keys still reach the controller keymap and the Tab bridge.
    if (event is KeyDownEvent) {
      final EditorKeyChord? inlineChord = chordForKeyboardEvent(event);
      if (inlineChord != null) {
        final String? inlineCommand = _quickAccessKeyResolver.resolve(
          inlineChord,
          _keyContext(),
        );
        if (inlineCommand != null &&
            _isInlineSuggestCommand(inlineCommand) &&
            _runViewCommand(inlineCommand, null)) {
          return KeyEventResult.handled;
        }
      }
    }
    if (event is KeyDownEvent && widget.signatureHelpService != null) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool ctrl =
          pressed.contains(LogicalKeyboardKey.controlLeft) ||
          pressed.contains(LogicalKeyboardKey.controlRight);
      final bool meta =
          pressed.contains(LogicalKeyboardKey.metaLeft) ||
          pressed.contains(LogicalKeyboardKey.metaRight);
      final bool alt =
          pressed.contains(LogicalKeyboardKey.altLeft) ||
          pressed.contains(LogicalKeyboardKey.altRight);
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      if ((ctrl || meta) &&
          shift &&
          !alt &&
          event.logicalKey == LogicalKeyboardKey.space) {
        _invokeSignatureHelpExplicitly();
        return KeyEventResult.handled;
      }
      final SignatureHelp? help = _signatureHelp;
      if (help != null &&
          !ctrl &&
          !meta &&
          !alt &&
          !shift &&
          help.signatures.length > 1 &&
          (event.logicalKey == LogicalKeyboardKey.arrowUp ||
              event.logicalKey == LogicalKeyboardKey.arrowDown)) {
        _cycleSignature(
          event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1,
        );
        return KeyEventResult.handled;
      }
    }
    if (widget.signatureHelpService != null &&
        _signatureHelp != null &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _hideSignatureHelp();
      return KeyEventResult.handled;
    }
    // Tab / Shift+Tab routing (`MonacoTabKeyBridge`): when the keymap did not
    // handle Tab — tab focus mode is on, the model is read-only, or a host
    // override declined it — move Flutter focus instead of trapping Tab.
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.tab) {
      final Set<LogicalKeyboardKey> pressed =
          HardwareKeyboard.instance.logicalKeysPressed;
      final bool shift =
          pressed.contains(LogicalKeyboardKey.shiftLeft) ||
          pressed.contains(LogicalKeyboardKey.shiftRight);
      final bool plainTab =
          !pressed.contains(LogicalKeyboardKey.controlLeft) &&
          !pressed.contains(LogicalKeyboardKey.controlRight) &&
          !pressed.contains(LogicalKeyboardKey.metaLeft) &&
          !pressed.contains(LogicalKeyboardKey.metaRight) &&
          !pressed.contains(LogicalKeyboardKey.altLeft) &&
          !pressed.contains(LogicalKeyboardKey.altRight);
      if (plainTab) {
        final MonacoTabKeyBridge bridge = MonacoTabKeyBridge(
          controller: _controller,
          resolver: _quickAccessKeyResolver,
          os: currentMonacoOperatingSystem(),
          onMoveFocus: _moveFocus,
        );
        if (bridge.handleTabKey(
          shift: shift,
          editorHasFocus: _focus.hasFocus,
        )) {
          return KeyEventResult.handled;
        }
      }
    }
    if (_controller.readOnly &&
        (event is KeyDownEvent || event is KeyRepeatEvent)) {
      final KeyEventResult readOnlyAttempt = _handleReadOnlyEditAttempt(event);
      if (readOnlyAttempt != KeyEventResult.ignored) return readOnlyAttempt;
    }
    return KeyEventResult.ignored;
  }

  /// Reports a read-only edit attempt from the key layer.
  ///
  /// Upstream fires `onDidAttemptReadOnlyEdit` when an edit reaches
  /// `ViewModelImpl._executeCursorEdit` (`type`, `paste`, `executeEdits`), and
  /// `ReadOnlyMessageController` turns that into the inline message. In this
  /// port the text input connection is closed on a read-only editor and the
  /// `writable` preconditions keep editing commands out of the keymap, so the
  /// keys that would have edited the document never reach the controller.
  /// Reporting them here gives the same user-visible message while leaving
  /// navigation, selection, copy and Tab-focus keys alone.
  KeyEventResult _handleReadOnlyEditAttempt(KeyEvent event) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final LogicalKeyboardKey key = event.logicalKey;
    final bool chord = ctrl || meta;
    // Cut/paste (`editor.action.clipboardCutAction` / paste). Upstream binds
    // paste/cut without a `writable` precondition and rejects the edit in the
    // cursor layer, which raises the message; match that on the key layer.
    if (chord &&
        !alt &&
        (key == LogicalKeyboardKey.keyV || key == LogicalKeyboardKey.keyX)) {
      _controller.reportReadOnlyEditAttempt();
      return KeyEventResult.handled;
    }
    // Other accelerators (undo, find, select-all, ...) are not read-only
    // edit attempts in upstream once the `writable` precondition filters them.
    if (chord) return KeyEventResult.ignored;
    // Delete/backspace and Enter would edit the model; upstream runs them
    // through `executeCommands`/`type` and the cursor layer rejects them.
    if (key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _controller.reportReadOnlyEditAttempt();
      return KeyEventResult.handled;
    }
    // Printable text (space, letters, punctuation, Option-generated characters
    // on macOS). Control characters were handled above (Enter/backspace).
    final String? character = event.character;
    if (character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20) {
      _controller.reportReadOnlyEditAttempt();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Commands whose default chords depend on contrib context keys (anchor,
  /// word highlight, linked editing, marker navigation) or that are handled by
  /// the preview path before MonacoEditorView's own key handler. The preview
  /// handler resolves and executes them here so the context key state of this
  /// widget (focus plus controller-owned keys) drives the default chords.
  bool _isAnchorOrWordHighlightCommand(String commandId) {
    switch (commandId) {
      case 'editor.action.setSelectionAnchor':
      case 'editor.action.goToSelectionAnchor':
      case 'editor.action.selectFromAnchorToCursor':
      case 'editor.action.cancelSelectionAnchor':
      case 'editor.action.wordHighlight.next':
      case 'editor.action.wordHighlight.prev':
      case 'editor.action.wordHighlight.trigger':
      case 'editor.action.linkedEditing':
      case 'cancelLinkedEditingInput':
      case 'editor.action.marker.next':
      case 'editor.action.marker.prev':
      case 'editor.action.marker.nextInFiles':
      case 'editor.action.marker.prevInFiles':
      case 'closeMarkersNavigation':
        return true;
      default:
        return false;
    }
  }

  /// `contrib/inlineCompletions/browser/controller/commandIds.ts`: the
  /// actions whose default keybindings carry the view-owned
  /// `inlineSuggestionVisible` key, which only `_buildKeyContext` publishes.
  /// Dispatched from the inline block of `_handlePreviewKeyEvent` after the
  /// suggest widget and overlay key handlers.
  bool _isInlineSuggestCommand(String commandId) {
    switch (commandId) {
      case MonacoViewCommands.inlineSuggestTrigger:
      case MonacoViewCommands.inlineSuggestAccept:
      case MonacoViewCommands.inlineSuggestAcceptNextWord:
      case MonacoViewCommands.inlineSuggestAcceptNextLine:
      case MonacoViewCommands.inlineSuggestShowNext:
      case MonacoViewCommands.inlineSuggestShowPrevious:
      case MonacoViewCommands.inlineSuggestHide:
        return true;
      default:
        return false;
    }
  }

  /// Inline-suggestion commands dispatched by the early keybinding pass of
  /// `_handlePreviewKeyEvent`: the cycling actions (`Alt+]` / `Alt+[`), whose
  /// chords no overlay or suggest-widget handler owns.
  bool _isInlineSuggestEarlyCommand(String commandId) {
    switch (commandId) {
      case MonacoViewCommands.inlineSuggestShowNext:
      case MonacoViewCommands.inlineSuggestShowPrevious:
        return true;
      default:
        return false;
    }
  }

  /// The references-peek command family whose keybindings are gated on
  /// `referenceSearchVisible` / `hasSymbols`
  /// (`contrib/gotoSymbol/browser/peek/referencesController.ts`,
  /// `contrib/gotoSymbol/browser/symbolNavigation.ts`).
  ///
  /// Those two context keys are published by this widget's own
  /// `_buildKeyContext` (the peek session and the symbol-navigation state are
  /// view-owned), so the chords must be dispatched through
  /// [_runViewCommand] instead of `MonacoEditorView`'s resolver.
  bool _isReferencePeekCommand(String commandId) {
    switch (commandId) {
      case MonacoViewCommands.closeReferenceSearch:
      case MonacoViewCommands.goToNextReference:
      case MonacoViewCommands.goToPreviousReference:
      case MonacoViewCommands.gotoNextSymbolFromResult:
      case MonacoViewCommands.gotoNextSymbolFromResultCancel:
        return true;
      default:
        return false;
    }
  }

  bool _handleLinkActivated(Position position) {
    for (final MonacoDocumentLink link in _documentLinks) {
      if (!_positionInRange(link.range, position)) continue;
      // Upstream `LinkDetector.onEditorMouseUp` resolves the link occurrence
      // first and only then opens it; a link without a target never falls
      // through to Go to Definition.
      unawaited(_openLinkOccurrence(link, position: position));
      return true;
    }
    if (widget.definitionService != null) {
      unawaited(_openDefinitionPicker(position: position));
      return true;
    }
    return false;
  }

  /// `editor.action.openLink` (`OpenLinkAction.run`): opens the link occurrence
  /// at the end position of every selection.
  void _openLinkAtCaret() {
    for (final Selection selection in _controller.selections) {
      final Position end = selection.getEndPosition();
      for (final MonacoDocumentLink link in _documentLinks) {
        if (_positionInRange(link.range, end)) {
          unawaited(_openLinkOccurrence(link, position: end));
          break;
        }
      }
    }
  }

  /// `LinkDetector.openLinkOccurrence`: resolves a target-less link through
  /// `Link.resolve` first, then opens the resulting target.
  Future<void> _openLinkOccurrence(
    MonacoDocumentLink link, {
    Position? position,
  }) async {
    final Position origin =
        position ?? _controller.primarySelection.getPosition();
    String? target = link.target;
    if (target == null) {
      final DocumentLinkService? service = widget.documentLinkService;
      if (service != null) {
        final String languageId = _controller.languageId;
        final MonacoDocumentLink? resolved = await service.resolveLink(
          link: link,
          languageId: languageId,
        );
        target = resolved?.target;
      }
      if (!mounted || target == null) {
        // Upstream `openLinkOccurrence` error handler: `missing` warns that the
        // target is missing.
        if (mounted) {
          _showLinkError(
            'Failed to open this link because its target is missing.',
            origin,
          );
        }
        return;
      }
    }
    await _openLinkTarget(target, position: origin);
  }

  /// Opens one link target. `command:` URIs are executed in-process like
  /// upstream `CommandOpener` (`allowCommands: true`); everything else is
  /// handed to the host opener ([SemiCodeEditor.onOpenLink]).
  Future<void> _openLinkTarget(String target, {Position? position}) async {
    final Position origin =
        position ?? _controller.primarySelection.getPosition();
    final RegExpMatch? command = RegExp(
      r'^command:([^?#]+)(?:\?(.*))?$',
      caseSensitive: false,
    ).firstMatch(target);
    if (command != null) {
      final String commandId = Uri.decodeComponent(command.group(1)!);
      if (commandId.isEmpty) {
        _showLinkError(
          'Failed to open this link because it is not well-formed: $target',
          origin,
        );
        return;
      }
      final List<Object?> args = _decodeCommandUriArguments(command.group(2));
      final Object? argument = args.isEmpty
          ? null
          : (args.length == 1 ? args.first : args);
      final bool ran = _controller.executeCommand(commandId, argument);
      if (!ran) {
        _showLinkError('Failed to execute command: $commandId', origin);
      }
      return;
    }
    // NOTE: upstream resolves relative `file:` URIs (`file://./x`,
    // `file:///./x`) against `model.uri`. The Dart `Document` carries no URI,
    // so relative file targets are passed through unchanged; the host opener
    // knows the document path. Absolute targets are forwarded verbatim.
    widget.onOpenLink?.call(target);
  }

  /// Upstream `CommandOpener.open`: the query is `decodeURIComponent(query)`
  /// parsed as JSON; a non-array value is wrapped in a one-element argument
  /// list. Invalid JSON yields no arguments.
  List<Object?> _decodeCommandUriArguments(String? query) {
    if (query == null || query.isEmpty) return const <Object?>[];
    Object? decoded;
    bool parsed = false;
    for (final String candidate in <String>[
      Uri.decodeComponent(query),
      query,
    ]) {
      try {
        decoded = jsonDecode(candidate);
        parsed = true;
        break;
      } catch (_) {
        // ignore and retry, mirroring upstream's nested try/catch
      }
    }
    if (!parsed) return const <Object?>[];
    if (decoded is List) return decoded.cast<Object?>();
    return <Object?>[decoded];
  }

  void _showLinkError(String message, Position position) {
    if (!mounted) return;
    // Upstream `INotificationService.warn/error`; the port renders the
    // equivalent transient inline message (`MessageController`).
    _controller.messageController.showMessage(message, position);
  }

  /// 1:1: `ModelSemanticColoring.create(model, ...)` — attaches the semantic
  /// token driver to the current model + language + theme.
  ///
  /// The driver owns the request lifecycle (debounce / single in-flight
  /// request / version guard / theme + provider refresh), so the widget only
  /// forwards content, theme and provider events.
  void _syncSemanticRendering() {
    _semanticRendering?.dispose();
    _semanticRendering = null;
    final TextModel model = _viewModel.model;
    final SemanticTokensService? service = widget.semanticTokensService;
    if (service != null &&
        service.registry.hasProvidersFor(_controller.languageId)) {
      _semanticRendering = SemanticTokenRendering(
        service: service,
        model: model,
        languageId: _controller.languageId,
        styling: SemanticTokenStyling(
          legend: _semanticLegendFor(service),
          rules: _semanticTokenStyleRules(),
        ),
        isEnabled: _semanticColoringEnabled,
        onDidChange: () {
          if (!mounted) return;
          // 1:1: `SparseTokensStore.setSemanticTokens(tokens, isComplete)`
          // replaces the store, so a complete document-wide set also drops the
          // partial range tokens applied by the viewport pass.
          if (_semanticRendering?.hasCompleteSemanticTokens ?? false) {
            _semanticViewportRendering?.clear();
          }
          setState(() {});
        },
      );
      // `ModelSemanticColoring`'s constructor ends with
      // `_fetchDocumentSemanticTokens.schedule(0)`: the first fetch is
      // immediate, while content/theme changes use the debounced delay.
      _semanticRendering!.schedule(Duration.zero);
    }
    // `ViewportSemanticTokensContribution` can only start after the
    // document-wide driver exists, because its first gate reads
    // `hasCompleteSemanticTokens()` from it.
    _syncViewportSemanticRendering();
  }

  /// 1:1: `ViewportSemanticTokensContribution`'s constructor — attaches the
  /// range-token driver to the current model + language + theme + provider set.
  ///
  /// Called whenever the model, language, theme or provider registry changes;
  /// the per-scroll/content events only re-arm its scheduler.
  void _syncViewportSemanticRendering() {
    _semanticViewportRendering?.dispose();
    _semanticViewportRendering = null;
    _clearRangeProviderChangeListeners();
    _rangeSemanticRegistrySubscription?.call();
    _rangeSemanticRegistrySubscription = null;
    final DocumentRangeSemanticTokensService? service =
        widget.rangeSemanticTokensService;
    if (service == null) return;
    // Upstream binds the registry listener once and re-binds the per-provider
    // listeners from it; the listener stays installed while no provider
    // matches, so a later registration starts the driver.
    _rangeSemanticRegistrySubscription = service.registry.onDidChange(() {
      if (mounted) _syncSemanticRendering();
    });
    final TextModel model = _viewModel.model;
    final SemanticTokensLegend? legend = service.legendFor(
      controller: _controller,
    );
    if (legend == null) return;
    _semanticViewportRendering = SemanticTokensViewportRendering(
      model: model,
      languageId: _controller.languageId,
      styling: SemanticTokenStyling(
        legend: legend,
        rules: _semanticTokenStyleRules(),
      ),
      requestRangeTokens: (Range range, CancellationToken token) {
        return service.provideTokensForModel(
          model: model.document,
          languageId: _controller.languageId,
          range: range,
          token: token,
        );
      },
      // 1:1: `getVisibleRangesPlusViewportAboveBelow()`; the port's
      // [visibleRanges] layout already expands the viewport by the one-row
      // overscan.
      visibleRanges: () => visibleRanges,
      isEnabled: _semanticColoringEnabled,
      hasProvider: () => service.hasProvidersFor(_controller.languageId),
      hasCompleteSemanticTokens: () =>
          _semanticRendering?.hasCompleteSemanticTokens ?? false,
      onDidChange: () {
        if (mounted) setState(() {});
      },
    );
    _subscribeRangeSemanticProviderChanges(service);
    // Upstream's constructor ends with `scheduleTokenizeViewport()`.
    _semanticViewportRendering!.schedule();
  }

  /// Mirrors upstream `bindRangeProvidersChangeListeners`: each range provider
  /// in the highest-priority group that exposes `onDidChange` cancels the
  /// outstanding requests and re-arms the viewport scheduler.
  void _subscribeRangeSemanticProviderChanges(
    DocumentRangeSemanticTokensService service,
  ) {
    _clearRangeProviderChangeListeners();
    for (final DocumentRangeSemanticTokensProvider provider
        in service.registry.topPriorityProvidersFor(_controller.languageId)) {
      final Object candidate = provider;
      if (candidate is! DocumentRangeSemanticTokensChangeNotifier) continue;
      final subscribe = candidate.onDidChange;
      if (subscribe == null) continue;
      _rangeProviderChangeListeners.add(
        subscribe(() {
          if (!mounted) return;
          // 1:1: `_cancelAll(); scheduleTokenizeViewport();`.
          _semanticViewportRendering?.cancelOutstandingRequests();
          _scheduleViewportSemanticTokens();
        }),
      );
    }
  }

  void _clearRangeProviderChangeListeners() {
    for (final MonacoDisposable dispose in _rangeProviderChangeListeners) {
      dispose();
    }
    _rangeProviderChangeListeners.clear();
  }

  /// 1:1: `scheduleTokenizeViewport()` — the 100ms `RunOnceScheduler` that
  /// every scroll/content/model/theme/provider event re-arms.
  void _scheduleViewportSemanticTokens() {
    _semanticViewportRendering?.schedule();
  }

  /// 1:1: `onDidScrollChange` -> `scheduleTokenizeViewport()`.
  void _onScrollForSemanticTokens() => _scheduleViewportSemanticTokens();

  /// `ColorThemeData` -> `SemanticTokensProviderStyling`: every theme entry
  /// becomes a `type.modifier[:language]` rule (selector scoring lives in the
  /// styling layer). Shared by the document-wide and the range driver; each
  /// driver keeps its own instance because the metadata cache is legend-bound.
  List<SemanticTokenStyleRule> _semanticTokenStyleRules() =>
      <SemanticTokenStyleRule>[
        for (final MapEntry<String, int> entry
            in _theme.semanticTokenColors.entries)
          SemanticTokenStyleRule.fromColorEntry(entry.key, entry.value),
      ];

  /// The legend of the provider that will answer (`getLegend()` upstream).
  SemanticTokensLegend _semanticLegendFor(SemanticTokensService service) {
    final List<SemanticTokensProvider> providers = service.registry
        .highestPriorityGroupFor(_controller.languageId);
    return providers.isEmpty
        ? const SemanticTokensLegend()
        : providers.first.legend;
  }

  /// 1:1: `isSemanticColoringEnabled(model, themeService, configService)`.
  ///
  /// The port has no configuration service and no per-model override, so the
  /// setting is always upstream's default `'configuredByTheme'`; the theme's
  /// `semanticHighlighting` flag decides. `SemiCodeTheme` models that flag as
  /// "the theme ships semantic token colours" (VS Code's theme JSON sets
  /// `"semanticHighlighting": true` together with `semanticTokenColors`, and a
  /// theme without them cannot style semantic tokens anyway).
  bool get _semanticColoringEnabled {
    final bool themeSemanticHighlighting =
        _theme.semanticTokenColors.isNotEmpty;
    return isSemanticColoringEnabled(
      setting: SemanticHighlightingSetting.configuredByTheme,
      themeSemanticHighlighting: themeSemanticHighlighting,
    );
  }

  void _scheduleSemanticTokens() {
    // `onDidChangeContent` -> `_fetchDocumentSemanticTokens.schedule(...)`.
    _semanticRendering?.schedule();
    // `onDidChangeModelContent` in `ViewportSemanticTokensContribution`:
    // `_cancelAll(); scheduleTokenizeViewport();`.
    _semanticViewportRendering?.cancelOutstandingRequests();
    _scheduleViewportSemanticTokens();
  }

  /// 1:1: `tokenizationTextModelPart.getLineTokens`'s composition — the
  /// document-wide semantic tokens are merged over the grammar spans first,
  /// then the partial range tokens of the viewport pass
  /// (`SparseTokensStore.addSparseTokens`). A complete document-wide set has
  /// already cleared the partials (see [_syncSemanticRendering]'s
  /// `onDidChange`), so the range merge is skipped while it is active.
  List<SyntaxSpan> _transformSpans(
    int modelLine,
    String text,
    List<SyntaxSpan> baseSpans,
  ) {
    final List<SyntaxSpan> withDocument =
        _semanticRendering?.mergeIntoLine(modelLine, text, baseSpans) ??
        baseSpans;
    final SemanticTokensViewportRendering? viewport =
        _semanticViewportRendering;
    if (viewport == null) return withDocument;
    if (_semanticRendering?.hasCompleteSemanticTokens ?? false) {
      return withDocument;
    }
    return viewport.mergeIntoLine(modelLine, text, withDocument);
  }

  void _scheduleCodeLenses() {
    _lensTimer?.cancel();
    _lensResolveTimer?.cancel();
    _lensExpiryTimer?.cancel();
    _lensExpiryTimer = null;
    // Cancel any request still in flight: upstream cancels the previous
    // `getCodeLensModel` promise when a new provide pass starts.
    _lensToken?.cancel();
    _lensToken = null;
    _lensResolveToken?.cancel();
    _lensResolveToken = null;
    final CodeLensService? service = widget.codeLensService;
    if (service == null || !_options.codeLens) {
      _clearCodeLenses();
      return;
    }
    final Document model = _controller.model;
    final bool hasProviders = service.registry.hasProvidersFor(
      _controller.languageId,
    );
    final List<MonacoCodeLens>? cached = service.cache.get(model);
    if (!hasProviders) {
      // Upstream `_onModelChange`: without a provider, cached lenses are still
      // rendered but expire after 30 seconds.
      if (cached != null) {
        _lensRequest++;
        _codeLenses = cached;
        _syncCodeLensZones();
        if (mounted) setState(() {});
        _lensExpiryTimer = Timer(CodeLensCache.noProviderExpiry, () {
          if (!mounted) return;
          if (identical(service.cache.get(model), cached)) {
            service.cache.delete(model);
            _clearCodeLenses();
          }
        });
      } else {
        _clearCodeLenses();
      }
      return;
    }
    if (cached != null) {
      // Render the previous lens titles immediately (upstream renders the
      // cached model before the provider pass) so an edit does not flicker the
      // lenses away; the debounced provider pass replaces them.
      _codeLenses = cached;
      _syncCodeLensZones();
      if (mounted) setState(() {});
    }
    _lensTimer = Timer(const Duration(milliseconds: 150), () {
      _refreshCodeLenses();
    });
  }

  /// Mirrors upstream `codeLensProvider.onDidChange`: adding or removing a
  /// provider for the current language re-queries the lens model.
  void _subscribeCodeLensProviderChanges() {
    _codeLensRegistrySubscription?.call();
    _codeLensRegistrySubscription = null;
    final CodeLensService? service = widget.codeLensService;
    if (service == null) return;
    _codeLensRegistrySubscription = service.registry.onDidChange(() {
      if (mounted) _scheduleCodeLenses();
    });
  }

  /// Drops the resolved lenses and their per-line zones (service removed or
  /// `editor.codeLens` turned off).
  void _clearCodeLenses() {
    _lensToken?.cancel();
    _lensToken = null;
    _lensResolveTimer?.cancel();
    _lensResolveToken?.cancel();
    _lensResolveToken = null;
    _lensExpiryTimer?.cancel();
    _lensExpiryTimer = null;
    // Invalidate an in-flight provide/resolve pass so it cannot repopulate
    // the cleared state after the feature was turned off.
    _lensRequest++;
    if (_codeLenses.isEmpty && _codeLensZones.isEmpty) return;
    _codeLenses = const <MonacoCodeLens>[];
    _codeLensPickerItems = const <({int index, MonacoCodeLens lens})>[];
    _codeLensPickerVisible = false;
    _syncCodeLensZones();
    if (mounted) setState(() {});
  }

  Future<void> _refreshCodeLenses() async {
    final CodeLensService? service = widget.codeLensService;
    if (service == null || !_options.codeLens) return;
    final int request = ++_lensRequest;
    final int version = _controller.model.getVersionId();
    final String languageId = _controller.languageId;
    _lensToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _lensToken = tokenSource;
    final CancellationToken token = tokenSource.token;
    List<MonacoCodeLens> provided;
    try {
      provided = await service.provideCodeLenses(
        controller: _controller,
        token: token,
      );
    } catch (_) {
      // Providers are isolated inside the service; an unexpected failure must
      // not leave the previous lens set on screen (upstream `onUnexpectedError`
      // drops the resolved promise).
      return;
    }
    if (!mounted || request != _lensRequest || token.isCancelled) return;
    if (_controller.model.getVersionId() != version ||
        _controller.languageId != languageId) {
      return;
    }
    _codeLenses = provided;
    // Upstream stores the provided model in `ICodeLensCache` right after the
    // provide pass, then updates it again once the visible lenses resolved.
    service.cache.put(_controller.model, provided);
    _syncCodeLensZones();
    if (mounted) setState(() {});
    // Upstream `_resolveCodeLensesInViewport`: only lenses whose view zone is
    // visible are resolved. Scrolling resolves the rest (`_onScrollForCodeLens`).
    await _resolveVisibleCodeLenses();
  }

  /// Lenses without a command whose line is in the current viewport.
  ///
  /// `CodeLensWidget.computeIfNecessary` returns the request only when the
  /// zone is visible; a lens outside the viewport keeps its unresolved symbol
  /// until it scrolls into view.
  List<MonacoCodeLens> _unresolvedVisibleCodeLenses() {
    if (_codeLenses.isEmpty) return const <MonacoCodeLens>[];
    final ViewLayout layout = _viewLayout();
    final int first = layout.firstVisibleLine;
    final int last = layout.lastVisibleLine;
    final Set<int> visibleLines = <int>{};
    for (int viewLine = first; viewLine <= last; viewLine++) {
      visibleLines.add(_viewModel.getModelLineNumber(viewLine));
    }
    return <MonacoCodeLens>[
      for (final MonacoCodeLens lens in _codeLenses)
        if (lens.command == null &&
            visibleLines.contains(lens.range.startLineNumber))
          lens,
    ];
  }

  /// Resolves the visible unresolved lenses and merges the results into the
  /// current lens model. Re-entrant calls cancel the previous resolve token,
  /// mirroring upstream `_resolveCodeLensesPromise?.cancel()`.
  Future<void> _resolveVisibleCodeLenses() async {
    final CodeLensService? service = widget.codeLensService;
    if (service == null || !_options.codeLens) return;
    final List<MonacoCodeLens> pending = _unresolvedVisibleCodeLenses();
    if (pending.isEmpty) return;
    await _resolveCodeLenses(pending);
  }

  Future<void> _resolveCodeLenses(List<MonacoCodeLens> pending) async {
    final CodeLensService? service = widget.codeLensService;
    if (service == null || pending.isEmpty) return;
    final int request = _lensRequest;
    final int version = _controller.model.getVersionId();
    _lensResolveToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _lensResolveToken = tokenSource;
    List<MonacoCodeLens> resolved;
    try {
      resolved = await service.resolveCodeLenses(
        controller: _controller,
        lenses: pending,
        token: tokenSource.token,
      );
    } catch (_) {
      return;
    }
    if (!mounted ||
        tokenSource.token.isCancelled ||
        request != _lensRequest ||
        _controller.model.getVersionId() != version) {
      return;
    }
    final Map<MonacoCodeLens, MonacoCodeLens> replacements =
        Map<MonacoCodeLens, MonacoCodeLens>.identity();
    for (int i = 0; i < pending.length && i < resolved.length; i++) {
      replacements[pending[i]] = resolved[i];
    }
    _codeLenses = <MonacoCodeLens>[
      for (final MonacoCodeLens lens in _codeLenses) replacements[lens] ?? lens,
    ];
    service.cache.put(_controller.model, _codeLenses);
    _syncCodeLensZones();
    if (mounted) setState(() {});
  }

  // --- `codelens.showLensesInCurrentLine` --------------------------------

  /// Upstream `ShowLensesInCurrentLine`: collects the executable lenses on the
  /// primary cursor's line and offers them in a quick pick. An empty picker is
  /// never shown; choosing a lens executes its command.
  Future<void> _openCodeLensPicker() async {
    final CodeLensService? service = widget.codeLensService;
    if (service == null || !_options.codeLens) return;
    final int line = _controller.primarySelection.getPosition().lineNumber;
    final List<MonacoCodeLens> pending = <MonacoCodeLens>[
      for (final MonacoCodeLens lens in _codeLenses)
        if (lens.command == null && lens.range.startLineNumber == line) lens,
    ];
    if (pending.isNotEmpty) {
      await _resolveCodeLenses(pending);
      if (!mounted) return;
    }
    final List<({int index, MonacoCodeLens lens})> items =
        <({int index, MonacoCodeLens lens})>[
          for (int i = 0; i < _codeLenses.length; i++)
            if (_codeLenses[i].range.startLineNumber == line &&
                _codeLenses[i].command != null &&
                _codeLenses[i].command!.id.isNotEmpty)
              (index: i, lens: _codeLenses[i]),
        ];
    if (items.isEmpty) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    _hideCodeActionPicker();
    _closeContextMenu();
    setState(() {
      _codeLensPickerItems = items;
      _codeLensPickerIndex = 0;
      _codeLensPickerVisible = true;
    });
  }

  void _hideCodeLensPicker() {
    if (!_codeLensPickerVisible) return;
    if (!mounted) return;
    setState(() {
      _codeLensPickerVisible = false;
      _codeLensPickerItems = const <({int index, MonacoCodeLens lens})>[];
      _codeLensPickerIndex = 0;
    });
  }

  void _moveCodeLens(int step) {
    if (_codeLensPickerItems.isEmpty) return;
    setState(() {
      _codeLensPickerIndex =
          (_codeLensPickerIndex + step + _codeLensPickerItems.length) %
          _codeLensPickerItems.length;
    });
  }

  void _runCodeLensCommand(MonacoCommand command) {
    final ValueChanged<MonacoCommand>? handler = widget.onCodeLensCommand;
    if (handler != null) {
      handler(command);
      return;
    }
    final bool ran = _controller.executeCommand(
      command.id,
      command.arguments.isEmpty ? null : command.arguments,
    );
    if (!ran) {
      // Upstream catches `commandService.executeCommand` failures and reports
      // them through the notification service; the port shows an inline
      // message at the caret instead.
      final Position position = _controller.primarySelection.getPosition();
      _controller.messageController.showMessage(
        '无法执行命令：${command.title}',
        position,
      );
    }
  }

  void _runCodeLens(MonacoCodeLens lens) {
    final MonacoCommand? command = lens.command;
    _hideCodeLensPicker();
    if (command == null || command.id.isEmpty) {
      _focus.requestFocus();
      return;
    }
    _runCodeLensCommand(command);
    _focus.requestFocus();
  }

  Widget _buildCodeLensPickerOverlay() {
    if (!_codeLensPickerVisible) return const SizedBox.shrink();
    final Color fg = _theme.colors.foreground;
    return Positioned(
      top: 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: _widgetBackground,
          elevation: 4,
          child: Container(
            key: const ValueKey<String>('monaco-code-lens-picker'),
            width: 280,
            decoration: BoxDecoration(
              border: Border.all(color: _widgetBorder),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 3),
                  child: Text(
                    '选择命令',
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.55),
                      fontSize: 11,
                    ),
                  ),
                ),
                for (int i = 0; i < _codeLensPickerItems.length; i++)
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    selected: i == _codeLensPickerIndex,
                    label: _codeLensPickerItems[i].lens.command!.title,
                    child: GestureDetector(
                      key: ValueKey<String>('monaco-code-lens-picker-item-$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _runCodeLens(_codeLensPickerItems[i].lens),
                      child: Container(
                        color: i == _codeLensPickerIndex
                            ? _selectedWidgetBackground
                            : null,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _codeLensPickerItems[i].lens.command!.title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: fg, fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Submits one view zone per model line that carries CodeLens commands.
  ///
  /// 1:1 with upstream `CodeLensViewZone`/`CodeLensContentWidget`: a lens group
  /// starting on line `L` is a zone anchored before `L` (`afterLineNumber =
  /// L - 1`, end-of-line column, large ordinal), the `_getLayoutInfo` height and
  /// `suppressMouseDown` (`ViewZoneHitPolicy.capture`). The zone reserves the
  /// row space (so lines below move down instead of being covered) and its
  /// builder draws the lens links for that line at column 1.
  ///
  /// Zones are rebuilt only when the resolved lens set or the feature toggle
  /// changes — not on every build — so the spec's builder identity (and hence
  /// `ViewZoneController.revision`) stays stable across unrelated rebuilds.
  /// Builders read the current theme/callback at invocation time, so theme
  /// changes still apply when the view rebuilds.
  void _syncCodeLensZones() {
    final List<ViewZoneSpec> zones = <ViewZoneSpec>[];
    if (_options.codeLens && widget.codeLensService != null) {
      final int lineCount = math.max(1, _controller.model.getLineCount());
      final ({double fontSize, double height}) lensLayout =
          _codeLensLayoutInfo();
      final Map<int, List<({int index, MonacoCodeLens lens})>> byLine =
          <int, List<({int index, MonacoCodeLens lens})>>{};
      for (int i = 0; i < _codeLenses.length; i++) {
        final MonacoCodeLens lens = _codeLenses[i];
        if (lens.command == null) continue;
        final int line = lens.range.startLineNumber;
        // 1:1 `_renderCodeLensSymbols`: invalid lenses outside the model are
        // skipped instead of being clamped onto a real line.
        if (line < 1 || line > lineCount) continue;
        (byLine[line] ??= <({int index, MonacoCodeLens lens})>[]).add((
          index: i,
          lens: lens,
        ));
      }
      final List<int> lines = byLine.keys.toList()..sort();
      for (final int line in lines) {
        final List<({int index, MonacoCodeLens lens})> entries = byLine[line]!;
        zones.add(
          ViewZoneSpec.beforeLine(
            line,
            id: '$_codeLensZoneIdPrefix$line',
            heightInPx: lensLayout.height,
            kind: ViewZoneKind.codeLens,
            hitPolicy: ViewZoneHitPolicy.capture,
            builder: (BuildContext context) =>
                _buildCodeLensZone(line, entries, lensLayout),
          ),
        );
      }
    }
    _codeLensZones.setZones(zones);
  }

  /// Upstream `CodeLensContribution._getLayoutInfo`:
  ///
  /// ```ts
  /// const lineHeightFactor = Math.max(1.3, lineHeight / fontSize);
  /// let fontSize = codeLensFontSize;
  /// if (!fontSize || fontSize < 5) { fontSize = (fontSize * .9) | 0; }
  /// return { fontSize, codeLensHeight: (fontSize * lineHeightFactor) | 0 };
  /// ```
  ///
  /// `editor.codeLensFontSize` follows upstream: a configured size `>= 5` is
  /// used verbatim, otherwise the default is 90% of `editor.fontSize`, floored.
  /// `_metrics.lineHeight` is the resolved `editor.lineHeight` (including
  /// `0` -> golden ratio and zoom), matching `getOption(EditorOption.lineHeight)`.
  ({double fontSize, double height}) _codeLensLayoutInfo() {
    final double editorFontSize = _options.fontSize;
    final double lineHeight = _metrics.lineHeight;
    final double lineHeightFactor = math.max(1.3, lineHeight / editorFontSize);
    final Object? configured = _options.optionValue('codeLensFontSize');
    double fontSize = configured is num ? configured.toDouble() : 0;
    if (fontSize < 5) {
      fontSize = (editorFontSize * 0.9).floorToDouble();
    }
    final double height = math.max(
      1.0,
      (fontSize * lineHeightFactor).floorToDouble(),
    );
    return (fontSize: fontSize, height: height);
  }

  /// `editor.codeLensFontFamily`: empty/absent falls back to the editor font.
  String? get _codeLensFontFamily {
    final Object? value = _options.optionValue('codeLensFontFamily');
    return value is String && value.isNotEmpty ? value : null;
  }

  /// Builder for the zone above model [line]: one horizontal row of lens
  /// commands, styled like the former top band (`editorCodeLens.foreground`,
  /// underline, focus/hover colors, bottom border).
  Widget _buildCodeLensZone(
    int line,
    List<({int index, MonacoCodeLens lens})> entries,
    ({double fontSize, double height}) lensLayout,
  ) {
    final Color fg = _theme.colors.foreground;
    final Color focusColor = _theme.color(
      'focusBorder',
      fallback: const Color(0xFF007ACC),
    );
    return Material(
      color: _widgetBackground,
      elevation: 0,
      child: Container(
        key: ValueKey<String>('monaco-code-lens-band-$line'),
        height: lensLayout.height,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: fg.withValues(alpha: 0.08))),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final ({int index, MonacoCodeLens lens}) entry in entries)
                _codeLensEntryWidget(
                  entry,
                  lensLayout: lensLayout,
                  fg: fg,
                  focusColor: focusColor,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// One lens label. A lens with an empty command id comes from
  /// `CodeLensCache` and is rendered as plain text (upstream
  /// `CodeLensContentWidget.withCommands` renders `id === ''` as a `span`),
  /// so a cached title can never execute a stale command.
  Widget _codeLensEntryWidget(
    ({int index, MonacoCodeLens lens}) entry, {
    required ({double fontSize, double height}) lensLayout,
    required Color fg,
    required Color focusColor,
  }) {
    final MonacoCommand command = entry.lens.command!;
    final bool actionable = command.id.isNotEmpty;
    final Widget text = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Center(
        child: Text(
          command.title,
          style: TextStyle(
            color: _theme.color(
              'editorCodeLens.foreground',
              fallback: fg.withValues(alpha: 0.7),
            ),
            fontFamily: _codeLensFontFamily ?? _textStyle.fontFamily,
            fontFamilyFallback: _textStyle.fontFamilyFallback,
            fontSize: lensLayout.fontSize,
            height: lensLayout.height / lensLayout.fontSize,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    );
    return Semantics(
      button: actionable,
      excludeSemantics: true,
      label: command.title,
      child: actionable
          ? InkWell(
              key: ValueKey<String>('monaco-code-lens-${entry.index}'),
              onTap: () => _runCodeLensCommand(command),
              focusColor: focusColor.withValues(alpha: 0.25),
              hoverColor: fg.withValues(alpha: 0.08),
              child: text,
            )
          : text,
    );
  }

  void _scheduleDocumentColors() {
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    if (widget.documentColorService == null || !_options.colorDecorators) {
      if (_documentColors.isNotEmpty && mounted) {
        setState(() => _documentColors = const <MonacoColorInformation>[]);
      }
      return;
    }
    _colorTimer = Timer(const Duration(milliseconds: 100), () {
      _refreshDocumentColors();
    });
  }

  /// Recomputes colors when providers are registered/unregistered.
  ///
  /// Mirrors `ColorDetector`'s subscription to
  /// `_languageFeaturesService.colorProvider.onDidChange(() =>
  /// this.updateColors())`.
  void _subscribeColorProviders() {
    _colorRegistrySubscription?.call();
    _colorRegistrySubscription = widget.documentColorService?.registry
        .onDidChange(_scheduleDocumentColors);
  }

  Future<void> _refreshDocumentColors() async {
    final DocumentColorService? service = widget.documentColorService;
    if (service == null || !_options.colorDecorators) return;
    final int request = ++_colorRequest;
    final int version = _controller.model.getVersionId();
    final List<MonacoColorInformation> colors = await service.provideColors(
      controller: _controller,
      defaultColorDecorators: _options.defaultColorDecorators,
    );
    if (!mounted || request != _colorRequest) return;
    if (_controller.model.getVersionId() != version) return;
    if (!mounted) return;
    // `colorDecoratorsLimit`: upstream `ColorDetector.updateColorDecorators`
    // stops adding decorators once `limit` is reached
    // (`decorations.length < limit`) and reports the truncation.
    final int limit = _options.colorDecoratorsLimit;
    final List<MonacoColorInformation> limited = colors.length > limit
        ? colors.sublist(0, limit)
        : colors;
    setState(() => _documentColors = limited);
  }

  void _onColorPickerFocusChanged() {
    if (_colorPickerModel == null || _colorPickerFocus.hasFocus) return;
    // Wait for the focus manager to settle; only close when focus really left
    // the picker (for example to another widget or the platform).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _colorPickerModel != null && !_colorPickerFocus.hasFocus) {
        _closeColorPicker(restoreFocus: false);
      }
    });
  }

  bool _openColorPickerAtPosition(Position position) {
    for (final MonacoColorInformation info in _documentColors) {
      if (_positionInRange(info.range, position)) {
        return _openColorPickerForRange(
          info.range,
          info.color,
          provider: info.provider,
        );
      }
    }
    return false;
  }

  bool _openColorPickerForRange(
    Range range,
    MonacoColor color, {
    // `standalone` selects the standalone picker entry point
    // (`editor.action.showOrFocusStandaloneColorPicker`); the picker surface
    // is the same hover picker upstream uses for both entry points.
    bool standalone = false,
    // Provider that reported the color; upstream `createColorHover(model,
    // colorInfo, provider)` asks that provider for the presentations
    // (`IColorData.provider`). Null falls back to the default presenter.
    DocumentColorProvider? provider,
  }) {
    if (!mounted) return false;
    final Document doc = _controller.model;
    final int lineCount = doc.getLineCount();
    if (range.startLineNumber < 1 ||
        range.startLineNumber > lineCount ||
        range.endLineNumber < 1 ||
        range.endLineNumber > lineCount) {
      return false;
    }
    final String originalText;
    try {
      originalText = doc.getValueInRange(range);
    } catch (_) {
      return false;
    }
    _hideHover();
    _closeContextMenu();
    _colorPickerModel?.dispose();
    _colorPickerSession?.dispose();
    final ColorPickerModel model = ColorPickerModel(
      color: color,
      range: range,
      originalText: originalText,
    );
    // The hover picker edits the document on every flush
    // (`hoverColorPickerParticipant.ts` `onColorFlushed` -> `updateEditorModel`);
    // the standalone picker only records the color and edits once through
    // `insertColor` (`StandaloneColorPickerRenderedParts`).
    final ColorPickerSession session = ColorPickerSession(
      controller: _controller,
      range: range,
      originalColor: color,
      originalText: originalText,
      provider: provider,
      documentColorService: widget.documentColorService,
      live: !standalone,
    );
    // `onDidChangeColor` refreshes the presentation labels; `onColorFlushed`
    // writes the selected presentation into the document. Both handlers are
    // async (the provider is asked for presentations), so they are chained to
    // keep the order the events were fired in.
    Future<void> pending = Future<void>.value();
    model.onColorChanged = (MonacoColor next) {
      pending = pending.then((_) => session.setColor(next));
    };
    model.onColorFlushed = (MonacoColor next) {
      if (!session.live) return;
      pending = pending.then((_) async {
        await session.setColor(next);
        // The picker itself is writing: the model-content listener must not
        // treat that as an external change and hide the picker (upstream
        // `editorUpdatedByColorPicker`).
        _colorPickerEditingModel = true;
        try {
          await session.flushColor();
        } finally {
          _colorPickerEditingModel = false;
        }
      });
    };
    // `colorPickerHeader.ts` renders the selected presentation's label
    // (`_pickedColorPresentation.textContent = model.presentation.label`).
    // The session owns the provider's presentations, so its selected label is
    // forwarded to the overlay whenever the presentations refresh
    // (`updateColorPresentations`).
    void syncProviderPresentation() {
      if (!identical(_colorPickerSession, session)) return;
      _colorPickerModel?.setProviderPresentationLabel(
        session.presentation?.label,
      );
    }

    session.addListener(syncProviderPresentation);
    unawaited(session.open().then((_) => syncProviderPresentation()));
    setState(() {
      _colorPickerModel = model;
      _colorPickerSession = session;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(_colorPickerModel, model)) return;
      _colorPickerFocus.requestFocus();
      model.inputController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: model.inputController.text.length,
      );
    });
    return true;
  }

  void _handleColorSwatchTap(int index) {
    if (index < 0 || index >= _documentColors.length) return;
    final MonacoColorInformation info = _documentColors[index];
    _openColorPickerForRange(info.range, info.color, provider: info.provider);
  }

  /// Opens or focuses the standalone color picker
  /// (`editor.action.showOrFocusStandaloneColorPicker`).
  ///
  /// Mirrors `StandaloneColorPickerController.showOrFocus`: an already visible
  /// picker is only focused again; otherwise a picker is created for the
  /// current selection, using the color decoration that contains it when the
  /// document color providers reported one, and opaque black otherwise
  /// (`StandaloneColorPickerParticipant.createColorHover` /
  /// `defaultColorInfo`).
  ///
  /// `createColorHover` re-runs `getColors(...)` for the model instead of
  /// reusing the detector's decorations, and passes no
  /// `defaultColorDecoratorsEnablement`, i.e. upstream's documented `'auto'`
  /// default. The lookup therefore stays independent of
  /// `editor.colorDecorators` / `editor.defaultColorDecorators`, so the command
  /// still finds the color under the cursor while decorations are disabled.
  Future<void> _showOrFocusStandaloneColorPicker() async {
    if (_colorPickerModel != null) {
      _colorPickerFocus.requestFocus();
      return;
    }
    final DocumentColorService? service = widget.documentColorService;
    final Selection selection = _controller.primarySelection;
    final Range selectionRange = Range(
      selection.startLineNumber,
      selection.startColumn,
      selection.endLineNumber,
      selection.endColumn,
    );
    // Opaque black over the selection range is upstream's `defaultColorInfo`.
    Range range = selectionRange;
    MonacoColor color = const MonacoColor(0xFF000000);
    DocumentColorProvider? provider;
    if (service != null) {
      final List<MonacoColorInformation> colors = await service.provideColors(
        controller: _controller,
      );
      // `createColorHover`: the last color whose range contains the selection
      // wins (`for (const colorData of colors)` without a break).
      for (final MonacoColorInformation info in colors) {
        // `Range.containsRange(colorInfo.range, defaultColorInfo.range)`.
        if (_rangeContainsRange(info.range, selectionRange)) {
          range = info.range;
          color = info.color;
          provider = info.provider;
        }
      }
    }
    if (!mounted) return;
    // A concurrent invocation may have opened the picker while the providers
    // were running (`showOrFocus` focuses the visible picker).
    if (_colorPickerModel != null) {
      _colorPickerFocus.requestFocus();
      return;
    }
    _openColorPickerForRange(
      range,
      color,
      standalone: true,
      provider: provider,
    );
  }

  /// Whether [outer] fully contains [inner] (`Range.containsRange`).
  static bool _rangeContainsRange(Range outer, Range inner) {
    final bool startAfter =
        outer.startLineNumber > inner.startLineNumber ||
        (outer.startLineNumber == inner.startLineNumber &&
            outer.startColumn > inner.startColumn);
    final bool endBefore =
        outer.endLineNumber < inner.endLineNumber ||
        (outer.endLineNumber == inner.endLineNumber &&
            outer.endColumn < inner.endColumn);
    return !startAfter && !endBefore;
  }

  void _closeColorPicker({bool restoreFocus = true}) {
    final ColorPickerModel? model = _colorPickerModel;
    if (model == null) return;
    final ColorPickerSession? session = _colorPickerSession;
    setState(() {
      _colorPickerModel = null;
      _colorPickerSession = null;
    });
    _colorPickerFocus.unfocus();
    // Cancel/Escape/outside click/focus loss close without editing
    // (`color_picker.dart` overlay contract): live hover edits are restored to
    // the original text. Apply and insert close the picker through
    // [_applyColorPicker], which writes the presentation instead.
    if (session != null) {
      _colorPickerEditingModel = true;
      unawaited(session.cancel());
      session.dispose();
    }
    model.dispose();
    if (restoreFocus && mounted) _focus.requestFocus();
  }

  void _applyColorPicker() {
    final ColorPickerModel? model = _colorPickerModel;
    if (model == null) return;
    if (_controller.readOnly) return;
    final ColorPickerSession? session = _colorPickerSession;
    if (session == null) return;
    // A typed value that is not one of the provider's presentations still has
    // to be written verbatim (the overlay lets the user type any valid color).
    final ({MonacoColor color, String text})? typed = model.applyValue;
    if (typed == null) return;
    final ColorPickerSession closing = session;
    // `updateEditorModel` writes the *selected presentation*, so map the text
    // about to be applied onto the session's presentations first (upstream's
    // picker has no text field: the presentation is chosen by clicking the
    // header or a row). A value that is not one of the provider's
    // presentations keeps the overlay's documented contract and is written
    // verbatim over the tracked range.
    final int presentationIndex = closing.presentations.indexWhere(
      (MonacoColorPresentation candidate) => candidate.label == typed.text,
    );
    setState(() {
      _colorPickerModel = null;
      _colorPickerSession = null;
    });
    _colorPickerFocus.unfocus();
    // The picker's own edit must not be seen as an external document change.
    _colorPickerEditingModel = true;
    unawaited(() async {
      if (presentationIndex >= 0) {
        // `updateEditorModel` through the provider's selected presentation:
        // the hover picker writes on the selection's flush, the standalone
        // picker records the color and writes once through [apply].
        await closing.setColor(typed.color);
        await closing.selectPresentation(presentationIndex);
        if (!closing.live) await closing.apply();
      } else {
        // Free-form text: write it over the tracked range.
        closing.controller.executeCommand(
          'editor.action.applyTextEdits',
          <MonacoTextEdit>[
            MonacoTextEdit(range: closing.range, newText: typed.text),
          ],
        );
      }
      closing.dispose();
    }());
    model.dispose();
    if (mounted) _focus.requestFocus();
  }

  Widget _buildColorPickerOverlay() {
    final ColorPickerModel? model = _colorPickerModel;
    if (model == null) return const SizedBox.shrink();
    final Document doc = _controller.model;
    final int lineCount = math.max(1, doc.getLineCount());
    final int startLine = model.range.startLineNumber
        .clamp(1, lineCount)
        .toInt();
    final int maxColumn = doc.getLineMaxColumn(startLine);
    final int startColumn = model.range.startColumn.clamp(1, maxColumn).toInt();
    final int viewLine = _viewModel.modelToViewLine(startLine, startColumn);
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double anchorLeft =
        (startColumn - 1) * _metrics.charWidth - _scroll.scrollLeft;
    const double panelWidth = 302;
    const double estimatedHeight = 226;
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final double maxLeft = math.max(0.0, viewportWidth - panelWidth - 8);
    final double left = anchorLeft.clamp(0.0, maxLeft).toDouble();
    final double belowTop = rowTop + layout.lineHeightFor(viewLine) + 4;
    final bool placeAbove =
        belowTop + estimatedHeight > viewportHeight &&
        rowTop - estimatedHeight - 4 >= 0;
    final double top = (placeAbove ? rowTop - estimatedHeight - 4 : belowTop)
        .clamp(0.0, math.max(0.0, viewportHeight - estimatedHeight - 4))
        .toDouble();
    return Positioned(
      left: left,
      top: top,
      child: ColorPickerOverlay(
        model: model,
        focusNode: _colorPickerFocus,
        readOnly: _controller.readOnly,
        onApply: _applyColorPicker,
        onCancel: _closeColorPicker,
        style: ColorPickerStyle(
          background: _widgetBackground,
          foreground: _theme.colors.foreground,
          border: _widgetBorder,
          selectedBackground: _selectedWidgetBackground,
          accent: _theme.color(
            'focusBorder',
            fallback: const Color(0xFF007ACC),
          ),
          error: _theme.color(
            'errorForeground',
            fallback: const Color(0xFFF48771),
          ),
        ),
      ),
    );
  }

  void _scheduleInlayHints() {
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    if (widget.inlayHintService == null || !_options.inlayHints.enabled) {
      _clearInlayHints();
      return;
    }
    _inlayTimer = Timer(const Duration(milliseconds: 150), () {
      _refreshInlayHints();
    });
  }

  /// 1:1: `_removeAllDecorations` + the fragment disposal of a cancelled pass.
  ///
  /// Drops the provider fragments, their injected decorations and the overlay
  /// fallback list, so a disabled service or `editor.inlayHints.enabled: false`
  /// leaves the model exactly as it was.
  void _clearInlayHints() {
    _inlayToken?.cancel();
    _inlayToken = null;
    _inlayFragments?.dispose();
    _inlayFragments = null;
    _inlayLayer?.removeAllDecorations();
    if (_inlayHints.isNotEmpty && mounted) {
      setState(() => _inlayHints = const <MonacoInlayHint>[]);
    }
  }

  /// 1:1: `InlayHintsController._updateHintsDecorators`' entry point.
  ///
  /// Hints are asked for as [InlayHintsFragments] (upstream's per-session
  /// container: anchors, ordering, provider change events) and applied as
  /// **real injected text** through [InlayHintsInjectionLayer], so the rows,
  /// the column mapping and the hit test all read the model instead of an
  /// overlay list. The [EditorInlayHint] overlay stays as the view's
  /// compatibility path for hosts that do not run a layer.
  Future<void> _refreshInlayHints() async {
    final InlayHintService? service = widget.inlayHintService;
    if (service == null || !_options.inlayHints.enabled) {
      _clearInlayHints();
      return;
    }
    final int request = ++_inlayRequest;
    final int version = _controller.model.getVersionId();
    final int lineCount = _controller.model.getLineCount();
    _syncInlayChangeSubscription(service);
    _inlayToken?.cancel();
    final CancellationTokenSource tokenSource = _inlayToken =
        CancellationTokenSource();
    InlayHintsFragments fragments;
    try {
      fragments = await service.provideFragments(
        controller: _controller,
        ranges: <Range>[
          Range(1, 1, lineCount, _controller.model.getLineMaxColumn(lineCount)),
        ],
        token: tokenSource.token,
      );
    } catch (_) {
      // A cancelled pass: `CancellationError` upstream, thrown by
      // `InlayHintsFragments.create` after its awaits.
      return;
    }
    if (!mounted || request != _inlayRequest) {
      fragments.dispose();
      return;
    }
    if (_controller.model.getVersionId() != version) {
      fragments.dispose();
      return;
    }
    final InlayHintsFragments? previous = _inlayFragments;
    _inlayFragments = fragments;
    previous?.dispose();
    final InlayHintsInjectionLayer layer = _inlayLayer ??=
        InlayHintsInjectionLayer(document: _controller.model);
    layer.update(
      fragments.items,
      layout: _inlayLayoutInfo(),
      maximumLength: _options.inlayHints.maximumLength,
    );
    setState(() {
      _inlayHints = <MonacoInlayHint>[
        for (final InlayHintItem item in fragments.items) item.hint,
      ];
    });
  }

  /// 1:1: `InlayHintsController._getLayoutInfo()` with the editor's own font.
  ///
  /// `editor.inlayHints.fontSize` (`0` falls back to `editor.fontSize`, as do
  /// values below `5` or above the editor font) and
  /// `editor.inlayHints.fontFamily` (`''` falls back to `editor.fontFamily`).
  InlayHintLayoutInfo _inlayLayoutInfo() => InlayHintLayoutInfo.resolve(
    fontSize: _options.inlayHints.fontSize,
    fontFamily: _options.inlayHints.fontFamily,
    padding: _options.inlayHints.padding,
    editorFontSize: _options.fontSize.round(),
    editorFontFamily: _options.fontFamily ?? '',
  );

  /// 1:1: `InlayHintsController`'s per-session provider change subscription.
  ///
  /// Provider `onDidChangeInlayHints` events schedule another pass, so the
  /// 150ms debounce is no longer the only trigger. It is (re)established by the
  /// pass that runs it, and binds to the controller's language at that point
  /// (a language change re-queries the providers on the next pass, upstream's
  /// `onDidChangeModelLanguage -> _onModelChange`).
  ///
  /// The LSP binding's `LspInlayHintProvider` (`lsp_extended_providers.dart`)
  /// implements [InlayHintChangeProvider] over the server's
  /// `workspace/inlayHint/refresh` stream, so LSP-provided hints refresh on
  /// server-requested changes as well as on the 150ms debounce.
  void _syncInlayChangeSubscription(InlayHintService service) {
    final String languageId = _controller.languageId;
    if (_inlayChangeSubscription != null &&
        _inlayChangeLanguage == languageId) {
      return;
    }
    _inlayChangeSubscription?.call();
    _inlayChangeSubscription = null;
    _inlayChangeLanguage = languageId;
    _inlayChangeSubscription = service.listenForChanges(
      languageId: languageId,
      listener: _scheduleInlayHints,
    );
  }

  /// `_getInlayHintLabelPart` resolved through the layer that owns the
  /// decorations: the hit test reads the model's injected runs, so the part is
  /// the one actually rendered under the pointer.
  InlayHintInjectedTextHit? _inlayHitAt(int lineNumber, int outputOffset) {
    if (!_options.inlayHints.enabled) return null;
    return _inlayLayer?.hitTest(
      lineNumber: lineNumber,
      outputOffset: outputOffset,
    );
  }

  /// 1:1: `_installLinkGesture().onMouseMoveOrRelevantKeyDown` — tracks the
  /// label part under the pointer and lazily resolves the hint item
  /// (`labelPart.item.resolve(cts.token)`), so its `tooltip` / `label` /
  /// `textEdits` are available when the hover renders.
  void _onHoverInlayHint(({int lineNumber, int outputOffset})? location) {
    InlayHintInjectedTextHit? hit;
    if (location != null && _hoverShouldShow()) {
      hit = _inlayHitAt(location.lineNumber, location.outputOffset);
      if (hit?.part == null) hit = null;
    }
    final InlayHintInjectedTextHit? previous = _inlayHoveredHit;
    final bool changed =
        (previous == null) != (hit == null) ||
        (hit != null &&
            (previous == null ||
                !identical(previous.item, hit.item) ||
                previous.part?.index != hit.part?.index));
    if (hit == null) {
      _inlayHoverResolveToken?.cancel();
      _inlayHoverResolveToken = null;
      if (previous != null) setState(() => _inlayHoveredHit = null);
      return;
    }
    if (changed) {
      _inlayHoverResolveToken?.cancel();
      final CancellationTokenSource token = _inlayHoverResolveToken =
          CancellationTokenSource();
      setState(() => _inlayHoveredHit = hit);
      unawaited(() async {
        await hit!.item.resolve(token.token);
        if (!mounted || !identical(_inlayHoveredHit, hit)) return;
        if (token.isCancelled) return;
        // The resolved `tooltip` / `textEdits` change the hover contents
        // (`InlayHintsHover.computeParts`); the running request is untouched.
        setState(() {});
      }());
    }
  }

  /// 1:1: `InlayHintsHover.computeAsync` for the part under the pointer.
  ///
  /// The part's `location` hovers (ordinals `2 + i`) need the model resolver
  /// and the target document's hover providers, which the port does not have;
  /// `inlay_hint_hover.dart` records that as its hook, so no location hovers
  /// are passed. Parts are sorted by `ordinal`, which is what the hover widget
  /// upstream (`markdownHoverParticipant`) does before rendering them.
  List<MonacoHoverPart> _inlayHoverParts() {
    final RenderedInlayHintLabelPart? part = _inlayHoveredHit?.part;
    if (part == null) return const <MonacoHoverPart>[];
    final List<MonacoHoverPart> parts =
        InlayHintsHover.computeParts(
          part: part,
          multiCursorModifier: _options.multiCursorModifier,
          isMacintosh:
              currentMonacoOperatingSystem() == MonacoOperatingSystem.mac,
        )..sort(
          (MonacoHoverPart a, MonacoHoverPart b) =>
              a.ordinal.compareTo(b.ordinal),
        );
    return parts;
  }

  /// Whether the inlay-hint hover participant has rows to show for the
  /// current anchor. The hover operation must have answered for this position
  /// (`editor.hover.delay` gate), which is what separates it from merely
  /// pointing at a label part.
  bool get _inlayHoverVisible {
    final Position? position = _hoverPosition;
    if (position == null || _inlayHoveredHit == null) return false;
    return _hoverAnswerPosition == position;
  }

  /// 1:1: `_installLinkGesture().onExecute` — a trigger-modified click on a
  /// label part runs its `location` (definition) or its `command`.
  bool _onInlayHintClick(int lineNumber, int outputOffset) {
    final InlayHintLabelPart? part = _inlayHitAt(
      lineNumber,
      outputOffset,
    )?.part?.part;
    if (part == null) return false;
    final InlayHintPartAction action = InlayHintPartAction.forPart(part);
    switch (action.activation) {
      case InlayHintPartActivation.none:
        return false;
      case InlayHintPartActivation.goToDefinition:
        _acceptLocation(action.location!);
        return true;
      case InlayHintPartActivation.executeCommand:
        _executeInlayHintCommand(action.command!);
        return true;
    }
  }

  /// 1:1: `InlayHintsController._invokeCommand` — `executeCommand(id,
  /// ...arguments)`. The port's command registry takes one argument, so the
  /// list is passed the same way the `command:` URI opener folds it (single
  /// value when there is one, the list otherwise).
  void _executeInlayHintCommand(MonacoCommand command) {
    final List<Object?> arguments = command.arguments;
    final Object? argument = arguments.isEmpty
        ? null
        : (arguments.length == 1 ? arguments.first : arguments);
    _controller.executeCommand(command.id, argument);
  }

  /// 1:1: `_installDblClickGesture` — resolves the hint item and applies its
  /// `textEdits` as one `executeEdits('inlayHint.default')` batch, then
  /// re-runs the provide pass (`updateInlayHints`).
  bool _onInlayHintDoubleClick(int lineNumber, int outputOffset) {
    final InlayHintInjectedTextHit? hit = _inlayHitAt(lineNumber, outputOffset);
    if (hit?.part == null) return false;
    unawaited(_applyInlayHintTextEdits(hit!.item));
    return true;
  }

  Future<void> _applyInlayHintTextEdits(InlayHintItem item) async {
    // Upstream: `await part.item.resolve(CancellationToken.None)`.
    final CancellationTokenSource token = CancellationTokenSource();
    await item.resolve(token.token);
    token.dispose();
    if (!mounted || _controller.readOnly) return;
    if (item.hint.textEdits.isEmpty) return;
    _controller.model.pushEditOperations(
      _controller.selections,
      inlayHintTextEditOperations(item.hint),
      null,
    );
    _controller.model.pushStackElement();
    _scheduleInlayHints();
  }

  /// The `editorInlayHint*` colours of one injected run, resolved on the run's
  /// attached [RenderedInlayHintLabelPart].
  ///
  /// Upstream resolves those through `DynamicCssRules` class names; Dart has no
  /// CSS, so the theme lookup happens here; the padding whitespace runs carry no
  /// part and stay unstyled.
  ({Color? foreground, Color? background}) _injectedTextColors(
    LineInjectedText run,
  ) {
    final Object? attached = run.options.attachedData;
    if (attached is! RenderedInlayHintLabelPart) {
      return (foreground: null, background: null);
    }
    final InlayHintKind kind = attached.item.hint.kind;
    return (
      foreground: _theme.color(switch (kind) {
        InlayHintKind.type => 'editorInlayHint.typeForeground',
        InlayHintKind.parameter => 'editorInlayHint.parameterForeground',
        InlayHintKind.other => 'editorInlayHint.foreground',
      }, fallback: _theme.colors.foreground.withValues(alpha: 0.65)),
      background: _theme.color(switch (kind) {
        InlayHintKind.type => 'editorInlayHint.typeBackground',
        InlayHintKind.parameter => 'editorInlayHint.parameterBackground',
        InlayHintKind.other => 'editorInlayHint.background',
      }, fallback: const Color(0x1AC4C4C4)),
    );
  }

  List<EditorInlayHint> _editorInlayHints() {
    // Compatibility path only: the view prefers the model's injected runs
    // whenever the document carries them, and this list stays for hosts that
    // render `EditorInlayHint` without a layer.
    if (_inlayHints.isEmpty || !_options.inlayHints.enabled) {
      return const <EditorInlayHint>[];
    }
    final Color fg = _theme.colors.foreground;
    return <EditorInlayHint>[
      for (final MonacoInlayHint hint in _inlayHints)
        EditorInlayHint(
          line: hint.position.lineNumber,
          column: hint.position.column,
          label: hint.label,
          paddingLeft: hint.paddingLeft || _options.inlayHints.padding,
          paddingRight: hint.paddingRight || _options.inlayHints.padding,
          color: _theme.color(switch (hint.kind) {
            InlayHintKind.type => 'editorInlayHint.typeForeground',
            InlayHintKind.parameter => 'editorInlayHint.parameterForeground',
            InlayHintKind.other => 'editorInlayHint.foreground',
          }, fallback: fg.withValues(alpha: 0.65)),
          background: _theme.color(switch (hint.kind) {
            InlayHintKind.type => 'editorInlayHint.typeBackground',
            InlayHintKind.parameter => 'editorInlayHint.parameterBackground',
            InlayHintKind.other => 'editorInlayHint.background',
          }, fallback: const Color(0x1AC4C4C4)),
        ),
    ];
  }

  void _scheduleDocumentLinks() {
    _linkTimer?.cancel();
    if (widget.documentLinkService == null || !_options.links) {
      // `LinkDetector` stops the pending computation and removes all link
      // decorations when `editor.links` turns off or the model changes.
      _linkToken?.cancel();
      _linkToken = null;
      _linkRequest++;
      _hoveredLinkIndex = -1;
      if (_documentLinks.isNotEmpty && mounted) {
        setState(() => _documentLinks = const <MonacoDocumentLink>[]);
      }
      return;
    }
    _linkTimer = Timer(const Duration(milliseconds: 100), () {
      _refreshDocumentLinks();
    });
  }

  /// Mirrors upstream `linkProvider.onDidChange`: a provider registration or
  /// removal re-computes the link model (upstream also stops an in-flight
  /// computation).
  void _subscribeDocumentLinkProviderChanges() {
    _linkRegistrySubscription?.call();
    _linkRegistrySubscription = null;
    final DocumentLinkService? service = widget.documentLinkService;
    if (service == null) return;
    _linkRegistrySubscription = service.registry.onDidChange(() {
      if (!mounted) return;
      _linkToken?.cancel();
      _linkToken = null;
      _scheduleDocumentLinks();
    });
  }

  Future<void> _refreshDocumentLinks() async {
    final DocumentLinkService? service = widget.documentLinkService;
    if (service == null || !_options.links) return;
    final int request = ++_linkRequest;
    final int version = _controller.model.getVersionId();
    final String languageId = _controller.languageId;
    _linkToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _linkToken = tokenSource;
    final CancellationToken token = tokenSource.token;
    List<MonacoDocumentLink> links;
    try {
      links = await service.provideLinks(controller: _controller, token: token);
    } catch (_) {
      return;
    }
    if (!mounted || request != _linkRequest) return;
    if (token.isCancelled) return;
    if (_controller.model.getVersionId() != version) return;
    if (_controller.languageId != languageId) return;
    if (!mounted) return;
    setState(() {
      _documentLinks = links;
      if (_hoveredLinkIndex >= links.length) _hoveredLinkIndex = -1;
    });
  }

  void _scheduleInlineCompletion({bool explicit = false}) {
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    if (widget.inlineCompletionService == null || _controller.readOnly) return;
    // `editor.inlineSuggest.enabled: false` never asks the providers
    // (`inlineCompletions.test.ts` "Does not trigger automatically if
    // disabled").
    if (!_options.inlineSuggest.enabled) return;
    if (_options.inlineSuggest.suppressInSnippetMode &&
        (_snippetSession?.isActive ?? false)) {
      return;
    }
    final Selection selection = _controller.primarySelection;
    if (selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn) {
      return;
    }
    // Upstream debounces automatic requests (`InlineCompletionsSource`:
    // `shouldDebounce = updateOngoing || (withDebounce && triggerKind ===
    // Automatic)`), so an explicit request starts right away; `minShowDelay`
    // lowers the earliest display time (approximated by delaying the request).
    if (explicit) {
      unawaited(_requestInlineCompletion(explicit: true));
      return;
    }
    final int delay = math
        .max(150, _options.inlineSuggest.minShowDelay)
        .clamp(0, 10000);
    _inlineTimer = Timer(Duration(milliseconds: delay), () {
      unawaited(_requestInlineCompletion(explicit: explicit));
    });
  }

  Future<void> _requestInlineCompletion({bool explicit = false}) async {
    final InlineCompletionService? service = widget.inlineCompletionService;
    if (service == null || _controller.readOnly) return;
    if (!_options.inlineSuggest.enabled) return;
    if (_options.inlineSuggest.suppressInSnippetMode &&
        (_snippetSession?.isActive ?? false)) {
      return;
    }
    final Selection selection = _controller.primarySelection;
    if (selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn) {
      return;
    }
    final int request = ++_inlineRequest;
    _inlineRequestEmpty = false;
    // `CancellationToken`: a superseded or cancelled request must not resolve
    // into a stale ghost text (`InlineCompletionsSource` cancellation).
    _inlineToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _inlineToken = tokenSource;
    _inlinePending = true;
    final Position position = _controller.primarySelection.getPosition();
    final List<MonacoInlineCompletion> items;
    try {
      items = await service.provideCompletions(
        controller: _controller,
        position: position,
        token: tokenSource.token,
        context: InlineCompletionContext(
          triggerKind: explicit
              ? InlineCompletionTriggerKind.explicit
              : InlineCompletionTriggerKind.automatic,
        ),
      );
    } finally {
      if (request == _inlineRequest) _inlinePending = false;
    }
    if (!mounted || request != _inlineRequest || tokenSource.isCancelled) {
      return;
    }
    if (items.isEmpty) {
      // `_selectedInlineCompletionId.set(undefined, undefined)`: a cycling
      // action on an empty answer leaves no suggestion.
      _inlineRequestEmpty = true;
      return;
    }
    if (_controller.primarySelection.getPosition() != position ||
        _suggestVisible ||
        _signatureHelp != null ||
        _locationPickerVisible ||
        _symbolPickerVisible) {
      return;
    }
    setState(() {
      _inlineCompletionItems = items;
      _inlineCompletionIndex = 0;
      _inlineCompletionListExplicit = explicit;
      _inlineCompletionListCurrent = true;
      _inlineCompletion = items.first;
      _inlineBaseValue = _controller.value;
    });
  }

  /// `InlineCompletionsModel._deltaSelectedInlineCompletionIndex` / `next` /
  /// `previous` (`inlineCompletionsModel.ts:873-887`): the selected candidate
  /// moves by [delta] with wrap-around over the provider's list.
  ///
  /// ```ts
  /// await this.triggerExplicitly();
  /// const completions = this._inlineCompletionItems.get() || [];
  /// if (completions.length > 0) {
  ///     const newIdx = (this.selectedInlineCompletionIndex.get() + delta + completions.length) % completions.length;
  ///     this._selectedInlineCompletionId.set(completions[newIdx].semanticId, undefined);
  /// } else {
  ///     this._selectedInlineCompletionId.set(undefined, undefined);
  /// }
  /// ```
  ///
  /// `triggerExplicitly` only asks the providers when `UpdateRequest.satisfies`
  /// rejects the cached list: it has to be an explicitly fetched list for the
  /// same position and model version. An automatic ghost (or one whose text
  /// changed by typing / a partial accept) is re-requested with the explicit
  /// trigger kind first; the list then starts again at its first item.
  Future<void> _deltaInlineCompletionIndex(int delta) async {
    // Precondition `writable && inlineSuggestionVisible` of
    // `ShowNextInlineSuggestionAction` / `ShowPreviousInlineSuggestionAction`.
    if (_inlineCompletion == null) return;
    if (!(_inlineCompletionListCurrent && _inlineCompletionListExplicit)) {
      await (_inlineCycleRequest ??= _startInlineCycleRequest());
    }
    if (!mounted) return;
    // Only the fresh explicit list is cycled; an empty answer leaves no
    // suggestion (`_selectedInlineCompletionId.set(undefined, undefined)`) and
    // a superseded request changes nothing.
    if (!_inlineCompletionListCurrent || !_inlineCompletionListExplicit) {
      if (_inlineRequestEmpty) _hideInlineCompletion();
      return;
    }
    final int count = _inlineCompletionItems.length;
    final int newIndex = (_inlineCompletionIndex + delta + count) % count;
    if (newIndex == _inlineCompletionIndex) return;
    setState(() {
      _inlineCompletionIndex = newIndex;
      _inlineCompletion = _inlineCompletionItems[newIndex];
      _inlineBaseValue = _controller.value;
    });
  }

  Future<void> _startInlineCycleRequest() async {
    try {
      await _requestInlineCompletion(explicit: true);
    } finally {
      _inlineCycleRequest = null;
    }
  }

  void _hideInlineCompletion() {
    _inlineTimer?.cancel();
    _linkTimer?.cancel();
    _inlayTimer?.cancel();
    _colorTimer?.cancel();
    _lensTimer?.cancel();
    // `InlineCompletionsModel.stop`: cancel the in-flight provider request and
    // drop its result even if it resolves later.
    _inlineRequest++;
    _inlineToken?.cancel();
    _inlineToken = null;
    _inlinePending = false;
    _inlineCompletionItems = const <MonacoInlineCompletion>[];
    _inlineCompletionIndex = 0;
    _inlineCompletionListExplicit = false;
    _inlineCompletionListCurrent = false;
    if (_inlineCompletion == null) return;
    if (!mounted) return;
    setState(() => _inlineCompletion = null);
  }

  bool _consumeInlineGhostOnTyping() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return false;
    final String oldValue = _inlineBaseValue;
    final String current = _controller.value;
    if (oldValue == current) return false;
    int prefix = 0;
    while (prefix < oldValue.length &&
        prefix < current.length &&
        oldValue.codeUnitAt(prefix) == current.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < oldValue.length - prefix &&
        suffix < current.length - prefix &&
        oldValue.codeUnitAt(oldValue.length - 1 - suffix) ==
            current.codeUnitAt(current.length - 1 - suffix)) {
      suffix++;
    }
    final String inserted = current.substring(prefix, current.length - suffix);
    final String removed = oldValue.substring(prefix, oldValue.length - suffix);
    if (inserted.isEmpty || removed.isNotEmpty) return false;
    final String filter = item.filterText ?? item.insertText;
    if (!filter.startsWith(inserted)) return false;
    final String remaining = item.insertText.startsWith(inserted)
        ? item.insertText.substring(inserted.length)
        : item.insertText;
    Range? shiftedRange;
    if (item.range != null) {
      final int start = _controller.model.getOffsetAt(
        item.range!.startLineNumber,
        item.range!.startColumn,
      );
      final int end = _controller.model.getOffsetAt(
        item.range!.endLineNumber,
        item.range!.endColumn,
      );
      final Position newStart = _controller.model.getPositionAt(
        (start + inserted.length).clamp(0, current.length),
      );
      final Position newEnd = _controller.model.getPositionAt(
        (end + inserted.length).clamp(0, current.length),
      );
      shiftedRange = Range(
        newStart.lineNumber,
        newStart.column,
        newEnd.lineNumber,
        newEnd.column,
      );
    }
    _inlineBaseValue = current;
    // The other candidates were computed for the previous model version
    // (`UpdateRequest.satisfies` compares `versionId`).
    _inlineCompletionListCurrent = false;
    _inlineCompletion = remaining.isEmpty
        ? null
        : MonacoInlineCompletion(
            insertText: remaining,
            range: shiftedRange,
            filterText: item.filterText,
          );
    return true;
  }

  /// The validated replacement range of [item]: provider ranges are clamped
  /// to the document (`TextModel.validateRange`, relaxed here); a range-less
  /// item defaults to the caret.
  Range _validatedInlineRange(MonacoInlineCompletion item) {
    final Range? range = item.range;
    if (range == null) {
      final Position caret = _controller.primarySelection.getPosition();
      return Range.fromPositions(caret, caret);
    }
    return _controller.model.validateRangeRelaxed(range);
  }

  ({int start, int end}) _inlineRangeOffsets(MonacoInlineCompletion item) {
    final Range range = _validatedInlineRange(item);
    final int length = _controller.value.length;
    final int start = _controller.model
        .getOffsetAt(range.startLineNumber, range.startColumn)
        .clamp(0, length);
    final int end = _controller.model
        .getOffsetAt(range.endLineNumber, range.endColumn)
        .clamp(start, length);
    return (start: start, end: end);
  }

  /// The cursor positions upstream calls `_positions`
  /// (`inlineCompletionsController.ts:133`: every selection's normalized end
  /// position, primary first).
  List<Position> get _inlinePositions => <Position>[
    for (final Selection selection in _controller.selections)
      Position(selection.endLineNumber, selection.endColumn),
  ];

  /// Document offset where the ghost text is painted: the caret for a
  /// range-less suggestion, otherwise the earlier of the caret and the
  /// replacement range start (see [_buildInlineCompletionOverlay]).
  int _inlineGhostDisplayOffset(MonacoInlineCompletion item) {
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    if (item.range == null) return caretOffset;
    final ({int start, int end}) offsets = _inlineRangeOffsets(item);
    return math.min(caretOffset, offsets.start);
  }

  /// `InlineCompletionContextKeys.cursorBeforeGhostText`
  /// (`inlineCompletionsController.ts:414-425`): true while a ghost text is
  /// shown and the cursor sits at the position of its first part
  /// (`firstPartPos.equals(cursorPos)`). The port paints the first ghost
  /// character at [_inlineGhostDisplayOffset], which is the caret when no
  /// replacement range precedes it.
  bool get _cursorBeforeGhostText {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null || item.insertText.isEmpty) return false;
    final Position caret = _controller.primarySelection.getPosition();
    final Position ghostStart = _controller.model.getPositionAt(
      _inlineGhostDisplayOffset(item).clamp(0, _controller.value.length),
    );
    return ghostStart.lineNumber == caret.lineNumber &&
        ghostStart.column == caret.column;
  }

  /// Whether the primary selection is non-empty; the upstream
  /// `InlineCompletionContextKeys.hasSelection` is bound from
  /// `!cursorSelection.isEmpty()` (`inlineCompletionsController.ts:377`).
  bool get _hasNonEmptySelection {
    final Selection selection = _controller.primarySelection;
    return selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn;
  }

  /// `CONTEXT_ACCESSIBILITY_MODE_ENABLED`: `editor.accessibilitySupport`
  /// (`0` auto / `1` off / `2` on, `AccessibilitySupport`); 'on' enables the
  /// mode, 'off' disables it, and 'auto' follows the platform's
  /// accessible-navigation flag (`isScreenReaderOptimized()`).
  bool get _accessibilityModeEnabled {
    final int support = _options.accessibilitySupport;
    if (support == 2) return true;
    if (support == 1) return false;
    return _mediaQueryAccessibleNavigation ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .accessibleNavigation;
  }

  /// `InlineCompletionsModel.getIndentationInfo`
  /// (`model/inlineCompletionsModel.ts:285-313`): measures the ghost text's
  /// first line when it starts inside the current line's indentation, and
  /// only while a suggest item is selected (`_selectedSuggestItem`).
  ({bool startsWithIndentation, bool startsWithIndentationLessThanTabSize})
  _inlineIndentationInfo() {
    bool startsWithIndentation = false;
    bool startsWithIndentationLessThanTabSize = true;
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (_suggestVisible &&
        _suggestIndex >= 0 &&
        item != null &&
        item.insertText.isNotEmpty) {
      final Position start = _controller.model.getPositionAt(
        _inlineGhostDisplayOffset(item).clamp(0, _controller.value.length),
      );
      final String text = item.insertText;
      final RegExpMatch? newline = RegExp(r'\r\n|\r|\n').firstMatch(text);
      final String firstLine = newline == null
          ? text
          : text.substring(0, newline.start);
      final String sourceLine = _controller.model.getLineContent(
        start.lineNumber.clamp(1, _controller.model.getLineCount()),
      );
      int indent = 0;
      while (indent < sourceLine.length) {
        final int code = sourceLine.codeUnitAt(indent);
        if (code != 0x20 && code != 0x09) break;
        indent++;
      }
      final int indentationEndColumn = indent + 1;
      if (start.column <= indentationEndColumn) {
        int firstNonWsIdx = firstNonWhitespaceIndex(firstLine);
        if (firstNonWsIdx == -1) firstNonWsIdx = firstLine.length - 1;
        startsWithIndentation = firstNonWsIdx > 0;
        final int tabSize = _controller.tabSize;
        final int visibleColumnIndentation = visibleColumnFromColumn(
          firstLine,
          firstNonWsIdx + 1,
          tabSize,
        );
        startsWithIndentationLessThanTabSize =
            visibleColumnIndentation < tabSize;
      }
    }
    return (
      startsWithIndentation: startsWithIndentation,
      startsWithIndentationLessThanTabSize:
          startsWithIndentationLessThanTabSize,
    );
  }

  void _acceptInlineCompletion() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return;
    // `InlineCompletionsModel.accept` (`inlineCompletionsModel.ts:955-983`):
    // the primary replacement plus `getSecondaryEdits` for every other cursor
    // (multi-cursor support). The cursors are placed at the ends of the
    // minimal edits (`removeTextReplacementCommonSuffixPrefix` +
    // `getEndPositionsAfterApplying`), not at the ends of the provider's
    // ranges.
    final Range editRange = _validatedInlineRange(item);
    final TextReplacement primaryEdit = TextReplacement(
      editRange,
      item.insertText,
    );
    final List<TextReplacement> edits = <TextReplacement>[
      primaryEdit,
      ...inlineCompletionSecondaryEdits(
        _controller.model,
        _inlinePositions,
        primaryEdit,
      ),
    ];
    final List<Selection> selections = <Selection>[
      for (final Position end in inlineCompletionEndPositionsAfterApplying(
        inlineCompletionRemoveCommonSuffixPrefix(edits, _controller.model),
      ))
        Selection.collapsed(end),
    ];
    final List<MonacoTextEdit> textEdits = <MonacoTextEdit>[
      for (final TextReplacement edit in edits)
        MonacoTextEdit(range: edit.range, newText: edit.text),
    ];
    _suppressInline = true;
    try {
      _controller.applyInlineCompletionEdits(
        textEdits,
        resultingSelections: selections,
      );
    } finally {
      _suppressInline = false;
    }
    _hideInlineCompletion();
  }

  /// The raw replacement the provider's item describes, as upstream
  /// `InlineCompletionItem.getSingleTextEdit` returns it: the validated range
  /// (the caret for a range-less item) with EOL-normalized `insertText`.
  TextReplacement _inlineCompletionTextEdit(MonacoInlineCompletion item) {
    final String eol = _controller.model.getEOL();
    return TextReplacement(
      _validatedInlineRange(item),
      item.insertText.replaceAll(RegExp(r'\r\n|\r|\n'), eol),
    );
  }

  /// `InlineCompletionsModel._acceptNext` (`inlineCompletionsModel.ts:1059-1120`)
  /// for `acceptNextWord` ([line] false) or `acceptNextLine`: accepts the next
  /// chunk of the computed ghost text (`computeGhostText`,
  /// `model/computeGhostText.ts:19-118`) and keeps the rest as the suggestion.
  ///
  /// The replacement spans from the primary cursor to the ghost text's first
  /// part (keeping the text already there) and is mirrored to the secondary
  /// cursors through `getSecondaryEdits`; the cursors are placed at the ends
  /// of the applied edits (`getEndPositionsAfterApplying`). A chunk that
  /// reaches the end of the ghost text when there is only one part accepts the
  /// whole suggestion
  /// (`acceptUntilIndexExclusive === ghostTextVal.length && parts.length === 1`).
  void _acceptInlineCompletionPartial({bool line = false}) {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return;
    final GhostText? ghost = computeGhostText(
      edit: _inlineCompletionTextEdit(item),
      model: _controller.model,
      mode: _options.inlineSuggest.mode,
      cursorPosition: _controller.primarySelection.getPosition(),
      previewSuffixLength: 0,
    );
    if (ghost == null || ghost.isEmpty || ghost.parts.isEmpty) return;
    final GhostTextPart firstPart = ghost.parts[0];
    final Position ghostPos = Position(ghost.lineNumber, firstPart.column);
    final String ghostTextVal = firstPart.text;
    final int acceptUntil = line
        ? inlineCompletionNextLineEnd(ghostTextVal)
        : inlineCompletionNextWordEnd(
            ghostTextVal,
            wordPattern: _controller.languageConfiguration?.wordPattern,
          );
    if (acceptUntil >= ghostTextVal.length && ghost.parts.length == 1) {
      _acceptInlineCompletion();
      return;
    }
    final String partialGhostTextVal = ghostTextVal.substring(0, acceptUntil);
    final List<Position> positions = _inlinePositions;
    final Position cursorPosition = positions[0];
    final Range replaceRange = Range.fromPositions(cursorPosition, ghostPos);
    final String newText =
        _controller.model.getValueInRange(replaceRange) + partialGhostTextVal;
    final TextReplacement primaryEdit = TextReplacement(replaceRange, newText);
    final List<TextReplacement> edits = <TextReplacement>[
      primaryEdit,
      ...inlineCompletionSecondaryEdits(
        _controller.model,
        positions,
        primaryEdit,
      ),
    ];
    final List<Selection> selections = <Selection>[
      for (final Position end in inlineCompletionEndPositionsAfterApplying(
        edits,
      ))
        Selection.collapsed(end),
    ];
    _suppressInline = true;
    try {
      _controller.applyInlineCompletionEdits(<MonacoTextEdit>[
        for (final TextReplacement edit in edits)
          MonacoTextEdit(range: edit.range, newText: edit.text),
      ], resultingSelections: selections);
    } finally {
      _suppressInline = false;
    }
    // The remaining ghost text: what is left of the first part plus the later
    // parts. The port keeps the suggestion as a single anchor-at-caret ghost
    // (no per-part layout); the upstream state re-derives parts from the
    // edited model on the next fetch.
    final String remainder =
        firstPart.text.substring(acceptUntil) +
        ghost.parts.skip(1).map((GhostTextPart p) => p.text).join();
    setState(() {
      _inlineCompletion = remainder.isEmpty
          ? null
          : MonacoInlineCompletion(insertText: remainder);
      _inlineBaseValue = _controller.value;
      // The edit bumped the model version: `UpdateRequest.satisfies` no
      // longer holds for the candidate list.
      _inlineCompletionListCurrent = false;
    });
  }

  Widget _buildInlineCompletionOverlay() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null || item.insertText.isEmpty) {
      return const SizedBox.shrink();
    }
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    final ({int start, int end}) offsets = _inlineRangeOffsets(item);
    final int displayOffset = _inlineGhostDisplayOffset(item);
    final int hideEnd = item.range == null
        ? displayOffset
        : math.max(offsets.end, caretOffset);
    final double hideWidth =
        math.max(0, hideEnd - displayOffset) * _metrics.charWidth;
    final Position displayPosition = _controller.model.getPositionAt(
      displayOffset.clamp(0, _controller.value.length),
    );
    final Position viewPosition = _viewModel.modelToViewPosition(
      displayPosition,
    );
    final ViewLayout layout = _viewLayout();
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double top =
        layout.lineTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left < 0 ? 0 : left,
      top: top < 0 ? 0 : top,
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            if (hideWidth > 0)
              Positioned(
                left: 0,
                top: 0,
                width: hideWidth,
                height: layout.lineHeightFor(viewPosition.lineNumber),
                child: ColoredBox(color: _theme.colors.background),
              ),
            Text(
              item.insertText,
              key: const ValueKey<String>('monaco-inline-completion'),
              style: _textStyle.copyWith(
                color: _theme.color(
                  'editorGhostText.foreground',
                  fallback: fg.withValues(alpha: 0.45),
                ),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _scheduleSuggest({String? inserted, bool userInitiated = true}) {
    _suggestTimer?.cancel();
    if (widget.completionService == null || _controller.readOnly) return;
    // `suggest.snippetsPreventQuickSuggestions` (`_doTriggerQuickSuggest`).
    if (_options.suggest.snippetsPreventQuickSuggestions &&
        (_snippetSession?.isActive ?? false)) {
      return;
    }
    final String? insertedChar = inserted != null && inserted.isNotEmpty
        ? inserted.substring(inserted.length - 1)
        : null;
    // `checkTriggerCharacter`: trigger characters fire independently of
    // `editor.quickSuggestions`, gated by `editor.suggestOnTriggerCharacters`
    // and skipped when this is already a quick-suggest case.
    if (insertedChar != null &&
        _isSuggestTriggerChar(insertedChar) &&
        !RegExp(r'[A-Za-z0-9_$]').hasMatch(insertedChar) &&
        !_suggestShouldAutoTrigger()) {
      if (_suggestSuppressedByInline()) return;
      _suggestTimer = Timer(Duration.zero, () {
        unawaited(_requestSuggestions(triggerCharacter: insertedChar));
      });
      return;
    }
    if (!userInitiated) return;
    if (insertedChar != null && !_isSuggestTriggerChar(insertedChar)) return;
    // `isAllOff` is checked when scheduling (`:389`) and read again when the
    // delay elapses (`:416-420`).
    if (_options.quickSuggestions.isAllOff) return;
    // `LineContext.shouldAutoTrigger`.
    if (!_suggestShouldAutoTrigger()) return;
    // `canShowQuickSuggest`: suppressed while an inline suggestion that asked
    // for suppression is visible.
    if (_suggestSuppressedByInline()) return;
    final int delay = _options.quickSuggestionsDelay.clamp(0, 5000);
    // The token category is decided when the timer fires, from the option and
    // the token that are current then, like the `_triggerQuickSuggest` callback
    // (`suggestModel.ts:402-455`).
    MonacoQuickSuggestionsValue? categoryAtFireTime() {
      final MonacoQuickSuggestionsOptions config = _options.quickSuggestions;
      // "validate enabled now"
      if (config.isAllOff) return null;
      // `!QuickSuggestionsOptions.isAllOn(config)`: check the type of the token
      // that triggered this; an all-on config never consults the token.
      final MonacoQuickSuggestionsValue category = config.isAllOn
          ? config.other
          : config.valueFor(_suggestTokenTypeAtCaret());
      if (category == MonacoQuickSuggestionsValue.off) return null;
      return category;
    }

    _suggestTimer = Timer(Duration(milliseconds: delay), () {
      final MonacoQuickSuggestionsValue? category = categoryAtFireTime();
      if (category == null) return;
      if (category == MonacoQuickSuggestionsValue.inline) {
        // `quickSuggestions: 'inline'`: the quick suggestion is shown as ghost
        // text instead of the suggest widget (`SuggestInlineCompletions`,
        // `suggestInlineCompletions.ts:144-154` applies the same token check).
        unawaited(_requestInlineQuickSuggestion());
        return;
      }
      if (category == MonacoQuickSuggestionsValue.offWhenInlineCompletions) {
        _requestSuggestWaitingForInline();
      } else {
        unawaited(_requestSuggestions());
      }
    });
  }

  /// `canShowQuickSuggest` / `canShowSuggestOnTriggerCharacters`: an inline
  /// suggestion that suppressed the suggest widget blocks automatic triggers.
  bool _suggestSuppressedByInline() {
    final MonacoInlineCompletion? item = _inlineCompletion;
    if (item == null) return false;
    return item.suppressSuggestions ||
        _options.inlineSuggest.suppressSuggestions;
  }

  /// `LineContext.shouldAutoTrigger` (`suggestModel.ts`): the caret must be at
  /// the end of a word, or one character into a word, and the word must not be
  /// numeric.
  bool _suggestShouldAutoTrigger() {
    final Selection selection = _controller.primarySelection;
    if (selection.startLineNumber != selection.endLineNumber ||
        selection.startColumn != selection.endColumn) {
      return false;
    }
    final Position position = selection.getPosition();
    final WordAtPosition? word = getWordAtPosition(_controller.model, position);
    if (word == null) return false;
    // `!isNaN(Number(word.word))`.
    if (num.tryParse(word.word) != null) return false;
    if (word.endColumn == position.column) return true;
    // Upstream allows exactly one character typed into a word
    // (`word.startColumn + 1 === pos.column`). The port widens this to any
    // non-empty prefix of the caret word: its text-input diff (`_insertedText`)
    // cannot tell "typed inside the word" from "typed at its end" when the
    // platform replaces the whole value, and the typed prefix is still the word
    // being completed (deviation reported in the WP6-M closure).
    return position.column > word.startColumn;
  }

  /// `StandardTokenType` of the token that triggered the quick suggestion —
  /// what `_doTriggerQuickSuggest` reads (`suggestModel.ts:425-428`):
  ///
  /// ```ts
  /// model.tokenization.tokenizeIfCheap(pos.lineNumber);
  /// const lineTokens = model.tokenization.getLineTokens(pos.lineNumber);
  /// const tokenType = lineTokens.getStandardTokenType(
  ///   lineTokens.findTokenIndexAtOffset(Math.max(pos.column - 1 - 1, 0)));
  /// ```
  ///
  /// The port's model tokenization is the registry the widget installs on the
  /// controller and binds the view model to (`_wireControllerTokenization`,
  /// `_monaco.tokenizers`), read through `safeTokenize`: a language without a
  /// tokenizer is upstream's null tokenization, one `Other` token per line
  /// (upstream only tokenizes when cheap; the port tokenizes synchronously).
  /// The standard type of a Monarch token is `toStandardTokenType`
  /// (`tokenization.ts:234,250`), and `QuickSuggestionsOptions.valueFor` maps
  /// everything but Comment/String to `other`.
  MonacoQuickSuggestionsTokenType _suggestTokenTypeAtCaret() {
    final Position position = _controller.primarySelection.getPosition();
    final TokenizedDocument tokenized = _monaco.tokenizers.safeTokenize(
      _controller.value,
      languageId: _controller.languageId,
    );
    final TokenizedLine line = tokenized
        .lines[position.lineNumber.clamp(1, tokenized.lines.length) - 1];
    final List<TokenizedToken> tokens = line.tokens;
    if (tokens.isEmpty) return MonacoQuickSuggestionsTokenType.other;
    // `LineTokens.findIndexInTokensArray` (`lineTokens.ts`): the first token
    // whose end offset is at or past the probe, i.e. the last token when
    // probing beyond the line.
    final int probe = math.max(position.column - 1 - 1, 0);
    int index = 0;
    while (index < tokens.length - 1 && tokens[index].endIndex < probe) {
      index++;
    }
    switch (toStandardTokenType(tokens[index].type)) {
      case UnicodeHighlightTokenType.comment:
        return MonacoQuickSuggestionsTokenType.comments;
      case UnicodeHighlightTokenType.string:
        return MonacoQuickSuggestionsTokenType.strings;
      case UnicodeHighlightTokenType.regex:
      case UnicodeHighlightTokenType.other:
        return MonacoQuickSuggestionsTokenType.other;
    }
  }

  /// `quickSuggestions: 'inline'`: request the quick suggestion and render its
  /// best item as ghost text (`SuggestWidgetAdapter`).
  Future<void> _requestInlineQuickSuggestion() async {
    if (_suggestVisible) return;
    final Position position = _controller.primarySelection.getPosition();
    final CompletionService? service = widget.completionService;
    if (service == null) return;
    final CompletionList? result = await service.provideCompletions(
      controller: _controller,
      position: position,
      inlineCompletionsAvailable: widget.inlineCompletionService != null,
      includeWordBasedSuggestions: true,
    );
    if (!mounted || _suggestVisible) return;
    if (result == null ||
        result.items.isEmpty ||
        _controller.primarySelection.getPosition() != position) {
      return;
    }
    final String prefix = _completionPrefix(position);
    for (final CompletionItem item in result.items) {
      final int? score = fuzzyMatchScore(
        prefix,
        item.filterText ?? item.label,
        matchOnWordStartOnly: _options.suggest.matchOnWordStartOnly,
      );
      if (score == null) continue;
      final String tail = _inlineQuickSuggestionTail(item);
      if (tail.isEmpty) return;
      setState(() {
        _inlineCompletionItems = const <MonacoInlineCompletion>[];
        _inlineCompletionListCurrent = false;
        _inlineCompletion = MonacoInlineCompletion(insertText: tail);
        _inlineBaseValue = _controller.value;
      });
      return;
    }
  }

  /// The part of the accepted suggestion that the user has not typed yet.
  String _inlineQuickSuggestionTail(CompletionItem item) {
    final String text = item.insertText ?? item.label;
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    int startOffset = caretOffset;
    final Range? range = item.range;
    if (range != null) {
      startOffset = _controller.model.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
    }
    final int typed = caretOffset - startOffset;
    if (typed <= 0 || typed >= text.length) return text;
    return text.substring(typed);
  }

  /// `_waitForInlineCompletionsAndTrigger`: with
  /// `quickSuggestions: offWhenInlineCompletions` the quick suggest waits for
  /// the inline completion request to settle (750 ms timeout upstream) and is
  /// dropped when a ghost text is going to show.
  void _requestSuggestWaitingForInline() {
    if (widget.inlineCompletionService == null ||
        !_options.inlineSuggest.enabled) {
      unawaited(_requestSuggestions());
      return;
    }
    if (_inlineCompletion != null) return;
    final Position position = _controller.primarySelection.getPosition();
    final String value = _controller.value;
    if (!_inlinePending) unawaited(_requestInlineCompletion());
    int elapsed = 0;
    void poll() {
      if (!mounted) return;
      if (_inlineCompletion != null) return;
      if (_controller.primarySelection.getPosition() != position ||
          _controller.value != value) {
        return;
      }
      if (_inlinePending && elapsed < 750) {
        elapsed += 50;
        Timer(const Duration(milliseconds: 50), poll);
        return;
      }
      if (_inlineCompletion == null) unawaited(_requestSuggestions());
    }

    Timer(const Duration(milliseconds: 50), poll);
  }

  bool _isSuggestTriggerChar(String ch) {
    if (RegExp(r'[A-Za-z0-9_$]').hasMatch(ch)) return true;
    if (!_options.suggestOnTriggerCharacters) return false;
    final Iterable<CompletionProvider>? providers = widget
        .completionService
        ?.registry
        .providersFor(_controller.languageId);
    if (providers == null) return false;
    for (final CompletionProvider provider in providers) {
      if (provider is CompletionTriggerCharacterProvider) {
        final CompletionTriggerCharacterProvider trigger =
            provider as CompletionTriggerCharacterProvider;
        if (trigger.triggerCharacters.contains(ch)) return true;
      }
    }
    return false;
  }

  String _insertedText(String previous, String current) {
    int prefix = 0;
    while (prefix < previous.length &&
        prefix < current.length &&
        previous.codeUnitAt(prefix) == current.codeUnitAt(prefix)) {
      prefix++;
    }
    int suffix = 0;
    while (suffix < previous.length - prefix &&
        suffix < current.length - prefix &&
        previous.codeUnitAt(previous.length - 1 - suffix) ==
            current.codeUnitAt(current.length - 1 - suffix)) {
      suffix++;
    }
    if (prefix >= current.length - suffix) return '';
    return current.substring(prefix, current.length - suffix);
  }

  bool _maybeAcceptOnCommitCharacter(String inserted) {
    if (!_options.acceptSuggestionOnCommitCharacter) return false;
    if (inserted.length != 1) return false;
    final CompletionList? list = _suggestList;
    // Commit characters require a focused suggestion
    // (`SuggestContext.HasFocusedSuggestion`).
    if (list == null || list.items.isEmpty || _suggestIndex < 0) return false;
    final CompletionItem item =
        list.items[_suggestIndex.clamp(0, list.items.length - 1)];
    if (!item.commitCharacters.contains(inserted)) return false;
    _acceptSuggestion(item, commitChar: inserted, consumeTypedCommit: true);
    return true;
  }

  String _completionPrefix(Position caret) {
    final String line = _controller.model.getLineContent(caret.lineNumber);
    int index = (caret.column - 1).clamp(0, line.length);
    final int end = index;
    while (index > 0) {
      final int c = line.codeUnitAt(index - 1);
      final bool isWord =
          (c >= 0x30 && c <= 0x39) ||
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x61 && c <= 0x7A) ||
          c == 0x5F ||
          c == 0x24;
      if (!isWord) break;
      index--;
    }
    return line.substring(index, end);
  }

  /// Requests and filters suggestions.
  ///
  /// [triggerCharacter] is set when the request came from a trigger
  /// character; it feeds `editor.suggest.selectionMode` and the list order
  /// (`provideSuggestionItems` already returns the `sortText` order).
  Future<void> _requestSuggestions({
    String? triggerCharacter,
    bool auto = true,
  }) async {
    final CompletionService? service = widget.completionService;
    if (service == null || _controller.readOnly) return;
    // `SuggestTriggerOptions.auto` of the session that opened the widget: a
    // re-request while typing keeps the original trigger kind
    // (`suggestModel.ts:818-826` reads `this._context.triggerOptions.auto`).
    if (_suggestVisible && _suggestList != null) {
      if (!auto) _suggestSessionAuto = false;
    } else {
      _suggestSessionAuto = auto;
    }
    // `SuggestContext.InsertMode` is re-read from `editor.suggest.insertMode`
    // on every `model.onDidTrigger` (`suggestController.ts:159`).
    _suggestInsertMode = _options.suggest.insertMode.name;
    // `SuggestWidget.showTriggered(auto, delay)` (`suggestWidget.ts:540-550`):
    // an explicit trigger (`auto == false`) enters `State.Loading` after
    // `delay`; `showSuggestions` clears it again. Quick suggest (`auto`) never
    // shows the loading state.
    _suggestLoadingTimer?.cancel();
    _suggestLoading = false;
    final int request = ++_suggestRequest;
    if (!auto) {
      final int delay = _options.quickSuggestionsDelay.clamp(0, 5000);
      _suggestLoadingTimer = Timer(Duration(milliseconds: delay), () {
        if (!mounted || _suggestRequest != request) return;
        if (_suggestList != null) return;
        setState(() => _suggestLoading = true);
      });
    }
    _suggestToken?.cancel();
    final CancellationTokenSource tokenSource = CancellationTokenSource();
    _suggestToken = tokenSource;
    final Position position = _controller.primarySelection.getPosition();
    final CompletionList? result = await service.provideCompletions(
      controller: _controller,
      position: position,
      token: tokenSource.token,
      inlineCompletionsAvailable: widget.inlineCompletionService != null,
      includeWordBasedSuggestions: true,
    );
    if (!mounted || request != _suggestRequest || tokenSource.isCancelled) {
      return;
    }
    // `showSuggestions` clears the loading/empty state (`_loadingTimeout.clear()`).
    _suggestLoadingTimer?.cancel();
    if (_suggestLoading || _suggestEmpty) {
      setState(() {
        _suggestLoading = false;
        _suggestEmpty = false;
        _suggestFrozen = false;
      });
    }
    // `showSuggestions` with an empty model: an explicit trigger shows
    // `State.Empty` (`No suggestions.`); quick suggest hides
    // (`isAuto ? State.Hidden : State.Empty`, `suggestWidget.ts:573-577`).
    // The port's `CompletionService` reports an empty merge as null (it has no
    // empty `CompletionList`), so "no items" covers both.
    final bool noItems =
        result == null ||
        result.items.isEmpty ||
        _controller.primarySelection.getPosition() != position;
    bool showEmptyState() {
      // `suggestModel.ts:818-826`: a manual session freezes the previous model
      // (the old list stays visible) instead of showing Empty / hiding.
      if (noItems && !_suggestSessionAuto && _suggestVisible) {
        final CompletionList? current = _suggestList;
        if (current != null && current.items.isNotEmpty) {
          setState(() {
            _suggestLoading = false;
            _suggestEmpty = false;
            _suggestFrozen = true;
          });
          return true;
        }
      }
      if (auto || !noItems) {
        _hideSuggest();
        return false;
      }
      setState(() {
        _suggestLoading = false;
        _suggestEmpty = true;
      });
      return true;
    }

    if (noItems) {
      showEmptyState();
      return;
    }
    final String prefix = _completionPrefix(position);
    final bool localityBonus = _options.suggest.localityBonus;
    final Map<String, int> distances = localityBonus
        ? _localityDistances(result.items, position)
        : const <String, int>{};
    final List<
      ({
        CompletionItem item,
        int score,
        int distance,
        int index,
        List<int> matches,
      })
    >
    scored =
        <
          ({
            CompletionItem item,
            int score,
            int distance,
            int index,
            List<int> matches,
          })
        >[];
    for (int i = 0; i < result.items.length; i++) {
      final CompletionItem item = result.items[i];
      final int? score = fuzzyMatchScore(
        prefix,
        item.filterText ?? item.label,
        matchOnWordStartOnly: _options.suggest.matchOnWordStartOnly,
      );
      if (score == null) continue;
      // `CompletionModel`: when `filterText` differs from the label the rank
      // comes from the filterText match while the highlights are recomputed
      // against the label (`anyScore`); no label match means no highlight.
      final List<int> matches = fuzzyMatchIndices(prefix, item.label);
      scored.add((
        item: item,
        score: score,
        distance: distances[item.label] ?? 0,
        index: i,
        matches: matches,
      ));
    }
    if (scored.isEmpty) {
      // `CompletionModel.items` is empty after filtering: same `State.Empty`
      // rule (`isAuto ? State.Hidden : State.Empty`).
      if (!showEmptyState()) return;
      return;
    }
    // `CompletionModel._compareCompletionItemsSnippetsUp/Down` +
    // `_compareCompletionItems`: snippet grouping, score, distance, then the
    // original (`sortText`-sorted) index.
    final MonacoSnippetSuggestions snippetOrder = _options.snippetSuggestions;
    scored.sort((
      ({
        CompletionItem item,
        int score,
        int distance,
        int index,
        List<int> matches,
      })
      a,
      ({
        CompletionItem item,
        int score,
        int distance,
        int index,
        List<int> matches,
      })
      b,
    ) {
      if (snippetOrder == MonacoSnippetSuggestions.top ||
          snippetOrder == MonacoSnippetSuggestions.bottom) {
        final bool aSnippet = a.item.kind == CompletionItemKind.snippet;
        final bool bSnippet = b.item.kind == CompletionItemKind.snippet;
        if (aSnippet != bSnippet) {
          if (snippetOrder == MonacoSnippetSuggestions.top) {
            return aSnippet ? -1 : 1;
          }
          return aSnippet ? 1 : -1;
        }
      }
      final int byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      if (localityBonus) {
        final int byDistance = a.distance.compareTo(b.distance);
        if (byDistance != 0) return byDistance;
      }
      return a.index.compareTo(b.index);
    });
    final List<CompletionItem> items = <CompletionItem>[
      for (final ({
            CompletionItem item,
            int score,
            int distance,
            int index,
            List<int> matches,
          })
          entry
          in scored)
        entry.item,
    ];
    final List<int> scores = <int>[
      for (final ({
            CompletionItem item,
            int score,
            int distance,
            int index,
            List<int> matches,
          })
          entry
          in scored)
        entry.score,
    ];
    final List<List<int>> matches = <List<int>>[
      for (final ({
            CompletionItem item,
            int score,
            int distance,
            int index,
            List<int> matches,
          })
          entry
          in scored)
        entry.matches,
    ];
    final int selectedIndex = _selectSuggestItem(
      items,
      scores,
      auto: auto,
      triggerCharacter: triggerCharacter != null,
    );
    setState(() {
      _suggestList = CompletionList(
        items: items,
        isIncomplete: result.isIncomplete,
      );
      _suggestIndex = selectedIndex;
      _suggestMatches = matches;
      _suggestVisible = true;
      _suggestFrozen = false;
      _suggestBaseValue = _controller.value;
      _suggestDetailsSelectionText = null;
    });
    _hideInlineForSuggest();
  }

  /// `WordDistance` (`localityBonus`): line distance to the nearest occurrence
  /// of each label in the current document. Upstream computes the distance to
  /// the nearest word occurrence inside the enclosing bracket ranges; the port
  /// uses the whole document as the block.
  Map<String, int> _localityDistances(
    List<CompletionItem> items,
    Position position,
  ) {
    final Set<String> wanted = <String>{
      for (final CompletionItem item in items) item.label,
    };
    if (wanted.isEmpty) return const <String, int>{};
    final Map<String, int> result = <String, int>{};
    final RegExp pattern = RegExp(defaultWordPattern);
    final Document model = _controller.model;
    for (int line = 1; line <= model.getLineCount(); line++) {
      for (final RegExpMatch match in pattern.allMatches(
        model.getLineContent(line),
      )) {
        final String word = match.group(0)!;
        if (!wanted.contains(word)) continue;
        final int distance = (line - position.lineNumber).abs();
        final int? current = result[word];
        if (current == null || distance < current) result[word] = distance;
      }
    }
    return result;
  }

  /// `Memory.select` + `suggest.selectionMode`: which row is focused when the
  /// list shows. `-1` means no focused suggestion.
  int _selectSuggestItem(
    List<CompletionItem> items,
    List<int> scores, {
    required bool auto,
    required bool triggerCharacter,
  }) {
    if (items.isEmpty) return -1;
    bool noFocus = false;
    if (auto) {
      switch (_options.suggest.selectionMode) {
        case MonacoSuggestSelectionMode.always:
          break;
        case MonacoSuggestSelectionMode.never:
          noFocus = true;
        case MonacoSuggestSelectionMode.whenTriggerCharacter:
          noFocus = !triggerCharacter;
        case MonacoSuggestSelectionMode.whenQuickSuggestion:
          noFocus = triggerCharacter;
      }
    }
    if (noFocus) return -1;
    final int topGroupEnd = _topScoreGroupEnd(scores);
    _syncSuggestMemoryOnModeChange();
    switch (_options.suggestSelection) {
      case MonacoSuggestSelection.first:
        return _preselectedIndex(items, topGroupEnd);
      case MonacoSuggestSelection.recentlyUsed:
        // `LRUMemory.select`: with trailing whitespace only the preselect
        // marker matters; otherwise the most recent accepted item wins.
        final Position caret = _controller.primarySelection.getPosition();
        final String beforeCaret = _controller.model
            .getLineContent(caret.lineNumber)
            .substring(0, math.max(0, caret.column - 1));
        if (RegExp(r'\s$').hasMatch(beforeCaret)) {
          return _preselectedIndex(items, topGroupEnd);
        }
        final String languageId = _controller.languageId;
        int best = -1;
        int bestTouch = -1;
        for (int i = 0; i < topGroupEnd; i++) {
          final CompletionItem item = items[i];
          final ({int touch, CompletionItemKind kind, String insertText})?
          memory = _suggestRecency['$languageId/${item.label}'];
          if (memory == null) continue;
          if (memory.kind != item.kind) continue;
          if (memory.insertText != (item.insertText ?? item.label)) continue;
          if (memory.touch > bestTouch) {
            bestTouch = memory.touch;
            best = i;
          }
        }
        if (best != -1) return best;
        return _preselectedIndex(items, topGroupEnd);
      case MonacoSuggestSelection.recentlyUsedByPrefix:
        // `PrefixMemory.select`: keyed by `languageId/word-until-position`.
        final Position caret = _controller.primarySelection.getPosition();
        final String prefix = _completionPrefix(caret);
        if (prefix.isEmpty) return _preselectedIndex(items, topGroupEnd);
        final ({int touch, CompletionItemKind kind, String insertText})?
        memory = _suggestPrefixRecency['${_controller.languageId}/$prefix'];
        if (memory != null) {
          for (int i = 0; i < items.length; i++) {
            final CompletionItem item = items[i];
            if (item.kind == memory.kind &&
                (item.insertText ?? item.label) == memory.insertText) {
              return i;
            }
          }
        }
        return _preselectedIndex(items, topGroupEnd);
    }
  }

  int _topScoreGroupEnd(List<int> scores) {
    final int topScore = scores.first;
    int end = 0;
    while (end < scores.length && scores[end] == topScore) {
      end++;
    }
    return end;
  }

  /// `SuggestMemoryService._withStrategy`: when `editor.suggestSelection`
  /// changes, the old strategy is saved and the new one loaded
  /// (`suggestMemory.ts:264-284`).
  void _syncSuggestMemoryOnModeChange() {
    final String mode = _options.suggestSelection.name;
    if (_loadedSuggestSelectionMode == mode) return;
    if (_loadedSuggestSelectionMode != null) {
      _saveSuggestMemory(mode: _loadedSuggestSelectionMode!, replace: true);
    }
    _loadSuggestMemory(mode);
    _loadedSuggestSelectionMode = mode;
  }

  /// Serialises the accepted-suggestion memory for the host
  /// (`SuggestMemoryService._saveState`, `suggestMemory.ts:301-310`).
  void _saveSuggestMemory({required String mode, bool replace = false}) {
    final void Function(String, String)? save = widget.onSuggestMemorySave;
    if (save == null) return;
    save('${_suggestMemoryScope()}$mode', encodeSuggestMemory(_suggestRecency));
    if (!replace) return;
    // A strategy switch keeps only the loaded strategy's entries upstream
    // (the old strategy is stored under its own name); the port's maps are
    // keyed by mode, so swapping replaces wholesale.
    _suggestRecency.clear();
    _suggestPrefixRecency.clear();
  }

  /// Restores the memory the host stored for [mode]
  /// (`SuggestMemoryService._withStrategy`'s `fromJSON` path).
  void _loadSuggestMemory(String mode) {
    final String? Function(String)? load = widget.onSuggestMemoryLoad;
    if (load == null) return;
    final String? raw = load('${_suggestMemoryScope()}$mode');
    if (raw == null || raw.isEmpty) return;
    final List<dynamic> decoded = jsonDecode(raw) as List<dynamic>;
    final Map<String, Object?> decodedMap = <String, Object?>{
      for (final dynamic entry in decoded)
        (entry as Map<String, dynamic>)['key'] as String: entry,
    };
    _suggestRecency.clear();
    for (final MapEntry<String, Object?> entry in decodedMap.entries) {
      _suggestRecency[entry.key] = decodeSuggestMemoryEntry(
        entry.value as Map<String, dynamic>,
      );
    }
  }

  /// `Memory.select` base implementation: the first item of the top-score
  /// group that asked to be preselected, otherwise the first item.
  int _preselectedIndex(List<CompletionItem> items, int topGroupEnd) {
    for (int i = 0; i < topGroupEnd; i++) {
      if (items[i].preselect) return i;
    }
    return 0;
  }

  /// `SuggestMemoryService.memorize`, in memory instead of persisted storage.
  void _memorizeSuggestion(CompletionItem item) {
    final String languageId = _controller.languageId;
    final ({int touch, CompletionItemKind kind, String insertText}) memory = (
      touch: _suggestTouch++,
      kind: item.kind,
      insertText: item.insertText ?? item.label,
    );
    _suggestRecency['$languageId/${item.label}'] = memory;
    final String prefix = _completionPrefix(
      _controller.primarySelection.getPosition(),
    );
    if (prefix.isNotEmpty) {
      _suggestPrefixRecency['$languageId/$prefix'] = memory;
    }
  }

  /// Whether the current list may keep its ghost text. `showOnSuggestConflict`
  /// decides whether an inline suggestion may render over the suggest widget
  /// (`suggestWidgetModel.test.ts` expects the conflicting completion to be
  /// suppressed).
  void _hideInlineForSuggest() {
    if (_inlineCompletion == null) return;
    switch (_options.inlineSuggest.showOnSuggestConflict) {
      case MonacoInlineSuggestShowOnSuggestConflict.always:
        return;
      case MonacoInlineSuggestShowOnSuggestConflict.never:
        _hideInlineCompletion();
      case MonacoInlineSuggestShowOnSuggestConflict.whenSuggestListIsIncomplete:
        if (_suggestList?.isIncomplete == true) return;
        _hideInlineCompletion();
    }
  }

  void _hideSuggest() {
    _suggestDetailsSelectionText = null;
    _suggestTimer?.cancel();
    _suggestLoadingTimer?.cancel();
    _suggestLoading = false;
    _suggestEmpty = false;
    _suggestFrozen = false;
    // `SuggestModel.cancel`: drop the in-flight request so a late provider
    // result cannot re-open the widget.
    _suggestRequest++;
    _suggestToken?.cancel();
    _suggestToken = null;
    if (!_suggestVisible && _suggestList == null) return;
    if (!mounted) return;
    setState(() {
      _suggestVisible = false;
      _suggestList = null;
      _suggestIndex = 0;
      _suggestMatches = const <List<int>>[];
    });
  }

  void _acceptSuggestion(
    CompletionItem item, {
    String? commitChar,
    bool consumeTypedCommit = false,
  }) {
    if (_acceptingSuggest) return;
    _acceptingSuggest = true;
    // `SuggestMemoryService.memorize` (before the edit replaces the prefix).
    _memorizeSuggestion(item);
    try {
      final String baseInsert = item.insertText ?? item.label;
      final String insert = commitChar == null
          ? baseInsert
          : '$baseInsert$commitChar';
      final Position caret = _controller.primarySelection.getPosition();
      final int caretOffset = _controller.model.getOffsetAt(
        caret.lineNumber,
        caret.column,
      );
      int startOffset;
      int endOffset;
      // `SuggestController.getOverwriteInfo`: `overwriteAfter` runs to
      // `item.editReplaceEnd` in `insertMode: 'replace'` and to
      // `item.editInsertEnd` in `insertMode: 'insert'` (the default). Legacy
      // single-range items have identical ends, so the option is only
      // observable for `{insert, replace}` items.
      final bool overwriteRight =
          _options.suggest.insertMode == MonacoSuggestInsertMode.replace;
      final Range? insertRange = item.insertRange;
      final Range? range = item.range;
      if (range != null) {
        startOffset = _controller.model.getOffsetAt(
          range.startLineNumber,
          range.startColumn,
        );
        final Range editEnd = !overwriteRight && insertRange != null
            ? insertRange
            : range;
        endOffset = consumeTypedCommit
            ? caretOffset
            : _controller.model.getOffsetAt(
                editEnd.endLineNumber,
                editEnd.endColumn,
              );
      } else {
        final int wordEnd = consumeTypedCommit
            ? math.max(0, caretOffset - (commitChar?.length ?? 0))
            : caretOffset;
        final Position wordEndPos = _controller.model.getPositionAt(wordEnd);
        PositionRange? word;
        if (consumeTypedCommit) {
          // Look at the character before the typed commit character, not the
          // commit character itself (which is punctuation and would select
          // only itself).
          if (wordEndPos.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(wordEndPos.lineNumber, wordEndPos.column - 1),
            );
          }
        } else {
          word = wordRangeAt(_controller.model, wordEndPos);
          if (word == null && wordEndPos.column > 1) {
            word = wordRangeAt(
              _controller.model,
              Position(wordEndPos.lineNumber, wordEndPos.column - 1),
            );
          }
        }
        startOffset = word != null
            ? _controller.model.getOffsetAt(
                word.start.lineNumber,
                word.start.column,
              )
            : wordEnd;
        // A provider item without a range is filled with the `{insert,
        // replace}` default range upstream (`provideSuggestionItems`
        // `defaultRange`: insert ends at the cursor, replace at the word end),
        // so `insert` stops at the caret and `replace` overwrites the rest of
        // the word.
        endOffset = consumeTypedCommit
            ? caretOffset
            : (overwriteRight && word != null
                  ? _controller.model.getOffsetAt(
                      word.end.lineNumber,
                      word.end.column,
                    )
                  : (overwriteRight ? startOffset : caretOffset));
      }
      final int length = _controller.value.length;
      startOffset = startOffset.clamp(0, length);
      endOffset = endOffset.clamp(startOffset, length);
      if (item.kind == CompletionItemKind.snippet) {
        _hideSuggest();
        _controller.setSelections(<Selection>[
          Selection(
            _controller.model.getPositionAt(startOffset).lineNumber,
            _controller.model.getPositionAt(startOffset).column,
            _controller.model.getPositionAt(endOffset).lineNumber,
            _controller.model.getPositionAt(endOffset).column,
          ),
        ]);
        _snippetSession?.dispose();
        _snippetSession = SnippetSession(
          controller: _controller,
          snippet: SnippetParser.parse(insert),
        );
        _suppressSuggest = true;
        try {
          _snippetSession!.start();
        } finally {
          _suppressSuggest = false;
        }
        return;
      }
      final String value = _controller.value;
      final String next =
          value.substring(0, startOffset) + insert + value.substring(endOffset);
      final int caretAfter = startOffset + insert.length;
      _suppressSuggest = true;
      try {
        _controller.applyTextInput(
          next,
          selectionAnchorOffset: caretAfter,
          selectionExtentOffset: caretAfter,
          closeUndoGroup: true,
        );
      } finally {
        _suppressSuggest = false;
      }
      _hideSuggest();
    } finally {
      _acceptingSuggest = false;
    }
  }

  /// Keys while the details pane owns keyboard focus (the port's
  /// [_suggestDetailsFocus] corresponds to upstream's
  /// `this._details.widget.domNode`).
  ///
  /// Upstream registers exactly one command whose `kbExpr` is
  /// `SuggestContext.DetailsFocused`: `suggestWidgetCopy`
  /// (`suggestController.ts:1119-1135`), weight `EditorContrib + 90 + 10`,
  /// primary `CtrlCmd+C` and a Windows-only secondary `CtrlCmd+Insert` (VS
  /// Code #207014, fixed in 4e1f33661de). Every other suggest keybinding is
  /// gated on `EditorContextKeys.textInputFocus`, which is false once DOM
  /// focus moves into the details pane (`codeEditorWidget.ts:1524-1528`,
  /// `:2285`: `hasTextFocus()` is the edit context, not the details node).
  /// The former `onDetailsKeyDown` handler — which refocused the editor on
  /// any non-modifier key and swallowed Ctrl/Cmd+C — was removed upstream by
  /// 4e1f33661de; `suggestWidget.ts:312-314` now only re-emits
  /// `onDetailsKeyDown`, an event with no consumer. So Escape / Enter have
  /// no suggest-specific handler here. Arrow / PageUp / PageDown / Home / End
  /// / Space scroll the details body through the browser's native scrolling
  /// once the DOM node owns focus; the port drives
  /// [_suggestDetailsScrollController] for those keys instead of letting
  /// Flutter's directional-focus shortcuts move focus out of the pane.
  KeyEventResult _handleSuggestDetailsKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    // Windows secondary chord of `suggestWidgetCopy` (VS Code #207014). The
    // shared `EditorKey` table has no Insert key yet, so it is matched here
    // rather than in `default_keybindings.dart`.
    if (currentMonacoOperatingSystem() == MonacoOperatingSystem.windows &&
        ctrl &&
        !meta &&
        !alt &&
        !shift &&
        event.logicalKey == LogicalKeyboardKey.insert) {
      _runViewCommand(MonacoViewCommands.suggestWidgetCopy, null);
      return KeyEventResult.handled;
    }
    final EditorKeyChord? chord = chordForKeyboardEvent(event);
    if (chord != null) {
      final String? command = _quickAccessKeyResolver.resolve(
        chord,
        _keyContext(),
      );
      if (command == MonacoViewCommands.suggestWidgetCopy) {
        _runViewCommand(command!, null);
        return KeyEventResult.handled;
      }
    }
    if (_scrollSuggestDetailsForKey(
      event,
      ctrl: ctrl,
      meta: meta,
      alt: alt,
      shift: shift,
    )) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Browser-default keyboard scrolling of the focused details body.
  ///
  /// Upstream has no JS key handler for these keys once the details DOM node
  /// owns focus; the browser scrolls the pane's `.body` scrollable. The port
  /// emulates that on [_suggestDetailsScrollController] (40px per line step,
  /// one viewport per page) and consumes the key so Material's
  /// `DirectionalFocusIntent` cannot move focus out of the details pane.
  bool _scrollSuggestDetailsForKey(
    KeyEvent event, {
    required bool ctrl,
    required bool meta,
    required bool alt,
    required bool shift,
  }) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    if (ctrl || meta || alt) return false;
    final LogicalKeyboardKey key = event.logicalKey;
    final bool isSpace = key == LogicalKeyboardKey.space;
    if (shift && !isSpace) return false;
    final double step;
    if (key == LogicalKeyboardKey.arrowDown) {
      step = 40;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      step = -40;
    } else if (key == LogicalKeyboardKey.pageDown || (isSpace && !shift)) {
      step = double.infinity;
    } else if (key == LogicalKeyboardKey.pageUp || (isSpace && shift)) {
      step = double.negativeInfinity;
    } else if (key == LogicalKeyboardKey.home) {
      step = double.negativeInfinity;
    } else if (key == LogicalKeyboardKey.end) {
      step = double.infinity;
    } else {
      return false;
    }
    final ScrollController controller = _suggestDetailsScrollController;
    if (controller.hasClients) {
      final ScrollPosition position = controller.position;
      final double max = position.maxScrollExtent;
      if (max > 0) {
        final double target;
        if (key == LogicalKeyboardKey.pageDown || (isSpace && !shift)) {
          target = position.pixels + position.viewportDimension;
        } else if (key == LogicalKeyboardKey.pageUp || (isSpace && shift)) {
          target = position.pixels - position.viewportDimension;
        } else if (key == LogicalKeyboardKey.home) {
          target = 0;
        } else if (key == LogicalKeyboardKey.end) {
          target = max;
        } else {
          target = position.pixels + step;
        }
        controller.jumpTo(target.clamp(0.0, max));
      }
    }
    return true;
  }

  KeyEventResult _handleSuggestKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool ctrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final bool meta =
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool altPressed =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    final bool shiftPressed = shift;
    // A bare modifier keydown is part of a chord, not typing: it must not
    // invalidate the list. Otherwise the Control press of a Ctrl+Alt+Space
    // chord would run the "any other key hides" fallback below before the
    // chord's Space arrives (upstream never hides on modifier-only keys).
    if (event.logicalKey == LogicalKeyboardKey.controlLeft ||
        event.logicalKey == LogicalKeyboardKey.controlRight ||
        event.logicalKey == LogicalKeyboardKey.shiftLeft ||
        event.logicalKey == LogicalKeyboardKey.shiftRight ||
        event.logicalKey == LogicalKeyboardKey.altLeft ||
        event.logicalKey == LogicalKeyboardKey.altRight ||
        event.logicalKey == LogicalKeyboardKey.metaLeft ||
        event.logicalKey == LogicalKeyboardKey.metaRight) {
      return KeyEventResult.ignored;
    }
    // `toggleSuggestionFocus` (`suggestController.ts:1050-1062`): precondition
    // `suggestWidgetVisible`, `kbExpr: textInputFocus`, weight
    // `EditorContrib + 90`; `CtrlCmd+Alt+Space` with the mac override
    // `WinCtrl+Alt+Space` (also Ctrl+Alt+Space). Resolve the chord through the
    // shared keymap so the same `when`/weight as upstream decides whether the
    // rule applies; Ctrl+Space keeps triggering the widget below because the
    // resolver returns `editor.action.triggerSuggest` for that chord.
    if (event is KeyDownEvent) {
      final EditorKeyChord? chord = chordForKeyboardEvent(event);
      if (chord != null) {
        final String? command = _quickAccessKeyResolver.resolve(
          chord,
          _keyContext(),
        );
        if (command == MonacoViewCommands.toggleSuggestionFocus) {
          _runViewCommand(command!, null);
          return KeyEventResult.handled;
        }
      }
    }
    if ((ctrl || meta) && event.logicalKey == LogicalKeyboardKey.space) {
      // `TriggerSuggestAction` (`suggestController.ts:798-813`) binds
      // CtrlCmd+Space (mac WinCtrl+Space); the Ctrl+Alt+Space chord belongs to
      // `toggleSuggestionFocus` and must not trigger a request.
      if (shift || altPressed) return KeyEventResult.ignored;
      // An explicit invocation has no automatic trigger, so `selectionMode`
      // does not apply.
      unawaited(_requestSuggestions(auto: false));
      return KeyEventResult.handled;
    }
    // `insertBestCompletion` (`tabCompletion: 'on'`): with the widget hidden,
    // at the end of a word and outside snippet mode, Tab triggers the suggest
    // list and accepts the best item; when no item makes a text edit the key
    // falls back to the `tab` command.
    if (event.logicalKey == LogicalKeyboardKey.tab &&
        !ctrl &&
        !meta &&
        !altPressed &&
        !shiftPressed &&
        !_suggestVisible &&
        _options.tabCompletion == MonacoTabCompletion.on &&
        !(_snippetSession?.isActive ?? false) &&
        _isAtEndOfWord()) {
      // `insertBestCompletion` (`suggestController.ts:1064-1082`, weight
      // `EditorContrib + 90`) competes with `AcceptInlineCompletion` (Tab,
      // weight 200): when the inline commit rule matches, the ghost text wins
      // and the inline block below handles the key.
      final String? tabCommand = _quickAccessKeyResolver.resolve(
        const EditorKeyChord(EditorKey.tab),
        _keyContext(),
      );
      if (tabCommand != MonacoViewCommands.inlineSuggestAccept) {
        unawaited(_acceptBestSuggestion());
        return KeyEventResult.handled;
      }
    }
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) {
      return KeyEventResult.ignored;
    }
    final bool hasModifier =
        ctrl ||
        meta ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight) ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final int itemCount = list.items.length;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && !hasModifier) {
      setState(() {
        _suggestIndex = _suggestIndex < 0 ? 0 : (_suggestIndex + 1) % itemCount;
        _suggestDetailsSelectionText = null;
      });
      _ensureSuggestVisible();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp && !hasModifier) {
      setState(() {
        _suggestIndex = _suggestIndex < 0
            ? itemCount - 1
            : (_suggestIndex - 1 + itemCount) % itemCount;
        _suggestDetailsSelectionText = null;
      });
      _ensureSuggestVisible();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter && !hasModifier) {
      // `acceptSelectedSuggestion` requires `HasFocusedSuggestion` and
      // `MakesTextEdit`; `AcceptSuggestionsOnEnter` mirrors the option
      // (`suggestController.ts:850-857`). Use the same `MakesTextEdit`
      // semantics that `_buildKeyContext` publishes so smart Enter only
      // accepts when the focused suggestion actually makes a text edit (an
      // explicit-trigger session or a differing insertText); otherwise the
      // key falls through to the editor like upstream's unmatched keybinding.
      if (_suggestIndex < 0) {
        _hideSuggest();
        return KeyEventResult.ignored;
      }
      final CompletionItem item =
          list.items[_suggestIndex.clamp(0, itemCount - 1)];
      final MonacoAcceptSuggestionOnEnter policy =
          _options.acceptSuggestionOnEnter;
      final bool accepts =
          policy == MonacoAcceptSuggestionOnEnter.on ||
          (policy == MonacoAcceptSuggestionOnEnter.smart &&
              _suggestionMakesTextEditKey(item));
      if (accepts) {
        _acceptSuggestion(item);
        return KeyEventResult.handled;
      }
      _hideSuggest();
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.tab && !hasModifier) {
      // `acceptSelectedSuggestion`: Tab accepts the focused (or first) item
      // even when `selectionMode` left the list unfocused.
      _acceptSuggestion(list.items[_suggestIndex < 0 ? 0 : _suggestIndex]);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _hideSuggest();
      return KeyEventResult.handled;
    }
    // Any other key invalidates the current list; the editor processes it and
    // the next content change may request fresh suggestions.
    _hideSuggest();
    return KeyEventResult.ignored;
  }

  /// `SuggestContext.MakesTextEdit` for `acceptSuggestionOnEnter: 'smart'`:
  /// inserting the focused item must change the text between the edit start
  /// and the caret (`suggestController.ts` `onDidFocus`).
  bool _suggestionMakesTextEdit(CompletionItem item) {
    if (item.kind == CompletionItemKind.snippet) return true;
    final String text = item.insertText ?? item.label;
    if (text.contains('\n')) return true;
    final Position caret = _controller.primarySelection.getPosition();
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    int startOffset = caretOffset;
    final Range? range = item.range;
    if (range != null) {
      startOffset = _controller.model.getOffsetAt(
        range.startLineNumber,
        range.startColumn,
      );
    }
    final int typed = caretOffset - startOffset;
    if (typed != text.length) return true;
    return _controller.value.substring(startOffset, caretOffset) != text;
  }

  /// `WordContextKey.AtEnd`: only maintained while [`tabCompletion`] is `on`.
  bool _isAtEndOfWord() {
    if (_options.tabCompletion != MonacoTabCompletion.on) return false;
    final Selection selection = _controller.primarySelection;
    final Position position = selection.getPosition();
    final WordAtPosition? word = getWordAtPosition(_controller.model, position);
    if (word == null) return false;
    return word.endColumn == position.column &&
        selection.startLineNumber == selection.endLineNumber;
  }

  /// `triggerSuggestAndAcceptBest({fallback: 'tab'})`.
  Future<void> _acceptBestSuggestion() async {
    await _requestSuggestions(auto: false);
    if (!mounted) return;
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) {
      _hideSuggest();
      _controller.executeCommand('tab');
      return;
    }
    final CompletionItem item =
        list.items[_suggestIndex < 0 ? 0 : _suggestIndex];
    if (!_suggestionMakesTextEdit(item)) {
      _hideSuggest();
      _controller.executeCommand('tab');
      return;
    }
    _acceptSuggestion(item);
  }

  /// Renders the label with the characters matched by the typed word
  /// highlighted (`editorSuggestWidget.highlightForeground` /
  /// `focusHighlightForeground`, upstream `IconLabel` in the suggest widget).
  Widget _buildSuggestItemLabel(
    CompletionItem item,
    int index,
    bool selected, {
    required double fontSize,
  }) {
    final Color baseColor = selected
        ? _suggestSelectedForeground
        : _theme.colors.foreground;
    final List<int> matches = index < _suggestMatches.length
        ? _suggestMatches[index]
        : const <int>[];
    // Same row style the width measurement uses (`suggestWidgetRenderer.ts`
    // `configureFont`: editor font family/fallback + suggestion font size +
    // letter spacing, `:116-139`).
    final TextStyle baseStyle = _suggestRowTextStyle(fontSize)
        .copyWith(color: baseColor);
    if (matches.isEmpty) {
      return Text(
        item.label,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final Color highlightColor = selected
        ? _suggestFocusHighlightForeground
        : _suggestHighlightForeground;
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final int match in matches) {
      if (match >= item.label.length) continue;
      if (match > cursor) {
        spans.add(
          TextSpan(
            text: item.label.substring(cursor, match),
            style: TextStyle(color: baseColor),
          ),
        );
      }
      spans.add(
        TextSpan(
          text: item.label.substring(match, match + 1),
          style: TextStyle(color: highlightColor, fontWeight: FontWeight.bold),
        ),
      );
      cursor = match + 1;
    }
    if (cursor < item.label.length) {
      spans.add(
        TextSpan(
          text: item.label.substring(cursor),
          style: TextStyle(color: baseColor),
        ),
      );
    }
    return Text.rich(
      TextSpan(children: spans),
      overflow: TextOverflow.ellipsis,
      style: baseStyle,
    );
  }

  void _ensureSuggestVisible() {
    void apply() {
      if (!mounted || !_suggestScrollController.hasClients) return;
      if (_suggestIndex < 0) return;
      final double itemExtent = _suggestFontMetrics.lineHeight;
      final double target = _suggestIndex * itemExtent;
      final ScrollPosition position = _suggestScrollController.position;
      final double viewport = position.viewportDimension;
      if (target < position.pixels) {
        _suggestScrollController.jumpTo(target);
      } else if (target + itemExtent > position.pixels + viewport) {
        _suggestScrollController.jumpTo(target + itemExtent - viewport);
      }
    }

    if (_suggestScrollController.hasClients) {
      apply();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      apply();
    });
  }

  /// `SuggestWidget` `State.Loading` (`suggestWidget.ts:488-495`): the widget
  /// body is the localized `Loading...` message, positioned where the list will
  /// appear (`_contentWidget.setPosition(editor.getPosition())`).
  Widget _buildSuggestLoadingOverlay({required String message}) {
    final Position caret = _controller.primarySelection.getPosition();
    final int viewLine = _viewModel.modelToViewLine(
      caret.lineNumber,
      caret.column,
    );
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double belowTop = rowTop + layout.lineHeightFor(viewLine) + 2;
    final Color foreground = _theme.colors.foreground;
    return Positioned(
      left: (caret.column - 1) * _metrics.charWidth - _scroll.scrollLeft,
      top: belowTop,
      child: Container(
        key: ValueKey<String>(
          message == 'Loading...'
              ? 'monaco-suggest-loading'
              : 'monaco-suggest-empty',
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        color: _theme.color(
          'editorSuggestWidget.background',
          fallback: _widgetBackground,
        ),
        child: Text(message, style: TextStyle(color: foreground, fontSize: 12)),
      ),
    );
  }

  /// `SuggestWidget.getLayoutInfo` (`suggestWidget.ts:962-976`):
  /// `itemHeight = clamp(editor.suggestLineHeight || fontInfo.lineHeight, 8, 1000)`.
  /// The row font is `editor.suggestFontSize || fontInfo.fontSize`
  /// (`suggestWidgetRenderer.ts:138-139`); the inline details label is 85%
  /// (`suggest.css:208`) and the status bar 80% (`suggest.css:53`).
  /// Both options are `EditorIntOption`s with a 0..1000 range upstream, so the
  /// resolved values are clamped here as well.
  ({double fontSize, double lineHeight}) get _suggestFontMetrics {
    final Object? rawFontSize = _options.optionValue('suggestFontSize');
    final Object? rawLineHeight = _options.optionValue('suggestLineHeight');
    final double configuredFontSize = rawFontSize is num
        ? rawFontSize.toDouble()
        : 0;
    final double configuredLineHeight = rawLineHeight is num
        ? rawLineHeight.toDouble()
        : 0;
    final double fontSize = configuredFontSize > 0
        ? configuredFontSize.clamp(0.0, 1000.0).toDouble()
        : _metrics.fontSize;
    final double lineHeight =
        (configuredLineHeight > 0 ? configuredLineHeight : _metrics.lineHeight)
            .clamp(8.0, 1000.0)
            .toDouble();
    return (fontSize: fontSize, lineHeight: lineHeight);
  }

  /// Cached suggestion text measurement, keyed by the completion model
  /// (`_suggestList.items` identity) and the row font
  /// (`SuggestWidget._fitContentWidth`, keyed by `_completionModel`,
  /// `suggestWidget.ts:953-955`). Keying the font as well means a
  /// `suggestFontSize`/family/letterSpacing change re-measures the open list.
  List<CompletionItem>? _suggestWidthItems;
  String? _suggestWidthFontKey;
  ({double label, double detail}) _suggestWidthText = (label: 0.0, detail: 0.0);

  /// Per-item natural label widths for the same measurement pass, used to cap
  /// the inline detail so the label keeps its full width when
  /// `editor.suggest.fitWidthToDetails` is on.
  final Map<CompletionItem, double> _suggestLabelWidthCache =
      Map<CompletionItem, double>.identity();

  /// The suggestion row font style (`suggestWidgetRenderer.ts:116-139`
  /// `configureFont`): editor font family/fallback, `editor.suggestFontSize ||
  /// fontInfo.fontSize`, and the editor letter spacing. Both the row `Text`s and
  /// the width measurement use this style so the measured advance matches the
  /// glyphs actually drawn.
  TextStyle _suggestRowTextStyle(double fontSize) => TextStyle(
    fontFamily: _textStyle.fontFamily,
    fontFamilyFallback: _textStyle.fontFamilyFallback,
    fontSize: fontSize,
    letterSpacing: _textStyle.letterSpacing,
  );

  /// Upstream's canvas-unavailable fallback (`suggestWidget.ts:975-977`) uses
  /// `typicalHalfwidthCharacterWidth`; the port scales its measured
  /// `_metrics.charWidth` (measured for `fontInfo.fontSize`, including zoom) to
  /// the suggestion row font size.
  double _suggestFallbackAdvance(double fontSize) {
    final double editorFontSize = _metrics.fontSize;
    return editorFontSize > 0
        ? _metrics.charWidth * (fontSize / editorFontSize)
        : _metrics.charWidth;
  }

  ({double label, double detail}) _measureSuggestContent({
    required List<CompletionItem> items,
    required TextStyle style,
    required double fontSize,
  }) {
    final String fontKey =
        '${style.fontFamily}|${style.fontFamilyFallback?.join(',') ?? ''}|'
        '${style.fontSize}|${style.letterSpacing}';
    if (identical(_suggestWidthItems, items) &&
        _suggestWidthFontKey == fontKey) {
      return _suggestWidthText;
    }
    final ({double label, double detail}) measured = measureSuggestContentText(
      items: items,
      style: style,
      fallbackAdvance: _suggestFallbackAdvance(fontSize),
    );
    _suggestWidthItems = items;
    _suggestWidthFontKey = fontKey;
    _suggestWidthText = measured;
    _suggestLabelWidthCache.clear();
    return measured;
  }

  double _suggestLabelWidth(
    CompletionItem item, {
    required TextStyle style,
    required double fontSize,
  }) {
    final double? cached = _suggestLabelWidthCache[item];
    if (cached != null) return cached;
    final double width = measureSuggestTextWidth(
      text: item.label,
      style: style,
      fallbackAdvance: _suggestFallbackAdvance(fontSize),
    );
    _suggestLabelWidthCache[item] = width;
    return width;
  }

  Widget _buildSuggestOverlay() {
    final CompletionList? list = _suggestList;
    // `SuggestWidget` `State.Loading` (`suggestWidget.ts:488`): before any
    // completion model arrives the widget shows `Loading...`
    // (`LOADING_MESSAGE`, `:107`) at the suggestion position.
    if (_suggestLoading && (list == null || list.items.isEmpty)) {
      return _buildSuggestLoadingOverlay(message: 'Loading...');
    }
    if (_suggestEmpty) {
      return _buildSuggestLoadingOverlay(message: 'No suggestions.');
    }
    if (!_suggestVisible || list == null || list.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final Position caret = _controller.primarySelection.getPosition();
    final int viewLine = _viewModel.modelToViewLine(
      caret.lineNumber,
      caret.column,
    );
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double belowTop = rowTop + layout.lineHeightFor(viewLine) + 2;
    final ({double fontSize, double lineHeight}) suggestMetrics =
        _suggestFontMetrics;
    final double itemExtent = suggestMetrics.lineHeight;
    final double fontSize = suggestMetrics.fontSize;
    final List<CompletionItem> items = list.items;
    final int selectedIndex = _suggestIndex >= 0
        ? _suggestIndex.clamp(0, items.length - 1)
        : -1;
    final CompletionItem? selected = selectedIndex >= 0
        ? items[selectedIndex]
        : null;
    final double listHeight = math.min(items.length, 8) * itemExtent;
    // `suggestWidget.ts` `getLayoutInfo` (`:943-945`): `statusBarHeight` is one
    // item height when `editor.suggest.showStatusBar` is on and the widget is
    // neither `State.Empty` nor `State.Loading`; those two states contribute 0.
    // `State.Frozen` keeps the status bar (it renders the list, not a message).
    final bool messageState = _suggestLoading || _suggestEmpty;
    final double statusBarHeight =
        _options.suggest.showStatusBar && !messageState ? itemExtent : 0.0;
    final double panelHeight = listHeight + statusBarHeight;
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final bool placeAbove =
        belowTop + panelHeight > viewportHeight &&
        rowTop - panelHeight - 2 >= 0;
    final double top = placeAbove ? rowTop - panelHeight - 2 : belowTop;
    // `SuggestWidget._measureContentWidth` (`suggestWidget.ts:947-988`) with a
    // real `TextPainter`: the row font is `editor.suggestFontSize || fontSize`
    // and the measured label / label+detail widths feed `suggestPanelMainWidth`
    // (the `_layout` width math at `:856-869`), including
    // `editor.suggest.fitWidthToDetails`.
    final TextStyle suggestTextStyle = _suggestRowTextStyle(fontSize);
    final ({double label, double detail}) suggestTextWidths =
        _measureSuggestContent(
          items: items,
          style: suggestTextStyle,
          fontSize: fontSize,
        );
    final double mainWidth = suggestPanelMainWidth(
      measured: suggestTextWidths,
      itemHeight: itemExtent,
      viewportWidth: viewportWidth,
      fitWidthToDetails: _options.suggest.fitWidthToDetails,
    );
    // `SuggestWidget._isDetailsVisible()` gates the panel; the payload check is
    // the render guard (`canExpandCompletionItem`, i.e.
    // `SuggestDetailsWidget.renderItem` only draws a non-empty item).
    final bool hasDetails =
        _suggestDetailsVisible &&
        selected != null &&
        _suggestionCanExpand(selected);
    final double detailsWidth = hasDetails ? 220 : 0;
    final double totalWidth = mainWidth + detailsWidth + 2;
    final double left =
        ((caret.column - 1) * _metrics.charWidth - _scroll.scrollLeft).clamp(
          0.0,
          math.max(0.0, viewportWidth - totalWidth - 8),
        );
    final double clampedTop = top.clamp(
      0.0,
      math.max(0.0, viewportHeight - panelHeight - 2),
    );
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left,
      top: clampedTop,
      child: Material(
        color: _suggestBackground,
        elevation: 3,
        child: Container(
          key: const ValueKey<String>('monaco-suggest'),
          width: totalWidth,
          decoration: BoxDecoration(
            border: Border.all(color: _suggestBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: mainWidth,
                    height: listHeight,
                    child: ListView.builder(
                      controller: _suggestScrollController,
                      itemExtent: itemExtent,
                      itemCount: items.length,
                      itemBuilder: (BuildContext context, int i) {
                        final CompletionItem item = items[i];
                        // Upstream `.contents > .main > .right`:
                        // `max-width: 70%` by default (`suggest.css:271-274`);
                        // with `fit-width-to-details` the right side has no
                        // max-width and the left keeps its natural width
                        // (`suggest.css:276-284`). `availableRowText` subtracts
                        // the row padding and the icon cell; the label is a flex
                        // child, so its measured width leaves room for the
                        // detail when the widget fits its content.
                        final bool rowIcons = _options.suggest.showIcons;
                        final double availableRowText = math.max(
                          0.0,
                          mainWidth - 16.0 - (rowIcons ? 20.0 : 0.0),
                        );
                        final double labelNatural = _suggestLabelWidth(
                          item,
                          style: suggestTextStyle,
                          fontSize: fontSize,
                        );
                        final double detailMaxWidth =
                            _options.suggest.fitWidthToDetails
                            ? math.max(0.0, availableRowText - labelNatural)
                            : availableRowText * 0.7;
                        return Semantics(
                          button: true,
                          excludeSemantics: true,
                          selected: i == selectedIndex,
                          label: item.detail == null
                              ? item.label
                              : '${item.label} ${item.detail}',
                          child: GestureDetector(
                            key: ValueKey<String>('monaco-suggest-item-$i'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _acceptSuggestion(item),
                            child: Container(
                              color: i == selectedIndex
                                  ? _suggestSelectedBackground
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Row(
                                children: <Widget>[
                                  if (_options.suggest.showIcons)
                                    // Upstream `SuggestWidgetRenderer`
                                    // (`suggestWidgetRenderer.ts:118,202`): the
                                    // kind is a codicon inside
                                    // `.suggest-icon` (16px codicon font, 4px
                                    // right margin, `suggest.css:345-349`).
                                    // Focused rows use
                                    // `editorSuggestWidget.selectedIconForeground`
                                    // (`suggest.css:128-130`); other rows
                                    // inherit the row's
                                    // `editorSuggestWidget.foreground`.
                                    Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: CodiconIcon.byName(
                                        completionKindCodicon(items[i].kind),
                                        size: 16,
                                        color: i == selectedIndex
                                            ? _theme.color(
                                                'editorSuggestWidget.selectedIconForeground',
                                                fallback:
                                                    _suggestSelectedForeground,
                                              )
                                            : _suggestForeground,
                                      ),
                                    ),
                                  Expanded(
                                    child: _buildSuggestItemLabel(
                                      item,
                                      i,
                                      i == selectedIndex,
                                      fontSize: fontSize,
                                    ),
                                  ),
                                  if (items[i].detail != null &&
                                      _options.suggest.showInlineDetails &&
                                      detailMaxWidth > 0)
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: detailMaxWidth,
                                      ),
                                      child: Text(
                                        items[i].detail!,
                                        overflow: TextOverflow.ellipsis,
                                        maxLines: 1,
                                        style:
                                            _suggestRowTextStyle(
                                              fontSize * 0.85,
                                            ).copyWith(
                                              color: fg.withValues(alpha: 0.55),
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (hasDetails)
                    Focus(
                      // Upstream binds `suggestWidgetDetailsFocused` from a
                      // focus tracker on the details DOM node
                      // (`suggestWidget.ts:307-310`); the pane is focused
                      // programmatically (`toggleDetailsFocus` ->
                      // `this._details.widget.focus()`), not by Tab traversal.
                      focusNode: _suggestDetailsFocus,
                      skipTraversal: true,
                      // The DOM node has `tabIndex = -1`
                      // (`suggestWidgetDetails.ts:195`), so nothing inside the
                      // pane is a Tab stop either.
                      descendantsAreTraversable: false,
                      child: Listener(
                        // `_onEditorMouseDown` (`suggestWidget.ts:338-343`):
                        // clicking inside the details DOM focuses
                        // `this._details.widget.domNode`.
                        behavior: HitTestBehavior.translucent,
                        onPointerDown: (_) =>
                            _suggestDetailsFocus.requestFocus(),
                        child: Container(
                          key: const ValueKey<String>('monaco-suggest-details'),
                          width: detailsWidth,
                          height: listHeight,
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: fg.withValues(alpha: 0.12),
                              ),
                            ),
                          ),
                          // `suggestWidgetDetails.ts:194` sets
                          // `userSelect = 'text'` on the details node. Its
                          // text selection is what `suggestWidgetCopy`
                          // (`suggestController.ts:1119-1135`) copies via
                          // `document.execCommand('copy')`.
                          child: Builder(
                            builder: (BuildContext context) {
                              final Widget detailsBody = SingleChildScrollView(
                                controller: _suggestDetailsScrollController,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    if (selected.detail != null &&
                                        selected.detail!.isNotEmpty)
                                      Text(
                                        selected.detail!,
                                        style: TextStyle(
                                          color: fg.withValues(alpha: 0.85),
                                          fontSize: fontSize,
                                        ),
                                      ),
                                    if (selected.documentation != null &&
                                        selected.documentation!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Text.rich(
                                          parseMonacoMarkdown(
                                            selected.documentation!,
                                            baseStyle: TextStyle(
                                              color: fg.withValues(alpha: 0.7),
                                              fontSize: fontSize,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                              // `SelectionArea` needs MaterialLocalizations and
                              // an Overlay ancestor. Bare hosts without the
                              // Flutter selection stack (this package's tests
                              // and non-Material apps) keep a non-selectable
                              // pane, so `suggestWidgetCopy` has nothing to
                              // copy there; within Material apps the text is
                              // selectable like upstream's `userSelect`.
                              if (Overlay.maybeOf(context) == null ||
                                  Localizations.of<MaterialLocalizations>(
                                        context,
                                        MaterialLocalizations,
                                      ) ==
                                      null) {
                                return detailsBody;
                              }
                              return SelectionArea(
                                // A new focused item re-renders the details DOM
                                // upstream, which drops the old DOM selection.
                                key: ValueKey<String>(
                                  'monaco-suggest-details-selection-$selectedIndex',
                                ),
                                onSelectionChanged: (SelectedContent? content) {
                                  final String? text = content?.plainText;
                                  _suggestDetailsSelectionText =
                                      text == null || text.isEmpty
                                      ? null
                                      : text;
                                },
                                child: detailsBody,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (statusBarHeight > 0)
                _buildSuggestStatusBarRow(
                  height: statusBarHeight,
                  hasFocusedSuggestion: selectedIndex >= 0,
                  hasInsertAndReplaceRange:
                      selected != null && _hasInsertAndReplaceRange(selected),
                  detailsVisible: _suggestDetailsVisible,
                  // `SuggestContext.CanResolve` is set on
                  // `widget.onDidFocus` (`suggestController.ts:212`), i.e. only
                  // while an item is focused — without one the key is unset.
                  canResolve:
                      selected != null && _suggestionCanResolve(selected),
                  hasSelectedItem: selected != null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// `editorSuggestWidgetStatus.foreground`
  /// (`transparent(editorSuggestWidgetForeground, .5)` in `suggestWidget.ts`).
  Color get _suggestStatusForeground => _theme.color(
    'editorSuggestWidgetStatus.foreground',
    fallback: _theme.colors.foreground.withValues(alpha: 0.5),
  );

  /// `SuggestWidgetStatus` (`suggestWidgetStatus.ts`) rendered as a text-only
  /// action bar, i.e. the `suggestWidgetStatusbarMenu` contributions of
  /// `suggestController.ts`:
  ///  * left, order 0: "Select" while `HasFocusedSuggestion` is false;
  ///  * left, order 1/2: the primary accept verb ("Insert" or "Replace" per
  ///    `editor.suggest.insertMode`) plus the alternative verb, both only when
  ///    the item's insert and replace ends differ
  ///    (`HasInsertAndReplaceRange`);
  ///  * right, order 1: "Show More"/"Show Less" (`CanResolve` +
  ///    `DetailsVisible`).
  Widget _buildSuggestStatusBarRow({
    required double height,
    required bool hasFocusedSuggestion,
    required bool hasInsertAndReplaceRange,
    required bool detailsVisible,
    required bool canResolve,
    required bool hasSelectedItem,
  }) {
    // Left action bar. The two `acceptSelectedSuggestion` contributions mirror
    // the `acceptSelectedSuggestion` menu entries verbatim; "Select" is the
    // one entry whose upstream label is used with `HasFocusedSuggestion`
    // negated.
    final List<({String label, bool accepts})> left =
        <({String label, bool accepts})>[];
    if (!hasFocusedSuggestion) {
      // `suggestController.ts`: "Select" (no accept command runs without a
      // focused item, so the entry is display-only).
      left.add((label: 'Select', accepts: false));
    } else if (!hasInsertAndReplaceRange) {
      left.add((label: 'Insert', accepts: true));
    } else if (_options.suggest.insertMode == MonacoSuggestInsertMode.insert) {
      left.add((label: 'Insert', accepts: true));
      left.add((label: 'Replace', accepts: true));
    } else {
      left.add((label: 'Replace', accepts: true));
      left.add((label: 'Insert', accepts: true));
    }
    // Right action bar: `toggleSuggestionDetails`, group `right`, order 1,
    // `when: DetailsVisible && CanResolve` (title "Show Less") resp.
    // `!DetailsVisible && CanResolve` (title "Show More").
    final bool showMore = canResolve && !detailsVisible;
    final bool showLess = canResolve && detailsVisible;
    final String? toggleLabel = monacoCommandKeybindingLabel(
      MonacoViewCommands.toggleSuggestionDetails,
      os: currentMonacoOperatingSystem(),
      extraKeybindings: _quickAccessExtraKeybindings(),
    );
    return Container(
      key: const ValueKey<String>('monaco-suggest-status-bar'),
      height: height,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: _theme.colors.foreground.withValues(alpha: 0.12),
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.start,
              children: <Widget>[
                // A larger `editor.suggestFontSize` can make the 80% status
                // bar labels wider than the widget; upstream clips the
                // overflow (`.suggest-status-bar { overflow: hidden }`), so
                // let each action shrink and ellipsize instead of overflowing.
                for (int i = 0; i < left.length; i++)
                  Flexible(
                    child: _buildSuggestStatusAction(
                      key: 'monaco-suggest-status-left-$i',
                      label: left[i].label,
                      // The accept contributions have no `kbOpts`; their
                      // `TextOnlyMenuEntryActionViewItem` label is therefore the
                      // bare title (`updateLabel` falls back to the label when
                      // the action id resolves no keybinding).
                      keybindingLabel: null,
                      enabled: left[i].accepts && hasSelectedItem,
                      onTap: left[i].accepts
                          ? () => _acceptSuggestItem()
                          : null,
                    ),
                  ),
              ],
            ),
          ),
          if (showMore || showLess)
            _buildSuggestStatusAction(
              key: 'monaco-suggest-status-right-0',
              label: showLess ? 'Show Less' : 'Show More',
              keybindingLabel: toggleLabel,
              // The button and `toggleSuggestionDetails` share one handler:
              // the tap goes through `executeCommand` exactly like the
              // command's own invocation.
              enabled: true,
              onTap: _toggleSuggestionDetails,
            ),
        ],
      ),
    );
  }

  /// One `ActionBar` item rendered the way `TextOnlyMenuEntryActionViewItem`
  /// renders it: `"{label} ({keybinding})"` when the action id resolves a
  /// keybinding, the bare label otherwise, with a hover highlight
  /// (`.action-item:hover` / `.hover`).
  Widget _buildSuggestStatusAction({
    required String key,
    required String label,
    required String? keybindingLabel,
    required bool enabled,
    required VoidCallback? onTap,
  }) {
    final String text = keybindingLabel == null || keybindingLabel.isEmpty
        ? label
        : '$label ($keybindingLabel)';
    return _SuggestStatusAction(
      key: ValueKey<String>(key),
      label: label,
      text: text,
      enabled: enabled,
      foreground: _suggestStatusForeground,
      fontSize: _suggestFontMetrics.fontSize * 0.8,
      onTap: onTap,
    );
  }

  /// The accept entries of the status bar (`acceptSelectedSuggestion` /
  /// `acceptAlternativeSelectedSuggestion`). Upstream's accept command is bound
  /// to Tab/Enter and not exposed as a standalone command id in the port, so
  /// the entries run the same accept path as the keys
  /// (`SuggestController.acceptSelectedSuggestion`).
  void _acceptSuggestItem() {
    final CompletionList? list = _suggestList;
    if (!_suggestVisible || list == null || list.items.isEmpty) return;
    if (_suggestIndex < 0) return;
    _acceptSuggestion(
      list.items[_suggestIndex.clamp(0, list.items.length - 1)],
    );
  }

  /// The remaining `SuggestContext` keys published by `_buildKeyContext`
  /// (`contrib/suggest/browser/suggest.ts:33-42`); `Visible`,
  /// `HasFocusedSuggestion` and `MultipleSuggestions` are set inline there.
  ///
  ///   * `suggestWidgetDetailsVisible` — `SuggestContext.DetailsVisible`, set
  ///     by `SuggestWidget.toggleDetails` (`suggestWidget.ts:727-741`). It
  ///     reflects the sticky `expandSuggestionDocs` preference
  ///     (`_isDetailsVisible`, `suggestWidget.ts:1008-1010`), the port's
  ///     [_suggestDetailsVisible].
  ///   * `suggestWidgetDetailsFocused` — `SuggestContext.DetailsFocused`, bound
  ///     from `dom.trackFocus(this._details.widget.domNode)`
  ///     (`suggestWidget.ts:307-310`): true while the details pane has focus.
  ///   * `suggestionMakesTextEdit` — `SuggestContext.MakesTextEdit`, set on
  ///     `widget.onDidFocus` (`suggestController.ts:184-206`); the
  ///     `RawContextKey` default is `true`, reported while no item is focused.
  ///   * `suggestionHasInsertAndReplaceRange` —
  ///     `SuggestContext.HasInsertAndReplaceRange`, set on `widget.onDidFocus`
  ///     (`suggestController.ts:209`).
  ///   * `suggestionInsertMode` — `SuggestContext.InsertMode`, bound from the
  ///     `editor.suggest.insertMode` option at construction and on every
  ///     trigger (`suggestController.ts:157-159`), **not** from the item.
  ///   * `suggestionCanResolve` — `SuggestContext.CanResolve`, set on
  ///     `widget.onDidFocus` (`suggestController.ts:212`).
  ///
  /// Upstream only rebinds the item-derived keys when a suggestion receives
  /// focus; the port recomputes them from [_focusedSuggestItem] on each
  /// `_buildKeyContext` call instead of keeping stale values after the list
  /// loses focus. Every `when` clause that reads them also requires
  /// `HasFocusedSuggestion`, so without one they report the `RawContextKey`
  /// defaults: `false`, except `MakesTextEdit`'s `true`.
  Map<String, Object?> _suggestContextKeys() {
    final CompletionItem? focused = _focusedSuggestItem;
    return <String, Object?>{
      'suggestWidgetDetailsVisible': _suggestDetailsVisible,
      'suggestWidgetDetailsFocused':
          _suggestDetailsVisible && _suggestDetailsFocus.hasFocus,
      'suggestionMakesTextEdit': focused == null
          ? true
          : _suggestionMakesTextEditKey(focused),
      'suggestionHasInsertAndReplaceRange':
          focused != null && _hasInsertAndReplaceRange(focused),
      'suggestionInsertMode': _suggestInsertMode,
      'suggestionCanResolve': focused != null && _suggestionCanResolve(focused),
    };
  }

  /// `SuggestContext.MakesTextEdit` as `SuggestController` sets it in
  /// `widget.onDidFocus` (`suggestController.ts:185-206`):
  ///
  ///     let value = true;
  ///     if (acceptSuggestionOnEnter === 'smart'
  ///       && model.state === State.Auto
  ///       && !item.completion.additionalTextEdits
  ///       && !(insertTextRules & InsertAsSnippet)
  ///       && endColumn - startColumn === insertText.length) {
  ///       value = oldText !== insertText;
  ///     }
  ///
  /// So the key is only false for a smart-Enter session triggered
  /// automatically (the port's [_suggestSessionAuto]) whose focused
  /// non-snippet item would retype exactly the text between `editStart` and
  /// the caret. The port's `CompletionItem` has no `additionalTextEdits` and
  /// models snippets as [CompletionItemKind.snippet]; a range-less item's
  /// `editStart` is the start of upstream's `provideSuggestionItems` default
  /// range (`model.getWordAtPosition(position)`, `suggest.ts:226-228`).
  bool _suggestionMakesTextEditKey(CompletionItem item) {
    if (_options.acceptSuggestionOnEnter !=
            MonacoAcceptSuggestionOnEnter.smart ||
        !_suggestSessionAuto ||
        item.kind == CompletionItemKind.snippet) {
      return true;
    }
    final String text = item.insertText ?? item.label;
    final Position caret = _controller.primarySelection.getPosition();
    final int editStartColumn =
        item.insertRange?.startColumn ??
        item.range?.startColumn ??
        getWordAtPosition(_controller.model, caret)?.startColumn ??
        caret.column;
    if (caret.column - editStartColumn != text.length) return true;
    final int startOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      editStartColumn,
    );
    final int caretOffset = _controller.model.getOffsetAt(
      caret.lineNumber,
      caret.column,
    );
    if (startOffset > caretOffset) return true;
    return _controller.value.substring(startOffset, caretOffset) != text;
  }

  /// `SuggestContext.HasInsertAndReplaceRange` (set on `widget.onDidFocus`,
  /// `suggestController.ts:209`: `!Position.equals(item.editInsertEnd,
  /// item.editReplaceEnd)`). Legacy single-range items have identical ends;
  /// range-less items get upstream's `{insert, replace}` default range
  /// (`provideSuggestionItems`, `suggest.ts:226-228`: replace end at
  /// `model.getWordAtPosition(position)`'s word end, insert end at the caret),
  /// so their ends differ while the caret sits before the word's end.
  bool _hasInsertAndReplaceRange(CompletionItem item) {
    final Range? insertRange = item.insertRange;
    final Range? range = item.range;
    if (insertRange == null) {
      if (range != null) return false;
      final Position caret = _controller.primarySelection.getPosition();
      final WordAtPosition? word = getWordAtPosition(_controller.model, caret);
      return word != null && word.endColumn != caret.column;
    }
    return range == null ||
        insertRange.endLineNumber != range.endLineNumber ||
        insertRange.endColumn != range.endColumn;
  }

  /// `SuggestContext.CanResolve` (`suggestController.ts:212`):
  /// `Boolean(item.provider.resolveCompletionItem) ||
  ///  Boolean(item.completion.documentation) ||
  ///  item.completion.detail !== item.completion.label`.
  /// The port's providers expose no `resolveCompletionItem`, so only the last
  /// two terms apply. Note the strict inequality on `detail`: a *missing*
  /// detail still counts (`undefined !== label`), so the status bar can offer
  /// "Show More" for an item `canExpandCompletionItem` would refuse to expand.
  bool _suggestionCanResolve(CompletionItem item) =>
      (item.documentation?.isNotEmpty ?? false) || item.detail != item.label;

  /// `canExpandCompletionItem` (`suggestWidgetDetails.ts:23-25`):
  /// `Boolean(completion.documentation || (completion.detail &&
  /// completion.detail !== completion.label))`. Narrower than `CanResolve`:
  /// a missing detail or a detail identical to the label does not expand, and
  /// the port resolves details eagerly so the payload is already present.
  bool _suggestionCanExpand(CompletionItem item) =>
      (item.documentation?.isNotEmpty ?? false) ||
      ((item.detail?.isNotEmpty ?? false) && item.detail != item.label);

  void _onHoverPosition(Position? position) {
    // `_hoverPosition` is cleared below; the hover's own pointer regions use
    // the last anchor to decide whether the hover is still on screen.
    if (_hoverPosition != null) _hoverPointerLeavePosition = _hoverPosition;
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    // A new anchor abandons the running computation's loading message
    // (`ContentHoverController._startHoverOperationIfNecessary` restarts it).
    _hoverLoadingTimer?.cancel();
    if (_hoverLoading) {
      setState(() => _hoverLoading = false);
    }
    _suggestTimer?.cancel();
    if (position == null) {
      _hoverPosition = null;
      _hoverAnchorRange = null;
      if (_hoveredLinkIndex != -1 || _linkHoverActive) {
        setState(() {
          _hoveredLinkIndex = -1;
          _linkHoverActive = false;
        });
      }
      _scheduleHoverHide();
      return;
    }
    // Upstream `ContentHoverController._reactToEditorMouseMove` builds a
    // `HoverRangeAnchor` from the mouse target's range
    // (`new HoverRangeAnchor(priority, range, ...)`), not from a bare
    // position: dragging across a range or resting on a multi-column token
    // anchors the whole range, which is what the hover participants filter on.
    final Range anchor = _hoverAnchorRangeAtPosition(position);
    _hoverAnchorRange = anchor;
    int linkIndex = -1;
    for (int i = 0; i < _documentLinks.length; i++) {
      if (_positionInRange(_documentLinks[i].range, position)) {
        linkIndex = i;
        break;
      }
    }
    // `ClickLinkGesture.isEnabled`: the trigger modifier is Ctrl/Cmd; the
    // active link decoration requires it, while the hover message does not.
    final bool active = _ctrlOrMetaPressed();
    if (linkIndex != _hoveredLinkIndex || active != _linkHoverActive) {
      setState(() {
        _hoveredLinkIndex = linkIndex;
        _linkHoverActive = active;
      });
    }
    _hoverPointerOver = false;
    _hoverPosition = position;
    // Upstream `ContentHoverController._reactToEditorMouseMove`: when
    // `shouldShowHover` is false the content hover is hidden and no computation
    // starts. `editor.hover.enabled: 'onKeyboardModifier'` re-shows the hover
    // from `_onHardwareKeyForLinkHover` once the trigger modifier is pressed.
    if (!_hoverShouldShow()) {
      _hoverTimer?.cancel();
      _scheduleHoverHide();
      return;
    }
    _hoverTimer = Timer(Duration(milliseconds: _hoverOptions.delay), () {
      // `ContentHoverComputer.computeSync` runs every participant, so the
      // hover operation starts even without a provider when a synchronous
      // participant (the unicode one) answers for this anchor.
      if (widget.hoverService == null && !_hasHoverPartsAt(anchor)) {
        return;
      }
      _requestHover(position, anchor);
    });
  }

  /// The `HoverRangeAnchor.range` a mouse hover at [position] anchors on.
  ///
  /// Upstream takes the range of the `MouseTarget`. While a mouse selection
  /// drag is in flight every character the pointer crosses becomes selected,
  /// so upstream's mouse target is the dragged text; the port has no per-target
  /// range type yet, so it derives the same thing from the model: a non-empty
  /// selection (the drag lives in it) anchors on that selection's range, and an
  /// idle pointer anchors on the single character it is on
  /// (`[column, column + charLength)`, astral-safe).
  ///
  /// The single-character range is exactly what the former collapsed anchor
  /// `[column, column]` matched (`range.startColumn <= anchor.startColumn &&
  /// range.endColumn >= anchor.endColumn`), so a pointer without a selection
  /// keeps every previous participant answer, while a *range* anchor (the drag
  /// selection) only matches highlights whose range it fully contains —
  /// `UnicodeHighlighterHover.isValidForHoverAnchor`.
  Range _hoverAnchorRangeAtPosition(Position position) {
    final int lineCount = _controller.model.getLineCount();
    if (position.lineNumber < 1 || position.lineNumber > lineCount) {
      return Range(
        position.lineNumber,
        position.column,
        position.lineNumber,
        position.column,
      );
    }
    final Selection primary = _controller.primarySelection;
    final Range selectionRange = primary.getRange();
    final bool dragged =
        !selectionRange.isEmptyRange() &&
        _positionInRange(selectionRange, position);
    if (dragged) return selectionRange;
    final int maxColumn = _controller.model.getLineMaxColumn(
      position.lineNumber,
    );
    final int length = _characterLengthAtPosition(position);
    // A run at the very end of a line stops at the line break: upstream never
    // yields a range spanning lines here (`Range` would also normalise an
    // `endColumn` past the line length away).
    return Range(
      position.lineNumber,
      position.column,
      position.lineNumber,
      math.min(position.column + length, maxColumn),
    );
  }

  /// The UTF-16 length of the code point at [position] (1, or 2 for an astral
  /// character), or 1 when the position is past the end of its line.
  int _characterLengthAtPosition(Position position) {
    final Document document = _controller.model;
    if (position.lineNumber < 1 ||
        position.lineNumber > document.getLineCount()) {
      return 1;
    }
    final String line = document.getLineContent(position.lineNumber);
    final int index = position.column - 1;
    if (index < 0 || index >= line.length) return 1;
    final int unit = line.codeUnitAt(index);
    final bool leadsPair =
        unit >= 0xD800 &&
        unit <= 0xDBFF &&
        index + 1 < line.length &&
        line.codeUnitAt(index + 1) >= 0xDC00 &&
        line.codeUnitAt(index + 1) <= 0xDFFF;
    return leadsPair ? 2 : 1;
  }

  /// Whether a synchronous hover participant (rendered without a provider
  /// result) answers for [anchorRange].
  List<UnicodeHighlightHoverEntry> _unicodeHoverEntriesAt(Range anchorRange) {
    if (_unicodeHighlights.isEmpty) {
      return const <UnicodeHighlightHoverEntry>[];
    }
    if (_effectiveUnicodeOptions().isDisabled) {
      return const <UnicodeHighlightHoverEntry>[];
    }
    final List<UnicodeHighlightHoverEntry> direct =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: anchorRange,
          lineDecorations: _unicodeHighlights,
        );
    if (direct.isNotEmpty) return direct;
    // Two model columns can share one caret offset when the character before
    // this one is zero-width (the pointer over it resolves to the next column).
    // Upstream's mouse target keeps the pointer x and reports the pointed-at
    // character; the port only has the column, so the character *ending* at
    // this column is the second candidate.
    if (anchorRange.startLineNumber == anchorRange.endLineNumber &&
        anchorRange.startColumn == anchorRange.endColumn - 1 &&
        anchorRange.startColumn > 1) {
      return UnicodeHighlighterHoverParticipant.computeSync(
        anchor: Range(
          anchorRange.startLineNumber,
          anchorRange.startColumn - 1,
          anchorRange.endLineNumber,
          anchorRange.endColumn - 1,
        ),
        lineDecorations: _unicodeHighlights,
      );
    }
    return const <UnicodeHighlightHoverEntry>[];
  }

  /// Part of the provider-less path: the participants that compute
  /// synchronously (the unicode one) decide whether the hover opens at all.
  bool _hasHoverPartsAt(Range anchorRange) =>
      _unicodeHoverEntriesAt(anchorRange).isNotEmpty;

  /// The `HoverRangeAnchor.range` currently in force, falling back to the
  /// collapsed position for a hover anchored before the range was recorded.
  Range _hoverAnchorRangeFor(Position position) =>
      _hoverAnchorRange ??
      Range(
        position.lineNumber,
        position.column,
        position.lineNumber,
        position.column,
      );

  bool _ctrlOrMetaPressed() {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
  }

  /// Upstream `ClickLinkGesture.onMouseMoveOrRelevantKeyDown`: a modifier key
  /// down/up re-evaluates the currently hovered link without a mouse move.
  bool _onHardwareKeyForLinkHover(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyUpEvent) return false;
    if (_hoverPosition == null && _hoveredLinkIndex < 0) return false;
    final bool active = _ctrlOrMetaPressed();
    if (active != _linkHoverActive) {
      setState(() => _linkHoverActive = active);
    }
    // 1:1: `ContentHoverController._onKeyDown` — with
    // `editor.hover.enabled == 'onKeyboardModifier'` pressing the trigger
    // modifier shows the hover of the last mouse position without waiting for
    // another mouse move.
    if (event is KeyDownEvent &&
        _hover == null &&
        _hoverPosition != null &&
        _hoverOptions.enabled == MonacoHoverEnabled.onKeyboardModifier &&
        _hoverShouldShow()) {
      _requestHover(_hoverPosition!);
    }
    // 1:1: `ContentHoverController._onKeyDown`: a non-modifier key press hides
    // the content hover (the shortcut-lookup exemption is not modelled here).
    if (event is KeyDownEvent &&
        (_hover != null || _hoverLoading) &&
        !_isModifierKey(event.logicalKey)) {
      _hideHover();
    }
    return false;
  }

  bool _isModifierKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight;

  void _scheduleHoverHide() {
    // `_hover` is the provider result only; a hover built from the synchronous
    // participants (the unicode one) has none, so the pending operation or its
    // answer decides whether there is anything to hide.
    if (_hover == null &&
        !_hoverLoading &&
        _hoverAnswerPosition == null &&
        _hoverTimer == null) {
      return;
    }
    final MonacoHoverOptions options = _hoverOptions;
    _hoverHideTimer?.cancel();
    // Upstream `editor.hover.hidingDelay` (default 300 ms) is the grace period
    // before the hover hides; `editor.hover.sticky` decides whether resting the
    // pointer over the widget keeps it open.
    _hoverHideTimer = Timer(Duration(milliseconds: options.hidingDelay), () {
      if (options.sticky && _hoverPointerOver) return;
      _hideHover();
    });
  }

  void _hideHover() {
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _hoverLoadingTimer?.cancel();
    _hoverPointerOver = false;
    final bool rebuilt =
        _hover != null || _hoverLoading || _hoverAnswerPosition != null;
    _hoverPosition = null;
    _hoverAnchorRange = null;
    _hoverAnswerPosition = null;
    _hoverFocusedPartIndex = -1;
    _hoverRowUnderPointer = -1;
    _copyButtonUnderPointer = false;
    _hoverPointerLeavePosition = null;
    _hoverOverlayOnScreen = false;
    _hoverRowInnerText.clear();
    if (rebuilt && mounted) {
      setState(() {
        _hover = null;
        _hoverLoading = false;
      });
    }
  }

  /// 1:1: `ContentHoverController.isHoverVisible` — the state behind the
  /// `editorHoverVisible` context key ([_buildKeyContext] publishes it as
  /// `hoverVisible`). It is true exactly while [_buildHoverOverlay] renders a
  /// hover: a provider result, a hover participant row (inlay hint / unicode)
  /// or the `Loading...` part.
  bool get _hoverIsVisible =>
      _definitionPreview != null ||
      _hover != null ||
      _hoverLoading ||
      _inlayHoverVisible ||
      _hoverAnswerPosition != null;

  /// The rendered hover rows of the open content hover, in rendering order
  /// (`ContentHoverRendered._renderedParts`): the provider results
  /// (`MarkdownHover`) first, then the synchronous participants' rows (the
  /// unicode participant at ordinal 5, the inlay-hint participant after it).
  ///
  /// Upstream sorts every part by `ordinal` across participants; the port keeps
  /// this order stable because it is also the row order the overlay renders and
  /// the index space `focusHoverPartWithIndex` / `focusedHoverPartIndex` use.
  List<MonacoHoverPart> _hoverRenderParts({
    required MonacoHover? hover,
    required List<UnicodeHighlightHoverEntry> unicodeEntries,
    required List<MonacoHoverPart> inlayParts,
  }) => <MonacoHoverPart>[
    if (hover != null)
      ...(hover.parts.isNotEmpty
          ? hover.parts
          : <MonacoHoverPart>[
              MonacoHoverPart(
                contents: hover.contents,
                ordinal: 0,
                range: hover.range,
              ),
            ]),
    for (final UnicodeHighlightHoverEntry entry in unicodeEntries)
      MonacoHoverPart(
        contents: entry.text.replaceAll('`', ''),
        ordinal: entry.ordinal,
        range: entry.range,
      ),
    ...inlayParts,
  ];

  /// `MarkdownRenderedHoverParts.doesMarkdownHoverAtIndexSupportVerbosityAction`
  /// (`markdownHoverParticipant.ts`) for the rendered [index]
  /// (`ContentHoverRendered.doesHoverAtIndexSupportVerbosityAction`).
  ///
  /// Only the provider rows carry a `HoverSource`; the unicode and inlay-hint
  /// rows are appended participants without one, so they never support a
  /// verbosity action and [_hoverPartIndex] returns null for them.
  bool _hoverPartSupportsVerbosity(
    int index,
    MonacoHoverVerbosityAction action,
  ) {
    final HoverService? service = widget.hoverService;
    final MonacoHover? hover = _hover;
    if (service == null || hover == null) return false;
    final int? partIndex = _hoverPartIndex(index);
    if (partIndex == null) return false;
    return service.supportsVerbosityAction(hover, action, partIndex: partIndex);
  }

  /// Maps a rendered hover row [index] to an index in [MonacoHover.parts].
  ///
  /// The provider rows come first and one-to-one, so the mapping is the
  /// identity over `hover.parts.length`; every other row (unicode / inlay
  /// hint, appended by their participants) has no part and yields null.
  int? _hoverPartIndex(int index) {
    final MonacoHover? hover = _hover;
    if (hover == null || index < 0 || index >= hover.parts.length) return null;
    return index;
  }

  /// 1:1: `ContentHoverController.focusedHoverPartIndex`.
  int _focusedHoverPartIndex() => _hoverFocusedPartIndex;

  /// The text `ContentHoverRendered.getAccessibleHoverContentAtIndex` derives
  /// for rendered row [index] and `MarkdownRenderedHoverParts.getAccessibleContent`
  /// derives for a markdown row: `markdownHoverParticipant.ts` measures the
  /// rendered row element's `innerText`; the port paints the row with
  /// [parseMonacoMarkdown], so the text is read back from the spans that were
  /// laid out for it ([_hoverRowInnerText], falling back to re-rendering the
  /// part's markdown when the row has no measured text yet).
  String _hoverRowAccessibleContent(List<MonacoHoverPart> parts, int index) {
    if (index < 0 || index >= parts.length) return '';
    // `MarkdownRenderedHoverPart.hoverAccessibleContent` is
    // `hoverElement.innerText.trim()`; `getAccessibleContent` needs the raw
    // `innerText` (it collapses whitespace itself). Both read the text the row
    // widget below records for the spans it paints; a row that has not been
    // laid out yet (the first frame after the hover opened) falls back to
    // rendering this part's markdown with the same renderer.
    final String innerText =
        _hoverRowInnerText[index] ??
        _flattenInlineSpanText(
          parseMonacoMarkdown(
            parts[index].contents,
            baseStyle: const TextStyle(),
          ),
        );
    // Upstream `getAccessibleContent` for an `<img>` contributes the alt text
    // (`hoverAccessibleViews.ts` `getAccessibleContent` → `innerText` includes
    // the alt). The port renders images as separate `Image.network` rows, so
    // their alt text is not in [innerText]; append it here.
    final List<({String alt, String src})> images =
        _hoverImagesFor(parts[index].contents);
    final String imageAlts = images
        .map((({String alt, String src}) image) => image.alt)
        .where((String alt) => alt.isNotEmpty)
        .join(' ');
    final String content = innerText.isEmpty && imageAlts.isEmpty
        ? ''
        : innerText.isEmpty
            ? imageAlts
            : imageAlts.isEmpty
                ? innerText
                : '$innerText $imageAlts';
    return monacoHoverAccessibleContent(content);
  }

  /// `ContentHoverRendered.getAccessibleContent`: every rendered row's
  /// accessible text joined with a blank line.
  String _hoverAccessibleContent(List<MonacoHoverPart> parts) => <String>[
    for (int i = 0; i < parts.length; i++) _hoverRowAccessibleContent(parts, i),
  ].join('\n\n');

  /// `HoverAccessibilityHelpNLS.increaseVerbosity` /
  /// `decreaseVerbosity` (`hoverAccessibleViews.ts`): the "- The focused hover
  /// part verbosity level can be … with the … command." lines
  /// `provideContentAtIndex(index, true)` prepends when the focused row
  /// supports the action. The localized string embeds a `<keybinding:…>`
  /// placeholder; `labelForHoverVerbosityAction`'s label is shown when no
  /// keybinding exists (the verbosity actions have none, so both lines use the
  /// documented labels).
  String _hoverAccessibleHelpContent(List<MonacoHoverPart> parts) {
    final List<String> lines = <String>[];
    if (_hoverPartSupportsVerbosity(
      _hoverFocusedPartIndex,
      MonacoHoverVerbosityAction.increase,
    )) {
      lines.add(
        '- The focused hover part verbosity level can be increased with the '
        '${_hoverVerbosityLabel(MonacoHoverVerbosityAction.increase, 'Increase Hover Verbosity')} command.',
      );
    }
    if (_hoverPartSupportsVerbosity(
      _hoverFocusedPartIndex,
      MonacoHoverVerbosityAction.decrease,
    )) {
      lines.add(
        '- The focused hover part verbosity level can be decreased with the '
        '${_hoverVerbosityLabel(MonacoHoverVerbosityAction.decrease, 'Decrease Hover Verbosity')} command.',
      );
    }
    if (_hoverFocusedPartIndex == -1) {
      lines.add(_hoverAccessibleContent(parts));
    } else {
      lines.add(_hoverRowAccessibleContent(parts, _hoverFocusedPartIndex));
    }
    return lines.join('\n');
  }

  /// The accessible text of the open hover, i.e. what the (unported)
  /// accessible view / accessibility help of a hover would present.
  ///
  /// - `HoverAccessibleViewProvider.provideContent` →
  ///   `provideContentAtIndex(focusedHoverPartIndex, false)`: the accessible
  ///   widget content (`ContentHoverRendered.getAccessibleHoverContentAtIndex`
  ///   for the focused row, `getAccessibleContent` when nothing is focused).
  /// - `HoverAccessibilityHelpProvider.provideContent` →
  ///   `provideContentAtIndex(focusedHoverPartIndex, true)`: the same content
  ///   preceded by one line per verbosity action the focused row supports
  ///   (`_descriptionsOfVerbosityActionsForIndex`).
  ///
  /// Null while no hover is open (both providers are only reachable with
  /// `hoverFocused` / `hoverVisible` set).
  String? _hoverAccessibleViewContent({required bool includeVerbosityActions}) {
    if (!_hoverIsVisible) return null;
    final List<MonacoHoverPart> parts = _hoverCopyParts();
    if (!includeVerbosityActions) return _hoverAccessibleContent(parts);
    return _hoverAccessibleHelpContent(parts);
  }

  @override
  bool get suggestWidgetFrozenForTest => _suggestFrozen;

  @override
  String? hoverAccessibleViewContentForTest({
    bool includeVerbosityActions = false,
  }) => _hoverAccessibleViewContent(
    includeVerbosityActions: includeVerbosityActions,
  );

  @override
  String? hoverRowInnerTextForTest(int index) => _hoverRowInnerText[index];

  @override
  Map<String, bool> findContextKeysForTest() => _findContextKeys();

  @override
  Map<String, Object?> inlineSuggestionContextKeysForTest() {
    final ({bool startsWithIndentation, bool startsWithIndentationLessThanTabSize})
    info = _inlineIndentationInfo();
    return <String, Object?>{
      'inlineSuggestionVisible': _inlineCompletion != null,
      'cursorBeforeGhostText': _cursorBeforeGhostText,
      'inlineSuggestionHasIndentation': info.startsWithIndentation,
      'inlineSuggestionHasIndentationLessThanTabSize':
          info.startsWithIndentationLessThanTabSize,
      'editor.hasSelection': _hasNonEmptySelection,
      'editorHoverFocused': _hoverIsVisible && _hoverFocusedPartIndex >= 0,
      'accessibilityModeEnabled': _accessibilityModeEnabled,
    };
  }

  @override
  Map<String, Object?> suggestContextKeysForTest() => _suggestContextKeys();

  @override
  void focusSuggestDetailsForTest({required bool focused}) {
    if (focused) {
      if (_suggestDetailsVisible && _focusedSuggestItem != null) {
        _suggestDetailsFocus.requestFocus();
      }
      return;
    }
    // `SuggestWidget.toggleDetailsFocus` returns to the list item; here the
    // editor's own focus node is the equivalent "left the details pane".
    _suggestDetailsFocus.unfocus();
    _focus.requestFocus();
  }

  /// `HoverAccessibleViewProvider._getActionFor`'s run body: the accessible
  /// view's action is enabled only while the focused row supports the
  /// direction (`doesHoverAtIndexSupportVerbosityAction`), and it then runs
  /// the plain verbosity action with `{ index: focusedHoverPartIndex,
  /// focus: false }`.
  bool _handleHoverVerbosityFromAccessibleView(
    MonacoHoverVerbosityAction action,
  ) {
    if (!_hoverIsVisible) return true;
    final int index = _focusedHoverPartIndex();
    if (!_hoverPartSupportsVerbosity(index, action)) return true;
    return _handleHoverVerbosityCommand(action, <String, Object?>{
      'index': index,
      'focus': false,
    });
  }

  /// `IncreaseHoverVerbosityLevel` / `DecreaseHoverVerbosityLevel`
  /// (`contrib/hover/browser/hoverActions.ts`).
  ///
  /// The action argument is `{ index: number; focus: boolean }`; a missing
  /// `index` targets [ContentHoverController.focusedHoverPartIndex] (the focused
  /// hover row, -1 when none is focused). With a negative index upstream
  /// updates the whole range of markdown parts (`ContentHoverRendered.
  /// _findRangeOfMarkdownHoverParts`), i.e. every provider row — exactly
  /// `0..hover.parts.length-1` in the port's index space. The `focus` argument
  /// is accepted and ignored: the port's hover rows do not take keyboard
  /// focus.
  ///
  /// The precondition is `EditorContextKeys.hoverVisible`: while the hover is
  /// hidden the action does nothing. The command itself stays registered and
  /// reports true (the port's `executeCommand` result only says whether a
  /// handler ran, see `_registerViewCommand`).
  bool _handleHoverVerbosityCommand(
    MonacoHoverVerbosityAction action,
    Object? argument,
  ) {
    if (!_hoverIsVisible) return true;
    final HoverService? service = widget.hoverService;
    final MonacoHover? hover = _hover;
    if (service == null || hover == null) return true;
    int index;
    if (argument is Map && argument['index'] is int) {
      index = argument['index'] as int;
    } else {
      index = _focusedHoverPartIndex();
    }
    final List<int> targets;
    if (index >= 0) {
      // A rendered row that maps to no provider part (the appended unicode /
      // inlay-hint rows) supports no verbosity action and is left alone.
      final int? partIndex = _hoverPartIndex(index);
      if (partIndex == null) return true;
      targets = <int>[partIndex];
    } else {
      targets = <int>[for (int i = 0; i < hover.parts.length; i++) i];
    }
    unawaited(_applyHoverVerbosityLevel(hover, targets, action));
    return true;
  }

  /// `ContentHoverRendered.updateHoverVerbosityLevel` +
  /// `MarkdownRenderedHoverParts.updateMarkdownHoverPartVerbosityLevel` +
  /// `_updateRenderedHoverPart`: each targeted part is re-queried through the
  /// provider and the hover is re-merged, keeping every other part.
  Future<void> _applyHoverVerbosityLevel(
    MonacoHover hover,
    List<int> targets,
    MonacoHoverVerbosityAction action,
  ) async {
    final HoverService? service = widget.hoverService;
    final Position? position = _hoverPosition;
    if (service == null || position == null) return;
    MonacoHover current = hover;
    for (final int partIndex in targets) {
      final MonacoHover? next = await service.updateHoverVerbosityLevel(
        controller: _controller,
        position: position,
        hover: current,
        action: action,
        partIndex: partIndex,
      );
      // `updateMarkdownHoverPartVerbosityLevel` returns undefined for a part
      // that cannot change and for a failed/superseded fetch; the rendered
      // hover then keeps the previous part (`if (!renderedPart) continue`).
      if (next == null || !mounted) continue;
      current = next;
      // The hover may have been hidden or re-anchored while the provider ran.
      if (_hoverPosition != position) return;
      // `_updateRenderedHoverPart`: replace the row in place.
      setState(() => _hover = next);
    }
  }

  /// `ShowDefinitionPreviewHoverAction`
  /// (`contrib/hover/browser/hoverActions.ts`).
  ///
  /// Upstream first asks `GotoDefinitionAtPositionEditorContribution.
  /// startFindDefinitionFromCursor(position)` to start the definition lookup
  /// and, once it resolved, shows the content hover at the caret with
  /// `HoverStartMode.Immediate`, `HoverStartSource.Keyboard` and `focus: true`:
  ///
  /// ```ts
  /// const promise = goto.startFindDefinitionFromCursor(position);
  /// promise.then(() => {
  ///   controller.showContentHover(range, HoverStartMode.Immediate,
  ///                              HoverStartSource.Keyboard, true);
  /// });
  /// ```
  ///
  /// So it is *not* a plain `showHover`: the definition lookup runs first and
  /// its result is what makes the "Go to definition" preview part show (the
  /// port's counterpart of `GotoDefinitionAtPositionEditorContribution`'s
  /// `_lastHover`). Without a definition service there is no lookup and, as
  /// upstream (`if (!goto) return;`), nothing is shown.
  Future<void> _showDefinitionPreviewHover() async {
    final DefinitionService? service = widget.definitionService;
    if (service == null) return;
    _suggestRequest++;
    _hideSuggest();
    _hideSignatureHelp();
    final int request = ++_locationRequest;
    final Position position = _controller.primarySelection.getPosition();
    final Range range = Range(
      position.lineNumber,
      position.column,
      position.lineNumber,
      position.column,
    );
    final List<MonacoLocation> locations = await service.findDefinitions(
      controller: _controller,
      position: position,
    );
    if (!mounted || request != _locationRequest) return;
    // `startFindDefinitionFromCursor` resolves its promise either way; the
    // hover then opens at the caret. The lookup result anchors the definition
    // preview row (no locations -> no row, the content hover still opens).
    _hoverTimer?.cancel();
    _hoverHideTimer?.cancel();
    _hoverPointerOver = false;
    setState(() {
      _definitionPreview = (
        position: position,
        range: range,
        locations: locations,
        selectedIndex: 0,
      );
      _hoverPosition = position;
      // `showContentHover(range, ...)` with the caret's collapsed range.
      _hoverAnchorRange = range;
      _hover = null;
      _hoverLoading = false;
      _hoverAnswerPosition = position;
    });
    await _requestHover(position, range);
  }

  /// The definition preview hover's rows
  /// (`GotoDefinitionAtPositionEditorContribution`'s `_lastHover`
  /// `MarkdownHover`): one "Go to definition" entry per location, the selected
  /// one first.
  List<Widget> _buildDefinitionPreviewRows(TextStyle textStyle) {
    final preview = _definitionPreview;
    if (preview == null) return const <Widget>[];
    return <Widget>[
      for (int i = 0; i < preview.locations.length; i++)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
          child: Text(
            '转到定义',
            key: ValueKey<String>('monaco-hover-definition-preview-$i'),
            style: textStyle,
          ),
        ),
    ];
  }

  void _onScrollForHover() {
    if (_hover != null) _hideHover();
    // Upstream `ContextMenuController` hides the context view on
    // `onMouseWheel` (unless the wheel event originates inside the menu).
    if (_contextMenuPosition != null) _closeContextMenu();
  }

  /// Upstream `_resolveCodeLensesInViewportSoon` on `onDidScrollChange`.
  void _onScrollForCodeLens() {
    if (!mounted || widget.codeLensService == null || !_options.codeLens) {
      return;
    }
    if (_codeLenses.isEmpty) return;
    if (_codeLenses.every((MonacoCodeLens lens) => lens.command != null)) {
      return;
    }
    _lensResolveTimer?.cancel();
    _lensResolveTimer = Timer(const Duration(milliseconds: 100), () {
      _resolveVisibleCodeLenses();
    });
  }

  /// `CursorUndoRedoController` records/restores the viewport scroll offset
  /// with each cursor history entry; the view owns the scroll state.
  void _attachCursorHistoryScroll() {
    _controller.attachCursorHistoryScroll(
      readTop: () => _scroll.scrollTop,
      readLeft: () => _scroll.scrollLeft,
      restore: (double scrollTop, double scrollLeft) =>
          _scroll.setScrollPosition(top: scrollTop, left: scrollLeft),
    );
  }

  /// Runs the hover operation for [position] / [anchor] (the latter is the
  /// `HoverRangeAnchor` range the participants filter on; null only for the
  /// non-range (foreign-element) anchor, which no content participant answers
  /// for).
  Future<void> _requestHover(Position position, [Range? anchor]) async {
    final Range? range = anchor ?? _hoverAnchorRange;
    final HoverService? service = widget.hoverService;
    // No provider: only the synchronous participants (`computeSync`), which
    // is the upstream behaviour — `ContentHoverComputer.computeSync` runs every
    // participant and the hover opens with their parts alone.
    if (service == null) {
      if (!mounted || _hoverPosition != position) return;
      ++_hoverRequest;
      setState(() {
        _hover = null;
        _hoverLoading = false;
        _hoverAnswerPosition = position;
        _hoverAnchorRange = range;
      });
      return;
    }
    final int request = ++_hoverRequest;
    _hoverLoadingTimer?.cancel();
    // The anchor is live from the start of the operation: the synchronous
    // participants render against `_hoverAnswerPosition`/`_hoverAnchorRange`
    // once it answers, so a superseded anchor must not linger.
    _hoverAnchorRange = range;
    // 1:1: `HoverOperation` (`hoverOperation.ts`): when the async computation
    // is still running at 3 × `editor.hover.delay`, a "Loading..." hover part
    // is added (`MarkdownHoverParticipant.createLoadingMessage`).
    _hoverLoadingTimer = Timer(
      Duration(milliseconds: 3 * _hoverOptions.delay),
      () {
        if (!mounted || request != _hoverRequest || _hover != null) return;
        setState(() => _hoverLoading = true);
      },
    );
    final MonacoHover? result = await service.provideHover(
      controller: _controller,
      position: position,
    );
    _hoverLoadingTimer?.cancel();
    if (!mounted || request != _hoverRequest || _hoverPosition != position) {
      return;
    }
    setState(() {
      _hover = result;
      _hoverLoading = false;
      // The hover operation answered for this anchor: the inlay-hint hover
      // part (`InlayHintsHover`, a hover participant upstream) joins now.
      _hoverAnswerPosition = position;
      _hoverAnchorRange = range;
    });
  }

  Widget _buildHoverOverlay() {
    final Position? position = _hoverPosition;
    if (position == null) return const SizedBox.shrink();
    // `GotoDefinitionAtPositionEditorContribution._lastHover`: while the
    // definition preview hover is open (an `HoverParticipant` upstream) it is
    // the hover's only content.
    final bool definitionPreview = _definitionPreview != null;
    // The loading message is a hover part on the anchor range (`MarkdownHover`
    // with the anchor range) until a provider result arrives.
    final Range anchorRange = _hoverAnchorRangeFor(position);
    final MonacoHover? hover = definitionPreview
        ? null
        : _hover ??
              (_hoverLoading
                  ? MonacoHover(contents: 'Loading...', range: anchorRange)
                  : null);
    // Applied verbosity updates change `_hover`; a definition preview owns the
    // hover and has no provider part to re-query.
    final HoverService? hoverService = widget.hoverService;
    // A `Loading...` part is a `MarkdownHover` without a `HoverSource`
    // (`createLoadingMessage`), so it renders without verbosity actions.
    final MonacoHover? hoverWithSource = definitionPreview ? null : _hover;
    // The inlay-hint hover part is a hover participant upstream
    // (`InlayHintsHover`), so it only joins once the hover operation for this
    // anchor answered (the delay is the `editor.hover.delay` gate).
    final List<MonacoHoverPart> inlayParts =
        !definitionPreview && _hoverAnswerPosition == position
        ? _inlayHoverParts()
        : const <MonacoHoverPart>[];
    // The unicode hover participant (`UnicodeHighlighterHoverParticipant`,
    // `hoverOrdinal: 5`) is synchronous, but like the inlay-hint participant
    // it only joins once the hover operation for this anchor answered (the
    // `editor.hover.delay` gate); it needs no provider at all.
    final List<UnicodeHighlightHoverEntry> unicodeEntries =
        !definitionPreview && _hoverAnswerPosition == position
        ? _unicodeHoverEntriesAt(anchorRange)
        : const <UnicodeHighlightHoverEntry>[];
    if (hover == null && inlayParts.isEmpty && unicodeEntries.isEmpty) {
      if (definitionPreview) {
        // fall through: the definition preview rows render below
      } else {
        return const SizedBox.shrink();
      }
    }
    final MonacoHoverOptions hoverOptions = _hoverOptions;
    // Upstream renders one `.hover-row` per provider result (`MarkdownHover`);
    // a hover built directly by a host carries no parts and renders its text.
    final List<MonacoHoverPart> parts = _hoverRenderParts(
      hover: hover,
      unicodeEntries: unicodeEntries,
      inlayParts: inlayParts,
    );
    // `_renderHoverPart` per row: `hoverSource.supportsVerbosityAction(...)`
    // needs a `HoverSource`, which only a `HoverService` result carries, and
    // the rendered index must map into the provider parts (appended unicode /
    // inlay-hint rows have none).
    final List<bool> canIncreaseByIndex = <bool>[
      for (int i = 0; i < parts.length; i++)
        hoverWithSource != null &&
            hoverService != null &&
            _hoverPartSupportsVerbosity(i, MonacoHoverVerbosityAction.increase),
    ];
    final List<bool> canDecreaseByIndex = <bool>[
      for (int i = 0; i < parts.length; i++)
        hoverWithSource != null &&
            hoverService != null &&
            _hoverPartSupportsVerbosity(i, MonacoHoverVerbosityAction.decrease),
    ];
    // The actions column exists when at least one row supports a direction
    // (`_renderHoverPart` prepends it only then); its 22px width + 4px gap is
    // what the overlay's pointer-down hit test uses to keep the hover open.
    final int verbosityRowCount = <int>[
      for (int i = 0; i < parts.length; i++)
        if (canIncreaseByIndex[i] || canDecreaseByIndex[i]) i,
    ].length;
    final ({double left, int count})? verbosityHitTest = verbosityRowCount == 0
        ? null
        : (left: 22.0 + 4, count: verbosityRowCount);
    final int viewLine = _viewModel.modelToViewLine(
      position.lineNumber,
      position.column,
    );
    // Widget left touches both the primary anchor and the left-most hover-part
    // start column on the anchor line (`computeHoverPositions`).
    final int secondaryColumn = monacoHoverSecondaryColumn(
      anchor: position,
      parts: parts,
    );
    final double left =
        (secondaryColumn - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double lineHeight = layout.lineHeightFor(viewLine);
    final int lines = parts.fold<int>(
      0,
      (int total, MonacoHoverPart part) =>
          total + part.contents.split('\n').length,
    );
    // `.hover-contents { padding: 4px 8px }` with `line-height: 1.5` at the
    // hover's 12px font size gives ~18px per text line.
    final double estimatedHeight = 8 + lines * 18.0;
    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    // `--vscode-hover-maxWidth` defaults to 500px (`hoverWidget.css`).
    final double maxWidth = 500;
    final double availableAbove = math.max(0, rowTop - _hoverTopHeight);
    final double availableBelow = math.max(
      0,
      viewportHeight - rowTop - lineHeight - _hoverBottomHeight,
    );
    final bool placeAbove = monacoHoverPlacesAbove(
      preferAbove: hoverOptions.above,
      widgetHeight: estimatedHeight,
      availableAbove: availableAbove,
      availableBelow: availableBelow,
    );
    final double resolvedTop = placeAbove
        ? rowTop - estimatedHeight - 2
        : rowTop + lineHeight + 2;
    final double maxLeft = math.max(0, viewportWidth - maxWidth - 8);
    final double resolvedLeft = left.clamp(0, maxLeft);
    final double clampedTop = resolvedTop.clamp(
      0,
      math.max(0, viewportHeight - math.min(estimatedHeight, viewportHeight)),
    );
    // Remember what the overlay last painted: the pointer rules below (the row
    // hover that reveals the copy button, and `editor.hover.sticky`) only make
    // sense while the widget is on screen.
    _hoverOverlayOnScreen = true;
    final Color hoverFg = _hoverForeground;
    // `.monaco-hover code` and `.monaco-hover a` from `hover.css`:
    // `--vscode-textCodeBlock-background` / `--vscode-textLink-foreground`.
    final Color? codeBackground = _theme.colorOrNull(
      'textCodeBlock.background',
    );
    final Color? linkColor = _theme.colorOrNull('textLink.foreground');
    final TextStyle textStyle = TextStyle(
      color: hoverFg,
      fontSize: 12,
      // `.monaco-hover { line-height: 1.5em }`.
      height: 1.5,
    );
    // `hoverAccessibleViews.ts`: while a hover is open its content is exposed
    // to assistive technology through the accessible view providers
    // (`HoverAccessibleViewProvider.provideContent` → `provideContentAtIndex(
    // focusedIndex, false)`). The port renders the hover as ordinary widgets,
    // so the equivalent is a `Semantics` node carrying the accessible text.
    final String? accessibleContent = _hoverAccessibleViewContent(
      includeVerbosityActions: false,
    );
    return Positioned(
      left: resolvedLeft,
      top: clampedTop,
      child: MouseRegion(
        onEnter: (_) {
          _hoverPointerOver = true;
          // `editor.hover.sticky: false` means the hover is not kept open
          // while the pointer rests over it (`ContentHoverController.
          // _onEditorMouseMove` would hide it).
          if (!hoverOptions.sticky) {
            _hideHover();
            return;
          }
          _hoverHideTimer?.cancel();
        },
        onExit: (_) {
          _hoverPointerOver = false;
          _scheduleHoverHide();
        },
        child: Semantics(
          // `HoverAccessibleViewProvider.provideContent` — the hover's
          // accessible text for assistive technology.
          container: true,
          label: accessibleContent,
          child: Listener(
          onPointerDown: (PointerDownEvent event) {
            // The hover's own verbosity buttons must not dismiss the hover they
            // belong to: `ClickAction` on `div.verbosity-actions` runs the
            // command against the still-open hover
            // (`markdownHoverParticipant.ts`).
            if (_isHoverVerbosityHit(event.localPosition, verbosityHitTest)) {
              return;
            }
            // The row copy buttons (`HoverCopyButton`) are `ClickAction`s too
            // (`hoverWidget.ts` `ClickAction` stops the event). The press is
            // attributed by hit test: the pointer may not have reported the
            // button's `MouseRegion` yet when the press arrives in one frame.
            if (_copyButtonUnderPointer ||
                _isHoverCopyButtonHit(event.position)) {
              return;
            }
            _hideHover();
          },
          child: Container(
            key: const ValueKey<String>('monaco-hover'),
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _hoverBackground,
              border: Border.all(color: _hoverBorder),
              // `--vscode-cornerRadius-large` (8px, baseSizes.ts).
              borderRadius: BorderRadius.circular(8),
              // `box-shadow: var(--vscode-shadow-lg)` = 0 0 12px rgba(0,0,0,.14).
              boxShadow: const <BoxShadow>[
                BoxShadow(color: Color(0x24000000), blurRadius: 12),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (definitionPreview)
                  ..._buildDefinitionPreviewRows(textStyle),
                // `_renderHoverPart` renders the row's
                // `div.verbosity-actions` before the markdown, so the actions
                // column is a sibling of the row text rather than part of it.
                if (verbosityRowCount > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SizedBox(
                        width: 22,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            for (int i = 0; i < verbosityRowCount; i++)
                              Padding(
                                padding: EdgeInsets.only(
                                  top: (definitionPreview || i > 0) ? 8 : 0,
                                ),
                                child: _buildHoverVerbosityRowActions(
                                  index: i,
                                  canIncrease: canIncreaseByIndex[i],
                                  canDecrease: canDecreaseByIndex[i],
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            for (int i = 0; i < parts.length; i++)
                              GestureDetector(
                                // `_createListenersForPart`: hover row `i`
                                // becomes the `_focusedHoverPartIndex` when it
                                // takes focus; the verbosity actions default
                                // their target to it.
                                onTapDown: (_) => _hoverFocusedPartIndex = i,
                                behavior: HitTestBehavior.opaque,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    _buildHoverPartRow(
                                      index: i,
                                      parts: parts,
                                      textStyle: textStyle,
                                      codeBackground: codeBackground,
                                      linkColor: linkColor,
                                      topPadding: (definitionPreview || i > 0)
                                          ? 8
                                          : 0,
                                      withCopyButton: true,
                                      sidePadding: _hoverCopyButtonRowPadding,
                                    ),
                                    ..._hoverImageRowsFor(parts[i].contents, textStyle),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  )
                else
                  for (int i = 0; i < parts.length; i++)
                    GestureDetector(
                      // `_createListenersForPart`: see above.
                      onTapDown: (_) => _hoverFocusedPartIndex = i,
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _buildHoverPartRow(
                            index: i,
                            parts: parts,
                            textStyle: textStyle,
                            codeBackground: codeBackground,
                            linkColor: linkColor,
                            topPadding: (definitionPreview || i > 0) ? 8 : 0,
                            withCopyButton: true,
                            sidePadding: _hoverCopyButtonRowPadding,
                          ),
                          ..._hoverImageRowsFor(parts[i].contents, textStyle),
                        ],
                      ),
                    ),
                // `appendLink(uri, 'Adjust settings', …)` of the unicode
                // participant: the span renderer has no link activation, so the
                // link is one row of tappable spans, one per participant row.
                if (unicodeEntries.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: parts.isNotEmpty ? 8 : 0),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: <Widget>[
                        for (final UnicodeHighlightHoverEntry entry
                            in unicodeEntries)
                          _buildUnicodeHoverAdjustSettings(entry, textStyle),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  /// Whether the press at [globalPosition] is on a row's copy button.
  ///
  /// The buttons are `Positioned(top: 4, right: 4)` inside their row
  /// (`hover.css` `.hover-copy-button`). The press is attributed by hit test so
  /// a click whose `MouseRegion` enter event has not been delivered yet still
  /// runs the copy instead of dismissing the hover.
  bool _isHoverCopyButtonHit(Offset globalPosition) {
    bool hit = false;
    void visit(Element element) {
      if (hit) return;
      final Widget widget = element.widget;
      final RenderObject? renderObject = element.renderObject;
      if (widget is GestureDetector &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'monaco-hover-copy-',
          ) &&
          renderObject is RenderBox &&
          renderObject.hasSize) {
        if ((renderObject.localToGlobal(Offset.zero) & renderObject.size)
            .contains(globalPosition)) {
          hit = true;
          return;
        }
      }
      element.visitChildren(visit);
    }

    visit(context as Element);
    return hit;
  }

  /// Whether [localPosition] (relative to the `monaco-hover` container, which
  /// has a 8px horizontal / 4px vertical padding) is on a verbosity button.
  ///
  /// The buttons are rendered before the row text, so the overlay records the
  /// horizontal span its actions columns occupied (left to right) together
  /// with how many rows rendered them.
  bool _isHoverVerbosityHit(
    Offset localPosition,
    ({double left, int count})? hitTest,
  ) {
    if (hitTest == null || hitTest.count <= 0) return false;
    return localPosition.dx - 8 < hitTest.left;
  }

  /// One `.hover-row` of the hover (`MarkdownHoverParticipant._renderHoverPart`):
  /// the row's markdown. The verbosity buttons that upstream prepends to the
  /// row (`div.verbosity-actions`) are rendered by
  /// `![alt](src)` image markdown (`marked`'s image rule; upstream renders it
  /// as an `<img>` in the hover DOM). The port's span renderer cannot paint
  /// pixels inline, so images are extracted here and rendered as their own
  /// rows below the text — the alt text is the accessible label, like
  /// upstream's `getAccessibleContent` for an image.
  static final RegExp _hoverImageMarkdown = RegExp(
    r'!\[([^\]\r\n]*)\]\(((?:[^()\s<>]|\([^()\s<>]*\))+)\)',
  );

  /// The images of one hover part's markdown, in order of appearance.
  List<({String alt, String src})> _hoverImagesFor(String contents) {
    final List<({String alt, String src})> images = <({String alt, String src})>[];
    for (final RegExpMatch match in _hoverImageMarkdown.allMatches(contents)) {
      images.add((
        alt: match.group(1)!,
        src: match.group(2)!,
      ));
    }
    return images;
  }

  /// [_buildHoverVerbosityRowActions] in the overlay's actions column.
  Widget _buildHoverPartRow({
    required int index,
    required List<MonacoHoverPart> parts,
    required TextStyle textStyle,
    required Color? codeBackground,
    required Color? linkColor,
    required double topPadding,
    bool withCopyButton = false,
    double sidePadding = 0,
  }) {
    final InlineSpan span = parseMonacoMarkdown(
      parts[index].contents,
      baseStyle: textStyle,
      codeBackground: codeBackground,
      linkColor: linkColor,
    );
    final Widget text = Text.rich(span);
    // `hover.css`: `.hover-row.hover-row-with-copy { position: relative;
    // padding-right: 20px; }` and `.hover-copy-button { position: absolute;
    // top: 4px; right: 4px; opacity: 0 }`, revealed by
    // `.hover-row-with-copy:hover` / `:focus-within`.
    Widget row = Padding(
      padding: EdgeInsets.only(top: topPadding, right: sidePadding),
      child: withCopyButton
          ? _HoverRowStack(
              key: ValueKey<String>('monaco-hover-row-$index'),
              onInnerText: (int row, String innerText) {
                if (_hoverRowInnerText[row] == innerText) return;
                _hoverRowInnerText[row] = innerText;
              },
              children: <Widget>[
                _HoverRowInnerText(
                  index: index,
                  innerText: _flattenInlineSpanText(span),
                  child: text,
                ),
                _HoverRowPositioned(
                  top: 4,
                  right: 4,
                  child: _buildHoverCopyButton(index),
                ),
              ],
            )
          : text,
    );
    if (withCopyButton) {
      // `hover.css`: `.hover-row-with-copy:hover .hover-copy-button {
      // opacity: 1 }` — the copy button follows the pointer over its row.
      // `MouseRegion.onHover` (not `onEnter`) keeps the reveal from running a
      // `setState` during the pointer-event frame; the row's global rect is
      // resolved lazily from the state's own geometry.
      row = MouseRegion(
        onHover: (PointerHoverEvent event) =>
            _updateHoverRowUnderPointer(index, event.position),
        child: row,
      );
    }
    return row;
  }

  /// Marks rendered hover row [index] as the row under the pointer when
  /// [globalPosition] lies on it (`.hover-row-with-copy:hover` upstream), and
  /// focuses it like `contentHoverRendered.ts` `_createListenersForPart` does
  /// on the row's `FOCUS_IN`.
  void _updateHoverRowUnderPointer(int index, Offset globalPosition) {
    if (!_hoverOverlayOnScreen) return;
    final RenderBox? editorBox = context.findRenderObject() as RenderBox?;
    if (editorBox == null) return;
    final Rect? rowRect = _hoverRowRect(index);
    if (rowRect == null ||
        !rowRect.contains(editorBox.globalToLocal(globalPosition))) {
      return;
    }
    if (_hoverRowUnderPointer == index) return;
    // Resting the pointer on a row is resting it on the `.monaco-hover`
    // container (`editor.hover.sticky`), and it must not dismiss the hover.
    // The container's own `MouseRegion` may not have seen the pointer yet, so
    // the sticky flag and the pending hide are resolved here: exactly the
    // `onEnter` / `onExit` rules of the container (`editor.hover.sticky: false`
    // hides the hover instead).
    _hoverHideTimer?.cancel();
    if (!_hoverOptions.sticky) {
      _hoverPointerOver = false;
      _hideHover();
      return;
    }
    // The pointer is over the widget, not over the editor's text any more
    // (`ContentHoverController._onEditorMouseMove` sees the hover's own mouse
    // leave there); the hover must stay where it is.
    _hoverPosition ??= _hoverPointerLeavePosition;
    // `contentHoverRendered.ts` `_createListenersForPart` focuses the row on
    // `FOCUS_IN`; the verbosity actions default to the focused row.
    _hoverPointerOver = true;
    _hoverFocusedPartIndex = index;
    // `.hover-row-with-copy:hover` is the copy button's own `MouseRegion`: the
    // rows are never rebuilt from the pointer path, so the hover widget cannot
    // be removed there.
    _hoverRowUnderPointer = index;
  }

  /// The editor-relative rect of rendered hover row [index], or null when that
  /// row is not on screen.
  Rect? _hoverRowRect(int index) {
    final RenderBox? editorBox = context.findRenderObject() as RenderBox?;
    if (editorBox == null || !editorBox.hasSize) return null;
    Rect? rect;
    void visit(Element element) {
      if (rect != null) return;
      final Widget widget = element.widget;
      final RenderObject? renderObject = element.renderObject;
      if (widget is _HoverRowStack &&
          (widget.key) == ValueKey<String>('monaco-hover-row-$index') &&
          renderObject is RenderBox &&
          renderObject.hasSize) {
        rect =
            renderObject.localToGlobal(Offset.zero, ancestor: editorBox) &
            renderObject.size;
        return;
      }
      element.visitChildren(visit);
    }

    visit(context as Element);
    return rect;
  }

  /// 1:1: `HoverCopyButton` (`contrib/hover/browser/hoverCopyButton.ts`): a
  /// `SimpleButton` with `Codicon.copy` and the `Copy` label that writes the
  /// row's copy content to the clipboard and announces it with `aria.status`.
  ///
  /// `contentHoverRendered.ts` `_createListenersForPart` installs it on every
  /// rendered hover part whose participant does not set `hideCopyButton` and
  /// whose part is not a `ColorHover`; the port has neither, so every rendered
  /// row gets one.
  Widget _buildHoverCopyButton(int index) {
    final Widget icon = CodiconIcon.byName(
      monacoHoverCopyIcon,
      size: 16,
      color: _hoverForeground,
    );
    // `hover.css` only reveals the button on row hover / row focus
    // (`.hover-row-with-copy:hover .hover-copy-button`), so the port shows it
    // while the pointer is over the row (`_hoverRowUnderPointer`) or over the
    // button itself (`_hoverCopyButtonUnderPointer`).
    // `hover.css` `.hover-row-with-copy:hover .hover-copy-button`: revealed by
    // the positive hover test that records the row under the pointer.
    final bool revealed = _hoverRowUnderPointer == index;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _copyButtonUnderPointer = true),
      onExit: (_) {
        if (!_copyButtonUnderPointer) return;
        setState(() => _copyButtonUnderPointer = false);
      },
      child: GestureDetector(
        key: ValueKey<String>('monaco-hover-copy-$index'),
        // Hovering the button must not move the hover's focused row, which the
        // verbosity actions target (`_createListenersForPart` only sets it on
        // row focus).
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: () => _copyHoverPart(index),
        child: Semantics(
          // `SimpleButton`: `role='button'` with the `Copy` label as its
          // `aria-label` (`hoverCopyButton.ts`).
          button: true,
          label: monacoHoverCopyLabel,
          onTap: () => _copyHoverPart(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              color: _hoverCopyButtonBackground,
            ),
            child: Opacity(opacity: revealed ? 1 : 0, child: icon),
          ),
        ),
      ),
    );
  }

  /// `HoverCopyButton._copyContent`: `const content = this._getContent(); if
  /// (content) { await clipboardService.writeText(content); status(...); }`.
  ///
  /// The click handler is installed per rendered part
  /// (`contentHoverRendered.ts` `_createListenersForPart`) and captures that
  /// row, so the content is "this row's copy content", i.e.
  /// `copyContent ?? getAccessibleContent(row)`.
  void _copyHoverPart(int index) {
    final List<MonacoHoverPart> parts = _hoverCopyParts();
    final String? content = monacoHoverCopyContent(
      parts,
      index,
      index >= 0 && index < parts.length
          ? _hoverRowAccessibleContent(parts, index)
          : null,
    );
    if (!monacoHoverCopiesContent(content)) return;
    unawaited(Clipboard.setData(ClipboardData(text: content!)));
    _announce(monacoHoverCopiedAnnouncement);
  }

  /// The rendered rows the hover shows, for the copy / accessible-view paths.
  ///
  /// Same construction as [_buildHoverOverlay] (provider parts, the unicode
  /// participant's rows, the inlay-hint participant's rows), limited to the
  /// current anchor so an index always names an on-screen row.
  List<MonacoHoverPart> _hoverCopyParts() {
    final Position? position = _hoverPosition;
    if (position == null) return const <MonacoHoverPart>[];
    final bool definitionPreview = _definitionPreview != null;
    final MonacoHover? hover = definitionPreview
        ? null
        : _hover ??
              (_hoverLoading
                  ? MonacoHover(
                      contents: 'Loading...',
                      range: _hoverAnchorRangeFor(position),
                    )
                  : null);
    return _hoverRenderParts(
      hover: hover,
      unicodeEntries: !definitionPreview && _hoverAnswerPosition == position
          ? _unicodeHoverEntriesAt(_hoverAnchorRangeFor(position))
          : const <UnicodeHighlightHoverEntry>[],
      inlayParts: !definitionPreview && _hoverAnswerPosition == position
          ? _inlayHoverParts()
          : const <MonacoHoverPart>[],
    );
  }

  Widget _buildHoverVerbosityRowActions({
    required int index,
    required bool canIncrease,
    required bool canDecrease,
  }) {
    final Color? linkColor = _theme.colorOrNull('textLink.foreground');
    final Color foreground = _hoverForeground;
    return Row(
      key: ValueKey<String>('monaco-hover-verbosity-actions-$index'),
      mainAxisSize: MainAxisSize.min,
      // Upstream has one vertical column per row; the 22px actions column
      // (`.verbosity-actions`) shows both buttons on one line.
      children: <Widget>[
        _buildHoverVerbosityAction(
          index: index,
          action: MonacoHoverVerbosityAction.increase,
          enabled: canIncrease,
          icon: 'add-small',
          label: _hoverVerbosityLabel(
            MonacoHoverVerbosityAction.increase,
            'Increase Hover Verbosity',
          ),
          linkColor: linkColor,
          foreground: foreground,
        ),
        _buildHoverVerbosityAction(
          index: index,
          action: MonacoHoverVerbosityAction.decrease,
          enabled: canDecrease,
          icon: 'remove-small',
          label: _hoverVerbosityLabel(
            MonacoHoverVerbosityAction.decrease,
            'Decrease Hover Verbosity',
          ),
          linkColor: linkColor,
          foreground: foreground,
        ),
      ],
    );
  }

  Widget _buildHoverVerbosityAction({
    required int index,
    required MonacoHoverVerbosityAction action,
    required bool enabled,
    required String icon,
    required String label,
    required Color? linkColor,
    required Color foreground,
  }) {
    final String suffix = action == MonacoHoverVerbosityAction.increase
        ? 'increase'
        : 'decrease';
    final Widget glyph = CodiconIcon.byName(
      icon,
      size: 11,
      color: enabled
          ? (linkColor ?? foreground)
          : foreground.withValues(alpha: 0.6),
    );
    final Key key = ValueKey<String>('monaco-hover-verbosity-$suffix-$index');
    if (!enabled) {
      // `.disabled { opacity: 0.6 }` and no click handler: upstream returns
      // before it installs the `ClickAction`. The button keeps the 22px
      // actions column width.
      return KeyedSubtree(
        key: key,
        child: Opacity(
          opacity: 0.6,
          child: SizedBox(width: 11, height: 16, child: Center(child: glyph)),
        ),
      );
    }
    // `setupManagedHover(hoverDelegate, actionElement, label)`: the managed
    // hover needs an `Overlay` ancestor, which an editor hosted without a
    // `Navigator`/`MaterialApp` does not provide. The semantic label is always
    // exposed; the floating tooltip is added when one is available.
    final Widget semantics = Semantics(
      label: label,
      child: SizedBox(width: 11, height: 16, child: Center(child: glyph)),
    );
    return SizedBox(
      width: 11,
      height: 16,
      child: Builder(
        builder: (BuildContext context) {
          final Widget labelled =
              Overlay.maybeOf(context, rootOverlay: true) == null
              ? semantics
              : Tooltip(message: label, child: semantics);
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTap: () {
                // `executeCommand(..., { focus: true })`.
                _controller.executeCommand(
                  action == MonacoHoverVerbosityAction.increase
                      ? MonacoViewCommands.increaseHoverVerbosity
                      : MonacoViewCommands.decreaseHoverVerbosity,
                  <String, Object?>{'index': index, 'focus': true},
                );
              },
              child: labelled,
            ),
          );
        },
      ),
    );
  }

  /// `labelForHoverVerbosityAction` (`markdownHoverParticipant.ts`):
  /// `keybindingService.appendKeybinding(label, actionId)` — the plain label
  /// when the action has no keybinding (the verbosity actions have none).
  String _hoverVerbosityLabel(MonacoHoverVerbosityAction action, String label) {
    final String commandId = action == MonacoHoverVerbosityAction.increase
        ? MonacoViewCommands.increaseHoverVerbosity
        : MonacoViewCommands.decreaseHoverVerbosity;
    final String? keybinding = _quickAccessKeybindingLabelForId(commandId);
    if (keybinding == null || keybinding.isEmpty) return label;
    return '$label ($keybinding)';
  }

  /// The unicode hover row's `Adjust settings` link.
  ///
  /// Upstream appends it with `createCommandUri(ShowExcludeOptions.ID,
  /// adjustSettingsArgs)` and the link's `title` is
  /// [configureUnicodeHighlightOptionsStr]; tapping it runs
  /// `ShowExcludeOptions` (the exclude/disable quick pick of
  /// [_showUnicodeExcludeOptions]). Works on read-only models: the quick pick
  /// only writes configuration, which is why upstream's action has no
  /// `writable` precondition.
  Widget _buildUnicodeHoverAdjustSettings(
    UnicodeHighlightHoverEntry entry,
    TextStyle textStyle,
  ) {
    final TextStyle style = textStyle.copyWith(
      color: _theme.colorOrNull('textLink.foreground'),
    );
    return Tooltip(
      message: configureUnicodeHighlightOptionsStr,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          entry.runAdjustSettings((Object? argument) {
            _controller.executeCommand(
              MonacoUnicodeHighlightCommands.showExcludeOptions,
              argument,
            );
          });
        },
        child: Text(
          unicodeHighlightAdjustSettingsLabel,
          key: ValueKey<String>(
            'monaco-hover-unicode-adjust-settings-${entry.ordinal}',
          ),
          style: style,
        ),
      ),
    );
  }

  Widget _buildLinkTooltipOverlay() {
    if (_hoveredLinkIndex < 0 || _hoveredLinkIndex >= _documentLinks.length) {
      return const SizedBox.shrink();
    }
    final MonacoDocumentLink link = _documentLinks[_hoveredLinkIndex];
    final bool isCommandLink =
        link.target != null &&
        link.target!.toLowerCase().startsWith('command:');
    // Upstream `getHoverMessage`: the provider tooltip, or "Follow link" /
    // "Execute command" when the provider gave none, followed by the trigger
    // key hint (`cmd + click` / `ctrl + click`).
    final String label = (link.tooltip != null && link.tooltip!.isNotEmpty)
        ? link.tooltip!
        : (isCommandLink ? 'Execute command' : 'Follow link');
    final String keyHint =
        currentMonacoOperatingSystem() == MonacoOperatingSystem.mac
        ? 'cmd + click'
        : 'ctrl + click';
    final int viewLine = _viewModel.modelToViewLine(
      link.range.startLineNumber,
      link.range.startColumn,
    );
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double left =
        ((link.range.startColumn - 1) * _metrics.charWidth - _scroll.scrollLeft)
            .clamp(0.0, math.max(0.0, _scroll.viewportWidth - 260));
    final double below = rowTop + layout.lineHeightFor(viewLine) + 2;
    final bool above = below + 54 > _scroll.viewportHeight && rowTop - 56 >= 0;
    final double top = (above ? rowTop - 56 : below).clamp(
      0.0,
      math.max(0.0, _scroll.viewportHeight - 54),
    );
    final Color fg = _theme.colors.foreground;
    return Positioned(
      left: left,
      top: top,
      child: Material(
        color: _widgetBackground,
        elevation: 3,
        child: Container(
          key: const ValueKey<String>('monaco-link-tooltip'),
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            border: Border.all(color: _widgetBorder),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(label, style: TextStyle(color: fg, fontSize: 12)),
              const SizedBox(height: 2),
              Text(
                '($keyHint)',
                style: TextStyle(
                  color: fg.withValues(alpha: 0.6),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Token inspector (`standalone/browser/inspectTokens`)
  // ---------------------------------------------------------------------------

  /// The `tokens-inspect-widget` content widget: rendered below (or above, when
  /// there is no room) the caret's line.
  ///
  /// Upstream's widget shows the token under the caret as a heading with its
  /// character count, a metadata table (language, token type, font style,
  /// foreground, background) and the token type again below. This port keeps
  /// that layout, adds the token's range (explicitly requested for the Dart
  /// debug overlay) and lists every token of the current line so the line can
  /// be inspected as a whole. Selection/colour metadata comes from the
  /// controller cursor (the list and metadata update whenever the cursor
  /// moves) and from the optional TextMate highlighter's `SyntaxSpan`s; without
  /// a highlighter the theme's default foreground/background are shown with
  /// font style `---`, like a token with no theme rule upstream.
  Widget _buildInspectTokensOverlay() {
    final Position caret = _controller.primarySelection.getPosition();
    final int lineCount = _controller.model.getLineCount();
    final int lineNumber = caret.lineNumber.clamp(1, math.max(1, lineCount));
    final String languageId = _controller.languageId;
    final TokenizationSupport? support = _monaco.tokenizers.supportFor(
      languageId,
    );
    final String tokenPostfix = support?.tokenPostfix ?? '';
    final InspectTokensLineResult inspection = inspectTokensOnLine(
      lineNumber: lineNumber,
      lineText: _controller.model.getLineContent(lineNumber),
      column: caret.column,
      tokens: inspectTokensForLine(
        support: support,
        languageId: languageId,
        lineNumber: lineNumber,
        lineContent: (int line) => _controller.model.getLineContent(line),
        maxTokenizationLineLength: _options.maxTokenizationLineLength,
      ),
      languageId: languageId,
      tokenPostfix: tokenPostfix,
    );
    final List<SyntaxSpan> spans =
        widget.highlighter?.spansFor(
          lineNumber,
          (int line) => _controller.model.getLineContent(line),
          totalLines: lineCount,
        ) ??
        const <SyntaxSpan>[];

    final InspectTokenEntry? active = inspection.activeToken;
    final ({int foreground, int background, int fontStyle}) activeStyle =
        _inspectStyleFor(active, spans);
    final String tokenText = active?.text ?? '';
    final String renderedToken = active?.renderedText ?? '';
    final String lengthLabel = tokenText.length == 1
        ? '1 char'
        : '${tokenText.length} chars';
    final String languageValue = active?.languageId ?? '-?-';
    final String tokenTypeValue = active?.tokenType ?? '-?-';
    final String fontStyleValue = active == null
        ? '-?-'
        : inspectFontStyleLabel(activeStyle.fontStyle);
    final String foregroundValue = active == null
        ? '-?-'
        : inspectColorHex(activeStyle.foreground);
    final String backgroundValue = active == null
        ? '-?-'
        : inspectColorHex(activeStyle.background);
    final String rangeValue = active == null
        ? '-?-'
        : '${active.lineNumber}:${active.startColumn}-'
              '${active.lineNumber}:${active.endColumn}';

    final Color background = _hoverBackground;
    final Color border = _hoverBorder;
    final Color foreground = _hoverForeground;

    final double viewportWidth = _scroll.viewportWidth;
    final double viewportHeight = _scroll.viewportHeight;
    final double maxWidth = math.min(
      380.0,
      math.max(220.0, viewportWidth - 16),
    );
    final int visibleRows = inspection.tokens.length.clamp(0, 6);
    final double estimatedHeight = 118 + visibleRows * 36.0;
    final int viewLine = _viewModel.modelToViewLine(
      caret.lineNumber,
      caret.column,
    );
    final ViewLayout layout = _viewLayout();
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double below = rowTop + layout.lineHeightFor(viewLine) + 4;
    final double above = rowTop - estimatedHeight - 4;
    final bool placeAbove =
        below + estimatedHeight > viewportHeight && above >= 0;
    final double rawTop = placeAbove ? above : below;
    final double top = rawTop.clamp(
      0.0,
      math.max(0.0, viewportHeight - math.min(estimatedHeight, viewportHeight)),
    );
    final double rawLeft =
        (caret.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double left = rawLeft.clamp(
      8.0,
      math.max(8.0, viewportWidth - maxWidth - 8),
    );

    return Positioned(
      left: left,
      top: top,
      child: Semantics(
        container: true,
        label: 'Token inspector: $renderedToken',
        child: Container(
          key: const ValueKey<String>('monaco-tokens-inspect-widget'),
          width: maxWidth,
          decoration: BoxDecoration(
            color: background,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(3),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 12,
                offset: Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      renderedToken,
                      key: const ValueKey<String>(
                        'monaco-tokens-inspect-token',
                      ),
                      style: _textStyle.copyWith(
                        color: foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    lengthLabel,
                    key: const ValueKey<String>(
                      'monaco-tokens-inspect-token-length',
                    ),
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.7),
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(width: 4),
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: const ValueKey<String>(
                        'monaco-tokens-inspect-close',
                      ),
                      behavior: HitTestBehavior.opaque,
                      onTap: _controller.hideInspectTokens,
                      child: Semantics(
                        button: true,
                        label: 'Close',
                        tooltip: 'Close (Escape)',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          child: Text(
                            '×',
                            style: TextStyle(
                              color: foreground,
                              fontSize: 16,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(height: 1, color: border),
              const SizedBox(height: 4),
              _inspectMetadataRow('language', languageValue, 'language'),
              _inspectMetadataRow('token type', tokenTypeValue, 'token-type'),
              _inspectMetadataRow('font style', fontStyleValue, 'font-style'),
              _inspectMetadataRow('foreground', foregroundValue, 'foreground'),
              _inspectMetadataRow('background', backgroundValue, 'background'),
              _inspectMetadataRow('range', rangeValue, 'range'),
              const SizedBox(height: 4),
              Container(height: 1, color: border),
              const SizedBox(height: 4),
              Text(
                '第 $lineNumber 行 Token（${inspection.tokens.length}）',
                key: const ValueKey<String>('monaco-tokens-inspect-list-title'),
                style: TextStyle(
                  color: foreground.withValues(alpha: 0.78),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              if (inspection.tokens.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '无 Token',
                    key: const ValueKey<String>('monaco-tokens-inspect-empty'),
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.7),
                      fontSize: 11,
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (int i = 0; i < inspection.tokens.length; i++)
                          _inspectTokenRow(inspection.tokens[i], i, spans),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  ({int foreground, int background, int fontStyle}) _inspectStyleFor(
    InspectTokenEntry? entry,
    List<SyntaxSpan> spans,
  ) {
    final int fallbackForeground = _theme.colors.foreground.toARGB32();
    final int fallbackBackground = _theme.colors.background.toARGB32();
    if (entry == null) {
      return (
        foreground: fallbackForeground,
        background: fallbackBackground,
        fontStyle: 0,
      );
    }
    final InspectTokenStyle style = resolveInspectTokenStyle(
      startIndex: entry.startIndex,
      endIndex: entry.endIndex,
      spans: <InspectStyleSpan>[
        for (final SyntaxSpan span in spans)
          InspectStyleSpan(
            start: span.start,
            end: span.end,
            foreground: span.foreground,
            background: span.background,
            fontStyle: span.fontStyle,
          ),
      ],
      fallbackForeground: fallbackForeground,
      fallbackBackground: fallbackBackground,
    );
    return (
      foreground: style.foreground,
      background: style.background,
      fontStyle: style.fontStyle,
    );
  }

  Widget _inspectMetadataRow(String label, String value, String keySuffix) {
    final Color foreground = _hoverForeground;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: foreground.withValues(alpha: 0.72),
                fontSize: 11,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              key: ValueKey<String>('monaco-tokens-inspect-$keySuffix'),
              style: _textStyle.copyWith(
                color: foreground,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _inspectTokenRow(
    InspectTokenEntry entry,
    int index,
    List<SyntaxSpan> spans,
  ) {
    final ({int foreground, int background, int fontStyle}) style =
        _inspectStyleFor(entry, spans);
    final Color foreground = _hoverForeground;
    final TextStyle tokenStyle = _textStyle.copyWith(
      color: Color(style.foreground),
      fontSize: 12,
      fontStyle: style.fontStyle & 1 != 0 ? FontStyle.italic : FontStyle.normal,
      fontWeight: style.fontStyle & 2 != 0 ? FontWeight.w700 : FontWeight.w400,
      decoration: style.fontStyle & 4 != 0
          ? TextDecoration.underline
          : style.fontStyle & 8 != 0
          ? TextDecoration.lineThrough
          : TextDecoration.none,
    );
    final TextStyle detailStyle = TextStyle(
      color: foreground.withValues(alpha: 0.72),
      fontSize: 10,
    );
    return Container(
      key: ValueKey<String>('monaco-tokens-inspect-row-$index'),
      margin: const EdgeInsets.symmetric(vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: entry.isActive
          ? BoxDecoration(
              color: _selectedWidgetBackground.withValues(alpha: 0.35),
              border: Border.all(color: _theme.colors.selection),
              borderRadius: BorderRadius.circular(2),
            )
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  entry.renderedText,
                  key: ValueKey<String>(
                    'monaco-tokens-inspect-row-$index-text',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tokenStyle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                entry.tokenType,
                key: ValueKey<String>('monaco-tokens-inspect-row-$index-type'),
                style: detailStyle,
              ),
              const SizedBox(width: 6),
              Text(
                '${entry.startColumn}-${entry.endColumn}',
                key: ValueKey<String>('monaco-tokens-inspect-row-$index-range'),
                style: detailStyle,
              ),
            ],
          ),
          Row(
            children: <Widget>[
              Text(
                entry.languageId,
                key: ValueKey<String>(
                  'monaco-tokens-inspect-row-$index-language',
                ),
                style: detailStyle,
              ),
              const SizedBox(width: 6),
              Text(
                inspectFontStyleLabel(style.fontStyle),
                key: ValueKey<String>('monaco-tokens-inspect-row-$index-font'),
                style: detailStyle,
              ),
              if (entry.scope.isNotEmpty) ...<Widget>[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.scope,
                    key: ValueKey<String>(
                      'monaco-tokens-inspect-row-$index-scope',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: detailStyle,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Floating menu (`contrib/floatingMenu`)
  // ---------------------------------------------------------------------------

  String _commandTitle(String id, String fallback) =>
      MonacoCommandCatalog.builtIn.metadataFor(id)?.title ?? fallback;

  /// Default actions wired by `SemiCodeEditor`.
  ///
  /// Upstream gets these from the workbench `MenuId.EditorContent` menu; the
  /// standalone port has no menu service, so the defaults are the editor
  /// features that make sense in the bottom-right toolbar:
  ///   * `editor.action.formatDocument` — only when the controller actually has
  ///     a formatting service (the command is registered conditionally) and
  ///     only in writable editors (`editorTextFocus && writable`);
  ///   * `editor.action.inspectTokens` — when the editor is focused (read-only
  ///     allowed);
  ///   * `editor.action.quickCommand` — the F1 command palette, invoked
  ///     through the editor's UI callback because it is not a controller
  ///     command.
  ///
  /// Unlike upstream's overlay, the default actions require `editorTextFocus`,
  /// so the toolbar hides while the editor is unfocused.
  List<FloatingMenuAction> _defaultFloatingMenuActions() {
    final List<FloatingMenuAction> actions = <FloatingMenuAction>[];
    // The defaults are guarded by `editorTextFocus`: the toolbar belongs to the
    // focused editor and must not cover the content (or steal context-menu
    // clicks) while the editor is unfocused. This is a deliberate deviation
    // from upstream (whose overlay stays while the menu has actions); see
    // `controller/floating_menu.dart`.
    if (_controller.isCommandRegistered('editor.action.formatDocument')) {
      actions.add(
        FloatingMenuAction(
          id: 'editor.action.formatDocument',
          label: _commandTitle('editor.action.formatDocument', '格式化文档'),
          when: 'editorTextFocus && writable',
          tooltip: 'Format Document',
        ),
      );
    }
    actions.add(
      FloatingMenuAction(
        id: 'editor.action.inspectTokens',
        label: _commandTitle('editor.action.inspectTokens', '检查 Token'),
        when: 'editorTextFocus',
        tooltip: 'Developer: Inspect Tokens',
      ),
    );
    actions.add(
      FloatingMenuAction(
        id: MonacoQuickAccessCommands.quickCommand,
        label: _commandTitle(MonacoQuickAccessCommands.quickCommand, '显示并运行命令'),
        when: 'editorTextFocus',
        tooltip: 'Command Palette (F1)',
        onInvoke: _openQuickCommand,
      ),
    );
    return actions;
  }

  void _invokeFloatingMenuAction(FloatingMenuAction action) {
    final void Function()? invoke = action.onInvoke;
    if (invoke != null) {
      invoke();
      return;
    }
    // Upstream forwards the toolbar's action argument
    // (`shouldForwardArgs: true` / `menuOptions.shouldForwardArgs`).
    _controller.executeCommand(action.id, action.argument);
  }

  String? _floatingMenuKeybinding(FloatingMenuAction action) =>
      monacoCommandKeybindingLabel(
        action.id,
        os: currentMonacoOperatingSystem(),
        extraKeybindings: _quickAccessExtraKeybindings(),
        overrideLabel: action.keybindingLabel,
      );

  /// The `floating-menu-overlay-widget`: a bottom-right toolbar rendered while
  /// at least one configured action is available in the current context.
  ///
  /// Mirrors `FloatingEditorToolbarWidget`'s observable behaviour:
  ///   * no visible actions → nothing is rendered (`hasActions == false`);
  ///   * exactly one visible action → the `single-button` presentation
  ///     (transparent outer container, 28px button with a shadow);
  ///   * several visible actions → the panel presentation (widget background,
  ///     1px border, 4px gap, 22px buttons);
  ///   * the first visible action is the primary one and uses the button
  ///     colours (`button.background` / `button.foreground`), like upstream's
  ///     `menuPrimaryActionId` highlight;
  ///   * labels include the derived keybinding as `label (keybinding)`.
  Widget _buildFloatingMenu() {
    final FloatingMenuConfig config = widget.floatingMenu;
    final ContextKeyService context = _keyContext();
    if (!config.isVisible(context)) return const SizedBox.shrink();
    final List<FloatingMenuAction> configured =
        config.actions ?? _defaultFloatingMenuActions();
    final ResolvedFloatingMenu resolved = resolveFloatingMenu(
      configured,
      context,
    );
    if (!resolved.hasActions) return const SizedBox.shrink();

    final bool single = resolved.isSingleButton;
    final Color foreground = _theme.colors.foreground;
    final Color background = _widgetBackground;
    final Color border = _theme.color(
      'contrastBorder',
      fallback: _widgetBorder,
    );
    final Color primaryBackground = _theme.color(
      'button.background',
      fallback: const Color(0xFF0E639C),
    );
    final Color primaryForeground = _theme.color(
      'button.foreground',
      fallback: const Color(0xFFFFFFFF),
    );

    final List<Widget> buttons = <Widget>[];
    for (final FloatingMenuAction action in resolved.actions) {
      final bool primary = resolved.isPrimary(action);
      final bool enabled = action.isActionEnabled(context);
      final String? keybinding = config.showKeybindings && action.showKeybinding
          ? _floatingMenuKeybinding(action)
          : null;
      final String label = keybinding != null && keybinding.isNotEmpty
          ? '${action.label} ($keybinding)'
          : action.label;
      // Upstream `MenuItemAction.class = icon && ThemeIcon.asClassName(icon)`
      // paints the menu item's icon inside the toolbar button; the port's
      // `ResolvedFloatingMenu` resolves it (`Codicon.byName` /
      // `Codicon.byCodepoint`). An action without a (resolvable) codicon stays
      // text-only, and an unknown name degrades to the label instead of tofu
      // (see `FloatingMenuAction.hasUnresolvedCodicon` /
      // `ResolvedFloatingMenu.unresolvedCodiconIds`).
      final IconData? icon = resolved.codiconFor(action);
      final Color actionForeground = !enabled
          ? foreground.withValues(alpha: 0.45)
          : (primary ? primaryForeground : foreground);
      buttons.add(
        MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: Semantics(
            button: true,
            enabled: enabled,
            label: label,
            tooltip: action.tooltip ?? action.label,
            child: GestureDetector(
              key: ValueKey<String>('monaco-floating-menu-action-${action.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => _invokeFloatingMenuAction(action) : null,
              child: Container(
                height: single ? 28 : 22,
                alignment: Alignment.center,
                padding: single
                    ? const EdgeInsets.symmetric(horizontal: 8)
                    : const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: primary ? primaryBackground : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: single && primary
                      ? const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 8,
                            offset: Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: icon == null
                    ? Text(
                        label,
                        style: TextStyle(
                          color: actionForeground,
                          fontSize: 11,
                          height: 1.27,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          CodiconIcon(
                            icon,
                            key: ValueKey<String>(
                              'monaco-floating-menu-icon-${action.id}',
                            ),
                            size: single ? 16 : 14,
                            color: actionForeground,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            label,
                            style: TextStyle(
                              color: actionForeground,
                              fontSize: 11,
                              height: 1.27,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      );
    }

    final Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (int i = 0; i < buttons.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 4),
          buttons[i],
        ],
      ],
    );

    final Widget content = single
        ? KeyedSubtree(
            key: const ValueKey<String>('monaco-floating-menu-single'),
            child: row,
          )
        : KeyedSubtree(
            key: const ValueKey<String>('monaco-floating-menu-multi'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: border),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: row,
            ),
          );

    return Positioned(
      right: 8,
      bottom: 8,
      child: KeyedSubtree(
        key: const ValueKey<String>('monaco-floating-menu'),
        child: content,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Marker navigation widget (`contrib/gotoError/browser/gotoErrorWidget.ts`)
  // ---------------------------------------------------------------------------

  /// The marker navigation popup: file title, "N of M problems", severity,
  /// message, details and location, with a close button. Styled with the
  /// `editorMarkerNavigation*` / `peekViewTitle*` theme colors like upstream's
  /// `MarkerNavigationWidget`.
  /// Upstream `ZoneWidget._positionMarkerId` for the marker popup: the tracked
  /// decoration that keeps the popup anchored to its text while the document is
  /// edited (`ZoneWidget.show` → `_positionMarkerId.set([{range, options:
  /// ModelDecorationOptions.EMPTY}])`, `ZoneWidget.position` reads it back).
  /// Set while a popup is shown; cleared when it closes, when the model
  /// changes or when the editor is disposed (all three dispose the upstream
  /// widget, whose `ZoneWidget.dispose` clears the collection).
  MarkerNavigationAnchor? _markerNavigationAnchorDeco;

  /// `gotoErrorWidget.ts` / `gotoError.ts` host hooks: reveal the marker in the
  /// centre when it is outside the viewport (`revealPositionInCenterIfOutsideViewport`,
  /// `ScrollType.Smooth`) and let `MarkerController.showAtMarker`/`close` decide
  /// whether focus returns to the editor (`focusEditor`).
  void _attachMarkerNavigationHooks() {
    _controller.onRevealMarkerInCenterIfOutsideViewport = (Position position) =>
        revealPosition(
          position,
          revealType: MonacoRevealType.centerIfOutsideViewport,
        );
    _controller.onFocusEditorAfterMarkerNavigation = () {
      if (mounted) _focus.requestFocus();
    };
  }

  /// `contrib/wordHighlighter` navigation (`editor.action.wordHighlight.next`
  /// / `.prev`): upstream `WordHighlighter.moveNext` / `moveBack` reveal the
  /// destination occurrence with
  /// `editor.revealRangeInCenterIfOutsideViewport(dest)`.
  /// `contrib/find/browser/findController.ts:525-532`
  /// `MultiCursorFindController.highlightFindOptions` is reached only through
  /// `contrib/multicursor`; the controller raises this hook and the view shows
  /// the Find options widget (see [_highlightFindOptions]).
  void _attachFindHighlightHook() {
    _controller.onHighlightFindOptions = _highlightFindOptionsForSession;
  }

  void _detachFindHighlightHook() {
    _controller.onHighlightFindOptions = null;
  }

  /// `viewModel.revealTopMostCursor`/`revealBottomMostCursor` from
  /// `contrib/multicursor` (`InsertCursorAbove`/`Below`): the view reveals the
  /// newly added cursor so it is visible.
  void _attachCursorRevealHook() {
    _controller.onRevealCursor = _revealCursorPosition;
  }

  void _detachCursorRevealHook() {
    _controller.onRevealCursor = null;
  }

  /// `revealTopMostCursor`/`revealBottomMostCursor` → reveal the added cursor
  /// (`MonacoRevealType.simple`, upstream's default for these).
  void _revealCursorPosition(Position position) {
    if (!mounted) return;
    revealPosition(
      position,
      revealType: MonacoRevealType.simple,
      revealHorizontal: true,
    );
  }

  void _attachWordHighlighterHooks() {
    _controller.onRevealWordHighlightInCenterIfOutsideViewport =
        (Range range) => revealRange(
          range,
          revealType: MonacoRevealType.centerIfOutsideViewport,
        );
  }

  /// `ReferencesController` peek overlay (`referencesWidget.ts`): the peek is
  /// anchored under the reference's line and spans the editor viewport.
  Widget _buildReferencePeekOverlay() {
    final ReferencePeekController? controller = _referencePeek;
    if (controller == null || !controller.isOpen) {
      return const SizedBox.shrink();
    }
    final Range? anchorRange = controller.anchor;
    final int anchorLine =
        anchorRange?.startLineNumber ??
        _controller.primarySelection.getPosition().lineNumber;
    final int viewLine = _viewModel
        .modelToViewLine(anchorLine, anchorRange?.startColumn ?? 1)
        .clamp(1, math.max(1, _viewModel.viewLineCount));
    final ViewLayout layout = _viewLayout();
    return ReferencePeekOverlay(
      controller: controller,
      theme: _theme,
      geometry: ReferencePeekGeometry(
        anchorRowTop: layout.lineTop(viewLine) - _scroll.scrollTop,
        anchorLineHeight: layout.lineHeightFor(viewLine),
        viewportWidth: _scroll.viewportWidth,
        viewportHeight: _scroll.viewportHeight,
      ),
      onClose: _closeReferencesPeek,
      onOpenReference: (OneReference reference) {
        _acceptReferenceLocation(reference.link);
        _closeReferencesPeek();
      },
      onPreviewReference: (OneReference reference) {
        controller.setAnchor(reference.range);
      },
      // `referencesWidget.ts` `_onNewModel` ends with `focusOnReferenceTree()`,
      // and `peekWidgetDefaultFocus` defaults to `'tree'` (`editorOptions.ts`
      // `EditorStringEnumOption`), so the peek owns the keyboard while it is
      // open: Enter reveals, F4 / Shift+F4 walk and Escape closes.
      autofocus: true,
    );
  }

  Widget _buildMarkerNavigationOverlay() {
    final MarkerNavigationState? navigation = _controller.markerNavigation;
    if (navigation == null) return const SizedBox.shrink();
    final Position anchor = _markerNavigationAnchorPosition(navigation);
    // Upstream `MarkerNavigationWidget` (gotoErrorWidget.ts): a ZoneWidget at the
    // marker position, title = model basename, `N of M problems`, severity
    // codicon, previous/next title-menu actions, related information rows and
    // the `(code)` / code-link line.
    return MarkerNavigationOverlay(
      navigation: navigation,
      title: _controller.documentBaseName,
      theme: _theme,
      geometry: markerNavigationGeometryFor(anchor),
      onClose: _controller.closeMarkersNavigation,
      onNext: () => _controller.navigateMarker(next: true),
      onPrevious: () => _controller.navigateMarker(next: false),
      onOpenRelatedInformation: _controller.openMarkerRelatedInformation,
      onOpenCodeLink: (MarkerCodeLink link) =>
          widget.onOpenLink?.call(link.target.toString()),
    );
  }

  /// `ZoneWidget.position`: the popup anchor read back from the tracked
  /// decoration. Falls back to the navigation position while no anchor is
  /// tracked; the data half records that same collapsed anchor.
  Position _markerNavigationAnchorPosition(MarkerNavigationState navigation) =>
      _markerNavigationAnchorDeco?.position ?? navigation.position;

  /// Overlay geometry for [anchor] (the `ZoneWidget` rectangles of this port's
  /// overlay-based popup).
  MarkerNavigationGeometry markerNavigationGeometryFor(Position anchor) {
    final int viewLine = _viewModel
        .modelToViewLine(anchor.lineNumber, anchor.column)
        .clamp(1, math.max(1, _viewModel.viewLineCount));
    final ViewLayout layout = _viewLayout();
    return MarkerNavigationGeometry(
      anchorRowTop: layout.lineTop(viewLine) - _scroll.scrollTop,
      anchorLineHeight: layout.lineHeightFor(viewLine),
      anchorColumnLeft:
          (anchor.column - 1) * _metrics.charWidth - _scroll.scrollLeft,
      viewportWidth: _scroll.viewportWidth,
      viewportHeight: _scroll.viewportHeight,
    );
  }

  /// `ZoneWidget` anchor bookkeeping.
  ///
  /// `MarkerNavigationWidget.showAtMarker` → `PeekViewWidget.show` →
  /// `ZoneWidget.show(position, ...)` sets `_positionMarkerId` to the collapsed
  /// anchor as a decoration (`ModelDecorationOptions.EMPTY`), and
  /// `gotoError.ts` closes the session (disposing the widget, which clears the
  /// collection) on close and on `onDidChangeModel`.
  ///
  /// Call sites map to the upstream widget lifecycle:
  ///   * a popup became visible or moved → `show(anchor)`;
  ///   * the popup closed, the model changed, or the editor went away →
  ///     `clear()`;
  ///   * markers changed while the popup is open → leave the decoration alone:
  ///     it tracks the text by itself, exactly like the upstream collection, so
  ///     the overlay follows the text instead of jumping to a remembered
  ///     position.
  ///
  /// [popupVisited] is false for the marker-change path, which must not create
  /// an anchor for a popup that was never shown.
  void _syncMarkerNavigationAnchor({bool popupVisited = true}) {
    final MarkerNavigationState? navigation = _controller.markerNavigation;
    final MarkerNavigationAnchor? existing = _markerNavigationAnchorDeco;
    if (navigation == null) {
      existing?.clear();
      _markerNavigationAnchorDeco = null;
      return;
    }
    if (!popupVisited) return;
    if (existing != null) {
      // The decoration layer survives content edits on purpose: `show` only
      // re-points it when the *popup* moved (a new navigation or re-anchor),
      // never when the text moved because the tracked range followed it.
      if (!existing.tracks(navigation.position)) {
        existing.show(Range.fromPositions(navigation.position));
      }
      return;
    }
    _markerNavigationAnchorDeco = MarkerNavigationAnchor(_controller.model)
      ..show(Range.fromPositions(navigation.position));
  }

  // ---------------------------------------------------------------------------
  // Long lines helper (`contrib/longLinesHelper`)
  // ---------------------------------------------------------------------------

  /// Effective `editor.stopRenderingLineAfter` (upstream
  /// `EditorOption.stopRenderingLineAfter`; the port's default is 10000).
  int get _longLinesStopAfter {
    final Object? value = _controller.options.optionValue(
      'stopRenderingLineAfter',
    );
    return value is int ? value : kDefaultStopRenderingLineAfter;
  }

  /// Colours of the `Show more` button, from the upstream `.mtkoverflow`
  /// theme variables (`viewLines.css`). `contrastBorder` falls back to
  /// `currentColor` (the button foreground) and `button.hoverBackground` to
  /// the base background, like CSS' undefined-variable handling.
  OverflowingLineStyle _overflowingLineStyle() => OverflowingLineStyle(
    background: _theme.color(
      kOverflowingLineBackgroundColorKey,
      fallback: _theme.colors.background,
    ),
    foreground: _theme.color(
      kOverflowingLineForegroundColorKey,
      fallback: _theme.colors.foreground,
    ),
    border: _theme.color(
      kOverflowingLineBorderColorKey,
      fallback: _theme.colors.foreground,
    ),
    hoverBackground: _theme.color(
      kOverflowingLineHoverBackgroundColorKey,
      fallback: _theme.color(
        kOverflowingLineBackgroundColorKey,
        fallback: _theme.colors.background,
      ),
    ),
  );

  /// Upstream `LongLinesHelper`: `updateOptions({stopRenderingLineAfter: -1})`,
  /// which re-renders the full line.
  void _expandTruncatedLine() {
    _controller.options = _controller.options.copyWith(
      extraOptions: <String, Object?>{
        ..._controller.options.extraOptions,
        'stopRenderingLineAfter': kStopRenderingLineAfterDisabled,
      },
    );
    if (mounted) setState(() {});
  }

  /// One styled `Show more` button per visible truncated row.
  ///
  /// Upstream renders the part as an inline `<span class="mtkoverflow">`
  /// appended after the truncated content. The port paints the row as one
  /// `TextPainter`, so the editable editor places the same button as an
  /// overlay over the suffix: the upstream `.mtkoverflow` colours, border and
  /// padding, `Semantics(button: true, label: <suffix>)` and the click-to-
  /// expand behaviour (`stopRenderingLineAfter: -1`).
  List<Widget> _buildLongLinesOverflowButtons() {
    final int limit = _longLinesStopAfter;
    if (limit < 0) return const <Widget>[];
    final ViewLayout layout = _viewLayout();
    final int tabSize = _controller.tabSize;
    final double charWidth = _metrics.charWidth;
    if (charWidth <= 0) return const <Widget>[];
    final OverflowingLineStyle style = _overflowingLineStyle();
    final List<Widget> buttons = <Widget>[];
    for (
      int viewLine = layout.firstVisibleLine;
      viewLine <= layout.lastVisibleLine;
      viewLine++
    ) {
      final ViewLine row = _viewModel.getLine(viewLine);
      // Wrapped continuation rows show a slice of the line, so the suffix
      // position computed from the whole line would be wrong; the wrapped
      // view's last row carries the suffix. (Wrapping is opt-in in the port.)
      if (viewLine > 1 &&
          _viewModel.getLine(viewLine - 1).modelLineNumber ==
              row.modelLineNumber) {
        continue;
      }
      final RenderedLineTruncation? truncation = truncateLineForRendering(
        row.content,
        limit,
      );
      if (truncation == null) continue;
      final int suffixColumn =
          row.indent +
          overflowingSuffixDisplayColumn(
            row.content.substring(0, truncation.limit),
            tabSize,
          );
      final double left = suffixColumn * charWidth - _scroll.scrollLeft;
      final double top = layout.lineTop(viewLine) - _scroll.scrollTop;
      final double height = layout.lineHeightFor(viewLine);
      final double width = overflowingLineButtonWidth(
        truncation.suffix.length,
        charWidth,
      );
      if (top + height <= 0 ||
          top >= _scroll.viewportHeight ||
          left + width <= 0 ||
          left >= _scroll.viewportWidth) {
        continue;
      }
      buttons.add(
        Positioned(
          left: left,
          top: top,
          child: _InlineShowMoreButton(
            lineNumber: row.modelLineNumber,
            suffix: truncation.suffix,
            width: width,
            height: height,
            style: style,
            textStyle: _textStyle,
            onExpand: _expandTruncatedLine,
          ),
        ),
      );
    }
    return buttons;
  }

  // ---------------------------------------------------------------------------
  // Inline progress widget (`contrib/inlineProgress`)
  // ---------------------------------------------------------------------------

  /// The clickable spinner shown for a visible [InlineProgressOperation].
  ///
  /// Upstream's `InlineProgressWidget` is a `ContentWidget` anchored at the
  /// operation's start position with
  /// `ContentWidgetPositionPreference.EXACT`, sized to the line height
  /// (`height = lineHeight`, `width = ceil(0.8 * lineHeight)`), showing the
  /// codicon `loading` with the spin modifier, the title as tooltip/`role=
  /// button` label, and the codicon `close` (theme icon `x`, 90% instead of
  /// 80% and no spin) while hovered so the widget reads as a cancel button.
  /// Here it is an overlay so it scrolls with the text and stays inside the
  /// editor's viewport clip, and it consumes the press like upstream
  /// `suppressMouseDown = true`.
  Widget _buildInlineProgressOverlay(
    InlineProgressManager manager,
    InlineProgressOperation operation,
  ) {
    final int lineCount = _controller.model.getLineCount();
    final Position position = operation.position;
    final int line = position.lineNumber.clamp(1, lineCount);
    final int column = position.column.clamp(
      1,
      _controller.model.getLineMaxColumn(line),
    );
    final int viewLine = _viewModel
        .modelToViewLine(line, column)
        .clamp(1, math.max(1, _viewModel.viewLineCount));
    final ViewLayout layout = _viewLayout();
    final double height = layout.lineHeightFor(viewLine);
    final double width = inlineProgressWidgetWidth(height);
    final double rowTop = layout.lineTop(viewLine) - _scroll.scrollTop;
    final double left = (column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    if (rowTop + height <= 0 ||
        rowTop >= _scroll.viewportHeight ||
        left + width <= 0 ||
        left >= _scroll.viewportWidth) {
      return const SizedBox.shrink();
    }
    final Color color = _theme.color(
      'progressBar.background',
      fallback: const Color(0xFF0E70C0),
    );
    return Positioned(
      left: left,
      top: rowTop,
      child: _InlineProgressButton(
        managerId: manager.id,
        title: operation.title,
        lineHeight: height,
        color: color,
        onCancel: manager.cancel,
      ),
    );
  }

  Widget _buildColorSwatchesOverlay() {
    if (_documentColors.isEmpty) return const SizedBox.shrink();
    // `colorDecoratorsActivatedOn`: upstream `HoverColorPickerParticipant.
    // _isValidRequest` opens the picker on click and/or hover of the color
    // decorator depending on the option.
    final bool clickEnabled =
        _options.colorDecoratorActivatedOn.activatesOnClick;
    final bool hoverEnabled =
        _options.colorDecoratorActivatedOn.activatesOnHover;
    final Color border = _theme.colors.foreground.withValues(alpha: 0.35);
    final ViewLayout layout = _viewLayout();
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[
        for (int i = 0; i < _documentColors.length; i++)
          () {
            final MonacoColorInformation info = _documentColors[i];
            final int viewLine = _viewModel.modelToViewLine(
              info.range.startLineNumber,
              info.range.startColumn,
            );
            final double top =
                layout.lineTop(viewLine) -
                _scroll.scrollTop +
                (layout.lineHeightFor(viewLine) - 10) / 2;
            final double left =
                (info.range.startColumn - 1) * _metrics.charWidth -
                _scroll.scrollLeft;
            if (top < 0 ||
                top + 10 > _scroll.viewportHeight ||
                left < 0 ||
                left + 10 > _scroll.viewportWidth) {
              return const SizedBox.shrink();
            }
            return Positioned(
              left: left - 2,
              top: top - 2,
              child: Semantics(
                button: true,
                label:
                    '编辑颜色 ${MonacoColorFormat.hex(info.color, compact: true)}',
                child: MouseRegion(
                  cursor: clickEnabled
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  onEnter: hoverEnabled
                      ? (_) {
                          if (_colorPickerModel == null) {
                            // The hover picker asks the provider that reported
                            // the color for presentations
                            // (`ColorHover.fromBaseColor(createColorHover(...))`
                            // with `colorData.provider`).
                            _openColorPickerForRange(
                              info.range,
                              info.color,
                              provider: info.provider,
                            );
                          }
                        }
                      : null,
                  child: GestureDetector(
                    key: ValueKey<String>('monaco-color-swatch-$i'),
                    behavior: HitTestBehavior.opaque,
                    onTap: clickEnabled ? () => _handleColorSwatchTap(i) : null,
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: Center(
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: Color(info.color.argb),
                            border: Border.all(color: border),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }

  Widget _buildContentWidget(MonacoContentWidget widget) {
    final int viewLine = _viewModel.modelToViewLine(
      widget.position.lineNumber,
      widget.position.column,
    );
    final double top = _viewLayout().lineTop(viewLine) - _scroll.scrollTop;
    final double left =
        (widget.position.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    return Positioned(
      left: (left < 0 ? 0 : left) + widget.offset.dx,
      top: top + widget.offset.dy,
      child: KeyedSubtree(
        key: ValueKey<String>(widget.id),
        child: Builder(builder: widget.builder),
      ),
    );
  }

  /// A `editor.stickyScroll` sub-option, read from the upstream-shaped options
  /// map.
  ///
  /// `MonacoEditorOptions` exposes only `enabled` as a typed field; reading the
  /// map keeps `maxLineCount` / `defaultModel` / `scrollWithEditor` wired. A
  /// host can override the nested values through
  /// `MonacoEditorOptions.extraOptions['stickyScroll']` (the same shape
  /// upstream accepts for `editor.stickyScroll`).
  Object? _stickyScrollOption(String key) {
    final Object? overrides = _options.extraOptions['stickyScroll'];
    if (overrides is Map && overrides.containsKey(key)) {
      return overrides[key];
    }
    final Object? value = _options.optionValue('stickyScroll');
    return value is Map ? value[key] : null;
  }

  /// `editor.stickyScroll.maxLineCount`, clamped 1..20 exactly like upstream
  /// `EditorIntOption.clampedInt(input.maxLineCount, 5, 1, 20)`.
  int get _stickyScrollMaxLineCount {
    final Object? raw = _stickyScrollOption('maxLineCount');
    final int configured = raw is num ? raw.toInt() : 5;
    return configured.clamp(1, 20);
  }

  /// `editor.stickyScroll.scrollWithEditor` (enabled by default upstream).
  bool get _stickyScrollScrollWithEditor =>
      _stickyScrollOption('scrollWithEditor') != false;

  /// `editor.stickyScroll.defaultModel` (`outlineModel` by default upstream).
  String get _stickyScrollDefaultModel {
    final Object? raw = _stickyScrollOption('defaultModel');
    return raw is String ? raw : 'outlineModel';
  }

  /// Upstream `StickyLineCandidateProvider.filterHiddenRanges`: a candidate
  /// whose span lies inside a collapsed fold region's hidden area is dropped.
  ///
  /// The hidden lines of a collapsed region are `startLine + 1 .. endLine`,
  /// and upstream keeps the candidate only when it starts before the hidden
  /// area; the extra `end + 1` allowance matches
  /// `candidate.end <= hiddenRange.endLineNumber + 1`.
  bool _isStickyCandidateHidden(int startLine, int endLine) {
    for (final FoldingRegion region in _sortedFoldRegions) {
      if (!region.isCollapsed) continue;
      if (startLine >= region.startLine + 1 && endLine <= region.endLine + 1) {
        return true;
      }
    }
    return false;
  }

  /// The foldable region whose header is [line], for the sticky folding icon
  /// (`stickyScrollWidget._renderFoldingIconForLine` looks the line up in the
  /// folding model and returns an icon only when `line === startLineNumber`).
  ///
  /// The start-line map is cached per fold revision because the icon lookup
  /// runs once per sticky row while the region scan is O(regions).
  FoldingRegion? _stickyFoldRegionAt(int line) {
    if (_stickyFoldByStartRevision != _foldingRegionsRevision ||
        _stickyFoldByStartValue == null) {
      final Map<int, FoldingRegion> byStart = <int, FoldingRegion>{};
      for (final FoldingRegion region in _sortedFoldRegions) {
        byStart.putIfAbsent(region.startLine, () => region);
      }
      _stickyFoldByStartValue = byStart;
      _stickyFoldByStartRevision = _foldingRegionsRevision;
    }
    return _stickyFoldByStartValue![line];
  }

  // -------------------------------------------------------------------------
  // Sticky model provider (`stickyScrollModelProvider.ts`)
  // -------------------------------------------------------------------------

  /// Rebuilds the async candidate chain when `editor.stickyScroll.defaultModel`
  /// or the document-symbol service changed. Returns whether an outline model
  /// can be produced for the current language; a false result means the
  /// synchronous folding / indentation models are the whole model.
  bool _syncStickyModelProvider() {
    final String defaultModel = _stickyScrollDefaultModel;
    final DocumentSymbolService? service = widget.documentSymbolService;
    final bool hasSymbolProviders =
        service != null &&
        (service.registry.hasProvidersFor(_controller.languageId) ||
            service.symbolInformationRegistry.hasProvidersFor(
              _controller.languageId,
            ));
    if (!hasSymbolProviders) {
      _stickyModelProvider?.dispose();
      _stickyModelProvider = null;
      _stickyModelProviderDefaultModel = null;
      _stickyModel = null;
      _stickyModelResolved = false;
      return false;
    }
    final StickyModelProvider? current = _stickyModelProvider;
    if (current != null && _stickyModelProviderDefaultModel == defaultModel) {
      return true;
    }
    current?.dispose();
    final DocumentSymbolService symbolService = widget.documentSymbolService!;
    int versionId() => _controller.model.getVersionId();
    String languageId() => _controller.languageId;
    final StickyModelProvider provider = StickyModelProvider(
      defaultModel: defaultModel,
      outline: StickyModelFromOutlineProvider(
        service: symbolService,
        controller: _controller,
      ),
      folding: StickyModelFromFoldingProvider(
        regions: () => _sortedFoldRegions,
        versionId: versionId,
        languageId: languageId,
      ),
      indentation: StickyModelFromIndentationProvider(
        scopes: _stickyIndentationScopes,
        versionId: versionId,
        languageId: languageId,
      ),
    );
    _stickyModelProvider = provider;
    _stickyModelProviderDefaultModel = defaultModel;
    _stickyModel = null;
    _stickyModelResolved = false;
    _stickyRowsCacheKey = null;
    _stickyRowsCache = null;
    return true;
  }

  /// Drops the resolved model without touching the provider chain, so the next
  /// build falls back to the synchronous model while a refresh is pending.
  void _invalidateStickyModel() {
    _stickyModel = null;
    _stickyModelResolved = false;
    _stickyRowsCacheKey = null;
    _stickyRowsCache = null;
  }

  /// Schedules `StickyModelProvider.update()`.
  ///
  /// Upstream runs the provider chain behind a `Delayer(300)`; the same delay
  /// keeps a content edit from re-querying the symbol providers per keystroke
  /// (the chain also cancels the previous request, mirroring
  /// `_cancelModelPromise`).
  void _scheduleStickyModelRefresh({bool immediate = false}) {
    if (!mounted) return;
    _stickyModelTimer?.cancel();
    _stickyModelTimer = null;
    if (!_options.stickyScroll) {
      // `StickyLineCandidateProvider.readConfiguration` returns before wiring
      // its listeners while the option is off, so no model is computed.
      return;
    }
    if (immediate) {
      _startStickyModelRefresh();
      return;
    }
    if (!_syncStickyModelProvider()) return;
    _stickyModelTimer = Timer(const Duration(milliseconds: 300), () {
      _stickyModelTimer = null;
      _startStickyModelRefresh();
    });
  }

  void _startStickyModelRefresh() {
    if (!mounted) return;
    if (!_syncStickyModelProvider()) return;
    final StickyModelProvider provider = _stickyModelProvider!;
    final int generation = ++_stickyModelGeneration;
    final int version = _controller.model.getVersionId();
    final String languageId = _controller.languageId;
    _stickyModelToken?.cancel();
    final CancellationTokenSource source = CancellationTokenSource();
    _stickyModelToken = source;
    unawaited(
      _refreshStickyModel(
        provider,
        generation,
        version,
        languageId,
        source.token,
      ),
    );
  }

  /// Applies a provider-chain result.
  ///
  /// Guarded like upstream `StickyLineCandidateProvider.updateStickyModel`:
  /// a newer request (`_stickyModelGeneration`), a cancelled token, a document
  /// version/language change while the query ran, or a model stamped for an
  /// older version all discard the result.
  Future<void> _refreshStickyModel(
    StickyModelProvider provider,
    int generation,
    int version,
    String languageId,
    CancellationToken token,
  ) async {
    StickyModel? model;
    try {
      model = await provider.update(token);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (generation != _stickyModelGeneration || token.isCancelled) return;
    if (version != _controller.model.getVersionId() ||
        languageId != _controller.languageId) {
      return;
    }
    if (model != null &&
        (model.versionId != version || model.languageId != languageId)) {
      return;
    }
    setState(() {
      _stickyModel = model;
      _stickyModelResolved = true;
    });
  }

  /// Subscribes to document-symbol provider registration changes
  /// (`documentSymbolProvider.onDidChange(() => update())` upstream).
  void _subscribeStickySymbolProviders() {
    for (final MonacoDisposable subscription
        in _stickySymbolRegistrySubscriptions) {
      subscription();
    }
    _stickySymbolRegistrySubscriptions.clear();
    final DocumentSymbolService? service = widget.documentSymbolService;
    if (service == null) return;
    void refresh() {
      if (!mounted) return;
      _invalidateStickyModel();
      _scheduleStickyModelRefresh();
    }

    _stickySymbolRegistrySubscriptions.add(
      service.registry.onDidChange(refresh),
    );
    _stickySymbolRegistrySubscriptions.add(
      service.symbolInformationRegistry.onDidChange(refresh),
    );
  }

  /// Model the sticky widget renders right now.
  ///
  /// The resolved provider-chain model wins. While the chain has not produced
  /// one (first build, pending outline query, refresh after an edit) the
  /// synchronous fallback follows the same chain order: folding regions when
  /// the configured chain includes them and the host supplied some, otherwise
  /// the indentation model; `defaultModel: 'indentationModel'` skips folding
  /// exactly like upstream's provider switch.
  StickyModel? _stickyModelForBuild() {
    final StickyModel? resolved = _stickyModel;
    if (resolved != null &&
        resolved.versionId == _controller.model.getVersionId() &&
        resolved.languageId == _controller.languageId) {
      return resolved;
    }
    if (_stickyModelResolved) {
      // The chain finished and every provider was INVALID.
      return null;
    }
    final StickyModelKind? kind = stickyModelKindOf(_stickyScrollDefaultModel);
    if (kind == null) return null;
    if (kind != StickyModelKind.indentationModel) {
      final StickyModel? folding = _stickyFoldingModelForBuild();
      if (folding != null) return folding;
    }
    return _stickyIndentationModelForBuild();
  }

  StickyModel? _stickyFoldingModelForBuild() {
    final List<FoldingRegion> regions = _sortedFoldRegions;
    if (regions.isEmpty) return null;
    if (identical(regions, _stickyFoldingModelSource)) {
      return _stickyFoldingModel;
    }
    final StickyElement element = stickyElementFromFoldingRegions(regions);
    final StickyModel? model = element.children.isEmpty
        ? null
        : StickyModel(
            versionId: _controller.model.getVersionId(),
            languageId: _controller.languageId,
            element: element,
          );
    _stickyFoldingModelSource = regions;
    _stickyFoldingModel = model;
    return model;
  }

  /// Indentation scopes for the current document, cached per document version,
  /// language and tab size. This stands in for upstream `IndentRangeProvider`
  /// (`computeIndentationScopes`); the scope ends give the Shift+Click target
  /// and the "last visible line" test the same meaning as a folding model.
  List<StickyRange> _stickyIndentationScopes() {
    final Document doc = _controller.model;
    final int tabSize = _controller.tabSize;
    final int version = doc.getVersionId();
    final String languageId = _controller.languageId;
    final List<StickyRange>? cached = _stickyIndentationScopesCache;
    if (cached != null &&
        _stickyIndentationScopesVersion == version &&
        _stickyIndentationScopesLanguageId == languageId &&
        _stickyIndentationScopesTabSize == tabSize) {
      return cached;
    }
    final List<String> lines = <String>[
      for (int line = 1; line <= doc.getLineCount(); line++)
        doc.getLineContent(line),
    ];
    final List<StickyRange> scopes = computeIndentationScopes(
      lines,
      tabSize: tabSize,
    );
    _stickyIndentationScopesCache = scopes;
    _stickyIndentationScopesVersion = version;
    _stickyIndentationScopesLanguageId = languageId;
    _stickyIndentationScopesTabSize = tabSize;
    return scopes;
  }

  StickyModel? _stickyIndentationModelForBuild() {
    final List<StickyRange> scopes = _stickyIndentationScopes();
    if (scopes.isEmpty) return null;
    if (identical(scopes, _stickyIndentationModelSource)) {
      return _stickyIndentationModel;
    }
    final StickyElement element = stickyElementFromIndentationScopes(scopes);
    final StickyModel model = StickyModel(
      versionId: _controller.model.getVersionId(),
      languageId: _controller.languageId,
      element: element,
    );
    _stickyIndentationModelSource = scopes;
    _stickyIndentationModel = model;
    return model;
  }

  /// Whether the Shift key is currently held (`mouseEvent.shiftKey` upstream).
  bool get _isStickyShiftHeld => HardwareKeyboard.instance.isShiftPressed;

  /// Upstream `findScrollWidgetState`: the scope headers that scrolled past the
  /// viewport top, capped by `maxLineCount` and by 25% of the editor height.
  ///
  /// Candidates come from [`StickyModel`] through
  /// `StickyLineCandidateProvider.getCandidateStickyLinesIntersecting` (the
  /// outline / folding / indentation model the provider chain selected), then
  /// go through upstream's viewport test and hidden-range filter. Each row also
  /// carries the scope's end line (`endLineNumbers` in the upstream widget
  /// state, i.e. candidate end + 1) for Shift+Click.
  List<({int line, String content, FoldingRegion? fold, int endLine})>
  _stickyLines() {
    final Document doc = _controller.model;
    final int lineCount = doc.getLineCount();
    if (lineCount <= 1) {
      return const <
        ({int line, String content, FoldingRegion? fold, int endLine})
      >[];
    }
    final ViewLayout layout = _viewLayout();
    final int viewCount = _viewModel.viewLineCount;
    if (viewCount <= 0) {
      return const <
        ({int line, String content, FoldingRegion? fold, int endLine})
      >[];
    }
    int viewRow = layout.lineNumberAtContentY(_scroll.scrollTop);
    if (viewRow < 1) viewRow = 1;
    if (viewRow > viewCount) viewRow = viewCount;
    final int topLine = _viewModel.getLine(viewRow).modelLineNumber;

    // Upstream `_onDidResize`: sticky scroll takes at most 25% of the editor
    // height, then `findScrollWidgetState` takes the option cap on top.
    final int maxLineCount = math.max(
      0,
      math.min(
        _stickyScrollMaxLineCount,
        ((_scroll.viewportHeight / layout.defaultLineHeight) * 0.25).round(),
      ),
    );
    if (maxLineCount <= 0) {
      return const <
        ({int line, String content, FoldingRegion? fold, int endLine})
      >[];
    }

    // `editor.getVisibleRanges()`: the first visible line through the last
    // visible line (the model lines the candidates must intersect).
    final double visibleRows =
        _scroll.viewportHeight / layout.defaultLineHeight;
    final int lastViewRow = math.min(
      viewCount,
      viewRow + math.max(0, visibleRows.ceil() - 1),
    );
    final int bottomLine = _viewModel.getLine(lastViewRow).modelLineNumber;

    final StickyModel? model = _stickyModelForBuild();
    final Object cacheKey = (
      model,
      _foldingRegionsRevision,
      doc.getVersionId(),
      _viewModel,
      _scroll.scrollTop,
      _scroll.viewportHeight,
      maxLineCount,
    );
    final List<({int line, String content, FoldingRegion? fold, int endLine})>?
    cached = _stickyRowsCache;
    if (cached != null && _stickyRowsCacheKey == cacheKey) {
      return cached;
    }

    final List<StickyLineCandidate> candidates = model == null
        ? const <StickyLineCandidate>[]
        : StickyLineCandidateProvider(
            model: model,
            lineCount: lineCount,
            lineHeight: layout.defaultLineHeight,
          ).getCandidateStickyLinesIntersecting(
            StickyRange(topLine, bottomLine),
          );
    final List<StickyLineCandidate> pushed = <StickyLineCandidate>[];
    for (final StickyLineCandidate candidate in candidates) {
      final int startView = _viewModel.modelToViewLine(
        candidate.startLineNumber,
        1,
      );
      final int endView = _viewModel.modelToViewLine(
        candidate.endLineNumber,
        1,
      );
      if (startView < 1 || endView < 1) continue;
      final double topOfBeginningLine =
          layout.lineTop(startView) - _scroll.scrollTop;
      final double bottomOfEndLine =
          layout.lineBottom(endView) - _scroll.scrollTop;
      if (candidate.top > topOfBeginningLine &&
          candidate.top <= bottomOfEndLine) {
        pushed.add(candidate);
        if (pushed.length == maxLineCount) break;
      }
    }
    final Set<int> seen = <int>{};
    final List<({int line, String content, FoldingRegion? fold, int endLine})>
    rows = <({int line, String content, FoldingRegion? fold, int endLine})>[];
    for (final StickyLineCandidate candidate in pushed) {
      if (_isStickyCandidateHidden(
        candidate.startLineNumber,
        candidate.endLineNumber,
      )) {
        continue;
      }
      if (!seen.add(candidate.startLineNumber)) continue;
      rows.add((
        line: candidate.startLineNumber,
        content: doc.getLineContent(candidate.startLineNumber),
        fold: _stickyFoldRegionAt(candidate.startLineNumber),
        endLine: math.min(lineCount, candidate.endLineNumber + 1),
      ));
    }
    _stickyRowsCacheKey = cacheKey;
    _stickyRowsCache = rows;
    return rows;
  }

  // -------------------------------------------------------------------------
  // Sticky scroll focus commands
  // (`contrib/stickyScroll/browser/stickyScrollActions.ts`)
  // -------------------------------------------------------------------------

  /// `editor.action.focusStickyScroll`.
  ///
  /// Port of `StickyScrollController.focus()`: while the widget already owns
  /// focus the command is a no-op, otherwise it focuses the last (innermost)
  /// sticky row (`_focusedStickyElementIndex = lineNumbers.length - 1`).
  /// Upstream's precondition is `config.editor.stickyScroll.enabled &&
  /// stickyScrollVisible`, so a disabled or empty sticky widget declines.
  bool _focusStickyScroll() {
    if (!_options.stickyScroll) return false;
    final List<({int line, String content, FoldingRegion? fold, int endLine})>
    lines = _stickyLines();
    if (lines.isEmpty) return false;
    if (_stickyFocusedIndex != null) return true;
    setState(() => _stickyFocusedIndex = lines.length - 1);
    _focus.requestFocus();
    return true;
  }

  /// `editor.action.selectNextStickyScrollLine` (`focusNext`): only moves while
  /// the focused row is not the last one.
  bool _focusNextStickyScrollLine() {
    final int? index = _stickyFocusedIndex;
    if (index == null) return false;
    final int count = _stickyLines().length;
    if (index < count - 1) {
      setState(() => _stickyFocusedIndex = index + 1);
    }
    return true;
  }

  /// `editor.action.selectPreviousStickyScrollLine` (`focusPrevious`): only
  /// moves while the focused row is not the first one.
  bool _focusPreviousStickyScrollLine() {
    final int? index = _stickyFocusedIndex;
    if (index == null) return false;
    if (index > 0) {
      setState(() => _stickyFocusedIndex = index - 1);
    }
    return true;
  }

  /// `editor.action.goToFocusedStickyScrollLine`
  /// (`StickyScrollController.goToFocused`): drops the sticky focus store and
  /// reveals `{ lineNumber: lineNumbers[index], column: 1 }` (selection +
  /// reveal + editor focus).
  bool _goToFocusedStickyScrollLine() {
    final int? index = _stickyFocusedIndex;
    if (index == null) return false;
    final List<({int line, String content, FoldingRegion? fold, int endLine})>
    lines = _stickyLines();
    setState(() => _stickyFocusedIndex = null);
    if (index >= lines.length) return false;
    final int line = lines[index].line;
    _controller.setSelections(<Selection>[
      Selection.collapsed(Position(line, 1)),
    ]);
    final int viewLine = _viewModel.modelToViewLine(line, 1);
    if (viewLine >= 1 && viewLine <= _viewModel.viewLineCount) {
      final ViewLayout layout = _viewLayout();
      _scroll.setScrollPosition(
        top: math.max(0, layout.lineTop(viewLine) - layout.paddingTop),
      );
    }
    _focus.requestFocus();
    return true;
  }

  /// `editor.action.selectEditor` (`StickyScrollController.selectEditor`):
  /// moves Flutter focus back to the editor and clears `stickyScrollFocused`
  /// (upstream's focus tracker blur handler does the same).
  bool _selectEditorFromStickyScroll() {
    if (_stickyFocusedIndex == null) return false;
    setState(() => _stickyFocusedIndex = null);
    _focus.requestFocus();
    return true;
  }

  /// Resolves the four sticky-scroll focus chords while `stickyScrollFocused`
  /// holds (see `_handlePreviewKeyEvent`).
  ///
  /// Upstream binds plain DownArrow/UpArrow/Enter/Escape
  /// (`stickyScrollActions.ts` rules carry no modifiers), so modifier chords
  /// fall through to the normal key map.
  KeyEventResult _handleStickyScrollFocusKey(KeyEvent event) {
    if (!_options.stickyScroll) return KeyEventResult.ignored;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool hasModifier =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight) ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight) ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    if (hasModifier) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _focusNextStickyScrollLine();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _focusPreviousStickyScrollLine();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
        _goToFocusedStickyScrollLine();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        _selectEditorFromStickyScroll();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  Widget _buildStickyScroll({
    required double gutterWidth,
    required double glyphWidth,
  }) {
    final List<({int line, String content, FoldingRegion? fold, int endLine})>
    lines = _stickyLines();
    if (lines.isEmpty) return const SizedBox.shrink();
    final Color fg = _theme.colors.foreground;
    final Color lineNumberColor = _theme.color(
      'editorLineNumber.foreground',
      fallback: fg.withValues(alpha: 0.55),
    );
    final Color? border = _theme.colorOrNull('editorStickyScroll.border');
    final Document doc = _controller.model;
    final int totalLines = doc.getLineCount();
    final ViewLayout layout = _viewLayout();
    // Upstream `StickyScrollWidget` marks the lines container with
    // `role="list"` and every sticky line with `role="listitem"`; the line
    // number strip is `role="none"`. The container label names the widget so
    // screen readers announce what the list is.
    return Semantics(
      key: const ValueKey<String>('monaco-sticky-scroll-semantics'),
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.list,
      label: 'Sticky scroll',
      child: Container(
        key: const ValueKey<String>('monaco-sticky-scroll'),
        decoration: BoxDecoration(
          color: _theme.color(
            'editorStickyScroll.background',
            fallback: _theme.colors.background,
          ),
          // Upstream CSS: `border-bottom: 1px solid
          // var(--vscode-editorStickyScroll-border)`; built-in light/dark
          // themes do not define it, high-contrast themes do.
          border: border == null
              ? null
              : Border(bottom: BorderSide(color: border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int i = 0; i < lines.length; i++)
              _buildStickyLine(
                entry: lines[i],
                index: i,
                doc: doc,
                totalLines: totalLines,
                layout: layout,
                gutterWidth: gutterWidth,
                glyphWidth: glyphWidth,
                lineNumberColor: lineNumberColor,
                foreground: fg,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStickyLine({
    required ({int line, String content, FoldingRegion? fold, int endLine})
    entry,
    required int index,
    required Document doc,
    required int totalLines,
    required ViewLayout layout,
    required double gutterWidth,
    required double glyphWidth,
    required Color lineNumberColor,
    required Color foreground,
  }) {
    final bool hovered = _stickyHoveredIndex == index;
    // Upstream focuses the sticky line DOM node (browser focus outline). The
    // port keeps Flutter focus on the editor and marks the focused row with the
    // same background the hover state uses, so the row that Down/Enter act on
    // is visible.
    final bool focused = _stickyFocusedIndex == index;
    final FoldingRegion? fold = entry.fold;
    // Upstream `.sticky-line-content:hover` uses
    // `editorStickyScrollHover.background`.
    final Color hoverBackground = _theme.color(
      'editorStickyScrollHover.background',
      fallback: foreground.withValues(alpha: 0.08),
    );
    // Upstream: the sticky line DOM node carries `role="listitem"`, its text
    // is the accessible name, and the row is keyboard-focusable (`tabIndex
    // 0`). The port hand builds every row, so the row wraps its painted
    // content in one semantics node; activation mirrors a plain click.
    return Semantics(
      key: ValueKey<String>('monaco-sticky-semantics-${entry.line}'),
      container: true,
      role: SemanticsRole.listItem,
      label: '${entry.line}: ${entry.content}',
      onTap: () => _activateStickyLine(entry.line),
      child: ExcludeSemantics(
        child: MouseRegion(
          onEnter: (_) {
            if (_stickyHoveredIndex != index) {
              setState(() => _stickyHoveredIndex = index);
            }
          },
          onExit: (_) {
            if (_stickyHoveredIndex == index) {
              setState(() => _stickyHoveredIndex = null);
            }
          },
          child: GestureDetector(
            key: ValueKey<String>('monaco-sticky-line-${entry.line}'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (TapUpDetails details) => _handleStickyLineTap(
              entry,
              details.localPosition.dx,
              gutterWidth: gutterWidth,
              glyphWidth: glyphWidth,
            ),
            child: Container(
              key: ValueKey<String>('monaco-sticky-line-bg-${entry.line}'),
              height: layout.defaultLineHeight,
              color: (hovered || focused) ? hoverBackground : null,
              child: Row(
                children: <Widget>[
                  if (glyphWidth > 0) SizedBox(width: glyphWidth),
                  SizedBox(
                    width: gutterWidth - _lineNumberPadding,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '${entry.line}',
                        maxLines: 1,
                        style: _textStyle.copyWith(color: lineNumberColor),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: _lineNumberPadding,
                    child: fold == null
                        ? null
                        : Align(
                            alignment: Alignment.centerRight,
                            child: MouseRegion(
                              cursor: _stickyFoldingIconVisible(fold, index)
                                  ? SystemMouseCursors.click
                                  : SystemMouseCursors.basic,
                              child: Opacity(
                                opacity: _stickyFoldingIconVisible(fold, index)
                                    ? 1
                                    : 0,
                                child: GestureDetector(
                                  key: ValueKey<String>(
                                    'monaco-sticky-fold-${entry.line}',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => _toggleStickyFold(fold, index),
                                  child: SizedBox(
                                    width: 16,
                                    height: layout.defaultLineHeight,
                                    child: Center(
                                      child: Text(
                                        fold.isCollapsed ? '▸' : '▾',
                                        maxLines: 1,
                                        style: _textStyle.copyWith(
                                          color: lineNumberColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  Expanded(
                    child: ClipRect(
                      child: Transform.translate(
                        key: ValueKey<String>(
                          'monaco-sticky-line-text-${entry.line}',
                        ),
                        // `stickyScrollWidget._updateScrollLeftPosition`: the
                        // line text follows the editor's horizontal scroll unless
                        // `scrollWithEditor` is disabled; gutter stays fixed.
                        offset: Offset(
                          _stickyScrollScrollWithEditor
                              ? -_scroll.scrollLeft
                              : 0,
                          0,
                        ),
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          maxWidth: double.infinity,
                          child: _stickyLineText(
                            entry.line,
                            entry.content,
                            doc,
                            totalLines,
                            foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Upstream shows the folding icon for collapsed regions unconditionally,
  /// and for expanded regions only with `showFoldingControls: 'always'` or
  /// while the pointer is over the line's gutter.
  bool _stickyFoldingIconVisible(FoldingRegion fold, int index) {
    if (!_options.folding) return false;
    switch (_options.showFoldingControls) {
      case MonacoShowFoldingControls.never:
        return false;
      case MonacoShowFoldingControls.always:
        return true;
      case MonacoShowFoldingControls.mouseover:
        return fold.isCollapsed || _stickyHoveredIndex == index;
    }
  }

  /// Sticky folding-icon click: toggle the region like the gutter icon, then
  /// reproduce upstream `_toggleFoldingRegionForLine`'s scroll correction.
  ///
  /// Upstream scrolls to the folding end line (collapsing) or start line
  /// (expanding), shifted up by the sticky row's own index, so the toggled
  /// scope stays visible and the widget keeps its rows.
  void _toggleStickyFold(FoldingRegion region, int index) {
    if (!_options.folding) return;
    final bool collapsing = !region.isCollapsed;
    _toggleFold(region);
    final int targetLine = collapsing ? region.endLine : region.startLine;
    final int viewLine = _viewModel.modelToViewLine(targetLine, 1);
    if (viewLine < 1) return;
    final ViewLayout layout = _viewLayout();
    _scroll.setScrollPosition(
      top: math.max(
        0,
        layout.lineTop(viewLine) -
            layout.paddingTop -
            layout.defaultLineHeight * index +
            1,
      ),
    );
  }

  /// Sticky line click (`click` listener in
  /// `StickyScrollController._registerMouseListeners`):
  ///
  ///  * Ctrl/Alt/Meta clicks are ignored upstream ("modifier pressed");
  ///  * a Shift+Click reveals the scope's end line
  ///    (`_revealLineInCenterIfOutsideViewport(new Position(end, 1))`) without
  ///    touching the selection;
  ///  * a plain click selects the clicked position and reveals the scope head.
  void _handleStickyLineTap(
    ({int line, String content, FoldingRegion? fold, int endLine}) entry,
    double localX, {
    required double gutterWidth,
    required double glyphWidth,
  }) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool hasModifier =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight) ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (hasModifier) return;
    if (_isStickyShiftHeld) {
      _revealStickyScopeEnd(entry.endLine);
      return;
    }
    _jumpToStickyLine(
      entry.line,
      localX,
      gutterWidth: gutterWidth,
      glyphWidth: glyphWidth,
    );
  }

  /// Shift+Click target: the scope's last line, centered only when it is
  /// outside the viewport (`revealLineInCenterIfOutsideViewport` upstream).
  void _revealStickyScopeEnd(int endLine) {
    final int lineCount = _controller.model.getLineCount();
    final int line = endLine < 1
        ? 1
        : (endLine > lineCount ? lineCount : endLine);
    revealLine(line, revealType: MonacoRevealType.centerIfOutsideViewport);
  }

  /// Semantics activation of a sticky row: same effect as a plain click on the
  /// scope header (upstream's listitem has no accessibility action of its own,
  /// the row is keyboard-focusable instead; this keeps the row usable by
  /// assistive technology).
  void _activateStickyLine(int line) {
    _jumpToStickyLine(line, 0, gutterWidth: 0, glyphWidth: 0);
  }

  /// Sticky line click: select the clicked position and reveal the scope head,
  /// matching upstream `StickyScrollController._revealPosition` (set selection,
  /// reveal, focus the editor).
  void _jumpToStickyLine(
    int line,
    double localX, {
    required double gutterWidth,
    required double glyphWidth,
  }) {
    final Document doc = _controller.model;
    final int maxColumn = doc.getLineMaxColumn(line);
    int column = 1;
    final double textLeft = glyphWidth + gutterWidth;
    if (localX > textLeft) {
      // The sticky text follows horizontal scroll, so the pointer must be
      // mapped back into document columns.
      final double contentX =
          localX -
          textLeft +
          (_stickyScrollScrollWithEditor ? _scroll.scrollLeft : 0);
      column = (contentX / _metrics.charWidth).floor() + 1;
    }
    column = column.clamp(1, maxColumn);
    _controller.setSelections(<Selection>[
      Selection.collapsed(Position(line, column)),
    ]);
    _focus.requestFocus();
    final int viewLine = _viewModel.modelToViewLine(line, 1);
    if (viewLine >= 1 && viewLine <= _viewModel.viewLineCount) {
      final ViewLayout layout = _viewLayout();
      _scroll.setScrollPosition(
        top: math.max(0, layout.lineTop(viewLine) - layout.paddingTop),
      );
    }
  }

  Widget _stickyLineText(
    int lineNumber,
    String content,
    Document doc,
    int totalLines,
    Color fallback,
  ) {
    final List<SyntaxSpan> spans =
        widget.highlighter?.spansFor(
          lineNumber,
          (int line) => doc.getLineContent(line),
          totalLines: totalLines,
        ) ??
        const <SyntaxSpan>[];
    if (spans.isEmpty) {
      return Text(
        content,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _textStyle.copyWith(color: fallback.withValues(alpha: 0.88)),
      );
    }
    return Text.rich(
      TextSpan(
        style: _textStyle.copyWith(color: fallback.withValues(alpha: 0.88)),
        children: <InlineSpan>[
          for (final SyntaxSpan span in spans)
            TextSpan(
              text: content.substring(
                span.start.clamp(0, content.length),
                span.end.clamp(0, content.length),
              ),
              style: TextStyle(
                color: Color(span.foreground),
                fontStyle: span.isItalic ? FontStyle.italic : FontStyle.normal,
                fontWeight: span.isBold ? FontWeight.w700 : FontWeight.w400,
                decoration: span.isUnderline
                    ? TextDecoration.underline
                    : span.isStrikethrough
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// Renders the staged IME preedit without writing it into the document.
  Widget _buildPreeditOverlay() {
    final EditorInputBridge? bridge = _inputBridge;
    if (bridge == null ||
        !bridge.isDeferredComposition ||
        bridge.preeditText.isEmpty) {
      return const SizedBox.shrink();
    }
    final int offset = bridge.preeditStartOffset.clamp(
      0,
      _controller.value.length,
    );
    final Position modelPosition = _controller.model.getPositionAt(offset);
    final Position viewPosition = _viewModel.modelToViewPosition(modelPosition);
    final double top =
        _viewLayout().lineTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final double left =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    return Stack(
      children: <Widget>[
        Positioned(
          left: left,
          top: top,
          child: Container(
            key: const ValueKey<String>('monaco-preedit'),
            color: _theme.colors.background,
            child: Text(
              bridge.preeditText,
              maxLines: 1,
              softWrap: false,
              style: _textStyle.copyWith(decoration: TextDecoration.underline),
            ),
          ),
        ),
      ],
    );
  }

  void _zoomBy(double steps) {
    final MonacoEditorOptions options = _controller.options;
    final int next = (options.zoomLevel + steps.round()).clamp(-5, 20);
    if (next == options.zoomLevel) return;
    _controller.options = options.copyWith(zoomLevel: next);
  }

  double _gutterWidth() {
    final MonacoEditorOptions options = _options;
    // Upstream `EditorLayoutInfoComputer`: `lineNumbersWidth` stays 0 unless
    // `renderType !== RenderLineNumbersType.Off`.
    if (!options.lineNumbersEnabled) return 0;
    final int digits = _controller.model.getLineCount().toString().length;
    // Upstream `EditorLayoutInfoComputer`:
    // `digitCount = Math.max(lineNumbersDigitCount, lineNumbersMinChars)`.
    final int digitCount = digits < options.lineNumbersMinChars
        ? options.lineNumbersMinChars
        : digits;
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(options.fontFamily);
    final double effectiveFontSize =
        options.fontSize * (1 + options.zoomLevel * 0.1);
    final double perDigit = measureDigitWidth(
      fontSize: effectiveFontSize,
      fontFamily: resolved.family,
      fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
      letterSpacing: options.letterSpacing,
    );
    final double width = digitCount * perDigit + _lineNumberPadding;
    return width < _minGutterWidth ? _minGutterWidth : width;
  }

  /// 1:1: `EditorLayoutInfoComputer`'s minimap width formula:
  /// `min(minimapMaxColumn * minimapCharWidth, floor(remaining * minimapCharWidth / (charWidth + minimapCharWidth)) + MINIMAP_GUTTER_WIDTH)`.
  double _minimapWidth(
    double totalWidth,
    double gutterWidth,
    double glyphWidth,
  ) {
    const double minimapGutterWidth = 8;
    const double minimapMaxColumn = 120;
    const double minimapCharWidth = 1;
    const double verticalScrollbarWidth = 14;
    final double remaining =
        totalWidth - gutterWidth - glyphWidth - verticalScrollbarWidth - 2;
    final double maxWidth = minimapMaxColumn * minimapCharWidth;
    final double width = math.min(
      maxWidth,
      math.max(
            0,
            ((remaining * minimapCharWidth) /
                    (_metrics.charWidth + minimapCharWidth))
                .floorToDouble(),
          ) +
          minimapGutterWidth,
    );
    return width.clamp(40, maxWidth);
  }

  // -------------------------------------------------------------------------
  // Minimap section headers (`contrib/sectionHeaders`)
  // -------------------------------------------------------------------------

  /// A `editor.minimap` sub-option, read from the upstream-shaped options map.
  ///
  /// `MonacoEditorOptions` exposes only `enabled` as a typed field; reading the
  /// map keeps `showRegionSectionHeaders` / `showMarkSectionHeaders` /
  /// `markSectionHeaderRegex` / `sectionHeaderFontSize` /
  /// `sectionHeaderLetterSpacing` wired. A host can override the nested values
  /// through `MonacoEditorOptions.extraOptions['minimap']` (the same shape
  /// upstream accepts for `editor.minimap`).
  Object? _minimapOption(String key) {
    final Object? overrides = _options.extraOptions['minimap'];
    if (overrides is Map && overrides.containsKey(key)) {
      return overrides[key];
    }
    final Object? value = _options.optionValue('minimap');
    return value is Map ? value[key] : null;
  }

  /// `editor.minimap.showRegionSectionHeaders` (default true).
  bool get _showRegionSectionHeaders =>
      _minimapOption('showRegionSectionHeaders') != false;

  /// `editor.minimap.showMarkSectionHeaders` (default true).
  bool get _showMarkSectionHeaders =>
      _minimapOption('showMarkSectionHeaders') != false;

  /// `editor.minimap.markSectionHeaderRegex`
  /// (default `kDefaultMarkSectionHeaderRegex`).
  String get _markSectionHeaderRegex {
    final Object? value = _minimapOption('markSectionHeaderRegex');
    return value is String ? value : kDefaultMarkSectionHeaderRegex;
  }

  /// `editor.minimap.sectionHeaderFontSize`, clamped to 4..32 like
  /// `EditorMinimap`'s validator in `editorOptions.ts`.
  double get _sectionHeaderFontSize {
    final Object? value = _minimapOption('sectionHeaderFontSize');
    final double size = value is num
        ? value.toDouble()
        : kMinimapSectionHeaderFontSize;
    return size.clamp(4.0, 32.0).toDouble();
  }

  /// `editor.minimap.sectionHeaderLetterSpacing`, clamped to 0..5 like
  /// upstream's validator.
  double get _sectionHeaderLetterSpacing {
    final Object? value = _minimapOption('sectionHeaderLetterSpacing');
    final double spacing = value is num
        ? value.toDouble()
        : kMinimapSectionHeaderLetterSpacing;
    return spacing.clamp(0.0, 5.0).toDouble();
  }

  /// Effective `editor.minimap` option values, the snapshot behind
  /// `onDidChangeConfiguration`'s `e.hasChanged(EditorOption.minimap)`
  /// (`sectionHeaders.ts:65-80`). `extraOptions['minimap']` overrides the
  /// defaults, like [_minimapOption].
  Map<String, Object?> _minimapOptionsSnapshot() {
    final Object? value = _options.optionValue('minimap');
    final Map<String, Object?> snapshot = <String, Object?>{
      if (value is Map)
        for (final MapEntry<Object?, Object?> entry in value.entries)
          '${entry.key}': entry.value,
    };
    final Object? overrides = _options.extraOptions['minimap'];
    if (overrides is Map) {
      for (final MapEntry<Object?, Object?> entry in overrides.entries) {
        snapshot['${entry.key}'] = entry.value;
      }
    }
    return snapshot;
  }

  /// Whether `SectionHeaderDetector.createOptions` (`sectionHeaders.ts:99-124`)
  /// would return a `FindSectionHeaderOptions` object for the current editor
  /// state: minimap enabled, a model with a language id, and a language
  /// configuration with comments or folding markers.
  bool get _minimapSectionHeaderOptionsAvailable {
    if (!_options.minimap) return false;
    final String languageId = _controller.languageId;
    if (languageId.isEmpty) return false;
    final SectionHeaderLanguageConfig language = sectionHeaderLanguageConfigFor(
      languageId,
      languageConfiguration: _controller.languageConfiguration,
    );
    return sectionHeaderOptionsFor(
          language: language,
          minimapOptions: <String, Object?>{
            'showRegionSectionHeaders': _showRegionSectionHeaders,
            'showMarkSectionHeaders': _showMarkSectionHeaders,
            'markSectionHeaderRegex': _markSectionHeaderRegex,
          },
        ) !=
        null;
  }

  /// Records the options snapshot `SectionHeaderDetector.createOptions`
  /// rebuilds on model / language / language-configuration /
  /// `editor.minimap` changes: the last minimap option map, whether options
  /// exist at all (`this.options !== undefined` upstream), and the language
  /// configuration identity the snapshot was taken for.
  void _syncMinimapSectionHeaderSnapshot() {
    _lastMinimapOptions = _minimapOptionsSnapshot();
    _minimapSectionHeaderHasOptions = _minimapSectionHeaderOptionsAvailable;
    _minimapSectionHeaderConfigIdentity = identityHashCode(
      _controller.languageConfiguration,
    );
    _minimapSectionHeaderLanguageId = _controller.languageId;
  }

  /// `RunOnceScheduler.schedule(delay)` (`async.ts:1226-1229`): cancel any
  /// pending run and schedule the detection `delay` later. Content changes use
  /// the scheduler's 250 ms timeout; model / language / language-configuration
  /// / minimap changes use 0; a tokenization change uses 1000.
  void _scheduleMinimapSectionHeaderDetection(Duration delay) {
    _minimapSectionHeaderTimer?.cancel();
    _minimapSectionHeaderTimer = Timer(delay, _onMinimapSectionHeaderTimer);
  }

  /// `SectionHeaderDetector.stop()` (`sectionHeaders.ts:182-188`): cancel the
  /// pending run. The port computes synchronously, so there is no in-flight
  /// promise to cancel; a run that has not fired yet never applies an old
  /// model version because the callback reads the current model.
  void _stopMinimapSectionHeaderDetection() {
    _minimapSectionHeaderTimer?.cancel();
    _minimapSectionHeaderTimer = null;
  }

  /// The `RunOnceScheduler` callback: `findSectionHeaders()` followed by
  /// `updateDecorations(sectionHeaders)` (`sectionHeaders.ts:126-180`).
  void _onMinimapSectionHeaderTimer() {
    _minimapSectionHeaderTimer = null;
    _minimapSectionHeaderCache = _findMinimapSectionHeaders();
    _syncMinimapSectionHeaderSnapshot();
    if (mounted) setState(() {});
  }

  /// 1:1: `SectionHeaderDetector.findSectionHeaders`
  /// (`sectionHeaders.ts:126-146`) for the current model and options.
  ///
  /// Upstream runs this through the editor worker and applies the result only
  /// when the captured model version still matches and the model is neither
  /// disposed nor `isTooLargeForSyncing()`. The port has no worker and runs the
  /// finder synchronously in the scheduler callback: the version guard is
  /// structural (the callback reads the current model version, and `stop()`
  /// cancelled any run scheduled for an older version), and the 50 MB
  /// `TextModel._MODEL_SYNC_LIMIT` (`textModel.ts:188,368`) is checked before
  /// scanning.
  List<SectionHeader> _findMinimapSectionHeaders() {
    // `createOptions(...)` returned undefined (minimap off, no language id,
    // or a language without comments/folding markers): both
    // `findMarkSectionHeaders` / `findRegionSectionHeaders` are undefined, so
    // `findSectionHeaders` returns early.
    if (!_minimapSectionHeaderOptionsAvailable) return const <SectionHeader>[];
    final bool findRegion = _showRegionSectionHeaders;
    final bool findMark = _showMarkSectionHeaders;
    // `findSectionHeaders` returns early when both kinds are disabled.
    if (!findRegion && !findMark) return const <SectionHeader>[];
    final Document document = _controller.model;
    if (isSectionHeaderModelTooLargeForSyncing(
      document.getLength(),
      limit: _minimapSectionHeaderModelSyncLimit,
    )) {
      return const <SectionHeader>[];
    }
    final String languageId = _controller.languageId;
    final String regex = _markSectionHeaderRegex;
    final Map<String, Object?> minimapOptions = <String, Object?>{
      'showRegionSectionHeaders': findRegion,
      'showMarkSectionHeaders': findMark,
      'markSectionHeaderRegex': regex,
    };
    List<SectionHeader> headers = findMinimapSectionHeaders(
      document,
      languageId: languageId,
      minimapOptions: minimapOptions,
      languageConfiguration: _controller.languageConfiguration,
    );
    if (headers.any((SectionHeader header) => header.shouldBeInComments)) {
      final SectionHeaderCommentChecker? isInComment =
          createTokenizationCommentChecker(
            registry: _monaco.tokenizers,
            languageId: languageId,
            text: _controller.value,
          );
      if (isInComment != null) {
        headers = filterSectionHeadersInComments(headers, isInComment);
      }
    }
    return headers;
  }

  /// Tokenization-support listener: the Dart counterpart of
  /// `editor.onDidChangeModelTokens` (`sectionHeaders.ts:86-90`). Only starts
  /// a 1000 ms run when the detector is not already scheduled.
  void _attachMinimapTokenChangeListener() {
    final LanguageTokenizationRegistry registry = _monaco.tokenizers;
    if (identical(_minimapTokenRegistry, registry)) return;
    _detachMinimapTokenChangeListener();
    void listener(TokenizationSupportChangedEvent event) {
      if (!mounted) return;
      // `onDidChangeModelTokens` only fires for the model's own language.
      if (!event.changedLanguages.contains(_controller.languageId)) return;
      // `if (!this.computeSectionHeaders.isScheduled()) schedule(1000)`.
      if (_minimapSectionHeaderTimer != null) return;
      _scheduleMinimapSectionHeaderDetection(
        const Duration(milliseconds: 1000),
      );
    }

    _minimapTokenRegistry = registry;
    _minimapTokenChangeListener = listener;
    registry.addChangeListener(listener);
  }

  void _detachMinimapTokenChangeListener() {
    final LanguageTokenizationRegistry? registry = _minimapTokenRegistry;
    final void Function(TokenizationSupportChangedEvent)? listener =
        _minimapTokenChangeListener;
    if (registry != null && listener != null) {
      registry.removeChangeListener(listener);
    }
    _minimapTokenRegistry = null;
    _minimapTokenChangeListener = null;
  }

  /// The section header labels the minimap currently draws — the result the
  /// last scheduler run applied (`updateDecorations` upstream terms).
  ///
  /// Upstream's model / language / options handlers `schedule(0)` instead of
  /// recomputing inline, so the previous list stays visible until that run
  /// executes; a content change likewise keeps the previous labels until the
  /// 250 ms debounce expires. The minimap maps the header lines through the
  /// current projection at paint time, so collapsing folds needs no rescan.
  ///
  /// `LanguageConfigurationRegistry` has no change notification yet, so a
  /// build that observes a replaced configuration identity (or language id)
  /// treats it like upstream's `languageConfigurationService.onDidChange`:
  /// stop pending work and schedule(0).
  List<SectionHeader> _minimapSectionHeaders() {
    final int configIdentity = identityHashCode(
      _controller.languageConfiguration,
    );
    final String languageId = _controller.languageId;
    if (_minimapSectionHeaderConfigIdentity != configIdentity ||
        _minimapSectionHeaderLanguageId != languageId) {
      _syncMinimapSectionHeaderSnapshot();
      _scheduleMinimapSectionHeaderDetection(Duration.zero);
    }
    return _minimapSectionHeaderCache;
  }

  /// `contrib/unusualLineTerminators`: the built-in confirmation dialog.
  ///
  /// Upstream's `IDialogService.confirm` opens a modal dialog with a title,
  /// message, detail, primary "Remove Unusual Line Terminators" button and
  /// cancel "Ignore" button. This port renders the same content inline (no
  /// `Navigator` dependency) so the editor works inside any widget tree, and
  /// announces the title/message through `SemanticsService` for ARIA.
  Widget _buildUnusualLineTerminatorsDialog(
    UnusualLineTerminatorsPrompt prompt,
  ) {
    final Color background = _theme.color(
      'editorWidget.background',
      fallback: _theme.colors.background,
    );
    final Color foreground = _theme.color(
      'editorWidget.foreground',
      fallback: _theme.colors.foreground,
    );
    final Color border = _theme.color(
      'editorWidget.border',
      fallback: _theme.colors.foreground.withValues(alpha: 0.24),
    );
    final Color primaryBackground = _theme.color(
      'button.background',
      fallback: _theme.color('focusBorder', fallback: const Color(0xFF007ACC)),
    );
    final Color primaryForeground = _theme.color(
      'button.foreground',
      fallback: const Color(0xFFFFFFFF),
    );
    final Color secondaryBackground = _theme.color(
      'button.secondaryBackground',
      fallback: const Color(0x00000000),
    );

    Widget button({
      required String keyName,
      required String label,
      required VoidCallback? onTap,
      required bool primary,
    }) {
      final Color background = primary
          ? primaryBackground
          : secondaryBackground;
      final Color textColor = primary ? primaryForeground : foreground;
      return Semantics(
        button: true,
        label: label,
        child: InkWell(
          key: ValueKey<String>(keyName),
          onTap: onTap,
          focusColor: textColor.withValues(alpha: 0.16),
          hoverColor: textColor.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(3),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(3),
              border: primary ? null : Border.all(color: border),
            ),
            child: Text(
              label,
              style: TextStyle(color: textColor, fontSize: 13),
            ),
          ),
        ),
      );
    }

    return Stack(
      key: const ValueKey<String>('unusual-line-terminators-barrier'),
      children: <Widget>[
        // Modal barrier: clicks outside the dialog are swallowed so the editor
        // below neither takes focus nor handles pointer input.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
          ),
        ),
        Center(
          child: FocusScope(
            node: _unusualDialogFocus,
            autofocus: true,
            onKeyEvent: (FocusNode node, KeyEvent event) {
              if (event is KeyDownEvent) {
                if (event.logicalKey == LogicalKeyboardKey.escape) {
                  _ignoreUnusualLineTerminators();
                  return KeyEventResult.handled;
                }
                // Enter confirms only while the dialog scope itself owns
                // focus; when a button is focused, Enter/Space activates that
                // button through Flutter's ActivateIntent instead.
                final bool isEnter =
                    event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter;
                if (isEnter &&
                    FocusManager.instance.primaryFocus == _unusualDialogFocus) {
                  unawaited(_confirmUnusualLineTerminators());
                  return KeyEventResult.handled;
                }
              }
              return KeyEventResult.ignored;
            },
            child: Semantics(
              key: const ValueKey<String>('unusual-line-terminators-dialog'),
              scopesRoute: true,
              namesRoute: true,
              label: prompt.title,
              explicitChildNodes: true,
              child: Material(
                color: background,
                elevation: 8,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: BorderSide(color: border),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            prompt.title,
                            style: TextStyle(
                              color: foreground,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            prompt.message,
                            style: TextStyle(color: foreground, fontSize: 13),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            prompt.detail,
                            style: TextStyle(
                              color: foreground.withValues(alpha: 0.82),
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 16),
                          // `Wrap` keeps both long button labels usable on
                          // narrow editors / large text scales.
                          Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              button(
                                keyName: 'unusual-line-terminators-ignore',
                                label: prompt.cancelButton,
                                onTap: _unusualPromptBusy
                                    ? null
                                    : _ignoreUnusualLineTerminators,
                                primary: false,
                              ),
                              button(
                                keyName: 'unusual-line-terminators-remove',
                                label: prompt.primaryButton,
                                onTap: _unusualPromptBusy
                                    ? null
                                    : () => unawaited(
                                        _confirmUnusualLineTerminators(),
                                      ),
                                primary: true,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Inline message overlay (`contrib/message/browser/messageController.ts`).
  ///
  /// Upstream anchors a `MessageWidget` content widget at the message position
  /// with `ABOVE`/`BELOW` preferences, a `-6px` left margin, an 8px arrow and
  /// the hover-widget colours, then announces the text through `aria.alert`.
  /// This is the read-only message target of
  /// `contrib/readOnlyMessage/browser/contribution.ts`.
  Widget _buildMessageOverlay(BoxConstraints viewport) {
    final MonacoMessageController messages = _controller.messageController;
    final String? text = messages.message;
    final Position? anchor = messages.position;
    if (!messages.isVisible || text == null || anchor == null) {
      return const SizedBox.shrink();
    }
    final Position viewPosition = _viewModel.modelToViewPosition(anchor);
    final ViewLayout layout = _viewLayout();
    final double viewportWidth = viewport.maxWidth.isFinite
        ? viewport.maxWidth
        : _scroll.viewportWidth;
    final double viewportHeight = viewport.maxHeight.isFinite
        ? viewport.maxHeight
        : _scroll.viewportHeight;
    final double rowTop =
        layout.lineTop(viewPosition.lineNumber) - _scroll.scrollTop;
    final double rowHeight = layout.lineHeightFor(viewPosition.lineNumber);
    final double caretLeft =
        (viewPosition.column - 1) * _metrics.charWidth - _scroll.scrollLeft;
    final double left = math.max(
      0.0,
      math.min(caretLeft - 6, math.max(0.0, viewportWidth - 24)),
    );
    // Upstream CSS: 2px 4px padding + one text line, 8px anchor triangle and
    // an 8px gap between the anchor and the line.
    const double gap = 8;
    const double arrowHeight = 6;
    const double labelHeight = 22;
    final bool fitsAbove = rowTop - gap - arrowHeight - labelHeight >= 0;
    final bool placeBelow =
        !fitsAbove &&
        rowTop + rowHeight + gap + arrowHeight + labelHeight <= viewportHeight;
    final double top = placeBelow
        ? rowTop + rowHeight + gap
        : math.max(0.0, rowTop - gap - arrowHeight - labelHeight);
    // Keep the arrow on the caret: upstream `.anchor { left: 2px }` inside a
    // widget that starts 6px left of the content position.
    final double arrowLeft = (caretLeft - left - 5).clamp(0.0, 24.0);

    final Color background = _theme.color(
      'editorHoverWidget.background',
      fallback: _widgetBackground,
    );
    final Color foreground = _theme.color(
      'editorHoverWidget.foreground',
      fallback: _theme.colors.foreground,
    );
    final Color border = _theme.color(
      'inputValidation.infoBorder',
      fallback: _theme.color('focusBorder', fallback: const Color(0xFF007ACC)),
    );
    final Widget panel = Container(
      key: const ValueKey<String>('monaco-message-overlay'),
      constraints: BoxConstraints(
        maxWidth: math.max(80.0, viewportWidth - left - 8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        key: const ValueKey<String>('monaco-message-text'),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: foreground, fontSize: 12, height: 1.35),
      ),
    );
    final Widget arrow = Padding(
      padding: EdgeInsets.only(left: arrowLeft),
      child: CustomPaint(
        size: const Size(10, arrowHeight),
        painter: _MessageArrowPainter(
          color: border,
          fill: background,
          pointsDown: !placeBelow,
        ),
      ),
    );
    return Positioned(
      left: left,
      top: top,
      child: Semantics(
        key: const ValueKey<String>('monaco-message-live-region'),
        container: true,
        liveRegion: true,
        label: text,
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (placeBelow) arrow,
                panel,
                if (!placeBelow) arrow,
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _syncLineHeightDecorations();
    final MonacoEditorOptions options = _options;
    final Document document = _controller.model;
    final double gutterWidth = _gutterWidth();
    final List<MonacoContentWidget> contentWidgets = _effectiveContentWidgets;
    final List<MonacoOverlayWidget> overlayWidgets = _effectiveOverlayWidgets;
    final List<EditorGlyphMarker> glyphMarkers = _effectiveGlyphMarkers;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double glyphWidth = options.glyphMargin ? _metrics.lineHeight : 0;
        final double minimapWidth = options.minimap
            ? _minimapWidth(constraints.maxWidth, gutterWidth, glyphWidth)
            : 0;
        return Semantics(
          label:
              widget.semanticLabel ??
              (options.ariaLabel != 'Editor content'
                  ? options.ariaLabel
                  : '${document.getLineCount()} lines of ${_controller.languageId}'),
          hint: options.readOnly && options.readOnlyMessage != null
              ? options.readOnlyMessage
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // `ICodeEditor.setBanner` reserves 26px above the viewpart
              // (upstream `BannerController.show` -> `setBanner(element,
              // BANNER_ELEMENT_HEIGHT)`). The unicode many-characters banner is
              // the only banner host of the port so far.
              if (_unicodeBanner != null) _buildUnicodeHighlighterBanner(),
              Expanded(
                child: _buildEditorViewpart(
                  options: options,
                  document: document,
                  gutterWidth: gutterWidth,
                  glyphWidth: glyphWidth,
                  minimapWidth: minimapWidth,
                  glyphMarkers: glyphMarkers,
                  contentWidgets: contentWidgets,
                  overlayWidgets: overlayWidgets,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Hosts the viewpart [content] and, while the Find widget is visible, the
  /// Find bar itself.
  ///
  /// `FindWidget` adds a `FindWidgetViewZone(0)` before line 1 whose height
  /// is the widget's own height (`findWidget.ts` `_showViewZone`), but only
  /// while `find.addExtraSpaceOnTop` is on (`:284-286`, `:217-227`); without
  /// the zone the bar overlays the content. Laying the bar out in the same
  /// pass as the content keeps the band equal to the rendered bar instead of
  /// a fixed guess.
  Widget _findBandHost({
    required MonacoEditorOptions options,
    required double minimapWidth,
    required Widget content,
  }) {
    if (!_findVisible) return content;
    return CustomMultiChildLayout(
      delegate: FindWidgetViewZoneLayout(
        reserveBand: options.find.addExtraSpaceOnTop,
        paddingTop: options.paddingTop,
        // `OverlayWidgets._renderWidget`:
        // `maxRight = 2 * verticalScrollbarWidth + minimapWidth`.
        rightInset: 2 * 14 + minimapWidth,
      ),
      children: <Widget>[
        LayoutId(id: FindWidgetViewZonePart.content, child: content),
        // `findWidget.ts` `_widgetFocusTracker` tracks
        // `CONTEXT_FIND_WIDGET_FOCUSED` on the widget's DOM node: the node
        // joins the focus tree so `hasFocus` covers every element in the bar.
        // The bar is not inside the content's key-handling `Focus`, so its
        // own node routes the find-input keys (Escape, Enter, F3, Ctrl+G...)
        // through the same handler.
        LayoutId(
          id: FindWidgetViewZonePart.findBar,
          child: Focus(
            focusNode: _findWidgetFocus,
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleFindKeyEvent,
            child: _buildFindBar(),
          ),
        ),
      ],
    );
  }

  /// The editor viewpart (gutter, text, minimap, overlays). It sits below the
  /// optional banner band and is sized by the enclosing [Expanded], so the
  /// banner shrinks the editing area exactly like upstream's `setBanner`.
  Widget _buildEditorViewpart({
    required MonacoEditorOptions options,
    required Document document,
    required double gutterWidth,
    required double glyphWidth,
    required double minimapWidth,
    required List<EditorGlyphMarker> glyphMarkers,
    required List<MonacoContentWidget> contentWidgets,
    required List<MonacoOverlayWidget> overlayWidgets,
  }) {
    return Stack(
      children: <Widget>[
        // CodeLens used to add a 22px top band here; lens rows are now
        // per-line view zones inside the content itself. The Find widget's
        // band (and the bar itself) live in `_findBandHost`.
        _findBandHost(
          options: options,
          minimapWidth: minimapWidth,
          content: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (options.glyphMargin)
                EditorGlyphMargin(
                  document: document,
                  metrics: _metrics,
                  scroll: _scroll,
                  colors: _theme.colors,
                  markers: glyphMarkers,
                  viewModel: _viewModel,
                  width: _metrics.lineHeight,
                  lineHeights: _lineHeights,
                  viewZoneController: _mergedViewZones,
                ),
              if (options.lineNumbersEnabled)
                EditorLineNumberGutter(
                  document: document,
                  metrics: _metrics,
                  scroll: _scroll,
                  width: gutterWidth,
                  padding: _lineNumberPadding,
                  colors: _theme.colors,
                  textStyle: _textStyle,
                  viewModel: _viewModel,
                  lineHeights: _lineHeights,
                  viewZoneController: _mergedViewZones,
                  lineNumbersMode: options.lineNumbers,
                  // Upstream `_lastCursorModelPosition` is the primary
                  // selection's model position, independent of
                  // `renderLineHighlight`.
                  cursorLine: _controller.primarySelection
                      .getPosition()
                      .lineNumber,
                  lineNumberColor: _theme.color(
                    'editorLineNumber.foreground',
                    fallback: _theme.colors.foreground.withValues(alpha: 0.55),
                  ),
                  activeLineNumber:
                      options.renderLineHighlight ==
                              MonacoRenderLineHighlight.gutter ||
                          options.renderLineHighlight ==
                              MonacoRenderLineHighlight.all
                      ? _controller.primarySelection.getPosition().lineNumber
                      : null,
                  activeLineNumberColor: _theme.color(
                    'editorLineNumber.activeForeground',
                    fallback: _theme.colors.foreground,
                  ),
                  // Upstream `.line-numbers.active-line-number`: in `relative`
                  // mode the cursor line (distance 0) paints the real line
                  // number with `editorLineNumber.activeForeground`, even when
                  // `renderLineHighlight` does not include the gutter.
                  relativeCurrentLineColor: _theme.colorOrNull(
                    'editorLineNumber.activeForeground',
                  ),
                  showLineHighlight:
                      options.renderLineHighlight ==
                          MonacoRenderLineHighlight.gutter ||
                      options.renderLineHighlight ==
                          MonacoRenderLineHighlight.all,
                  onLineTap: _handleGutterLineTap,
                  wheelSensitivity: options.mouseWheelScrollSensitivity,
                  fastScrollSensitivity: options.fastScrollSensitivity,
                  scrollPredominantAxis: options.scrollPredominantAxis,
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    _syncViewportWrapWidth(constraints.maxWidth);
                    return Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: _handleFindKeyEvent,
                      child: Stack(
                        children: <Widget>[
                          Positioned.fill(
                            child: Listener(
                              behavior: HitTestBehavior.translucent,
                              onPointerMove: _onMessagePointerMove,
                              onPointerHover: _onMessagePointerMove,
                              child: DragTarget<String>(
                                onWillAcceptWithDetails:
                                    (DragTargetDetails<String> details) {
                                      if (details.data.isEmpty) {
                                        return false;
                                      }
                                      if (options.readOnly) {
                                        // A drop on a read-only editor is
                                        // an edit attempt; upstream rejects
                                        // the edit in the cursor layer and
                                        // raises the read-only message.
                                        _controller.reportReadOnlyEditAttempt();
                                        return false;
                                      }
                                      return true;
                                    },
                                onAcceptWithDetails:
                                    (DragTargetDetails<String> details) {
                                      _handleStringDrop(details.data);
                                    },
                                builder:
                                    (
                                      BuildContext context,
                                      List<String?> candidateData,
                                      List<dynamic> rejectedData,
                                    ) {
                                      return Semantics(
                                        key: const ValueKey<String>(
                                          'monaco-editor-semantics',
                                        ),
                                        container: true,
                                        textField: true,
                                        multiline: true,
                                        readOnly:
                                            options.readOnly ||
                                            options.domReadOnly,
                                        value: _controller.value,
                                        child: MonacoEditorView(
                                          document: document,
                                          controller: _controller,
                                          // Share the drop/paste provider registry
                                          // with the inner drag target so a string
                                          // drop resolves through the providers and
                                          // the chooser above renders its selector.
                                          dropIntoEditor: _dropController,
                                          dropIntoEditorEnabled:
                                              widget.dropIntoEditorEnabled,
                                          metrics: _metrics,
                                          textStyle: _textStyle,
                                          colors: _theme.colors,
                                          dragAndDropTargetColor:
                                              _dragAndDropTargetColor,
                                          scrollState: _scroll,
                                          unfoldOnClickAfterEndOfLine: options
                                              .unfoldOnClickAfterEndOfLine,
                                          onUnfoldFoldHeadClick:
                                              _unfoldFoldAtHead,
                                          showCurrentLine:
                                              options.renderLineHighlight ==
                                                  MonacoRenderLineHighlight
                                                      .line ||
                                              options.renderLineHighlight ==
                                                  MonacoRenderLineHighlight.all,
                                          cursorStyle: _editorCursorStyle(
                                            options.cursorStyle,
                                          ),
                                          cursorBlinking: _editorCursorBlinking(
                                            options.cursorBlinking,
                                          ),
                                          cursorWidth: options.cursorWidth == 0
                                              ? 2
                                              : options.cursorWidth,
                                          showIndentGuides:
                                              options.showIndentGuides,
                                          tabSize: _controller.tabSize,
                                          showScrollbars:
                                              options.showScrollbars,
                                          scrollBeyondLastLine:
                                              options.scrollBeyondLastLine,
                                          scrollBeyondLastColumn:
                                              options.scrollBeyondLastColumn,
                                          mouseWheelScrollSensitivity: options
                                              .mouseWheelScrollSensitivity,
                                          fastScrollSensitivity:
                                              options.fastScrollSensitivity,
                                          scrollPredominantAxis:
                                              options.scrollPredominantAxis,
                                          focusable: true,
                                          focusNode: _focus,
                                          autofocus: widget.autofocus,
                                          // The editable editor subscribes to controller events itself;
                                          // the view must not double-report selections to the host.
                                          highlighter: widget.highlighter,
                                          bracketColorizer: _bracketColorizer,
                                          bracketColorPalette:
                                              _theme.bracketPalette,
                                          viewModel: _viewModel,
                                          lineHeights: _lineHeights,
                                          viewZoneController: _mergedViewZones,
                                          decorations: _decorations(),
                                          showCaretWhenUnfocused: false,
                                          onContextMenu: _showContextMenu,
                                          onScrollbarContextMenu:
                                              _showScrollbarContextMenu,
                                          rulerMarkers: _rulerMarkers(),
                                          renderWhitespace:
                                              options.renderWhitespace,
                                          whitespaceColor: _theme.color(
                                            'editorWhitespace.foreground',
                                            fallback: const Color(0x33333333),
                                          ),
                                          onZoomChange: options.mouseWheelZoom
                                              ? _zoomBy
                                              : null,
                                          onHoverPosition: _onHoverPosition,
                                          onLinkActivated:
                                              widget.documentLinkService ==
                                                      null &&
                                                  widget.definitionService ==
                                                      null
                                              ? null
                                              : _handleLinkActivated,
                                          // 1:1: the inlay-hint hover
                                          // participant and the link /
                                          // double-click gestures
                                          // (`inlayHintsController.ts`).
                                          onHoverInlayHint: _onHoverInlayHint,
                                          onInlayHintClick: _onInlayHintClick,
                                          onInlayHintDoubleClick:
                                              _onInlayHintDoubleClick,
                                          transformSpans:
                                              widget.semanticTokensService ==
                                                      null &&
                                                  widget.rangeSemanticTokensService ==
                                                      null
                                              ? null
                                              : _transformSpans,
                                          // Injected text owns the hints
                                          // once the layer exists; the
                                          // overlay list is the view's
                                          // compatibility path (and is
                                          // empty before the first pass,
                                          // when the layer is not yet
                                          // created).
                                          inlayHints: _inlayLayer == null
                                              ? _editorInlayHints()
                                              : const <EditorInlayHint>[],
                                          injectedTextColors:
                                              _injectedTextColors,
                                          multiCursorModifier:
                                              options.multiCursorModifier,
                                          extraKeybindings: <KeybindingRule>[
                                            ...widget.extraKeybindings,
                                            ..._monaco.keybindingRules,
                                          ],
                                          onPreviewKeyEvent:
                                              _handlePreviewKeyEvent,
                                          onMoveFocus: _moveFocus,
                                        ),
                                      );
                                    },
                              ),
                            ),
                          ),
                          // `contrib/longLinesHelper` + `viewLineRenderer`'s
                          // `mtkoverflow` part: the styled `Show more` button
                          // over each visible truncated row.
                          if (_longLinesStopAfter >= 0)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  final List<Widget> buttons =
                                      _buildLongLinesOverflowButtons();
                                  if (buttons.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: buttons,
                                  );
                                },
                              ),
                            ),
                          if (contentWidgets.isNotEmpty)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: <Widget>[
                                      for (final MonacoContentWidget
                                          contentWidget
                                          in contentWidgets)
                                        _buildContentWidget(contentWidget),
                                    ],
                                  );
                                },
                              ),
                            ),
                          // `PostEditWidget` as a Flutter panel anchored
                          // under the caret (the port has no DOM content
                          // widget). It owns focus while open so Up/Down,
                          // Enter and Escape drive the chooser.
                          if (_dropPasteSelector != null)
                            Positioned(
                              left: _dropPasteSelectorLeft(
                                constraints.maxWidth,
                              ),
                              top: _dropPasteSelectorTop(constraints.maxHeight),
                              child: DropPasteSelectorWidget(
                                request: _dropPasteSelector!,
                                colors: _dropPasteSelectorColors(),
                                textStyle: _textStyle,
                                onSelect: _selectDropPasteEdit,
                                onDismiss: _dismissDropPasteSelector,
                              ),
                            ),
                          if (_documentColors.isNotEmpty)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (
                                  BuildContext context,
                                  Widget? child,
                                ) => _buildColorSwatchesOverlay(),
                              ),
                            ),
                          if (_hoveredLinkIndex >= 0)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[_buildLinkTooltipOverlay()],
                              ),
                            ),
                          if (_hover != null ||
                              _hoverLoading ||
                              _inlayHoverVisible ||
                              // A synchronous hover participant (the unicode
                              // one) shows without any provider result.
                              _hoverAnswerPosition != null)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[_buildHoverOverlay()],
                              ),
                            ),
                          if (_referencePeek != null)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: <Widget>[
                                      _buildReferencePeekOverlay(),
                                    ],
                                  );
                                },
                              ),
                            ),
                          if (_controller.markersNavigationVisible)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: <Widget>[
                                      _buildMarkerNavigationOverlay(),
                                    ],
                                  );
                                },
                              ),
                            ),
                          if (_inlineProgressManagersForView.any(
                            (InlineProgressManager manager) =>
                                manager.isShowing,
                          ))
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: <Widget>[
                                      for (final InlineProgressManager manager
                                          in _inlineProgressManagersForView)
                                        if (manager.current != null &&
                                            manager.current!.isVisible)
                                          _buildInlineProgressOverlay(
                                            manager,
                                            manager.current!,
                                          ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          if (_controller.inspectTokensVisible)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder: (BuildContext context, Widget? child) {
                                  return Stack(
                                    clipBehavior: Clip.hardEdge,
                                    children: <Widget>[
                                      _buildInspectTokensOverlay(),
                                    ],
                                  );
                                },
                              ),
                            ),
                          if (_inlineCompletion != null)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  _buildInlineCompletionOverlay(),
                                ],
                              ),
                            ),
                          // `SuggestWidget` is visible in State.Loading too
                          // (the list is not, so only its `Loading...` body
                          // paints); upstream `showTriggered` is what makes the
                          // widget visible before a model arrives.
                          if (_suggestVisible ||
                              _suggestLoading ||
                              _suggestEmpty)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[_buildSuggestOverlay()],
                              ),
                            ),
                          if (_signatureHelp != null)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  _buildSignatureHelpOverlay(),
                                ],
                              ),
                            ),
                          if (_symbolPickerVisible)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[_buildSymbolPickerOverlay()],
                              ),
                            ),
                          if (_locationPickerVisible)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  _buildLocationPickerOverlay(),
                                ],
                              ),
                            ),
                          if (_codeActionPickerVisible)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  _buildCodeActionPickerOverlay(),
                                ],
                              ),
                            ),
                          if (_codeLensPickerVisible)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  _buildCodeLensPickerOverlay(),
                                ],
                              ),
                            ),
                          if (_lightbulbVisible)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[_buildLightbulbOverlay()],
                              ),
                            ),
                          if (options.rulers.isNotEmpty)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: ListenableBuilder(
                                  listenable: _scroll,
                                  builder:
                                      (BuildContext context, Widget? child) {
                                        return CustomPaint(
                                          key: const ValueKey<String>(
                                            'monaco-rulers',
                                          ),
                                          painter: _RulerPainter(
                                            rulers: options.rulers,
                                            charWidth: _metrics.charWidth,
                                            scrollLeft: _scroll.scrollLeft,
                                            scrollTop: _scroll.scrollTop,
                                            contentHeight:
                                                _scroll.contentHeight,
                                            color: _theme.color(
                                              'editorRuler.foreground',
                                              fallback: _theme.colors.foreground
                                                  .withValues(alpha: 0.14),
                                            ),
                                          ),
                                        );
                                      },
                                ),
                              ),
                            ),
                          if (options.placeholder != null &&
                              options.placeholder!.isNotEmpty &&
                              _controller.value.isEmpty)
                            // `contrib/placeholderText`: an overlay at the
                            // content origin (`contentLeft`,
                            // `getTopForLineNumber(0)` = `padding.top`),
                            // as wide as the content minus the vertical
                            // scrollbar, single-line with ellipsis and
                            // pointer-events none. Font family/size/line
                            // height are the editor's (`_textStyle`), the
                            // colour is `editor.placeholder.foreground`.
                            Positioned(
                              left: 0,
                              top: _viewLayout().lineTop(1),
                              width: math.max(
                                0.0,
                                constraints.maxWidth -
                                    (options.showScrollbars ? 14 : 0),
                              ),
                              child: IgnorePointer(
                                child: Text(
                                  options.placeholder!,
                                  key: const ValueKey<String>(
                                    'monaco-placeholder',
                                  ),
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: _textStyle.copyWith(
                                    color: _theme.color(
                                      'editor.placeholder.foreground',
                                      fallback: _theme.color(
                                        'editorGhostText.foreground',
                                        fallback: _theme.colors.foreground
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          _buildMessageOverlay(constraints),
                          for (final MonacoOverlayWidget overlay
                              in overlayWidgets)
                            Positioned.fill(
                              child: Transform.translate(
                                offset: overlay.offset,
                                child: Align(
                                  alignment: overlay.alignment,
                                  child: KeyedSubtree(
                                    key: ValueKey<String>(overlay.id),
                                    child: Builder(builder: overlay.builder),
                                  ),
                                ),
                              ),
                            ),
                          if ((_inputBridge?.isDeferredComposition ?? false) &&
                              (_inputBridge?.preeditText.isNotEmpty ?? false))
                            Positioned.fill(
                              child: IgnorePointer(
                                child: ListenableBuilder(
                                  listenable: _scroll,
                                  builder: (
                                    BuildContext context,
                                    Widget? child,
                                  ) => _buildPreeditOverlay(),
                                ),
                              ),
                            ),
                          if (_findOptionsWidgetVisible && !_findVisible)
                            Positioned(
                              top: 10,
                              right: 8,
                              child: _buildFindOptionsWidget(),
                            ),
                          if (_gotoLineVisible)
                            Positioned(
                              top: 8,
                              left: 0,
                              right: 0,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: _buildGotoLineBar(),
                              ),
                            ),
                          if (_findGotoMatchVisible)
                            Positioned(
                              top: 8,
                              left: 0,
                              right: 0,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: _buildFindGotoMatchBar(),
                              ),
                            ),
                          if (_renameVisible)
                            Positioned(
                              top: 8,
                              left: 0,
                              right: 0,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: _buildRenameBar(),
                              ),
                            ),
                          if (_workspaceQueryVisible)
                            Positioned(
                              top: 8,
                              left: 0,
                              right: 0,
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: _buildWorkspaceQueryBar(),
                              ),
                            ),
                          _buildFloatingMenu(),
                          if (_contextMenuPosition != null)
                            Positioned.fill(
                              child: Listener(
                                // Upstream hides the context view when
                                // the mouse wheel scrolls the editor
                                // (`ContextMenuController` onMouseWheel).
                                onPointerSignal: (PointerSignalEvent _) {
                                  if (_contextMenuPosition != null) {
                                    _closeContextMenu();
                                  }
                                },
                                child: GestureDetector(
                                  key: const ValueKey<String>(
                                    'monaco-context-menu-barrier',
                                  ),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _closeContextMenu,
                                  onSecondaryTap: _closeContextMenu,
                                ),
                              ),
                            ),
                          if (_quickAccessVisible)
                            Positioned.fill(
                              child: GestureDetector(
                                key: const ValueKey<String>(
                                  'monaco-quick-access-barrier',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _closeQuickAccess(),
                                onSecondaryTap: () => _closeQuickAccess(),
                              ),
                            ),
                          if (_quickAccessVisible) _buildQuickAccessOverlay(),
                          if (_quickAccessVisible &&
                              _quickAccessErrorDialog != null)
                            Positioned.fill(
                              child: Stack(
                                children: <Widget>[
                                  GestureDetector(
                                    key: const ValueKey<String>(
                                      'monaco-quick-command-error-barrier',
                                    ),
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _dismissQuickAccessErrorDialog,
                                    onSecondaryTap:
                                        _dismissQuickAccessErrorDialog,
                                  ),
                                  Align(
                                    alignment: Alignment.center,
                                    child: QuickCommandErrorDialog(
                                      message:
                                          _quickAccessErrorDialog!.message,
                                      detail: _quickAccessErrorDialog!.detail,
                                      focusNode: _quickAccessErrorDialogFocus,
                                      onDismiss: _dismissQuickAccessErrorDialog,
                                      foreground:
                                          _theme.colors.foreground,
                                      background: _widgetBackground,
                                      border: _widgetBorder,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_colorPickerModel != null)
                            Positioned.fill(
                              child: GestureDetector(
                                key: const ValueKey<String>(
                                  'monaco-color-picker-barrier',
                                ),
                                behavior: HitTestBehavior.opaque,
                                onTap: _closeColorPicker,
                                onSecondaryTap: _closeColorPicker,
                              ),
                            ),
                          if (_colorPickerModel != null)
                            Positioned.fill(
                              child: ListenableBuilder(
                                listenable: _scroll,
                                builder:
                                    (BuildContext context, Widget? child) =>
                                        Stack(
                                          children: <Widget>[
                                            _buildColorPickerOverlay(),
                                          ],
                                        ),
                              ),
                            ),
                          _positionedContextMenu(),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (options.minimap)
                // Upstream `mouseTarget.ts` `_hitTestMinimap` classifies a
                // minimap press as `MouseTargetType.SCROLLBAR`. The
                // minimap owns primary-pointer interaction, so its
                // secondary presses are forwarded to the same handler as
                // the scrollbars'.
                Listener(
                  onPointerDown: (PointerDownEvent event) {
                    if ((event.buttons & kSecondaryButton) == 0) return;
                    _showScrollbarContextMenu(event.localPosition);
                  },
                  child: EditorMinimap(
                    document: document,
                    scroll: _scroll,
                    colors: _theme.colors,
                    width: minimapWidth,
                    lineHeight: _metrics.lineHeight,
                    metrics: _metrics,
                    lineHeights: _lineHeights,
                    viewZoneController: _mergedViewZones,
                    viewModel: _viewModel,
                    sectionHeaders: _minimapSectionHeaders(),
                    sectionHeaderFontSize: _sectionHeaderFontSize,
                    sectionHeaderLetterSpacing: _sectionHeaderLetterSpacing,
                  ),
                ),
            ],
          ),
        ),
        _buildFoldControls(glyphWidth: glyphWidth, gutterWidth: gutterWidth),
        if (options.stickyScroll)
          Positioned(
            top: 0,
            left: 0,
            right: minimapWidth,
            // Sticky lines are interactive (click jumps to the line, like
            // Monaco's sticky scroll widget); do not wrap in IgnorePointer.
            child: ListenableBuilder(
              listenable: _scroll,
              builder: (BuildContext context, Widget? child) =>
                  _buildStickyScroll(
                    gutterWidth: gutterWidth,
                    glyphWidth: glyphWidth,
                  ),
            ),
          ),
        if (_unusualPrompt != null)
          Positioned.fill(
            child: _buildUnusualLineTerminatorsDialog(_unusualPrompt!),
          ),
      ],
    );
  }
}

/// One status-bar action of `SuggestWidgetStatus` (`suggestWidgetStatus.ts`):
/// a text-only `ActionBar` item that highlights on hover
/// (`.action-item:hover`) and runs its menu action on tap. The item is a
/// decoration-only entry when [enabled] is false (upstream's "Select" entry
/// has no command and the accept entries share
/// `toggleSuggestionDetails`'s context-key gate).
class _SuggestStatusAction extends StatefulWidget {
  const _SuggestStatusAction({
    super.key,
    required this.label,
    required this.text,
    required this.enabled,
    required this.foreground,
    required this.fontSize,
    required this.onTap,
  });

  final String label;
  final String text;
  final bool enabled;
  final Color foreground;
  final double fontSize;
  final VoidCallback? onTap;

  @override
  State<_SuggestStatusAction> createState() => _SuggestStatusActionState();
}

class _SuggestStatusActionState extends State<_SuggestStatusAction> {
  bool _hovered = false;

  void _run() {
    if (!widget.enabled) return;
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bool highlight = _hovered && widget.enabled;
    return Semantics(
      button: widget.enabled,
      enabled: widget.enabled,
      label: widget.label,
      onTap: widget.enabled ? _run : null,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? _run : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            alignment: Alignment.center,
            decoration: highlight
                ? BoxDecoration(
                    color: widget.foreground.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(3),
                  )
                : null,
            child: Text(
              widget.text,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: widget.foreground,
                fontSize: widget.fontSize,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The little anchor triangle of the inline message (`messageController.css`).
class _MessageArrowPainter extends CustomPainter {
  const _MessageArrowPainter({
    required this.color,
    required this.fill,
    required this.pointsDown,
  });

  final Color color;
  final Color fill;
  final bool pointsDown;

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path();
    if (pointsDown) {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width / 2, size.height)
        ..close();
    } else {
      path
        ..moveTo(0, size.height)
        ..lineTo(size.width, size.height)
        ..lineTo(size.width / 2, 0)
        ..close();
    }
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_MessageArrowPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.fill != fill ||
      oldDelegate.pointsDown != pointsDown;
}

/// Vertical space the editor keeps free above the hover anchor (upstream
/// `ResizableContentWidget.TOP_HEIGHT`).
const double _hoverTopHeight = 30;

/// Vertical space the editor keeps free below the hover anchor (upstream
/// `ResizableContentWidget.BOTTOM_HEIGHT`).
const double _hoverBottomHeight = 24;

/// `hover.css`: `.monaco-hover .hover-row.hover-row-with-copy {
/// padding-right: 20px; }` — the space a row keeps for its copy button.
const double _hoverCopyButtonRowPadding = 20;

/// The hover's vertical placement.
///
/// 1:1: `ResizableContentWidget._findPositionPreference`
/// (`src/vs/editor/contrib/hover/browser/resizableContentWidget.ts`): with
/// `editor.hover.above` (default `true`) the hover is placed above when it fits
/// in the space above the anchor and below otherwise; with `above: false` it
/// is placed below when it fits below and above otherwise.
bool monacoHoverPlacesAbove({
  required bool preferAbove,
  required double widgetHeight,
  required double availableAbove,
  required double availableBelow,
}) {
  final double maxHeightAbove = math.min(availableAbove, widgetHeight);
  final double maxHeightBelow = math.min(availableBelow, widgetHeight);
  final double maxHeight = math.min(
    math.max(maxHeightAbove, maxHeightBelow),
    widgetHeight,
  );
  final double height = math.min(widgetHeight, maxHeight);
  return preferAbove ? height <= maxHeightAbove : height > maxHeightBelow;
}

/// The hover's left-alignment column.
///
/// 1:1: `RenderedContentHover.computeHoverPositions`
/// (`src/vs/editor/contrib/hover/browser/contentHoverRendered.ts`): the primary
/// anchor is the mouse range's start position while `secondaryPositionColumn`
/// is the smallest start column of every hover part that sits completely on
/// the anchor line, clamped to the line's first column. Monaco places the
/// widget so it touches both, so a provider range that starts before the mouse
/// character left-aligns the widget with the range start.
int monacoHoverSecondaryColumn({
  required Position anchor,
  required List<MonacoHoverPart> parts,
  int startColumnBoundary = 1,
}) {
  int secondaryColumn = anchor.column;
  for (final MonacoHoverPart part in parts) {
    final Range? partRange = part.range;
    if (partRange == null) continue;
    final bool onAnchorLine =
        partRange.startLineNumber == anchor.lineNumber &&
        partRange.endLineNumber == anchor.lineNumber;
    if (!onAnchorLine) continue;
    final int minColumn = math.min(secondaryColumn, partRange.startColumn);
    secondaryColumn = math.max(minColumn, startColumnBoundary);
  }
  return secondaryColumn;
}

/// The `innerText`-equivalent of a rendered markdown span tree.
///
/// `markdownHoverParticipant.ts` `getAccessibleContent` / `getCopyContent`
/// read the rendered row element's `innerText`; the port paints the row from
/// [parseMonacoMarkdown], so flattening that same span tree yields the text the
/// user actually sees (link labels, code without backticks, block markers).
String _flattenInlineSpanText(InlineSpan span) {
  if (span is TextSpan) {
    final StringBuffer buffer = StringBuffer(span.text ?? '');
    final List<InlineSpan>? children = span.children;
    if (children != null) {
      for (final InlineSpan child in children) {
        buffer.write(_flattenInlineSpanText(child));
      }
    }
    return buffer.toString();
  }
  return '';
}

/// Positions a [_HoverRowStack] child like CSS `position: absolute` with the
/// given edges (`hover.css` `.hover-copy-button`).
class _HoverRowPositioned extends ParentDataWidget<_HoverRowInnerTextData> {
  const _HoverRowPositioned({
    required this.top,
    required this.right,
    required super.child,
  });

  final double top;
  final double right;

  @override
  void applyParentData(RenderObject renderObject) {
    final Object parentData = renderObject.parentData!;
    if (parentData is! _HoverRowInnerTextData) return;
    parentData
      ..isPositioned = true
      ..top = top
      ..right = right;
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _HoverRowStack;
}

/// The `.hover-row` box of one hover row (`hover.css`
/// `.hover-row.hover-row-with-copy { position: relative }`).
///
/// Upstream's row is a positioned block element, so the centre of its box lies
/// on the `.monaco-hover` widget; the port therefore lays the row out itself
/// instead of letting `Stack` size itself from its children (which would make
/// the widget's hit area depend on its text). The copy button is the row's
/// positioned child (`top: 4; right: 4`), like the absolutely positioned
/// `.hover-copy-button`.
class _HoverRowStack extends MultiChildRenderObjectWidget {
  const _HoverRowStack({
    super.key,
    required this.onInnerText,
    required super.children,
  });

  /// Reports each row's rendered text to the editor state as it paints
  /// (`RenderedMarkdownHoverPart.hoverElement` owns that text upstream).
  final void Function(int index, String innerText) onInnerText;

  @override
  _HoverRowRenderStack createRenderObject(BuildContext context) =>
      _HoverRowRenderStack(onInnerText: onInnerText);

  @override
  void updateRenderObject(
    BuildContext context,
    _HoverRowRenderStack renderObject,
  ) {
    renderObject.onInnerText = onInnerText;
  }
}

class _HoverRowRenderStack extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HoverRowInnerTextData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HoverRowInnerTextData> {
  _HoverRowRenderStack({required this.onInnerText});

  void Function(int index, String innerText) onInnerText;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HoverRowInnerTextData) {
      child.parentData = _HoverRowInnerTextData();
    }
  }

  @override
  void performLayout() {
    Size? size;
    RenderBox? child = firstChild;
    while (child != null) {
      final _HoverRowInnerTextData data =
          child.parentData! as _HoverRowInnerTextData;
      if (!data.isPositioned) {
        child.layout(constraints.loosen(), parentUsesSize: true);
        final Size childSize = child.size;
        size = size == null
            ? childSize
            : Size(
                math.max(size.width, childSize.width),
                math.max(size.height, childSize.height),
              );
        data.offset = Offset.zero;
      }
      child = data.nextSibling;
    }
    size ??= constraints.biggest;
    this.size = constraints.constrain(size);
    // Positioned children resolve against the row's size (the copy button is
    // `Positioned(top: 4, right: 4)` inside it).
    child = firstChild;
    while (child != null) {
      final _HoverRowInnerTextData data =
          child.parentData! as _HoverRowInnerTextData;
      if (data.isPositioned) {
        child.layout(
          BoxConstraints.tightFor(width: data.width, height: data.height),
          parentUsesSize: true,
        );
        final double x =
            data.left ??
            (data.right != null
                ? this.size.width - child.size.width - data.right!
                : 0.0);
        final double y =
            data.top ??
            (data.bottom != null
                ? this.size.height - child.size.height - data.bottom!
                : 0.0);
        data.offset = Offset(x, y);
      }
      child = data.nextSibling;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    RenderBox? child = firstChild;
    while (child != null) {
      final _HoverRowInnerTextData data =
          child.parentData! as _HoverRowInnerTextData;
      if (data.index >= 0) onInnerText(data.index, data.innerText);
      if (child.hasSize) context.paintChild(child, offset + data.offset);
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return defaultHitTestChildren(result, position: position);
  }
}

/// Records the `innerText` of the hover row it wraps for
/// `HoverCopyButton` / `getAccessibleContent`, without changing the row's
/// layout.
///
/// `RenderedMarkdownHoverPart.hoverElement` owns that text upstream; the port
/// has no DOM node, so this `ParentDataWidget` hands the row's flattened span
/// text to the [Stack] it is placed in, which forwards it to the editor state
/// (see `_hoverRowAccessibleContent`).
class _HoverRowInnerText extends ParentDataWidget<_HoverRowInnerTextData> {
  const _HoverRowInnerText({
    required this.index,
    required this.innerText,
    required super.child,
  });

  /// Rendered row index this text belongs to (`_renderedParts` index).
  final int index;

  /// `hoverElement.innerText` equivalent: the row's flattened span text.
  final String innerText;

  @override
  void applyParentData(RenderObject renderObject) {
    final Object parentData = renderObject.parentData!;
    if (parentData is! _HoverRowInnerTextData) return;
    if (parentData.index == index && parentData.innerText == innerText) {
      return;
    }
    parentData.index = index;
    parentData.innerText = innerText;
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _HoverRowStack;
}

class _HoverRowInnerTextData extends ContainerBoxParentData<RenderBox> {
  int index = -1;
  String innerText = '';

  /// Whether this child is the row's absolutely positioned copy button
  /// (`hover.css` `.hover-copy-button { position: absolute; top: 4px;
  /// right: 4px }`).
  bool isPositioned = false;
  double? left;
  double? top;
  double? right;
  double? bottom;
  double? width;
  double? height;
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.rulers,
    required this.charWidth,
    required this.scrollLeft,
    required this.scrollTop,
    required this.contentHeight,
    required this.color,
  });

  final List<int> rulers;
  final double charWidth;
  final double scrollLeft;
  final double scrollTop;
  final double contentHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (charWidth <= 0) return;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final double top = math.max(0, -scrollTop);
    final double bottom = math.min(size.height, contentHeight - scrollTop);
    if (bottom <= top) return;
    for (final int column in rulers) {
      final double x = column * charWidth - scrollLeft;
      if (x < 0 || x > size.width) continue;
      canvas.drawLine(Offset(x, top), Offset(x, bottom), paint);
    }
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      oldDelegate.charWidth != charWidth ||
      oldDelegate.scrollLeft != scrollLeft ||
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.color != color ||
      oldDelegate.rulers != rulers;
}

/// The suggest widget's completion-kind codicon name: upstream
/// `CompletionItemKinds.toIcon(kind)` (`editor/common/languages.ts:424-433`)
/// resolved through its `byKind` table (`languages.ts:390-419`), which
/// `SuggestWidgetRenderer.renderElement` applies with
/// `ThemeIcon.asClassNameArray(...)` (`suggestWidgetRenderer.ts:202`).
/// One case per port `CompletionItemKind`, so a provider's kind always reaches
/// the codicon font (via `Codicon.byName`) instead of a text glyph.
String completionKindCodicon(CompletionItemKind kind) {
  switch (kind) {
    case CompletionItemKind.method:
      return 'symbol-method';
    case CompletionItemKind.function:
      return 'symbol-function';
    case CompletionItemKind.constructor:
      return 'symbol-constructor';
    case CompletionItemKind.field:
      return 'symbol-field';
    case CompletionItemKind.variable:
      return 'symbol-variable';
    case CompletionItemKind.class_:
      return 'symbol-class';
    case CompletionItemKind.interface:
      return 'symbol-interface';
    case CompletionItemKind.module:
      return 'symbol-module';
    case CompletionItemKind.property:
      return 'symbol-property';
    case CompletionItemKind.unit:
      return 'symbol-unit';
    case CompletionItemKind.value:
      return 'symbol-value';
    case CompletionItemKind.enum_:
      return 'symbol-enum';
    case CompletionItemKind.keyword:
      return 'symbol-keyword';
    case CompletionItemKind.snippet:
      return 'symbol-snippet';
    case CompletionItemKind.color:
      return 'symbol-color';
    case CompletionItemKind.file:
      return 'symbol-file';
    case CompletionItemKind.reference:
      return 'symbol-reference';
    case CompletionItemKind.customcolor:
      return 'symbol-customcolor';
    case CompletionItemKind.folder:
      return 'symbol-folder';
    case CompletionItemKind.enumMember:
      return 'symbol-enum-member';
    case CompletionItemKind.constant:
      return 'symbol-constant';
    case CompletionItemKind.struct:
      return 'symbol-struct';
    case CompletionItemKind.event:
      return 'symbol-event';
    case CompletionItemKind.operator:
      return 'symbol-operator';
    case CompletionItemKind.typeParameter:
      return 'symbol-type-parameter';
    case CompletionItemKind.user:
      return 'account';
    case CompletionItemKind.issue:
      return 'issues';
    case CompletionItemKind.tool:
      return 'tools';
    case CompletionItemKind.text:
      return 'symbol-text';
  }
}

// ---------------------------------------------------------------------------
// `Show more` button (upstream `.mtkoverflow`)
// ---------------------------------------------------------------------------

/// Upstream `viewLineRenderer`'s `<span class="mtkoverflow">Show more (…)</span>`
/// as a Flutter widget: the `.mtkoverflow` colours/border/padding, the
/// `cursor: pointer` hover state (and the port's hover underline), the
/// accessible button role (`Semantics(button: true, label:)`) and the click-to
/// expand behaviour (`LongLinesHelper` sets `stopRenderingLineAfter: -1`).
class _InlineShowMoreButton extends StatefulWidget {
  const _InlineShowMoreButton({
    required this.lineNumber,
    required this.suffix,
    required this.width,
    required this.height,
    required this.style,
    required this.textStyle,
    required this.onExpand,
  });

  final int lineNumber;
  final String suffix;
  final double width;
  final double height;
  final OverflowingLineStyle style;
  final TextStyle textStyle;
  final VoidCallback onExpand;

  @override
  State<_InlineShowMoreButton> createState() => _InlineShowMoreButtonState();
}

class _InlineShowMoreButtonState extends State<_InlineShowMoreButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (PointerEnterEvent _) => setState(() => _hovered = true),
      onExit: (PointerExitEvent _) => setState(() => _hovered = false),
      child: GestureDetector(
        key: ValueKey<String>('monaco-show-more-${widget.lineNumber}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onExpand,
        child: Semantics(
          button: true,
          label: widget.suffix,
          child: Container(
            width: widget.width,
            height: widget.height,
            padding: const EdgeInsets.symmetric(
              horizontal: kOverflowingLinePadding,
            ),
            decoration: BoxDecoration(
              color: widget.style.backgroundFor(hovered: _hovered),
              border: Border.all(
                color: widget.style.border,
                width: kOverflowingLineBorderWidth,
              ),
              borderRadius: BorderRadius.circular(kOverflowingLineBorderRadius),
            ),
            alignment: Alignment.centerLeft,
            child: Text(
              widget.suffix,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              style: widget.textStyle.copyWith(
                color: widget.style.foreground,
                decoration: widget.style.decorationFor(hovered: _hovered),
                decorationColor: widget.style.foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Inline progress widget (`contrib/inlineProgress`)
// ---------------------------------------------------------------------------

/// Upstream `InlineProgressWidget` (`ContentWidget`): a click-to-cancel button
/// rendering the codicon `loading` spinner and, while hovered, the codicon
/// `close` (the theme icon `x` set through
/// `--vscode-icon-x-content`) at 90% instead of the normal 80% size with the
/// spin animation stopped (`.inline-progress-widget:hover .icon`).
class _InlineProgressButton extends StatefulWidget {
  const _InlineProgressButton({
    required this.managerId,
    required this.title,
    required this.lineHeight,
    required this.color,
    required this.onCancel,
  });

  /// The manager's `typeId`; the widget key is
  /// `monaco-inline-progress-<managerId>`.
  final String managerId;

  /// Tooltip / `role=button` label (upstream `domNode.title`).
  final String title;

  /// The editor's line height in device-independent pixels.
  final double lineHeight;

  /// Spinner colour (`progressBar.background`, upstream inherits the editor
  /// foreground through the codicon font).
  final Color color;

  final VoidCallback onCancel;

  @override
  State<_InlineProgressButton> createState() => _InlineProgressButtonState();
}

class _InlineProgressButtonState extends State<_InlineProgressButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final double iconSize = inlineProgressIconSize(
      widget.lineHeight,
      hovered: _hovered,
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (PointerEnterEvent _) => setState(() => _hovered = true),
      onExit: (PointerExitEvent _) => setState(() => _hovered = false),
      child: Tooltip(
        message: widget.title,
        child: GestureDetector(
          key: ValueKey<String>('monaco-inline-progress-${widget.managerId}'),
          behavior: HitTestBehavior.opaque,
          onTap: widget.onCancel,
          child: Semantics(
            button: true,
            label: widget.title,
            child: SizedBox(
              width: inlineProgressWidgetWidth(widget.lineHeight),
              height: inlineProgressWidgetHeight(widget.lineHeight),
              child: Center(
                child: CodiconIcon.byName(
                  _hovered ? inlineProgressHoverCodicon : inlineProgressCodicon,
                  size: iconSize,
                  color: widget.color,
                  modifier: _hovered
                      ? CodiconModifier.none
                      : const CodiconModifier.spin(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
