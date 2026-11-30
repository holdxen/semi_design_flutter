// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverWidget.ts
// @bfbf12b (426 lines). Translated 1:1 for the parts that are not bound to the
// unported `HoverWidget` / `ScrollbarWidget` / `ResizableContentWidget` stack:
//   * `computeDistanceFromPointToRectangle`
//   * `isMouseGettingCloser` (initial position latch, 4px tolerance, min-track)
//   * `_applyDimensions` / `_applyMaxDimensions` (number-or-string coercion)
//   * `_findAvailableSpaceVertically` (above/below by preference)
//   * `_findMaximumRenderingHeight`
//   * `_isHoverTextOverflowing` / `_findMaximumRenderingWidth`
//   * `_updateFont`'s fontSize/lineHeight ratio
//   * `ContentHoverWidget.ID`
//
// Adaptations (no algorithm/control-flow change):
//   * The hover widget's DOM surface is [HoverWidgetDom]; client/scroll sizes
//     come from [HoverElementMetrics].
//   * `_renderedHover` is a `RenderedContentHoverLike` carrier.
//   * `_availableVerticalSpaceAbove/Below` are inherited from
//     `ResizableContentWidget` (unported) and are host callbacks here.
// ---------------------------------------------------------------------------

import 'dart:math' as math;

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/lifecycle.dart' show Disposable;

/// 1:1: `ContentWidgetPositionPreference` (subset used here).
abstract final class ContentHoverPositionPreference {
  static const int ABOVE = 0;
  static const int BELOW = 1;
  static const int EXACT = 2;
}

/// 1:1: `dom.Dimension`.
class HoverDimension {
  const HoverDimension(this.width, this.height);

  final num width;
  final num height;
}

