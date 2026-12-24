// Shared fixtures for the LSP language-feature bridge tests.
//
// `startBridge` wires the real LSP core (`FakeLspServer` + `JsonRpcConnection`
// + `LspClient` + document sync) to an `LspLanguageFeatures` instance, so the
// provider tests exercise the real request/cancellation/timeout/close paths.
// `registerDefaultBridgeHandlers` scripts a response for every bridge request
// method; individual tests can override a handler to test boundaries.

import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

import 'fake_lsp_server.dart';
import 'lsp_test_utils.dart';

/// Fixture URI (mixed-case path on purpose: the bridge must send the original
/// spelling to the server, not a normalised one).
const String bridgeUri = 'file:///Project/Main.dart';

/// A second document URI used for cross-file edits.
const String bridgeOtherUri = 'file:///Project/Other.dart';

/// Model text shared by the fixtures (3 lines).
const String bridgeText = 'void main() {\n  print("hi");\n}';

/// Server capabilities advertising every feature the bridge exposes.
Map<String, Object?> allFeatureCapabilities() => <String, Object?>{
  'textDocumentSync': 2,
  'completionProvider': <String, Object?>{
    'triggerCharacters': <String>['.', ':'],
    'resolveProvider': true,
  },
  'hoverProvider': true,
  'definitionProvider': true,
  'declarationProvider': true,
  'implementationProvider': true,
  'typeDefinitionProvider': true,
  'referencesProvider': true,
  'renameProvider': <String, Object?>{'prepareProvider': true},
  'documentSymbolProvider': true,
  'foldingRangeProvider': true,
  'documentFormattingProvider': true,
  'documentRangeFormattingProvider': true,
  'codeActionProvider': <String, Object?>{'resolveProvider': true},
  'signatureHelpProvider': <String, Object?>{
    'triggerCharacters': <String>['(', ','],
  },
  'documentHighlightProvider': true,
  'selectionRangeProvider': true,
  'documentLinkProvider': <String, Object?>{'resolveProvider': true},
  'documentOnTypeFormattingProvider': <String, Object?>{
    'firstTriggerCharacter': '}',
    'moreTriggerCharacter': <String>[';'],
  },
  'codeLensProvider': <String, Object?>{'resolveProvider': true},
  'inlayHintProvider': <String, Object?>{'resolveProvider': true},
  'semanticTokensProvider': <String, Object?>{
    'legend': <String, Object?>{
      'tokenTypes': semanticTokenTypes,
      'tokenModifiers': semanticTokenModifiers,
    },
    'full': <String, Object?>{'delta': true},
    'range': true,
  },
  'colorProvider': true,
  'linkedEditingRangeProvider': true,
  'workspaceSymbolProvider': <String, Object?>{'resolveProvider': true},
  'executeCommandProvider': <String, Object?>{
    'commands': <String>['fix.apply', 'tool.run'],
  },
  'diagnosticProvider': <String, Object?>{
    'interFileDependencies': false,
    'workspaceDiagnostics': false,
  },
};

/// Token type legend used by the fixture's `semanticTokensProvider`.
const List<String> semanticTokenTypes = <String>[
  'namespace',
  'type',
  'class',
  'function',
  'keyword',
  'variable',
  'parameter',
  'property',
  'string',
  'number',
  'comment',
];

/// Token modifier legend used by the fixture's `semanticTokensProvider`.
const List<String> semanticTokenModifiers = <String>[
  'declaration',
  'definition',
  'readonly',
  'static',
  'deprecated',
  'async',
];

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

