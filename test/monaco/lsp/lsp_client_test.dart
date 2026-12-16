import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_test_utils.dart';

const String uri = 'file:///Project/Main.dart';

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

Map<String, Object?> diagnostic({
  int line = 0,
  int start = 0,
  int end = 1,
  int severity = 1,
  String message = 'problem',
  Object? code,
  String? source,
}) => <String, Object?>{
  'range': <String, Object?>{
    'start': <String, Object?>{'line': line, 'character': start},
    'end': <String, Object?>{'line': line, 'character': end},
  },
  'severity': severity,
  'message': message,
  'code': ?code,
  'source': ?source,
};

LspClient makeClient(
  FakeLspServerHarness harness, {
  String id = 'client',
  LspClientOptions options = const LspClientOptions(),
  LspRestartPolicy restartPolicy = const LspRestartPolicy.disabled(),
  TextDocumentRegistry? documents,
  MarkerService? markerService,
  Duration initializeTimeout = const Duration(seconds: 2),
  Duration shutdownTimeout = const Duration(seconds: 2),
  Duration defaultRequestTimeout = const Duration(seconds: 2),
  List<String>? logs,
  void Function(LspDocumentDiagnostics diagnostics)? onDiagnostics,
  void Function(LspShowMessage message)? onShowMessage,
  Object? Function(String? section)? configurationProvider,
}) => LspClient(
  id: id,
  createTransport: harness.createTransport,
  options: options,
  restartPolicy: restartPolicy,
  documents: documents,
  markerService: markerService,
  initializeTimeout: initializeTimeout,
  shutdownTimeout: shutdownTimeout,
  defaultRequestTimeout: defaultRequestTimeout,
  logger: logs?.add,
  onDiagnostics: onDiagnostics,
  onShowMessage: onShowMessage,
  configurationProvider: configurationProvider,
);

