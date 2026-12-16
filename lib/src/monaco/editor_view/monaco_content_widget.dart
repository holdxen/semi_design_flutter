// Host-supplied content widgets pinned to a model position.
//
// This is a simplified version of Monaco's ContentWidget: a widget is anchored
// at a model position, moves with scrolling, and is kept in the view's overlay
// stack above the text. View zones and full overlay-widget placement are left
// for a later milestone.
import 'package:flutter/widgets.dart';

import '../textbuffer/position.dart';

class MonacoContentWidget {
  const MonacoContentWidget({
    required this.id,
    required this.position,
    required this.builder,
    this.allowAbove = true,
    this.offset = Offset.zero,
  });

  /// Stable identity; used as the widget key so state survives scrolling.
  final String id;

  /// Anchor in model coordinates (1-based line/column).
  final Position position;

  final WidgetBuilder builder;

  /// Reserved for hosts that want to choose the side of the anchor.
  final bool allowAbove;

  /// Pixel offset from the anchored cell, e.g. a negative dx to place a control
  /// in the gutter rather than over the first character of the line.
  final Offset offset;
}
