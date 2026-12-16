// Host-supplied overlay widgets anchored to the editor viewport corners.
//
// Unlike content widgets (anchored to model positions and moving with scroll),
// overlay widgets stay fixed in the viewport. Alignment + an optional offset
// covers the common cases (a status pill, a loading spinner, a floating action).
import 'package:flutter/widgets.dart';

class MonacoOverlayWidget {
  const MonacoOverlayWidget({
    required this.id,
    required this.builder,
    this.alignment = Alignment.topRight,
    this.offset = Offset.zero,
  });

  final String id;
  final WidgetBuilder builder;
  final Alignment alignment;
  final Offset offset;
}
