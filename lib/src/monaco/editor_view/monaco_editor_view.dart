// The assembled editor view: virtualised text rows plus the overlay layers.
//
// This is the piece that finally makes the two halves one widget:
//   * `EditorViewport` renders the *rows* (real `RenderBox`es, so they shape and
//     cache independently);
//   * `EditorLayerStack` paints the *overlays* (selection, indent guides, current
//     line, caret) on top of them.
//
// 1:1 reference: `View` composes `ViewLines` with `contentViewOverlays` and
// `ViewCursors` in that order (see `view.ts`). The split here is the same; what
// differs is that the rows are Flutter render objects rather than DOM elements.
//
// Order (bottom to top):
//   1. EditorViewport   — background is painted by the background layer instead
//   2. layer stack      — background → selections → indent guides → cursors
//
// The text layer of the stack is *not* used: the rows already paint the text, so
// including `EditorViewLinesLayer` would draw every glyph twice.

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'editor_cursor_style.dart';
import 'caret_animation.dart';
import 'editor_layer.dart';
import 'editor_layer_stack.dart';
import 'editor_layer_metrics_bridge.dart' show LayerGeometryFromScroll;
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'syntax_highlighter.dart';
import 'view_model.dart';
import 'editor_viewport.dart';
import 'layers/background_layer.dart';
import 'layers/indent_guides_layer.dart';
import 'layers/selections_layer.dart';

/// 1:1: `EditorOption.mouseStyle` — the pointer shown over the content.
enum EditorMouseStyle {
  /// An I-beam, as over a text field. Monaco's default.
  text,

  /// The platform arrow.
  pointer,

  /// The copy cursor (`cursor: copy`), used when a modifier would duplicate.
  copy,
}

/// A complete, scrollable editor view.
class MonacoEditorView extends StatefulWidget {
  const MonacoEditorView({
    super.key,
    required this.document,
    required this.metrics,
    required this.textStyle,
    required this.colors,
    this.scrollState,
    this.selection,
    this.selections,
    this.cursorStyle = EditorCursorStyle.line,
    this.cursorBlinking = EditorCursorBlinking.blink,
    this.cursorWidth = 2,
    this.showCurrentLine = true,
    this.showIndentGuides = true,
    this.scrollBy = const Offset(0, 60),
    this.overscanRows = 2,
    this.focusable = true,
    this.mouseStyle = EditorMouseStyle.text,
    this.highlighter,
    this.viewModel,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final TextStyle textStyle;
  final EditorLayerColors colors;

  /// External scroll state; one is created when omitted (and disposed with the
  /// widget in that case).
  final EditorScrollState? scrollState;

  /// Primary selection, when the host tracks one.
  final Range? selection;

  /// All selections; defaults to `[selection]`.
  final List<Range>? selections;

  final EditorCursorStyle cursorStyle;
  final EditorCursorBlinking cursorBlinking;
  final double cursorWidth;

  final bool showCurrentLine;
  final bool showIndentGuides;

  /// Pixels scrolled per wheel notch.
  final Offset scrollBy;

  final int overscanRows;

  /// Whether tapping the view takes focus.
  ///
  /// A read-only viewer sets this false: taking focus would register the platform
  /// text-input client and offer a keyboard for a document nobody can type into.
  final bool focusable;

  /// The pointer shown over the content.
  ///
  /// 1:1: `mouseStyle` defaults to `'text'`, which is the I-beam a text field
  /// uses — the same affordance a browser gives a `contenteditable` region.
  final EditorMouseStyle mouseStyle;

  /// Optional syntax source; rows render in [textStyle] without one.
  final SyntaxHighlighter? highlighter;

  /// Optional projection into view lines, which makes folding and wrapping visible.
  ///
  /// When supplied, [document]'s line count no longer drives the scroll extent — the
  /// view model's does.
  final ViewModel? viewModel;

  @override
  State<MonacoEditorView> createState() => _MonacoEditorViewState();
}

class _MonacoEditorViewState extends State<MonacoEditorView> {
  EditorScrollState? _ownedScroll;
  EditorScrollState get _scroll =>
      widget.scrollState ?? (_ownedScroll ??= EditorScrollState());

  FocusNode? _ownedFocus;
  FocusNode get _focus => _ownedFocus ??= FocusNode();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScrollChanged);
  }

