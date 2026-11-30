// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/actionbar/actionViewItems.ts @bfbf12b (519 lines). Translated 1:1. Do not refactor.
// Adaptations:
//   - HTMLElement / EventLike / IHoverDelegate / IToggleStyles / IContextViewProvider
//     are carried by dynamic hooks or local erased interfaces (actionbar.dart
//     and toggle.dart are still pending in the ledger).
//   - Browser services (isFirefox / isMacintosh / addDisposableListener /
//     EventHelper.stop / Gesture.addTarget / SelectBox / hover delegates /
//     nls.localize / document.createElement) are injectable hooks so replay
//     tests can drive them without a browser.
//   - Dart forbids top-level executable statements: the TS side-effect CSS
//     import (`import './actionbar.css'`) becomes the explicit lazy function
//     `registerActionViewItems()`.
//   - `action.class` -> `action.cssClass` (Dart keyword); `event.foo` -> Map
//     carrier lookups; `?? false` / `?? ''` carry JS undefined defaults.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' as nls;
import '../../../common/actions.dart'
    show
        Action,
        ActionRunner,
        IAction,
        IActionChangeEvent,
        IActionRunner,
        Separator,
        getActionForAltMode;
import '../../../common/lifecycle.dart' show Disposable, IDisposable;
import '../../../common/platform.dart' as platform;
import '../../../common/types.dart' show isUndefinedOrNull;
import '../../browser.dart' as browser;
import '../../dnd.dart' show DataTransfers;
import '../../dom.dart' show EventType;
import '../../touch.dart' as touch;
import '../hover/hover_delegate_factory.dart' show getDefaultHoverDelegate;
import '../select_box/select_box.dart'
    show
        ISelectBoxDelegate,
        ISelectBoxOptions,
        ISelectBoxStyles,
        ISelectOptionItem;

/// Minimal DOM carrier for `HTMLElement`. Keeps the TS `classList` surface.
class ActionViewItemClassList {
  final Set<String> values = <String>{};

  void add(String name) => values.add(name);
  void addAll(Iterable<String> names) => values.addAll(names);
  void remove(String name) => values.remove(name);
  void removeAll(Iterable<String> names) => values.removeAll(names);
  void toggle(String name, [bool? force]) {
    final bool on = force ?? !values.contains(name);
    if (on) {
      values.add(name);
    } else {
      values.remove(name);
    }
  }

  bool contains(String name) => values.contains(name);
}

/// 1:1: `HTMLElement` used by these view items, as a dynamic carrier.
class ActionViewItemElement {
  ActionViewItemElement(this.tag);

  final String tag;
  final ActionViewItemClassList classList = ActionViewItemClassList();
  final Map<String, String> attributes = <String, String>{};
  final List<ActionViewItemElement> children = <ActionViewItemElement>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};

  String textContent = '';
  int tabIndex = -1;
  bool draggable = false;
  int focusCalls = 0;
  int blurCalls = 0;
  bool removed = false;
  ActionViewItemElement? parentNode;

  void setAttribute(String key, Object value) => attributes[key] = '$value';
  void removeAttribute(String key) => attributes.remove(key);
  String? getAttribute(String key) => attributes[key];

  void appendChild(ActionViewItemElement child) {
    children.add(child);
    child.parentNode = this;
  }

  void remove() {
    parentNode?.children.remove(this);
    parentNode = null;
    removed = true;
  }

  void addListener(String type, void Function(dynamic) handler) =>
      (listeners[type] ??= <void Function(dynamic)>[]).add(handler);

  void fire(String type, dynamic event) {
    for (final void Function(dynamic) handler in [...(listeners[type] ?? <void Function(dynamic)>[])]) {
      handler(event);
    }
  }

  void focus() => focusCalls++;
  void blur() => blurCalls++;
}

/// 1:1: `IManagedHover` (erased carrier).
abstract class ActionViewItemManagedHover implements IDisposable {
  void update(Object title, [Object? options]);
  void hide();
}

class _NoopManagedHover implements ActionViewItemManagedHover {
  const _NoopManagedHover();

  @override
  void update(Object title, [Object? options]) {}

  @override
  void hide() {}

  @override
  void dispose() {}
}

/// 1:1: `IActionViewItem` from the pending `actionbar.ts`, local carrier.
abstract class IActionViewItem implements IDisposable {
  void render(ActionViewItemElement container);
  void focus();
  bool isFocused();
  void blur();
  void setFocusable(bool focusable);
  bool get trapsArrowNavigation;
}

