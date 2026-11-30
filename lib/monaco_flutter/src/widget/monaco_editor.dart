import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        PointerDownEvent,
        PointerExitEvent,
        PointerScrollEvent,
        PointerSignalEvent;
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter/scheduler.dart'
    show SchedulerBinding, Ticker;
import 'package:flutter/widgets.dart';

import '../controller/monaco_editor_controller.dart';
import '../find/find_controller.dart';
import '../host/i_monaco_host.dart';
import '../host/viewport_coordinates.dart';
import '../input/input_adapter.dart';
import '../input/text_input_bridge.dart';
import '../overlays/find_bar.dart';
import '../overlays/peek_view.dart';
import '../render/editor_layout.dart';
import '../render/layers/gutter_layer.dart';
import '../render/monaco_editor_render_object.dart';
import '../services/context_menu_bridge.dart';
import '../services/scroll_bridge.dart';
import '../services/scroll_inertia.dart';
import '../../../src/components/semi_popover.dart' show SemiPopover;
import '../../../src/components/semi_tooltip.dart' show SemiTooltipTrigger;
import '../../../src/overlay/tooltip_positioning.dart' show SemiTooltipPosition;
import '../render/overlays.dart';

/// A Flutter code editor driven by a [MonacoEditorController].
///
/// M1: **read-only, virtualized** rendering on a dedicated
/// [RenderMonacoEditor] (RenderBox). Supports mouse-wheel/trackpad scrolling,
/// drag scrolling, and keyboard navigation (arrows / page / home / end).
/// Editing, IME and selection gestures arrive in M2.
class MonacoEditor extends StatefulWidget {
  const MonacoEditor({
    super.key,
    required this.controller,
    this.focusNode,
    this.autofocus = false,
    this.onSubmit,
  });

  final MonacoEditorController controller;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Called when the platform text input reports a "done" action.
  final ValueChanged<String>? onSubmit;

  @override
  State<MonacoEditor> createState() => _MonacoEditorState();
}

