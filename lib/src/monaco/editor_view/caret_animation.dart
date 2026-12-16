// Caret blinking, ported from Monaco's CSS animations.
//
// Monaco does not drive the caret from JS: `viewCursors.css` declares four
// keyframes and toggles a class. The animations are:
//
//   monaco-cursor-smooth   0-20% opacity 1, 60-100% opacity 0
//   monaco-cursor-phase    0-20% opacity 1, 90-100% opacity 0
//   monaco-cursor-expand   0-20% scaleY 1, 80-100% scaleY 0
//
// each applied as `0.5s ease-in-out 0s 20 alternate` — i.e. 20 half-cycles, so a
// full blink period is 1s and the caret fades out and back in.
//
// This file reproduces that timing in Dart: [CaretAnimation] maps elapsed time to
// an opacity and a vertical scale, so the Flutter caret can be painted with the
// same visual behaviour without a CSS engine.

import 'dart:ui' show lerpDouble;

import 'editor_cursor_style.dart';

/// The timing constants from `viewCursors.css`.
abstract final class CaretAnimationTiming {
  /// `animation-duration: 0.5s`.
  static const Duration halfCycle = Duration(milliseconds: 500);

  /// `animation-iteration-count: 20` with `alternate`, so 20 half-cycles.
  static const int halfCycles = 20;

  /// One full on/off period.
  static const Duration period = Duration(
    milliseconds: 500 * 2,
  ); // two half-cycles per period

  /// Total run time before the animation settles (`0.5s * 20`).
  static const Duration total = Duration(milliseconds: 500 * 20);
}

/// The visual state of a caret at a point in time.
///
/// 1:1 with what the CSS keyframes produce: opacity for `smooth`/`phase`/`blink`,
/// and a vertical scale for `expand`.
class CaretFrame {
  const CaretFrame({this.opacity = 1.0, this.scaleY = 1.0});

  /// 0..1 — how much of the caret is visible.
  final double opacity;

  /// 0..1 — vertical scale about the caret's centre (for `expand`).
  final double scaleY;

  /// Nothing of the caret is painted.
  bool get isInvisible => opacity <= 0 || scaleY <= 0;

  @override
  bool operator ==(Object other) =>
      other is CaretFrame && other.opacity == opacity && other.scaleY == scaleY;

  @override
  int get hashCode => Object.hash(opacity, scaleY);

  @override
  String toString() =>
      'CaretFrame(opacity: ${opacity.toStringAsFixed(2)}, '
      'scaleY: ${scaleY.toStringAsFixed(2)})';
}

/// Computes the caret's visual state from elapsed time.
///
/// Usage: feed it `DateTime.now() - blinkEpoch` each frame and paint the returned
/// [CaretFrame]. The epoch resets whenever the user types (CSS: the class is
/// removed and re-added, restarting the animation), which is why the API is a
/// free function plus an explicit elapsed value rather than an object that keeps
/// its own clock.
abstract final class CaretAnimation {
  /// The caret's state [elapsed] into a blink cycle.
  ///
  /// [blinking] is the configured mode; [focused] hides the caret entirely when
  /// the editor is not focused (Monaco does this with a class, not an animation).
  static CaretFrame frameAt(
    Duration elapsed, {
    required EditorCursorBlinking blinking,
    bool focused = true,
  }) {
    if (!focused) return const CaretFrame(opacity: 0);
    if (blinking == EditorCursorBlinking.hidden) {
      return const CaretFrame(opacity: 0);
    }
    if (blinking == EditorCursorBlinking.solid) return const CaretFrame();

    // Monaco's animations run 20 half-cycles and then stop, leaving the caret in
    // whatever state the last half-cycle ended in. After that the caret is
    // simply shown (the CSS resolves to opacity 1 because the animation is not
    // `forwards`), so clamp the phase to 0 with full visibility.
    if (elapsed >= CaretAnimationTiming.total) {
      return const CaretFrame();
    }

    final int halfCycleIndex =
        elapsed.inMicroseconds ~/ CaretAnimationTiming.halfCycle.inMicroseconds;
    final double progress =
        (elapsed.inMicroseconds %
            CaretAnimationTiming.halfCycle.inMicroseconds) /
        CaretAnimationTiming.halfCycle.inMicroseconds;

    // `alternate` reverses every other iteration.
    final bool reversed = halfCycleIndex.isOdd;
    final double t = reversed ? 1 - progress : progress;

    // ease-in-out
    final double eased = _easeInOut(t);

    switch (blinking) {
      case EditorCursorBlinking.blink:
        // A hard on/off: visible during even half-cycles (the CSS `blink`
        // equivalent is `step-end` alternation, i.e. one second per state).
        return CaretFrame(opacity: halfCycleIndex.isEven ? 1 : 0);
      case EditorCursorBlinking.smooth:
        // 0-20% opacity 1, 60-100% opacity 0.
        return CaretFrame(opacity: _keyframeOpacity(eased, 0.2, 0.6));
      case EditorCursorBlinking.phase:
        // 0-20% opacity 1, 90-100% opacity 0.
        return CaretFrame(opacity: _keyframeOpacity(eased, 0.2, 0.9));
      case EditorCursorBlinking.expand:
        // 0-20% scaleY 1, 80-100% scaleY 0.
        return CaretFrame(scaleY: _keyframeScale(eased, 0.2, 0.8));
      case EditorCursorBlinking.solid:
        return const CaretFrame();
      case EditorCursorBlinking.hidden:
        return const CaretFrame(opacity: 0);
    }
  }

  /// Whether the caret is visible at [elapsed] (for the legacy boolean API).
  static bool isVisibleAt(
    Duration elapsed, {
    required EditorCursorBlinking blinking,
    bool focused = true,
  }) => !frameAt(elapsed, blinking: blinking, focused: focused).isInvisible;

  /// `cubic-bezier(0.42, 0, 0.58, 1)` — CSS `ease-in-out`.
  ///
  /// Solved numerically because the analytic form is a cubic and the cost of
  /// Newton's method here is lower than implementing the closed form.
  static double _easeInOut(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;

    // Newton-Raphson on x(u) = 3(1-u)²u·0.42 + 3(1-u)u²·0.58 + u³.
    double u = t;
    for (int i = 0; i < 8; i++) {
      final double oneMinusU = 1 - u;
      final double x =
          3 * oneMinusU * oneMinusU * u * 0.42 +
          3 * oneMinusU * u * u * 0.58 +
          u * u * u;
      final double dx =
          3 * oneMinusU * oneMinusU * 0.42 +
          6 * oneMinusU * u * (0.58 - 0.42) +
          3 * u * u * (1 - 0.58);
      if (dx.abs() < 1e-6) break;
      final double delta = (x - t) / dx;
      u -= delta;
      if (delta.abs() < 1e-6) break;
    }
    final double oneMinusU = 1 - u;
    return 3 * oneMinusU * oneMinusU * u * 0 +
        3 * oneMinusU * u * u * 1 +
        u * u * u;
  }

  /// A CSS keyframe that holds 1 until [fadeStart], then ramps to 0 at [fadeEnd].
  static double _keyframeOpacity(double t, double fadeStart, double fadeEnd) {
    if (t <= fadeStart) return 1;
    if (t >= fadeEnd) return 0;
    return lerpDouble(1, 0, (t - fadeStart) / (fadeEnd - fadeStart))!;
  }

  /// The `scaleY` variant of [_keyframeOpacity].
  static double _keyframeScale(double t, double start, double end) =>
      _keyframeOpacity(t, start, end);
}
