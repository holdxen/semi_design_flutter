// Structural diff: the language-layer port of VS Code
// `src/vs/editor/contrib/structuralDiff/common/structuralDiff.ts` at
// `bfbf12b35b9` (315 lines), with the result/provider types from
// `src/vs/editor/common/languages.ts` (`StructuralDiffContext`, `DiffTextChange`,
// `StructuralDiffItem`, `StructuralDiffClassification`, `StructuralDiffTag`,
// `StructuralDiffCoverage`, `StructuralDiffNode`, `StructuralDiff`,
// `StructuralDiffResult`, `StructuralDiffProvider`; lines 1778-1842).
//
// Ported behaviour:
//
//   * `StructuralDiffs.compute` (`structuralDiff.ts:49-128`): provider selection
//     is `registry.ordered(modifiedModel)` (`:62`), i.e. scored against the
//     *modified* model's URI, language id and synchronization state; a text
//     diff limited by the
//     `diffEditor.maxComputationTime` setting is computed first; a timed-out or
//     unavailable text diff rejects without asking providers; a provider that
//     throws, returns a result violating the provider API, or returns `null`
//     is skipped (the next provider is tried, never merged); each failure is
//     reported to `onProviderError`; model content changes, model disposal,
//     model language changes and caller cancellation cancel pending work and
//     reject with `CancellationError`; already-cancelled/disposed inputs never
//     invoke providers or the text diff.
//   * `validateStructuralDiff` (`structuralDiff.ts:131-315`): every rule of the
//     upstream validator with the same error messages (unique ids, item/range/
//     selection/parent containment, coverage inside its text change and item,
//     classifications/tags, omitted unchanged subtrees, file root covering the
//     document, no overlapping coverage, and complete coverage unless
//     `isIncomplete`).
//   * `clampRange` uses the document's relaxed (code-unit) range validation, so
//     diff ranges that fall inside a surrogate pair stay there.
//
// Adaptations / documented differences (the port has no worker or
// configuration service):
//
//   * Text diff: upstream calls
//     `IEditorWorkerService.computeDiff(original.uri, modified.uri, {
//     ignoreTrimWhitespace: false, maxComputationTimeMs, computeMoves: false },
//     'advanced')` (`structuralDiff.ts:86-90`). The port has no worker; the
//     text diff is supplied through `StructuralDiffTextDiffComputer`, and
//     `structuralDiffTextDiffComputer` adapts an existing
//     `IDocumentDiffProvider` (the port's `DocumentDiffProvider` is the worker
//     replacement) so the real `advanced` computer is used. The port's
//     `IDocumentDiffProvider.computeDiff` is non-nullable, so the upstream
//     "worker returned null" branch can only be exercised through a custom
//     computer.
//   * Configuration: upstream reads the per-resource
//     `diffEditor.maxComputationTime` with `clampedInt(value, 5000, 0,
//     MAX_SAFE_SMALL_INTEGER)` (`structuralDiff.ts:85`). The port has no
//     configuration service, so the resolved raw setting value is passed in
//     (like `isSemanticColoringEnabled` in `semantic_tokens_config.dart`) and
//     the same clamping is done by
//     `clampedStructuralDiffMaxComputationTime`.
//   * Models: upstream receives `ITextModel`s. The port's shared text type is
//     `Document` (it is what every other language provider gets) but it has no
//     URI, language id, or disposal/language-change notifications. The small
//     `StructuralDiffModel` view adds those inputs: content changes are
//     observed through the `Document`; hosts that can observe disposal or
//     language changes pass the optional `isDisposed`/`versionId`/
//     `addChangeListener` hooks (a bare `Document` cannot report them while a
//     provider is pending; disposal/version drift is still detected after each
//     await because `checkCancellation` also tests `isDisposed` and the version
//     ids, so a provider that resolves after a disposal is rejected instead of
//     returning a result).
//   * Errors: upstream `onUnexpectedExternalError` has no global counterpart in
//     the port; install `StructuralDiffs.onUnexpectedError` to observe the
//     errors (in addition to the per-call `onProviderError`).
//   * Typed result fields: the Dart classes type `id`, `name`, `detail`,
//     `isIncomplete`, list fields, etc., so the upstream runtime "is this
//     field the right JS type" checks have no Dart counterpart; `kind` (a
//     lower-case LSP symbol kind name, the port's convention for `SymbolKind`)
//     and `classification`/`tags` (the upstream numeric enum values) are still
//     validated at runtime. An explicit `selectionRange: null` is indistinguishable
//     from an absent selection range in Dart (both are treated as absent).
//
// Still missing (outside this file's write scope):
//
//   * a standalone `monaco.languages.registerStructuralDiffProvider`-style
//     facade — upstream has no such standalone API; the service is wired into
//     `MonacoLanguageServiceSet.structuralDiff` / `MonacoLanguageRuntime`
//     (wave125).
//
// Closed by wave174: the `_executeStructuralDiffProvider` contribution
// command (`structuralDiff.contribution.ts:17-40`) is registered on the
// controller from `MonacoStructuralDiffCommands` (the command catalog) and
// implemented by `commands/structural_diff_command.dart`
// (`StructuralDiffCommand`: `assertType` argument check, temporary model
// references released in `finally`, `compute` against
// `runtime.services.structuralDiff`); `MonacoLanguageRuntime.attachTo`
// installs the runtime-backed command and `_detachBinding` restores the
// controller's own one. Tests: `test/monaco/commands/
// execute_structural_diff_provider_test.dart` (16).
//
// Upstream tests: `contrib/structuralDiff/test/common/structuralDiff.test.ts`
// (533 lines). The tests in `test/monaco/language/structural_diff_test.dart`
// are derived from it; the cases that rely on JS-only runtime type chaos are
// skipped and called out there.

