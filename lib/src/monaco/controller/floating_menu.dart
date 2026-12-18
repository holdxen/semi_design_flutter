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
//   * There is no workbench `IMenuService`, `MenuId.EditorContent`, menu
//     groups or extension-contributed menu items in this port. A host configures
//     the toolbar with [FloatingMenuAction]s (or relies on the defaults wired
//     in `SemiCodeEditor`); `when` / `enablement` are evaluated against the
//     editor's `ContextKeyService`, matching how the menu service checks
//     menu-item context keys;
//   * action order is the configured order (upstream orders primary actions by
//     menu group/order). The first visible action is the "primary" one, like
//     upstream's `menuPrimaryActionIds[0]`;
//   * `SemiCodeEditor`'s default actions additionally require `editorTextFocus`
//     so the toolbar is only present for the focused editor (upstream's
//     overlay remains while the menu has actions, regardless of focus);
//   * keybinding labels are derived from the Dart default keymap and
//     `extraKeybindings` instead of `IKeybindingService.lookupKeybinding`;
//   * upstream derives the icon class from the menu item icon
//     (`MenuItemAction.class = icon && ThemeIcon.asClassName(item.icon)`);
//     [FloatingMenuAction.codicon] carries that codicon reference and
//     [ResolvedFloatingMenu] resolves it, but the widget half
//     (`SemiCodeEditor._buildFloatingMenu`) still renders only
//     `${label} (${keybinding})`, so icons are not painted yet;
//   * the port's default actions (`editor.action.formatDocument`,
//     `editor.action.inspectTokens`, `editor.action.quickCommand`) have no
//     upstream codicon: those editor actions register no `menuOpts.icon`
//     (and `contextMenuOpts`, which they do use, cannot carry one), and the
//     workbench `MenuId.EditorContent` items that do have icons are different
//     actions. Their `codicon` therefore stays null until upstream evidence
//     exists for an icon;
//   * `Separator` menu entries are not modelled; actions are always buttons.
//
// The widget half (positioning, click handling, styling) lives in
// `SemiCodeEditor._buildFloatingMenu`; this file owns the configuration and
// visibility rules so they can be tested without a widget. The only UI-layer
// dependency is the codicon lookup (`Codicon.byName` / `Codicon.byCodepoint`)
// used to resolve [FloatingMenuAction.codicon].

import 'package:flutter/widgets.dart' show IconData;

import '../codicon/codicon.dart';
import '../commands/context_key_service.dart';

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
    this.keybindingLabel,
    this.showKeybinding = true,
    this.tooltip,
    this.isVisible,
    this.isEnabled,
    this.onInvoke,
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

/// Visibility/availability result for a floating menu.
///
/// Mirrors the parts of `FloatingEditorToolbarWidget` that are observable:
/// `hasActions` (empty means no overlay), `isSingleButton` (exactly one
/// visible action) and `menuPrimaryActionId` (the first visible action,
/// highlighted with the primary button colours).
class ResolvedFloatingMenu {
  const ResolvedFloatingMenu({required this.actions, required this.primaryId});

  /// Visible actions, in configured order.
  final List<FloatingMenuAction> actions;

  /// Id of the first visible action (upstream `menuPrimaryActionId`), or null
  /// when [actions] is empty.
  final String? primaryId;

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
/// Upstream gets the primary actions from `getActionBarActions` and keeps the
/// first one as `menuPrimaryActionId`; [actions] is already in display order,
/// so the first available action is primary.
///
/// Action objects are passed through unchanged, including their
/// [FloatingMenuAction.codicon] reference. Unknown codicon names/code points do
/// not filter or reject the action: [ResolvedFloatingMenu.codiconFor] returns
/// `null` for it and [ResolvedFloatingMenu.unresolvedCodiconIds] reports it
/// (upstream only loses the icon class, never the action).
ResolvedFloatingMenu resolveFloatingMenu(
  Iterable<FloatingMenuAction> actions,
  ContextKeyService context,
) {
  final List<FloatingMenuAction> visible = <FloatingMenuAction>[
    for (final FloatingMenuAction action in actions)
      if (action.isAvailable(context)) action,
  ];
  return ResolvedFloatingMenu(
    actions: List<FloatingMenuAction>.unmodifiable(visible),
    primaryId: visible.isEmpty ? null : visible.first.id,
  );
}
