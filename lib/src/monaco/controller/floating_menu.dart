// Floating editor toolbar for `contrib/floatingMenu` (MON-F-19).
//
// Upstream (`src/vs/editor/contrib/floatingMenu/browser/floatingMenu.ts` at
// VS Code `bfbf12b35b9`) is a thin editor contribution over the workbench
// menu/action services:
//
//   * `FloatingEditorToolbar` creates a `FloatingEditorToolbarWidget` for
//     `MenuId.EditorContent` and, while the menu has primary actions, adds it
//     as an overlay widget at `BOTTOM_RIGHT_CORNER`;
//   * `FloatingEditorToolbarWidget` subscribes to the menu, filters
//     `getActionBarActions(menuGroups, () => true).primary` (separators
//     dropped) and renders a `MenuWorkbenchToolBar` with
//     `HiddenItemStrategy.Ignore`. `hasActions` drives visibility;
//     `isSingleButton` (exactly one action) switches the styling (transparent
//     background, no border/padding, 28px instead of 26px, per-action shadow);
//     the first primary action is highlighted with the button colours;
//   * labels are `${label} (${keybindingLabel})` when the keybinding service
//     knows a binding, otherwise just `label`; actions execute with the
//     toolbar's `shouldForwardArgs` / command arguments.
//
// Differences from upstream (deliberate, and reported by WP4-H):
//   * There is no workbench `IMenuService`, `MenuId.EditorContent` or
//     extension-contributed menu items in this port. A host configures the
//     toolbar with [FloatingMenuAction]s (or relies on the defaults wired in
//     `SemiCodeEditor`); that configured list is the port's menu contribution
//     model. `when` / `enablement` are evaluated against the editor's
//     `ContextKeyService`, matching how the menu service checks menu-item
//     context keys;
//   * menu groups and ordering follow upstream: [FloatingMenuAction.group] and
//     [FloatingMenuAction.order] mirror `IMenuItem.group` / `IMenuItem.order`
//     (`platform/actions/common/actions.ts:18-29`) and [resolveFloatingMenu]
//     sorts like `MenuInfo.compareMenuItems`
//     (`platform/actions/common/menuService.ts:349-391`: falsy group last,
//     `'navigation'` first, lexical group order via `localeCompare`, then
//     ascending `order || 0`). Equal orders keep the configured order instead
//     of upstream's title `localeCompare` tie-break
//     (`menuService.ts:386-397`) so hosts that set neither `group` nor `order`
//     keep their configured order;
//   * [ResolvedFloatingMenu.entries] carries the `Separator` that
//     `fillInActions` inserts between primary groups when
//     `useSeparatorsInPrimaryActions` is true
//     (`platform/actions/browser/menuEntryActionViewItem.ts:129-151`;
//     `floatingMenu.ts:139-142`), after `Separator.clean`
//     (`platform/actions/browser/toolbar.ts:218`,
//     `base/common/actions.ts:241-254`): never leading, trailing or
//     consecutive. [ResolvedFloatingMenu.actions] excludes separators, and
//     `hasActions` / `isSingleButton` / the primary highlight ignore them
//     (`floatingMenu.ts:79-95`);
//   * labels and tooltips follow `FloatingEditorToolbarWidget`'s
//     `updateLabel` (`floatingMenu.ts:122-131`) and
//     `MenuEntryActionViewItem.getTooltip`
//     (`platform/actions/browser/menuEntryActionViewItem.ts:285-295`):
//     `label (keybinding)` and `(tooltip || label) (keybinding)` via
//     `IKeybindingService.appendKeybinding`
//     (`platform/keybinding/common/abstractKeybindingService.ts:428-440`).
//     `keybindingNotRenderedWithLabel: true` (`floatingMenu.ts:132`,
//     `base/browser/ui/actionbar/actionViewItems.ts:325-330`) is modelled by
//     rendering one combined text. Keybinding labels are derived from the Dart
//     default keymap and `extraKeybindings` instead of
//     `IKeybindingService.lookupKeybinding`; [FloatingMenuConfig.showKeybindings]
//     and [FloatingMenuAction.showKeybinding] are port-only opt-outs that gate
//     both the label and the tooltip append;
//   * `SemiCodeEditor`'s default actions additionally require `editorTextFocus`
//     so the toolbar is only present for the focused editor (upstream's
//     overlay remains while the menu has actions, regardless of focus);
//   * upstream derives the icon class from the menu item icon
//     (`MenuItemAction.class = icon && ThemeIcon.asClassName(item.icon)`);
//     [FloatingMenuAction.codicon] carries that codicon reference and
//     [ResolvedFloatingMenu] resolves it. An action with an icon is icon-only
//     upstream (`options.label = !action.class && !action.item.icon`,
//     `menuEntryActionViewItem.ts:194`); the port paints the codicon next to
//     its text label and always keeps the label;
//   * the port's default actions (`editor.action.formatDocument`,
//     `editor.action.inspectTokens`, `editor.action.quickCommand`) have no
//     upstream codicon: those editor actions register no `menuOpts.icon`
//     (and `contextMenuOpts`, which they do use, cannot carry one), and the
//     workbench `MenuId.EditorContent` items that do have icons are different
//     actions. Their `codicon` therefore stays null until upstream evidence
//     exists for an icon;
//   * submenu entries (`ISubmenuItem` items contributed to
//     `MenuId.EditorContent`) are modelled by [FloatingMenuAction.submenu]:
//     upstream turns such an item into one `SubmenuItemAction` button
//     (`platform/actions/common/menuService.ts:220-225`) whose child actions
//     are the referenced menu's groups flattened with `Separator.join`
//     (`menuService.ts:222`), rendered as a nested dropdown/side popup by
//     `SubmenuEntryActionViewItem` (`platform/actions/browser/
//     menuEntryActionViewItem.ts:392-409`, opened on press via `DropdownMenu`
//     `MOUSE_DOWN`/`Tap`, `base/browser/ui/dropdown/dropdown.ts:63-80`).
//     A submenu with no visible child is dropped entirely
//     (`menuService.ts:223`), and the button itself is always enabled
//     (`SubmenuAction.enabled = true`, `base/common/actions.ts:279`;
//     `ISubmenuItem` has no `enablement`, `platform/actions/common/
//     actions.ts:31-46`). The port's widget half opens the popup as a side
//     popup placed by the wave-174 `calculateSubmenuMenuLayout` helper;
//   * group titles are deliberately **not** modelled: `IMenuGroup.title`
//     documents "Toolbars do not show it"
//     (`platform/actions/common/actions.ts:87-94`), the toolbar path only
//     inserts `Separator`s between groups
//     (`platform/actions/browser/menuEntryActionViewItem.ts:129-141`), and
//     `getMenuActionGroupTitle` is read only by context-menu renderers
//     (`platform/contextview/browser/contextMenuHandler.ts:99`,
//     `workbench/services/contextmenu/electron-browser/contextmenuService.ts:
//     235`). The port therefore keeps separators as the only group affordance;
//   * overflow (a "more items" affordance) is deliberately **not** modelled:
//     the floating toolbar passes `hiddenItemStrategy: Ignore` and no
//     `overflowBehavior` / `responsiveBehavior`
//     (`contrib/floatingMenu/browser/floatingMenu.ts:134,139-142`), so
//     `ToolBar`'s `...` toggle (secondary actions,
//     `base/browser/ui/toolbar/toolbar.ts:324-329`) and its width-based
//     responsive overflow (`toolbar.ts:200-211,342-351`) never engage for
//     `MenuId.EditorContent`: every available primary action renders;
//   * styling is approximated: the widget draws its own `Container`s instead
//     of a `MenuWorkbenchToolBar`, with 22px multi-action buttons and a
//     1x16px separator (`base/browser/ui/actionbar/actionbar.css:89-97`)
//     instead of upstream's explicit 26px overlay height.
//
// The widget half (positioning, click handling, styling) lives in
// `SemiCodeEditor._buildFloatingMenu`; this file owns the configuration,
// group/order resolution, separator insertion and label/tooltip composition so
// they can be tested without a widget. The only UI-layer dependency is the
// codicon lookup (`Codicon.byName` / `Codicon.byCodepoint`) used to resolve
// [FloatingMenuAction.codicon].

