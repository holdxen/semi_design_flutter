// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/dropdown/dropdown.ts @bfbf12b (262 lines). Translated 1:1. Do not refactor.
// Adaptations:
//   - HTMLElement / IContextMenuProvider / IMenuOptions / IAction are carried as
//     dynamic Maps or local erased interfaces (`menu.ts` is still pending in
//     the ledger). The DOM element carrier keeps the TS `classList` surface.
//   - Browser services (`$`, append, addDisposableListener, EventHelper.stop,
//     isMouseEvent, StandardKeyboardEvent, Gesture.addTarget, hover delegates,
//     contextView constants) are injectable hooks so replay tests can drive
//     them without a browser.
//   - Dart forbids top-level executable statements: the TS side-effect CSS
//     import (`import './dropdown.css'`) becomes the explicit lazy function
//     `registerDropdown()`.
// ---------------------------------------------------------------------------

import '../../../common/actions.dart' show ActionRunner;
import '../../../common/event.dart' show Emitter, Event;
import '../../../common/key_codes.dart' show KeyCode;
import '../../../common/layout.dart' show AnchorAlignment;
import '../../../common/lifecycle.dart' show Disposable, IDisposable;
import '../../dom.dart' show EventType;
import '../../touch.dart' as touch;
import '../contextview/contextview.dart'
    show
        CONTEXT_VIEW_MENU_MOTION_CLASS,
        contextViewMenuCloseAnimation;
import '../hover/hover_delegate2.dart' show getBaseLayerHoverDelegate;
import '../hover/hover_delegate_factory.dart' show getDefaultHoverDelegate;

/// 1:1: `HTMLElement` carrier used by these dropdowns.
class DropdownElement {
  DropdownElement(this.name, [this.className = '']) {
    for (final String part in className.split(RegExp(r'\s+')).where((String s) => s.isNotEmpty)) {
      classList.add(part);
    }
  }

  final String name;
  String className;
  final DropdownClassList classList = DropdownClassList();
  String textContent = '';
  final List<DropdownElement> children = <DropdownElement>[];
  final Map<String, List<void Function(dynamic)>> listeners =
      <String, List<void Function(dynamic)>>{};
  DropdownElement? parent;
  bool removed = false;

  void appendChild(DropdownElement child) {
    children.add(child);
    child.parent = this;
  }

  void addListener(String type, void Function(dynamic) handler) =>
      (listeners[type] ??= <void Function(dynamic)>[]).add(handler);

  void fire(String type, dynamic event) {
    for (final void Function(dynamic) handler in <void Function(dynamic)> [
      ...(listeners[type] ?? <void Function(dynamic)>[]),
    ]) {
      handler(event);
    }
  }

  void remove() {
    removed = true;
    parent?.children.remove(this);
  }
}

/// 1:1: the `classList` surface used by `DropdownMenu`.
class DropdownClassList {
  final Set<String> _values = <String>{};

  void add(String name) => _values.add(name);
  void remove(String name) => _values.remove(name);
  bool contains(String name) => _values.contains(name);
  Set<String> get values => _values;
}

/// 1:1: `IManagedHover` (erased carrier).
abstract class DropdownManagedHover implements IDisposable {
  void show([bool? focus]);
  void hide();
  void update(Object title, [Object? options]);
}

class _NoopDropdownManagedHover implements DropdownManagedHover {
  const _NoopDropdownManagedHover();

  @override
  void show([bool? focus]) {}

  @override
  void hide() {}

  @override
  void update(Object title, [Object? options]) {}

  @override
  void dispose() {}
}

/// 1:1: `StandardKeyboardEvent` surface used here (`equals(keybinding)`).
class DropdownKeyboardEvent {
  const DropdownKeyboardEvent(this.raw);

  final Object raw;

  bool equals(int keybinding) {
    if (raw is Map) return (raw as Map)['keybinding'] == keybinding;
    return false;
  }
}

/// 1:1: `export interface ILabelRenderer`.
typedef ILabelRenderer = IDisposable? Function(Object container);

/// 1:1: `export interface IBaseDropdownOptions`.
class IBaseDropdownOptions {
  const IBaseDropdownOptions({
    this.label,
    this.labelRenderer,
    this.isEnabled,
  });

  final String? label;
  final ILabelRenderer? labelRenderer;
  final bool Function()? isEnabled;
}

/// 1:1: `export interface IActionProvider`.
abstract class IActionProvider {
  List<Object> getActions();
}

/// 1:1: `export function isActionProvider(obj: unknown): obj is IActionProvider`.
bool isActionProvider(Object? obj) {
  if (obj == null) return false;
  if (obj is Map) return obj['getActions'] is Function;
  try {
    return (obj as dynamic).getActions is Function;
  } catch (_) {
    return false;
  }
}

