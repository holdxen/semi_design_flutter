import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Which child of the Find view-zone host a `LayoutId` addresses.
enum FindWidgetViewZonePart { content, findBar }

/// The Find widget's `OverlayWidgetPositionPreference.TOP_RIGHT_CORNER`
/// placement and its `FindWidgetViewZone`
/// (`src/vs/editor/contrib/find/browser/findWidget.ts`,
/// `src/vs/editor/browser/viewParts/overlayWidgets/overlayWidgets.ts`):
///
/// * the bar sits at the top of the editor, `margin-top: 4px`
///   (`findWidget.css`), with
///   `right = 2 * verticalScrollbarWidth + minimapWidth`
///   (`OverlayWidgets._renderWidget`), i.e. to the left of the minimap and
///   one scrollbar width away from the scrollbar;
/// * `FindWidgetViewZone(0)` is a zone before line 1 whose height is the
///   widget's own height, so the widget never covers the first lines and the
///   editor can scroll beyond line 1 ("Put it before the first line then
///   users can scroll beyond the first line"). `_showViewZone` sizes it:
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
///
/// The host lays the bar out first and then places the content below the
/// reserved band, so the band always equals the rendered bar instead of a
/// fixed guess.
class FindWidgetViewZoneLayout extends MultiChildLayoutDelegate {
  FindWidgetViewZoneLayout({
    required this.reserveBand,
    required this.paddingTop,
    required this.rightInset,
    this.topInset = 4,
  });

  /// `find.addExtraSpaceOnTop`: whether the band is reserved.
  final bool reserveBand;

  /// `editor.padding.top`, which the widget covers before it needs the zone.
  final double paddingTop;

  /// `2 * verticalScrollbarWidth + minimapWidth`, measured from the editor's
  /// right edge.
  final double rightInset;

  /// `.find-widget { margin-top: 4px }`.
  final double topInset;

  @override
  void performLayout(Size size) {
    final Size barSize = layoutChild(
      FindWidgetViewZonePart.findBar,
      BoxConstraints.loose(size),
    );
    // `_getHeight()` counts the bar's own top margin.
    final double band = reserveBand
        ? math.max(topInset + barSize.height - paddingTop, 0.0)
        : 0.0;
    layoutChild(
      FindWidgetViewZonePart.content,
      BoxConstraints.tightFor(width: size.width, height: size.height - band),
    );
    positionChild(FindWidgetViewZonePart.content, Offset(0, band));
    positionChild(
      FindWidgetViewZonePart.findBar,
      Offset(size.width - rightInset - barSize.width, topInset),
    );
  }

  @override
  bool shouldRelayout(FindWidgetViewZoneLayout oldDelegate) =>
      reserveBand != oldDelegate.reserveBand ||
      paddingTop != oldDelegate.paddingTop ||
      rightInset != oldDelegate.rightInset ||
      topInset != oldDelegate.topInset;
}
