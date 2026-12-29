// `_executeStructuralDiffProvider` — the internal command registered by
// `src/vs/editor/contrib/structuralDiff/common/structuralDiff.contribution.ts`
// (VS Code `bfbf12b35b9`, lines 17-40):
//
//   CommandsRegistry.registerCommand('_executeStructuralDiffProvider', async
//     (accessor, originalResource: URI, modifiedResource: URI) => {
//       assertType(URI.isUri(originalResource));
//       assertType(URI.isUri(modifiedResource));
//       const workerService = accessor.get(IEditorWorkerService);
//       const configurationService = accessor.get(ITextResourceConfigurationService);
//       const languageFeaturesService = accessor.get(ILanguageFeaturesService);
//       const modelService = accessor.get(ITextModelService);
//       const references = new DisposableStore();
//       try {
//         const original = references.add(await modelService.createModelReference(originalResource));
//         const modified = references.add(await modelService.createModelReference(modifiedResource));
//         return await StructuralDiffs.compute(workerService, configurationService,
//           languageFeaturesService.structuralDiffProvider,
//           original.object.textEditorModel, modified.object.textEditorModel,
//           CancellationToken.None);
//       } finally {
//         references.dispose();
//       }
//     });
//
// It is the bridge behind the extension-host API command
// `vscode.executeStructuralDiffProvider` (`extHostApiCommands.ts:387-391`) and
// is covered upstream by
//   * `contrib/structuralDiff/test/common/structuralDiff.test.ts:499-537`
//     ("renderer command disposes model references after completion / on
//     resolution failure"), and
//   * `workbench/api/test/common/extHostStructuralDiff.test.ts:315-333`
//     (two URIs in, `undefined` out when no provider answers, invalid
//     arguments rejected before the internal command runs).
//
// Port shape: `MonacoEditorController.executeCommand(id, [original, modified])`
// carries both resources as one command argument (the port's command handlers
// take a single `Object?`), and the services the upstream handler reads from
// its `ServicesAccessor` live here instead:
//
//   * `ILanguageFeaturesService.structuralDiffProvider` -> [StructuralDiffCommand.service]
//     (`runtime.services.structuralDiff` when a `MonacoLanguageRuntime` installs
//     the command, otherwise a controller-owned empty registry);
//   * `ITextModelService.createModelReference`        -> [StructuralDiffModelResolver]
//     (the runtime's model URI registry, or the controller's own document);
//   * `IEditorWorkerService.computeDiff`              -> [StructuralDiffTextDiffComputer]
//     (the port has no worker; `structuralDiffTextDiffComputer(DocumentDiffProvider())`
//     is the default, see `language/structural_diff.dart`);
//   * `ITextResourceConfigurationService.getValue(uri, 'diffEditor.maxComputationTime')`
//                                                   -> [maxComputationTimeSetting]
//     (`MonacoEditorOptions.optionValue('diffEditor.maxComputationTime')`, i.e.
//     `extraOptions['diffEditor.maxComputationTime']`, null -> the upstream
//     default 5000 through `clampedStructuralDiffMaxComputationTime`).
//
// The result is exactly what `StructuralDiffs.compute` /
// `StructuralDiffService.compute` returns: a `StructuralDiffResult`, or null
// when no provider supplies one.

import 'dart:async';

import '../diff/document_diff_provider_impl.dart';
import '../language/language_features.dart' show CancellationTokenSource;
import '../language/structural_diff.dart';

/// A temporary reference to a resolved structural-diff model: the port's
/// `IReference<IResolvedTextEditorModel>` pair handed out by
/// `ITextModelService.createModelReference` and released by
/// `DisposableStore.dispose()` in the command's `finally`.
///
/// The port's `Document` has no reference count (`references_model.dart:258`),
/// so disposing only flips [isDisposed] and runs [onDispose] — the seam a test
/// (or a host that pools documents) uses to observe the release, exactly like
/// the `released: URI[]` array of the upstream renderer-command test
/// (`structuralDiff.test.ts:510-537`).
class StructuralDiffModelReference {
  StructuralDiffModelReference(this.model, {this.onDispose});

  /// The resolved model, already carrying its URI and language id
  /// (`IResolvedTextEditorModel.textEditorModel`).
  final StructuralDiffModel model;

  /// Runs when this reference is released (upstream `IReference.dispose`).
  final void Function()? onDispose;

  bool _disposed = false;

  /// Whether [dispose] has run (upstream `IDisposable` state).
  bool get isDisposed => _disposed;

  /// Releases the reference. Idempotent, like `IDisposable.dispose`.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    onDispose?.call();
  }
}

/// Upstream `ITextModelService.createModelReference(resource)`: resolves a
/// resource URI to a temporary [StructuralDiffModelReference].
///
/// Returns null when the resource is unknown — the command then fails with the
/// port's "cannot resolve" error, which is what upstream's rejected
/// `createModelReference` promise looks like from the caller's side. A resolver
/// that throws propagates its own error, like the upstream test's
/// `Cannot resolve modified document` mock.
typedef StructuralDiffModelResolver =
    StructuralDiffModelReference? Function(Uri resource);

