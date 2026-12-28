// The caret layer as a render object.
//
// Two implementations of the same layer exist on purpose:
//   * `EditorViewCursorsLayer` (canvas) — draws into whatever canvas the layer
//     stack hands it, so it composes with the other canvas layers;
//   * this file (`RenderEditorCursors`) — a `RenderBox` whose *size and position
//     are part of the layout tree*, so it can be hit-tested, animated by the
//     framework, and repainted on its own when only the caret moves.
//
// The render-object version is what a real editor wants for the caret: a caret
// blink should not walk the whole layer stack. Everything else here is 1:1 with
// the canvas layer's drawing rules.
//
// Reference: `viewParts/viewCursors` (`ViewCursors` + `ViewCursor`). Painted after
// `ViewLines`, so the caret covers the glyphs.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'caret_animation.dart';
import 'editor_cursor_style.dart';
import 'editor_layer.dart';

/// One caret to draw.
///
/// Positions are in *content* coordinates (pixels from the document's origin), not
/// viewport coordinates: the render object applies its own scroll offset, so
/// scrolling does not rebuild the cursor list.
@immutable
class EditorCaret {
  const EditorCaret({
    required this.left,
    required this.top,
    required this.lineHeight,
    required this.charWidth,
    this.isPrimary = true,
    this.text = '',
    this.caretHeight,
    this.textStyle,
  });

  /// Builds a caret at a row's resolved geometry.
  ///
  /// [lineNumber] and [column] are in **view space** (the same space as
  /// [EditorLayerGeometry.lineTop] / [EditorLayerGeometry.lineHeightFor]). The
  /// caret's `top` and `lineHeight` therefore follow custom row heights and view
  /// zones above the line, and its `left` uses the exact column offset when the
  /// geometry supplies one.
  ///
  /// The result is in *content* coordinates, like every other [EditorCaret]:
  /// the geometry's scroll offset is added back because `RenderEditorCursors`
  /// subtracts its own `scrollTop` / `scrollLeft` at paint time. Pass the same
  /// scroll offsets to [EditorCursorsWidget] as the geometry was built with.
  factory EditorCaret.fromGeometry({
    required EditorLayerGeometry geometry,
    required int lineNumber,
    required int column,
    bool isPrimary = true,
    String text = '',
    double? caretHeight,
    TextStyle? textStyle,
  }) {
    return EditorCaret(
      left:
          geometry.columnLeft(column, lineNumber: lineNumber) +
          geometry.scrollLeft,
      top: geometry.lineTop(lineNumber) + geometry.scrollTop,
      lineHeight: geometry.lineHeightFor(lineNumber),
      charWidth: geometry.charWidth,
      isPrimary: isPrimary,
      text: text,
      caretHeight: caretHeight,
      textStyle: textStyle,
    );
  }

  /// Left edge of the caret, in content coordinates.
  final double left;

  /// Top edge of the caret's line, in content coordinates.
  final double top;

  /// Height of the caret's line.
  final double lineHeight;

  /// Width of one character on that line, for block carets.
  final double charWidth;

  /// Whether this is the primary caret (drawn last, wins overlaps).
  final bool isPrimary;

  /// The character under the caret.
  ///
  /// Monaco draws it inside a block caret (`textContent` in `ViewCursor`) and as
  /// a 1px "shadow" inside a wide line caret, so the glyph stays readable under
  /// the bar.
  final String text;

  /// `lineCursorHeight` when `editor.cursorHeight` is smaller than the line.
  ///
  /// Null means the caret takes the full line height, which is Monaco's `0`
  /// sentinel. When set, the caret is centred vertically inside the line.
  final double? caretHeight;

  /// Style for the character painted inside a block caret.
  final TextStyle? textStyle;

  @override
  bool operator ==(Object other) =>
      other is EditorCaret &&
      other.left == left &&
      other.top == top &&
      other.lineHeight == lineHeight &&
      other.charWidth == charWidth &&
      other.isPrimary == isPrimary &&
      other.text == text &&
      other.caretHeight == caretHeight &&
      other.textStyle == textStyle;

