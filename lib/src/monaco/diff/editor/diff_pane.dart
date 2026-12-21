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

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerSignalEvent;
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        LogicalKeyboardKey,
        SystemMouseCursors;
import 'package:flutter/widgets.dart';

import '../../textbuffer/document.dart';
import 'diff_breadcrumbs.dart';
import 'diff_editor_pane.dart' show GutterPaintedText;
import 'diff_breadcrumb_icons.dart';
import 'diff_view_model.dart';
import '../../controller/editor_options.dart' show MonacoLineNumbers;
import '../../editor_view/editor_decoration.dart';
import '../../editor_view/editor_gutter.dart' show lineNumberLabel;
import '../../editor_view/layers/background_layer.dart' show EditorLayerColors;
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart';
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import 'diff_theme.dart';

/// Matches Monaco's line-decorations margin: the `+` / `-` sign column.
const double diffSignColumnWidth = 14;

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
    this.renderIndicators = true,
    this.persistentCollapseControl = false,
    this.breadcrumbsSource,
    this.onBreadcrumbTap,
    this.highlighter,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.cursorLine,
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

  /// Model line of the pane's primary cursor (relative/interval modes read it).
  final int? cursorLine;

  /// Last model line of the pane's document (interval mode shows it).
  int get finalModelLineNumber => document.getLineCount();

  @override
  State<DiffPane> createState() => _DiffPaneState();
}

class _DiffPaneState extends State<DiffPane> {
  /// Height of the invisible top/bottom reveal strips; the centre third stays
  /// the "unfold everything" target.
  double get _revealStripHeight => math.max(4, widget.metrics.lineHeight / 3);

  /// Fractional vertical drag distance accumulated on a reveal strip.
  double _dragLineAccum = 0;

  /// Focusable compact-disclosure targets, keyed by side + band id, so the
  /// disclosure keeps focus when its collapsed/expanded state rebuilds.
  final Map<String, FocusNode> _bandFocusNodes = <String, FocusNode>{};
  final Map<String, FocusNode> _breadcrumbFocusNodes = <String, FocusNode>{};

  FocusNode _bandFocusNode(String side, int id) => _bandFocusNodes.putIfAbsent(
    '$side:$id',
    () => FocusNode(debugLabel: 'DiffBand-$side-$id'),
  );

  FocusNode _breadcrumbFocusNode(String side, int id, int index) =>
      _breadcrumbFocusNodes.putIfAbsent(
        '$side:$id:$index',
        () => FocusNode(debugLabel: 'DiffBreadcrumb-$side-$id-$index'),
      );

