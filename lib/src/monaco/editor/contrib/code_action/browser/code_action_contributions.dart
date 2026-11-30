// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/code_action/browser/codeActionContributions.ts
// (60 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries are injected as narrow callbacks so the registration
// sequence can be replayed without the full code-action implementation.
// ---------------------------------------------------------------------------

import '../../../../nls.dart' show localize;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorCommand,
        EditorContributionInstantiation,
        IActionOptions,
        ICommandOptions,
        registerEditorAction,
        registerEditorCommand,
        registerEditorContribution;
import '../../../../platform/actions/common/actions.dart'
    show Action2, registerAction2;

/// 1:1: registration seam for code-action contributions.
class CodeActionContributionsEnvironment {
  CodeActionContributionsEnvironment({
    required this.registerContribution,
    required this.registerAction2,
    required this.registerAction,
    required this.registerCommand,
    required this.registerConfiguration,
  });

  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerAction2;
  final void Function(String name) registerAction;
  final void Function(String name) registerCommand;
  final void Function(Map<String, Object?> config) registerConfiguration;
}

/// 1:1: side-effect registrations.
void registerCodeActionContributions(CodeActionContributionsEnvironment env) {
  env.registerContribution(
      'codeActionController', EditorContributionInstantiation.Eventually);
  env.registerContribution(
      'lightBulbWidget', EditorContributionInstantiation.Lazy);
  env.registerAction2('QuickFixAction');
  for (final String action in const <String>[
    'RefactorAction',
    'SourceAction',
    'OrganizeImportsAction',
    'AutoFixAction',
    'FixAllAction',
  ]) {
    env.registerAction(action);
  }
  env.registerCommand('CodeActionCommand');

  final Map<String, Object?> base = <String, Object?>{'id': 'editor'};
  env.registerConfiguration(<String, Object?>{
    ...base,
    'properties': <String, Object?>{
      'editor.codeActionWidget.showHeaders': <String, Object?>{
        'type': 'boolean',
        'scope': 2,
        'description': localize('showCodeActionHeaders',
            'Enable/disable showing group headers in the Code Action menu.'),
        'default': true,
      },
    },
  });
  env.registerConfiguration(<String, Object?>{
    ...base,
    'properties': <String, Object?>{
      'editor.codeActionWidget.includeNearbyQuickFixes': <String, Object?>{
        'type': 'boolean',
        'scope': 2,
        'description': localize(
            'includeNearbyQuickFixes',
            'Enable/disable showing nearest Quick Fix within a line when not currently on a diagnostic.'),
        'default': true,
      },
    },
  });
  env.registerConfiguration(<String, Object?>{
    ...base,
    'properties': <String, Object?>{
      'editor.codeActions.triggerOnFocusChange': <String, Object?>{
        'type': 'boolean',
        'scope': 2,
        'markdownDescription': localize(
          'triggerOnFocusChange',
          'Enable triggering {0} when {1} is set to {2}. Code Actions must be set to {3} to be triggered for window and focus changes.',
          <Object?>['`#editor.codeActionsOnSave#`', '`#files.autoSave#`',
            '`afterDelay`', '`always`'],
        ),
        'default': false,
      },
    },
  });
}

/// Default registries (used by the editor host).
final CodeActionContributionsEnvironment codeActionContributionsEnvironment =
    CodeActionContributionsEnvironment(
  registerContribution: (String id, int instantiation) =>
      registerEditorContribution(id, () => Object(), instantiation),
  registerAction2: (String name) =>
      registerAction2(() => _PlaceholderAction2(name)),
  registerAction: (String name) =>
      registerEditorAction(() => _PlaceholderAction(name)),
  registerCommand: (String name) =>
      registerEditorCommand(_PlaceholderCommand(name)),
  registerConfiguration: (Map<String, Object?> config) {},
);

class _PlaceholderAction extends EditorAction {
  _PlaceholderAction(String name)
      : super(IActionOptions(id: name, label: name, precondition: null));

  @override
  Object? run(Object accessor, Object editor, Object? args) => null;
}

class _PlaceholderAction2 extends Action2 {
  _PlaceholderAction2(String name)
      : super(<String, Object?>{'id': name, 'title': name});

  @override
  Object? run(Object accessor, [List<Object?> args = const <Object?>[]]) => null;
}

class _PlaceholderCommand extends EditorCommand {
  _PlaceholderCommand(String name)
      : super(ICommandOptions(id: name, precondition: null));

  @override
  Object? runEditorCommand(Object accessor, Object editor, Object? args) => null;
}
