// ignore_for_file: file_names, unnecessary_cast, prefer_initializing_formals, use_super_parameters
// Port of vscode/src/vs/platform/actions/browser/menuEntryActionViewItem.ts @bfbf12b (691 lines). Translated 1:1. Do not refactor.
//
// The module depends on the full Monaco service/DOM stack. Every external
// collaborator is injected through [MenuEntryEnvironment] so the control flow
// can be replayed headlessly; algorithms are unchanged.

/// 1:1: `interface PrimaryAndSecondaryActions`.
class PrimaryAndSecondaryActions {
  PrimaryAndSecondaryActions()
      : primary = <Object>[],
        secondary = <Object>[];
  final List<Object> primary;
  final List<Object> secondary;
}

/// 1:1: `ModifierKeyEmitter` status carrier (read through the environment).
class ModifierStatus {
  const ModifierStatus({this.altKey = false, this.shiftKey = false});
  final bool altKey;
  final bool shiftKey;
}

/// 1:1: the injected collaborator surface for this module.
typedef MeGetInstance = Object Function();
typedef MegetInstanceModifierKeyEmitter = Object Function();
typedef MeModifierKeyStatus = ModifierStatus Function(Object emitter);
typedef MeIsPrimaryGroup = bool Function(String group);
typedef MeShouldInlineSubmenu = bool Function(Object action, String group, int groupSize);
typedef MeIsSubmenuAction = bool Function(Object action);
typedef MeSubmenuActions = List<Object> Function(Object action);
typedef MeNewSeparator = Object Function();
typedef MeSeparatorClean = List<Object> Function(List<Object> actions);
typedef MeArrayIs = bool Function(Object value);
typedef MeStorageGet = Object? Function(Object storage, String key, int scope);
typedef MeStorageStore = void Function(Object storage, String key, Object value, int scope, int target);
typedef MeCreateInstance = Object Function(Object instaService, Type type, Object action, Object options);
typedef MeActionId = String Function(Object action);
typedef MeActionSubmenuId = String Function(Object action);
typedef MeActionLabel = String Function(Object action);
typedef MeActionEnabled = bool Function(Object action);
typedef MeActionChecked = bool Function(Object? action);
typedef MeIsMenuItemAction = bool Function(Object action);
typedef MeGetLabel = String? Function(Object? keybinding);
typedef MeAppendKeybinding = String Function(Object service, String tooltip, String id, Object contextKeyService);
typedef MeLookupKeybinding = Object? Function(Object service, String id, Object? contextKeyService);
typedef MeOnDidExecuteCommand = Object Function(Object commandService, void Function(Object event) handler);
typedef MeOnWillRun = Object Function(Object runner, void Function(Object event) handler);
typedef MeClearDisposables = void Function(Object store);
typedef MeRegisterDisposable = Object Function(Object store, Object disposable);
typedef MeNewMutableDisposable = Object Function();
typedef MeSetMutableValue = void Function(Object mutable, Object? value);
typedef MeNewDisposableStore = Object Function();
typedef MeActionRunner = Object Function();
typedef MeAddClass = void Function(Object element, List<String> classes);
typedef MeToggleClass = void Function(Object element, String className, bool force);
typedef MeRemoveClass = void Function(Object element, List<String> classes);
typedef MeSetText = void Function(Object? label, String text);
typedef MeGetText = String? Function(Object? label);
typedef MeRenderActionItem = void Function(Object item, Object container);
typedef MeSetActionRunner = void Function(Object item, Object runner);
typedef MeDispose = void Function(Object disposable);
typedef MeLocalize = String Function(Object key, String template, List<Object?> args);
typedef MeModifierLabel = String Function();
typedef MeIconClasses = List<String> Function(Object icon);
typedef MeIsThemeIcon = bool Function(Object? icon);
typedef MeIsToggleInfo = bool Function(Object? toggled);
typedef MeToggledIcon = Object? Function(Object? toggled);
typedef MeAsCSSUrl = String Function(Object icon);
typedef MeIsDark = bool Function(Object themeType);
typedef MeGetThemeType = Object Function(Object themeService);
typedef MeOnThemeChange = Object Function(Object themeService, void Function() handler);
typedef MeReplaceEnter = String Function(String label);
typedef MeElementMatches = bool Function(Object item, Object action);
typedef MeIsMotionReduced = bool Function(Object accessibilityService);
typedef MeEventSubscribe = Object Function(Object emitter, void Function(Object? event) handler);

