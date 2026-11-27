// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/contextview/browser/contextViewService.ts
// (82 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ContextView / layout services are injectable narrow carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Event;
import '../../../base/common/lifecycle.dart' show Disposable, IDisposable;
import '../../../base/browser/ui/contextview/contextview.dart'
    show ContextViewDOMPosition;

/// 1:1: `IContextView` subset used here.
abstract class IContextView implements IDisposable {
  void setContainer(Object? container, int position);
  void show(Object delegate);
  void layout();
  void hide(Object? data);
  Object getViewElement();
}

/// 1:1: `ILayoutService` subset used here.
abstract class ILayoutServiceForContextView {
  Object get mainContainer;
  Object get activeContainer;
  Object getContainer(Object? window);
  Event<Object> get onDidLayoutContainer;
}

/// 1:1: `IOpenContextView`.
class IOpenContextView {
  IOpenContextView(this.close);
  final void Function() close;
}

/// 1:1: environment for ContextView construction.
class ContextViewServiceEnvironment {
  ContextViewServiceEnvironment({required this.createContextView});
  final IContextView Function(
      Object container, int position, Object Function(Object owner) fallback)
      createContextView;
}

/// 1:1: `ContextViewHandler`.
class ContextViewHandler extends Disposable {
  ContextViewHandler(Object layoutService, this._env)
      : _layoutService = layoutService as ILayoutServiceForContextView {
    contextView = register(_env.createContextView(
      _layoutService.mainContainer,
      ContextViewDOMPosition.ABSOLUTE,
      (Object owner) => _layoutService.getContainer(_windowOf(owner)),
    ));
    layout();
    register(_layoutService.onDidLayoutContainer((Object _) => layout()));
  }

  final ILayoutServiceForContextView _layoutService;
  final ContextViewServiceEnvironment _env;
  late final IContextView contextView;
  IOpenContextView? openContextView;

  static Object? _windowOf(Object owner) {
    try {
      return (owner as dynamic).win;
    } catch (_) {
      return null;
    }
  }

  IOpenContextView showContextView(
    Object delegate, [
    Object? container,
    bool? shadowRoot,
    bool? useWindowContainerForShadowRoot,
  ]) {
    late int domPosition;
    final dynamic d = delegate;
    if (container != null &&
        d.hostAsPopover == true &&
        useWindowContainerForShadowRoot != true) {
      domPosition = shadowRoot == true
          ? ContextViewDOMPosition.POPOVER_SHADOW
          : ContextViewDOMPosition.POPOVER;
    } else if (container != null) {
      if (identical(
          container, _layoutService.getContainer(_windowOf(container)))) {
        domPosition = ContextViewDOMPosition.ABSOLUTE;
      } else if (shadowRoot == true) {
        domPosition = ContextViewDOMPosition.FIXED_SHADOW;
      } else {
        domPosition = ContextViewDOMPosition.FIXED;
      }
    } else {
      domPosition = ContextViewDOMPosition.ABSOLUTE;
    }

    final Object? contextViewContainer =
        useWindowContainerForShadowRoot == true && container != null
            ? _layoutService.getContainer(_windowOf(container))
            : container ?? _layoutService.activeContainer;
    contextView.setContainer(contextViewContainer, domPosition);
    contextView.show(delegate);

    late final IOpenContextView current;
    current = IOpenContextView(() {
      if (identical(openContextView, current)) {
        hideContextView();
      }
    });
    openContextView = current;
    return current;
  }

  void layout() {
    contextView.layout();
  }

  void hideContextView([Object? data]) {
    contextView.hide(data);
    openContextView = null;
  }
}

/// 1:1: `ContextViewService`.
class ContextViewService extends ContextViewHandler {
  ContextViewService(Object layoutService, ContextViewServiceEnvironment env)
      : super(layoutService, env);

  Object getContextViewElement() => contextView.getViewElement();
}