class _MonacoEditorState extends State<MonacoEditor>
    with SingleTickerProviderStateMixin {
  final ScrollBridge _scroll = ScrollBridge();
  final GlobalKey _editorKey = GlobalKey();
  FocusNode? _ownedFocus;
  FocusNode? _boundFocus;
  MonacoTextInputBridge? _input;
  late InputAdapter _inputAdapter;
  late ContextMenuBridge _contextMenu;
  late FindController _find;
  Ticker? _flingTicker;
  Ticker? _cursorTicker;
  Duration _lastBlinkElapsed = Duration.zero;
  Duration _blinkAccum = Duration.zero;
  bool _cursorVisible = true;
  bool _suppressTap = false;
  bool _minimapDragging = false;
  double _minimapGrabOffset = 0;
  bool _scrollbarDragging = false;
  bool _scrollbarVertical = true;
  double _scrollbarGrabOffset = 0;
  ScrollInertia? _inertia;
  Duration _lastFlingElapsed = Duration.zero;
  double _charWidth = 8;
  double _maxDigitWidth = 8;
  Size _viewportSize = Size.zero;
  late _WidgetMonacoHost _host;

  MonacoEditorController get _controller => widget.controller;

  FocusNode get _focusNode => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  RenderMonacoEditor? get _renderBox {
    final RenderObject? ro = _editorKey.currentContext?.findRenderObject();
    return ro is RenderMonacoEditor ? ro : null;
  }

  @override
  void initState() {
    super.initState();
    _host = _WidgetMonacoHost(this);
    _controller.attachHost(_host);
    _charWidth = _measureCharWidth();
    _maxDigitWidth = _measureMaxDigitWidth();
    _input = MonacoTextInputBridge(
      controller: _controller,
      onSubmitted: widget.onSubmit,
    );
    _inputAdapter = InputAdapter(
      controller: _controller,
      resolvePosition: _resolvePosition,
      onChanged: _revealActive,
    );
    _contextMenu = ContextMenuBridge(
      controller: _controller,
      onChanged: _revealActive,
    );
    _find = FindController(controller: _controller);
    _boundFocus = _focusNode;
    _boundFocus!.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant MonacoEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.attachHost(null);
      _controller.attachHost(_host);
      _charWidth = _measureCharWidth();
    _maxDigitWidth = _measureMaxDigitWidth();
      _recreateInputBridge();
      _inputAdapter = InputAdapter(
        controller: _controller,
        resolvePosition: _resolvePosition,
        onChanged: _revealActive,
      );
      _contextMenu = ContextMenuBridge(
        controller: _controller,
        onChanged: _revealActive,
      );
      _find.dispose();
      _find = FindController(controller: _controller);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      _boundFocus?.removeListener(_onFocusChanged);
      _boundFocus = _focusNode;
      _boundFocus!.addListener(_onFocusChanged);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _charWidth = _measureCharWidth();
    _maxDigitWidth = _measureMaxDigitWidth();
  }

  @override
  void dispose() {
    _stopFling();
    _stopBlink();
    _find.dispose();
    _input?.close();
    _boundFocus?.removeListener(_onFocusChanged);
    _controller.attachHost(null);
    _scroll.dispose();
    _ownedFocus?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    final bool focused = _boundFocus?.hasFocus ?? false;
    if (focused && !_controller.readOnly) {
      _input?.open();
      if (_controller.options.cursorBlinking) _startBlink();
    } else {
      _input?.close();
      _stopBlink();
      _setCursorVisible(true);
    }
  }

  void _startBlink() {
    if (_cursorTicker != null) return;
    _lastBlinkElapsed = Duration.zero;
    _blinkAccum = Duration.zero;
    _cursorTicker = createTicker(_onBlinkTick)..start();
  }

  void _stopBlink() {
    _cursorTicker?.stop();
    _cursorTicker?.dispose();
    _cursorTicker = null;
  }

  void _onBlinkTick(Duration elapsed) {
    final Duration dt = elapsed - _lastBlinkElapsed;
    _lastBlinkElapsed = elapsed;
    _blinkAccum += dt;
    if (_blinkAccum >= const Duration(milliseconds: 530)) {
      _blinkAccum = Duration.zero;
      _setCursorVisible(!_cursorVisible);
    }
  }

  void _setCursorVisible(bool visible) {
    if (visible == _cursorVisible) return;
    _cursorVisible = visible;
    _renderBox?.setCursorVisible(visible);
  }

  void _recreateInputBridge() {
    _input?.close();
    _input = MonacoTextInputBridge(
      controller: _controller,
      onSubmitted: widget.onSubmit,
    );
    if ((_boundFocus?.hasFocus ?? false) && !_controller.readOnly) {
      _input?.open();
    }
  }

  double _measureMaxDigitWidth() {
    final double measured = ViewportCoordinates.measureMaxDigitWidth(
      _controller.options.textStyle,
    );
    return measured > 0 ? measured : 8;
  }

  double _measureCharWidth() {
    final double measured = ViewportCoordinates.measureCharWidth(
      '0000000000',
      _controller.options.textStyle,
    );
    return measured > 0 ? measured : 8;
  }

  double get _lineHeight => _controller.options.resolvedLineHeight;


  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      _stopFling();
      _scroll.scrollBy(Offset(event.scrollDelta.dx, event.scrollDelta.dy));
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return;
    if (_scrollbarDragging) {
      if (_scrollbarVertical) {
        ro.scrollFromVerticalScrollbar(event.localPosition.dy,
            grabOffset: _scrollbarGrabOffset);
      } else {
        ro.scrollFromHorizontalScrollbar(event.localPosition.dx,
            grabOffset: _scrollbarGrabOffset);
      }
      return;
    }
    if (_minimapDragging) {
      ro.scrollFromMinimap(event.localPosition.dy,
          grabOffset: _minimapGrabOffset);
      return;
    }
    ro.scrollbarHover = ro.isVerticalScrollbarOffset(event.localPosition) ||
        ro.isHorizontalScrollbarOffset(event.localPosition);
  }

  void _onPointerUp(PointerUpEvent event) {
    _minimapDragging = false;
    _minimapGrabOffset = 0;
    _scrollbarDragging = false;
    _scrollbarGrabOffset = 0;
    _renderBox?.scrollbarDragging = false;
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _minimapDragging = false;
    _minimapGrabOffset = 0;
    _scrollbarDragging = false;
    _scrollbarGrabOffset = 0;
    _renderBox?.scrollbarDragging = false;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    return _inputAdapter.keyboard.handleKey(
      event,
      viewportHeight: _viewportSize.height,
      lineHeight: _lineHeight,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _suppressTap = false;
    final RenderMonacoEditor? minimap = _renderBox;
    if (minimap != null && minimap.isMinimapOffset(event.localPosition)) {
      // Monaco minimap: click jumps the viewport; dragging the slider keeps
      // the grabbed point under the pointer. The caret stays where it was.
      _minimapDragging = true;
      final Rect? slider = minimap.minimapSliderRect;
      _minimapGrabOffset =
          (slider != null && slider.contains(event.localPosition))
              ? event.localPosition.dy - slider.top
              : 0;
      minimap.scrollFromMinimap(event.localPosition.dy,
          grabOffset: _minimapGrabOffset);
      _suppressTap = true;
      return;
    }
    final RenderMonacoEditor? ro = _renderBox;
    if (ro != null) {
      final Offset local = event.localPosition;
      if (ro.isVerticalScrollbarOffset(local)) {
        final Rect? thumb = ro.verticalScrollbarThumbRect;
        _scrollbarDragging = true;
        _scrollbarVertical = true;
        _scrollbarGrabOffset =
            (thumb != null && thumb.contains(local)) ? local.dy - thumb.top : (thumb?.height ?? 0) / 2;
        ro.scrollbarDragging = true;
        ro.scrollFromVerticalScrollbar(local.dy,
            grabOffset: _scrollbarGrabOffset);
        _suppressTap = true;
        return;
      }
      if (ro.isHorizontalScrollbarOffset(local)) {
        final Rect? thumb = ro.horizontalScrollbarThumbRect;
        _scrollbarDragging = true;
        _scrollbarVertical = false;
        _scrollbarGrabOffset = (thumb != null && thumb.contains(local))
            ? local.dx - thumb.left
            : (thumb?.width ?? 0) / 2;
        ro.scrollbarDragging = true;
        ro.scrollFromHorizontalScrollbar(local.dx,
            grabOffset: _scrollbarGrabOffset);
        _suppressTap = true;
        return;
      }
      final double pad = _controller.options.padding;
      final double foldLeft = pad + ro.decorationsLeft;
      final double iconRight = foldLeft + GutterLayer.foldIconWidth;
      if (local.dx >= foldLeft && local.dx <= iconRight) {
        final MonacoPosition pos = ro.getPositionForOffset(local);
        if (_controller.isFoldStart(pos.lineNumber)) {
          // Immediate fold on pointer-down: avoids the ~300ms double-tap
          // arbitration delay of onTapUp, and avoids focusing/opening IME.
          _controller.toggleFold(pos.lineNumber);
          _suppressTap = true;
          return;
        }
      }

      // Immediate caret placement on pointer-down as well (same arbitration
      // delay otherwise applies to onTapUp). This mirrors Monaco, which moves
      // the caret as soon as the mouse goes down.
      final MonacoPosition pos = ro.getPositionForOffset(local);
      _controller.setCursor(pos);
      _suppressTap = true;
    }
    _focusNode.requestFocus();
  }

  void _handleTap(Offset localPosition, double gutterWidth) {
    if (_suppressTap) {
      // Fold already handled on pointer-down; swallow the delayed tap.
      _suppressTap = false;
      return;
    }
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return;
    final double pad = _controller.options.padding;
    final MonacoPosition pos = ro.getPositionForOffset(localPosition);
    final double foldLeft = pad + ro.decorationsLeft;
    final double iconRight = foldLeft + GutterLayer.foldIconWidth;
    if (localPosition.dx >= foldLeft &&
        localPosition.dx <= iconRight &&
        _controller.isFoldStart(pos.lineNumber)) {
      // Fallback for synthetic taps (no pointer-down seen).
      _controller.toggleFold(pos.lineNumber);
      return;
    }
    _inputAdapter.mouse.onTap(localPosition);
  }

  MonacoPosition _resolvePosition(Offset localPosition) {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return const MonacoPosition(1, 1);
    return ro.getPositionForOffset(localPosition);
  }

  void _scheduleImeCaretUpdate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final RenderMonacoEditor? ro = _renderBox;
      final MonacoTextInputBridge? input = _input;
      if (ro == null || input == null || !input.isOpen) return;
      final Offset off = ro.getOffsetForPosition(_controller.selection.active);
      input.updateCaretRect(Rect.fromLTWH(off.dx, off.dy, 1, _lineHeight));
    });
  }

  void _revealActive() {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return;
    final MonacoPosition pos = _controller.selection.active;
    final double top = _controller.options.padding +
        (pos.lineNumber - 1) * _lineHeight;
    final double bottom = top + _lineHeight;
    final double viewTop = _scroll.offset.dy;
    final double viewBottom = viewTop + ro.size.height;
    double newY = viewTop;
    if (top < viewTop) {
      newY = top - _controller.options.padding;
    } else if (bottom > viewBottom) {
      newY = bottom - ro.size.height + _controller.options.padding;
    }
    if (newY != viewTop) _scroll.scrollToY(newY);
  }

  void _stopFling() {
    _flingTicker?.stop();
    _flingTicker?.dispose();
    _flingTicker = null;
    _inertia = null;
    _lastFlingElapsed = Duration.zero;
  }

  void _startFling(double velocity) {
    if (velocity.abs() < 50) return;
    _stopFling();
    _inertia = ScrollInertia(velocity: -velocity);
    _flingTicker = createTicker(_onFlingTick)..start();
  }

  void _onFlingTick(Duration elapsed) {
    final ScrollInertia? inertia = _inertia;
    if (inertia == null) {
      _stopFling();
      return;
    }
    final double dt =
        (elapsed - _lastFlingElapsed).inMicroseconds / Duration.microsecondsPerSecond;
    _lastFlingElapsed = elapsed;
    if (dt <= 0) return;
    _scroll.scrollBy(Offset(0, inertia.advance(dt)));
    if (inertia.done) _stopFling();
  }

  @override
  Widget build(BuildContext context) {
    final MonacoEditorController c = _controller;
    return AnimatedBuilder(
      animation: c,
      builder: (BuildContext context, Widget? _) {
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: Semantics(
                label: 'Code editor',
                hint: '${c.lineCount} lines',
                textField: true,
                child: _buildEditorCore(context),
              ),
            ),
            if (c.findVisible)
              Positioned(
                top: 8,
                right: 16,
                child: FindBar(
                  findController: _find,
                  onClose: () => c.setFindVisible(false),
                ),
              ),
            ..._buildOverlays(context),
          ],
        );
      },
    );
  }

  List<Widget> _buildOverlays(BuildContext context) {
    final List<Widget> out = <Widget>[];
    final SuggestState? st = _controller.suggestState;
    if (st != null && !st.isEmpty) {
      final Offset? off = _overlayOffsetFor(st.line, st.column);
      if (off != null) {
        out.add(Positioned(
          left: off.dx,
          top: off.dy,
          child: SemiPopover(
            trigger: SemiTooltipTrigger.custom,
            visible: true,
            showArrow: false,
            position: SemiTooltipPosition.bottom,
            closeOnEsc: true,
            onVisibleChange: (bool v) {
              if (!v) _controller.hideSuggestions();
            },
            content: _SuggestPopup(controller: _controller),
            child: const SizedBox(width: 1, height: 1),
          ),
        ));
      }
    }
    final PeekState? peek = _controller.peek;
    if (peek != null && !peek.isEmpty) {
      final RenderMonacoEditor? ro = _renderBox;
      if (ro == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        final Offset anchor = ro.getOffsetForPosition(
            MonacoPosition(_controller.selection.active.lineNumber, 1));
        final double maxTop = math.max(0.0, ro.size.height - 120);
        final double top = (anchor.dy + _lineHeight).clamp(0.0, maxTop);
        final double height =
            math.min(200.0, math.max(120.0, ro.size.height - top - 8));
        out.add(Positioned(
          left: 8,
          right: 8,
          top: top,
          child: Focus(
            autofocus: true,
            descendantsAreFocusable: false,
            onKeyEvent: (FocusNode node, KeyEvent event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                _closePeek();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: PeekView(
              key: const ValueKey('monaco-peek'),
              state: peek,
              languageId: _controller.languageId,
              theme: _controller.theme,
              height: height,
              onClose: _closePeek,
              onPrevious: _controller.peekPrevious,
              onNext: _controller.peekNext,
            ),
          ),
        ));
      }
    }
    final HoverInfo? h = _controller.hoverInfo;
    if (h != null) {
      final Offset? off = _overlayOffsetFor(h.line, h.column);
      if (off != null) {
        out.add(Positioned(
          left: off.dx,
          top: off.dy,
          child: SemiPopover(
            trigger: SemiTooltipTrigger.custom,
            visible: true,
            showArrow: false,
            position: SemiTooltipPosition.top,
            closeOnEsc: true,
            onVisibleChange: (bool v) {
              if (!v) _controller.setHover(null);
            },
            content: _HoverPopup(text: h.text),
            child: const SizedBox(width: 1, height: 1),
          ),
        ));
      }
    }
    return out;
  }

  void _closePeek() {
    _controller.hidePeek();
    if (!_controller.readOnly) _focusNode.requestFocus();
  }

  Offset? _overlayOffsetFor(int line, int column) {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) {
      // First frame: schedule a rebuild once the render box is laid out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return null;
    }
    final Offset off = ro.getOffsetForPosition(MonacoPosition(line, column));
    if (off.dy < -_lineHeight || off.dy > ro.size.height) return null;
    final double dx = off.dx.clamp(0.0, ro.size.width);
    return Offset(dx, off.dy + _lineHeight);
  }

  Widget _buildEditorCore(BuildContext context) {
    final MonacoEditorController c = _controller;
    _scheduleImeCaretUpdate();
    final double textScale =
        MediaQuery.maybeOf(context)?.textScaler.scale(1) ?? 1;
    final double charWidth = _charWidth * textScale;
    final bool editable = !c.readOnly;

    return MouseRegion(
      onExit: (PointerExitEvent _) {
        _renderBox?.scrollbarHover = false;
      },
      child: ColoredBox(
        color: c.theme.background,
        child: LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
        _viewportSize = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 800,
          constraints.hasBoundedHeight ? constraints.maxHeight : 600,
        );
        // One layout formula shared with the ported
        // `EditorLayoutInfoComputer`: glyph margin, line numbers, folding
        // decorations, minimap width all come from Monaco's computation.
        final int digits = math.max(1, c.lineCount.toString().length);
        final layoutInfo = MonacoEditorLayout.compute(
          options: c.options,
          viewportWidth: _viewportSize.width,
          viewportHeight: _viewportSize.height,
          lineHeight: _lineHeight,
          typicalHalfwidthCharacterWidth: charWidth,
          maxDigitWidth: _maxDigitWidth * textScale,
          lineCount: math.max(1, c.lineCount),
          lineNumbersDigitCount: digits,
          pixelRatio: MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1,
        );
        final double gutterWidth = layoutInfo.contentLeft.toDouble();

        return Focus(
          focusNode: _focusNode,
          autofocus: widget.autofocus,
          onKeyEvent: _onKeyEvent,
          child: Listener(
            onPointerSignal: _onPointerSignal,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (TapUpDetails d) =>
                  _handleTap(d.localPosition, gutterWidth),
              onDoubleTapDown: editable
                  ? (TapDownDetails d) =>
                      _inputAdapter.mouse.onDoubleTap(d.localPosition)
                  : null,
              onLongPressStart: editable
                  ? (LongPressStartDetails d) =>
                      _inputAdapter.mouse.onLongPress(d.localPosition)
                  : null,
              onPanStart: editable
                  ? (DragStartDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _inputAdapter.mouse.onPanStart(d.localPosition);
                    }
                  : null,
              onPanUpdate: editable
                  ? (DragUpdateDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _inputAdapter.mouse.onPanUpdate(d.localPosition);
                    }
                  : null,
              onPanEnd: editable
                  ? (DragEndDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _inputAdapter.mouse.onPanEnd();
                    }
                  : null,
              onSecondaryTapDown: (TapDownDetails d) {
                _controller.setCursor(_resolvePosition(d.localPosition));
                _contextMenu.showMenuAt(context, d.globalPosition);
              },
              onVerticalDragUpdate: !editable
                  ? (DragUpdateDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _scroll.scrollBy(Offset(0, -d.delta.dy));
                    }
                  : null,
              onVerticalDragStart: !editable
                  ? (DragStartDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _stopFling();
                    }
                  : null,
              onVerticalDragEnd: !editable
                  ? (DragEndDetails d) {
                      if (_minimapDragging || _scrollbarDragging) return;
                      _startFling(d.primaryVelocity ?? 0);
                    }
                  : null,
              onHorizontalDragUpdate: !editable
                  ? (DragUpdateDetails d) =>
                      _scroll.scrollBy(Offset(-d.delta.dx, 0))
                  : null,
              child: _RawMonacoEditor(
                key: _editorKey,
                controller: c,
                scroll: _scroll,
                charWidth: charWidth,
                lineHeight: _lineHeight,
                gutterWidth: gutterWidth,
                minimapWidth: layoutInfo.minimap.minimapWidth.toDouble(),
                glyphMarginWidth: layoutInfo.glyphMarginWidth.toDouble(),
                lineNumbersLeft: layoutInfo.lineNumbersLeft.toDouble(),
                lineNumbersWidth: layoutInfo.lineNumbersWidth.toDouble(),
                decorationsLeft: layoutInfo.decorationsLeft.toDouble(),
                decorationsWidth: layoutInfo.decorationsWidth.toDouble(),
                scrollbarWidth: layoutInfo.verticalScrollbarWidth.toDouble(),
                horizontalScrollbarHeight:
                    layoutInfo.horizontalScrollbarHeight.toDouble(),
                padding: c.options.padding,
              ),
            ),
          ),
        );
        }),
      ),
    );
  }

  // --- used by _WidgetMonacoHost ---
  Size get hostViewportSize => _viewportSize;
  double get hostLineHeight => _lineHeight;
  double hostMeasure(String text) {
    final TextPainter tp = TextPainter(
      text: TextSpan(text: text, style: _controller.options.textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final double w = tp.width;
    tp.dispose();
    return w;
  }
}

/// Leaf widget that materialises a [RenderMonacoEditor].
class _RawMonacoEditor extends LeafRenderObjectWidget {
  const _RawMonacoEditor({
    super.key,
    required this.controller,
    required this.scroll,
    required this.charWidth,
    required this.lineHeight,
    required this.gutterWidth,
    required this.minimapWidth,
    required this.glyphMarginWidth,
    required this.lineNumbersLeft,
    required this.lineNumbersWidth,
    required this.decorationsLeft,
    required this.decorationsWidth,
    required this.scrollbarWidth,
    required this.horizontalScrollbarHeight,
    required this.padding,
  });

  final MonacoEditorController controller;
  final ScrollBridge scroll;
  final double charWidth;
  final double lineHeight;
  final double gutterWidth;
  final double minimapWidth;
  final double glyphMarginWidth;
  final double lineNumbersLeft;
  final double lineNumbersWidth;
  final double decorationsLeft;
  final double decorationsWidth;
  final double scrollbarWidth;
  final double horizontalScrollbarHeight;
  final double padding;

  @override
  RenderMonacoEditor createRenderObject(BuildContext context) {
    return RenderMonacoEditor(
      controller: controller,
      scroll: scroll,
      charWidth: charWidth,
      lineHeight: lineHeight,
      gutterWidth: gutterWidth,
      minimapWidth: minimapWidth,
      glyphMarginWidth: glyphMarginWidth,
      lineNumbersLeft: lineNumbersLeft,
      lineNumbersWidth: lineNumbersWidth,
      decorationsLeft: decorationsLeft,
      decorationsWidth: decorationsWidth,
      scrollbarWidth: scrollbarWidth,
      horizontalScrollbarHeight: horizontalScrollbarHeight,
      padding: padding,
    );
  }

  @override
  void updateRenderObject(
      BuildContext context, RenderMonacoEditor renderObject) {
    renderObject
      ..controller = controller
      ..scroll = scroll
      ..charWidth = charWidth
      ..lineHeight = lineHeight
      ..gutterWidth = gutterWidth
      ..minimapWidth = minimapWidth
      ..glyphMarginWidth = glyphMarginWidth
      ..lineNumbersLeft = lineNumbersLeft
      ..lineNumbersWidth = lineNumbersWidth
      ..decorationsLeft = decorationsLeft
      ..decorationsWidth = decorationsWidth
      ..scrollbarWidth = scrollbarWidth
      ..horizontalScrollbarHeight = horizontalScrollbarHeight
      ..padding = padding;
  }
}

/// Bridge implementation of [IMonacoHost] backed by the widget state.
class _WidgetMonacoHost implements IMonacoHost {
  _WidgetMonacoHost(this._state);

  final _MonacoEditorState _state;

  @override
  Size get viewportSize => _state.hostViewportSize;

  @override
  double get lineHeight => _state.hostLineHeight;

  @override
  double measureTextWidth(String text) => _state.hostMeasure(text);

  @override
  Offset positionToViewport(int lineNumber, int column) {
    final RenderMonacoEditor? ro = _state._renderBox;
    if (ro != null) {
      return ro.getOffsetForPosition(MonacoPosition(lineNumber, column));
    }
    return Offset.zero;
  }

  @override
  ({int lineNumber, int column}) viewportToPosition(Offset offset) {
    final RenderMonacoEditor? ro = _state._renderBox;
    if (ro != null) {
      final MonacoPosition p = ro.getPositionForOffset(offset);
      return (lineNumber: p.lineNumber, column: p.column);
    }
    return (lineNumber: 1, column: 1);
  }

  @override
  void requestFrame() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_state.mounted) {
        // ignore: invalid_use_of_protected_member
        _state.setState(() {});
      }
    });
  }

  @override
  void setImeEnabled(bool enabled) {
    // M2: wire to the text input bridge.
  }
}

