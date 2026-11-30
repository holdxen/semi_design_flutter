// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/standalone/browser/reference_search/standaloneReferenceSearch.ts
// (40 lines). Translated 1:1. Do not refactor.
//
// Adaptations: ReferencesController and registries are opaque carriers.
// ---------------------------------------------------------------------------

import '../../../browser/editor_extensions.dart'
    show EditorContributionInstantiation;

/// 1:1: `ReferencesController` subset (controller not ported yet).
abstract class ReferencesControllerForStandalone {
  ReferencesControllerForStandalone(
    bool standalone,
    Object editor,
    Object contextKeyService,
    Object editorService,
    Object notificationService,
    Object instantiationService,
    Object storageService,
    Object configurationService,
  );
}

/// 1:1: registration seam.
class StandaloneReferenceSearchEnvironment {
  StandaloneReferenceSearchEnvironment({required this.registerContribution});
  final void Function(String id, int instantiation, Object ctor)
      registerContribution;
}

/// 1:1: `StandaloneReferencesController`.
class StandaloneReferencesController extends ReferencesControllerForStandalone {
  StandaloneReferencesController(
    Object editor,
    Object contextKeyService,
    Object editorService,
    Object notificationService,
    Object instantiationService,
    Object storageService,
    Object configurationService,
  ) : super(
          true,
          editor,
          contextKeyService,
          editorService,
          notificationService,
          instantiationService,
          storageService,
          configurationService,
        );
}

/// 1:1: side-effect registration.
void registerStandaloneReferenceSearch(
    StandaloneReferenceSearchEnvironment env) {
  env.registerContribution('referencesController',
      EditorContributionInstantiation.Lazy, StandaloneReferencesController);
}
