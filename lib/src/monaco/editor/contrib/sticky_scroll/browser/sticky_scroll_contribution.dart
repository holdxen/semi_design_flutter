// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/sticky_scroll/browser/stickyScrollContribution.ts
// (17 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam.
class StickyScrollContributionEnvironment {
  StickyScrollContributionEnvironment({
    required this.registerContribution,
    required this.registerAction2,
  });
  final void Function(String id, String ctorName, int instantiation)
      registerContribution;
  final void Function(String name) registerAction2;
}

/// 1:1: side-effect registrations.
void registerStickyScrollContribution(StickyScrollContributionEnvironment env) {
  env.registerContribution('stickyScrollController', 'StickyScrollController',
      EditorContributionInstantiation.AfterFirstRender);
  for (final String action in const <String>[
    'ToggleStickyScroll',
    'FocusStickyScroll',
    'SelectPreviousStickyScrollLine',
    'SelectNextStickyScrollLine',
    'GoToStickyScrollLine',
    'SelectEditor',
  ]) {
    env.registerAction2(action);
  }
}
