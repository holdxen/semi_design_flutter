import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/widgets.dart';

import '../controller/monaco_editor_controller.dart';
import '../host/i_monaco_host.dart';
import '../host/viewport_coordinates.dart';
import '../render/monaco_editor_painter.dart';

/// A Flutter editor widget driven by a [MonacoEditorController].
///
/// M0: read-only rendering with vertical scrolling and light-weight line
/// virtualization (painter skips off-screen lines). Editing/IME arrive in M2.
class MonacoEditor extends StatefulWidget {
  const MonacoEditor({super.key, required this.controller});

  final MonacoEditorController controller;

  @override
  State<MonacoEditor> createState() => _MonacoEditorState();
}

class _MonacoEditorState extends State<MonacoEditor> {
  final ScrollController _vertical = ScrollController();
  double _charWidth = 8;
  Size _viewportSize = Size.zero;
  late _WidgetMonacoHost _host;

  MonacoEditorController get _controller => widget.controller;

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
    _vertical.dispose();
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

  double get _gutterWidth {
    if (!_controller.options.showLineNumbers) return 0;
    final int digits = _controller.lineCount.toString().length;
    return math.max(24, digits * _charWidth + 12);
  }

  ViewportCoordinates get _coordinates => ViewportCoordinates(
        charWidth: _charWidth,
        lineHeight: _lineHeight,
        gutterWidth: _gutterWidth,
        padding: _controller.options.padding,
        lineCount: _controller.lineCount,
      );

  @override
  Widget build(BuildContext context) {
    final MonacoEditorController c = _controller;
    final double textScale = MediaQuery.maybeOf(context)?.textScaler.scale(1) ?? 1;

    return ColoredBox(
      color: c.theme.background,
      child: LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
        _viewportSize = Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 800,
          constraints.hasBoundedHeight ? constraints.maxHeight : 600,
        );

        return AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[c, _vertical]),
          builder: (BuildContext context, Widget? _) {
            final double contentHeight =
                c.options.padding * 2 + c.lineCount * _lineHeight;
            final double contentWidth = math.max(
              _viewportSize.width,
              c.options.padding * 2 +
                  _gutterWidth +
                  c.widestLineLength * _charWidth * textScale,
            );

            return ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _vertical,
                child: SizedBox(
                  width: contentWidth,
                  height: contentHeight,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size(contentWidth, contentHeight),
                      painter: MonacoEditorPainter(
                        controller: c,
                        scrollOffset: _vertical.hasClients
                            ? _vertical.offset
                            : 0,
                        viewportSize: _viewportSize,
                        charWidth: _charWidth * textScale,
                        gutterWidth: _gutterWidth,
                        lineHeight: _lineHeight,
                        padding: c.options.padding,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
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
  Offset positionToViewport(int lineNumber, int column) =>
      _state._coordinates.positionToViewport(lineNumber, column);

  @override
  ({int lineNumber, int column}) viewportToPosition(Offset offset) =>
      _state._coordinates.viewportToPosition(offset);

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