/// 1:1: `interface IBaseActionViewItemOptions`.
class IBaseActionViewItemOptions {
  const IBaseActionViewItemOptions({
    this.draggable,
    this.isMenu,
    this.isTabList,
    this.useEventAsContext,
    this.hoverDelegate,
  });

  final bool? draggable;
  final bool? isMenu;
  final bool? isTabList;
  final bool? useEventAsContext;
  final Object? hoverDelegate;
}

/// 1:1: `interface IActionViewItemOptions`.
class IActionViewItemOptions extends IBaseActionViewItemOptions {
  IActionViewItemOptions({
    super.draggable,
    super.isMenu,
    super.isTabList,
    super.useEventAsContext,
    super.hoverDelegate,
    this.icon,
    this.label,
    this.keybinding,
    this.keybindingNotRenderedWithLabel,
    this.toggleStyles,
  });

  final bool? icon;
  final bool? label;
  final String? keybinding;
  final bool? keybindingNotRenderedWithLabel;
  final Object? toggleStyles;
}

// ---------------------------------------------------------------------------
// Injectable hooks (browser DOM and services).
// ---------------------------------------------------------------------------

bool Function() actionViewItemsIsFirefox = () => browser.isFirefox;
bool Function() actionViewItemsIsMacintosh = () => platform.isMacintosh;

IDisposable Function(Object node, String type, void Function(dynamic event) handler)
    actionViewItemsAddDisposableListener =
    (Object node, String type, void Function(dynamic event) handler) {
  if (node is ActionViewItemElement) node.addListener(type, handler);
  return Disposable.none;
};

void Function(Object event, [bool? cancelBubble]) actionViewItemsStopPropagation =
    (Object event, [bool? cancelBubble]) {};

IDisposable Function(Object node) actionViewItemsGestureAddTarget =
    (Object node) => Disposable.none;

IActionRunner Function() actionViewItemsCreateActionRunner = () => ActionRunner();

Object Function(String placement) actionViewItemsGetDefaultHoverDelegate =
    (String placement) => getDefaultHoverDelegate(placement);

ActionViewItemManagedHover Function(
  Object hoverDelegate,
  Object element,
  Object title, [
  Object? options,
]) actionViewItemsSetupManagedHover = (
  Object hoverDelegate,
  Object element,
  Object title, [
  Object? options,
]) =>
    const _NoopManagedHover();

String Function(Object data, String message, [List<Object?> args])
    actionViewItemsLocalize = (Object data, String message, [List<Object?> args = const <Object?>[]]) =>
        nls.localize(data, message, args);

ActionViewItemElement Function(String tag) actionViewItemsCreateElement =
    (String tag) => ActionViewItemElement(tag);

/// 1:1: `new SelectBox(...)`; the concrete delegate is pending in selectBox.dart.
ISelectBoxDelegate Function(
  List<ISelectOptionItem> options,
  int selected,
  Object contextViewProvider,
  ISelectBoxStyles styles, [
  ISelectBoxOptions? selectBoxOptions,
]) actionViewItemsCreateSelectBox = (
  List<ISelectOptionItem> options,
  int selected,
  Object contextViewProvider,
  ISelectBoxStyles styles, [
  ISelectBoxOptions? selectBoxOptions,
]) {
  throw UnimplementedError('SelectBox implementation is not injected');
};

bool _actionViewItemsRegistered = false;

/// Lazy stand-in for the TS module-level `import './actionbar.css';`.
/// Importing this library has no executable top-level statements; callers that
/// need the module side effects call this explicitly.
void registerActionViewItems() {
  _actionViewItemsRegistered = true;
}

bool get actionViewItemsRegistered => _actionViewItemsRegistered;

bool _jsTruthy(Object? value) {
  if (value == null) return false;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) return value.isNotEmpty;
  return true;
}

Object? _eventProp(Object? event, String key) {
  if (event is Map) return event[key];
  return null;
}

bool? _eventBool(Object? event, String key) {
  final Object? value = _eventProp(event, key);
  return value is bool ? value : null;
}

void _dataTransferSetData(Object? dataTransfer, String key, String value) {
  if (dataTransfer == null) return;
  if (dataTransfer is Map) {
    final Object? setter = dataTransfer['setData'];
    if (setter is void Function(Object?, Object?)) {
      setter(key, value);
    }
    return;
  }
  // dynamic carrier: `dataTransfer.setData(key, value)`.
  (dataTransfer as dynamic).setData(key, value);
}