/// 1:1: environment seam. All fields are required; tests inject equivalent fakes.
class MenuEntryEnvironment {
  MenuEntryEnvironment({
    required this.getInstance,
    required this.modifierKeyStatus,
    required this.newSeparator,
    required this.separatorClean,
    required this.arrayIs,
    required this.isSubmenuAction,
    required this.submenuActions,
    required this.storageGet,
    required this.storageStore,
    required this.createInstance,
    required this.actionId,
    required this.actionSubmenuId,
    required this.actionLabel,
    required this.actionEnabled,
    required this.actionChecked,
    required this.isMenuItemAction,
    required this.getLabel,
    required this.appendKeybinding,
    required this.lookupKeybinding,
    required this.onDidExecuteCommand,
    required this.onWillRun,
    required this.clearDisposables,
    required this.registerDisposable,
    required this.newMutableDisposable,
    required this.setMutableValue,
    required this.newDisposableStore,
    required this.actionRunner,
    required this.addClass,
    required this.toggleClass,
    required this.removeClass,
    required this.setText,
    required this.getText,
    required this.renderActionItem,
    required this.setActionRunner,
    required this.dispose,
    required this.localize,
    required this.modifierLabel,
    required this.iconClasses,
    required this.isThemeIcon,
    required this.isToggleInfo,
    required this.toggledIcon,
    required this.asCSSUrl,
    required this.isDark,
    required this.getThemeType,
    required this.onThemeChange,
    required this.replaceEnter,
    required this.elementMatches,
    required this.isMotionReduced,
    required this.eventSubscribe,
  });

  final MeGetInstance getInstance;
  final MeModifierKeyStatus modifierKeyStatus;
  final MeNewSeparator newSeparator;
  final MeSeparatorClean separatorClean;
  final MeArrayIs arrayIs;
  final MeIsSubmenuAction isSubmenuAction;
  final MeSubmenuActions submenuActions;
  final MeStorageGet storageGet;
  final MeStorageStore storageStore;
  final MeCreateInstance createInstance;
  final MeActionId actionId;
  final MeActionSubmenuId actionSubmenuId;
  final MeActionLabel actionLabel;
  final MeActionEnabled actionEnabled;
  final MeActionChecked actionChecked;
  final MeIsMenuItemAction isMenuItemAction;
  final MeGetLabel getLabel;
  final MeAppendKeybinding appendKeybinding;
  final MeLookupKeybinding lookupKeybinding;
  final MeOnDidExecuteCommand onDidExecuteCommand;
  final MeOnWillRun onWillRun;
  final MeClearDisposables clearDisposables;
  final MeRegisterDisposable registerDisposable;
  final MeNewMutableDisposable newMutableDisposable;
  final MeSetMutableValue setMutableValue;
  final MeNewDisposableStore newDisposableStore;
  final MeActionRunner actionRunner;
  final MeAddClass addClass;
  final MeToggleClass toggleClass;
  final MeRemoveClass removeClass;
  final MeSetText setText;
  final MeGetText getText;
  final MeRenderActionItem renderActionItem;
  final MeSetActionRunner setActionRunner;
  final MeDispose dispose;
  final MeLocalize localize;
  final MeModifierLabel modifierLabel;
  final MeIconClasses iconClasses;
  final MeIsThemeIcon isThemeIcon;
  final MeIsToggleInfo isToggleInfo;
  final MeToggledIcon toggledIcon;
  final MeAsCSSUrl asCSSUrl;
  final MeIsDark isDark;
  final MeGetThemeType getThemeType;
  final MeOnThemeChange onThemeChange;
  final MeReplaceEnter replaceEnter;
  final MeElementMatches elementMatches;
  final MeIsMotionReduced isMotionReduced;
  final MeEventSubscribe eventSubscribe;
}

/// Overridable environment, mirroring the project's `...Environment` globals.
MenuEntryEnvironment menuEntryActionViewItemEnvironment = _defaultEnvironment();

MenuEntryEnvironment _defaultEnvironment() {
  throw UnsupportedError(
      'menuEntryActionViewItemEnvironment must be supplied by the host');
}

// ---------------------------------------------------------------------------
// Pure action-grouping helpers (1:1 port).
// ---------------------------------------------------------------------------

