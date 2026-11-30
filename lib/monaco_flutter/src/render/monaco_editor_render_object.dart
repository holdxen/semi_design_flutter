import 'dart:math' as math;

import 'package:flutter/rendering.dart';

import '../controller/monaco_editor_controller.dart';
import '../services/scroll_bridge.dart';
import 'layers/layer.dart';
import 'line_layout_cache.dart';
import 'monaco_editor_painter.dart';
import 'viewport_math.dart';

/// The core, virtualized editor render box.
///
/// It paints only the lines intersecting the viewport (using [ViewportMath])
/// and lays out just those lines (via [LineLayoutCache]). Scrolling is driven
/// externally through [ScrollBridge]; the render box never owns a
/// [ScrollPosition]. This is what makes 100k-line documents cheap to paint.
class RenderMonacoEditor extends RenderBox {
  RenderMonacoEditor({
    required MonacoEditorController controller,
    required this._scroll,
    required this._charWidth,
    required this._lineHeight,
    required this._gutterWidth,
    required this._padding,
  })  : _controller = controller,
        _cache = LineLayoutCache(controller.options.textStyle) {
    _controller.addListener(_onControllerChanged);
    _scroll.addListener(_onScrollChanged);
    _cacheVersion = _controller.version;
  }

  final MonacoEditorPainter _painter = MonacoEditorPainter();
  final LineLayoutCache _cache;
  int _cacheVersion = 0;

  MonacoEditorController _controller;
  ScrollBridge _scroll;
  double _charWidth;
  double _lineHeight;
  double _gutterWidth;
  double _padding;

  MonacoEditorController get controller => _controller;
  set controller(MonacoEditorController value) {
    if (identical(value, _controller)) return;
    _controller.removeListener(_onControllerChanged);
    _controller = value;
    _controller.addListener(_onControllerChanged);
    _cache.ensureStyle(_controller.options.textStyle);
    _cacheVersion = _controller.version;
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

  void _onScrollChanged() => markNeedsPaint();

  /// Total scrollable content size (never smaller than the viewport).
  Size get contentSize {
    final double w =
        _padding * 2 + _gutterWidth + _controller.widestLineLength * _charWidth;
    final double h = ViewportMath.contentHeight(
      lineCount: _controller.lineCount,
      lineHeight: _lineHeight,
      padding: _padding,
    );
    return Size(math.max(w, size.width), math.max(h, size.height));
  }

  /// Visible line window for the current scroll position.
  VisibleLineRange get visibleRange => ViewportMath.visibleLineRange(
        scrollOffset: _scroll.offset.dy,
        viewportHeight: size.height,
        lineHeight: _lineHeight,
        padding: _padding,
        lineCount: _controller.lineCount,
      );

  @override
  void performLayout() {
    size = constraints.biggest;

    // Invalidate laid-out lines when content (version) or style changed.
    _cache.ensureStyle(_controller.options.textStyle);
    if (_cacheVersion != _controller.version) {
      _cache.clear();
      _cacheVersion = _controller.version;
    }

    _scroll.applyMetrics(size, contentSize);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get sizedByParent => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final Canvas canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);

    final Size viewport = size;
    _scroll.applyMetrics(viewport, contentSize);

    // Base background.
    canvas.drawRect(
      Offset.zero & viewport,
      Paint()..color = _controller.theme.background,
    );

    final VisibleLineRange range = visibleRange;
    final MonacoPaintContext ctx = MonacoPaintContext(
      canvas: canvas,
      size: viewport,
      controller: _controller,
      theme: _controller.theme,
      options: _controller.options,
      cache: _cache,
      scrollOffset: _scroll.offset,
      charWidth: _charWidth,
      lineHeight: _lineHeight,
      gutterWidth: _gutterWidth,
      padding: _padding,
      firstLine: range.firstLine,
      lastLine: range.lastLine,
    );
    _painter.paint(ctx);

    canvas.restore();
  }

  /// Hit testing: viewport-local pixel → 1-based (line, column).
  MonacoPosition getPositionForOffset(Offset localPosition) {
    final double contentX = localPosition.dx + _scroll.offset.dx - _padding - _gutterWidth;
    final double contentY = localPosition.dy + _scroll.offset.dy - _padding;
    final int line = (contentY / _lineHeight).floor() + 1;
    final int clampedLine =
        line.clamp(1, _controller.lineCount < 1 ? 1 : _controller.lineCount);
    final int col = (contentX / _charWidth).round() + 1;
    final int maxCol = _controller.lineLength(clampedLine) + 1;
    return MonacoPosition(
      clampedLine,
      col.clamp(1, maxCol < 1 ? 1 : maxCol),
    );
  }

  /// Inverse of [getPositionForOffset]: 1-based position → viewport-local pixel.
  Offset getOffsetForPosition(MonacoPosition position) {
    return Offset(
      _padding +
          _gutterWidth +
          (position.column - 1) * _charWidth -
          _scroll.offset.dx,
      _padding + (position.lineNumber - 1) * _lineHeight - _scroll.offset.dy,
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _scroll.removeListener(_onScrollChanged);
    _cache.dispose();
    super.dispose();
  }
}
