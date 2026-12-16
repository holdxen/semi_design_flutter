// Error types shared by the LSP framing, JSON-RPC and client layers.
//
// Pure Dart (no Flutter imports) so the LSP core can later move into its own
// package without dragging the widget layer along.

/// Base class for every failure raised by the LSP stack.
abstract class LspException implements Exception {
  const LspException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// A framing or JSON-RPC wire violation.
///
/// Protocol errors terminate the connection instead of silently dropping a
/// frame: a stream that lost sync cannot be trusted again.
class LspProtocolError extends LspException {
  const LspProtocolError(super.message);
}

/// The error object returned by the peer in a JSON-RPC error response.
class LspResponseError extends LspException {
  const LspResponseError(this.code, String message, {this.data})
    : super(message);

  /// JSON-RPC/LSP error code (e.g. `-32601` method not found).
  final int code;

  /// Optional structured error payload (`data` in the wire error object).
  final Object? data;

  @override
  String toString() =>
      'LspResponseError($code): $message${data == null ? '' : ' (data: $data)'}';
}

/// The request was cancelled, either locally or by the server (`-32800`).
class LspRequestCancelled extends LspResponseError {
  const LspRequestCancelled([
    String message = 'Request cancelled',
    Object? data,
  ]) : super(JsonRpcErrorCodes.requestCancelled, message, data: data);
}

/// The connection closed before the peer answered.
class LspConnectionClosed extends LspException {
  const LspConnectionClosed([super.message = 'LSP connection closed']);
}

/// The language server process/transport exited unexpectedly.
///
/// Every in-flight request fails with this error so callers never hang on a
/// dead server.
class LspServerExited extends LspConnectionClosed {
  // The superclass constructor is positional (so `LspConnectionClosed('…')`
  // stays terse at call sites); `exitCode` is named for readability.
  // ignore: use_super_parameters
  const LspServerExited({this.exitCode, String message = 'LSP server exited'})
    : super(message);

  /// Process exit code when the transport can report one.
  final int? exitCode;
}

/// A request exceeded its client-side deadline.
///
/// A `$/cancelRequest` notification is sent before this error is delivered;
/// the caller does not wait for the server to acknowledge it.
class LspRequestTimeout extends LspException {
  LspRequestTimeout({
    required this.requestId,
    required this.method,
    required this.timeout,
  }) : super(
         'Request "$method" (id=$requestId) timed out after '
         '${timeout.inMilliseconds}ms',
       );

  final int requestId;
  final String method;
  final Duration timeout;
}

/// Standard JSON-RPC 2.0 and LSP 3.17 error codes used by this implementation.
abstract final class JsonRpcErrorCodes {
  static const int parseError = -32700;
  static const int invalidRequest = -32600;
  static const int methodNotFound = -32601;
  static const int invalidParams = -32602;
  static const int internalError = -32603;
  static const int serverNotInitialized = -32002;
  static const int requestFailed = -32803;
  static const int serverCancelled = -32802;
  static const int contentModified = -32801;
  static const int requestCancelled = -32800;
}
