import 'package:flutter/widgets.dart';

class MaskAnimation extends StatefulWidget {
  const MaskAnimation({
    super.key,
    required this.controller,
    required this.maskWidget,
    required this.maskColor,
    required this.usePenetrate,
    this.curve = Curves.linear,
  });

  final AnimationController controller;

  final Widget? maskWidget;

  final Color maskColor;

  final bool usePenetrate;

  /// Fade curve. Both directions apply the curve like a CSS animation:
  /// forward follows [curve], reverse plays `1 - curve(1 - t)` so an
  /// ease-out curve also fades out fast at the start.
  final Curve curve;

  @override
  State<MaskAnimation> createState() => _MaskAnimationState();
}

class _MaskAnimationState extends State<MaskAnimation> {
  @override
  Widget build(BuildContext context) {
    final mask = (widget.maskWidget != null && !widget.usePenetrate)
        ? widget.maskWidget!
        : Container(color: widget.usePenetrate ? null : widget.maskColor);
    return AnimatedBuilder(
      animation: widget.controller,
      child: mask,
      builder: (context, child) {
        final value = widget.controller.value.clamp(0.0, 1.0);
        final reverse = widget.controller.status == AnimationStatus.reverse;
        final opacity = reverse
            ? 1.0 - widget.curve.transform(1.0 - value)
            : widget.curve.transform(value);
        return Opacity(opacity: opacity.clamp(0.0, 1.0), child: child);
      },
    );
  }
}