import 'package:flutter/widgets.dart' show IconData;

import '../codicon/codicon.dart';
import '../commands/context_key_service.dart';
import '../commands/quick_access.dart' show localeCompare;

/// One button in the floating editor toolbar.
///
/// [id] is both the button's identity and the command executed through
/// `MonacoEditorController.executeCommand` when the button is tapped. Supply
/// [onInvoke] for a toolbar action that is handled by the editor UI rather
/// than the controller (for example `editor.action.quickCommand`).
class FloatingMenuAction {
  const FloatingMenuAction({
    required this.id,
    required this.label,
    this.codicon,
    this.argument,
    this.when,
    this.enablement,
    this.group,
    this.order,
    this.keybindingLabel,
    this.showKeybinding = true,
    this.tooltip,
    this.isVisible,
    this.isEnabled,
    this.onInvoke,
    this.submenu,
  });

  /// Command id (also the keybinding lookup id, as upstream actions use the
  /// command id as their action id) and stable widget key suffix.
  final String id;

  /// Button label. Upstream's `MenuItemAction` may be icon-only; this port
  /// always has a text label.
  final String label;

  /// Upstream icon reference.
  ///
  /// Upstream `MenuItemAction` turns the menu item icon into its CSS class
  /// (`this.class = icon && ThemeIcon.asClassName(icon)`), i.e. a codicon name
  /// carried by `ThemeIcon.id`. This port accepts either form so hosts can
  /// reuse the upstream `Codicon` values directly:
  ///
  ///   * a codicon **name** (`String`), for example `'chat-sparkle'`, resolved
  ///     with `Codicon.byName`;
  ///   * a raw **code point** (`int`), for example `0xEA60`, resolved with
  ///     `Codicon.byCodepoint`.
  ///
  /// Null means "no icon": the widget shows the text label only (the current
  /// behaviour, because the widget half does not paint icons yet). An unknown
  /// name/code point is not an error: it resolves to `null`, the action keeps
  /// its label, and [ResolvedFloatingMenu.unresolvedCodiconIds] reports it.
  final Object? codicon;

