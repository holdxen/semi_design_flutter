// JSON-RPC 2.0 peer on top of a framed byte transport.
//
// The connection is symmetric: the client uses it to send requests/notifications
// and to answer server→client requests, while an in-process fake server can use
// the same class on the other side of an [InMemoryTransportPair].
//
// Responsibilities:
//  * framing + message dispatch ([LspFrameCodec], [JsonRpcMessage]);
//  * request/response correlation by id, with per-request timeout and
//    cancellation (`$/cancelRequest`);
//  * notification handlers and server→client request handlers (unhandled
//    requests get `-32601`);
//  * failing every pending request when the transport closes or the server
//    exits, and exposing the close reason through [onClosed].

import 'dart:async';

import '../framing/lsp_frame_codec.dart';
import '../lsp_cancellation.dart';
import '../lsp_disposable.dart';
import '../lsp_errors.dart';
import '../transport/lsp_transport.dart';
import 'json_rpc_messages.dart';

/// Handles a server→client notification. Errors are logged, never fatal.
typedef JsonRpcNotificationHandler = FutureOr<void> Function(
  JsonRpcNotification notification,
);

/// Handles a server→client request. The returned value becomes `result`.
///
/// Throw [LspResponseError] to answer with a specific JSON-RPC error; any
/// other throw becomes `-32603` internal error.
typedef JsonRpcRequestHandler = FutureOr<Object?> Function(
  JsonRpcRequest request,
);

/// A bidirectional JSON-RPC 2.0 connection over an [LspTransport].
class JsonRpcConnection {
  /// Subscribes to [transport] immediately; call `transport.start()` first
  /// (in-memory transports are ready without it).
  JsonRpcConnection(
    this.transport, {
    this.defaultRequestTimeout = const Duration(seconds: 10),
    int maxMessageBytes = LspFrameCodec.defaultMaxMessageBytes,
    this.logger,
  }) : _codec = LspFrameCodec(maxMessageBytes: maxMessageBytes),
       assert(maxMessageBytes > 0) {
    _incomingSubscription = transport.incoming.listen(
      _onIncomingData,
      onError: _onTransportError,
      onDone: _onIncomingDone,
      cancelOnError: false,
    );
    unawaited(transport.onExit.then((_) => _onTransportExit()));
  }

  /// Transport this connection reads from and writes to.
  final LspTransport transport;

  /// Timeout used by [request] when no per-request timeout is supplied.
  final Duration? defaultRequestTimeout;

  /// Optional diagnostic log sink (protocol errors, unhandled messages, …).
  final void Function(String message)? logger;

  final LspFrameCodec _codec;
  final Map<int, _PendingRequest> _pending = <int, _PendingRequest>{};
  final Map<String, JsonRpcNotificationHandler> _notificationHandlers =
      <String, JsonRpcNotificationHandler>{};
  final Map<String, JsonRpcRequestHandler> _requestHandlers =
      <String, JsonRpcRequestHandler>{};
  final Completer<LspException> _closedCompleter = Completer<LspException>();

  StreamSubscription<List<int>>? _incomingSubscription;
  int _nextId = 1;
  bool _closed = false;
  LspException? _closeError;

  /// Called once when a framing/JSON-RPC protocol error terminates the
  /// connection. The connection is closed right after the callback returns.
  void Function(LspProtocolError error)? onProtocolError;

  /// Next id that will be assigned to a client-initiated request.
  int get nextRequestId => _nextId;

  /// Whether the connection has been closed (locally or by the peer).
  bool get isClosed => _closed;

  /// Why the connection closed, once it has.
  LspException? get closeError => _closeError;

  /// Completes with the reason the connection closed. Never completes before
  /// the connection closes and never completes with an error.
  Future<LspException> get onClosed => _closedCompleter.future;

  /// Number of requests still waiting for a response.
  int get pendingRequestCount => _pending.length;

  /// Sends a request and completes with its `result`.
  ///
  /// Fails with:
  ///  * [LspRequestCancelled] when [cancellationToken] fires (a
  ///    `$/cancelRequest` notification is sent and the caller does not wait
  ///    for the server);
  ///  * [LspRequestTimeout] when [timeout] (default [defaultRequestTimeout])
  ///    elapses (a `$/cancelRequest` is sent);
  ///  * [LspResponseError] / [LspRequestCancelled] for a server error
  ///    response (`-32800` maps to [LspRequestCancelled]);
  ///  * [LspConnectionClosed] / [LspServerExited] / [LspProtocolError] when the
  ///    connection ends before a response arrives.
  Future<Object?> request(
    String method, {
    Object? params,
    Duration? timeout,
    LspCancellationToken? cancellationToken,
  }) {
    if (_closed) {
      return Future<Object?>.error(_closeError ?? const LspConnectionClosed());
    }
    if (cancellationToken?.isCancelled ?? false) {
      return Future<Object?>.error(const LspRequestCancelled());
    }

    final int id = _nextId++;
    final Completer<Object?> completer = Completer<Object?>();
    final Duration? effectiveTimeout = timeout ?? defaultRequestTimeout;
    Timer? timer;
    if (effectiveTimeout != null) {
      timer = Timer(effectiveTimeout, () {
        _failPending(
          id,
          LspRequestTimeout(
            requestId: id,
            method: method,
            timeout: effectiveTimeout,
          ),
        );
      });
    }
    _pending[id] = _PendingRequest(method, completer, timer);

    if (cancellationToken != null) {
      unawaited(
        cancellationToken.whenCancelled.then((_) {
          if (_pending.containsKey(id)) {
            _failPending(id, const LspRequestCancelled());
          }
        }),
      );
    }

    try {
      _send(JsonRpcRequest(id: id, method: method, params: params));
    } catch (error) {
      _pending.remove(id);
      timer?.cancel();
      return Future<Object?>.error(
        error is LspException
            ? error
            : LspConnectionClosed('Failed to send request "$method": $error'),
      );
    }
    return completer.future;
  }

