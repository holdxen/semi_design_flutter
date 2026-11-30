// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/actionbar/actionbar.ts @bfbf12b (672 lines). Translated 1:1. Do not refactor.
// Adaptations:
//   - HTMLElement / StandardKeyboardEvent / IActionViewItem / IHoverDelegate are
//     carried by injectable hooks and local erased interfaces (dynamic carrier).
//   - Browser services (document.createElement, addDisposableListener,
//     trackFocus, getActiveElement, isAncestor, clearNode, isHTMLElement,
//     EventHelper.stop, createInstantHoverDelegate, ActionRunner,
//     actionViewItemProvider) are injectable so truth replay works headless.
//   - Dart forbids top-level executable statements: the TS side-effect CSS
//     import (`import './actionbar.css'`) becomes the explicit lazy function
//     `registerActionBar()`.
//   - `event.foo` -> Map carrier lookups; `?? false` / `?? null` carry JS
//     undefined defaults; `instanceof BaseActionViewItem` -> injectable hook.
// ---------------------------------------------------------------------------

import '../../../common/actions.dart'
    show IAction, IActionRunner, IRunEvent, Separator;
import '../../../common/event.dart' show Emitter, EmitterOptions, Event;
import '../../../common/key_codes.dart' show KeyCode, KeyMod;
import '../../../common/lifecycle.dart'
    show Disposable, DisposableMap, DisposableStore, IDisposable;
import '../../../common/types.dart' show isFunction, isNumber;
import '../../dom.dart' show EventType;
import './action_view_items.dart' show ActionViewItemElement, BaseActionViewItem;

/// 1:1: `export interface IActionViewItem extends IDisposable`.
abstract class ActionBarViewItem implements IDisposable {
  IAction get action;
  IActionRunner get actionRunner;
  set actionRunner(IActionRunner runner);
  Object? get actionContext;
  void setActionContext(Object? context);
  void render(ActionViewItemElement container);
  bool isEnabled();
  void focus([bool? fromRight]);
  void blur();
  void showHover();
  IAction getActionToRun(Object event);
  bool get trapsArrowNavigation;
  bool isFocused();
  void setFocusable(bool focusable);
}

/// 1:1: `export interface IActionViewItemProvider`.
typedef ActionViewItemProvider = ActionBarViewItem? Function(
  IAction action,
  Object options,
);

/// 1:1: `export const enum ActionsOrientation` (const enums are runtime
/// objects after `ts.transpileModule`, so the export is kept).
class ActionsOrientation {
  static const int HORIZONTAL = 0;
  static const int VERTICAL = 1;
}

/// 1:1: `export interface ActionTrigger`.
class ActionTrigger {
  const ActionTrigger({this.keys, required this.keyDown});

  final List<int>? keys;
  final bool keyDown;
}

/// 1:1: `export interface IActionBarOptions`.
class IActionBarOptions {
  const IActionBarOptions({
    this.orientation,
    this.context,
    this.actionViewItemProvider,
    this.actionRunner,
    this.ariaLabel,
    this.ariaRole,
    this.triggerKeys,
    this.allowContextMenu,
    this.preventLoopNavigation,
    this.focusOnlyEnabledItems,
    this.hoverDelegate,
    this.highlightToggledItems,
  });

  final int? orientation;
  final Object? context;
  final ActionViewItemProvider? actionViewItemProvider;
  final IActionRunner? actionRunner;
  final String? ariaLabel;
  final String? ariaRole;
  final ActionTrigger? triggerKeys;
  final bool? allowContextMenu;
  final bool? preventLoopNavigation;
  final bool? focusOnlyEnabledItems;
  final Object? hoverDelegate;
  final bool? highlightToggledItems;
}

/// 1:1: `export interface IActionOptions extends IActionViewItemOptions`.
class IActionOptions {
  const IActionOptions({this.index});

  final int? index;
}

/// 1:1: `HTMLElement` carrier used by the action bar. Keeps the TS
/// `className` / `childNodes` / `clientWidth` surface alongside the shared
/// `ActionViewItemElement` (`classList`, listeners, children, ...).
class ActionBarElement extends ActionViewItemElement {
  ActionBarElement(super.tag);

  String className = '';
  int clientWidth = 0;
  int clientHeight = 0;
  ActionBarElement? parentElement;

  List<ActionBarElement> get childElements => children.cast<ActionBarElement>();

