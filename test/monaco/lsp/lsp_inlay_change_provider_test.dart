// The LSP inlay-hint provider's change capability.
//
// Reference (`bfbf12b35b9`):
//  * `src/vs/editor/common/languages.ts` — `InlayHintsProvider.onDidChangeInlayHints?:
//    Event<void>`;
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts`
//    `_onProvidersChanged` / the session subscription that re-runs the provide
//    pass on provider change events;
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHints.ts`
//    `InlayHintsFragments` keeps a provider whose list is empty when it
//    advertises `onDidChangeInlayHints`
//    (`if (result?.hints.length || provider.onDidChangeInlayHints)`).
//
// The port expresses the optional member as the `InlayHintChangeProvider`
// capability interface, so `LspInlayHintProvider` (which already forwarded the
// server's `workspace/inlayHint/refresh` stream) must now implement it; this
// makes `InlayHintService.listenForChanges` (the editor's debounce trigger)
// react to server-initiated refreshes.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/inlay_hint.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

void main() {
  test('LspInlayHintProvider is an InlayHintChangeProvider', () async {
    final BridgeFixture fixture = await startBridge();
    addTearDown(fixture.dispose);

    expect(
      fixture.features.inlayHints,
      isA<InlayHintChangeProvider>(),
      reason: 'the capability interface is what `listenForChanges` tests for',
    );
    expect(
      fixture.features.inlayHints.onDidChangeInlayHints,
      same(fixture.features.onDidChangeInlayHints),
      reason: 'the provider must forward the existing server refresh stream',
    );
  });

  test(
    'a server inlayHint refresh reaches InlayHintService.listenForChanges',
    () async {
      final BridgeFixture fixture = await startBridge();
      addTearDown(fixture.dispose);

      final InlayHintService service = InlayHintService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: fixture.features.inlayHints,
      );
      int refreshes = 0;
      final MonacoDisposable disposable = service.listenForChanges(
        languageId: 'dart',
        listener: () => refreshes++,
      );

      // `workspace/inlayHint/refresh` is the server asking the editor to re-run
      // the provide pass; upstream's `onDidChangeInlayHints` fires and the
      // controller re-schedules.
      await fixture.server.sendRequest('workspace/inlayHint/refresh');
      await pumpLsp();
      expect(refreshes, 1);

      // Cancelling the disposable stops forwarding (the listener owns the
      // subscription exactly like upstream's disposable `Event` listener).
      disposable();
      await fixture.server.sendRequest('workspace/inlayHint/refresh');
      await pumpLsp();
      expect(refreshes, 1, reason: 'the disposed subscription must not fire');
    },
  );

  test('InlayHintsFragments keeps an empty LSP list because the provider '
      'advertises change events', () async {
    final BridgeFixture fixture = await startBridge(
      customize: (FakeLspServer server) {
        registerDefaultBridgeHandlers(server);
        // An empty array is a valid answer (no hints for this range).
        server.registerRequestHandler(
          'textDocument/inlayHint',
          (JsonRpcRequest request) => <Object?>[],
        );
      },
    );
    addTearDown(fixture.dispose);

    final int lineCount = fixture.document.getLineCount();
    final InlayHintsFragments fragments = await InlayHintsFragments.create(
      providers: <InlayHintProvider>[fixture.features.inlayHints],
      model: fixture.document,
      ranges: <Range>[
        Range(1, 1, lineCount, fixture.document.getLineMaxColumn(lineCount)),
      ],
    );
    addTearDown(fragments.dispose);
    expect(fragments.items, isEmpty);
    expect(
      fragments.provider,
      contains(fixture.features.inlayHints),
      reason: 'upstream keeps the provider so its change event stays watched',
    );
  });

  test('the provider still provides hints through the service', () async {
    final BridgeFixture fixture = await startBridge();
    addTearDown(fixture.dispose);

    final MonacoEditorController controller = MonacoEditorController(
      model: fixture.document,
      languageId: 'dart',
    );
    addTearDown(controller.dispose);
    final InlayHintService service = InlayHintService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: fixture.features.inlayHints,
    );

    final int lineCount = fixture.document.getLineCount();
    final InlayHintsFragments fragments = await service.provideFragments(
      controller: controller,
      ranges: <Range>[
        Range(1, 1, lineCount, fixture.document.getLineMaxColumn(lineCount)),
      ],
    );
    addTearDown(fragments.dispose);
    expect(fragments.items, hasLength(2));
    expect(fragments.items.first.hint.kind, InlayHintKind.type);
  });
}