  /// Sends a one-way notification.
  ///
  /// Throws [LspConnectionClosed] when the connection is already closed.
  void notify(String method, {Object? params}) {
    _send(JsonRpcNotification(method: method, params: params));
  }

  /// Registers [handler] for a server→client notification.
  ///
  /// Returns a disposer that removes the handler if it is still the active
  /// one. Registering a second handler for the same method replaces the first.
  LspDisposable onNotification(
    String method,
    JsonRpcNotificationHandler handler,
  ) {
    _notificationHandlers[method] = handler;
    return () {
      if (identical(_notificationHandlers[method], handler)) {
        _notificationHandlers.remove(method);
      }
    };
  }

  /// Registers [handler] for a server→client request.
  ///
  /// Requests without a handler receive `-32601` (method not found).
  LspDisposable onRequest(String method, JsonRpcRequestHandler handler) {
    _requestHandlers[method] = handler;
    return () {
      if (identical(_requestHandlers[method], handler)) {
        _requestHandlers.remove(method);
      }
    };
  }

  /// Closes the connection and the underlying transport.
  ///
  /// Fails every pending request with [LspConnectionClosed]. Idempotent.
  Future<void> close({String reason = 'Connection closed by client'}) async {
    if (_closed) {
      await _closedCompleter.future;
      return;
    }
    await _shutdown(LspConnectionClosed(reason), closeTransport: true);
  }

  // ---------------------------------------------------------------------------
  // Outgoing
  // ---------------------------------------------------------------------------

  void _send(JsonRpcMessage message) {
    if (_closed) {
      throw _closeError ?? const LspConnectionClosed();
    }
    final List<int> bytes = LspFrameCodec.encodeFrame(message.toJson());
    try {
      transport.send(bytes);
    } catch (error) {
      throw LspConnectionClosed(
        'Failed to send ${message.runtimeType}: $error',
      );
    }
  }

  void _trySend(JsonRpcMessage message) {
    try {
      _send(message);
    } catch (error) {
      _log('Failed to send ${message.runtimeType}: $error');
    }
  }

  void _sendErrorResponse(Object id, int code, String message, [Object? data]) {
    _trySend(
      JsonRpcErrorResponse(
        id: id,
        error: JsonRpcError(code: code, message: message, data: data),
      ),
    );
  }

