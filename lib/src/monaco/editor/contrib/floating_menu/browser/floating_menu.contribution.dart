// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/floating_menu/browser/floatingMenu.contribution.ts
// (11 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam.
class FloatingMenuContributionEnvironment {
  FloatingMenuContributionEnvironment({required this.registerContribution});
  final void Function(String id, String ctorName, int instantiation)
      registerContribution;
}

/// 1:1: side-effect registration.
void registerFloatingMenuContribution(FloatingMenuContributionEnvironment env) =>
    env.registerContribution('floatingEditorToolbar', 'FloatingEditorToolbar',
        EditorContributionInstantiation.AfterFirstRender);
