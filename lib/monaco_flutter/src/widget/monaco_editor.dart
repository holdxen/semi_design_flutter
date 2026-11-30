import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../controller/monaco_editor_controller.dart';
import '../host/i_monaco_host.dart';
import '../host/viewport_coordinates.dart';
import '../render/monaco_editor_render_object.dart';
import '../services/scroll_bridge.dart';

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
  });

  final MonacoEditorController controller;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<MonacoEditor> createState() => _MonacoEditorState();
}

class _MonacoEditorState extends State<MonacoEditor> {
  final ScrollBridge _scroll = ScrollBridge();
  final GlobalKey _editorKey = GlobalKey();
  FocusNode? _ownedFocus;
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
  }

  @override
  void didUpdateWidget(covariant MonacoEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.attachHost(null);
      _controller.attachHost(_host);
      _charWidth = _measureCharWidth();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _charWidth = _measureCharWidth();
  }

  @override
  void dispose() {
    _controller.attachHost(null);
    _scroll.dispose();
    _ownedFocus?.dispose();
    super.dispose();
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
    if (!_controller.options.showLineNumbers) return 0;
    final int digits = _controller.lineCount.toString().length;
    return math.max(24, digits * charWidth + 12);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      _scroll.scrollBy(Offset(event.scrollDelta.dx, event.scrollDelta.dy));
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    final MonacoPosition active = _controller.selection.active;
    final int page = math.max(
      1,
      (_viewportSize.height / _lineHeight).floor() - 1,
    );

    if (key == LogicalKeyboardKey.arrowDown) {
      return _moveTo(active.lineNumber + 1, active.column);
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      return _moveTo(active.lineNumber - 1, active.column);
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      return _moveTo(active.lineNumber, active.column - 1);
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      return _moveTo(active.lineNumber, active.column + 1);
    }
    if (key == LogicalKeyboardKey.pageDown) {
      return _moveTo(active.lineNumber + page, active.column);
    }
    if (key == LogicalKeyboardKey.pageUp) {
      return _moveTo(active.lineNumber - page, active.column);
    }
    if (key == LogicalKeyboardKey.home) {
      return _moveTo(active.lineNumber, 1);
    }
    if (key == LogicalKeyboardKey.end) {
      return _moveTo(
          active.lineNumber, _controller.lineLength(active.lineNumber) + 1);
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _moveTo(int line, int column) {
    _controller.setCursor(MonacoPosition(line, column));
    _revealActive();
    return KeyEventResult.handled;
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

  @override
  Widget build(BuildContext context) {
    final MonacoEditorController c = _controller;
    final double textScale =
        MediaQuery.maybeOf(context)?.textScaler.scale(1) ?? 1;
    final double charWidth = _charWidth * textScale;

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
              onVerticalDragUpdate: (DragUpdateDetails d) =>
                  _scroll.scrollBy(Offset(0, -d.delta.dy)),
              onHorizontalDragUpdate: (DragUpdateDetails d) =>
                  _scroll.scrollBy(Offset(-d.delta.dx, 0)),
              child: _RawMonacoEditor(
                key: _editorKey,
                controller: c,
                scroll: _scroll,
                charWidth: charWidth,
                lineHeight: _lineHeight,
                gutterWidth: _gutterWidthFor(charWidth),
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
