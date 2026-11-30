// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/overlay_widgets/overlayWidgets.ts
// (241 lines). Translated 1:1. Do not refactor.
//
// Adaptations: FastDomNode / DOM element creation and `getDomNodePagePosition`
// are injectable narrow carriers so the view part can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/browser/fast_dom_node.dart' show createFastDomNode;
import '../../../../base/browser/dom.dart' as dom
    show IDomNodePagePosition, document, getDomNodePagePosition;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/view_event_handler.dart' show ViewEventHandler;
import '../../editor_browser.dart' show OverlayWidgetPositionPreference;

/// 1:1: `interface IWidgetData` domain: the DOM element carried by a FastDomNode.
abstract class IOverlayWidgetElement {
  Map<String, Object?> get style;
  int get clientHeight;
  int get clientWidth;
  Object? get parentElement;
  void remove();
}

/// 1:1: `FastDomNode<HTMLElement>` subset used here.
abstract class IOverlayWidgetNode {
  IOverlayWidgetElement get domNode;
  void setAttribute(String name, String value);
  void setClassName(String className);
  void setPosition(String value);
  void setTop(Object value);
  void setLeft(Object value);
  void setRight(Object value);
  void setWidth(Object value);
  void appendChild(IOverlayWidgetNode child);
}

/// 1:1: `IOverlayWidgetPosition`.
class IOverlayWidgetPosition {
  IOverlayWidgetPosition(this.preference, [this.stackOrdinal]);
  final Object? preference;
  final int? stackOrdinal;
}

/// 1:1: `IOverlayWidget` subset used by this view part.
abstract class IOverlayWidget {
  String getId();
  Object getDomNode();
  bool get allowEditorOverflow;
  num? getMinContentWidthInPx();
}

/// 1:1: DOM environment; production uses the ported browser carriers.
class OverlayWidgetsEnvironment {
  OverlayWidgetsEnvironment({
    this._createNode,
    this._createElement,
    this._getPagePosition,
  });

  final IOverlayWidgetNode Function(Object element)? _createNode;
  final Object Function()? _createElement;
  final dom.IDomNodePagePosition Function(Object node)? _getPagePosition;

  IOverlayWidgetNode createNode(Object element) {
    final IOverlayWidgetNode Function(Object element)? f = _createNode;
    if (f != null) return f(element);
    return createFastDomNode(element as dynamic) as IOverlayWidgetNode;
  }

  Object createElement() {
    final Object Function()? f = _createElement;
    if (f != null) return f();
    return dom.document.createElement('div');
  }

  dom.IDomNodePagePosition getPagePosition(Object node) {
    final dom.IDomNodePagePosition Function(Object node)? f = _getPagePosition;
    if (f != null) return f(node);
    return dom.getDomNodePagePosition(node as dynamic);
  }
}

class _WidgetData {
  _WidgetData(this.widget, this.preference, this.domNode);
  final IOverlayWidget widget;
  Object? preference;
  int? stack;
  final IOverlayWidgetNode domNode;
}

/// 1:1: `export class ViewOverlayWidgets extends ViewPart`.
/// The Dart port extends [ViewEventHandler] (the base of ViewPart) so the
/// context can be replayed through a narrow carrier; event handling and state
/// logic remain 1:1 with the source.
class ViewOverlayWidgets extends ViewEventHandler {
  ViewOverlayWidgets(Object context, IOverlayWidgetNode viewDomNode,
      [OverlayWidgetsEnvironment? environment])
      : _context = context,
        _viewDomNode = viewDomNode,
        _env = environment ?? OverlayWidgetsEnvironment() {
    final dynamic layoutInfo = _getOption(EditorOption.layoutInfo);
    Object field(String name) => layoutInfo is Map
        ? layoutInfo[name] as Object
        : layoutInfo.$name as Object;
    final dynamic minimap = field('minimap');
    Object mField(String name) => minimap is Map
        ? minimap[name] as Object
        : minimap.$name as Object;
    _verticalScrollbarWidth = (field('verticalScrollbarWidth') as num).toInt();
    _minimapWidth = (mField('minimapWidth') as num).toInt();
    _horizontalScrollbarHeight =
        (field('horizontalScrollbarHeight') as num).toInt();
    _editorHeight = (field('height') as num).toInt();
    _editorWidth = (field('width') as num).toInt();
    _viewDomNodeRect = dom.IDomNodePagePosition();

    _domNode = _env.createNode(_env.createElement());
    _domNode.setClassName('overlayWidgets');
    overflowingOverlayWidgetsDomNode = _env.createNode(_env.createElement());
    overflowingOverlayWidgetsDomNode.setClassName('overflowingOverlayWidgets');
  }

