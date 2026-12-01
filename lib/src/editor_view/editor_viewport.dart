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

import '../textbuffer/document.dart';
import 'editor_line.dart';
import 'editor_line_metrics.dart';
import 'editor_lines_viewport.dart';
import 'editor_row_window.dart';

/// Renders a [Document] with only the visible rows materialised.
class EditorViewport extends StatefulWidget {
  const EditorViewport({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    this.scrollOffset = Offset.zero,
    this.overscanRows = 2,
  });

  final Document document;

  /// Fixed row height and character width.
  final EditorLineMetrics metrics;

  /// Base text style. Token colours are applied per row later.
  final TextStyle textStyle;

  /// Current scroll position; only `dy` affects which rows exist.
  final Offset scrollOffset;

  /// Extra rows built on each side of the visible band.
  final int overscanRows;

  @override
  State<EditorViewport> createState() => _EditorViewportState();
}

class _EditorViewportState extends State<EditorViewport> {
  late EditorRowWindow? _window;

  @override
  void initState() {
    super.initState();
    widget.document.addContentListener(_onContentChanged);
    widget.document.addDecorationListener(_onDecorationsChanged);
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
  }

  @override
  void dispose() {
    widget.document.removeContentListener(_onContentChanged);
    widget.document.removeDecorationListener(_onDecorationsChanged);
    super.dispose();
  }

  // A document edit can change the line count, so the window is recomputed even
  // when the scroll offset did not move.
  void _onContentChanged(DocumentContentChangedEvent _) {
    if (mounted) setState(() => _window = null);
  }

  void _onDecorationsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
      final double viewportHeight = c.maxHeight.isFinite ? c.maxHeight : 0;
      final EditorRowWindow window = computeRowWindow(
        metrics: widget.metrics,
        scrollTop: widget.scrollOffset.dy,
        viewportHeight: viewportHeight,
        totalLines: widget.document.getLineCount(),
        overscanRows: widget.overscanRows,
      );
      _window = window;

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
                  reversed: false,
                  children: <Widget>[
                    for (int line = window.firstBuilt;
                        line <= window.lastBuilt;
                        line++)
                      EditorLineSlot(
                        key: ValueKey<int>(line),
                        offsetY: widget.metrics.rowTop(line),
                        child: EditorLineWidget.fromMetrics(
                          line: EditorLine(
                            lineNumber: line,
                            text: widget.document.getLineContent(line),
                          ),
                          style: widget.textStyle,
                          metrics: widget.metrics,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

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
