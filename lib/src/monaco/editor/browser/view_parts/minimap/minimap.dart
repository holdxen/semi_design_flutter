// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/minimap/minimap.ts @bfbf12b
// (2437 lines). Translated 1:1 for the pure geometry/logic parts that do not
// need the canvas rendering stack:
//   * `MinimapLayout` (`getDesiredScrollTopFromDelta`,
//     `getDesiredScrollTopFromTouchLocation`, `intersectWithViewport`,
//     `getYForLineNumber`, `scrollEquals`)
//   * `MinimapLayout.getZoneFreeScrollPosition` /
//     `getScrollTopFromZoneFreeScrollTop` (the zone-free <-> editor scroll map)
//   * `MinimapOptions.equals`
//
// Adaptations (no algorithm/control-flow change):
//   * `IViewLayout` is the narrow [IViewLayoutForMinimap] carrier.
//   * `MinimapOptions` is a field carrier with real `Color` values (the port's
//     `Color` has `equals`).
//   * The canvas renderer / mouse handling stay out of scope (they need the
//     unported canvas + gesture stacks).
// ---------------------------------------------------------------------------

import '../../../../base/common/color.dart' show Color;
import '../../../common/core/range.dart' show Range;

/// 1:1: `IViewLayout` members read by the zone-free mapping.
abstract class IViewLayoutForMinimap {
  int getVerticalOffsetForLineNumber(int lineNumber, [bool includeViewZones]);
  int getVerticalOffsetAfterLineNumber(int lineNumber, [bool includeViewZones]);
  int getLineHeightForLineNumber(int lineNumber);
}

/// 1:1: `MinimapOptions` (equality-relevant fields).
class MinimapOptions {
  MinimapOptions({
    required this.renderMinimap,
    required this.size,
    required this.minimapHeightIsEditorHeight,
    required this.scrollBeyondLastLine,
    required this.paddingTop,
    required this.paddingBottom,
    required this.showSlider,
    required this.autohide,
    required this.pixelRatio,
    required this.typicalHalfwidthCharacterWidth,
    required this.lineHeight,
    required this.minimapLeft,
    required this.minimapWidth,
    required this.minimapHeight,
    required this.canvasInnerWidth,
    required this.canvasInnerHeight,
    required this.canvasOuterWidth,
    required this.canvasOuterHeight,
    required this.isSampling,
    required this.editorHeight,
    required this.fontScale,
    required this.minimapLineHeight,
    required this.minimapCharWidth,
    required this.sectionHeaderFontSize,
    required this.sectionHeaderLetterSpacing,
    required this.sectionHeaderFontColor,
    required this.defaultBackgroundColor,
    required this.backgroundColor,
    required this.foregroundAlpha,
  });

  final bool renderMinimap;

  /// `size: 'proportional' | 'fill' | 'fit'`.
  final String size;
  final bool minimapHeightIsEditorHeight;
  final bool scrollBeyondLastLine;
  final int paddingTop;
  final int paddingBottom;
  final bool showSlider;
  final bool autohide;
  final num pixelRatio;
  final num typicalHalfwidthCharacterWidth;
  final int lineHeight;
  final int minimapLeft;
  final int minimapWidth;
  final int minimapHeight;
  final int canvasInnerWidth;
  final int canvasInnerHeight;
  final int canvasOuterWidth;
  final int canvasOuterHeight;
  final bool isSampling;
  final int editorHeight;
  final num fontScale;
  final int minimapLineHeight;
  final num minimapCharWidth;
  final num sectionHeaderFontSize;
  final num sectionHeaderLetterSpacing;
  final Color? sectionHeaderFontColor;
  final Color? defaultBackgroundColor;
  final Color? backgroundColor;
  final num foregroundAlpha;

