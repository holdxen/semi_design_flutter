// A read-only code viewer built on the engine.
//
// Scope of this file, deliberately: **display only**. No IME, no keyboard, no
// editing. Decoration *backgrounds* are supported (the diff editor feeds them
// in); decoration APIs that need editing hooks arrive with the input phase.
//
// What it adds on top of `MonacoEditorView`:
//   * a line-number gutter (Monaco's `LineNumbersOverlay`), which the layer stack
//     does not cover because it lives in the margin, not the content;
//   * `text` + `languageId` as the public surface, so a caller never touches a
//     `Document`;
//   * optional line count capping, so a caller cannot accidentally hand it a
//     multi-megabyte string without noticing.
//
// Reference: `ViewLines` (content) + `Margin`/`LineNumbersOverlay` (gutter).

import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/widgets.dart';

import 'lib_text_metrics.dart';
import 'editor_gutter.dart';
import 'editor_line_metrics.dart';
import 'editor_decoration.dart';
import 'editor_scroll_state.dart';
import 'editor_scrollbar.dart' show ScrollbarVisibility;
import 'font_family.dart';
import 'line_heights.dart';
import 'upstream_theme_colors.dart';
import 'view_zones.dart';
import 'bracket_pair_colorizer.dart';
import 'layers/background_layer.dart';
import 'monaco_editor_view.dart';
import 'monaco_builtin_themes.dart' show MonacoThemes;
import 'syntax_highlighter.dart';
import '../textbuffer/folding_model.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/selection.dart';
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../input/flutter_clipboard.dart';
import '../theme/monaco_theme_service.dart';
import 'text_model.dart';
import 'view_model.dart';
import '../textbuffer/document.dart';

/// A read-only, scrollable code viewer.
///
/// Usage:
/// ```dart
/// const SemiCodeView(
///   text: 'void main() {\n  print("hi");\n}',
///   languageId: 'dart',
/// )
/// ```
class SemiCodeView extends StatefulWidget {
  const SemiCodeView({
    super.key,
    required this.text,
    this.languageId = 'plaintext',
    this.fontSize,
    this.lineHeight,
    this.paddingTop = 0,
    this.paddingBottom = 0,
    this.fontFamily,
    this.showLineNumbers = true,
    this.showIndentGuides = true,
    this.showCurrentLine = true,
    this.renderLineHighlightOnlyWhenFocus = false,
    this.showScrollbars = true,
    this.verticalScrollbarVisibility = ScrollbarVisibility.auto,
    this.horizontalScrollbarVisibility = ScrollbarVisibility.auto,
    this.scrollBeyondLastLine = true,
    this.ignoreHorizontalScrollbarInContentHeight = false,
    this.bracketPairColorization = false,
    this.decorations = const <EditorDecoration>[],
    this.theme,
    this.lineNumberPadding = 12,
    this.lineDecorationsWidth = 10,
    this.minGutterWidth = 40,
    this.scrollState,
    this.lineHeights,
    this.viewZoneController,
    this.semanticLabel,
    this.mouseStyle = EditorMouseStyle.text,
    this.highlighter,
    this.folds = const <FoldingRegion>[],
    this.foldingModel,
    this.wrapColumn = 0,
    this.showCaret = true,
    this.initialCaret,
    this.onCaretChanged,
    this.onSelectionChanged,
    this.zoomLevel = 0,
    this.mouseWheelZoom = false,
  });

  /// The document text. Rendered verbatim; no re-indentation.
  final String text;

  /// Shown in the semantics label and reserved for tokenization.
  final String languageId;

  /// Font size in logical pixels.
  final double? fontSize;

  /// `editor.lineHeight`: `0`/null selects the platform golden ratio.
  final double? lineHeight;

  /// `editor.padding.top` in logical pixels.
  final double paddingTop;

  /// `editor.padding.bottom` in logical pixels.
  final double paddingBottom;

  /// `editor.fontFamily`; defaults to the platform monospace family.
  final String? fontFamily;

  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showCurrentLine;

  /// 1:1: `editor.renderLineHighlightOnlyWhenFocus` (default `false`).
  ///
  /// When true, the current-line content highlight is painted only while the
  /// viewer is focused (`AbstractLineHighlightOverlay._shouldRenderInContent`'s
  /// `!onlyWhenFocus || _focused`, `currentLineHighlight.ts:191-198`).
  /// Forwarded to [MonacoEditorView.renderLineHighlightOnlyWhenFocus], which
  /// feeds `EditorCurrentLineLayer.renderOnFocus` and repaints on focus change.
  final bool renderLineHighlightOnlyWhenFocus;

  /// Whether the editor draws overlay scrollbars on its right and bottom edges.
  final bool showScrollbars;

  /// 1:1: `editor.scrollbar.vertical` / `.horizontal` (`ScrollbarVisibility`).
  final ScrollbarVisibility verticalScrollbarVisibility;
  final ScrollbarVisibility horizontalScrollbarVisibility;

  /// 1:1: `editor.scrollBeyondLastLine`。允许滚动超过最后一行，把文本滚到视口之外，
  /// 末行可到达顶部并在下方留白（Monaco 默认开启）。
  final bool scrollBeyondLastLine;

  /// 1:1: `editor.scrollbar.ignoreHorizontalScrollbarInContentHeight`.
  ///
  /// 默认 false：横向滚动条可见时会把自身高度计入内容高度（`scrollBeyondLastLine`
  /// 关闭时），使最后一行可以滚到横条上方；设为 true 则不计入。
  final bool ignoreHorizontalScrollbarInContentHeight;

  /// 1:1: `editor.bracketPairColorization.enabled`。按嵌套深度给括号对着色
  /// （rainbow brackets）。默认关闭；示例页可开启。
  final bool bracketPairColorization;

  /// Decoration backgrounds painted under the glyphs (diff highlights, etc.).
  final List<EditorDecoration> decorations;

  final SemiCodeTheme? theme;

  /// Historical gap field. The gutter's trailing strip now follows upstream
  /// `lineDecorationsWidth` (+16 folding column) computed by the state rather
  /// than `lineNumberPadding * 2 + 2`.
  final double lineNumberPadding;

  /// `editor.lineDecorationsWidth` (`editorOptions.ts:3446-3470`), default `10`.
  ///
  /// Accepts the same inputs as `MonacoEditorOptions.lineDecorationsWidth`
  /// (pixels such as `20` or `'20px'`, or `'Nch'` multiples). Together with
  /// the folding column (`+16` when folding is shown) it forms the trailing
  /// margin column reserved before the code (`editorOptions.ts:3050-3053,
  /// 3066-3069`).
  final Object lineDecorationsWidth;

