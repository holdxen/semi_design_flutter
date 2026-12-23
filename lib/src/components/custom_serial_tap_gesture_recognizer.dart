import 'package:flutter/gestures.dart';

/// Non-eager serial taps, using the native tap arena lifecycle.
/// Configure primary callbacks with configurePrimary; secondary and tertiary
/// callbacks are inherited unchanged.
class CustomSerialTapGestureRecognizer extends TapGestureRecognizer {
  CustomSerialTapGestureRecognizer({
    super.debugOwner,
    super.supportedDevices,
    super.allowedButtonsFilter,
  });

  Duration serialTapTimeout = kDoubleTapTimeout;
  Duration serialTapMinTime = Duration.zero;
  double serialTapSlop = kDoubleTapSlop;

  CustomGestureSerialTapDownCallback? onSerialTapDown;
  CustomGestureSerialTapUpCallback? onSerialTapUp;
  CustomGestureSerialTapCancelCallback? onSerialTapCancel;

  PointerDownEvent? _lastDown;
  PointerUpEvent? _lastUp;
  int _count = 0;
  int? _pendingPointer;
  int _pendingCount = 0;
  bool _disposed = false;

  bool get _serialEnabled =>
      onSerialTapDown != null ||
      onSerialTapUp != null ||
      onSerialTapCancel != null;

  // Preserve the native callback and native pointer filters. The no-op
  // merely enables primary recognition when only serial callbacks exist.
  void configurePrimary({
    GestureTapCallback? tap,
    GestureTapDownCallback? down,
    GestureTapUpCallback? up,
    GestureTapCancelCallback? cancel,
  }) {
    onTap = tap ?? (_serialEnabled ? _noop : null);
    onTapDown = down;
    onTapUp = up;
    onTapCancel = cancel;
    if (!_serialEnabled) resetSeries();
  }

  static void _noop() {}

  void resetSeries() {
    _lastDown = null;
    _lastUp = null;
    _count = 0;
  }

  int _nextCount(PointerDownEvent down) {
    final lastDown = _lastDown;
    final lastUp = _lastUp;
    if (lastDown == null || lastUp == null) return 1;
    final gap = down.timeStamp - lastUp.timeStamp;
    if (gap.isNegative ||
        gap > serialTapTimeout ||
        gap < serialTapMinTime ||
        down.device != lastDown.device ||
        down.kind != lastDown.kind ||
        down.buttons != lastDown.buttons ||
        (down.position - lastDown.position).distance > serialTapSlop) {
      return 1;
    }
    return _count + 1;
  }

  @override
  void handleTapDown({required PointerDownEvent down}) {
    final primary = down.buttons == kPrimaryButton;
    if (primary && _serialEnabled) {
      _pendingPointer = down.pointer;
      _pendingCount = _nextCount(down);
    }
    super.handleTapDown(down: down);
    final callback = onSerialTapDown;
    if (!_disposed &&
        primary &&
        _pendingPointer == down.pointer &&
        callback != null) {
      final details = CustomSerialTapDownDetails(
        count: _pendingCount,
        globalPosition: down.position,
        localPosition: down.localPosition,
        kind: down.kind,
      );
      invokeCallback<void>('onSerialTapDown', () => callback(details));
    }
  }

  @override
  void handleTapUp({
    required PointerDownEvent down,
    required PointerUpEvent up,
  }) {
    if (down.buttons != kPrimaryButton || !_serialEnabled) {
      super.handleTapUp(down: down, up: up);
      return;
    }
    final count = _pendingPointer == down.pointer
        ? _pendingCount
        : _nextCount(down);
    _lastDown = down;
    _lastUp = up;
    _count = count;
    _pendingPointer = null;
    _pendingCount = 0;
    // Native onTapUp and onTap run first.
    super.handleTapUp(down: down, up: up);
    final callback = onSerialTapUp;
    if (!_disposed && callback != null) {
      final details = CustomSerialTapUpDetails(
        count: count,
        globalPosition: up.position,
        localPosition: up.localPosition,
        kind: up.kind,
      );
      invokeCallback<void>('onSerialTapUp', () => callback(details));
    }
  }

  @override
  void handleTapCancel({
    required PointerDownEvent down,
    PointerCancelEvent? cancel,
    required String reason,
  }) {
    final notify =
        down.buttons == kPrimaryButton && _pendingPointer == down.pointer;
    final count = _pendingCount;
    if (down.buttons == kPrimaryButton) {
      resetSeries();
      _pendingPointer = null;
      _pendingCount = 0;
    }
    super.handleTapCancel(down: down, cancel: cancel, reason: reason);
    final callback = onSerialTapCancel;
    if (!_disposed && notify && callback != null) {
      invokeCallback<void>(
        'onSerialTapCancel',
        () => callback(CustomSerialTapCancelDetails(count: count)),
      );
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == primaryPointer) resetSeries();
    super.rejectGesture(pointer);
  }

  @override
  void dispose() {
    _disposed = true;
    resetSeries();
    _pendingPointer = null;
    super.dispose();
  }

  @override
  String get debugDescription => 'custom serial tap';
}

typedef CustomGestureSerialTapDownCallback = void Function(
  CustomSerialTapDownDetails,
);
typedef CustomGestureSerialTapUpCallback = void Function(
  CustomSerialTapUpDetails,
);
typedef CustomGestureSerialTapCancelCallback = void Function(
  CustomSerialTapCancelDetails,
);

class CustomSerialTapDownDetails {
  const CustomSerialTapDownDetails({
    required this.count,
    required this.globalPosition,
    required this.localPosition,
    required this.kind,
  });
  final int count;
  final Offset globalPosition;
  final Offset localPosition;
  final PointerDeviceKind kind;
}

class CustomSerialTapUpDetails {
  const CustomSerialTapUpDetails({
    required this.count,
    required this.globalPosition,
    required this.localPosition,
    required this.kind,
  });
  final int count;
  final Offset globalPosition;
  final Offset localPosition;
  final PointerDeviceKind kind;
}

class CustomSerialTapCancelDetails {
  const CustomSerialTapCancelDetails({required this.count});
  final int count;
}
