import '../engine/render_target.dart';
import 'dart:math' as math;

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../controller/monaco_editor_controller.dart';
import '../services/scroll_bridge.dart';
import 'layers/layer.dart';
import 'layers/scrollbar_layer.dart';
import 'layers/selection_cursor_layer.dart';
import 'line_layout_cache.dart';
import 'monaco_editor_painter.dart';
import 'text_measurement.dart';
import 'viewport_math.dart';

/// The core, virtualized editor render box.
///
/// Painting is driven by the controller's *visible lines* (folded regions
/// hidden), so a collapsed fold shrinks both the painted rows and the scroll
/// content height. Each visible row maps back to a document line for text and
/// hit testing.
class RenderMonacoEditor extends RenderBox {
  RenderMonacoEditor({
    required MonacoEditorController controller,
    required this._scroll,
    required this._charWidth,
    required this._lineHeight,
    required this._gutterWidth,
    required this._minimapWidth,
    required this._glyphMarginWidth,
    required this._lineNumbersLeft,
    required this._lineNumbersWidth,
    required this._decorationsLeft,
    required this._decorationsWidth,
    required this._scrollbarWidth,
    required this._horizontalScrollbarHeight,
    required this._padding,
  }) : _controller = controller,
       _cache = LineLayoutCache(controller.options.textStyle),
       _measurement = TextMeasurementCache(
         style: controller.options.textStyle,
         tabSize: controller.options.tabSize,
       ) {
    _controller.addListener(_onControllerChanged);
    _scroll.addListener(_onScrollChanged);
    _cacheVersion = _controller.version;
    _rebuildVisibleLines();
  }

  final MonacoEditorPainter _painter = MonacoEditorPainter();
  final LineLayoutCache _cache;
  final TextMeasurementCache _measurement;
  int _cacheVersion = 0;

  MonacoEditorController _controller;
  ScrollBridge _scroll;
  double _charWidth;
  double _lineHeight;
  double _gutterWidth;
  double _minimapWidth;
  double _glyphMarginWidth;
  double _lineNumbersLeft;
  double _lineNumbersWidth;
  double _decorationsLeft;
  double _decorationsWidth;
  double _scrollbarWidth;
  double _horizontalScrollbarHeight;
  bool _scrollbarHover = false;
  bool _scrollbarDragging = false;
  double _padding;

  /// Document lines in visual order (folded regions hidden).
  List<int> _visibleLines = const <int>[];

  /// Document line → 0-based visual row.
  Map<int, int> _rowOfLine = const <int, int>{};
  bool _cursorVisible = true;

  /// Last painted (static) caret rect, used as the animation's start point.
  Rect? _caretRect;
  Rect? _caretAnimFrom;
  Rect? _caretAnimTo;
  Duration? _caretAnimStart;
  bool _caretFrameScheduled = false;

  /// Whether the smooth-caret animation is currently running (tests/debug).
  bool get isCaretAnimating => _caretAnimStart != null;

  int get visibleRowCount => _visibleLines.length;

  /// Toggles caret visibility (driven by the blink ticker).
  void setCursorVisible(bool value) {
    if (value == _cursorVisible) return;
    _cursorVisible = value;
    markNeedsPaint();
  }

  List<int> get visibleDocumentLines => List<int>.unmodifiable(_visibleLines);

  MonacoEditorController get controller => _controller;
  set controller(MonacoEditorController value) {
    if (identical(value, _controller)) return;
    _controller.removeListener(_onControllerChanged);
    _controller = value;
    _controller.addListener(_onControllerChanged);
    _cache.ensureStyle(_controller.options.textStyle);
    _measurement.ensure(
        _controller.options.textStyle, _controller.options.tabSize);
    _cacheVersion = _controller.version;
    _rebuildVisibleLines();
    markNeedsLayout();
  }

  ScrollBridge get scroll => _scroll;
  set scroll(ScrollBridge value) {
    if (identical(value, _scroll)) return;
    _scroll.removeListener(_onScrollChanged);
    _scroll = value;
    _scroll.addListener(_onScrollChanged);
    markNeedsLayout();
  }