  ActionBarElement? item(int index) =>
      index >= 0 && index < children.length ? children[index] as ActionBarElement : null;

  @override
  void appendChild(ActionViewItemElement child) {
    super.appendChild(child);
    if (child is ActionBarElement) child.parentElement = this;
  }

  void insertBefore(ActionBarElement newChild, ActionBarElement reference) {
    final int index = children.indexOf(reference);
    if (index >= 0) {
      children.insert(index, newChild);
    } else {
      children.add(newChild);
    }
    newChild.parentElement = this;
  }

  @override
  void remove() {
    super.remove();
    parentElement = null;
  }
}

/// 1:1: `StandardKeyboardEvent` (erased carrier with TS key-binding math).
class ActionBarKeyboardEvent {
  ActionBarKeyboardEvent(Object raw) : raw = raw {
    final Map<Object?, Object?> map = raw is Map ? raw as Map<Object?, Object?> : <Object?, Object?>{};
    final int keyCode = (map['keyCode'] as num?)?.toInt() ?? 0;
    altKey = map['altKey'] == true;
    shiftKey = map['shiftKey'] == true;
    final bool ctrlKey = map['ctrlKey'] == true;
    final bool metaKey = map['metaKey'] == true;
    int value = keyCode;
    if (ctrlKey) value |= KeyMod.CtrlCmd;
    if (shiftKey) value |= KeyMod.Shift;
    if (altKey) value |= KeyMod.Alt;
    if (metaKey) value |= KeyMod.WinCtrl;
    keybinding = value;
  }

  final Object raw;
  late final int keybinding;
  late final bool altKey;
  late final bool shiftKey;

  bool equals(int other) => keybinding == other;

  void preventDefault() => actionBarKeyboardPreventDefault();
  void stopPropagation() => actionBarKeyboardStopPropagation();
}

/// 1:1: `DOM.IFocusTracker` (erased carrier with test-facing fire methods).
class ActionBarFocusTracker implements IDisposable {
  final Emitter<void> _onDidBlur = Emitter<void>();
  final Emitter<void> _onDidFocus = Emitter<void>();

  Event<void> get onDidBlur => _onDidBlur.event;
  Event<void> get onDidFocus => _onDidFocus.event;

  void fireBlur() => _onDidBlur.fire(null);
  void fireFocus() => _onDidFocus.fire(null);

  @override
  void dispose() {
    _onDidBlur.dispose();
    _onDidFocus.dispose();
  }
}

// ---------------------------------------------------------------------------
// Injectable hooks (browser DOM and services).
// ---------------------------------------------------------------------------

bool Function(Object item) actionBarIsBaseActionViewItem =
    (Object item) => item is BaseActionViewItem;

ActionBarElement Function(String tag) actionBarCreateElement =
    (String tag) => ActionBarElement(tag);

IDisposable Function(Object node, String type, void Function(dynamic event) handler)
    actionBarAddDisposableListener = (
  Object node,
  String type,
  void Function(dynamic event) handler,
) {
  if (node is ActionViewItemElement) node.addListener(type, handler);
  return Disposable.none;
};

ActionBarFocusTracker Function(Object node) actionBarTrackFocus =
    (Object node) => ActionBarFocusTracker();

Object? Function() actionBarGetActiveElement = () => null;

bool Function(Object? child, Object? ancestor) actionBarIsAncestor =
    (Object? child, Object? ancestor) {
  if (child == null || ancestor == null) return false;
  Object? node = child;
  while (node != null) {
    if (identical(node, ancestor)) return true;
    node = node is ActionBarElement ? node.parentElement : null;
  }
  return false;
};

bool Function(Object? element) actionBarIsHTMLElement =
    (Object? element) => element is ActionBarElement;

void Function(Object node) actionBarClearNode = (Object node) {
  if (node is ActionBarElement) {
    for (final ActionBarElement child in [...node.childElements]) {
      child.parentElement = null;
    }
    node.children.clear();
  }
};

void Function(Object element) actionBarRemoveElement = (Object element) {
  if (element is ActionBarElement) element.remove();
};

void Function(ActionViewItemElement element, [bool? preventScroll])
    actionBarFocusElement = (
  ActionViewItemElement element, [
  bool? preventScroll,
]) => element.focus();

void Function(Object event, [bool? cancelBubble]) actionBarStopPropagation =
    (Object event, [bool? cancelBubble]) {};

