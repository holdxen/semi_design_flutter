// The virtualised editor viewport.
//
// 1:1 reference: `ViewLines`. It owns the decision "which rows exist", and it is
// the only place that turns a `Document` into widgets.
//
// The contract in one sentence: **the widget tree contains only the rows in the
// current window (+ overscan), and their vertical offsets come from the fixed row
// height**. Everything else — the layer stack, the decorations, the caret — is
// painted on top of this by callers.
//
// Why a `StatefulWidget` and not a `RenderObject`: the window changes with scroll,
// and Flutter's element reuse (`ValueKey(lineNumber)`) is what keeps row render
// objects alive across a scroll. Doing it below the widget layer would mean
// hand-rolling element reuse.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../controller/editor_options.dart' show MonacoRenderWhitespace;
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'bracket_pair_colorizer.dart';
import 'display_text.dart';
import 'editor_line.dart';
import 'editor_line_metrics.dart';
import 'editor_inlay_hint.dart';
import 'editor_lines_viewport.dart';
import 'editor_row_source.dart';
import 'editor_row_window.dart';
import 'syntax_highlighter.dart';
import 'view_model.dart';

/// Renders a [Document] with only the visible rows materialised.
class EditorViewport extends StatefulWidget {
  const EditorViewport({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    this.scrollOffset = Offset.zero,
    this.overscanRows = 1,
    this.highlighter,
    this.horizontalScrollOffset = 0,
    this.onContentWidthMeasured,
    this.viewModel,
    this.onRowRenderObject,
    this.bracketColorizer,
    this.bracketColorPalette = const <int>[],
    this.renderWhitespace = MonacoRenderWhitespace.none,
    this.whitespaceColor,
    this.tabSize = 4,
    this.selections = const <Range>[],
    this.transformSpans,
    this.inlayHints = const <EditorInlayHint>[],
  });

  final Document document;

  /// Fixed row height and character width.
  final EditorLineMetrics metrics;

  /// Base text style, used for rows the highlighter does not colour.
  final TextStyle textStyle;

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

  /// Model-positioned inlay hints injected into row text.
  final List<EditorInlayHint> inlayHints;

  /// Current scroll position; only `dy` affects which rows exist.
  final Offset scrollOffset;

  /// Extra rows built on each side of the visible band.
  final int overscanRows;

  @override
  State<EditorViewport> createState() => _EditorViewportState();
}

class _EditorViewportState extends State<EditorViewport> {
  late EditorRowWindow? _window;

  /// The row source for the current widget, rebuilt when its inputs change.
  late EditorRowSource _rows;

