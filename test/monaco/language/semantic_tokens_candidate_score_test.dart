// Candidate-aware provider *scoring* on the semantic-token production paths.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languageFeatureRegistry.ts:171-179` —
//    `_updateScores(model)` builds
//    `new MatchCandidate(model.uri, model.getLanguageId(), notebookUri,
//    notebookType, recursive)` and scores every entry with
//    `score(entry.selector, candidate.uri, candidate.languageId,
//    shouldSynchronizeModel(model), candidate.notebookUri,
//    candidate.notebookType)` (`:189`); `:210-232` then orders by `_score`
//    desc, non-builtin first, later `_time` first;
//  * `src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts:
//    213` — `this._relevantProviders = new Set(this._provider.all(
//    this._model))` (the render driver's `_updateRelevantProviders`);
//  * `.../common/getSemanticTokens.ts:39-43` —
//    `getDocumentSemanticTokensProviders` = `registry.orderedGroups(model)`
//    first group, the selection `SemanticTokensService.provideTokensForModel`
//    mirrors.
//
// The candidate language is `model.getLanguageId()`
// (`languageFeatureRegistry.ts:178-179`): upstream never scores against
// `getLanguageIdAtPosition`, so a position/embedded language takes no part in
// provider selection.
//
// Dart target: `lib/src/monaco/language/semantic_tokens_rendering.dart`
// (`_updateRelevantProviders`, `requestTokens`) and
// `lib/src/monaco/language/semantic_tokens.dart`
// (`SemanticTokensService.provideTokensForModel`).
//
// These three tests need no `documentUri`, so they compile against the
// pre-change tree: the wildcard and score-group cases fail there
// (behavioural RED) while the plain-language regression case passes.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_token_styling.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_rendering.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const SemanticTokensLegend _legend = SemanticTokensLegend(
  tokenTypes: <String>['class'],
  tokenModifiers: <String>['declaration'],
);

/// A provider that records how often the production path consulted it.
class _RecordingProvider implements SemanticTokensProvider {
  _RecordingProvider({this.tokens});

  final SemanticTokens? tokens;
  int calls = 0;

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return tokens;
  }
}

SemanticTokens _classToken() => SemanticTokens(
  data: <SemanticToken>[
    const SemanticToken(line: 0, character: 0, length: 5, tokenType: 'class'),
  ],
  rawData: const <int>[0, 0, 5, 0, 0],
);

SemanticTokenStyling _styling() => SemanticTokenStyling(
  legend: _legend,
  rules: <SemanticTokenStyleRule>[
    SemanticTokenStyleRule.fromColorEntry('class', 0xFF00FF00),
  ],
);

void main() {
  late TextModel model;
  late SemanticTokensService service;
  SemanticTokenRendering? driver;

  /// Builds the driver under test from the already-populated [service].
  SemanticTokenRendering build(SemanticTokensService svc) {
    final SemanticTokenRendering created = SemanticTokenRendering(
      service: svc,
      model: model,
      languageId: 'dart',
      styling: _styling(),
    );
    driver = created;
    return created;
  }

  setUp(() {
    model = TextModel.createFromString('class A {}', languageId: 'dart');
    service = SemanticTokensService();
  });

  tearDown(() {
    driver?.dispose();
    driver = null;
    model.dispose();
  });

  group(
    'candidate scoring in the render driver (documentSemanticTokens.ts:213)',
    () {
      test('regression: a plain language-id provider still runs through the '
          'production path', () async {
        final _RecordingProvider provider = _RecordingProvider(
          tokens: _classToken(),
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );
        final SemanticTokenRendering active = build(service);

        await active.requestTokens();

        expect(provider.calls, 1);
        expect(active.hasCompleteSemanticTokens, isTrue);
        expect(active.lineTokensFor(1).single.startCharacter, 0);
      });

      test(
        "a wildcard language selector ('*') is selected — upstream scores it "
        '5 (`languageSelector.ts:54-57,91-92`)',
        () async {
          final _RecordingProvider provider = _RecordingProvider();
          service.registry.register(
            selector: const LanguageSelector.language('*'),
            provider: provider,
          );
          final SemanticTokenRendering active = build(service);

          await active.requestTokens();

          expect(
            provider.calls,
            1,
            reason:
                'the language-id-only `providersFor` compared the wildcard '
                'selector to the model language and dropped the provider; the '
                'candidate score gives it 5 and keeps it '
                '(`languageSelector.ts:54-57`)',
          );
        },
      );

      test('only the highest score group is consulted by the production fetch '
          '(getSemanticTokens.ts:39-43 `orderedGroups(model)[0]`)', () async {
        final _RecordingProvider lowerScore = _RecordingProvider(
          tokens: _classToken(),
        );
        final _RecordingProvider topScore = _RecordingProvider();
        service.registry.register(
          selector: const LanguageSelector.language('*'), // score 5
          provider: lowerScore,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'), // score 10
          provider: topScore,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: 'class A {}',
          languageId: 'dart',
        );
        addTearDown(controller.dispose);

        final SemanticTokens? tokens = await service.provideTokens(
          controller: controller,
        );

        expect(
          tokens,
          isNull,
          reason:
              'the top group answered null, so nothing below it is '
              'consulted',
        );
        expect(topScore.calls, 1);
        expect(
          lowerScore.calls,
          0,
          reason:
              'the language-id-only `highestPriorityGroupFor` grouped by '
              'registration priority (both 0 here) and consulted both; the '
              'candidate path groups by selector score',
        );
      });
    },
  );

  group('candidate language is the model language id', () {
    test('a provider registered for another language is never selected '
        '(upstream scores `model.getLanguageId()`, `languageFeatureRegistry'
        '.ts:178-179`, never `getLanguageIdAtPosition`)', () async {
      final _RecordingProvider javascript = _RecordingProvider();
      final _RecordingProvider dart = _RecordingProvider(tokens: _classToken());
      service.registry.register(
        selector: const LanguageSelector.language('javascript'),
        provider: javascript,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: dart,
      );
      final SemanticTokenRendering active = build(service);

      await active.requestTokens();

      expect(dart.calls, 1);
      expect(javascript.calls, 0);
    });
  });
}