  /// The codicon name when [codicon] is a non-blank `String`.
  String? get codiconName {
    final Object? reference = codicon;
    if (reference is! String) return null;
    final String trimmed = reference.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The code point when [codicon] is an `int`.
  int? get codiconCodePoint {
    final Object? reference = codicon;
    return reference is int ? reference : null;
  }

  /// The renderable codicon, or `null` when [codicon] is unset, unknown or has
  /// no glyph in the bundled font.
  ///
  /// 1:1: `MenuItemAction.class` / `ThemeIcon.asClassName(icon)` reduced to the
  /// renderable icon: a name goes through `Codicon.byName`, a code point
  /// through `Codicon.byCodepoint`.
  IconData? get codiconIcon {
    final String? name = codiconName;
    if (name != null) return Codicon.byName(name);
    final int? codePoint = codiconCodePoint;
    if (codePoint != null) return Codicon.byCodepoint(codePoint);
    return null;
  }

  /// Whether [codicon] is set but cannot be rendered (unknown name, unknown
  /// code point, or a value that is neither a `String` nor an `int`).
  ///
  /// Matches the port's graceful-degradation policy for codicons (see
  /// `lib/src/monaco/diff/editor/diff_breadcrumb_icons.dart`): a wrong glyph
  /// is worse than no glyph, and a misconfigured action must not break the
  /// toolbar, so the action stays visible with its label.
  bool get hasUnresolvedCodicon => codicon != null && codiconIcon == null;

  /// Optional command argument forwarded to `executeCommand`.
  final Object? argument;

  /// Monaco-style `when` expression for visibility (upstream menu item
  /// `when`). Null means always visible.
  final String? when;

  /// Monaco-style `when` expression for enablement (upstream menu item
  /// `enablement`). Null means enabled.
  final String? enablement;

  /// Menu group (`IMenuItem.group`, `platform/actions/common/actions.ts:26`).
  ///
  /// Upstream sorts groups like `MenuInfo.compareMenuItems`
  /// (`platform/actions/common/menuService.ts:349-375`): falsy groups come
  /// last, `'navigation'` comes first, other groups sort lexically with
  /// `localeCompare`. Null/empty keeps the action in the falsy group.
  final String? group;

  /// Menu item order within its group (`IMenuItem.order`,
  /// `platform/actions/common/actions.ts:27`).
  ///
  /// Upstream sorts ascending with `order || 0`
  /// (`platform/actions/common/menuService.ts:377-384`); null behaves as 0.
  /// Unlike upstream, equal orders keep the configured order rather than
  /// sorting by command title (`menuService.ts:386-397`), so configured lists
  /// without `group`/`order` keep their configured order.
  final num? order;

  /// Explicit keybinding label; when null the widget derives one from the
  /// default keymap and `extraKeybindings`.
  final String? keybindingLabel;

  /// Whether the derived keybinding is appended to the label as
  /// `label (keybinding)`. Upstream does this when the action has a label and
  /// the keybinding service returns a binding.
  final bool showKeybinding;

  /// Tooltip text; defaults to [label].
  final String? tooltip;

  /// Optional host predicate ANDed with [when]. Lets the editor omit actions
  /// whose command is not registered (for example `editor.action.formatDocument`
  /// without a formatting provider).
  final bool Function()? isVisible;

  /// Optional host predicate ANDed with [enablement].
  final bool Function()? isEnabled;

  /// Optional UI callback used instead of `controller.executeCommand`.
  final void Function()? onInvoke;

  /// Child actions of a submenu entry (upstream `ISubmenuItem.submenu`,
  /// `platform/actions/common/actions.ts:31-46`: the referenced menu's id,
  /// whose items this list stands in for).
  ///
  /// Non-null marks the entry as a `SubmenuItemAction`: upstream renders it as
  /// ONE toolbar button (`menuService.ts:220-225`) that opens the children as
  /// a nested popup (`menuEntryActionViewItem.ts:392-409`). The button sorts
  /// by its own [group]/[order] in the parent menu; the children are resolved
  /// as their own menu by [resolveFloatingMenuSubmenu] (their groups get
  /// separators, `Separator.join`, `menuService.ts:222`).
  final List<FloatingMenuAction>? submenu;

  /// Whether this entry is a submenu button (upstream `SubmenuItemAction`).
  bool get isSubmenu => submenu != null;

  /// Whether the action should be shown for [context].
  ///
  /// A malformed `when` expression hides the action instead of throwing, the
  /// same policy as `MonacoCommandMetadata.isAvailable` and
  /// `KeybindingResolver`.
  bool isAvailable(ContextKeyService context) {
    if (!_evaluate(when, context, fallback: true)) return false;
    final bool Function()? predicate = isVisible;
    if (predicate != null && !predicate()) return false;
    return true;
  }

  /// Whether the action can be invoked for [context].
  bool isActionEnabled(ContextKeyService context) {
    // A submenu button is always enabled: upstream `SubmenuAction.enabled` is
    // hard-coded `true` (`base/common/actions.ts:279`) and `ISubmenuItem`
    // carries no `enablement` field at all (`actions.ts:31-46`). A host
    // `enablement` on a submenu entry is therefore ignored, like upstream
    // ignores fields it does not have.
    if (isSubmenu) return true;
    if (!_evaluate(enablement, context, fallback: true)) return false;
    final bool Function()? predicate = isEnabled;
    if (predicate != null && !predicate()) return false;
    return true;
  }

  static bool _evaluate(
    String? expression,
    ContextKeyService context, {
    required bool fallback,
  }) {
    if (expression == null || expression.trim().isEmpty) return fallback;
    try {
      return context.evaluate(expression);
    } on FormatException {
      return false;
    }
  }

  @override
  String toString() =>
      'FloatingMenuAction($id, "$label"${codicon == null ? '' : ', $codicon'})';
}

/// One entry of the resolved floating toolbar: either an action button or a
/// separator between two primary menu groups.
///
/// Upstream `getActionBarActions(groups, () => true,
/// useSeparatorsInPrimaryActions: true)` returns a mixed `IAction[]` containing
/// `Separator` instances (`platform/actions/browser/menuEntryActionViewItem.ts:
/// 129-151`). This type models those entries explicitly so separators can
/// never be mistaken for actions.
class FloatingMenuEntry {
  const FloatingMenuEntry._(this.action, this.isSeparator);

