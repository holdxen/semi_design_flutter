// ---------------------------------------------------------------------------
// Port of vscode/src/vs/base/browser/ui/dropdown/dropdownActionViewItem.ts @bfbf12b (275 lines). Translated 1:1. Do not refactor.
// Adaptations:
//   - HTMLElement / IContextMenuProvider / ResolvedKeybinding / IActionRunner
//     are carried by the existing erased interfaces or dynamic carriers.
//   - Browser services (`$`, append, addDisposableListener, h,
//     StandardKeyboardEvent, hover delegates, nls.localize, ThemeIcon,
//     Codicon) and widget construction (`new Action`, `new DropdownMenu`) are
//     injectable hooks so replay tests can drive them without a browser.
//   - Dart forbids top-level executable statements: the TS side-effect CSS
//     import (`import './dropdown.css'`) becomes the explicit lazy function
//     `registerDropdownActionViewItem()`.
//   - TS private members are public where the replay test needs to observe
//     them; `classNames: string[] | string` is carried as `Object?`.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' as nls;
import '../../../common/actions.dart' show Action, IAction, IActionRunner;
import '../../../common/codicons.dart' show Codicon;
import '../../../common/event.dart' show Emitter, Event;
import '../../../common/key_codes.dart' show KeyCode;
import '../../../common/lifecycle.dart' show Disposable, IDisposable;
import '../../../common/themables.dart' show ThemeIcon;
import '../../dom.dart' show EventType;
import '../../keyboard_event.dart' show KeyboardEvent, StandardKeyboardEvent;
import '../actionbar/action_view_items.dart'
    show
        ActionViewItem,
        ActionViewItemElement,
        BaseActionViewItem,
        IActionViewItemOptions,
        IBaseActionViewItemOptions;
import '../hover/hover_delegate2.dart' show getBaseLayerHoverDelegate;
import '../hover/hover_delegate_factory.dart' show getDefaultHoverDelegate;
import './dropdown.dart'
    show IActionProvider, IDropdownMenuOptions, ILabelRenderer, DropdownMenu;

/// 1:1: `export interface IActionViewItemProvider` (from the pending
/// `actionbar.ts`; carried locally so this port stays standalone).
typedef IActionViewItemProvider = Object? Function(IAction action, Object options);

/// 1:1: `export interface IKeybindingProvider`.
typedef IKeybindingProvider = Object? Function(IAction action);

/// 1:1: `export interface IAnchorAlignmentProvider`.
typedef IAnchorAlignmentProvider = int Function();

/// 1:1: `export interface IDropdownMenuActionViewItemOptions`.
class IDropdownMenuActionViewItemOptions extends IBaseActionViewItemOptions {
  IDropdownMenuActionViewItemOptions({
    super.draggable,
    super.isMenu,
    super.isTabList,
    super.useEventAsContext,
    super.hoverDelegate,
    this.actionViewItemProvider,
    this.keybindingProvider,
    this.actionRunner,
    this.classNames,
    this.menuClassName,
    this.closeAnimation,
    this.getAnchor,
    this.anchorAlignmentProvider,
    this.menuAsChild,
    this.menuAsPopover,
    this.skipTelemetry,
  });

  final IActionViewItemProvider? actionViewItemProvider;
  final IKeybindingProvider? keybindingProvider;
  final IActionRunner? actionRunner;

  /// `string[] | string` from TS.
  final Object? classNames;
  final String? menuClassName;
  final Object? closeAnimation;
  final Object Function()? getAnchor;
  final IAnchorAlignmentProvider? anchorAlignmentProvider;
  final bool? menuAsChild;
  final bool? menuAsPopover;
  final bool? skipTelemetry;
}

/// 1:1: the `StandardKeyboardEvent` surface used here.
abstract class DropdownActionViewItemKeyboardEvent {
  bool equals(int keybinding);
  void preventDefault();
  void stopPropagation();
}

class _StandardDropdownKeyboardEvent implements DropdownActionViewItemKeyboardEvent {
  _StandardDropdownKeyboardEvent(this.raw, this._standard);

  final Object raw;
  final StandardKeyboardEvent _standard;

