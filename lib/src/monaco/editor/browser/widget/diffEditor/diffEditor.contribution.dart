// 1:1 port of
// vscode/src/vs/editor/browser/widget/diffEditor/diffEditor.contribution.ts
//
// Adaptations:
//   - Dart has no top-level statements, so the module-level registration side
//     effects are exposed through the idempotent `ensureRegistered()` gate.
//   - The `./registrations.contribution.js` side-effect import is not ported
//     yet; a file-local carrier records it during replay.
//   - Registration primitives are wrapped by file-local carriers so replay can
//     capture every action, menu item, alias and the import in source order.

import '../../../../base/common/codicons.dart' show Codicon;
import '../../../../nls.dart' show localize;
import '../../../../platform/actions/common/actions.dart'
    show Action2, MenuId, MenuRegistry, registerAction2;
import '../../../../platform/commands/common/commands.dart' show CommandsRegistry;
import '../../../../platform/contextkey/common/contextkey.dart'
    show ContextKeyEqualsExpr, ContextKeyExpr, ContextKeyExpression;
import '../../../common/editorContextKeys.dart' show EditorContextKeys;
import 'commands.dart'
    show
        AccessibleDiffViewerNext,
        AccessibleDiffViewerPrev,
        CollapseAllUnchangedRegions,
        ExitCompareMove,
        RevertHunkOrSelection,
        ShowAllUnchangedRegions,
        SwitchSide,
        ToggleCollapseUnchangedRegions,
        ToggleShowMovedCodeBlocks,
        ToggleUseInlineViewWhenSpaceIsLimited;

void Function(Action2 Function())? _registerAction2ForReplay;
void Function(MenuId, Object)? _appendMenuItemForReplay;
void Function(String, String)? _registerCommandAliasForReplay;
void Function(String)? _sideEffectImportForReplay;

void configureRegisterAction2ForReplay(
        void Function(Action2 Function())? factory) =>
    _registerAction2ForReplay = factory;

void configureAppendMenuItemForReplay(void Function(MenuId, Object)? factory) =>
    _appendMenuItemForReplay = factory;

void configureRegisterCommandAliasForReplay(
        void Function(String, String)? factory) =>
    _registerCommandAliasForReplay = factory;

void configureSideEffectImportForReplay(void Function(String)? factory) =>
    _sideEffectImportForReplay = factory;

void _registerAction(Action2 Function() ctor) {
  final void Function(Action2 Function())? recorder = _registerAction2ForReplay;
  if (recorder != null) {
    recorder(ctor);
    return;
  }
  registerAction2(ctor);
}

void _appendMenuItem(MenuId menu, Object item) {
  final void Function(MenuId, Object)? recorder = _appendMenuItemForReplay;
  if (recorder != null) {
    recorder(menu, item);
    return;
  }
  MenuRegistry.appendMenuItem(menu, item);
}

void _registerCommandAlias(String from, String to) {
  final void Function(String, String)? recorder =
      _registerCommandAliasForReplay;
  if (recorder != null) {
    recorder(from, to);
    return;
  }
  CommandsRegistry.registerCommandAlias(from, to);
}

void _sideEffectImport(String path) {
  final void Function(String)? recorder = _sideEffectImportForReplay;
  if (recorder != null) {
    recorder(path);
  }
}

String _descId(Action2 action) => (action.desc as Map)['id'] as String;

ContextKeyExpression _has(String key) => ContextKeyExpr.has(key);

