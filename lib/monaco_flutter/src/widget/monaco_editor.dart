import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent;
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
import '../render/monaco_editor_render_object.dart';
import '../services/context_menu_bridge.dart';
import '../services/scroll_bridge.dart';
import '../services/scroll_inertia.dart';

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
  ScrollInertia? _inertia;
  Duration _lastFlingElapsed = Duration.zero;
  double _charWidth = 8;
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

  double _measureCharWidth() {
    final double measured = ViewportCoordinates.measureCharWidth(
      '0000000000',
      _controller.options.textStyle,
    );
    return measured > 0 ? measured : 8;
  }

  double get _lineHeight => _controller.options.resolvedLineHeight;

  double _gutterWidthFor(double charWidth) {
    final int digits = _controller.lineCount.toString().length;
    return _controller.options.gutterWidthFor(charWidth, digits);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      _stopFling();
      _scroll.scrollBy(Offset(event.scrollDelta.dx, event.scrollDelta.dy));
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    return _inputAdapter.keyboard.handleKey(
      event,
      viewportHeight: _viewportSize.height,
      lineHeight: _lineHeight,
    );
  }

  void _handleTap(Offset localPosition, double gutterWidth) {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return;
    final double pad = _controller.options.padding;
    final MonacoPosition pos = ro.getPositionForOffset(localPosition);
    if (localPosition.dx <= pad + gutterWidth &&
        _controller.isFoldStart(pos.lineNumber)) {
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
          ],
        );
      },
    );
  }

  Widget _buildEditorCore(BuildContext context) {
    final MonacoEditorController c = _controller;
    _scheduleImeCaretUpdate();
    final double textScale =
        MediaQuery.maybeOf(context)?.textScaler.scale(1) ?? 1;
    final double charWidth = _charWidth * textScale;
    final bool editable = !c.readOnly;
    final double gutterWidth = _gutterWidthFor(charWidth);

    return ColoredBox(
      color: c.theme.background,
      child: LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
        _viewportSize = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 800,
          constraints.hasBoundedHeight ? constraints.maxHeight : 600,
        );

        return Focus(
          focusNode: _focusNode,
          autofocus: widget.autofocus,
          onKeyEvent: _onKeyEvent,
          child: Listener(
            onPointerSignal: _onPointerSignal,
            onPointerDown: (_) => _focusNode.requestFocus(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: editable
                  ? (TapUpDetails d) => _handleTap(d.localPosition, gutterWidth)
                  : null,
              onDoubleTapDown: editable
                  ? (TapDownDetails d) =>
                      _inputAdapter.mouse.onDoubleTap(d.localPosition)
                  : null,
              onLongPressStart: editable
                  ? (LongPressStartDetails d) =>
                      _inputAdapter.mouse.onLongPress(d.localPosition)
                  : null,
              onPanStart: editable
                  ? (DragStartDetails d) =>
                      _inputAdapter.mouse.onPanStart(d.localPosition)
                  : null,
              onPanUpdate: editable
                  ? (DragUpdateDetails d) =>
                      _inputAdapter.mouse.onPanUpdate(d.localPosition)
                  : null,
              onPanEnd: editable
                  ? (DragEndDetails d) => _inputAdapter.mouse.onPanEnd()
                  : null,
              onSecondaryTapDown: (TapDownDetails d) {
                _controller.setCursor(_resolvePosition(d.localPosition));
                _contextMenu.showMenuAt(context, d.globalPosition);
              },
              onVerticalDragUpdate: !editable
                  ? (DragUpdateDetails d) =>
                      _scroll.scrollBy(Offset(0, -d.delta.dy))
                  : null,
              onVerticalDragStart: !editable
                  ? (DragStartDetails d) => _stopFling()
                  : null,
              onVerticalDragEnd: !editable
                  ? (DragEndDetails d) =>
                      _startFling(d.primaryVelocity ?? 0)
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
                padding: c.options.padding,
              ),
            ),
          ),
        );
      }),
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
    required this.padding,
  });

  final MonacoEditorController controller;
  final ScrollBridge scroll;
  final double charWidth;
  final double lineHeight;
  final double gutterWidth;
  final double padding;

  @override
  RenderMonacoEditor createRenderObject(BuildContext context) {
    return RenderMonacoEditor(
      controller: controller,
      scroll: scroll,
      charWidth: charWidth,
      lineHeight: lineHeight,
      gutterWidth: gutterWidth,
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