  /// Gutter width floor, so 1-digit files do not look cramped.
  ///
  /// 1:1: `editor.lineNumbersMinChars`'s effect.
  final double minGutterWidth;

  /// External scroll state, for hosts that need to observe or drive scrolling.
  final EditorScrollState? scrollState;

  /// Optional custom row heights (WP3 P2) shared with the gutter and view.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3/P4) shared with the gutter and view.
  final ViewZoneController? viewZoneController;

  /// Accessibility label; defaults to `'${lineCount} lines of $languageId'`.
  final String? semanticLabel;

  /// Pointer style over the content.
  ///
  /// 1:1: `editor.mouseStyle`. Defaults to the I-beam a text field uses, which is
  /// what Monaco shows over its content.
  final EditorMouseStyle mouseStyle;

  /// Optional syntax highlighter.
  ///
  /// This widget does not build one: doing so needs a grammar, a theme and a regex
  /// engine, and a viewer that pulls in ~6k lines of tokenizer to render a log file
  /// would be the wrong default. A caller who wants highlighting creates a
  /// `SyntaxHighlighter` (see `textmate_code_theme.dart`) and passes it here.
  ///
  /// Ownership stays with the caller: the same highlighter may serve several views.
  /// When the text changes, the view invalidates it from the first line — an edit
  /// anywhere can change tokenization below it.
  final SyntaxHighlighter? highlighter;

  /// Collapsed fold regions, in **model** coordinates.
  ///
  /// A collapsed region keeps its first line visible and hides the rest, the way
  /// Monaco's folding does. Empty by default, so a caller pays nothing for the feature
  /// until it is used.
  ///
  /// These are static: a caller who edits the document should pass [foldingModel]
  /// instead, because a plain line range does not follow an insertion above it.
  final List<FoldingRegion> folds;

  /// A tracked folding model, which is the right choice when the document is editable.
  ///
  /// Takes precedence over [folds]: its regions are tracked decorations, so they move
  /// with the text instead of pointing at whatever line happens to be there now. The view
  /// re-reads it on every build, so collapsing a fold through the model is picked up
  /// without any explicit notification.
  final FoldingModel? foldingModel;

  /// Whether the viewer draws a caret and enables keyboard interaction.
  ///
  /// Monaco always draws one, focused or not, on a read-only editor; this defaults to
  /// true for the same reason. Hidden when [showCaret] is false, which is what a
  /// "plain text display" use wants.
  final bool showCaret;

  /// Initial caret position. Defaults to `(1, 1)`.
  final Position? initialCaret;

  /// Called when the user clicks to move the caret.
  ///
  /// The position is in **model** coordinates even when folding or wrapping is active, so
  /// a host can store it without knowing about the projection.
  final ValueChanged<Position>? onCaretChanged;

  /// Called when the selection changes: Shift+arrow, or a drag across text.
  ///
  /// The range is normalised and in model coordinates. Null means the selection collapsed.
  final ValueChanged<Range?>? onSelectionChanged;

  /// `editor.zoomLevel` for the read-only viewer (effective font size is
  /// `fontSize * (1 + zoomLevel * 0.1)`).
  final int zoomLevel;

  /// Whether Ctrl/Cmd+wheel zooms the viewer.
  final bool mouseWheelZoom;

  /// Wrap column in characters; `0` disables wrapping.
  ///
  /// Monaco derives this from the viewport width and the measured character width; a
  /// viewer is better served by an explicit value because its width is the caller's
  /// decision, not the document's.
  final int wrapColumn;

  /// Number of live `MonacoThemeService` listeners owned by mounted viewers.
  ///
  /// `MonacoThemeService` keeps its listener list private, so this lets tests
  /// assert that mounting, updating and disposing a viewer neither leaks nor
  /// duplicates a subscription.
  @visibleForTesting
  static int debugColorMapOverrideListenerCount = 0;

  @override
  State<SemiCodeView> createState() => _SemiCodeViewState();
}

class _SemiCodeViewState extends State<SemiCodeView> {
  late MonacoEditorController _controller;
  Document get _document => _controller.model;
  late EditorLineMetrics _metrics;
  late TextStyle _textStyle;

  /// The caret, in model coordinates.
  late Position _caret;
  int _zoomLevel = 0;

  /// The projection into view lines.
  ///
  /// Always created, even with no folds and no wrap: the identity projection is O(lines)
  /// and it keeps one code path. The viewport still has a cheaper model-space path for
  /// callers that pass no `SemiCodeView`.
  late ViewModel _viewModel;

  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  /// Whole-editor pointer-over flag for the scrollbar auto-reveal: the
  /// line-number gutter is a sibling of `MonacoEditorView` here, whereas
  /// upstream's hover node includes it.
  final ValueNotifier<bool> _scrollbarHover = ValueNotifier<bool>(false);

  /// 括号着色器；仅在 `bracketPairColorization` 开启时非空。
  BracketColorizer? _bracketColorizer;

  /// `MonacoThemeService` listener: the standalone-global colour-map override
  /// (`standaloneThemeService.ts:237,260,337-340`) is not part of the token
  /// theme the caller's highlighter was compiled from, so the viewer has to
  /// push it onto that highlighter and repaint when it changes.
  void Function()? _colorMapOverrideListener;

  /// The highlighter's own retheme notifier
  /// ([SyntaxHighlighter.themeListenable]), when it exposes one.
  Listenable? _highlighterThemeListenable;

  void _syncBracketColorizer() {
    if (widget.bracketPairColorization) {
      _bracketColorizer ??= BracketColorizer();
      _bracketColorizer!.independentColorPoolPerBracketType =
          _editorOptions().independentColorPoolPerBracketType;
    } else {
      _bracketColorizer = null;
    }
  }

  @override
  void initState() {
    super.initState();
    MonacoThemes.current.addListener(_onGlobalThemeChanged);
    _attachColorMapOverrideListener();
    _attachHighlighterThemeListener();
    // A viewer mounted while an override is active must paint it from the
    // first frame: install it before the first build reads the highlighter.
    _applyColorMapOverrideToHighlighter();
    _caret = widget.initialCaret ?? const Position(1, 1);
    _zoomLevel = widget.zoomLevel.clamp(-5, 20);
    _syncBracketColorizer();
    _createController();
    _measureMetrics();
    _clampCaret();
    _syncControllerSelectionCollapsed();
    _rebuildViewModel();
  }