  @override
  int get hashCode => Object.hash(
    left,
    top,
    lineHeight,
    charWidth,
    isPrimary,
    text,
    caretHeight,
    textStyle,
  );

  @override
  String toString() =>
      'EditorCaret(${left}x$top, ${charWidth}x$lineHeight${isPrimary ? "" : ", secondary"})';
}

/// The caret layer.
class EditorCursorsWidget extends LeafRenderObjectWidget {
  const EditorCursorsWidget({
    super.key,
    required this.carets,
    required this.color,
    this.style = EditorCursorStyle.line,
    this.cursorBackground,
    this.caretWidth = 2,
    this.visible = true,
    this.scrollTop = 0,
    this.scrollLeft = 0,
    this.blinking = EditorCursorBlinking.blink,
    this.blinkEpoch,
    this.blinkElapsed,
  });

  final List<EditorCaret> carets;
  final Color color;
  final EditorCursorStyle style;

  /// 1:1: `editorCursor.background` — the character colour inside a block caret
  /// (`viewCursors.ts:461-466`). When null, `caret.opposite()` is used.
  final Color? cursorBackground;

  /// `editor.cursorWidth`.
  final double caretWidth;

  /// Whether carets are currently in their visible blink phase (and focused).
  ///
  /// When [blinkElapsed] is supplied the animation decides visibility instead and
  /// this flag only gates focus.
  final bool visible;

  final double scrollTop;
  final double scrollLeft;

  /// 1:1: `EditorOption.cursorBlinking`.
  final EditorCursorBlinking blinking;

  /// When the current blink cycle started.
  ///
  /// Resetting it restarts the animation — which is what happens on every
  /// keystroke in Monaco (the CSS class is removed and re-added). Unused when
  /// [blinkElapsed] is given.
  final DateTime? blinkEpoch;

  /// Explicit elapsed time into the blink cycle, for tests and for hosts that
  /// drive time themselves.
  final Duration? blinkElapsed;

  @override
  RenderEditorCursors createRenderObject(BuildContext context) =>
      RenderEditorCursors(
        carets: carets,
        color: color,
        style: style,
        cursorBackground: cursorBackground,
        caretWidth: caretWidth,
        visible: visible,
        scrollTop: scrollTop,
        scrollLeft: scrollLeft,
        blinking: blinking,
        blinkEpoch: blinkEpoch,
        blinkElapsed: blinkElapsed,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEditorCursors renderObject,
  ) {
    renderObject
      ..carets = carets
      ..color = color
      ..style = style
      ..cursorBackground = cursorBackground
      ..caretWidth = caretWidth
      ..visible = visible
      ..scrollTop = scrollTop
      ..scrollLeft = scrollLeft
      ..blinking = blinking
      ..blinkEpoch = blinkEpoch
      ..blinkElapsed = blinkElapsed;
  }
}

/// The render object behind [EditorCursorsWidget].
class RenderEditorCursors extends RenderBox {
  RenderEditorCursors({
    required List<EditorCaret> carets,
    required Color color,
    EditorCursorStyle style = EditorCursorStyle.line,
    Color? cursorBackground,
    double caretWidth = 2,
    bool visible = true,
    double scrollTop = 0,
    double scrollLeft = 0,
    EditorCursorBlinking blinking = EditorCursorBlinking.blink,
    DateTime? blinkEpoch,
    Duration? blinkElapsed,
  }) : _carets = carets,
       _color = color,
       _style = style,
       // ignore: prefer_initializing_formals
       _cursorBackground = cursorBackground,
       _caretWidth = caretWidth,
       _visible = visible,
       _scrollTop = scrollTop,
       _scrollLeft = scrollLeft,
       _blinking = blinking,
       _blinkEpoch = blinkEpoch,
       _blinkElapsed = blinkElapsed;

  List<EditorCaret> _carets;
  List<EditorCaret> get carets => _carets;
  set carets(List<EditorCaret> value) {
    if (listEquals(value, _carets)) return;
    _carets = value;
    // Carets never affect layout (the box fills its parent), only pixels.
    markNeedsPaint();
  }

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  EditorCursorStyle _style;
  EditorCursorStyle get style => _style;
  set style(EditorCursorStyle value) {
    if (value == _style) return;
    _style = value;
    markNeedsPaint();
  }