  @override
  bool equals(int keybinding) => _standard.equals(keybinding);

  @override
  void preventDefault() => (raw as dynamic).preventDefault();

  @override
  void stopPropagation() => (raw as dynamic).stopPropagation();
}

// ---------------------------------------------------------------------------
// Injectable hooks (browser DOM and services).
// ---------------------------------------------------------------------------

/// 1:1: `$('a.action-label')`.
ActionViewItemElement Function(String selector) dropdownActionViewItemCreateElement =
    (String selector) => ActionViewItemElement(selector);

/// 1:1: `append(parent, child)`.
Object Function(ActionViewItemElement parent, Object child)
    dropdownActionViewItemAppend = (ActionViewItemElement parent, Object child) {
  parent.appendChild(child as ActionViewItemElement);
  return child;
};

/// 1:1: `h(tag, ...)`; returns the map of named elements plus `'root'`.
Map<String, ActionViewItemElement> Function(
  String tag,
  Object? attributesOrChildren, [
  List<Object>? children,
]) dropdownActionViewItemH = (
  String tag,
  Object? attributesOrChildren, [
  List<Object>? children,
]) {
  final RegExpMatch? match = RegExp(
    r'^(?<tag>[\w-]+)?(?:#(?<id>[\w-]+))?(?<class>(?:\.[\w-]+)*)$',
  ).firstMatch(tag);
  final ActionViewItemElement el = ActionViewItemElement(
    match?.namedGroup('tag') ?? 'div',
  );
  final String? classGroup = match?.namedGroup('class');
  if (classGroup != null) {
    for (final String name in classGroup.split('.')) {
      if (name.isNotEmpty) el.classList.add(name);
    }
  }
  if (attributesOrChildren is List) {
    for (final Object child in attributesOrChildren) {
      if (child is ActionViewItemElement) el.appendChild(child);
    }
  }
  if (children != null) {
    for (final Object child in children) {
      if (child is ActionViewItemElement) el.appendChild(child);
    }
  }
  return <String, ActionViewItemElement>{'root': el};
};

/// 1:1: `addDisposableListener(...)`.
IDisposable Function(Object node, String type, void Function(dynamic event) handler)
    dropdownActionViewItemAddDisposableListener = (
  Object node,
  String type,
  void Function(dynamic event) handler,
) {
  if (node is ActionViewItemElement) node.addListener(type, handler);
  return Disposable.none;
};

/// 1:1: `getDefaultHoverDelegate(placement)`.
Object Function(String placement) dropdownActionViewItemGetDefaultHoverDelegate =
    getDefaultHoverDelegate;

/// 1:1: `getBaseLayerHoverDelegate()`.
Object Function() dropdownActionViewItemGetBaseLayerHoverDelegate =
    () => getBaseLayerHoverDelegate();

/// 1:1: `getBaseLayerHoverDelegate().setupManagedHover(...)` /
/// `BaseActionViewItem.updateTooltip()`'s hover setup.
IDisposable Function(Object delegate, Object element, Object title, [Object? options])
    dropdownActionViewItemSetupManagedHover = (
  Object delegate,
  Object element,
  Object title, [
  Object? options,
]) =>
    Disposable.none;

/// 1:1: `nls.localize(...)`.
String Function(Object data, String message, [List<Object?> args])
    dropdownActionViewItemLocalize = (
  Object data,
  String message, [
  List<Object?> args = const <Object?>[],
]) =>
    nls.localize(data, message, args);

/// 1:1: `ThemeIcon.asClassNameArray(...)`.
List<String> Function(Object icon) dropdownActionViewItemAsClassNameArray =
    (Object icon) => ThemeIcon.asClassNameArray(icon as ThemeIcon);

/// 1:1: `Codicon.dropDownButton`.
Object Function() dropdownActionViewItemCodiconDropDownButton =
    () => Codicon['dropDownButton']!;

/// 1:1: `new Action(...)`; `cssClass` carries TS `undefined` as `null`.
IAction Function(String id, String label, Object? cssClass, bool enabled)
    dropdownActionViewItemCreateAction = (
  String id,
  String label,
  Object? cssClass,
  bool enabled,
) =>
    Action(id, label, (cssClass as String?) ?? '', enabled);