  /// An action button entry.
  const FloatingMenuEntry.action(FloatingMenuAction action)
    : this._(action, false);

  /// A separator between two distinct primary menu groups.
  const FloatingMenuEntry.separator() : this._(null, true);

  /// The action for an action entry, or null for a separator.
  final FloatingMenuAction? action;

  /// Whether this entry is a separator (`vs.actions.separator`).
  final bool isSeparator;

  @override
  String toString() => isSeparator
      ? 'FloatingMenuEntry.separator()'
      : 'FloatingMenuEntry.action($action)';
}

/// Visibility/availability result for a floating menu.
///
/// Mirrors the parts of `FloatingEditorToolbarWidget` that are observable:
/// `hasActions` (empty means no overlay), `isSingleButton` (exactly one
/// visible action) and `menuPrimaryActionId` (the first visible action,
/// highlighted with the primary button colours).
class ResolvedFloatingMenu {
  const ResolvedFloatingMenu({required this.actions, required this.primaryId})
    : _entries = null;

  /// Constructs a menu with explicit [entries] (actions and separators).
  ResolvedFloatingMenu.withEntries({
    required this.actions,
    required this.primaryId,
    required List<FloatingMenuEntry> entries,
  }) : _entries = List<FloatingMenuEntry>.unmodifiable(entries);