  void _sendCancelNotification(int id) {
    if (_closed) return;
    try {
      notify(r'$/cancelRequest', params: <String, Object?>{'id': id});
    } catch (error) {
      _log('Failed to send \$/cancelRequest for id $id: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // Incoming
  // ---------------------------------------------------------------------------

  void _onIncomingData(List<int> chunk) {
    if (_closed) return;
    final List<Map<String, Object?>> rawMessages;
    try {
      rawMessages = _codec.add(chunk);
    } on LspProtocolError catch (error) {
      _handleProtocolError(error);
      return;
    }
    for (final Map<String, Object?> raw in rawMessages) {
      if (_closed) break;
      final JsonRpcMessage message;
      try {
        message = JsonRpcMessage.fromJson(raw);
      } on LspProtocolError catch (error) {
        _handleProtocolError(error);
        break;
      }
      _dispatch(message);
    }
  }

  void _handleProtocolError(LspProtocolError error) {
    _log('Protocol error: ${error.message}');
    onProtocolError?.call(error);
    unawaited(_shutdown(error, closeTransport: true));
  }

  void _dispatch(JsonRpcMessage message) {
    switch (message) {
      case JsonRpcRequest():
        _handleRequest(message);
      case JsonRpcNotification():
        _handleNotification(message);
      case JsonRpcResponse():
        _handleResponse(message);
      case JsonRpcErrorResponse():
        _handleErrorResponse(message);
    }
  }

  void _handleResponse(JsonRpcResponse response) {
    final _PendingRequest? pending = response.id is int
        ? _pending.remove(response.id)
        : null;
    if (pending == null) {
      _log('Ignoring response for unknown request id ${response.id}');
      return;
    }
    pending.timer?.cancel();
    if (!pending.completer.isCompleted) {
      pending.completer.complete(response.result);
    }
  }

  void _handleErrorResponse(JsonRpcErrorResponse response) {
    final _PendingRequest? pending = response.id is int
        ? _pending.remove(response.id)
        : null;
    if (pending == null) {
      _log('Ignoring error response for unknown request id ${response.id}');
      return;
    }
    pending.timer?.cancel();
    if (!pending.completer.isCompleted) {
      final JsonRpcError error = response.error;
      pending.completer.completeError(
        error.code == JsonRpcErrorCodes.requestCancelled
            ? LspRequestCancelled(error.message, error.data)
            : LspResponseError(error.code, error.message, data: error.data),
      );
    }
  }

  void _handleNotification(JsonRpcNotification notification) {
    final JsonRpcNotificationHandler? handler =
        _notificationHandlers[notification.method];
    if (handler == null) {
      _log('Unhandled notification: ${notification.method}');
      return;
    }
    try {
      final FutureOr<void> result = handler(notification);
      if (result is Future<void>) {
        unawaited(
          result.catchError((Object error, StackTrace stackTrace) {
            _log(
              'Notification handler for ${notification.method} failed: '
              '$error\n$stackTrace',
            );
          }),
        );
      }
    } catch (error, stackTrace) {
      _log(
        'Notification handler for ${notification.method} failed: '
        '$error\n$stackTrace',
      );
    }
  }

  void _handleRequest(JsonRpcRequest request) {
    final JsonRpcRequestHandler? handler = _requestHandlers[request.method];
    if (handler == null) {
      _sendErrorResponse(
        request.id,
        JsonRpcErrorCodes.methodNotFound,
        'Method not found: ${request.method}',
      );
      return;
    }
    Future<Object?>.sync(() => handler(request)).then(
      (Object? result) {
        if (!_closed) _trySend(JsonRpcResponse(id: request.id, result: result));
      },
      onError: (Object error, StackTrace stackTrace) {
        if (_closed) return;
        if (error is LspResponseError) {
          _sendErrorResponse(request.id, error.code, error.message, error.data);
        } else {
          _log(
            'Request handler for ${request.method} failed: '
            '$error\n$stackTrace',
          );
          _sendErrorResponse(
            request.id,
            JsonRpcErrorCodes.internalError,
            'Internal error: $error',
          );
        }
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Timeout / cancellation / shutdown
  // ---------------------------------------------------------------------------

  void _failPending(int id, LspException error) {
    final _PendingRequest? pending = _pending.remove(id);
    if (pending == null) return;
    pending.timer?.cancel();
    // Tell the server the request is abandoned (it may still answer; the
    // response is dropped as an unknown id). Sent for both timeouts and
    // caller-initiated cancellation, matching LSP's `$/cancelRequest`.
    _sendCancelNotification(id);
    if (!pending.completer.isCompleted) {
      pending.completer.completeError(error);
    }
  }

  void _onTransportError(Object error, StackTrace stackTrace) {
    if (_closed) return;
    _log('Transport error: $error');
    unawaited(
      _shutdown(
        LspConnectionClosed('LSP transport error: $error'),
        closeTransport: true,
      ),
    );
  }

  Future<void> _onIncomingDone() async {
    if (_closed) return;
    // Give a concurrent process-exit signal a moment to arrive so pending
    // requests report `LspServerExited` instead of a generic stream close.
    if (!transport.hasExited) {
      try {
        await transport.onExit.timeout(const Duration(milliseconds: 100));
      } catch (_) {
        // Timed out: the peer closed its output without exiting.
      }
    }
    if (_closed) return;
    if (transport.hasExited) {
      await _shutdown(
        LspServerExited(
          exitCode: transport.exitCode,
          message: 'LSP server exited',
        ),
        closeTransport: true,
      );
    } else {
      await _shutdown(
        const LspConnectionClosed('LSP transport stream closed'),
        closeTransport: true,
      );
    }
  }

  void _onTransportExit() {
    if (_closed) return;
    unawaited(
      _shutdown(
        LspServerExited(
          exitCode: transport.exitCode,
          message: 'LSP server exited',
        ),
        closeTransport: true,
      ),
    );
  }

  Future<void> _shutdown(
    LspException error, {
    required bool closeTransport,
  }) async {
    if (_closed) return;
    _closed = true;
    _closeError = error;
    _codec.reset();

    final StreamSubscription<List<int>>? subscription = _incomingSubscription;
    _incomingSubscription = null;
    await subscription?.cancel();

    final List<_PendingRequest> pending = _pending.values.toList(
      growable: false,
    );
    _pending.clear();
    for (final _PendingRequest entry in pending) {
      entry.timer?.cancel();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(error);
      }
    }
    if (!_closedCompleter.isCompleted) _closedCompleter.complete(error);

    if (closeTransport) {
      try {
        await transport.close();
      } catch (closeError) {
        _log('Failed to close transport: $closeError');
      }
    }
  }

  void _log(String message) => logger?.call(message);
}

class _PendingRequest {
  _PendingRequest(this.method, this.completer, this.timer);

  final String method;
  final Completer<Object?> completer;
  final Timer? timer;
}
