// Semi-style overlay scrollbars for the canvas-based data grid.
//
// Glide lays its canvas inside a native overflow container, so the browser
// paints the scrollbars. The Flutter port drives `_scrollX`/`_scrollY` itself
// and has no `Scrollable`, which leaves nothing for `RawScrollbar`/
// `SemiScrollBar` to attach to. This widget reproduces the official
// `.semi-light-scrollbar` look from [SemiScrollBarThemeData] on top of the grid
// instead: an 8px track-less thumb with a 6px radius, `colorFill2` normally and
// `colorFill1` while the thumb is hovered, fading in on grid hover and while
// scrolling.
//
// The scrollbar is purely a view of the grid's own scroll state: [onScrollTo]
// reports an absolute offset in the same pixel space as the editor's
// `_scrollX`/`_scrollY`.
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../theme/semi_scroll_bar_theme.dart';

/// An overlay scrollbar driven by an externally owned offset.
class SemiDataGridScrollbar extends StatefulWidget {
  const SemiDataGridScrollbar({
    super.key,
    required this.axis,
    required this.scrollOffset,
    required this.maxScrollOffset,
    required this.thumbFraction,
    required this.visible,
    required this.onScrollTo,
    this.onInteractionChanged,
  }) : assert(maxScrollOffset >= 0);

  /// Which axis this scrollbar controls.
  final Axis axis;

  /// Current scroll offset, in content pixels.
  final double scrollOffset;

  /// Maximum scroll offset. The bar is not drawn at zero.
  final double maxScrollOffset;

  /// Visible fraction of the content, `0..1`; determines the thumb length.
  final double thumbFraction;

  /// Whether the thumb should be revealed.
  final bool visible;

  /// Called with the absolute offset the grid should scroll to.
  final ValueChanged<double> onScrollTo;

  /// Notifies when a drag starts/ends so the owner can suppress its own touch
  /// scrolling for the duration of the drag.
  final ValueChanged<bool>? onInteractionChanged;

  @override
  State<SemiDataGridScrollbar> createState() => _SemiDataGridScrollbarState();
}

class _SemiDataGridScrollbarState extends State<SemiDataGridScrollbar> {
  bool _thumbHovered = false;
  bool _dragging = false;

  /// Distance between the pointer and the thumb's leading edge during a drag.
  double _dragAnchor = 0;

  /// `.semi-light-scrollbar` uses `--semi-color-fill-2` (13% in light / 20%
  /// in dark) for the thumb. Over the grid's canvas that reads as nearly
  /// invisible, so lift the alpha to a floor while keeping the Semi hue.
  static const double _minThumbOpacity = 0.42;
  static const double _minThumbHoverOpacity = 0.68;

  bool get _horizontal => widget.axis == Axis.horizontal;

  Color _ensureOpacity(Color color, double minOpacity) =>
      color.a >= minOpacity ? color : color.withValues(alpha: minOpacity);

  double _axisPosition(Offset position) =>
      _horizontal ? position.dx : position.dy;

  double _thumbStart(Rect rect) => _horizontal ? rect.left : rect.top;

  void _setThumbHovered(bool value) {
    if (value == _thumbHovered) return;
    setState(() => _thumbHovered = value);
  }

  void _jumpTo(double thumbStart, double travel) {
    if (travel <= 0) return;
    final progress = (thumbStart / travel).clamp(0.0, 1.0);
    widget.onScrollTo(progress * widget.maxScrollOffset);
  }

  void _handleDown(
    PointerDownEvent event, {
    required Rect thumbRect,
    required double thumbLength,
    required double travel,
  }) {
    if ((event.buttons & kPrimaryButton) == 0) return;
    final position = _axisPosition(event.localPosition);
    final thumbStart = _thumbStart(thumbRect);
    final onThumb =
        position >= thumbStart && position <= thumbStart + thumbLength;
    if (onThumb) {
      _dragAnchor = position - thumbStart;
    } else {
      // Track click: centre the thumb under the pointer immediately, then let
      // the subsequent move continue from there (matches native scrollbars).
      _dragAnchor = thumbLength / 2;
      _jumpTo(position - _dragAnchor, travel);
    }
    setState(() => _dragging = true);
    widget.onInteractionChanged?.call(true);
  }

  void _handleMove(PointerMoveEvent event, double travel) {
    if (!_dragging) return;
    _jumpTo(_axisPosition(event.localPosition) - _dragAnchor, travel);
  }

  void _handleUp() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onInteractionChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = SemiScrollBarTheme.resolve(context);
    final thickness = theme.thickness;
    final thumbColor = _ensureOpacity(theme.thumbColor, _minThumbOpacity);
    final thumbHoverColor = _ensureOpacity(
      theme.thumbHoverColor,
      _minThumbHoverOpacity,
    );

    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedOpacity(
        opacity: widget.visible ? 1 : 0,
        duration: theme.fadeDuration,
        curve: Curves.easeOut,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final trackExtent = _horizontal
                ? constraints.maxWidth
                : constraints.maxHeight;
            final crossExtent = _horizontal
                ? constraints.maxHeight
                : constraints.maxWidth;
            final fraction = widget.thumbFraction.clamp(0.0, 1.0);
            if (trackExtent <= 0 ||
                widget.maxScrollOffset <= 0 ||
                fraction >= 1) {
              return _horizontal
                  ? SizedBox(height: thickness)
                  : SizedBox(width: thickness);
            }

            // Clamp the thumb between the theme's minimum and the track. A
            // non-positive travel would make the offset mapping divide by zero.
            final thumbLength = math
                .max(theme.minThumbLength, trackExtent * fraction)
                .clamp(0.0, trackExtent)
                .toDouble();
            final travel = trackExtent - thumbLength;
            final progress = (widget.scrollOffset / widget.maxScrollOffset)
                .clamp(0.0, 1.0);
            final start = travel * progress;
            final crossStart = (crossExtent - thickness) / 2;
            final thumbRect = _horizontal
                ? Rect.fromLTWH(start, crossStart, thumbLength, thickness)
                : Rect.fromLTWH(crossStart, start, thickness, thumbLength);

            return MouseRegion(
              cursor: _dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.click,
              onHover: (event) =>
                  _setThumbHovered(thumbRect.contains(event.localPosition)),
              onExit: (_) => _setThumbHovered(false),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) => _handleDown(
                  event,
                  thumbRect: thumbRect,
                  thumbLength: thumbLength,
                  travel: travel,
                ),
                onPointerMove: (event) => _handleMove(event, travel),
                onPointerUp: (_) => _handleUp(),
                onPointerCancel: (_) => _handleUp(),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, constraints.maxHeight),
                  painter: _SemiScrollbarThumbPainter(
                    thumbRect: thumbRect,
                    color: _thumbHovered ? thumbHoverColor : thumbColor,
                    radius: theme.radius,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SemiScrollbarThumbPainter extends CustomPainter {
  const _SemiScrollbarThumbPainter({
    required this.thumbRect,
    required this.color,
    required this.radius,
  });

  final Rect thumbRect;
  final Color color;
  final Radius radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (thumbRect.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumbRect, radius),
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_SemiScrollbarThumbPainter oldDelegate) =>
      oldDelegate.thumbRect != thumbRect ||
      oldDelegate.color != color ||
      oldDelegate.radius != radius;
}