  double get charWidth => _charWidth;
  set charWidth(double value) {
    if (value == _charWidth) return;
    _charWidth = value;
    markNeedsLayout();
  }

  double get lineHeight => _lineHeight;
  set lineHeight(double value) {
    if (value == _lineHeight) return;
    _lineHeight = value;
    markNeedsLayout();
  }

  double get gutterWidth => _gutterWidth;
  set gutterWidth(double value) {
    if (value == _gutterWidth) return;
    _gutterWidth = value;
    markNeedsLayout();
  }

  double get minimapWidth => _minimapWidth;
  set minimapWidth(double value) {
    if (value == _minimapWidth) return;
    _minimapWidth = value;
    markNeedsPaint();
  }

  double get glyphMarginWidth => _glyphMarginWidth;
  set glyphMarginWidth(double value) {
    if (value == _glyphMarginWidth) return;
    _glyphMarginWidth = value;
    markNeedsPaint();
  }

  double get lineNumbersLeft => _lineNumbersLeft;
  set lineNumbersLeft(double value) {
    if (value == _lineNumbersLeft) return;
    _lineNumbersLeft = value;
    markNeedsPaint();
  }

  double get lineNumbersWidth => _lineNumbersWidth;
  set lineNumbersWidth(double value) {
    if (value == _lineNumbersWidth) return;
    _lineNumbersWidth = value;
    markNeedsPaint();
  }

  double get decorationsLeft => _decorationsLeft;
  set decorationsLeft(double value) {
    if (value == _decorationsLeft) return;
    _decorationsLeft = value;
    markNeedsPaint();
  }

  double get decorationsWidth => _decorationsWidth;
  set decorationsWidth(double value) {
    if (value == _decorationsWidth) return;
    _decorationsWidth = value;
    markNeedsPaint();
  }

  double get scrollbarWidth => _scrollbarWidth;
  set scrollbarWidth(double value) {
    if (value == _scrollbarWidth) return;
    _scrollbarWidth = value;
    markNeedsPaint();
  }

  double get horizontalScrollbarHeight => _horizontalScrollbarHeight;
  set horizontalScrollbarHeight(double value) {
    if (value == _horizontalScrollbarHeight) return;
    _horizontalScrollbarHeight = value;
    markNeedsPaint();
  }

  bool get scrollbarHover => _scrollbarHover;
  set scrollbarHover(bool value) {
    if (value == _scrollbarHover) return;
    _scrollbarHover = value;
    markNeedsPaint();
  }

  bool get scrollbarDragging => _scrollbarDragging;
  set scrollbarDragging(bool value) {
    if (value == _scrollbarDragging) return;
    _scrollbarDragging = value;
    markNeedsPaint();
  }

  double get padding => _padding;
  set padding(double value) {
    if (value == _padding) return;
    _padding = value;
    markNeedsLayout();
  }

  void _onControllerChanged() {
    markNeedsLayout();
    markNeedsPaint();
  }

  void _onScrollChanged() {
    // Scrolling invalidates the animation's viewport-space endpoints.
    _cancelCaretAnimation();
    _caretRect = null;
    markNeedsPaint();
  }

  void _cancelCaretAnimation() {
    _caretAnimFrom = null;
    _caretAnimTo = null;
    _caretAnimStart = null;
  }

  /// Current caret rect in viewport coordinates (primary selection).
  Rect? _currentCaretRect() {
    final List<MonacoSelection> selections = _controller.selections;
    if (selections.isEmpty) return null;
    final MonacoPosition active = selections.first.active;
    final int? row = _rowOfLine[active.lineNumber];
    if (row == null) return null;
    final LineTextMetrics metrics = _measurement.metricsFor(
        active.lineNumber, _controller.lineAt(active.lineNumber));
    final double columnX = metrics.xForColumn(active.column);
    final double nextX = metrics.xForColumn(active.column + 1);
    final double advance =
        nextX - columnX > 0.5 ? nextX - columnX : _charWidth;
    return CursorLayer.caretRect(
      style: _controller.options.cursorStyle,
      x: _padding + _gutterWidth - _scroll.offset.dx + columnX,
      y: _padding + row * _lineHeight - _scroll.offset.dy,
      lineHeight: _lineHeight,
      advance: advance,
      cursorWidth: _controller.options.cursorWidth,
    );
  }

