import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'custom_serial_tap_gesture_recognizer.dart';
export 'custom_serial_tap_gesture_recognizer.dart';

/// Desktop-style taps: every successful tap fires immediately after winning
/// the arena; every non-overlapping pair additionally fires onDoubleTap.
/// Does not register a native DoubleTapGestureRecognizer.
/// Native ancestor double-tap recognizers can still delay or win the arena.
class SemiGestureDetector extends StatelessWidget {
  const SemiGestureDetector({
    super.key,
    this.child,
    this.onTapDown,
    this.onSecondaryTapDown,
    this.onTertiaryTapDown,
    this.onDoubleTapDown,
    this.onTapUp,
    this.onSecondaryTapUp,
    this.onTertiaryTapUp,
    this.onTap,
    this.onSecondaryTap,
    this.onDoubleTap,
    this.onTapCancel,
    this.onSecondaryTapCancel,
    this.onTertiaryTapCancel,
    this.onDoubleTapCancel,
    this.onLongPressDown,
    this.onSecondaryLongPressDown,
    this.onTertiaryLongPressDown,
    this.onLongPressCancel,
    this.onSecondaryLongPressCancel,
    this.onTertiaryLongPressCancel,
    this.onLongPress,
    this.onSecondaryLongPress,
    this.onTertiaryLongPress,
    this.onLongPressStart,
    this.onSecondaryLongPressStart,
    this.onTertiaryLongPressStart,
    this.onLongPressMoveUpdate,
    this.onSecondaryLongPressMoveUpdate,
    this.onTertiaryLongPressMoveUpdate,
    this.onLongPressUp,
    this.onSecondaryLongPressUp,
    this.onTertiaryLongPressUp,
    this.onLongPressEnd,
    this.onSecondaryLongPressEnd,
    this.onTertiaryLongPressEnd,
    this.onVerticalDragDown,
    this.onHorizontalDragDown,
    this.onPanDown,
    this.onVerticalDragStart,
    this.onHorizontalDragStart,
    this.onPanStart,
    this.onVerticalDragUpdate,
    this.onHorizontalDragUpdate,
    this.onPanUpdate,
    this.onVerticalDragEnd,
    this.onHorizontalDragEnd,
    this.onPanEnd,
    this.onVerticalDragCancel,
    this.onHorizontalDragCancel,
    this.onPanCancel,
    this.onForcePressStart,
    this.onForcePressPeak,
    this.onForcePressUpdate,
    this.onForcePressEnd,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onScaleEnd,
    this.behavior,
    this.excludeFromSemantics = false,
    this.dragStartBehavior = DragStartBehavior.start,
    this.trackpadScrollCausesScale = false,
    this.trackpadScrollToScaleFactor = kDefaultTrackpadScrollToScaleFactor,
    this.supportedDevices,
    this.doubleTapTimeout = kDoubleTapTimeout,
    this.doubleTapSlop = kDoubleTapSlop,
    this.doubleTapMinTime = Duration.zero,
  }) : assert(doubleTapSlop >= 0);

