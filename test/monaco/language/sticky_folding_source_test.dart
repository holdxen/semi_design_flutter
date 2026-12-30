// Upstream-derived tests for the wave147 F-55 sticky folding-source validity
// semantics.
//
// Upstream truth (VS Code bfbf12b35b9):
//  * `stickyScrollModelProvider.ts:386-417`
//    (`StickyModelFromCandidateSyntaxFoldingProvider`): the folding candidate
//    is built from `FoldingController.getFoldingRangeProviders`; its
//    `SyntaxRangeProvider` is constructed with `fallbackRangeProvider:
//    undefined` (line 407); `createModelFromProvider` returns
//    `provider.value?.compute(token) ?? null` and `isModelValid(model)` is
//    `model !== null`.
//  * `syntaxRangeProvider.ts:48-93` (`SyntaxRangeProvider.compute` /
//    `collectSyntaxRanges`): `rangeData` starts as `null` and is only
//    initialised to `[]` by a provider that resolves with an array. No array
//    -> `compute` returns `null` (INVALID, indentation fallback); any array —
//    `[]`, an array of only impossible ranges, or an array next to `null`
//    results — is sanitized to a possibly empty `FoldingRegions` (VALID).
//  * Sticky model provider is never INVALID for a *present* empty source,
//    while an absent source is INVALID. The port's explicit host folding list
//    (`foldingRegions` / `collapsedRegions`) is a present source even when
//    empty (`foldingRegions: []`), not "no source".
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_folding_source.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

class _FoldingProvider implements FoldingRangeProvider {
  _FoldingProvider(this.ranges, {this.onCall, this.throwError = false});

  final List<MonacoFoldingRange>? ranges;
  final void Function(CancellationToken token)? onCall;
  final bool throwError;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    onCall?.call(token);
    if (throwError) throw StateError('folding failed');
    return ranges;
  }
}

MonacoEditorController _controller({
  String languageId = 'dart',
  int lines = 10,
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: List<String>.generate(lines, (int i) => 'line ${i + 1}').join('\n'),
    languageId: languageId,
  );
  addTearDown(controller.dispose);
  return controller;
}

CancellationToken _newToken() => (CancellationTokenSource()..token).token;

void _registerDart(
  FoldingRangeService service,
  FoldingRangeProvider provider, {
  int priority = 0,
}) {
  service.registry.register(
    selector: const LanguageSelector.language('dart'),
    provider: provider,
    priority: priority,
  );
}