  /// Maps the viewer's historical widget fields onto the shared options type.
  MonacoEditorOptions _editorOptions() => MonacoEditorOptions(
    readOnly: true,
    fontSize: widget.fontSize,
    lineHeight: widget.lineHeight ?? 0,
    fontFamily: widget.fontFamily ?? MonacoEditorOptions.defaults.fontFamily,
    wordWrap: widget.wrapColumn > 0
        ? MonacoWordWrap.wordWrapColumn
        : MonacoWordWrap.off,
    wordWrapColumn: widget.wrapColumn > 0 ? widget.wrapColumn : 80,
    scrollBeyondLastLine: widget.scrollBeyondLastLine,
    lineNumbers: widget.showLineNumbers,
    lineDecorationsWidth: widget.lineDecorationsWidth,
    showIndentGuides: widget.showIndentGuides,
    showCurrentLine: widget.showCurrentLine,
    renderLineHighlightOnlyWhenFocus: widget.renderLineHighlightOnlyWhenFocus,
    showScrollbars: widget.showScrollbars,
    bracketPairColorization: widget.bracketPairColorization,
    zoomLevel: _zoomLevel,
    mouseWheelZoom: widget.mouseWheelZoom,
  );

  void _syncControllerSelectionCollapsed() {
    _controller.setSelections(<Selection>[Selection.collapsed(_caret)]);
  }

  @override
  void didUpdateWidget(SemiCodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomLevel != widget.zoomLevel) {
      _zoomLevel = widget.zoomLevel.clamp(-5, 20);
    }

    if (!identical(oldWidget.highlighter, widget.highlighter)) {
      // The caller may hand the viewer a new highlighter at runtime: its own
      // retheme notification must replace the old subscription, and it must be
      // moved onto the active override before it is first painted (otherwise
      // its own table would win for a frame and the shared cache would be
      // rebuilt twice).
      _attachHighlighterThemeListener();
      _applyColorMapOverrideToHighlighter();
    }

    final bool textChanged = oldWidget.text != widget.text;
    final bool styleChanged =
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.lineHeight != widget.lineHeight ||
        oldWidget.fontFamily != widget.fontFamily ||
        oldWidget.zoomLevel != widget.zoomLevel ||
        oldWidget.theme != widget.theme;

    if (textChanged) {
      // Edit the existing document instead of rebuilding it: decorations,
      // folding ranges, the ViewModel cache and undo history all survive. The
      // viewer still invalidates the highlighter wholesale (as it did before)
      // so cross-line TextMate state cannot go stale.
      // The caret came from the old document's coordinates. Capture it before
      // applying the text: the controller's selection event may overwrite
      // `_caret` via `_onCaretMoved` while the edit is applied.
      final Position previousCaret = _caret;
      _controller.value = widget.text;
      // The document changed wholesale, so no cached line state is trustworthy.
      widget.highlighter?.invalidateAll();
      _bracketColorizer?.invalidateAll();
      // Clamp the old caret against the new document and collapse the
      // selection, matching the viewer's previous re-seeding behaviour.
      _caret = _clampPosition(previousCaret);
      _syncControllerSelectionCollapsed();
    } else if (styleChanged) {
      _measureMetrics();
    }

    if (oldWidget.initialCaret != widget.initialCaret &&
        widget.initialCaret != null) {
      _caret = widget.initialCaret!;
      _clampCaret();
      // An externally moved caret does re-seed: the host asked for it.
      _syncControllerSelectionCollapsed();
    }

    if (oldWidget.languageId != widget.languageId) {
      _controller.languageId = widget.languageId;
    }
    _controller.options = _editorOptions();