import 'dart:async';

import '../diff/document_diff_provider.dart';
import '../diff/range_mapping.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'document_symbol.dart' show symbolKindNumber;
import 'language_features.dart';

/// Upstream `diffEditorDefaultOptions.maxComputationTime`
/// (`common/config/diffEditor.ts:14`); also the default of
/// `clampedStructuralDiffMaxComputationTime`.
const int diffEditorDefaultMaxComputationTime = 5000;

/// Upstream `Constants.MAX_SAFE_SMALL_INTEGER` (`base/common/uint.ts:13`):
/// `1 << 30`.
const int _maxSafeSmallInteger = 1 << 30;

/// 1:1 with the setting read of `StructuralDiffs.compute`
/// (`structuralDiff.ts:85`): `clampedInt(value, 5000, 0, 1 << 30)`.
///
/// Like upstream `clampedInt` (`common/config/editorOptions.ts:1286-1297`):
/// a string is parsed with `parseInt` semantics (a leading decimal integer
/// prefix counts), a non-number or `NaN` falls back to the default, the result
/// is clamped to `[0, MAX_SAFE_SMALL_INTEGER]` and truncated to an integer.
/// Upstream's `| 0` (ToInt32) cannot differ inside that range.
int clampedStructuralDiffMaxComputationTime(Object? value) {
  Object? parsed = value;
  if (parsed is String) {
    final RegExpMatch? match = RegExp(r'^\s*[+-]?\d+').firstMatch(parsed);
    parsed = match == null ? null : num.tryParse(match.group(0)!.trim());
  }
  if (parsed is! num || parsed.isNaN) {
    return diffEditorDefaultMaxComputationTime;
  }
  double clamped = parsed.toDouble();
  if (clamped < 0) clamped = 0;
  if (clamped > _maxSafeSmallInteger) clamped = _maxSafeSmallInteger.toDouble();
  return clamped.truncate();
}

/// 1:1: `DiffTextChange` (`common/languages.ts:1778-1782`).
class DiffTextChange {
  const DiffTextChange({
    required this.originalRange,
    required this.modifiedRange,
  });

  final IRange originalRange;
  final IRange modifiedRange;

  @override
  String toString() =>
      'DiffTextChange(originalRange: $originalRange, '
      'modifiedRange: $modifiedRange)';
}

/// 1:1: `StructuralDiffContext` (`common/languages.ts:1783-1786`).
class StructuralDiffContext {
  const StructuralDiffContext({required this.changes});

  final List<DiffTextChange> changes;

  @override
  String toString() => 'StructuralDiffContext(changes: $changes)';
}

/// 1:1: `StructuralDiffItem` (`common/languages.ts:1788-1795`).
///
/// [kind] is a lower-case LSP symbol kind name (e.g. `'file'`, `'variable'`),
/// the port's representation of upstream's numeric `SymbolKind`. [range] and
/// [selectionRange] are typed as [IRange] like upstream's `IRange` fields.
class StructuralDiffItem {
  const StructuralDiffItem({
    required this.name,
    required this.kind,
    required this.range,
    this.detail,
    this.selectionRange,
  });

  final String name;
  final String? detail;
  final String kind;
  final IRange range;
  final IRange? selectionRange;

  @override
  String toString() =>
      'StructuralDiffItem(name: $name, kind: $kind, range: $range)';
}

/// 1:1: `StructuralDiffClassification` (`common/languages.ts:1797-1804`).
///
/// The numeric values are upstream's (`Declaration = 1`, `Header = 2`,
/// `Implementation = 3`, `Dependency = 4`, `Other = 5`).
abstract final class StructuralDiffClassification {
  static const int declaration = 1;
  static const int header = 2;
  static const int implementation = 3;
  static const int dependency = 4;
  static const int other = 5;
}

/// 1:1: `StructuralDiffTag` (`common/languages.ts:1806-1809`).
abstract final class StructuralDiffTag {
  static const int test = 1;
}

