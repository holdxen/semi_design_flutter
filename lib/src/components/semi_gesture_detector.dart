import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Shared gesture entry point for Semi components.
///
/// The default constructor delegates to a Flutter [GestureDetector] widget.
/// Use [SemiGestureDetector.serialTap] when the first tap must take effect
/// immediately even if it is followed by a double tap.
class SemiGestureDetector extends StatelessWidget {
  const SemiGestureDetector({
    super.key,
    this.child,
    this.onTapDown,
    this.onTapUp,
    this.onTap,
    this.onTapMove,
    this.onTapCancel,
    this.onSecondaryTap,
    this.onSecondaryTapDown,
    this.onSecondaryTapUp,
    this.onSecondaryTapCancel,
    this.onTertiaryTapDown,
    this.onTertiaryTapUp,
    this.onTertiaryTapCancel,
    this.onDoubleTapDown,
    this.onDoubleTap,
    this.onDoubleTapCancel,
    this.onLongPressDown,
    this.onLongPressCancel,
    this.onLongPress,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressUp,
    this.onLongPressEnd,
    this.onSecondaryLongPressDown,
    this.onSecondaryLongPressCancel,
    this.onSecondaryLongPress,
    this.onSecondaryLongPressStart,
    this.onSecondaryLongPressMoveUpdate,
    this.onSecondaryLongPressUp,
    this.onSecondaryLongPressEnd,
    this.onTertiaryLongPressDown,
    this.onTertiaryLongPressCancel,
    this.onTertiaryLongPress,
    this.onTertiaryLongPressStart,
    this.onTertiaryLongPressMoveUpdate,
    this.onTertiaryLongPressUp,
    this.onTertiaryLongPressEnd,
    this.onVerticalDragDown,
    this.onVerticalDragStart,
    this.onVerticalDragUpdate,
    this.onVerticalDragEnd,
    this.onVerticalDragCancel,
    this.onHorizontalDragDown,
    this.onHorizontalDragStart,
    this.onHorizontalDragUpdate,
    this.onHorizontalDragEnd,
    this.onHorizontalDragCancel,
    this.onForcePressStart,
    this.onForcePressPeak,
    this.onForcePressUpdate,
    this.onForcePressEnd,
    this.onPanDown,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.onPanCancel,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onScaleEnd,
    this.behavior,
    this.excludeFromSemantics = false,
    this.dragStartBehavior = DragStartBehavior.start,
    this.trackpadScrollCausesScale = false,
    this.trackpadScrollToScaleFactor = kDefaultTrackpadScrollToScaleFactor,
    this.supportedDevices,
  }) : _serialTap = false,
       tapFilter = null;

  /// Replaces only primary tap recognition. With [onDoubleTap] set, odd taps
  /// call [onTap] immediately and even taps call [onDoubleTap]. Without it,
  /// every tap calls [onTap]. Primary down/up/move/cancel callbacks are for
  /// every press, including the second press in a double tap.
  ///
  /// Use this only on the intended tap target. The serial recognizer can beat
  /// a nested ordinary tap recognizer. Keep independent controls outside its
  /// hit region, or reject their pointer downs with [tapFilter]. The filter
  /// applies to primary, secondary, and tertiary taps, but not drag or scale.
  const SemiGestureDetector.serialTap({
    super.key,
    this.child,
    this.onTapDown,
    this.onTapUp,
    this.onTap,
    this.onTapMove,
    this.onTapCancel,
    this.onSecondaryTap,
    this.onSecondaryTapDown,
    this.onSecondaryTapUp,
    this.onSecondaryTapCancel,
    this.onTertiaryTapDown,
    this.onTertiaryTapUp,
    this.onTertiaryTapCancel,
    this.onDoubleTapDown,
    this.onDoubleTap,
    this.onDoubleTapCancel,
    this.onLongPressDown,
    this.onLongPressCancel,
    this.onLongPress,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressUp,
    this.onLongPressEnd,
    this.onSecondaryLongPressDown,
    this.onSecondaryLongPressCancel,
    this.onSecondaryLongPress,
    this.onSecondaryLongPressStart,
    this.onSecondaryLongPressMoveUpdate,
    this.onSecondaryLongPressUp,
    this.onSecondaryLongPressEnd,
    this.onTertiaryLongPressDown,
    this.onTertiaryLongPressCancel,
    this.onTertiaryLongPress,
    this.onTertiaryLongPressStart,
    this.onTertiaryLongPressMoveUpdate,
    this.onTertiaryLongPressUp,
    this.onTertiaryLongPressEnd,
    this.onVerticalDragDown,
    this.onVerticalDragStart,
    this.onVerticalDragUpdate,
    this.onVerticalDragEnd,
    this.onVerticalDragCancel,
    this.onHorizontalDragDown,
    this.onHorizontalDragStart,
    this.onHorizontalDragUpdate,
    this.onHorizontalDragEnd,
    this.onHorizontalDragCancel,
    this.onForcePressStart,
    this.onForcePressPeak,
    this.onForcePressUpdate,
    this.onForcePressEnd,
    this.onPanDown,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.onPanCancel,
    this.onScaleStart,
    this.onScaleUpdate,
    this.onScaleEnd,
    this.behavior,
    this.excludeFromSemantics = false,
    this.dragStartBehavior = DragStartBehavior.start,
    this.trackpadScrollCausesScale = false,
    this.trackpadScrollToScaleFactor = kDefaultTrackpadScrollToScaleFactor,
    this.supportedDevices,
    this.tapFilter,
  }) : _serialTap = true;

