// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/browser/services/contribution.ts
// (21 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries are injected as narrow callbacks for replay.
// ---------------------------------------------------------------------------

import '../../../platform/instantiation/common/extensions.dart'
    show InstantiationType;

/// 1:1: registration seam.
class EditorServicesContributionEnvironment {
  EditorServicesContributionEnvironment({
    required this.registerSingleton,
    required this.registerContribution,
  });
  final void Function(String id, String ctorName, int instantiation)
      registerSingleton;
  final void Function(String id, String ctorName, int instantiation)
      registerContribution;
}

/// 1:1: side-effect registrations.
void registerEditorServicesContribution(
    EditorServicesContributionEnvironment env) {
  // registers link detection and word based suggestions for any document
  env.registerSingleton('editorWorkerService', 'EditorWorkerService',
      InstantiationType.Eager);

  // eager because it instantiates IMarkerDecorationsService which renders squiggles
  env.registerContribution('markerDecorations', 'MarkerDecorationsContribution',
      InstantiationType.Eager);
}
