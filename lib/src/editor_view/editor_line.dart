// One editor row, as a leaf render object.
//
// Why a `RenderBox` per line instead of one `CustomPainter` for the whole
// viewport: it gives each row its own layout cache, its own dirty state, and its
// own hit-test box. Flutter then does the bookkeeping that Monaco's
// `ViewLineRenderer` does by hand — repaint only the rows whose text or geometry
// actually changed.
//
// Contract:
//   * Height is always [lineHeight] — the parent's vertical layout assumes it, so
//     a row can never change height on its own.
//   * Width is the shaped text width, unconstrained by the viewport; horizontal
//     scrolling is the parent's job.
//   * Glyphs are centred vertically inside the row, the way Monaco aligns them
//     inside its fixed line height.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'editor_line_metrics.dart';

/// Immutable description of one row.
@immutable
class EditorLine {
  const EditorLine({required this.lineNumber, required this.text});

  /// 1-based model line this row renders.
  final int lineNumber;

  /// The row's text, without its line terminator.
  final String text;

  @override
  bool operator ==(Object other) =>
      other is EditorLine &&
      other.lineNumber == lineNumber &&
      other.text == text;

  @override
  int get hashCode => Object.hash(lineNumber, text);

  @override
  String toString() => 'EditorLine($lineNumber, ${text.length} chars)';
}

/// A single editor row.
class EditorLineWidget extends LeafRenderObjectWidget {
  const EditorLineWidget({
    super.key,
    required this.line,
    required this.style,
    required this.lineHeight,
    this.textAlign = TextAlign.left,
  });

  /// Builds a row whose height comes from resolved font metrics.
  ///
  /// Preferred over the raw [lineHeight] constructor: it keeps the row height in
  /// sync with `editor.lineHeight`'s "0 means golden ratio" and em-unit rules.
  EditorLineWidget.fromMetrics({
    Key? key,
    required EditorLine line,
    required TextStyle style,
    required EditorLineMetrics metrics,
    TextAlign textAlign = TextAlign.left,
  }) : this(
          key: key,
          line: line,
          style: style,
          lineHeight: metrics.lineHeight,
          textAlign: textAlign,
        );

  final EditorLine line;
  final TextStyle style;

  /// Fixed row height; the glyphs are centred inside it.
  final double lineHeight;

  final TextAlign textAlign;

  @override
  RenderEditorLine createRenderObject(BuildContext context) => RenderEditorLine(
    line: line,
    style: style,
    lineHeight: lineHeight,
    textAlign: textAlign,
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
  );

  @override
  void updateRenderObject(BuildContext context, RenderEditorLine renderObject) {
    renderObject
      ..line = line
      ..style = style
      ..lineHeight = lineHeight
      ..textAlign = textAlign
      ..textDirection = Directionality.maybeOf(context) ?? TextDirection.ltr;
  }
}

/// The render object behind [EditorLineWidget].
class RenderEditorLine extends RenderBox {
  RenderEditorLine({
    required this._line,
    required this._style,
    required this._lineHeight,
    this._textAlign = TextAlign.left,
    this._textDirection = TextDirection.ltr,
  });

  EditorLine _line;
  EditorLine get line => _line;
  set line(EditorLine value) {
    if (identical(value, _line) || value == _line) return;
    final bool textChanged = value.text != _line.text;
    _line = value;
    if (textChanged) _painter = null;
    markNeedsLayout();
  }

  TextStyle _style;
  TextStyle get style => _style;
  set style(TextStyle value) {
    if (value == _style) return;
    _style = value;
    _painter = null;
    markNeedsLayout();
  }

  double _lineHeight;
  double get lineHeight => _lineHeight;
  set lineHeight(double value) {
    if (value == _lineHeight) return;
    _lineHeight = value;
    markNeedsLayout();
  }

  TextAlign _textAlign;
  TextAlign get textAlign => _textAlign;
  set textAlign(TextAlign value) {
    if (value == _textAlign) return;
    _textAlign = value;
    _painter = null;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    _painter = null;
    markNeedsLayout();
  }

  TextPainter? _painter;

  /// Whether the shaped text is currently cached.
  bool get hasShapedText => _painter != null;

  /// The laid-out painter, creating it on first use.
  ///
  /// Null while the text is empty: an empty row paints nothing, so shaping it
  /// would be wasted work on every blank line of a large file.
  TextPainter? get _maybePainter {
    if (_line.text.isEmpty) return null;
    final TextPainter? existing = _painter;
    if (existing != null) return existing;

    final TextPainter created = TextPainter(
      text: TextSpan(text: _line.text, style: _style),
      textDirection: _textDirection,
      textAlign: _textAlign,
      maxLines: 1,
    )..layout();
    _painter = created;
    return created;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final TextPainter? painter = _maybePainter;
    final double width = painter == null ? 0 : painter.width;
    return constraints.constrain(Size(width, _lineHeight));
  }

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final TextPainter? painter = _maybePainter;
    return painter == null ? 0 : painter.minIntrinsicWidth;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final TextPainter? painter = _maybePainter;
    return painter == null ? 0 : painter.maxIntrinsicWidth;
  }

  @override
  double computeMinIntrinsicHeight(double width) => _lineHeight;

  @override
  double computeMaxIntrinsicHeight(double width) => _lineHeight;

  @override
  void paint(PaintingContext context, Offset offset) {
    final TextPainter? painter = _maybePainter;
    if (painter == null) return;

    // Centre the glyphs inside the fixed row height.
    final double dy = offset.dy + (_lineHeight - painter.height) / 2;
    painter.paint(context.canvas, Offset(offset.dx, dy));
  }

  @override
  bool hitTestSelf(Offset position) => true;

  /// The caret column nearest to a local horizontal offset.
  ///
  /// Delegates to the shaped text rather than dividing by a character width, so
  /// it is correct for proportional and CJK text too. Returns 1 for an empty row.
  int columnAtLocalOffset(double dx) {
    final TextPainter? painter = _maybePainter;
    if (painter == null) return 1;
    final TextPosition position = painter.getPositionForOffset(Offset(dx, 0));
    return position.offset + 1;
  }

  /// The horizontal offset of a 1-based column's left edge.
  double localOffsetOfColumn(int column) {
    final TextPainter? painter = _maybePainter;
    if (painter == null) return 0;
    final int index = (column - 1).clamp(0, _line.text.length);
    final Offset caret = painter.getOffsetForCaret(
      TextPosition(offset: index),
      Rect.zero,
    );
    return caret.dx;
  }

  @override
  void dispose() {
    _painter?.dispose();
    _painter = null;
    super.dispose();
  }

  @override
  String toStringShort() => 'RenderEditorLine(${_line.lineNumber})';

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('lineNumber', _line.lineNumber));
    properties.add(
      StringProperty('text', _line.text, defaultValue: '', quoted: true),
    );
    properties.add(DoubleProperty('lineHeight', _lineHeight));
  }
}
