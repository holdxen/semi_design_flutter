// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/view/viewOverlays.ts (268 lines).
// Translated 1:1. Do not refactor.
// Adaptations: DOM nodes, ViewContext and rendering contexts are carriers;
// dynamic calls mirror the erased interfaces.
// ---------------------------------------------------------------------------

import '../../../base/browser/fast_dom_node.dart' show createFastDomNode;
import '../../common/config/font_info.dart' show BareFontInfo;
import '../../common/core/string_builder.dart' show StringBuilder;
import '../config/dom_font_info.dart' show applyFontInfo;
import './view_layer.dart'
    show ILineFactory, IVisibleLine, VisibleLinesCollection;
import '../../common/view_model/view_context.dart' show ViewContext;

/// 1:1: `export class ViewOverlays extends ViewPart`.
void _applyFontInfo(Object node, Object fontInfo) {
  if (fontInfo is BareFontInfo) {
    applyFontInfo(node, fontInfo);
  }
}

typedef VisibleLinesFactory = Object Function(dynamic context, Object lineFactory);

class ViewOverlays {
  ViewOverlays(dynamic context, [VisibleLinesFactory? createVisibleLines]) {
    _viewContext = context;
    final Object lineFactory =
        _LineFactory(() => ViewOverlayLine(_dynamicOverlays));
    _visibleLines = (createVisibleLines ?? _defaultVisibleLines)(context, lineFactory);
    domNode = (_visibleLines as dynamic).domNode;
    final dynamic options = context.configuration.options;
    _applyFontInfo(domNode, options.get('fontInfo'));
    (domNode as dynamic).setClassName('view-overlays');
  }

  late final dynamic _viewContext;
  late final dynamic _visibleLines;

  static Object _defaultVisibleLines(dynamic context, Object lineFactory) =>
      VisibleLinesCollection<ViewOverlayLine>(
          context as ViewContext, lineFactory as ILineFactory<ViewOverlayLine>);
  late final Object domNode;
  final List<dynamic> _dynamicOverlays = <dynamic>[];
  bool _isFocused = false;

  Object getDomNode() => domNode;

  /// 1:1: `addDynamicOverlay(overlay)`.
  void addDynamicOverlay(dynamic overlay) =>
      _dynamicOverlays.add(overlay);

  bool shouldRender() => false;

  void dispose() {
    for (final dynamic overlay in _dynamicOverlays) {
      overlay.dispose();
    }
    _dynamicOverlays.clear();
  }

  /// 1:1: event handlers.
  bool onConfigurationChanged(dynamic e) {
    (_visibleLines as dynamic).onConfigurationChanged(e as dynamic);
    final dynamic options = _viewContext.configuration.options;
    _applyFontInfo(domNode, options.get('fontInfo'));
    return true;
  }

  bool onFlushed(dynamic e) => (_visibleLines as dynamic).onFlushed(e as dynamic);
  bool onFocusChanged(dynamic e) {
    _isFocused = e.isFocused as bool;
    return true;
  }

  bool onLinesChanged(dynamic e) => (_visibleLines as dynamic).onLinesChanged(e as dynamic);
  bool onLinesDeleted(dynamic e) => (_visibleLines as dynamic).onLinesDeleted(e as dynamic);
  bool onLinesInserted(dynamic e) => (_visibleLines as dynamic).onLinesInserted(e as dynamic);
  bool onScrollChanged(dynamic e) =>
      (_visibleLines as dynamic).onScrollChanged(e as dynamic) || true;
  bool onTokensChanged(dynamic e) =>
      (_visibleLines as dynamic).onTokensChanged(e as dynamic);
  bool onZonesChanged(dynamic e) => (_visibleLines as dynamic).onZonesChanged(e as dynamic);

  void prepareRender(dynamic ctx) {
    final List<dynamic> toRender = _dynamicOverlays
        .where((dynamic overlay) => overlay.shouldRender() as bool)
        .toList();
    for (final dynamic overlay in toRender) {
      overlay.prepareRender(ctx);
      overlay.onDidRender();
    }
  }

  void render(dynamic ctx) {
    _viewOverlaysRender(ctx);
    (domNode as dynamic).toggleClassName('focused', _isFocused);
  }

  /// 1:1: `_viewOverlaysRender(ctx)`.
  void _viewOverlaysRender(dynamic ctx) {
    (_visibleLines as dynamic).renderLines(ctx.viewportData as dynamic);
  }
}