/// 1:1: `export class BaseActionViewItem extends Disposable implements IActionViewItem`.
class BaseActionViewItem extends Disposable implements IActionViewItem {
  BaseActionViewItem(
    Object? context,
    this._action, [
    this.options = const IBaseActionViewItemOptions(),
  ]) {
    _context = _jsTruthy(context) ? context : this;
    if (_action is Action) {
      register(_action.onDidChange((dynamic event) {
        if (element == null) {
          // we have not been rendered yet, so there is no point in updating the UI
          return;
        }
        handleActionChangeEvent(event as IActionChangeEvent);
      }));
    }
  }

  ActionViewItemElement? element;

  Object? _context;
  final IAction _action;
  final IBaseActionViewItemOptions options;

  ActionViewItemManagedHover? _customHover;
  IActionRunner? _actionRunner;

  IAction get action => _action;

  void handleActionChangeEvent(IActionChangeEvent event) {
    if (event.enabled != null) updateEnabled();
    if (event.checked != null) updateChecked();
    if (event.cssClass != null) updateClass();
    if (event.label != null) {
      updateLabel();
      updateTooltip();
    }
    if (event.tooltip != null) updateTooltip();
  }

  IActionRunner get actionRunner {
    IActionRunner? runner = _actionRunner;
    if (runner == null) {
      runner = register(actionViewItemsCreateActionRunner());
      _actionRunner = runner;
    }
    return runner;
  }

  set actionRunner(IActionRunner runner) => _actionRunner = runner;

  bool isEnabled() => _action.enabled;

  void setActionContext(Object? newContext) => _context = newContext;

  @override
  void render(ActionViewItemElement container) {
    final ActionViewItemElement element = this.element = container;
    register(actionViewItemsGestureAddTarget(container));

    final bool enableDragging = options.draggable ?? false;
    if (enableDragging) {
      container.draggable = true;
      if (actionViewItemsIsFirefox()) {
        // Firefox: requires to set a text data transfer to get going
        register(actionViewItemsAddDisposableListener(
            container, EventType.DRAG_START, (dynamic e) {
          _dataTransferSetData(_eventProp(e, 'dataTransfer'),
              DataTransfers.TEXT, _action.label);
        }));
      }
    }

    register(actionViewItemsAddDisposableListener(
        element, touch.EventType.Tap, (dynamic e) => onClick(e, true)));

    register(actionViewItemsAddDisposableListener(
        element, EventType.MOUSE_DOWN, (dynamic e) {
      if (!enableDragging) {
        actionViewItemsStopPropagation(e, true); // do not run when dragging is on
      }
      if (_action.enabled && _eventProp(e, 'button') == 0) {
        element.classList.add('active');
      }
    }));

    if (actionViewItemsIsMacintosh()) {
      register(actionViewItemsAddDisposableListener(
          element, EventType.CONTEXT_MENU, (dynamic e) {
        if (_eventProp(e, 'button') == 0 && _eventBool(e, 'ctrlKey') == true) {
          onClick(e);
        }
      }));
    }

    register(actionViewItemsAddDisposableListener(
        element, EventType.CLICK, (dynamic e) {
      actionViewItemsStopPropagation(e, true);
      // menus do not use the click event
      if (!(options.isMenu ?? false)) onClick(e);
    }));

    register(actionViewItemsAddDisposableListener(
        element, EventType.DBLCLICK, (dynamic e) {
      actionViewItemsStopPropagation(e, true);
    }));

    for (final String event in <String>[
      EventType.MOUSE_UP,
      EventType.MOUSE_OUT,
    ]) {
      register(actionViewItemsAddDisposableListener(element, event, (dynamic e) {
        actionViewItemsStopPropagation(e);
        element.classList.remove('active');
      }));
    }
  }

  void onClick(Object event, [bool preserveFocus = false]) {
    actionViewItemsStopPropagation(event, true);
    final Object? context = isUndefinedOrNull(_context)
        ? (options.useEventAsContext ?? false)
            ? event
            : <String, Object?>{'preserveFocus': preserveFocus}
        : _context;
    actionRunner.run(getActionToRun(event), context);
  }

  IAction getActionToRun(Object event) => (options.isMenu ?? false)
      ? getActionForAltMode(
          _action,
          (
            altKey: _eventBool(event, 'altKey'),
            shiftKey: _eventBool(event, 'shiftKey'),
          ),
        )
      : _action;

  // Only set the tabIndex on the element once it is about to get focused.
  @override
  void focus() {
    final ActionViewItemElement? element = this.element;
    if (element != null) {
      element.tabIndex = 0;
      element.focus();
      element.classList.add('focused');
    }
  }

  @override
  bool isFocused() => element?.classList.contains('focused') ?? false;

  @override
  void blur() {
    final ActionViewItemElement? element = this.element;
    if (element != null) {
      element.blur();
      element.tabIndex = -1;
      element.classList.remove('focused');
    }
  }

