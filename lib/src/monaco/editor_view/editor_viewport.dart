// The virtualised editor viewport.
//
// 1:1 reference: `ViewLines`. It owns the decision "which rows exist", and it is
// the only place that turns a `Document` into widgets.
//
// The contract in one sentence: **the widget tree contains only the rows in the
// current window (+ overscan), and their vertical offsets come from `ViewLayout`**.
// Everything else — the layer stack, the decorations, the caret — is painted on
// top of this by callers. The viewport never computes a row's y itself.
//
// Why a `StatefulWidget` and not a `RenderObject`: the window changes with scroll,
// and Flutter's element reuse (`ValueKey(lineNumber)`) is what keeps row render
// objects alive across a scroll. Doing it below the widget layer would mean
// hand-rolling element reuse.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../controller/editor_options.dart' show MonacoRenderWhitespace;
import '../textbuffer/document.dart';
import '../textbuffer/line_injected_text.dart';
import '../textbuffer/range.dart';
import 'bracket_pair_colorizer.dart';
import 'display_text.dart';
import 'editor_line.dart';
import 'editor_line_metrics.dart';
import 'editor_inlay_hint.dart';
import 'editor_lines_viewport.dart';
import 'editor_row_source.dart';
import 'editor_row_window.dart';
import 'inlay_hints_layer.dart'
    show InlayHintCssProperties, injectedTextCellsForRun;
import 'line_heights.dart';
import 'long_lines_helper.dart';
import 'syntax_highlighter.dart';
import 'view_layout.dart';
import 'view_model.dart';
import 'view_zones.dart';

/// Renders a [Document] with only the visible rows materialised.
class EditorViewport extends StatefulWidget {
  const EditorViewport({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    this.overflowForeground,
    this.overflowStyle,
    this.hoveredOverflowRow,
    this.scrollOffset = Offset.zero,
    this.overscanRows = 1,
    this.highlighter,
    this.horizontalScrollOffset = 0,
    this.onContentWidthMeasured,
    this.viewModel,
    this.onRowRenderObject,
    this.layout,
    this.bracketColorizer,
    this.bracketColorPalette = const <int>[],
    this.renderWhitespace = MonacoRenderWhitespace.none,
    this.whitespaceColor,
    this.tabSize = 4,
    this.selections = const <Range>[],
    this.transformSpans,
    this.injectedDisplayText,
    this.injectedTextColors,
    this.injectedTextCssProperties,
    this.inlayHints = const <EditorInlayHint>[],
    this.lineHeights,
    this.viewZoneController,
    this.stopRenderingLineAfter,
  });

  final Document document;

  /// Fixed row height and character width.
  final EditorLineMetrics metrics;

  /// Base text style, used for rows the highlighter does not colour.
  final TextStyle textStyle;

  /// `.mtkoverflow` foreground for the `Show more` suffix (`button.foreground`
  /// with the CSS undefined-variable fallback), or null for the plain text
  /// style colour (premultiplied ARGB like the other layer colours).
  ///
  /// Only used when [overflowStyle] is null (legacy foreground-only suffix).
  final int? overflowForeground;

  /// `.mtkoverflow` paint style for the `Show more` suffix (`viewLines.css:34-46`):
  /// button background/foreground, contrast border, 1px border, 2px radius,
  /// 4px padding and the hover background/underline state. Null keeps the
  /// suffix as a plain foreground-only span.
  final OverflowingLineStyle? overflowStyle;

  /// View-space row whose `Show more` suffix is hovered, or null. Upstream
  /// `.mtkoverflow:hover { background-color: var(--vscode-button-hoverBackground) }`
  /// (`viewLines.css:44-46`).
  final int? hoveredOverflowRow;

  /// Optional syntax source. When null every row renders in [textStyle].
  ///
  /// The viewport calls this during `build`, which is why it is a plain object
  /// rather than something that notifies: tokenizing a line must not schedule a
  /// rebuild while one is running.
  final SyntaxHighlighter? highlighter;

  /// Horizontal scroll offset applied to every row.
  final double horizontalScrollOffset;

  /// Reports the widest row's width, in content coordinates.
  ///
  /// The viewport is the only place that shapes text, so it is the only place that
  /// knows the content's real width — and the scroll state needs that to clamp. It is
  /// a callback rather than a return value because it must run *after* layout, when the
  /// parent has already decided its size.
  ///
  /// Fires only when the width changes, so a per-frame callback cannot loop.
  final ValueChanged<double>? onContentWidthMeasured;

  /// Called when a row's render object is created or replaced, and with null when it goes
  /// away.
  ///
  /// The overlay layers need the row's shaped text to place selection rectangles exactly
  /// when the font is not strictly monospaced. This is how they find it: a render object is
  /// the only thing that knows where a glyph actually landed.
  final void Function(int rowNumber, RenderEditorLine? renderObject)?
  onRowRenderObject;

  /// Optional projection into view lines.
  ///
  /// Supplying one makes folding and word wrap visible: rows are then view lines, so a
  /// collapsed region occupies one row and a wrapped line occupies several. Without it
  /// the viewport renders one row per model line, which is the cheaper path and the
  /// behaviour every existing caller relies on.
  final ViewModel? viewModel;

  /// Vertical layout computed by the parent for this frame.
  ///
  /// When supplied (and still matching this widget's inputs) it is used as-is so
  /// the rows, the layer geometry and the parent's content height all read the
  /// same numbers. When omitted — standalone use and tests — the viewport builds
  /// an equivalent `ViewLayout` from its own constraints.
  final ViewLayout? layout;

  /// 括号着色器（可选）。为 null 时不做括号着色。
  final BracketColorizer? bracketColorizer;

  /// 括号着色使用的 ARGB 调色板（按主题切换时只需换它，不必清缓存）。
  final List<int> bracketColorPalette;

  /// `editor.renderWhitespace` mode.
  final MonacoRenderWhitespace renderWhitespace;

  /// `editorWhitespace.foreground`, used only for rendered whitespace markers.
  final Color? whitespaceColor;

  /// Tab stop size used for visual expansion.
  final int tabSize;

  /// Model selections, used by `renderWhitespace: selection`.
  final List<Range> selections;

  /// Optional last-step span transform (e.g. semantic token colours).
  final List<SyntaxSpan> Function(
    int modelLine,
    String text,
    List<SyntaxSpan> spans,
  )?
  transformSpans;