  /// Visible actions, ordered like upstream's menu groups and orders.
  ///
  /// Separators are not actions: `hasActions`, `isSingleButton`, `primaryId`
  /// and [isPrimary] ignore them (`floatingMenu.ts:79-95` filters
  /// `Separator.ID` out of the list it measures).
  final List<FloatingMenuAction> actions;

  /// Id of the first visible action (upstream `menuPrimaryActionId`), or null
  /// when [actions] is empty.
  final String? primaryId;

  final List<FloatingMenuEntry>? _entries;

  /// Display entries: visible actions in upstream group/order, with a
  /// separator between distinct primary groups when
  /// [FloatingMenuConfig.useSeparatorsInPrimaryActions] is enabled.
  ///
  /// Never starts or ends with a separator and never contains two consecutive
  /// separators (`Separator.clean`, `base/common/actions.ts:241-254`,
  /// `platform/actions/browser/toolbar.ts:218`). When a [ResolvedFloatingMenu]
  /// is constructed without entries, this derives one action entry per
  /// visible action.
  List<FloatingMenuEntry> get entries {
    final List<FloatingMenuEntry>? explicit = _entries;
    if (explicit != null) return explicit;
    return List<FloatingMenuEntry>.unmodifiable(<FloatingMenuEntry>[
      for (final FloatingMenuAction action in actions)
        FloatingMenuEntry.action(action),
    ]);
  }

