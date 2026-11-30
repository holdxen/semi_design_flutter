// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/middle_scroll/browser/middleScroll.contribution.ts
// (10 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam.
class MiddleScrollContributionEnvironment {
  MiddleScrollContributionEnvironment({required this.registerContribution});
  final void Function(String id, String ctorName, int instantiation)
      registerContribution;
}

/// 1:1: side-effect registration.
void registerMiddleScrollContribution(MiddleScrollContributionEnvironment env) =>
    env.registerContribution(
        'middleScrollController', 'MiddleScrollController',
        EditorContributionInstantiation.BeforeFirstInteraction);
