import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../controller/monaco_editor_controller.dart';
import '../host/i_monaco_host.dart';
import '../host/viewport_coordinates.dart';
import '../input/text_input_bridge.dart';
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

class _MonacoEditorState extends State<MonacoEditor> {
  final ScrollBridge _scroll = ScrollBridge();
  final GlobalKey _editorKey = GlobalKey();
  FocusNode? _ownedFocus;
  FocusNode? _boundFocus;
  MonacoTextInputBridge? _input;
  MonacoPosition? _dragAnchor;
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
    } else {
      _input?.close();
    }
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
    final bool shift = HardwareKeyboard.instance.isShiftPressed;
    final bool mod = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final MonacoPosition active = _controller.selection.active;
    final int page = math.max(
      1,
      (_viewportSize.height / _lineHeight).floor() - 1,
    );

    if (mod) {
      if (key == LogicalKeyboardKey.keyZ) {
        shift ? _controller.redo() : _controller.undo();
        _revealActive();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _controller.redo();
        _revealActive();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyA) {
        _controller.selectAll();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyC) {
        _copySelection();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyX) {
        _cutSelection();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyV) {
        _paste();
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.arrowDown) return _nav(1, 0, shift);
    if (key == LogicalKeyboardKey.arrowUp) return _nav(-1, 0, shift);
    if (key == LogicalKeyboardKey.arrowLeft) return _nav(0, -1, shift);
    if (key == LogicalKeyboardKey.arrowRight) return _nav(0, 1, shift);
    if (key == LogicalKeyboardKey.pageDown) return _nav(page, 0, shift);
    if (key == LogicalKeyboardKey.pageUp) return _nav(-page, 0, shift);
    if (key == LogicalKeyboardKey.home) {
      return _navTo(active.lineNumber, 1, shift);
    }
    if (key == LogicalKeyboardKey.end) {
      return _navTo(
          active.lineNumber, _controller.lineLength(active.lineNumber) + 1, shift);
    }
    // Printable characters and Backspace/Enter are handled by the platform
    // text-input pipeline (see MonacoTextInputBridge).
    return KeyEventResult.ignored;
  }

  KeyEventResult _nav(int dLine, int dColumn, bool extend) {
    _controller.moveCursor(dLine, dColumn, extend: extend);
    _revealActive();
    return KeyEventResult.handled;
  }

  KeyEventResult _navTo(int line, int column, bool extend) {
    final MonacoPosition target = MonacoPosition(line, column);
    _controller.setSelection(extend
        ? MonacoSelection(_controller.selection.anchor, target)
        : MonacoSelection.caret(target));
    _revealActive();
    return KeyEventResult.handled;
  }

  Future<void> _copySelection() async {
    final String text = _controller.selectedText;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> _cutSelection() async {
    final ({int start, int end}) r = _controller.selectionOffsets;
    if (r.start == r.end) return;
    await _copySelection();
    _controller.deleteBackward();
    _revealActive();
  }

  Future<void> _paste() async {
    final ClipboardData? data = await Clipboard.getData('text/plain');
    final String? text = data?.text;
    if (text != null && text.isNotEmpty) {
      _controller.insertText(text);
      _revealActive();
    }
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

  bool get _editable => !_controller.readOnly;

  void _selectAt(Offset localPosition, {MonacoPosition? anchor}) {
    final RenderMonacoEditor? ro = _renderBox;
    if (ro == null) return;
    final MonacoPosition pos = ro.getPositionForOffset(localPosition);
    if (anchor != null) {
      _controller.setSelection(MonacoSelection(anchor, pos));
    } else {
      _controller.setCursor(pos);
    }
    _revealActive();
  }

  /// Returns the word (identifier-ish run) around [pos], or null if none.
  ({MonacoPosition start, MonacoPosition end})? _wordRangeAt(MonacoPosition pos) {
    final String line = _controller.lineAt(pos.lineNumber);
    bool isWord(int c) =>
        (c >= 0x30 && c <= 0x39) ||
        (c >= 0x41 && c <= 0x5A) ||
        (c >= 0x61 && c <= 0x7A) ||
        c == 0x5F;

    int i = (pos.column - 1).clamp(0, line.length);
    if (i > 0 && (i == line.length || !isWord(line.codeUnitAt(i)))) i--;
    if (line.isEmpty || !isWord(line.codeUnitAt(i))) return null;

    int start = i;
    while (start > 0 && isWord(line.codeUnitAt(start - 1))) {
      start--;
    }
    int end = i;
    while (end < line.length && isWord(line.codeUnitAt(end))) {
      end++;
    }
    return (
      start: MonacoPosition(pos.lineNumber, start + 1),
      end: MonacoPosition(pos.lineNumber, end + 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MonacoEditorController c = _controller;
    _scheduleImeCaretUpdate();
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
              onTapUp: _editable
                  ? (TapUpDetails d) => _selectAt(d.localPosition)
                  : null,
              onDoubleTapDown: _editable
                  ? (TapDownDetails d) {
                      final RenderMonacoEditor? ro = _renderBox;
                      if (ro == null) return;
                      final MonacoPosition pos =
                          ro.getPositionForOffset(d.localPosition);
                      final ({MonacoPosition start, MonacoPosition end})? word =
                          _wordRangeAt(pos);
                      if (word != null) {
                        _controller
                            .setSelection(MonacoSelection(word.start, word.end));
                      } else {
                        _selectAt(d.localPosition);
                      }
                    }
                  : null,
              onPanStart: _editable
                  ? (DragStartDetails d) {
                      final RenderMonacoEditor? ro = _renderBox;
                      if (ro == null) return;
                      _dragAnchor = ro.getPositionForOffset(d.localPosition);
                      _controller.setCursor(_dragAnchor!);
                      _revealActive();
                    }
                  : null,
              onPanUpdate: _editable
                  ? (DragUpdateDetails d) =>
                      _selectAt(d.localPosition, anchor: _dragAnchor)
                  : null,
              onPanEnd: _editable ? (DragEndDetails d) => _dragAnchor = null : null,
              onVerticalDragUpdate: !_editable
                  ? (DragUpdateDetails d) =>
                      _scroll.scrollBy(Offset(0, -d.delta.dy))
                  : null,
              onHorizontalDragUpdate: !_editable
                  ? (DragUpdateDetails d) =>
                      _scroll.scrollBy(Offset(-d.delta.dx, 0))
                  : null,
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