/// 1:1: `export class ViewOverlayLine implements IVisibleLine`.
class ViewOverlayLine implements IVisibleLine {
  ViewOverlayLine(this._dynamicOverlays);

  final List<dynamic> _dynamicOverlays;
  dynamic _domNode;
  String? _renderedContent;

  @override
  Object? getDomNode() => _domNode?.domNode;

  @override
  void setDomNode(Object domNode) =>
      _domNode = (createFastDomNode as dynamic)(domNode);

  @override
  void onContentChanged() {}

  @override
  void onTokensChanged() {}

  @override
  bool renderLine(int lineNumber, num deltaTop, num lineHeight,
      dynamic viewportData, StringBuilder sb) {
    String result = '';
    for (final dynamic overlay in _dynamicOverlays) {
      result += overlay.render(
          (viewportData as dynamic).startLineNumber as int, lineNumber) as String;
    }
    if (_renderedContent == result) {
      return false;
    }
    _renderedContent = result;
    sb.appendString('<div style="top:');
    sb.appendString(deltaTop.toString());
    sb.appendString('px;height:');
    sb.appendString(lineHeight.toString());
    sb.appendString('px;line-height:');
    sb.appendString(lineHeight.toString());
    sb.appendString('px;">');
    sb.appendString(result);
    sb.appendString('</div>');
    return true;
  }

  @override
  void layoutLine(int lineNumber, num deltaTop, num lineHeight) {
    if (_domNode != null) {
      _domNode!.setTop(deltaTop);
      _domNode!.setHeight(lineHeight);
      _domNode!.setLineHeight(lineHeight);
    }
  }
}

/// 1:1: `export class ContentViewOverlays extends ViewOverlays`.
class ContentViewOverlays extends ViewOverlays {
  ContentViewOverlays(dynamic context, [VisibleLinesFactory? factory])
      : super(context, factory) {
    final dynamic options = context.configuration.options;
    final dynamic layoutInfo = options.get('layoutInfo');
    _contentWidth = layoutInfo.contentWidth as num;
    (domNode as dynamic).setHeight(0);
  }

  late final num _contentWidth;

  @override
  bool onConfigurationChanged(dynamic e) {
    final dynamic options = _viewContext.configuration.options;
    final dynamic layoutInfo = options.get('layoutInfo');
    _contentWidth = layoutInfo.contentWidth as num;
    return super.onConfigurationChanged(e) || true;
  }

  @override
  bool onScrollChanged(dynamic e) =>
      super.onScrollChanged(e) || (e.scrollWidthChanged as bool);

  @override
  void _viewOverlaysRender(dynamic ctx) {
    super._viewOverlaysRender(ctx);
    final num scrollWidth = ctx.scrollWidth as num;
    (domNode as dynamic).setWidth(
        scrollWidth > _contentWidth ? scrollWidth : _contentWidth);
  }
}

/// 1:1: `export class MarginViewOverlays extends ViewOverlays`.
class MarginViewOverlays extends ViewOverlays {
  MarginViewOverlays(dynamic context, [VisibleLinesFactory? factory])
      : super(context, factory) {
    final dynamic options = context.configuration.options;
    final dynamic layoutInfo = options.get('layoutInfo');
    _contentLeft = layoutInfo.contentLeft as num;
    (domNode as dynamic).setClassName('margin-view-overlays');
    (domNode as dynamic).setWidth(1);
    _applyFontInfo(domNode, options.get('fontInfo'));
  }

  late final num _contentLeft;

  @override
  bool onConfigurationChanged(dynamic e) {
    final dynamic options = _viewContext.configuration.options;
    _applyFontInfo(domNode, options.get('fontInfo'));
    final dynamic layoutInfo = options.get('layoutInfo');
    _contentLeft = layoutInfo.contentLeft as num;
    return super.onConfigurationChanged(e) || true;
  }

  @override
  bool onScrollChanged(dynamic e) =>
      super.onScrollChanged(e) || (e.scrollHeightChanged as bool);

  @override
  void _viewOverlaysRender(dynamic ctx) {
    super._viewOverlaysRender(ctx);
    final num scrollHeight = ctx.scrollHeight as num;
    (domNode as dynamic).setHeight(
        scrollHeight < 1000000 ? scrollHeight : 1000000);
    (domNode as dynamic).setWidth(_contentLeft);
  }
}

class _LineFactory<T extends IVisibleLine> implements ILineFactory<T> {
  _LineFactory(this._create);
  final T Function() _create;

  @override
  T createLine() => _create();
}
