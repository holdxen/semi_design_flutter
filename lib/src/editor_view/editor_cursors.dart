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

import 'editor_cursor_style.dart';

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
  });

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

  @override
  bool operator ==(Object other) =>
      other is EditorCaret &&
      other.left == left &&
      other.top == top &&
      other.lineHeight == lineHeight &&
      other.charWidth == charWidth &&
      other.isPrimary == isPrimary;

  @override
  int get hashCode =>
      Object.hash(left, top, lineHeight, charWidth, isPrimary);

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
    this.caretWidth = 2,
    this.visible = true,
    this.scrollTop = 0,
    this.scrollLeft = 0,
  });

  final List<EditorCaret> carets;
  final Color color;
  final EditorCursorStyle style;

  /// `editor.cursorWidth`.
  final double caretWidth;

  /// Whether carets are currently in their visible blink phase (and focused).
  final bool visible;

  final double scrollTop;
  final double scrollLeft;

  @override
  RenderEditorCursors createRenderObject(BuildContext context) =>
      RenderEditorCursors(
        carets: carets,
        color: color,
        style: style,
        caretWidth: caretWidth,
        visible: visible,
        scrollTop: scrollTop,
        scrollLeft: scrollLeft,
      );

  @override
  void updateRenderObject(
      BuildContext context, RenderEditorCursors renderObject) {
    renderObject
      ..carets = carets
      ..color = color
      ..style = style
      ..caretWidth = caretWidth
      ..visible = visible
      ..scrollTop = scrollTop
      ..scrollLeft = scrollLeft;
  }
}

/// The render object behind [EditorCursorsWidget].
class RenderEditorCursors extends RenderBox {
  RenderEditorCursors({
    required List<EditorCaret> carets,
    required Color color,
    EditorCursorStyle style = EditorCursorStyle.line,
    double caretWidth = 2,
    bool visible = true,
    double scrollTop = 0,
    double scrollLeft = 0,
  })  : _carets = carets,
        _color = color,
        _style = style,
        _caretWidth = caretWidth,
        _visible = visible,
        _scrollTop = scrollTop,
        _scrollLeft = scrollLeft;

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

  /// The box a caret occupies, in this render object's coordinates.
  ///
  /// Exposed so the widget layer can place the platform text-input caret and so
  /// tests can assert geometry without recording canvas calls.
  Rect caretRect(EditorCaret caret) {
    final double x = caret.left - _scrollLeft;
    final double y = caret.top - _scrollTop;
    switch (_style) {
      case EditorCursorStyle.line:
        return Rect.fromLTWH(x, y, _caretWidth, caret.lineHeight);
      case EditorCursorStyle.lineThin:
        return Rect.fromLTWH(x, y, _caretWidth / 2, caret.lineHeight);
      case EditorCursorStyle.block:
      case EditorCursorStyle.blockOutline:
        return Rect.fromLTWH(x, y, caret.charWidth, caret.lineHeight);
      case EditorCursorStyle.underline:
        return Rect.fromLTWH(
            x, y + caret.lineHeight - _caretWidth, caret.charWidth, _caretWidth);
      case EditorCursorStyle.underlineThin:
        return Rect.fromLTWH(x, y + caret.lineHeight - _caretWidth / 2,
            caret.charWidth, _caretWidth / 2);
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
    if (!_visible || _carets.isEmpty) return;

    final Paint fill = Paint()
      ..color = _color
      ..style = PaintingStyle.fill;
    final Paint stroke = Paint()
      ..color = _color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    // Secondary carets first so the primary wins where they overlap.
    for (int pass = 0; pass < 2; pass++) {
      final bool wantPrimary = pass == 1;
      for (final EditorCaret caret in _carets) {
        if (caret.isPrimary != wantPrimary) continue;

        final Rect rect = caretRect(caret);
        // Skip carets scrolled out of the box.
        if (!rect.overlaps(Offset.zero & size)) continue;

        context.canvas.drawRect(
          rect.shift(offset),
          _style == EditorCursorStyle.blockOutline ? stroke : fill,
        );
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
    properties.add(FlagProperty('visible',
        value: _visible, ifTrue: 'visible', ifFalse: 'hidden'));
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