/// 1:1: `export interface IDropdownMenuOptions extends IBaseDropdownOptions`.
class IDropdownMenuOptions extends IBaseDropdownOptions {
  IDropdownMenuOptions({
    super.label,
    super.labelRenderer,
    super.isEnabled,
    required this.contextMenuProvider,
    this.actions,
    this.actionProvider,
    this.menuClassName,
    this.closeAnimation,
    this.getAnchor,
    this.menuAsChild,
    this.menuAsPopover,
    this.skipTelemetry,
  });

  final Object contextMenuProvider;
  final List<Object>? actions;
  final IActionProvider? actionProvider;
  final String? menuClassName;
  final Object? closeAnimation;
  final Object Function()? getAnchor;
  final bool? menuAsChild;
  final bool? menuAsPopover;
  final bool? skipTelemetry;
}

// ---------------------------------------------------------------------------
// Injectable hooks (browser DOM and services).
// ---------------------------------------------------------------------------

DropdownElement Function(String selector) dropdownCreateElement =
    (String selector) => DropdownElement(selector, selector);

DropdownElement Function(DropdownElement parent, DropdownElement child)
    dropdownAppend = (DropdownElement parent, DropdownElement child) {
  parent.appendChild(child);
  return child;
};

IDisposable Function(Object node, String type, void Function(dynamic event) handler)
    dropdownAddDisposableListener =
    (Object node, String type, void Function(dynamic event) handler) {
  if (node is DropdownElement) node.addListener(type, handler);
  return Disposable.none;
};

void Function(Object event, [bool? cancelBubble]) dropdownStopPropagation =
    (Object event, [bool? cancelBubble]) {};

bool Function(Object event) dropdownIsMouseEvent = (Object event) => false;

Object Function(Object event) dropdownNewStandardKeyboardEvent =
    (Object event) => DropdownKeyboardEvent(event);

IDisposable Function(Object node) dropdownGestureAddTarget =
    (Object node) => Disposable.none;

Object Function() dropdownGetBaseLayerHoverDelegate =
    () => getBaseLayerHoverDelegate();

Object Function(String placement) dropdownGetDefaultHoverDelegate =
    (String placement) => getDefaultHoverDelegate(placement);

DropdownManagedHover Function(
  Object delegate,
  Object element,
  Object title, [
  Object? options,
]) dropdownSetupManagedHover = (
  Object delegate,
  Object element,
  Object title, [
  Object? options,
]) =>
    const _NoopDropdownManagedHover();

bool _dropdownRegistered = false;

/// Lazy stand-in for the TS module-level `import './dropdown.css';`.
void registerDropdown() {
  _dropdownRegistered = true;
}

bool get dropdownRegistered => _dropdownRegistered;

Object? _eventProp(Object? event, String key) {
  if (event is Map) return event[key];
  return null;
}

Object? _menuProp(Object? menu, String key) {
  if (menu is Map) return menu[key];
  return null;
}

/// 1:1: `export class BaseDropdown extends ActionRunner`.
class BaseDropdown extends ActionRunner {
  BaseDropdown(Object container, this.baseOptions) {
    _element = dropdownAppend(
      container as DropdownElement,
      dropdownCreateElement('.monaco-dropdown'),
    );
    _label = dropdownAppend(_element, dropdownCreateElement('.dropdown-label'));

    ILabelRenderer labelRenderer = baseOptions.labelRenderer ??
        (Object container) {
          (container as DropdownElement).textContent = baseOptions.label ?? '';
          return null;
        };

    for (final String event in <String>[
      EventType.CLICK,
      EventType.MOUSE_DOWN,
      touch.EventType.Tap,
    ]) {
      register(dropdownAddDisposableListener(element, event, (dynamic e) {
        // prevent default click behaviour to trigger
        dropdownStopPropagation(e, true);
      }));
    }

    for (final String event in <String>[
      EventType.MOUSE_DOWN,
      touch.EventType.Tap,
    ]) {
      register(dropdownAddDisposableListener(label!, event, (dynamic e) {
        if (baseOptions.isEnabled?.call() == false) {
          return;
        }
        if (dropdownIsMouseEvent(e) && _eventProp(e, 'button') != 0) {
          // prevent right click trigger to allow separate context menu
          return;
        }
        if (visible == true) {
          hide();
        } else {
          show();
        }
      }));
    }

    register(dropdownAddDisposableListener(
        label!, EventType.KEY_DOWN, (dynamic e) {
      final Object event = dropdownNewStandardKeyboardEvent(e);
      if ((event as DropdownKeyboardEvent).equals(KeyCode.Enter) ||
          event.equals(KeyCode.Space)) {
        // https://github.com/microsoft/vscode/issues/57997
        dropdownStopPropagation(e, true);
        if (baseOptions.isEnabled?.call() == false) {
          return;
        }
        if (visible == true) {
          hide();
        } else {
          show();
        }
      }
    }));

    final IDisposable? cleanupFn = labelRenderer(label!);
    if (cleanupFn != null) {
      register(cleanupFn);
    }

    register(dropdownGestureAddTarget(label!));
  }

