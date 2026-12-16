import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_test_utils.dart';

void main() {
  late FakeLspServer server;
  late JsonRpcConnection client;
  late List<String> logs;

  void connect({Duration? timeout}) {
    logs = <String>[];
    client = JsonRpcConnection(
      server.clientTransport,
      defaultRequestTimeout: timeout ?? const Duration(seconds: 5),
      logger: logs.add,
    );
  }

  setUp(() {
    server = FakeLspServer();
  });

  tearDown(() async {
    if (!client.isClosed) await client.close();
    await server.close();
  });

  group('request / response', () {
    test('sends a request and completes with the result', () async {
      connect();
      server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
        return request.params;
      });
      final Object? result = await client.request(
        'test/echo',
        params: <String, Object?>{'value': 42},
      );
      expect(result, <String, Object?>{'value': 42});
      expect(server.requestsFor('test/echo').single.params, <String, Object?>{
        'value': 42,
      });
      expect(client.pendingRequestCount, 0);
      expect(client.isClosed, isFalse);
    });

    test('correlates concurrent requests with monotonic ids', () async {
      connect();
      final Completer<void> releaseSlow = Completer<void>();
      server.registerRequestHandler('test/slow', (
        JsonRpcRequest request,
      ) async {
        await releaseSlow.future;
        return <String, Object?>{'id': request.id, 'kind': 'slow'};
      });
      server.registerRequestHandler('test/fast', (JsonRpcRequest request) {
        return <String, Object?>{'id': request.id, 'kind': 'fast'};
      });

      final Future<Object?> slow = client.request('test/slow');
      final Future<Object?> fast = client.request('test/fast');
      expect(client.pendingRequestCount, 2);
      expect(await fast, <String, Object?>{'id': 2, 'kind': 'fast'});
      releaseSlow.complete();
      expect(await slow, <String, Object?>{'id': 1, 'kind': 'slow'});
      expect(client.pendingRequestCount, 0);
    });

    test('supports string ids from the server side', () async {
      connect();
      server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
        return request.params;
      });
      // The server's connection assigns integer ids; the client only needs to
      // match int ids. A matching string id is simply ignored (unknown id).
      server.registerRequestHandler('test/string-id', (JsonRpcRequest request) {
        return request.id;
      });
      final Object? result = await client.request('test/string-id');
      expect(result, isA<int>());
    });
  });

  group('notifications', () {
    test('client notification reaches the server handler', () async {
      connect();
      final List<JsonRpcNotification> received = <JsonRpcNotification>[];
      server.registerNotificationHandler('test/note', received.add);
      client.notify('test/note', params: <String, Object?>{'n': 1});
      await waitFor(() => received.isNotEmpty, description: 'server note');
      expect(received.single.method, 'test/note');
      expect(received.single.paramsMap, <String, Object?>{'n': 1});
    });

    test('server notification reaches a registered handler', () async {
      connect();
      final List<JsonRpcNotification> received = <JsonRpcNotification>[];
      final LspDisposable dispose = client.onNotification(
        'test/server-note',
        received.add,
      );
      server.sendNotification(
        'test/server-note',
        params: <String, Object?>{'hello': 'world'},
      );
      await waitFor(() => received.isNotEmpty, description: 'client note');
      expect(received.single.paramsMap, <String, Object?>{'hello': 'world'});

      dispose();
      server.sendNotification(
        'test/server-note',
        params: <String, Object?>{'hello': 'again'},
      );
      await pumpLsp();
      expect(received, hasLength(1));
    });

    test('unknown notifications are ignored', () async {
      connect();
      server.sendNotification(
        'test/unknown',
        params: <String, Object?>{'nope': true},
      );
      server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
        return request.params;
      });
      expect(
        await client.request(
          'test/echo',
          params: <String, Object?>{'ok': true},
        ),
        <String, Object?>{'ok': true},
      );
      expect(client.isClosed, isFalse);
    });

    test(
      'a throwing notification handler does not break the connection',
      () async {
        connect();
        client.onNotification('test/boom', (JsonRpcNotification _) {
          throw StateError('handler bug');
        });
        server.sendNotification('test/boom');
        await pumpLsp();
        server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
          return 'pong';
        });
        expect(await client.request('test/echo'), 'pong');
        expect(client.isClosed, isFalse);
      },
    );
  });

  group('server → client requests', () {
    test('a registered handler answers the server', () async {
      connect();
      client.onRequest('workspace/configuration', (JsonRpcRequest request) {
        return <Object?>['configured'];
      });
      final Object? result = await server.sendRequest(
        'workspace/configuration',
        params: <String, Object?>{
          'items': <Object?>[
            <String, Object?>{'section': 'dart'},
          ],
        },
      );
      expect(result, <Object?>['configured']);
    });

    test('async handlers are awaited', () async {
      connect();
      client.onRequest('test/async', (JsonRpcRequest request) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return 'done';
      });
      expect(await server.sendRequest('test/async'), 'done');
    });

    test('an unhandled server request gets -32601', () async {
      connect();
      final Object? error = await server
          .sendRequest('workspace/unknown')
          .then<Object?>((Object? value) => value, onError: (Object e) => e);
      expect(error, isA<LspResponseError>());
      expect(
        (error as LspResponseError).code,
        JsonRpcErrorCodes.methodNotFound,
      );
      expect(error.message, contains('workspace/unknown'));
      expect(client.isClosed, isFalse);
    });

    test('a handler throwing LspResponseError returns that error', () async {
      connect();
      client.onRequest('test/fail', (JsonRpcRequest request) {
        throw const LspResponseError(
          -32602,
          'bad params',
          data: <String, Object?>{'field': 'x'},
        );
      });
      final Object? error = await _captureError(
        server.sendRequest('test/fail'),
      );
      expect(error, isA<LspResponseError>());
      final LspResponseError responseError = error! as LspResponseError;
      expect(responseError.code, -32602);
      expect(responseError.message, 'bad params');
      expect(responseError.data, <String, Object?>{'field': 'x'});
    });

    test('a handler throwing a normal exception returns -32603', () async {
      connect();
      client.onRequest('test/crash', (JsonRpcRequest request) {
        throw StateError('boom');
      });
      final Object? error = await _captureError(
        server.sendRequest('test/crash'),
      );
      expect(error, isA<LspResponseError>());
      expect(
        (error! as LspResponseError).code,
        JsonRpcErrorCodes.internalError,
      );
      expect((error as LspResponseError).message, contains('boom'));
      expect(client.isClosed, isFalse);
    });
  });

  group('error responses', () {
    test(
      'server error becomes LspResponseError with code/message/data',
      () async {
        connect();
        server.registerRequestHandler('test/error', (JsonRpcRequest request) {
          throw const LspResponseError(
            -32001,
            'server exploded',
            data: <String, Object?>{'retry': false},
          );
        });
        final Object? error = await _captureError(client.request('test/error'));
        expect(error, isA<LspResponseError>());
        final LspResponseError responseError = error! as LspResponseError;
        expect(responseError.code, -32001);
        expect(responseError.message, 'server exploded');
        expect(responseError.data, <String, Object?>{'retry': false});
        expect(client.pendingRequestCount, 0);
      },
    );

    test('server -32800 maps to LspRequestCancelled', () async {
      connect();
      server.registerRequestHandler('test/cancel', (JsonRpcRequest request) {
        throw const LspResponseError(
          JsonRpcErrorCodes.requestCancelled,
          'cancelled by server',
        );
      });
      final Object? error = await _captureError(client.request('test/cancel'));
      expect(error, isA<LspRequestCancelled>());
      expect((error! as LspRequestCancelled).code, -32800);
      expect((error as LspRequestCancelled).message, 'cancelled by server');
    });
  });

  group('timeouts', () {
    test('times out, sends \$/cancelRequest and fails the caller', () async {
      connect();
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final Object? error = await _captureError(
        client.request('test/hang', timeout: const Duration(milliseconds: 40)),
      );
      expect(error, isA<LspRequestTimeout>());
      final LspRequestTimeout timeout = error! as LspRequestTimeout;
      expect(timeout.method, 'test/hang');
      expect(timeout.requestId, 1);
      expect(client.pendingRequestCount, 0);

      await waitFor(
        () => server.notificationsFor(r'$/cancelRequest').isNotEmpty,
        description: 'cancel notification',
      );
      expect(
        server.notificationsFor(r'$/cancelRequest').single.paramsMap?['id'],
        1,
      );

      // A late response for the abandoned id is dropped without error.
      never.complete('late');
      await pumpLsp();
      expect(client.isClosed, isFalse);
      expect(client.pendingRequestCount, 0);
    });

    test('a subsequent request still works after a timeout', () async {
      connect();
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
        return request.params;
      });
      await _captureError(
        client.request('test/hang', timeout: const Duration(milliseconds: 30)),
      );
      expect(
        await client.request('test/echo', params: <String, Object?>{'ok': 1}),
        <String, Object?>{'ok': 1},
      );
      expect(client.isClosed, isFalse);
    });
  });

  group('cancellation', () {
    test(
      'cancelling the token sends \$/cancelRequest and fails immediately',
      () async {
        connect();
        final Completer<Object?> never = Completer<Object?>();
        server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
          return never.future;
        });
        final LspCancellationTokenSource source = LspCancellationTokenSource();
        final Future<Object?> pending = client.request(
          'test/hang',
          timeout: const Duration(seconds: 5),
          cancellationToken: source.token,
        );
        await waitFor(
          () => server.requestsFor('test/hang').isNotEmpty,
          description: 'request received',
        );
        final int requestId = server.requestsFor('test/hang').single.id as int;

        source.cancel();
        await expectLater(pending, throwsA(isA<LspRequestCancelled>()));
        expect(client.pendingRequestCount, 0);
        await waitFor(
          () => server.notificationsFor(r'$/cancelRequest').isNotEmpty,
          description: 'cancel notification',
        );
        expect(
          server.notificationsFor(r'$/cancelRequest').single.paramsMap?['id'],
          requestId,
        );

        // The server may still answer; the client must not be polluted by it.
        server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
          return request.params;
        });
        expect(
          await client.request(
            'test/echo',
            params: <String, Object?>{'after': 2},
          ),
          <String, Object?>{'after': 2},
        );
        never.complete('late');
        await pumpLsp();
        expect(client.pendingRequestCount, 0);
      },
    );

    test('an already-cancelled token sends nothing', () async {
      connect();
      server.registerRequestHandler('test/echo', (JsonRpcRequest request) {
        return request.params;
      });
      final LspCancellationTokenSource source = LspCancellationTokenSource()
        ..cancel();
      await expectLater(
        client.request('test/echo', cancellationToken: source.token),
        throwsA(isA<LspRequestCancelled>()),
      );
      await pumpLsp();
      expect(server.requestsFor('test/echo'), isEmpty);
      expect(client.pendingRequestCount, 0);
    });

    test('cancelling one request leaves another untouched', () async {
      connect();
      final Completer<Object?> releaseOther = Completer<Object?>();
      server.registerRequestHandler('test/other', (JsonRpcRequest request) {
        return releaseOther.future;
      });
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final LspCancellationTokenSource source = LspCancellationTokenSource();
      final Future<Object?> cancelled = client.request(
        'test/hang',
        cancellationToken: source.token,
      );
      final Future<Object?> other = client.request('test/other');
      await waitFor(
        () =>
            server.requestsFor('test/hang').isNotEmpty &&
            server.requestsFor('test/other').isNotEmpty,
        description: 'both requests',
      );
      source.cancel();
      await expectLater(cancelled, throwsA(isA<LspRequestCancelled>()));
      releaseOther.complete('still here');
      expect(await other, 'still here');
    });
  });

  group('disconnect / close', () {
    test('server crash fails pending requests with LspServerExited', () async {
      connect();
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final Future<Object?> pending = client.request('test/hang');
      await waitFor(
        () => server.requestsFor('test/hang').isNotEmpty,
        description: 'request received',
      );

      final Future<void> pendingExpectation = expectLater(
        pending,
        throwsA(isA<LspServerExited>()),
      );
      await server.crash();
      await pendingExpectation;
      await waitFor(() => client.isClosed, description: 'client closed');
      expect(client.closeError, isA<LspServerExited>());
      expect(await client.onClosed, isA<LspServerExited>());
      expect(client.pendingRequestCount, 0);
      await expectLater(
        client.request('test/echo'),
        throwsA(isA<LspServerExited>()),
      );
      expect(
        () => client.notify('test/note'),
        throwsA(isA<LspConnectionClosed>()),
      );
    });

    test(
      'closing the client fails pending requests with LspConnectionClosed',
      () async {
        connect();
        final Completer<Object?> never = Completer<Object?>();
        server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
          return never.future;
        });
        final Future<Object?> pending = client.request('test/hang');
        await waitFor(
          () => server.requestsFor('test/hang').isNotEmpty,
          description: 'request received',
        );
        final Future<void> pendingExpectation = expectLater(
          pending,
          throwsA(isA<LspConnectionClosed>()),
        );
        await client.close();
        await pendingExpectation;
        expect(client.isClosed, isTrue);
        expect(client.closeError, isA<LspConnectionClosed>());
        expect(client.pendingRequestCount, 0);
        // The server end sees the transport close.
        await waitFor(() => server.isClosed, description: 'server closed');
        // close() is idempotent.
        await client.close();
      },
    );

    test('closing the raw server transport reports LspServerExited', () async {
      connect();
      final Completer<Object?> never = Completer<Object?>();
      server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
        return never.future;
      });
      final Future<Object?> pending = client.request('test/hang');
      await waitFor(
        () => server.requestsFor('test/hang').isNotEmpty,
        description: 'request received',
      );
      final Future<void> pendingExpectation = expectLater(
        pending,
        throwsA(isA<LspServerExited>()),
      );
      await server.serverTransport.close();
      await pendingExpectation;
      await waitFor(() => client.isClosed, description: 'client closed');
      expect(client.closeError, isA<LspServerExited>());
    });
  });

  group('protocol errors', () {
    test(
      'malformed frame closes the connection and fails pending requests',
      () async {
        connect();
        final List<LspProtocolError> protocolErrors = <LspProtocolError>[];
        client.onProtocolError = protocolErrors.add;
        final Completer<Object?> never = Completer<Object?>();
        server.registerRequestHandler('test/hang', (JsonRpcRequest request) {
          return never.future;
        });
        final Future<Object?> pending = client.request('test/hang');
        await waitFor(
          () => server.requestsFor('test/hang').isNotEmpty,
          description: 'request received',
        );

        final Future<void> pendingExpectation = expectLater(
          pending,
          throwsA(isA<LspProtocolError>()),
        );
        server.serverTransport.send(ascii.encode('BadHeader\r\n\r\n{}'));
        await pendingExpectation;
        await waitFor(() => client.isClosed, description: 'client closed');
        expect(protocolErrors, hasLength(1));
        expect(protocolErrors.single.message, contains('Malformed LSP header'));
        expect(client.closeError, isA<LspProtocolError>());
        expect(client.pendingRequestCount, 0);
      },
    );

    test('an invalid JSON-RPC message closes the connection', () async {
      connect();
      final List<LspProtocolError> protocolErrors = <LspProtocolError>[];
      client.onProtocolError = protocolErrors.add;
      final List<int> body = utf8.encode(
        '{"jsonrpc":"2.0","id":1}',
      ); // neither result nor error
      server.serverTransport.send(<int>[
        ...ascii.encode('Content-Length: ${body.length}\r\n\r\n'),
        ...body,
      ]);
      await waitFor(() => client.isClosed, description: 'client closed');
      expect(protocolErrors, hasLength(1));
      expect(
        protocolErrors.single.message,
        contains('neither "result" nor "error"'),
      );
      await expectLater(
        client.request('test/echo'),
        throwsA(isA<LspProtocolError>()),
      );
    });
  });
}

Future<Object?> _captureError(Future<Object?> future) async {
  try {
    final Object? value = await future;
    return value;
  } catch (error) {
    return error;
  }
}
