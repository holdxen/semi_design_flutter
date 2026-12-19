import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Which child of the Find view-zone host a `LayoutId` addresses.
enum FindWidgetViewZonePart { content, findBar }

/// `FindWidgetViewZone` (`src/vs/editor/contrib/find/browser/findWidget.ts`):
/// a zone before line 1 whose height is the Find widget's own height, so the
/// widget never covers the first lines and the editor can scroll beyond
/// line 1 ("Put it before the first line then users can scroll beyond the
/// first line").
///
/// The host lays the bar out first and then places the content below the
/// reserved band, which is how `_showViewZone` sizes the zone:
///
/// ```ts
/// let scrollAdjustment = this._getHeight();
/// // if the editor has top padding, factor that into the zone height
/// scrollAdjustment -= this._codeEditor.getOption(EditorOption.padding).top;
/// if (scrollAdjustment <= 0) { return; }
/// viewZone.heightInPx = scrollAdjustment;
/// ```
///
/// With `find.addExtraSpaceOnTop` off no zone exists: the content keeps its
/// place and the bar overlays it (`_layoutViewZone`).
class FindWidgetViewZoneLayout extends MultiChildLayoutDelegate {
  FindWidgetViewZoneLayout({
    required this.reserveBand,
    required this.paddingTop,
    this.rightInset = 8,
  });

  /// `find.addExtraSpaceOnTop`: whether the band is reserved.
  final bool reserveBand;

  /// `editor.padding.top`, which the widget covers before it needs the zone.
  final double paddingTop;

  /// Distance between the bar and the right edge of the editor.
  final double rightInset;

  @override
  void performLayout(Size size) {
    final Size barSize = layoutChild(
      FindWidgetViewZonePart.findBar,
      BoxConstraints.loose(size),
    );
    final double band = reserveBand
        ? math.max(barSize.height - paddingTop, 0.0)
        : 0.0;
    layoutChild(
      FindWidgetViewZonePart.content,
      BoxConstraints.tightFor(width: size.width, height: size.height - band),
    );
    positionChild(FindWidgetViewZonePart.content, Offset(0, band));
    positionChild(
      FindWidgetViewZonePart.findBar,
      Offset(size.width - rightInset - barSize.width, 0),
    );
  }

  @override
  bool shouldRelayout(FindWidgetViewZoneLayout oldDelegate) =>
      reserveBand != oldDelegate.reserveBand ||
      paddingTop != oldDelegate.paddingTop ||
      rightInset != oldDelegate.rightInset;
}