  final Widget? child;
  final GestureTapDownCallback? onTapDown;
  final GestureTapUpCallback? onTapUp;
  final GestureTapCallback? onTap;
  final GestureTapMoveCallback? onTapMove;
  final GestureTapCancelCallback? onTapCancel;
  final GestureTapCallback? onSecondaryTap;
  final GestureTapDownCallback? onSecondaryTapDown;
  final GestureTapUpCallback? onSecondaryTapUp;
  final GestureTapCancelCallback? onSecondaryTapCancel;
  final GestureTapDownCallback? onTertiaryTapDown;
  final GestureTapUpCallback? onTertiaryTapUp;
  final GestureTapCancelCallback? onTertiaryTapCancel;
  final GestureTapDownCallback? onDoubleTapDown;
  final GestureTapCallback? onDoubleTap;
  final GestureTapCancelCallback? onDoubleTapCancel;
  final GestureLongPressDownCallback? onLongPressDown;
  final GestureLongPressCancelCallback? onLongPressCancel;
  final GestureLongPressCallback? onLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressUpCallback? onLongPressUp;
  final GestureLongPressEndCallback? onLongPressEnd;
  final GestureLongPressDownCallback? onSecondaryLongPressDown;
  final GestureLongPressCancelCallback? onSecondaryLongPressCancel;
  final GestureLongPressCallback? onSecondaryLongPress;
  final GestureLongPressStartCallback? onSecondaryLongPressStart;
  final GestureLongPressMoveUpdateCallback? onSecondaryLongPressMoveUpdate;
  final GestureLongPressUpCallback? onSecondaryLongPressUp;
  final GestureLongPressEndCallback? onSecondaryLongPressEnd;
  final GestureLongPressDownCallback? onTertiaryLongPressDown;
  final GestureLongPressCancelCallback? onTertiaryLongPressCancel;
  final GestureLongPressCallback? onTertiaryLongPress;
  final GestureLongPressStartCallback? onTertiaryLongPressStart;
  final GestureLongPressMoveUpdateCallback? onTertiaryLongPressMoveUpdate;
  final GestureLongPressUpCallback? onTertiaryLongPressUp;
  final GestureLongPressEndCallback? onTertiaryLongPressEnd;
  final GestureDragDownCallback? onVerticalDragDown;
  final GestureDragStartCallback? onVerticalDragStart;
  final GestureDragUpdateCallback? onVerticalDragUpdate;
  final GestureDragEndCallback? onVerticalDragEnd;
  final GestureDragCancelCallback? onVerticalDragCancel;
  final GestureDragDownCallback? onHorizontalDragDown;
  final GestureDragStartCallback? onHorizontalDragStart;
  final GestureDragUpdateCallback? onHorizontalDragUpdate;
  final GestureDragEndCallback? onHorizontalDragEnd;
  final GestureDragCancelCallback? onHorizontalDragCancel;
  final GestureForcePressStartCallback? onForcePressStart;
  final GestureForcePressPeakCallback? onForcePressPeak;
  final GestureForcePressUpdateCallback? onForcePressUpdate;
  final GestureForcePressEndCallback? onForcePressEnd;
  final GestureDragDownCallback? onPanDown;
  final GestureDragStartCallback? onPanStart;
  final GestureDragUpdateCallback? onPanUpdate;
  final GestureDragEndCallback? onPanEnd;
  final GestureDragCancelCallback? onPanCancel;
  final GestureScaleStartCallback? onScaleStart;
  final GestureScaleUpdateCallback? onScaleUpdate;
  final GestureScaleEndCallback? onScaleEnd;
  final HitTestBehavior? behavior;
  final bool excludeFromSemantics;
  final DragStartBehavior dragStartBehavior;
  final bool trackpadScrollCausesScale;
  final Offset trackpadScrollToScaleFactor;
  final Set<PointerDeviceKind>? supportedDevices;

  final bool _serialTap;

  /// Returns whether the tap recognizers may track a pointer from this region.
  final bool Function(PointerDownEvent)? tapFilter;

