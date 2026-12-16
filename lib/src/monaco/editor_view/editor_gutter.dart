// The line-number gutter shared by the read-only viewer and the editor.
//
// Extracted from semi_code_view.dart so both widgets draw the same gutter
// against the same scroll state and metrics. The widget key
// `editor-line-number-gutter` is kept for existing diagnostics and tests.

import 'package:flutter/gestures.dart' show PointerSignalEvent, kPrimaryButton;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import '../textbuffer/document.dart';
import 'editor_line_metrics.dart';
import 'editor_scroll_state.dart';
import 'layers/background_layer.dart';
import 'view_model.dart';

/// The line-number gutter.
///
/// Kept as its own widget because it scrolls with the content but is not part of
/// it: it repaints when the scroll offset changes and nothing else.
class EditorLineNumberGutter extends StatelessWidget {
  const EditorLineNumberGutter({
    super.key,
    required this.document,
    required this.metrics,
    required this.scroll,
    required this.width,
    required this.padding,
    required this.colors,
    required this.textStyle,
    this.viewModel,
    this.lineNumberColor,
    this.activeLineNumber,
    this.activeLineNumberColor,
    this.showLineHighlight = false,
    this.onLineTap,
    this.wheelSensitivity = 1,
    this.fastScrollSensitivity = 5,
    this.scrollPredominantAxis = true,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final double width;
  final double padding;
  final EditorLayerColors colors;
  final TextStyle textStyle;
  final ViewModel? viewModel;
  final Color? lineNumberColor;
  final int? activeLineNumber;
  final Color? activeLineNumberColor;

  /// `renderLineHighlight: gutter | all` — paint the active line's margin
  /// background and border behind the line number.
  final bool showLineHighlight;
  final void Function(int lineNumber, {bool extend})? onLineTap;
  final double wheelSensitivity;
  final double fastScrollSensitivity;
  final bool scrollPredominantAxis;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ColoredBox(
        color: colors.background,
        // The gutter accepts the wheel too. It sits to the left of the text and is a natural
        // place to scroll from, but it is a separate widget from `MonacoEditorView`, so
        // without this a wheel over the line numbers did nothing at all. Registration goes
        // through the resolver so the wheel scrolls the editor rather than the page it is
        // embedded in.
        child: Listener(
          onPointerSignal: (PointerSignalEvent event) {
            final Set<LogicalKeyboardKey> pressed =
                HardwareKeyboard.instance.logicalKeysPressed;
            final bool shift =
                pressed.contains(LogicalKeyboardKey.shiftLeft) ||
                pressed.contains(LogicalKeyboardKey.shiftRight);
            final bool alt =
                pressed.contains(LogicalKeyboardKey.altLeft) ||
                pressed.contains(LogicalKeyboardKey.altRight);
            registerWheelScroll(
              event,
              scroll,
              shiftPressed: shift,
              altPressed: alt,
              sensitivity: wheelSensitivity,
              fastSensitivity: fastScrollSensitivity,
              predominantAxis: scrollPredominantAxis,
            );
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (PointerDownEvent event) {
              if ((event.buttons & kPrimaryButton) != 0) {
                _reportLineTap(event.localPosition, false);
              }
            },
            onPointerMove: (PointerMoveEvent event) {
              if ((event.buttons & kPrimaryButton) != 0) {
                _reportLineTap(event.localPosition, true);
              }
            },
            child: ListenableBuilder(
              // 行号区是 `MonacoEditorView` 的兄弟节点，滚动的 `setState` 只重建 view 自身，
              // 不会带着 gutter 一起重建 —— 所以这里必须自己监听 `scroll`，否则行号会一直
              // 停在首屏（滚动时文字走了，行号却不动）。
              listenable: scroll,
              builder: (BuildContext context, Widget? child) {
                final Color numberColor =
                    lineNumberColor ??
                    colors.foreground.withValues(alpha: 0.55);
                return CustomPaint(
                  key: const ValueKey<String>('editor-line-number-gutter'),
                  painter: EditorGutterPainter(
                    document: document,
                    metrics: metrics,
                    scrollTop: scroll.scrollTop,
                    padding: padding,
                    color: numberColor,
                    textStyle: textStyle.copyWith(color: numberColor),
                    viewModel: viewModel,
                    activeLineNumber: activeLineNumber,
                    activeColor: activeLineNumberColor ?? numberColor,
                    showLineHighlight: showLineHighlight,
                    highlightColor: colors.currentLine,
                    highlightBorder: colors.currentLineBorder,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _reportLineTap(Offset localPosition, bool extend) {
    final void Function(int lineNumber, {bool extend})? callback = onLineTap;
    if (callback == null) return;
    final int totalRows = viewModel?.viewLineCount ?? document.getLineCount();
    if (totalRows <= 0) return;
    final int row = metrics
        .rowAtContentY(scroll.scrollTop + localPosition.dy)
        .clamp(1, totalRows);
    final int line = viewModel == null
        ? row
        : viewModel!.getLine(row).modelLineNumber;
    final Set<LogicalKeyboardKey> pressed =
        HardwareKeyboard.instance.logicalKeysPressed;
    final bool shift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    callback(line, extend: extend || shift);
  }
}

class EditorGutterPainter extends CustomPainter {
  EditorGutterPainter({
    required this.document,
    required this.metrics,
    required this.scrollTop,
    required this.padding,
    required this.color,
    required this.textStyle,
    this.viewModel,
    this.activeLineNumber,
    required this.activeColor,
    this.showLineHighlight = false,
    required this.highlightColor,
    this.highlightBorder,
  });

  final Document document;
  final EditorLineMetrics metrics;
  final double scrollTop;
  final double padding;
  final Color color;
  final TextStyle textStyle;
  final ViewModel? viewModel;
  final int? activeLineNumber;
  final Color activeColor;
  final bool showLineHighlight;
  final Color highlightColor;
  final Color? highlightBorder;

  @override
  void paint(Canvas canvas, Size size) {
    final ViewModel? vm = viewModel;
    final ({int startLineNumber, int endLineNumber}) range = metrics
        .visibleRowRange(
          scrollTop: scrollTop,
          viewportHeight: size.height,
          totalLines: vm?.viewLineCount ?? document.getLineCount(),
        );

    for (int row = range.startLineNumber; row <= range.endLineNumber; row++) {
      int line = row;
      final double rowTop = metrics.rowTop(row) - scrollTop;
      if (vm != null) {
        final int modelLine = vm.getLine(row).modelLineNumber;
        if (showLineHighlight &&
            activeLineNumber != null &&
            modelLine == activeLineNumber) {
          _paintHighlight(canvas, size, rowTop);
        }
        // Wrapped continuation rows do not repeat the line number.
        if (row > 1 && vm.getLine(row - 1).modelLineNumber == modelLine) {
          continue;
        }
        line = modelLine;
      } else if (showLineHighlight && activeLineNumber == line) {
        _paintHighlight(canvas, size, rowTop);
      }
      final String label = '$line';
      final bool active = activeLineNumber != null && line == activeLineNumber;
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: label,
          style: active ? textStyle.copyWith(color: activeColor) : textStyle,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

      final double top = rowTop + (metrics.lineHeight - painter.height) / 2;
      // Right-align: Monaco's line numbers sit against the content edge.
      painter.paint(canvas, Offset(size.width - padding - painter.width, top));
      painter.dispose();
    }
  }

  void _paintHighlight(Canvas canvas, Size size, double top) {
    final Rect rect = Rect.fromLTWH(0, top, size.width, metrics.lineHeight);
    if (highlightColor.a > 0) {
      canvas.drawRect(rect, Paint()..color = highlightColor);
    }
    final Color? border = highlightBorder;
    if (border != null) {
      canvas.drawRect(
        rect.deflate(1),
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(EditorGutterPainter old) =>
      old.scrollTop != scrollTop ||
      old.document.getVersionId() != document.getVersionId() ||
      old.metrics.lineHeight != metrics.lineHeight ||
      old.color != color ||
      old.activeLineNumber != activeLineNumber ||
      old.activeColor != activeColor ||
      old.showLineHighlight != showLineHighlight ||
      old.highlightColor != highlightColor ||
      old.highlightBorder != highlightBorder ||
      !identical(old.viewModel, viewModel);
}
