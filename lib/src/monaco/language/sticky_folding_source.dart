// Sticky-scroll folding-source validity.
//
// Ported from VS Code (commit bfbf12b35b9):
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts`
//    (`StickyModelFromCandidateSyntaxFoldingProvider`, lines 386-417): the
//    sticky folding candidate is built for `outlineModel` and
//    `foldingProviderModel`; `_updateProvider` only installs a
//    `SyntaxRangeProvider` when `FoldingController.getFoldingRangeProviders`
//    selects at least one provider; `createModelFromProvider` returns
//    `provider.value?.compute(token) ?? null` and `isModelValid(model)` is
//    `model !== null`.
//  * `src/vs/editor/contrib/folding/browser/syntaxRangeProvider.ts`
//    (`SyntaxRangeProvider.compute`, lines 48-61, and `collectSyntaxRanges`,
//    lines 66-93): the sticky candidate constructs the provider with
//    `fallbackRangeProvider = undefined` (stickyScrollModelProvider.ts:407).
//    `collectSyntaxRanges` starts with `rangeData = null` and only initialises
//    it to `[]` when a provider resolves with an array. Therefore:
//      - all providers returning `null`/`undefined` (or failing, or skipped
//        by cancellation) leave `rangeData === null` -> `compute` returns
//        `null` -> INVALID -> the sticky chain tries indentation;
//      - any array result — even `[]`, or an array whose ranges are all
//        impossible and filtered out — is VALID; `sanitizeRanges([])` returns
//        an empty `FoldingRegions`, so the sticky folding model is a valid
//        empty model and stops the chain;
//      - mixed `null` + array providers take the array result (VALID).
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts`:
//    the candidate chain is the only consumer of these models; the widget
//    renders nothing when the selected model is empty.
//
// The port additionally lets a host supply an explicit folding model
// (`SemiCodeEditor.foldingRegions` / `collapsedRegions`). Such a host list is
// a *present* folding source even when it is empty: an explicitly supplied
// `foldingRegions: []` is the port counterpart of an empty provider result
// (VALID empty model), not "no source". "No source" is the absence of both a
// host list and a matching folding-range provider. The port's
// `FoldingRangeService.provideFoldingRangesOrNull` mirrors the upstream
// all-null distinction ([computeStickyFoldingProviderSource] wraps it).
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/folding_model.dart';
import 'folding_range.dart';
import 'language_features.dart';

/// The sticky folding candidate's source: upstream
/// `StickyModelFromCandidateSyntaxFoldingProvider.createModelFromProvider`
/// returns `FoldingRegions | null`, and `isModelValid` is `model !== null`.
///
///  * [StickyFoldingSource.absent] is the `null` (INVALID) case: no explicit
///    host model, no matching folding-range provider, or a matching provider
///    set whose every result was `null`. The candidate chain falls through to
///    the indentation provider.
///  * [StickyFoldingSource.present] is a VALID source even when [regions] is
///    empty (upstream `sanitizeRanges([])` -> empty `FoldingRegions`). The
///    chain keeps the (possibly empty) folding model and does not consult
///    indentation.
class StickyFoldingSource {
  /// INVALID: no folding source exists.
  const StickyFoldingSource.absent() : regions = null;

  /// VALID: a present source holding [regions] (possibly empty).
  const StickyFoldingSource.present(List<FoldingRegion> this.regions);

  /// VALID and empty — the explicit `foldingRegions: []` source.
  const StickyFoldingSource.empty() : regions = const <FoldingRegion>[];

  /// Regions the sticky folding model is built from; `null` when absent.
  ///
  /// `StickyModelFromFoldingProvider.regions` returns exactly this value, so
  /// `null` there is INVALID and any list (even `const []`) is VALID.
  final List<FoldingRegion>? regions;

  /// Upstream `isModelValid`: only the `null` model is rejected.
  bool get isValid => regions != null;

  /// Whether a folding source is present at all.
  bool get isPresent => regions != null;

  @override
  String toString() => regions == null
      ? 'StickyFoldingSource.absent'
      : 'StickyFoldingSource.present(${regions!.length})';
}

/// Resolves the sticky folding source from an editor's host-supplied folding
/// model.
///
/// Pass `null` when the host did not supply a list at all; a non-null list is
/// an explicit model even when it is empty. The selection matches the editor's
/// documented folding model: the complete [foldingRegions] list wins while it
/// is non-empty, otherwise [collapsedRegions] is the region list; an explicit
/// empty [foldingRegions] paired with no `collapsedRegions` is still a
/// PRESENT (empty) source.
///
/// Both [foldingRegions] and [collapsedRegions] default to
/// `const <FoldingRegion>[]` in `SemiCodeEditor`, which cannot express "not
/// supplied"; the widget needs an explicit flag or nullable fields for a host
/// to distinguish an explicit empty model from no model at all.
StickyFoldingSource stickyFoldingSourceFromExplicitRanges({
  List<FoldingRegion>? foldingRegions,
  List<FoldingRegion>? collapsedRegions,
}) {
  if (foldingRegions != null && foldingRegions.isNotEmpty) {
    return StickyFoldingSource.present(foldingRegions);
  }
  if (collapsedRegions != null && collapsedRegions.isNotEmpty) {
    return StickyFoldingSource.present(collapsedRegions);
  }
  if (foldingRegions != null) {
    // Explicit empty folding list: present, VALID empty model.
    return StickyFoldingSource.present(foldingRegions);
  }
  if (collapsedRegions != null) {
    return StickyFoldingSource.present(collapsedRegions);
  }
  return const StickyFoldingSource.absent();
}