  @override
  Widget build(BuildContext context) {
    final flutterDetector = GestureDetector(
      onTapDown: onTapDown,
      onTapUp: onTapUp,
      onTap: onTap,
      onTapMove: onTapMove,
      onTapCancel: onTapCancel,
      onSecondaryTap: onSecondaryTap,
      onSecondaryTapDown: onSecondaryTapDown,
      onSecondaryTapUp: onSecondaryTapUp,
      onSecondaryTapCancel: onSecondaryTapCancel,
      onTertiaryTapDown: onTertiaryTapDown,
      onTertiaryTapUp: onTertiaryTapUp,
      onTertiaryTapCancel: onTertiaryTapCancel,
      onDoubleTapDown: onDoubleTapDown,
      onDoubleTap: onDoubleTap,
      onDoubleTapCancel: onDoubleTapCancel,
      onLongPressDown: onLongPressDown,
      onLongPressCancel: onLongPressCancel,
      onLongPress: onLongPress,
      onLongPressStart: onLongPressStart,
      onLongPressMoveUpdate: onLongPressMoveUpdate,
      onLongPressUp: onLongPressUp,
      onLongPressEnd: onLongPressEnd,
      onSecondaryLongPressDown: onSecondaryLongPressDown,
      onSecondaryLongPressCancel: onSecondaryLongPressCancel,
      onSecondaryLongPress: onSecondaryLongPress,
      onSecondaryLongPressStart: onSecondaryLongPressStart,
      onSecondaryLongPressMoveUpdate: onSecondaryLongPressMoveUpdate,
      onSecondaryLongPressUp: onSecondaryLongPressUp,
      onSecondaryLongPressEnd: onSecondaryLongPressEnd,
      onTertiaryLongPressDown: onTertiaryLongPressDown,
      onTertiaryLongPressCancel: onTertiaryLongPressCancel,
      onTertiaryLongPress: onTertiaryLongPress,
      onTertiaryLongPressStart: onTertiaryLongPressStart,
      onTertiaryLongPressMoveUpdate: onTertiaryLongPressMoveUpdate,
      onTertiaryLongPressUp: onTertiaryLongPressUp,
      onTertiaryLongPressEnd: onTertiaryLongPressEnd,
      onVerticalDragDown: onVerticalDragDown,
      onVerticalDragStart: onVerticalDragStart,
      onVerticalDragUpdate: onVerticalDragUpdate,
      onVerticalDragEnd: onVerticalDragEnd,
      onVerticalDragCancel: onVerticalDragCancel,
      onHorizontalDragDown: onHorizontalDragDown,
      onHorizontalDragStart: onHorizontalDragStart,
      onHorizontalDragUpdate: onHorizontalDragUpdate,
      onHorizontalDragEnd: onHorizontalDragEnd,
      onHorizontalDragCancel: onHorizontalDragCancel,
      onForcePressStart: onForcePressStart,
      onForcePressPeak: onForcePressPeak,
      onForcePressUpdate: onForcePressUpdate,
      onForcePressEnd: onForcePressEnd,
      onPanDown: onPanDown,
      onPanStart: onPanStart,
      onPanUpdate: onPanUpdate,
      onPanEnd: onPanEnd,
      onPanCancel: onPanCancel,
      onScaleStart: onScaleStart,
      onScaleUpdate: onScaleUpdate,
      onScaleEnd: onScaleEnd,
      behavior: behavior,
      excludeFromSemantics: excludeFromSemantics,
      dragStartBehavior: dragStartBehavior,
      trackpadScrollCausesScale: trackpadScrollCausesScale,
      trackpadScrollToScaleFactor: trackpadScrollToScaleFactor,
      supportedDevices: supportedDevices,
      child: child,
    );
    if (!_serialTap) return flutterDetector;
    return _buildSerialTap(context, flutterDetector);
  }