/// Registers one canned response per bridge request method on [server].
///
/// The responses intentionally use 0-based LSP coordinates and cover the
/// conversion corners the bridge cares about: snippet insert text,
/// `InsertReplaceEdit`, `Location` vs `LocationLink`, cross-file workspace
/// edits, `documentChanges` versions + resource operations, hierarchical
/// symbols, folding kinds, formatting options, code action vs command,
/// signature parameter offsets, selection-range parents and on-type edits.
void registerDefaultBridgeHandlers(FakeLspServer server) {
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
          'insertText': r'log(${1:msg})$0',
          'insertTextFormat': 2,
          'insertTextMode': 2,
          'sortText': 'a_log',
          'filterText': 'log',
          'commitCharacters': <String>['.'],
          'tags': <int>[1],
          'preselect': true,
          'data': <String, Object?>{'item': 'log'},
          'command': <String, Object?>{
            'title': 'Run log',
            'command': 'log.run',
            'arguments': <Object?>[1],
          },
        },
        <String, Object?>{
          'label': 'print',
          'kind': 2,
          'textEdit': <String, Object?>{
            'newText': 'print',
            'insert': _range(0, 0, 0, 0),
            'replace': _range(0, 0, 0, 5),
          },
          'additionalTextEdits': <Object?>[_textEdit(2, 0, 2, 0, '// add')],
        },
      ],
    };
  });

  server.registerRequestHandler('textDocument/hover', (JsonRpcRequest request) {
    return <String, Object?>{
      'contents': <String, Object?>{
        'kind': 'markdown',
        'value': '**void** main()',
      },
      'range': _range(0, 0, 0, 4),
    };
  });

  server.registerRequestHandler('textDocument/definition', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{'uri': bridgeUri, 'range': _range(0, 5, 0, 9)},
    ];
  });

  server.registerRequestHandler('textDocument/declaration', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{'uri': bridgeOtherUri, 'range': _range(2, 1, 2, 4)},
    ];
  });

  server.registerRequestHandler('textDocument/implementation', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'targetUri': bridgeOtherUri,
        'targetRange': _range(0, 0, 1, 0),
        'targetSelectionRange': _range(0, 2, 0, 6),
        'originSelectionRange': _range(0, 5, 0, 9),
      },
    ];
  });

  server.registerRequestHandler('textDocument/typeDefinition', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{'uri': bridgeUri, 'range': _range(1, 2, 1, 8)};
  });

  server.registerRequestHandler('textDocument/references', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{'uri': bridgeUri, 'range': _range(0, 5, 0, 9)},
      <String, Object?>{'uri': bridgeOtherUri, 'range': _range(1, 0, 1, 3)},
    ];
  });

  server.registerRequestHandler('textDocument/rename', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'changes': <String, Object?>{
        bridgeUri: <Object?>[_textEdit(0, 5, 0, 9, 'renamed')],
        bridgeOtherUri: <Object?>[_textEdit(1, 0, 1, 3, 'renamedOther')],
      },
      'documentChanges': <Object?>[
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri, 'version': 3},
          'edits': <Object?>[_textEdit(1, 2, 1, 6, 'renamed2')],
        },
        <String, Object?>{'kind': 'create', 'uri': 'file:///Project/New.dart'},
      ],
    };
  });

  server.registerRequestHandler('textDocument/prepareRename', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'range': _range(0, 5, 0, 9),
      'placeholder': 'main',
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
      <String, Object?>{'startLine': 1, 'endLine': 2, 'kind': 'unknown'},
      <String, Object?>{'startLine': 2, 'endLine': 2},
    ];
  });

  server.registerRequestHandler('textDocument/formatting', (
    JsonRpcRequest request,
  ) {
    return <Object?>[_textEdit(0, 0, 2, 0, 'void main() {}\n')];
  });

  server.registerRequestHandler('textDocument/rangeFormatting', (
    JsonRpcRequest request,
  ) {
    return <Object?>[_textEdit(1, 0, 1, 5, '  print();')];
  });

  server.registerRequestHandler('textDocument/codeAction', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'title': 'Fix it',
        'kind': 'quickfix',
        'edit': <String, Object?>{
          'changes': <String, Object?>{
            bridgeUri: <Object?>[_textEdit(0, 5, 0, 9, 'fixed')],
            bridgeOtherUri: <Object?>[_textEdit(0, 0, 0, 1, 'other')],
          },
        },
        'command': <String, Object?>{
          'title': 'Apply fix',
          'command': 'fix.apply',
          'arguments': <Object?>[
            <String, Object?>{'id': 1},
          ],
        },
        'isPreferred': true,
        'disabled': <String, Object?>{'reason': 'not yet'},
        'data': <String, Object?>{'action': 'fix'},
      },
      <String, Object?>{
        'title': 'Run tool',
        'command': 'tool.run',
        'arguments': <Object?>['--flag'],
      },
    ];
  });

  server.registerRequestHandler('textDocument/signatureHelp', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'signatures': <Object?>[
        <String, Object?>{
          'label': 'print(Object? object)',
          'documentation': <String, Object?>{
            'kind': 'markdown',
            'value': 'Prints.',
          },
          'parameters': <Object?>[
            <String, Object?>{
              'label': <int>[6, 20],
              'documentation': 'thing',
            },
          ],
        },
      ],
      'activeSignature': 0,
      'activeParameter': 0,
    };
  });

  server.registerRequestHandler('textDocument/documentHighlight', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{'range': _range(0, 5, 0, 9), 'kind': 2},
      <String, Object?>{'range': _range(1, 2, 1, 7), 'kind': 3},
      <String, Object?>{'range': _range(0, 0, 0, 4)},
    ];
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

  server.registerRequestHandler('textDocument/documentLink', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'range': _range(0, 5, 0, 9),
        'target': bridgeOtherUri,
        'tooltip': 'other',
        'data': <String, Object?>{'resolve': true},
      },
    ];
  });

  server.registerRequestHandler('textDocument/onTypeFormatting', (
    JsonRpcRequest request,
  ) {
    return <Object?>[_textEdit(1, 0, 1, 0, '  '), _textEdit(1, 2, 1, 3, ';')];
  });

  server.registerRequestHandler('textDocument/codeLens', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'range': _range(0, 5, 0, 9),
        'command': <String, Object?>{
          'title': 'Run main',
          'command': 'tool.run',
          'arguments': <Object?>[1],
        },
        'data': <String, Object?>{'lens': 1},
      },
      <String, Object?>{
        'range': _range(1, 2, 1, 7),
        'data': <String, Object?>{'lens': 2},
      },
    ];
  });

  server.registerRequestHandler('codeLens/resolve', (JsonRpcRequest request) {
    final Map<String, Object?>? params = request.paramsMap;
    final Object? data = params?['data'];
    if (data is Map && data['lens'] == 2) {
      return <String, Object?>{
        'range': params?['range'],
        'command': <String, Object?>{
          'title': 'Resolved lens',
          'command': 'tool.resolved',
          'arguments': <Object?>['lens', 2],
        },
        'data': data,
      };
    }
    return <String, Object?>{
      'range': params?['range'],
      'command': <String, Object?>{
        'title': 'Resolved default',
        'command': 'tool.default',
      },
      'data': data,
    };
  });

  server.registerRequestHandler('textDocument/inlayHint', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'position': _pos(0, 5),
        'label': 'int',
        'kind': 1,
        'paddingLeft': true,
        'data': <String, Object?>{'hint': 1},
      },
      <String, Object?>{
        'position': _pos(1, 2),
        'label': <Object?>[
          <String, Object?>{'value': 'name'},
          <String, Object?>{'value': ':'},
        ],
        'kind': 2,
        'tooltip': <String, Object?>{'kind': 'markdown', 'value': '**name**'},
        'data': <String, Object?>{'hint': 2},
      },
    ];
  });

  server.registerRequestHandler('inlayHint/resolve', (JsonRpcRequest request) {
    final Map<String, Object?>? params = request.paramsMap;
    final Object? data = params?['data'];
    if (data is Map && data['hint'] == 2) {
      return <String, Object?>{
        'position': params?['position'],
        'label': params?['label'],
        'kind': 2,
        'tooltip': <String, Object?>{
          'kind': 'markdown',
          'value': '**resolved**',
        },
        'data': data,
      };
    }
    return <String, Object?>{
      'position': params?['position'],
      'label': 'resolved:${params?['label']}',
      'kind': 1,
      'paddingLeft': true,
      'data': data,
    };
  });

  server.registerRequestHandler('textDocument/semanticTokens/full', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'resultId': 'tokens-1',
      // (deltaLine, deltaStart, length, tokenType, tokenModifiers):
      // 0:0 namespace; 0:5 keyword+declaration; 1:2 property.
      'data': <int>[0, 0, 4, 0, 0, 0, 5, 5, 4, 1, 1, 2, 2, 7, 0],
    };
  });

  server.registerRequestHandler('textDocument/semanticTokens/full/delta', (
    JsonRpcRequest request,
  ) {
    // Replace the trailing `property` token with a `number` token.
    return <String, Object?>{
      'resultId': 'tokens-2',
      'edits': <Object?>[
        <String, Object?>{
          'start': 10,
          'deleteCount': 5,
          'data': <int>[1, 2, 2, 9, 0],
        },
      ],
    };
  });

  server.registerRequestHandler('textDocument/semanticTokens/range', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'data': <int>[0, 0, 4, 0, 0],
    };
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

  server.registerRequestHandler('textDocument/colorPresentation', (
    JsonRpcRequest request,
  ) {
    return <Object?>[
      <String, Object?>{
        'label': '#FF8000',
        'textEdit': _textEdit(0, 0, 0, 7, '#FF8000'),
        'additionalTextEdits': <Object?>[_textEdit(2, 0, 2, 0, '// color')],
      },
    ];
  });

  server.registerRequestHandler('textDocument/linkedEditingRange', (
    JsonRpcRequest request,
  ) {
    return <String, Object?>{
      'ranges': <Object?>[_range(0, 5, 0, 9), _range(1, 2, 1, 6)],
      'wordPattern': '[A-Za-z]+',
    };
  });

  server.registerRequestHandler('workspace/symbol', (JsonRpcRequest request) {
    return <Object?>[
      <String, Object?>{
        'name': 'main',
        'kind': 12,
        'containerName': 'Main',
        'location': <String, Object?>{
          'uri': bridgeUri,
          'range': _range(0, 5, 0, 9),
        },
      },
      <String, Object?>{
        'name': 'Other',
        'kind': 5,
        'location': <String, Object?>{'uri': bridgeOtherUri},
      },
    ];
  });

  server.registerRequestHandler('workspaceSymbol/resolve', (
    JsonRpcRequest request,
  ) {
    final Map<String, Object?> params =
        request.paramsMap ?? const <String, Object?>{};
    return <String, Object?>{
      'name': params['name'],
      'kind': params['kind'],
      'location': <String, Object?>{
        'uri': bridgeUri,
        'range': _range(2, 0, 2, 4),
      },
    };
  });

  server.registerRequestHandler('workspace/executeCommand', (
    JsonRpcRequest request,
  ) {
    final Map<String, Object?>? params = request.paramsMap;
    return <String, Object?>{
      'ok': true,
      'command': params?['command'],
      'arguments': params?['arguments'],
    };
  });

  server.registerRequestHandler('textDocument/diagnostic', (
    JsonRpcRequest request,
  ) {
    final Map<String, Object?>? params = request.paramsMap;
    if (params?['previousResultId'] == 'diag-1') {
      return <String, Object?>{'kind': 'unchanged', 'resultId': 'diag-1'};
    }
    return <String, Object?>{
      'kind': 'full',
      'resultId': 'diag-1',
      'items': <Object?>[
        <String, Object?>{
          'range': _range(0, 0, 0, 4),
          'severity': 1,
          'message': 'bad main',
          'code': 'E1',
          'source': 'fake',
        },
        <String, Object?>{
          'range': _range(1, 2, 1, 7),
          'severity': 2,
          'message': 'warn',
          'tags': <int>[1],
        },
      ],
    };
  });

  server.registerRequestHandler('completionItem/resolve', (
    JsonRpcRequest request,
  ) {
    final Map<String, Object?>? params = request.paramsMap;
    return <String, Object?>{
      ...?params,
      'detail': 'resolved detail',
      'documentation': <String, Object?>{
        'kind': 'markdown',
        'value': '**resolved** doc',
      },
      'additionalTextEdits': <Object?>[_textEdit(2, 0, 2, 0, '// resolved')],
    };
  });

  server.registerRequestHandler('codeAction/resolve', (JsonRpcRequest request) {
    final Map<String, Object?>? params = request.paramsMap;
    return <String, Object?>{
      'title': params?['title'],
      'kind': params?['kind'],
      'edit': <String, Object?>{
        'changes': <String, Object?>{
          bridgeUri: <Object?>[_textEdit(0, 5, 0, 9, 'resolved')],
        },
      },
      'command': <String, Object?>{
        'title': 'Resolved apply',
        'command': 'fix.apply',
        'arguments': <Object?>['resolved'],
      },
      'isPreferred': true,
      'data': params?['data'],
    };
  });

  server.registerRequestHandler('documentLink/resolve', (
    JsonRpcRequest request,
  ) {
    final Map<String, Object?>? params = request.paramsMap;
    return <String, Object?>{
      'range': params?['range'],
      'target': bridgeOtherUri,
      'tooltip': 'resolved tooltip',
      'data': params?['data'],
    };
  });
}