/// The port's `_executeStructuralDiffProvider` command: argument validation,
/// model resolution, `StructuralDiffs.compute` and reference disposal.
///
/// One instance holds the services upstream reads from the command's
/// `ServicesAccessor`; `MonacoLanguageRuntime.attachTo` installs a runtime-backed
/// instance on the controller (see `MonacoEditorController.structuralDiffCommand`)
/// and restores the controller's own command on detach.
class StructuralDiffCommand {
  StructuralDiffCommand({
    required this.service,
    this.resolveModel,
    StructuralDiffTextDiffComputer? textDiffComputer,
    this.maxComputationTimeSetting,
  }) : // Upstream `IEditorWorkerService` (the worker substitute): one
       // `DocumentDiffProvider` per command, created on demand. Its `dispose`
       // only releases an `onDidChange` notifier nobody subscribes to here, so
       // the command owns no disposable state.
       textDiffComputer =
           textDiffComputer ??
           structuralDiffTextDiffComputer(DocumentDiffProvider());

  /// `ILanguageFeaturesService.structuralDiffProvider` +
  /// `StructuralDiffs.compute` (`structuralDiff.ts:49-128`).
  final StructuralDiffService service;

  /// `ITextModelService.createModelReference` stand-in.
  final StructuralDiffModelResolver? resolveModel;

  /// `IEditorWorkerService.computeDiff(original, modified, options, token)`
  /// stand-in (`StructuralDiffTextDiffComputer`).
  final StructuralDiffTextDiffComputer textDiffComputer;

  /// `ITextResourceConfigurationService.getValue(modified.uri,
  /// 'diffEditor.maxComputationTime')` stand-in; read per run, so a live
  /// options object can be captured. Null yields the upstream default 5000
  /// (`clampedStructuralDiffMaxComputationTime`).
  final Object? Function()? maxComputationTimeSetting;

  /// 1:1: the command body of `structuralDiff.contribution.ts:23-39`.
  ///
  /// Resolves `original` first and `modified` second — the upstream order, so
  /// a failure while resolving `modified` leaves only `original`'s reference to
  /// release (`structuralDiff.test.ts:510-537`) — then computes with
  /// `CancellationToken.None` and releases every reference in the `finally`,
  /// in acquisition order (the order the upstream `DisposableStore` reports).
  Future<StructuralDiffResult?> run(
    Uri originalResource,
    Uri modifiedResource,
  ) async {
    final List<StructuralDiffModelReference> references =
        <StructuralDiffModelReference>[];
    // The port has no `CancellationToken.None`; a source that is never
    // cancelled is the equivalent token and is disposed with the run.
    final CancellationTokenSource source = CancellationTokenSource();
    try {
      final StructuralDiffModelReference original = _resolve(originalResource);
      references.add(original);
      final StructuralDiffModelReference modified = _resolve(modifiedResource);
      references.add(modified);
      return await service.compute(
        textDiffComputer,
        maxComputationTimeSetting?.call(),
        original.model,
        modified.model,
        source.token,
      );
    } finally {
      // Upstream's `CancellationToken.None` is never cancelled, so release the
      // source without cancelling it (the same `dispose(cancel: false)` the
      // port's `StructuralDiffs.compute` uses for its own source).
      source.dispose(cancel: false);
      for (final StructuralDiffModelReference reference in references) {
        reference.dispose();
      }
    }
  }

  StructuralDiffModelReference _resolve(Uri resource) {
    final StructuralDiffModelReference? reference = resolveModel?.call(resource);
    if (reference != null) return reference;
    throw StateError(
      'Cannot resolve structural diff document for "$resource".',
    );
  }

  /// The `MonacoEditorCommandHandler` for this command id.
  ///
  /// Upstream the handler is `async` and rejects on a bad argument
  /// (`assertType(URI.isUri(...))`, `structuralDiff.contribution.ts:19-20`).
  /// The port's command handlers are synchronous
  /// (`MonacoEditorCommandHandler = void Function(Object?)`) and drop
  /// invocations they cannot consume — the same convention as
  /// `_executeSelectionRangeProvider` — so an argument that is not exactly
  /// `[Uri, Uri]` never reaches the resolver or a provider. A failing *run*
  /// cannot reject `executeCommand` either; it is reported through
  /// [StructuralDiffs.onUnexpectedError], and callers that need the failure
  /// (or the result) await [run] directly.
  void handleArgument(Object? argument) {
    final List<Uri>? resources = resourcesOf(argument);
    if (resources == null) return;
    unawaited(_runReported(resources[0], resources[1]));
  }

  Future<void> _runReported(Uri original, Uri modified) async {
    try {
      await run(original, modified);
    } catch (error) {
      StructuralDiffs.onUnexpectedError?.call(error);
    }
  }

  /// Upstream's `assertType(URI.isUri(originalResource))` +
  /// `assertType(URI.isUri(modifiedResource))` pair for the port's single
  /// argument: `[original, modified]`. Returns null for anything else (missing
  /// arguments, a wrong length, or a non-URI entry).
  static List<Uri>? resourcesOf(Object? argument) {
    if (argument is! List<Object?>) return null;
    if (argument.length != 2) return null;
    final Object? original = argument[0];
    final Object? modified = argument[1];
    if (original is! Uri || modified is! Uri) return null;
    return <Uri>[original, modified];
  }
}
