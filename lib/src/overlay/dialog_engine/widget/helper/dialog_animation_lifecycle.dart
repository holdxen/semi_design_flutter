import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../config/enum_config.dart';
import '../../data/base_controller.dart';
import '../../helper/dialog_proxy.dart';

class DialogAnimationLifecycle {
  DialogAnimationLifecycle({
    required TickerProvider vsync,
    required Duration duration,
    Duration? maskDuration,
  }) : maskController = AnimationController(
         vsync: vsync,
         duration: maskDuration ?? duration,
       ),
       bodyController = AnimationController(vsync: vsync, duration: duration) {
    unawaited(maskController.forward());
    unawaited(bodyController.forward());
  }

  final AnimationController maskController;
  final AnimationController bodyController;

  void restart(Duration duration, {Duration? maskDuration}) {
    maskController.duration = maskDuration ?? duration;
    bodyController.duration = duration;
    bodyController.value = 0;
    unawaited(bodyController.forward());
  }

  Future<void> dismiss(
    Duration duration, {
    Duration? maskDuration,
    VoidCallback? onDismiss,
  }) async {
    final maskTime = maskDuration ?? duration;
    maskController.duration = maskTime;
    bodyController.duration = duration;
    unawaited(maskController.reverse());
    unawaited(bodyController.reverse());
    onDismiss?.call();
    await Future<void>.delayed(maskTime > duration ? maskTime : duration);
  }

  void dispose() {
    maskController.dispose();
    bodyController.dispose();
  }
}

Duration resolveOpenAnimationDuration({
  required Duration animationTime,
  required bool useAnimation,
  required List<SmartNonAnimationType> nonAnimationTypes,
}) {
  if (!useAnimation ||
      nonAnimationTypes.contains(
        SmartNonAnimationType.openDialog_nonAnimation,
      )) {
    return Duration.zero;
  }
  return animationTime;
}

Duration resolveDismissAnimationDuration({
  required Duration animationTime,
  required bool useAnimation,
  required List<SmartNonAnimationType> nonAnimationTypes,
  required BaseController controller,
  required CloseType closeType,
}) {
  if (!useAnimation) {
    return Duration.zero;
  }
  for (final dismissType in nonAnimationTypes) {
    if (controller.judgeDismissDialogType(closeType, dismissType)) {
      return Duration.zero;
    }
  }
  return animationTime;
}