void main() {
  // Upstream `collectSyntaxRanges` (syntaxRangeProvider.ts:66-93): only a
  // provider array result initialises `rangeData`; `null` provider results
  // (and failures / cancelled results) leave it untouched. With no fallback
  // range provider the sticky candidate turns `null` into INVALID.
  group('FoldingRangeService.provideFoldingRangesOrNull', () {
    test('all providers returning null is INVALID (null), while the existing '
        'folding method still returns the empty list', () async {
      final FoldingRangeService service = FoldingRangeService();
      final _FoldingProvider first = _FoldingProvider(null);
      final _FoldingProvider second = _FoldingProvider(null);
      _registerDart(service, first, priority: 10);
      _registerDart(service, second);
      final MonacoEditorController controller = _controller();

      expect(
        await service.provideFoldingRangesOrNull(controller: controller),
        isNull,
        reason:
            'upstream collectSyntaxRanges leaves rangeData === null when '
            'no provider returns an array; compute() returns null -> '
            'isModelValid(null) false -> INVALID -> indentation fallback',
      );
      // Existing callers (the editor folding model) still get the previous
      // empty list; only the nullable API exposes the all-null case.
      expect(
        await service.provideFoldingRanges(controller: controller),
        isEmpty,
      );
    });

    test(
      'a provider returning an empty array is a VALID empty range list',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        _registerDart(service, _FoldingProvider(const <MonacoFoldingRange>[]));
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(controller: _controller());
        expect(ranges, isNotNull);
        expect(
          ranges,
          isEmpty,
          reason: 'sanitizeRanges([]) still yields an empty FoldingRegions',
        );
      },
    );

    test('mixed null and array providers take the array result', () async {
      // `null` (priority 10) + `[]` (priority 5) -> `[]`, not null.
      final FoldingRangeService emptyWins = FoldingRangeService();
      _registerDart(emptyWins, _FoldingProvider(null), priority: 10);
      _registerDart(emptyWins, _FoldingProvider(const <MonacoFoldingRange>[]));
      final List<MonacoFoldingRange>? empty = await emptyWins
          .provideFoldingRangesOrNull(controller: _controller());
      expect(empty, isNotNull);
      expect(empty, isEmpty);

      // `[]` (priority 10) + non-empty (priority 5).
      final FoldingRangeService arrayWins = FoldingRangeService();
      final List<MonacoFoldingRange> ranges = <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 2, endLine: 5),
      ];
      _registerDart(
        arrayWins,
        _FoldingProvider(const <MonacoFoldingRange>[]),
        priority: 10,
      );
      _registerDart(arrayWins, _FoldingProvider(ranges), priority: 5);
      final List<MonacoFoldingRange>? result = await arrayWins
          .provideFoldingRangesOrNull(controller: _controller());
      expect(result, isNotNull);
      expect(result, hasLength(1));
      expect(result!.single.startLine, 2);
      expect(result.single.endLine, 5);

      // `[]` (priority 10) + valid range from a lower priority provider.
      final FoldingRangeService rangeWins = FoldingRangeService();
      _registerDart(rangeWins, _FoldingProvider(ranges), priority: 10);
      _registerDart(
        rangeWins,
        _FoldingProvider(const <MonacoFoldingRange>[]),
        priority: 5,
      );
      expect(
        await rangeWins.provideFoldingRangesOrNull(controller: _controller()),
        hasLength(1),
      );
    });

    test('an array whose ranges are all impossible is still a VALID empty '
        'list', () async {
      // Upstream filters `start > 0 && end > start && end <= nLines`, but an
      // array result already initialised rangeData: sanitizeRanges([]) is a
      // valid empty FoldingRegions.
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(
        service,
        _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 0, endLine: 2),
          MonacoFoldingRange(startLine: 2, endLine: 2),
          MonacoFoldingRange(startLine: 5, endLine: 4),
          MonacoFoldingRange(startLine: 4, endLine: 11),
        ]),
      );
      final List<MonacoFoldingRange>? ranges = await service
          .provideFoldingRangesOrNull(controller: _controller());
      expect(ranges, isNotNull);
      expect(ranges, isEmpty);
    });

    test('failing providers are ignored like null results: all failing is '
        'INVALID, a failing provider plus [] is VALID empty', () async {
      final FoldingRangeService allFail = FoldingRangeService();
      final _FoldingProvider failing = _FoldingProvider(null, throwError: true);
      _registerDart(allFail, failing);
      expect(
        await allFail.provideFoldingRangesOrNull(controller: _controller()),
        isNull,
      );

      final FoldingRangeService failingPlusEmpty = FoldingRangeService();
      _registerDart(
        failingPlusEmpty,
        _FoldingProvider(null, throwError: true),
        priority: 10,
      );
      _registerDart(
        failingPlusEmpty,
        _FoldingProvider(const <MonacoFoldingRange>[]),
      );
      final List<MonacoFoldingRange>? ranges = await failingPlusEmpty
          .provideFoldingRangesOrNull(controller: _controller());
      expect(ranges, isNotNull);
      expect(ranges, isEmpty);
    });

    test(
      'no matching provider is INVALID (null) and queried zero times',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        final _FoldingProvider jsonProvider = _FoldingProvider(
          const <MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 1, endLine: 3),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: jsonProvider,
        );
        expect(
          await service.provideFoldingRangesOrNull(
            controller: _controller(languageId: 'dart'),
          ),
          isNull,
        );
        expect(jsonProvider.calls, 0);
      },
    );

    test('cancellation skips providers: pre-cancelled and mid-flight '
        'cancellation yield null when no array was collected', () async {
      final FoldingRangeService preCancelledService = FoldingRangeService();
      final _FoldingProvider unused = _FoldingProvider(
        const <MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ],
      );
      _registerDart(preCancelledService, unused);
      final CancellationTokenSource preCancelled = CancellationTokenSource()
        ..cancel();
      expect(
        await preCancelledService.provideFoldingRangesOrNull(
          controller: _controller(),
          token: preCancelled.token,
        ),
        isNull,
        reason:
            'upstream ignores a cancelled provider result before setting '
            'rangeData, so rangeData stays null',
      );
      expect(unused.calls, 0);

      final FoldingRangeService cancellingService = FoldingRangeService();
      final CancellationTokenSource source = CancellationTokenSource();
      // The cancelling provider must be *asked first*. Provider order now
      // comes from the candidate score (`_effectiveScore`): a default
      // registration scores the upstream selector score (10 for
      // `language('dart')`), which ties an explicit `priority: 10` and loses
      // only on registration order (later registration first), so the
      // explicit priority is raised above the selector score to keep this
      // fixture's order on the candidate path too.
      _registerDart(
        cancellingService,
        _FoldingProvider(const <MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 3, endLine: 4),
        ], onCall: (CancellationToken _) => source.cancel()),
        priority: 99,
      );
      final _FoldingProvider fallback = _FoldingProvider(
        const <MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 2),
        ],
      );
      _registerDart(cancellingService, fallback);
      expect(
        await cancellingService.provideFoldingRangesOrNull(
          controller: _controller(),
          token: source.token,
        ),
        isNull,
      );
      expect(fallback.calls, 0);
    });

    test(
      'an array collected before cancellation stays a valid result',
      () async {
        // Upstream `collectSyntaxRanges` only checks cancellation before
        // touching `rangeData`; an array that already initialised it survives,
        // and `compute` returns sanitized ranges (the candidate's later status
        // check reports CANCELED).
        final FoldingRangeService service = FoldingRangeService();
        final CancellationTokenSource source = CancellationTokenSource();
        _registerDart(
          service,
          _FoldingProvider(const <MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 2, endLine: 6),
          ]),
          priority: 10,
        );
        _registerDart(
          service,
          _FoldingProvider(const <MonacoFoldingRange>[
            MonacoFoldingRange(startLine: 1, endLine: 9),
          ], onCall: (CancellationToken _) => source.cancel()),
          priority: 5,
        );
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(
              controller: _controller(),
              token: source.token,
            );
        expect(ranges, isNotNull);
        expect(ranges, hasLength(1));
        expect(ranges!.single.startLine, 2);
        expect(ranges.single.endLine, 6);
      },
    );
  });

  group('StickyFoldingSource', () {
    test('absent is INVALID; present (even empty) is VALID: upstream '
        'isModelValid only rejects null', () {
      const StickyFoldingSource absent = StickyFoldingSource.absent();
      expect(absent.regions, isNull);
      expect(absent.isValid, isFalse);
      expect(absent.isPresent, isFalse);
      expect(absent.toString(), contains('absent'));

      const StickyFoldingSource empty = StickyFoldingSource.empty();
      expect(empty.regions, isEmpty);
      expect(empty.isValid, isTrue);
      expect(empty.isPresent, isTrue);

      const FoldingRegion region = FoldingRegion(startLine: 1, endLine: 4);
      const StickyFoldingSource present = StickyFoldingSource.present(
        <FoldingRegion>[region],
      );
      expect(present.regions, hasLength(1));
      expect(present.isValid, isTrue);
      expect(present.regions!.single, same(region));
      expect(present.toString(), contains('present(1)'));
    });

    test('an explicit empty host folding list is a present, valid empty '
        'source, not "no source"', () {
      final StickyFoldingSource folding = stickyFoldingSourceFromExplicitRanges(
        foldingRegions: const <FoldingRegion>[],
      );
      expect(
        folding.isPresent,
        isTrue,
        reason:
            'a host-supplied `foldingRegions: []` is a present source (the '
            'port counterpart of an empty provider result), VALID empty model',
      );
      expect(folding.regions, isEmpty);

      final StickyFoldingSource collapsed =
          stickyFoldingSourceFromExplicitRanges(
            collapsedRegions: const <FoldingRegion>[],
          );
      expect(collapsed.isPresent, isTrue);
      expect(collapsed.regions, isEmpty);

      // Neither list supplied -> absent (INVALID -> indentation).
      final StickyFoldingSource absent =
          stickyFoldingSourceFromExplicitRanges();
      expect(absent.isPresent, isFalse);
      expect(absent.regions, isNull);
    });

    test('host list selection matches the editor folding model', () {
      const List<FoldingRegion> folds = <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 3),
      ];
      const List<FoldingRegion> collapsed = <FoldingRegion>[
        FoldingRegion(startLine: 5, endLine: 8, isCollapsed: true),
      ];
      // Complete list wins while non-empty.
      expect(
        stickyFoldingSourceFromExplicitRanges(
          foldingRegions: folds,
          collapsedRegions: collapsed,
        ).regions,
        same(folds),
      );
      // When foldingRegions is empty, collapsedRegions is the region list.
      expect(
        stickyFoldingSourceFromExplicitRanges(
          foldingRegions: const <FoldingRegion>[],
          collapsedRegions: collapsed,
        ).regions,
        same(collapsed),
      );
      // Both supplied empty: still present (empty foldingRegions wins).
      final StickyFoldingSource bothEmpty =
          stickyFoldingSourceFromExplicitRanges(
            foldingRegions: const <FoldingRegion>[],
            collapsedRegions: const <FoldingRegion>[],
          );
      expect(bothEmpty.isPresent, isTrue);
      expect(bothEmpty.regions, isEmpty);
      // foldingRegions absent (null), collapsedRegions present.
      expect(
        stickyFoldingSourceFromExplicitRanges(
          collapsedRegions: const <FoldingRegion>[],
        ).isPresent,
        isTrue,
      );
    });
  });

  group('sticky folding provider source', () {
    test('all providers returning null computes an ABSENT source', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(null), priority: 10);
      _registerDart(service, _FoldingProvider(null));
      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      expect(source.isPresent, isFalse);
      expect(source.isValid, isFalse);
      expect(source.regions, isNull);
    });

    test('a provider returning [] computes a present EMPTY source', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(const <MonacoFoldingRange>[]));
      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      expect(source.isPresent, isTrue);
      expect(source.regions, isEmpty);
    });

    test('mixed null and [] providers compute a present empty source; a range '
        'provider stays present with kind preserved', () async {
      final FoldingRangeService mixed = FoldingRangeService();
      _registerDart(mixed, _FoldingProvider(null), priority: 10);
      _registerDart(mixed, _FoldingProvider(const <MonacoFoldingRange>[]));
      final StickyFoldingSource emptySource =
          await computeStickyFoldingProviderSource(
            service: mixed,
            controller: _controller(),
          );
      expect(emptySource.isPresent, isTrue);
      expect(emptySource.regions, isEmpty);

      final FoldingRangeService ranged = FoldingRangeService();
      _registerDart(ranged, _FoldingProvider(null), priority: 10);
      _registerDart(
        ranged,
        _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(
            startLine: 2,
            endLine: 8,
            kind: FoldingRangeKind.comment,
          ),
        ]),
      );
      final StickyFoldingSource presentSource =
          await computeStickyFoldingProviderSource(
            service: ranged,
            controller: _controller(),
          );
      expect(presentSource.isPresent, isTrue);
      expect(presentSource.regions, hasLength(1));
      expect(presentSource.regions!.single.startLine, 2);
      expect(presentSource.regions!.single.endLine, 8);
      expect(
        presentSource.regions!.single.kind,
        FoldingRegionKind.comment,
        reason: 'FoldingRangeKind maps onto the view-side FoldingRegionKind',
      );
    });

    test(
      'no matching provider computes an absent source without querying',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        final _FoldingProvider jsonProvider = _FoldingProvider(
          const <MonacoFoldingRange>[],
        );
        service.registry.register(
          selector: const LanguageSelector.language('json'),
          provider: jsonProvider,
        );
        final StickyFoldingSource source =
            await computeStickyFoldingProviderSource(
              service: service,
              controller: _controller(languageId: 'dart'),
            );
        expect(source.isPresent, isFalse);
        expect(jsonProvider.calls, 0);
      },
    );

    test('resolveStickyFoldingSource: explicit empty beats an all-null '
        'provider set; no source at all is absent', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(null));
      final StickyFoldingSource computed =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      expect(computed.isPresent, isFalse);

      // The explicit empty host list is present and wins: the sticky model is
      // a VALID empty folding model, not indentation.
      final StickyFoldingSource explicitEmpty = resolveStickyFoldingSource(
        languageId: 'dart',
        foldingRegions: const <FoldingRegion>[],
        foldingRangeService: service,
        providerSource: computed,
      );
      expect(explicitEmpty.isPresent, isTrue);
      expect(explicitEmpty.regions, isEmpty);

      // No explicit list + all-null providers -> absent (INVALID).
      final StickyFoldingSource allNull = resolveStickyFoldingSource(
        languageId: 'dart',
        foldingRangeService: service,
        providerSource: computed,
      );
      expect(allNull.isPresent, isFalse);

      // No explicit list, no matching provider (even with a stale present
      // providerSource) -> absent.
      final StickyFoldingSource stale = resolveStickyFoldingSource(
        languageId: 'dart',
        foldingRangeService: FoldingRangeService(),
        providerSource: const StickyFoldingSource.empty(),
      );
      expect(stale.isPresent, isFalse);

      // No explicit list and no service -> absent.
      expect(resolveStickyFoldingSource(languageId: 'dart').isPresent, isFalse);
    });

    test('resolveStickyFoldingSource: a matching provider with a present '
        '(even empty) computed source is present; explicit non-empty without '
        'a service is present', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(const <MonacoFoldingRange>[]));
      final StickyFoldingSource computed =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      final StickyFoldingSource withProvider = resolveStickyFoldingSource(
        languageId: 'dart',
        foldingRangeService: service,
        providerSource: computed,
      );
      expect(withProvider.isPresent, isTrue);
      expect(withProvider.regions, isEmpty);

      const List<FoldingRegion> folds = <FoldingRegion>[
        FoldingRegion(startLine: 1, endLine: 6),
      ];
      final StickyFoldingSource explicit = resolveStickyFoldingSource(
        languageId: 'dart',
        foldingRegions: folds,
      );
      expect(explicit.isPresent, isTrue);
      expect(explicit.regions, same(folds));
    });
  });

  // Upstream `StickyModelCandidateProvider.computeStickyModel`:
  // `isProviderValid()` and `isModelValid(providerModel)` (only rejects null
  // for folding providers). The chain keeps the first VALID candidate:
  //   * a null folding source is INVALID -> indentation;
  //   * an explicitly empty folding source is VALID empty -> chain stops;
  //   * a provider set where every provider returned null is INVALID ->
  //     indentation; mixed null + [] is VALID empty -> chain stops.
  group('folding candidate provider validity in the chain', () {
    StickyModelProvider chainFor({
      required StickyModelFromFoldingProvider folding,
      required void Function() onIndentation,
    }) => StickyModelProvider(
      defaultModel: 'outlineModel',
      folding: folding,
      indentation: StickyModelFromIndentationProvider(
        scopes: () {
          onIndentation();
          return const <StickyRange>[StickyRange(1, 9)];
        },
        versionId: () => 7,
        languageId: () => 'dart',
      ),
    );

    test(
      'a null regions source is INVALID and the chain tries indentation',
      () async {
        bool indentationCalled = false;
        final StickyModelFromFoldingProvider folding =
            StickyModelFromFoldingProvider(
              regions: () => null,
              versionId: () => 7,
              languageId: () => 'dart',
            );
        final StickyModel? model = await chainFor(
          folding: folding,
          onIndentation: () => indentationCalled = true,
        ).update(_newToken());
        expect(model, isNotNull);
        expect(
          model!.element!.children.single.range!.endLineNumber,
          10,
          reason: 'indentation scope [1, 9] -> sticky range end 9 + 1',
        );
        expect(indentationCalled, isTrue);
        expect(folding.stickyModel, isNull);
      },
    );

    test('an explicitly empty regions source is a VALID empty model and stops '
        'the chain before indentation', () async {
      bool indentationCalled = false;
      final StickyModelFromFoldingProvider folding =
          StickyModelFromFoldingProvider(
            regions: () => const <FoldingRegion>[],
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? model = await chainFor(
        folding: folding,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(model, isNotNull);
      expect(model!.element, isNotNull);
      expect(model.element!.children, isEmpty);
      expect(model.versionId, 7);
      expect(indentationCalled, isFalse);
      expect(folding.stickyModel, same(model));
    });

    test('fromSource mirrors the resolved StickyFoldingSource', () async {
      bool indentationCalled = false;
      final StickyModelFromFoldingProvider absent =
          StickyModelFromFoldingProvider.fromSource(
            source: () => const StickyFoldingSource.absent(),
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? fallback = await chainFor(
        folding: absent,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(fallback, isNotNull);
      expect(indentationCalled, isTrue);
      expect(absent.stickyModel, isNull);

      indentationCalled = false;
      final StickyModelFromFoldingProvider explicitEmpty =
          StickyModelFromFoldingProvider.fromSource(
            source: () => stickyFoldingSourceFromExplicitRanges(
              foldingRegions: const <FoldingRegion>[],
            ),
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? empty = await chainFor(
        folding: explicitEmpty,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(empty, isNotNull);
      expect(empty!.element!.children, isEmpty);
      expect(indentationCalled, isFalse);
    });

    test('buildModelFromSource builds the empty model for a present empty '
        'source and clears the previous model for an absent one', () {
      final StickyModelFromFoldingProvider provider =
          StickyModelFromFoldingProvider(
            regions: () => const <FoldingRegion>[],
            versionId: () => 3,
            languageId: () => 'dart',
          );
      final StickyModel? empty = provider.buildModelFromSource(
        const StickyFoldingSource.empty(),
      );
      expect(empty, isNotNull);
      expect(empty!.element!.children, isEmpty);
      expect(provider.stickyModel, same(empty));

      final StickyModel? absent = provider.buildModelFromSource(
        const StickyFoldingSource.absent(),
      );
      expect(absent, isNull);
      expect(
        provider.stickyModel,
        isNull,
        reason: 'upstream _invalid() clears the previous provider model',
      );

      final StickyModel? present = provider.buildModelFromSource(
        stickyFoldingSourceFromExplicitRanges(
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 4),
          ],
        ),
      );
      expect(present, isNotNull);
      expect(present!.element!.children.single.range!.endLineNumber, 5);
      expect(provider.stickyModel, same(present));
    });

    test(
      'the legacy isProviderValid hook is still evaluated before regions',
      () async {
        // Existing SemiCodeEditor wiring passes a bool and a non-null list; it
        // keeps compiling and behaving as before until rewired to a nullable
        // source. `false` -> INVALID even with a non-empty list.
        bool indentationCalled = false;
        final StickyModelFromFoldingProvider folding =
            StickyModelFromFoldingProvider(
              regions: () => const <FoldingRegion>[
                FoldingRegion(startLine: 1, endLine: 4),
              ],
              versionId: () => 7,
              languageId: () => 'dart',
              isProviderValid: () => false,
            );
        final StickyModel? model = await chainFor(
          folding: folding,
          onIndentation: () => indentationCalled = true,
        ).update(_newToken());
        expect(model, isNotNull);
        expect(indentationCalled, isTrue);
        expect(
          model!.element!.children.single.range!.startLineNumber,
          1,
          reason: 'the indentation provider, not the folding regions',
        );
        expect(folding.stickyModel, isNull);
      },
    );

    test('an all-null provider set resolves absent and falls through to '
        'indentation', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(null), priority: 10);
      _registerDart(service, _FoldingProvider(null));
      bool indentationCalled = false;
      // The source is async (provider query); resolve it once the way the
      // editor's folding refresh does, then feed it to the model provider.
      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      final StickyModelFromFoldingProvider connected =
          StickyModelFromFoldingProvider.fromSource(
            source: () => source,
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? model = await chainFor(
        folding: connected,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(model, isNotNull);
      expect(model!.element!.children.single.range!.endLineNumber, 10);
      expect(indentationCalled, isTrue);
      expect(connected.stickyModel, isNull);
    });

    test('mixed null + empty-array providers build the valid empty folding '
        'model and stop the chain', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(service, _FoldingProvider(null), priority: 10);
      _registerDart(service, _FoldingProvider(const <MonacoFoldingRange>[]));
      bool indentationCalled = false;
      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      final StickyModelFromFoldingProvider folding =
          StickyModelFromFoldingProvider.fromSource(
            source: () => source,
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? model = await chainFor(
        folding: folding,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(model, isNotNull);
      expect(model!.element!.children, isEmpty);
      expect(indentationCalled, isFalse);
      expect(folding.stickyModel, same(model));
    });

    test('a provider array of only impossible ranges is a VALID empty folding '
        'model and stops the chain', () async {
      final FoldingRangeService service = FoldingRangeService();
      _registerDart(
        service,
        _FoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 3, endLine: 2),
        ]),
      );
      bool indentationCalled = false;
      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(),
          );
      final StickyModelFromFoldingProvider folding =
          StickyModelFromFoldingProvider.fromSource(
            source: () => source,
            versionId: () => 7,
            languageId: () => 'dart',
          );
      final StickyModel? model = await chainFor(
        folding: folding,
        onIndentation: () => indentationCalled = true,
      ).update(_newToken());
      expect(model, isNotNull);
      expect(model!.element!.children, isEmpty);
      expect(indentationCalled, isFalse);
    });
  });
}
