import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/widgets.dart';

import '../theme/semi_scroll_bar_theme.dart';
import 'semi_scroll_bar.dart';

/// Wraps a component's internal scrollable, e.g. in a [SemiScrollArea].
///
/// Components that scroll internally (`SemiSelect`, `SemiTree`, `SemiTransfer`,
/// …) expose this as a `scrollWrap` parameter. The scrollable itself is built
/// inside the component, so this is the way to put something around it:
///
/// ```dart
/// SemiSelect(
///   scrollWrap: (scrollable, controller) =>
///       SemiScrollArea(controller: controller, child: scrollable),
///   // ...
/// )
/// ```
///
/// [scrollable] is the component's own scroll widget (`ListView`,
/// `SingleChildScrollView`, …) and must appear in the returned widget tree.
/// [controller] is the [ScrollController] the component drives that scrollable
/// with, or null when it leaves it to the ambient [PrimaryScrollController] —
/// [SemiScrollArea] handles both, so passing it straight through is enough.
///
/// Returning [scrollable] unchanged keeps the default look.
typedef SemiScrollWrap = Widget Function(
  Widget scrollable,
  ScrollController? controller,
);

/// Applies [wrap] to [scrollable], or returns [scrollable] when null.
///
/// Shared by every component that exposes a `scrollWrap` parameter.
Widget applySemiScrollWrap(
  SemiScrollWrap? wrap,
  Widget scrollable,
  ScrollController? controller,
) => wrap == null ? scrollable : wrap(scrollable, controller);

/// A scrollable area whose [SemiScrollBar] takes up layout space.
///
/// Like a desktop browser's classic scrollbar, the gutter is reserved only
/// when the content overflows: while the content fits, [child] gets the whole
/// area, and once it overflows [child] is inset by the scrollbar's thickness
/// so nothing sits under the thumb.
///
/// ```dart
/// SemiScrollArea(
///   child: ListView.builder(...),
/// )
/// ```
///
/// Whether the content overflows is only known after layout, so the gutter
/// appears one frame later. Visually, the content shifts by the gutter width
/// the first time it overflows (and when the overflow state changes later).
/// If that shift is unacceptable, reserve the space unconditionally instead.
class SemiScrollArea extends StatefulWidget {
  const SemiScrollArea({
    super.key,
    required this.child,
    this.controller,
    this.thumbVisibility,
    this.spacing = 0,
    this.notificationPredicate = defaultScrollNotificationPredicate,
  }) : assert(spacing >= 0);

  /// The scrollable subtree.
  final Widget child;

  /// Controller shared with [child]'s scrollable.
  ///
  /// Optional. When omitted, the area provides one for [child] through the
  /// nearest [PrimaryScrollController], so a plain `ListView` or
  /// `SingleChildScrollView` inside works without any wiring. This works on
  /// desktop too, where scrollables do not normally inherit that controller.
  ///
  /// If [child] creates its own controller and does not pass it here, the
  /// scrollbar cannot follow it: the thumb will not drag and Flutter asserts.
  final ScrollController? controller;

  /// Keeps the thumb visible regardless of hover state.
  final bool? thumbVisibility;

  /// Gap between the content and the scrollbar, in logical pixels.
  ///
  /// Only applied while the content overflows, like the scrollbar's own
  /// gutter: the scrollbar stays flush with the area's edge and the content
  /// is inset by an extra [spacing].
  final double spacing;

  /// Predicate deciding which [ScrollNotification]s drive the scrollbar.
  final ScrollNotificationPredicate notificationPredicate;

  @override
  State<SemiScrollArea> createState() => _SemiScrollAreaState();
}

class _SemiScrollAreaState extends State<SemiScrollArea> {
  // Created only when the caller does not supply a controller.
  ScrollController? _ownController;

