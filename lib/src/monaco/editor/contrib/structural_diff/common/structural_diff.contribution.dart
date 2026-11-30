// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/structural_diff/common/structuralDiff.contribution.ts
// (33 lines). Translated 1:1. Do not refactor.
//
// Adaptations: registries and structural-diff helpers are injected as narrow
// callbacks for replay.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show DisposableStore;
import '../../../../base/common/uri.dart' show URI;

/// 1:1: registration/computation seam.
class StructuralDiffContributionEnvironment {
  StructuralDiffContributionEnvironment({
    required this.registerCommand,
    required this.getModelService,
    required this.getWorkerService,
    required this.getConfigurationService,
    required this.getLanguageFeaturesService,
    required this.compute,
  });
  final Object Function(String id, Object handler) registerCommand;
  final Object Function(Object accessor) getModelService;
  final Object Function(Object accessor) getWorkerService;
  final Object Function(Object accessor) getConfigurationService;
  final Object Function(Object accessor) getLanguageFeaturesService;
  final Object Function(
      Object workerService,
      Object configurationService,
      Object providerRegistry,
      Object originalModel,
      Object modifiedModel,
      Object token) compute;
}

/// 1:1: side-effect registration.
void registerStructuralDiffContribution(
    StructuralDiffContributionEnvironment env) {
  env.registerCommand('_executeStructuralDiffProvider',
      (Object accessor, List<Object?> args) async {
    final Object? originalResource = args.isNotEmpty ? args[0] : null;
    final Object? modifiedResource = args.length > 1 ? args[1] : null;
    if (!URI.isUri(originalResource)) throw ArgumentError('illegalArgument');
    if (!URI.isUri(modifiedResource)) throw ArgumentError('illegalArgument');

    final Object modelService = env.getModelService(accessor);
    final Object workerService = env.getWorkerService(accessor);
    final Object configurationService = env.getConfigurationService(accessor);
    final Object languageFeaturesService =
        env.getLanguageFeaturesService(accessor);

    final DisposableStore references = DisposableStore();
    try {
      final dynamic original = references.add(await (modelService as dynamic)
          .createModelReference(originalResource!));
      final dynamic modified = references.add(await (modelService as dynamic)
          .createModelReference(modifiedResource!));
      // TS async functions flatten the returned promise. Dart only flattens
      // when the return expression is statically a Future; `env.compute`
      // returns Object, so await it explicitly.
      final Object result = env.compute(
        workerService,
        configurationService,
        (languageFeaturesService as dynamic).structuralDiffProvider,
        original.object.textEditorModel,
        modified.object.textEditorModel,
        'none',
      );
      if (result is Future) {
        return (await result) as Object;
      }
      return result;
    } finally {
      references.dispose();
    }
  });
}