  /// Advances the smooth-caret animation and returns the interpolated rect
  /// (null → draw the caret statically at its target).
  Rect? _updateCaretAnimation(Rect? caret) {
    if (!_controller.options.cursorSmoothCaretAnimation || caret == null) {
      _cancelCaretAnimation();
      _caretRect = caret;
      return null;
    }

    if (_caretAnimTo != caret) {
      final Rect? previous = _caretAnimTo ?? _caretRect;
      _caretAnimTo = caret;
      if (previous != null && previous != caret) {
        _caretAnimFrom = previous;
        _caretAnimStart = SchedulerBinding.instance.currentFrameTimeStamp;
      } else {
        _cancelCaretAnimation();
        _caretRect = caret;
      }
    }

    final Duration? start = _caretAnimStart;
    final Rect? from = _caretAnimFrom;
    if (start == null || from == null) {
      _caretRect = caret;
      return null;
    }

    final int totalMicros =
        _controller.options.cursorSmoothCaretAnimationDuration.inMicroseconds;
    final int elapsedMicros =
        (SchedulerBinding.instance.currentFrameTimeStamp - start)
            .inMicroseconds;
    if (totalMicros <= 0 || elapsedMicros >= totalMicros) {
      _cancelCaretAnimation();
      _caretRect = caret;
      return null;
    }

    final double t = Curves.easeOutCubic.transform(
      (elapsedMicros / totalMicros).clamp(0.0, 1.0),
    );
    _scheduleCaretFrame();
    return Rect.lerp(from, caret, t);
  }