  /// 1:1: `equals(other)`.
  bool equalsOptions(MinimapOptions other) {
    return renderMinimap == other.renderMinimap &&
        size == other.size &&
        minimapHeightIsEditorHeight == other.minimapHeightIsEditorHeight &&
        scrollBeyondLastLine == other.scrollBeyondLastLine &&
        paddingTop == other.paddingTop &&
        paddingBottom == other.paddingBottom &&
        showSlider == other.showSlider &&
        autohide == other.autohide &&
        pixelRatio == other.pixelRatio &&
        typicalHalfwidthCharacterWidth ==
            other.typicalHalfwidthCharacterWidth &&
        lineHeight == other.lineHeight &&
        minimapLeft == other.minimapLeft &&
        minimapWidth == other.minimapWidth &&
        minimapHeight == other.minimapHeight &&
        canvasInnerWidth == other.canvasInnerWidth &&
        canvasInnerHeight == other.canvasInnerHeight &&
        canvasOuterWidth == other.canvasOuterWidth &&
        canvasOuterHeight == other.canvasOuterHeight &&
        isSampling == other.isSampling &&
        editorHeight == other.editorHeight &&
        fontScale == other.fontScale &&
        minimapLineHeight == other.minimapLineHeight &&
        minimapCharWidth == other.minimapCharWidth &&
        sectionHeaderFontSize == other.sectionHeaderFontSize &&
        sectionHeaderLetterSpacing == other.sectionHeaderLetterSpacing &&
        Color.equalsStatic(
            sectionHeaderFontColor, other.sectionHeaderFontColor) &&
        Color.equalsStatic(
            defaultBackgroundColor, other.defaultBackgroundColor) &&
        Color.equalsStatic(backgroundColor, other.backgroundColor) &&
        foregroundAlpha == other.foregroundAlpha;
  }
}

/// 1:1: `export class MinimapLayout`.
class MinimapLayout {
  const MinimapLayout(
    this.scrollTop,
    this.scrollHeight,
    this.sliderNeeded,
    this.computedSliderRatio,
    this.sliderTop,
    this.sliderHeight,
    this.topPaddingLineCount,
    this.startLineNumber,
    this.endLineNumber,
  );

  final int scrollTop;
  final int scrollHeight;
  final bool sliderNeeded;
  final num computedSliderRatio;
  final num sliderTop;
  final num sliderHeight;
  final int topPaddingLineCount;
  final int startLineNumber;
  final int endLineNumber;

  /// 1:1: `scrollEquals(other)`.
  bool scrollEquals(MinimapLayout other) =>
      scrollTop == other.scrollTop && scrollHeight == other.scrollHeight;

  /// Compute a desired `scrollPosition` such that the slider moves by `delta`.
  ///
  /// 1:1: `getDesiredScrollTopFromDelta(delta)`.
  int getDesiredScrollTopFromDelta(num delta) =>
      (scrollTop + delta / computedSliderRatio).round();

  /// 1:1: `getDesiredScrollTopFromTouchLocation(pageY)`.
  int getDesiredScrollTopFromTouchLocation(num pageY) =>
      ((pageY - sliderHeight / 2) / computedSliderRatio).round();

  /// Intersect a line range with `this.startLineNumber` and `this.endLineNumber`.
  ///
  /// 1:1: `intersectWithViewport(range)`.
  (int, int)? intersectWithViewport(Range range) {
    final int startLineNumber =
        _max(this.startLineNumber, range.startLineNumber);
    final int endLineNumber = _min(this.endLineNumber, range.endLineNumber);
    if (startLineNumber > endLineNumber) {
      // entirely outside minimap's viewport
      return null;
    }
    return (startLineNumber, endLineNumber);
  }

  /// Get the inner minimap y coordinate for a line number.
  ///
  /// 1:1: `getYForLineNumber(lineNumber, minimapLineHeight)`.
  num getYForLineNumber(int lineNumber, num minimapLineHeight) =>
      (lineNumber - startLineNumber + topPaddingLineCount) *
      minimapLineHeight;

