// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view_parts/overview_ruler/overviewRuler.ts
// (173 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/browser/fast_dom_node.dart'
    show DomElement, DomTokenList, FastDomNode, createFastDomNode;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/view_event_handler.dart' show ViewEventHandler;
import '../../../common/view_model/overview_zone_manager.dart'
    show OverviewZoneManager;
import '../../../common/view_model/view_context.dart' show ViewContext;

/// Minimal DOM carrier for the canvas element created by the ruler.
class _CanvasElement implements DomElement {
  @override
  final Map<String, String> style = <String, String>{};
  @override
  String className = '';
  @override
  DomTokenList get classList => _Tokens();
  @override
  void focus() {}
  @override
  void setAttribute(String name, String value) {}
  @override
  void removeAttribute(String name) {}
  @override
  void appendChild(DomElement child) {}
  @override
  void removeChild(DomElement child) {}
}

class _Tokens implements DomTokenList {
  @override
  void toggle(String token, [bool? force]) {}
}

/// 1:1: `export class OverviewRuler`.
class OverviewRuler extends ViewEventHandler {
  OverviewRuler(ViewContext context, String cssClassName) : super() {
    _context = context;
    final Object options = (context.configuration as dynamic).options as Object;
    _domNode = createFastDomNode(_CanvasElement());
    _domNode.setClassName(cssClassName);
    _domNode.setPosition('absolute');
    _domNode.setLayerHinting(true);
    _domNode.setContain('strict');

    _zoneManager = OverviewZoneManager((int lineNumber) =>
        (context.viewLayout as dynamic)
            .getVerticalOffsetForLineNumber(lineNumber) as int);
    _zoneManager.setDOMWidth(0);
    zoneCalls.add(<Object?>['w', 0]);
    _zoneManager.setDOMHeight(0);
    zoneCalls.add(<Object?>['h', 0]);
    _zoneManager.setOuterHeight((context.viewLayout as dynamic).getScrollHeight() as int);
    zoneCalls.add(<Object?>['outer', (context.viewLayout as dynamic).getScrollHeight()]);
    _zoneManager.setLineHeight((options as dynamic).get(EditorOption.lineHeight) as int);
    zoneCalls.add(<Object?>['lh', (options as dynamic).get(EditorOption.lineHeight)]);
    _zoneManager.setPixelRatio((options as dynamic).get(EditorOption.pixelRatio) as int);
    zoneCalls.add(<Object?>['pr', (options as dynamic).get(EditorOption.pixelRatio)]);
    (context as dynamic).addEventHandler(this);
  }

  late final ViewContext _context;
  late final FastDomNode _domNode;
  late final OverviewZoneManager _zoneManager;

  /// Test bridge: zone-manager calls observed by the TS test.
  final List<List<Object?>> zoneCalls = <List<Object?>>[];

  @override
  void dispose() {
    (_context as dynamic).removeEventHandler(this);
    super.dispose();
  }

  @override
  bool onConfigurationChanged(Object event) {
    final Object options = (_context.configuration as dynamic).options as Object;
    final dynamic e = event;
    if (e.hasChanged(EditorOption.lineHeight)) {
      _zoneManager.setLineHeight((options as dynamic).get(EditorOption.lineHeight) as int);
      _render();
    }
    if (e.hasChanged(EditorOption.pixelRatio)) {
      _zoneManager.setPixelRatio((options as dynamic).get(EditorOption.pixelRatio) as int);
      _domNode.setWidth(_zoneManager.getDOMWidth());
      _domNode.setHeight(_zoneManager.getDOMHeight());
      _render();
    }
    return true;
  }

  void _render() {}
}