  /// Optional read-back of the model's injected text: the rendered line of one
  /// model line.
  ///
  /// Upstream renders inlay hints as decorations whose `before` / `after`
  /// options inject text into the line
  /// (`src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
  /// `_updateHintsDecorators`), and the line renderer asks the model for the
  /// resulting text (`LineInjectedText.applyInjectedText`). A host that owns
  /// such a layer
  /// (`InlayHintsInjectionLayer`, `inlay_hints_layer.dart`) supplies this hook
  /// to tell the viewport which lines carry injections; supplying it puts the
  /// row renderer on the injection path and retires the legacy [inlayHints]
  /// overlay (which stays available for hosts that keep their hints outside
  /// the model).
  ///
  /// The hook is the cheap per-line signal: the string it returns must be the
  /// model line with injected text applied, so a string whose length equals
  /// the model line means "nothing injected". The runs themselves are read from
  /// the model
  /// (`Document.getInjectedTextInInterval`, the query
  /// `TextModel.getLineInjectedText` makes) because the splice also needs their
  /// columns, `attachedData` and `widthInEm`.
  final String Function(int modelLine)? injectedDisplayText;

  /// Optional colours of one injected run, resolved by the host.
  ///
  /// Upstream resolves hint colours through `DynamicCssRules` class names
  /// (there is no CSS in Dart), so the host maps the run's `attachedData`
  /// (a `RenderedInlayHintLabelPart`) to `editorInlayHint*Foreground` /
  /// `editorInlayHint*Background`. Returning null leaves the run in the base
  /// text style.
  final ({Color? foreground, Color? background}) Function(LineInjectedText run)?
  injectedTextColors;

  /// Optional resolved per-run CSS properties of an inlay-hint label part,
  /// resolved by the host from its `InlayHintsInjectionLayer`:
  ///
  /// `(LineInjectedText run) => _inlayLayer?.cssPropertiesForRun(run)`
  ///
  /// Upstream writes these values onto the injected label span's inline style
  /// (`inlayHintsController.ts` `_updateHintsDecorators`): `fontSize`,
  /// `fontFamily` + fallback, `textDecoration: 'underline'` for an active link,
  /// `cursor`, and the `editor.inlayHints.padding` box (`padding` /
  /// `borderRadius`). Returning null (or leaving the hook unset) leaves the run
  /// in the base style, the behaviour before CSS properties were consumed.
  final InlayHintCssProperties? Function(LineInjectedText run)?
  injectedTextCssProperties;

  /// Model-positioned inlay hints injected into row text.
  final List<EditorInlayHint> inlayHints;

  /// Optional custom line heights (WP3 P2).
  ///
  /// When supplied, the viewport does not reuse a [layout] built without it: it
  /// computes its own `ViewLayout` (through `ViewModel.compute` when [viewModel]
  /// is present, identity projection otherwise) so rows are sized by
  /// `lineHeightFor` and positioned by `lineTop`.
  final LineHeightsManager? lineHeights;

  /// Optional view zones (WP3 P3): inter-line whitespace with optional widgets.
  ///
  /// Zones are resolved by `ViewLayout` (anchors mapped through [viewModel] when
  /// present), occupy their `height` in the scrollable content, and their
  /// builders are rendered in the same row container as rows. Hidden zones
  /// (height 0) are neither rendered nor hit. Pointer hit policy still belongs to
  /// the host: the viewport does not translate pointer events, so it relies on
  /// `ViewLayout.locateContentY` returning the zone for the host's hit tester.
  final ViewZoneController? viewZoneController;

  /// 1:1: `editor.stopRenderingLineAfter`; null or negative renders whole lines.
  ///
  /// When non-negative and shorter than a row's content, the row renders the
  /// first N characters followed by upstream's `Show more (<n> chars)` suffix.
  /// The parent (`MonacoEditorView`) supplies the live option value; standalone
  /// viewport callers keep the old untruncated behaviour by leaving this null.
  final int? stopRenderingLineAfter;

  /// Current scroll position; only `dy` affects which rows exist.
  final Offset scrollOffset;

  /// Extra rows built on each side of the visible band.
  final int overscanRows;

  @override
  State<EditorViewport> createState() => _EditorViewportState();
}

class _EditorViewportState extends State<EditorViewport> {
  late EditorRowWindow? _window;
  ViewLayout? _layout;

  /// Whether this build's document carries injected text at all.
  ///
  /// One model query per build from `Document.getInjectedTextDecorations()`
  /// (owner 0 — the owner `TextModel.getLineInjectedText` reads by default), so
  /// a host with no injections pays nothing per row and a plain
  /// `EditorViewport` behaves exactly as before.
  bool _hasInjectedTextThisBuild = false;

  /// The row source for the current widget, rebuilt when its inputs change.
  late EditorRowSource _rows;

  @override
  void initState() {
    super.initState();
    _rows = _buildRowSource();
    widget.document.addContentListener(_onContentChanged);
    widget.document.addDecorationListener(_onDecorationsChanged);
    widget.viewZoneController?.addListener(_onViewZonesChanged);
  }

  // A feature submitting/removing zones (CodeLens refresh, diff spacers) changes
  // both the content height and which builders are mounted; rebuild from the
  // controller rather than relying on the host to also call setState.
  void _onViewZonesChanged() {
    if (mounted) setState(() {});
  }

  /// Picks the view-space or model-space source.
  ///
  /// A `ViewModel` already rebuilds itself when the document changes, so this only has
  /// to rebuild when the *identity* of the inputs changes.
  EditorRowSource _buildRowSource() {
    final ViewModel? viewModel = widget.viewModel;
    if (viewModel != null) {
      return ViewModelRowSource(
        viewModel: viewModel,
        highlighter: widget.highlighter,
        bracketColorizer: widget.bracketColorizer,
      );
    }
    return ModelLineRowSource(
      lineCount: widget.document.getLineCount(),
      lineText: widget.document.getLineContent,
      highlighter: widget.highlighter,
      bracketColorizer: widget.bracketColorizer,
    );
  }

