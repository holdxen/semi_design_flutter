// Transport abstraction for the byte stream underneath JSON-RPC.
//
// A transport moves opaque bytes; framing ([LspFrameCodec]) is layered on top
// by [JsonRpcConnection]. Implementations: in-memory (tests, in-process fake
// servers), stdio (desktop language servers) and later WebSocket/web workers.

/// Byte-oriented connection to a language server.
///
/// Lifecycle: [start] first, then the connection subscribes to [incoming].
/// [onExit] completes when the *remote* side (or the process) ends; [close]
/// tears the transport down from the local side and releases resources.
abstract interface class LspTransport {
  /// Raw bytes arriving from the server. Single-subscription; each transport is
  /// consumed by exactly one [JsonRpcConnection].
  Stream<List<int>> get incoming;

  /// Completes when the peer exits (process exit / transport closed).
  Future<void> get onExit;

  /// Whether the peer has exited already. Lets a connection tell a server crash
  /// (`LspServerExited`) apart from a generic stream close without racing.
  bool get hasExited;

  /// Process exit code when the transport can report one.
  int? get exitCode;

  /// Starts the underlying process/socket. Must be called before sending.
  Future<void> start();

  /// Sends raw bytes to the server.
  ///
  /// Throws [StateError] when the transport is closed.
  void send(List<int> bytes);

  /// Closes the transport and releases resources. Idempotent.
  Future<void> close();
}