void Function() actionBarKeyboardPreventDefault = () {};
void Function() actionBarKeyboardStopPropagation = () {};

ActionBarKeyboardEvent Function(Object raw) actionBarCreateKeyboardEvent =
    (Object raw) => ActionBarKeyboardEvent(raw);

IDisposable Function() actionBarCreateInstantHoverDelegate =
    () => Disposable.none;

IActionRunner Function() actionBarCreateActionRunner = () => throw UnimplementedError(
  'IActionRunner implementation is not injected',
);

ActionBarViewItem Function(Object? context, IAction action, Object options)
    actionBarCreateActionViewItem = (
  Object? context,
  IAction action,
  Object options,
) => throw UnimplementedError('IActionViewItem implementation is not injected');

bool _actionBarRegistered = false;

/// Lazy stand-in for the TS module-level `import './actionbar.css';`.
void registerActionBar() {
  _actionBarRegistered = true;
}

bool get actionBarRegistered => _actionBarRegistered;

// 1:1: `dispose` returns its argument (the shared lifecycle port returns an
// empty list for arrays, so the TS return value is reproduced locally).
Object? _disposeArg(Object? arg) {
  if (arg is Iterable) {
    for (final Object? item in arg) {
      if (item is IDisposable) item.dispose();
    }
    return arg;
  }
  if (arg is IDisposable) arg.dispose();
  return arg;
}

/// 1:1: `export class ActionBar extends Disposable implements IActionRunner`.
class ActionBar extends Disposable implements IActionRunner {
  ActionBar(Object container, [IActionBarOptions? opts]) {
    options = opts ?? const IActionBarOptions();
    _context = options.context;
    _orientation = options.orientation ?? ActionsOrientation.HORIZONTAL;
    _triggerKeys = ActionTrigger(
      keyDown: options.triggerKeys?.keyDown ?? false,
      keys: options.triggerKeys?.keys ?? <int>[KeyCode.Enter, KeyCode.Space],
    );

    final Object? delegate = options.hoverDelegate;
    hoverDelegate = delegate ?? register(actionBarCreateInstantHoverDelegate());

    final IActionRunner? suppliedRunner = options.actionRunner;
    if (suppliedRunner != null) {
      _actionRunner = suppliedRunner;
    } else {
      _actionRunner = actionBarCreateActionRunner();
      _actionRunnerDisposables.add(_actionRunner);
    }

    _actionRunnerDisposables.add(
      _actionRunner.onDidRun((Object? e) => _onDidRun.fire(e as IRunEvent)),
    );
    _actionRunnerDisposables.add(
      _actionRunner.onWillRun((Object? e) => _onWillRun.fire(e as IRunEvent)),
    );

    _viewItems = <ActionBarViewItem>[];
    focusedItem = null;

    domNode = actionBarCreateElement('div');
    domNode.className = 'monaco-action-bar';

    late List<int> previousKeys;
    late List<int> nextKeys;
    switch (_orientation) {
      case ActionsOrientation.HORIZONTAL:
        previousKeys = <int>[KeyCode.LeftArrow];
        nextKeys = <int>[KeyCode.RightArrow];
        break;
      case ActionsOrientation.VERTICAL:
        previousKeys = <int>[KeyCode.UpArrow];
        nextKeys = <int>[KeyCode.DownArrow];
        domNode.className += ' vertical';
        break;
    }

    register(
      actionBarAddDisposableListener(domNode, EventType.KEY_DOWN, (dynamic raw) {
        final ActionBarKeyboardEvent event = actionBarCreateKeyboardEvent(raw);
        bool eventHandled = true;
        final ActionBarViewItem? focused = focusedItem is int
            ? viewItems[focusedItem!]
            : null;

        if (event.equals(previousKeys[0]) ||
            (previousKeys.length > 1 && event.equals(previousKeys[1]))) {
          eventHandled = focusPrevious();
        } else if (event.equals(nextKeys[0]) ||
            (nextKeys.length > 1 && event.equals(nextKeys[1]))) {
          eventHandled = focusNext();
        } else if (event.equals(KeyCode.Escape) && cancelHasListener) {
          _onDidCancel.fire(null);
        } else if (event.equals(KeyCode.Home)) {
          eventHandled = focusFirst();
        } else if (event.equals(KeyCode.End)) {
          eventHandled = focusLast();
        } else if (event.equals(KeyCode.Tab) &&
            focused != null &&
            actionBarIsBaseActionViewItem(focused) &&
            focused.trapsArrowNavigation) {
          eventHandled = focusNext(null, true);
        } else if (isTriggerKeyEvent(event)) {
          if (_triggerKeys.keyDown) {
            doTrigger(event);
          } else {
            triggerKeyDown = true;
          }
        } else {
          eventHandled = false;
        }

        if (eventHandled) {
          event.preventDefault();
          event.stopPropagation();
        }
      }),
    );

    register(
      actionBarAddDisposableListener(domNode, EventType.KEY_UP, (dynamic raw) {
        final ActionBarKeyboardEvent event = actionBarCreateKeyboardEvent(raw);

        if (isTriggerKeyEvent(event)) {
          if (!_triggerKeys.keyDown && triggerKeyDown) {
            triggerKeyDown = false;
            doTrigger(event);
          }
          event.preventDefault();
          event.stopPropagation();
        } else if (event.equals(KeyCode.Tab) ||
            event.equals(KeyMod.Shift | KeyCode.Tab) ||
            event.equals(KeyCode.UpArrow) ||
            event.equals(KeyCode.DownArrow) ||
            event.equals(KeyCode.LeftArrow) ||
            event.equals(KeyCode.RightArrow)) {
          updateFocusedItem();
        }
      }),
    );

    focusTracker = register(actionBarTrackFocus(domNode));
    register(
      focusTracker.onDidBlur((dynamic _) {
        final Object? active = actionBarGetActiveElement();
        if (identical(active, domNode) ||
            !actionBarIsAncestor(active, domNode)) {
          _onDidBlur.fire(null);
          previouslyFocusedItem = focusedItem;
          focusedItem = null;
          triggerKeyDown = false;
        }
      }),
    );
    register(focusTracker.onDidFocus((dynamic _) => updateFocusedItem()));

    actionsList = actionBarCreateElement('ul');
    actionsList.className = 'actions-container';
    if (options.highlightToggledItems ?? false) {
      actionsList.classList.add('highlight-toggled');
    }
    actionsList.setAttribute('role', options.ariaRole ?? 'toolbar');
    if (options.ariaLabel != null) {
      actionsList.setAttribute('aria-label', options.ariaLabel!);
    }

    domNode.appendChild(actionsList);
    if (container is ActionViewItemElement) {
      container.appendChild(domNode);
    } else {
      (container as dynamic).appendChild(domNode);
    }
  }

