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
import 'syntax_highlighter.dart';

/// Immutable description of one row.
@immutable
class EditorLine {
  const EditorLine({
    required this.lineNumber,
    required this.text,
    this.spans = const <SyntaxSpan>[],
  });

  /// 1-based model line this row renders.
  final int lineNumber;

  /// The row's text, without its line terminator.
  final String text;

  /// Coloured runs over [text], or empty for unstyled text.
  ///
  /// Rendering falls back to a single run in the widget's base style when this is
  /// empty, so a caller that has no highlighter pays nothing.
  final List<SyntaxSpan> spans;

  /// Whether this row needs per-run styling.
  bool get hasSyntaxSpans => spans.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is EditorLine &&
      other.lineNumber == lineNumber &&
      other.text == text &&
      _spansEqual(other.spans, spans);

  /// Equality is by value: the viewport rebuilds `EditorLine`s every frame, and
  /// identity comparison would defeat the render object's "text unchanged" check.
  static bool _spansEqual(List<SyntaxSpan> a, List<SyntaxSpan> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode {
    int h = Object.hash(lineNumber, text);
    for (final SyntaxSpan span in spans) {
      h = Object.hash(h, span);
    }
    return h;
  }

  @override
  String toString() =>
      'EditorLine($lineNumber, ${text.length} chars, ${spans.length} spans)';
}

/// A single editor row.
class EditorLineWidget extends LeafRenderObjectWidget {
  const EditorLineWidget({
    super.key,
    required this.line,
    required this.style,
    required this.lineHeight,
    this.textAlign = TextAlign.left,
    this.isViewZoneBackdrop = false,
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
    bool isViewZoneBackdrop = false,
  }) : this(
          key: key,
          line: line,
          style: style,
          lineHeight: metrics.lineHeight,
          textAlign: textAlign,
          isViewZoneBackdrop: isViewZoneBackdrop,
        );

  final EditorLine line;
  final TextStyle style;

  /// Fixed row height; the glyphs are centred inside it.
  final double lineHeight;

  final TextAlign textAlign;

  /// Whether this row is painted *inside* a view zone's band.
  ///
  /// Upstream a view zone is a DOM node in the content-widget layer, above
  /// `linesContent`; a zone whose spec says `suppressMouseDown: false` still
  /// fills that band visually, so nothing of the row underneath is visible and
  /// the editor's mousedown only ever targets the zone. Rows and zones share one
  /// container here, so a row laid out inside a zone band has to paint its text
  /// but leave the pointer to the zone content: see
  /// [RenderEditorLine.isViewZoneBackdrop].
  final bool isViewZoneBackdrop;

  @override
  RenderEditorLine createRenderObject(BuildContext context) => RenderEditorLine(
    line: line,
    style: style,
    lineHeight: lineHeight,
    textAlign: textAlign,
    isViewZoneBackdrop: isViewZoneBackdrop,
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
  );

  @override
  void updateRenderObject(BuildContext context, RenderEditorLine renderObject) {
    renderObject
      ..line = line
      ..style = style
      ..lineHeight = lineHeight
      ..textAlign = textAlign
      ..isViewZoneBackdrop = isViewZoneBackdrop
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
    this._isViewZoneBackdrop = false,
    this._textDirection = TextDirection.ltr,
  });

