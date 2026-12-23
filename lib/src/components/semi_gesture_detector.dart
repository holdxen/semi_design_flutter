import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Shared gesture entry point for Semi components.
///
/// By default this forwards every parameter to Flutter's [GestureDetector],
/// including gesture competition, hover gestures, and semantics. When
/// [immediateTap] is true and both [onTap] and [onDoubleTap] are present,
/// a successful first tap calls [onTap] on release without waiting out the
/// double-tap window. A successful double tap calls [onDoubleTap] after the
/// second release and does not call [onTap] for that second tap.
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
    this.immediateTap = false,
  });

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

  /// Calls [onTap] as soon as the first tap wins, without waiting to rule out
  /// a double tap. Only affects primary clicks when both callbacks are set.
  final bool immediateTap;

  @override
  Widget build(BuildContext context) {
    final detector = GestureDetector(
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
    if (!immediateTap || onTap == null || onDoubleTap == null) return detector;
    return _withImmediateTap(context, detector);
  }

  Widget _withImmediateTap(
    BuildContext context,
    GestureDetector flutterDetector,
  ) {
    // Keep the SDK's secondary/tertiary tap and non-tap recognizers intact.
    final raw = flutterDetector.build(context) as RawGestureDetector;
    final gestures = Map<Type, GestureRecognizerFactory>.of(raw.gestures)
      ..remove(TapGestureRecognizer)
      ..remove(DoubleTapGestureRecognizer);
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    gestures[TapGestureRecognizer] =
        GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(
            debugOwner: this,
            allowedButtonsFilter: (buttons) => true,
          ),
          (recognizer) => recognizer
            ..gestureSettings = gestureSettings
            ..supportedDevices = supportedDevices
            ..onTapDown = null
            ..onTapUp = null
            ..onTapMove = null
            ..onTapCancel = null
            ..onSecondaryTap = onSecondaryTap
            ..onSecondaryTapDown = onSecondaryTapDown
            ..onSecondaryTapUp = onSecondaryTapUp
            ..onSecondaryTapCancel = onSecondaryTapCancel
            ..onTertiaryTapDown = onTertiaryTapDown
            ..onTertiaryTapUp = onTertiaryTapUp
            ..onTertiaryTapCancel = onTertiaryTapCancel,
        );
    gestures[_ImmediateTapRecognizer] =
        GestureRecognizerFactoryWithHandlers<_ImmediateTapRecognizer>(
          () => _ImmediateTapRecognizer(debugOwner: this),
          (recognizer) => recognizer
            ..gestureSettings = gestureSettings
            ..supportedDevices = supportedDevices
            ..onFirstDown = onTapDown
            ..onFirstUp = onTapUp
            ..onFirstCancel = onTapCancel
            ..onFirst = onTap
            ..onDoubleDown = onDoubleTapDown
            ..onDouble = onDoubleTap
            ..onDoubleCancel = onDoubleTapCancel,
        );
    final detector = RawGestureDetector(
      behavior: raw.behavior,
      excludeFromSemantics: raw.excludeFromSemantics,
      gestures: gestures,
      child: raw.child,
    );
    // RawGestureDetector's default delegate only exposes regular taps.
    if (excludeFromSemantics) return detector;
    return Semantics(onTap: onTap, child: detector);
  }
}

/// Ordinary tap arena rules; counts taps locally so the first tap is not
/// delayed and a nested tappable child still wins over this parent.
class _ImmediateTapRecognizer extends TapGestureRecognizer {
  _ImmediateTapRecognizer({super.debugOwner})
    : super(allowedButtonsFilter: (buttons) => buttons == kPrimaryButton);

  GestureTapDownCallback? onFirstDown;
  GestureTapUpCallback? onFirstUp;
  GestureTapCancelCallback? onFirstCancel;
  GestureTapCallback? onFirst;
  GestureTapDownCallback? onDoubleDown;
  GestureTapCallback? onDouble;
  GestureTapCancelCallback? onDoubleCancel;