  final Widget? child;
  final GestureTapDownCallback? onTapDown;
  final GestureTapDownCallback? onSecondaryTapDown;
  final GestureTapDownCallback? onTertiaryTapDown;
  final GestureTapDownCallback? onDoubleTapDown;
  final GestureTapUpCallback? onTapUp;
  final GestureTapUpCallback? onSecondaryTapUp;
  final GestureTapUpCallback? onTertiaryTapUp;
  final GestureTapCallback? onTap;
  final GestureTapCallback? onSecondaryTap;
  final GestureDoubleTapCallback? onDoubleTap;
  final GestureTapCancelCallback? onTapCancel;
  final GestureTapCancelCallback? onSecondaryTapCancel;
  final GestureTapCancelCallback? onTertiaryTapCancel;
  final GestureTapCancelCallback? onDoubleTapCancel;
  final GestureLongPressDownCallback? onLongPressDown;
  final GestureLongPressDownCallback? onSecondaryLongPressDown;
  final GestureLongPressDownCallback? onTertiaryLongPressDown;
  final GestureLongPressCancelCallback? onLongPressCancel;
  final GestureLongPressCancelCallback? onSecondaryLongPressCancel;
  final GestureLongPressCancelCallback? onTertiaryLongPressCancel;
  final GestureLongPressCallback? onLongPress;
  final GestureLongPressCallback? onSecondaryLongPress;
  final GestureLongPressCallback? onTertiaryLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressStartCallback? onSecondaryLongPressStart;
  final GestureLongPressStartCallback? onTertiaryLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressMoveUpdateCallback? onSecondaryLongPressMoveUpdate;
  final GestureLongPressMoveUpdateCallback? onTertiaryLongPressMoveUpdate;
  final GestureLongPressUpCallback? onLongPressUp;
  final GestureLongPressUpCallback? onSecondaryLongPressUp;
  final GestureLongPressUpCallback? onTertiaryLongPressUp;
  final GestureLongPressEndCallback? onLongPressEnd;
  final GestureLongPressEndCallback? onSecondaryLongPressEnd;
  final GestureLongPressEndCallback? onTertiaryLongPressEnd;
  final GestureDragDownCallback? onVerticalDragDown;
  final GestureDragDownCallback? onHorizontalDragDown;
  final GestureDragDownCallback? onPanDown;
  final GestureDragStartCallback? onVerticalDragStart;
  final GestureDragStartCallback? onHorizontalDragStart;
  final GestureDragStartCallback? onPanStart;
  final GestureDragUpdateCallback? onVerticalDragUpdate;
  final GestureDragUpdateCallback? onHorizontalDragUpdate;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onVerticalDragEnd;
  final GestureDragEndCallback? onHorizontalDragEnd;
  final GestureDragEndCallback? onPanEnd;
  final GestureDragCancelCallback? onVerticalDragCancel;
  final GestureDragCancelCallback? onHorizontalDragCancel;
  final GestureDragCancelCallback? onPanCancel;
  final GestureForcePressStartCallback? onForcePressStart;
  final GestureForcePressPeakCallback? onForcePressPeak;
  final GestureForcePressUpdateCallback? onForcePressUpdate;
  final GestureForcePressEndCallback? onForcePressEnd;
  final GestureScaleStartCallback? onScaleStart;
  final GestureScaleUpdateCallback? onScaleUpdate;
  final GestureScaleEndCallback? onScaleEnd;
  final HitTestBehavior? behavior;
  final bool excludeFromSemantics;
  final DragStartBehavior dragStartBehavior;
  final bool trackpadScrollCausesScale;
  final Offset trackpadScrollToScaleFactor;
  final Set<PointerDeviceKind>? supportedDevices;
  final Duration doubleTapTimeout;
  final double doubleTapSlop;
  final Duration doubleTapMinTime;

