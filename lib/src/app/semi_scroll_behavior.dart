import 'package:flutter/widgets.dart';

import '../components/semi_scroll_bar.dart';

/// A [ScrollBehavior] that decorates every descendant [Scrollable] with a
/// [SemiScrollBar] instead of the platform default.
///
/// Installed by [SemiApp] via [ScrollConfiguration], so plain `ListView`,
/// `GridView`, `SingleChildScrollView` and friends pick up the Semi scrollbar
/// without wrapping each one by hand.
///
/// Unlike the default desktop behavior, which only decorates vertical
/// scrollables, this applies to both axes.
///
/// Components that opt out of the default scrollbar by overriding
/// `buildScrollbar` (returning [child]) are left untouched.
class SemiScrollBehavior extends ScrollBehavior {
  const SemiScrollBehavior();

  /// Decorates the scrollable. `fromBehavior: true` tells [SemiScrollBar] its
  /// child *is* the decorated scrollable, so it must not install the
  /// scrollbar-suppressing config that shadows the behavior for every nested
  /// scrollable below it.
  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return SemiScrollBar(
      controller: details.controller,
      fromBehavior: true,
      child: child,
    );
  }
}
