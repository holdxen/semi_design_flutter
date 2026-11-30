// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/features/overviewRulerFeature.ts
// (175 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../../base/browser/dom.dart' as dom
    show DomElement, EventType, addDisposableListener, document;
import '../../../../../base/browser/fast_dom_node.dart' as fdn
    show DomElement, DomTokenList, FastDomNode, createFastDomNode;
import '../../../../../base/common/lifecycle.dart' show Disposable, toDisposable;

/// Minimal DOM carrier for `FastDomNode` in the Dart port.
class _Element implements fdn.DomElement {
  @override
  final Map<String, String> style = <String, String>{};
  @override
  String className = '';
  @override
  fdn.DomTokenList get classList => _Tokens();
  @override
  void focus() {}
  @override
  void setAttribute(String name, String value) {}
  @override
  void removeAttribute(String name) {}
  @override
  void appendChild(fdn.DomElement child) {}
  @override
  void removeChild(fdn.DomElement child) {}
}

class _Tokens implements fdn.DomTokenList {
  @override
  void toggle(String token, [bool? force]) {}
}

/// 1:1: `export class OverviewRulerFeature`.
class OverviewRulerFeature extends Disposable {
  OverviewRulerFeature(
    Object editors,
    dom.DomElement rootElement,
    Object diffModel,
    Object rootWidth,
    Object rootHeight,
    Object modifiedEditorLayoutInfo,
    Object themeService,
  ) : super() {
    rootElement.classList.add('has-diff-overview');
    register(toDisposable(
        () => rootElement.classList.remove('has-diff-overview')));

    final fdn.FastDomNode viewportDomElement = fdn.createFastDomNode(_Element());
    viewportDomElement.setClassName('diffViewport');
    viewportDomElement.setPosition('absolute');

    final dom.DomElement diffOverviewRoot = dom.document.createElement('div');
    diffOverviewRoot.className = 'diffOverview';
    diffOverviewRoot.style['position'] = 'absolute';
    diffOverviewRoot.style['top'] = '0px';
    diffOverviewRoot.style['width'] = '${ENTIRE_DIFF_OVERVIEW_WIDTH}px';
    final dom.DomElement viewportNode = dom.document.createElement('div');
    viewportNode.className = 'diffViewport';
    diffOverviewRoot.appendChild(viewportNode);
    rootElement.appendChild(diffOverviewRoot);
    register(toDisposable(() {}));

    register(dom.addDisposableListener(diffOverviewRoot, dom.EventType.POINTER_DOWN,
        (Object e) {
      (editors as dynamic).modified.delegateVerticalScrollbarPointerDown(e);
    }));
    register(dom.addDisposableListener(diffOverviewRoot, dom.EventType.MOUSE_WHEEL,
        (Object e) {
      (editors as dynamic).modified.delegateScrollFromMouseWheelEvent(e);
    }, <String, Object?>{'passive': false}));
    register(toDisposable(() {}));

    _layout(viewportDomElement, diffOverviewRoot, rootWidth, rootHeight,
        modifiedEditorLayoutInfo);
  }

  static const int ONE_OVERVIEW_WIDTH = 15;
  static const int ENTIRE_DIFF_OVERVIEW_WIDTH = ONE_OVERVIEW_WIDTH * 2;

  final int width = ENTIRE_DIFF_OVERVIEW_WIDTH;

  void _layout(
    fdn.FastDomNode viewport,
    dynamic root,
    Object widthObservable,
    Object heightObservable,
    Object layoutInfoObservable,
  ) {
    final Object? layoutInfo = (layoutInfoObservable as dynamic).read(null);
    if (layoutInfo == null) {
      viewport.setTop(0);
      viewport.setHeight(0);
    }
    root.style['height'] =
        '${(heightObservable as dynamic).read(null)}px';
    root.style['left'] =
        '${((widthObservable as dynamic).read(null) as int) - ENTIRE_DIFF_OVERVIEW_WIDTH}px';
    viewport.setWidth(ENTIRE_DIFF_OVERVIEW_WIDTH);
  }
}