bool _isStructuralDiffClassification(Object? value) =>
    value is int &&
    value >= StructuralDiffClassification.declaration &&
    value <= StructuralDiffClassification.other;

bool _isStructuralDiffTag(Object? value) =>
    value is int && value == StructuralDiffTag.test;

/// 1:1: `StructuralDiffCoverage` (`common/languages.ts:1811-1817`).
class StructuralDiffCoverage {
  const StructuralDiffCoverage({
    required this.textChangeIndex,
    required this.range,
    required this.classification,
    this.tags,
  });

  final int textChangeIndex;
  final IRange range;
  final int classification;
  final List<int>? tags;

  @override
  String toString() =>
      'StructuralDiffCoverage(textChangeIndex: $textChangeIndex, '
      'range: $range, classification: $classification, tags: $tags)';
}

/// 1:1: `StructuralDiffNode` (`common/languages.ts:1819-1827`).
class StructuralDiffNode {
  const StructuralDiffNode({
    required this.id,
    this.originalItem,
    this.modifiedItem,
    this.originalChanges = const <StructuralDiffCoverage>[],
    this.modifiedChanges = const <StructuralDiffCoverage>[],
    this.children = const <StructuralDiffNode>[],
  });

  final String id;
  final StructuralDiffItem? originalItem;
  final StructuralDiffItem? modifiedItem;
  final List<StructuralDiffCoverage> originalChanges;
  final List<StructuralDiffCoverage> modifiedChanges;
  final List<StructuralDiffNode> children;

  @override
  String toString() => 'StructuralDiffNode($id)';
}

/// 1:1: `StructuralDiff` (`common/languages.ts:1829-1833`).
class StructuralDiff {
  const StructuralDiff({required this.root, required this.isIncomplete});

  final StructuralDiffNode root;
  final bool isIncomplete;
}

/// 1:1: `StructuralDiffResult` (`common/languages.ts:1835-1838`): the validated
/// provider result plus the context it was computed from.
class StructuralDiffResult extends StructuralDiff {
  const StructuralDiffResult({
    required super.root,
    required super.isIncomplete,
    required this.context,
  });

  final StructuralDiffContext context;
}

/// 1:1: `StructuralDiffProvider` (`common/languages.ts:1840-1842`; upstream
/// return type `ProviderResult<StructuralDiff>`).
///
/// Return `null` to decline (the next provider is tried); throw to report a
/// failure; or return a result that satisfies [validateStructuralDiff].
/// Providing a `Future` is optional.
abstract interface class StructuralDiffProvider {
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  );
}

/// A model input for [StructuralDiffs.compute] and structural-diff providers.
///
/// Upstream passes `ITextModel`s. The port's [Document] is the shared text
/// model (`getValue`, ranges, offsets, content events) that every other
/// language provider receives, but it carries no URI, language id, or
/// disposal/language-change events. This view adds those inputs and implements
/// [DiffTextModel] so it can be passed straight to an `IDocumentDiffProvider`
/// (e.g. `DocumentDiffProvider`).
///
/// Content changes are always observed through [document]. A host whose model
/// reports disposal or language changes while work is pending supplies
/// [isDisposed], [versionId] and [addChangeListener]; without them the port
/// still detects disposal (`document.isDisposed`) and version drift after each
/// await, but cannot cancel a pending provider promptly on those events.
class StructuralDiffModel implements DiffTextModel {
  factory StructuralDiffModel({
    required String id,
    required Document document,
    required String languageId,
    bool Function()? isDisposed,
    int Function()? versionId,
    MonacoDisposable Function(void Function() listener)? addChangeListener,
  }) => StructuralDiffModel._(
    id,
    document,
    languageId,
    isDisposed,
    versionId,
    addChangeListener,
  );

  StructuralDiffModel._(
    this.id,
    this.document,
    this.languageId,
    this._isDisposed,
    this._versionId,
    this._addChangeListener,
  );

  /// `ITextModel.uri.toString()` / `DiffTextModel.id`.
  ///
  /// This is the port's `model.uri` for provider selection:
  /// [StructuralDiffs.compute] passes it as the candidate's `documentUri`,
  /// exactly what
  /// upstream `registry.ordered(modifiedModel)` scores (`structuralDiff.ts:62`,
  /// `languageFeatureRegistry.ts:171-189`). Both production call sites
  /// (`MonacoEditorController._resolveOwnStructuralDiffModel`,
  /// `MonacoLanguageRuntime._resolveStructuralDiffReference`) build it from a
  /// real URI string, so no separate `uri` field is needed.
  @override
  final String id;

  /// The text buffer and its `ITextModel`-subset text API.
  @override
  final Document document;

