// The diff overview ruler: a slim map of insertions/deletions plus the viewport
// slider. Monaco's `DiffEditorOverviewRuler` draws removed markers on the left
// half and inserted markers on the right half; a modified row has both.

import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart'
    show HardwareKeyboard, LogicalKeyboardKey;
import 'package:flutter/widgets.dart';

import 'diff_view_model.dart';
import '../../editor_view/editor_line_metrics.dart';
import '../../editor_view/editor_scroll_state.dart';
import 'diff_theme.dart';

class DiffOverviewRuler extends StatefulWidget {
  const DiffOverviewRuler({
    super.key,
    required this.rows,
    required this.metrics,
    required this.scroll,
    required this.theme,
    required this.background,
    required this.foreground,
  });

  /// 1:1: `OverviewRulerFeature.ONE_OVERVIEW_WIDTH` (`15`) in
  /// `features/overviewRulerFeature.ts`: the width of **one** of the two
  /// overview rulers (the original pane's and the modified pane's).
  static const double oneOverviewWidth = 15;

  /// 1:1: `OverviewRulerFeature.ENTIRE_DIFF_OVERVIEW_WIDTH`
  /// (`ONE_OVERVIEW_WIDTH * 2` = `30`): the width the diff editor reserves for
  /// the two overview rulers, and the value added to the modified editor's
  /// `revealHorizontalRightPadding` (`diffEditorEditors.ts:174`, see below).
  ///
  /// The ruler paints the removed markers on the left half (the original
  /// pane's ruler, upstream at `right = freeSpace + ONE_OVERVIEW_WIDTH`) and the
  /// inserted markers on the right half (upstream at `right = 0`); with
  /// `freeSpace = ENTIRE_DIFF_OVERVIEW_WIDTH - 2 * ONE_OVERVIEW_WIDTH = 0` the
  /// two halves are exactly [oneOverviewWidth] wide.
  ///
  /// Consumers of this width in the port:
  ///   * `diffEditorEditors.ts:174` `_adjustOptionsForRightHandSide` sets the
  ///     modified inner editor's `revealHorizontalRightPadding` to
  ///     `EditorOptions.revealHorizontalRightPadding.defaultValue` (15) +
  ///     `ENTIRE_DIFF_OVERVIEW_WIDTH` (30) = 45; the port now implements the
  ///     option (`MonacoEditorOptions.revealHorizontalRightPadding`) and
  ///     `SemiDiffEditor` applies 45 to its modified / unified panes (the
  ///     original pane keeps the editor option);
  ///   * `diffEditorEditors.ts:128-137` reports
  ///     `original.getContentWidth() + modified.getContentWidth() +
  ///     ENTIRE_DIFF_OVERVIEW_WIDTH` from `onDidContentSizeChange`. The port's
  ///     `MonacoDiffEditor.onDidContentSizeChange` is a payload-less
  ///     `Listenable` over the pane handles (documented deviation, see
  ///     `standalone/monaco.dart`), and the side-by-side panes share one
  ///     `EditorScrollState` (only the modified pane writes it), so there is no
  ///     per-pane `contentWidth` to sum here — the constant stays a pure
  ///     layout constant (the ruler width and the modified pane's
  ///     `revealHorizontalRightPadding`).
  static const double entireDiffOverviewWidth = oneOverviewWidth * 2;

  final List<DiffRow> rows;
  final EditorLineMetrics metrics;
  final EditorScrollState scroll;
  final SemiDiffTheme theme;
  final Color background;
  final Color foreground;

  @override
  State<DiffOverviewRuler> createState() => _DiffOverviewRulerState();
}

class _DiffOverviewRulerState extends State<DiffOverviewRuler> {
  ({int pointer, Offset origin, double scrollTop, double ratio})? _drag;