  /// In `fit`/`fill` mode the minimap draws every line at the default line
  /// height and leaves out view zones, so the slider has to follow a scroll
  /// position that is measured the same way.
  ///
  /// 1:1: `getZoneFreeScrollPosition(...)`.
  static ({int scrollTop, int scrollHeight}) getZoneFreeScrollPosition({
    required IViewLayoutForMinimap viewLayout,
    required int lineCount,
    required int lineHeight,
    required int paddingTop,
    required int viewportStartLineNumber,
    required int viewportHeight,
    required int scrollTop,
    required int scrollHeight,
  }) {
    final int zoneFreeLinesBottom = lineCount * lineHeight + paddingTop;
    final int linesBottom =
        viewLayout.getVerticalOffsetAfterLineNumber(lineCount, true);
    final int zoneFreeScrollHeight =
        scrollHeight - (linesBottom - zoneFreeLinesBottom);
    if (zoneFreeScrollHeight <= viewportHeight) {
      // Only the view zones or taller lines make the editor scroll, keep the
      // slider following them.
      return (scrollTop: scrollTop, scrollHeight: scrollHeight);
    }
    late int zoneFreeScrollTop;
    if (scrollTop < paddingTop) {
      zoneFreeScrollTop = scrollTop;
    } else if (scrollTop >= linesBottom) {
      zoneFreeScrollTop = zoneFreeLinesBottom + (scrollTop - linesBottom);
    } else {
      final int lineTop = viewLayout
          .getVerticalOffsetForLineNumber(viewportStartLineNumber, true);
      final int lineHeightAtTop = viewLayout
          .getLineHeightForLineNumber(viewportStartLineNumber);
      final num offsetIntoLine = lineHeightAtTop > 0
          ? (_min(_max(scrollTop - lineTop, 0), lineHeightAtTop) *
                  lineHeight /
                  lineHeightAtTop)
              .toDouble()
          : 0;
      zoneFreeScrollTop =
          ((viewportStartLineNumber - 1) * lineHeight + paddingTop)
                  .toInt() +
              offsetIntoLine.round();
    }
    final int maxTop = zoneFreeScrollHeight - viewportHeight;
    return (
      scrollTop: _min(zoneFreeScrollTop, maxTop),
      scrollHeight: zoneFreeScrollHeight,
    );
  }

  /// The inverse of [getZoneFreeScrollPosition].
  ///
  /// 1:1: `getScrollTopFromZoneFreeScrollTop(...)`.
  static int getScrollTopFromZoneFreeScrollTop({
    required IViewLayoutForMinimap viewLayout,
    required int lineCount,
    required int lineHeight,
    required int paddingTop,
    required int viewportHeight,
    required int zoneFreeScrollTop,
    required int scrollHeight,
  }) {
    final int zoneFreeLinesBottom = lineCount * lineHeight + paddingTop;
    final int linesBottom =
        viewLayout.getVerticalOffsetAfterLineNumber(lineCount, true);
    final int zoneFreeScrollHeight =
        scrollHeight - (linesBottom - zoneFreeLinesBottom);
    if (zoneFreeScrollHeight <= viewportHeight) {
      return zoneFreeScrollTop;
    }
    final int maxScrollTop = _max(0, scrollHeight - viewportHeight);
    if (zoneFreeScrollTop >= zoneFreeScrollHeight - viewportHeight) {
      return maxScrollTop;
    }
    if (zoneFreeScrollTop < paddingTop) {
      return _max(0, zoneFreeScrollTop);
    }
    if (zoneFreeScrollTop >= zoneFreeLinesBottom) {
      return _min(
          maxScrollTop, linesBottom + (zoneFreeScrollTop - zoneFreeLinesBottom));
    }
    final int lineNumber = _min(
        _max(((zoneFreeScrollTop - paddingTop) / lineHeight).floor() + 1, 1),
        lineCount);
    final num offsetIntoLine =
        zoneFreeScrollTop - ((lineNumber - 1) * lineHeight + paddingTop);
    return _min(
      maxScrollTop,
      (viewLayout.getVerticalOffsetForLineNumber(lineNumber, true) +
              offsetIntoLine *
                  viewLayout.getLineHeightForLineNumber(lineNumber) /
                  lineHeight)
          .round(),
    );
  }
}

int _max(int a, int b) => a > b ? a : b;
int _min(int a, int b) => a < b ? a : b;