  @override
  void didUpdateWidget(EditorViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.document, widget.document)) {
      oldWidget.document.removeContentListener(_onContentChanged);
      oldWidget.document.removeDecorationListener(_onDecorationsChanged);
      widget.document.addContentListener(_onContentChanged);
      widget.document.addDecorationListener(_onDecorationsChanged);
    }
    if (!identical(oldWidget.viewZoneController, widget.viewZoneController)) {
      oldWidget.viewZoneController?.removeListener(_onViewZonesChanged);
      widget.viewZoneController?.addListener(_onViewZonesChanged);
    }
    // The row source caches the line count and reads through a `ViewModel` that may
    // have been swapped, so it is rebuilt whenever any of its inputs changes identity.
    if (!identical(oldWidget.document, widget.document) ||
        !identical(oldWidget.viewModel, widget.viewModel) ||
        !identical(oldWidget.highlighter, widget.highlighter) ||
        !identical(oldWidget.bracketColorizer, widget.bracketColorizer)) {
      _rows = _buildRowSource();
    }
  }

  @override
  void dispose() {
    widget.document.removeContentListener(_onContentChanged);
    widget.document.removeDecorationListener(_onDecorationsChanged);
    widget.viewZoneController?.removeListener(_onViewZonesChanged);
    super.dispose();
  }

  // A document edit can change the line count, so the window is recomputed even
  // when the scroll offset did not move.
  void _onContentChanged(DocumentContentChangedEvent event) {
    // An edit invalidates tokenization from the first changed line onward, because
    // line N's starting state is line N-1's ending state. Using the first change's
    // start line is conservative and correct: a later change can only invalidate more.
    final SyntaxHighlighter? highlighter = widget.highlighter;
    if (highlighter != null && event.changes.isNotEmpty) {
      // DocumentContentChange carries an offset range, not a line number; converting
      // through the *new* document would be wrong for deletions. `changes` expose
      // `range` in model coordinates, which is what tokenization keys on.
      //
      // The earliest changed line is the right invalidation point: a later change can
      // only invalidate more, never less. Invalidation marks rather than deletes, so the
      // highlighter still holds the pre-edit states it needs to stop early.
      int earliest = event.changes.first.range.startLineNumber;
      for (final DocumentContentChange change in event.changes) {
        if (change.range.startLineNumber < earliest) {
          earliest = change.range.startLineNumber;
        }
      }
      highlighter.invalidateFrom(earliest);
    }
    // 括号深度是跨行顺序计算的，编辑后的行同样要重新计算。
    if (widget.bracketColorizer != null && event.changes.isNotEmpty) {
      int earliest = event.changes.first.range.startLineNumber;
      for (final DocumentContentChange change in event.changes) {
        if (change.range.startLineNumber < earliest) {
          earliest = change.range.startLineNumber;
        }
      }
      widget.bracketColorizer!.invalidateFrom(earliest);
    }
    // A model-space source caches the line count; rebuild it so the row count follows
    // an insertion or deletion. A view-space source reads through the `ViewModel`,
    // which has already updated itself.
    if (widget.viewModel == null) _rows = _buildRowSource();
    if (mounted) setState(() => _window = null);
  }

  void _onDecorationsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double viewportHeight = c.maxHeight.isFinite ? c.maxHeight : 0;
        // `rowCount`, not `document.getLineCount()`: in view space a folded document
        // has fewer rows than lines, and sizing the scroll extent from the model line
        // count would leave dead space below the last row.
        final int rowCount = _rows.rowCount;
        final ViewLayout? provided = widget.layout;
        final bool reuseProvided =
            provided != null &&
            provided.viewLineCount == rowCount &&
            provided.scrollTop == widget.scrollOffset.dy &&
            (provided.viewportHeight - viewportHeight).abs() < 0.001 &&
            provided.overscanRows == widget.overscanRows &&
            provided.metrics.sameGeometry(widget.metrics) &&
            _providedMatchesDynamicInputs(provided);
        final ViewLayout layout;
        if (reuseProvided) {
          layout = provided;
        } else if (widget.viewModel != null) {
          // Dynamic inputs or no usable parent layout: resolve model-space
          // anchors and custom line heights through the projection. This is the
          // only path that can map zones on folded/wrapped lines correctly.
          layout = ViewLayout.compute(
            metrics: widget.metrics,
            viewModel: widget.viewModel!,
            scrollTop: widget.scrollOffset.dy,
            viewportHeight: viewportHeight,
            overscanRows: widget.overscanRows,
            lineHeights: widget.lineHeights,
            viewZoneController: widget.viewZoneController,
          );
        } else {
          layout = ViewLayout.forRowCount(
            metrics: widget.metrics,
            viewLineCount: rowCount,
            scrollTop: widget.scrollOffset.dy,
            viewportHeight: viewportHeight,
            overscanRows: widget.overscanRows,
            lineHeights: widget.lineHeights,
            viewZoneController: widget.viewZoneController,
          );
        }
        _layout = layout;
        final EditorRowWindow window = layout.window_;
        _window = window;

        // One model query per build decides whether the per-line hook can
        // answer "this line is injected" at all.
        _hasInjectedTextThisBuild =
            widget.injectedDisplayText != null &&
            widget.document.getInjectedTextDecorations().isNotEmpty;

        // Content width for horizontal scrolling. A monospace row's width is its column
        // count times the character width, so this does not need to shape the text a
        // second time — the rows will shape themselves during layout. A span with CSS
        // horizontal padding (`editor.inlayHints.padding` → `WidgetSpan` placeholders
        // built by `editor_line.dart`) shapes wider than its character grid by that
        // padding in pixels, so the row's rendered span padding is added before the
        // widest row is chosen. View zones may demand a wider content area
        // (`minWidthInPx`); fold that in.
        double rowsWidth = 0;
        // The row container positions rows itself from `offsetY`, so scrollOffset
        // goes to *it* rather than to a scroll view — one owner of the vertical
        // translation. Zones are materialised in the same container at
        // `ResolvedViewZone.top`; they occupy non-overlapping bands between rows.
        final List<Widget> children = <Widget>[];
        final List<ResolvedViewZone> zones = layout.zonesInViewport;
        int zoneIndex = 0;
        for (int row = window.firstBuilt; row <= window.lastBuilt; row++) {
          final String raw = _rows.textOf(row);
          final RenderedLineTruncation? truncation = truncateLineForRendering(
            raw,
            widget.stopRenderingLineAfter,
          );
          final int contentColumns = truncation == null
              ? visualColumnForRawIndex(raw, raw.length, widget.tabSize)
              : visualColumnForRawIndex(raw, truncation.limit, widget.tabSize) +
                    truncation.suffix.length;
          final int columns =
              contentColumns + _rows.indentOf(row) + _hintColumnsForRow(row);
          // Build the row's final `EditorLine` once and use it for both the width
          // measurement and the rendered slot, so the reported width sees the same
          // spans (bracket colouring, host transform, injected runs) the row shapes.
          final EditorLine line = _editorLineForRow(row);
          final double rowWidth =
              columns * widget.metrics.charWidth +
              _horizontalCssPaddingOf(line);
          if (rowWidth > rowsWidth) rowsWidth = rowWidth;

          final double rowTop = layout.lineTop(row);
          while (zoneIndex < zones.length && zones[zoneIndex].top < rowTop) {
            final Widget? zoneSlot = _buildViewZoneSlot(
              context,
              zones[zoneIndex],
              c.maxWidth,
            );
            if (zoneSlot != null) children.add(zoneSlot);
            zoneIndex++;
          }
          children.add(_buildEditorLineSlot(row, layout, line));
        }
        while (zoneIndex < zones.length) {
          final Widget? zoneSlot = _buildViewZoneSlot(
            context,
            zones[zoneIndex],
            c.maxWidth,
          );
          if (zoneSlot != null) children.add(zoneSlot);
          zoneIndex++;
        }
        final double zoneMinWidth = layout.minZoneWidth;
        _reportContentWidth(
          rowsWidth > zoneMinWidth ? rowsWidth : zoneMinWidth,
        );

        return ClipRect(
          child: SizedBox(
            width: c.maxWidth.isFinite ? c.maxWidth : 0,
            height: viewportHeight,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: EditorLinesViewport(
                    lineHeight: layout.defaultLineHeight,
                    scrollOffset: widget.scrollOffset.dy,
                    horizontalScrollOffset: widget.horizontalScrollOffset,
                    reversed: false,
                    children: children,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Whether a parent-provided [ViewLayout] was built with the same dynamic
  /// inputs (custom line heights / view zones) the viewport was given.
  ///
  /// Reusing a stale fixed-height layout would silently drop the new geometry, so
  /// any mismatch makes the viewport compute its own layout.
  bool _providedMatchesDynamicInputs(ViewLayout provided) {
    final LineHeightsManager? heights = widget.lineHeights;
    if (heights != null) {
      final bool hasCustom = heights.hasCustomHeights;
      if (hasCustom != provided.hasCustomLineHeights) return false;
      if (hasCustom && provided.lineHeightsRevision != heights.revision) {
        return false;
      }
    }
    final ViewZoneController? zones = widget.viewZoneController;
    if (zones != null) {
      final bool anyDeclared = zones.zones.isNotEmpty;
      if (anyDeclared || provided.resolvedZones.isNotEmpty) {
        if (provided.zonesRevision != zones.revision) return false;
      }
    }
    return true;
  }

  /// Builds the slot for one visible view zone, or null when the zone has no
  /// builder (it still reserves its height through `ViewLayout`).
  Widget? _buildViewZoneSlot(
    BuildContext context,
    ResolvedViewZone zone,
    double maxWidth,
  ) {
    final WidgetBuilder? builder = zone.spec.builder;
    if (builder == null) return null;
    final Widget child = builder(context);
    return EditorViewZoneSlot(
      key: ValueKey<String>('viewZone:${zone.id}'),
      offsetY: zone.top,
      height: zone.height,
      child: SizedBox(
        width: maxWidth.isFinite ? maxWidth : null,
        height: zone.height,
        child: child,
      ),
    );
  }

  /// Builds one row's final [EditorLine]: display text (tab/whitespace
  /// expansion), bracket colours on top of the syntax spans, the host span
  /// transform, injected text and the truncation suffix.
  ///
  /// One row is built once per build and its result feeds both the content-width
  /// measurement and the rendered slot, so the same spans determine the shaped
  /// row and the reported width.
  EditorLine _editorLineForRow(int row) {
    final int indent = _rows.indentOf(row);
    final String fullRawText = _rows.textOf(row);
    final RenderedLineTruncation? truncation = truncateLineForRendering(
      fullRawText,
      widget.stopRenderingLineAfter,
    );
    // Upstream truncates the raw line before token rendering/whitespace/decoration
    // handling, then appends the `Show more` part after all styled content.
    final String rawText = truncation == null
        ? fullRawText
        : fullRawText.substring(0, truncation.limit);
    final int modelLine = _rows.modelLineOf(row);
    final int startColumn = _rows.startColumnOf(row);
    final List<int> whitespaceOffsets = <int>[];
    final String display = buildDisplayText(
      rawText,
      widget.tabSize,
      mode: widget.renderWhitespace,
      modelStartColumn: startColumn,
      selections: _rowSelectionsFor(modelLine),
      onWhitespaceMarker: whitespaceOffsets.add,
    );
    String text = indent > 0 ? '${' ' * indent}$display' : display;
    final List<SyntaxSpan> rawSpans = truncation == null
        ? _rows.spansOf(row)
        : _clipSpansToPrefix(_rows.spansOf(row), truncation.limit);
    List<SyntaxSpan> spans = shiftSpansForTabs(
      rawSpans,
      rawText,
      widget.tabSize,
    );
    Map<int, int> brackets = <int, int>{
      for (final MapEntry<int, int> entry in _rows.bracketColorsOf(row).entries)
        if (truncation == null || entry.key < truncation.limit)
          visualColumnForRawIndex(rawText, entry.key, widget.tabSize):
              entry.value,
    };
    if (indent > 0) {
      spans = <SyntaxSpan>[
        for (final SyntaxSpan span in spans)
          span.withOffsets(span.start + indent, span.end + indent),
      ];
      brackets = <int, int>{
        for (final MapEntry<int, int> entry in brackets.entries)
          entry.key + indent: entry.value,
      };
    }
    if (brackets.isNotEmpty && widget.bracketColorPalette.isNotEmpty) {
      final int baseColor = (widget.textStyle.color ?? const Color(0xFF000000))
          .toARGB32();
      spans = applyBracketColors(
        spans,
        text.length,
        brackets,
        widget.bracketColorPalette,
        baseColor,
      );
    }
    if (widget.transformSpans != null) {
      spans = widget.transformSpans!(_rows.modelLineOf(row), text, spans);
    }
    final Color? whitespaceColor = widget.whitespaceColor;
    if (whitespaceColor != null && whitespaceOffsets.isNotEmpty) {
      spans = _applyWhitespaceColor(
        text: text,
        spans: spans,
        offsets: <int>[
          for (final int offset in whitespaceOffsets) offset + indent,
        ],
        color: whitespaceColor,
      );
    }
    // Injected text first: a host that supplies `injectedDisplayText` owns
    // hints as real model injections, and the legacy [EditorInlayHint] overlay
    // is then retired (one owner per row, never both).
    final List<LineInjectedText> injectedRuns = _injectedRunsForRow(
      row,
      rawText,
    );
    if (injectedRuns.isNotEmpty) {
      final ({String text, List<SyntaxSpan> spans}) injected =
          _applyInjectedRuns(
            text: text,
            spans: spans,
            runs: _injectedEntriesForRuns(injectedRuns, rawText),
            indent: indent,
            rawText: rawText,
          );
      text = injected.text;
      spans = injected.spans;
    } else {
      final List<EditorInlayHint> rowHints = _hintsForRow(row);
      final List<EditorInlayHint> visibleRowHints = truncation == null
          ? rowHints
          : rowHints
                .where(
                  (EditorInlayHint hint) => hint.column - 1 <= rawText.length,
                )
                .toList(growable: false);
      if (visibleRowHints.isNotEmpty) {
        final ({String text, List<SyntaxSpan> spans}) injected =
            _applyInjectedRuns(
              text: text,
              spans: spans,
              runs: <_InjectedRun>[
                for (final EditorInlayHint hint in visibleRowHints)
                  _InjectedRun(
                    rawIndex: (hint.column - 1).clamp(0, rawText.length),
                    content: hint.displayText,
                    foreground: hint.color,
                    background: hint.background,
                  ),
              ],
              indent: indent,
              rawText: rawText,
            );
        text = injected.text;
        spans = injected.spans;
      }
    }
    if (truncation != null) {
      // Upstream truncates the *model line* once (`ViewLine`); a wrapped model
      // line occupies several view rows, and the `Show more` suffix is drawn on
      // the LAST row only. Without this check every wrapped row got its own
      // suffix (`Show more (…)` repeated per row).
      final ViewModel? viewModel = widget.viewModel;
      final bool isLastRowOfModelLine = viewModel == null ||
          row >= viewModel.viewLineCount ||
          viewModel.getLine(row + 1).modelLineNumber != modelLine;
      if (isLastRowOfModelLine) {
        final int suffixStart = text.length;
        text = '$text${truncation.suffix}';
        // `.mtkoverflow` styling (`viewLines.css:34-46`): background from
        // `button.background` (fallback editor background), foreground from
        // `button.foreground` (fallback editor foreground), border 1px
        // `contrastBorder` (fallback `currentColor`), border-radius 2px,
        // padding 4px, and the hover background/underline state.
        final OverflowingLineStyle? overflowStyle = widget.overflowStyle;
        if (overflowStyle != null) {
          final bool hovered = widget.hoveredOverflowRow == row;
          spans = <SyntaxSpan>[
            ...spans,
            SyntaxSpan(
              start: suffixStart,
              end: text.length,
              foreground: overflowStyle.foreground.toARGB32(),
              background: overflowStyle
                  .backgroundFor(hovered: hovered)
                  .toARGB32(),
              fontStyle: hovered ? 4 : 0,
              cursor: hovered ? 'pointer' : null,
              paddingTop: kOverflowingLinePadding,
              paddingRight: kOverflowingLinePadding,
              paddingBottom: kOverflowingLinePadding,
              paddingLeft: kOverflowingLinePadding,
              borderRadiusTopLeft: kOverflowingLineBorderRadius,
              borderRadiusTopRight: kOverflowingLineBorderRadius,
              borderRadiusBottomRight: kOverflowingLineBorderRadius,
              borderRadiusBottomLeft: kOverflowingLineBorderRadius,
              borderColor: overflowStyle.border.toARGB32(),
              borderWidth: kOverflowingLineBorderWidth,
            ),
          ];
        } else {
          spans = <SyntaxSpan>[
            ...spans,
            SyntaxSpan(
              start: suffixStart,
              end: text.length,
              foreground:
                  widget.overflowForeground ??
                  widget.textStyle.color?.value ??
                  0xFF000000,
            ),
          ];
        }
      }
    }
    // In view space this is the row number; the gutter and hit-testing use
    // `modelLineOf` when they need the model line. Naming it `lineNumber` keeps
    // `EditorLine` unchanged for callers that do not fold.
    return EditorLine(
      lineNumber: _rows.isViewSpace ? _rows.modelLineOf(row) : row,
      text: text,
      spans: spans,
    );
  }

  /// Builds one row slot from the row's already-computed [line].
  Widget _buildEditorLineSlot(int row, ViewLayout layout, EditorLine line) {
    return EditorLineSlot(
      // Keyed by row, not by model line: a wrapped model line occupies several rows and
      // the keys must stay unique.
      key: ValueKey<int>(row),
      offsetY: layout.lineTop(row),
      // Passing the height through now keeps the slot contract ready for WP3 P2's
      // per-row heights; on the fixed-height path it always equals the container's
      // lineHeight.
      height: layout.lineHeightFor(row),
      child: _RowBinding(
        rowNumber: row,
        onRenderObject: widget.onRowRenderObject,
        child: EditorLineWidget.fromMetrics(
          line: line,
          style: widget.textStyle,
          metrics: widget.metrics,
          isViewZoneBackdrop: _isBackdropRowOfViewZone(row, layout),
        ),
      ),
    );
  }

  /// Whether [row]'s band lies inside a visible view zone.
  ///
  /// Zones and rows share `EditorLinesViewport`, and a zone can be materialised
  /// ahead of the rows it covers while the window still contains a row laid out
  /// at the same content-space offset (the zone is pushed when its `top` is
  /// below the row's, but a layout that grows a zone after the row window was
  /// computed leaves both in the tree). Upstream the zone node paints over
  /// `linesContent` and is the only hit target in its band, so such a row is a
  /// backdrop: it paints (under the zone) and declines the pointer.
  bool _isBackdropRowOfViewZone(int row, ViewLayout layout) {
    final List<ResolvedViewZone> zones = layout.zonesInViewport;
    if (zones.isEmpty) return false;
    final double top = layout.lineTop(row);
    final double bottom = top + layout.lineHeightFor(row);
    for (final ResolvedViewZone zone in zones) {
      if (!zone.isVisible || zone.height <= 0) continue;
      if (zone.top < bottom && zone.top + zone.height > top) return true;
    }
    return false;
  }

  /// Clips syntax spans to the rendered prefix when `stopRenderingLineAfter`
  /// truncates the line. Spans are half-open `[start, end)` offsets into the raw
  /// line.
  List<SyntaxSpan> _clipSpansToPrefix(List<SyntaxSpan> spans, int length) {
    if (length <= 0) return const <SyntaxSpan>[];
    return <SyntaxSpan>[
      for (final SyntaxSpan span in spans)
        if (span.start < length)
          span.withOffsets(span.start, span.end > length ? length : span.end),
    ];
  }

  List<SyntaxSpan> _applyWhitespaceColor({
    required String text,
    required List<SyntaxSpan> spans,
    required List<int> offsets,
    required Color color,
  }) {
    if (text.isEmpty || offsets.isEmpty) return spans;
    final List<SyntaxSpan?> cells = List<SyntaxSpan?>.filled(text.length, null);
    for (final SyntaxSpan span in spans) {
      final int start = span.start.clamp(0, text.length);
      final int end = span.end.clamp(0, text.length);
      for (int i = start; i < end; i++) {
        cells[i] = span;
      }
    }
    for (final int rawOffset in offsets) {
      if (rawOffset < 0 || rawOffset >= text.length) continue;
      final SyntaxSpan? base = cells[rawOffset];
      cells[rawOffset] = base == null
          ? SyntaxSpan(
              start: rawOffset,
              end: rawOffset + 1,
              foreground: color.toARGB32(),
            )
          : base
                .withOffsets(rawOffset, rawOffset + 1)
                .withForeground(color.toARGB32());
    }
    final List<SyntaxSpan> result = <SyntaxSpan>[];
    int i = 0;
    while (i < text.length) {
      final SyntaxSpan? span = cells[i];
      if (span == null) {
        i++;
        continue;
      }
      int end = i + 1;
      while (end < text.length && (cells[end]?.sameStyle(span) ?? false)) {
        end++;
      }
      result.add(span.withOffsets(i, end));
      i = end;
    }
    return result;
  }

  /// The model's injected runs of a row, sorted by column.
  ///
  /// Read through `Document.getInjectedTextInInterval` exactly as
  /// `TextModel.getLineInjectedText(lineNumber, ownerId)` reads, so the runs are
  /// the ones `LineInjectedText.applyInjectedText` would see. [rawText] is the
  /// visible prefix (a `stopRenderingLineAfter` truncation clips the runs with
  /// it, like the overlay path does).
  List<LineInjectedText> _injectedRunsForRow(int row, String rawText) {
    final String Function(int modelLine)? displayText =
        widget.injectedDisplayText;
    if (displayText == null || !_hasInjectedTextThisBuild) {
      return const <LineInjectedText>[];
    }
    // Injections belong to a model line's first row: a wrapped continuation
    // starts mid-line, the same rule the overlay path states with
    // `startColumn == 1`.
    if (_rows.startColumnOf(row) != 1) return const <LineInjectedText>[];
    final int modelLine = _rows.modelLineOf(row);
    // Cheap per-line answer: a same-length rendered line means the model line
    // came back unchanged, so this row has no injected text.
    if (displayText(modelLine).length == _rows.textOf(row).length) {
      return const <LineInjectedText>[];
    }
    final int startOffset = widget.document.getOffsetAt(modelLine, 1);
    return LineInjectedText.fromDecorations(
          widget.document.getInjectedTextInInterval(
            startOffset,
            startOffset + rawText.length,
          ),
        )
        .where(
          (LineInjectedText text) =>
              text.lineNumber == modelLine && text.column - 1 <= rawText.length,
        )
        .toList(growable: false);
  }

  /// The renderer's version of [runs]: model position plus the characters and
  /// colours a row needs.
  ///
  /// A width-only run (the `paddingLeft` / `paddingRight` whitespace of upstream
  /// `_getLayoutInfo`) is materialised on the character grid; a run that carries
  /// no content and no width contributes nothing and is dropped.
  List<_InjectedRun> _injectedEntriesForRuns(
    List<LineInjectedText> runs,
    String rawText,
  ) {
    final List<_InjectedRun> entries = <_InjectedRun>[];
    for (final LineInjectedText run in runs) {
      String content = run.options.content;
      if (content.isEmpty) {
        final int cells = _injectedCellsForRun(run);
        if (cells <= 0) continue;
        content = ' ' * cells;
      }
      final ({Color? foreground, Color? background})? colors = widget
          .injectedTextColors
          ?.call(run);
      entries.add(
        _InjectedRun(
          rawIndex: (run.column - 1).clamp(0, rawText.length),
          content: content,
          foreground: colors?.foreground,
          background: colors?.background,
          cssProperties: widget.injectedTextCssProperties?.call(run),
        ),
      );
    }
    return entries;
  }

  /// The character-grid width of one injected run (`injectedTextCellsForRun`),
  /// with this viewport's font metrics.
  ///
  /// The cell advance comes from the host's real text measurement of `' '` in
  /// the row font (`TextPainter` — upstream's canvas `measureText`); the fixed
  /// [EditorLineMetrics.charWidth] stays only as the fallback when the font
  /// cannot be measured.
  int _injectedCellsForRun(LineInjectedText run) => injectedTextCellsForRun(
    run,
    fontSize: widget.textStyle.fontSize ?? 0,
    charWidth: widget.metrics.charWidth,
    measureText: _measureSpaceWidth,
  );

  TextStyle? _spaceWidthStyle;
  double? _spaceWidth;

  /// Measures `' '` with the row's base [TextStyle] through a one-line
  /// `TextPainter` (the Flutter counterpart of canvas `measureText`).
  ///
  /// Cached per row style: a build asks for the same metric once per
  /// padding run, and the shaped rows shape with the same style.
  double _measureSpaceWidth(String text) {
    final TextStyle style = widget.textStyle;
    if (text == ' ' && _spaceWidthStyle == style && _spaceWidth != null) {
      return _spaceWidth!;
    }
    final double width = measureTextWithStyle(style, text);
    if (text == ' ') {
      _spaceWidthStyle = style;
      _spaceWidth = width.isFinite ? width : null;
    }
    return width;
  }

  List<EditorInlayHint> _hintsForRow(int row) {
    // One owner per row: a host that supplies the injection hook never reaches
    // the legacy overlay.
    if (widget.injectedDisplayText != null && _hasInjectedTextThisBuild) {
      return const <EditorInlayHint>[];
    }
    if (widget.inlayHints.isEmpty) return const <EditorInlayHint>[];
    if (_rows.startColumnOf(row) != 1) return const <EditorInlayHint>[];
    final int modelLine = _rows.modelLineOf(row);
    return <EditorInlayHint>[
      for (final EditorInlayHint hint in widget.inlayHints)
        if (hint.line == modelLine) hint,
    ]..sort((EditorInlayHint a, EditorInlayHint b) {
      final int c = a.column.compareTo(b.column);
      return c != 0 ? c : 0;
    });
  }

  int _hintColumnsForRow(int row) {
    final RenderedLineTruncation? truncation = truncateLineForRendering(
      _rows.textOf(row),
      widget.stopRenderingLineAfter,
    );
    final int maxRawIndex = truncation?.limit ?? _rows.textOf(row).length;
    final String rawText = truncation == null
        ? _rows.textOf(row)
        : _rows.textOf(row).substring(0, truncation.limit);
    final List<LineInjectedText> injectedRuns = _injectedRunsForRow(
      row,
      rawText,
    );
    if (injectedRuns.isNotEmpty) {
      int columns = 0;
      for (final LineInjectedText run in injectedRuns) {
        columns += run.options.content.length;
        if (run.options.content.isEmpty) {
          columns += _injectedCellsForRun(run);
        }
      }
      return columns;
    }
    int columns = 0;
    for (final EditorInlayHint hint in _hintsForRow(row)) {
      if (hint.column - 1 <= maxRawIndex) columns += hint.displayText.length;
    }
    return columns;
  }

  /// Splices injected text into a row's display text and migrates its spans.
  ///
  /// [runs] are in model coordinates (`rawIndex` into [rawText]); their display
  /// position is `indent + visual column`, so tab expansion, wrapping
  /// indentation and `stopRenderingLineAfter` clipping are handled in one place
  /// for both the model's injected runs and the legacy [EditorInlayHint]
  /// overlay.
  ({String text, List<SyntaxSpan> spans}) _applyInjectedRuns({
    required String text,
    required List<SyntaxSpan> spans,
    required List<_InjectedRun> runs,
    required int indent,
    required String rawText,
  }) {
    final int baseColor = (widget.textStyle.color ?? const Color(0xFF000000))
        .toARGB32();
    final List<({int pos, _InjectedRun run})> entries =
        <({int pos, _InjectedRun run})>[];
    for (final _InjectedRun run in runs) {
      final int rawIndex = run.rawIndex.clamp(0, rawText.length);
      final int visual =
          indent + visualColumnForRawIndex(rawText, rawIndex, widget.tabSize);
      entries.add((pos: visual.clamp(0, text.length), run: run));
    }
    entries.sort((a, b) => a.pos.compareTo(b.pos));

    int insertedAtOrBefore(int position) {
      int sum = 0;
      for (final entry in entries) {
        if (entry.pos <= position) sum += entry.run.content.length;
      }
      return sum;
    }

    int insertedBefore(int position) {
      int sum = 0;
      for (final entry in entries) {
        if (entry.pos < position) sum += entry.run.content.length;
      }
      return sum;
    }

    // Split original spans at hint positions so a hint never inherits the
    // syntax colours of the text around it.
    final List<SyntaxSpan> outSpans = <SyntaxSpan>[];
    for (final SyntaxSpan span in spans) {
      final int start = span.start.clamp(0, text.length);
      final int end = span.end.clamp(start, text.length);
      final List<int> cuts = <int>{
        for (final entry in entries)
          if (entry.pos > start && entry.pos < end) entry.pos,
        end,
      }.toList()..sort();
      int segmentStart = start;
      for (final int cut in cuts) {
        if (cut > segmentStart) {
          final int finalStart =
              segmentStart + insertedAtOrBefore(segmentStart);
          final int finalEnd = cut + insertedBefore(cut);
          if (finalEnd > finalStart) {
            outSpans.add(span.withOffsets(finalStart, finalEnd));
          }
        }
        segmentStart = cut;
      }
    }

    final StringBuffer buffer = StringBuffer();
    int baseCursor = 0;
    int outLength = 0;
    int entryIndex = 0;
    while (entryIndex < entries.length) {
      final int pos = entries[entryIndex].pos;
      final int copyEnd = pos.clamp(baseCursor, text.length);
      if (copyEnd > baseCursor) {
        buffer.write(text.substring(baseCursor, copyEnd));
        outLength += copyEnd - baseCursor;
      }
      baseCursor = copyEnd;
      while (entryIndex < entries.length && entries[entryIndex].pos == pos) {
        final ({int pos, _InjectedRun run}) entry = entries[entryIndex];
        final int start = outLength;
        buffer.write(entry.run.content);
        outLength += entry.run.content.length;
        outSpans.add(
          _injectedSyntaxSpan(entry.run, start, outLength, baseColor),
        );
        entryIndex++;
      }
    }
    if (baseCursor < text.length) {
      buffer.write(text.substring(baseCursor));
    }
    outSpans.sort((a, b) => a.start.compareTo(b.start));
    return (text: buffer.toString(), spans: outSpans);
  }

  List<({int startColumn, int endColumn})> _rowSelectionsFor(int modelLine) {
    if (widget.renderWhitespace != MonacoRenderWhitespace.selection) {
      return const <({int startColumn, int endColumn})>[];
    }
    final List<({int startColumn, int endColumn})> out =
        <({int startColumn, int endColumn})>[];
    for (final Range range in widget.selections) {
      if (modelLine < range.startLineNumber ||
          modelLine > range.endLineNumber) {
        continue;
      }
      final int start = modelLine == range.startLineNumber
          ? range.startColumn
          : 1;
      final int end = modelLine == range.endLineNumber
          ? range.endColumn
          : 1 << 30;
      if (end > start) out.add((startColumn: start, endColumn: end));
    }
    return out;
  }

  /// Horizontal CSS padding (left + right) the row's rendered spans add to the
  /// shaped paragraph.
  ///
  /// `editor_line.dart` lays `SyntaxSpan.paddingLeft` / `paddingRight` out as
  /// `WidgetSpan` placeholders, so a row carrying an
  /// `editor.inlayHints.padding` label is wider than its character grid by
  /// those pixels. Adding this to the grid estimate keeps `onContentWidthMeasured`
  /// in step with the shaped row (the scroll extent would otherwise
  /// under-report the padded label).
  double _horizontalCssPaddingOf(EditorLine line) {
    if (line.spans.isEmpty || line.text.isEmpty) return 0;
    double padding = 0;
    int cursor = 0;
    // Mirror `_buildTextLayout` in `editor_line.dart`: spans are consumed in
    // order, overlapping/empty spans contribute nothing, and a span that starts
    // before the cursor is clipped (its padding is still laid out for the
    // visible part).
    for (final SyntaxSpan span in line.spans) {
      final int start = span.start < cursor ? cursor : span.start;
      final int end = span.end > line.text.length ? line.text.length : span.end;
      if (end <= start) continue;
      // The CSS border sits outside the padding and adds to the shaped width
      // (`.mtkoverflow` has 1px border + 4px padding on both sides).
      padding += span.paddingLeft + span.paddingRight + 2 * span.borderWidth;
      cursor = end;
    }
    return padding;
  }

  /// Width of the widest visible row, reported once per build when it changed.
  ///
  /// Only *visible* rows are measured, so a file whose longest line is off-screen
  /// reports a smaller width until it scrolls into view. Monaco has the same property
  /// and handles it by widening the scrollable area as lines are discovered; the
  /// callback contract here is the same, so a host can do that.
  ///
  /// The reported row width is its character-grid estimate plus
  /// [_horizontalCssPaddingOf], the CSS horizontal padding the shaped row adds.
  double _reportContentWidth(double widestRow) {
    final double measured = widestRow + _gutterInset;
    final double? last = _lastReportedWidth;
    if (last == null || (measured - last).abs() > 0.5) {
      _lastReportedWidth = measured;
      // Deferred: the parent rebuilds in response, which cannot happen during layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onContentWidthMeasured?.call(measured);
      });
    }
    return measured;
  }

  double _gutterInset = 0;
  double? _lastReportedWidth;

  /// The window computed on the last build (for tests and diagnostics).
  EditorRowWindow? get debugWindow => _window;

  /// The vertical layout used on the last build (for tests and diagnostics).
  ViewLayout? get debugLayout => _layout;

  /// Rows currently materialised in the widget tree.
  int get debugMaterialisedRowCount {
    final EditorRowWindow? w = _window;
    return w == null ? 0 : w.builtCount;
  }

  /// Whether the last build's window differs from the one before it.
  bool get debugWindowChanged => _window != null;
}

