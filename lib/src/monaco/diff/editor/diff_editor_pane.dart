// One side of the side-by-side diff editor, rendered as a **real inner editor**.
//
// 1:1 reference: VS Code `bfbf12b35b9` (1.148.0),
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorEditors.ts` and
// `diffEditorWidget.ts`: the diff editor is two inner `CodeEditorWidget`s whose
// views render the **model documents** directly; alignment comes from view zones
// (`components/diffEditorViewZones`), hiding from `setHiddenAreas`
// (`features/hideUnchangedRegionsFeature.ts`) and the collapsed band is a
// `PlaceholderViewZone` overlay.
//
// Migration status: `SemiDiffEditor` uses this pane for the **side-by-side**
// layout. The inline layout still renders through `DiffPane`'s display-document
// renderer: upstream's inline view is the modified editor with deleted-code
// *view zones* (`diffEditorViewZones.ts` + `inlineDiffDeletedCodeMargin.ts`),
// which is a separate migration step (it needs the deleted-code margin/content
// rendering). Both layouts share the same `DiffModel` and collapse state.
//
// This pane is the port's counterpart of one of those inner editors:
//
//   * the text is the real document (`controller.model`) rendered by
//     `MonacoEditorView` through a `ViewModel` — **no synthetic display rows**,
//     no spacer lines materialised into a document;
//   * alignment spacers are `ViewZoneSpec`s (`kind: diffSpacer`) carrying a
//     `diagonal-fill` placeholder, exactly the upstream `createFakeLinesDiv`;
//   * collapsed unchanged regions are hidden through `ViewModel.setHiddenAreas`
//     (the upstream `setHiddenAreas` projection hook)
//     and their band is a `ViewZoneSpec` (`kind: diffCollapsed`) of 24/40/12 px
//     whose builder renders the shared [DiffCollapsedBandWidget];
//   * decorations (`diffEditorDecorations.ts`) are applied in model coordinates;
//   * the margin (`+` / `−` signs and the changed-line gutter tint) is painted
//     from the same `ViewLayout` the editor uses, so zones/hidden lines move it
//     exactly like the text.

import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerSignalEvent, PointerScrollEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey, SystemMouseCursors;
import 'package:flutter/widgets.dart';

import '../../controller/monaco_editor_controller.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import '../../editor_view/editor_scrollbar.dart';
import '../../editor_view/layers/background_layer.dart'
    show EditorLayerColors;
import '../../editor_view/monaco_editor_view.dart';
import '../../editor_view/syntax_highlighter.dart';
import '../../editor_view/text_model.dart' show TextModel;
import '../../editor_view/view_layout.dart';
import '../../editor_view/view_model.dart';
import '../../editor_view/view_zones.dart';
import '../../textbuffer/document.dart';
import 'diff_breadcrumbs.dart';
import 'diff_collapsed_band.dart';
import 'diff_editor_view_zones.dart';
import 'diff_theme.dart';
import 'diff_view_model.dart';

/// Matches Monaco's line-decorations margin: the `+` / `-` sign column.
const double diffSignColumnWidth = 14;

/// One side-by-side pane backed by an inner editor.
class DiffEditorPane extends StatefulWidget {
  const DiffEditorPane({
    super.key,
    required this.controller,
    required this.document,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    required this.scroll,
    required this.gutterWidth,
    required this.projection,
    required this.isOriginal,
    required this.theme,
    required this.showLineNumbers,
    required this.showIndentGuides,
    required this.showScrollbars,
    required this.renderIndicators,
    required this.persistentCollapseControl,
    required this.onExpand,
    this.onCollapse,
    this.onRevealAbove,
    this.onRevealBelow,
    this.onRevealByLines,
    this.breadcrumbsSource,
    this.onBreadcrumbTap,
    this.highlighter,
    this.sideLabel,
    this.onPreviewKeyEvent,
  });

  /// The inner editor's controller — the source of truth for selections, edits
  /// and the document (`controller.model`).
  final MonacoEditorController controller;

  /// The document being rendered: `controller.model` (upstream
  /// `this._editors.modified.getModel()`).
  final Document document;

  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;

  /// Shared scroll state (both panes scroll as one, upstream's synchronized
  /// scrolling).
  final EditorScrollState scroll;

  final double gutterWidth;

  /// Model-space projection: spacer zones, hidden ranges, band zones,
  /// decorations and margin sign lines.
  final DiffEditorProjection projection;

  final bool isOriginal;
  final SemiDiffTheme theme;
  final bool showLineNumbers;
  final bool showIndentGuides;
  final bool showScrollbars;

  /// `diffEditor.renderIndicators`: paint the `+` / `−` margin signs.
  final bool renderIndicators;
  final bool persistentCollapseControl;

  final void Function(int expandId) onExpand;
  final void Function(int expandId)? onCollapse;
  final void Function(DiffCollapsedBand band)? onRevealAbove;
  final void Function(DiffCollapsedBand band)? onRevealBelow;
  final void Function(
    int expandId, {
    required bool above,
    required int deltaLines,
  })?
  onRevealByLines;
  final DiffEditorBreadcrumbsSource? breadcrumbsSource;
  final void Function(DiffCollapsedBand band, DiffBreadcrumbItem item)?
  onBreadcrumbTap;
  final SyntaxHighlighter? highlighter;

  /// `original` / `modified`; keep only for widget keys.
  final String? sideLabel;

  /// Diff-editor key bindings that must win over the inner editor's keymap.
  ///
  /// Upstream binds F7 / Shift+F7 / Alt+F5 in the *diff editor's* context scope,
  /// so the inner editors never consume them. The port's `MonacoEditorView`
  /// dispatches through the standalone editor keymap first (where F7 belongs to
  /// `editor.action.wordHighlight.next`), so the diff widget hands its handler
  /// to the view as `onPreviewKeyEvent`, which runs before that dispatch.
  final KeyEventResult Function(KeyEvent event)? onPreviewKeyEvent;

  @override
  State<DiffEditorPane> createState() => _DiffEditorPaneState();
}

class _DiffEditorPaneState extends State<DiffEditorPane> {
  late ViewModel _viewModel;
  final ViewZoneController _zoneController = ViewZoneController();

  String get _side => widget.sideLabel ?? (widget.isOriginal ? 'original' : 'modified');

  @override
  void initState() {
    super.initState();
    _viewModel = ViewModel(TextModel.wrap(widget.document));
    widget.controller.attachViewModel(_viewModel);
    _applyProjection();
  }

  @override
  void didUpdateWidget(DiffEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      oldWidget.controller.attachViewModel(null);
      _viewModel.dispose();
      _viewModel = ViewModel(TextModel.wrap(widget.document));
      widget.controller.attachViewModel(_viewModel);
      _applyProjection();
      return;
    }
    if (!identical(oldWidget.projection, widget.projection)) {
      _applyProjection();
    }
  }

  @override
  void dispose() {
    widget.controller.attachViewModel(null);
    _zoneController.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  /// Publishes the projection to the inner editor: hidden areas
  /// (`setHiddenAreas`), alignment zones and band zones.
  void _applyProjection() {
    final DiffEditorProjection projection = widget.projection;
    // `hideUnchangedRegionsFeature.ts`:
    // `modified.setHiddenAreas(regions.map(r => r.getHiddenModifiedRange()))`.
    // 1:1: `ViewModel.setHiddenAreas` hides the whole range (the first line
    // included), unlike a fold which keeps its head row.
    _viewModel.setHiddenAreas(<({int startLineNumber, int endLineNumberExclusive})>[
      for (final LineRange range in projection.hiddenRanges)
        (
          startLineNumber: range.startLineNumber,
          endLineNumberExclusive: range.endLineNumberExclusive,
        ),
    ]);
    _zoneController.setZones(<ViewZoneSpec>[
      for (final DiffSpacerZone spacer in projection.spacers)
        ViewZoneSpec(
          id: 'spacer-${spacer.changeIndex}',
          afterModelLine: spacer.afterModelLine,
          heightInPx: spacer.heightPx,
          showInHiddenAreas: true,
          hitPolicy: ViewZoneHitPolicy.capture,
          kind: ViewZoneKind.diffSpacer,
          builder: (BuildContext context) => _DiffSpacerPlaceholder(
            key: ValueKey<String>(
              'diff-spacer-$_side-${spacer.changeIndex}',
            ),
            color: widget.theme.diagonalFill,
          ),
        ),
      // The band reserves its placeholder space through the zone; the widget
      // itself is drawn as a pane overlay above the editor (see [_buildBands]):
      // the port's `EditorViewport` does not forward pointer events into zone
      // content, so taps/cursor would never reach a zone-hosted band. Upstream
      // hosts the overlay's DOM node inside the `IViewZone`; the resulting
      // geometry is identical (same rect, same 24/40/12 px height).
      for (final DiffBandZone zone in projection.bands)
        ViewZoneSpec(
          id: 'band-${zone.band.expandId}',
          afterModelLine: zone.afterModelLine,
          heightInPx: zone.heightPx,
          showInHiddenAreas: true,
          hitPolicy: ViewZoneHitPolicy.nearestLine,
          kind: ViewZoneKind.diffCollapsed,
        ),
    ]);
  }

  /// The collapsed unchanged-region bands, positioned at the placeholder zones
  /// the view layout reserved (`PlaceholderViewZone` in upstream).
  ///
  /// They live above the editor content so the label, breadcrumbs and the
  /// top/bottom reveal strips are hit-testable (the old display-document pane
  /// did the same with a `Positioned` overlay).
  Widget _buildBands() {
    final List<DiffBandZone> bands = widget.projection.bands;
    if (bands.isEmpty) return const SizedBox.shrink();
    final Map<String, DiffBandZone> byZoneId = <String, DiffBandZone>{
      for (final DiffBandZone zone in bands)
        'band-${zone.band.expandId}': zone,
    };
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[_zoneController, widget.scroll]),
      builder: (BuildContext context, Widget? child) {
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final ViewLayout layout = ViewLayout.compute(
              metrics: widget.metrics,
              viewModel: _viewModel,
              scrollTop: widget.scroll.scrollTop,
              viewportHeight: constraints.maxHeight,
              viewZoneController: _zoneController,
            );
            final double scrollTop = widget.scroll.scrollTop;
            return Stack(
              children: <Widget>[
                for (final ResolvedViewZone zone in layout.resolvedZones)
                  if (zone.kind == ViewZoneKind.diffCollapsed &&
                      zone.isVisible &&
                      byZoneId.containsKey(zone.spec.id))
                    Positioned(
                      left: 0,
                      right: 0,
                      top: zone.top - scrollTop,
                      height: zone.height,
                      child: _buildBand(byZoneId[zone.spec.id]!.band),
                    ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildBand(DiffCollapsedBand band) => DiffCollapsedBandWidget(
    band: band,
    side: _side,
    metrics: widget.metrics,
    textStyle: widget.textStyle,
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
  );

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    registerWheelScroll(
      event,
      widget.scroll,
      shiftPressed: shift,
      stepX: 60,
      stepY: 60,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      // The `MonacoEditorView` focus node inside is the traversal target;
      // `hasFocus` includes descendants, so this fires when the caret enters or
      // leaves the pane.
      canRequestFocus: false,
      onFocusChange: (_) => setState(() {}),
      child: Listener(
        // Catches the wheel over the margin, the bands and the scrollbars, which
        // absorb the hit test before the content's own listener.
        onPointerSignal: _handlePointerSignal,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (widget.showLineNumbers)
                    SizedBox(
                      width: widget.gutterWidth,
                      child: ListenableBuilder(
                        listenable: _zoneController,
                        builder: (BuildContext context, Widget? child) {
                          return _DiffEditorGutter(
                            scroll: widget.scroll,
                            viewModel: _viewModel,
                            zones: _zoneController,
                            metrics: widget.metrics,
                            textStyle: widget.textStyle,
                            theme: widget.theme,
                            projection: widget.projection,
                            renderIndicators: widget.renderIndicators,
                            side: _side,
                          );
                        },
                      ),
                    ),
                  Expanded(
                    child: MonacoEditorView(
                      document: widget.document,
                      controller: widget.controller,
                      metrics: widget.metrics,
                      textStyle: widget.textStyle,
                      colors: widget.colors,
                      scrollState: widget.scroll,
                      viewModel: _viewModel,
                      viewZoneController: _zoneController,
                      decorations: widget.projection.decorations,
                      showCurrentLine: false,
                      showIndentGuides: widget.showIndentGuides,
                      // The pane owns the scrollbars so they can sit above the
                      // bands and the margin.
                      showScrollbars: false,
                      focusable: true,
                      showCaretWhenUnfocused: false,
                      mouseStyle: EditorMouseStyle.text,
                      highlighter: widget.highlighter,
                      onPreviewKeyEvent: widget.onPreviewKeyEvent,
                      onCaretMoved: (_) => setState(() {}),
                      onSelectionChanged: (_) => setState(() {}),
                      onContentWidthChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: _buildBands(),
            ),
            if (widget.showScrollbars)
              Positioned.fill(
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints c) {
                      return ListenableBuilder(
                        listenable: widget.scroll,
                        builder: (BuildContext context, Widget? child) =>
                            _DiffPaneScrollbars(
                              scroll: widget.scroll,
                              colors: widget.colors,
                              gutterWidth: widget.gutterWidth,
                              side: _side,
                            ),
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
}

/// The pane margin: changed-line gutter tint, model line numbers and the
/// `+` / `−` signs, positioned with the editor's own `ViewLayout`.
class _DiffEditorGutter extends StatelessWidget {
  const _DiffEditorGutter({
    required this.scroll,
    required this.viewModel,
    required this.zones,
    required this.metrics,
    required this.textStyle,
    required this.theme,
    required this.projection,
    required this.renderIndicators,
    required this.side,
  });

  final EditorScrollState scroll;
  final ViewModel viewModel;
  final ViewZoneController zones;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final SemiDiffTheme theme;
  final DiffEditorProjection projection;
  final bool renderIndicators;
  final String side;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: scroll,
      builder: (BuildContext context, Widget? child) {
        return CustomPaint(
          key: ValueKey<String>('diff-gutter-$side'),
          painter: DiffEditorGutterPainter(
            metrics: metrics,
            scrollTop: scroll.scrollTop,
            viewModel: viewModel,
            zones: zones,
            signLines: projection.signLines,
            isOriginal: side == 'original',
            renderIndicators: renderIndicators,
            theme: theme,
            textStyle: textStyle,
            padding: 10,
          ),
        );
      },
    );
  }
}

class DiffEditorGutterPainter extends CustomPainter {
  DiffEditorGutterPainter({
    required this.metrics,
    required this.scrollTop,
    required this.viewModel,
    required this.zones,
    required this.signLines,
    required this.isOriginal,
    required this.renderIndicators,
    required this.theme,
    required this.textStyle,
    required this.padding,
  });

  final EditorLineMetrics metrics;
  final double scrollTop;
  final ViewModel viewModel;
  final ViewZoneController zones;

  /// Changed model lines for this side (`diffEditorDecorations.ts` lines).
  final Set<int> signLines;
  final bool isOriginal;
  final bool renderIndicators;
  final SemiDiffTheme theme;
  final TextStyle textStyle;
  final double padding;

  @override
  void paint(Canvas canvas, Size size) {
    final ViewLayout layout = ViewLayout.compute(
      metrics: metrics,
      viewModel: viewModel,
      scrollTop: scrollTop,
      viewportHeight: size.height,
      viewZoneController: zones,
    );
    final ({int startLineNumber, int endLineNumber}) range =
        layout.visibleRowRange;
    final TextStyle numberStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.55),
      fontSize: metrics.fontSize,
    );
    final TextStyle signStyle = textStyle.copyWith(
      color: textStyle.color?.withValues(alpha: 0.7),
      fontSize: metrics.fontSize - 1,
    );
    final Paint fill = Paint();

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      final int modelLine = viewModel.getLine(row).modelLineNumber;
      // Wrapped continuation rows do not repeat the number.
      if (row > 1 && viewModel.getLine(row - 1).modelLineNumber == modelLine) {
        continue;
      }
      final double top = layout.lineTop(row) - scrollTop;
      final double rowHeight = layout.lineHeightFor(row);
      final bool changed = signLines.contains(modelLine);
      if (changed) {
        fill.color = isOriginal ? theme.gutterRemoved : theme.gutterInserted;
        canvas.drawRect(Rect.fromLTWH(0, top, size.width, rowHeight), fill);
      }

      final TextPainter number = TextPainter(
        text: TextSpan(text: '$modelLine', style: numberStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      number.paint(
        canvas,
        Offset(
          size.width - diffSignColumnWidth - padding - number.width,
          top + (rowHeight - number.height) / 2,
        ),
      );
      number.dispose();

      if (renderIndicators && changed) {
        final TextPainter sign = TextPainter(
          text: TextSpan(text: isOriginal ? '−' : '+', style: signStyle),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        sign.paint(
          canvas,
          Offset(
            size.width -
                diffSignColumnWidth +
                (diffSignColumnWidth - sign.width) / 2,
            top + (rowHeight - sign.height) / 2,
          ),
        );
        sign.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(DiffEditorGutterPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.viewModel != viewModel ||
      oldDelegate.zones.revision != zones.revision ||
      oldDelegate.signLines.length != signLines.length ||
      oldDelegate.isOriginal != isOriginal ||
      oldDelegate.renderIndicators != renderIndicators ||
      oldDelegate.theme != theme ||
      oldDelegate.metrics != metrics ||
      oldDelegate.textStyle != textStyle;
}

/// The `diagonal-fill` placeholder that fills an alignment spacer zone.
///
/// 1:1: `createFakeLinesDiv()` returns a div with class `diagonal-fill`; the rule
/// (`style.css:445`) paints `diffEditor.diagonalFill` stripes.
class _DiffSpacerPlaceholder extends StatelessWidget {
  const _DiffSpacerPlaceholder({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _DiagonalFillPainter(color),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _DiagonalFillPainter extends CustomPainter {
  const _DiagonalFillPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    const double step = 6;
    for (double x = -size.height; x < size.width; x += step) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stroke,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DiagonalFillPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Vertical + horizontal scrollbars for one pane (same geometry as the inline
/// pane's, layered above the margin and content).
class _DiffPaneScrollbars extends StatelessWidget {
  const _DiffPaneScrollbars({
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

/// Line-height-aware helper used by the widget when it needs the px offset of a
/// model line for navigation (upstream `revealRangeInCenter`).
double diffScrollOffsetForModelLine({
  required ViewModel viewModel,
  required EditorLineMetrics metrics,
  required ViewZoneController zones,
  required int modelLineNumber,
  required double viewportHeight,
  required double lineHeight,
}) {
  final int viewLine = viewModel.modelToViewLine(modelLineNumber);
  if (viewLine <= 0) return 0;
  final ViewLayout layout = ViewLayout.compute(
    metrics: metrics,
    viewModel: viewModel,
    scrollTop: 0,
    viewportHeight: viewportHeight,
    viewZoneController: zones,
  );
  final double top = layout.lineTop(viewLine);
  return math.max(0, top - (viewportHeight - lineHeight) / 2);
}

/// Kept for the widget's mouse cursor over the diff surface.
const MouseCursor diffPaneTextCursor = SystemMouseCursors.text;
