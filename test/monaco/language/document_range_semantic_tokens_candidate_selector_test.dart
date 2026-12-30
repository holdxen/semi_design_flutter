// Candidate-driven provider selection on the document-range semantic-tokens
// production path.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/contrib/semanticTokens/common/getSemanticTokens.ts:96-98`
//    — `hasDocumentRangeSemanticTokensProvider` is `providers.has(model)`;
//  * `getSemanticTokens.ts:100-103` —
//    `getDocumentRangeSemanticTokensProviders` is
//    `providers.orderedGroups(model)` → `groups[0]`;
//  * `getSemanticTokens.ts:156-192` — `getDocumentRangeSemanticTokens`
//    queries exactly that top group (`Promise.all`, first non-null wins);
//  * `getSemanticTokens.ts:200-227` — `_provideDocumentRangeSemanticTokensLegend`
//    reads its providers through the same function;
//  * `viewportSemanticTokens.ts:64` — `for (const provider of this._provider.all(model))`;
//  * `languageFeatureRegistry.ts:171-189` — the candidate is
//    `new MatchCandidate(model.uri, model.getLanguageId(), …)` scored with
//    `shouldSynchronizeModel(model)`;
//  * `languageSelector.ts:66-68` (sync gate), `:78-86` (`scheme`),
//    `:108-126` (glob / `IRelativePattern`).
//
// The port's `Document` has no URI of its own, so the model-level entry point
// takes the host's `documentUri` (the same stand-in
// `MonacoEditorController.documentUri` provides) and the controller-level
// entries read it off the controller. Before this change the service
// selected with `topPriorityProvidersFor(languageId)` /
// `hasProvidersFor(languageId)`, whose `LanguageSelector.matches` only ever
// sees the language id — the tests marked "RED-before" fail on that baseline.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart'
    show SemanticToken, SemanticTokens, SemanticTokensLegend;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _matchingUri = 'file:///work/lib/main.dart';

final Range _range = Range(1, 1, 1, 6);

class _Provider implements DocumentRangeSemanticTokensProvider {
  _Provider(this.name);

  final String name;
  int calls = 0;

  @override
  SemanticTokensLegend get legend =>
      SemanticTokensLegend(tokenTypes: <String>[name]);

  @override
  Future<SemanticTokens?> provideDocumentRangeSemanticTokens(
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    calls++;
    return SemanticTokens(
      data: <SemanticToken>[
        const SemanticToken(
          line: 0,
          character: 0,
          length: 3,
          tokenType: 'token',
        ),
      ],
    );
  }
}

MonacoEditorController _controller({String? documentUri}) =>
    MonacoEditorController(
      text: 'abcdef',
      languageId: 'dart',
      documentUri: documentUri,
    );