  late final IActionBarOptions options;
  late final Object hoverDelegate;

  late IActionRunner _actionRunner;
  late final DisposableStore _actionRunnerDisposables =
      register(DisposableStore());
  Object? _context;
  late final int _orientation;
  late final ActionTrigger _triggerKeys;

  List<ActionBarViewItem> _viewItems = <ActionBarViewItem>[];
  List<ActionBarViewItem> get viewItems => _viewItems;

  late final DisposableMap<ActionBarViewItem, IDisposable> viewItemDisposables =
      register(DisposableMap<ActionBarViewItem, IDisposable>());
  int? previouslyFocusedItem;
  int? focusedItem;
  late final ActionBarFocusTracker focusTracker;

  bool triggerKeyDown = false;
  bool focusable = true;

  late final ActionBarElement domNode;
  late final ActionBarElement actionsList;

  late final Emitter<void> _onDidBlur = register(Emitter<void>());
  Event<void> get onDidBlur => _onDidBlur.event;

  late final Emitter<void> _onDidCancel = register(
    Emitter<void>(
      EmitterOptions(
        onWillAddFirstListener: () => cancelHasListener = true,
      ),
    ),
  );
  Event<void> get onDidCancel => _onDidCancel.event;
  bool cancelHasListener = false;

  late final Emitter<IRunEvent> _onDidRun = register(Emitter<IRunEvent>());
  @override
  Event<IRunEvent> get onDidRun => _onDidRun.event;

  late final Emitter<IRunEvent> _onWillRun = register(Emitter<IRunEvent>());
  @override
  Event<IRunEvent> get onWillRun => _onWillRun.event;

  void refreshRole() {
    if (length() >= 1) {
      actionsList.setAttribute('role', options.ariaRole ?? 'toolbar');
    } else {
      actionsList.setAttribute('role', 'presentation');
    }
  }