  @override
  Widget build(BuildContext context) {
    final gestures = <Type, GestureRecognizerFactory>{};
    final doubleEnabled =
        onDoubleTap != null ||
        onDoubleTapDown != null ||
        onDoubleTapCancel != null;
    if (doubleEnabled ||
        onTap != null ||
        onTapDown != null ||
        onTapUp != null ||
        onTapCancel != null ||
        onSecondaryTap != null ||
        onSecondaryTapDown != null ||
        onSecondaryTapUp != null ||
        onSecondaryTapCancel != null ||
        onTertiaryTapDown != null ||
        onTertiaryTapUp != null ||
        onTertiaryTapCancel != null) {
      gestures[CustomSerialTapGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<
            CustomSerialTapGestureRecognizer
          >(() => CustomSerialTapGestureRecognizer(debugOwner: this), (
            instance,
          ) {
            if (instance.serialTapTimeout != doubleTapTimeout ||
                instance.serialTapMinTime != doubleTapMinTime ||
                instance.serialTapSlop != doubleTapSlop) {
              instance.resetSeries();
            }
            instance
              ..supportedDevices = supportedDevices
              ..serialTapTimeout = doubleTapTimeout
              ..serialTapMinTime = doubleTapMinTime
              ..serialTapSlop = doubleTapSlop
              ..onSerialTapDown = doubleEnabled
                  ? (details) {
                      if (details.count.isEven) {
                        onDoubleTapDown?.call(
                          TapDownDetails(
                            globalPosition: details.globalPosition,
                            localPosition: details.localPosition,
                            kind: details.kind,
                          ),
                        );
                      }
                    }
                  : null
              ..onSerialTapUp = doubleEnabled
                  ? (details) {
                      if (details.count.isEven) onDoubleTap?.call();
                    }
                  : null
              ..onSerialTapCancel = doubleEnabled
                  ? (details) {
                      if (details.count.isEven) onDoubleTapCancel?.call();
                    }
                  : null
              ..configurePrimary(
                tap: onTap,
                down: onTapDown,
                up: onTapUp,
                cancel: onTapCancel,
              )
              ..onSecondaryTap = onSecondaryTap
              ..onSecondaryTapDown = onSecondaryTapDown
              ..onSecondaryTapUp = onSecondaryTapUp
              ..onSecondaryTapCancel = onSecondaryTapCancel
              ..onTertiaryTapDown = onTertiaryTapDown
              ..onTertiaryTapUp = onTertiaryTapUp
              ..onTertiaryTapCancel = onTertiaryTapCancel;
          });
    }
    if (onLongPressDown != null ||
        onSecondaryLongPressDown != null ||
        onTertiaryLongPressDown != null ||
        onLongPressCancel != null ||
        onSecondaryLongPressCancel != null ||
        onTertiaryLongPressCancel != null ||
        onLongPress != null ||
        onSecondaryLongPress != null ||
        onTertiaryLongPress != null ||
        onLongPressStart != null ||
        onSecondaryLongPressStart != null ||
        onTertiaryLongPressStart != null ||
        onLongPressMoveUpdate != null ||
        onSecondaryLongPressMoveUpdate != null ||
        onTertiaryLongPressMoveUpdate != null ||
        onLongPressUp != null ||
        onSecondaryLongPressUp != null ||
        onTertiaryLongPressUp != null ||
        onLongPressEnd != null ||
        onSecondaryLongPressEnd != null ||
        onTertiaryLongPressEnd != null) {
      gestures[LongPressGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onLongPressDown = onLongPressDown
                ..onSecondaryLongPressDown = onSecondaryLongPressDown
                ..onTertiaryLongPressDown = onTertiaryLongPressDown
                ..onLongPressCancel = onLongPressCancel
                ..onSecondaryLongPressCancel = onSecondaryLongPressCancel
                ..onTertiaryLongPressCancel = onTertiaryLongPressCancel
                ..onLongPress = onLongPress
                ..onSecondaryLongPress = onSecondaryLongPress
                ..onTertiaryLongPress = onTertiaryLongPress
                ..onLongPressStart = onLongPressStart
                ..onSecondaryLongPressStart = onSecondaryLongPressStart
                ..onTertiaryLongPressStart = onTertiaryLongPressStart
                ..onLongPressMoveUpdate = onLongPressMoveUpdate
                ..onSecondaryLongPressMoveUpdate =
                    onSecondaryLongPressMoveUpdate
                ..onTertiaryLongPressMoveUpdate = onTertiaryLongPressMoveUpdate
                ..onLongPressUp = onLongPressUp
                ..onSecondaryLongPressUp = onSecondaryLongPressUp
                ..onTertiaryLongPressUp = onTertiaryLongPressUp
                ..onLongPressEnd = onLongPressEnd
                ..onSecondaryLongPressEnd = onSecondaryLongPressEnd
                ..onTertiaryLongPressEnd = onTertiaryLongPressEnd;
            },
          );
    }
    if (onVerticalDragDown != null ||
        onVerticalDragStart != null ||
        onVerticalDragUpdate != null ||
        onVerticalDragEnd != null ||
        onVerticalDragCancel != null) {
      gestures[VerticalDragGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
            () => VerticalDragGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onDown = onVerticalDragDown
                ..onStart = onVerticalDragStart
                ..onUpdate = onVerticalDragUpdate
                ..onEnd = onVerticalDragEnd
                ..onCancel = onVerticalDragCancel
                ..dragStartBehavior = dragStartBehavior;
            },
          );
    }
    if (onHorizontalDragDown != null ||
        onHorizontalDragStart != null ||
        onHorizontalDragUpdate != null ||
        onHorizontalDragEnd != null ||
        onHorizontalDragCancel != null) {
      gestures[HorizontalDragGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            () => HorizontalDragGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onDown = onHorizontalDragDown
                ..onStart = onHorizontalDragStart
                ..onUpdate = onHorizontalDragUpdate
                ..onEnd = onHorizontalDragEnd
                ..onCancel = onHorizontalDragCancel
                ..dragStartBehavior = dragStartBehavior;
            },
          );
    }
    if (onPanDown != null ||
        onPanStart != null ||
        onPanUpdate != null ||
        onPanEnd != null ||
        onPanCancel != null) {
      gestures[PanGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
            () => PanGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onDown = onPanDown
                ..onStart = onPanStart
                ..onUpdate = onPanUpdate
                ..onEnd = onPanEnd
                ..onCancel = onPanCancel
                ..dragStartBehavior = dragStartBehavior;
            },
          );
    }
    if (onForcePressStart != null ||
        onForcePressPeak != null ||
        onForcePressUpdate != null ||
        onForcePressEnd != null) {
      gestures[ForcePressGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<ForcePressGestureRecognizer>(
            () => ForcePressGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onStart = onForcePressStart
                ..onPeak = onForcePressPeak
                ..onUpdate = onForcePressUpdate
                ..onEnd = onForcePressEnd;
            },
          );
    }
    if (onScaleStart != null || onScaleUpdate != null || onScaleEnd != null) {
      gestures[ScaleGestureRecognizer] =
          GestureRecognizerFactoryWithHandlers<ScaleGestureRecognizer>(
            () => ScaleGestureRecognizer(debugOwner: this),
            (instance) {
              instance
                ..supportedDevices = supportedDevices
                ..onStart = onScaleStart
                ..onUpdate = onScaleUpdate
                ..onEnd = onScaleEnd
                ..dragStartBehavior = dragStartBehavior
                ..trackpadScrollCausesScale = trackpadScrollCausesScale
                ..trackpadScrollToScaleFactor = trackpadScrollToScaleFactor;
            },
          );
    }

    return RawGestureDetector(
      gestures: gestures,
      behavior: behavior,
      excludeFromSemantics: excludeFromSemantics,
      semantics: _SemiSemantics(this),
      child: child,
    );
  }
}

/// RawGestureDetector's default semantics lookup uses exact recognizer types.
class _SemiSemantics extends SemanticsGestureDelegate {
  _SemiSemantics(this.widget);
  final SemiGestureDetector widget;

  @override
  void assignSemantics(RenderSemanticsGestureHandler renderObject) {
    renderObject.onTap = widget.onTap;
    renderObject.onLongPress = widget.onLongPress;
    // Match the native accessibility drag action dispatch.
    renderObject.onHorizontalDragUpdate =
        widget.onHorizontalDragUpdate == null && widget.onPanUpdate == null
        ? null
        : (details) {
            widget.onHorizontalDragUpdate?.call(details);
            widget.onPanUpdate?.call(details);
          };
    renderObject.onVerticalDragUpdate =
        widget.onVerticalDragUpdate == null && widget.onPanUpdate == null
        ? null
        : (details) {
            widget.onVerticalDragUpdate?.call(details);
            widget.onPanUpdate?.call(details);
          };
  }
}
