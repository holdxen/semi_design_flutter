// The **display-document fallback** renderer of the diff editor:
// line-number/marker gutter + the code viewer.
//
// The inline (`renderSideBySide: false`) layout no longer uses this pane: it
// renders the real modified document through `DiffEditorPane`
// (`diffEditorWidget.ts`'s inline form: modified editor + deleted-code view
// zones). `DiffPane` is kept for the one configuration the real editor cannot
// express — `experimental.useTrueInlineView`, whose deleted text upstream
// injects into the modified editor's view model (`InjectedText`). The port has
// no injected-text support, so that mode keeps rendering the derived display
// document (`DiffModel.renderUnified`) with its deleted rows.
//
// The pane reuses `MonacoEditorView` (the same renderer as `SemiCodeView`); the
// only diff-specific part is the gutter, which numbers **model** lines while the
// document being rendered uses **display** rows (spacers + collapsed rows included).
//
// Stacking order inside a pane (bottom to top):
//
//   content (gutter + text)
//     → unchanged-region bands
//     → scrollbars
//
// Monaco places the collapsed-region overlay inside the editor and the editor's
// scrollbars above it, so the thumb is never hidden by a band. The pane keeps that
// order instead of drawing one band spanning both panes at the diff-editor level.
//
// Inline deleted code of the fallback: the display document materialises the
// deleted-code rows as ordinary text rows, and
// `UnifiedDiffRender.inlineDeletedCodeZones` keeps the upstream
// `diffEditorViewZones.ts` zone structure (anchor
// `afterLineNumber: modifiedRange.startLineNumber - 1`, height in lines,
// margin's original line numbers, copy payload), so
//   * `components/diffEditorViewZones/inlineDiffDeletedCodeMargin.ts`'s margin
//     equivalent is the unified gutter **resolved through the zone**
//     (`DiffPane.inlineDeletedCodeZones` → `DiffGutterPainter`): it numbers the
//     zone's rows with the **original** line number and paints the `−`
//     indicator, and `hideOriginalLineNumbers` zeroes those numbers like the
//     upstream `inlineViewHideOriginalLineNumbers`;
//   * the margin's copy actions and `copySelection.ts`'s model-position remap
//     live on the zone (`copyDeletedContent` / `copyDeletedLine` /
//     `copySelectedText` / `getModelPositionAt` /
//     `copySelectionBetweenZoneLines`, and
//     `UnifiedDiffRender.inlineDeletedCodeZoneAt` to resolve the zone from a
//     display line). Unlike the real-inner-editor inline pane
//     (`DiffEditorPane`), which wires the margin's lightbulb + copy actions to
//     the `onCopyText` seam (`inlineDiffDeletedCodeMargin.ts`), this
//     display-document fallback pane has no clipboard command yet: `copy` on
//     the deleted rows is only available with a host-side controller, which is
//     the same gap as the real-inner-editor inline migration (where the zone's
//     DOM node holds the selection).

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart' show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../../textbuffer/document.dart';
import 'diff_breadcrumbs.dart';
import 'diff_editor_pane.dart'
    show diffSignColumnWidth, diffSignFontSize, GutterPaintedText;
import 'dart:async';

import 'diff_collapsed_band.dart';
import 'diff_view_model.dart';
import '../../controller/editor_options.dart'
    show LineNumberRenderFn, MonacoLineNumbers, MonacoRenderFinalNewline;
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/editor_gutter.dart' show lineNumberLabel;
import '../../editor_view/layers/background_layer.dart' show EditorLayerColors;
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart';
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import 'diff_content_size.dart';
import 'diff_theme.dart';

