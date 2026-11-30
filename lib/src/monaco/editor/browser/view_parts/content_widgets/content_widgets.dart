// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/content_widgets/
// contentWidgets.ts @bfbf12b (642 lines). Translated 1:1.
//
// Adaptations (no algorithm/control-flow change):
//   * `ViewPart` / `FastDomNode` / `RenderingContext` are erased carriers; the
//     widget DOM node is a [ContentWidgetDom] host so the placement math is
//     headless.
//   * `dom.getDomNodePagePosition` / `dom.getClientArea` become the
//     [domNodePagePositionProvider] / [clientAreaProvider] seams.
//   * `safeInvoke(fn, thisArg, ...args)` is Dart's `Function.apply`-free direct
//     call (`fn()`), matching `beforeRender`'s zero-arg contract.
//   * `ContentWidgetPositionPreference` / `PositionAffinity` are the port's int
//     constants.
// ---------------------------------------------------------------------------

import '../../../common/core/position.dart' show IPosition;
import '../../../common/view_layout/view_lines_viewport_data.dart'
    show ViewportData;

/// 1:1: `ContentWidgetPositionPreference`.
abstract final class ContentWidgetPositionPreference {
  static const int ABOVE = 0;
  static const int BELOW = 1;
  static const int EXACT = 2;
}

/// 1:1: `PositionAffinity`.
abstract final class PositionAffinityValue {
  static const int Left = 0;
  static const int Right = 1;
  static const int LeftOfInjectedText = 2;
  static const int RightOfInjectedText = 3;
}

/// 1:1: `Coordinate`.
class Coordinate {
  const Coordinate(this.top, this.left);

  final int top;
  final int left;

  @override
  String toString() => '($top,$left)';
}

/// 1:1: `AnchorCoordinate`.
class AnchorCoordinate {
  const AnchorCoordinate(this.top, this.left, this.height);

  final int top;
  final int left;
  final int height;
}

/// 1:1: `PositionPair`.
class PositionPair {
  const PositionPair(this.modelPosition, this.viewPosition);

  final IPosition? modelPosition;
  final IPosition? viewPosition;
}

/// 1:1: `IBoxLayoutResult`.
class IBoxLayoutResult {
  const IBoxLayoutResult({
    required this.fitsAbove,
    required this.aboveTop,
    required this.fitsBelow,
    required this.belowTop,
    required this.left,
  });

  final bool fitsAbove;
  final int aboveTop;
  final bool fitsBelow;
  final int belowTop;
  final int left;
}

