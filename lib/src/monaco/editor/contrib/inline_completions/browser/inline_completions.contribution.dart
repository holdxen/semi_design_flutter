// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inline_completions/browser/inlineCompletions.contribution.ts
// (35 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries are injected as narrow callbacks for replay.
// ---------------------------------------------------------------------------

import '../../../../platform/actions/common/actions.dart'
    show Action2, registerAction2;
import '../../../../platform/accessibility/browser/accessible_view_registry.dart'
    show AccessibleViewRegistry;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        registerEditorAction,
        registerEditorContribution;
import '../../hover/browser/hover_types.dart' show HoverParticipantRegistry;

/// 1:1: registration seam for inline completions.
class InlineCompletionsContributionEnvironment {
  InlineCompletionsContributionEnvironment({
    required this.registerContribution,
    required this.registerAction,
    required this.registerAction2,
    required this.registerParticipant,
    required this.registerAccessibleView,
  });

  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerAction;
  final void Function(String name) registerAction2;
  final void Function(String name) registerParticipant;
  final void Function(String name) registerAccessibleView;
}

/// 1:1: side-effect registrations.
void registerInlineCompletionsContributions(
    InlineCompletionsContributionEnvironment env) {
  env.registerContribution(
      'inlineCompletions', EditorContributionInstantiation.Eventually);

  for (final String action in const <String>[
    'TriggerInlineSuggestionAction',
    'ShowNextInlineSuggestionAction',
    'ShowPreviousInlineSuggestionAction',
    'AcceptNextWordOfInlineCompletion',
    'AcceptNextLineOfInlineCompletion',
    'AcceptInlineCompletion',
    'AcceptInlineCompletionAlternativeAction',
    'ToggleInlineCompletionShowCollapsed',
    'HideInlineCompletion',
    'JumpToNextInlineEdit',
  ]) {
    env.registerAction(action);
  }
  env.registerAction2('ToggleAlwaysShowInlineSuggestionToolbar');
  env.registerAction('DevExtractReproSample');
  env.registerAction2('snooze');
  env.registerAction2('cancelSnooze');

  env.registerParticipant('InlineCompletionsHoverParticipant');
  env.registerAccessibleView('accessibleView');
}

/// Default registries (used by the editor host).
final InlineCompletionsContributionEnvironment
    inlineCompletionsContributionEnvironment =
    InlineCompletionsContributionEnvironment(
  registerContribution: (String id, int instantiation) =>
      registerEditorContribution(id, () => Object(), instantiation),
  registerAction: (String name) =>
      registerEditorAction(() => _PlaceholderAction(name)),
  registerAction2: (String name) =>
      registerAction2(() => _PlaceholderAction2(name)),
  registerParticipant: (String name) =>
      HoverParticipantRegistry().register(Object() as dynamic),
  registerAccessibleView: (String name) =>
      AccessibleViewRegistry.register(Object() as dynamic),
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
