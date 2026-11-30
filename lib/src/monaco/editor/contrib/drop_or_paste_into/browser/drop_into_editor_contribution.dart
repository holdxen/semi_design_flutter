// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/drop_or_paste_into/browser/dropIntoEditorContribution.ts
// (52 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries are injected as narrow callbacks for replay.
// ---------------------------------------------------------------------------

import '../../../../base/common/key_codes.dart' show KeyCode, KeyMod;
import '../../../../platform/keybinding/common/keybindings_registry.dart'
    show KeybindingWeight;
import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam for drop-into-editor contributions.
class DropIntoEditorContributionEnvironment {
  DropIntoEditorContributionEnvironment({
    required this.registerContribution,
    required this.registerFeature,
    required this.registerCommand,
  });

  final void Function(String id, int instantiation) registerContribution;
  final void Function(String name) registerFeature;
  final void Function(String id, int primary, int weight,
      Object? Function(Object editor) handler) registerCommand;
}

/// 1:1: side-effect registrations.
void registerDropIntoEditorContribution(
    DropIntoEditorContributionEnvironment env) {
  env.registerContribution(
      'dropIntoEditor', EditorContributionInstantiation.BeforeFirstInteraction);
  env.registerFeature('DefaultDropProvidersFeature');

  env.registerCommand('editor.changeDropType',
      KeyMod.CtrlCmd | KeyCode.Period, KeybindingWeight.EditorContrib,
      (Object editor) {
    final Object? controller = (editor as dynamic)
        .getContribution('dropIntoEditor');
    (controller as dynamic).changeDropType();
    return null;
  });
  env.registerCommand(
      'editor.hideDropWidget', KeyCode.Escape, KeybindingWeight.EditorContrib,
      (Object editor) {
    final Object? controller = (editor as dynamic)
        .getContribution('dropIntoEditor');
    (controller as dynamic).clearWidgets();
    return null;
  });
}

/// 1:1: `PreferredDropConfiguration`.
typedef PreferredDropConfiguration = String;