  Widget _buildSerialTap(
    BuildContext context,
    GestureDetector flutterDetector,
  ) {
    // Reuse the SDK's recognizer factories for non-tap gestures, including
    // their MediaQuery, semantics, and scroll configuration handling. Build
    // the SDK detector here so only one set of recognizers enters the arena.
    final raw = flutterDetector.build(context) as RawGestureDetector;
    final gestures = Map<Type, GestureRecognizerFactory>.of(raw.gestures)
      ..remove(TapGestureRecognizer)
      ..remove(DoubleTapGestureRecognizer);
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    final hasDoubleTap =
        onDoubleTap != null ||
        onDoubleTapDown != null ||
        onDoubleTapCancel != null;
    final hasPrimaryTap =
        onTap != null ||
        onTapDown != null ||
        onTapUp != null ||
        onTapCancel != null;
    // Don't use the eager serial recognizer when there is no double action.
    // Ordinary nested buttons should still get priority over a parent's tap.
    final useSerial = hasDoubleTap || (!hasPrimaryTap && onTapMove != null);
    if ((!useSerial && hasPrimaryTap) ||
        onSecondaryTap != null ||
        onSecondaryTapDown != null ||
        onSecondaryTapUp != null ||
        onSecondaryTapCancel != null ||
        onTertiaryTapDown != null ||
        onTertiaryTapUp != null ||
        onTertiaryTapCancel != null) {
      gestures[_FilteredTapRecognizer] =
          GestureRecognizerFactoryWithHandlers<_FilteredTapRecognizer>(
            () => _FilteredTapRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..gestureSettings = gestureSettings
              ..supportedDevices = supportedDevices
              ..tapFilter = tapFilter
              ..onTap = useSerial ? null : onTap
              ..onTapDown = useSerial ? null : onTapDown
              ..onTapUp = useSerial ? null : onTapUp
              ..onTapMove = useSerial ? null : onTapMove
              ..onTapCancel = useSerial ? null : onTapCancel
              ..onSecondaryTap = onSecondaryTap
              ..onSecondaryTapDown = onSecondaryTapDown
              ..onSecondaryTapUp = onSecondaryTapUp
              ..onSecondaryTapCancel = onSecondaryTapCancel
              ..onTertiaryTapDown = onTertiaryTapDown
              ..onTertiaryTapUp = onTertiaryTapUp
              ..onTertiaryTapCancel = onTertiaryTapCancel,
          );
    }

    if (useSerial) {
      gestures[_PrimarySerialTapRecognizer] =
          GestureRecognizerFactoryWithHandlers<_PrimarySerialTapRecognizer>(
            () => _PrimarySerialTapRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..gestureSettings = gestureSettings
              ..supportedDevices = supportedDevices
              ..tapFilter = tapFilter
              ..onMove = onTapMove
              ..onSerialTapDown = (details) {
                final down = TapDownDetails(
                  globalPosition: details.globalPosition,
                  localPosition: details.localPosition,
                  kind: details.kind,
                );
                onTapDown?.call(down);
                if (details.count.isEven) onDoubleTapDown?.call(down);
              }
              ..onSerialTapUp = (details) {
                onTapUp?.call(
                  TapUpDetails(
                    globalPosition: details.globalPosition,
                    localPosition: details.localPosition,
                    kind: details.kind ?? PointerDeviceKind.unknown,
                  ),
                );
                if (onDoubleTap == null || details.count.isOdd) {
                  onTap?.call();
                } else {
                  onDoubleTap?.call();
                }
              }
              ..onSerialTapCancel = (details) {
                onTapCancel?.call();
                if (details.count.isEven) onDoubleTapCancel?.call();
              },
          );
    }
    final detector = RawGestureDetector(
      behavior: raw.behavior,
      excludeFromSemantics: raw.excludeFromSemantics,
      gestures: gestures,
      child: raw.child,
    );
    // RawGestureDetector's default delegate only exposes regular taps.
    if (excludeFromSemantics || onTap == null) return detector;
    return Semantics(onTap: onTap, child: detector);
  }
}

class _FilteredTapRecognizer extends TapGestureRecognizer {
  _FilteredTapRecognizer({super.debugOwner});

  bool Function(PointerDownEvent)? tapFilter;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && (tapFilter?.call(event) ?? true);
}

class _PrimarySerialTapRecognizer extends SerialTapGestureRecognizer {
  _PrimarySerialTapRecognizer({super.debugOwner})
    : super(allowedButtonsFilter: (buttons) => buttons == kPrimaryButton);

  bool Function(PointerDownEvent)? tapFilter;
  GestureTapMoveCallback? onMove;
  int? _movePointer;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && (tapFilter?.call(event) ?? true);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _stopMove();
    super.addAllowedPointer(event);
    if (onMove != null) {
      _movePointer = event.pointer;
      GestureBinding.instance.pointerRouter.addRoute(
        event.pointer,
        _handleMove,
        event.transform,
      );
    }
  }

  void _handleMove(PointerEvent event) {
    if (!isTrackingPointer ||
        event is PointerUpEvent ||
        event is PointerCancelEvent) {
      _stopMove();
    } else if (event is PointerMoveEvent) {
      invokeCallback<void>('onTapMove', () {
        onMove?.call(
          TapMoveDetails(
            kind: event.kind,
            globalPosition: event.position,
            localPosition: event.localPosition,
            delta: event.localDelta,
          ),
        );
      });
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (_movePointer == pointer) _stopMove();
    super.rejectGesture(pointer);
  }

  void _stopMove() {
    final pointer = _movePointer;
    if (pointer == null) return;
    _movePointer = null;
    GestureBinding.instance.pointerRouter.removeRoute(pointer, _handleMove);
  }

  @override
  void dispose() {
    _stopMove();
    super.dispose();
  }
}