class DiffPane extends StatefulWidget {
  const DiffPane({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    required this.scroll,
    required this.gutterWidth,
    required this.decorations,
    required this.lineNumbers,
    required this.rows,
    required this.collapsedBands,
    required this.onExpand,
    required this.isOriginal,
    this.onRevealAbove,
    this.onRevealBelow,
    this.onCollapse,
    this.onRevealByLines,
    this.unified = false,
    this.inlineDeletedCodeZones = const <InlineDeletedCodeZone>[],
    this.sideLabel,
    required this.theme,
    required this.showLineNumbers,
    required this.showIndentGuides,
    required this.showScrollbars,
    this.verticalScrollbarVisibility = ScrollbarVisibility.auto,
    this.horizontalScrollbarVisibility = ScrollbarVisibility.auto,
    this.verticalScrollbarSize = kDefaultVerticalScrollbarSize,
    this.verticalSliderSize,
    this.horizontalScrollbarSize = kDefaultHorizontalScrollbarSize,
    this.horizontalSliderSize,
    this.verticalHasArrows = false,
    this.horizontalHasArrows = false,
    this.arrowSize = 11,
    this.thumbActiveColor,
    this.scrollByPage = false,
    this.handleMouseWheel = true,
    this.alwaysConsumeMouseWheel = true,
    this.mouseWheelScrollSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
    this.onZoomChange,
    this.revealHorizontalRightPadding = 45,
    this.renderIndicators = true,
    this.persistentCollapseControl = false,
    this.breadcrumbsSource,
    this.onBreadcrumbTap,
    this.highlighter,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.cursorLine,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalLineIsEmpty = false,
    this.onContentWidthChanged,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;
  final EditorScrollState scroll;
  final double gutterWidth;
  final List<EditorDecoration> decorations;
  final List<int> lineNumbers;
  final List<DiffRow> rows;
  final List<DiffCollapsedBand> collapsedBands;
  final ValueChanged<int> onExpand;
  final bool isOriginal;

  /// Reveals more lines at the top of a partially collapsed run while keeping
  /// its remaining middle behind the band. Mirrors upstream
  /// `UnchangedRegion.showMoreAbove`; `null` hides the top strip.
  final void Function(DiffCollapsedBand band)? onRevealAbove;

  /// Reveals more lines at the bottom of a partially collapsed run. Mirrors
  /// upstream `UnchangedRegion.showMoreBelow`; `null` hides the bottom strip.
  final void Function(DiffCollapsedBand band)? onRevealBelow;

  /// Collapses a run that was fully revealed while the persistent
  /// "Collapse unchanged lines" control is shown. `null` falls back to
  /// [onExpand].
  final ValueChanged<int>? onCollapse;

  /// Continuous reveal while dragging a top/bottom strip.
  ///
  /// [deltaLines] is relative to the band's current revealed lines: positive
  /// means "more revealed" for the dragged edge (dragging the top strip down /
  /// the bottom strip up). Mirrors upstream's `mousemove` handlers that set
  /// `visibleLineCountTop` / `visibleLineCountBottom`.
  final void Function(
    int expandId, {
    required bool above,
    required int deltaLines,
  })?
  onRevealByLines;

  /// Inline / unified pane: markers come from the row kind (deleted/inserted)
  /// instead of which side the pane represents.
  final bool unified;

  /// The inline deleted-code view zones of this pane
  /// (`UnifiedDiffRender.inlineDeletedCodeZones`), empty for a side-by-side
  /// pane.
  ///
  /// 1:1: `components/diffEditorViewZones/inlineDiffDeletedCodeMargin.ts`
  /// paints the zone's margin (`−` icons, `inline-deleted-margin-view-zone`
  /// background, original line numbers). The pane's unified gutter is that
  /// margin: the painter resolves each display row through its zone, so the
  /// zone — not the row kind — owns the margin geometry and the deleted line
  /// numbers (which `hideOriginalLineNumbers` / compact mode zero out, the
  /// upstream `inlineViewHideOriginalLineNumbers`).
  final List<InlineDeletedCodeZone> inlineDeletedCodeZones;

  /// Key suffix for tests ('original' / 'modified' / 'unified'); defaults from
  /// [isOriginal].
  final String? sideLabel;

  final SemiDiffTheme theme;
  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;

  /// 1:1: `editor.scrollbar.vertical` / `.horizontal` (diff sub-editor
  /// scrollbar visibility).
  final ScrollbarVisibility verticalScrollbarVisibility;
  final ScrollbarVisibility horizontalScrollbarVisibility;

  /// 1:1: `editor.scrollbar.verticalScrollbarSize` (default 14): the
  /// cross-axis thickness of the pane's vertical scrollbar track.
  final double verticalScrollbarSize;

  /// 1:1: `editor.scrollbar.verticalSliderSize`; defaults to
  /// [verticalScrollbarSize] (upstream's validator falls back to the track
  /// size).
  final double? verticalSliderSize;

  /// 1:1: `editor.scrollbar.horizontalScrollbarSize` (default 12).
  final double horizontalScrollbarSize;

  /// 1:1: `editor.scrollbar.horizontalSliderSize`; defaults to
  /// [horizontalScrollbarSize].
  final double? horizontalSliderSize;

  /// 1:1: `editor.scrollbar.verticalHasArrows` / `horizontalHasArrows`.
  final bool verticalHasArrows;
  final bool horizontalHasArrows;

  /// 1:1: `editor.scrollbar.arrowSize` (default 11).
  final double arrowSize;

  /// Colour of a dragged (upstream `.slider.active`) thumb; `null` uses the
  /// palette's `scrollbarSlider.activeBackground`, then the hover colour.
  ///
  /// Not an editor option: `SemiDiffEditor` passes the modified editor's
  /// `.modified-in-monaco-diff-editor .slider.active` override
  /// (`diffEditor/style.css:321-323`) here.
  final Color? thumbActiveColor;

  /// 1:1: `editor.scrollbar.scrollByPage`.
  final bool scrollByPage;

  /// 1:1: `editor.scrollbar.handleMouseWheel` (default `true`): a wheel over
  /// the pane scrolls it.
  final bool handleMouseWheel;

  /// 1:1: `editor.scrollbar.alwaysConsumeMouseWheel` (default `true`). When
  /// false, a wheel that does not change the scroll offset is not consumed and
  /// an enclosing scrollable can take it.
  final bool alwaysConsumeMouseWheel;

  /// 1:1: `editor.mouseWheelScrollSensitivity` (default `1`).
  final double mouseWheelScrollSensitivity;

  /// 1:1: `editor.fastScrollSensitivity` (default `5`), the multiplier used
  /// while Alt is held.
  final double fastScrollSensitivity;

  /// 1:1: `editor.scrollPredominantAxis` (default `true`).
  final bool scrollPredominantAxis;

  /// The `editor.mouseWheelZoom` step callback of this pane's inner editor
  /// (`null` = option off, the upstream default `false` at
  /// `editorOptions.ts:6614-6615`).
  ///
  /// 1:1: `mouseHandler.ts:149-188` — the view-node zoom listener gated at
  /// `:152` on `EditorOption.mouseWheelZoom`. `SemiDiffEditor` owns the zoom
  /// level and hands the *same* callback to both panes (and to this
  /// fallback), because upstream's zoom target is the global `EditorZoom`
  /// (`mouseHandler.ts:161-163,182`) that every inner editor follows
  /// (`editorConfiguration.ts:94`).
  final ValueChanged<double>? onZoomChange;

  /// 1:1: modified inner editor `revealHorizontalRightPadding` (default 45):
  /// the unified fallback pane is the modified editor, so it gets
  /// `15 + ENTIRE_DIFF_OVERVIEW_WIDTH(30) = 45` (`diffEditorEditors.ts:174`,
  /// `_adjustOptionsForRightHandSide`).
  final int revealHorizontalRightPadding;

  /// Upstream `diffEditor.renderIndicators`: draws the `+` / `−` markers in the
  /// gutter. `false` keeps the line backgrounds and inline highlights only.
  final bool renderIndicators;

  /// Upstream compact disclosure variant (`variant: 'compact'`, exposed here as
  /// [SemiDiffEditor.persistentCollapseControl]): the collapsed band's centre is
  /// a focusable disclosure button (`role=button`, `aria-expanded`), and its
  /// breadcrumb items are focusable buttons that activate on Enter/Space.
  final bool persistentCollapseControl;

  /// Optional symbol breadcrumbs for collapsed unchanged regions.
  ///
  /// `null` (the default) or an empty result keeps the band label only.
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;

  /// Called when a breadcrumb item is activated. `null` renders the items as
  /// read-only text.
  final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
  onBreadcrumbTap;

  final SyntaxHighlighter? highlighter;

  /// `editor.lineNumbers` of the editor this fallback pane stands for
  /// (`LineNumbersOverlay._getLineRenderLineNumber`, `lineNumbers.ts:111-145`).
  final MonacoLineNumbers lineNumbersMode;

  /// `lineNumbers.renderFn` of the editor this pane stands for: the Custom
  /// render function (`lineNumbers.ts:109-112`).
  final LineNumberRenderFn? lineNumberRenderFn;

  /// Model line of the pane's primary cursor (relative/interval modes read it).
  final int? cursorLine;

  /// `editor.renderFinalNewline`: `off` hides the final line's number when it
  /// is empty, `dimmed` dims it (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the pane's final line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalLineIsEmpty;

  /// Called with the pane's measured `ICodeEditor.getContentWidth()` after
  /// its inner `MonacoEditorView` reports a new row width.
  ///
  /// `SemiDiffEditor` sums the original and modified values with the overview
  /// ruler width (`diffEditorEditors.ts:129`); the pane itself has no diff
  /// wide content size.
  final ValueChanged<double>? onContentWidthChanged;

  /// Last model line of the pane's document (interval mode shows it).
  int get finalModelLineNumber => document.getLineCount();

  @override
  State<DiffPane> createState() => _DiffPaneState();
}

class _DiffPaneState extends State<DiffPane> {
  /// The one `mouseWheelZoom` gesture accumulator of this pane.
  ///
  /// Upstream keeps the gesture locals in one closure per inner editor's
  /// `MouseHandler` (`mouseHandler.ts:140-147`), and the pane's line-number
  /// gutter, bands and scrollbars all sit under that inner editor's
  /// `viewDomNode` (`view.ts:187-194`) — in the port they are siblings of
  /// the inner `MonacoEditorView`, so they share this instance with it (the
  /// same [DiffPane.onZoomChange] reaches both).
  final EditorWheelZoomGesture _zoomWheelGesture = EditorWheelZoomGesture();

  void _handlePointerSignal(PointerSignalEvent event) {
    // The zoom half (upstream `mouseHandler.ts:149-188`): claim the wheel
    // for `editor.mouseWheelZoom` before any scroll gate — the capture
    // listener on the viewDomNode runs before the scrollable element's
    // (`:188` vs `editorScrollbar.ts:45`) and `handleMouseWheel` only gates
    // that scroll half.
    if (_zoomWheelGesture.handleWheelSignal(
      event,
      zoomStep: widget.onZoomChange,
    )) {
      return;
    }
    _handleScrollWheel(event);
  }

  /// The scroll half of a pane wheel (`editorScrollbar.ts:45` +
  /// `scrollableElement.ts:467,471,487-488,572-577`).
  void _handleScrollWheel(PointerSignalEvent event) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final bool alt =
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);
    if (!widget.handleMouseWheel) return;
    if (event is PointerScrollEvent &&
        !widget.alwaysConsumeMouseWheel &&
        !wheelWouldScroll(
          widget.scroll,
          event,
          shiftPressed: shift,
          altPressed: alt,
          sensitivity: widget.mouseWheelScrollSensitivity,
          fastSensitivity: widget.fastScrollSensitivity,
          predominantAxis: widget.scrollPredominantAxis,
        )) {
      // Upstream `consumeMouseWheel = didScroll`: a wheel that changes nothing
      // is left to an enclosing scrollable.
      return;
    }
    registerWheelScroll(
      event,
      widget.scroll,
      shiftPressed: shift,
      altPressed: alt,
      sensitivity: widget.mouseWheelScrollSensitivity,
      fastSensitivity: widget.fastScrollSensitivity,
      predominantAxis: widget.scrollPredominantAxis,
      stepX: 0,
      stepY: 60,
    );
  }