  /// Requests the next animation frame. `markNeedsPaint` is illegal while
  /// painting, so defer it to the post-frame callback.
  void _scheduleCaretFrame() {
    if (_caretFrameScheduled) return;
    _caretFrameScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _caretFrameScheduled = false;
      if (attached && _caretAnimStart != null) markNeedsPaint();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  /// Rebuilds the row model.
  ///
  /// `_visibleLines` becomes the **view-row → model-line** map once the engine
  /// render target is available: a soft-wrapped model line occupies several
  /// consecutive rows, and hit testing / scrolling must use row coordinates.
  /// Without the target there is exactly one row per model line, so the two
  /// models coincide.
  void _rebuildVisibleLines() {
    final EditorRenderTarget? renderTarget = _controller.renderTarget;
    if (renderTarget != null) {
      final int rowCount = renderTarget.getLineCount();
      final List<int> rows = <int>[];
      for (int viewLine = 1; viewLine <= rowCount; viewLine++) {
        rows.add(renderTarget.renderLine(viewLine).modelLineNumber);
      }
        _visibleLines = rows;
      _rowOfLine = <int, int>{};
      for (int i = 0; i < rows.length; i++) {
        // First row wins: `getOffsetForPosition` should land on the top of a
        // wrapped line, which is what a caret at column 1 means.
        _rowOfLine.putIfAbsent(rows[i], () => i);
      }
      // Keep the engine's pixel→column divisor in step with the renderer's.
      _syncCharWidthToRenderTarget(renderTarget);
      return;
    }

    _visibleLines = _controller.visibleLines;
    _rowOfLine = <int, int>{
      for (int i = 0; i < _visibleLines.length; i++) _visibleLines[i]: i,
    };
  }

  /// Pushes the measured character advance into the render target.
  ///
  /// The engine wraps in character units, so its pixel→column conversion has to
  /// divide by the same advance the renderer paints with.
  void _syncCharWidthToRenderTarget(EditorRenderTarget renderTarget) {
    renderTarget.charWidth = _charWidth;
  }

  /// Total scrollable content size (never smaller than the viewport).
  ///
  /// With the engine render target active the rows are already wrapped, so the
  /// content is never wider than the viewport's text area — the width comes
  /// from the viewport instead of the widest model line.
  Size get contentSize {
    final bool wrapped = _controller.renderTarget != null;
    final double w = wrapped
        ? size.width
        : _padding * 2 +
            _gutterWidth +
            _controller.widestLineLength * _charWidth;
    final double h = ViewportMath.contentHeight(
      lineCount: math.max(1, _visibleLines.length),
      lineHeight: _lineHeight,
      padding: _padding,
    );
    return Size(math.max(w, size.width), math.max(h, size.height));
  }

  /// Visible *row* window for the current scroll position.
  VisibleLineRange get visibleRange => ViewportMath.visibleLineRange(
    scrollOffset: _scroll.offset.dy,
    viewportHeight: size.height,
    lineHeight: _lineHeight,
    padding: _padding,
    lineCount: _visibleLines.length,
  );

  @override
  void performLayout() {
    size = constraints.biggest;

    _cache.ensureStyle(_controller.options.textStyle);
    _measurement.ensure(
        _controller.options.textStyle, _controller.options.tabSize);
    if (_cacheVersion != _controller.version) {
      _cache.clear();
      _measurement.clear();
      _cacheVersion = _controller.version;
    }
    _rebuildVisibleLines();

    _scroll.applyMetrics(size, contentSize);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final Canvas canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);

    final Size viewport = size;
    _scroll.applyMetrics(viewport, contentSize);

    canvas.drawRect(
      Offset.zero & viewport,
      Paint()..color = _controller.theme.background,
    );

    final VisibleLineRange rows = visibleRange;
    final int fromRow = math.max(1, rows.firstLine);
    final int toRow = math.min(_visibleLines.length, rows.lastLine);
    final List<int> slice = (fromRow > toRow)
        ? const <int>[]
        : _visibleLines.sublist(fromRow - 1, toRow);

    final Rect? animatedCaret = _updateCaretAnimation(_currentCaretRect());

    final MonacoPaintContext ctx = MonacoPaintContext(
      canvas: canvas,
      size: viewport,
      controller: _controller,
      theme: _controller.theme,
      options: _controller.options,
      cache: _cache,
      measurement: _measurement,
      scrollOffset: _scroll.offset,
      charWidth: _charWidth,
      lineHeight: _lineHeight,
      gutterWidth: _gutterWidth,
      minimapWidth: minimapPaintedWidth,
      glyphMarginWidth: _glyphMarginWidth,
      lineNumbersLeft: _lineNumbersLeft,
      lineNumbersWidth: _lineNumbersWidth,
      decorationsLeft: _decorationsLeft,
      decorationsWidth: _decorationsWidth,
      scrollbarWidth: _scrollbarWidth,
      horizontalScrollbarHeight: _horizontalScrollbarHeight,
      scrollbarHover: _scrollbarHover,
      scrollbarDragging: _scrollbarDragging,
      padding: _padding,
      visibleLines: slice,
      rowOfLine: _rowOfLine,
      firstRow: fromRow - 1,
      lastRow: toRow - 1,
      cursorVisible: _cursorVisible,
      animatedCaretRect: animatedCaret,
    );
    _painter.paint(ctx);

    canvas.restore();
  }

  // --- Minimap interaction --------------------------------------------------

  /// Painted minimap width (0 when the minimap is disabled), matching
  /// [MinimapLayer]'s geometry.
  double get minimapPaintedWidth {
    if (!_controller.options.showMinimap || size.width <= 0) return 0;
    if (_minimapWidth <= 0) return 0;
    return math.min(_minimapWidth, size.width * 0.3);
  }

  /// Whether [local] falls inside the minimap column (right edge).
  bool isMinimapOffset(Offset local) {
    final double width = minimapPaintedWidth;
    return width > 0 && local.dx >= size.width - width;
  }

  /// The minimap viewport indicator (slider) rect, or null when not painted.
  Rect? get minimapSliderRect {
    final double width = minimapPaintedWidth;
    if (width <= 0 || size.height <= 0) return null;
    final int rows = _visibleLines.length;
    if (rows == 0) return null;
    final double editorContentH = _padding * 2 + rows * _lineHeight;
    if (editorContentH <= 0) return null;
    final double boxH =
        (size.height * (size.height / math.max(editorContentH, 1))).clamp(
          4.0,
          size.height,
        );
    final double maxScroll = math.max(0.0, editorContentH - size.height);
    final double ratio = maxScroll <= 0
        ? 0.0
        : (_scroll.offset.dy / maxScroll).clamp(0.0, 1.0);
    final double top = (size.height - boxH) * ratio;
    return Rect.fromLTWH(size.width - width, top, width, boxH);
  }