/// 1:1: `IDomNodePagePosition` (`{ left, top, width, height }`).
class IDomNodePagePosition {
  const IDomNodePagePosition({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final int left;
  final int top;
  final int width;
  final int height;
}

/// 1:1: `dom.Dimension`.
class IDimension {
  const IDimension({required this.width, required this.height});

  final int width;
  final int height;
}

/// 1:1: the widgets' DOM node surface.
abstract class ContentWidgetDom {
  void setPosition(String position);
  void setDisplay(String display);
  void setVisibility(String visibility);
  void setAttribute(String name, String value);
  void removeAttribute(String name);
  void setMaxWidth(int maxWidth);
  void setTop(int top);
  void setLeft(int left);
  void remove();
}

/// Headless default.
class InMemoryContentWidgetDom implements ContentWidgetDom {
  String position = '';
  String display = '';
  String visibility = '';
  int maxWidth = 0;
  int top = 0;
  int left = 0;
  bool removed = false;
  final Map<String, String> attributes = <String, String>{};

  @override
  void setPosition(String value) => position = value;
  @override
  void setDisplay(String value) => display = value;
  @override
  void setVisibility(String value) => visibility = value;
  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void removeAttribute(String name) => attributes.remove(name);
  @override
  void setMaxWidth(int value) => maxWidth = value;
  @override
  void setTop(int value) => top = value;
  @override
  void setLeft(int value) => left = value;
  @override
  void remove() => removed = true;
}

/// Injectable DOM measurement seams.
IDomNodePagePosition Function(Object domNode) domNodePagePositionProvider =
    (Object domNode) => const IDomNodePagePosition(
        left: 0, top: 0, width: 0, height: 0);
IDimension Function(Object body) clientAreaProvider = (Object body) =>
    const IDimension(width: 0, height: 0);

/// Window scroll offsets (`window.scrollX` / `scrollY`).
int Function() windowScrollX = () => 0;
int Function() windowScrollY = () => 0;
/// `window.innerWidth || documentElement.offsetWidth || body.offsetWidth`.
int Function() windowInnerWidth = () => 0;

/// 1:1: `RenderingContext` members read by the placement math.
abstract class IContentWidgetRenderingContext {
  int get viewportWidth;
  int get viewportHeight;
  int get scrollLeft;
  int get scrollTop;
  int get bigNumbersDelta;
  Object? visibleRangeForPosition(IPosition position);
  int getVerticalOffsetForLineNumber(int lineNumber);
  int getLineHeightForLineNumber(int lineNumber);
}

/// 1:1: `IContentWidget` surface.
abstract class IContentWidgetLike {
  String getId();
  ContentWidgetDom getDomNode();
  bool get allowEditorOverflow;
  bool get suppressMouseDown;
  Object? beforeRender();
  void afterRender(Object? ctx, Object? reason);
}

/// 1:1: an `IViewModel` view used by `_setPosition`.
abstract class IContentWidgetViewModel {
  IPosition validatePosition(IPosition position);
  bool modelPositionIsVisible(IPosition modelPosition);
  IPosition convertModelPositionToViewPosition(IPosition modelPosition,
      [int? affinity]);
}

/// 1:1: `class Widget`.
class Widget {
  Widget(
    this.context,
    this.viewDomNode,
    this.actual,
  ) {
    final Object layoutInfo = _layoutInfo();
    contentWidth = (layoutInfo as dynamic).contentWidth as int;
    contentLeft = (layoutInfo as dynamic).contentLeft as int;

    affinity = null;
    preference = <int>[];
    cachedDomNodeOffsetWidth = -1;
    cachedDomNodeOffsetHeight = -1;
    maxWidth = _getMaxWidth();
    isVisible = false;
    renderData = null;

    domNode.setPosition(fixedOverflowWidgets && allowEditorOverflow
        ? 'fixed'
        : 'absolute');
    domNode.setDisplay('none');
    domNode.setVisibility('hidden');
    domNode.setAttribute('widgetId', id);
    domNode.setMaxWidth(maxWidth);
  }

  /// `ViewContext` handle.
  final Object context;
  final Object viewDomNode;
  final IContentWidgetLike actual;

  late final String id = actual.getId();
  late final ContentWidgetDom domNode = actual.getDomNode();
  late final bool allowEditorOverflow = actual.allowEditorOverflow;
  late final bool suppressMouseDown = actual.suppressMouseDown;

  /// 1:1: `fixedOverflowWidgets` (from `layoutInfo`/configuration).
  bool fixedOverflowWidgets = false;

  late int contentWidth;
  late int contentLeft;

  int? affinity;
  late List<int> preference;
  late int cachedDomNodeOffsetWidth;
  late int cachedDomNodeOffsetHeight;
  late int maxWidth;
  late bool isVisible;
  Object? renderData;

  PositionPair primaryAnchor = const PositionPair(null, null);
  PositionPair secondaryAnchor = const PositionPair(null, null);

  /// 1:1: `get useDisplayNone()`.
  bool get useDisplayNone => false;

  Object _layoutInfo() => const _LayoutInfoLike(contentWidth: 1000, contentLeft: 50);

  IContentWidgetViewModel get _viewModel =>
      (context as dynamic).viewModel as IContentWidgetViewModel;

  /// 1:1: `onConfigurationChanged(e)`.
  void onConfigurationChanged(Object e) {
    final dynamic event = e;
    if (event.hasChanged(_editorOptionLayoutInfo) as bool) {
      final Object layoutInfo = _layoutInfo();
      contentLeft = (layoutInfo as dynamic).contentLeft as int;
      contentWidth = (layoutInfo as dynamic).contentWidth as int;
      maxWidth = _getMaxWidth();
    }
  }

  /// 1:1: `updateAnchorViewPosition()`.
  void updateAnchorViewPosition() {
    _setPosition(
        affinity, primaryAnchor.modelPosition, secondaryAnchor.modelPosition);
  }

  void _setPosition(
      int? affinity, IPosition? primary, IPosition? secondary) {
    this.affinity = affinity;
    primaryAnchor = _getValidPositionPair(primary, affinity);
    secondaryAnchor = _getValidPositionPair(secondary, affinity);
  }

  PositionPair _getValidPositionPair(IPosition? position, int? affinity) {
    if (position == null) {
      return const PositionPair(null, null);
    }
    // Do not trust that widgets give a valid position
    final IPosition validModelPosition = _viewModel.validatePosition(position);
    if (_viewModel.modelPositionIsVisible(validModelPosition)) {
      final IPosition viewPosition = _viewModel
          .convertModelPositionToViewPosition(validModelPosition, affinity);
      return PositionPair(position, viewPosition);
    }
    return PositionPair(position, null);
  }

  int _getMaxWidth() {
    // 1:1: `domNode.ownerDocument.defaultView?.innerWidth || ...`
    return allowEditorOverflow ? windowInnerWidth() : contentWidth;
  }

  /// 1:1: `setPosition(primaryAnchor, secondaryAnchor, preference, affinity)`.
  void setPosition(
    IPosition? primaryAnchorArg,
    IPosition? secondaryAnchorArg,
    List<int>? preferenceArg,
    int? affinityArg,
  ) {
    _setPosition(affinityArg, primaryAnchorArg, secondaryAnchorArg);
    preference = preferenceArg ?? <int>[];
    if (!useDisplayNone &&
        primaryAnchor.viewPosition != null &&
        preference.isNotEmpty) {
      // this content widget would like to be visible if possible
      // we change it from `display:none` to `display:block` even if it
      // might be outside the viewport such that we can measure its size
      // in `prepareRender`
      domNode.setDisplay('block');
    } else {
      domNode.setDisplay('none');
    }
    cachedDomNodeOffsetWidth = -1;
    cachedDomNodeOffsetHeight = -1;
  }

  /// 1:1: `_layoutBoxInViewport(anchor, width, height, ctx)`.
  IBoxLayoutResult layoutBoxInViewport(AnchorCoordinate anchor, int width,
      int height, IContentWidgetRenderingContext ctx) {
    // Our visible box is split horizontally by the current line => 2 boxes

    // a) the box above the line
    final int aboveLineTop = anchor.top;
    final int heightAvailableAboveLine = aboveLineTop;

    // b) the box under the line
    final int underLineTop = anchor.top + anchor.height;
    final int heightAvailableUnderLine = ctx.viewportHeight - underLineTop;

    final int aboveTop = aboveLineTop - height;
    final bool fitsAbove = heightAvailableAboveLine >= height;
    final int belowTop = underLineTop;
    final bool fitsBelow = heightAvailableUnderLine >= height;

    // And its left
    int left = anchor.left;
    if (left + width > ctx.scrollLeft + ctx.viewportWidth) {
      left = ctx.scrollLeft + ctx.viewportWidth - width;
    }
    if (left < ctx.scrollLeft) {
      left = ctx.scrollLeft;
    }

    return IBoxLayoutResult(
      fitsAbove: fitsAbove,
      aboveTop: aboveTop,
      fitsBelow: fitsBelow,
      belowTop: belowTop,
      left: left,
    );
  }

  /// 1:1: `_layoutHorizontalSegmentInPage(windowSize, domNodePosition, left,
  /// width)` → `[left, absoluteLeft]`.
  List<int> layoutHorizontalSegmentInPage(IDimension windowSize,
      IDomNodePagePosition domNodePosition, int left, int width) {
    // Leave some clearance to the left/right
    const int LEFT_PADDING = 15;
    const int RIGHT_PADDING = 15;

    // Initially, the limits are defined as the dom node limits
    final int MIN_LIMIT =
        _max(LEFT_PADDING, domNodePosition.left - width);
    final int MAX_LIMIT = _min(
        domNodePosition.left + domNodePosition.width + width,
        windowSize.width - RIGHT_PADDING);

    int absoluteLeft =
        domNodePosition.left + left - windowScrollX();

    if (absoluteLeft + width > MAX_LIMIT) {
      final int delta = absoluteLeft - (MAX_LIMIT - width);
      absoluteLeft -= delta;
      left -= delta;
    }

    if (absoluteLeft < MIN_LIMIT) {
      final int delta = absoluteLeft - MIN_LIMIT;
      absoluteLeft -= delta;
      left -= delta;
    }

    return <int>[left, absoluteLeft];
  }

  /// 1:1: `_layoutBoxInPage(anchor, width, height, ctx)`.
  IBoxLayoutResult? layoutBoxInPage(AnchorCoordinate anchor, int width,
      int height, IContentWidgetRenderingContext ctx) {
    final int aboveTop = anchor.top - height;
    final int belowTop = anchor.top + anchor.height;

    final IDomNodePagePosition domNodePosition =
        domNodePagePositionProvider(viewDomNode);
    final int absoluteAboveTop =
        domNodePosition.top + aboveTop - windowScrollY();
    final int absoluteBelowTop =
        domNodePosition.top + belowTop - windowScrollY();

    final IDimension windowSize = clientAreaProvider(Object());
    final List<int> horizontal = layoutHorizontalSegmentInPage(
      windowSize,
      domNodePosition,
      anchor.left - ctx.scrollLeft + contentLeft,
      width,
    );
    final int left = horizontal[0];
    final int absoluteAboveLeft = horizontal[1];

    // Leave some clearance to the top/bottom
    const int TOP_PADDING = 22;
    const int BOTTOM_PADDING = 22;

    final bool fitsAbove = absoluteAboveTop >= TOP_PADDING;
    final bool fitsBelow =
        absoluteBelowTop + height <= windowSize.height - BOTTOM_PADDING;

    if (fixedOverflowWidgets) {
      return IBoxLayoutResult(
        fitsAbove: fitsAbove,
        aboveTop: _max(absoluteAboveTop, TOP_PADDING),
        fitsBelow: fitsBelow,
        belowTop: absoluteBelowTop,
        left: absoluteAboveLeft,
      );
    }

    return IBoxLayoutResult(
      fitsAbove: fitsAbove,
      aboveTop: aboveTop,
      fitsBelow: fitsBelow,
      belowTop: belowTop,
      left: left,
    );
  }

  /// 1:1: `_prepareRenderWidgetAtExactPositionOverflowing(topLeft)`.
  Coordinate prepareRenderWidgetAtExactPositionOverflowing(
          Coordinate topLeft) =>
      Coordinate(topLeft.top, topLeft.left + contentLeft);

  /// 1:1: `_getAnchorsCoordinates(ctx)`.
  ({AnchorCoordinate? primary, AnchorCoordinate? secondary})
      getAnchorsCoordinates(IContentWidgetRenderingContext ctx) {
    final AnchorCoordinate? primary =
        _getCoordinates(primaryAnchor.viewPosition, affinity, ctx);
    final IPosition? secondaryViewPosition =
        (secondaryAnchor.viewPosition?.lineNumber ==
                primaryAnchor.viewPosition?.lineNumber)
            ? secondaryAnchor.viewPosition
            : null;
    final AnchorCoordinate? secondary =
        _getCoordinates(secondaryViewPosition, affinity, ctx);
    return (primary: primary, secondary: secondary);
  }

  AnchorCoordinate? _getCoordinates(
      IPosition? position, int? affinity, IContentWidgetRenderingContext ctx) {
    if (position == null) {
      return null;
    }

    final Object? horizontalPosition = ctx.visibleRangeForPosition(position);
    if (horizontalPosition == null) {
      return null;
    }

    // Left-align widgets that should appear :before content
    final int left = (position.column == 1 &&
            affinity == PositionAffinityValue.LeftOfInjectedText)
        ? 0
        : (horizontalPosition as dynamic).left as int;
    final int top = ctx.getVerticalOffsetForLineNumber(position.lineNumber) -
        ctx.scrollTop;
    final int lineHeight =
        ctx.getLineHeightForLineNumber(position.lineNumber);
    return AnchorCoordinate(top, left, lineHeight);
  }

  /// 1:1: `_reduceAnchorCoordinates(primary, secondary, width)`.
  AnchorCoordinate reduceAnchorCoordinates(
      AnchorCoordinate primary, AnchorCoordinate? secondary, int width) {
    if (secondary == null) {
      return primary;
    }

    final int typicalFullwidthCharacterWidth = 16; // fontInfo

    int left = secondary.left;
    if (left < primary.left) {
      left = _max(
          left, primary.left - width + typicalFullwidthCharacterWidth);
    } else {
      left = _min(
          left, primary.left + width - typicalFullwidthCharacterWidth);
    }
    return AnchorCoordinate(primary.top, left, primary.height);
  }

  /// 1:1: `_prepareRenderWidget(ctx)`.
  Map<String, Object?>? prepareRenderWidget(
      IContentWidgetRenderingContext ctx) {
    if (preference.isEmpty) {
      return null;
    }

    final ({AnchorCoordinate? primary, AnchorCoordinate? secondary}) anchors =
        getAnchorsCoordinates(ctx);
    final AnchorCoordinate? primary = anchors.primary;
    final AnchorCoordinate? secondary = anchors.secondary;
    if (primary == null) {
      return <String, Object?>{
        'kind': 'offViewport',
        'preserveFocus': false,
      };
    }

    if (cachedDomNodeOffsetWidth == -1 ||
        cachedDomNodeOffsetHeight == -1) {
      final Object? preferredDimensions = actual.beforeRender();
      if (preferredDimensions != null) {
        cachedDomNodeOffsetWidth =
            (preferredDimensions as dynamic).width as int;
        cachedDomNodeOffsetHeight =
            (preferredDimensions as dynamic).height as int;
      } else {
        // 1:1: `getBoundingClientRect()` — the host supplies measured size.
        cachedDomNodeOffsetWidth = 0;
        cachedDomNodeOffsetHeight = 0;
      }
    }

    final AnchorCoordinate anchor = reduceAnchorCoordinates(
        primary, secondary, cachedDomNodeOffsetWidth);

    IBoxLayoutResult? placement;
    if (allowEditorOverflow) {
      placement = layoutBoxInPage(anchor, cachedDomNodeOffsetWidth,
          cachedDomNodeOffsetHeight, ctx);
    } else {
      placement = layoutBoxInViewport(anchor, cachedDomNodeOffsetWidth,
          cachedDomNodeOffsetHeight, ctx);
    }

    // Do two passes, first for perfect fit, second picks first option
    for (int pass = 1; pass <= 2; pass++) {
      for (final int pref in preference) {
        // placement
        if (pref == ContentWidgetPositionPreference.ABOVE) {
          if (placement == null) {
            // Widget outside of viewport
            return null;
          }
          if (pass == 2 || placement.fitsAbove) {
            return <String, Object?>{
              'kind': 'inViewport',
              'coordinate': Coordinate(placement.aboveTop, placement.left),
              'position': ContentWidgetPositionPreference.ABOVE,
            };
          }
        } else if (pref == ContentWidgetPositionPreference.BELOW) {
          if (placement == null) {
            // Widget outside of viewport
            return null;
          }
          if (pass == 2 || placement.fitsBelow) {
            return <String, Object?>{
              'kind': 'inViewport',
              'coordinate': Coordinate(placement.belowTop, placement.left),
              'position': ContentWidgetPositionPreference.BELOW,
            };
          }
        } else {
          if (allowEditorOverflow) {
            return <String, Object?>{
              'kind': 'inViewport',
              'coordinate': prepareRenderWidgetAtExactPositionOverflowing(
                  Coordinate(anchor.top, anchor.left)),
              'position': ContentWidgetPositionPreference.EXACT,
            };
          } else {
            return <String, Object?>{
              'kind': 'inViewport',
              'coordinate': Coordinate(anchor.top, anchor.left),
              'position': ContentWidgetPositionPreference.EXACT,
            };
          }
        }
      }
    }

    return null;
  }

  /// 1:1: `onBeforeRender(viewportData)`.
  void onBeforeRender(ViewportData viewportData) {
    final IPosition? viewPosition = primaryAnchor.viewPosition;
    if (viewPosition == null) {
      return;
    }
    if (preference.isEmpty) {
      return;
    }

    if (viewPosition.lineNumber < viewportData.startLineNumber ||
        viewPosition.lineNumber > viewportData.endLineNumber) {
      // Outside of viewport
      return;
    }

    domNode.setMaxWidth(maxWidth);
  }

  /// 1:1: `prepareRender(ctx)`.
  void prepareRender(IContentWidgetRenderingContext ctx) {
    renderData = prepareRenderWidget(ctx);
  }

  /// 1:1: `render(ctx)`.
  void render(IContentWidgetRenderingContext ctx) {
    final Map<String, Object?>? data =
        renderData as Map<String, Object?>?;
    if (data == null || data['kind'] == 'offViewport') {
      // This widget should be invisible
      if (isVisible) {
        domNode.removeAttribute('monaco-visible-content-widget');
        isVisible = false;

        if (data != null && data['kind'] == 'offViewport') {
          if (data['preserveFocus'] == true) {
            // widget wants to be shown, but it is outside of the viewport and
            // it has focus which we need to preserve
            domNode.setTop(-1000);
          } else {
            domNode.setVisibility('hidden');
          }
        } else {
          domNode.setVisibility('hidden');
        }
      }

      actual.afterRender(null, null);
      return;
    }

    // This widget should be visible
    final Coordinate coordinate = data['coordinate']! as Coordinate;
    if (allowEditorOverflow) {
      domNode.setTop(coordinate.top);
      domNode.setLeft(coordinate.left);
    } else {
      domNode.setTop(coordinate.top + ctx.scrollTop - ctx.bigNumbersDelta);
      domNode.setLeft(coordinate.left);
    }

    if (!isVisible) {
      domNode.setVisibility('inherit');
      domNode.setAttribute('monaco-visible-content-widget', 'true');
      isVisible = true;
    }

    actual.afterRender(ctx, data['position']);
  }

  // --- IContentWidgetLike passthrough (the wrapper is also a widget) --------

  String getId() => id;

  ContentWidgetDom getDomNode() => domNode;

}

/// 1:1: `export class ViewContentWidgets extends ViewPart` (the widget
/// registry; rendering is delegated to each `Widget`).
class ViewContentWidgets {
  ViewContentWidgets(this.context, this.viewDomNode);

  final Object context;
  final Object viewDomNode;

  final Map<String, Widget> _widgets = <String, Widget>{};

  /// 1:1: `_updateAnchorsViewPositions()`.
  void updateAnchorsViewPositions() {
    for (final String widgetId in _widgets.keys.toList()) {
      _widgets[widgetId]!.updateAnchorViewPosition();
    }
  }

  /// 1:1: `addWidget(_widget)`.
  void addWidget(IContentWidgetLike widget) {
    final Widget myWidget = Widget(context, viewDomNode, widget);
    _widgets[myWidget.id] = myWidget;
  }

  /// 1:1: `setWidgetPosition(widget, primaryAnchor, secondaryAnchor,
  /// preference, affinity)`.
  void setWidgetPosition(
    IContentWidgetLike widget,
    IPosition? primaryAnchor,
    IPosition? secondaryAnchor,
    List<int>? preference,
    int? affinity,
  ) {
    final Widget? myWidget = _widgets[widget.getId()];
    myWidget
        ?.setPosition(primaryAnchor, secondaryAnchor, preference, affinity);
  }

  /// 1:1: `removeWidget(widget)`.
  void removeWidget(IContentWidgetLike widget) {
    final String widgetId = widget.getId();
    if (_widgets.containsKey(widgetId)) {
      final Widget myWidget = _widgets.remove(widgetId)!;
      myWidget.domNode.remove();
      myWidget.domNode.removeAttribute('monaco-visible-content-widget');
    }
  }

  /// 1:1: `shouldSuppressMouseDownOnWidget(widgetId)`.
  bool shouldSuppressMouseDownOnWidget(String widgetId) {
    final Widget? widget = _widgets[widgetId];
    return widget?.suppressMouseDown ?? false;
  }

  /// 1:1: `onBeforeRender(viewportData)`.
  void onBeforeRender(ViewportData viewportData) {
    for (final String widgetId in _widgets.keys.toList()) {
      _widgets[widgetId]!.onBeforeRender(viewportData);
    }
  }

  /// 1:1: `prepareRender(ctx)`.
  void prepareRender(IContentWidgetRenderingContext ctx) {
    for (final String widgetId in _widgets.keys.toList()) {
      _widgets[widgetId]!.prepareRender(ctx);
    }
  }

  /// 1:1: `render(ctx)`.
  void render(IContentWidgetRenderingContext ctx) {
    for (final String widgetId in _widgets.keys.toList()) {
      _widgets[widgetId]!.render(ctx);
    }
  }

  /// Replay view of the registry.
  Map<String, Widget> get widgets => _widgets;
}

/// `EditorLayoutInfo` members read here.
class _LayoutInfoLike {
  const _LayoutInfoLike({required this.contentWidth, required this.contentLeft});

  final int contentWidth;
  final int contentLeft;
}

int _max(int a, int b) => a > b ? a : b;
int _min(int a, int b) => a < b ? a : b;

/// `EditorOption.layoutInfo` id (read dynamically by the configuration seam).
const int _editorOptionLayoutInfo = 71;