  // --- Diff pane scrollbar reveal (`ScrollableElement` /
  // `ScrollbarVisibilityController`, upstream default `auto`).

  bool _scrollbarPointerInside = false;
  bool _scrollbarDragging = false;
  bool _scrollbarsRevealed = false;
  Timer? _scrollbarHideTimer;

  /// Offset changes + dimension changes of the shared scroll state.
  late Listenable _scrollbarLayerListenable;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_revealScrollbarsOnScroll);
    _scrollbarLayerListenable = Listenable.merge(<Listenable>[
      widget.scroll,
      widget.scroll.dimensionsListenable,
    ]);
  }

  @override
  void didUpdateWidget(DiffPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scroll, widget.scroll)) {
      oldWidget.scroll.removeListener(_revealScrollbarsOnScroll);
      widget.scroll.addListener(_revealScrollbarsOnScroll);
      _scrollbarLayerListenable = Listenable.merge(<Listenable>[
        widget.scroll,
        widget.scroll.dimensionsListenable,
      ]);
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_revealScrollbarsOnScroll);
    _scrollbarHideTimer?.cancel();
    super.dispose();
  }

  void _revealScrollbarsOnScroll() {
    if (mounted) _revealScrollbars();
  }

  void _revealScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (!_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = true);
    } else {
      _scrollbarsRevealed = true;
    }
    _scheduleScrollbarHide();
  }

  void _scheduleScrollbarHide() {
    if (_scrollbarPointerInside || _scrollbarDragging) return;
    _scrollbarHideTimer?.cancel();
    _scrollbarHideTimer = Timer(
      const Duration(milliseconds: 500),
      _hideScrollbars,
    );
  }

  void _hideScrollbars() {
    _scrollbarHideTimer?.cancel();
    if (_scrollbarPointerInside || _scrollbarDragging) return;
    if (_scrollbarsRevealed && mounted) {
      setState(() => _scrollbarsRevealed = false);
    }
  }

  void _onScrollbarInteractionChanged(bool dragging) {
    _scrollbarDragging = dragging;
    if (dragging) {
      _revealScrollbars();
    } else {
      _hideScrollbars();
    }
  }

  void _onScrollbarAreaEnter() {
    if (_scrollbarPointerInside) return;
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  /// 1:1: DOM `mouseover` fires on every pointer move over the pane (and
  /// bubbles up from child elements), not only when the pointer first enters
  /// the region. Re-reveal on any movement so an auto-hidden scrollbar comes
  /// back as soon as the pointer moves over the pane again.
  void _onScrollbarAreaHover() {
    _scrollbarPointerInside = true;
    _revealScrollbars();
  }

  void _onScrollbarAreaLeave() {
    if (!_scrollbarPointerInside) return;
    _scrollbarPointerInside = false;
    _hideScrollbars();
  }

  bool _scrollbarShouldBeVisible(ScrollbarVisibility visibility) {
    switch (visibility) {
      case ScrollbarVisibility.hidden:
        return false;
      case ScrollbarVisibility.visible:
        return true;
      case ScrollbarVisibility.auto:
        return _scrollbarsRevealed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final DiffPane pane = widget;
    final String side =
        pane.sideLabel ?? (pane.isOriginal ? 'original' : 'modified');

    return MouseRegion(
      // Pointer enter/leave over the whole pane reveals the auto scrollbars
      // (upstream `ScrollableElement._onMouseOver` / `_onMouseLeave`).
      onEnter: (_) => _onScrollbarAreaEnter(),
      onExit: (_) => _onScrollbarAreaLeave(),
      onHover: (_) => _onScrollbarAreaHover(),
      child: Focus(
      // Not a traversal target itself: the `MonacoEditorView` focus node inside
      // is. `hasFocus` includes descendants, so this fires when the caret enters
      // or leaves the pane and the layer stack can hide/show the caret.
      canRequestFocus: false,
      onFocusChange: (_) => setState(() {}),
      child: Listener(
        // Catches the wheel over the scrollbars and the bands, which absorb the
        // hit test before the content's own listener below them.
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (pane.showLineNumbers)
                    SizedBox(
                      width: pane.gutterWidth,
                      child: ListenableBuilder(
                        listenable: pane.scroll,
                        builder: (BuildContext context, Widget? child) {
                          return CustomPaint(
                            key: ValueKey<String>('diff-gutter-$side'),
                            painter: DiffGutterPainter(
                              metrics: pane.metrics,
                              scrollTop: pane.scroll.scrollTop,
                              rows: pane.rows,
                              lineNumbers: pane.lineNumbers,
                              isOriginal: pane.isOriginal,
                              unified: pane.unified,
                              inlineDeletedCodeZones:
                                  pane.inlineDeletedCodeZones,
                              renderIndicators: pane.renderIndicators,
                              theme: pane.theme,
                              textStyle: pane.textStyle,
                              lineNumbersMode: pane.lineNumbersMode,
                              lineNumberRenderFn: pane.lineNumberRenderFn,
                              cursorLine: pane.cursorLine,
                              finalModelLineNumber: pane.finalModelLineNumber,
                              renderFinalNewline: pane.renderFinalNewline,
                              finalLineIsEmpty: pane.finalLineIsEmpty,
                            ),
                          );
                        },
                      ),
                    ),
                  Expanded(
                    child: MonacoEditorView(
                      document: pane.document,
                      metrics: pane.metrics,
                      textStyle: pane.textStyle,
                      colors: pane.colors,
                      scrollState: pane.scroll,
                      showCurrentLine: false,
                      showIndentGuides: pane.showIndentGuides,
                      // The pane owns the scrollbars so they can sit above the
                      // unchanged-region bands. `showScrollbars: false` only
                      // hides the inner view's own overlay bars; the inner view
                      // still reserves the vertical scrollbar width in its
                      // content width like upstream
                      // `ViewLayout._computeContentWidth` (`viewLayout.ts:332`)
                      // with `editor.scrollbar.verticalScrollbarSize`
                      // (`editorOptions.ts:3042`).
                      showScrollbars: false,
                      verticalScrollbarSize: pane.verticalScrollbarSize,
                      horizontalScrollbarSize: pane.horizontalScrollbarSize,
                      handleMouseWheel: pane.handleMouseWheel,
                      alwaysConsumeMouseWheel: pane.alwaysConsumeMouseWheel,
                      mouseWheelScrollSensitivity:
                          pane.mouseWheelScrollSensitivity,
                      fastScrollSensitivity: pane.fastScrollSensitivity,
                      scrollPredominantAxis: pane.scrollPredominantAxis,
                      onZoomChange: pane.onZoomChange,
                      // One gesture for the pane's gutter/bands/scrollbars
                      // and this content, like upstream's single per-editor
                      // closure (`mouseHandler.ts:144-147`).
                      zoomGesture: _zoomWheelGesture,
                      revealHorizontalRightPadding:
                          pane.revealHorizontalRightPadding,
                      // Input-like: a focused pane draws the same vertical caret
                      // an editable text field uses, and clicks/drags move the
                      // selection.
                      focusable: true,
                      showCaretWhenUnfocused: false,
                      highlighter: pane.highlighter,
                      decorations: pane.decorations,
                      onCaretMoved: (_) => setState(() {}),
                      onSelectionChanged: (_) => setState(() {}),
                      // Width is measured post-frame; rebuild so the pane's
                      // horizontal scrollbar appears as soon as the content
                      // becomes wider than the viewport.
                      onContentWidthChanged: (double rowWidth) {
                        setState(() {});
                        widget.onContentWidthChanged?.call(
                          paneContentWidthFromReportedRow(
                            reportedRowWidth: rowWidth,
                            metrics: pane.metrics,
                            verticalScrollbarSize: pane.verticalScrollbarSize,
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            // Unchanged-region bands, below the scrollbars.
            Positioned.fill(
              child: ListenableBuilder(
                listenable: pane.scroll,
                builder: (BuildContext context, Widget? child) {
                  final double scrollTop = pane.scroll.scrollTop;
                  return LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return Stack(
                        children: <Widget>[
                          for (final DiffCollapsedBand band
                              in pane.collapsedBands)
                            _buildBand(band, scrollTop, side, c.maxHeight),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            if (pane.showScrollbars)
              Positioned.fill(
                // Clip the bars to the pane even if a stale metric would put a
                // thumb past the bottom edge, and build them from a
                // `LayoutBuilder` so the content has already applied the current
                // `contentHeight/viewportHeight` (the editor applies its metrics
                // during layout, after the build phase).
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return ListenableBuilder(
                        listenable: _scrollbarLayerListenable,
                        builder: (BuildContext context, Widget? child) {
                          return _PaneScrollbars(
                            scroll: pane.scroll,
                            colors: pane.colors,
                            gutterWidth: pane.gutterWidth,
                            side: side,
                            verticalVisible: _scrollbarShouldBeVisible(
                              widget.verticalScrollbarVisibility,
                            ),
                            horizontalVisible: _scrollbarShouldBeVisible(
                              widget.horizontalScrollbarVisibility,
                            ),
                            onInteractionChanged: _onScrollbarInteractionChanged,
                            scrollByPage: widget.scrollByPage,
                            verticalHasArrows: widget.verticalHasArrows,
                            horizontalHasArrows: widget.horizontalHasArrows,
                            arrowSize: widget.arrowSize,
                            arrowScrollStep:
                                50 * widget.mouseWheelScrollSensitivity,
                            thumbActiveColor: widget.thumbActiveColor,
                            verticalThickness: widget.verticalScrollbarSize,
                            verticalSliderThickness: widget.verticalSliderSize,
                            horizontalThickness: widget.horizontalScrollbarSize,
                            horizontalSliderThickness:
                                widget.horizontalSliderSize,
                            // Upstream `HorizontalScrollbar`'s
                            // `oppositeScrollbarSize`: the horizontal track
                            // yields the right-hand stripe to the vertical bar
                            // unless `editor.scrollbar.vertical` is `hidden`,
                            // independent of whether content currently
                            // overflows vertically.
                            reserveVerticalTrack:
                                widget.verticalScrollbarVisibility !=
                                ScrollbarVisibility.hidden,
                          );
                        },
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

  Widget _buildBand(
    DiffCollapsedBand band,
    double scrollTop,
    String side,
    double viewportHeight,
  ) {
    final double top =
        band.displayRowIndex * widget.metrics.lineHeight - scrollTop;
    if (top + widget.metrics.lineHeight < 0 || top > viewportHeight) {
      return const SizedBox.shrink();
    }

    return Positioned(
      key: ValueKey<int>(band.expandId),
      left: 0,
      right: 0,
      top: top,
      height: widget.metrics.lineHeight,
      child: DiffCollapsedBandWidget(
        band: band,
        side: side,
        metrics: widget.metrics,
        theme: widget.theme,
        showLineNumbers: widget.showLineNumbers,
        gutterWidth: widget.gutterWidth,
        persistentCollapseControl: widget.persistentCollapseControl,
        onExpand: widget.onExpand,
        onCollapse: widget.onCollapse,
        onRevealAbove: widget.onRevealAbove,
        onRevealBelow: widget.onRevealBelow,
        onRevealByLines: widget.onRevealByLines,
        breadcrumbsSource: widget.breadcrumbsSource,
        onBreadcrumbTap: widget.onBreadcrumbTap,
      ),
    );
  }

}

/// Vertical + horizontal scrollbars for one pane.
///
/// Mirrors `MonacoEditorView`'s internal wrapping (track-less thumbs sized by
/// `editor.scrollbar.*ScrollbarSize` / `*SliderSize`, tied to the shared
/// `EditorScrollState`) but is layered above the diff bands.
class _PaneScrollbars extends StatelessWidget {
  const _PaneScrollbars({
    required this.scroll,
    required this.colors,
    required this.gutterWidth,
    required this.side,
    required this.verticalVisible,
    required this.horizontalVisible,
    required this.onInteractionChanged,
    required this.scrollByPage,
    required this.verticalHasArrows,
    required this.horizontalHasArrows,
    required this.arrowSize,
    required this.arrowScrollStep,
    required this.thumbActiveColor,
    required this.verticalThickness,
    required this.verticalSliderThickness,
    required this.horizontalThickness,
    required this.horizontalSliderThickness,
    required this.reserveVerticalTrack,
  });

  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double gutterWidth;
  final String side;

  /// Effective per-axis visibility: `auto` shows while revealed by
  /// hover/scroll; `visible` always; `hidden` never.
  final bool verticalVisible;
  final bool horizontalVisible;
  final ValueChanged<bool> onInteractionChanged;
  final bool scrollByPage;
  final bool verticalHasArrows;
  final bool horizontalHasArrows;
  final double arrowSize;
  final double arrowScrollStep;

  /// Dragged-thumb colour override; `null` resolves from [colors] (see
  /// [DiffPane.thumbActiveColor]).
  final Color? thumbActiveColor;

  /// Track thickness (`editor.scrollbar.verticalScrollbarSize` /
  /// `.horizontalScrollbarSize`).
  final double verticalThickness;
  final double horizontalThickness;

  /// Slider cross-axis size (`editor.scrollbar.verticalSliderSize` /
  /// `.horizontalSliderSize`); `null` falls back to the track thickness.
  final double? verticalSliderThickness;
  final double? horizontalSliderThickness;

  /// Whether the horizontal track yields its right end to the vertical
  /// scrollbar stripe (upstream `oppositeScrollbarSize`: 0 only when the
  /// vertical visibility is `hidden`).
  final bool reserveVerticalTrack;

  @override
  Widget build(BuildContext context) {
    final bool showVertical = scroll.canScrollVertically;
    final bool showHorizontal = scroll.canScrollHorizontally;
    // 1:1: `.monaco-scrollable-element > .scrollbar > .slider` / `:hover` /
    // `.active` take `scrollbarSlider.background` / `.hoverBackground` /
    // `.activeBackground` (`base/browser/ui/scrollbar/media/scrollbars.css:71-81`);
    // the inner editors inherit the diff editor's palette, resolved the same
    // way as `MonacoEditorView`.
    final Color thumb =
        colors.scrollbarSlider ??
        colors.foreground.withValues(alpha: 0.32);
    final Color thumbHover =
        colors.scrollbarSliderHover ??
        colors.foreground.withValues(alpha: 0.62);
    final Color thumbActive =
        thumbActiveColor ?? colors.scrollbarSliderActive ?? thumbHover;
    // 1:1: `ScrollbarArrow` arrows are `.scra` codicons that inherit the
    // editor's foreground (`--vscode-editor-foreground`), not the slider's
    // `scrollbarSlider.*` colour (see `EditorScrollbar.arrowColor`).
    final Color arrow = colors.foreground;

    return Stack(
      children: <Widget>[
        if (showVertical)
          Positioned(
            top: 0,
            // Vertical always spans the full height; when both bars are shown
            // the horizontal one yields its right end to it (see below), so the
            // bottom-right corner belongs to the vertical bar.
            bottom: 0,
            right: 0,
            width: verticalThickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-vertical-scrollbar-$side'),
              axis: Axis.vertical,
              scrollOffset: scroll.scrollTop,
              maxScrollOffset: scroll.maxScrollTop,
              thumbFraction: scroll.contentHeight <= 0
                  ? 1
                  : scroll.viewportHeight / scroll.contentHeight,
              visible: verticalVisible,
              onInteractionChanged: onInteractionChanged,
              scrollByPage: scrollByPage,
              thickness: verticalThickness,
              sliderThickness: verticalSliderThickness,
              hasArrows: verticalHasArrows,
              arrowSize: arrowSize,
              arrowScrollStep: arrowScrollStep,
              pageSize: scroll.viewportHeight,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              thumbActiveColor: thumbActive,
              arrowColor: arrow,
              // 1:1: `scrollbar.background` (`miscColors.ts:68-70`,
              // `scrollbars.css:67-69`) — the track sits on `.scrollbar`
              // itself, so the diff panes' scrollbars get the same theme
              // colour as the outer editor's (`EditorScrollbar.trackColor`).
              trackColor: colors.scrollbarBackground,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(top: target),
            ),
          ),
        if (showHorizontal)
          Positioned(
            left: gutterWidth,
            right: reserveVerticalTrack ? verticalThickness : 0,
            bottom: 0,
            height: horizontalThickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-horizontal-scrollbar-$side'),
              axis: Axis.horizontal,
              scrollOffset: scroll.scrollLeft,
              maxScrollOffset: scroll.maxScrollLeft,
              thumbFraction: scroll.contentWidth <= 0
                  ? 1
                  : scroll.viewportWidth / scroll.contentWidth,
              visible: horizontalVisible,
              onInteractionChanged: onInteractionChanged,
              scrollByPage: scrollByPage,
              thickness: horizontalThickness,
              sliderThickness: horizontalSliderThickness,
              hasArrows: horizontalHasArrows,
              arrowSize: arrowSize,
              arrowScrollStep: arrowScrollStep,
              pageSize: scroll.viewportWidth,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              thumbActiveColor: thumbActive,
              arrowColor: arrow,
              trackColor: colors.scrollbarBackground,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(left: target),
            ),
          ),
      ],
    );
  }
}

/// Draws line numbers plus the added/removed marker for one pane.
class DiffGutterPainter extends CustomPainter {
  DiffGutterPainter({
    required this.metrics,
    required this.scrollTop,
    required this.rows,
    required this.lineNumbers,
    required this.isOriginal,
    this.unified = false,
    this.inlineDeletedCodeZones = const <InlineDeletedCodeZone>[],
    this.renderIndicators = true,
    required this.theme,
    required this.textStyle,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.lineNumberRenderFn,
    this.cursorLine,
    this.finalModelLineNumber = 1,
    this.renderFinalNewline = MonacoRenderFinalNewline.on,
    this.finalLineIsEmpty = false,
  });

  /// `editor.lineNumbers` (`off/on/relative/interval`): the label painted for
  /// each row's model line (`lineNumberLabel`).
  final MonacoLineNumbers lineNumbersMode;

  /// `lineNumbers.renderFn` for `MonacoLineNumbers.custom` (`lineNumbers.ts:109-112`).
  final LineNumberRenderFn? lineNumberRenderFn;

  /// Model line of the pane's primary cursor (relative mode measures from it;
  /// interval mode always shows it).
  final int? cursorLine;

  /// Last model line of the pane's document (interval mode shows it).
  final int finalModelLineNumber;

  /// `editor.renderFinalNewline`: `off` hides the final line's number when it
  /// is empty, `dimmed` dims it (`lineNumbers.ts:186-194`).
  final MonacoRenderFinalNewline renderFinalNewline;

  /// Whether the pane's final line has length 0
  /// (`viewModel.getLineLength(lineCount) === 0`, `lineNumbers.ts:186`).
  final bool finalLineIsEmpty;

  /// The label painted for [lineNumber] under the current mode/state, or `''`
  /// when hidden. Exposed so tests can assert rendered labels without scraping
  /// the canvas.
  String labelForLineNumber(int lineNumber) => lineNumber > 0
      ? lineNumberLabel(
          mode: lineNumbersMode,
          modelLineNumber: lineNumber,
          cursorModelLineNumber: cursorLine ?? 1,
          finalModelLineNumber: finalModelLineNumber,
          renderFinalNewline: renderFinalNewline,
          finalLineIsEmpty: finalLineIsEmpty,
          renderFn: lineNumberRenderFn,
        )
      : '';

  /// Whether [lineNumber] carries `dimmed-line-number`
  /// (`lineNumbers.ts:191-193`).
  bool isDimmedFinalLine(int lineNumber) =>
      renderFinalNewline == MonacoRenderFinalNewline.dimmed &&
      lineNumber == finalModelLineNumber &&
      finalLineIsEmpty;

  /// The colour of the number painted for [lineNumber]: the inline deleted-code
  /// margin's numbers use `editorLineNumber.foreground`; the cursor line is
  /// `editorLineNumber.activeForeground` in every rendered mode
  /// (`.line-numbers.active-line-number`, `lineNumbers.css:31-33`;
  /// `lineNumbers.ts:195-197`; `off` renders nothing,
  /// `lineNumbers.ts:148-151`). The dimmed terminal line's rule
  /// (`lineNumbers.ts:224-226`) is emitted after the active rule and wins.
  Color colorForLineNumber(int lineNumber) {
    final Color base =
        lineNumbersMode != MonacoLineNumbers.off &&
            cursorLine != null &&
            lineNumber == cursorLine
        ? theme.lineNumberActiveForeground
        : theme.lineNumberForeground;
    if (isDimmedFinalLine(lineNumber)) {
      return theme.lineNumberDimmedForeground ?? base;
    }
    return base;
  }

  final EditorLineMetrics metrics;
  final double scrollTop;
  final List<DiffRow> rows;
  final List<int> lineNumbers;
  final bool isOriginal;

  /// Inline / unified pane: markers come from the row kind (deleted/inserted)
  /// instead of which side the pane represents.
  final bool unified;

  /// The inline deleted-code view zones of the unified pane, used to resolve
  /// each row's margin (see [DiffPane.inlineDeletedCodeZones]).
  final List<InlineDeletedCodeZone> inlineDeletedCodeZones;

  /// Upstream `diffEditor.renderIndicators`: when `false`, the `+` / `−`
  /// markers are not painted (line backgrounds remain).
  final bool renderIndicators;

  final SemiDiffTheme theme;
  final TextStyle textStyle;

  /// The text runs painted by the last [paint] call (see
  /// `GutterPaintedText` in `diff_editor_pane.dart`).
  List<GutterPaintedText> lastPaintedTexts = const <GutterPaintedText>[];

  @override
  void paint(Canvas canvas, Size size) {
    if (rows.isEmpty) return;

    final ({int startLineNumber, int endLineNumber}) range = metrics
        .visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: size.height,
          totalLines: rows.length,
        );

    // Row → zone, so the margin of a deleted-code row is resolved through the
    // view zone that owns it (`inlineDiffDeletedCodeMargin.ts`).
    final Map<int, InlineDeletedCodeZone> zonesByRow =
        <int, InlineDeletedCodeZone>{
          for (final InlineDeletedCodeZone zone in inlineDeletedCodeZones)
            for (final int rowIndex in zone.displayRows) rowIndex: zone,
        };

    final TextStyle baseNumberStyle = textStyle.copyWith(fontSize: metrics.fontSize);
    final TextStyle signStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.7),
      fontSize: diffSignFontSize,
    );
    final Paint marker = Paint();
    final List<GutterPaintedText> painted = <GutterPaintedText>[];

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      final DiffRow diffRow = rows[row - 1];
      if (diffRow.kind == DiffRowKind.collapsed) continue;

      final InlineDeletedCodeZone? zone = zonesByRow[row - 1];
      // In the unified display `renderUnified` pairs every deleted row with an
      // `inserted` sibling (same `DiffRowKind.modified` split upstream), and
      // true inline view folds the deleted row into the modified row. The only
      // removed row left in the display is one owned by an inline
      // deleted-code zone (`inlineDiffDeletedCodeMargin.ts` paints a
      // `delete-sign` `−` per zone line); the `inserted` row is the modified
      // side and keeps the `insert-sign` `+`.
      final bool removed = unified
          ? diffRow.kind == DiffRowKind.deleted || zone != null
          : isOriginal &&
                (diffRow.kind == DiffRowKind.deleted ||
                    diffRow.kind == DiffRowKind.modified);
      final bool inserted = unified
          ? diffRow.kind == DiffRowKind.inserted ||
                diffRow.kind == DiffRowKind.modified
          : !isOriginal &&
                (diffRow.kind == DiffRowKind.inserted ||
                    diffRow.kind == DiffRowKind.modified);

      final double top = metrics.rowTop(row) - scrollTop;

      if (removed || inserted) {
        marker.color = removed ? theme.gutterRemoved : theme.gutterInserted;
        canvas.drawRect(
          Rect.fromLTWH(0, top, size.width, metrics.lineHeight),
          marker,
        );
      }

      final int lineNumber = lineNumbers[row - 1];
      final String label = labelForLineNumber(lineNumber);
      if (label.isNotEmpty) {
        final Color color = colorForLineNumber(lineNumber);
        final TextPainter painter = TextPainter(
          text: TextSpan(
            text: label,
            style: baseNumberStyle.copyWith(color: color),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final Offset offset = Offset(
          size.width - diffSignColumnWidth - painter.width,
          top + (metrics.lineHeight - painter.height) / 2,
        );
        painter.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: label,
            color: color,
            fontSize: baseNumberStyle.fontSize ?? metrics.fontSize,
            offset: offset,
            isSign: false,
            modelLine: lineNumber,
          ),
        );
        painter.dispose();
      }

      if (renderIndicators && (removed || inserted)) {
        final String signText = removed ? '−' : '+';
        final TextStyle style = signStyle;
        final TextPainter painter = TextPainter(
          text: TextSpan(text: signText, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final Offset offset = Offset(
          size.width - diffSignColumnWidth,
          top + (metrics.lineHeight - painter.height) / 2,
        );
        painter.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: signText,
            color: style.color ?? const Color(0x00000000),
            fontSize: diffSignFontSize,
            offset: offset,
            isSign: true,
            modelLine: lineNumber,
          ),
        );
        painter.dispose();
      }
    }
    lastPaintedTexts = painted;
  }

  @override
  bool shouldRepaint(DiffGutterPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      !identical(oldDelegate.rows, rows) ||
      !identical(oldDelegate.lineNumbers, lineNumbers) ||
      !identical(oldDelegate.inlineDeletedCodeZones, inlineDeletedCodeZones) ||
      oldDelegate.unified != unified ||
      oldDelegate.renderIndicators != renderIndicators ||
      oldDelegate.lineNumbersMode != lineNumbersMode ||
      !identical(oldDelegate.lineNumberRenderFn, lineNumberRenderFn) ||
      oldDelegate.cursorLine != cursorLine ||
      oldDelegate.finalModelLineNumber != finalModelLineNumber ||
      oldDelegate.renderFinalNewline != renderFinalNewline ||
      oldDelegate.finalLineIsEmpty != finalLineIsEmpty ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;

  @override
  bool shouldRebuildSemantics(DiffGutterPainter oldDelegate) => false;
}
