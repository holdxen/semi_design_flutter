// Overlay scrollbars for the code editor.
//
// The editor owns its scroll model (`EditorScrollState`) and there is no Flutter
// `Scrollable` in the tree, so `RawScrollbar` / `SemiScrollBar` have nothing to attach to.
// This is a small custom scrollbar that renders a Semi-style, track-less thumb (painter
// based) and drives `EditorScrollState` directly.
//
// Colors are passed in from the editor palette rather than resolved from the global Semi
// theme, so the thumb adapts to the code view's light/dark theme instead of the page theme.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../codicon/codicon_widget.dart';

/// 1:1: `ScrollbarVisibility` (`vs/base/common/scrollable.ts`): Auto=1,
/// Hidden=2, Visible=3.
enum ScrollbarVisibility { auto, hidden, visible }

/// 1:1: `editor.scrollbar.verticalScrollbarSize` default (`editorOptions.ts`):
/// the cross-axis thickness of a vertical scrollbar track.
const double kDefaultVerticalScrollbarSize = 14;

/// 1:1: `editor.scrollbar.horizontalScrollbarSize` default
/// (`editorOptions.ts`): the cross-axis thickness of a horizontal scrollbar
/// track.
const double kDefaultHorizontalScrollbarSize = 12;

/// Parses the `editor.scrollbar.vertical` / `.horizontal` value.
///
/// Upstream accepts the strings `'auto' | 'visible' | 'hidden'`
/// (`_scrollbarVisibilityFromString`); the captured default table stores the
/// enum's numeric form (1), which is accepted here too. Anything else falls
/// back to [fallback].
ScrollbarVisibility scrollbarVisibilityFromOption(
  Object? value, {
  ScrollbarVisibility fallback = ScrollbarVisibility.auto,
}) {
  if (value is num) {
    switch (value.toInt()) {
      case 1:
        return ScrollbarVisibility.auto;
      case 2:
        return ScrollbarVisibility.hidden;
      case 3:
        return ScrollbarVisibility.visible;
    }
  } else if (value is String) {
    switch (value) {
      case 'hidden':
        return ScrollbarVisibility.hidden;
      case 'visible':
        return ScrollbarVisibility.visible;
      case 'auto':
        return ScrollbarVisibility.auto;
    }
  }
  return fallback;
}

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
    this.arrowColor,
    this.trackColor,
    required this.onScrollTo,
    this.thickness = 14,
    this.sliderThickness,
    this.scrollByPage = false,
    this.pageSize = 0,
    this.crossInset = 2,
    this.radius = const Radius.circular(5),
    this.minThumbLength = 20,
    this.hasArrows = false,
    this.arrowSize = 11,
    this.arrowScrollStep = 50,
    this.fadeDuration = const Duration(milliseconds: 100),
    this.fadeOutDuration = const Duration(milliseconds: 800),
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

  /// Colour of the two end-arrow glyphs when [hasArrows] is on.
  ///
  /// 1:1: `ScrollbarArrow`'s `.scra` codicon has no colour rule of its own
  /// (`base/browser/ui/scrollbar/media/scrollbars.css` only sets the cursor and
  /// font size); it inherits the editor's text colour from
  /// `.monaco-editor { color: var(--vscode-editor-foreground) }`
  /// (`codeEditor/editor.css`). The thumb's `scrollbarSlider.*` colours
  /// therefore never apply to the arrows. Falls back to [thumbColor] when
  /// `null` (direct constructions that predate the separate colour).
  final Color? arrowColor;

  /// Optional scrollbar track background colour painted behind the thumb,
  /// markers and arrows across the full track box.
  ///
  /// 1:1: `scrollbar.background` (`registerColor('scrollbar.background', null,
  /// "Scrollbar track background color.")`,
  /// `platform/theme/common/colors/miscColors.ts:68-70`), applied by
  /// `.monaco-scrollable-element > .scrollbar { background:
  /// var(--vscode-scrollbar-background); }` (`scrollbars.css:67-69`).
  /// Upstream puts the background on the `.scrollbar` node itself and toggles
  /// `.visible` / `.invisible` on that same node (`scrollbars.css:12-28`,
  /// `abstractScrollbar.ts:66-74`), so the track fill shares the slider's
  /// opacity fade. Defaults to `null` (transparent) like upstream.
  final Color? trackColor;

  /// Called with the absolute offset the editor should scroll to.
  final ValueChanged<double> onScrollTo;

  /// Cross-axis thickness of the bar, in logical pixels.
  final double thickness;

  /// Cross-axis thickness of the thumb (the upstream `horizontalSliderSize` /
  /// `verticalSliderSize`), centered in the [thickness] track. Defaults to
  /// [thickness].
  final double? sliderThickness;

  /// 1:1: `editor.scrollbar.scrollByPage`. When true a track press scrolls by
  /// a page (the viewport extent, [pageSize]) in the pressed direction instead
  /// of centring the thumb under the pointer.
  final bool scrollByPage;

  /// Viewport extent along this axis (a "page" for [scrollByPage]).
  final double pageSize;

  /// Inset of the thumb from each cross-axis edge of the track, in logical
  /// pixels.
  ///
  /// The bar is laid out flush against the editor's edge and the editor body is
  /// clipped to its own box, so a thumb that fills the whole cross-axis would
  /// have its rounded corners (see [radius]) sliced off flat by that clip. A
  /// small inset keeps the rounded thumb fully inside the clip. Upstream uses
  /// square sliders flush to the edge, so this only exists to preserve the
  /// port's rounded thumb style.
  final double crossInset;

  /// Corner radius of the thumb.
  final Radius radius;

  /// Smallest thumb length, in logical pixels.
  final double minThumbLength;

  /// 1:1: `editor.scrollbar.verticalHasArrows` / `horizontalHasArrows`: draws
  /// the two end arrow buttons and reserves [arrowSize] at each end of the
  /// track (upstream `ScrollbarState._computeValues` subtracts
  /// `2 * arrowSize` from the representable track).
  final bool hasArrows;

  /// 1:1: `editor.scrollbar.arrowSize` (default 11): height (vertical) /
  /// width (horizontal) of an end arrow, also the track space it takes.
  final double arrowSize;

  /// How far one arrow activation scrolls, in content pixels.
  ///
  /// Upstream's arrow calls `host.onMouseWheel` with a delta of one wheel unit;
  /// `ScrollableElement` then multiplies by `SCROLL_WHEEL_SENSITIVITY` (50)
  /// and `mouseWheelScrollSensitivity`, so the view passes
  /// `50 * mouseWheelScrollSensitivity` here.
  final double arrowScrollStep;

  /// Fade-in duration when [visible] flips to true.
  ///
  /// 1:1: upstream scrollbars `.monaco-scrollable-element > .visible` has
  /// `transition: opacity 100ms linear`.
  final Duration fadeDuration;

  /// Fade-out duration when [visible] flips to false.
  ///
  /// 1:1: upstream `.monaco-scrollable-element > .invisible.fade` has
  /// `transition: opacity 800ms linear` (unneeded scrollbars get `.invisible`
  /// without `.fade`: there the widget is dropped instead of fading).
  final Duration fadeOutDuration;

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

  /// The drag's initial (post-jump) scroll offset and the pointer's orthogonal
  /// coordinate, for upstream's Windows off-axis drag reset
  /// (`POINTER_DRAG_RESET_DISTANCE` = 140).
  double _dragInitialScrollOffset = 0;
  double _dragInitialOrthogonalPosition = 0;

  double _orthogonalPosition(Offset position) =>
      _horizontal ? position.dy : position.dx;

  Timer? _arrowRepeatDelayTimer;
  Timer? _arrowRepeatTimer;

  bool get _horizontal => widget.axis == Axis.horizontal;

  /// One arrow activation scrolls like one wheel notch of that arrow
  /// (upstream `ScrollbarArrow.onActivate` → `host.onMouseWheel`).
  void _activateArrow({required bool leading}) {
    if (!mounted) return;
    final double delta = widget.arrowScrollStep * (leading ? -1 : 1);
    widget.onScrollTo(widget.scrollOffset + delta);
  }

  /// Upstream `ScrollbarArrow._arrowPointerDown`: activate immediately, then
  /// after 200ms repeat while the pointer is held (every 1000/24 ms).
  void _startArrowRepeat({required bool leading}) {
    _stopArrowRepeat();
    _activateArrow(leading: leading);
    _arrowRepeatDelayTimer = Timer(const Duration(milliseconds: 200), () {
      _arrowRepeatTimer = Timer.periodic(
        const Duration(microseconds: 1000000 ~/ 24),
        (_) => _activateArrow(leading: leading),
      );
    });
  }

  void _stopArrowRepeat() {
    _arrowRepeatDelayTimer?.cancel();
    _arrowRepeatDelayTimer = null;
    _arrowRepeatTimer?.cancel();
    _arrowRepeatTimer = null;
  }

  @override
  void dispose() {
    _stopArrowRepeat();
    if (_dragging) {
      _dragging = false;
      final ValueChanged<bool>? onInteractionChanged =
          widget.onInteractionChanged;
      if (onInteractionChanged != null) {
        // A pointer-up can arrive after this widget was unmounted (e.g. the
        // scrollbar disappears mid-drag, or the editor is navigated away).
        // Let the owner clear its dragging flag in a safe phase instead of
        // leaving reveal/hide stuck.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onInteractionChanged(false);
        });
      }
    }
    super.dispose();
  }

  double _axisPosition(Offset position) =>
      _horizontal ? position.dx : position.dy;

  double _thumbStart(Rect rect) => _horizontal ? rect.left : rect.top;

  void _setThumbHovered(bool value) {
    if (!mounted || value == _thumbHovered) return;
    setState(() => _thumbHovered = value);
  }

  void _jumpTo(double thumbStart, double travel) {
    if (travel <= 0) return;
    final double progress = (thumbStart / travel).clamp(0.0, 1.0);
    // Upstream `getDesiredScrollPositionFromOffset` / `FromDelta` return
    // `Math.round(...)`.
    widget.onScrollTo((progress * widget.maxScrollOffset).roundToDouble());
  }

  /// The slider start produced by [progress] after the integer snapping in
  /// `build`; drags anchor at this post-jump position.
  double _startForProgress(double travel, double progress) =>
      math.min(travel, (travel * progress.clamp(0.0, 1.0)).roundToDouble());

  void _handleDown(
    PointerDownEvent event, {
    required Rect thumbRect,
    required double thumbLength,
    required double travel,
    required double position,
  }) {
    if (!mounted) return;
    if ((event.buttons & kPrimaryButton) == 0) return;
    // `position` is track-relative (the leading arrow band has been subtracted),
    // so the thumb start must be track-relative too: `thumbRect` includes the
    // `arrowSize` offset.
    final double thumbStart = _thumbStart(thumbRect) - _arrowInset;
    final bool onThumb =
        position >= thumbStart && position <= thumbStart + thumbLength;
    if (onThumb) {
      _dragAnchor = position - thumbStart;
      _dragInitialScrollOffset = widget.scrollOffset;
    } else if (widget.scrollByPage) {
      // 1:1: `ScrollbarState.getDesiredScrollPositionFromOffsetPaged`: a press
      // before the thumb pages back, otherwise forward by the viewport extent.
      final double desired =
          (widget.scrollOffset +
                  (position < thumbStart ? -widget.pageSize : widget.pageSize))
              .clamp(0.0, widget.maxScrollOffset)
              .toDouble();
      widget.onScrollTo(desired);
      // The drag continues from the post-jump slider position
      // (`AbstractScrollbar._sliderPointerDown` clones the state after the jump).
      final double progress = widget.maxScrollOffset <= 0
          ? 0.0
          : (desired / widget.maxScrollOffset).clamp(0.0, 1.0);
      _dragAnchor = position - _startForProgress(travel, progress);
      _dragInitialScrollOffset = desired;
    } else {
      // Track click: centre the thumb under the pointer immediately, then let the
      // subsequent move continue from there (matches upstream
      // `getDesiredScrollPositionFromOffset`). The anchor is taken from the
      // resulting (clamped) slider position, so a click near an end does not
      // jump on the next move.
      final double progress = travel <= 0
          ? 0.0
          : ((position - thumbLength / 2) / travel).clamp(0.0, 1.0);
      _dragAnchor = position - _startForProgress(travel, progress);
      _dragInitialScrollOffset = (progress * widget.maxScrollOffset)
          .roundToDouble();
      _jumpTo(position - (thumbLength / 2), travel);
    }
    _dragInitialOrthogonalPosition = _orthogonalPosition(event.localPosition);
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
    required double trackExtent,
  }) {
    if (!mounted) return;
    if ((event.buttons & kSecondaryButton) != 0) {
      widget.onContextMenu?.call(event.localPosition);
      return;
    }
    final double rawPosition = _axisPosition(event.localPosition);
    if (widget.hasArrows &&
        (rawPosition < widget.arrowSize ||
            rawPosition > trackExtent - widget.arrowSize)) {
      // Upstream `ScrollbarArrow`: the arrow background owns its pointer-down;
      // press to scroll one wheel step and repeat while held.
      _startArrowRepeat(leading: rawPosition < widget.arrowSize);
      return;
    }
    _handleDown(
      event,
      thumbRect: thumbRect,
      thumbLength: thumbLength,
      travel: travel,
      position: rawPosition - (widget.hasArrows ? widget.arrowSize : 0),
    );
  }

  double get _arrowInset => widget.hasArrows ? widget.arrowSize : 0;

  void _handleMove(PointerMoveEvent event, double travel) {
    if (!mounted || !_dragging) return;
    // 1:1: `AbstractScrollbar._sliderPointerDown` — on Windows a pointer that
    // wanders more than 140px off the scrollbar resets the drag to its initial
    // scroll position.
    if (defaultTargetPlatform == TargetPlatform.windows &&
        (_orthogonalPosition(event.localPosition) -
                    _dragInitialOrthogonalPosition)
                .abs() >
            140) {
      widget.onScrollTo(_dragInitialScrollOffset);
      return;
    }
    _jumpTo(
      _axisPosition(event.localPosition) - _arrowInset - _dragAnchor,
      travel,
    );
  }

  void _handleUp() {
    _stopArrowRepeat();
    if (!_dragging) return;
    if (!mounted) {
      // The listener was disposed while the pointer was still down; a
      // dispatched pointer-up/cancel still reaches this callback.
      _dragging = false;
      return;
    }
    setState(() => _dragging = false);
    widget.onInteractionChanged?.call(false);
  }

  /// 1:1: `HorizontalScrollbar` / `VerticalScrollbar` arrow creation: two
  /// arrow backgrounds of `arrowSize` at the ends of the track, each holding an
  /// 11px codicon (`ARROW_IMG_SIZE`) centered in its band (`arrowDelta` /
  /// `scrollbarDelta` offsets upstream).
  List<Widget> _buildArrows(double trackExtent, double crossExtent) {
    const double arrowImgSize = 11;
    final double alongInset = math.max(
      0.0,
      (widget.arrowSize - arrowImgSize) / 2,
    );
    final double crossInset = math.max(
      0.0,
      (crossExtent - arrowImgSize) / 2,
    );
    final String leading = _horizontal
        ? 'scrollbar-button-left'
        : 'scrollbar-button-up';
    final String trailing = _horizontal
        ? 'scrollbar-button-right'
        : 'scrollbar-button-down';
    Widget icon(String name) => IgnorePointer(
      child: CodiconIcon.byName(
        name,
        size: arrowImgSize,
        color: widget.arrowColor ?? widget.thumbColor,
      ),
    );
    if (_horizontal) {
      return <Widget>[
        Positioned(left: alongInset, top: crossInset, child: icon(leading)),
        Positioned(right: alongInset, top: crossInset, child: icon(trailing)),
      ];
    }
    return <Widget>[
      Positioned(top: alongInset, left: crossInset, child: icon(leading)),
      Positioned(bottom: alongInset, left: crossInset, child: icon(trailing)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !widget.visible,
      child: AnimatedOpacity(
        opacity: widget.visible ? 1 : 0,
        duration: widget.visible ? widget.fadeDuration : widget.fadeOutDuration,
        curve: Curves.linear,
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

            // Upstream `ScrollbarState._computeValues`: the representable
            // track is the available size minus `2 * arrowSize`, and the
            // slider position is offset by `arrowSize` (the leading arrow).
            final double arrowSpace = widget.hasArrows ? widget.arrowSize : 0;
            final double usableTrack = math.max(
              0.0,
              trackExtent - 2 * arrowSpace,
            );
            // Clamp the thumb between the theme's minimum and the track. A non-positive
            // travel would make the offset mapping divide by zero.
            // Upstream `ScrollbarState._computeValues` rounds the slider size and
            // slider position to whole pixels (`Math.round(...)`); snap the thumb
            // the same way.
            final double thumbLength = math.min(
              usableTrack,
              math
                  .max(widget.minThumbLength, usableTrack * fraction)
                  .roundToDouble(),
            );
            final double travel = usableTrack - thumbLength;
            final double progress =
                (widget.scrollOffset / widget.maxScrollOffset).clamp(0.0, 1.0);
            final double start =
                arrowSpace +
                math.min(travel, (travel * progress).roundToDouble());
            // Inset the thumb from both cross-axis edges so its rounded corners
            // stay inside the editor's clip (see [crossInset]). Clamp so the
            // thumb never collapses on a very thin track.
            final double inset = widget.crossInset.clamp(
              0.0,
              crossExtent / 2,
            );
            // Upstream centers a slider of `horizontalSliderSize` /
            // `verticalSliderSize` inside a track of `horizontalScrollbarSize`
            // / `verticalScrollbarSize`; the rounded-thumb inset is applied on
            // top of the slider size.
            final double sliderCross =
                widget.sliderThickness ?? widget.thickness;
            final double thumbCross = math.max(
              0.0,
              math.min(sliderCross, crossExtent) - 2 * inset,
            );
            final double crossStart = (crossExtent - thumbCross) / 2;
            final Rect thumbRect = _horizontal
                ? Rect.fromLTWH(
                    start,
                    crossStart,
                    thumbLength,
                    thumbCross,
                  )
                : Rect.fromLTWH(
                    crossStart,
                    start,
                    thumbCross,
                    thumbLength,
                  );

            final List<Rect> markerBars = _horizontal
                ? const <Rect>[]
                : <Rect>[
                    for (final EditorRulerMarker marker in widget.markers)
                      Rect.fromLTWH(
                        crossStart,
                        (marker.fraction.clamp(0.0, 1.0) * trackExtent) - 1,
                        thumbCross,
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
                  trackExtent: trackExtent,
                ),
                onPointerMove: (PointerMoveEvent event) =>
                    _handleMove(event, travel),
                onPointerUp: (_) => _handleUp(),
                onPointerCancel: (_) => _handleUp(),
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: CustomPaint(
                        size: Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        ),
                        painter: _EditorScrollbarThumbPainter(
                          thumbRect: thumbRect,
                          color: _dragging
                              ? (widget.thumbActiveColor ??
                                    widget.thumbHoverColor)
                              : (_thumbHovered
                                    ? widget.thumbHoverColor
                                    : widget.thumbColor),
                          radius: widget.radius,
                          markerBars: markerBars,
                          markerColors: <Color>[
                            for (final EditorRulerMarker marker
                                in widget.markers)
                              marker.color,
                          ],
                          trackColor: widget.trackColor,
                        ),
                      ),
                    ),
                    if (widget.hasArrows)
                      ..._buildArrows(trackExtent, crossExtent),
                  ],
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
    this.trackColor,
  });

  final Rect thumbRect;
  final Color color;
  final Radius radius;
  final List<Rect> markerBars;
  final List<Color> markerColors;
  final Color? trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Color? track = trackColor;
    if (track != null && track.a > 0) {
      canvas.drawRect(Offset.zero & size, Paint()..color = track);
    }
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
      oldDelegate.trackColor != trackColor ||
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