  Offset? _firstPosition;
  Timer? _minTimer;
  Timer? _doubleTimer;
  bool _second = false;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      event.buttons == kPrimaryButton &&
      (onFirstDown != null ||
          onFirst != null ||
          onFirstUp != null ||
          onFirstCancel != null ||
          onDoubleDown != null ||
          onDouble != null ||
          onDoubleCancel != null);

  @override
  void handleTapDown({required PointerDownEvent down}) {
    super.handleTapDown(down: down);
    if (_second) {
      if (onDoubleDown != null) {
        invokeCallback<void>('onDoubleTapDown', () {
          onDoubleDown!(
            TapDownDetails(
              globalPosition: down.position,
              localPosition: down.localPosition,
              kind: down.kind,
            ),
          );
        });
      }
      return;
    }
    if (_firstPosition != null) {
      final within =
          (down.position - _firstPosition!).distance <= kDoubleTapSlop;
      if (within && _minTimer == null && _doubleTimer != null) {
        _second = true;
        if (onDoubleDown != null) {
          invokeCallback<void>('onDoubleTapDown', () {
            onDoubleDown!(
              TapDownDetails(
                globalPosition: down.position,
                localPosition: down.localPosition,
                kind: down.kind,
              ),
            );
          });
        }
        return;
      }
      // Out of bounds, too soon, or past the window: start a new pair.
      _resetFirst();
    }
    _firstPosition = down.position;
    if (onFirstDown != null) {
      invokeCallback<void>('onTapDown', () {
        onFirstDown!(
          TapDownDetails(
            globalPosition: down.position,
            localPosition: down.localPosition,
            kind: down.kind,
          ),
        );
      });
    }
  }

  @override
  void handleTapUp({
    required PointerDownEvent down,
    required PointerUpEvent up,
  }) {
    super.handleTapUp(down: down, up: up);
    final details = TapUpDetails(
      kind: up.kind,
      globalPosition: up.position,
      localPosition: up.localPosition,
    );
    if (_second) {
      _second = false;
      _resetFirst();
      if (onFirstUp != null) {
        invokeCallback<void>('onTapUp', () {
          onFirstUp!.call(details);
        });
      }
      if (onFirst != null) {
        invokeCallback<void>('onTap', () {
          onFirst!.call();
        });
      }
      if (onDouble != null) {
        invokeCallback<void>('onDoubleTap', () {
          onDouble!.call();
        });
      }
      return;
    }
    _firstPosition = up.position;
    _minTimer = Timer(kDoubleTapMinTime, () {
      _minTimer = null;
    });
    _doubleTimer = Timer(kDoubleTapTimeout, _resetFirst);
    if (onFirstUp != null) {
      invokeCallback<void>('onTapUp', () {
        onFirstUp!.call(details);
      });
    }
    if (onFirst != null) {
      invokeCallback<void>('onTap', () {
        onFirst!.call();
      });
    }
  }

  @override
  void handleTapCancel({
    required PointerDownEvent down,
    PointerCancelEvent? cancel,
    required String reason,
  }) {
    final second = _second;
    super.handleTapCancel(down: down, cancel: cancel, reason: reason);
    _second = false;
    _resetFirst();
    if (second) {
      if (onDoubleCancel != null) {
        invokeCallback<void>('onDoubleTapCancel', () {
          onDoubleCancel!.call();
        });
      }
    } else if (onFirstCancel != null) {
      invokeCallback<void>('onTapCancel', () {
        onFirstCancel!.call();
      });
    }
  }

  void _resetFirst() {
    _minTimer?.cancel();
    _minTimer = null;
    _doubleTimer?.cancel();
    _doubleTimer = null;
    _firstPosition = null;
  }

  @override
  void dispose() {
    _resetFirst();
    super.dispose();
  }
}