void main() {
  group('normal lifecycle', () {
    test('start sends initialize → initialized and enters running', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: const <String, Object?>{
          'textDocumentSync': 2,
          'diagnosticProvider': <String, Object?>{
            'interFileDependencies': true,
          },
        },
      );
      final List<String> logs = <String>[];
      final LspClient client = makeClient(
        harness,
        options: LspClientOptions(
          rootUri: Uri.parse('file:///workspace'),
          clientName: 'host',
          clientVersion: '3.1.4',
          initializationOptions: <String, Object?>{'lint': true},
        ),
        logs: logs,
      );
      final StateRecorder states = StateRecorder(client.onStateChanged);
      expect(client.state, LspClientState.stopped);
      expect(client.generation, 0);
      expect(client.isRunning, isFalse);

      await client.start();
      await pumpLsp();

      expect(client.state, LspClientState.running);
      expect(client.isRunning, isTrue);
      expect(client.generation, 1);
      expect(states.recorded, <LspClientState>[
        LspClientState.starting,
        LspClientState.running,
      ]);
      expect(harness.latest.methodSequence, <String>[
        'initialize',
        'initialized',
      ]);
      final Map<String, Object?> initializeParams = harness.latest
          .lastRequestParams('initialize')!;
      expect(initializeParams['processId'], isNull);
      expect(initializeParams['rootUri'], 'file:///workspace');
      expect(initializeParams['clientInfo'], <String, Object?>{
        'name': 'host',
        'version': '3.1.4',
      });
      expect(initializeParams['capabilities'], buildLspClientCapabilities());
      expect(initializeParams['initializationOptions'], <String, Object?>{
        'lint': true,
      });
      expect(
        harness.latest.notificationsFor('initialized').single.paramsMap,
        <String, Object?>{},
      );
      expect(client.serverCapabilities, isNotNull);
      expect(
        client.serverCapabilities!.textDocumentSync.kind,
        LspTextDocumentSyncKind.incremental,
      );
      expect(client.serverCapabilities!.hasDiagnosticProvider, isTrue);
      expect(client.connection, isNotNull);
      expect(client.connection!.isClosed, isFalse);

      // start() while running is a no-op.
      await client.start();
      expect(client.generation, 1);
      expect(harness.createdCount, 1);

      await client.dispose();
      await harness.closeAll();
      await states.dispose();
    });

    test('initialize error response fails start and enters failed', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        customize: (FakeLspServer server) {
          server.registerRequestHandler('initialize', (JsonRpcRequest request) {
            throw const LspResponseError(-32002, 'server not ready');
          });
        },
      );
      final LspClient client = makeClient(harness);
      final StateRecorder states = StateRecorder(client.onStateChanged);
      final Object? error = await _captureError(client.start());
      await pumpLsp();
      expect(error, isA<LspResponseError>());
      expect((error! as LspResponseError).code, -32002);
      expect((error as LspResponseError).message, 'server not ready');
      expect(client.state, LspClientState.failed);
      expect(client.lastError, isA<LspResponseError>());
      expect(client.connection, isNull);
      expect(client.serverCapabilities, isNull);
      expect(states.recorded, <LspClientState>[
        LspClientState.starting,
        LspClientState.failed,
      ]);
      // initialized must not be sent when initialize failed.
      await pumpLsp();
      expect(harness.latest.methodSequence, <String>['initialize']);
      await waitFor(
        () => harness.latest.isClosed,
        description: 'server closed',
      );

      await client.dispose();
      await states.dispose();
    });

    test('initialize timeout fails start and sends \$/cancelRequest', () async {
      final Completer<Object?> never = Completer<Object?>();
      final FakeLspServerHarness harness = FakeLspServerHarness(
        customize: (FakeLspServer server) {
          server.registerRequestHandler('initialize', (JsonRpcRequest request) {
            return never.future;
          });
        },
      );
      final LspClient client = makeClient(
        harness,
        initializeTimeout: const Duration(milliseconds: 40),
      );
      final Object? error = await _captureError(client.start());
      expect(error, isA<LspRequestTimeout>());
      expect(client.state, LspClientState.failed);
      expect(client.lastError, isA<LspRequestTimeout>());
      await waitFor(
        () => harness.latest.notificationsFor(r'$/cancelRequest').isNotEmpty,
        description: 'cancel sent',
      );
      expect(harness.latest.notificationsFor('initialized'), isEmpty);
      await waitFor(
        () => harness.latest.isClosed,
        description: 'server closed',
      );

      await client.dispose();
    });

    test('a transport factory failure fails start', () async {
      final LspClient client = LspClient(
        id: 'client',
        createTransport: () async => throw StateError('no server executable'),
        restartPolicy: const LspRestartPolicy.disabled(),
      );
      final Object? error = await _captureError(client.start());
      expect(error, isA<StateError>());
      expect(client.state, LspClientState.failed);
      expect(client.lastError, isA<StateError>());
      expect(client.connection, isNull);
      await client.dispose();
    });
  });

  group('document sync + diagnostics end to end', () {
    test(
      'publishDiagnostics flows into MarkerService and is cleared on close',
      () async {
        final MarkerService markers = MarkerService();
        final List<LspDocumentDiagnostics> received =
            <LspDocumentDiagnostics>[];
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(
          harness,
          markerService: markers,
          onDiagnostics: received.add,
        );
        final Document document = Document.create('void main() {}');
        client.trackDocument(uri, 'dart', document);
        await client.start();
        await pumpLsp();
        final FakeLspServer server = harness.latest;

        // Tracked before start → didOpen replayed right after initialized.
        expect(server.methodSequence, <String>[
          'initialize',
          'initialized',
          'textDocument/didOpen',
        ]);
        expect(client.markerOwner, 'lsp:client');

        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(
            line: 0,
            start: 5,
            end: 9,
            severity: 1,
            message: 'undefined name',
            code: 'undefined_identifier',
            source: 'dart',
          ),
          diagnostic(
            line: 0,
            start: 0,
            end: 4,
            severity: 2,
            message: 'unused',
            code: 42,
            source: 'analyzer',
          ),
        ], version: 0);
        await pumpLsp();

        expect(received, hasLength(1));
        expect(received.single.uri, uri);
        expect(received.single.version, 0);
        final List<MarkerData> stored = markers.markersFor(
          document,
          owner: 'lsp:client',
        );
        expect(stored, hasLength(2));
        expect(stored[0].range.startLineNumber, 1);
        expect(stored[0].range.startColumn, 6);
        expect(stored[0].range.endColumn, 10);
        expect(stored[0].severity, MarkerSeverity.error);
        expect(stored[0].message, 'undefined name');
        expect(stored[0].source, 'dart');
        expect(stored[0].code, 'undefined_identifier');
        expect(stored[1].severity, MarkerSeverity.warning);
        expect(stored[1].code, 42);
        expect(stored[1].source, 'analyzer');

        // Empty list clears the owner.
        server.publishDiagnostics(uri, <Map<String, Object?>>[]);
        await pumpLsp();
        expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
        expect(markers.ownersFor(document), isNot(contains('lsp:client')));
        expect(received, hasLength(2));
        expect(received.last.diagnostics, isEmpty);

        // Unknown URI is ignored (not written, but surfaced to the callback).
        server.publishDiagnostics('file:///closed.dart', <Map<String, Object?>>[
          diagnostic(message: 'ghost'),
        ]);
        await pumpLsp();
        expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
        expect(received, hasLength(3));

        // Publish for the tracked document, then close it: markers are cleared
        // and late diagnostics for the closed URI are dropped.
        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'before close'),
        ], version: 0);
        await pumpLsp();
        expect(markers.markersFor(document, owner: 'lsp:client'), hasLength(1));
        client.untrackDocument(uri);
        await pumpLsp();
        expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
        expect(server.notificationsFor('textDocument/didClose'), hasLength(1));
        final int callbacksBefore = received.length;
        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'after close'),
        ]);
        await pumpLsp();
        expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
        expect(received.length, callbacksBefore + 1);

        await client.dispose();
        await harness.closeAll();
        markers.dispose();
      },
    );

    test(
      'drops stale diagnostics and accepts current/versionless ones',
      () async {
        final MarkerService markers = MarkerService();
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(harness, markerService: markers);
        final Document document = Document.create('abc');
        client.trackDocument(uri, 'dart', document);
        await client.start();
        await pumpLsp();
        final FakeLspServer server = harness.latest;

        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'v0'),
        ], version: 0);
        await pumpLsp();
        expect(
          markers.markersFor(document, owner: 'lsp:client').single.message,
          'v0',
        );

        document.applyEdits(insertOp(1, 2, 'X')); // version 1
        await pumpLsp();

        // Diagnostics computed for version 0 are stale now.
        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'stale'),
        ], version: 0);
        await pumpLsp();
        expect(
          markers.markersFor(document, owner: 'lsp:client').single.message,
          'v0',
        );

        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'v1'),
        ], version: 1);
        await pumpLsp();
        expect(
          markers.markersFor(document, owner: 'lsp:client').single.message,
          'v1',
        );

        // Servers that omit `version` are accepted.
        server.publishDiagnostics(uri, <Map<String, Object?>>[
          diagnostic(message: 'versionless'),
        ]);
        await pumpLsp();
        expect(
          markers.markersFor(document, owner: 'lsp:client').single.message,
          'versionless',
        );

        await client.dispose();
        await harness.closeAll();
        markers.dispose();
      },
    );

    test('keeps markers of different documents separate', () async {
      final MarkerService markers = MarkerService();
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness, markerService: markers);
      final Document first = Document.create('one');
      final Document second = Document.create('two');
      client.trackDocument('file:///one.dart', 'dart', first);
      client.trackDocument('file:///two.dart', 'dart', second);
      await client.start();
      await pumpLsp();
      final FakeLspServer server = harness.latest;

      server.publishDiagnostics('file:///one.dart', <Map<String, Object?>>[
        diagnostic(message: 'one-problem'),
      ]);
      server.publishDiagnostics('file:///TWO.dart', <Map<String, Object?>>[
        diagnostic(message: 'two-problem'),
      ]);
      await pumpLsp();
      expect(
        markers.markersFor(first, owner: 'lsp:client').single.message,
        'one-problem',
      );
      expect(
        markers.markersFor(second, owner: 'lsp:client').single.message,
        'two-problem',
      );

      await client.dispose();
      await harness.closeAll();
      markers.dispose();
    });
  });

  group('server → client requests and notifications', () {
    test('answers workspace/configuration with the host provider', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(
        harness,
        configurationProvider: (String? section) =>
            section == 'dart' ? <String, Object?>{'lint': true} : null,
      );
      await client.start();
      await pumpLsp();
      final Object? result = await harness.latest.sendRequest(
        'workspace/configuration',
        params: <String, Object?>{
          'items': <Object?>[
            <String, Object?>{'section': 'dart'},
            <String, Object?>{'section': 'json'},
          ],
        },
      );
      expect(result, <Object?>[
        <String, Object?>{'lint': true},
        null,
      ]);
      await client.dispose();
      await harness.closeAll();
    });

    test('workspace/configuration defaults to null per item', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      await client.start();
      await pumpLsp();
      final Object? result = await harness.latest.sendRequest(
        'workspace/configuration',
        params: <String, Object?>{
          'items': <Object?>[
            <String, Object?>{'section': 'a'},
            <String, Object?>{'section': 'b'},
          ],
        },
      );
      expect(result, <Object?>[null, null]);
      await client.dispose();
      await harness.closeAll();
    });

    test('rejects workspace/applyEdit explicitly', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      await client.start();
      await pumpLsp();
      final Object? result = await harness.latest.sendRequest(
        'workspace/applyEdit',
        params: <String, Object?>{'edit': <String, Object?>{}},
      );
      expect(result, <String, Object?>{
        'applied': false,
        'failureReason': 'not supported',
      });
      await client.dispose();
      await harness.closeAll();
    });

    test(
      'acknowledges register/unregister capability requests with null',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(harness);
        await client.start();
        await pumpLsp();
        expect(
          await harness.latest.sendRequest(
            'client/registerCapability',
            params: <String, Object?>{
              'registrations': <Object?>[
                <String, Object?>{
                  'id': 'r1',
                  'method': 'textDocument/didChange',
                  'registerOptions': <String, Object?>{},
                },
              ],
            },
          ),
          isNull,
        );
        expect(
          await harness.latest.sendRequest(
            'client/unregisterCapability',
            params: <String, Object?>{
              'unregisterations': <Object?>[
                <String, Object?>{
                  'id': 'r1',
                  'method': 'textDocument/didChange',
                },
              ],
            },
          ),
          isNull,
        );
        await client.dispose();
        await harness.closeAll();
      },
    );

    test('unhandled server requests return -32601', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      await client.start();
      await pumpLsp();
      final Object? error = await _captureError(
        harness.latest.sendRequest('workspace/unknown'),
      );
      expect(error, isA<LspResponseError>());
      expect(
        (error! as LspResponseError).code,
        JsonRpcErrorCodes.methodNotFound,
      );
      expect(client.isRunning, isTrue);
      await client.dispose();
      await harness.closeAll();
    });

    test('window/showMessage and window/logMessage reach the host', () async {
      final List<LspShowMessage> shown = <LspShowMessage>[];
      final List<String> logs = <String>[];
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(
        harness,
        logs: logs,
        onShowMessage: shown.add,
      );
      await client.start();
      await pumpLsp();
      harness.latest.sendNotification(
        'window/showMessage',
        params: <String, Object?>{'type': 2, 'message': 'careful'},
      );
      harness.latest.sendNotification(
        'window/logMessage',
        params: <String, Object?>{'type': 3, 'message': 'hello log'},
      );
      // `$/progress` and unknown notifications are ignored.
      harness.latest.sendNotification(
        r'$/progress',
        params: <String, Object?>{'token': 't', 'value': <String, Object?>{}},
      );
      harness.latest.sendNotification('unknown/note');
      await waitFor(() => shown.isNotEmpty, description: 'showMessage');
      await pumpLsp();
      expect(shown.single.type, LspShowMessage.warning);
      expect(shown.single.message, 'careful');
      expect(logs.any((String line) => line.contains('hello log')), isTrue);
      expect(logs.any((String line) => line.contains('careful')), isTrue);
      expect(client.isRunning, isTrue);

      await client.dispose();
      await harness.closeAll();
    });
  });

  group('requests through the client', () {
    test(
      'forwards request/response, error responses and cancellation',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(harness);
        await client.start();
        await pumpLsp();
        final FakeLspServer server = harness.latest;

        server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
          return request.params;
        });
        expect(
          await client.request('test/echo', params: <String, Object?>{'n': 1}),
          <String, Object?>{'n': 1},
        );

        server.registerRequestHandler('test/error', (JsonRpcRequest request) {
          throw const LspResponseError(
            -32000,
            'server error',
            data: <String, Object?>{'detail': 'x'},
          );
        });
        final Object? error = await _captureError(client.request('test/error'));
        expect(error, isA<LspResponseError>());
        expect((error! as LspResponseError).code, -32000);
        expect((error as LspResponseError).data, <String, Object?>{
          'detail': 'x',
        });

        final Completer<Object?> never = Completer<Object?>();
        server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
          return never.future;
        });
        final Object? timeoutError = await _captureError(
          client.request(
            'test/hang',
            timeout: const Duration(milliseconds: 40),
          ),
        );
        expect(timeoutError, isA<LspRequestTimeout>());
        await waitFor(
          () => server.notificationsFor(r'$/cancelRequest').isNotEmpty,
          description: 'timeout cancel',
        );
        expect(client.isRunning, isTrue);

        final LspCancellationTokenSource source = LspCancellationTokenSource();
        final Future<Object?> pending = client.request(
          'test/hang',
          cancellationToken: source.token,
        );
        await waitFor(
          () => server.requestsFor('test/hang').length >= 2,
          description: 'hang request received',
        );
        source.cancel();
        await expectLater(pending, throwsA(isA<LspRequestCancelled>()));
        expect(client.isRunning, isTrue);

        await client.dispose();
        await harness.closeAll();
      },
    );

    test(
      'request/notify outside running state throw LspConnectionClosed',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(harness);
        await expectLater(
          client.request('test/echo'),
          throwsA(isA<LspConnectionClosed>()),
        );
        expect(
          () => client.notify('test/note'),
          throwsA(isA<LspConnectionClosed>()),
        );
        await client.dispose();
      },
    );
  });

  group('graceful shutdown', () {
    test('sends shutdown then exit, clears markers and stops', () async {
      final MarkerService markers = MarkerService();
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness, markerService: markers);
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      final FakeLspServer firstServer = harness.latest;
      firstServer.publishDiagnostics(uri, <Map<String, Object?>>[
        diagnostic(message: 'present'),
      ], version: 0);
      await pumpLsp();
      expect(markers.markersFor(document, owner: 'lsp:client'), hasLength(1));

      final StateRecorder states = StateRecorder(client.onStateChanged);
      await client.shutdown();
      await pumpLsp();

      expect(client.state, LspClientState.stopped);
      expect(client.connection, isNull);
      expect(client.serverCapabilities, isNull);
      expect(states.recorded, <LspClientState>[
        LspClientState.stopping,
        LspClientState.stopped,
      ]);
      expect(firstServer.methodSequence, <String>[
        'initialize',
        'initialized',
        'textDocument/didOpen',
        'shutdown',
        'exit',
      ]);
      expect(firstServer.exitReceived, isTrue);
      await waitFor(() => firstServer.isClosed, description: 'server closed');
      expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
      await expectLater(
        client.request('test/echo'),
        throwsA(isA<LspConnectionClosed>()),
      );
      expect(document.getValue(), 'abc');

      // A stopped client can be started again; tracked documents are reopened.
      await client.start();
      await pumpLsp();
      expect(client.state, LspClientState.running);
      expect(client.generation, 2);
      expect(harness.createdCount, 2);
      expect(
        harness.latest.notificationsFor('textDocument/didOpen'),
        hasLength(1),
      );
      await client.dispose();
      await harness.closeAll();
      await states.dispose();
      markers.dispose();
    });

    test('shutdown timeout still sends exit and closes the client', () async {
      final Completer<Object?> never = Completer<Object?>();
      final FakeLspServerHarness harness = FakeLspServerHarness(
        customize: (FakeLspServer server) {
          server.registerRequestHandler('shutdown', (JsonRpcRequest request) {
            return never.future;
          });
        },
      );
      final LspClient client = makeClient(
        harness,
        shutdownTimeout: const Duration(milliseconds: 40),
      );
      await client.start();
      await pumpLsp();
      final FakeLspServer server = harness.latest;
      final Stopwatch stopwatch = Stopwatch()..start();
      await client.shutdown();
      stopwatch.stop();

      expect(client.state, LspClientState.stopped);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(server.exitReceived, isTrue);
      expect(server.methodSequence, <String>[
        'initialize',
        'initialized',
        'shutdown',
        r'$/cancelRequest',
        'exit',
      ]);
      await waitFor(() => server.isClosed, description: 'server closed');
      await client.dispose();
    });

    test('shutdown before start and repeated shutdown are no-ops', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      await client.shutdown();
      expect(client.state, LspClientState.stopped);
      expect(harness.createdCount, 0);
      await client.dispose();
      await client.dispose();
    });

    test('pending requests fail when shutdown closes the connection', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      await client.start();
      await pumpLsp();
      final FakeLspServer server = harness.latest;
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final Future<Object?> pending = client.request('test/hang');
      await waitFor(
        () => server.requestsFor('test/hang').isNotEmpty,
        description: 'hang request received',
      );
      final Future<void> pendingExpectation = expectLater(
        pending,
        throwsA(isA<LspConnectionClosed>()),
      );
      await client.shutdown();
      await pendingExpectation;
      expect(client.state, LspClientState.stopped);
      expect(client.connection, isNull);
      await client.dispose();
      await harness.closeAll();
    });

    test(
      'restart() on a running client shuts down first and reconnects',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness();
        final LspClient client = makeClient(harness);
        final Document document = Document.create('abc');
        client.trackDocument(uri, 'dart', document);
        await client.start();
        await pumpLsp();
        final FakeLspServer firstServer = harness.latest;

        await client.restart();
        await pumpLsp();
        expect(client.state, LspClientState.running);
        expect(client.generation, 2);
        expect(harness.createdCount, 2);
        expect(firstServer.exitReceived, isTrue);
        expect(harness.latest.methodSequence, <String>[
          'initialize',
          'initialized',
          'textDocument/didOpen',
        ]);
        await waitFor(
          () => firstServer.isClosed,
          description: 'first server closed',
        );

        await client.dispose();
        await harness.closeAll();
      },
    );

    test('shutdown during a hanging initialize aborts startup', () async {
      final Completer<Object?> never = Completer<Object?>();
      final FakeLspServerHarness harness = FakeLspServerHarness(
        customize: (FakeLspServer server) {
          server.registerRequestHandler('initialize', (JsonRpcRequest request) {
            return never.future;
          });
        },
      );
      final LspClient client = makeClient(
        harness,
        initializeTimeout: const Duration(seconds: 5),
      );
      final Future<void> startFuture = client.start();
      final Future<void> startExpectation = expectLater(
        startFuture,
        throwsA(isA<LspConnectionClosed>()),
      );
      await waitFor(
        () => harness.latest.requestsFor('initialize').isNotEmpty,
        description: 'initialize sent',
      );
      await client.shutdown();
      await startExpectation;
      expect(client.state, LspClientState.stopped);
      expect(client.connection, isNull);
      expect(harness.latest.notificationsFor('initialized'), isEmpty);
      await client.dispose();
      await harness.closeAll();
    });
  });

  group('crash and reconnect', () {
    test('fails pending requests, restarts, reopens documents and recovers diagnostics', () async {
      final MarkerService markers = MarkerService();
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(
        harness,
        markerService: markers,
        restartPolicy: const LspRestartPolicy(
          delays: <Duration>[
            Duration(milliseconds: 60),
            Duration(milliseconds: 60),
          ],
        ),
      );
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      final FakeLspServer firstServer = harness.latest;
      firstServer.publishDiagnostics(uri, <Map<String, Object?>>[
        diagnostic(message: 'before crash'),
      ], version: 0);
      await pumpLsp();
      expect(markers.markersFor(document, owner: 'lsp:client'), hasLength(1));

      final StateRecorder states = StateRecorder(client.onStateChanged);
      final Completer<Object?> never = Completer<Object?>();
      firstServer.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final Future<Object?> pending = client.request('test/hang');
      await waitFor(
        () => firstServer.requestsFor('test/hang').isNotEmpty,
        description: 'hang request received',
      );

      final Future<void> pendingExpectation = expectLater(
        pending,
        throwsA(isA<LspServerExited>()),
      );
      await firstServer.crash();
      await pendingExpectation;
      await waitFor(
        () => client.state == LspClientState.restarting,
        description: 'restarting',
      );
      expect(client.lastError, isA<LspServerExited>());
      // Old generation markers are cleared and requests cannot be sent while
      // a reconnect is in flight.
      expect(markers.markersFor(document, owner: 'lsp:client'), isEmpty);
      await expectLater(
        client.request('test/echo'),
        throwsA(isA<LspConnectionClosed>()),
      );
      expect(client.generation, 1);

      await waitFor(
        () => client.state == LspClientState.running,
        description: 'reconnected',
      );
      await pumpLsp();
      expect(harness.createdCount, 2);
      expect(client.generation, 2);
      expect(client.lastError, isNull);
      expect(states.recorded, contains(LspClientState.restarting));
      expect(states.recorded.last, LspClientState.running);

      final FakeLspServer secondServer = harness.latest;
      expect(secondServer.methodSequence, <String>[
        'initialize',
        'initialized',
        'textDocument/didOpen',
      ]);
      final Map<String, Object?> reopened = Map<String, Object?>.from(
        secondServer.lastNotificationParams(
              'textDocument/didOpen',
            )!['textDocument']
            as Map,
      );
      expect(reopened['uri'], uri);
      expect(reopened['languageId'], 'dart');
      expect(reopened['version'], 0);
      expect(reopened['text'], 'abc');

      secondServer.publishDiagnostics(uri, <Map<String, Object?>>[
        diagnostic(message: 'after restart'),
      ], version: 0);
      await pumpLsp();
      expect(
        markers.markersFor(document, owner: 'lsp:client').single.message,
        'after restart',
      );

      // Document sync works on the new generation too.
      document.applyEdits(insertOp(1, 4, 'd'));
      await pumpLsp();
      final JsonRpcNotification change = secondServer
          .notificationsFor('textDocument/didChange')
          .single;
      expect(
        Map<String, Object?>.from(change.paramsMap!['textDocument'] as Map),
        <String, Object?>{'uri': uri, 'version': 1},
      );

      await client.dispose();
      await harness.closeAll();
      await states.dispose();
      markers.dispose();
    });

    test('exhausts the restart policy, then explicit restart() recovers', () async {
      bool failInitialize = true;
      late final FakeLspServerHarness harness;
      harness = FakeLspServerHarness(
        customize: (FakeLspServer server) {
          if (harness.createdCount > 0 && failInitialize) {
            server.registerRequestHandler('initialize', (
              JsonRpcRequest request,
            ) {
              throw const LspResponseError(-32002, 'server down');
            });
          }
        },
      );
      final LspClient client = makeClient(
        harness,
        restartPolicy: const LspRestartPolicy(
          delays: <Duration>[
            Duration(milliseconds: 5),
            Duration(milliseconds: 5),
          ],
        ),
      );
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      expect(client.state, LspClientState.running);

      final StateRecorder states = StateRecorder(client.onStateChanged);
      await harness.latest.crash();
      await waitFor(
        () => client.state == LspClientState.failed,
        description: 'failed after exhausting restarts',
      );
      // Initial server + two failed restart attempts.
      expect(harness.createdCount, 3);
      expect(client.generation, 1);
      expect(client.lastError, isA<LspResponseError>());
      expect(client.serverCapabilities, isNull);
      expect(states.recorded, <LspClientState>[
        LspClientState.restarting,
        LspClientState.failed,
      ]);
      await expectLater(
        client.request('test/echo'),
        throwsA(isA<LspConnectionClosed>()),
      );

      // Explicit restart resets the backoff and succeeds once the server is up.
      failInitialize = false;
      await client.restart();
      await pumpLsp();
      expect(client.state, LspClientState.running);
      expect(client.generation, 2);
      expect(harness.createdCount, 4);
      expect(client.lastError, isNull);
      expect(
        harness.latest.notificationsFor('textDocument/didOpen'),
        hasLength(1),
      );

      await client.dispose();
      await harness.closeAll();
      await states.dispose();
    });

    test(
      'shutdown during a reconnect attempt stops the client cleanly',
      () async {
        final Completer<Object?> never = Completer<Object?>();
        late final FakeLspServerHarness harness;
        harness = FakeLspServerHarness(
          customize: (FakeLspServer server) {
            if (harness.createdCount > 0) {
              server.registerRequestHandler(
                'initialize',
                (JsonRpcRequest request) => never.future,
              );
            }
          },
        );
        final LspClient client = makeClient(
          harness,
          restartPolicy: const LspRestartPolicy(
            delays: <Duration>[Duration(milliseconds: 5)],
          ),
        );
        await client.start();
        await pumpLsp();
        await harness.latest.crash();
        await waitFor(
          () => client.state == LspClientState.restarting,
          description: 'restarting',
        );
        await waitFor(
          () =>
              harness.createdCount == 2 &&
              harness.latest.requestsFor('initialize').isNotEmpty,
          description: 'restart initialize sent',
        );
        final FakeLspServer secondServer = harness.latest;

        await client.shutdown();
        await pumpLsp();
        expect(client.state, LspClientState.stopped);
        expect(client.connection, isNull);
        expect(client.generation, 1);
        await waitFor(
          () => secondServer.isClosed,
          description: 'aborted reconnect transport closed',
        );
        await client.dispose();
        await harness.closeAll();
      },
    );

    test('a disabled restart policy moves straight to failed', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness();
      final LspClient client = makeClient(harness);
      final Document document = Document.create('abc');
      client.trackDocument(uri, 'dart', document);
      await client.start();
      await pumpLsp();
      expect(client.state, LspClientState.running);

      await harness.latest.crash();
      await waitFor(
        () => client.state == LspClientState.failed,
        description: 'failed without restart',
      );
      expect(client.lastError, isA<LspServerExited>());
      expect(client.generation, 1);
      expect(harness.createdCount, 1);

      // start() from failed connects again without needing restart().
      await client.start();
      await pumpLsp();
      expect(client.state, LspClientState.running);
      expect(client.generation, 2);
      expect(harness.createdCount, 2);
      expect(
        harness.latest.notificationsFor('textDocument/didOpen'),
        hasLength(1),
      );

      await client.dispose();
      await harness.closeAll();
    });
  });
}

Future<Object?> _captureError(Future<Object?> future) async {
  try {
    return await future;
  } catch (error) {
    return error;
  }
}