  /// `ITextModel.getLanguageId()`. Providers are selected against the *modified*
  /// model (`structuralDiff.ts:62`, `registry.ordered(modifiedModel)`), whose
  /// language id, URI ([id]) and buffer length form the scoring candidate.
  final String languageId;

  final bool Function()? _isDisposed;
  final int Function()? _versionId;
  final MonacoDisposable Function(void Function() listener)? _addChangeListener;

  /// `ITextModel.isDisposed()`.
  @override
  bool get isDisposed => _isDisposed?.call() ?? document.isDisposed;

  /// `ITextModel.getVersionId()`.
  int get versionId => _versionId?.call() ?? document.getVersionId();

  /// Registers [listener] for content changes (via [document]) and, when the
  /// adapter was given one, for the lifecycle events [Document] cannot report
  /// (language change, disposal). The returned disposable removes both.
  ///
  /// Upstream equivalent: the per-model listeners installed in
  /// `structuralDiff.ts:71-75` (`onDidChangeContent`, `onWillDispose`,
  /// `onDidChangeLanguage`).
  MonacoDisposable addChangeListener(void Function() listener) {
    void contentListener(DocumentContentChangedEvent _) => listener();
    document.addContentListener(contentListener);
    final MonacoDisposable removal =
        _addChangeListener?.call(listener) ?? (() {});
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      document.removeContentListener(contentListener);
      removal();
    };
  }
}

/// Upstream `IEditorWorkerService.computeDiff(originalUri, modifiedUri, options,
/// 'advanced')` (`structuralDiff.ts:86-90`) as a seam for the port, which has no
/// worker. A `null` result means the text diff is unavailable (upstream's
/// `if (!textDiff)` branch, `structuralDiff.ts:92-94`).
typedef StructuralDiffTextDiffComputer = Future<DocumentDiff?> Function(
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
  IDocumentDiffProviderOptions options,
  CancellationToken token,
);

/// Adapts an existing [IDocumentDiffProvider] (the port's `DocumentDiffProvider`
/// is the worker replacement) to [StructuralDiffTextDiffComputer].
StructuralDiffTextDiffComputer structuralDiffTextDiffComputer(
  IDocumentDiffProvider provider,
) =>
    (
      StructuralDiffModel originalModel,
      StructuralDiffModel modifiedModel,
      IDocumentDiffProviderOptions options,
      CancellationToken token,
    ) => provider.computeDiff(originalModel, modifiedModel, options, token);

/// Upstream `StructuralDiffs.TimeoutError` (`structuralDiff.ts:29-36`): the text
/// diff did not complete within its budget, so its changes are incomplete and
/// providers must not classify them.
class StructuralDiffTimeoutError implements Exception {
  const StructuralDiffTimeoutError(this.maxComputationTimeMs);

  final int maxComputationTimeMs;

  @override
  String toString() =>
      'Cannot compute a structural diff without a complete text diff: it did '
      'not complete within $maxComputationTimeMs ms. Increase '
      '"diffEditor.maxComputationTime" to allow more time.';
}

/// Upstream `Error` for result-contract violations. [message] is the upstream
/// text, e.g.
/// `Invalid structural diff: node 'file' must have an identifier that is unique within the result`.
class StructuralDiffValidationError implements Exception {
  const StructuralDiffValidationError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Computes structural diffs. The name is plural so that it does not merge with
/// the [StructuralDiff] interface (upstream `structuralDiff.ts:24-129`).
abstract final class StructuralDiffs {
  /// Counterpart of upstream `onUnexpectedExternalError` (`base/common/errors.ts`).
  ///
  /// The port has no global unexpected-error handler, so a host/test can
  /// install one here to observe provider and validation failures. It is called
  /// for every skipped provider failure, in addition to `onProviderError`.
  static void Function(Object error)? onUnexpectedError;