/// Queries the matching folding-range providers with the sticky syntax
/// candidate's validity semantics (upstream `collectSyntaxRanges` with no
/// indentation fallback).
///
///  * no provider scores above 0 for the controller's candidate
///    ([MonacoEditorController.languageFeatureCandidate]: the model's
///    language id, `documentUri` and buffer length) ->
///    [StickyFoldingSource.absent] (upstream `_updateProvider` never
///    installs a `SyntaxRangeProvider` because `FoldingController
///    .getFoldingRangeProviders` is `foldingRangeProvider.ordered(model)`,
///    `folding.ts:78-81`, and an empty list is `has(model)` ==
///    `all(model).length > 0`, `languageFeatureRegistry.ts:92-94` with the
///    score at `:171-189`);
///  * every matching provider returned `null` (or failed / was skipped by
///    cancellation) -> [StickyFoldingSource.absent] (`compute` returns null);
///  * at least one provider returned an array -> a present source, even when
///    the merged range list is empty (`[]`, or all ranges filtered out).
Future<StickyFoldingSource> computeStickyFoldingProviderSource({
  required FoldingRangeService service,
  required MonacoEditorController controller,
  CancellationToken? token,
}) async {
  if (!service.registry.hasProvidersForCandidate(
    controller.languageFeatureCandidate,
  )) {
    return const StickyFoldingSource.absent();
  }
  final List<MonacoFoldingRange>? ranges = await service
      .provideFoldingRangesOrNull(controller: controller, token: token);
  if (ranges == null) return const StickyFoldingSource.absent();
  return StickyFoldingSource.present(<FoldingRegion>[
    for (final MonacoFoldingRange range in ranges)
      FoldingRegion(
        startLine: range.startLine,
        endLine: range.endLine,
        kind: foldingRegionKindOf(range.kind),
      ),
  ]);
}

/// Resolves the sticky folding candidate's source from the editor's inputs,
/// mirroring upstream `StickyModelFromCandidateSyntaxFoldingProvider`:
///
///  * an explicit host folding model ([foldingRegions] / [collapsedRegions],
///    see [stickyFoldingSourceFromExplicitRanges]) is present, even when
///    empty;
///  * otherwise a matching `FoldingRangeService` provider set is present only
///    while its computed result is valid: pass [providerSource] (the result
///    of [computeStickyFoldingProviderSource], or the last stored source).
///    `null` / [StickyFoldingSource.absent] means the providers all returned
///    `null`, so the source is INVALID;
///  * no explicit model and no matching provider -> absent (INVALID).
///
/// [providerSource] is ignored when no provider is selected for the model:
/// upstream `FoldingController.getFoldingRangeProviders` is
/// `foldingRangeProvider.ordered(model)` (`folding.ts:78-81`) and
/// `_updateProvider` installs nothing for an empty list
/// (`stickyScrollModelProvider.ts:402-408`), so a stale result from a
/// previous language or provider registration must not keep the folding
/// candidate valid.
///
/// [candidate] carries that model (language id, `documentUri`, buffer
/// length); when it is non-null the gate is
/// `LanguageFeatureRegistry.hasProvidersForCandidate` (`has(model)` =
/// `all(model).length > 0`, `languageFeatureRegistry.ts:92-94`, scored at
/// `:171-189`). A `null` [candidate] keeps the legacy language-id walk
/// ([LanguageFeatureRegistry.hasProvidersFor]) for callers that have no
/// model to score.
StickyFoldingSource resolveStickyFoldingSource({
  required String languageId,
  List<FoldingRegion>? foldingRegions,
  List<FoldingRegion>? collapsedRegions,
  FoldingRangeService? foldingRangeService,
  StickyFoldingSource? providerSource,
  LanguageFeatureCandidate? candidate,
}) {
  final StickyFoldingSource explicit = stickyFoldingSourceFromExplicitRanges(
    foldingRegions: foldingRegions,
    collapsedRegions: collapsedRegions,
  );
  if (explicit.isPresent) return explicit;
  final FoldingRangeService? service = foldingRangeService;
  final bool hasMatchingProvider =
      service != null &&
      (candidate == null
          ? service.registry.hasProvidersFor(languageId)
          : service.registry.hasProvidersForCandidate(candidate));
  if (!hasMatchingProvider) return const StickyFoldingSource.absent();
  return providerSource ?? const StickyFoldingSource.absent();
}
