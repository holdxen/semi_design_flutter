// Capability-bridge tests for the LSP semantic-tokens adapter.
//
// Upstream: VS Code `bfbf12b35b9`
//  * `src/vs/editor/common/languages.ts:2558` —
//    `DocumentSemanticTokensProvider` optional members `onDidChange`,
//    `provideDocumentSemanticTokens(model, lastResultId, token)` and
//    `releaseDocumentSemanticTokens(resultId)`;
//  * `src/vs/workbench/api/common/extHostLanguageFeatures.ts` —
//    `DocumentSemanticTokensAdapter.releaseDocumentSemanticColoring` drops
//    `_previousResults.delete(resultId)`, i.e. the next request is full;
//  * `src/vs/editor/contrib/semanticTokens/test/browser/getSemanticTokens.test.ts`
//    and `tokenizationTextModelPart`'s "provider === lastProvider ? lastResultId
//    : null" handshake.
//  * `src/vs/editor/common/languages.ts:2542-2545` — `SemanticTokens` is
//    `{ resultId?: string; data: Uint32Array }`; Monaco `editor.api.d.ts:8582-
//    8585` and Monaco's LSP client (`monaco-lsp-client/src/adapters/
//    languageFeatures/LspSemanticTokensFeature.ts:86-118`) return both fields.
//    `documentSemanticTokens.ts:253,334-406,437-443` stores the response's
//    `resultId` and passes it to `releaseDocumentSemanticTokens` on disposal.
//
// Dart target: `lib/src/monaco/lsp/features/lsp_extended_providers.dart`
// (`LspSemanticTokensProvider`) exposing
// `SemanticTokensDeltaProvider` / `DocumentRangeSemanticTokensChangeNotifier`
// as pure bridges over the existing LSP request path.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/document_range_semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