  @override
  void didUpdateWidget(MonacoEditorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrollState, widget.scrollState)) {
      (oldWidget.scrollState ?? _ownedScroll)?.removeListener(_onScrollChanged);
      _scroll.addListener(_onScrollChanged);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScrollChanged);
    _ownedScroll?.dispose();
    _ownedFocus?.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (mounted) setState(() {});
  }

  /// The widest row seen so far, in content coordinates.
  ///
  /// Starts at 0 and only grows during a build: the viewport measures what it
  /// materialises, and lines scrolled out of view are not measured. Reporting resets it
  /// only when the document shrinks, which keeps the scrollbar from jittering.
  double _measuredContentWidth = 0;

  void _onContentWidthMeasured(double width) {
    if (width <= _measuredContentWidth) return;
    _measuredContentWidth = width;
    if (mounted) setState(() {});
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;

    double dy = event.scrollDelta.dy;
    double dx = event.scrollDelta.dx;

    // 1:1: `View`'s wheel handler. A plain wheel reports only `dy`; the horizontal
    // axis comes from a trackpad's `dx`, or from Shift + wheel, which every desktop
    // editor maps to horizontal. Without the Shift rule a conventional mouse could not
    // reach a long line at all.
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift = pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    if (shift && dx == 0) {
      dx = dy;
      dy = 0;
    }

    final double stepY = widget.scrollBy.dy == 0 ? 0 : dy / widget.scrollBy.dy;
    final double stepX = widget.scrollBy.dx == 0 ? 0 : dx / widget.scrollBy.dx;

    // Wheel deltas arrive in pixels; the multiplier only matters for hosts that
    // want "one notch = N lines" instead of pixel-exact scrolling.
    _scroll.scrollBy(
      dx: stepX == 0 ? dx : stepX * widget.scrollBy.dx,
      dy: stepY == 0 ? dy : stepY * widget.scrollBy.dy,
    );
  }

  Range get _primarySelection =>
      widget.selection ?? Range(1, 1, 1, 1);

  List<Range> get _selections {
    final List<Range>? given = widget.selections;
    if (given != null && given.isNotEmpty) return given;
    return <Range>[_primarySelection];
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints c) {
      final double width = c.maxWidth.isFinite ? c.maxWidth : 0;
      final double height = c.maxHeight.isFinite ? c.maxHeight : 0;

      // In view space the row count differs from the model line count (folds remove
      // rows, wrapping adds them), and the scroll extent must follow the rows or the
      // content would scroll past its end or stop short.
      final int rowCount =
          widget.viewModel?.viewLineCount ?? widget.document.getLineCount();
      final double contentHeight = widget.metrics.contentHeight(rowCount);
      // `contentWidth` is the widest measured row, not the viewport width. Using the
      // viewport width (an earlier version did) makes `maxScrollLeft` permanently 0,
      // so horizontal scrolling silently does nothing.
      final double contentWidth = _measuredContentWidth > width
          ? _measuredContentWidth
          : width;
      _scroll.applyMetrics(
        contentWidth: contentWidth,
        contentHeight: contentHeight,
        viewportWidth: width,
        viewportHeight: height,
      );

      final EditorLayerGeometry geometry = LayerGeometryFromScroll.build(
        metrics: widget.metrics,
        scrollTop: _scroll.scrollTop,
        scrollLeft: _scroll.scrollLeft,
        viewport: Size(width, height),
        contentLeft: 0,
        document: widget.document,
      );

      final List<EditorLayer> layers = <EditorLayer>[
        if (widget.showCurrentLine)
          EditorCurrentLineLayer(
            color: widget.colors.currentLine,
            borderColor: widget.colors.currentLineBorder,
          ),
        EditorSelectionsLayer(color: widget.colors.selection),
        if (widget.showIndentGuides)
          EditorIndentGuidesLayer(
            guideColor: widget.colors.indentGuide,
            activeGuideColor: widget.colors.indentGuideActive,
          ),
        _CaretLayer(
          color: widget.colors.foreground,
          style: widget.cursorStyle,
          blinking: widget.cursorBlinking,
          caretWidth: widget.cursorWidth,
        ),
      ];

      final Widget content = Listener(
        onPointerSignal: _handlePointerSignal,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.focusable ? () => _focus.requestFocus() : null,
          child: Stack(
              children: <Widget>[
                // The document's own background, then the rows.
                Positioned.fill(
                  child: ColoredBox(
                    color: widget.colors.background,
                    child: EditorViewport(
                      document: widget.document,
                      metrics: widget.metrics,
                      textStyle: widget.textStyle,
                      scrollOffset:
                          Offset(_scroll.scrollLeft, _scroll.scrollTop),
                      overscanRows: widget.overscanRows,
                      highlighter: widget.highlighter,
                      horizontalScrollOffset: _scroll.scrollLeft,
                      onContentWidthMeasured: _onContentWidthMeasured,
                      viewModel: widget.viewModel,
                    ),
                  ),
                ),
                // Overlays above the rows.
                Positioned.fill(
                  child: IgnorePointer(
                    child: EditorLayerStackView(
                      layers: layers,
                      geometry: geometry,
                      document: widget.document,
                      selection: _primarySelection,
                      selections: _selections,
                      focused: _focus.hasFocus,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

      // 1:1: the editor root carries `cursor: text` by default (Monaco adds a
      // `mouse-default` / `mouse-copy` class for the other two styles).
      final Widget pointed = MouseRegion(
        cursor: _cursorFor(widget.mouseStyle),
        child: content,
      );

      return widget.focusable
          ? Focus(focusNode: _focus, child: pointed)
          : pointed;
    });
  }
}

/// Maps [EditorMouseStyle] onto Flutter's system cursors.
///
/// 1:1: `cursor: text | default | copy` in `editor.css`.
MouseCursor _cursorFor(EditorMouseStyle style) {
  switch (style) {
    case EditorMouseStyle.text:
      return SystemMouseCursors.text;
    case EditorMouseStyle.pointer:
      return SystemMouseCursors.basic;
    case EditorMouseStyle.copy:
      return SystemMouseCursors.copy;
  }
}

/// Paints an [EditorLayerStack] as a widget.
class EditorLayerStackView extends StatefulWidget {
  const EditorLayerStackView({
    super.key,
    required this.layers,
    required this.geometry,
    required this.document,
    required this.selection,
    required this.selections,
    required this.focused,
  });

  final List<EditorLayer> layers;
  final EditorLayerGeometry geometry;
  final Document document;
  final Range selection;
  final List<Range> selections;
  final bool focused;

  @override
  State<EditorLayerStackView> createState() => _EditorLayerStackViewState();
}

class _EditorLayerStackViewState extends State<EditorLayerStackView> {
  late EditorLayerStack _stack = EditorLayerStack(widget.layers);

  @override
  void didUpdateWidget(EditorLayerStackView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameLayers(oldWidget.layers, widget.layers)) {
      _stack = EditorLayerStack(widget.layers);
    }
  }

  static bool _sameLayers(List<EditorLayer> a, List<EditorLayer> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LayerStackPainter(
        stack: _stack,
        geometry: widget.geometry,
        document: widget.document,
        selection: widget.selection,
        selections: widget.selections,
        focused: widget.focused,
      ),
    );
  }
}

class _LayerStackPainter extends CustomPainter {
  _LayerStackPainter({
    required this.stack,
    required this.geometry,
    required this.document,
    required this.selection,
    required this.selections,
    required this.focused,
  });

  final EditorLayerStack stack;
  final EditorLayerGeometry geometry;
  final Document document;
  final Range selection;
  final List<Range> selections;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    stack.paint(EditorLayerContext(
      canvas: canvas,
      document: document,
      geometry: geometry,
      selection: selection,
      selections: selections,
      focused: focused,
    ));
  }

  @override
  bool shouldRepaint(_LayerStackPainter oldDelegate) =>
      !identical(oldDelegate.stack, stack) ||
      oldDelegate.geometry != geometry ||
      oldDelegate.focused != focused ||
      oldDelegate.selection != selection ||
      oldDelegate.selections != selections ||
      oldDelegate.document.getVersionId() != document.getVersionId();
}