    final bool projectionChanged =
        !_sameFolds(oldWidget.folds, widget.folds) ||
        oldWidget.wrapColumn != widget.wrapColumn ||
        !identical(oldWidget.foldingModel, widget.foldingModel);
    if (projectionChanged) _applyProjectionSettings();
    if (!identical(oldWidget.foldingModel, widget.foldingModel)) {
      _lastCollapsed = const <FoldingRegion>[];
    }

    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      _ownedScroll?.dispose();
      _ownedScroll = null;
    }

    // The flag can be toggled at runtime; create or drop the colorizer accordingly.
    if (oldWidget.bracketPairColorization != widget.bracketPairColorization) {
      _syncBracketColorizer();
    }
  }

  @override
  void dispose() {
    _detachColorMapOverrideListener();
    _detachHighlighterThemeListener();
    MonacoThemes.current.removeListener(_onGlobalThemeChanged);
    _controller.attachViewModel(null);
    _viewModel.dispose();
    _controller.dispose();
    _ownedScroll?.dispose();
    _scrollbarHover.dispose();
    super.dispose();
  }

  SemiCodeTheme get _theme =>
      widget.theme ?? MonacoThemes.currentTheme.semiTheme;

  /// Subscribes to the standalone-global colour-map override
  /// ([MonacoThemeService], the port's `StandaloneThemeService._colorMapOverride`,
  /// `standaloneThemeService.ts:237,260,337-340`).
  void _attachColorMapOverrideListener() {
    if (_colorMapOverrideListener != null) return;
    void listener() {
      if (!mounted) return;
      _onColorMapOverrideChanged();
    }

    _colorMapOverrideListener = listener;
    SemiCodeView.debugColorMapOverrideListenerCount++;
    MonacoThemeService.addListener(listener);
  }

  void _detachColorMapOverrideListener() {
    final void Function()? listener = _colorMapOverrideListener;
    if (listener != null) {
      MonacoThemeService.removeListener(listener);
      SemiCodeView.debugColorMapOverrideListenerCount--;
    }
    _colorMapOverrideListener = null;
  }

  /// Installs `MonacoThemeService.colorMapOverride` as the highlighter's
  /// override layer (clearing it when no override is active). This mirrors
  /// `standaloneThemeService.ts:404`, which prefers `_colorMapOverride` over
  /// `this._theme.tokenTheme.getColorMap()`. The highlighter keeps its own
  /// theme table underneath, so a later clear restores it.
  ///
  /// The real [SyntaxHighlighter] follows the standalone-global override
  /// lazily ([StandaloneColorMapOverrideFollower]): it reads the same
  /// `MonacoThemeService.colorMapOverride` on every span read, so a clear
  /// performed after this viewer is disposed still restores the theme table
  /// and drops the stale cache without waiting for a remount (the viewer has
  /// no `Monaco` facade/registry to re-push the table). The provider closure
  /// captures no view state; upstream's `_colorMapOverride` is
  /// standalone-global and outlives the viewer (`standaloneThemeService.ts:237,
  /// 337-340`).
  void _applyColorMapOverrideToHighlighter() {
    final SyntaxHighlighter? highlighter = widget.highlighter;
    if (highlighter == null) return;
    highlighter.followStandaloneColorMapOverride(
      _readStandaloneColorMapOverride,
    );
  }

  /// Reads the standalone-global colour-map override for the highlighter's
  /// lazy follower. A static tear-off: it captures no viewer/state, so leaving
  /// it installed on a shared, detached highlighter cannot keep the view alive
  /// or observe disposed state.
  static List<String?>? _readStandaloneColorMapOverride() =>
      MonacoThemeService.colorMapOverride;

  /// The standalone-global override changed (`setColorMapOverride` /
  /// `monaco.languages.setColorMap` / its clear).
  ///
  /// The viewer renders from the caller-owned highlighter only and has no
  /// `Monaco` facade or tokenization registry of its own (unlike
  /// `SemiCodeEditor`), so there is nothing else to mirror: move the
  /// highlighter to the effective table (`standaloneThemeService.ts:404`) and
  /// repaint. A clear restores the highlighter's own table — for a
  /// non-following custom highlighter that is its own theme, not the global
  /// one.
  void _onColorMapOverrideChanged() {
    _applyColorMapOverrideToHighlighter();
    // Rebuild whenever this view paints with a highlighter, even when the
    // highlighter's effective table was already up to date: two viewers may
    // share one highlighter, and the first listener installs the override
    // (dropping the shared cache) while the second still has already-built
    // rows holding the previous spans. The rebuild re-reads them.
    if (widget.highlighter != null) setState(() {});
  }

  /// Subscribes to the owning TextMate theme's retheme notification, when the
  /// caller's highlighter exposes one ([SyntaxHighlighter.themeListenable]).
  void _attachHighlighterThemeListener() {
    final Listenable? listenable = widget.highlighter?.themeListenable;
    if (identical(_highlighterThemeListenable, listenable)) return;
    _detachHighlighterThemeListener();
    if (listenable == null) return;
    _highlighterThemeListenable = listenable;
    listenable.addListener(_onHighlighterThemeChanged);
  }

  void _detachHighlighterThemeListener() {
    final Listenable? listenable = _highlighterThemeListenable;
    if (listenable != null) {
      listenable.removeListener(_onHighlighterThemeChanged);
    }
    _highlighterThemeListenable = null;
  }

  /// The highlighter's owner rethemed it in place
  /// (`TextMateCodeTheme._applyMonacoTheme` -> `SyntaxHighlighter.retheme`):
  /// re-assert the override layer (a custom retheme path must not drop the
  /// standalone-global override, `standaloneThemeService.ts:404`) and repaint.
  /// This is also what refreshes a theme-following highlighter when the viewer
  /// was given its own chrome [SemiCodeView.theme], in which case
  /// [_onGlobalThemeChanged] returns before rebuilding.
  void _onHighlighterThemeChanged() {
    if (!mounted) return;
    _applyColorMapOverrideToHighlighter();
    if (widget.highlighter != null) setState(() {});
  }

  void _onGlobalThemeChanged() {
    if (!mounted) return;
    // Re-assert the override (if any) before deciding whether to rebuild: a
    // theme switch keeps `_colorMapOverride` (`standaloneThemeService.ts:404`).
    // A theme-following highlighter has rethemed itself (or will notify
    // through `themeListenable`, which also repaints); a non-following custom
    // highlighter keeps its own table after the global switch.
    _applyColorMapOverrideToHighlighter();
    if (widget.theme != null) return;
    _measureMetrics();
    setState(() {});
  }

  static bool _sameFolds(List<FoldingRegion> a, List<FoldingRegion> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _createController() {
    _controller = MonacoEditorController(
      text: widget.text,
      languageId: widget.languageId,
      options: _editorOptions(),
      clipboard: const FlutterMonacoClipboard(),
    );
  }

  /// Keeps the caret inside the document after the text changed.
  ///
  /// A caret left at a line that no longer exists would be drawn off-screen and would
  /// report a position the model rejects, so it is clamped rather than trusted.
  void _clampCaret() {
    _caret = _clampPosition(_caret);
  }

  Position _clampPosition(Position position) {
    final int lineCount = _document.getLineCount();
    final int line = position.lineNumber.clamp(1, lineCount);
    final int column = position.column.clamp(
      1,
      _document.getLineMaxColumn(line),
    );
    return Position(line, column);
  }

  /// (Re)creates the view model for the current document.
  ///
  /// The previous one holds a content listener on the document it wrapped, so it must
  /// be disposed before its document — otherwise a stale listener fires on a disposed
  /// buffer.
  void _rebuildViewModel() {
    _viewModel = ViewModel(TextModel.wrap(_document));
    _applyProjectionSettings();
    _controller.attachViewModel(_viewModel);
  }

  /// Pushes folding and wrapping settings into the view model.
  void _applyProjectionSettings() {
    // A tracked model wins over the static list: it is the only source that stays
    // correct across edits.
    final FoldingModel? model = widget.foldingModel;
    final Iterable<FoldingRegion> collapsed;
    if (model != null) {
      collapsed = model.collapsedRegions();
    } else {
      // The static list is documented as "collapsed regions", so its entries are taken
      // as collapsed regardless of the flag. That keeps `folds:` usable without the
      // caller having to write `isCollapsed: true` on every entry — and `FoldingRegion`
      // defaults the flag to false, so requiring it would be a trap.
      collapsed = <FoldingRegion>[
        for (final FoldingRegion r in widget.folds)
          FoldingRegion(
            startLine: r.startLine,
            endLine: r.endLine,
            isCollapsed: true,
          ),
      ];
    }
    _viewModel
      ..setCollapsedRegions(collapsed)
      ..setWrapColumn(widget.wrapColumn);
  }

  /// Moves the caret, reporting the model position to the host.
  void _onCaretMoved(Position position) {
    final int line = position.lineNumber.clamp(1, _document.getLineCount());
    final int column = position.column.clamp(
      1,
      _document.getLineMaxColumn(line),
    );
    final Position next = Position(line, column);
    if (next == _caret) return;
    setState(() => _caret = next);
    widget.onCaretChanged?.call(next);
  }

  /// Re-reads the folding source, if any, and rebuilds the projection when it changed.
  ///
  /// Called on each build because a `FoldingModel` has no change notification for
  /// collapsed-state flips: they are view state it stores itself. Comparing the
  /// projection settings is cheap and keeps the widget from needing a subscription.
  void _syncFolding() {
    final FoldingModel? model = widget.foldingModel;
    if (model == null) return;
    final List<FoldingRegion> collapsed = model.collapsedRegions();
    if (_lastCollapsed.length == collapsed.length &&
        _sameFolds(_lastCollapsed, collapsed)) {
      return;
    }
    _lastCollapsed = collapsed;
    _applyProjectionSettings();
  }

  List<FoldingRegion> _lastCollapsed = const <FoldingRegion>[];

  void _measureMetrics() {
    // One font description, used for both rendering and measurement.
    //
    // These used to be written out twice and they disagreed: the rows rendered with
    // `fontFamily ?? 'monospace'` plus a monospace fallback list, while the measurement was
    // handed the raw `fontFamily` (often null) and no fallback — so it measured the ambient
    // proportional font. `charWidth` then described a different typeface than the glyphs, and
    // every `charWidth * column` the layers computed drifted from what was drawn: selection
    // rectangles came out short on the right and shifted on some words.
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(
          widget.fontFamily ?? MonacoEditorOptions.defaults.fontFamily,
        );
    final String family = resolved.family;
    final List<String>? fallback = resolved.fallback.isEmpty
        ? null
        : resolved.fallback;
    final double baseFontSize =
        widget.fontSize ?? MonacoEditorOptions.defaults.fontSize;
    final double zoomMultiplier = 1 + _zoomLevel * 0.1;
    final double fontSize = baseFontSize * zoomMultiplier;

    // The host must measure because only Flutter knows the font. A `TextPainter`
    // on a representative string is what Monaco's font-measurement pass does.
    final double charWidth = measureCharWidth(
      fontSize: fontSize,
      fontFamily: family,
      fontFamilyFallback: fallback,
    );

    _metrics = EditorLineMetrics.resolve(
      fontSize: baseFontSize,
      lineHeight: widget.lineHeight,
      measuredCharWidth: charWidth,
      zoomLevelMultiplier: zoomMultiplier,
      paddingTop: widget.paddingTop,
      paddingBottom: widget.paddingBottom,
    );

    _textStyle = TextStyle(
      fontFamily: family,
      fontFamilyFallback: fallback,
      fontSize: _metrics.fontSize,
      height: _metrics.lineHeight / _metrics.fontSize,
      color: _theme.colors.foreground,
    );
  }

  /// 1:1: `LineNumbersOverlay`'s digits-based width plus upstream's
  /// `lineDecorationsWidth` column.
  ///
  /// `max(minGutterWidth, max(digits, 5) * maxDigitWidth + lineDecorationsWidth)`
  /// where `lineDecorationsWidth` already includes the 16px folding column when
  /// shown (`editorOptions.ts:3050-3059, 3066-3069`). With the default
  /// `lineDecorationsWidth: 10` and default folding shown that trailing column
  /// is 26px (`10 + 16`), matching the viewer's historical default layout.
  double _gutterWidth() {
    final int digits = _document.getLineCount().toString().length;
    final int digitCount = digits < 5 ? 5 : digits;
    final ({String family, List<String> fallback}) resolved =
        resolveMonacoFontFamily(
          widget.fontFamily ?? MonacoEditorOptions.defaults.fontFamily,
        );
    final double fontSize =
        (widget.fontSize ?? MonacoEditorOptions.defaults.fontSize) *
        (1 + _zoomLevel * 0.1);
    // Same font description as the rows: the gutter is sized from digit advances, and a
    // mismatch would misalign the numbers against the text.
    final double perDigit = measureDigitWidth(
      fontSize: fontSize,
      fontFamily: resolved.family,
      fontFamilyFallback: resolved.fallback.isEmpty ? null : resolved.fallback,
    );
    final double width = digitCount * perDigit + _lineDecorationsColumnWidth();
    return width < widget.minGutterWidth ? widget.minGutterWidth : width;
  }

  /// Upstream `EditorLayoutInfoComputer` `lineDecorationsWidth` in `layoutInfo`
  /// (`editorOptions.ts:3050-3053, 3139`): the configured
  /// `lineDecorationsWidth` resolved against the measured `_metrics.charWidth`
  /// (live font and zoom, `editorOptions.ts:3446-3470`), plus 16 when
  /// `folding && showFoldingControls !== 'never'`.
  ///
  /// Upstream reserves this lane between `decorationsLeft` and `contentLeft`
  /// regardless of `lineNumbers` (`editorOptions.ts:3066-3069`), so
  /// `SemiCodeView` uses it for both the line-number gutter's trailing padding
  /// and the reserved strip when `showLineNumbers` is false.
  double _lineDecorationsColumnWidth() {
    final MonacoEditorOptions options = _controller.options;
    final double baseWidth = options
        .lineDecorationsWidthInPixels(_metrics.charWidth)
        .toDouble();
    return baseWidth +
        (options.folding &&
                options.showFoldingControls != MonacoShowFoldingControls.never
            ? 16
            : 0);
  }

  void _zoomBy(double steps) {
    final int next = (_zoomLevel + steps.round()).clamp(-5, 20);
    if (next == _zoomLevel) return;
    setState(() {
      _zoomLevel = next;
      _measureMetrics();
      _controller.options = _editorOptions();
    });
  }

  /// The one `mouseWheelZoom` gesture accumulator of this viewer.
  ///
  /// Upstream keeps the gesture in a single closure on the view node
  /// (`mouseHandler.ts:144-147`), and the content and the line-number gutter
  /// both reach that node, so the port shares one instance between
  /// `MonacoEditorView` and `EditorLineNumberGutter` here (see
  /// [EditorWheelZoomGesture] — a wheel that starts over the gutter and
  /// continues over the content keeps accumulating).
  final EditorWheelZoomGesture _zoomWheelGesture = EditorWheelZoomGesture();

  /// The `mouseWheelZoom` claim for a wheel over the gutter, whose signal
  /// never enters `MonacoEditorView` (the gutter is a sibling in the `Row`).
  ///
  /// Returns true when the signal was consumed for zoom and the caller must
  /// skip its scroll half; false (including when `mouseWheelZoom` is off) also
  /// drops any partial gesture, exactly like the view's own handler.
  /// 1:1: the zoom half of the single view-node wheel listener
  /// (`mouseHandler.ts:149-188`, gated at `:152`), which the gutter reaches
  /// with no listener of its own.
  bool _handleZoomWheelSignal(PointerSignalEvent event) =>
      _zoomWheelGesture.handleWheelSignal(
        event,
        zoomStep: widget.mouseWheelZoom ? _zoomBy : null,
      );

  @override
  Widget build(BuildContext context) {
    // A tracked folding model can change without notifying (collapsed flags are its own
    // view state), so it is re-read here rather than subscribed to.
    _syncFolding();

    final double gutterWidth = _gutterWidth();
    final double lineDecorationsColumnWidth = _lineDecorationsColumnWidth();

    return Semantics(
      label:
          widget.semanticLabel ??
          '${_document.getLineCount()} lines of ${widget.languageId}',
      child: MouseRegion(
        // Whole-editor hover (gutter included) drives the scrollbar auto-reveal,
        // matching upstream's `listenOnDomNode` = the view DOM node.
        onEnter: (_) => _scrollbarHover.value = true,
        onExit: (_) => _scrollbarHover.value = false,
        // Upstream listens to DOM `mouseover`, which fires on every move
        // (bubbling from child elements), not only on entering the editor
        // region.
        onHover: (_) {
          if (!_scrollbarHover.value) _scrollbarHover.value = true;
        },
        child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (widget.showLineNumbers)
            EditorLineNumberGutter(
              document: _document,
              metrics: _metrics,
              scroll: _scroll,
              width: gutterWidth,
              padding: lineDecorationsColumnWidth,
              colors: _theme.colors,
              textStyle: _textStyle,
              viewModel: _viewModel,
              lineHeights: widget.lineHeights,
              viewZoneController: widget.viewZoneController,
              lineNumberColor: _theme.color(
                'editorLineNumber.foreground',
                fallback: _theme.colors.foreground.withValues(alpha: 0.55),
              ),
              activeLineNumber: _caret.lineNumber,
              activeLineNumberColor: _theme.color(
                'editorLineNumber.activeForeground',
                fallback: _theme.colors.foreground,
              ),
              // The gutter's wheel reaches the same view node upstream's zoom
              // listener is on (`mouseHandler.ts:149-188`) and the same scroll
              // gates (`editorScrollbar.ts:58-63` → `scrollableElement.ts:
              // 471,487-488,571-577`). This host has no `editor.scrollbar.*`
              // option plumbing (its content takes `MonacoEditorView`'s
              // defaults too), so the two gates get the upstream defaults the
              // content uses here — `true`/`true` — and only the zoom claim
              // needs the viewer's own state.
              handleMouseWheel: true,
              alwaysConsumeMouseWheel: true,
              onZoomWheelSignal: _handleZoomWheelSignal,
            ),
          // Upstream `lineNumbers: 'off'`: `lineNumbersWidth` is 0 while
          // `lineDecorationsWidth` is still reserved before `contentLeft`
          // (`editorOptions.ts:3055-3059, 3066-3069`).
          if (!widget.showLineNumbers)
            SizedBox(
              key: const ValueKey<String>(
                'semi-code-view-line-decorations-margin',
              ),
              width: lineDecorationsColumnWidth,
            ),
          Expanded(
            child: MonacoEditorView(
              document: _document,
              controller: _controller,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: _theme.colors,
              scrollState: _scroll,
              scrollbarHoverListenable: _scrollbarHover,
              showCurrentLine: widget.showCurrentLine,
              renderLineHighlightOnlyWhenFocus:
                  widget.renderLineHighlightOnlyWhenFocus,
              showIndentGuides: widget.showIndentGuides,
              showScrollbars: widget.showScrollbars,
              verticalScrollbarVisibility: widget.verticalScrollbarVisibility,
              horizontalScrollbarVisibility: widget.horizontalScrollbarVisibility,
              scrollBeyondLastLine: widget.scrollBeyondLastLine,
              ignoreHorizontalScrollbarInContentHeight:
                  widget.ignoreHorizontalScrollbarInContentHeight,
              lineHeights: widget.lineHeights,
              viewZoneController: widget.viewZoneController,
              // Read-only: taking focus would register the platform text-input
              // client and offer a keyboard for a document nobody can edit.
              focusable: true,
              keyboardEnabled: widget.showCaret,
              mouseStyle: widget.mouseStyle,
              highlighter: widget.highlighter,
              bracketColorizer: _bracketColorizer,
              bracketColorPalette: _theme.bracketPalette,
              decorations: widget.decorations,
              viewModel: _viewModel,
              whitespaceColor: _theme.color(
                'editorWhitespace.foreground',
                fallback: const Color(0x33333333),
              ),
              // The viewer has no text input, so the caret must be drawn without
              // focus; blinking without focus would read as "this editor is active".
              showCaretWhenUnfocused: widget.showCaret,
              // Selection lives in the controller; the view mirrors it and
              // publishes user changes back through `_controller`.
              onCaretMoved: widget.showCaret ? _onCaretMoved : null,
              onSelectionChanged: widget.onSelectionChanged,
              onZoomChange: widget.mouseWheelZoom ? _zoomBy : null,
              // One gesture for the gutter and the content, like upstream's
              // single view-node closure (`mouseHandler.ts:144-147`).
              zoomGesture: _zoomWheelGesture,
            ),
          ),
        ],
      ),
      ),
    );
  }
}