  void setAriaLabel(String label) {
    if (label.isNotEmpty) {
      actionsList.setAttribute('aria-label', label);
    } else {
      actionsList.removeAttribute('aria-label');
    }
  }

  void setFocusable(bool value) {
    focusable = value;
    if (focusable) {
      final int index = viewItems.indexWhere(
        (ActionBarViewItem vi) =>
            actionBarIsBaseActionViewItem(vi) && vi.isEnabled(),
      );
      if (index >= 0 && actionBarIsBaseActionViewItem(viewItems[index])) {
        viewItems[index].setFocusable(true);
      }
    } else {
      for (final ActionBarViewItem vi in viewItems) {
        if (actionBarIsBaseActionViewItem(vi)) vi.setFocusable(false);
      }
    }
  }

  bool isTriggerKeyEvent(ActionBarKeyboardEvent event) {
    final ActionBarViewItem? item =
        focusedItem != null ? viewItems[focusedItem!] : null;
    final bool hasAlternative = item != null &&
        actionBarIsBaseActionViewItem(item) &&
        !identical(item.getActionToRun(event), item.action);
    bool ret = false;
    for (final int keyCode in _triggerKeys.keys ?? <int>[]) {
      ret = ret ||
          event.equals(keyCode) ||
          (hasAlternative &&
              event.equals(keyCode |
                  (event.altKey ? KeyMod.Alt : 0) |
                  (event.shiftKey ? KeyMod.Shift : 0)));
    }
    return ret;
  }

  void updateFocusedItem() {
    for (int i = 0; i < actionsList.children.length; i++) {
      final ActionBarElement? elem = actionsList.item(i);
      if (elem != null && actionBarIsAncestor(actionBarGetActiveElement(), elem)) {
        focusedItem = i;
        viewItems[focusedItem!].showHover();
        break;
      }
    }
  }

  Object? get context => _context;

  set context(Object? value) {
    _context = value;
    for (final ActionBarViewItem item in viewItems) {
      item.setActionContext(value);
    }
  }

  IActionRunner get actionRunner => _actionRunner;

  set actionRunner(IActionRunner runner) {
    _actionRunner = runner;
    _actionRunnerDisposables.clear();
    _actionRunnerDisposables.add(
      _actionRunner.onDidRun((Object? e) => _onDidRun.fire(e as IRunEvent)),
    );
    _actionRunnerDisposables.add(
      _actionRunner.onWillRun((Object? e) => _onWillRun.fire(e as IRunEvent)),
    );
    for (final ActionBarViewItem item in viewItems) {
      item.actionRunner = runner;
    }
  }

  ActionViewItemElement getContainer() => domNode;

  bool hasAction(IAction action) =>
      viewItems.indexWhere((ActionBarViewItem vi) => vi.action.id == action.id) != -1;

  IAction? getAction(Object indexOrElement) {
    if (indexOrElement is int) {
      return indexOrElement >= 0 && indexOrElement < viewItems.length
          ? viewItems[indexOrElement].action
          : null;
    }

    if (actionBarIsHTMLElement(indexOrElement)) {
      Object? element = indexOrElement;
      while (element is ActionBarElement && element.parentElement != actionsList) {
        final ActionBarElement? parent = element.parentElement;
        if (parent == null) return null;
        element = parent;
      }
      if (element is ActionBarElement) {
        for (int i = 0; i < actionsList.children.length; i++) {
          if (identical(actionsList.children[i], element)) {
            return viewItems[i].action;
          }
        }
      }
    }

    return null;
  }

