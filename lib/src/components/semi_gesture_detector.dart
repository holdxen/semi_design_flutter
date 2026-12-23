import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Shared gesture entry point for Semi components.
///
/// The default constructor preserves Flutter's [GestureDetector] behavior.
/// Use [SemiGestureDetector.serialTap] when the first tap must take effect
/// immediately even if it is followed by a double tap.
class SemiGestureDetector extends GestureDetector {
  SemiGestureDetector({
    super.key,
    super.child,
    super.onTapDown,
    super.onTapUp,
    super.onTap,
    super.onTapMove,
    super.onTapCancel,
    super.onSecondaryTap,
    super.onSecondaryTapDown,
    super.onSecondaryTapUp,
    super.onSecondaryTapCancel,
    super.onTertiaryTapDown,
    super.onTertiaryTapUp,
    super.onTertiaryTapCancel,
    super.onDoubleTapDown,
    super.onDoubleTap,
    super.onDoubleTapCancel,
    super.onLongPressDown,
    super.onLongPressCancel,
    super.onLongPress,
    super.onLongPressStart,
    super.onLongPressMoveUpdate,
    super.onLongPressUp,
    super.onLongPressEnd,
    super.onSecondaryLongPressDown,
    super.onSecondaryLongPressCancel,
    super.onSecondaryLongPress,
    super.onSecondaryLongPressStart,
    super.onSecondaryLongPressMoveUpdate,
    super.onSecondaryLongPressUp,
    super.onSecondaryLongPressEnd,
    super.onTertiaryLongPressDown,
    super.onTertiaryLongPressCancel,
    super.onTertiaryLongPress,
    super.onTertiaryLongPressStart,
    super.onTertiaryLongPressMoveUpdate,
    super.onTertiaryLongPressUp,
    super.onTertiaryLongPressEnd,
    super.onVerticalDragDown,
    super.onVerticalDragStart,
    super.onVerticalDragUpdate,
    super.onVerticalDragEnd,
    super.onVerticalDragCancel,
    super.onHorizontalDragDown,
    super.onHorizontalDragStart,
    super.onHorizontalDragUpdate,
    super.onHorizontalDragEnd,
    super.onHorizontalDragCancel,
    super.onForcePressStart,
    super.onForcePressPeak,
    super.onForcePressUpdate,
    super.onForcePressEnd,
    super.onPanDown,
    super.onPanStart,
    super.onPanUpdate,
    super.onPanEnd,
    super.onPanCancel,
    super.onScaleStart,
    super.onScaleUpdate,
    super.onScaleEnd,
    super.behavior,
    super.excludeFromSemantics,
    super.dragStartBehavior,
    super.trackpadScrollCausesScale,
    super.trackpadScrollToScaleFactor,
    super.supportedDevices,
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
  SemiGestureDetector.serialTap({
    super.key,
    super.child,
    super.onTapDown,
    super.onTapUp,
    super.onTap,
    super.onTapMove,
    super.onTapCancel,
    super.onSecondaryTap,
    super.onSecondaryTapDown,
    super.onSecondaryTapUp,
    super.onSecondaryTapCancel,
    super.onTertiaryTapDown,
    super.onTertiaryTapUp,
    super.onTertiaryTapCancel,
    super.onDoubleTapDown,
    super.onDoubleTap,
    super.onDoubleTapCancel,
    super.onLongPressDown,
    super.onLongPressCancel,
    super.onLongPress,
    super.onLongPressStart,
    super.onLongPressMoveUpdate,
    super.onLongPressUp,
    super.onLongPressEnd,
    super.onSecondaryLongPressDown,
    super.onSecondaryLongPressCancel,
    super.onSecondaryLongPress,
    super.onSecondaryLongPressStart,
    super.onSecondaryLongPressMoveUpdate,
    super.onSecondaryLongPressUp,
    super.onSecondaryLongPressEnd,
    super.onTertiaryLongPressDown,
    super.onTertiaryLongPressCancel,
    super.onTertiaryLongPress,
    super.onTertiaryLongPressStart,
    super.onTertiaryLongPressMoveUpdate,
    super.onTertiaryLongPressUp,
    super.onTertiaryLongPressEnd,
    super.onVerticalDragDown,
    super.onVerticalDragStart,
    super.onVerticalDragUpdate,
    super.onVerticalDragEnd,
    super.onVerticalDragCancel,
    super.onHorizontalDragDown,
    super.onHorizontalDragStart,
    super.onHorizontalDragUpdate,
    super.onHorizontalDragEnd,
    super.onHorizontalDragCancel,
    super.onForcePressStart,
    super.onForcePressPeak,
    super.onForcePressUpdate,
    super.onForcePressEnd,
    super.onPanDown,
    super.onPanStart,
    super.onPanUpdate,
    super.onPanEnd,
    super.onPanCancel,
    super.onScaleStart,
    super.onScaleUpdate,
    super.onScaleEnd,
    super.behavior,
    super.excludeFromSemantics,
    super.dragStartBehavior,
    super.trackpadScrollCausesScale,
    super.trackpadScrollToScaleFactor,
    super.supportedDevices,
    this.tapFilter,
  }) : _serialTap = true;

  final bool _serialTap;

  /// Returns whether the tap recognizers may track a pointer from this region.
  final bool Function(PointerDownEvent)? tapFilter;

  @override
  Widget build(BuildContext context) {
    final base = super.build(context);
    if (!_serialTap) return base;

    // Keep the SDK's recognizer factories for non-tap gestures, including
    // their MediaQuery, semantics, and scroll configuration handling.
    final raw = base as RawGestureDetector;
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