  @override
  void didUpdateWidget(DiffOverviewRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll) _drag = null;
  }

  void _startDrag(PointerDownEvent event, Size size) {
    if (_drag != null || event.buttons != kPrimaryButton) return;
    final EditorScrollState scroll = widget.scroll;
    final Rect thumb = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: scroll.contentHeight,
      viewportHeight: scroll.viewportHeight,
      scrollTop: scroll.scrollTop,
    );
    final double travel = size.height - thumb.height;
    if (thumb.isEmpty || travel <= 0) return;
    final double ratio = scroll.maxScrollTop / travel;
    final double y = event.localPosition.dy;
    // Like a delegated scrollbar press: a track click centers the thumb,
    // then the same press continues as a drag. A thumb press doesn't jump.
    final bool onThumb = y >= thumb.top && y <= thumb.bottom;
    if (!onThumb) scroll.setScrollPosition(top: (y - thumb.height / 2) * ratio);
    _drag = (
      pointer: event.pointer,
      origin: event.localPosition,
      scrollTop: scroll.scrollTop,
      ratio: ratio,
    );
  }

  void _moveDrag(PointerMoveEvent event) {
    final drag = _drag;
    if (drag == null || drag.pointer != event.pointer) return;
    if (event.buttons != kPrimaryButton) {
      _endDrag(event);
      return;
    }
    final Offset delta = event.localPosition - drag.origin;
    final bool reset =
        defaultTargetPlatform == TargetPlatform.windows && delta.dx.abs() > 140;
    widget.scroll.setScrollPosition(
      top: reset ? drag.scrollTop : drag.scrollTop + delta.dy * drag.ratio,
    );
  }

  void _endDrag(PointerEvent event) {
    if (_drag?.pointer == event.pointer) _drag = null;
  }

  @override
  Widget build(BuildContext context) {
    final EditorScrollState scroll = widget.scroll;
    return ListenableBuilder(
      listenable: scroll,
      builder: (BuildContext context, Widget? child) {
        // `LayoutBuilder` defers the painter until the panes have laid out and
        // applied the current content/viewport metrics; building it directly
        // would read the previous frame's values.
        return LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return MouseRegion(
              cursor: SystemMouseCursors.basic,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) =>
                    _startDrag(event, constraints.biggest),
                onPointerMove: _moveDrag,
                onPointerUp: _endDrag,
                onPointerCancel: _endDrag,
                onPointerSignal: (event) {
                  final keys = HardwareKeyboard.instance.logicalKeysPressed;
                  registerWheelScroll(
                    event,
                    scroll,
                    shiftPressed:
                        keys.contains(LogicalKeyboardKey.shiftLeft) ||
                        keys.contains(LogicalKeyboardKey.shiftRight),
                  );
                },
                child: CustomPaint(
                  key: const ValueKey<String>('diff-overview-ruler'),
                  size: constraints.biggest,
                  painter: DiffOverviewPainter(
                    rows: widget.rows,
                    metrics: widget.metrics,
                    scrollTop: scroll.scrollTop,
                    contentHeight: scroll.contentHeight,
                    viewportHeight: scroll.viewportHeight,
                    theme: widget.theme,
                    background: widget.background,
                    foreground: widget.foreground,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class DiffOverviewPainter extends CustomPainter {
  DiffOverviewPainter({
    required this.rows,
    required this.metrics,
    required this.scrollTop,
    required this.contentHeight,
    required this.viewportHeight,
    required this.theme,
    required this.background,
    required this.foreground,
  });

  final List<DiffRow> rows;
  final EditorLineMetrics metrics;
  final double scrollTop;

  /// Total content height **as the scroll model sees it** (it includes the
  /// `scrollBeyondLastLine` padding). Using `rows * lineHeight` here made the
  /// slider taller than the track at the bottom of the document.
  final double contentHeight;

  /// Visible height of the editor.
  final double viewportHeight;

  final SemiDiffTheme theme;
  final Color background;
  final Color foreground;

  /// The slider rectangle for the current scroll position.
  ///
  /// Exposed for tests: at the maximum scroll offset its bottom edge must equal
  /// the ruler's bottom (`size.height`), never exceed it.
  static Rect sliderRect({
    required Size size,
    required double contentHeight,
    required double viewportHeight,
    required double scrollTop,
  }) {
    final double maxScrollTop = contentHeight - viewportHeight;
    if (viewportHeight <= 0 || maxScrollTop <= 0 || size.height <= 0) {
      return Rect.zero;
    }

    final double scale = size.height / contentHeight;
    // A very long diff yields a sub-pixel proportional height. Clamp the
    // height to the minimum first, then derive the largest allowed top from
    // that height. Doing it the other way round (top first, then height)
    // pushed `top + height` past `size.height` at the bottom of the document.
    final double minHeight = math.min(8.0, size.height);
    final double height = (viewportHeight * scale)
        .clamp(minHeight, size.height)
        .toDouble();
    final double maxTop = size.height - height;
    final double top = (scrollTop / maxScrollTop).clamp(0.0, 1.0) * maxTop;
    return Rect.fromLTWH(0, top, size.width, height);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint();
    paint.color = background;
    canvas.drawRect(Offset.zero & size, paint);

    if (rows.isEmpty || size.height <= 0) return;

    final double rowsContentHeight = rows.length * metrics.lineHeight;
    final double scale = size.height / rowsContentHeight;
    final double markerHeight = (metrics.lineHeight * scale).clamp(
      1.0,
      size.height,
    );

    final double half = size.width / 2;
    for (int i = 0; i < rows.length; i++) {
      final DiffRowKind kind = rows[i].kind;
      if (kind == DiffRowKind.collapsed || kind == DiffRowKind.unchanged) {
        continue;
      }
      final double top = i * metrics.lineHeight * scale;
      if (kind == DiffRowKind.inserted || kind == DiffRowKind.modified) {
        paint.color = theme.overviewInserted;
        canvas.drawRect(
          Rect.fromLTWH(half, top, size.width - half, markerHeight),
          paint,
        );
      }
      if (kind == DiffRowKind.deleted || kind == DiffRowKind.modified) {
        paint.color = theme.overviewRemoved;
        canvas.drawRect(Rect.fromLTWH(0, top, half, markerHeight), paint);
      }
    }

    // Viewport slider. Only meaningful when the content overflows.
    final Rect slider = DiffOverviewPainter.sliderRect(
      size: size,
      contentHeight: contentHeight,
      viewportHeight: viewportHeight,
      scrollTop: scrollTop,
    );
    if (!slider.isEmpty) {
      paint.color = foreground.withValues(alpha: 0.12);
      canvas.drawRect(slider, paint);
      paint
        ..color = foreground.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRect(
        Rect.fromLTWH(
          0.5,
          slider.top + 0.5,
          size.width - 1,
          math.max(0.0, slider.height - 1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(DiffOverviewPainter oldDelegate) =>
      oldDelegate.scrollTop != scrollTop ||
      oldDelegate.contentHeight != contentHeight ||
      oldDelegate.viewportHeight != viewportHeight ||
      !identical(oldDelegate.rows, rows) ||
      oldDelegate.theme != theme ||
      oldDelegate.background != background ||
      oldDelegate.foreground != foreground;
}
