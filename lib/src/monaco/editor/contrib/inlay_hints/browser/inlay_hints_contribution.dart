// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/inlay_hints/browser/inlayHintsContribution.ts
// (12 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: registration seam.
class InlayHintsContributionEnvironment {
  InlayHintsContributionEnvironment({
    required this.registerContribution,
    required this.registerParticipant,
  });
  final void Function(String id, String ctorName, int instantiation)
      registerContribution;
  final void Function(String name) registerParticipant;
}

/// 1:1: side-effect registrations.
void registerInlayHintsContribution(InlayHintsContributionEnvironment env) {
  env.registerContribution('inlayHintsController', 'InlayHintsController',
      EditorContributionInstantiation.AfterFirstRender);
  env.registerParticipant('InlayHintsHover');
}