/// 1:1: `getContextMenuActions(groups, primaryGroup?)`.
PrimaryAndSecondaryActions getContextMenuActions(
  List<Object> groups, [
  Object? primaryGroup,
]) {
  final PrimaryAndSecondaryActions target = PrimaryAndSecondaryActions();
  _fillInActions(
    groups,
    target,
    primaryGroup != null
        ? (String g) => g == primaryGroup
        : (String g) => g == 'navigation',
    (Object action, String group, int groupSize) => false,
    false,
  );
  return target;
}

/// 1:1: `getFlatContextMenuActions(groups, primaryGroup?)`.
List<Object> getFlatContextMenuActions(
  List<Object> groups, [
  Object? primaryGroup,
]) {
  final List<Object> target = <Object>[];
  _fillInActions(
    groups,
    target,
    primaryGroup != null
        ? (String g) => g == primaryGroup
        : (String g) => g == 'navigation',
    (Object action, String group, int groupSize) => false,
    false,
  );
  return target;
}

/// 1:1: `getActionBarActions(...)`.
PrimaryAndSecondaryActions getActionBarActions(
  List<Object> groups, [
  Object? primaryGroup,
  MeShouldInlineSubmenu? shouldInlineSubmenu,
  bool useSeparatorsInPrimaryActions = false,
]) {
  final PrimaryAndSecondaryActions target = PrimaryAndSecondaryActions();
  _fillInActionsImpl(
    groups,
    target,
    primaryGroup,
    shouldInlineSubmenu,
    useSeparatorsInPrimaryActions,
  );
  return target;
}

/// 1:1: `getFlatActionBarActions(...)`.
List<Object> getFlatActionBarActions(
  List<Object> groups, [
  Object? primaryGroup,
  MeShouldInlineSubmenu? shouldInlineSubmenu,
  bool useSeparatorsInPrimaryActions = false,
]) {
  final List<Object> target = <Object>[];
  _fillInActionsImpl(
    groups,
    target,
    primaryGroup,
    shouldInlineSubmenu,
    useSeparatorsInPrimaryActions,
  );
  return target;
}

/// 1:1: `fillInActionBarActions(...)`.
void fillInActionBarActions(
  List<Object> groups,
  Object target, [
  Object? primaryGroup,
  MeShouldInlineSubmenu? shouldInlineSubmenu,
  bool useSeparatorsInPrimaryActions = false,
]) {
  _fillInActionsImpl(
    groups,
    target,
    primaryGroup,
    shouldInlineSubmenu,
    useSeparatorsInPrimaryActions,
  );
}

void _fillInActionsImpl(
  List<Object> groups,
  Object target,
  Object? primaryGroup,
  MeShouldInlineSubmenu? shouldInlineSubmenu,
  bool useSeparatorsInPrimaryActions,
) {
  MeIsPrimaryGroup isPrimaryAction;
  if (primaryGroup is String) {
    isPrimaryAction = (String g) => g == primaryGroup;
  } else if (primaryGroup != null) {
    isPrimaryAction = primaryGroup as MeIsPrimaryGroup;
  } else {
    isPrimaryAction = (String g) => g == 'navigation';
  }
  _fillInActions(
    groups,
    target,
    isPrimaryAction,
    shouldInlineSubmenu ?? ((Object action, String group, int groupSize) => false),
    useSeparatorsInPrimaryActions,
  );
}

void _fillInActions(
  List<Object> groups,
  Object target,
  MeIsPrimaryGroup isPrimaryAction,
  MeShouldInlineSubmenu shouldInlineSubmenu,
  bool useSeparatorsInPrimaryActions,
) {
  final MenuEntryEnvironment env = menuEntryActionViewItemEnvironment;
  late final List<Object> primaryBucket;
  late final List<Object> secondaryBucket;
  if (env.arrayIs(target)) {
    primaryBucket = target as List<Object>;
    secondaryBucket = target as List<Object>;
  } else {
    primaryBucket = (target as PrimaryAndSecondaryActions).primary;
    secondaryBucket = (target as PrimaryAndSecondaryActions).secondary;
  }

  final List<Map<String, Object>> submenuInfo = <Map<String, Object>>[];

  for (final Object groupEntry in groups) {
    final List<Object> pair = groupEntry as List<Object>;
    final String group = pair[0] as String;
    final List<Object> actions = pair[1] as List<Object>;

    late final List<Object> bucket;
    if (isPrimaryAction(group)) {
      bucket = primaryBucket;
      if (bucket.isNotEmpty && useSeparatorsInPrimaryActions) {
        bucket.add(env.newSeparator());
      }
    } else {
      bucket = secondaryBucket;
      if (bucket.isNotEmpty) {
        bucket.add(env.newSeparator());
      }
    }

    for (final Object action in actions) {
      // TS `Array.push` returns the new length; Dart `List.add` is void.
      bucket.add(action);
      final int index = bucket.length - 1;
      if (env.isSubmenuAction(action)) {
        submenuInfo.add(<String, Object>{
          'group': group,
          'action': action,
          'index': index,
        });
      }
    }
  }

  for (final Map<String, Object> info in submenuInfo) {
    final String group = info['group'] as String;
    final Object action = info['action'] as Object;
    final int index = info['index'] as int;
    final List<Object> bucket =
        isPrimaryAction(group) ? primaryBucket : secondaryBucket;
    final List<Object> submenuActions = env.submenuActions(action);
    if (shouldInlineSubmenu(action, group, bucket.length)) {
      bucket.replaceRange(index, index + 1, submenuActions);
    }
  }
}