  /// 1:1: `StructuralDiffs.compute` (`structuralDiff.ts:49-128`).
  ///
  /// * [textDiffComputer] replaces the upstream worker service
  ///   (`IEditorWorkerService.computeDiff`); see [structuralDiffTextDiffComputer].
  /// * [maxComputationTimeSetting] replaces
  ///   `configurationService.getValue(modifiedModel.uri,
  ///   'diffEditor.maxComputationTime')`; raw values are accepted and clamped
  ///   by [clampedStructuralDiffMaxComputationTime].
  /// * [registry] is the `LanguageFeatureRegistry<StructuralDiffProvider>`
  ///   (`ILanguageFeaturesService.structuralDiffProvider`); providers are
  ///   selected against the *modified* model with upstream's
  ///   `registry.ordered(modifiedModel)` walk (`structuralDiff.ts:62`): a
  ///   [LanguageFeatureCandidate] built from the modified model's language id,
  ///   its URI ([StructuralDiffModel.id], the port's stand-in for
  ///   `ITextModel.uri.toString()`) and its buffer length
  ///   (`shouldSynchronizeModel`, the 50 MB sync gate) scores every
  ///   registration (`languageFeatureRegistry.ts:171-189`), and only
  ///   `_score > 0` providers are walked, highest selector score first
  ///   (`_compareByScoreAndTime`, `:210-232`).
  /// * [token] is the caller's token; a child source is cancelled by the token,
  ///   by a content/language change or disposal of either model, and cancels
  ///   the token passed to the text diff and the providers.
  /// * `onProviderError` is called for every provider failure or invalid
  ///   result; the provider is skipped and the next one is tried. Cancellation
  ///   is not a provider error and is never followed by a fallback.
  static Future<StructuralDiffResult?> compute(
    StructuralDiffTextDiffComputer textDiffComputer,
    Object? maxComputationTimeSetting,
    LanguageFeatureRegistry<StructuralDiffProvider> registry,
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    CancellationToken token, {
    void Function(Object error)? onProviderError,
  }) async {
    if (token.isCancelled ||
        originalModel.isDisposed ||
        modifiedModel.isDisposed) {
      throw const CancellationError();
    }

    final List<StructuralDiffProvider> providers = registry
        .providersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: modifiedModel.languageId,
            documentUri: modifiedModel.id,
            modelValueLength: modifiedModel.document.getValueLengthInRange(
              modifiedModel.document.getFullModelRange(),
            ),
            isForSimpleWidget: modifiedModel.document.isForSimpleWidget,
          ),
        );
    if (providers.isEmpty) {
      return null;
    }

    final int originalVersion = originalModel.versionId;
    final int modifiedVersion = modifiedModel.versionId;
    final CancellationTokenSource source = CancellationTokenSource(token);
    final List<MonacoDisposable> subscriptions = <MonacoDisposable>[];
    for (final StructuralDiffModel model in <StructuralDiffModel>{
      originalModel,
      modifiedModel,
    }) {
      subscriptions.add(model.addChangeListener(source.cancel));
    }

    void checkCancellation() {
      if (source.token.isCancelled ||
          originalModel.isDisposed ||
          modifiedModel.isDisposed ||
          originalModel.versionId != originalVersion ||
          modifiedModel.versionId != modifiedVersion) {
        throw const CancellationError();
      }
    }

    try {
      final int maxComputationTimeMs = clampedStructuralDiffMaxComputationTime(
        maxComputationTimeSetting,
      );
      final DocumentDiff? textDiff = await _raceCancellationError(
        textDiffComputer(
          originalModel,
          modifiedModel,
          IDocumentDiffProviderOptions(
            ignoreTrimWhitespace: false,
            maxComputationTimeMs: maxComputationTimeMs,
            computeMoves: false,
          ),
          source.token,
        ),
        source.token,
      );
      checkCancellation();
      if (textDiff == null) {
        throw StateError(
          'Cannot compute a structural diff without a complete text diff',
        );
      }
      if (textDiff.quitEarly) {
        throw StructuralDiffTimeoutError(maxComputationTimeMs);
      }

      // As in the diff editor, a change can include short unchanged text, which
      // keeps rewritten text from splitting into many small changes. The
      // ranges are clamped to the documents (upstream `structuralDiff.ts:101-106`).
      final StructuralDiffContext context = StructuralDiffContext(
        changes: <DiffTextChange>[
          for (final DetailedLineRangeMapping change in textDiff.changes)
            for (final RangeMapping mapping
                in change.innerChanges ??
                    <RangeMapping>[change.toRangeMapping()])
              DiffTextChange(
                originalRange: _clampRange(
                  originalModel.document,
                  mapping.originalRange,
                ),
                modifiedRange: _clampRange(
                  modifiedModel.document,
                  mapping.modifiedRange,
                ),
              ),
        ],
      );

      for (final StructuralDiffProvider provider in providers) {
        checkCancellation();
        try {
          final StructuralDiff? result =
              await _raceCancellationError<StructuralDiff?>(
                Future<StructuralDiff?>.sync(
                  () => provider.provideStructuralDiff(
                    originalModel,
                    modifiedModel,
                    context,
                    source.token,
                  ),
                ),
                source.token,
              );
          checkCancellation();
          if (result != null) {
            validateStructuralDiff(
              result,
              context,
              originalModel,
              modifiedModel,
            );
            return StructuralDiffResult(
              root: result.root,
              isIncomplete: result.isIncomplete,
              context: context,
            );
          }
          // The provider supplied no result: try the next one.
        } catch (error) {
          if (source.token.isCancelled || isCancellationError(error)) {
            throw const CancellationError();
          }
          StructuralDiffs.onUnexpectedError?.call(error);
          onProviderError?.call(error);
        }
      }
      return null;
    } finally {
      for (final MonacoDisposable unsubscribe in subscriptions) {
        unsubscribe();
      }
      // Upstream disposes the source without cancelling the token; the port's
      // `dispose()` cancels by default (kept for existing callers), so ask for
      // the upstream behaviour explicitly.
      source.dispose(cancel: false);
    }
  }
}