/// 1:1: `new DropdownMenu(container, options)`.
Object Function(Object container, Object options)
    dropdownActionViewItemCreateDropdownMenu = (
  Object container,
  Object options,
) =>
    DropdownMenu(container, options as IDropdownMenuOptions);

/// 1:1: `new StandardKeyboardEvent(e)`.
DropdownActionViewItemKeyboardEvent Function(Object event)
    dropdownActionViewItemNewStandardKeyboardEvent = (Object event) {
  final StandardKeyboardEvent standard =
      StandardKeyboardEvent(event as KeyboardEvent);
  return _StandardDropdownKeyboardEvent(event, standard);
};

final Expando<String> _ariaLabels = Expando<String>();

/// 1:1: `element.ariaLabel = value` (DOM property, not an attribute).
void Function(Object element, String value) dropdownActionViewItemSetAriaLabel =
    (Object element, String value) => _ariaLabels[element] = value;

bool _registered = false;

/// Lazy stand-in for the TS module-level `import './dropdown.css';`.
void registerDropdownActionViewItem() {
  _registered = true;
}

bool get dropdownActionViewItemRegistered => _registered;

/// 1:1: `export class DropdownMenuActionViewItem extends BaseActionViewItem`.
class DropdownMenuActionViewItem extends BaseActionViewItem {
  DropdownMenuActionViewItem(
    IAction action,
    Object menuActionsOrProvider,
    Object contextMenuProvider, [
    IDropdownMenuActionViewItemOptions? options,
  ])  : _options = options ?? IDropdownMenuActionViewItemOptions(),
        _context = null,
        super(null, action, options ?? IDropdownMenuActionViewItemOptions()) {
    _context = this;
    this.menuActionsOrProvider = menuActionsOrProvider;
    this.contextMenuProvider = contextMenuProvider;
    if (_options.actionRunner != null) {
      actionRunner = _options.actionRunner!;
    }
    register(_onDidChangeVisibility);
  }

  final IDropdownMenuActionViewItemOptions _options;
  Object? _context;

  late Object menuActionsOrProvider;
  late Object contextMenuProvider;

  /// TS `private actionItem: HTMLElement | null`.
  ActionViewItemElement? actionItem;

  /// TS `private dropdownMenu: DropdownMenu | undefined`.
  Object? dropdownMenu;

  final Emitter<bool> _onDidChangeVisibility = Emitter<bool>();
  Event<bool> get onDidChangeVisibility => _onDidChangeVisibility.event;

  /// TS `protected override readonly options`.
  IDropdownMenuActionViewItemOptions get typedOptions => _options;

  @override
  void render(ActionViewItemElement container) {
    actionItem = container;

    final ILabelRenderer labelRenderer = (Object el) {
      element = dropdownActionViewItemAppend(
          el as ActionViewItemElement,
          dropdownActionViewItemCreateElement('a.action-label')) as ActionViewItemElement;
      setAriaLabelAttributes(element!);
      return renderLabel(element!);
    };

    final bool isActionsArray = menuActionsOrProvider is List;
    final IDropdownMenuOptions options = IDropdownMenuOptions(
      contextMenuProvider: contextMenuProvider,
      labelRenderer: labelRenderer,
      isEnabled: () => action.enabled,
      menuAsChild: _options.menuAsChild,
      menuAsPopover: _options.menuAsPopover,
      actions: isActionsArray
          ? (menuActionsOrProvider as List).cast<Object>()
          : null,
      actionProvider: isActionsArray
          ? null
          : menuActionsOrProvider as IActionProvider,
      menuClassName: _options.menuClassName,
      closeAnimation: _options.closeAnimation,
      getAnchor: _options.getAnchor,
      skipTelemetry: _options.skipTelemetry,
    );

    dropdownMenu = dropdownActionViewItemCreateDropdownMenu(container, options);
    register((dropdownMenu as dynamic).onDidChangeVisibility((bool visible) {
      element?.setAttribute('aria-expanded', '$visible');
      _onDidChangeVisibility.fire(visible);
    }));

    (dropdownMenu as dynamic).menuOptions = <String, Object?>{
      'actionViewItemProvider': _options.actionViewItemProvider,
      'actionRunner': actionRunner,
      'getKeyBinding': _options.keybindingProvider,
      'context': _context,
    };

    if (_options.anchorAlignmentProvider != null) {
      final DropdownMenuActionViewItem that = this;
      (dropdownMenu as dynamic).menuOptions = <String, Object?>{
        ...((dropdownMenu as dynamic).menuOptions as Map<String, Object?>),
        'anchorAlignment': () => that._options.anchorAlignmentProvider!(),
      };
    }

    updateTooltip();
    updateEnabled();
  }

