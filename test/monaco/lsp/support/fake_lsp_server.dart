// Scriptable in-memory language server backed by the real LSP core.
//
// The server side uses a second [JsonRpcConnection] over an
// [InMemoryTransportPair], so client tests exercise the real framing,
// JSON-RPC, cancellation and disconnect paths instead of a hand-written stub.

import 'dart:async';

import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

/// Server-side request handler. The return value becomes the `result`.
typedef FakeRequestHandler = FutureOr<Object?> Function(JsonRpcRequest request);

/// One fake language server + the client end of its in-memory transport.
class FakeLspServer {
  FakeLspServer({
    this.capabilities = const <String, Object?>{'textDocumentSync': 2},
    this.logger,
  }) {
    pair = InMemoryTransportPair();
    connection = JsonRpcConnection(pair.server, logger: logger);
    _registerDefaults();
  }

  /// Capabilities returned from `initialize` by default.
  final Map<String, Object?> capabilities;
  final void Function(String message)? logger;

  late final InMemoryTransportPair pair;
  late final JsonRpcConnection connection;

  /// Chronological request/notification log:
  /// `{'kind': 'request'|'notification', 'method': …, 'params': …}`.
  final List<Map<String, Object?>> events = <Map<String, Object?>>[];
  final List<JsonRpcRequest> requests = <JsonRpcRequest>[];
  final List<JsonRpcNotification> notifications = <JsonRpcNotification>[];

  bool _exitReceived = false;

  /// Client end to hand to the client's transport factory.
  LspTransport get clientTransport => pair.client;

  /// Server end (used to simulate a crash by closing the transport).
  LspTransport get serverTransport => pair.server;

  bool get exitReceived => _exitReceived;

  bool get isClosed => connection.isClosed;

  /// Methods in the exact order the client sent them.
  List<String> get methodSequence => <String>[
    for (final Map<String, Object?> event in events) event['method'] as String,
  ];

  List<JsonRpcRequest> requestsFor(String method) => <JsonRpcRequest>[
    for (final JsonRpcRequest request in requests)
      if (request.method == method) request,
  ];

  List<JsonRpcNotification> notificationsFor(String method) =>
      <JsonRpcNotification>[
        for (final JsonRpcNotification notification in notifications)
          if (notification.method == method) notification,
      ];

  /// Params of the last notification with [method], or `null`.
  Map<String, Object?>? lastNotificationParams(String method) {
    final List<JsonRpcNotification> matching = notificationsFor(method);
    return matching.isEmpty ? null : matching.last.paramsMap;
  }

  /// Params of the last request with [method], or `null`.
  Map<String, Object?>? lastRequestParams(String method) {
    final List<JsonRpcRequest> matching = requestsFor(method);
    return matching.isEmpty ? null : matching.last.paramsMap;
  }

  /// Registers (or replaces) a handler for a client request.
  void registerRequestHandler(String method, FakeRequestHandler handler) {
    connection.onRequest(method, (JsonRpcRequest request) {
      _record(request);
      return handler(request);
    });
  }

  /// Registers (or replaces) a handler for a client notification.
  void registerNotificationHandler(
    String method,
    void Function(JsonRpcNotification notification)? handler,
  ) {
    connection.onNotification(method, (JsonRpcNotification notification) {
      _record(notification);
      handler?.call(notification);
    });
  }

  /// Sends `textDocument/publishDiagnostics` to the client.
  void publishDiagnostics(
    String uri,
    List<Map<String, Object?>> diagnostics, {
    int? version,
  }) {
    connection.notify(
      'textDocument/publishDiagnostics',
      params: <String, Object?>{
        'uri': uri,
        'diagnostics': diagnostics,
        'version': ?version,
      },
    );
  }

  /// Sends an arbitrary notification to the client.
  void sendNotification(String method, {Object? params}) {
    connection.notify(method, params: params);
  }

  /// Sends a server→client request and awaits the client's response.
  Future<Object?> sendRequest(String method, {Object? params}) =>
      connection.request(method, params: params);

  /// Simulates a server crash: the transport closes without a graceful
  /// `shutdown`/`exit` handshake.
  Future<void> crash() => connection.close(reason: 'simulated crash');

  /// Closes the server (and therefore the transport) if still open.
  Future<void> close() => connection.close();

  void _registerDefaults() {
    registerRequestHandler('initialize', (JsonRpcRequest request) {
      return <String, Object?>{
        'capabilities': capabilities,
        'serverInfo': <String, Object?>{'name': 'fake-lsp', 'version': '0.1.0'},
      };
    });
    registerRequestHandler('shutdown', (JsonRpcRequest request) => null);
    for (final String method in <String>[
      'initialized',
      'exit',
      'textDocument/didOpen',
      'textDocument/didChange',
      'textDocument/didClose',
      r'$/cancelRequest',
    ]) {
      registerNotificationHandler(
        method,
        method == 'exit'
            ? (JsonRpcNotification _) => _exitReceived = true
            : null,
      );
    }
  }

  void _record(JsonRpcMessage message) {
    if (message is JsonRpcRequest) {
      requests.add(message);
      events.add(<String, Object?>{
        'kind': 'request',
        'method': message.method,
        'params': message.params,
      });
    } else if (message is JsonRpcNotification) {
      notifications.add(message);
      events.add(<String, Object?>{
        'kind': 'notification',
        'method': message.method,
        'params': message.params,
      });
    }
  }
}

/// Creates a fresh [FakeLspServer] for every transport the client asks for,
/// which is what makes reconnect tests work.
class FakeLspServerHarness {
  FakeLspServerHarness({
    this.capabilities = const <String, Object?>{'textDocumentSync': 2},
    this.customize,
  });

  final Map<String, Object?> capabilities;

  /// Hook to register custom handlers on each new server.
  final void Function(FakeLspServer server)? customize;

  final List<FakeLspServer> servers = <FakeLspServer>[];

  int get createdCount => servers.length;

  FakeLspServer get latest => servers.last;

  Future<LspTransport> createTransport() async {
    final FakeLspServer server = FakeLspServer(capabilities: capabilities);
    customize?.call(server);
    servers.add(server);
    return server.clientTransport;
  }

  Future<void> closeAll() async {
    for (final FakeLspServer server in List<FakeLspServer>.of(servers)) {
      await server.close();
    }
  }
}
