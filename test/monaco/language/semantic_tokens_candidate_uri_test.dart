// Candidate-URI driven provider lookup on the semantic-token production
// paths: glob / relative-pattern / `scheme` selectors, and the
// `shouldSynchronizeModel` half of the upstream candidate.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languageFeatureRegistry.ts:171-189` — the
//    candidate is `new MatchCandidate(model.uri, model.getLanguageId(), …)`
//    scored with `score(selector, candidate.uri, candidate.languageId,
//    shouldSynchronizeModel(model), …)`;
//  * `src/vs/editor/common/model.ts:1629-1633` — `shouldSynchronizeModel`
//    is `!model.isTooLargeForSyncing() && !model.isForSimpleWidget`;
//  * `src/vs/editor/common/languages.ts` / `languageSelector.ts:66-68` —
//    an unsynchronized candidate scores 0 unless the filter sets
//    `hasAccessToAllModels`;
//  * `languageSelector.ts:78-86` (`scheme`), `:108-126` (`pattern` glob /
//    `IRelativePattern` matched against `candidateUri.fsPath`).
//
// The port has no `model.uri`: `TextModel`/`Document` carry no URI, so the
// candidate's URI is the host's `documentUri`
// (`MonacoEditorController.documentUri`), threaded into the driver as
// `SemanticTokenRendering.documentUri`. With no host URI the candidate URI is
// null and every `scheme` / `pattern` / `globPattern` selector scores 0 —
// only language/notebook-only selectors still match.
//
// Dart target: `lib/src/monaco/language/semantic_tokens_rendering.dart`.
//
// These tests pass `documentUri:`, which the pre-change
// `SemanticTokenRendering` constructor does not accept, so the whole file is
// RED (compile error) before the change.
import 'package:flutter_test/flutter_test.dart';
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

const String _documentUri = 'file:///work/lib/main.dart';

class _RecordingProvider implements SemanticTokensProvider {
  int calls = 0;

  @override
  SemanticTokensLegend get legend => _legend;

  @override
  Future<SemanticTokens?> provideDocumentSemanticTokens(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return null;
  }
}

void main() {
  late TextModel model;
  late SemanticTokensService service;
  SemanticTokenRendering? driver;

  SemanticTokenRendering build({String? documentUri}) {
    final SemanticTokenRendering created = SemanticTokenRendering(
      service: service,
      model: model,
      languageId: 'dart',
      documentUri: documentUri,
      styling: SemanticTokenStyling(legend: _legend),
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

  group('glob selectors score against the candidate URI', () {
    test('a glob matching documentUri is selected', () async {
      final _RecordingProvider provider = _RecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: provider,
      );
      final SemanticTokenRendering active = build(documentUri: _documentUri);

      await active.requestTokens();

      expect(provider.calls, 1);
    });

    test('a glob that does not match documentUri is skipped', () async {
      final _RecordingProvider provider = _RecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/other.dart'),
        provider: provider,
      );
      final SemanticTokenRendering active = build(documentUri: _documentUri);

      await active.requestTokens();

      expect(provider.calls, 0);
      expect(active.hasCompleteSemanticTokens, isFalse);
    });

    test(
      'a glob selector is skipped when the host supplied no documentUri',
      () async {
        final _RecordingProvider provider = _RecordingProvider();
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: provider,
        );
        final SemanticTokenRendering active = build();

        await active.requestTokens();

        expect(provider.calls, 0);
      },
    );
  });

  group('relative-pattern selectors score against the candidate URI', () {
    test('a relative pattern matching documentUri is selected', () async {
      final _RecordingProvider provider = _RecordingProvider();
      service.registry.register(
        selector: LanguageSelector.relativePattern(
          base: '/work/lib',
          pattern: '*.dart',
        ),
        provider: provider,
      );
      final SemanticTokenRendering active = build(documentUri: _documentUri);

      await active.requestTokens();

      expect(provider.calls, 1);
    });

    test(
      'a relative pattern that does not match documentUri is skipped',
      () async {
        final _RecordingProvider provider = _RecordingProvider();
        service.registry.register(
          selector: LanguageSelector.relativePattern(
            base: '/other/dir',
            pattern: '*.dart',
          ),
          provider: provider,
        );
        final SemanticTokenRendering active = build(documentUri: _documentUri);

        await active.requestTokens();

        expect(provider.calls, 0);
      },
    );
  });

  group('scheme selectors score against the candidate URI', () {
    test(
      'a scheme-only selector is selected when documentUri is present',
      () async {
        final _RecordingProvider provider = _RecordingProvider();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: provider,
        );
        final SemanticTokenRendering active = build(documentUri: _documentUri);

        await active.requestTokens();

        expect(provider.calls, 1);
      },
    );

    test(
      'a scheme-only selector is skipped when the host supplied no URI',
      () async {
        final _RecordingProvider provider = _RecordingProvider();
        service.registry.register(
          selector: const LanguageSelector.filter(scheme: 'file'),
          provider: provider,
        );
        final SemanticTokenRendering active = build();

        await active.requestTokens();

        expect(provider.calls, 0);
      },
    );
  });

  group('regression: plain language-id selectors keep working', () {
    test('a language-id provider runs next to a URI-scoped one', () async {
      final _RecordingProvider byLanguage = _RecordingProvider();
      final _RecordingProvider byGlob = _RecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: byLanguage,
      );
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: byGlob,
      );
      final SemanticTokenRendering active = build(documentUri: _documentUri);

      await active.requestTokens();

      expect(byLanguage.calls, 1, reason: 'the language-id path is unchanged');
      expect(byGlob.calls, 1);
    });
  });

  group('shouldSynchronizeModel (model.ts:1629-1633)', () {
    test('forDocument derives the URI and the synchronized flag', () {
      final LanguageFeatureCandidate synced =
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _documentUri,
            modelValueLength: kModelSyncLimit,
          );
      expect(synced.uri, Uri.parse(_documentUri));
      expect(synced.isSynchronized, isTrue);

      final LanguageFeatureCandidate tooLarge =
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _documentUri,
            modelValueLength: kModelSyncLimit + 1,
          );
      expect(tooLarge.isSynchronized, isFalse);

      expect(
        LanguageFeatureCandidate.forDocument(
          languageId: 'dart',
          documentUri: null,
        ).uri,
        isNull,
        reason:
            'no host URI -> null candidate URI (the port Document has '
            'none of its own)',
      );
      expect(
        LanguageFeatureCandidate.forDocument(languageId: 'dart').isSynchronized,
        isTrue,
        reason: 'no model to measure -> synchronized',
      );
    });

    test('an unsynchronized candidate drops ordinary providers', () {
      final _RecordingProvider provider = _RecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );
      final LanguageFeatureRegistry<SemanticTokensProvider> registry =
          service.registry;

      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _documentUri,
            modelValueLength: kModelSyncLimit + 1,
          ),
        ),
        isEmpty,
      );
      expect(
        registry.providersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _documentUri,
            modelValueLength: kModelSyncLimit,
          ),
        ),
        hasLength(1),
      );
    });

    test('hasAccessToAllModels keeps a provider on an unsynchronized '
        'candidate (`languageSelector.ts:66-68`)', () {
      final _RecordingProvider provider = _RecordingProvider();
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          hasAccessToAllModels: true,
        ),
        provider: provider,
      );

      expect(
        service.registry.providersForCandidate(
          LanguageFeatureCandidate.forDocument(
            languageId: 'dart',
            documentUri: _documentUri,
            modelValueLength: kModelSyncLimit + 1,
          ),
        ),
        hasLength(1),
      );
    });
  });
}