/// One text run a row injects: its model position, the characters it contributes
/// and the colours the host attached to it.
///
/// [rawIndex] is a 0-based offset into the row's raw model text; the display
/// position is derived from it (`indent + visual column`), which is what keeps
/// the splice the same for tabs and wrapped indentation.
class _InjectedRun {
  const _InjectedRun({
    required this.rawIndex,
    required this.content,
    this.foreground,
    this.background,
    this.cssProperties,
  });

  final int rawIndex;
  final String content;
  final Color? foreground;
  final Color? background;

  /// Resolved inlay-hint label-part CSS properties (font size/family/fallback,
  /// active-link underline/cursor, padding box + radii), or null for the
  /// legacy overlay runs and width-only padding whitespace.
  final InlayHintCssProperties? cssProperties;
}

/// Builds the injected run's [SyntaxSpan], applying the resolved
/// [InlayHintCssProperties] the host returned for the run.
///
  /// CSS `padding` / `borderRadius` shorthands are expanded to the four CSS
  /// edges/corners here (the layer keeps upstream's shorthand strings; the
  /// renderer needs numbers). A malformed shorthand contributes no box rather
  /// than failing the row.
  ///
  /// `InlayHintCssProperties.verticalAlign` (`baseline` vs `middle`) and
  /// `unicodeBidi` (`isolate`) intentionally stay metadata on the resolved CSS
  /// object: Flutter has no per-span `vertical-align` baseline shift and a
  /// `TextSpan` has no `unicode-bidi: isolate` switch (direction is a
  /// paragraph-level property, and injecting Unicode isolate controls would
  /// change text offsets and caret mapping). They are therefore not mapped onto
  /// `SyntaxSpan` fields; the span carries font/decoration/padding only.