  @override
  void setFocusable(bool focusable) {
    final ActionViewItemElement? element = this.element;
    if (element != null) element.tabIndex = focusable ? 0 : -1;
  }

  @override
  bool get trapsArrowNavigation => false;

  // TS `protected` members are public here so the replay test can override
  // them from a subclass.
  void updateEnabled() {
    // implement in subclass
  }

  void updateLabel() {
    // implement in subclass
  }

  String? getClass() => _action.cssClass;

  String? getTooltip() => _action.tooltip;

  Object? getHoverContents() => getTooltip();

  Object? getHoverOptions() => null;

  void updateTooltip() {
    final ActionViewItemElement? element = this.element;
    if (element == null) return;
    final Object title = getHoverContents() ?? '';
    updateAriaLabel();
    if (_customHover == null && title != '') {
      final Object hoverDelegate = options.hoverDelegate ??
          actionViewItemsGetDefaultHoverDelegate('element');
      _customHover = register(actionViewItemsSetupManagedHover(
          hoverDelegate, element, title, getHoverOptions()));
    } else if (_customHover != null) {
      _customHover!.update(title, getHoverOptions());
    }
  }

  void updateAriaLabel() {
    final ActionViewItemElement? element = this.element;
    if (element != null) {
      element.setAttribute('aria-label', getTooltip() ?? '');
    }
  }

  /// Hides the item's hover if it shows, and cancels one that is about to show.
  void hideHover() => _customHover?.hide();

  void updateClass() {
    // implement in subclass
  }

  void updateChecked() {
    // implement in subclass
  }

  @override
  void dispose() {
    final ActionViewItemElement? element = this.element;
    if (element != null) {
      element.remove();
      this.element = null;
    }
    _context = null;
    super.dispose();
  }
}

/// 1:1: `export class ActionViewItem extends BaseActionViewItem`.
class ActionViewItem extends BaseActionViewItem {
  ActionViewItem(
    Object? context,
    IAction action, [
    IActionViewItemOptions? inputOptions,
  ])  : super(context, action, _withDefaults(inputOptions)) {
    _itemOptions = _withDefaults(inputOptions);
    cssClass = '';
  }

  static IActionViewItemOptions _withDefaults(IActionViewItemOptions? source) {
    final IActionViewItemOptions options = source ?? IActionViewItemOptions();
    return IActionViewItemOptions(
      draggable: options.draggable,
      isMenu: options.isMenu,
      isTabList: options.isTabList,
      useEventAsContext: options.useEventAsContext,
      hoverDelegate: options.hoverDelegate,
      icon: options.icon ?? false,
      label: options.label ?? true,
      keybinding: options.keybinding,
      keybindingNotRenderedWithLabel: options.keybindingNotRenderedWithLabel,
      toggleStyles: options.toggleStyles,
    );
  }

  ActionViewItemElement? label;

  /// Typed view of the inherited `options` (TS `protected override readonly options`).
  late final IActionViewItemOptions _itemOptions;
  IActionViewItemOptions get itemOptions => _itemOptions;

  String? cssClass;

  @override
  void render(ActionViewItemElement container) {
    super.render(container);
    final ActionViewItemElement element = this.element!;

    final ActionViewItemElement label = actionViewItemsCreateElement('a');
    label.classList.add('action-label');
    label.setAttribute('role', getDefaultAriaRole());

    this.label = label;
    element.appendChild(label);

    if ((itemOptions.label ?? false) &&
        itemOptions.keybinding != null &&
        !(itemOptions.keybindingNotRenderedWithLabel ?? false)) {
      final ActionViewItemElement kbLabel = actionViewItemsCreateElement('span');
      kbLabel.classList.add('keybinding');
      kbLabel.textContent = itemOptions.keybinding!;
      element.appendChild(kbLabel);
    }

    updateClass();
    updateLabel();
    updateTooltip();
    updateEnabled();
    updateChecked();
  }

  String getDefaultAriaRole() {
    if (action.id == Separator.ID) {
      return 'presentation'; // A separator is a presentation item
    }
    if (itemOptions.isMenu ?? false) {
      return 'menuitem';
    } else if (itemOptions.isTabList ?? false) {
      return 'tab';
    } else {
      return 'button';
    }
  }

  // Only set the tabIndex on the element once it is about to get focused.
  @override
  void focus() {
    final ActionViewItemElement? label = this.label;
    if (label != null) {
      label.tabIndex = 0;
      label.focus();
    }
  }

  @override
  bool isFocused() => label != null && label!.tabIndex == 0;

