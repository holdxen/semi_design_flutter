// Overlay scrollbars for the code editor.
//
// The editor owns its scroll model (`EditorScrollState`) and there is no Flutter
// `Scrollable` in the tree, so `RawScrollbar` / `SemiScrollBar` have nothing to attach to.
// This is a small custom scrollbar that renders a Semi-style, track-less thumb (painter
// based) and drives `EditorScrollState` directly.
//
// Colors are passed in from the editor palette rather than resolved from the global Semi
// theme, so the thumb adapts to the code view's light/dark theme instead of the page theme.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// A marker on the scrollbar track (the lightweight overview-ruler markers).
class EditorRulerMarker {
  const EditorRulerMarker({required this.fraction, required this.color});

  /// Position along the scrollable content, `0..1`.
  final double fraction;
  final Color color;
}

/// A thin, draggable overlay scrollbar bound to an externally owned offset.
///
/// It is a pure view of the offset: [onScrollTo] reports an absolute offset in the same
/// pixel space the editor's `EditorScrollState` uses.
class EditorScrollbar extends StatefulWidget {
  const EditorScrollbar({
    super.key,
    required this.axis,
    required this.scrollOffset,
    required this.maxScrollOffset,
    required this.thumbFraction,
    required this.visible,
    required this.thumbColor,
    required this.thumbHoverColor,
    this.thumbActiveColor,
    required this.onScrollTo,
    this.thickness = 14,
    this.radius = const Radius.circular(5),
    this.minThumbLength = 20,
    this.fadeDuration = const Duration(milliseconds: 150),
    this.onInteractionChanged,
    this.onContextMenu,
    this.markers = const <EditorRulerMarker>[],
  }) : assert(maxScrollOffset >= 0);

  /// Which axis this scrollbar controls.
  final Axis axis;

  /// Current scroll offset, in content pixels.
  final double scrollOffset;

  /// Maximum scroll offset. The bar is not drawn when this is zero.
  final double maxScrollOffset;

  /// Visible fraction of the content, `0..1`; determines the thumb length.
  final double thumbFraction;

  /// Whether the thumb should be revealed.
  final bool visible;

  /// Thumb color at rest.
  final Color thumbColor;

  /// Thumb color while the thumb itself is hovered or dragged.
  final Color thumbHoverColor;

  /// Thumb color while dragging; falls back to [thumbHoverColor].
  final Color? thumbActiveColor;

  /// Called with the absolute offset the editor should scroll to.
  final ValueChanged<double> onScrollTo;

  /// Cross-axis thickness of the bar, in logical pixels.
  final double thickness;

  /// Corner radius of the thumb.
  final Radius radius;

  /// Smallest thumb length, in logical pixels.
  final double minThumbLength;

  /// Fade-in / fade-out duration when [visible] flips.
  final Duration fadeDuration;

  /// Notifies when a drag starts/ends, so an owner can suppress other gestures.
  final ValueChanged<bool>? onInteractionChanged;

  /// Called on a secondary (right) mouse button press anywhere on the bar,
  /// with the pointer position in the bar's local coordinates.
  ///
  /// Upstream the scrollbar is not a mouse *target* of its own: pointer events
  /// reach `MouseHandler` and `ContextMenuController._onContextMenu` classifies
  /// them as `MouseTargetType.SCROLLBAR` (`mouseTarget.ts` `_hitTestScrollbar` /
  /// `_hitTestMinimap`). This bar owns its hit test (it sits above the content
  /// in a `Stack`), so a secondary press that would otherwise be absorbed
  /// forwards the editor's `SCROLLBAR` branch instead.
  final ValueChanged<Offset>? onContextMenu;

  /// Optional markers drawn along the vertical track (overview ruler marks).
  final List<EditorRulerMarker> markers;

  @override
  State<EditorScrollbar> createState() => _EditorScrollbarState();
}

class _EditorScrollbarState extends State<EditorScrollbar> {
  bool _thumbHovered = false;
  bool _dragging = false;

  /// Distance between the pointer and the thumb's leading edge during a drag.
  double _dragAnchor = 0;

  bool get _horizontal => widget.axis == Axis.horizontal;

  double _axisPosition(Offset position) =>
      _horizontal ? position.dx : position.dy;

  double _thumbStart(Rect rect) => _horizontal ? rect.left : rect.top;

  void _setThumbHovered(bool value) {
    if (value == _thumbHovered) return;
    setState(() => _thumbHovered = value);
  }

  void _jumpTo(double thumbStart, double travel) {
    if (travel <= 0) return;
    final double progress = (thumbStart / travel).clamp(0.0, 1.0);
    widget.onScrollTo(progress * widget.maxScrollOffset);
  }

  void _handleDown(
    PointerDownEvent event, {
    required Rect thumbRect,
    required double thumbLength,
    required double travel,
  }) {
    if ((event.buttons & kPrimaryButton) == 0) return;
    final double position = _axisPosition(event.localPosition);
    final double thumbStart = _thumbStart(thumbRect);
    final bool onThumb =
        position >= thumbStart && position <= thumbStart + thumbLength;
    if (onThumb) {
      _dragAnchor = position - thumbStart;
    } else {
      // Track click: centre the thumb under the pointer immediately, then let the
      // subsequent move continue from there (matches native scrollbars).
      _dragAnchor = thumbLength / 2;
      _jumpTo(position - _dragAnchor, travel);
    }
    setState(() => _dragging = true);
    widget.onInteractionChanged?.call(true);
  }

