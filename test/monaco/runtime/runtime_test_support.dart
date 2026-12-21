// Shared fixtures for the MonacoLanguageRuntime tests:
//   * a workspace root + JSON schema used to prove workspace/URI/schema wiring;
//   * a focused fake LSP server (hover, completion, document symbols, folding,
//     formatting, range formatting, selection ranges and document colors) so
//     the runtime tests can assert exact request params, versions and URIs.
//
// The fake server reuses the existing in-memory LSP test harness
// (`test/monaco/lsp/support/fake_lsp_server.dart`), so the runtime tests go
// through the real client, synchronizer, JSON-RPC framing and feature bridge.

import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';

import '../lsp/support/fake_lsp_server.dart';

/// Workspace root used by the runtime fixtures.
const String runtimeWorkspaceRoot = '/workspace/project';

/// Document URIs derived from [runtimeWorkspaceRoot] + `documentName`.
const String settingsJsonUri = 'file:///workspace/project/settings.json';
const String otherJsonUri = 'file:///workspace/project/other.json';
const String oneDartUri = 'file:///workspace/project/one.dart';
const String twoDartUri = 'file:///workspace/project/two.dart';

/// Three-line Dart sources used by the LSP formatting/range-formatting tests.
const String dartSource = 'void main() {\n  print("hi");\n}';
const String dartSourceTwo = 'void main() {\n  print("two");\n}';

/// JSON schema association (`*.json`) exercising hover, completion, colors and
/// schema validation.
///
/// It requires `name` (string) and `age` (integer), so documents that omit
/// them now get two schema validation warnings on top of any syntax/policy
/// marker. Marker-plumbing tests should use documents that satisfy the schema
/// when they assert exact marker counts; schema warnings themselves are
/// asserted explicitly in the runtime JSON tests.
List<JsonSchemaAssociation> demoJsonSchemas() => <JsonSchemaAssociation>[
  JsonSchemaAssociation(
    uri: 'http://example.com/schema.json',
    fileMatch: const <String>['*.json'],
    schema: <String, Object?>{
      'type': 'object',
      'title': 'Demo config',
      'properties': <String, Object?>{
        'name': <String, Object?>{
          'type': 'string',
          'description': 'The name',
          'default': 'demo',
        },
        'age': <String, Object?>{
          'type': 'integer',
          'description': 'Age in years',
          'default': 30,
        },
        'c': <String, Object?>{'type': 'string', 'format': 'color'},
      },
      'required': <String>['name', 'age'],
    },
  ),
];

/// Capabilities advertised by the fake runtime server.
///
/// Exactly eight features are advertised, so a fully wired runtime registers
/// eight providers per tracked language:
/// completion, hover, documentSymbol, foldingRange, formatting,
/// rangeFormatting, selectionRange and documentColor.
Map<String, Object?> runtimeLspCapabilities() => <String, Object?>{
  'textDocumentSync': 2,
  'completionProvider': <String, Object?>{
    'triggerCharacters': <String>['.', ':'],
  },
  'hoverProvider': true,
  'documentSymbolProvider': true,
  'foldingRangeProvider': true,
  'documentFormattingProvider': true,
  'documentRangeFormattingProvider': true,
  'selectionRangeProvider': true,
  'colorProvider': true,
};

Map<String, Object?> _pos(int line, int character) => <String, Object?>{
  'line': line,
  'character': character,
};

Map<String, Object?> _range(
  int startLine,
  int startCharacter,
  int endLine,
  int endCharacter,
) => <String, Object?>{
  'start': _pos(startLine, startCharacter),
  'end': _pos(endLine, endCharacter),
};

Map<String, Object?> _textEdit(
  int startLine,
  int startCharacter,
  int endLine,
  int endCharacter,
  String newText,
) => <String, Object?>{
  'range': _range(startLine, startCharacter, endLine, endCharacter),
  'newText': newText,
};

/// Registers one canned response for every feature the fixture advertises.
void registerRuntimeLspHandlers(FakeLspServer server) {
  server.registerRequestHandler('textDocument/hover', (JsonRpcRequest request) {
    return <String, Object?>{
      'contents': <String, Object?>{
        'kind': 'markdown',
        'value': '**void** main()',
      },
      'range': _range(0, 0, 0, 4),
    };
  });
  server.registerRequestHandler('textDocument/completion', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'isIncomplete': true,
      'items': <Object?>[
        <String, Object?>{
          'label': 'log',
          'kind': 3,
          'detail': 'dart:core',
          'documentation': <String, Object?>{
            'kind': 'markdown',
            'value': '**log** message',
          },
          'insertText': 'log',
          'sortText': 'a_log',
        },
        <String, Object?>{'label': 'print', 'kind': 2, 'insertText': 'print'},
      ],
    };
  });
  server.registerRequestHandler('textDocument/documentSymbol', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'name': 'main',
        'detail': 'void',
        'kind': 12,
        'range': _range(0, 0, 2, 0),
        'selectionRange': _range(0, 5, 0, 9),
        'children': <Object?>[
          <String, Object?>{
            'name': 'local',
            'kind': 13,
            'range': _range(1, 2, 1, 6),
            'selectionRange': _range(1, 2, 1, 6),
          },
        ],
      },
    ];
  });
  server.registerRequestHandler('textDocument/foldingRange', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{'startLine': 0, 'endLine': 2, 'kind': 'comment'},
      <String, Object?>{'startLine': 1, 'endLine': 2},
      <String, Object?>{'startLine': 2, 'endLine': 2},
    ];
  });
  server.registerRequestHandler('textDocument/formatting', (
    JsonRpcRequest request,
  ) {
    // Full-document replacement for the three-line Dart fixture.
    return <Object?>[_textEdit(0, 0, 2, 1, 'void main() {}\n')];
  });
  server.registerRequestHandler('textDocument/rangeFormatting', (
    JsonRpcRequest request,
  ) {
    // Rewrites the whole second line of `dartSource`.
    return <Object?>[_textEdit(1, 0, 1, 14, '  print("bye");')];
  });
  server.registerRequestHandler('textDocument/selectionRange', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'range': _range(0, 5, 0, 9),
        'parent': <String, Object?>{
          'range': _range(0, 0, 0, 9),
          'parent': <String, Object?>{'range': _range(0, 0, 2, 1)},
        },
      },
    ];
  });
  server.registerRequestHandler('textDocument/documentColor', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'range': _range(0, 0, 0, 7),
        'color': <String, Object?>{
          'red': 1.0,
          'green': 0.5,
          'blue': 0.0,
          'alpha': 1.0,
        },
      },
    ];
  });
}
