// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/contextview/browser/contextView.ts
// (98 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Event;
import '../../../base/common/lifecycle.dart' show IDisposable;
import '../../actions/common/actions.dart' show MenuId;
import '../../contextkey/common/contextkey.dart' show IContextKeyServiceType;
import '../../instantiation/common/instantiation.dart' show createDecorator;

/// 1:1: `IContextViewService` decorator.
final Object IContextViewService =
    createDecorator<IContextViewServiceType>('contextViewService');

/// 1:1: `IContextMenuService` decorator.
final Object IContextMenuService =
    createDecorator<IContextMenuServiceType>('contextMenuService');

/// 1:1: `IOpenContextView`.
class IOpenContextView {
  IOpenContextView(this.close);
  final void Function() close;
}

/// 1:1: `IContextViewDelegate`.
abstract class IContextViewDelegate {
  Object getAnchor();
  IDisposable render(Object container, [Object? context]);
  void onDOMEvent(Object event, Object activeElement);
  void onHide([Object? data]);
  void focus();
  void layout();
}

/// 1:1: `IContextViewService`.
abstract class IContextViewServiceType {
  IOpenContextView showContextView(IContextViewDelegate delegate,
      [Object? container, bool? shadowRoot, bool? useWindowContainerForShadowRoot]);
  void hideContextView([Object? data]);
  Object getContextViewElement();
  void layout();
}

/// 1:1: `IContextMenuMenuDelegate`.
class IContextMenuMenuDelegate {
  IContextMenuMenuDelegate({
    this.menuId,
    this.contextKeyService,
    this.getActions,
  });
  final MenuId? menuId;
  final IContextKeyServiceType? contextKeyService;
  final List<Object> Function()? getActions;
}

/// 1:1: `IContextMenuService`.
abstract class IContextMenuServiceType {
  Event<void> get onDidShowContextMenu;
  Event<void> get onDidHideContextMenu;
  void showContextMenu(Object delegate);
}
