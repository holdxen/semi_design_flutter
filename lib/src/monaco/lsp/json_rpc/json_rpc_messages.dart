// JSON-RPC 2.0 message model used by the LSP connection.
//
// The classes are deliberately small and sealed: the connection dispatches on
// the runtime type, and tests can round-trip every message kind through
// `toJson`/`fromJson` without touching a transport.

import '../lsp_errors.dart';

/// Base type for every JSON-RPC 2.0 message exchanged over an LSP connection.
sealed class JsonRpcMessage {
  const JsonRpcMessage();

  /// Wire representation (always includes `"jsonrpc": "2.0"`).
  Map<String, Object?> toJson();

  /// Parses a decoded JSON object into a typed message.
  ///
  /// Throws [LspProtocolError] when the object is not a valid JSON-RPC 2.0
  /// request, notification, response or error response.
  static JsonRpcMessage fromJson(Map<String, Object?> json) {
    if (json['jsonrpc'] != '2.0') {
      throw LspProtocolError(
        'Unsupported JSON-RPC version: ${json['jsonrpc']}',
      );
    }

    final bool hasId = json.containsKey('id');
    final bool hasMethod = json.containsKey('method');
    if (hasMethod) {
      final Object? method = json['method'];
      if (method is! String || method.isEmpty) {
        throw const LspProtocolError(
          'JSON-RPC method must be a non-empty string',
        );
      }
      if (hasId) {
        return JsonRpcRequest(
          id: _readId(json['id']),
          method: method,
          params: json['params'],
        );
      }
      return JsonRpcNotification(method: method, params: json['params']);
    }

    if (!hasId) {
      throw const LspProtocolError(
        'JSON-RPC message has neither "method" nor "id"',
      );
    }
    final Object id = _readId(json['id']);
    if (json.containsKey('error')) {
      final Object? error = json['error'];
      if (error is! Map) {
        throw const LspProtocolError('JSON-RPC "error" must be an object');
      }
      final Object? code = error['code'];
      final Object? message = error['message'];
      if (code is! int || message is! String) {
        throw const LspProtocolError(
          'JSON-RPC error object needs an int "code" and string "message"',
        );
      }
      return JsonRpcErrorResponse(
        id: id,
        error: JsonRpcError(code: code, message: message, data: error['data']),
      );
    }
    if (json.containsKey('result')) {
      return JsonRpcResponse(id: id, result: json['result']);
    }
    throw const LspProtocolError(
      'JSON-RPC response has neither "result" nor "error"',
    );
  }

  static Object _readId(Object? id) {
    if (id is int) return id;
    if (id is String) return id;
    throw LspProtocolError(
      'JSON-RPC "id" must be an int or string, got ${id.runtimeType}',
    );
  }
}

/// A request expecting exactly one response with the same [id].
final class JsonRpcRequest extends JsonRpcMessage {
  const JsonRpcRequest({required this.id, required this.method, this.params});

  final Object id;
  final String method;
  final Object? params;

  /// [params] when it is a JSON object, else `null`.
  Map<String, Object?>? get paramsMap =>
      params is Map ? Map<String, Object?>.from(params as Map) : null;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'jsonrpc': '2.0',
    'id': id,
    'method': method,
    if (params != null) 'params': params,
  };
}

/// A one-way notification (no `id`, never answered).
final class JsonRpcNotification extends JsonRpcMessage {
  const JsonRpcNotification({required this.method, this.params});

  final String method;
  final Object? params;

  /// [params] when it is a JSON object, else `null`.
  Map<String, Object?>? get paramsMap =>
      params is Map ? Map<String, Object?>.from(params as Map) : null;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'jsonrpc': '2.0',
    'method': method,
    if (params != null) 'params': params,
  };
}

/// A successful response. `result` may legitimately be `null`.
final class JsonRpcResponse extends JsonRpcMessage {
  const JsonRpcResponse({required this.id, this.result});

  final Object id;
  final Object? result;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };
}

/// The `error` object of a failed response.
class JsonRpcError {
  const JsonRpcError({required this.code, required this.message, this.data});

  final int code;
  final String message;
  final Object? data;

  Map<String, Object?> toJson() => <String, Object?>{
    'code': code,
    'message': message,
    if (data != null) 'data': data,
  };
}

/// A failed response carrying [error].
final class JsonRpcErrorResponse extends JsonRpcMessage {
  const JsonRpcErrorResponse({required this.id, required this.error});

  final Object id;
  final JsonRpcError error;

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'jsonrpc': '2.0',
    'id': id,
    'error': error.toJson(),
  };
}