  late final DropdownElement _element;
  DropdownElement? _label;
  DropdownElement? boxContainer;
  DropdownElement? contents;

  bool? visible;
  final Emitter<bool> _onDidChangeVisibility = Emitter<bool>();
  Event<bool> get onDidChangeVisibility => _onDidChangeVisibility.event;

  DropdownManagedHover? hover;

  final IBaseDropdownOptions baseOptions;

  DropdownElement get element => _element;

  DropdownElement? get label => _label;

  set tooltip(String tooltip) {
    final DropdownElement? label = _label;
    if (label != null) {
      if (hover == null && tooltip != '') {
        final Object delegate = dropdownGetBaseLayerHoverDelegate();
        final Object hoverDelegate = dropdownGetDefaultHoverDelegate('mouse');
        hover = register(
          dropdownSetupManagedHover(delegate, label, tooltip, hoverDelegate),
        );
      } else if (hover != null) {
        hover!.update(tooltip);
      }
    }
  }

  void show() {
    if (visible != true && baseOptions.isEnabled?.call() != false) {
      visible = true;
      _onDidChangeVisibility.fire(true);
    }
  }

  void hide() {
    if (visible == true) {
      visible = false;
      _onDidChangeVisibility.fire(false);
    }
  }

  bool isVisible() => visible == true;

  void onEvent(Object e, DropdownElement activeElement) {
    hide();
  }

  @override
  void dispose() {
    super.dispose();
    hide();

    if (boxContainer != null) {
      boxContainer!.remove();
      boxContainer = null;
    }

    if (contents != null) {
      contents!.remove();
      contents = null;
    }

    final DropdownElement? label = _label;
    if (label != null) {
      label.remove();
      _label = null;
    }
  }
}

/// 1:1: `export class DropdownMenu extends BaseDropdown`.
class DropdownMenu extends BaseDropdown {
  DropdownMenu(Object container, IDropdownMenuOptions options)
      : _options = options,
        super(container, options) {
    actions = options.actions ?? <Object>[];
  }

  final IDropdownMenuOptions _options;

  Object? _menuOptions;

  set menuOptions(Object? options) => _menuOptions = options;

  Object? get menuOptions => _menuOptions;

  List<Object> _actions = <Object>[];

  List<Object> get actions {
    if (_options.actionProvider != null) {
      return _options.actionProvider!.getActions();
    }
    return _actions;
  }

  set actions(List<Object> actions) => _actions = actions;

  @override
  void show() {
    if (_options.isEnabled?.call() == false) {
      return;
    }

    super.show();

    element.classList.add('active');

    (_options.contextMenuProvider as dynamic).showContextMenu(<String, Object?>{
      'getAnchor': () => _options.getAnchor?.call() ?? element,
      'getActions': () => actions,
      'getActionsContext': () =>
          menuOptions != null ? _menuProp(menuOptions, 'context') : null,
      'getActionViewItem': (Object action, Object options) {
        final Object? provider = menuOptions == null
            ? null
            : _menuProp(menuOptions, 'actionViewItemProvider');
        if (provider is Function) {
          return provider(action, options);
        }
        return null;
      },
      'getKeyBinding': (Object action) {
        final Object? provider = menuOptions == null
            ? null
            : _menuProp(menuOptions, 'getKeyBinding');
        if (provider is Function) {
          return provider(action);
        }
        return null;
      },
      'getMenuClassName': () => _getMenuClassName(),
      'closeAnimation': _options.closeAnimation ?? contextViewMenuCloseAnimation,
      'onHide': () => _onHide(),
      'actionRunner':
          menuOptions == null ? null : _menuProp(menuOptions, 'actionRunner'),
      'anchorAlignment': menuOptions == null
          ? AnchorAlignment.LEFT
          : _menuProp(menuOptions, 'anchorAlignment'),
      'domForShadowRoot':
          (_options.menuAsChild == true || _options.menuAsPopover == true)
              ? element
              : null,
      'hostAsPopover': _options.menuAsPopover,
      'skipTelemetry': _options.skipTelemetry,
    });
  }

  String _getMenuClassName() {
    final String? menuClassName = _options.menuClassName;
    final List<String> classNames = menuClassName == null
        ? <String>[]
        : menuClassName
            .split(RegExp(r'\s+'))
            .where((String name) => name.isNotEmpty)
            .toList();
    if (!classNames.contains(CONTEXT_VIEW_MENU_MOTION_CLASS)) {
      classNames.add(CONTEXT_VIEW_MENU_MOTION_CLASS);
    }
    return classNames.join(' ');
  }

  @override
  void hide() {
    super.hide();
  }

  void _onHide() {
    hide();
    element.classList.remove('active');
  }
}
