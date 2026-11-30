// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/code_action/browser/codeActionMenu.ts
// (85 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ActionListItem / keybinding types are opaque carriers because
// the actionWidget layer is not ported yet.
// ---------------------------------------------------------------------------

import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/themables.dart' show ThemeIcon;
import '../../../../nls.dart' show localize;
import '../common/types.dart' show CodeActionItem, CodeActionKind;

/// 1:1: `ActionListItemKind` (erased enum).
class ActionListItemKind {
  const ActionListItemKind._();
  static const String Action = 'action';
  static const String Header = 'header';
  static const String Separator = 'separator';
}

/// 1:1: `IActionListItem<CodeActionItem>` carrier.
class IActionListItem {
  IActionListItem({
    required this.kind,
    this.item,
    this.group,
    this.disabled,
    this.label,
    this.canPreview,
    this.keybinding,
  });
  final String kind;
  final CodeActionItem? item;
  final ActionGroup? group;
  final bool? disabled;
  final String? label;
  final bool? canPreview;
  final Object? keybinding;
}

/// 1:1: `interface ActionGroup`.
class ActionGroup {
  ActionGroup(this.kind, this.title, [this.icon]);
  final HierarchicalKind kind;
  final String title;
  final ThemeIcon? icon;
}

final ActionGroup _uncategorizedCodeActionGroup = ActionGroup(
  HierarchicalKind.Empty,
  localize('codeAction.widget.id.more', 'More Actions...'),
);

final List<ActionGroup> _codeActionGroups = <ActionGroup>[
  ActionGroup(
      CodeActionKind.QuickFix, localize('codeAction.widget.id.quickfix', 'Quick Fix')),
  ActionGroup(CodeActionKind.RefactorExtract,
      localize('codeAction.widget.id.extract', 'Extract'), Codicon['wrench']),
  ActionGroup(CodeActionKind.RefactorInline,
      localize('codeAction.widget.id.inline', 'Inline'), Codicon['wrench']),
  ActionGroup(CodeActionKind.RefactorRewrite,
      localize('codeAction.widget.id.convert', 'Rewrite'), Codicon['wrench']),
  ActionGroup(CodeActionKind.RefactorMove,
      localize('codeAction.widget.id.move', 'Move'), Codicon['wrench']),
  ActionGroup(CodeActionKind.SurroundWith,
      localize('codeAction.widget.id.surround', 'Surround With'),
      Codicon['surroundWith']),
  ActionGroup(CodeActionKind.Source,
      localize('codeAction.widget.id.source', 'Source Action'),
      Codicon['symbolFile']),
  _uncategorizedCodeActionGroup,
];

/// 1:1: `toMenuItems(inputCodeActions, showHeaders, keybindingResolver)`.
List<IActionListItem> toMenuItems(
  List<CodeActionItem> inputCodeActions,
  bool showHeaders,
  Object? Function(Object action) keybindingResolver,
) {
  if (!showHeaders) {
    return inputCodeActions.map((CodeActionItem action) {
      final dynamic a = action.action;
      final Object? disabled = a.disabled;
      return IActionListItem(
        kind: ActionListItemKind.Action,
        item: action,
        group: _uncategorizedCodeActionGroup,
        disabled: disabled != null && disabled != false,
        label: (disabled != null && disabled != false
                ? disabled
                : a.title) as String,
        canPreview: a.edit != null &&
            (a.edit.edits as List?) != null &&
            (a.edit.edits as List).isNotEmpty,
      );
    }).toList();
  }

  // Group code actions
  final List<({ActionGroup group, List<CodeActionItem> actions})> menuEntries =
      _codeActionGroups
          .map((ActionGroup g) => (group: g, actions: <CodeActionItem>[]))
          .toList();

  for (final CodeActionItem action in inputCodeActions) {
    final String? kindValue = (action.action as dynamic).kind as String?;
    final HierarchicalKind kind =
        kindValue != null ? HierarchicalKind(kindValue) : HierarchicalKind.None;
    for (final entry in menuEntries) {
      if (entry.group.kind.contains(kind)) {
        entry.actions.add(action);
        break;
      }
    }
  }

  final List<IActionListItem> allMenuItems = <IActionListItem>[];
  for (final entry in menuEntries) {
    if (entry.actions.isEmpty) continue;
    allMenuItems.add(IActionListItem(
        kind: ActionListItemKind.Header, group: entry.group));
    for (final CodeActionItem action in entry.actions) {
      final ActionGroup group = entry.group;
      final dynamic a = action.action;
      final Object? disabled = a.disabled;
      allMenuItems.add(IActionListItem(
        kind: ActionListItemKind.Action,
        item: action,
        group: a.isAI == true
            ? ActionGroup(group.kind, group.title,
                Codicon['sparkle'])
            : group,
        label: a.title as String,
        disabled: disabled != null && disabled != false,
        keybinding: keybindingResolver(action.action),
      ));
    }
  }
  return allMenuItems;
}
