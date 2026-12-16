import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

void main() {
  group('JsonRpcMessage', () {
    test('round-trips a request with params', () {
      const JsonRpcRequest request = JsonRpcRequest(
        id: 3,
        method: 'textDocument/hover',
        params: <String, Object?>{
          'textDocument': <String, Object?>{'uri': 'file:///a.dart'},
          'position': <String, Object?>{'line': 0, 'character': 1},
        },
      );
      final Map<String, Object?> json = request.toJson();
      expect(json['jsonrpc'], '2.0');
      expect(json['id'], 3);
      expect(json['method'], 'textDocument/hover');
      final JsonRpcMessage decoded = JsonRpcMessage.fromJson(json);
      expect(decoded, isA<JsonRpcRequest>());
      final JsonRpcRequest roundTripped = decoded as JsonRpcRequest;
      expect(roundTripped.id, 3);
      expect(roundTripped.method, 'textDocument/hover');
      expect(roundTripped.paramsMap, request.params);
    });

    test('omits params when null and accepts string ids', () {
      const JsonRpcRequest request = JsonRpcRequest(
        id: 'abc',
        method: 'shutdown',
      );
      final Map<String, Object?> json = request.toJson();
      expect(json.containsKey('params'), isFalse);
      final JsonRpcRequest decoded =
          JsonRpcMessage.fromJson(json) as JsonRpcRequest;
      expect(decoded.id, 'abc');
      expect(decoded.params, isNull);
    });

    test('round-trips a notification', () {
      const JsonRpcNotification notification = JsonRpcNotification(
        method: 'textDocument/didOpen',
        params: <String, Object?>{
          'textDocument': <String, Object?>{'uri': 'file:///a.dart'},
        },
      );
      final Map<String, Object?> json = notification.toJson();
      expect(json.containsKey('id'), isFalse);
      final JsonRpcNotification decoded =
          JsonRpcMessage.fromJson(json) as JsonRpcNotification;
      expect(decoded.method, 'textDocument/didOpen');
      expect(decoded.paramsMap?['textDocument'], isA<Map>());
    });

    test('round-trips a response including a null result', () {
      const JsonRpcResponse response = JsonRpcResponse(id: 1, result: null);
      final Map<String, Object?> json = response.toJson();
      expect(json.containsKey('result'), isTrue);
      expect(json['result'], isNull);
      final JsonRpcResponse decoded =
          JsonRpcMessage.fromJson(json) as JsonRpcResponse;
      expect(decoded.id, 1);
      expect(decoded.result, isNull);
    });

    test('round-trips an error response preserving code, message and data', () {
      const JsonRpcErrorResponse response = JsonRpcErrorResponse(
        id: 5,
        error: JsonRpcError(
          code: -32602,
          message: 'bad params',
          data: <String, Object?>{'field': 'uri'},
        ),
      );
      final Map<String, Object?> json = response.toJson();
      expect(json['error'], isA<Map>());
      final JsonRpcErrorResponse decoded =
          JsonRpcMessage.fromJson(json) as JsonRpcErrorResponse;
      expect(decoded.id, 5);
      expect(decoded.error.code, -32602);
      expect(decoded.error.message, 'bad params');
      expect(decoded.error.data, <String, Object?>{'field': 'uri'});
    });

    test('omits null error data', () {
      const JsonRpcErrorResponse response = JsonRpcErrorResponse(
        id: 1,
        error: JsonRpcError(code: -32601, message: 'nope'),
      );
      final Map<String, Object?> error =
          response.toJson()['error'] as Map<String, Object?>;
      expect(error.containsKey('data'), isFalse);
    });

    test('rejects a wrong jsonrpc version', () {
      expect(
        () => JsonRpcMessage.fromJson(<String, Object?>{
          'jsonrpc': '1.0',
          'id': 1,
          'method': 'm',
        }),
        throwsA(isA<LspProtocolError>()),
      );
    });

    test('rejects a message with neither method nor id', () {
      expect(
        () => JsonRpcMessage.fromJson(<String, Object?>{'jsonrpc': '2.0'}),
        throwsA(isA<LspProtocolError>()),
      );
    });

    test('rejects an invalid id type', () {
      expect(
        () => JsonRpcMessage.fromJson(<String, Object?>{
          'jsonrpc': '2.0',
          'id': <String, Object?>{},
          'method': 'm',
        }),
        throwsA(isA<LspProtocolError>()),
      );
    });

    test('rejects a response with neither result nor error', () {
      expect(
        () => JsonRpcMessage.fromJson(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
        }),
        throwsA(isA<LspProtocolError>()),
      );
    });

    test('rejects an error object with a non-int code', () {
      expect(
        () => JsonRpcMessage.fromJson(<String, Object?>{
          'jsonrpc': '2.0',
          'id': 1,
          'error': <String, Object?>{'code': 'x', 'message': 'm'},
        }),
        throwsA(isA<LspProtocolError>()),
      );
    });
  });
}
