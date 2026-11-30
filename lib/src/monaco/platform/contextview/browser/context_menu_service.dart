// ---------------------------------------------------------------------------
// Port of vscode/src/vs/platform/contextview/browser/contextMenuService.ts
// (102 lines). Translated 1:1. Do not refactor.
//
// Adaptations: handler/menu/key services are injectable narrow carriers.
// ---------------------------------------------------------------------------

import '../../../base/common/event.dart' show Emitter, Event;
import '../../../base/common/lifecycle.dart' show Disposable;
import '../../actions/common/actions.dart' show MenuId;
import './context_view.dart' show IContextMenuMenuDelegate;

/// 1:1: context menu handler subset.
abstract class IContextMenuHandler {
  void configure(Object options);
  bool showContextMenu(Object delegate);
}

/// 1:1: environment for the context menu service.
class ContextMenuServiceEnvironment {
  ContextMenuServiceEnvironment({
    required this.createHandler,
    required this.resetKeyStatus,
    required this.flatActions,
    required this.joinActions,
  });
  final IContextMenuHandler Function() createHandler;
  final void Function() resetKeyStatus;
  final List<Object> Function(Object menu) flatActions;
  final List<Object> Function(List<Object> a, List<Object> b) joinActions;
}

/// 1:1: `ContextMenuService`.
class ContextMenuService extends Disposable {
  ContextMenuService(this._menuService, this._env) {
    _onDidShowContextMenu = register(Emitter<void>());
    onDidShowContextMenu = _onDidShowContextMenu.event;
    _onDidHideContextMenu = register(Emitter<void>());
    onDidHideContextMenu = _onDidHideContextMenu.event;
  }

  final Object _menuService;
  final ContextMenuServiceEnvironment _env;
  IContextMenuHandler? _contextMenuHandler;
  late final Emitter<void> _onDidShowContextMenu;
  late final Emitter<void> _onDidHideContextMenu;
  late final Event<void> onDidShowContextMenu;
  late final Event<void> onDidHideContextMenu;

  IContextMenuHandler get contextMenuHandler =>
      _contextMenuHandler ??= _env.createHandler();

  void configure(Object options) => contextMenuHandler.configure(options);

  void showContextMenu(Object delegate) {
    final Object transformed = _transform(delegate);
    final dynamic d = transformed;
    final bool didShow = contextMenuHandler.showContextMenu(<String, Object?>{
      ...d as Map<String, Object?>,
      'onHide': (bool didCancel) {
        final Object? onHide = _readOnHide(transformed);
        if (onHide != null) (onHide as Function)(didCancel);
        _env.resetKeyStatus();
        _onDidHideContextMenu.fire(null);
      },
    });
    if (didShow) _onDidShowContextMenu.fire(null);
  }

  static Object? _readOnHide(Object delegate) {
    if (delegate is Map) return delegate['onHide'];
    try {
      return (delegate as dynamic).onHide;
    } catch (_) {
      return null;
    }
  }

  Object transformForTest(Object delegate) => _transform(delegate);

  Object _transform(Object delegate) {
    if (delegate is! IContextMenuMenuDelegate) return delegate;
    final IContextMenuMenuDelegate d = delegate;
    return <String, Object?>{
      ...<String, Object?>{},
      'getActions': () {
        List<Object> target = <Object>[];
        final MenuId? menuId = d.menuId;
        if (menuId != null) {
          final Object menu = (_menuService as dynamic)
              .getMenuActions(menuId, d.contextKeyService, null);
          target = _env.flatActions(menu);
        }
        final List<Object> Function()? extra = d.getActions;
        if (extra == null) return target;
        return _env.joinActions(extra(), target);
      },
      'onHide': null,
    };
  }
}
