// End-to-end LSP `completionItem/resolve` through the new
// `CompletionItemResolveProvider` capability (MON-F-56, wave 120).
//
// Upstream reference: `extHostLanguageFeatures.ts:1262-1280`
// (`CompletionsAdapter.resolveCompletionItem` converts the cached completion
// item, calls the extension's `resolveCompletionItem(item, token)` and maps
// the returned `CompletionItem`), and `extHostLanguageFeatures.ts:1197`
// (`supportsResolve` reads `typeof provider.resolveCompletionItem`). The LSP
// bridge stores the rich `LspCompletionItem` (original JSON + `data`) beside
// the suggest-layer projection so the resolve request can echo it back.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart'
    show MonacoTextEdit;
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

CompletionService _serviceWith(LspCompletionProvider provider) {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('dart'),
    provider: provider,
  );
  return service;
}

void main() {
  group('LspCompletionProvider resolve capability', () {
    test('the provider implements CompletionItemResolveProvider and can resolve its projections', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCompletionProvider provider = f.features.completion;
      expect(provider, isA<CompletionItemResolveProvider>());
      expect(provider.supportsResolve, isTrue);

      final CompletionList? list = await provider.provideCompletionItems(
        f.document,
        const Position(1, 7),
        liveToken(),
      );
      expect(list, isNotNull);
      CompletionItem? log;
      for (final CompletionItem item in list!.items) {
        if (item.label == 'log') log = item;
      }
      expect(log, isNotNull);

      final CompletionItem? resolved = await provider.resolveCompletionItem(
        f.document,
        log!,
        liveToken(),
      );
      expect(f.server.requestsFor('completionItem/resolve'), hasLength(1));
      final Map<String, Object?> params = f.singleParams(
        'completionItem/resolve',
      );
      // The rich source item is found through the identity link and its
      // original JSON (`data`, snippet text, command, …) is echoed back.
      expect(params['label'], 'log');
      expect(params['data'], <String, Object?>{'item': 'log'});
      expect(params['insertText'], r'log(${1:msg})$0');
      expect(params['insertTextFormat'], 2);
      expect(params['command'], <String, Object?>{
        'title': 'Run log',
        'command': 'log.run',
        'arguments': <Object?>[1],
      });

      expect(resolved, isNotNull);
      expect(resolved!.label, 'log');
      expect(resolved.insertText, r'log(${1:msg})$0');
      expect(
        resolved.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(resolved.detail, 'resolved detail');
      expect(resolved.documentation, '**resolved** doc');
      expect(resolved.additionalTextEdits.single.newText, '// resolved');
      expect(resolved.additionalTextEdits.single.range, Range(3, 1, 3, 1));
      expect(resolved.kind, CompletionItemKind.function);
      expect(resolved.preselect, isTrue);
      expect(resolved.deprecated, isTrue);
      expect(resolved.sortText, 'a_log');
      expect(resolved.filterText, 'log');
    });

    test('resolve overlays the response on items with textEdit/additionalTextEdits', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCompletionProvider provider = f.features.completion;
      final CompletionList? list = await provider.provideCompletionItems(
        f.document,
        const Position(1, 7),
        liveToken(),
      );
      CompletionItem? printItem;
      for (final CompletionItem item in list!.items) {
        if (item.label == 'print') printItem = item;
      }
      expect(printItem, isNotNull);
      // Insert/replace ranges and the initial additional edit survive the
      // projection.
      expect(printItem!.insertText, 'print');
      expect(printItem.insertRange, Range(1, 1, 1, 1));
      expect(printItem.range, Range(1, 1, 1, 6));
      expect(printItem.additionalTextEdits.single.newText, '// add');

      final CompletionItem? resolved = await provider.resolveCompletionItem(
        f.document,
        printItem,
        liveToken(),
      );
      expect(resolved, isNotNull);
      expect(resolved!.detail, 'resolved detail');
      expect(resolved.documentation, '**resolved** doc');
      // A non-empty resolved list replaces the original additional edits.
      expect(resolved.additionalTextEdits, hasLength(1));
      expect(resolved.additionalTextEdits.single.newText, '// resolved');
      expect(resolved.insertRange, Range(1, 1, 1, 1));
      expect(resolved.range, Range(1, 1, 1, 6));
    });

    test('a projection that did not come from the provider falls back to the port fields', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCompletionProvider provider = f.features.completion;
      // Constructed by hand, so there is no original JSON / `data`. The
      // fallback reconstructs the LSP item from the port's fields.
      final CompletionItem item = CompletionItem(
        label: 'print',
        insertText: 'print',
        kind: CompletionItemKind.function,
        detail: 'orig',
        documentation: 'orig docs',
        additionalTextEdits: <MonacoTextEdit>[
          MonacoTextEdit(range: Range(2, 1, 2, 1), newText: '// orig'),
        ],
      );
      final CompletionItem? resolved = await provider.resolveCompletionItem(
        f.document,
        item,
        liveToken(),
      );
      expect(f.server.requestsFor('completionItem/resolve'), hasLength(1));
      final Map<String, Object?> params = f.singleParams(
        'completionItem/resolve',
      );
      expect(params.containsKey('data'), isFalse);
      expect(params['label'], 'print');
      expect(resolved, isNotNull);
      expect(resolved!.detail, 'resolved detail');
      expect(resolved.documentation, '**resolved** doc');
    });
  });

  group('CompletionService + LSP roundtrip', () {
    test('the suggest-layer item resolves through the LSP provider', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCompletionProvider provider = f.features.completion;
      final CompletionService service = _serviceWith(provider);
      final MonacoEditorController controller = MonacoEditorController(
        model: f.document,
        languageId: 'dart',
      );
      addTearDown(controller.dispose);

      final CompletionList? list = await service.provideCompletions(
        controller: controller,
        position: const Position(1, 7),
      );
      expect(list, isNotNull);
      CompletionItem? log;
      for (final CompletionItem item in list!.items) {
        if (item.label == 'log') log = item;
      }
      expect(log, isNotNull);
      expect(service.canResolveCompletionItem(log!), isTrue);

      final CompletionItem? resolved = await service.resolveCompletionItem(
        model: controller.model,
        item: log,
      );
      expect(f.server.requestsFor('completionItem/resolve'), hasLength(1));
      expect(resolved, isNotNull);
      expect(resolved!.detail, 'resolved detail');
      expect(resolved.documentation, '**resolved** doc');
      expect(resolved.insertText, r'log(${1:msg})$0');
      expect(
        resolved.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(resolved.additionalTextEdits.single.newText, '// resolved');
      // The merged replacement keeps its provider link for later resolves.
      expect(service.canResolveCompletionItem(resolved), isTrue);
    });

    test('cancelled resolve and LSP error outcomes', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final LspCompletionProvider provider = f.features.completion;
      final CompletionService service = _serviceWith(provider);
      final MonacoEditorController controller = MonacoEditorController(
        model: f.document,
        languageId: 'dart',
      );
      addTearDown(controller.dispose);
      final CompletionList? list = await service.provideCompletions(
        controller: controller,
        position: const Position(1, 7),
      );
      final CompletionItem item = list!.items.first;

      final CancellationTokenSource cancelled = CancellationTokenSource()
        ..cancel();
      expect(
        await service.resolveCompletionItem(
          model: controller.model,
          item: item,
          token: cancelled.token,
        ),
        isNull,
      );
      expect(f.server.requestsFor('completionItem/resolve'), isEmpty);

      f.server.registerRequestHandler(
        'completionItem/resolve',
        (JsonRpcRequest _) =>
            throw const LspResponseError(-32603, 'resolve boom'),
      );
      await expectLater(
        service.resolveCompletionItem(model: controller.model, item: item),
        throwsA(
          isA<LspFeatureException>().having(
            (LspFeatureException e) => e.method,
            'method',
            'completionItem/resolve',
          ),
        ),
      );
    });
  });
}
