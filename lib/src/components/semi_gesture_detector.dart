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
  }) : _serialTap = false;

  /// Recognizes primary-button tap sequences using Flutter's
  /// [SerialTapGestureRecognizer]. Each odd tap calls [onTap] immediately;
  /// each even tap calls [onDoubleTap] instead. If [onDoubleTap] is null,
  /// every tap calls [onTap] using the standard Flutter tap recognizer.
  ///
  /// Use this only on the intended tap target. The serial recognizer can beat
  /// a nested ordinary tap recognizer, so keep independently tappable controls
  /// outside this region.
  SemiGestureDetector.serialTap({
    super.key,
    super.child,
    super.onTap,
    super.onDoubleTap,
    super.behavior,
    super.excludeFromSemantics,
    super.supportedDevices,
  }) : _serialTap = true;

  final bool _serialTap;

  @override
  Widget build(BuildContext context) {
    if (!_serialTap || onDoubleTap == null) return super.build(context);

    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    final detector = RawGestureDetector(
      behavior: behavior,
      excludeFromSemantics: true,
      gestures: <Type, GestureRecognizerFactory>{
        SerialTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
              () => SerialTapGestureRecognizer(
                debugOwner: this,
                supportedDevices: supportedDevices,
                allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
              ),
              (recognizer) {
                recognizer.gestureSettings = gestureSettings;
                recognizer.onSerialTapUp = (details) {
                  if (details.count.isOdd) {
                    onTap?.call();
                  } else {
                    onDoubleTap?.call();
                  }
                };
              },
            ),
      },
      child: child,
    );
    // RawGestureDetector's default delegate only exposes regular taps.
    if (excludeFromSemantics || onTap == null) return detector;
    return Semantics(onTap: onTap, child: detector);
  }
}