  /// The renderable codicon for [action] (upstream `MenuItemAction.class`), or
  /// `null` when the action has no icon or its icon does not resolve.
  IconData? codiconFor(FloatingMenuAction action) => action.codiconIcon;

  /// Ids of the visible actions whose [FloatingMenuAction.codicon] cannot be
  /// rendered.
  ///
  /// `resolveFloatingMenu` keeps those actions (upstream renders the label when
  /// the icon class is unregistered); this list is the validation surface a
  /// host can log or test. Empty when every requested icon resolved.
  List<String> get unresolvedCodiconIds => <String>[
    for (final FloatingMenuAction action in actions)
      if (action.hasUnresolvedCodicon) action.id,
  ];

  /// True when exactly one action is visible (upstream `single-button`).
  bool get isSingleButton => actions.length == 1;

  /// True when at least one action is visible (`hasActions`).
  bool get hasActions => actions.isNotEmpty;

  /// Whether [action] is the primary action.
  bool isPrimary(FloatingMenuAction action) => action.id == primaryId;
}

/// Configuration for the editor's floating toolbar.
///
/// `actions` == null selects the defaults wired by `SemiCodeEditor`; pass an
/// explicit list (including an empty list) to replace them, or use
/// [FloatingMenuConfig.disabled] to hide the toolbar entirely.
class FloatingMenuConfig {
  const FloatingMenuConfig({
    this.actions,
    this.visible = true,
    this.visibleWhen,
    this.showKeybindings = true,
    this.useSeparatorsInPrimaryActions = true,
  });

  /// Actions to show; null means "use the editor's default action list".
  final List<FloatingMenuAction>? actions;

  /// Hard on/off switch; false hides the toolbar regardless of actions.
  final bool visible;

  /// Optional Monaco-style `when` expression for the whole toolbar (upstream
  /// shows the toolbar only while the `EditorContent` menu has actions).
  final String? visibleWhen;

  /// Whether keybinding labels are appended to action labels by default;
  /// per-action [FloatingMenuAction.showKeybinding] can still opt out.
  final bool showKeybindings;

  /// Whether separators are rendered between distinct primary menu groups.
  ///
  /// 1:1: `toolbarOptions.useSeparatorsInPrimaryActions: true`
  /// (`floatingMenu.ts:139-142`). Actions without [FloatingMenuAction.group]
  /// all share the falsy group, so configs that never set `group` render no
  /// separator (one group). Set to false to render a flat list like
  /// `getActionBarActions(...).primary.filter(a => a.id !== Separator.ID)`.
  final bool useSeparatorsInPrimaryActions;

  /// A config with no actions: the toolbar never renders.
  static const FloatingMenuConfig disabled = FloatingMenuConfig(
    actions: <FloatingMenuAction>[],
  );

