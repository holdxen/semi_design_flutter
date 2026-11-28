// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/contextmenu/browser/contextmenu.ts
// (436 lines). Translated 1:1. Do not refactor.
// Adaptations: editor/services/actions are dynamic carriers.
// ---------------------------------------------------------------------------

Object? _invoke(Object? obj, String key, [List<Object?> args = const <Object?>[]]) {
  if (obj == null) return null;
  if (obj is Map && obj[key] is Function) {
    return Function.apply(obj[key] as Function, args);
  }
  try {
    return Function.apply((obj as dynamic).noSuchMethod as Function, args);
  } catch (_) {
    return null;
  }
}

Object? _get(Object? obj, String key) {
  if (obj is Map) return obj[key];
  if (obj == null) return null;
  try {
    return Function.apply((obj as dynamic).noSuchMethod as Function, <Object?>[]);
  } catch (_) {
    return null;
  }
}

/// Injectable action carriers.
Object Function() contextMenuCreateSeparator = () => <String, Object?>{'separator': true};
Object Function(String id, String label, List<Object?> actions)
    contextMenuCreateSubmenuAction = (String id, String label, List<Object?> actions) =>
    <String, Object?>{'id': id, 'label': label, 'actions': actions, 'submenu': true};
bool Function(Object action) contextMenuIsSubmenuItem =
    (Object action) => action is Map && action.containsKey('submenuItem');
Object Function(Object action) contextMenuSubmenuItem =
    (Object action) => (action as Map)['item'] as Object;
Object Function(Object item) contextMenuSubmenuOf =
    (Object item) => (item as Map)['submenu'] as Object;
String Function(Object action) contextMenuActionId =
    (Object action) => (action as Map)['id'] as String;
String Function(Object action) contextMenuActionLabel =
    (Object action) => (action as Map)['label'] as String;
Map<String, Object?> Function(Object anchor) contextMenuGetPagePosition =
    (Object anchor) => <String, Object?>{'left': 0, 'top': 0, 'height': 0};
Object? Function(Object editor) contextMenuGetShadowRoot =
    (Object editor) => null;
bool contextMenuIsIOS = false;

/// 1:1: `ContextMenuController`.
class ContextMenuController {
  static const String ID = 'editor.contrib.contextmenu';

  ContextMenuController(
    this._editor,
    this._contextMenuService,
    this._contextViewService,
    this._contextKeyService,
    this._keybindingService,
    this._menuService,
    this._configurationService,
    this._workspaceContextService,
  ) {
    _invoke(_editor, 'onContextMenu', <Object?>[
      (Object e) => _onContextMenu(e),
    ]);
    _invoke(_editor, 'onMouseWheel', <Object?>[
      (Object e) {
        if (_contextMenuIsBeingShownCount > 0) {
          final Object? view = _invoke(_contextViewService, 'getContextViewElement');
          final Object? target = _get(e, 'srcElement');
          if (_get(target, 'shadowRoot') == null ||
              contextMenuGetShadowRoot(view!) != _get(target, 'shadowRoot')) {
            _invoke(_contextViewService, 'hideContextView');
          }
        }
      },
    ]);
    _invoke(_editor, 'onKeyDown', <Object?>[
      (Object e) {
        if (_invoke(_editor, 'getOption', <Object?>['contextmenu']) != true) {
          return;
        }
        if (_get(e, 'keyCode') == 1) {
          _invoke(e, 'preventDefault');
          _invoke(e, 'stopPropagation');
          showContextMenu();
        }
      },
    ]);
  }

  final Object _editor;
  final Object _contextMenuService;
  final Object _contextViewService;
  // ignore: unused_field
  final Object _contextKeyService;
  final Object _keybindingService;
  final Object _menuService;
  // ignore: unused_field
  final Object _configurationService;
  // ignore: unused_field
  final Object _workspaceContextService;
  int _contextMenuIsBeingShownCount = 0;

  static ContextMenuController? get(Object editor) =>
      _invoke(editor, 'getContribution', <Object?>[ID]) as ContextMenuController?;

