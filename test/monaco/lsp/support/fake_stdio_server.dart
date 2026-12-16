// Standalone stdio language server used by the optional real-process e2e test.
//
// Run by `dart run test/monaco/lsp/support/fake_stdio_server.dart`; it imports
// only the pure-Dart LSP core, never Flutter. Behaviour:
//  * initialize / shutdown / exit; textDocument/didOpen/didChange/didClose;
//  * publishes one warning diagnostic for the first `TODO` in the document;
//  * test/ping → "pong", test/error → -32001 error, unknown → -32601.

import 'dart:async';
import 'dart:io';

// Import only the pure-protocol sub-barrel. The full `lsp.dart` barrel also
// exposes document-sync/diagnostics helpers, which pull in `Document` →
// `SemiLogger` → Flutter and therefore cannot run in a plain Dart VM child
// process.
import 'package:semi_design_flutter/src/monaco/lsp/protocol.dart';

bool _exiting = false;

void _log(String message) => stderr.writeln('[fake-stdio] $message');

void _send(Map<String, Object?> message) {
  stdout.add(LspFrameCodec.encodeFrame(message));
}

void _sendResult(Object id, Object? result) {
  _send(JsonRpcResponse(id: id, result: result).toJson());
}

void _sendError(Object id, int code, String message, {Object? data}) {
  _send(
    JsonRpcErrorResponse(
      id: id,
      error: JsonRpcError(code: code, message: message, data: data),
    ).toJson(),
  );
}

void _exitProcess() {
  if (_exiting) return;
  _exiting = true;
  unawaited(
    stdout.flush().catchError((Object _) {}).whenComplete(() => exit(0)),
  );
}

List<Map<String, Object?>> _diagnosticsFor(String text) {
  final int index = text.indexOf('TODO');
  if (index < 0) return <Map<String, Object?>>[];
  final String before = text.substring(0, index);
  final List<String> lines = before.split('\n');
  final int line = lines.length - 1;
  final int character = lines.last.length;
  return <Map<String, Object?>>[
    <String, Object?>{
      'range': <String, Object?>{
        'start': <String, Object?>{'line': line, 'character': character},
        'end': <String, Object?>{'line': line, 'character': character + 4},
      },
      'severity': 2,
      'code': 'todo',
      'source': 'fake-stdio',
      'message': 'TODO found',
    },
  ];
}

Map<String, Object?> _positionOf(JsonRpcRequest request) {
  final Object? rawPosition = request.paramsMap?['position'];
  if (rawPosition is Map) return Map<String, Object?>.from(rawPosition);
  return <String, Object?>{'line': 0, 'character': 0};
}

String _textDocumentUriOf(JsonRpcRequest request) {
  final Object? rawTextDocument = request.paramsMap?['textDocument'];
  if (rawTextDocument is Map) {
    final Object? uri = rawTextDocument['uri'];
    if (uri is String) return uri;
  }
  return '';
}

void _publish(String uri, String text, int version) {
  _send(<String, Object?>{
    'jsonrpc': '2.0',
    'method': 'textDocument/publishDiagnostics',
    'params': <String, Object?>{
      'uri': uri,
      'version': version,
      'diagnostics': _diagnosticsFor(text),
    },
  });
}

int _offsetAt(String text, int line, int character) {
  int offset = 0;
  int currentLine = 0;
  while (currentLine < line) {
    final int newline = text.indexOf('\n', offset);
    if (newline < 0) {
      offset = text.length;
      break;
    }
    offset = newline + 1;
    currentLine++;
  }
  return (offset + character).clamp(0, text.length);
}

String _applyChanges(String text, List<Object?> changes) {
  String current = text;
  for (final Object? raw in changes) {
    final Map<String, Object?> change = Map<String, Object?>.from(raw as Map);
    final String newText = change['text'] as String? ?? '';
    final Object? range = change['range'];
    if (range == null) {
      current = newText;
      continue;
    }
    final Map<String, Object?> r = Map<String, Object?>.from(range as Map);
    final Map<String, Object?> start = Map<String, Object?>.from(
      r['start'] as Map,
    );
    final Map<String, Object?> end = Map<String, Object?>.from(r['end'] as Map);
    final int startOffset = _offsetAt(
      current,
      (start['line'] as num).toInt(),
      (start['character'] as num).toInt(),
    );
    final int endOffset = _offsetAt(
      current,
      (end['line'] as num).toInt(),
      (end['character'] as num).toInt(),
    );
    current =
        current.substring(0, startOffset) +
        newText +
        current.substring(endOffset);
  }
  return current;
}

