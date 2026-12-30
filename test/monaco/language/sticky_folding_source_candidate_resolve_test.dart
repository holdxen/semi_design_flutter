// Candidate-driven `resolveStickyFoldingSource` selection (the optional
// `candidate` parameter).
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollModelProvider.ts:402-408`
//    (`StickyModelFromCandidateSyntaxFoldingProvider._updateProvider`):
//    `const selectedProviders = FoldingController.getFoldingRangeProviders(
//    this._languageFeaturesService, editor.getModel()); if
//    (selectedProviders.length === 0) { return; }` — no `SyntaxRangeProvider`
//    is installed, so `createModelFromProvider` (`:414-416`) yields `null` and
//    `isModelValid(null)` makes the candidate INVALID (the port's
//    [StickyFoldingSource.absent]);
//  * `src/vs/editor/contrib/folding/browser/folding.ts:78-81`
//    (`FoldingController.getFoldingRangeProviders`) is
//    `languageFeaturesService.foldingRangeProvider.ordered(model)` — the
//    *model*-scored walk, not a language-id lookup;
//  * `src/vs/editor/common/languageFeatureRegistry.ts:92-94`
//    (`has(model)` = `all(model).length > 0`) and `:171-189`
//    (`_updateScores`: `score(selector, model.uri, model.getLanguageId(),
//    shouldSynchronizeModel(model), …)`), `:210-232`
//    (`_compareByScoreAndTime`);
//  * `src/vs/editor/common/languages/languageSelector.ts:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// Before this change the resolver only accepted a language id and asked
// `registry.hasProvidersFor(languageId)`, which cannot see a `scheme` /
// `globPattern` constraint: it kept a stale registration alive (language id
// matches, candidate does not). The new `candidate` parameter is the port
// counterpart of that upstream model-scored walk; `candidate == null` keeps
// the previous language-id arm for existing callers.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_folding_source.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

class _FoldingProvider implements FoldingRangeProvider {
  _FoldingProvider(this.ranges);

  final List<MonacoFoldingRange>? ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return ranges;
  }
}

const String _matchingUri = 'file:///work/lib/main.dart';

const List<FoldingRegion> _regions = <FoldingRegion>[
  FoldingRegion(startLine: 1, endLine: 3),
];

void main() {
  group('resolveStickyFoldingSource with a candidate', () {
    test(
      'RED-semantics: a stale provider source is dropped when the candidate '
      'does not match',
      () async {
        // The registration matches the language id (`dart`) but not the
        // candidate's `file:` URI, so upstream `ordered(model)` selects
        // nothing and the stored source must not keep the candidate valid.
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: _FoldingProvider(const <MonacoFoldingRange>[]),
        );

        final StickyFoldingSource source = resolveStickyFoldingSource(
          languageId: 'dart',
          foldingRangeService: service,
          providerSource: StickyFoldingSource.present(_regions),
          candidate: LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _matchingUri,
          ),
        );

        expect(
          source.isPresent,
          isFalse,
          reason: 'a stale result from a non-matching registration is INVALID',
        );
      },
    );

    test(
      'a matching candidate keeps the provider source (present even for [])',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FoldingProvider(const <MonacoFoldingRange>[]),
        );

        final StickyFoldingSource source = resolveStickyFoldingSource(
          languageId: 'dart',
          foldingRangeService: service,
          providerSource: const StickyFoldingSource.present(
            <FoldingRegion>[],
          ),
          candidate: LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _matchingUri,
          ),
        );

        expect(source.isPresent, isTrue);
        expect(source.regions, isEmpty);
        expect(source.isValid, isTrue);
      },
    );

    test(
      'explicit host ranges still win when the candidate does not match',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: _FoldingProvider(const <MonacoFoldingRange>[]),
        );

        final StickyFoldingSource source = resolveStickyFoldingSource(
          languageId: 'dart',
          foldingRegions: _regions,
          foldingRangeService: service,
          providerSource: const StickyFoldingSource.absent(),
          candidate: LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _matchingUri,
          ),
        );

        expect(source.isPresent, isTrue);
        expect(source.regions, _regions);
      },
    );

    test(
      'the legacy candidate == null path keeps the language-id walk',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: _FoldingProvider(const <MonacoFoldingRange>[]),
        );

        // Without a candidate the registration still matches by language id,
        // so the stored source is kept (the previous behaviour).
        final StickyFoldingSource legacy = resolveStickyFoldingSource(
          languageId: 'dart',
          foldingRangeService: service,
          providerSource: StickyFoldingSource.present(_regions),
        );
        expect(legacy.isPresent, isTrue);
        expect(legacy.regions, _regions);

        // A glob-only registration never matches a language id, so the legacy
        // arm reports "no provider" exactly as before.
        final FoldingRangeService globService = FoldingRangeService();
        globService.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: _FoldingProvider(const <MonacoFoldingRange>[]),
        );
        final StickyFoldingSource legacyGlob = resolveStickyFoldingSource(
          languageId: 'dart',
          foldingRangeService: globService,
          providerSource: StickyFoldingSource.present(_regions),
        );
        expect(legacyGlob.isPresent, isFalse);

        // `computeStickyFoldingProviderSource` keeps the legacy walk too when
        // it is called without a controller candidate (the helper takes the
        // controller, so this pins `resolveStickyFoldingSource` only).
        expect(
          globService.registry.hasProvidersFor('dart'),
          isFalse,
        );
        expect(
          globService.registry.hasProvidersForCandidate(
            LanguageFeatureCandidate.forDocument(
              languageId: 'dart',
              documentUri: _matchingUri,
            ),
          ),
          isTrue,
        );
      },
    );
  });
}
