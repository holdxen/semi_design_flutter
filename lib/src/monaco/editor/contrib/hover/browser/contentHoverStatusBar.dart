// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/contentHoverStatusBar.ts
// (58 lines). Translated 1:1. Do not refactor.
//
// Adaptations: DOM, HoverAction, keybinding/hover services are injectable
// narrow carriers so the status bar can be replayed headlessly.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show Disposable, IDisposable;

/// 1:1: DOM element subset used here.
abstract class IStatusBarElement {
  String get id;
  IStatusBarElement get classList;
  void setClassName(String className);
  IStatusBarElement appendChild(IStatusBarElement child);
  void remove();
}

/// 1:1: `HoverAction` subset used here.
abstract class HoverAction implements IDisposable {
  IStatusBarElement get actionContainer;
  String get actionRenderedLabel;
  @override
  void dispose();
}

/// 1:1: `addAction` options.
class HoverActionOptions {
  HoverActionOptions({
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

/// 1:1: environment for the injected collaborators.
class ContentHoverStatusBarEnvironment {
  ContentHoverStatusBarEnvironment({
    required this.createElement,
    required this.createAction,
    required this.setupManagedHover,
    required this.defaultHoverDelegate,
  });

  final IStatusBarElement Function(String selector) createElement;
  final HoverAction Function(
      IStatusBarElement parent, HoverActionOptions options, String? keybindingLabel)
      createAction;
  final void Function(Object delegate, IStatusBarElement container, String label)
      setupManagedHover;
  final Object defaultHoverDelegate;
}

/// 1:1: `EditorHoverStatusBar`.
class EditorHoverStatusBar extends Disposable {
  EditorHoverStatusBar(Object keybindingService, Object hoverService,
      [ContentHoverStatusBarEnvironment? environment])
      : _keybindingService = keybindingService,
        _hoverService = hoverService,
        _env = environment ?? _unimplementedEnvironment() {
    _hoverEl = _env.createElement('div.hover-row.status-bar');
    _hoverEl.setClassName('hover-row status-bar');
    _actionsElement = _env.createElement('div.actions');
    _actionsElement.setClassName('actions');
    _hoverEl.appendChild(_actionsElement);
  }

  static ContentHoverStatusBarEnvironment _unimplementedEnvironment() =>
      ContentHoverStatusBarEnvironment(
        createElement: (String selector) =>
            throw UnimplementedError('DOM must be supplied by the host'),
        createAction: (IStatusBarElement parent, HoverActionOptions options,
                String? keybindingLabel) =>
            throw UnimplementedError('HoverAction must be supplied by the host'),
        setupManagedHover: (Object delegate, IStatusBarElement container,
                String label) {},
        defaultHoverDelegate: 'element',
      );

  final Object _keybindingService;
  // ignore: unused_field
  final Object _hoverService;
  final ContentHoverStatusBarEnvironment _env;

  late final IStatusBarElement _hoverEl;
  late final IStatusBarElement _actionsElement;
  final List<HoverAction> actions = <HoverAction>[];
  bool _hasContent = false;

  bool get hasContent => _hasContent;
  IStatusBarElement get hoverElement => _hoverEl;

  HoverAction addAction(HoverActionOptions actionOptions) {
    final dynamic kb = (_keybindingService as dynamic)
        .lookupKeybinding(actionOptions.commandId);
    final String? keybindingLabel = kb == null ? null : kb.getLabel() as String?;
    _hasContent = true;
    final HoverAction action = register(_env.createAction(
        _actionsElement, actionOptions, keybindingLabel));
    _env.setupManagedHover(_env.defaultHoverDelegate, action.actionContainer,
        action.actionRenderedLabel);
    actions.add(action);
    return action;
  }

  IStatusBarElement append(IStatusBarElement element) {
    final IStatusBarElement result = _actionsElement.appendChild(element);
    _hasContent = true;
    return result;
  }
}