  /// 1:1: `protected renderLabel(element: HTMLElement): IDisposable | null`.
  IDisposable? renderLabel(ActionViewItemElement element) {
    List<String> classNames = <String>[];

    final Object? classNamesOption = _options.classNames;
    if (classNamesOption is String) {
      classNames = classNamesOption
          .split(RegExp(r'\s+'))
          .where((String s) => s.isNotEmpty)
          .toList();
    } else if (classNamesOption is List) {
      classNames = classNamesOption.map((Object? c) => '$c').toList();
    }

    // todo@aeschli: remove codicon, should come through `this.options.classNames`
    if (!classNames.contains('icon')) {
      classNames.add('codicon');
    }

    element.classList.addAll(classNames);

    if (action.label.isNotEmpty) {
      register(dropdownActionViewItemSetupManagedHover(
        dropdownActionViewItemGetBaseLayerHoverDelegate(),
        element,
        action.label,
        _options.hoverDelegate ??
            dropdownActionViewItemGetDefaultHoverDelegate('mouse'),
      ));
    }

    return null;
  }

  /// 1:1: `protected setAriaLabelAttributes(element: HTMLElement): void`.
  void setAriaLabelAttributes(ActionViewItemElement element) {
    element.setAttribute('role', 'button');
    element.setAttribute('aria-haspopup', 'true');
    element.setAttribute('aria-expanded', 'false');
    dropdownActionViewItemSetAriaLabel(element, action.label.isEmpty ? '' : action.label);
  }

  @override
  String? getTooltip() {
    String? title;
    if (action.tooltip.isNotEmpty) {
      title = action.tooltip;
    } else if (action.label.isNotEmpty) {
      title = action.label;
    }
    return title;
  }

  @override
  void setActionContext(Object? newContext) {
    super.setActionContext(newContext);
    _context = newContext;

    final Object? menu = dropdownMenu;
    if (menu != null) {
      final Object? current = (menu as dynamic).menuOptions;
      if (current != null) {
        (current as Map<String, Object?>)['context'] = newContext;
      } else {
        (menu as dynamic).menuOptions = <String, Object?>{'context': newContext};
      }
    }
  }

  /// 1:1: `show(): void`.
  void show() {
    final Object? menu = dropdownMenu;
    if (menu != null) (menu as dynamic).show();
  }

  @override
  void updateEnabled() {
    final bool disabled = !action.enabled;
    actionItem?.classList.toggle('disabled', disabled);
    element?.classList.toggle('disabled', disabled);
    element?.setAttribute('aria-disabled', '$disabled');
  }
}

/// 1:1: `export interface IActionWithDropdownActionViewItemOptions`.
class IActionWithDropdownActionViewItemOptions extends IActionViewItemOptions {
  IActionWithDropdownActionViewItemOptions({
    super.draggable,
    super.isMenu,
    super.isTabList,
    super.useEventAsContext,
    super.hoverDelegate,
    super.icon,
    super.label,
    super.keybinding,
    super.keybindingNotRenderedWithLabel,
    super.toggleStyles,
    required this.menuActionsOrProvider,
    this.menuActionClassNames,
    this.keybindingProvider,
  });

  final Object menuActionsOrProvider;
  final List<String>? menuActionClassNames;
  final IKeybindingProvider? keybindingProvider;
}

/// 1:1: `const menuActionsProvider: IActionProvider`.
class _MenuActionsProvider implements IActionProvider {
  const _MenuActionsProvider(this._getActions);