/// The language-feature registry for structural-diff providers plus a `compute`
/// convenience entry point (upstream `ILanguageFeaturesService
/// .structuralDiffProvider` and `StructuralDiffs.compute`).
///
/// Mirrors the service shape of the other language features
/// (`CodeLensService.registry`, `DocumentSymbolService.registry`, ...):
/// providers are registered into [registry] with a language selector and
/// priority. Wired into `MonacoLanguageServiceSet.structuralDiff` and
/// `MonacoLanguageRuntime.structuralDiff` (wave125); upstream has no standalone
/// `languages` registration API for structural diff.
class StructuralDiffService {
  StructuralDiffService([
    LanguageFeatureRegistry<StructuralDiffProvider>? registry,
  ]) : registry = registry ?? LanguageFeatureRegistry<StructuralDiffProvider>();

  final LanguageFeatureRegistry<StructuralDiffProvider> registry;

  /// Registers a provider (`monaco.languages.registerStructuralDiffProvider`
  /// in upstream's standalone API): [selector] picks the language (a single
  /// filter or a [LanguageSelector.any] array selector; a provider with an
  /// array selector is listed once when any filter matches), higher
  /// [priority] (upstream selector score) wins; equal priorities are ordered
  /// non-builtin-before-builtin, then later-registration-first by
  /// [LanguageFeatureRegistry.providersFor] (`_compareByScoreAndTime`,
  /// `languageFeatureRegistry.ts:210-232`; [StructuralDiffs.compute] walks
  /// the candidate-aware order, [LanguageFeatureRegistry.providersForCandidate],
  /// which applies that same comparator to the modified model's score). [isBuiltin] is OR'ed with [LanguageSelector.isBuiltin]
  /// (for an array, the `some` over its filters).
  MonacoDisposable registerProvider({
    required LanguageSelector selector,
    required StructuralDiffProvider provider,
    int priority = 0,
    bool isBuiltin = false,
  }) => registry.register(
    selector: selector,
    provider: provider,
    priority: priority,
    isBuiltin: isBuiltin,
  );

  /// `StructuralDiffs.compute` against this service's [registry].
  Future<StructuralDiffResult?> compute(
    StructuralDiffTextDiffComputer textDiffComputer,
    Object? maxComputationTimeSetting,
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    CancellationToken token, {
    void Function(Object error)? onProviderError,
  }) => StructuralDiffs.compute(
    textDiffComputer,
    maxComputationTimeSetting,
    registry,
    originalModel,
    modifiedModel,
    token,
    onProviderError: onProviderError,
  );
}

// ---------------------------------------------------------------------------
// Validation (`structuralDiff.ts:131-315`)
// ---------------------------------------------------------------------------

enum _Side { original, modified }

StructuralDiffItem? _itemOn(StructuralDiffNode node, _Side side) =>
    side == _Side.original ? node.originalItem : node.modifiedItem;

List<StructuralDiffCoverage> _changesOn(StructuralDiffNode node, _Side side) =>
    side == _Side.original ? node.originalChanges : node.modifiedChanges;

StructuralDiffValidationError _invalidNode(
  StructuralDiffNode node,
  String problem,
) => StructuralDiffValidationError(
  "Invalid structural diff: node '${node.id}' $problem",
);

/// 1:1: upstream `clampRange` (`structuralDiff.ts:156-158`): clamps to the
/// document using code-unit ("relaxed") positions, so unlike `validateRange` it
/// does not move a range out of a surrogate pair. The port's
/// `Document.validateRangeRelaxed` is the relaxed position validation upstream
/// performs through `getOffsetAt`/`getPositionAt`.
Range _clampRange(Document model, IRange range) =>
    model.validateRangeRelaxed(range);

/// Returns [range] if it already lies within [model]; a range that had to be
/// clamped is not valid (upstream `toValidRange`, `structuralDiff.ts:160-167`).
Range? _toValidRange(Document model, IRange range) {
  final Range clamped = _clampRange(model, range);
  return Range.equalsRange(clamped, range) ? clamped : null;
}

/// Upstream `containsChangedText` (`structuralDiff.ts:169-177`).
///
/// The changed ranges are sorted and do not overlap (they come from the text
/// diff), so the first one ending after [range]'s start is the only candidate:
/// if it does not intersect, none does. Ranges that only touch do not intersect.
bool _containsChangedText(IRange range, List<IRange> changedRanges) {
  final Position start = Range.getStartPositionOf(range);
  for (final IRange changed in changedRanges) {
    if (start.isBeforePosition(Range.getEndPositionOf(changed))) {
      return Range.areIntersecting(range, changed);
    }
  }
  return false;
}