  Color? _cursorBackground;
  Color? get cursorBackground => _cursorBackground;
  set cursorBackground(Color? value) {
    if (value == _cursorBackground) return;
    _cursorBackground = value;
    markNeedsPaint();
  }

  double _caretWidth;
  double get caretWidth => _caretWidth;
  set caretWidth(double value) {
    if (value == _caretWidth) return;
    _caretWidth = value;
    markNeedsPaint();
  }

  bool _visible;
  bool get visible => _visible;
  set visible(bool value) {
    if (value == _visible) return;
    _visible = value;
    markNeedsPaint();
  }

  double _scrollTop;
  double get scrollTop => _scrollTop;
  set scrollTop(double value) {
    if (value == _scrollTop) return;
    _scrollTop = value;
    markNeedsPaint();
  }

  double _scrollLeft;
  double get scrollLeft => _scrollLeft;
  set scrollLeft(double value) {
    if (value == _scrollLeft) return;
    _scrollLeft = value;
    markNeedsPaint();
  }

  EditorCursorBlinking _blinking;
  EditorCursorBlinking get blinking => _blinking;
  set blinking(EditorCursorBlinking value) {
    if (value == _blinking) return;
    _blinking = value;
    markNeedsPaint();
  }

  DateTime? _blinkEpoch;
  DateTime? get blinkEpoch => _blinkEpoch;
  set blinkEpoch(DateTime? value) {
    if (value == _blinkEpoch) return;
    _blinkEpoch = value;
    markNeedsPaint();
  }

  Duration? _blinkElapsed;
  Duration? get blinkElapsed => _blinkElapsed;
  set blinkElapsed(Duration? value) {
    if (value == _blinkElapsed) return;
    _blinkElapsed = value;
    markNeedsPaint();
  }

  /// The animation frame to paint right now.
  ///
  /// [blinkElapsed] wins when set (tests, and hosts that drive their own clock);
  /// otherwise the offset from [blinkEpoch] is used, and with neither the legacy
  /// boolean [visible] applies.
  CaretFrame get _frame {
    final Duration? explicit = _blinkElapsed;
    if (explicit != null) {
      return CaretAnimation.frameAt(
        explicit,
        blinking: _blinking,
        focused: _visible,
      );
    }
    final DateTime? epoch = _blinkEpoch;
    if (epoch != null) {
      return CaretAnimation.frameAt(
        DateTime.now().difference(epoch),
        blinking: _blinking,
        focused: _visible,
      );
    }
    return CaretFrame(opacity: _visible ? 1 : 0);
  }

  /// The caret's current opacity / scale, exposed for tests.
  CaretFrame get animationFrame => _frame;

  /// The box a caret occupies, in this render object's coordinates.
  ///
  /// Follows `ViewCursor._prepareRender` exactly:
  ///   * a line caret is `editor.cursorWidth` wide, and when that is >= 2 it is
  ///     shifted 1px left so it sits *between* the characters rather than on the
  ///     glyph's left edge;
  ///   * a caret height smaller than the line is centred vertically;
  ///   * underline carets occupy the last 2px of the line;
  ///   * block carets are one character wide.
  Rect caretRect(EditorCaret caret) {
    final double x = caret.left - _scrollLeft;
    final double lineTop = caret.top - _scrollTop;

    final double caretHeight = caret.caretHeight == null
        ? caret.lineHeight
        : (caret.caretHeight! > caret.lineHeight
              ? caret.lineHeight
              : caret.caretHeight!);
    // Centre a short caret inside the line.
    final double y = lineTop + (caret.lineHeight - caretHeight) / 2;

    switch (_style) {
      case EditorCursorStyle.line:
        final double width = _caretWidth > 0 ? _caretWidth : 2;
        // `if (width >= 2 && left >= 1) { paddingLeft = 1; left -= 1; }`
        final double left = width >= 2 && x >= 1 ? x - 1 : x;
        return Rect.fromLTWH(left, y, width, caretHeight);
      case EditorCursorStyle.lineThin:
        return Rect.fromLTWH(x, y, 1, caretHeight);
      case EditorCursorStyle.block:
      case EditorCursorStyle.blockOutline:
        return Rect.fromLTWH(x, lineTop, caret.charWidth, caret.lineHeight);
      case EditorCursorStyle.underline:
        // `top += lineHeight - 2; height = 2;`
        return Rect.fromLTWH(
          x,
          lineTop + caret.lineHeight - 2,
          caret.charWidth,
          2,
        );
      case EditorCursorStyle.underlineThin:
        return Rect.fromLTWH(
          x,
          lineTop + caret.lineHeight - 1,
          caret.charWidth,
          1,
        );
    }
  }