  EditorLine _line;
  EditorLine get line => _line;
  set line(EditorLine value) {
    if (identical(value, _line) || value == _line) return;
    final bool textChanged = value.text != _line.text;
    // Spans decide the span tree, so a colour change must reshape too. `==` on
    // `EditorLine` compares them by value, so reaching here means something changed.
    final bool spansChanged = !EditorLine._spansEqual(value.spans, _line.spans);
    _line = value;
    if (textChanged || spansChanged) _painter = null;
    // Only a text change can alter the row's width; a colour change repaints.
    if (textChanged) {
      markNeedsLayout();
    } else if (spansChanged) {
      markNeedsPaint();
    }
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

  bool _isViewZoneBackdrop;

  /// Whether this row sits inside a view zone's band and must not take the
  /// pointer (see [EditorLineWidget.isViewZoneBackdrop]).
  bool get isViewZoneBackdrop => _isViewZoneBackdrop;
  set isViewZoneBackdrop(bool value) {
    if (value == _isViewZoneBackdrop) return;
    _isViewZoneBackdrop = value;
    // Hit testing is ancestor-win: the container already offered the point to
    // the zone slot before walking the rows, so this only changes whether the
    // row itself (not its container) adds a hit entry.
    markNeedsPaint();
  }

  TextPainter? _painter;

  /// The height the row was actually laid out with.
  ///
  /// [lineHeight] is the default row height, but a parent slot can impose a
  /// different height from `ViewLayout.lineHeightFor` (custom line heights, and
  /// rows shifted by view zones). Glyphs are centred in the real box, not in the
  /// default height, so a taller row does not pin its text to the top.
  double get _effectiveRowHeight => hasSize ? size.height : _lineHeight;

  /// Whether the shaped text is currently cached.
  bool get hasShapedText => _painter != null;

  /// The span tree being painted, for tests.
  ///
  /// Exposed because the alternative — re-deriving it in the test — would test a copy
  /// of the logic rather than the logic.
  TextSpan get debugTextSpan => _buildTextSpan();

  /// Builds the span tree for the current line.
  ///
  /// One child span per syntax run, in offset order. The tokenizer and this method
  /// must agree that spans are contiguous and cover the line; a gap would drop text
  /// (a `TextSpan` only paints its own children), so uncovered stretches are filled
  /// with the base style rather than skipped.
  TextSpan _buildTextSpan() {
    final List<SyntaxSpan> spans = _line.spans;
    if (spans.isEmpty) {
      return TextSpan(text: _line.text, style: _style);
    }

    final List<InlineSpan> children = <InlineSpan>[];
    int cursor = 0;
    for (final SyntaxSpan span in spans) {
      final int start = span.start < cursor ? cursor : span.start;
      final int end = span.end > _line.text.length
          ? _line.text.length
          : span.end;
      if (end <= start) continue;

      // Fill any gap the tokenizer left with the base style.
      if (start > cursor) {
        children.add(TextSpan(
          text: _line.text.substring(cursor, start),
          style: _style,
        ));
      }

      children.add(TextSpan(
        text: _line.text.substring(start, end),
        style: _style.copyWith(
          color: Color(span.foreground),
          backgroundColor:
              span.background == null ? null : Color(span.background!),
          fontStyle: span.isItalic ? FontStyle.italic : FontStyle.normal,
          fontWeight: span.isBold ? FontWeight.bold : FontWeight.normal,
          decoration: _decorationFor(span),
        ),
      ));
      cursor = end;
    }

    if (cursor < _line.text.length) {
      children.add(TextSpan(
        text: _line.text.substring(cursor),
        style: _style,
      ));
    }

    return TextSpan(children: children);
  }

  /// Combines the underline and strikethrough bits into one decoration.
  ///
  /// `TextStyle.decoration` is an `OrMask` of `TextDecoration`, so both can apply at
  /// once — which the tokenizer's font-style bitmask allows.
  static TextDecoration _decorationFor(SyntaxSpan span) {
    if (span.isUnderline && span.isStrikethrough) {
      return TextDecoration.combine(
          <TextDecoration>[TextDecoration.underline, TextDecoration.lineThrough]);
    }
    if (span.isUnderline) return TextDecoration.underline;
    if (span.isStrikethrough) return TextDecoration.lineThrough;
    return TextDecoration.none;
  }

  /// The laid-out painter, creating it on first use.
  ///
  /// Null while the text is empty: an empty row paints nothing, so shaping it
  /// would be wasted work on every blank line of a large file.
  TextPainter? get _maybePainter {
    if (_line.text.isEmpty) return null;
    final TextPainter? existing = _painter;
    if (existing != null) return existing;

    final TextPainter created = TextPainter(
      text: _buildTextSpan(),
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
  void paint(PaintingContext context, Offset offset) =>
      paintToCanvas(context.canvas, offset);

  /// The paint body, taking a raw [Canvas].
  ///
  /// Split out so a test can paint into a `PictureRecorder` without standing up a
  /// `PaintingContext` (which needs a layer and a real compositing context). The
  /// production path calls this with `context.canvas`, so there is one implementation,
  /// not two.
  void paintToCanvas(Canvas canvas, Offset offset) {
    final TextPainter? painter = _maybePainter;
    if (painter == null) return;

    // Centre the glyphs inside the row's actual height (which may come from a
    // custom line height / view-zone row slot rather than the default).
    final double dy = offset.dy + (_effectiveRowHeight - painter.height) / 2;
    painter.paint(canvas, Offset(offset.dx, dy));
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // Rows painted inside a view zone's band are covered by the zone's own node
    // upstream, so a pointer there belongs to the zone, never to this row. The
    // container hit-tests the zone slots first and only reaches the rows when
    // the zone content ignored the point, so declining here hands the pointer
    // to the zone instead of to an `EditorLine`'s tap/pan recogniser.
    if (_isViewZoneBackdrop) return false;
    return super.hitTest(result, position: position);
  }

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
    properties.add(IntProperty('syntaxSpans', _line.spans.length,
        defaultValue: 0));
  }
}