void main() {
  final LspFrameCodec codec = LspFrameCodec();
  final Map<String, String> documents = <String, String>{};
  final Map<String, int> versions = <String, int>{};

  void handle(JsonRpcMessage message) {
    if (message is JsonRpcRequest) {
      switch (message.method) {
        case 'initialize':
          _sendResult(message.id, <String, Object?>{
            'capabilities': <String, Object?>{
              'textDocumentSync': 2,
              'hoverProvider': true,
              'definitionProvider': true,
              'completionProvider': <String, Object?>{
                'triggerCharacters': <String>['.'],
              },
            },
            'serverInfo': <String, Object?>{
              'name': 'fake-stdio-server',
              'version': '0.1.0',
            },
          });
        case 'shutdown':
          _sendResult(message.id, null);
        case 'textDocument/hover':
          final Map<String, Object?> position = _positionOf(message);
          final int line = (position['line'] as num).toInt();
          final int character = (position['character'] as num).toInt();
          _sendResult(message.id, <String, Object?>{
            'contents': <String, Object?>{
              'kind': 'markdown',
              'value': '**stdio hover**',
            },
            'range': <String, Object?>{
              'start': <String, Object?>{'line': line, 'character': character},
              'end': <String, Object?>{
                'line': line,
                'character': character + 4,
              },
            },
          });
        case 'textDocument/completion':
          final Map<String, Object?> position = _positionOf(message);
          _sendResult(message.id, <String, Object?>{
            'isIncomplete': false,
            'items': <Object?>[
              <String, Object?>{
                'label': 'stdioLog',
                'kind': 3,
                'insertText': r'stdioLog(${1:x})',
                'insertTextFormat': 2,
                'documentation': <String, Object?>{
                  'kind': 'markdown',
                  'value': 'stdio completion',
                },
                'sortText': '0_stdioLog',
                // The label deliberately echoes the request position so the
                // test can prove the request params crossed the pipe.
                'filterText':
                    'stdioLog@${position['line']}:${position['character']}',
              },
            ],
          });
        case 'textDocument/definition':
          final String uri = _textDocumentUriOf(message);
          _sendResult(message.id, <Object?>[
            <String, Object?>{
              'uri': uri,
              'range': <String, Object?>{
                'start': <String, Object?>{'line': 0, 'character': 5},
                'end': <String, Object?>{'line': 0, 'character': 9},
              },
            },
          ]);
        case 'test/ping':
          _sendResult(message.id, 'pong');
        case 'test/error':
          _sendError(
            message.id,
            -32001,
            'stdio error',
            data: <String, Object?>{'from': 'stdio'},
          );
        default:
          _sendError(
            message.id,
            JsonRpcErrorCodes.methodNotFound,
            'Method not found: ${message.method}',
          );
      }
      return;
    }
    if (message is JsonRpcNotification) {
      switch (message.method) {
        case 'exit':
          _exitProcess();
        case 'textDocument/didOpen':
          final Map<String, Object?> textDocument = Map<String, Object?>.from(
            message.paramsMap!['textDocument']! as Map,
          );
          final String uri = textDocument['uri']! as String;
          documents[uri] = textDocument['text']! as String;
          versions[uri] = (textDocument['version'] as num).toInt();
          _publish(uri, documents[uri]!, versions[uri]!);
        case 'textDocument/didChange':
          final Map<String, Object?> textDocument = Map<String, Object?>.from(
            message.paramsMap!['textDocument']! as Map,
          );
          final String uri = textDocument['uri']! as String;
          final int version = (textDocument['version'] as num).toInt();
          final List<Object?> changes =
              message.paramsMap!['contentChanges']! as List<Object?>;
          documents[uri] = _applyChanges(documents[uri] ?? '', changes);
          versions[uri] = version;
          _publish(uri, documents[uri]!, version);
        case 'textDocument/didClose':
          final Map<String, Object?> textDocument = Map<String, Object?>.from(
            message.paramsMap!['textDocument']! as Map,
          );
          documents.remove(textDocument['uri'] as String?);
      }
    }
  }

  stdin.listen(
    (List<int> chunk) {
      final List<Map<String, Object?>> messages;
      try {
        messages = codec.add(chunk);
      } on LspProtocolError catch (error) {
        _log('protocol error: ${error.message}');
        exitCode = 1;
        _exitProcess();
        return;
      }
      for (final Map<String, Object?> raw in messages) {
        try {
          handle(JsonRpcMessage.fromJson(raw));
        } on LspProtocolError catch (error) {
          _log('bad message: ${error.message}');
          exitCode = 1;
          _exitProcess();
          return;
        }
      }
    },
    onDone: _exitProcess,
    onError: (Object error) {
      _log('stdin error: $error');
      exitCode = 1;
      _exitProcess();
    },
  );
}