  /// The primary caret's rect, or null when there is none.
  Rect? get primaryCaretRect {
    for (final EditorCaret caret in _carets) {
      if (caret.isPrimary) return caretRect(caret);
    }
    return null;
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_carets.isEmpty) return;

    final CaretFrame frame = _frame;
    if (frame.isInvisible) return;

    final Paint fill = Paint()
      ..color = _color.withValues(alpha: _color.a * frame.opacity)
      ..style = PaintingStyle.fill;
    final Paint stroke = Paint()
      ..color = _color.withValues(alpha: _color.a * frame.opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Secondary carets first so the primary wins where they overlap.
    for (int pass = 0; pass < 2; pass++) {
      final bool wantPrimary = pass == 1;
      for (final EditorCaret caret in _carets) {
        if (caret.isPrimary != wantPrimary) continue;

        Rect rect = caretRect(caret);
        if (!rect.overlaps(Offset.zero & size)) continue;

        // `monaco-cursor-expand`: scale vertically about the centre.
        if (frame.scaleY < 1) {
          final double centre = rect.center.dy;
          final double scaledHeight = rect.height * frame.scaleY;
          rect = Rect.fromLTWH(
            rect.left,
            centre - scaledHeight / 2,
            rect.width,
            scaledHeight,
          );
        }

        final Rect drawn = rect.shift(offset);
        context.canvas.drawRect(
          drawn,
          _style == EditorCursorStyle.blockOutline ? stroke : fill,
        );

        // Monaco paints the character inside a block caret (and as a 1px
        // "shadow" inside a wide line caret) so the glyph stays readable.
        final String text = caret.text;
        final TextStyle? textStyle = caret.textStyle;
        if (text.isNotEmpty && textStyle != null) {
          // 1:1 `ViewCursor._prepareRender` (`viewCursor.ts:209-212,222-224`):
          // textContent is set only for `Block` and `Line` with `width > 2`;
          // `BlockOutline` is a transparent 1px border with no textContent.
          final bool isBlock = _style == EditorCursorStyle.block;
          final bool isWideLine =
              _style == EditorCursorStyle.line && _caretWidth > 2;
          if (!isBlock && !isWideLine) continue;

          final TextPainter painter = TextPainter(
            text: TextSpan(
              text: text,
              style: textStyle.copyWith(
                color: cursorGlyphColor(_color, background: _cursorBackground),
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          painter.paint(context.canvas, drawn.topLeft);
          painter.dispose();
        }
      }
    }
  }

  /// Whether a point (in this box's coordinates) is on a caret.
  ///
  /// Carets are thin, so the hit box is widened to a few pixels; that matches how
  /// a user can actually aim at one.
  @override
  bool hitTestSelf(Offset position) {
    if (!_visible) return false;
    for (final EditorCaret caret in _carets) {
      final Rect rect = caretRect(caret).inflate(2);
      if (rect.contains(position)) return true;
    }
    return false;
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(IntProperty('carets', _carets.length));
    properties.add(EnumProperty<EditorCursorStyle>('style', _style));
    properties.add(DoubleProperty('caretWidth', _caretWidth));
    properties.add(
      FlagProperty(
        'visible',
        value: _visible,
        ifTrue: 'visible',
        ifFalse: 'hidden',
      ),
    );
  }
}

/// Structural equality for caret lists.
///
/// `listEquals` from `foundation` is not exported by `rendering`, and importing
/// `foundation` for one function is not worth it.
bool listEquals<T>(List<T>? a, List<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
