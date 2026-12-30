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
///
/// The minimap strip is deliberately **not** one of this host's children:
/// upstream appends the minimap node to the overflow guard as a sibling of
/// the view zones (`view.ts:279` band inside `_linesContent` vs `view.ts:290`
/// node in the guard) and positions it absolutely (`minimap.ts:1322`), so
/// the band can neither shift nor shorten it. The port keeps the strip in
/// the viewpart `Stack` for the same reason; this delegate only reports the
/// band it reserved ([FindWidgetViewZoneLayout.onBandLaidOut]) so the strip's
/// pointer mapping can subtract it.
class FindWidgetViewZoneLayout extends MultiChildLayoutDelegate {
  FindWidgetViewZoneLayout({
    required this.reserveBand,
    required this.paddingTop,
    required this.rightInset,
    this.topInset = 4,
    this.onBandLaidOut,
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

  /// Reports the band [performLayout] shifted the content by — `0` without a
  /// reserved band — so the host can translate a y out of the **strip's**
  /// coordinate space into the band-shifted content viewport's.
  ///
  /// The minimap strip is an absolute sibling of this host (upstream
  /// `view.ts:290`, `minimap.ts:1322`: at the editor's top, full
  /// `layout.height`), while the content Row this delegate positions starts
  /// `band` px lower — so a strip-local y means "editor y", and the
  /// content-viewport y a scrollbar press reports is `strip y - band`. Called
  /// on every layout pass with the exact band used.
  final void Function(double band)? onBandLaidOut;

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
    onBandLaidOut?.call(band);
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
