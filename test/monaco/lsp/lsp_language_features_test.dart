// End-to-end tests for the bridge's lifecycle and outcome contract:
// availability before/after initialize, document version sync, URI mapping,
// cancellation (pre-send, in-flight, server `-32800`), timeout, shutdown,
// server crash and stale-response dropping.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

List<ValidAnnotatedEditOperation> insertOp(int line, int column, String text) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
        null,
        Range(line, column, line, column),
        text,
        false,
        false,
        false,
      ),
    ];

LspClient makeClient(
  FakeLspServerHarness harness, {
  Duration defaultRequestTimeout = const Duration(seconds: 2),
  LspRestartPolicy restartPolicy = const LspRestartPolicy.disabled(),
}) => LspClient(
  id: 'core',
  createTransport: harness.createTransport,
  restartPolicy: restartPolicy,
  initializeTimeout: const Duration(seconds: 2),
  shutdownTimeout: const Duration(seconds: 2),
  defaultRequestTimeout: defaultRequestTimeout,
);

void main() {
  group('lifecycle', () {
    test('providers answer null before initialize, then work and use synced '
        'document versions', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: allFeatureCapabilities(),
        customize: registerDefaultBridgeHandlers,
      );
      final LspClient client = makeClient(harness);
      final Document document = Document.create(bridgeText);
      client.trackDocument(bridgeUri, 'dart', document);
      final LspLanguageFeatures features = LspLanguageFeatures(client: client);
      addTearDown(() async {
        await client.dispose();
        await harness.closeAll();
      });

      // Before start: no request is sent, providers report no result.
      expect(client.isRunning, isFalse);
      expect(
        await features.hover.provideHover(
          document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      expect(
        await features.completion.provideCompletionItems(
          document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      await client.start();
      await pumpLsp();
      expect(client.isRunning, isTrue);
      // The pre-start provider calls sent nothing: only the startup sequence
      // and the replayed didOpen reached the server.
      expect(harness.latest.methodSequence, <String>[
        'initialize',
        'initialized',
        'textDocument/didOpen',
      ]);

      // didOpen carries the initial document version 0 and the original URI.
      final Map<String, Object?> didOpen = harness.latest
          .lastNotificationParams('textDocument/didOpen')!;
      final Map<String, Object?> opened =
          didOpen['textDocument']! as Map<String, Object?>;
      expect(opened['uri'], bridgeUri);
      expect(opened['version'], 0);

      // After initialize the provider sends the request and maps the result.
      final MonacoHover? hover = await features.hover.provideHover(
        document,
        const Position(1, 7),
        liveToken(),
      );
      expect(hover!.contents, '**void** main()');
      expect(
        harness.latest.lastRequestParams('textDocument/hover'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'position': <String, Object?>{'line': 0, 'character': 6},
        },
      );

      // Editing the document syncs version 1; providers keep working and the
      // request keeps using the original URI spelling.
      document.applyEdits(insertOp(1, 1, '// x\n'));
      await pumpLsp();
      final Map<String, Object?> didChange = harness.latest
          .lastNotificationParams('textDocument/didChange')!;
      final Map<String, Object?> changed =
          didChange['textDocument']! as Map<String, Object?>;
      expect(changed['uri'], bridgeUri);
      expect(changed['version'], 1);

      final MonacoHover? afterEdit = await features.hover.provideHover(
        document,
        const Position(1, 7),
        liveToken(),
      );
      expect(afterEdit!.contents, '**void** main()');
      expect(
        harness.latest.lastRequestParams('textDocument/hover')!['textDocument'],
        <String, Object?>{'uri': bridgeUri},
      );
    });

    test('a failed initialize leaves providers unavailable', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: allFeatureCapabilities(),
        customize: (FakeLspServer server) {
          registerDefaultBridgeHandlers(server);
          server.registerRequestHandler(
            'initialize',
            (JsonRpcRequest _) =>
                throw const LspResponseError(-32002, 'not ready'),
          );
        },
      );
      final LspClient client = makeClient(harness);
      final Document document = Document.create(bridgeText);
      client.trackDocument(bridgeUri, 'dart', document);
      final LspLanguageFeatures features = LspLanguageFeatures(client: client);
      addTearDown(() async {
        await client.dispose();
        await harness.closeAll();
      });

      final Object? startError = await captureThrown(client.start());
      expect(startError, isA<LspResponseError>());
      expect(client.state, LspClientState.failed);

      expect(
        await features.hover.provideHover(
          document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      expect(harness.latest.requestsFor('textDocument/hover'), isEmpty);
    });

    test('after shutdown providers return null and send no request', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      await f.client.shutdown();
      await pumpLsp();
      expect(f.client.state, LspClientState.stopped);

      expect(
        await f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      expect(
        await f.features.completion.provideCompletionItems(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('textDocument/hover'), isEmpty);
      expect(f.server.requestsFor('textDocument/completion'), isEmpty);
    });
  });

  group('URI mapping', () {
    test('untracked documents produce null without a request', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final Document untracked = Document.create('x');

      expect(
        await f.features.hover.provideHover(
          untracked,
          const Position(1, 1),
          liveToken(),
        ),
        isNull,
      );
      expect(
        await f.features.documentSymbols.provideDocumentSymbols(
          untracked,
          liveToken(),
        ),
        isNull,
      );
      expect(f.server.requestsFor('textDocument/hover'), isEmpty);
      expect(f.server.requestsFor('textDocument/documentSymbol'), isEmpty);
      expect(f.features.uriForDocument(untracked), isNull);
    });

    test('uriResolver overrides the tracked document registry', () async {
      final BridgeFixture f = await startBridge(
        uriResolver: (Document _) => 'file:///Resolved/Doc.dart',
      );
      addTearDown(f.dispose);
      final Document untracked = Document.create('x');

      final MonacoHover? hover = await f.features.hover.provideHover(
        untracked,
        const Position(1, 1),
        liveToken(),
      );
      expect(hover!.contents, '**void** main()');
      expect(f.singleParams('textDocument/hover'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': 'file:///Resolved/Doc.dart'},
        'position': <String, Object?>{'line': 0, 'character': 0},
      });
      // The tracked document is resolved through the same override.
      expect(
        f.features.uriForDocument(f.document),
        'file:///Resolved/Doc.dart',
      );
    });
  });

  group('cancellation', () {
    test(
      'an already-cancelled token sends no request and returns null',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final CancellationTokenSource source = CancellationTokenSource()
          ..cancel();

        expect(
          await f.features.hover.provideHover(
            f.document,
            const Position(1, 7),
            source.token,
          ),
          isNull,
        );
        expect(f.server.requestsFor('textDocument/hover'), isEmpty);
      },
    );

    test(
      'in-flight cancellation sends \$/cancelRequest and resolves null',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final Completer<Object?> never = Completer<Object?>();
        f.server.registerRequestHandler(
          'textDocument/hover',
          (JsonRpcRequest _) => never.future,
        );

        final CancellationTokenSource source = CancellationTokenSource();
        final Future<MonacoHover?> pending = f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          source.token,
        );
        await waitFor(
          () => f.server.requestsFor('textDocument/hover').isNotEmpty,
          description: 'hover request reaches the server',
        );
        final Object requestId = f.server
            .requestsFor('textDocument/hover')
            .single
            .id;

        source.cancel();
        expect(await pending, isNull);
        await waitFor(
          () => f.server.notificationsFor(r'$/cancelRequest').isNotEmpty,
          description: 'cancel notification reaches the server',
        );
        expect(
          f.server.notificationsFor(r'$/cancelRequest').single.paramsMap,
          <String, Object?>{'id': requestId},
        );
      },
    );

    test('server -32800 response maps to null, not an error', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      f.server.registerRequestHandler(
        'textDocument/hover',
        (JsonRpcRequest _) =>
            throw const LspRequestCancelled('server cancelled'),
      );

      expect(
        await f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
    });
  });

  group('errors, timeouts and close', () {
    test(
      'server error response becomes LspFeatureException with code',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        f.server.registerRequestHandler(
          'textDocument/references',
          (JsonRpcRequest _) =>
              throw const LspResponseError(-32602, 'bad params'),
        );

        final Object? error = await captureThrown(
          f.features.references.provideReferences(
            f.document,
            const Position(1, 7),
            liveToken(),
            includeDeclaration: true,
          ),
        );
        expect(error, isA<LspFeatureException>());
        final LspFeatureException exception = error! as LspFeatureException;
        expect(exception.method, 'textDocument/references');
        expect(exception.errorCode, -32602);
        expect(exception.cause, isA<LspResponseError>());
        expect((exception.cause as LspResponseError).message, 'bad params');
      },
    );

    test(
      'per-request timeout sends \$/cancelRequest and reports the cause',
      () async {
        final Completer<Object?> never = Completer<Object?>();
        final BridgeFixture f = await startBridge(
          defaultRequestTimeout: const Duration(seconds: 2),
          options: const LspLanguageFeatureOptions(
            requestTimeout: Duration(milliseconds: 40),
          ),
        );
        addTearDown(f.dispose);
        f.server.registerRequestHandler(
          'textDocument/hover',
          (JsonRpcRequest _) => never.future,
        );

        final Object? error = await captureThrown(
          f.features.hover.provideHover(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
        );
        expect(error, isA<LspFeatureException>());
        final LspFeatureException exception = error! as LspFeatureException;
        expect(exception.method, 'textDocument/hover');
        expect(exception.cause, isA<LspRequestTimeout>());
        final LspRequestTimeout timeout = exception.cause as LspRequestTimeout;
        expect(timeout.method, 'textDocument/hover');
        expect(timeout.timeout, const Duration(milliseconds: 40));
        await waitFor(
          () => f.server.notificationsFor(r'$/cancelRequest').isNotEmpty,
          description: 'timeout sends cancel notification',
        );
      },
    );

    test('shutdown while a request is in flight fails it with a wrapped '
        'LspConnectionClosed', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);
      final Completer<Object?> never = Completer<Object?>();
      f.server.registerRequestHandler(
        'textDocument/hover',
        (JsonRpcRequest _) => never.future,
      );

      final Future<Object?> pendingError = captureThrown(
        f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
      );
      await waitFor(
        () => f.server.requestsFor('textDocument/hover').isNotEmpty,
        description: 'hover request reaches the server',
      );
      await f.client.shutdown();

      final Object? error = await pendingError;
      expect(error, isA<LspFeatureException>());
      final LspFeatureException exception = error! as LspFeatureException;
      expect(exception.method, 'textDocument/hover');
      expect(exception.cause, isA<LspConnectionClosed>());
    });

    test(
      'server crash while a request is in flight fails the provider',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final Completer<Object?> never = Completer<Object?>();
        f.server.registerRequestHandler(
          'textDocument/hover',
          (JsonRpcRequest _) => never.future,
        );

        final Future<Object?> pendingError = captureThrown(
          f.features.hover.provideHover(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
        );
        await waitFor(
          () => f.server.requestsFor('textDocument/hover').isNotEmpty,
          description: 'hover request reaches the server',
        );
        await f.server.crash();

        final Object? error = await pendingError;
        expect(error, isA<LspFeatureException>());
        expect(
          (error! as LspFeatureException).cause,
          isA<LspConnectionClosed>(),
        );
      },
    );
  });

  group('document version guard', () {
    test(
      'a response that arrives after the document changed is dropped',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final Completer<Object?> response = Completer<Object?>();
        int calls = 0;
        f.server.registerRequestHandler('textDocument/hover', (
          JsonRpcRequest _,
        ) {
          calls++;
          if (calls == 1) return response.future;
          return <String, Object?>{'contents': 'fresh'};
        });

        final Future<MonacoHover?> pending = f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        );
        await waitFor(
          () => f.server.requestsFor('textDocument/hover').isNotEmpty,
          description: 'hover request reaches the server',
        );
        // The document changes before the server answers: version 0 → 1.
        f.document.applyEdits(insertOp(1, 1, '// x\n'));
        await pumpLsp();
        response.complete(<String, Object?>{'contents': 'stale'});

        // The stale answer is dropped (null, no exception).
        expect(await pending, isNull);

        // A new request after the edit is served normally.
        final MonacoHover? fresh = await f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        );
        expect(fresh!.contents, 'fresh');
        expect(f.server.requestsFor('textDocument/hover'), hasLength(2));
      },
    );
  });
}