  @override
  void blur() {
    final ActionViewItemElement? label = this.label;
    if (label != null) label.tabIndex = -1;
  }

  @override
  void setFocusable(bool focusable) {
    final ActionViewItemElement? label = this.label;
    if (label != null) label.tabIndex = focusable ? 0 : -1;
  }

  @override
  void updateLabel() {
    // A separator's label is a menu header, which action bars do not render
    if ((itemOptions.label ?? false) &&
        label != null &&
        action.id != Separator.ID) {
      label!.textContent = action.label;
    }
  }

  @override
  String? getTooltip() {
    if (action.id == Separator.ID) return null;

    String? title;
    if (action.tooltip.isNotEmpty) {
      title = action.tooltip;
    } else if (action.label.isNotEmpty) {
      title = action.label;
      if (itemOptions.keybinding != null) {
        title = actionViewItemsLocalize(
          <String, Object?>{
            'key': 'titleLabel',
            'comment': <String>['action title', 'action keybinding'],
          },
          '{0} ({1})',
          <Object?>[title, itemOptions.keybinding],
        );
      }
    }
    return title;
  }

  @override
  void updateClass() {
    if (cssClass != null && cssClass!.isNotEmpty && label != null) {
      for (final String name in cssClass!.split(' ')) {
        label!.classList.remove(name);
      }
    }
    if (action.id == Separator.ID && action.cssClass != null) {
      label?.classList.add(action.cssClass!);
    } else if (itemOptions.icon ?? false) {
      cssClass = getClass();
      if (label != null) {
        label!.classList.add('codicon');
        if (cssClass != null && cssClass!.isNotEmpty) {
          for (final String name in cssClass!.split(' ')) {
            label!.classList.add(name);
          }
        }
      }
      updateEnabled();
    } else {
      label?.classList.remove('codicon');
    }
  }

  @override
  void updateEnabled() {
    if (action.enabled) {
      if (label != null) {
        label!.removeAttribute('aria-disabled');
        label!.classList.remove('disabled');
      }
      element?.classList.remove('disabled');
    } else {
      if (label != null) {
        label!.setAttribute('aria-disabled', 'true');
        label!.classList.add('disabled');
      }
      element?.classList.add('disabled');
    }
  }

  @override
  void updateAriaLabel() {
    final ActionViewItemElement? label = this.label;
    if (label != null) {
      label.setAttribute('aria-label', getTooltip() ?? '');
    }
  }

  @override
  void updateChecked() {
    final ActionViewItemElement? label = this.label;
    if (label == null) return;
    if (action.checked != null) {
      label.classList.toggle('checked', action.checked!);
      if (itemOptions.isTabList ?? false) {
        label.setAttribute('aria-selected', action.checked! ? 'true' : 'false');
      } else {
        label.setAttribute('aria-pressed', action.checked! ? 'true' : 'false');
        label.setAttribute('role', 'button');
      }
    } else {
      label.classList.remove('checked');
      label.removeAttribute((itemOptions.isTabList ?? false) ? 'aria-selected' : 'aria-pressed');
      label.setAttribute('role', getDefaultAriaRole());
    }
  }
}

/// 1:1: `export class SelectActionViewItem<T = string> extends BaseActionViewItem`.
class SelectActionViewItem<T> extends BaseActionViewItem {
  SelectActionViewItem(
    super.context,
    super.action,
    List<ISelectOptionItem> options,
    int selected,
    Object contextViewProvider,
    ISelectBoxStyles styles, [
    ISelectBoxOptions? selectBoxOptions,
  ]) {
    selectBox = register(actionViewItemsCreateSelectBox(
        options, selected, contextViewProvider, styles, selectBoxOptions));
    selectBox.setFocusable(false);
    register(selectBox);
    registerListeners();
  }

  late final ISelectBoxDelegate selectBox;

  void setOptions(List<ISelectOptionItem> options, [int? selected]) =>
      selectBox.setOptions(options, selected);

  void select(int index) => selectBox.select(index);

  void registerListeners() {
    register(selectBox.onDidSelect((dynamic e) {
      final Map<String, Object?> data = e as Map<String, Object?>;
      runAction(data['selected'] as String, data['index'] as int);
    }));
  }

  void runAction(String option, int index) {
    actionRunner.run(action, getActionContext(option, index));
  }

  Object? getActionContext(String option, int index) => option;

  @override
  void setFocusable(bool focusable) => selectBox.setFocusable(focusable);

  @override
  void focus() => selectBox.focus();

  @override
  void blur() => selectBox.blur();

  @override
  void render(ActionViewItemElement container) => selectBox.render(container);
}