/// A thin adapter so the caret layer can be built from the same enum the render
/// object uses.
class _CaretLayer extends EditorLayer {
  const _CaretLayer({
    required this.color,
    required this.style,
    required this.blinking,
    required this.caretWidth,
  });

  final Color color;
  final EditorCursorStyle style;
  final EditorCursorBlinking blinking;
  final double caretWidth;

  @override
  EditorLayerKind get kind => EditorLayerKind.viewCursors;

  @override
  String get debugName => 'caret';

  @override
  bool get repaintsOnCaretOnly => true;

  @override
  void paint(EditorLayerContext context) {
    if (!context.focused) return;
    final EditorLayerGeometry g = context.geometry;
    for (final Range selection in context.selections) {
      if (!selection.isEmptyRange()) continue;
      final int line = selection.startLineNumber;
      if (!g.isLineVisible(line)) continue;

      final CaretFrame frame = CaretAnimation.frameAt(
          DateTime.now().difference(_epoch),
          blinking: blinking,
          focused: true);
      if (frame.isInvisible) continue;

      final double left = g.columnLeft(selection.startColumn);
      final double top = g.lineTop(line);
      final Paint paint = Paint()
        ..color = color.withValues(alpha: color.a * frame.opacity)
        ..style = PaintingStyle.fill;

      switch (style) {
        case EditorCursorStyle.line:
          context.canvas.drawRect(
              Rect.fromLTWH(left, top, caretWidth < 1 ? 2 : caretWidth, g.lineHeight),
              paint);
        case EditorCursorStyle.lineThin:
          context.canvas.drawRect(
              Rect.fromLTWH(left, top, 1, g.lineHeight), paint);
        case EditorCursorStyle.block:
        case EditorCursorStyle.blockOutline:
          context.canvas.drawRect(
              Rect.fromLTWH(left, top, g.charWidth, g.lineHeight), paint);
        case EditorCursorStyle.underline:
          context.canvas.drawRect(
              Rect.fromLTWH(left, top + g.lineHeight - 2, g.charWidth, 2),
              paint);
        case EditorCursorStyle.underlineThin:
          context.canvas.drawRect(
              Rect.fromLTWH(left, top + g.lineHeight - 1, g.charWidth, 1),
              paint);
      }
    }
  }
}

/// The blink epoch, shared by every caret layer.
final DateTime _epoch = DateTime.now();

/// Convenience: a default light/dark palette.
abstract final class EditorLayerPalettes {
  static const EditorLayerColors light = EditorLayerColors(
    background: Color(0xFFFFFFFF),
    foreground: Color(0xFF000000),
    selection: Color(0x6681C7E8),
    currentLine: Color(0xFFF3F3F3),
    indentGuide: Color(0xFFD3D3D3),
    indentGuideActive: Color(0xFF939393),
  );

  static const EditorLayerColors dark = EditorLayerColors(
    background: Color(0xFF1E1E1E),
    foreground: Color(0xFFD4D4D4),
    selection: Color(0x66264F78),
    currentLine: Color(0xFF282828),
    indentGuide: Color(0xFF404040),
    indentGuideActive: Color(0xFF707070),
  );
}