/// 1:1: `dom.IDomNodePagePosition`.
class HoverDomNodePagePosition {
  const HoverDomNodePagePosition({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final num left;
  final num top;
  final num width;
  final num height;
}

/// 1:1: `computeDistanceFromPointToRectangle(pointX, pointY, left, top, width,
/// height)`.
num computeDistanceFromPointToRectangle(
  num pointX,
  num pointY,
  num left,
  num top,
  num width,
  num height,
) {
  final num x = left + width / 2; // x center of rectangle
  final num y = top + height / 2; // y center of rectangle
  final num dx = math.max((pointX - x).abs() - width / 2, 0);
  final num dy = math.max((pointY - y).abs() - height / 2, 0);
  return math.sqrt(dx * dx + dy * dy);
}

/// 1:1: the hover widget's DOM surface.
abstract class HoverWidgetDom {
  void setStyle(String property, String value);
  void setMaxStyle(String property, String value);
  void removeStyleProperty(String property);
  void setCssProperty(String property, String value);
  void toggleClass(String name, bool force);
  num get clientWidth;
  num get clientHeight;
}

class InMemoryHoverWidgetDom implements HoverWidgetDom {
  final Map<String, String> styles = <String, String>{};
  final Map<String, String> maxStyles = <String, String>{};
  final Map<String, String> cssProperties = <String, String>{};
  final Map<String, bool> classes = <String, bool>{};
  num _clientWidth = 0;
  num _clientHeight = 0;

  @override
  void setStyle(String property, String value) => styles[property] = value;
  @override
  void setMaxStyle(String property, String value) =>
      maxStyles[property] = value;
  @override
  void removeStyleProperty(String property) => cssProperties.remove(property);
  @override
  void setCssProperty(String property, String value) =>
      cssProperties[property] = value;
  @override
  void toggleClass(String name, bool force) => classes[name] = force;
  @override
  num get clientWidth => _clientWidth;
  @override
  num get clientHeight => _clientHeight;

  void setClientSize(num width, num height) {
    _clientWidth = width;
    _clientHeight = height;
  }
}

/// 1:1: `RenderedContentHover` carrier (only the fields read here).
class RenderedContentHoverLike {
  RenderedContentHoverLike({
    this.showAtPosition,
    this.initialMousePosX,
    this.initialMousePosY,
    this.closestMouseDistance,
  });

  Object? showAtPosition;
  double? initialMousePosX;
  double? initialMousePosY;
  num? closestMouseDistance;
}

/// 1:1: `ContentHoverWidget` (the sizing / proximity logic).
class ContentHoverWidget extends Disposable {
  ContentHoverWidget(this.editor) : super() {
    _hover = InMemoryHoverWidgetDom();
  }

  /// 1:1: `public static ID`.
  static const String ID = 'editor.contrib.resizableContentHoverWidget';

  /// 1:1: `private static _lastDimensions`.
  static HoverDimension lastDimensions = const HoverDimension(0, 0);

  final Object editor;

  late final HoverWidgetDom _hover;
  RenderedContentHoverLike? _renderedHover;

  int? _positionPreference;
  num? _contentWidth;

  final Emitter<void> _onDidResize = Emitter<void>();
  Event<void> get onDidResize => _onDidResize.event;
  final Emitter<Object> _onDidScroll = Emitter<Object>();
  Event<Object> get onDidScroll => _onDidScroll.event;
  final Emitter<void> _onContentsChanged = Emitter<void>();
  Event<void> get onContentsChanged => _onContentsChanged.event;

  /// `ResizableContentWidget._availableVerticalSpaceAbove` seam.
  num Function(Object position)? availableVerticalSpaceAbove;
  /// `ResizableContentWidget._availableVerticalSpaceBelow` seam.
  num Function(Object position)? availableVerticalSpaceBelow;

  /// 1:1: `_applyDimensions(container, width, height)`.
  static void applyDimensions(
      HoverWidgetDom container, Object width, Object height) {
    final String transformedWidth =
        width is num ? '${width}px' : width as String;
    final String transformedHeight =
        height is num ? '${height}px' : height as String;
    container.setStyle('width', transformedWidth);
    container.setStyle('height', transformedHeight);
  }

  /// 1:1: `_applyMaxDimensions(container, width, height)`.
  static void applyMaxDimensions(
      HoverWidgetDom container, Object width, Object height) {
    final String transformedWidth =
        width is num ? '${width}px' : width as String;
    final String transformedHeight =
        height is num ? '${height}px' : height as String;
    container.setMaxStyle('maxWidth', transformedWidth);
    container.setMaxStyle('maxHeight', transformedHeight);
  }

  /// 1:1: `_setHoverWidgetDimensions(width, height)`.
  void setHoverWidgetDimensions(Object width, Object height) {
    applyDimensions(_hover, width, height);
    _layoutContentWidget();
  }

  /// 1:1: `_setHoverWidgetMaxDimensions(width, height)`.
  void setHoverWidgetMaxDimensions(Object width, Object height) {
    applyMaxDimensions(_hover, width, height);
    _hover.setCssProperty(
      '--vscode-hover-maxWidth',
      width is num ? '${width}px' : width as String,
    );
    _layoutContentWidget();
  }

  /// 1:1: `_setAdjustedHoverWidgetDimensions(size)`.
  void setAdjustedHoverWidgetDimensions(HoverDimension size) {
    setHoverWidgetMaxDimensions('none', 'none');
    setHoverWidgetDimensions(size.width, size.height);
  }

  /// `editor.layoutContentWidget(this)` seam.
  void Function()? layoutContentWidget;

  void _layoutContentWidget() => layoutContentWidget?.call();

  /// 1:1: `_resize(size)`.
  void resize(HoverDimension size) {
    lastDimensions = HoverDimension(size.width, size.height);
    setAdjustedHoverWidgetDimensions(size);
    _onDidResize.fire(null);
  }

  /// 1:1: `_findAvailableSpaceVertically()`.
  num? findAvailableSpaceVertically() {
    final RenderedContentHoverLike? rendered = _renderedHover;
    final Object? position = rendered?.showAtPosition;
    if (position == null) {
      return null;
    }
    return _positionPreference == ContentHoverPositionPreference.ABOVE
        ? availableVerticalSpaceAbove?.call(position)
        : availableVerticalSpaceBelow?.call(position);
  }

  /// 1:1: `_findMaximumRenderingHeight()`.
  num? findMaximumRenderingHeight() {
    final num? availableSpace = findAvailableSpaceVertically();
    if (availableSpace == null || availableSpace == 0) {
      return null;
    }
    final int childrenLength = _hoverContentsChildrenLength();
    num maximumHeight = childrenLength - 1;
    for (final num height in hoverContentsChildrenHeights()) {
      maximumHeight += height;
    }
    return math.min(availableSpace, maximumHeight);
  }

  /// 1:1: the `contentsDomNode.children[i].clientHeight` reads.
  List<num> Function() hoverContentsChildrenHeights = () => <num>[];
  int Function() hoverContentsChildrenLength = () => 0;

  int _hoverContentsChildrenLength() => hoverContentsChildrenLength();

  /// 1:1: `_isHoverTextOverflowing()`.
  bool isHoverTextOverflowing() {
    // To find out if the text is overflowing, we will disable wrapping, check
    // the widths, and then re-enable wrapping.
    _hover.setCssProperty('--vscode-hover-whiteSpace', 'nowrap');
    _hover.setCssProperty('--vscode-hover-sourceWhiteSpace', 'nowrap');

    final bool overflowing = hoverElementOverflowsHook();

    _hover.removeStyleProperty('--vscode-hover-whiteSpace');
    _hover.removeStyleProperty('--vscode-hover-sourceWhiteSpace');

    return overflowing;
  }

  /// `children.some(e => e.scrollWidth > e.clientWidth)` seam.
  bool Function() hoverElementOverflowsHook = () => false;

  /// 1:1: `_findMaximumRenderingWidth()`.
  num? findMaximumRenderingWidth() {
    if (!((editor as dynamic).hasModel() as bool)) {
      return null;
    }

    final bool overflowing = isHoverTextOverflowing();
    final num initialWidth = _contentWidth ?? 0;

    if (overflowing || _hover.clientWidth < initialWidth) {
      final num bodyBoxWidth = bodyClientAreaWidth();
      const num horizontalPadding = 14;
      return bodyBoxWidth - horizontalPadding;
    } else {
      return _hover.clientWidth;
    }
  }

  /// `dom.getClientArea(container.ownerDocument.body).width` seam.
  num Function() bodyClientAreaWidth = () => 0;

  /// 1:1: `isMouseGettingCloser(posx, posy)`.
  bool isMouseGettingCloser(num posx, num posy) {
    final RenderedContentHoverLike? renderedHover = _renderedHover;
    if (renderedHover == null) {
      return false;
    }
    if (renderedHover.initialMousePosX == null ||
        renderedHover.initialMousePosY == null) {
      renderedHover.initialMousePosX = posx.toDouble();
      renderedHover.initialMousePosY = posy.toDouble();
      return false;
    }

    final HoverDomNodePagePosition widgetRect =
        domNodePagePositionProvider(null);
    if (renderedHover.closestMouseDistance == null) {
      renderedHover.closestMouseDistance =
          computeDistanceFromPointToRectangle(
        renderedHover.initialMousePosX!,
        renderedHover.initialMousePosY!,
        widgetRect.left,
        widgetRect.top,
        widgetRect.width,
        widgetRect.height,
      );
    }

    final num distance = computeDistanceFromPointToRectangle(
      posx,
      posy,
      widgetRect.left,
      widgetRect.top,
      widgetRect.width,
      widgetRect.height,
    );
    if (distance >
        renderedHover.closestMouseDistance! +
            4 /* tolerance of 4 pixels */) {
      // The mouse is getting farther away
      return false;
    }

    renderedHover.closestMouseDistance = math.min(
        renderedHover.closestMouseDistance!, distance);
    return true;
  }

  /// `dom.getDomNodePagePosition(this.getDomNode())` seam.
  HoverDomNodePagePosition Function(Object? domNode) domNodePagePositionProvider =
      (Object? domNode) => const HoverDomNodePagePosition(
          left: 0, top: 0, width: 0, height: 0);

  /// 1:1: `_updateFont()`'s ratio (`lineHeight / fontSize`).
  static num fontLineHeightRatio(num fontSize, num lineHeight) =>
      lineHeight / fontSize;

  /// 1:1: `_setRenderedHover(renderedHover)`.
  void setRenderedHover(RenderedContentHoverLike? renderedHover) {
    _renderedHover?.disposeHook?.call();
    _renderedHover = renderedHover;
    hoverVisibleKey = renderedHover != null;
    _hover.toggleClass('hidden', renderedHover == null);
  }

  /// 1:1: `_hoverVisibleKey.set(...)`.
  bool hoverVisibleKey = false;

  /// 1:1: `getId()`.
  String getId() => ContentHoverWidget.ID;

  /// 1:1: `getDomNode()`.
  HoverWidgetDom getDomNode() => _hover;

  /// Reads `_renderedHover` (replay parity).
  RenderedContentHoverLike? get renderedHoverForReplay => _renderedHover;

  /// Installs `_positionPreference` (replay parity).
  void installPositionPreferenceForReplay(int? preference) =>
      _positionPreference = preference;

  /// Installs `_contentWidth` (replay parity).
  void installContentWidthForReplay(num? contentWidth) =>
      _contentWidth = contentWidth;

  @override
  void dispose() {
    _onDidResize.dispose();
    _onDidScroll.dispose();
    _onContentsChanged.dispose();
    super.dispose();
  }
}

extension _RenderedDispose on RenderedContentHoverLike {
  void Function()? get disposeHook => null;
}