void _registerAll() {
  _sideEffectImport('./registrations.contribution.js');

  _registerAction(() => ToggleCollapseUnchangedRegions());
  _registerAction(() => ToggleShowMovedCodeBlocks());
  _registerAction(() => ToggleUseInlineViewWhenSpaceIsLimited());

  _appendMenuItem(MenuId.EditorTitle, <String, Object?>{
    'command': <String, Object?>{
      'id': _descId(ToggleShowMovedCodeBlocks()),
      'title': localize('showMoves', 'Show Moved Code Blocks'),
      'icon': Codicon['move']!.id,
      'toggled': ContextKeyEqualsExpr.create(
              'config.diffEditor.experimental.showMoves', true)
          .serialize(),
      'precondition': _has('isInDiffEditor').serialize(),
    },
    'order': 10,
    'group': '1_diff',
    'when': _has('isInDiffEditor').serialize(),
  });

  _registerAction(() => RevertHunkOrSelection());

  final List<({String icon, ContextKeyExpression key})> contexts =
      <({String icon, ContextKeyExpression key})>[
    (
      icon: Codicon['arrowRight']!.id,
      key: EditorContextKeys.diffEditorInlineMode.toNegated(),
    ),
    (
      icon: Codicon['discard']!.id,
      key: EditorContextKeys.diffEditorInlineMode,
    ),
  ];
  for (final ({String icon, ContextKeyExpression key}) ctx in contexts) {
    final ContextKeyExpression when = ContextKeyExpr.and(
      <ContextKeyExpression?>[
        EditorContextKeys.diffEditorModifiedWritable,
        ctx.key,
      ],
    )!;

    _appendMenuItem(MenuId.DiffEditorHunkToolbar, <String, Object?>{
      'command': <String, Object?>{
        'id': _descId(RevertHunkOrSelection()),
        'title': localize('revertHunk', 'Revert Block'),
        'icon': ctx.icon,
      },
      'when': when.serialize(),
      'order': 5,
      'group': 'primary',
    });

    _appendMenuItem(MenuId.DiffEditorSelectionToolbar, <String, Object?>{
      'command': <String, Object?>{
        'id': _descId(RevertHunkOrSelection()),
        'title': localize('revertSelection', 'Revert Selection'),
        'icon': ctx.icon,
      },
      'when': when.serialize(),
      'order': 5,
      'group': 'primary',
    });
  }

  _registerAction(() => SwitchSide());
  _registerAction(() => ExitCompareMove());
  _registerAction(() => CollapseAllUnchangedRegions());
  _registerAction(() => ShowAllUnchangedRegions());

  _appendMenuItem(MenuId.EditorTitle, <String, Object?>{
    'command': <String, Object?>{
      'id': AccessibleDiffViewerNext.id,
      'title': localize(
          'Open Accessible Diff Viewer', 'Open Accessible Diff Viewer'),
      'precondition': _has('isInDiffEditor').serialize(),
    },
    'order': 10,
    'group': '2_diff',
    'when': ContextKeyExpr.and(<ContextKeyExpression?>[
      EditorContextKeys.accessibleDiffViewerVisible.negate(),
      _has('isInDiffEditor'),
    ])!.serialize(),
  });

  _registerCommandAlias(
      'editor.action.diffReview.next', AccessibleDiffViewerNext.id);
  _registerAction(() => AccessibleDiffViewerNext());

  _registerCommandAlias(
      'editor.action.diffReview.prev', AccessibleDiffViewerPrev.id);
  _registerAction(() => AccessibleDiffViewerPrev());
}

bool _registered = false;

void ensureRegistered() {
  if (_registered) return;
  _registered = true;
  _registerAll();
}

Map<String, Object?> _runContributionReplay() {
  final List<Object?> events = <Object?>[];
  final void Function(Action2 Function())? previousAction =
      _registerAction2ForReplay;
  final void Function(MenuId, Object)? previousMenu = _appendMenuItemForReplay;
  final void Function(String, String)? previousAlias =
      _registerCommandAliasForReplay;
  final void Function(String)? previousImport = _sideEffectImportForReplay;

  _registerAction2ForReplay = (Action2 Function() ctor) {
    final Action2 action = ctor();
    events.add(<String, Object?>{
      'class': action.runtimeType.toString(),
      'id': _descId(action),
      'kind': 'action',
    });
  };
  _appendMenuItemForReplay = (MenuId menu, Object item) {
    final Map<String, Object?> menuItem =
        (item as Map).cast<String, Object?>();
    final Map<String, Object?> command =
        (menuItem['command'] as Map).cast<String, Object?>();
    events.add(<String, Object?>{
      'kind': 'menu',
      'menu': menu.id,
      'command': <String, Object?>{
        'id': command['id'] as String,
        'title': command['title'] as String,
        if (command.containsKey('icon')) 'icon': command['icon']!,
        if (command.containsKey('toggled')) 'toggled': command['toggled']!,
        if (command.containsKey('precondition'))
          'precondition': command['precondition']!,
      },
      'order': menuItem['order'],
      'group': menuItem['group'],
      'when': menuItem['when'],
    });
  };
  _registerCommandAliasForReplay = (String from, String to) {
    events.add(<String, Object?>{'kind': 'alias', 'from': from, 'to': to});
  };
  _sideEffectImportForReplay = (String path) {
    events.add(<String, Object?>{'kind': 'sideEffect', 'path': path});
  };

  try {
    _registerAll();
  } finally {
    _registerAction2ForReplay = previousAction;
    _appendMenuItemForReplay = previousMenu;
    _registerCommandAliasForReplay = previousAlias;
    _sideEffectImportForReplay = previousImport;
  }

  return <String, Object?>{'events': events};
}

Map<String, Object?> replayScenario(
    String category, Map<String, dynamic> config) {
  switch (category) {
    case 'meta':
      return <String, Object?>{'exports': <Object>[]};
    case 'contribution':
      return _runContributionReplay();
    default:
      throw StateError('unknown category $category');
  }
}