SyntaxSpan _injectedSyntaxSpan(
  _InjectedRun run,
  int start,
  int end,
  int baseColor,
) {
  final InlayHintCssProperties? css = run.cssProperties;
  final List<double>? padding = _parseCssPxShorthand(css?.padding);
  final List<double>? radius = _parseCssPxShorthand(css?.borderRadius);
  return SyntaxSpan(
    start: start,
    end: end,
    foreground: run.foreground?.toARGB32() ?? baseColor,
    background: run.background?.toARGB32(),
    fontSize: css?.fontSize.toDouble(),
    fontFamily: css?.fontFamily,
    fontFamilyFallback: css?.fontFamilyFallback,
    textDecoration: css?.textDecoration,
    cursor: css?.cursor,
    // CSS order: top, right, bottom, left.
    paddingTop: padding?.elementAtOrNull(0) ?? 0,
    paddingRight: padding?.elementAtOrNull(1) ?? 0,
    paddingBottom: padding?.elementAtOrNull(2) ?? 0,
    paddingLeft: padding?.elementAtOrNull(3) ?? 0,
    // CSS order: top-left, top-right, bottom-right, bottom-left.
    borderRadiusTopLeft: radius?.elementAtOrNull(0) ?? 0,
    borderRadiusTopRight: radius?.elementAtOrNull(1) ?? 0,
    borderRadiusBottomRight: radius?.elementAtOrNull(2) ?? 0,
    borderRadiusBottomLeft: radius?.elementAtOrNull(3) ?? 0,
  );
}