  @override
  void initState() {
    super.initState();
    _rows = _buildRowSource();
    widget.document.addContentListener(_onContentChanged);
    widget.document.addDecorationListener(_onDecorationsChanged);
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
        final EditorRowWindow window = computeRowWindow(
          metrics: widget.metrics,
          scrollTop: widget.scrollOffset.dy,
          viewportHeight: viewportHeight,
          // `rowCount`, not `document.getLineCount()`: in view space a folded document
          // has fewer rows than lines, and sizing the scroll extent from the model line
          // count would leave dead space below the last row.
          totalLines: _rows.rowCount,
          overscanRows: widget.overscanRows,
        );
        _window = window;

        // Content width for horizontal scrolling. A monospace row's width is its column
        // count times the character width, so this does not need to shape the text a
        // second time — the rows will shape themselves during layout.
        int widestColumns = 0;
        for (int row = window.firstBuilt; row <= window.lastBuilt; row++) {
          final String raw = _rows.textOf(row);
          final int columns =
              visualColumnForRawIndex(raw, raw.length, widget.tabSize) +
              _rows.indentOf(row) +
              _hintColumnsForRow(row);
          if (columns > widestColumns) widestColumns = columns;
        }
        _reportContentWidth(widestColumns * widget.metrics.charWidth);

        // The row container positions rows itself from `offsetY`, so scrollOffset
        // goes to *it* rather than to a scroll view — one owner of the vertical
        // translation.
        return ClipRect(
          child: SizedBox(
            width: c.maxWidth.isFinite ? c.maxWidth : 0,
            height: viewportHeight,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: EditorLinesViewport(
                    lineHeight: widget.metrics.lineHeight,
                    scrollOffset: widget.scrollOffset.dy,
                    horizontalScrollOffset: widget.horizontalScrollOffset,
                    reversed: false,
                    children: <Widget>[
                      for (
                        int row = window.firstBuilt;
                        row <= window.lastBuilt;
                        row++
                      )
                        _buildEditorLineSlot(row),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Builds one row slot, applying bracket colors on top of the syntax spans when enabled.
  Widget _buildEditorLineSlot(int row) {
    final int indent = _rows.indentOf(row);
    final String rawText = _rows.textOf(row);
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
    List<SyntaxSpan> spans = shiftSpansForTabs(
      _rows.spansOf(row),
      rawText,
      widget.tabSize,
    );
    Map<int, int> brackets = <int, int>{
      for (final MapEntry<int, int> entry in _rows.bracketColorsOf(row).entries)
        visualColumnForRawIndex(rawText, entry.key, widget.tabSize):
            entry.value,
    };
    if (indent > 0) {
      spans = <SyntaxSpan>[
        for (final SyntaxSpan span in spans)
          SyntaxSpan(
            start: span.start + indent,
            end: span.end + indent,
            foreground: span.foreground,
            background: span.background,
            fontStyle: span.fontStyle,
          ),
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
    final List<EditorInlayHint> rowHints = _hintsForRow(row);
    if (rowHints.isNotEmpty) {
      final ({String text, List<SyntaxSpan> spans}) injected =
          _injectInlayHints(
            text: text,
            spans: spans,
            hints: rowHints,
            indent: indent,
            rawText: rawText,
          );
      text = injected.text;
      spans = injected.spans;
    }
    return EditorLineSlot(
      // Keyed by row, not by model line: a wrapped model line occupies several rows and
      // the keys must stay unique.
      key: ValueKey<int>(row),
      offsetY: widget.metrics.rowTop(row),
      child: _RowBinding(
        rowNumber: row,
        onRenderObject: widget.onRowRenderObject,
        child: EditorLineWidget.fromMetrics(
          line: EditorLine(
            // In view space this is the row number; the gutter and hit-testing use
            // `modelLineOf` when they need the model line. Naming it `lineNumber` keeps
            // `EditorLine` unchanged for callers that do not fold.
            lineNumber: _rows.isViewSpace ? _rows.modelLineOf(row) : row,
            text: text,
            spans: spans,
          ),
          style: widget.textStyle,
          metrics: widget.metrics,
        ),
      ),
    );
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
      cells[rawOffset] = SyntaxSpan(
        start: rawOffset,
        end: rawOffset + 1,
        foreground: color.toARGB32(),
        background: base?.background,
        fontStyle: base?.fontStyle ?? 0,
      );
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
      while (end < text.length &&
          cells[end]?.foreground == span.foreground &&
          cells[end]?.background == span.background &&
          cells[end]?.fontStyle == span.fontStyle) {
        end++;
      }
      result.add(
        SyntaxSpan(
          start: i,
          end: end,
          foreground: span.foreground,
          background: span.background,
          fontStyle: span.fontStyle,
        ),
      );
      i = end;
    }
    return result;
  }

  List<EditorInlayHint> _hintsForRow(int row) {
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
    int columns = 0;
    for (final EditorInlayHint hint in _hintsForRow(row)) {
      columns += hint.displayText.length;
    }
    return columns;
  }

  ({String text, List<SyntaxSpan> spans}) _injectInlayHints({
    required String text,
    required List<SyntaxSpan> spans,
    required List<EditorInlayHint> hints,
    required int indent,
    required String rawText,
  }) {
    final int baseColor = (widget.textStyle.color ?? const Color(0xFF000000))
        .toARGB32();
    final List<({int pos, EditorInlayHint hint, String display})> entries =
        <({int pos, EditorInlayHint hint, String display})>[];
    for (final EditorInlayHint hint in hints) {
      final int rawIndex = (hint.column - 1).clamp(0, rawText.length);
      final int visual =
          indent + visualColumnForRawIndex(rawText, rawIndex, widget.tabSize);
      entries.add((
        pos: visual.clamp(0, text.length),
        hint: hint,
        display: hint.displayText,
      ));
    }
    entries.sort((a, b) => a.pos.compareTo(b.pos));

    int insertedAtOrBefore(int position) {
      int sum = 0;
      for (final entry in entries) {
        if (entry.pos <= position) sum += entry.display.length;
      }
      return sum;
    }

    int insertedBefore(int position) {
      int sum = 0;
      for (final entry in entries) {
        if (entry.pos < position) sum += entry.display.length;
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
            outSpans.add(
              SyntaxSpan(
                start: finalStart,
                end: finalEnd,
                foreground: span.foreground,
                background: span.background,
                fontStyle: span.fontStyle,
              ),
            );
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
        final entry = entries[entryIndex];
        final int start = outLength;
        buffer.write(entry.display);
        outLength += entry.display.length;
        outSpans.add(
          SyntaxSpan(
            start: start,
            end: outLength,
            foreground: entry.hint.color?.toARGB32() ?? baseColor,
            background: entry.hint.background?.toARGB32(),
          ),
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

  /// Width of the widest visible row, reported once per build when it changed.
  ///
  /// Only *visible* rows are measured, so a file whose longest line is off-screen
  /// reports a smaller width until it scrolls into view. Monaco has the same property
  /// and handles it by widening the scrollable area as lines are discovered; the
  /// callback contract here is the same, so a host can do that.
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

  /// Rows currently materialised in the widget tree.
  int get debugMaterialisedRowCount {
    final EditorRowWindow? w = _window;
    return w == null ? 0 : w.builtCount;
  }

  /// Whether the last build's window differs from the one before it.
  bool get debugWindowChanged => _window != null;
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