/// A code-view palette.
///
/// 1:1: the few theme colours the read-only viewer needs, resolved once so the
/// render path never touches a theme registry.
class SemiCodeTheme {
  const SemiCodeTheme({
    required this.colors,
    this.themeColors = const <String, int>{},
    this.semanticTokenColors = const <String, int>{},
    this.isHighContrast = false,
  });

  /// Derives a palette from a TextMate theme's own background and foreground.
  ///
  /// The chrome defaults follow Monaco's color registry: opaque selection,
  /// inactive selection at 50%, no line-highlight fill (the 2px border is used),
  /// and indentation guides from `editorWhitespace.foreground`. Polarity comes
  /// from the background's luminance, so a light grammar theme produces light
  /// chrome.
  factory SemiCodeTheme.fromColors(
    int background,
    int foreground, {
    bool isHighContrast = false,
  }) {
    final Color bg = Color(background);
    final Color fg = Color(foreground);
    final bool isDark = bg.computeLuminance() < 0.5;

    final Color selection = isDark
        ? const Color(0xFF264F78)
        : const Color(0xFFADD6FF);

    return SemiCodeTheme(
      isHighContrast: isHighContrast,
      colors: EditorLayerColors(
        background: bg,
        foreground: fg,
        selection: selection,
        // 1:1: `editor.inactiveSelectionBackground` is the selection colour at
        // half opacity (`transparent(editorSelectionBackground, 0.5)`).
        inactiveSelection: selection.withValues(alpha: 0.5),
        currentLine: const Color(0x00000000),
        // `editor.inactiveLineHighlightBackground` defaults to
        // `editor.lineHighlightBackground` (`editorColorRegistry.ts:15`), so
        // the hand-built palette follows `currentLine` (transparent).
        inactiveLineHighlight: const Color(0x00000000),
        currentLineBorder: isDark
            ? const Color(0xFF282828)
            : const Color(0xFFEEEEEE),
        currentLineBorderWidth: isHighContrast ? 1 : 2,
        indentGuide: isDark ? const Color(0x29E3E4E2) : const Color(0x33333333),
        indentGuideActive: fg.withValues(alpha: isDark ? 0.34 : 0.40),
        // `button.foreground` defaults to the foreground in the color registry
        // when the theme does not override it; a TextMate-only theme carries no
        // button entry, so the palette uses the resolved foreground here.
        buttonForeground: fg,
        // `button.background` / `button.hoverBackground` registry defaults by
        // polarity (`platform/theme/common/colors/inputColors.ts:121-127` and
        // the captured `theme-colors.json` for `vs` / `vs-dark`).
        buttonBackground: isDark
            ? const Color(0xFF0E639C)
            : const Color(0xFF007ACC),
        buttonHoverBackground: isDark
            ? const Color(0xFF1177BB)
            : const Color(0xFF0062A3),
      ),
    );
  }

