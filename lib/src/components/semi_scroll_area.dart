import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/widgets.dart';

import '../theme/semi_scroll_bar_theme.dart';
import 'semi_scroll_bar.dart';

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

  /// Controller shared with [child]'s scrollable. Defaults to the nearest
  /// [PrimaryScrollController].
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
  bool _overflowVertical = false;
  bool _overflowHorizontal = false;
  bool _rebuildScheduled = false;

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (!widget.notificationPredicate(notification.asScrollUpdate())) {
      return false;
    }
    final metrics = notification.metrics;
    final vertical = metrics.axis == Axis.vertical && _overflows(metrics);
    final horizontal = metrics.axis == Axis.horizontal && _overflows(metrics);

    if (vertical == _overflowVertical && horizontal == _overflowHorizontal) {
      return false;
    }

    _overflowVertical = vertical;
    _overflowHorizontal = horizontal;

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

  @override
  Widget build(BuildContext context) {
    final theme = SemiScrollBarTheme.resolve(context);
    // Matches the cross-axis size of the thumb RawScrollbar paints, plus the
    // gap between it and the content.
    final gutter =
        theme.thickness + 2 * theme.crossAxisMargin + widget.spacing;
    final textDirection = Directionality.of(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: SemiScrollBar(
        controller: widget.controller,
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
  }
}