void main() {
  late DocumentRangeSemanticTokensService service;
  late Document model;

  setUp(() {
    service = DocumentRangeSemanticTokensService();
    model = Document.create('abcdef');
  });

  tearDown(() {
    model.dispose();
  });

  group(
    'glob / relative-pattern / scheme selectors score on the range path',
    () {
      test(
        'a glob-scoped provider answers when it matches the document URI',
        () async {
          // RED-before: `topPriorityProvidersFor(languageId)` never selects a
          // glob filter, so `provideResultForModel` returns null.
          final _Provider glob = _Provider('glob');
          service.registry.register(
            selector: const LanguageSelector.globPattern('**/main.dart'),
            provider: glob,
          );
          final DocumentRangeSemanticTokensResult? result = await service
              .provideResultForModel(
                model: model,
                languageId: 'dart',
                documentUri: _matchingUri,
                range: _range,
              );
          expect(glob.calls, 1);
          expect(result, isNotNull);
          expect(result!.provider, same(glob));
        },
      );

      test('a non-matching glob provider is not asked while the language provider still answers', () async {
        // RED-before: the legacy path asks the glob provider anyway.
        final _Provider glob = _Provider('glob');
        final _Provider language = _Provider('language');
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        final DocumentRangeSemanticTokensResult? result = await service
            .provideResultForModel(
              model: model,
              languageId: 'dart',
              documentUri: 'file:///work/lib/other.txt',
              range: _range,
            );
        expect(glob.calls, 0);
        expect(language.calls, 1);
        expect(result!.provider, same(language));
      });

      test(
        'a relative-pattern provider answers only for its base directory',
        () async {
          final _Provider matching = _Provider('relative-match');
          final _Provider other = _Provider('relative-other');
          service.registry.register(
            selector: LanguageSelector.relativePattern(
              base: '/work/lib',
              pattern: '*.dart',
            ),
            provider: matching,
          );
          service.registry.register(
            selector: LanguageSelector.relativePattern(
              base: '/work/test',
              pattern: '*.dart',
            ),
            provider: other,
          );
          final DocumentRangeSemanticTokensResult? result = await service
              .provideResultForModel(
                model: model,
                languageId: 'dart',
                documentUri: _matchingUri,
                range: _range,
              );
          expect(matching.calls, 1);
          expect(other.calls, 0);
          expect(result!.provider, same(matching));
        },
      );

      test(
        'a scheme filter that does not match the document is not asked',
        () async {
          // RED-before: the legacy `matches` ignores `scheme`.
          final _Provider untitled = _Provider('untitled-only');
          service.registry.register(
            selector: const LanguageSelector.filter(
              language: 'dart',
              scheme: 'untitled',
            ),
            provider: untitled,
          );
          final DocumentRangeSemanticTokensResult? result = await service
              .provideResultForModel(
                model: model,
                languageId: 'dart',
                documentUri: _matchingUri,
                range: _range,
              );
          expect(untitled.calls, 0);
          expect(result, isNull);
        },
      );

      test('a scheme filter matching the document scheme is asked', () async {
        final _Provider file = _Provider('file-scheme');
        service.registry.register(
          selector: const LanguageSelector.filter(
            language: 'dart',
            scheme: 'file',
          ),
          provider: file,
        );
        final DocumentRangeSemanticTokensResult? result = await service
            .provideResultForModel(
              model: model,
              languageId: 'dart',
              documentUri: _matchingUri,
              range: _range,
            );
        expect(file.calls, 1);
        expect(result!.provider, same(file));
      });
    },
  );

  group('documentUri absence and plain-language regression', () {
    test('without a host documentUri only language selectors match', () async {
      final _Provider glob = _Provider('glob');
      final _Provider language = _Provider('language');
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: language,
      );
      final DocumentRangeSemanticTokensResult? result = await service
          .provideResultForModel(
            model: model,
            languageId: 'dart',
            range: _range,
          );
      expect(glob.calls, 0);
      expect(language.calls, 1);
      expect(result!.provider, same(language));
    });

    test(
      'a plain language provider still answers when a documentUri is present',
      () async {
        final _Provider language = _Provider('language');
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: language,
        );
        final DocumentRangeSemanticTokensResult? result = await service
            .provideResultForModel(
              model: model,
              languageId: 'dart',
              documentUri: _matchingUri,
              range: _range,
            );
        expect(language.calls, 1);
        expect(result!.provider, same(language));
      },
    );
  });

  group('legend and has gates follow the candidate (getSemanticTokens.ts:96-103,200-227)', () {
    test(
      'legendFor scores the glob provider against the controller documentUri',
      () async {
        // RED-before: `legendFor` used `topPriorityProvidersFor(languageId)`,
        // which cannot see a glob filter, so it returned null even with a URI.
        final _Provider glob = _Provider('glob');
        service.registry.register(
          selector: const LanguageSelector.globPattern('**/main.dart'),
          provider: glob,
        );
        final MonacoEditorController withUri = _controller(
          documentUri: _matchingUri,
        );
        expect(service.legendFor(controller: withUri)!.tokenTypes, <String>[
          'glob',
        ]);
        withUri.dispose();

        final MonacoEditorController withoutUri = _controller();
        expect(service.legendFor(controller: withoutUri), isNull);
        withoutUri.dispose();
      },
    );

    test('hasProvidersForCandidate mirrors has(model) while the language-id gate stays legacy', () async {
      final _Provider glob = _Provider('glob');
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/main.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _matchingUri,
      );
      expect(
        service.hasProvidersForCandidate(controller.languageFeatureCandidate),
        isTrue,
        reason: 'upstream `providers.has(model)` scores the model candidate',
      );
      expect(
        service.hasProvidersFor(controller.languageId),
        isFalse,
        reason: 'the retained legacy language-id API cannot see a glob filter',
      );
      final MonacoEditorController withoutUri = _controller();
      expect(
        service.hasProvidersForCandidate(withoutUri.languageFeatureCandidate),
        isFalse,
      );
      controller.dispose();
      withoutUri.dispose();
    });
  });

  group('candidate ordering inside the top group', () {
    test(
      'equal-score providers keep the later-registration-first visit order',
      () async {
        final _Provider first = _Provider('first');
        final _Provider second = _Provider('second');
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: first,
        );
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: second,
        );
        final DocumentRangeSemanticTokensResult? result = await service
            .provideResultForModel(
              model: model,
              languageId: 'dart',
              documentUri: _matchingUri,
              range: _range,
            );
        expect(first.calls, 1);
        expect(second.calls, 1);
        expect(
          result!.provider,
          same(second),
          reason: 'the top group is visited in `_compareByScoreAndTime` order',
        );
      },
    );

    test('an explicit priority below the selector score ranks after a default registration', () async {
      // `_effectiveScore`: a default registration scores the upstream
      // selector score (10 for an exact `language`), an explicit
      // `priority: 5` stays 5 — so the default provider wins the visit on
      // the candidate path. RED-before: the legacy path visits 5 first.
      final _Provider explicit = _Provider('priority-5');
      final _Provider fallback = _Provider('default');
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: explicit,
        priority: 5,
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fallback,
      );
      final DocumentRangeSemanticTokensResult? result = await service
          .provideResultForModel(
            model: model,
            languageId: 'dart',
            documentUri: _matchingUri,
            range: _range,
          );
      expect(result!.provider, same(fallback));
    });
  });
}