/// One started bridge: fake server, client, bridge and tracked document.
class BridgeFixture {
  BridgeFixture({
    required this.harness,
    required this.client,
    required this.features,
    required this.document,
    required this.uri,
    required this.initialStateChanges,
  });

  final FakeLspServerHarness harness;
  final LspClient client;
  final LspLanguageFeatures features;
  final Document document;
  final String uri;

  /// Client state transitions recorded from before `start()`.
  final StateRecorder initialStateChanges;

  FakeLspServer get server => harness.latest;

  /// Recorded LSP request methods (excluding `initialize`/`shutdown`).
  List<String> get requestMethods => <String>[
    for (final JsonRpcRequest request in server.requests) request.method,
  ];

  /// Params of the single request for [method].
  Map<String, Object?> singleParams(String method) =>
      server.requestsFor(method).single.paramsMap!;

  Future<void> dispose() async {
    await client.dispose();
    await harness.closeAll();
    await initialStateChanges.dispose();
  }
}

/// Starts a real client/server pair and returns a ready-to-use bridge.
///
/// The document is tracked before `start()` so `didOpen` is replayed right
/// after `initialized`; `customize` registers request handlers on the server
/// (pass [registerDefaultBridgeHandlers] for the canned responses). When
/// [customize] is omitted, the default bridge handlers are installed.
Future<BridgeFixture> startBridge({
  Map<String, Object?>? capabilities,
  String text = bridgeText,
  String uri = bridgeUri,
  String languageId = 'dart',
  LspLanguageFeatureOptions options = const LspLanguageFeatureOptions(),
  String? Function(Document model)? uriResolver,
  Duration defaultRequestTimeout = const Duration(seconds: 2),
  LspRestartPolicy restartPolicy = const LspRestartPolicy.disabled(),
  void Function(FakeLspServer server)? customize,
  bool registerHandlers = true,
}) async {
  final FakeLspServerHarness harness = FakeLspServerHarness(
    capabilities: capabilities ?? allFeatureCapabilities(),
    customize: (FakeLspServer server) {
      if (registerHandlers) registerDefaultBridgeHandlers(server);
      customize?.call(server);
    },
  );
  final LspClient client = LspClient(
    id: 'bridge',
    createTransport: harness.createTransport,
    restartPolicy: restartPolicy,
    initializeTimeout: const Duration(seconds: 2),
    shutdownTimeout: const Duration(seconds: 2),
    defaultRequestTimeout: defaultRequestTimeout,
  );
  final Document document = Document.create(text);
  client.trackDocument(uri, languageId, document);
  final StateRecorder stateChanges = StateRecorder(client.onStateChanged);
  await client.start();
  await pumpLsp();
  final LspLanguageFeatures features = LspLanguageFeatures(
    client: client,
    options: options,
    uriResolver: uriResolver,
  );
  return BridgeFixture(
    harness: harness,
    client: client,
    features: features,
    document: document,
    uri: uri,
    initialStateChanges: stateChanges,
  );
}

/// Captures the value/error a provider future settles with (test helper:
/// a successful `null` result and a thrown error both come back as `null` /
/// the error object respectively).
Future<Object?> captureThrown(Future<Object?> future) async {
  try {
    return await future;
  } catch (error) {
    return error;
  }
}