  /// Monaco minimap click/drag: maps the pointer's viewport y to a scroll
  /// position along the slider track. [grabOffset] keeps the grabbed point of
  /// the slider under the pointer while dragging.
  void scrollFromMinimap(double localY, {double grabOffset = 0}) {
    if (minimapPaintedWidth <= 0 || size.height <= 0) return;
    final int rows = _visibleLines.length;
    if (rows == 0) return;
    final double editorContentH = _padding * 2 + rows * _lineHeight;
    final double maxScroll = math.max(0.0, editorContentH - size.height);
    if (maxScroll <= 0) return;
    final double boxH =
        (size.height * (size.height / math.max(editorContentH, 1))).clamp(
          4.0,
          size.height,
        );
    final double track = math.max(1.0, size.height - boxH);
    final double ratio = ((localY - grabOffset) / track).clamp(0.0, 1.0);
    _scroll.scrollToY(ratio * maxScroll);
  }

  // --- Scrollbars -----------------------------------------------------------

  Rect get verticalScrollbarTrackRect => Rect.fromLTWH(
        size.width - _scrollbarWidth,
        0,
        _scrollbarWidth,
        math.max(0.0, size.height - _horizontalScrollbarHeight),
      );

  Rect get horizontalScrollbarTrackRect => Rect.fromLTWH(
        0,
        size.height - _horizontalScrollbarHeight,
        math.max(0.0, size.width - _scrollbarWidth),
        _horizontalScrollbarHeight,
      );

  Rect? get verticalScrollbarThumbRect => ScrollbarLayer.verticalThumb(
        viewportWidth: size.width,
        viewportHeight: size.height,
        contentHeight: _scroll.content.height,
        maxScroll: _scroll.maxScrollY,
        scrollY: _scroll.offset.dy,
        scrollbarWidth: _scrollbarWidth,
        horizontalScrollbarHeight: _horizontalScrollbarHeight,
      );

  Rect? get horizontalScrollbarThumbRect => ScrollbarLayer.horizontalThumb(
        viewportWidth: size.width,
        viewportHeight: size.height,
        contentWidth: _scroll.content.width,
        maxScroll: _scroll.maxScrollX,
        scrollX: _scroll.offset.dx,
        scrollbarWidth: _scrollbarWidth,
        horizontalScrollbarHeight: _horizontalScrollbarHeight,
      );

  bool isVerticalScrollbarOffset(Offset local) =>
      _scrollbarWidth > 0 &&
      _scroll.maxScrollY > 0 &&
      local.dx >= size.width - _scrollbarWidth &&
      local.dy <= size.height - _horizontalScrollbarHeight;

  bool isHorizontalScrollbarOffset(Offset local) =>
      _horizontalScrollbarHeight > 0 &&
      _scroll.maxScrollX > 0 &&
      local.dy >= size.height - _horizontalScrollbarHeight &&
      local.dx <= size.width - _scrollbarWidth;

  /// Maps a pointer y on the vertical scrollbar track to a scroll position.
  void scrollFromVerticalScrollbar(double y, {double grabOffset = 0}) {
    final Rect? thumb = verticalScrollbarThumbRect;
    if (thumb == null || _scroll.maxScrollY <= 0) return;
    final double track =
        math.max(1.0, verticalScrollbarTrackRect.height - thumb.height);
    final double ratio = ((y - grabOffset) / track).clamp(0.0, 1.0);
    _scroll.scrollToY(ratio * _scroll.maxScrollY);
  }

