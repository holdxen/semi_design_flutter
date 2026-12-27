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

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'editor_line_metrics.dart';
import 'syntax_highlighter.dart';

/// A background box painted behind one padded `SyntaxSpan` — the Flutter
/// equivalent of the CSS `padding` / `borderRadius` / `backgroundColor` box
/// upstream puts on an inlay-hint label part (`editor.inlayHints.padding`).
///
/// The box is painted before the glyphs; its [rect] is in the painter's local
/// coordinate space (relative to the shaped row, so the row's vertical
/// centring applies to it too). [RenderEditorLine.debugBoxDecorations] exposes
/// it so tests can assert the CSS box geometry without a golden image.
@immutable
class EditorLineSpanBox {
  const EditorLineSpanBox({
    required this.rect,
    required this.color,
    required this.borderRadius,
    this.borderColor,
    this.borderWidth = 0,
  });

  final Rect rect;

  /// Background fill; null for a border-only box (a `.mtkoverflow` span whose
  /// theme resolves `button.background` to transparent, for example).
  final Color? color;
  final BorderRadius borderRadius;

  /// CSS `border: <width> solid <color>` painted inside [rect]; null/0 when the
  /// span sets no border (the inlay-hint chip has none, `.mtkoverflow` has a
  /// 1px `contrastBorder`).
  final Color? borderColor;
  final double borderWidth;

