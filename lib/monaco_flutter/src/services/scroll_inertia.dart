import 'dart:math' as math;

/// A small, testable scroll-inertia model (friction decay).
///
/// [advance] returns the scroll delta (logical pixels) for a time step; the
/// velocity decays geometrically until it falls below [minVelocity].
class ScrollInertia {
  ScrollInertia({
    required this._velocity,
    this.friction = 0.94,
    this.minVelocity = 10,
  });

  final double friction;
  final double minVelocity;
  double _velocity;

  double get velocity => _velocity;
  bool get done => _velocity == 0;

  /// Advances [dtSeconds] and returns the scroll delta in logical pixels.
  double advance(double dtSeconds) {
    if (dtSeconds <= 0 || done) return 0;
    final double delta = _velocity * dtSeconds;
    _velocity *= math.pow(friction, dtSeconds * 60);
    if (_velocity.abs() < minVelocity) _velocity = 0;
    return delta;
  }
}