  /// Maps a pointer x on the horizontal scrollbar track to a scroll position.
  void scrollFromHorizontalScrollbar(double x, {double grabOffset = 0}) {
    final Rect? thumb = horizontalScrollbarThumbRect;
    if (thumb == null || _scroll.maxScrollX <= 0) return;
    final double track =
        math.max(1.0, horizontalScrollbarTrackRect.width - thumb.width);
    final double ratio = ((x - grabOffset) / track).clamp(0.0, 1.0);
    _scroll.scrollTo(Offset(ratio * _scroll.maxScrollX, _scroll.offset.dy));
  }

  /// Hit testing: viewport-local pixel → 1-based (line, column).
  ///
  /// With the engine render target active the row index is a **view** row, and
  /// a wrapped line's row resolves to a column inside that slice via
  /// `modelColumnForRowOffset`. Without it, the monospace column math applies.
  MonacoPosition getPositionForOffset(Offset localPosition) {
    if (_visibleLines.isEmpty) return const MonacoPosition(1, 1);
    final double contentX =
        localPosition.dx + _scroll.offset.dx - _padding - _gutterWidth;
    final double contentY = localPosition.dy + _scroll.offset.dy - _padding;
    final int row = (contentY / _lineHeight).floor().clamp(
      0,
      _visibleLines.length - 1,
    );
    final int line = _visibleLines[row];

    final EditorRenderTarget? renderTarget = _controller.renderTarget;
    if (renderTarget != null) {
      final int col =
          renderTarget.modelColumnForRowOffset(row + 1, contentX);
      return MonacoPosition(line, col);
    }

    final int col = _measurement
        .columnForX(line, _controller.lineAt(line), contentX);
    final int maxCol = _controller.lineLength(line) + 1;
    return MonacoPosition(line, col.clamp(1, maxCol < 1 ? 1 : maxCol));
  }

  /// Inverse of [getPositionForOffset]: 1-based position → viewport-local pixel.
  ///
  /// With wrapping on, `_rowOfLine` holds the model line's **first** row; a
  /// column that lies in a later slice must be found in that later row, so the
  /// row is searched by `minColumn`/`maxColumn` bounds.
  Offset getOffsetForPosition(MonacoPosition position) {
    final EditorRenderTarget? renderTarget = _controller.renderTarget;
    if (renderTarget != null) {
      final int rowIndex = _rowForModelColumn(
          position.lineNumber, position.column, renderTarget);
      final EditorRenderLine row = renderTarget.renderLine(rowIndex + 1);
      final int columnInSlice =
          (position.column - row.minColumn).clamp(0, row.content.length);
      final double x =
          _measurement.metricsFor(position.lineNumber, row.content)
              .xForColumn(columnInSlice + 1);
      return Offset(
        _padding + _gutterWidth + x - _scroll.offset.dx,
        _padding + rowIndex * _lineHeight - _scroll.offset.dy,
      );
    }

    final int row = _rowOfLine[position.lineNumber] ?? 0;
    final LineTextMetrics metrics = _measurement.metricsFor(
        position.lineNumber, _controller.lineAt(position.lineNumber));
    return Offset(
      _padding +
          _gutterWidth +
          metrics.xForColumn(position.column) -
          _scroll.offset.dx,
      _padding + row * _lineHeight - _scroll.offset.dy,
    );
  }

  /// The row index holding `(modelLine, modelColumn)`.
  ///
  /// `_rowOfLine` gives the first row of the line; wrapped continuations follow
  /// it contiguously, so scanning forward until the column falls inside the
  /// slice's `[minColumn, maxColumn]` band finds the right row.
  int _rowForModelColumn(
      int modelLine, int modelColumn, EditorRenderTarget renderTarget) {
    final int firstRow = _rowOfLine[modelLine] ?? 0;
    final int rowCount = _visibleLines.length;
    for (int row = firstRow; row < rowCount; row++) {
      if (_visibleLines[row] != modelLine) break;
      final EditorRenderLine line = renderTarget.renderLine(row + 1);
      if (modelColumn >= line.minColumn && modelColumn <= line.maxColumn) {
        return row;
      }
    }
    return firstRow;
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _scroll.removeListener(_onScrollChanged);
    _cache.dispose();
    _measurement.dispose();
    super.dispose();
  }
}