/// Checks that [diff] satisfies the provider contract and throws a descriptive
/// [StructuralDiffValidationError] for the first violation
/// (upstream `validateStructuralDiff`, `structuralDiff.ts:218-315`).
///
/// A complete result must cover all changed text exactly once, while an
/// incomplete result may omit coverage. Passing this is what lets consumers
/// rely on the provider API. The rules, their order and messages are upstream's;
/// the only omitted checks are the JS runtime type checks that the Dart type
/// system already guarantees (`isIncomplete`, `id`, `name`, `detail`, list
/// shapes, `selectionRange` not a range — `null` means "absent" in Dart).
void validateStructuralDiff(
  StructuralDiff diff,
  StructuralDiffContext context,
  StructuralDiffModel originalModel,
  StructuralDiffModel modifiedModel,
) {
  final List<IRange> originalChangedRanges = <IRange>[
    for (final DiffTextChange change in context.changes) change.originalRange,
  ];
  final List<IRange> modifiedChangedRanges = <IRange>[
    for (final DiffTextChange change in context.changes) change.modifiedRange,
  ];

  Document documentFor(_Side side) =>
      side == _Side.original ? originalModel.document : modifiedModel.document;

  final Set<String> ids = <String>{};
  final Map<_Side, Map<int, List<Range>>> coverage =
      <_Side, Map<int, List<Range>>>{
        _Side.original: <int, List<Range>>{},
        _Side.modified: <int, List<Range>>{},
      };

  void validateItem(
    StructuralDiffNode node,
    _Side side,
    StructuralDiffItem item,
    Document model,
    StructuralDiffNode? parent,
  ) {
    // Upstream also checks `typeof item !== 'object' || item === null`,
    // `typeof item.name !== 'string'`, `isOptionalString(item.detail)`; the
    // Dart types enforce those. `kind` is a lower-case LSP symbol kind here and
    // is checked against the 26 upstream `SymbolKind`s.
    if (symbolKindNumber(item.kind) == null) {
      throw _invalidNode(
        node,
        'has an invalid ${side.name} item name, detail or kind',
      );
    }
    final Range? range = _toValidRange(model, item.range);
    if (range == null) {
      throw _invalidNode(node, 'has a range outside the ${side.name} document');
    }
    final IRange? selectionRange = item.selectionRange;
    if (selectionRange != null) {
      final Range? validSelection = _toValidRange(model, selectionRange);
      if (validSelection == null ||
          !Range.containsRange(range, validSelection)) {
        throw _invalidNode(
          node,
          'has a selection range in the ${side.name} document that is '
          'invalid or not contained in the item range',
        );
      }
    }
    final StructuralDiffItem? parentItem = parent == null
        ? null
        : _itemOn(parent, side);
    if (parent != null &&
        !(parentItem != null && Range.containsRange(parentItem.range, range))) {
      throw _invalidNode(
        node,
        'has an item in the ${side.name} document that is not contained in '
        'its parent',
      );
    }
  }

  Range validateCoverage(
    StructuralDiffNode node,
    _Side side,
    StructuralDiffCoverage coverageChange,
    StructuralDiffItem item,
    Document model,
    StructuralDiffContext context,
  ) {
    // Upstream: `Number.isInteger(coverage.textChangeIndex) ?
    // context.changes[coverage.textChangeIndex] : undefined`.
    final int index = coverageChange.textChangeIndex;
    final DiffTextChange? textChange =
        index >= 0 && index < context.changes.length
        ? context.changes[index]
        : null;
    if (textChange == null) {
      throw _invalidNode(
        node,
        'has ${side.name} changes that refer to a text change that does not '
        'exist',
      );
    }
    final Range? range = _toValidRange(model, coverageChange.range);
    if (range == null ||
        range.isEmptyRange() ||
        !Range.containsRange(
          side == _Side.original
              ? textChange.originalRange
              : textChange.modifiedRange,
          range,
        )) {
      throw _invalidNode(
        node,
        'has ${side.name} changes with a range that is empty, invalid or not '
        'contained in its text change',
      );
    }
    if (!Range.containsRange(item.range, range)) {
      throw _invalidNode(
        node,
        'has ${side.name} changes that are not contained in its '
        '${side.name} item',
      );
    }
    final List<int>? tags = coverageChange.tags;
    if (!_isStructuralDiffClassification(coverageChange.classification) ||
        (tags != null && !tags.every(_isStructuralDiffTag))) {
      throw _invalidNode(
        node,
        'has ${side.name} changes with an invalid classification or tag',
      );
    }
    return range;
  }

  void validateNode(StructuralDiffNode node, StructuralDiffNode? parent) {
    if (ids.contains(node.id)) {
      throw _invalidNode(
        node,
        'must have an identifier that is unique within the result',
      );
    }
    ids.add(node.id);
    if (node.originalItem == null && node.modifiedItem == null) {
      throw _invalidNode(node, 'must have an original or a modified item');
    }
    bool isChanged = false;
    for (final _Side side in _Side.values) {
      final StructuralDiffItem? item = _itemOn(node, side);
      final List<StructuralDiffCoverage> changes = _changesOn(node, side);
      if (item == null) {
        if (changes.isNotEmpty) {
          throw _invalidNode(
            node,
            'has ${side.name} changes but no ${side.name} item',
          );
        }
        continue;
      }
      validateItem(node, side, item, documentFor(side), parent);
      isChanged =
          isChanged ||
          _containsChangedText(
            item.range,
            side == _Side.original
                ? originalChangedRanges
                : modifiedChangedRanges,
          );
      for (final StructuralDiffCoverage change in changes) {
        final Range range = validateCoverage(
          node,
          side,
          change,
          item,
          documentFor(side),
          context,
        );
        coverage[side]!
            .putIfAbsent(change.textChangeIndex, () => <Range>[])
            .add(range);
      }
    }
    // Unchanged subtrees are omitted, so the root has no children when the
    // documents are identical. A node can contain changed text without owning
    // changes, because its ancestors can own them.
    if (parent != null && !isChanged) {
      throw _invalidNode(
        node,
        'contains no changed text, so it must be omitted',
      );
    }
    for (final StructuralDiffNode child in node.children) {
      validateNode(child, node);
    }
  }

  // Upstream checks `typeof diff.isIncomplete !== 'boolean'` here; Dart's bool
  // type makes that unreachable. The completeness checks below still depend on
  // this flag.
  final StructuralDiffNode root = diff.root;
  if (root.originalItem?.kind != 'file' || root.modifiedItem?.kind != 'file') {
    throw _invalidNode(root, 'must be a file on both sides');
  }
  for (final _Side side in _Side.values) {
    if (!Range.equalsRange(
      _itemOn(root, side)?.range,
      documentFor(side).getFullModelRange(),
    )) {
      throw _invalidNode(root, 'must cover the complete ${side.name} document');
    }
  }
  validateNode(root, null);

  for (final _Side side in _Side.values) {
    final List<Range> ranges =
        coverage[side]!.values
            .expand((List<Range> sideRanges) => sideRanges)
            .toList()
          ..sort(Range.compareRangesUsingStarts);
    for (int index = 1; index < ranges.length; index++) {
      if (!ranges[index - 1].getEndPosition().isBeforeOrEqualPosition(
        ranges[index].getStartPosition(),
      )) {
        throw StructuralDiffValidationError(
          'Invalid structural diff: ${side.name} changes '
          '${ranges[index - 1]} and ${ranges[index]} overlap',
        );
      }
    }
  }

  if (!diff.isIncomplete) {
    for (final _Side side in _Side.values) {
      for (
        int textChangeIndex = 0;
        textChangeIndex < context.changes.length;
        textChangeIndex++
      ) {
        final DiffTextChange change = context.changes[textChangeIndex];
        final IRange changedRange = side == _Side.original
            ? change.originalRange
            : change.modifiedRange;
        // The coverage does not overlap and lies within the text change, so it
        // is complete if it is contiguous from start to end.
        Position covered = Range.getStartPositionOf(changedRange);
        final List<Range> ranges = <Range>[...?coverage[side]![textChangeIndex]]
          ..sort(Range.compareRangesUsingStarts);
        for (final Range range in ranges) {
          if (!range.getStartPosition().equalsPosition(covered)) break;
          covered = range.getEndPosition();
        }
        if (!covered.equalsPosition(Range.getEndPositionOf(changedRange))) {
          throw StructuralDiffValidationError(
            'Invalid structural diff: the ${side.name} side of text change '
            '$textChangeIndex is not completely covered, although the result '
            'is not marked as incomplete',
          );
        }
      }
    }
  }
}

/// Upstream `raceCancellationError` (`base/common/async.ts:109-117`): resolves
/// or rejects with [future], unless [token] is cancelled first, in which case
/// it rejects with [CancellationError]. The late outcome of [future] is
/// swallowed, like the upstream `promise.then(resolve, reject)` attached to an
/// already-settled outer promise.
Future<T> _raceCancellationError<T>(Future<T> future, CancellationToken token) {
  final Completer<T> completer = Completer<T>();
  MonacoDisposable? cancellationSubscription;
  void finish() {
    cancellationSubscription?.call();
    cancellationSubscription = null;
  }

  cancellationSubscription = token.onCancellationRequested(() {
    if (!completer.isCompleted) {
      completer.completeError(const CancellationError());
    }
    finish();
  });
  future.then<void>(
    (T value) {
      if (!completer.isCompleted) completer.complete(value);
      finish();
    },
    onError: (Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
      finish();
    },
  );
  return completer.future;
}