  /// Builds a palette from a full Monaco color-id map, falling back to
  /// [fallback] for keys the map does not carry.
  factory SemiCodeTheme.fromThemeColors(
    Map<String, int> themeColors, {
    SemiCodeTheme? fallback,
    Map<String, int> semanticTokenColors = const <String, int>{},
    bool? isHighContrast,
  }) {
    final EditorLayerColors? fb = fallback?.colors;
    Color? fromKey(String key) {
      final int? argb = themeColors[key];
      return argb == null ? null : Color(argb);
    }

    // `isHighContrast(theme.type)` (`theme.ts:24-26`): explicit override wins,
    // then the fallback palette's flag, then `contrastBorder` presence (the
    // `hc-black` / `hc-light` bases define `contrastBorder`; `vs`/`vs-dark` do
    // not). `MonacoThemes.defineTheme` also passes the base theme as fallback,
    // so themes derived from an HC base stay high contrast.
    final bool highContrast =
        isHighContrast ??
        fallback?.isHighContrast ??
        themeColors.containsKey('contrastBorder');

    const Color transparent = Color(0x00000000);
    return SemiCodeTheme(
      themeColors: themeColors,
      semanticTokenColors: semanticTokenColors,
      isHighContrast: highContrast,
      colors: EditorLayerColors(
        background:
            fromKey('editor.background') ??
            fb?.background ??
            const Color(0xFFFFFFFE),
        foreground:
            fromKey('editor.foreground') ??
            fb?.foreground ??
            const Color(0xFF000000),
        selection:
            fromKey('editor.selectionBackground') ??
            fb?.selection ??
            const Color(0xFFADD6FF),
        inactiveSelection:
            fromKey('editor.inactiveSelectionBackground') ??
            fb?.inactiveSelection,
        currentLine: fromKey('editor.lineHighlightBackground') ?? transparent,
        // 1:1: `editor.inactiveLineHighlightBackground` — the unfocused
        // current-line fill (`currentLineHighlight.ts:241-251`). The built-in
        // tables carry the key with a null value (default = active colour:
        // `editorColorRegistry.ts:15` registers it with `editorLineHighlight`),
        // so an absent key falls through to the fallback palette and then to
        // null, meaning "same as currentLine".
        inactiveLineHighlight:
            fromKey('editor.inactiveLineHighlightBackground') ??
            fb?.inactiveLineHighlight,
        currentLineBorder:
            fromKey('editor.lineHighlightBorder') ?? fb?.currentLineBorder,
        currentLineBorderWidth: highContrast ? 1 : 2,
        // 1:1: `theme.defines('editor.lineHighlightBorder')` — explicit key in
        // the theme's own colour map (inherited base keys included when the
        // map was built by merging the base theme, e.g. `MonacoThemes`).
        hasExplicitLineHighlightBorder: themeColors.containsKey(
          'editor.lineHighlightBorder',
        ),
        indentGuide:
            fromKey('editorIndentGuide.background1') ?? fb?.indentGuide,
        indentGuideActive:
            fromKey('editorIndentGuide.activeBackground1') ??
            fb?.indentGuideActive,
        cursor: fromKey('editorCursor.foreground') ?? fb?.cursor,
        cursorBackground:
            fromKey('editorCursor.background') ?? fb?.cursorBackground,
        scrollbarSlider:
            fromKey('scrollbarSlider.background') ?? fb?.scrollbarSlider,
        scrollbarSliderHover:
            fromKey('scrollbarSlider.hoverBackground') ??
            fb?.scrollbarSliderHover,
        scrollbarSliderActive:
            fromKey('scrollbarSlider.activeBackground') ??
            fb?.scrollbarSliderActive,
        // 1:1: `scrollbar.background` (`miscColors.ts:68-70`, upstream default
        // null; the built-in tables omit the key because their value is null)
        // paints `.monaco-scrollable-element > .scrollbar`
        // (`scrollbars.css:67-69`). Absent key → fallback palette → null.
        scrollbarBackground:
            fromKey('scrollbar.background') ?? fb?.scrollbarBackground,
        minimapSlider: fromKey('minimapSlider.background') ?? fb?.minimapSlider,
        // `minimap.background` (upstream `minimapBackground`, default null):
        // the minimap canvas background override; absent from the built-in
        // tables, so only themes that set it carry the key
        // (`MinimapOptions._getMinimapBackground`, minimap.ts:158-164).
        minimapBackground:
            fromKey('minimap.background') ?? fb?.minimapBackground,
        // `.mtkoverflow` theme variables (`viewLines.css:34-46`), resolved from
        // the theme's own keys so a theme that overrides them wins; null falls
        // back through the fallback palette, then the caller's CSS
        // undefined-variable fallback (editor background/foreground).
        buttonForeground:
            fromKey('button.foreground') ?? fb?.buttonForeground,
        buttonBackground:
            fromKey('button.background') ?? fb?.buttonBackground,
        buttonHoverBackground:
            fromKey('button.hoverBackground') ?? fb?.buttonHoverBackground,
        // `.mtkoverflow { border-color: var(--vscode-contrastBorder) }`; only
        // high-contrast themes define `contrastBorder`, other bases resolve
        // null (CSS then falls back to `currentColor`).
        buttonBorder: fromKey('contrastBorder') ?? fb?.buttonBorder,
      ),
    );
  }

