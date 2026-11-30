// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverStatusBar.ts
// (58 lines). Translated 1:1. Do not refactor.
//
// Adaptations: DOM, HoverAction, keybinding/hover services are injectable
// narrow carriers so the status bar can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;

/// 1:1: DOM node subset used here.
abstract class IStatusBarNode {
  String get description;
  int get tabIndex;
  set tabIndex(int value);
  List<IStatusBarNode> get children;
  IStatusBarNode appendChild(IStatusBarNode child);
}

/// 1:1: keybinding result subset.
abstract class IStatusBarKeybinding {
  String getLabel();
}

/// 1:1: `IKeybindingService` subset used here.
abstract class IKeybindingServiceForHoverBar {
  IStatusBarKeybinding? lookupKeybinding(String commandId);
}

/// 1:1: `IHoverService` subset used here.
abstract class IHoverServiceForHoverBar {
  IDisposable setupManagedHover(Object delegate, Object container, Object label);
}

/// 1:1: `IHoverDelegateFactory` subset used here.
abstract class IHoverDelegateFactoryForHoverBar {
  Object getDefaultHoverDelegate(String kind);
}

/// 1:1: `HoverActionOptions` subset used here.
class HoverBarActionOptions {
  HoverBarActionOptions({
    required this.label,
    this.iconClass,
    required this.run,
    required this.commandId,
  });
  final String label;
  final String? iconClass;
  final void Function(Object target) run;
  final String commandId;
}

/// 1:1: `HoverAction` subset used here.
class HoverBarAction implements IDisposable {
  HoverBarAction(this.actionContainer, this.actionRenderedLabel, this.disposable);

  final IStatusBarNode actionContainer;
  final String actionRenderedLabel;
  final IDisposable disposable;
  @override
  void dispose() => disposable.dispose();
}

/// 1:1: `HoverAction.render` injection seam.
typedef HoverBarActionRenderer = HoverBarAction Function(
    Object parent, HoverBarActionOptions options, String? keybindingLabel);

/// 1:1: DOM creation/append injection seam.
class StatusBarDomEnvironment {
  StatusBarDomEnvironment({
    required this.createNode,
    required this.append,
  });
  final IStatusBarNode Function(String description) createNode;
  final IStatusBarNode Function(IStatusBarNode parent, IStatusBarNode child) append;
}

/// 1:1: `EditorHoverStatusBar`.
class EditorHoverStatusBar extends Disposable {
  EditorHoverStatusBar(
    this._keybindingService,
    this._hoverService,
    this._delegateFactory,
    this._actionRenderer,
    this._dom,
  ) {
    _hoverElement = _dom.createNode('div.hover-row.status-bar');
    _hoverElement.tabIndex = 0;
    _actionsElement = _dom.append(_hoverElement, _dom.createNode('div.actions'));
  }

  final IKeybindingServiceForHoverBar _keybindingService;
  final IHoverServiceForHoverBar _hoverService;
  final IHoverDelegateFactoryForHoverBar _delegateFactory;
  final HoverBarActionRenderer _actionRenderer;
  final StatusBarDomEnvironment _dom;

  late final IStatusBarNode _hoverElement;
  late final IStatusBarNode _actionsElement;
  final List<HoverBarAction> actions = <HoverBarAction>[];
  bool _hasContent = false;

  bool get hasContent => _hasContent;
  IStatusBarNode get hoverElement => _hoverElement;

  HoverBarAction addAction(HoverBarActionOptions actionOptions) {
    final IStatusBarKeybinding? keybinding =
        _keybindingService.lookupKeybinding(actionOptions.commandId);
    final String? keybindingLabel = keybinding?.getLabel();
    _hasContent = true;
    final HoverBarAction action = register(_actionRenderer(
        _actionsElement, actionOptions, keybindingLabel));
    register(_hoverService.setupManagedHover(
      _delegateFactory.getDefaultHoverDelegate('element'),
      action.actionContainer,
      action.actionRenderedLabel,
    ));
    actions.add(action);
    return action;
  }

  IStatusBarNode append(IStatusBarNode element) {
    final IStatusBarNode result = _dom.append(_actionsElement, element);
    _hasContent = true;
    return result;
  }
}
