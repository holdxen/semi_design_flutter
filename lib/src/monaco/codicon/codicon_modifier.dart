import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show IconData;

import 'codicon_data.dart';

/// Opacity applied by the upstream `.codicon-modifier-disabled` class.
const double codiconDisabledOpacity = 0.4;

/// Opacity applied by the upstream `.codicon-wrench-subaction` class.
const double codiconWrenchSubactionOpacity = 0.5;

/// Duration of the upstream `codicon-spin` keyframe animation.
const Duration codiconSpinDuration = Duration(milliseconds: 1500);

/// Number of steps of the upstream `codicon-spin` timing function
/// (`steps(30)`).
const int codiconSpinSteps = 30;

/// Immutable description of the visual modifiers that can be applied to a
/// [CodiconIcon].
///
/// The defaults mirror upstream `codicon-modifiers.css`:
///
/// * `spin`: `animation: codicon-spin 1.5s steps(30) infinite` (one full turn
///   per 1.5s, quantized to 30 steps);
/// * `disabled`: `opacity: 0.4` (`.codicon-modifier-disabled`);
/// * `wrenchSubaction`: `opacity: 0.5` (`.codicon-wrench-subaction`).
///
/// `rotation` (in degrees) is the equivalent of the rotation used for
/// `tree-item-expanded` / `tree-item-collapsed` in VS Code; it is applied as a
/// static transform, so callers can animate it themselves with
/// `TweenAnimationBuilder`/`AnimatedRotation` when needed.
///
/// `respectDefaultSpin` controls the upstream rule that `.codicon-loading`
/// spins even without `.codicon-modifier-spin`. Set it to `false` to keep
/// `loading` still unless `spin: true` is passed explicitly.
@immutable
class CodiconModifier {
  const CodiconModifier({
    this.spin = false,
    this.spinDuration = codiconSpinDuration,
    this.spinSteps = codiconSpinSteps,
    this.rotation = 0.0,
    this.disabled = false,
    this.wrenchSubaction = false,
    this.opacity,
    this.respectDefaultSpin = true,
  }) : assert(spinSteps > 0, 'spinSteps must be positive');

  /// Explicitly spins the icon (`codicon-modifier-spin`).
  const CodiconModifier.spin({
    this.spinDuration = codiconSpinDuration,
    this.spinSteps = codiconSpinSteps,
    this.rotation = 0.0,
    this.disabled = false,
    this.wrenchSubaction = false,
    this.opacity,
    this.respectDefaultSpin = true,
  }) : spin = true,
       assert(spinSteps > 0, 'spinSteps must be positive');

  /// Applies the disabled opacity (`0.4`) unless [opacity] overrides it.
  const CodiconModifier.disabled({
    this.spinDuration = codiconSpinDuration,
    this.spinSteps = codiconSpinSteps,
    this.rotation = 0.0,
    this.wrenchSubaction = false,
    this.opacity,
    this.respectDefaultSpin = true,
  }) : spin = false,
       disabled = true,
       assert(spinSteps > 0, 'spinSteps must be positive');

  /// Applies the wrench-subaction opacity (`0.5`) unless [opacity] overrides it.
  const CodiconModifier.wrenchSubaction({
    this.spin = false,
    this.spinDuration = codiconSpinDuration,
    this.spinSteps = codiconSpinSteps,
    this.rotation = 0.0,
    this.disabled = false,
    this.opacity,
    this.respectDefaultSpin = true,
  }) : wrenchSubaction = true,
       assert(spinSteps > 0, 'spinSteps must be positive');

  /// Rotates the icon by [rotation] degrees (positive = clockwise).
  const CodiconModifier.rotate(
    this.rotation, {
    this.spin = false,
    this.spinDuration = codiconSpinDuration,
    this.spinSteps = codiconSpinSteps,
    this.disabled = false,
    this.wrenchSubaction = false,
    this.opacity,
    this.respectDefaultSpin = true,
  }) : assert(spinSteps > 0, 'spinSteps must be positive');

  /// No modifiers; icons that spin by default (for example `loading`) still
  /// spin because [respectDefaultSpin] is `true`.
  static const CodiconModifier none = CodiconModifier();

