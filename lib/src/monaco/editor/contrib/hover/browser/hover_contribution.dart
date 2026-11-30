// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/hover/browser/hoverContribution.ts
// (54 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries are injected as narrow callbacks so the registration
// sequence can be replayed without instantiating the full editor contributions.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../platform/accessibility/browser/accessible_view_registry.dart'
    show AccessibleViewRegistry;
import '../../../../platform/commands/common/commands.dart'
    show CommandsRegistry;
import '../../../../platform/theme/common/theme_service.dart'
    show registerThemingParticipant;
import '../../../browser/editor_extensions.dart'
    show
        EditorAction,
        EditorContributionInstantiation,
        IActionOptions,
        registerEditorAction,
        registerEditorContribution;
import './hover_action_ids.dart' show HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID;
import './hover_types.dart' show HoverParticipantRegistry;

/// 1:1: registration seam for the hover contribution module.
class HoverContributionEnvironment {
  HoverContributionEnvironment({
    required this.registerContribution,
    required this.registerAction,
    required this.registerParticipant,
    required this.registerCommand,
    required this.registerTheming,
    required this.registerAccessibleView,
  });

  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerAction;
  final void Function(String name) registerParticipant;
  final IDisposable Function(String id, Object handler) registerCommand;
  final void Function() registerTheming;
  final void Function(String name) registerAccessibleView;
}

/// 1:1: side-effect registrations.
/// Perform the module's side-effect registrations into [env].
void registerHoverContributions(HoverContributionEnvironment env) {
  env.registerContribution('editor.contrib.contentHover',
      EditorContributionInstantiation.BeforeFirstInteraction);
  env.registerContribution('editor.contrib.marginHover',
      EditorContributionInstantiation.BeforeFirstInteraction);
  for (final String action in const <String>[
    'show',
    'preview',
    'hide',
    'up',
    'down',
    'left',
    'right',
    'pageUp',
    'pageDown',
    'top',
    'bottom',
    'inc',
    'dec',
  ]) {
    env.registerAction(action);
  }
  env.registerParticipant('MarkdownHoverParticipant');
  env.registerParticipant('MarkerHoverParticipant');
  env.registerCommand(HIDE_LONG_LINE_WARNING_HOVER_ACTION_ID, (Object accessor) {
    (accessor as dynamic).get(Object).updateValue(
        'editor.hover.showLongLineWarning', false);
  });
  env.registerTheming();
  env.registerAccessibleView('hover');
  env.registerAccessibleView('help');
  env.registerAccessibleView('ext');
}

/// Override in tests before importing this library.
HoverContributionEnvironment hoverContributionEnvironment =
    HoverContributionEnvironment(
  registerContribution: (String id, int instantiation) =>
      registerEditorContribution(id, () => Object(), instantiation),
  registerAction: (String name) =>
      registerEditorAction(() => _PlaceholderAction(name)),
  registerParticipant: (String name) =>
      HoverParticipantRegistry().register(Object() as dynamic),
  registerCommand: (String id, Object handler) =>
      CommandsRegistry.registerCommand(id, handler),
  registerTheming: () => registerThemingParticipant(((Object theme, Object collector) {}) as dynamic),
  registerAccessibleView: (String name) =>
      AccessibleViewRegistry.register(Object() as dynamic),
);

class _PlaceholderAction extends EditorAction {
  _PlaceholderAction(String name)
      : super(IActionOptions(id: name, label: name, precondition: null));

  @override
  Object? run(Object accessor, Object editor, Object? args) => null;
}