void main() {
  group('LSP semantic-token capability bridge', () {
    test('the adapter exposes the optional delta and notifier interfaces', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;
      // `languages.ts:2558`: the three members are optional upstream, so the
      // port models them as capability interfaces. The adapter now satisfies
      // both; the range provider's `onDidChange` is the same member.
      expect(provider, isA<SemanticTokensDeltaProvider>());
      expect(provider, isA<DocumentRangeSemanticTokensChangeNotifier>());
      expect(provider.onDidChange, isNotNull);
      // The bridge does not change the capability gates.
      expect(provider.supportsFull, isTrue);
      expect(provider.supportsDelta, isTrue);
      expect(provider.supportsRange, isTrue);
    });

    test('provideDocumentSemanticTokensWithResultId forwards to the full path', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;

      // No cached result yet and an arbitrary `lastResultId`: the adapter ignores
      // the argument (it caches per document) and sends a full request.
      final Object? result = await provider
          .provideDocumentSemanticTokensWithResultId(
            f.document,
            'result-id-from-another-rendering',
            liveToken(),
          );
      expect(result, isA<SemanticTokens>());
      final SemanticTokens tokens = result! as SemanticTokens;
      expect(tokens.data, hasLength(3));
      // Upstream `SemanticTokens` is `{ resultId?: string; data: Uint32Array }`
      // (`languages.ts:2542-2545`; Monaco `editor.api.d.ts:8582-8585`) and
      // Monaco's LSP client returns `{ resultId, data }` unchanged for full and
      // delta results (`LspSemanticTokensFeature.ts:86-118`). The projection
      // keeps both fields instead of dropping them.
      expect(tokens.resultId, 'tokens-1');
      expect(tokens.rawData, <int>[
        0,
        0,
        4,
        0,
        0,
        0,
        5,
        5,
        4,
        1,
        1,
        2,
        2,
        7,
        0,
      ]);
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(1),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        isEmpty,
      );
    });

    test(
      'through SemanticTokensService the delta bridge keeps one request per update',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final LspSemanticTokensProvider provider = f.features.semanticTokens;
        final SemanticTokensService service = SemanticTokensService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: provider,
        );

        final SemanticTokens? first = await service.provideTokensForModel(
          model: f.document,
          languageId: 'dart',
        );
        expect(first, isNotNull);
        expect(first!.data, hasLength(3));
        expect(service.lastProvider, same(provider));
        // The service records the response's `resultId`
        // (`_currentDocumentResponse.resultId`, `documentSemanticTokens.ts:
        // 253,406`); the adapter's own per-document cache still decides which
        // protocol request the next call sends.
        expect(first.resultId, 'tokens-1');
        expect(service.lastResultId, 'tokens-1');
        expect(first.rawData, hasLength(15));
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(1),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          isEmpty,
        );

        // The service passes `lastResultId` only to the provider that produced
        // the previous response; the adapter then uses its own per-document
        // cache and sends a delta instead of a second full request.
        final SemanticTokens? second = await service.provideTokensForModel(
          model: f.document,
          languageId: 'dart',
        );
        expect(second, isNotNull);
        expect(second!.data, hasLength(3));
        // The delta response's `resultId` replaces the previous one, and the
        // projected `rawData` is the merged flat array.
        expect(second.resultId, 'tokens-2');
        expect(service.lastResultId, 'tokens-2');
        expect(second.rawData, <int>[
          0,
          0,
          4,
          0,
          0,
          0,
          5,
          5,
          4,
          1,
          1,
          2,
          2,
          9,
          0,
        ]);
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(1),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(1),
        );

        // An unknown (or null) resultId releases nothing — upstream's
        // `_previousResults.delete(id)` of a missing entry — so the cache
        // survives and the next request is still a delta.
        provider.releaseDocumentSemanticTokens('unknown-result-id');
        provider.releaseDocumentSemanticTokens(null);
        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(1),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(2),
        );
      },
    );

    test('releaseLastResult hands the projected LSP resultId to the adapter, '
        'so the next request is a full one', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );

      final SemanticTokens? first = await service.provideTokensForModel(
        model: f.document,
        languageId: 'dart',
      );
      expect(first!.resultId, 'tokens-1');
      expect(service.lastResultId, 'tokens-1');

      final SemanticTokens? second = await service.provideTokensForModel(
        model: f.document,
        languageId: 'dart',
      );
      expect(second!.resultId, 'tokens-2');
      expect(service.lastResultId, 'tokens-2');
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(1),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        hasLength(1),
      );

      // `ModelSemanticColoring` disposes the previous `SemanticTokensResponse`
      // via `provider.releaseDocumentSemanticTokens(this.resultId)`
      // (`documentSemanticTokens.ts:437-443`), which drops the provider's
      // cached result (`extHostLanguageFeatures.ts:1063-1065`) so the next
      // request is full. Before the projection carried `resultId` this call
      // passed null and the adapter kept its cache (still deltas).
      service.releaseLastResult();
      expect(service.lastResultId, isNull);
      expect(service.lastProvider, isNull);

      final SemanticTokens? afterRelease = await service.provideTokensForModel(
        model: f.document,
        languageId: 'dart',
      );
      expect(afterRelease, isNotNull);
      expect(afterRelease!.resultId, 'tokens-1');
      expect(service.lastResultId, 'tokens-1');
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(2),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        hasLength(1),
      );
      // The second full request is sent with only `textDocument` (no
      // `previousResultId`), confirming the delta cache was really released.
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full').last.paramsMap,
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
        },
      );
    });

    test(
      'releaseDocumentSemanticTokens drops the cached result, forcing a full request',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final LspSemanticTokensProvider provider = f.features.semanticTokens;

        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(1),
        );
        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(1),
        );

        // Upstream's release only forgets the previous result; it sends nothing.
        provider.releaseDocumentSemanticTokens('tokens-2');
        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(2),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(1),
        );

        // The cache now holds the full response again (`resultId` = tokens-1).
        // Releasing an unknown/null id deletes nothing, so the next request is
        // still a delta and no extra full request is sent.
        provider.releaseDocumentSemanticTokens('unknown-result-id');
        provider.releaseDocumentSemanticTokens(null);
        await provider.provideDocumentSemanticTokens(f.document, liveToken());
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full'),
          hasLength(2),
        );
        expect(
          f.server.requestsFor('textDocument/semanticTokens/full/delta'),
          hasLength(2),
        );
      },
    );

    test('a server response without resultId leaves service.lastResultId null '
        'and keeps the next request full', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;
      // LSP `SemanticTokens.resultId` is optional
      // (`monaco-lsp-client/src/types.ts:1399-1411`); omitting it disables
      // delta requests for the next call.
      f.server.registerRequestHandler(
        'textDocument/semanticTokens/full',
        (JsonRpcRequest _) => <String, Object?>{
          'data': <int>[0, 0, 4, 0, 0],
        },
      );
      final SemanticTokensService service = SemanticTokensService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: provider,
      );

      final SemanticTokens? first = await service.provideTokensForModel(
        model: f.document,
        languageId: 'dart',
      );
      expect(first, isNotNull);
      expect(first!.resultId, isNull);
      expect(first.rawData, <int>[0, 0, 4, 0, 0]);
      expect(service.lastProvider, same(provider));
      expect(service.lastResultId, isNull);

      final SemanticTokens? second = await service.provideTokensForModel(
        model: f.document,
        languageId: 'dart',
      );
      expect(second, isNotNull);
      expect(second!.resultId, isNull);
      expect(service.lastResultId, isNull);
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full'),
        hasLength(2),
      );
      expect(
        f.server.requestsFor('textDocument/semanticTokens/full/delta'),
        isEmpty,
      );
    });

    test('onDidChange bridges workspace/semanticTokens/refresh to listeners, '
        'and disposing one listener leaves the others working', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspSemanticTokensProvider provider = f.features.semanticTokens;

      int first = 0;
      int second = 0;
      final void Function() disposeFirst = provider.onDidChange!(
        () => first++,
      );
      final void Function() disposeSecond = provider.onDidChange!(
        () => second++,
      );
      addTearDown(disposeFirst);
      addTearDown(disposeSecond);

      final Object? answer = await f.server.sendRequest(
        'workspace/semanticTokens/refresh',
      );
      await pumpLsp();
      // The client still answers the refresh request with null (no behaviour
      // change in the LSP layer) while both bridged listeners see it.
      expect(answer, isNull);
      expect(first, 1);
      expect(second, 1);

      disposeFirst();
      await f.server.sendRequest('workspace/semanticTokens/refresh');
      await pumpLsp();
      expect(first, 1, reason: 'the disposed listener must not fire again');
      expect(second, 2);

      // The shared subscription does not disturb the client or the provider.
      expect(f.client.isRunning, isTrue);
      expect(
        await provider.provideDocumentSemanticTokens(f.document, liveToken()),
        isNotNull,
      );
    });
  });
}
