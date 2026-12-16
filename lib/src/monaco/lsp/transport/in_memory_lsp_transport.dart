// In-memory transport pair for tests and in-process fake language servers.
//
// The two sides are symmetric: bytes sent on one side arrive on the other.
// Closing either side closes both, completes both `onExit` futures and ends
// both incoming streams (queued bytes are still delivered first). This mirrors
// a crashed/closed server process closely enough for connection-level tests.

import 'dart:async';

import 'lsp_transport.dart';

/// Creates the two ends of an in-memory byte pipe.
class InMemoryTransportPair {
  InMemoryTransportPair() {
    client = InMemoryLspTransport._('client');
    server = InMemoryLspTransport._('server');
    client._peer = server;
    server._peer = client;
  }

  /// The client end handed to [LspClient]/[JsonRpcConnection].
  late final InMemoryLspTransport client;

  /// The server end used by a fake server's [JsonRpcConnection].
  late final InMemoryLspTransport server;
}

/// One end of an [InMemoryTransportPair].
class InMemoryLspTransport implements LspTransport {
  InMemoryLspTransport._(this._label);

  final String _label;
  final StreamController<List<int>> _incoming = StreamController<List<int>>();
  final Completer<void> _exit = Completer<void>();

  InMemoryLspTransport? _peer;
  bool _closed = false;
  bool _hasExited = false;

  @override
  Stream<List<int>> get incoming => _incoming.stream;

  @override
  Future<void> get onExit => _exit.future;

  @override
  bool get hasExited => _hasExited;

  @override
  int? get exitCode => _hasExited ? 0 : null;

  @override
  Future<void> start() async {}

  @override
  void send(List<int> bytes) {
    if (_closed) {
      throw StateError('InMemoryLspTransport($_label) is closed');
    }
    final InMemoryLspTransport? peer = _peer;
    if (peer == null || peer._closed) {
      throw StateError('InMemoryLspTransport($_label) peer is closed');
    }
    // Copy so a caller mutating its buffer cannot corrupt an in-flight frame.
    peer._incoming.add(List<int>.of(bytes));
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _hasExited = true;
    if (!_exit.isCompleted) _exit.complete();

    final InMemoryLspTransport? peer = _peer;
    if (peer != null && !peer._closed) {
      peer._closed = true;
      peer._hasExited = true;
      // Complete the peer's exit signal before ending its stream so a
      // connection can classify the event as `LspServerExited`.
      if (!peer._exit.isCompleted) peer._exit.complete();
      if (!peer._incoming.isClosed) await peer._incoming.close();
    }
    if (!_incoming.isClosed) await _incoming.close();
  }
}