  final List<Object> Function() _getActions;

  @override
  List<Object> getActions() => _getActions();
}

/// 1:1: `export class ActionWithDropdownActionViewItem extends ActionViewItem`.
class ActionWithDropdownActionViewItem extends ActionViewItem {
  ActionWithDropdownActionViewItem(
    Object? context,
    IAction action,
    this.dropdownOptions, [
    this.contextMenuProvider = const <String, Object>{'name': 'ctxMenu'},
  ]) : super(context, action, dropdownOptions);

  final IActionWithDropdownActionViewItemOptions dropdownOptions;
  final Object contextMenuProvider;

  /// TS `protected dropdownMenuActionViewItem: DropdownMenuActionViewItem | undefined`.
  DropdownMenuActionViewItem? dropdownMenuActionViewItem;

  @override
  void render(ActionViewItemElement container) {
    super.render(container);
    final ActionViewItemElement element = this.element!;
    element.classList.add('action-dropdown-item');

    final IActionProvider menuActionsProvider = _MenuActionsProvider(() {
      final Object actionsProvider = dropdownOptions.menuActionsOrProvider;
      return actionsProvider is List
          ? actionsProvider.cast<Object>()
          : (actionsProvider as IActionProvider).getActions();
    });

    final List<String> menuActionClassNames =
        dropdownOptions.menuActionClassNames ?? const <String>[];
    final Map<String, ActionViewItemElement> inner =
        dropdownActionViewItemH('div', <String, Object>{});
    final Map<String, ActionViewItemElement> separator = dropdownActionViewItemH(
      'div.action-dropdown-item-separator',
      <Object>[inner['root']!],
    );
    final ActionViewItemElement separatorElement = separator['root']!;
    separatorElement.classList.toggle(
      'prominent',
      menuActionClassNames.contains('prominent'),
    );
    dropdownActionViewItemAppend(element, separatorElement);

    dropdownMenuActionViewItem = register(DropdownMenuActionViewItem(
      dropdownActionViewItemCreateAction(
        'dropdownAction',
        dropdownActionViewItemLocalize(
          <String, Object>{'key': 'moreActions'},
          'More Actions...',
        ),
        null,
        action.enabled,
      ),
      menuActionsProvider,
      contextMenuProvider,
      IDropdownMenuActionViewItemOptions(
        classNames: <Object>[
          'dropdown',
          ...dropdownActionViewItemAsClassNameArray(
              dropdownActionViewItemCodiconDropDownButton()),
          ...menuActionClassNames,
        ],
        hoverDelegate: dropdownOptions.hoverDelegate,
        keybindingProvider: dropdownOptions.keybindingProvider,
      ),
    ));
    dropdownMenuActionViewItem!.render(element);

    register(dropdownActionViewItemAddDisposableListener(
        element, EventType.KEY_DOWN, (dynamic e) {
      // If we don't have any actions then the dropdown is hidden so don't try
      // to focus it #164050
      if (menuActionsProvider.getActions().isEmpty) {
        return;
      }
      final DropdownActionViewItemKeyboardEvent event =
          dropdownActionViewItemNewStandardKeyboardEvent(e as Object);
      bool handled = false;
      if (dropdownMenuActionViewItem?.isFocused() == true &&
          event.equals(KeyCode.LeftArrow)) {
        handled = true;
        dropdownMenuActionViewItem?.blur();
        focus();
      } else if (isFocused() && event.equals(KeyCode.RightArrow)) {
        handled = true;
        blur();
        dropdownMenuActionViewItem?.focus();
      }
      if (handled) {
        event.preventDefault();
        event.stopPropagation();
      }
    }));
  }

  @override
  void blur() {
    super.blur();
    dropdownMenuActionViewItem?.blur();
  }

  @override
  void setFocusable(bool focusable) {
    super.setFocusable(focusable);
    dropdownMenuActionViewItem?.setFocusable(focusable);
  }

  @override
  void updateEnabled() {
    super.updateEnabled();
    final DropdownMenuActionViewItem? inner = dropdownMenuActionViewItem;
    if (inner != null) {
      (inner.action as dynamic).enabled = action.enabled;
    }
  }
}
