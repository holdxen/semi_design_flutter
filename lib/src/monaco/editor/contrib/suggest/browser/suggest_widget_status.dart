// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestWidgetStatus.ts
// (86 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ActionBar / menu / DOM layers are injectable carriers.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show DisposableStore, IDisposable;

class SuggestWidgetStatusOptions {
  SuggestWidgetStatusOptions({this.showIconsNoKeybindings});
  final bool? showIconsNoKeybindings;
}

abstract class IStatusElement {
  String get id;
  void addClass(String token);
  IStatusElement appendChild(IStatusElement child);
  void remove();
}

abstract class IActionBar {
  IStatusElement get domNode;
  void clear();
  void push(List<Object> actions);
  void dispose();
}

abstract class IStatusMenu implements IDisposable {
  List<(String, List<Object>)> getActions();
  IDisposable onDidChange(void Function() callback);
  @override
  void dispose();
}

class SuggestWidgetStatusEnvironment {
  SuggestWidgetStatusEnvironment({
    required this.createElement,
    required this.createActionBar,
    required this.createMenu,
    required this.createViewItem,
  });
  final IStatusElement Function(String selector) createElement;
  final IActionBar Function(
      IStatusElement element, Object? Function(Object action) provider)
      createActionBar;
  final IStatusMenu Function(Object menuId) createMenu;
  final Object Function(String type, Object action, Object? options)
      createViewItem;
}

/// 1:1: `SuggestWidgetStatus`.
class SuggestWidgetStatus {
  SuggestWidgetStatus(
    IStatusElement container,
    this._menuId,
    this._options,
    Object instantiationService,
    this._menuService,
    this._contextKeyService, [
    SuggestWidgetStatusEnvironment? environment,
  ])   : _instantiationService = instantiationService,
        _env = environment ?? _unimplementedEnvironment() {
    element = _env.createElement('.suggest-status-bar');
    container.appendChild(element);
    _leftActions = _env.createActionBar(element, (Object action) {
      if (_options?.showIconsNoKeybindings == true) {
        if (action is MenuItemAction) {
          return _env.createViewItem('MenuEntryActionViewItem', action, null);
        }
        return null;
      }
      if (action is MenuItemAction) {
        return _env.createViewItem(
            'TextOnlyMenuEntryActionViewItem', action, <String, Object?>{'useComma': false});
      }
      return null;
    });
    _rightActions = _env.createActionBar(element, (Object action) {
      if (_options?.showIconsNoKeybindings == true) {
        if (action is MenuItemAction) {
          return _env.createViewItem('MenuEntryActionViewItem', action, null);
        }
        return null;
      }
      if (action is MenuItemAction) {
        return _env.createViewItem(
            'TextOnlyMenuEntryActionViewItem', action, <String, Object?>{'useComma': false});
      }
      return null;
    });
    _leftActions.domNode.addClass('left');
    _rightActions.domNode.addClass('right');
  }

  static SuggestWidgetStatusEnvironment _unimplementedEnvironment() =>
      SuggestWidgetStatusEnvironment(
        createElement: (String selector) =>
            throw UnimplementedError('DOM must be supplied by the host'),
        createActionBar: (IStatusElement element,
                Object? Function(Object action) provider) =>
            throw UnimplementedError('ActionBar must be supplied by the host'),
        createMenu: (Object menuId) =>
            throw UnimplementedError('menu must be supplied by the host'),
        createViewItem: (String type, Object action, Object? options) =>
            throw UnimplementedError('view item must be supplied by the host'),
      );

  final Object _menuId;
  final SuggestWidgetStatusOptions? _options;
  // ignore: unused_field
  final Object _instantiationService;
  // ignore: unused_field
  final Object _menuService;
  // ignore: unused_field
  final Object _contextKeyService;
  final SuggestWidgetStatusEnvironment _env;
  final DisposableStore _menuDisposables = DisposableStore();

  late final IStatusElement element;
  late final IActionBar _leftActions;
  late final IActionBar _rightActions;

  void dispose() {
    _menuDisposables.dispose();
    _leftActions.dispose();
    _rightActions.dispose();
    element.remove();
  }

  void show() {
    final IStatusMenu menu = _env.createMenu(_menuId);
    void renderMenu() {
      final List<Object> left = <Object>[];
      final List<Object> right = <Object>[];
      for (final (String group, List<Object> actions) in menu.getActions()) {
        if (group == 'left') {
          left.addAll(actions);
        } else {
          right.addAll(actions);
        }
      }
      _leftActions.clear();
      _leftActions.push(left);
      _rightActions.clear();
      _rightActions.push(right);
    }

    _menuDisposables.add(menu.onDidChange(() => renderMenu()));
    _menuDisposables.add(menu);
  }

  void hide() {
    _menuDisposables.clear();
  }
}

/// 1:1: `MenuItemAction` marker used by the view-item provider.
class MenuItemAction {
  MenuItemAction(this.label);
  final String label;
}