  /// Whether the icon spins explicitly (`codicon-modifier-spin`).
  final bool spin;

  /// Duration of one full spin turn.
  final Duration spinDuration;

  /// Number of discrete steps per spin turn (`steps(30)` upstream).
  final int spinSteps;

  /// Static rotation in degrees, applied on top of the spin animation.
  final double rotation;

  /// Whether the disabled opacity (`0.4`) applies.
  final bool disabled;

  /// Whether the wrench-subaction opacity (`0.5`) applies.
  final bool wrenchSubaction;

  /// Explicit opacity override. When non-null it wins over [disabled] and
  /// [wrenchSubaction].
  final double? opacity;

  /// Whether the upstream default-spin rule for `loading` is respected.
  final bool respectDefaultSpin;

  /// The rotation in radians for `Transform.rotate`.
  double get rotationRadians => rotation * math.pi / 180.0;

  /// The opacity that should be rendered for this modifier.
  ///
  /// Precedence mirrors the cascade in `codicon-modifiers.css`, where
  /// `.codicon-modifier-disabled` (0.4) is declared after
  /// `.codicon-wrench-subaction` (0.5): explicit [opacity], then [disabled],
  /// then [wrenchSubaction], then fully opaque.
  double get effectiveOpacity {
    if (opacity != null) {
      assert(
        opacity! >= 0.0 && opacity! <= 1.0,
        'opacity must be between 0 and 1',
      );
      return opacity!;
    }
    if (disabled) {
      return codiconDisabledOpacity;
    }
    if (wrenchSubaction) {
      return codiconWrenchSubactionOpacity;
    }
    return 1.0;
  }

  /// Whether [icon] should spin with this modifier.
  ///
  /// True when [spin] is set, or when [respectDefaultSpin] is true and [icon]
  /// is the default-spinning `loading` glyph.
  bool shouldSpin(IconData? icon) {
    if (spin) {
      return true;
    }
    return respectDefaultSpin && icon != null && Codicon.isDefaultSpin(icon);
  }

  /// Returns a copy with the given fields replaced.
  CodiconModifier copyWith({
    bool? spin,
    Duration? spinDuration,
    int? spinSteps,
    double? rotation,
    bool? disabled,
    bool? wrenchSubaction,
    double? opacity,
    bool? respectDefaultSpin,
  }) {
    return CodiconModifier(
      spin: spin ?? this.spin,
      spinDuration: spinDuration ?? this.spinDuration,
      spinSteps: spinSteps ?? this.spinSteps,
      rotation: rotation ?? this.rotation,
      disabled: disabled ?? this.disabled,
      wrenchSubaction: wrenchSubaction ?? this.wrenchSubaction,
      opacity: opacity ?? this.opacity,
      respectDefaultSpin: respectDefaultSpin ?? this.respectDefaultSpin,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is CodiconModifier &&
        other.spin == spin &&
        other.spinDuration == spinDuration &&
        other.spinSteps == spinSteps &&
        other.rotation == rotation &&
        other.disabled == disabled &&
        other.wrenchSubaction == wrenchSubaction &&
        other.opacity == opacity &&
        other.respectDefaultSpin == respectDefaultSpin;
  }

  @override
  int get hashCode => Object.hash(
    spin,
    spinDuration,
    spinSteps,
    rotation,
    disabled,
    wrenchSubaction,
    opacity,
    respectDefaultSpin,
  );

  @override
  String toString() {
    final List<String> flags = <String>[
      if (spin) 'spin',
      if (disabled) 'disabled',
      if (wrenchSubaction) 'wrenchSubaction',
      if (rotation != 0.0) 'rotation: $rotation',
      if (opacity != null) 'opacity: $opacity',
      if (!respectDefaultSpin) 'respectDefaultSpin: false',
      if (spin &&
          (spinDuration != codiconSpinDuration ||
              spinSteps != codiconSpinSteps))
        'spinDuration: $spinDuration, spinSteps: $spinSteps',
    ];
    return 'CodiconModifier(${flags.join(', ')})';
  }
}
