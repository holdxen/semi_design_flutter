import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'codicon_data.dart';
import 'codicon_modifier.dart';

/// Flutter icon widget for the codicon icon font.
///
/// This is the codicon equivalent of Flutter's [Icon]: it renders a single
/// glyph from [icon] and supports the same optional [size], [color] and
/// [semanticLabel] properties (including inheriting from the ambient
/// [IconTheme] when `color`/`size` are null).
///
/// Use [CodiconIcon] with a constant such as `Codicon.add`, or use
/// [CodiconIcon.byName] to look up an upstream name (for example
/// `CodiconIcon.byName('fold')`).
///
/// ```dart
/// CodiconIcon(Codicon.gear, size: 16, modifier: CodiconModifier.spin())
/// CodiconIcon.byName('chevron-down', modifier: CodiconModifier.rotate(90))
/// ```
///
/// Unknown names resolve to `null` in `Codicon.byName`. The same is true for
/// VS Code HEAD names that have no glyph in the bundled font (for example
/// `compare`): the mapping deliberately omits them to avoid tofu (see
/// `Codicon.unavailableNames`). In either case (or when [icon] is null) the
/// widget does not throw: it renders [fallback] when one is supplied, otherwise
/// an empty square of the resolved size. This keeps a missing icon from
/// breaking a toolbar or breadcrumb row.
///
/// Modifiers ([CodiconModifier]) cover the upstream `codicon-modifiers.css`
/// rules: spin animation (`sync`/`gear` with `codicon-modifier-spin`, and
/// `loading` by default), disabled opacity (`0.4`), wrench-subaction opacity
/// (`0.5`), plus a static rotation angle and an explicit opacity override.
class CodiconIcon extends StatefulWidget {
  /// Renders [icon] with the codicon font.
  ///
  /// [icon] is nullable so that callers can pass `Codicon.byName(name)`
  /// directly; a null value renders [fallback] (or an empty square).
  const CodiconIcon(
    this.icon, {
    super.key,
    this.size = codiconDefaultSize,
    this.color,
    this.semanticLabel,
    this.modifier = CodiconModifier.none,
    this.fallback,
  });

  /// Renders the codicon with the upstream [name], for example `'add'`.
  ///
  /// Unknown names behave like `Codicon.byName(name) == null`: [fallback] is
  /// rendered, or an empty square when no fallback is provided.
  CodiconIcon.byName(
    String name, {
    Key? key,
    double? size = codiconDefaultSize,
    Color? color,
    String? semanticLabel,
    CodiconModifier modifier = CodiconModifier.none,
    Widget? fallback,
  }) : this(
         Codicon.byName(name),
         key: key,
         size: size,
         color: color,
         semanticLabel: semanticLabel,
         modifier: modifier,
         fallback: fallback,
       );

  /// The icon data to render. `null` renders [fallback] (or an empty square).
  final IconData? icon;

  /// Logical size in pixels. Defaults to 16 (upstream `16px/1`); pass `null`
  /// to inherit the ambient [IconTheme] size.
  final double? size;

  /// Icon color. Pass `null` to inherit the ambient [IconTheme] color.
  final Color? color;

  /// Optional semantic label for accessibility.
  final String? semanticLabel;

  /// Visual modifiers: spin, rotation, disabled/subaction opacity.
  final CodiconModifier modifier;

  /// Widget rendered when [icon] is null (unknown icon name). Defaults to an
  /// empty square of the resolved icon size.
  final Widget? fallback;

  @override
  State<CodiconIcon> createState() => _CodiconIconState();
}

class _CodiconIconState extends State<CodiconIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    assert(
      widget.modifier.spinDuration > Duration.zero,
      'spinDuration must be positive',
    );
    _spinController = AnimationController(
      vsync: this,
      duration: widget.modifier.spinDuration,
    );
    _syncSpin();
  }

  @override
  void didUpdateWidget(CodiconIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(
      widget.modifier.spinDuration > Duration.zero,
      'spinDuration must be positive',
    );
    final bool durationChanged =
        widget.modifier.spinDuration != oldWidget.modifier.spinDuration;
    _spinController.duration = widget.modifier.spinDuration;
    if (durationChanged && _spinController.isAnimating) {
      // AnimationController.repeat() captures the period when it starts, so a
      // changed spinDuration needs a fresh simulation.
      _spinController
        ..stop()
        ..value = 0.0;
    }
    _syncSpin();
  }

  void _syncSpin() {
    final IconData? icon = widget.icon;
    if (icon != null && widget.modifier.shouldSpin(icon)) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else {
      _spinController
        ..stop()
        ..value = 0.0;
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final IconData? icon = widget.icon;
    if (icon == null) {
      final double resolvedSize =
          widget.size ?? IconTheme.of(context).size ?? codiconDefaultSize;
      final Widget placeholder =
          widget.fallback ??
          SizedBox(width: resolvedSize, height: resolvedSize);
      final String? label = widget.semanticLabel;
      if (label == null) {
        return placeholder;
      }
      return Semantics(label: label, child: placeholder);
    }

    final bool spinning = widget.modifier.shouldSpin(icon);
    final double opacity = widget.modifier.effectiveOpacity;

    Widget result = Icon(
      icon,
      size: widget.size,
      color: widget.color,
      semanticLabel: widget.semanticLabel,
    );

    if (spinning) {
      final int steps = widget.modifier.spinSteps;
      result = AnimatedBuilder(
        animation: _spinController,
        child: result,
        builder: (BuildContext context, Widget? child) {
          // Quantize to `steps` per turn, mirroring CSS steps(30).
          final double turns = (_spinController.value * steps).floor() / steps;
          return Transform.rotate(angle: turns * 2.0 * math.pi, child: child);
        },
      );
    }

    final double rotationRadians = widget.modifier.rotationRadians;
    if (rotationRadians != 0.0) {
      result = Transform.rotate(angle: rotationRadians, child: result);
    }

    if (opacity != 1.0) {
      result = Opacity(opacity: opacity, child: result);
    }

    return result;
  }
}