  void _onContextMenu(Object e) {
    if (_invoke(_editor, 'hasModel') != true) return;
    if (_invoke(_editor, 'getOption', <Object?>['contextmenu']) != true) {
      _invoke(_editor, 'focus');
      final Object? pos = _get(_get(e, 'target'), 'position');
      final Object? sel = _invoke(_editor, 'getSelection');
      if (pos != null && _invoke(sel, 'containsPosition', <Object?>[pos]) != true) {
        _invoke(_editor, 'setPosition', <Object?>[pos]);
      }
      return;
    }
    final Object? target = _get(e, 'target');
    final int type = (_get(target, 'type') as num?)?.toInt() ?? 0;
    if (type == 5) return;
    if (type == 1 && _get(_get(target, 'detail'), 'injectedText') != null) {
      _invoke(_get(e, 'event'), 'preventDefault');
      return;
    }
    _invoke(_get(e, 'event'), 'preventDefault');
    _invoke(_get(e, 'event'), 'stopPropagation');
    if (type == 4) return;
    if (type != 1 && type != 2 && type != 3) return;
    _invoke(_editor, 'focus');
    final Object? pos = _get(target, 'position');
    if (pos != null) {
      final List<Object?> selections =
          (_invoke(_editor, 'getSelections') as List<Object?>?) ?? <Object?>[];
      final bool has = selections.any((Object? s) =>
          _invoke(s, 'containsPosition', <Object?>[pos]) == true);
      if (!has) _invoke(_editor, 'setPosition', <Object?>[pos]);
    }
    showContextMenu(type != 3 ? _get(e, 'event') : null);
  }

  void showContextMenu([Object? anchor]) {
    if (_invoke(_editor, 'getOption', <Object?>['contextmenu']) != true) return;
    if (_invoke(_editor, 'hasModel') != true) return;
    final Object? model = _invoke(_editor, 'getModel');
    final Object? menuId = _get(_editor, 'contextMenuId');
    final List<Object?> actions = _getMenuActions(model, menuId);
    if (actions.isNotEmpty) _doShowContextMenu(actions, anchor);
  }

  List<Object?> _getMenuActions(Object? model, Object? menuId) {
    final List<Object?> result = <Object?>[];
    final Object? groups = _invoke(_menuService, 'getMenuActions', <Object?>[
      menuId,
      _contextKeyService,
      <String, Object?>{'arg': _get(model, 'uri')},
    ]);
    for (final Object? group in (groups as List<Object?>?) ?? <Object?>[]) {
      final List<Object?> groupActions =
          ((group as List<Object?>)[1] as List<Object?>?) ?? <Object?>[];
      int addedItems = 0;
      for (final Object? action in groupActions) {
        if (action != null && contextMenuIsSubmenuItem(action)) {
          final Object? item = contextMenuSubmenuItem(action);
          final List<Object?> subActions = _getMenuActions(
              model, contextMenuSubmenuOf(item as Object));
          if (subActions.isNotEmpty) {
            result.add(contextMenuCreateSubmenuAction(
                contextMenuActionId(action),
                contextMenuActionLabel(action),
                subActions));
            addedItems++;
          }
        } else {
          result.add(action as Object);
          addedItems++;
        }
      }
      if (addedItems > 0) result.add(contextMenuCreateSeparator());
    }
    if (result.isNotEmpty) result.removeLast();
    return result;
  }

  void _doShowContextMenu(List<Object?> actions, [Object? event]) {
    Object? anchor = event;
    if (anchor == null) {
      final Object? position = _invoke(_editor, 'getPosition');
      _invoke(_editor, 'revealPosition', <Object?>[position, 1]);
      _invoke(_editor, 'render');
      final Object? cursor = _invoke(_editor, 'getScrolledVisiblePosition', <Object?>[position]);
      final Object? domNode = _invoke(_editor, 'getDomNode');
      final Map<String, Object?> coords = contextMenuGetPagePosition(domNode as Object);
      anchor = <String, Object?>{
        'x': (coords['left'] as num) + (cursor == null ? 0 : (_get(cursor, 'left') as num? ?? 0)),
        'y': (coords['top'] as num) + (cursor == null ? 0 : (_get(cursor, 'top') as num? ?? 0)) +
            (cursor == null ? 0 : (_get(cursor, 'height') as num? ?? 0)),
      };
    }
    final bool useShadowDOM =
        _invoke(_editor, 'getOption', <Object?>['useShadowDOM']) == true &&
            !contextMenuIsIOS;
    _contextMenuIsBeingShownCount++;
    _invoke(_contextMenuService, 'showContextMenu', <Object?>[
      <String, Object?>{
        'domForShadowRoot': useShadowDOM
            ? (_invoke(_editor, 'getOverflowWidgetsDomNode') ??
                _invoke(_editor, 'getDomNode'))
            : null,
        'useWindowContainerForShadowRoot': useShadowDOM &&
            _invoke(_editor, 'getOption', <Object?>['fixedOverflowWidgets']) == true,
        'getAnchor': () => anchor,
        'getActions': () => actions,
        'getActionViewItem': (Object action) => null,
        'getKeyBinding': (Object action) =>
            _invoke(_keybindingService, 'lookupKeybinding', <Object?>[
              contextMenuActionId(action),
            ]),
        'onHide': (bool cancelled) {
          _contextMenuIsBeingShownCount--;
        },
      },
    ]);
  }

  void dispose() {
    if (_contextMenuIsBeingShownCount > 0) {
      _invoke(_contextViewService, 'hideContextView');
    }
  }
}
