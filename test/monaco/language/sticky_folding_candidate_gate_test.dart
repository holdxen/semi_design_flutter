// Candidate-driven validity gate for the sticky folding source.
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
// Before this change the port's gate asked `registry.hasProvidersFor
// (languageId)`, which cannot see a `scheme` / `globPattern` constraint: it
// kept a stale registration alive (language id matches, candidate does not)
// and dropped a path-scoped registration (candidate matches, language id
// does not). The tests marked "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_folding_source.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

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

MonacoEditorController _controller({String? documentUri}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: List<String>.generate(10, (int i) => 'line ${i + 1}').join('\n'),
    languageId: 'dart',
    documentUri: documentUri,
  );
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  group('computeStickyFoldingProviderSource scores the controller candidate', () {
    test(
      'RED-before: a glob-scoped provider matching the document URI is a '
      'present source even when it returns [] (folding.ts:78-81)',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        final _FoldingProvider glob = _FoldingProvider(
          const <MonacoFoldingRange>[],
        );
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );

        final StickyFoldingSource source =
            await computeStickyFoldingProviderSource(
              service: service,
              controller: _controller(documentUri: _matchingUri),
            );

        expect(glob.calls, 1);
        expect(source.isPresent, isTrue, reason: 'sanitizeRanges([]) is VALID');
        expect(source.regions, isEmpty);
        expect(source.isValid, isTrue);
      },
    );

    test(
      'a scheme-scoped provider that excludes the document URI leaves the '
      'source absent although the language id matches',
      () async {
        final FoldingRangeService service = FoldingRangeService();
        final _FoldingProvider stale = _FoldingProvider(
          <MonacoFoldingRange>[
            const MonacoFoldingRange(startLine: 1, endLine: 2),
          ],
        );
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'untitled',
          ),
          provider: stale,
        );

        final StickyFoldingSource source =
            await computeStickyFoldingProviderSource(
              service: service,
              controller: _controller(documentUri: _matchingUri),
            );

        expect(
          source.isPresent,
          isFalse,
          reason:
              '`ordered(model)` scores the `untitled` scheme filter 0 for a '
              'file: model, so no provider is selected '
              '(stickyScrollModelProvider.ts:403-405)',
        );
      },
    );

    test('a plain language provider still answers with a documentUri', () async {
      final FoldingRangeService service = FoldingRangeService();
      final _FoldingProvider language = _FoldingProvider(<MonacoFoldingRange>[
        const MonacoFoldingRange(startLine: 1, endLine: 2),
      ]);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: language,
      );

      final StickyFoldingSource source =
          await computeStickyFoldingProviderSource(
            service: service,
            controller: _controller(documentUri: _matchingUri),
          );

      expect(language.calls, 1);
      expect(source.isPresent, isTrue);
      expect(source.regions, hasLength(1));
    });
  });
}
