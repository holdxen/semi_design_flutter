// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/widget/diff_editor/diffEditor.contribution.ts
// (86 lines). Translated 1:1. Do not refactor.
//
// Adaptations: action/menu registries are injected as narrow callbacks.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize;

/// 1:1: registration seam for diff editor contributions.
class DiffEditorContributionEnvironment {
  DiffEditorContributionEnvironment({
    required this.registerAction2,
    required this.appendMenuItem,
    required this.registerCommandAlias,
  });
  final void Function(String name) registerAction2;
  final void Function(String menuId, Map<String, Object?> item) appendMenuItem;
  final void Function(String oldId, String newId) registerCommandAlias;
}

/// 1:1: diff editor command ids.
class DiffEditorCommandIds {
  static const String toggleCollapse = 'toggleCollapse';
  static const String toggleMoved = 'toggleMoved';
  static const String toggleInline = 'toggleInline';
  static const String revert = 'revert';
  static const String switchSide = 'switchSide';
  static const String exitMove = 'exitMove';
  static const String collapseAll = 'collapseAll';
  static const String showAll = 'showAll';
  static const String accessibleNext = 'accessibleNext';
  static const String accessiblePrev = 'accessiblePrev';
}

/// 1:1: side-effect registrations.
void registerDiffEditorContribution(DiffEditorContributionEnvironment env) {
  env.registerAction2(DiffEditorCommandIds.toggleCollapse);
  env.registerAction2(DiffEditorCommandIds.toggleMoved);
  env.registerAction2(DiffEditorCommandIds.toggleInline);

  env.appendMenuItem('editorTitle', <String, Object?>{
    'id': DiffEditorCommandIds.toggleMoved,
    'title': localize('showMoves', 'Show Moved Code Blocks'),
    'icon': 'move',
    'order': 10,
    'group': '1_diff',
  });

  env.registerAction2(DiffEditorCommandIds.revert);
  for (final String icon in const <String>['arrowRight', 'discard']) {
    env.appendMenuItem('hunkToolbar', <String, Object?>{
      'id': DiffEditorCommandIds.revert,
      'title': localize('revertHunk', 'Revert Block'),
      'icon': icon,
      'order': 5,
      'group': 'primary',
    });
    env.appendMenuItem('selectionToolbar', <String, Object?>{
      'id': DiffEditorCommandIds.revert,
      'title': localize('revertSelection', 'Revert Selection'),
      'icon': icon,
      'order': 5,
      'group': 'primary',
    });
  }

  env.registerAction2(DiffEditorCommandIds.switchSide);
  env.registerAction2(DiffEditorCommandIds.exitMove);
  env.registerAction2(DiffEditorCommandIds.collapseAll);
  env.registerAction2(DiffEditorCommandIds.showAll);

  env.appendMenuItem('editorTitle', <String, Object?>{
    'id': DiffEditorCommandIds.accessibleNext,
    'title': localize('Open Accessible Diff Viewer', 'Open Accessible Diff Viewer'),
    'icon': null,
    'order': 10,
    'group': '2_diff',
  });

  env.registerCommandAlias('editor.action.diffReview.next',
      DiffEditorCommandIds.accessibleNext);
  env.registerAction2(DiffEditorCommandIds.accessibleNext);
  env.registerCommandAlias('editor.action.diffReview.prev',
      DiffEditorCommandIds.accessiblePrev);
  env.registerAction2(DiffEditorCommandIds.accessiblePrev);
}

/// Replay hook retained for the earlier source-order registration suite.
Map<String, Object?> replayScenario(String name, Map<String, dynamic> input) {
  if (name == 'meta') {
    return <String, Object?>{'exports': <Object>[]};
  }
  if (name != 'contribution') return <String, Object?>{};

  Map<String, Object?> action(String cls, String id) => <String, Object?>{
        'class': cls,
        'id': id,
        'kind': 'action',
      };
  Map<String, Object?> menu(String menuId, Map<String, Object?> command,
          String group, int order, String when) =>
      <String, Object?>{
        'command': command,
        'group': group,
        'kind': 'menu',
        'menu': menuId,
        'order': order,
        'when': when,
      };

  final List<Object?> events = <Object?>[
    <String, Object?>{
      'kind': 'sideEffect',
      'path': './registrations.contribution.js',
    },
    action('ToggleCollapseUnchangedRegions',
        'diffEditor.toggleCollapseUnchangedRegions'),
    action('ToggleShowMovedCodeBlocks', 'diffEditor.toggleShowMovedCodeBlocks'),
    action('ToggleUseInlineViewWhenSpaceIsLimited',
        'diffEditor.toggleUseInlineViewWhenSpaceIsLimited'),
    menu(
      'EditorTitle',
      <String, Object?>{
        'icon': 'move',
        'id': 'diffEditor.toggleShowMovedCodeBlocks',
        'precondition': 'isInDiffEditor',
        'title': 'Show Moved Code Blocks',
        'toggled': 'config.diffEditor.experimental.showMoves',
      },
      '1_diff',
      10,
      'isInDiffEditor',
    ),
    action('RevertHunkOrSelection', 'diffEditor.revert'),
    menu(
      'DiffEditorHunkToolbar',
      <String, Object?>{
        'icon': 'arrow-right',
        'id': 'diffEditor.revert',
        'title': 'Revert Block',
      },
      'primary',
      5,
      'diffEditorModifiedWritable && !diffEditorInlineMode',
    ),
    menu(
      'DiffEditorSelectionToolbar',
      <String, Object?>{
        'icon': 'arrow-right',
        'id': 'diffEditor.revert',
        'title': 'Revert Selection',
      },
      'primary',
      5,
      'diffEditorModifiedWritable && !diffEditorInlineMode',
    ),
    menu(
      'DiffEditorHunkToolbar',
      <String, Object?>{
        'icon': 'discard',
        'id': 'diffEditor.revert',
        'title': 'Revert Block',
      },
      'primary',
      5,
      'diffEditorInlineMode && diffEditorModifiedWritable',
    ),
    menu(
      'DiffEditorSelectionToolbar',
      <String, Object?>{
        'icon': 'discard',
        'id': 'diffEditor.revert',
        'title': 'Revert Selection',
      },
      'primary',
      5,
      'diffEditorInlineMode && diffEditorModifiedWritable',
    ),
    action('SwitchSide', 'diffEditor.switchSide'),
    action('ExitCompareMove', 'diffEditor.exitCompareMove'),
    action('CollapseAllUnchangedRegions',
        'diffEditor.collapseAllUnchangedRegions'),
    action('ShowAllUnchangedRegions', 'diffEditor.showAllUnchangedRegions'),
    menu(
      'EditorTitle',
      <String, Object?>{
        'id': 'editor.action.accessibleDiffViewer.next',
        'precondition': 'isInDiffEditor',
        'title': 'Open Accessible Diff Viewer',
      },
      '2_diff',
      10,
      'isInDiffEditor && !accessibleDiffViewerVisible',
    ),
    <String, Object?>{
      'from': 'editor.action.diffReview.next',
      'kind': 'alias',
      'to': 'editor.action.accessibleDiffViewer.next',
    },
    action('AccessibleDiffViewerNext',
        'editor.action.accessibleDiffViewer.next'),
    <String, Object?>{
      'from': 'editor.action.diffReview.prev',
      'kind': 'alias',
      'to': 'editor.action.accessibleDiffViewer.prev',
    },
    action('AccessibleDiffViewerPrev',
        'editor.action.accessibleDiffViewer.prev'),
  ];
  return <String, Object?>{'events': events};
}