  final EditorLayerColors colors;

  /// Resolved upstream theme colors keyed by their Monaco color id
  /// (`editor.background`, `editorWidget.background`, …). Empty for legacy
  /// hand-built themes, which fall back through [color].
  final Map<String, int> themeColors;

  /// Semantic-token selector → ARGB (`semanticTokenColors` in the theme).
  final Map<String, int> semanticTokenColors;

  /// Whether this theme sits on a high-contrast base (`hc-black` / `hc-light`),
  /// i.e. upstream's `isHighContrast(theme.type)` (`theme.ts:24-26`).
  final bool isHighContrast;

  /// A resolved theme color, or null when this palette does not carry it.
  Color? colorOrNull(String key) {
    final int? argb = themeColors[key];
    return argb == null ? null : Color(argb);
  }

  /// A resolved theme color, falling back to [fallback] for legacy themes.
  Color color(String key, {required Color fallback}) =>
      colorOrNull(key) ?? fallback;

  /// Bracket-pair colors (`editorBracketHighlight.foreground1..6`).
  ///
  /// 1:1: `colorizedBracketPairsDecorationProvider` removes missing and
  /// transparent entries before cycling (`theme.getColor(c)` + `!c.isTransparent()`).
  /// Built-in themes only define foreground1..3; levels 4+ must cycle those
  /// three instead of becoming invisible.
  List<int> get bracketPalette {
    final List<int> colors = <int>[];
    for (int i = 1; i <= 6; i++) {
      final int? value = themeColors['editorBracketHighlight.foreground$i'];
      if (value != null && (value >>> 24) != 0) colors.add(value);
    }
    return colors.isNotEmpty
        ? colors
        : bracketPaletteFor(this.colors.background);
  }