  final Object _context;
  final IOverlayWidgetNode _viewDomNode;
  final OverlayWidgetsEnvironment _env;
  final Map<String, _WidgetData> _widgets = <String, _WidgetData>{};
  late final IOverlayWidgetNode _domNode;
  late final IOverlayWidgetNode overflowingOverlayWidgetsDomNode;
  late dom.IDomNodePagePosition _viewDomNodeRect;
  late int _verticalScrollbarWidth;
  late int _minimapWidth;
  late int _horizontalScrollbarHeight;
  late int _editorHeight;
  late int _editorWidth;

  Object? _getOption(int id) => (contextOptions as dynamic).get(id) as Object?;

  dynamic get contextOptions => (_context as dynamic).configuration.options;

  @override
  void dispose() {
    super.dispose();
    // Widgets outlive the view, so detach their dom nodes to not keep this
    // view's DOM alive (#146841).
    for (final _WidgetData widgetData in _widgets.values) {
      final IOverlayWidgetElement domNode = widgetData.domNode.domNode;
      if (identical(domNode.parentElement, _domNode.domNode) ||
          identical(domNode.parentElement,
              overflowingOverlayWidgetsDomNode.domNode)) {
        domNode.remove();
      }
    }
    _widgets.clear();
  }

  IOverlayWidgetNode getDomNode() => _domNode;

  @override
  bool onConfigurationChanged(Object e) {
    final dynamic layoutInfo = _getOption(EditorOption.layoutInfo);
    Object field(String name) => layoutInfo is Map
        ? layoutInfo[name] as Object
        : layoutInfo.$name as Object;
    final dynamic minimap = field('minimap');
    Object mField(String name) => minimap is Map
        ? minimap[name] as Object
        : minimap.$name as Object;
    _verticalScrollbarWidth = (field('verticalScrollbarWidth') as num).toInt();
    _minimapWidth = (mField('minimapWidth') as num).toInt();
    _horizontalScrollbarHeight =
        (field('horizontalScrollbarHeight') as num).toInt();
    _editorHeight = (field('height') as num).toInt();
    _editorWidth = (field('width') as num).toInt();
    return true;
  }

  bool _widgetCanOverflow(IOverlayWidget widget) {
    final bool allowOverflow = _getOption(EditorOption.allowOverflow) as bool;
    return (widget.allowEditorOverflow) && allowOverflow;
  }

  void addWidget(IOverlayWidget widget) {
    final IOverlayWidgetNode domNode =
        _env.createNode(widget.getDomNode());
    _widgets[widget.getId()] =
        _WidgetData(widget, null, domNode);

    // This is sync because a widget wants to be in the dom
    domNode.setPosition('absolute');
    domNode.setAttribute('widgetId', widget.getId());

    if (_widgetCanOverflow(widget)) {
      overflowingOverlayWidgetsDomNode.appendChild(domNode);
    } else {
      _domNode.appendChild(domNode);
    }

    setShouldRender();
    _updateMaxMinWidth();
  }

  /// Returns true when the position actually changed, 1:1.
  bool setWidgetPosition(IOverlayWidget widget, IOverlayWidgetPosition? position) {
    final _WidgetData widgetData = _widgets[widget.getId()]!;
    final Object? preference = position?.preference;
    final int? stack = position?.stackOrdinal;
    if (widgetData.preference == preference && widgetData.stack == stack) {
      _updateMaxMinWidth();
      return false;
    }

    widgetData.preference = preference;
    widgetData.stack = stack;
    setShouldRender();
    _updateMaxMinWidth();

    return true;
  }