  @override
  void didUpdateWidget(SemiScrollArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == null && widget.controller != null) {
      _ownController?.dispose();
      _ownController = null;
    }
    if (!identical(oldWidget.child, widget.child)) {
      // Metrics notifications only arrive while a scrollable is alive. When
      // the child is replaced (for example, the scrollable is removed), no
      // further notification tells us the old overflow is gone, so reconcile
      // against the live positions once this frame has laid out.
      if (!_overflowCheckScheduled) {
        _overflowCheckScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _overflowCheckScheduled = false;
          _syncOverflowFromPositions();
        });
      }
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  bool _overflowVertical = false;
  bool _overflowHorizontal = false;
  bool _rebuildScheduled = false;
  bool _overflowCheckScheduled = false;

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (!widget.notificationPredicate(notification.asScrollUpdate())) {
      return false;
    }
    final metrics = notification.metrics;
    final overflow = _overflows(metrics);
    // A metrics notification only describes its own axis. Updating the other
    // axis here would clear its gutter whenever this scrollable notifies.
    switch (metrics.axis) {
      case Axis.vertical:
        if (overflow == _overflowVertical) return false;
        _overflowVertical = overflow;
      case Axis.horizontal:
        if (overflow == _overflowHorizontal) return false;
        _overflowHorizontal = overflow;
    }

    // Scroll metrics are reported during layout, when the tree is locked, so
    // the rebuild has to be deferred to after the current frame.
    if (!_rebuildScheduled) {
      _rebuildScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _rebuildScheduled = false;
        if (mounted) setState(() {});
      });
    }
    return false;
  }

  // Same threshold RawScrollbar's painter uses before it will paint a thumb,
  // so the gutter and the thumb appear together.
  static bool _overflows(ScrollMetrics metrics) =>
      metrics.maxScrollExtent - metrics.minScrollExtent >
      precisionErrorTolerance;

  /// Re-derives both overflow flags from the controller's live positions.
  ///
  /// Called after a child replacement. Rebuilding an area with an equivalent
  /// scrolling child leaves the flags unchanged (no gutter flicker); removing
  /// the last scrollable clears them once no position can report overflow.
  void _syncOverflowFromPositions() {
    if (!mounted) return;
    final controller = widget.controller ?? _ownController;
    var vertical = false;
    var horizontal = false;
    if (controller != null) {
      for (final position in controller.positions) {
        final overflow = _overflows(position);
        if (position.axis == Axis.vertical) {
          vertical = vertical || overflow;
        } else {
          horizontal = horizontal || overflow;
        }
      }
    }
    if (vertical == _overflowVertical && horizontal == _overflowHorizontal) {
      return;
    }
    setState(() {
      _overflowVertical = vertical;
      _overflowHorizontal = horizontal;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = SemiScrollBarTheme.resolve(context);
    // Matches the cross-axis size of the thumb RawScrollbar paints, plus the
    // gap between it and the content.
    final gutter =
        theme.thickness + 2 * theme.crossAxisMargin + widget.spacing;
    final textDirection = Directionality.of(context);
    final controller =
        widget.controller ?? (_ownController ??= ScrollController());
    Widget area = NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: SemiScrollBar(
        controller: controller,
        thumbVisibility: widget.thumbVisibility,
        notificationPredicate: widget.notificationPredicate,
        child: Padding(
          padding: EdgeInsets.only(
            left: _overflowVertical && textDirection == TextDirection.rtl
                ? gutter
                : 0,
            right: _overflowVertical && textDirection == TextDirection.ltr
                ? gutter
                : 0,
            bottom: _overflowHorizontal ? gutter : 0,
          ),
          child: widget.child,
        ),
      ),
    );

    if (widget.controller != null) return area;

    // Hand the controller to [child]'s scrollable through the
    // PrimaryScrollController, as `Scaffold` does for its body. A scrollable
    // without `primary: true` only inherits it on the platforms listed here,
    // and on desktop that list is normally empty, so opt every platform in;
    // otherwise the scrollbar would be attached to a controller that has no
    // scroll position. A scrollable with its own `controller` or
    // `primary: false` ignores this and keeps its own.
    return PrimaryScrollController(
      controller: controller,
      automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
      child: area,
    );
  }
}