  /// Whether the toolbar itself is visible for [context].
  bool isVisible(ContextKeyService context) {
    if (!visible) return false;
    final String? expression = visibleWhen;
    if (expression == null || expression.trim().isEmpty) return true;
    try {
      return context.evaluate(expression);
    } on FormatException {
      return false;
    }
  }
}

/// Filters and orders [actions] for the current [context].
///
/// Mirrors the upstream primary path:
///   1. `IMenu.getActions()` filters menu items by `when`
///      (`platform/actions/common/menuService.ts:338-343`) and sorts the
///      surviving items with `MenuInfo.compareMenuItems`
///      (`menuService.ts:349-391`);
///   2. `groupMenuItems` groups adjacent items by `group || ''`
///      (`menuService.ts:175-180`) and `createActionGroups` drops groups that
///      have no actions (`menuService.ts:228-230`);
///   3. `fillInActions` pushes a `Separator` before every group after the
///      first when `useSeparatorsInPrimaryActions` is true
///      (`platform/actions/browser/menuEntryActionViewItem.ts:129-151`; the
///      floating toolbar passes `primaryGroup: () => true` so every group is
///      primary, `floatingMenu.ts:139-142`), then `Separator.clean` removes
///      leading/trailing/duplicate separators
///      (`base/common/actions.ts:241-254`,
///      `platform/actions/browser/toolbar.ts:218`).
///
/// Sorting within one group: ascending `order || 0`, ties keep the configured
/// order (upstream breaks ties by title `localeCompare`,
/// `menuService.ts:386-397`; the port's configured order is the stable
/// deterministic analogue for actions without explicit orders).
///
/// Action objects are passed through unchanged, including their
/// [FloatingMenuAction.codicon] reference. Unknown codicon names/code points do
/// not filter or reject the action: [ResolvedFloatingMenu.codiconFor] returns
/// `null` for it and [ResolvedFloatingMenu.unresolvedCodiconIds] reports it
/// (upstream only loses the icon class, never the action).
ResolvedFloatingMenu resolveFloatingMenu(
  Iterable<FloatingMenuAction> actions,
  ContextKeyService context, {
  bool useSeparatorsInPrimaryActions = true,
}) {
  final List<({FloatingMenuAction action, int index})> visible =
      <({FloatingMenuAction action, int index})>[
        for (final (int index, FloatingMenuAction action) in actions.indexed)
          if (action.isAvailable(context) &&
              _floatingMenuEntryRenders(action, context))
            (action: action, index: index),
      ];
  // `compareMenuItems`: group order first, then `order || 0`; the original
  // index is the stable tie-break (no title collation, see doc comment).
  visible.sort((
    ({FloatingMenuAction action, int index}) a,
    ({FloatingMenuAction action, int index}) b,
  ) {
    final int byGroup = _compareFloatingMenuGroups(
      a.action.group ?? '',
      b.action.group ?? '',
    );
    if (byGroup != 0) return byGroup;
    final num aOrder = a.action.order ?? 0;
    final num bOrder = b.action.order ?? 0;
    final int byOrder = aOrder.compareTo(bOrder);
    if (byOrder != 0) return byOrder;
    return a.index.compareTo(b.index);
  });

  final List<FloatingMenuAction> ordered = <FloatingMenuAction>[
    for (final ({FloatingMenuAction action, int index}) entry in visible)
      entry.action,
  ];

  // Adjacent grouping after sorting (`groupMenuItems`), separators before each
  // group after the first (`fillInActions`). Empty groups cannot occur because
  // only visible actions are grouped; `when`-hidden actions never leave an
  // empty slot or separator behind.
  final List<FloatingMenuEntry> entries = <FloatingMenuEntry>[];
  String? previousGroup;
  bool hasGroup = false;
  for (final FloatingMenuAction action in ordered) {
    final String group = action.group ?? '';
    if (hasGroup && group != previousGroup) {
      if (useSeparatorsInPrimaryActions) {
        entries.add(const FloatingMenuEntry.separator());
      }
    }
    entries.add(FloatingMenuEntry.action(action));
    previousGroup = group;
    hasGroup = true;
  }

  return ResolvedFloatingMenu.withEntries(
    actions: List<FloatingMenuAction>.unmodifiable(ordered),
    primaryId: ordered.isEmpty ? null : ordered.first.id,
    entries: List<FloatingMenuEntry>.unmodifiable(entries),
  );
}

/// Whether [action] survives the `when`/availability filters all the way to
/// the rendered menu.
///
/// A plain action renders when it is available. A submenu renders only when
/// at least one of its children does, recursively: upstream builds a
/// `SubmenuItemAction` only when the referenced menu yields actions after
/// `when` filtering (`platform/actions/common/menuService.ts:190` filters the
/// child items, `:221-225` flattens the child groups and pushes the submenu
/// only when the result is non-empty; nested submenus recurse through the same
/// `createActionGroups`, `:221`).
bool _floatingMenuEntryRenders(
  FloatingMenuAction action,
  ContextKeyService context,
) {
  if (!action.isAvailable(context)) return false;
  final List<FloatingMenuAction>? children = action.submenu;
  if (children == null) return true;
  for (final FloatingMenuAction child in children) {
    if (_floatingMenuEntryRenders(child, context)) return true;
  }
  return false;
}

/// Resolves a submenu entry's children for the nested popup.
///
/// 1:1 with upstream's construction of `SubmenuItemAction.actions`
/// (`menuService.ts:220-225`): the referenced menu's items are filtered by
/// `when` and sorted/grouped like any menu (`menuService.ts:189-192`), then
/// their groups are flattened with `Separator.join` (`menuService.ts:222`) —
/// i.e. separators **always** sit between the child groups, independently of
/// the toolbar's `useSeparatorsInPrimaryActions` flag (that flag only affects
/// the top-level `fillInActions`, `menuEntryActionViewItem.ts:134`).
///
/// [action] must be a submenu entry ([FloatingMenuAction.isSubmenu]);
/// otherwise [ArgumentError] is thrown. The result can be empty only if the
/// caller resolves children of an entry that was itself filtered out
/// (context changed between renders).
ResolvedFloatingMenu resolveFloatingMenuSubmenu(
  FloatingMenuAction action,
  ContextKeyService context,
) {
  final List<FloatingMenuAction>? children = action.submenu;
  if (children == null) {
    throw ArgumentError.value(
      action,
      'action',
      'resolveFloatingMenuSubmenu requires a submenu entry (submenu != null)',
    );
  }
  return resolveFloatingMenu(
    children,
    context,
    useSeparatorsInPrimaryActions: true,
  );
}

/// `MenuInfo.compareMenuItems` group comparison
/// (`platform/actions/common/menuService.ts:349-375`):
/// falsy group last, `'navigation'` first, otherwise `localeCompare`.
int _compareFloatingMenuGroups(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return 1;
  if (b.isEmpty) return -1;
  if (a == 'navigation') return -1;
  if (b == 'navigation') return 1;
  return localeCompare(a, b);
}

/// Label rendered for [action] by `FloatingEditorToolbarWidget.updateLabel`
/// (`contrib/floatingMenu/browser/floatingMenu.ts:122-131`):
/// `label (keybinding)` when the keybinding label is non-empty, otherwise the
/// bare label. The keybinding is never rendered as a separate span
/// (`keybindingNotRenderedWithLabel: true`, `floatingMenu.ts:132`,
/// `base/browser/ui/actionbar/actionViewItems.ts:325-330`).
String floatingMenuActionLabel(
  FloatingMenuAction action, {
  String? keybindingLabel,
}) {
  if (keybindingLabel == null || keybindingLabel.isEmpty) return action.label;
  return '${action.label} ($keybindingLabel)';
}

/// Tooltip rendered for [action] by `MenuEntryActionViewItem.getTooltip` +
/// `IKeybindingService.appendKeybinding`
/// (`platform/actions/browser/menuEntryActionViewItem.ts:285-295`,
/// `platform/keybinding/common/abstractKeybindingService.ts:428-440`):
/// `appendKeybinding(tooltip || label, commandId)` — `tooltip (keybinding)` or
/// `label (keybinding)` when the keybinding label is non-empty, otherwise
/// `tooltip || label`.
String floatingMenuActionTooltip(
  FloatingMenuAction action, {
  String? keybindingLabel,
}) {
  final String? tooltip = action.tooltip;
  // `this._commandAction.tooltip || this._commandAction.label` — an empty
  // tooltip string is falsy in JS and falls back to the label.
  final String base = tooltip != null && tooltip.isNotEmpty
      ? tooltip
      : action.label;
  if (keybindingLabel == null || keybindingLabel.isEmpty) return base;
  return '$base ($keybindingLabel)';
}