  void removeWidget(IOverlayWidget widget) {
    final String widgetId = widget.getId();
    if (_widgets.containsKey(widgetId)) {
      final _WidgetData widgetData = _widgets[widgetId]!;
      final IOverlayWidgetElement domNode = widgetData.domNode.domNode;
      _widgets.remove(widgetId);

      domNode.remove();
      setShouldRender();
      _updateMaxMinWidth();
    }
  }

  void _updateMaxMinWidth() {
    num maxMinWidth = 0;
    for (final _WidgetData widget in _widgets.values) {
      final num? widgetMinWidthInPx = widget.widget.getMinContentWidthInPx();
      if (widgetMinWidthInPx != null) {
        maxMinWidth = maxMinWidth > widgetMinWidthInPx
            ? maxMinWidth
            : widgetMinWidthInPx;
      }
    }
    (viewLayout as dynamic).setOverlayWidgetsMinWidth(maxMinWidth);
  }

  dynamic get viewLayout => (_context as dynamic).viewLayout;

  void _renderWidget(_WidgetData widgetData, List<num> stackCoordinates) {
    final IOverlayWidgetNode domNode = widgetData.domNode;

    if (widgetData.preference == null) {
      domNode.setTop('');
      return;
    }

    final num maxRight =
        2 * _verticalScrollbarWidth + _minimapWidth;
    final Object? preference = widgetData.preference;
    if (preference == OverlayWidgetPositionPreference.TOP_RIGHT_CORNER ||
        preference == OverlayWidgetPositionPreference.BOTTOM_RIGHT_CORNER) {
      if (preference == OverlayWidgetPositionPreference.BOTTOM_RIGHT_CORNER) {
        final num widgetHeight = domNode.domNode.clientHeight;
        domNode.setTop(
            _editorHeight - widgetHeight - 2 * _horizontalScrollbarHeight);
      } else {
        domNode.setTop(0);
      }

      if (widgetData.stack != null) {
        final int stackIndex = (preference as num).toInt();
        domNode.setTop(stackCoordinates[stackIndex]);
        stackCoordinates[stackIndex] += domNode.domNode.clientWidth;
      } else {
        domNode.setRight(maxRight);
      }
    } else if (preference == OverlayWidgetPositionPreference.TOP_CENTER) {
      domNode.domNode.style['right'] = '50%';
      if (widgetData.stack != null) {
        domNode.setTop(
            stackCoordinates[OverlayWidgetPositionPreference.TOP_CENTER]);
        stackCoordinates[OverlayWidgetPositionPreference.TOP_CENTER] +=
            domNode.domNode.clientHeight;
      } else {
        domNode.setTop(0);
      }
    } else {
      final dynamic coords = preference!;
      final num top = (coords is Map ? coords['top'] : coords.top) as num;
      final num left = (coords is Map ? coords['left'] : coords.left) as num;
      final bool fixedOverflowWidgets =
          _getOption(EditorOption.fixedOverflowWidgets) as bool;
      if (fixedOverflowWidgets && _widgetCanOverflow(widgetData.widget)) {
        // top, left are computed relative to the editor and we need them
        // relative to the page
        final dom.IDomNodePagePosition editorBoundingBox = _viewDomNodeRect;
        domNode.setTop(top + editorBoundingBox.top);
        domNode.setLeft(left + editorBoundingBox.left);
        domNode.setPosition('fixed');
      } else {
        domNode.setTop(top);
        domNode.setLeft(left);
        domNode.setPosition('absolute');
      }
    }
  }

  void prepareRender(dynamic ctx) {
    _viewDomNodeRect = _env.getPagePosition(_viewDomNode.domNode);
  }

  void render(dynamic ctx) {
    _domNode.setWidth(_editorWidth);

    final List<String> keys = _widgets.keys.toList();
    final List<num> stackCoordinates = List<num>.filled(
        OverlayWidgetPositionPreference.TOP_CENTER + 1, 0);
    keys.sort((String a, String b) =>
        ((_widgets[a]!.stack ?? 0) - (_widgets[b]!.stack ?? 0)).toInt());

    for (final String widgetId in keys) {
      _renderWidget(_widgets[widgetId]!, stackCoordinates);
    }
  }
}