  void push(Object arg, [IActionOptions? opts]) {
    final IActionOptions options = opts ?? const IActionOptions();
    final List<IAction> actions = arg is List ? arg.cast<IAction>() : <IAction>[arg as IAction];

    int? index = isNumber(options.index) ? options.index : null;

    for (final IAction action in actions) {
      final ActionBarElement actionViewItemElement = actionBarCreateElement('li');
      actionViewItemElement.className = 'action-item';
      actionViewItemElement.setAttribute('role', 'presentation');

      ActionBarViewItem? item;

      // TS: `{ hoverDelegate: this._hoverDelegate, ...options, isTabList: ... }`.
      // `options` here is the per-push IActionOptions (index only); the bar's
      // own ariaRole drives `isTabList`.
      final Map<Object?, Object?> viewItemOptions = <Object?, Object?>{
        'hoverDelegate': hoverDelegate,
        ..._actionOptionsToMap(options),
        'isTabList': this.options.ariaRole == 'tablist',
      };
      final ActionViewItemProvider? provider = this.options.actionViewItemProvider;
      if (provider != null) {
        item = provider(action, viewItemOptions);
      }

      if (item == null) {
        item = actionBarCreateActionViewItem(context, action, viewItemOptions);
      }

      if (!(this.options.allowContextMenu ?? false)) {
        viewItemDisposables.set(
          item,
          actionBarAddDisposableListener(
            actionViewItemElement,
            EventType.CONTEXT_MENU,
            (dynamic e) => actionBarStopPropagation(e, true),
          ),
        );
      }

      item.actionRunner = _actionRunner;
      item.setActionContext(context);
      item.render(actionViewItemElement);

      if (index == null || index < 0 || index >= actionsList.children.length) {
        actionsList.appendChild(actionViewItemElement);
        _viewItems.add(item);
      } else {
        actionsList.insertBefore(
          actionViewItemElement,
          actionsList.children[index] as ActionBarElement,
        );
        _viewItems.insert(index, item);
        index++;
      }
    }

    if (focusable) {
      bool didFocus = false;
      for (final ActionBarViewItem item in viewItems) {
        if (!actionBarIsBaseActionViewItem(item)) continue;

        late bool focus;
        if (didFocus) {
          focus = false;
        } else if (item.action.id == Separator.ID) {
          focus = false;
        } else if (!item.isEnabled() && (this.options.focusOnlyEnabledItems ?? false)) {
          focus = false;
        } else {
          focus = true;
        }

        if (focus) {
          item.setFocusable(true);
          didFocus = true;
        } else {
          item.setFocusable(false);
        }
      }
    }

    if (focusedItem != null) {
      focus(focusedItem);
    }
    refreshRole();
  }

  Map<Object?, Object?> _actionOptionsToMap(IActionOptions options) =>
      options.index == null ? const <Object?, Object?>{} : <Object?, Object?>{'index': options.index};

  int getWidth(int index) => actionsList.item(index)?.clientWidth ?? 0;

  int getHeight(int index) => actionsList.item(index)?.clientHeight ?? 0;

  void pull(int index) {
    if (index >= 0 && index < viewItems.length) {
      actionsList.childElements[index].remove();
      viewItemDisposables.deleteAndDispose(viewItems[index]);
      _disposeArg(_viewItems.removeAt(index));
      refreshRole();
    }
  }

  void clear() {
    if (isEmpty()) return;

    if (!isFocused()) {
      focusedItem = null;
    }

    _viewItems = _disposeArg(_viewItems) as List<ActionBarViewItem>;
    viewItemDisposables.clearAndDisposeAll();
    actionBarClearNode(actionsList);
    refreshRole();
  }

  int length() => viewItems.length;
  bool isEmpty() => viewItems.length == 0;

  bool isFocused([int? index]) => index == null
      ? actionBarIsAncestor(actionBarGetActiveElement(), domNode)
      : actionBarIsAncestor(actionBarGetActiveElement(), actionsList.item(index));

  void focus([Object? arg]) {
    bool selectFirst = false;
    int? index;
    if (arg == null) {
      selectFirst = true;
    } else if (arg is int) {
      index = arg;
    } else if (arg is bool) {
      selectFirst = arg;
    }

    if (selectFirst && focusedItem == null) {
      final int firstEnabled = viewItems.indexWhere(
        (ActionBarViewItem item) => item.isEnabled(),
      );
      focusedItem = firstEnabled == -1 ? null : firstEnabled;
      updateFocus(null, null, true);
    } else {
      if (index != null) focusedItem = index;
      updateFocus(null, null, true);
    }
  }

  bool focusFirst() {
    focusedItem = length() - 1;
    return focusNext(true);
  }

  bool focusLast() {
    focusedItem = 0;
    return focusPrevious(true);
  }