class _SuggestPopup extends StatelessWidget {
  const _SuggestPopup({required this.controller});

  final MonacoEditorController controller;

  @override
  Widget build(BuildContext context) {
    final SuggestState? state = controller.suggestState;
    if (state == null) return const SizedBox.shrink();
    final int count = state.items.length > 8 ? 8 : state.items.length;
    return Container(
      width: 240,
      constraints: BoxConstraints(maxHeight: 26.0 * count + 8),
      decoration: BoxDecoration(
        color: controller.theme.background,
        border: Border.all(
          color: controller.theme.lineNumberForeground.withValues(alpha: 0.3),
        ),
        borderRadius: BorderRadius.circular(4),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: count,
        itemBuilder: (BuildContext ctx, int i) {
          final bool selected = i == state.selectedIndex;
          return GestureDetector(
            onTap: () {
              controller.selectSuggestIndex(i);
              controller.acceptSuggest();
            },
            child: Container(
              color: selected ? controller.theme.selection : null,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                state.items[i].label,
                style: TextStyle(fontSize: 13, color: controller.theme.foreground),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HoverPopup extends StatelessWidget {
  const _HoverPopup({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        border: Border.all(color: const Color(0x33000000)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(text, style: const TextStyle(fontSize: 13)),
    );
  }
}
