// Server → client refresh requests (`workspace/*/refresh`): the client answers
// `null`, never hangs, and re-emits each request on `onServerRefresh` and the
// bridge's per-feature streams (`onDidChangeCodeLens`, …).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

void main() {
  test(
    'all four refresh requests are answered null and emitted in order',
    () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<LspServerRefreshKind> events = <LspServerRefreshKind>[];
      final StreamSubscription<LspServerRefreshKind> subscription = f
          .client
          .onServerRefresh
          .listen(events.add);
      addTearDown(subscription.cancel);

      final List<String> codeLensEvents = <String>[];
      final List<String> inlayEvents = <String>[];
      final List<String> semanticEvents = <String>[];
      final List<String> diagnosticEvents = <String>[];
      addTearDown(
        f.features.onDidChangeCodeLens
            .listen((_) => codeLensEvents.add('x'))
            .cancel,
      );
      addTearDown(
        f.features.onDidChangeInlayHints
            .listen((_) => inlayEvents.add('x'))
            .cancel,
      );
      addTearDown(
        f.features.onDidChangeSemanticTokens
            .listen((_) => semanticEvents.add('x'))
            .cancel,
      );
      addTearDown(
        f.features.onDidChangeDiagnostics
            .listen((_) => diagnosticEvents.add('x'))
            .cancel,
      );
      addTearDown(
        f.features.codeLenses.onDidChangeCodeLens.listen((_) {}).cancel,
      );
      addTearDown(
        f.features.inlayHints.onDidChangeInlayHints.listen((_) {}).cancel,
      );

      final List<LspServerRefreshKind> kinds = LspServerRefreshKind.values;
      expect(kinds.map((LspServerRefreshKind k) => k.method), <String>[
        'workspace/codeLens/refresh',
        'workspace/inlayHint/refresh',
        'workspace/semanticTokens/refresh',
        'workspace/diagnostic/refresh',
      ]);

      for (final LspServerRefreshKind kind in kinds) {
        final Object? result = await f.server.sendRequest(kind.method);
        expect(result, isNull, reason: '${kind.method} must be answered null');
      }
      await pumpLsp();

      expect(events, kinds);
      expect(codeLensEvents, hasLength(1));
      expect(inlayEvents, hasLength(1));
      expect(semanticEvents, hasLength(1));
      expect(diagnosticEvents, hasLength(1));

      // The server is still healthy and the client still running after the
      // refresh requests; providers can be re-queried.
      expect(f.client.isRunning, isTrue);
      expect(
        await f.features.codeLenses.provideCodeLenses(f.document, liveToken()),
        hasLength(2),
      );
      // Refresh requests are not recorded as client requests.
      expect(f.server.requestsFor('workspace/codeLens/refresh'), isEmpty);
    },
  );

  test(
    'LspServerRefreshKind.fromMethod maps known methods and rejects others',
    () {
      expect(
        LspServerRefreshKind.fromMethod('workspace/codeLens/refresh'),
        LspServerRefreshKind.codeLens,
      );
      expect(
        LspServerRefreshKind.fromMethod('workspace/semanticTokens/refresh'),
        LspServerRefreshKind.semanticTokens,
      );
      expect(
        LspServerRefreshKind.fromMethod('workspace/unknown/refresh'),
        isNull,
      );
    },
  );
}