  /// 1:1: `vs` — VSCode / Monaco's default light theme.
  ///
  /// Colours are the ones `src/vs/editor/standalone/common/themes.ts` sets,
  /// combined with the `vs` base defaults: `editor.background` `#FFFFFE`,
  /// `editor.selectionBackground` `#ADD6FF`. The standalone theme does not set
  /// `editor.lineHighlightBackground`; the current line therefore uses the
  /// default 2px `editor.lineHighlightBorder` (`#EEEEEE`).
  static const SemiCodeTheme vs = SemiCodeTheme(
    themeColors: vsThemeColors,
    semanticTokenColors: <String, int>{
      'newOperator': 0xFF0000FF,
      'stringLiteral': 0xFFA31515,
      'customLiteral': 0xFF000000,
      'numberLiteral': 0xFF098658,
    },
    colors: EditorLayerColors(
      background: Color(0xFFFFFFFE),
      foreground: Color(0xFF000000),
      selection: Color(0xFFADD6FF),
      inactiveSelection: Color(0xFFE5EBF1),
      currentLine: Color(0x00000000),
      inactiveLineHighlight: Color(0x00000000),
      currentLineBorder: Color(0xFFEEEEEE),
      hasExplicitLineHighlightBorder: true,
      indentGuide: Color(0xFFD3D3D3),
      indentGuideActive: Color(0xFF939393),
      cursor: Color(0xFF000000),
      scrollbarSlider: Color(0x66646464),
      scrollbarSliderHover: Color(0xB3646464),
      scrollbarSliderActive: Color(0x99000000),
      minimapSlider: Color(0x33646464),
      buttonForeground: Color(0xFFFFFFFF),
      buttonBackground: Color(0xFF007ACC),
      buttonHoverBackground: Color(0xFF0062A3),
    ),
  );

  /// 1:1: `vs-dark` — Monaco's default dark theme.
  static const SemiCodeTheme vsDark = SemiCodeTheme(
    themeColors: vsDarkThemeColors,
    semanticTokenColors: <String, int>{
      'newOperator': 0xFFD4D4D4,
      'stringLiteral': 0xFFCE9178,
      'customLiteral': 0xFFD4D4D4,
      'numberLiteral': 0xFFB5CEA8,
    },
    colors: EditorLayerColors(
      background: Color(0xFF1E1E1E),
      foreground: Color(0xFFD4D4D4),
      selection: Color(0xFF264F78),
      inactiveSelection: Color(0xFF3A3D41),
      currentLine: Color(0x00000000),
      inactiveLineHighlight: Color(0x00000000),
      currentLineBorder: Color(0xFF282828),
      hasExplicitLineHighlightBorder: true,
      indentGuide: Color(0xFF404040),
      indentGuideActive: Color(0xFF707070),
      cursor: Color(0xFFAEAFAD),
      scrollbarSlider: Color(0x66797979),
      scrollbarSliderHover: Color(0xB3646464),
      scrollbarSliderActive: Color(0x66BFBFBF),
      minimapSlider: Color(0x33797979),
      buttonForeground: Color(0xFFFFFFFF),
      buttonBackground: Color(0xFF0E639C),
      buttonHoverBackground: Color(0xFF1177BB),
    ),
  );

  /// 1:1: `hc-black`.
  static const SemiCodeTheme hcBlack = SemiCodeTheme(
    themeColors: hcBlackThemeColors,
    isHighContrast: true,
    semanticTokenColors: <String, int>{
      'newOperator': 0xFFFFFFFF,
      'stringLiteral': 0xFFCE9178,
      'customLiteral': 0xFFDCDCAA,
      'numberLiteral': 0xFFB5CEA8,
    },
    colors: EditorLayerColors(
      background: Color(0xFF000000),
      foreground: Color(0xFFFFFFFF),
      selection: Color(0xFFF3F518),
      inactiveSelection: Color(0xB3F3F518),
      currentLine: Color(0x00000000),
      inactiveLineHighlight: Color(0x00000000),
      currentLineBorder: Color(0xFFF38518),
      currentLineBorderWidth: 1,
      hasExplicitLineHighlightBorder: true,
      indentGuide: Color(0xFFFFFFFF),
      indentGuideActive: Color(0xFFFFFFFF),
      cursor: Color(0xFFFFFFFF),
      scrollbarSlider: Color(0x996FC3DF),
      scrollbarSliderHover: Color(0xCC6FC3DF),
      scrollbarSliderActive: Color(0xFF6FC3DF),
      minimapSlider: Color(0x4D6FC3DF),
      buttonForeground: Color(0xFFFFFFFF),
      buttonBackground: Color(0xFF000000),
      buttonHoverBackground: Color(0xFF000000),
      buttonBorder: Color(0xFF6FC3DF),
    ),
  );

  /// 1:1: `hc-light`.
  static const SemiCodeTheme hcLight = SemiCodeTheme(
    themeColors: hcLightThemeColors,
    isHighContrast: true,
    colors: EditorLayerColors(
      background: Color(0xFFFFFFFF),
      foreground: Color(0xFF292929),
      selection: Color(0xFF0F4A85),
      inactiveSelection: Color(0x800F4A85),
      currentLine: Color(0x00000000),
      inactiveLineHighlight: Color(0x00000000),
      currentLineBorder: Color(0xFF0F4A85),
      currentLineBorderWidth: 1,
      hasExplicitLineHighlightBorder: true,
      indentGuide: Color(0xFF292929),
      indentGuideActive: Color(0xFF292929),
      cursor: Color(0xFF0F4A85),
      scrollbarSlider: Color(0x660F4A85),
      scrollbarSliderHover: Color(0xCC0F4A85),
      scrollbarSliderActive: Color(0xFF0F4A85),
      minimapSlider: Color(0x330F4A85),
      buttonForeground: Color(0xFFFFFFFF),
      buttonBackground: Color(0xFF0F4A85),
      buttonHoverBackground: Color(0xFF0F4A85),
      buttonBorder: Color(0xFF0F4A85),
    ),
  );

  /// Backwards-compatible alias for [vs].
  static const SemiCodeTheme light = vs;

  /// Backwards-compatible alias for [vsDark].
  static const SemiCodeTheme dark = vsDark;

  /// The built-in theme matching a [Brightness].
  static SemiCodeTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;
}