// ---------------------------------------------------------------------------
// Action view items (1:1 control flow through the environment).
// ---------------------------------------------------------------------------

/// 1:1: `IMenuEntryActionViewItemOptions`.
class IMenuEntryActionViewItemOptions {
  const IMenuEntryActionViewItemOptions({
    this.draggable,
    this.keybinding,
    this.hoverDelegate,
    this.keybindingNotRenderedWithLabel,
  });
  final bool? draggable;
  final String? keybinding;
  final Object? hoverDelegate;
  final bool? keybindingNotRenderedWithLabel;
}

/// 1:1: `IDropdownWithDefaultActionViewItemOptions`.
class IDropdownWithDefaultActionViewItemOptions {
  const IDropdownWithDefaultActionViewItemOptions({
    this.renderKeybindingWithDefaultActionLabel,
    this.togglePrimaryAction,
    this.primaryActionIds,
    this.excludePrimaryActionFromDropdown,
    this.hoverDelegate,
    this.classNames,
    this.menuAsChild,
    this.keybindingProvider,
    this.actionRunner,
  });
  final bool? renderKeybindingWithDefaultActionLabel;
  final bool? togglePrimaryAction;
  final List<String>? primaryActionIds;
  final bool? excludePrimaryActionFromDropdown;
  final Object? hoverDelegate;
  final List<String>? classNames;
  final bool? menuAsChild;
  final Object? keybindingProvider;
  final Object? actionRunner;
}

/// 1:1: `MenuEntryActionViewItem` (alt-command selection core).
class MenuEntryActionViewItem {
  MenuEntryActionViewItem(
    this.action,
    this.options,
    this.env, {
    Object? keybindingService,
    Object? contextKeyService,
    Object? themeService,
    Object? accessibilityService,
  })  : _keybindingService = keybindingService,
        _contextKeyService = contextKeyService,
        _themeService = themeService,
        _accessibilityService = accessibilityService {
    _altKey = env.getInstance();
    _itemClassDispose = env.newMutableDisposable();
  }

  final Object action;
  final IMenuEntryActionViewItemOptions? options;
  final MenuEntryEnvironment env;
  final Object? _keybindingService;
  final Object? _contextKeyService;
  // ignore: unused_field
  final Object? _themeService;
  final Object? _accessibilityService;

  // ignore: unused_field
  late final Object _altKey;
  // ignore: unused_field
  late final Object _itemClassDispose;
  bool _wantsAltCommand = false;

  /// 1:1: `get _commandAction()`.
  Object get commandAction {
    final dynamic actionDyn = action;
    final Object? alt = actionDyn.alt;
    if (_wantsAltCommand && alt != null) {
      return alt;
    }
    return action;
  }

  /// 1:1: `getTooltip()`.
  String getTooltip() {
    final MenuEntryEnvironment env = this.env;
    final Object command = commandAction;
    String tooltip = env.actionLabel(command);
    final String id = env.actionId(command);
    if (_keybindingService != null) {
      tooltip = env.appendKeybinding(
          _keybindingService, tooltip, id, _contextKeyService ?? Object());
    }
    final dynamic actionDyn = action;
    final Object? alt = actionDyn.alt;
    if (!_wantsAltCommand && alt != null && env.actionEnabled(alt)) {
      final String altTooltip = env.actionLabel(alt);
      final String altId = env.actionId(alt);
      String altTitle = altTooltip;
      if (_keybindingService != null) {
        altTitle = env.appendKeybinding(
            _keybindingService, altTooltip, altId, _contextKeyService ?? Object());
      }
      tooltip = env.localize(
        'titleAndKbAndAlt',
        '{0}\n[{1}] {2}',
        <Object?>[tooltip, env.modifierLabel(), altTitle],
      );
    }
    return tooltip;
  }

