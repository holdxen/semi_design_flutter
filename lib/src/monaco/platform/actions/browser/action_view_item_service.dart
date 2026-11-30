// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/actions/browser/actionViewItemService.ts
// (89 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart'
    show Disposable, IDisposable, toDisposable;
import '../../instantiation/common/instantiation.dart'
    show IInstantiationServiceType, createDecorator;
import '../common/actions.dart' show MenuId;

/// Service identifier (the TS decorator shares the interface name).
final Object IActionViewItemServiceId =
    createDecorator<IActionViewItemService>('IActionViewItemService');

/// 1:1: `IActionViewItemFactory`.
typedef IActionViewItemFactory = Object? Function(
  Object action,
  Object options,
  IInstantiationServiceType instantiationService,
  int windowId,
);

/// 1:1: `IActionViewItemService`.
abstract class IActionViewItemService {
  Event<MenuId> get onDidChange;
  IDisposable register(MenuId menu, Object commandOrSubmenu,
      IActionViewItemFactory provider, [Event<Object>? event]);
  IActionViewItemFactory? lookUp(MenuId menu, Object commandOrMenuId);
}

/// 1:1: `NullActionViewItemService`.
class NullActionViewItemService implements IActionViewItemService {
  final Event<MenuId> _none = (dynamic listener,
      [dynamic thisArgs, dynamic disposables]) => Disposable.none;

  @override
  Event<MenuId> get onDidChange => _none;

  @override
  IDisposable register(MenuId menu, Object commandOrSubmenu,
          IActionViewItemFactory provider, [Event<Object>? event]) =>
      Disposable.none;

  @override
  IActionViewItemFactory? lookUp(MenuId menu, Object commandOrMenuId) => null;
}

/// 1:1: `ActionViewItemService`.
class ActionViewItemService implements IActionViewItemService {
  final Map<String, IActionViewItemFactory> _providers =
      <String, IActionViewItemFactory>{};
  final Emitter<MenuId> _onDidChange = Emitter<MenuId>();

  void dispose() {
    _onDidChange.dispose();
  }

  @override
  Event<MenuId> get onDidChange => _onDidChange.event;

  @override
  IDisposable register(
    MenuId menu,
    Object commandOrSubmenu,
    IActionViewItemFactory provider, [
    Event<Object>? event,
  ]) {
    final String id = _makeKey(menu, commandOrSubmenu);
    if (_providers.containsKey(id)) {
      throw StateError(
          'A provider for the command $commandOrSubmenu and menu ${menu.id} is already registered.');
    }
    _providers[id] = provider;

    final Event<Object>? changeEvent = event;
    final IDisposable? listener = changeEvent == null
        ? null
        : changeEvent((dynamic e) {
            _onDidChange.fire(menu);
          });

    return toDisposable(() {
      listener?.dispose();
      _providers.remove(id);
    });
  }

  @override
  IActionViewItemFactory? lookUp(MenuId menu, Object commandOrMenuId) =>
      _providers[_makeKey(menu, commandOrMenuId)];

  String _makeKey(MenuId menu, Object commandOrMenuId) =>
      '${menu.id}/${commandOrMenuId is MenuId ? commandOrMenuId.id : commandOrMenuId}';
}

// 1:1: `registerSingleton(IActionViewItemService, ActionViewItemService, Delayed)`.
// The service is instantiated by the host composition root; registration is
// intentionally not performed at import time in this replay port.