  bool focusNext([bool? forceLoop, bool? forceFocus]) {
    if (focusedItem == null) {
      focusedItem = viewItems.length - 1;
    } else if (viewItems.length <= 1) {
      return false;
    }

    final int startIndex = focusedItem!;
    late ActionBarViewItem item;
    do {
      if (!(forceLoop ?? false) &&
          (options.preventLoopNavigation ?? false) &&
          focusedItem! + 1 >= viewItems.length) {
        focusedItem = startIndex;
        return false;
      }

      focusedItem = (focusedItem! + 1) % viewItems.length;
      item = viewItems[focusedItem!];
    } while (focusedItem != startIndex &&
        (((options.focusOnlyEnabledItems ?? false) && !item.isEnabled()) ||
            item.action.id == Separator.ID));

    updateFocus(null, null, forceFocus ?? false);
    return true;
  }

  bool focusPrevious([bool? forceLoop]) {
    if (focusedItem == null) {
      focusedItem = 0;
    } else if (viewItems.length <= 1) {
      return false;
    }

    final int startIndex = focusedItem!;
    late ActionBarViewItem item;
    do {
      focusedItem = focusedItem! - 1;
      if (focusedItem! < 0) {
        if (!(forceLoop ?? false) && (options.preventLoopNavigation ?? false)) {
          focusedItem = startIndex;
          return false;
        }
        focusedItem = viewItems.length - 1;
      }
      item = viewItems[focusedItem!];
    } while (focusedItem != startIndex &&
        (((options.focusOnlyEnabledItems ?? false) && !item.isEnabled()) ||
            item.action.id == Separator.ID));

    updateFocus(true);
    return true;
  }

  void updateFocus([bool? fromRight, bool? preventScroll, bool forceFocus = false]) {
    if (focusedItem == null) {
      actionBarFocusElement(actionsList, preventScroll);
    }

    if (previouslyFocusedItem != null && previouslyFocusedItem != focusedItem) {
      viewItems[previouslyFocusedItem!].blur();
    }
    final ActionBarViewItem? actionViewItem =
        focusedItem != null ? viewItems[focusedItem!] : null;
    if (actionViewItem != null) {
      bool focusItem = true;

      if (!isFunction(actionViewItem.focus)) focusItem = false;

      if ((options.focusOnlyEnabledItems ?? false) &&
          isFunction(actionViewItem.isEnabled) &&
          !actionViewItem.isEnabled()) {
        focusItem = false;
      }

      if (actionViewItem.action.id == Separator.ID) focusItem = false;

      if (!focusItem) {
        actionBarFocusElement(actionsList, preventScroll);
        previouslyFocusedItem = null;
      } else if (forceFocus || previouslyFocusedItem != focusedItem) {
        actionViewItem.focus(fromRight);
        previouslyFocusedItem = focusedItem;
      }
      if (focusItem) actionViewItem.showHover();
    }
  }

  void doTrigger(ActionBarKeyboardEvent event) {
    if (focusedItem == null) return;

    final ActionBarViewItem actionViewItem = viewItems[focusedItem!];
    if (actionBarIsBaseActionViewItem(actionViewItem)) {
      final Object? context = actionViewItem.actionContext ?? event;
      run(actionViewItem.getActionToRun(event), context);
    }
  }

  @override
  Future<void> run(IAction action, [Object? context]) async {
    final Object? result = _actionRunner.run(action, context);
    if (result is Future<void>) await result;
  }

  @override
  void dispose() {
    _context = null;
    _viewItems = _disposeArg(_viewItems) as List<ActionBarViewItem>;
    actionBarRemoveElement(getContainer());
    super.dispose();
  }
}

/// 1:1: `export function prepareActions(actions: IAction[]): IAction[]`.
List<IAction> prepareActions(List<IAction> actions) {
  if (actions.isEmpty) return actions;

  int firstIndexOfAction = -1;
  for (int i = 0; i < actions.length; i++) {
    if (actions[i].id == Separator.ID) continue;
    firstIndexOfAction = i;
    break;
  }

  if (firstIndexOfAction == -1) return <IAction>[];

  List<IAction> result = actions.sublist(firstIndexOfAction);

  for (int h = result.length - 1; h >= 0; h--) {
    final bool isSeparator = result[h].id == Separator.ID;
    if (isSeparator) {
      result.removeAt(h);
    } else {
      break;
    }
  }

  bool foundAction = false;
  for (int k = result.length - 1; k >= 0; k--) {
    final bool isSeparator = result[k].id == Separator.ID;
    if (isSeparator && !foundAction) {
      result.removeAt(k);
    } else if (!isSeparator) {
      foundAction = true;
    } else if (isSeparator) {
      foundAction = false;
    }
  }

  return result;
}