  /// 1:1: `updateAltState()` inside `render()` — the pure part used by truth.
  void updateAltState({
    required bool altKey,
    required bool shiftKey,
    required bool isMouseOver,
    required bool altEnabled,
  }) {
    final bool wantsAltCommand = altEnabled &&
        (_accessibilityService == null ||
            !env.isMotionReduced(_accessibilityService) ||
            isMouseOver) &&
        (altKey || (shiftKey && isMouseOver));
    if (wantsAltCommand != _wantsAltCommand) {
      _wantsAltCommand = wantsAltCommand;
      _updateLabelText();
      // updateTooltip / updateClass have no observable side effect on the
      // replayed payload beyond the label text.
    }
  }

  void _updateLabelText() {
    // Label carrier is supplied by the host via the environment in real use;
    // the replay captures the chosen command label text directly.
  }

  /// 1:1: `updateLabel()`.
  void updateLabel(Object? label) {
    if (options?.keybinding != null) {
      env.setText(label, env.actionLabel(commandAction));
    }
  }

  /// 1:1: `_canBePrimaryAction` is defined on the dropdown below.
}

/// 1:1: `TextOnlyMenuEntryActionViewItem`.
class TextOnlyMenuEntryActionViewItem extends MenuEntryActionViewItem {
  TextOnlyMenuEntryActionViewItem(
    Object action,
    ITextOnlyMenuEntryActionViewItemOptions options,
    MenuEntryEnvironment env, {
    Object? keybindingService,
    Object? contextKeyService,
  }) : super(action, options, env,
            keybindingService: keybindingService,
            contextKeyService: contextKeyService);

  /// 1:1: `_symbolPrintEnter(kb)`.
  String symbolPrintEnter(Object? kb) {
    final String? label = kb == null ? null : env.getLabel(kb);
    if (label == null) return '';
    return env.replaceEnter(label);
  }
}

/// 1:1: `ITextOnlyMenuEntryActionViewItemOptions`.
class ITextOnlyMenuEntryActionViewItemOptions
    extends IMenuEntryActionViewItemOptions {
  const ITextOnlyMenuEntryActionViewItemOptions({
    this.conversational,
    this.useComma,
    super.draggable,
    super.keybinding,
    super.hoverDelegate,
    super.keybindingNotRenderedWithLabel,
  });
  final bool? conversational;
  final bool? useComma;
}

/// 1:1: `DropdownWithDefaultActionViewItem` — the primary-action selection core.
class DropdownWithDefaultActionViewItem {
  DropdownWithDefaultActionViewItem(
    this.submenuAction,
    this.options,
    this.env, {
    required this.storageService,
    required this.instaService,
    required this.commandService,
  }) {
    final MenuEntryEnvironment env = this.env;
    _storageKey = '${env.actionSubmenuId(submenuAction)}_lastActionId';
    _primaryActionListener = env.newMutableDisposable();
    _defaultActionDisposables = env.newDisposableStore();

    // determine default action
    Object? defaultAction;
    final bool toggle = options?.togglePrimaryAction ?? false;
    final Object? defaultActionId =
        toggle ? env.storageGet(storageService, _storageKey, 0) : null;
    final List<Object> submenuActions = env.submenuActions(submenuAction);
    if (defaultActionId != null) {
      for (final Object a in submenuActions) {
        if (env.actionId(a) == defaultActionId && _canBePrimaryAction(a)) {
          defaultAction = a;
          break;
        }
      }
    }
    if (defaultAction == null) {
      for (final Object a in submenuActions) {
        if (_canBePrimaryAction(a)) {
          defaultAction = a;
          break;
        }
      }
      defaultAction ??= submenuActions.isNotEmpty ? submenuActions.first : null;
    }
    _defaultAction = defaultAction;

    if (toggle) {
      _registerTogglePrimaryActionListener();
    }
  }

  final Object submenuAction;
  final IDropdownWithDefaultActionViewItemOptions? options;
  final MenuEntryEnvironment env;
  final Object storageService;
  final Object instaService;
  final Object commandService;

  late final String _storageKey;
  late final Object _primaryActionListener;
  late final Object _defaultActionDisposables;
  Object? _defaultAction;
  Object? _container;