  /// Primary presses start a drag; a secondary press is the scrollbar's
  /// context-menu event (`MouseTargetType.SCROLLBAR` upstream) and never moves
  /// the thumb. Presses of other buttons stay ignored, as before.
  void _handlePointerDown(
    PointerDownEvent event, {
    required Rect thumbRect,
    required double thumbLength,
    required double travel,
  }) {
    if ((event.buttons & kSecondaryButton) != 0) {
      widget.onContextMenu?.call(event.localPosition);
      return;
    }
    _handleDown(
      event,
      thumbRect: thumbRect,
      thumbLength: thumbLength,
      travel: travel,
    );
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
    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedOpacity(
        opacity: widget.visible ? 1 : 0,
        duration: widget.fadeDuration,
        curve: Curves.easeOut,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double trackExtent = _horizontal
                ? constraints.maxWidth
                : constraints.maxHeight;
            final double crossExtent = _horizontal
                ? constraints.maxHeight
                : constraints.maxWidth;
            final double fraction = widget.thumbFraction.clamp(0.0, 1.0);
            if (trackExtent <= 0 ||
                widget.maxScrollOffset <= 0 ||
                fraction >= 1) {
              return _horizontal
                  ? SizedBox(height: widget.thickness)
                  : SizedBox(width: widget.thickness);
            }

            // Clamp the thumb between the theme's minimum and the track. A non-positive
            // travel would make the offset mapping divide by zero.
            final double thumbLength = math
                .max(widget.minThumbLength, trackExtent * fraction)
                .clamp(0.0, trackExtent)
                .toDouble();
            final double travel = trackExtent - thumbLength;
            final double progress =
                (widget.scrollOffset / widget.maxScrollOffset).clamp(0.0, 1.0);
            final double start = travel * progress;
            final double crossStart = (crossExtent - widget.thickness) / 2;
            final Rect thumbRect = _horizontal
                ? Rect.fromLTWH(
                    start,
                    crossStart,
                    thumbLength,
                    widget.thickness,
                  )
                : Rect.fromLTWH(
                    crossStart,
                    start,
                    widget.thickness,
                    thumbLength,
                  );

            final List<Rect> markerBars = _horizontal
                ? const <Rect>[]
                : <Rect>[
                    for (final EditorRulerMarker marker in widget.markers)
                      Rect.fromLTWH(
                        crossStart,
                        (marker.fraction.clamp(0.0, 1.0) * trackExtent) - 1,
                        widget.thickness,
                        2,
                      ),
                  ];

            return MouseRegion(
              cursor: _dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.click,
              onHover: (PointerHoverEvent event) =>
                  _setThumbHovered(thumbRect.contains(event.localPosition)),
              onExit: (_) => _setThumbHovered(false),
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (PointerDownEvent event) => _handlePointerDown(
                  event,
                  thumbRect: thumbRect,
                  thumbLength: thumbLength,
                  travel: travel,
                ),
                onPointerMove: (PointerMoveEvent event) =>
                    _handleMove(event, travel),
                onPointerUp: (_) => _handleUp(),
                onPointerCancel: (_) => _handleUp(),
                child: CustomPaint(
                  size: Size(constraints.maxWidth, constraints.maxHeight),
                  painter: _EditorScrollbarThumbPainter(
                    thumbRect: thumbRect,
                    color: _dragging
                        ? (widget.thumbActiveColor ?? widget.thumbHoverColor)
                        : (_thumbHovered
                              ? widget.thumbHoverColor
                              : widget.thumbColor),
                    radius: widget.radius,
                    markerBars: markerBars,
                    markerColors: <Color>[
                      for (final EditorRulerMarker marker in widget.markers)
                        marker.color,
                    ],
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

class _EditorScrollbarThumbPainter extends CustomPainter {
  const _EditorScrollbarThumbPainter({
    required this.thumbRect,
    required this.color,
    required this.radius,
    required this.markerBars,
    required this.markerColors,
  });

  final Rect thumbRect;
  final Color color;
  final Radius radius;
  final List<Rect> markerBars;
  final List<Color> markerColors;

  @override
  void paint(Canvas canvas, Size size) {
    if (thumbRect.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(thumbRect, radius),
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
    for (int i = 0; i < markerBars.length && i < markerColors.length; i++) {
      canvas.drawRect(markerBars[i], Paint()..color = markerColors[i]);
    }
  }

  @override
  bool shouldRepaint(_EditorScrollbarThumbPainter oldDelegate) =>
      oldDelegate.thumbRect != thumbRect ||
      oldDelegate.color != color ||
      oldDelegate.radius != radius ||
      oldDelegate.markerBars.length != markerBars.length ||
      !_sameMarkers(oldDelegate.markerBars, markerBars);
}

bool _sameMarkers(List<Rect> a, List<Rect> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