  @override
  String toString() =>
      'EditorLineSpanBox($rect, $color, $borderRadius, '
      'border: ${borderWidth > 0 ? '$borderWidth $borderColor' : 'none'})';
}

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

  /// Whether a span-list change can alter the shaped width: font metrics
  /// (`fontSize` / `fontFamily` / fallback / weight) or the horizontal CSS
  /// padding placeholder advance. Colour / decoration / background changes
  /// only repaint.
  static bool _spansAffectLayout(List<SyntaxSpan> a, List<SyntaxSpan> b) {
    if (a.length != b.length) return true;
    for (int i = 0; i < a.length; i++) {
      final SyntaxSpan x = a[i];
      final SyntaxSpan y = b[i];
      if (x.start != y.start ||
          x.end != y.end ||
          x.fontSize != y.fontSize ||
          x.fontFamily != y.fontFamily ||
          x.isBold != y.isBold ||
          x.paddingLeft != y.paddingLeft ||
          x.paddingRight != y.paddingRight ||
          x.borderWidth != y.borderWidth ||
          !_sameList(x.fontFamilyFallback, y.fontFamilyFallback)) {
        return true;
      }
    }
    return false;
  }

  static bool _sameList(List<String>? a, List<String>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null || a.length != b.length) return false;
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
    // Per-span typography and CSS padding also shape the row: a fontSize /
    // fontFamily / padding change moves the width even when the text is the
    // same, while a colour/underline-only change just repaints.
    final bool spansLayoutChanged =
        spansChanged && EditorLine._spansAffectLayout(value.spans, _line.spans);
    _line = value;
    if (textChanged || spansChanged) _invalidateTextLayout();
    if (textChanged || spansLayoutChanged) {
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
    _invalidateTextLayout();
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
    _invalidateTextLayout();
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    _invalidateTextLayout();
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

  /// Paragraph indices of the padding placeholders in the current shaped
  /// paragraph (one per horizontal CSS padding edge).
  List<int> _paddingPlaceholderParagraphIndices = const <int>[];

  /// Text offsets at which those placeholders were inserted (a leading edge
  /// records the span start, a trailing edge the span end).
  List<int> _paddingPlaceholderTextOffsets = const <int>[];

  /// Painted CSS boxes (padding + radius + background), in painter-local
  /// coordinates.
  List<EditorLineSpanBox> _boxDecorations = const <EditorLineSpanBox>[];

  void _invalidateTextLayout() {
    _painter = null;
    _paddingPlaceholderParagraphIndices = const <int>[];
    _paddingPlaceholderTextOffsets = const <int>[];
    _boxDecorations = const <EditorLineSpanBox>[];
  }

  /// The painted CSS padding/radius boxes of the current row.
  ///
  /// Forces shaping so the geometry is available even if this is the first
  /// read (`EditorLineWidget` shapes during layout). Used by tests.
  List<EditorLineSpanBox> get debugBoxDecorations {
    _maybePainter;
    return _boxDecorations;
  }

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
  ///
  /// A run that carries a CSS padding box (an inlay hint label part with
  /// `editor.inlayHints.padding`) contributes `WidgetSpan` placeholders for its
  /// horizontal padding so the shaped paragraph reserves exactly that advance
  /// — see [_buildTextLayout].
  TextSpan _buildTextSpan() => _buildTextLayout().span;

  /// Builds the span tree plus the layout metadata the painter needs: the
  /// placeholder dimensions for horizontal CSS padding, the placeholder
  /// position maps that keep text offsets and shaped-paragraph offsets in
  /// sync, and the box specs painted after shaping.
  _EditorLineTextLayout _buildTextLayout() {
    final List<SyntaxSpan> spans = _line.spans;
    if (spans.isEmpty) {
      return _EditorLineTextLayout(
        span: TextSpan(text: _line.text, style: _style),
      );
    }

    final List<InlineSpan> children = <InlineSpan>[];
    final List<PlaceholderDimensions> placeholderDimensions =
        <PlaceholderDimensions>[];
    final List<int> placeholderParagraphIndices = <int>[];
    final List<int> placeholderTextOffsets = <int>[];
    final List<_EditorLineBoxSpec> boxes = <_EditorLineBoxSpec>[];
    int cursor = 0;
    int paragraphIndex = 0;

    void addGap(int from, int to) {
      if (to <= from) return;
      children.add(
        TextSpan(text: _line.text.substring(from, to), style: _style),
      );
      paragraphIndex += to - from;
    }

    void addPadding(double width, int textOffset) {
      // A `WidgetSpan` placeholder is how a `TextPainter` gets an exact
      // horizontal advance: the explicit `PlaceholderDimensions` below are the
      // size the paragraph lays it out with (`TextPainter` never builds the
      // child widget). This is the Flutter equivalent of CSS `padding-left` /
      // `padding-right` contributing to the label part's inline width.
      children.add(
        WidgetSpan(
          child: SizedBox(width: width, height: 0),
          alignment: PlaceholderAlignment.middle,
        ),
      );
      placeholderDimensions.add(
        PlaceholderDimensions(
          size: Size(width, 0),
          alignment: PlaceholderAlignment.middle,
        ),
      );
      placeholderParagraphIndices.add(paragraphIndex);
      placeholderTextOffsets.add(textOffset);
      paragraphIndex += 1;
    }

    for (final SyntaxSpan span in spans) {
      final int start = span.start < cursor ? cursor : span.start;
      final int end = span.end > _line.text.length
          ? _line.text.length
          : span.end;
      if (end <= start) continue;

      // Fill any gap the tokenizer left with the base style.
      addGap(cursor, start);

      final bool boxed = span.hasPaddingBox;
      final Color? boxColor = boxed && span.background != null
          ? Color(span.background!)
          : null;
      final bool hasBorder =
          boxed && span.borderWidth > 0 && span.borderColor != null;
      final bool paintBox = boxColor != null || hasBorder;
      // CSS content-box: the border sits outside the padding, so the placeholder
      // advance from the outer box edge to the glyph is padding + border.
      final double leadingInset = span.paddingLeft + span.borderWidth;
      final double trailingInset = span.paddingRight + span.borderWidth;
      final bool leading = leadingInset > 0;
      final bool trailing = trailingInset > 0;
      if (leading) addPadding(leadingInset, start);
      final int textParagraphStart = paragraphIndex;
      children.add(
        TextSpan(
          text: _line.text.substring(start, end),
          style: _textStyleFor(span, paintBackground: boxColor == null),
        ),
      );
      paragraphIndex += end - start;
      if (trailing) addPadding(trailingInset, end);
      if (paintBox) {
        boxes.add(
          _EditorLineBoxSpec(
            paragraphStart: textParagraphStart,
            paragraphEnd: textParagraphStart + (end - start),
            color: boxColor,
            paddingTop: span.paddingTop,
            paddingRight: span.paddingRight,
            paddingBottom: span.paddingBottom,
            paddingLeft: span.paddingLeft,
            topLeftRadius: span.borderRadiusTopLeft,
            topRightRadius: span.borderRadiusTopRight,
            bottomRightRadius: span.borderRadiusBottomRight,
            bottomLeftRadius: span.borderRadiusBottomLeft,
            borderColor: span.borderWidth > 0 && span.borderColor != null
                ? Color(span.borderColor!)
                : null,
            borderWidth: span.borderWidth > 0 ? span.borderWidth : 0,
          ),
        );
      }
      cursor = end;
    }

    addGap(cursor, _line.text.length);

    return _EditorLineTextLayout(
      span: TextSpan(children: children),
      placeholderDimensions: placeholderDimensions,
      placeholderParagraphIndices: placeholderParagraphIndices,
      placeholderTextOffsets: placeholderTextOffsets,
      boxes: boxes,
    );
  }

  /// The `TextStyle` of one syntax span: the base row style with the token
  /// colours plus the per-span typography / decoration / background overrides
  /// (`SyntaxSpan.fontSize` / `fontFamily` / `fontWeight` / `textDecoration` /
  /// `background`).
  ///
  /// When the span also carries a painted padding box the background is left
  /// to the rounded box (a `TextStyle.backgroundColor` would paint a square
  /// rectangle over the rounded corners).
  TextStyle _textStyleFor(SyntaxSpan span, {required bool paintBackground}) {
    return _style.copyWith(
      color: Color(span.foreground),
      backgroundColor: paintBackground && span.background != null
          ? Color(span.background!)
          : null,
      fontStyle: span.isItalic ? FontStyle.italic : FontStyle.normal,
      fontWeight: _fontWeightFor(span),
      decoration: _decorationFor(span),
      fontSize: span.fontSize,
      fontFamily: span.fontFamily,
      fontFamilyFallback: span.fontFamilyFallback,
    );
  }

  static FontWeight _fontWeightFor(SyntaxSpan span) {
    final int? cssWeight = span.fontWeight;
    if (cssWeight != null) {
      final int index = ((cssWeight / 100).round() - 1).clamp(0, 8);
      return FontWeight.values[index];
    }
    return span.isBold ? FontWeight.bold : FontWeight.normal;
  }

  /// Combines the underline and strikethrough bits (and the CSS
  /// `text-decoration` string, which inlay-hint links set to `underline`)
  /// into one decoration.
  ///
  /// `TextStyle.decoration` is an `OrMask` of `TextDecoration`, so they can
  /// apply at once — which the tokenizer's font-style bitmask allows.
  static TextDecoration _decorationFor(SyntaxSpan span) {
    bool underline = span.isUnderline;
    bool lineThrough = span.isStrikethrough;
    bool overline = false;
    final String? css = span.textDecoration;
    if (css != null) {
      final List<String> parts = css
          .trim()
          .split(RegExp(r'\s+'))
          .where((String part) => part.isNotEmpty)
          .toList(growable: false);
      underline = underline || parts.contains('underline');
      lineThrough =
          lineThrough ||
          parts.contains('line-through') ||
          parts.contains('lineThrough');
      overline = overline || parts.contains('overline');
    }
    final List<TextDecoration> decorations = <TextDecoration>[
      if (underline) TextDecoration.underline,
      if (lineThrough) TextDecoration.lineThrough,
      if (overline) TextDecoration.overline,
    ];
    if (decorations.isEmpty) return TextDecoration.none;
    return decorations.length == 1
        ? decorations.first
        : TextDecoration.combine(decorations);
  }

  /// The laid-out painter, creating it on first use.
  ///
  /// Null while the text is empty: an empty row paints nothing, so shaping it
  /// would be wasted work on every blank line of a large file.
  TextPainter? get _maybePainter {
    if (_line.text.isEmpty) return null;
    final TextPainter? existing = _painter;
    if (existing != null) return existing;

    final _EditorLineTextLayout layout = _buildTextLayout();
    final TextPainter created = TextPainter(
      text: layout.span,
      textDirection: _textDirection,
      textAlign: _textAlign,
      maxLines: 1,
    );
    // A span with CSS padding carries `WidgetSpan` placeholders for its
    // horizontal advance; `TextPainter` lays them out with these explicit
    // dimensions (it does not build the placeholder child widget).
    if (layout.placeholderDimensions.isNotEmpty) {
      created.setPlaceholderDimensions(layout.placeholderDimensions);
    }
    created.layout();
    _painter = created;
    _paddingPlaceholderParagraphIndices = layout.placeholderParagraphIndices;
    _paddingPlaceholderTextOffsets = layout.placeholderTextOffsets;
    _boxDecorations = _computeBoxDecorations(created, layout.boxes);
    return created;
  }

  /// Resolves the padded boxes' painter-local rectangles from the shaped
  /// paragraph. A span's text box plus its CSS padding on every side is the
  /// chip; the corner radii come straight from the hint's `border-radius`.
  List<EditorLineSpanBox> _computeBoxDecorations(
    TextPainter painter,
    List<_EditorLineBoxSpec> specs,
  ) {
    if (specs.isEmpty) return const <EditorLineSpanBox>[];
    final List<EditorLineSpanBox> result = <EditorLineSpanBox>[];
    for (final _EditorLineBoxSpec spec in specs) {
      if (spec.paragraphEnd <= spec.paragraphStart) continue;
      final List<TextBox> boxes = painter.getBoxesForSelection(
        TextSelection(
          baseOffset: spec.paragraphStart,
          extentOffset: spec.paragraphEnd,
        ),
      );
      if (boxes.isEmpty) continue;
      double left = double.infinity;
      double top = double.infinity;
      double right = double.negativeInfinity;
      double bottom = double.negativeInfinity;
      for (final TextBox box in boxes) {
        left = math.min(left, box.left);
        top = math.min(top, box.top);
        right = math.max(right, box.right);
        bottom = math.max(bottom, box.bottom);
      }
      result.add(
        EditorLineSpanBox(
          rect: Rect.fromLTRB(
            left - spec.paddingLeft - spec.borderWidth,
            top - spec.paddingTop - spec.borderWidth,
            right + spec.paddingRight + spec.borderWidth,
            bottom + spec.paddingBottom + spec.borderWidth,
          ),
          color: spec.color,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(spec.topLeftRadius),
            topRight: Radius.circular(spec.topRightRadius),
            bottomRight: Radius.circular(spec.bottomRightRadius),
            bottomLeft: Radius.circular(spec.bottomLeftRadius),
          ),
          borderColor: spec.borderColor,
          borderWidth: spec.borderWidth,
        ),
      );
    }
    return result;
  }

  /// The paragraph offset (the offset the shaped `TextPainter` uses, where
  /// each padding placeholder is one `U+FFFC` code unit) for a text offset.
  int _paragraphOffsetForTextOffset(int textOffset) {
    if (_paddingPlaceholderTextOffsets.isEmpty) return textOffset;
    int placeholders = 0;
    for (final int insertion in _paddingPlaceholderTextOffsets) {
      if (insertion <= textOffset) placeholders++;
    }
    return textOffset + placeholders;
  }

  /// The text offset for a paragraph offset returned by the shaped
  /// `TextPainter`.
  int _textOffsetForParagraphOffset(int paragraphOffset) {
    if (_paddingPlaceholderParagraphIndices.isEmpty) return paragraphOffset;
    int placeholders = 0;
    for (final int index in _paddingPlaceholderParagraphIndices) {
      if (index < paragraphOffset) placeholders++;
    }
    return paragraphOffset - placeholders;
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
    // CSS padding/background box of an inlay-hint label part: the rounded chip
    // goes behind the glyphs, shift by the same row centring as the text.
    for (final EditorLineSpanBox box in _boxDecorations) {
      final Rect rect = box.rect.shift(Offset(offset.dx, dy));
      final RRect rrect = box.borderRadius.toRRect(rect);
      final Color? fill = box.color;
      if (fill != null && fill.a > 0) {
        canvas.drawRRect(rrect, Paint()..color = fill);
      }
      if (box.borderWidth > 0 && box.borderColor != null) {
        // CSS `border` sits inside the span box: stroke the border centred at
        // half its width inwards so it covers the outer `borderWidth` band.
        canvas.drawRRect(
          rrect.deflate(box.borderWidth / 2),
          Paint()
            ..color = box.borderColor!
            ..style = PaintingStyle.stroke
            ..strokeWidth = box.borderWidth,
        );
      }
    }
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
    // Padding placeholders are one paragraph code unit each but zero characters
    // of the row text; translate back before returning the text column.
    final int textOffset = _textOffsetForParagraphOffset(position.offset)
        .clamp(0, _line.text.length);
    return textOffset + 1;
  }

  /// The horizontal offset of a 1-based column's left edge.
  double localOffsetOfColumn(int column) {
    final TextPainter? painter = _maybePainter;
    if (painter == null) return 0;
    final int index = (column - 1).clamp(0, _line.text.length);
    // Caret offsets are shaped-paragraph offsets: account for the padding
    // placeholders inserted before this text offset so columns after a padded
    // label land after its horizontal padding, not underneath it.
    final Offset caret = painter.getOffsetForCaret(
      TextPosition(offset: _paragraphOffsetForTextOffset(index)),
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

/// The result of building a row's span tree: the [TextSpan] plus the metadata
/// the shaped `TextPainter` needs for CSS padding.
class _EditorLineTextLayout {
  const _EditorLineTextLayout({
    required this.span,
    this.placeholderDimensions = const <PlaceholderDimensions>[],
    this.placeholderParagraphIndices = const <int>[],
    this.placeholderTextOffsets = const <int>[],
    this.boxes = const <_EditorLineBoxSpec>[],
  });

  final TextSpan span;
  final List<PlaceholderDimensions> placeholderDimensions;

  /// Shaped-paragraph index of each padding placeholder (one code unit each).
  final List<int> placeholderParagraphIndices;

  /// Row-text offset at which each padding placeholder was inserted.
  final List<int> placeholderTextOffsets;

  /// CSS padding/radius/background boxes to paint once shaped.
  final List<_EditorLineBoxSpec> boxes;
}

/// One padded span's CSS box, before its rectangle is resolved from the shaped
/// paragraph.
class _EditorLineBoxSpec {
  const _EditorLineBoxSpec({
    required this.paragraphStart,
    required this.paragraphEnd,
    required this.color,
    required this.paddingTop,
    required this.paddingRight,
    required this.paddingBottom,
    required this.paddingLeft,
    required this.topLeftRadius,
    required this.topRightRadius,
    required this.bottomRightRadius,
    required this.bottomLeftRadius,
    this.borderColor,
    this.borderWidth = 0,
  });

  /// Text-only paragraph range of the span (`TextSelection` for the glyph box).
  final int paragraphStart;
  final int paragraphEnd;

  /// Background fill; null for a border-only box (a `.mtkoverflow` span whose
  /// theme resolves `button.background` to transparent, or a border-only box).
  final Color? color;
  final double paddingTop;
  final double paddingRight;
  final double paddingBottom;
  final double paddingLeft;
  final double topLeftRadius;
  final double topRightRadius;
  final double bottomRightRadius;
  final double bottomLeftRadius;
  final Color? borderColor;
  final double borderWidth;
}

/// Measures [text] in [style] with a one-line [TextPainter] — the Flutter
/// counterpart of the canvas `measureText` call `injectedTextCellsForRun`
/// accepts.
///
/// Row text is shaped with this same [TextStyle] (no text scaling), so the
/// measured advance of `' '` is the host measurement the injected-width grid
/// should use: the row renderer and the caret/hit-test column mapping both
/// derive their padding cell count from it (`measureSpaceWidthForStyle`).
double measureTextWithStyle(TextStyle style, String text) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

/// Measures `' '` in [style] (see [measureTextWithStyle]).
double measureSpaceWidthForStyle(TextStyle style) =>
    measureTextWithStyle(style, ' ');