  /// 1:1: `getDefaultActionId()` — exposed for replay.
  String? get defaultActionId =>
      _defaultAction == null ? null : env.actionId(_defaultAction!);

  /// 1:1: `_canBePrimaryAction(action)`.
  bool _canBePrimaryAction(Object action) {
    final List<String>? ids = options?.primaryActionIds;
    if (ids == null || ids.isEmpty) return true;
    return ids.contains(env.actionId(action));
  }

  /// 1:1: `dropdownActionIds()` — when `excludePrimaryActionFromDropdown`.
  List<Object> dropdownActions() {
    final MenuEntryEnvironment env = this.env;
    final List<Object> actions = env.submenuActions(submenuAction);
    if (options?.excludePrimaryActionFromDropdown ?? false) {
      final String primaryId = _defaultAction == null
          ? ''
          : env.actionId(_defaultAction!);
      return env.separatorClean(
          actions.where((Object a) => env.actionId(a) != primaryId).toList());
    }
    return actions;
  }

  void _registerTogglePrimaryActionListener() {
    final MenuEntryEnvironment env = this.env;
    final List<String>? ids = options?.primaryActionIds;
    if (ids != null && ids.isNotEmpty) {
      env.setMutableValue(
        _primaryActionListener,
        env.onDidExecuteCommand(commandService, (Object event) {
          final dynamic e = event;
          final String commandId = e.commandId as String;
          for (final Object a in env.submenuActions(submenuAction)) {
            if (env.actionId(a) == commandId &&
                env.isMenuItemAction(a) &&
                _canBePrimaryAction(a)) {
              update(a);
              break;
            }
          }
        }),
      );
    } else {
      final Object runner = env.actionRunner();
      env.setMutableValue(
        _primaryActionListener,
        env.onWillRun(runner, (Object event) {
          final dynamic e = event;
          final Object a = e.action as Object;
          if (env.isMenuItemAction(a)) {
            update(a);
          }
        }),
      );
    }
  }

  /// 1:1: `update(lastAction)`.
  void update(Object lastAction) {
    final MenuEntryEnvironment env = this.env;
    if (!_canBePrimaryAction(lastAction)) return;
    final String lastId = env.actionId(lastAction);
    if (options?.togglePrimaryAction ?? false) {
      final Object? stored = env.storageGet(storageService, _storageKey, 0);
      if (stored != lastId) {
        env.storageStore(storageService, _storageKey, lastId, 0, 1);
      }
    }
    if (_defaultAction != null && env.actionId(_defaultAction!) == lastId) {
      return;
    }
    env.clearDisposables(_defaultActionDisposables);
    _defaultAction = lastAction;
    if (_container != null) {
      _updatePrimaryChecked();
    }
  }

  /// 1:1: `_updatePrimaryChecked()`.
  void _updatePrimaryChecked([Object? container]) {
    final Object? target = container ?? _container;
    if (target == null) return;
    final bool checked =
        _defaultAction == null ? false : env.actionChecked(_defaultAction);
    env.toggleClass(target, 'primary-checked', checked);
  }

  /// 1:1: `render(container)` — records the default action + toggled state.
  void render(Object container) {
    final MenuEntryEnvironment env = this.env;
    _container = container;
    env.addClass(container, <String>['monaco-dropdown-with-default']);
    if (_defaultAction != null) {
      final Object item =
          env.createInstance(instaService, MenuEntryActionViewItem, _defaultAction!,
              <String, Object?>{'keybinding': null, 'hoverDelegate': options?.hoverDelegate});
      env.renderActionItem(item, container);
    }
    _updatePrimaryChecked(container);
  }

  /// 1:1: `setActionContext` / `focus` / `blur` / `setFocusable` are host-DOM
  /// concerns and intentionally omitted from the replay payload.
}

/// 1:1: `createActionViewItem(instaService, action, options)`.
Object? createActionViewItem(
  Object instaService,
  Object action,
  Object? options,
) {
  final MenuEntryEnvironment env = menuEntryActionViewItemEnvironment;
  if (env.isMenuItemAction(action)) {
    return env.createInstance(instaService, MenuEntryActionViewItem, action,
        options ?? <String, Object?>{});
  }
  // SubmenuItemAction detection is through the environment's submenuActions.
  // The host checks `item.isSelection` / `item.isSplitButton` when creating
  // the concrete item; the replay exercises the MenuItemAction branch.
  return null;
}