  @override
  void dispose() {
    for (final FocusNode node in _bandFocusNodes.values) {
      node.dispose();
    }
    for (final FocusNode node in _breadcrumbFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    registerWheelScroll(
      event,
      widget.scroll,
      shiftPressed: shift,
      stepX: 0,
      stepY: 60,
    );
  }

  @override
  Widget build(BuildContext context) {
    final DiffPane pane = widget;
    final String side =
        pane.sideLabel ?? (pane.isOriginal ? 'original' : 'modified');

    return Focus(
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
                              padding: 10,
                              lineNumbersMode: pane.lineNumbersMode,
                              cursorLine: pane.cursorLine,
                              finalModelLineNumber: pane.finalModelLineNumber,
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
                      // unchanged-region bands.
                      showScrollbars: false,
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
                      onContentWidthChanged: (_) => setState(() {}),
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
                        listenable: pane.scroll,
                        builder: (BuildContext context, Widget? child) {
                          return _PaneScrollbars(
                            scroll: pane.scroll,
                            colors: pane.colors,
                            gutterWidth: pane.gutterWidth,
                            side: side,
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

    final double labelFontSize = math.max(10, widget.metrics.fontSize - 1);
    final TextStyle labelStyle = widget.textStyle.copyWith(
      color: widget.theme.unchangedRegionForeground,
      fontSize: labelFontSize,
    );
    final bool persistent = band.fullyRevealed;
    final bool compact = band.compact;
    // Upstream compact disclosure variant (`variant: 'compact'`): the band
    // centre is a focusable `role=button` with `aria-expanded`, and breadcrumb
    // items are focusable buttons. The compact overlay (`compactMode`) has no
    // controls at all.
    final bool disclosure = widget.persistentCollapseControl && !compact;
    final String visibleLabel = persistent
        ? 'Collapse unchanged lines'
        : '${band.hiddenLineCount} hidden lines';
    final String semanticLabel = disclosure
        ? (persistent
              ? 'Collapse unchanged lines'
              : 'Show ${band.hiddenLineCount} hidden lines')
        : visibleLabel;
    final FocusNode? disclosureFocus = disclosure
        ? _bandFocusNode(side, band.expandId)
        : null;

    if (compact) {
      // 1:1: `CompactCollapsedCodeOverlayWidget` — a compact, non-interactive
      // "N hidden lines" overlay (12 px in upstream; clamped to the row height
      // here so it never exceeds the placeholder row).
      final double height = math.min(12, widget.metrics.lineHeight);
      return Positioned(
        left: 0,
        right: 0,
        top: top + (widget.metrics.lineHeight - height) / 2,
        height: height,
        child: IgnorePointer(
          child: Container(
            key: ValueKey<String>('diff-unchanged-band-$side'),
            decoration: BoxDecoration(
              color: widget.theme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: widget.theme.border),
              ),
            ),
            padding: EdgeInsets.only(
              left: widget.showLineNumbers ? widget.gutterWidth : 0,
            ),
            alignment: Alignment.center,
            child: Text(
              visibleLabel,
              style: labelStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      );
    }

    // Upstream's `CollapsedCodeOverlayWidget` queries the **modified** hidden
    // range against the modified outline for every overlay, including the one
    // on the original pane (`hideUnchangedRegionsFeature.ts`: both widgets read
    // `_unchangedRegion.getHiddenModifiedRange(reader)`). The inline pane has
    // no separate original overlay either, so it also uses the modified range.
    final LineRange? hiddenRange = band.hiddenModifiedRange;
    final DiffEditorBreadcrumbsSource? source = widget.breadcrumbsSource;
    final List<DiffBreadcrumbItem> breadcrumbs =
        persistent || source == null || hiddenRange == null
        ? const <DiffBreadcrumbItem>[]
        : source.getBreadcrumbItems(hiddenRange);

    void activate({bool fromKeyboard = false}) {
      if (!fromKeyboard && disclosure && disclosureFocus != null) {
        disclosureFocus.requestFocus();
      }
      if (persistent) {
        final ValueChanged<int>? onCollapse = widget.onCollapse;
        if (onCollapse != null) {
          onCollapse(band.expandId);
        } else {
          widget.onExpand(band.expandId);
        }
      } else {
        widget.onExpand(band.expandId);
      }
    }

    KeyEventResult handleDisclosureKey(FocusNode node, KeyEvent event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final LogicalKeyboardKey key = event.logicalKey;
      if (key != LogicalKeyboardKey.enter &&
          key != LogicalKeyboardKey.numpadEnter &&
          key != LogicalKeyboardKey.space) {
        return KeyEventResult.ignored;
      }
      final bool hadFocus = disclosureFocus?.hasFocus ?? false;
      activate(fromKeyboard: true);
      if (hadFocus) {
        // The disclosure control stays in place across collapse/expand
        // (compact variant), so keep keyboard focus on it after the rebuild.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) disclosureFocus?.requestFocus();
        });
      }
      return KeyEventResult.handled;
    }

    Widget labelControl = Text(
      visibleLabel,
      style: labelStyle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (disclosure) {
      labelControl = Focus(
        key: ValueKey<String>('diff-unchanged-disclosure-$side'),
        focusNode: disclosureFocus,
        onKeyEvent: handleDisclosureKey,
        child: Semantics(
          button: true,
          expanded: persistent,
          label: semanticLabel,
          excludeSemantics: true,
          onTap: activate,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: activate,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: labelControl,
            ),
          ),
        ),
      );
    } else {
      labelControl = Semantics(
        button: true,
        label: semanticLabel,
        excludeSemantics: true,
        onTap: activate,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: activate,
          child: labelControl,
        ),
      );
    }

    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: widget.metrics.lineHeight,
      // The band is a click target ("N hidden lines" + chevron, or "Collapse
      // unchanged lines" for the persistent control): hovering it shows the
      // pointing-hand cursor instead of the text cursor the editor surface
      // sets for the rest of the pane.
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Single tap unfolds (or collapses the persistent control). The
          // label separately binds double click (upstream
          // `diff.hiddenLines.expandAll`: "Double click to unfold"); keeping
          // it on the label means the top/bottom strips and breadcrumbs stay
          // immediate (no double-tap arena hold on them).
          onTap: activate,
          child: Container(
            key: ValueKey<String>('diff-unchanged-band-$side'),
            decoration: BoxDecoration(
              color: widget.theme.unchangedRegionBackground,
              border: Border.symmetric(
                horizontal: BorderSide(color: widget.theme.border),
              ),
            ),
            child: Stack(
              children: <Widget>[
                // 1:1: `style.css` `.monaco-editor .diff-hidden-lines .center`:
                //
                // ```css
                // height: 24px;
                // box-shadow: inset 0 -5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow),
                //             inset 0 5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow);
                // ```
                //
                // Flutter decorations have no inset box-shadow, so the two
                // inset shadows become two short gradients anchored to the
                // band's top and bottom edges. The band itself is one row tall,
                // so the 5px shadow length is clamped to half the row.
                ..._buildBandShadows(),
                Positioned.fill(
                  // Monaco centres the label in the editor's *content* area: the
                  // margin column is reserved for the fold control. Without the
                  // left inset the label would drift left by half a gutter.
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: widget.showLineNumbers ? widget.gutterWidth : 0,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        // Both the label and the trail are flexible so a narrow
                        // pane never paints outside the band: the label
                        // ellipsizes only when a breadcrumb trail shares the
                        // row, and the trail scrolls horizontally when it has
                        // more items than fit.
                        Flexible(child: labelControl),
                        const SizedBox(width: 6),
                        // A painted chevron in a square the same height as the
                        // label is geometrically centred; the text glyph "⌄"
                        // sat on a different baseline and looked a couple of
                        // pixels high.
                        SizedBox(
                          width: labelFontSize,
                          height: labelFontSize,
                          child: CustomPaint(
                            key: ValueKey<String>(
                              'diff-unchanged-chevron-$side',
                            ),
                            painter: _ChevronPainter(
                              widget.theme.unchangedRegionForeground,
                              up: persistent,
                            ),
                          ),
                        ),
                        if (breadcrumbs.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 8),
                          Text('|', style: labelStyle),
                          const SizedBox(width: 8),
                          Flexible(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: <Widget>[
                                  for (
                                    int index = 0;
                                    index < breadcrumbs.length;
                                    index++
                                  ) ...<Widget>[
                                    _buildBreadcrumbItem(
                                      band,
                                      breadcrumbs[index],
                                      index,
                                      side,
                                      labelStyle,
                                      focusable: disclosure,
                                    ),
                                    if (index != breadcrumbs.length - 1)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        child: buildDiffBreadcrumbSeparator(
                                          size: labelFontSize + 1,
                                          color: widget
                                              .theme
                                              .unchangedRegionForeground,
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // Upstream's `CollapsedCodeOverlayWidget` puts clickable strips
                // along the top and bottom of the overlay
                // (`diff.hiddenLines.top` / `.bottom`): clicking them reveals
                // only the top/bottom of the run (`showMoreAbove` /
                // `showMoreBelow`). The centre keeps this port's existing
                // "unfold the whole run" tap target.
                if (!persistent && widget.onRevealAbove != null)
                  _buildRevealStrip(
                    band: band,
                    side: side,
                    above: true,
                    onTap: widget.onRevealAbove!,
                  ),
                if (!persistent && widget.onRevealBelow != null)
                  _buildRevealStrip(
                    band: band,
                    side: side,
                    above: false,
                    onTap: widget.onRevealBelow!,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The two inset shadows of the unchanged-region overlay's centre row.
  ///
  /// 1:1 reference: `style.css`
  ///
  /// ```css
  /// .monaco-editor .diff-hidden-lines .center {
  ///   height: 24px;
  ///   box-shadow: inset 0 -5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow),
  ///               inset 0 5px 5px -7px var(--vscode-diffEditor-unchangedRegionShadow);
  /// }
  /// ```
  ///
  /// Flutter's `BoxDecoration` only draws *outer* shadows, so the two inset
  /// shadows become two gradients anchored to the band's top and bottom edges.
  /// The 5px length is clamped to half the row height (the port's band is one
  /// row, upstream's centre is a fixed 24px) and the `-7px` spread — which makes
  /// upstream's shadow a soft edge wash rather than an opaque bar — is emitted
  /// as the gradient's fade.
  List<Widget> _buildBandShadows() {
    final double rowHeight = widget.metrics.lineHeight;
    final double shadowLength = math.min(5.0, rowHeight / 2);
    if (shadowLength <= 0) return const <Widget>[];
    final Color shadow = widget.theme.unchangedRegionShadow;
    final Color faded = shadow.withValues(alpha: 0);
    Widget gradient({required bool above}) => IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: above ? Alignment.topCenter : Alignment.bottomCenter,
            end: above ? Alignment.bottomCenter : Alignment.topCenter,
            colors: <Color>[shadow, faded],
          ),
        ),
      ),
    );
    return <Widget>[
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: shadowLength,
        child: gradient(above: true),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        height: shadowLength,
        child: gradient(above: false),
      ),
    ];
  }

  Widget _buildRevealStrip({
    required DiffCollapsedBand band,
    required String side,
    required bool above,
    required void Function(DiffCollapsedBand band) onTap,
  }) {
    final void Function(
      int expandId, {
      required bool above,
      required int deltaLines,
    })?
    onRevealByLines = widget.onRevealByLines;
    return Positioned(
      left: 0,
      right: 0,
      top: above ? 0 : null,
      bottom: above ? null : 0,
      height: _revealStripHeight,
      child: Semantics(
        button: true,
        label: above ? 'Show more lines above' : 'Show more lines below',
        child: GestureDetector(
          key: ValueKey<String>(
            'diff-reveal-${above ? 'above' : 'below'}-$side-${band.expandId}',
          ),
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(band),
          onVerticalDragStart: (_) => _dragLineAccum = 0,
          onVerticalDragUpdate: (DragUpdateDetails details) {
            if (onRevealByLines == null) return;
            _dragLineAccum += details.delta.dy;
            final double lineHeight = widget.metrics.lineHeight;
            if (lineHeight <= 0) return;
            final int lines = (_dragLineAccum / lineHeight).truncate();
            if (lines == 0) return;
            _dragLineAccum -= lines * lineHeight;
            onRevealByLines(band.expandId, above: above, deltaLines: lines);
          },
          onVerticalDragEnd: (_) => _dragLineAccum = 0,
          onVerticalDragCancel: () => _dragLineAccum = 0,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  Widget _buildBreadcrumbItem(
    DiffCollapsedBand band,
    DiffBreadcrumbItem item,
    int index,
    String side,
    TextStyle style, {
    bool focusable = false,
  }) {
    final double iconSize = (style.fontSize ?? 12) + 2;
    final Widget? icon = buildDiffBreadcrumbKindIcon(
      item.kind,
      key: ValueKey<String>(
        'diff-breadcrumb-icon-$side-${band.expandId}-$index',
      ),
      size: iconSize,
      color: style.color,
    );
    final Widget label = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[icon, const SizedBox(width: 3)],
        Text(item.name, style: style),
      ],
    );
    final Widget keyed = KeyedSubtree(
      key: ValueKey<String>('diff-breadcrumb-$side-${band.expandId}-$index'),
      child: label,
    );
    final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
    onTap = widget.onBreadcrumbTap;
    if (onTap == null) return keyed;
    final Widget tappable = Semantics(
      button: true,
      label: 'Go to ${item.name}',
      excludeSemantics: true,
      onTap: () => onTap(band, item),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(band, item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: keyed,
        ),
      ),
    );
    if (!focusable) return tappable;
    // Upstream compact variant: `div.breadcrumb-item` is `tabIndex=0`,
    // `role=button`, `aria-label="Go to {name}"` and activates on Enter/Space.
    final FocusNode node = _breadcrumbFocusNode(side, band.expandId, index);
    return Focus(
      key: ValueKey<String>(
        'diff-breadcrumb-focus-$side-${band.expandId}-$index',
      ),
      focusNode: node,
      onKeyEvent: (FocusNode focusNode, KeyEvent event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final LogicalKeyboardKey key = event.logicalKey;
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space) {
          onTap(band, item);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: tappable,
    );
  }
}

/// Vertical + horizontal scrollbars for one pane.
///
/// Mirrors `MonacoEditorView`'s internal wrapping (track-less thumbs, 10px thick,
/// tied to the shared `EditorScrollState`) but is layered above the diff bands.
class _PaneScrollbars extends StatelessWidget {
  const _PaneScrollbars({
    required this.scroll,
    required this.colors,
    required this.gutterWidth,
    required this.side,
  });

  static const double thickness = 10;

  final EditorScrollState scroll;
  final EditorLayerColors colors;
  final double gutterWidth;
  final String side;

  @override
  Widget build(BuildContext context) {
    final bool showVertical = scroll.canScrollVertically;
    final bool showHorizontal = scroll.canScrollHorizontally;
    final Color thumb = colors.foreground.withValues(alpha: 0.32);
    final Color thumbHover = colors.foreground.withValues(alpha: 0.62);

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
            width: thickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-vertical-scrollbar-$side'),
              axis: Axis.vertical,
              scrollOffset: scroll.scrollTop,
              maxScrollOffset: scroll.maxScrollTop,
              thumbFraction: scroll.contentHeight <= 0
                  ? 1
                  : scroll.viewportHeight / scroll.contentHeight,
              visible: true,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
              onScrollTo: (double target) =>
                  scroll.setScrollPosition(top: target),
            ),
          ),
        if (showHorizontal)
          Positioned(
            left: gutterWidth,
            right: showVertical ? thickness : 0,
            bottom: 0,
            height: thickness,
            child: EditorScrollbar(
              key: ValueKey<String>('diff-horizontal-scrollbar-$side'),
              axis: Axis.horizontal,
              scrollOffset: scroll.scrollLeft,
              maxScrollOffset: scroll.maxScrollLeft,
              thumbFraction: scroll.contentWidth <= 0
                  ? 1
                  : scroll.viewportWidth / scroll.contentWidth,
              visible: true,
              thumbColor: thumb,
              thumbHoverColor: thumbHover,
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
    required this.padding,
    this.lineNumbersMode = MonacoLineNumbers.on,
    this.cursorLine,
    this.finalModelLineNumber = 1,
  });

  /// `editor.lineNumbers` (`off/on/relative/interval`): the label painted for
  /// each row's model line (`lineNumberLabel`).
  final MonacoLineNumbers lineNumbersMode;

  /// Model line of the pane's primary cursor (relative mode measures from it;
  /// interval mode always shows it).
  final int? cursorLine;

  /// Last model line of the pane's document (interval mode shows it).
  final int finalModelLineNumber;

  /// The label painted for [lineNumber] under the current mode/state, or `''`
  /// when hidden. Exposed so tests can assert rendered labels without scraping
  /// the canvas.
  String labelForLineNumber(int lineNumber) => lineNumber > 0
      ? lineNumberLabel(
          mode: lineNumbersMode,
          modelLineNumber: lineNumber,
          cursorModelLineNumber: cursorLine ?? 1,
          finalModelLineNumber: finalModelLineNumber,
        )
      : '';

  /// The colour of the number painted for [lineNumber]: the inline deleted-code
  /// margin's numbers use `editorLineNumber.foreground`; the cursor line is
  /// `editorLineNumber.activeForeground` in `relative` mode.
  Color colorForLineNumber(int lineNumber) {
    if (lineNumbersMode == MonacoLineNumbers.relative &&
        cursorLine != null &&
        lineNumber == cursorLine) {
      return theme.lineNumberActiveForeground;
    }
    return theme.lineNumberForeground;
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
  final double padding;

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
      fontSize: metrics.fontSize - 1,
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
          size.width - diffSignColumnWidth - padding - painter.width,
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
          size.width -
              diffSignColumnWidth +
              (diffSignColumnWidth - painter.width) / 2,
          top + (metrics.lineHeight - painter.height) / 2,
        );
        painter.paint(canvas, offset);
        painted.add(
          GutterPaintedText(
            text: signText,
            color: style.color ?? const Color(0x00000000),
            fontSize: style.fontSize ?? metrics.fontSize - 1,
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
      oldDelegate.cursorLine != cursorLine ||
      oldDelegate.finalModelLineNumber != finalModelLineNumber ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;

  @override
  bool shouldRebuildSemantics(DiffGutterPainter oldDelegate) => false;
}

/// A down chevron centred in its box, used by the unchanged-region band.
class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color, {this.up = false});

  final Color color;

  /// Persistent collapse controls show an upward ("fold") chevron.
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final double from = up ? 0.62 : 0.38;
    final double to = up ? 0.38 : 0.62;
    final Path path = Path()
      ..moveTo(size.width * 0.2, size.height * from)
      ..lineTo(size.width * 0.5, size.height * to)
      ..lineTo(size.width * 0.8, size.height * from);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.up != up;
}