/// Expands a CSS `padding` / `border-radius` shorthand of `px` lengths to its
/// four values in CSS order (1, 2, 3 or 4 values, per CSS shorthand rules).
///
/// The inlay layer emits strings like `1px 3px` or `1px 0 1px 3px`; null is
/// returned for a missing or malformed value so the caller keeps zero padding.
List<double>? _parseCssPxShorthand(String? shorthand) {
  if (shorthand == null) return null;
  final List<double> values = <double>[];
  for (final String token in shorthand.trim().split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final String number = token.endsWith('px')
        ? token.substring(0, token.length - 2)
        : token;
    final double? value = double.tryParse(number);
    if (value == null || !value.isFinite || value < 0) return null;
    values.add(value);
  }
  switch (values.length) {
    case 1:
      return <double>[values[0], values[0], values[0], values[0]];
    case 2:
      return <double>[values[0], values[1], values[0], values[1]];
    case 3:
      return <double>[values[0], values[1], values[2], values[1]];
    case 4:
      return values;
    default:
      return null;
  }
}

/// Reports its child's `RenderEditorLine` to a callback as it mounts and unmounts.
///
/// A widget-layer shim rather than a render-object hook because the row's render object is
/// created by `EditorLineWidget`, and the viewport is the only widget that knows the row
/// number it belongs to.
class _RowBinding extends StatefulWidget {
  const _RowBinding({
    required this.rowNumber,
    required this.onRenderObject,
    required this.child,
  });

  final int rowNumber;
  final void Function(int rowNumber, RenderEditorLine? renderObject)?
  onRenderObject;
  final Widget child;

  @override
  State<_RowBinding> createState() => _RowBindingState();
}

class _RowBindingState extends State<_RowBinding> {
  RenderEditorLine? _renderObject;

  @override
  void initState() {
    super.initState();
    // Deferred: the child's render object does not exist until it has built.
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  @override
  void didUpdateWidget(_RowBinding oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  @override
  void dispose() {
    widget.onRenderObject?.call(widget.rowNumber, null);
    super.dispose();
  }

  void _report() {
    if (!mounted) return;
    // `_RowBinding` has exactly one child, so the render object below it is either the
    // child's own or a thin pass-through. Walk down while there is a single child box.
    RenderObject? node = context.findRenderObject();
    while (node is RenderBox && node is! RenderEditorLine) {
      final RenderObject? next = switch (node) {
        RenderProxyBox proxy => proxy.child,
        _ => null,
      };
      if (next == null) break;
      node = next;
    }
    if (node is RenderEditorLine && !identical(node, _renderObject)) {
      _renderObject = node;
      widget.onRenderObject?.call(widget.rowNumber, node);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
