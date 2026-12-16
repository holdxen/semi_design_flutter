// Minimal client/server capability handling for the vertical slice:
// `textDocumentSync` (open/close + full/incremental changes), publish
// diagnostics and the static client capabilities sent in `initialize`.
//
// Upstream monaco-lsp-client derives 22 feature registrations from server
// capabilities (`LspCapabilitiesRegistry`). This slice only models what the
// LSP core itself consumes; provider features can extend
// [LspServerCapabilities.raw] later.

/// How the server wants document content changes delivered.
enum LspTextDocumentSyncKind { none, full, incremental }

/// Parsed `textDocumentSync` server capability.
class LspTextDocumentSync {
  const LspTextDocumentSync({required this.kind, required this.openClose});

  /// Nothing is synchronized.
  static const LspTextDocumentSync none = LspTextDocumentSync(
    kind: LspTextDocumentSyncKind.none,
    openClose: false,
  );

  /// Full-document sync with open/close notifications.
  static const LspTextDocumentSync full = LspTextDocumentSync(
    kind: LspTextDocumentSyncKind.full,
    openClose: true,
  );

  /// Incremental sync with open/close notifications.
  static const LspTextDocumentSync incremental = LspTextDocumentSync(
    kind: LspTextDocumentSyncKind.incremental,
    openClose: true,
  );

  final LspTextDocumentSyncKind kind;

  /// Whether `didOpen`/`didClose` are expected.
  final bool openClose;

  /// Whether `didChange` is expected.
  bool get sendsChanges => kind != LspTextDocumentSyncKind.none;

  /// Whether any document notification should be sent at all.
  bool get isEnabled => openClose || sendsChanges;

  /// Parses `TextDocumentSyncKind | TextDocumentSyncOptions | null`.
  ///
  /// A numeric capability enables open/close whenever the kind is non-none.
  /// For an options object, `openClose` defaults to `true` when `change` is
  /// non-zero (pragmatic: a server asking for `change: 2` without `openClose`
  /// still cannot track a document without `didOpen`); an explicit
  /// `openClose: false` is respected.
  factory LspTextDocumentSync.fromJson(Object? json) {
    if (json is num) {
      final LspTextDocumentSyncKind kind = switch (json.toInt()) {
        1 => LspTextDocumentSyncKind.full,
        2 => LspTextDocumentSyncKind.incremental,
        _ => LspTextDocumentSyncKind.none,
      };
      return LspTextDocumentSync(
        kind: kind,
        openClose: kind != LspTextDocumentSyncKind.none,
      );
    }
    if (json is Map) {
      final Object? change = json['change'];
      final LspTextDocumentSyncKind kind = switch (change is num
          ? change.toInt()
          : 0) {
        1 => LspTextDocumentSyncKind.full,
        2 => LspTextDocumentSyncKind.incremental,
        _ => LspTextDocumentSyncKind.none,
      };
      final Object? openClose = json['openClose'];
      return LspTextDocumentSync(
        kind: kind,
        openClose: openClose is bool
            ? openClose
            : kind != LspTextDocumentSyncKind.none,
      );
    }
    return none;
  }

  @override
  String toString() =>
      'LspTextDocumentSync(kind: ${kind.name}, openClose: $openClose)';
}

/// The subset of `InitializeResult.capabilities` consumed by the LSP core.
class LspServerCapabilities {
  const LspServerCapabilities({
    this.textDocumentSync = LspTextDocumentSync.none,
    this.hasDiagnosticProvider = false,
    this.raw = const <String, Object?>{},
  });

  /// Nothing advertised.
  static const LspServerCapabilities empty = LspServerCapabilities();

  final LspTextDocumentSync textDocumentSync;

  /// Whether the server advertises pull diagnostics
  /// (`textDocument/diagnostic`). Parsed for future pull support; this slice
  /// only consumes push diagnostics (`textDocument/publishDiagnostics`).
  final bool hasDiagnosticProvider;

  /// Unmodified capabilities object, for provider features added later.
  final Map<String, Object?> raw;

  factory LspServerCapabilities.fromJson(Map<String, Object?> json) {
    return LspServerCapabilities(
      textDocumentSync: LspTextDocumentSync.fromJson(json['textDocumentSync']),
      hasDiagnosticProvider: json['diagnosticProvider'] != null,
      raw: Map<String, Object?>.unmodifiable(json),
    );
  }
}

/// Static `ClientCapabilities` sent in `initialize`.
///
/// Only capabilities this core actually honours are advertised:
///  * synchronization: static (no dynamic registration), no willSave/didSave;
///  * publish diagnostics: related information, tags 1/2, version, data;
///  * workspace: `symbol`, `executeCommand` and `refreshSupport` for code lens,
///    inlay hints, semantic tokens and diagnostics;
///  * text document: completion (snippet/insert-replace/resolve), hover, code
///    lens, code action literal + resolve, document link (tooltip + resolve),
///    document color, inlay hint (resolve), semantic tokens (full + delta +
///    range; the standard token type/modifier lists), linked editing range and
///    pull diagnostics (`diagnostic.relatedDocumentSupport`).
///
/// `workspace/applyEdit`, `workspace/configuration` and workspace folders are
/// advertised as unsupported; the client still answers those server requests
/// defensively (see [LspClient]).
///
/// The semantic-token lists are the standard LSP 3.17 sets, so servers that
/// support them emit tokens whose legend is a subset of what we advertise.
Map<String, Object?> buildLspClientCapabilities() => <String, Object?>{
  'workspace': <String, Object?>{
    'applyEdit': false,
    'configuration': false,
    'workspaceFolders': false,
    'symbol': <String, Object?>{
      'dynamicRegistration': false,
      'symbolKind': <String, Object?>{
        'valueSet': <int>[for (int kind = 1; kind <= 26; kind++) kind],
      },
    },
    'executeCommand': <String, Object?>{'dynamicRegistration': false},
    'codeLens': <String, Object?>{'refreshSupport': true},
    'inlayHint': <String, Object?>{'refreshSupport': true},
    'semanticTokens': <String, Object?>{'refreshSupport': true},
    'diagnostics': <String, Object?>{'refreshSupport': true},
  },
  'textDocument': <String, Object?>{
    'synchronization': <String, Object?>{
      'dynamicRegistration': false,
      'willSave': false,
      'willSaveWaitUntil': false,
      'didSave': false,
    },
    'publishDiagnostics': <String, Object?>{
      'relatedInformation': true,
      'tagSupport': <String, Object?>{
        'valueSet': <int>[1, 2],
      },
      'versionSupport': true,
      'codeDescriptionSupport': false,
      'dataSupport': true,
    },
    'completion': <String, Object?>{
      'dynamicRegistration': false,
      'completionItem': <String, Object?>{
        'snippetSupport': true,
        'commitCharactersSupport': true,
        'documentationFormat': <String>['markdown', 'plaintext'],
        'insertReplaceSupport': true,
        'resolveSupport': <String, Object?>{
          'properties': <String>[
            'documentation',
            'detail',
            'additionalTextEdits',
            'command',
          ],
        },
        'labelDetailsSupport': false,
      },
      'contextSupport': false,
    },
    'hover': <String, Object?>{
      'dynamicRegistration': false,
      'contentFormat': <String>['markdown', 'plaintext'],
    },
    'codeLens': <String, Object?>{'dynamicRegistration': false},
    'codeAction': <String, Object?>{
      'dynamicRegistration': false,
      'codeActionLiteralSupport': <String, Object?>{
        'codeActionKind': <String, Object?>{
          'valueSet': <String>[
            'quickfix',
            'refactor',
            'refactor.extract',
            'refactor.inline',
            'refactor.rewrite',
            'source',
            'source.organizeImports',
            'source.fixAll',
          ],
        },
      },
      'isPreferredSupport': true,
      'disabledSupport': true,
      'dataSupport': true,
      'resolveSupport': <String, Object?>{
        'properties': <String>['edit', 'command'],
      },
    },
    'documentLink': <String, Object?>{
      'dynamicRegistration': false,
      'tooltipSupport': true,
    },
    'documentColor': <String, Object?>{'dynamicRegistration': false},
    'inlayHint': <String, Object?>{
      'dynamicRegistration': false,
      'resolveSupport': <String, Object?>{
        'properties': <String>[
          'tooltip',
          'textEdits',
          'label.tooltip',
          'label.location',
          'label.command',
        ],
      },
    },
    'semanticTokens': <String, Object?>{
      'dynamicRegistration': false,
      'requests': <String, Object?>{
        'range': true,
        'full': <String, Object?>{'delta': true},
      },
      'tokenTypes': <String>[
        'namespace',
        'type',
        'class',
        'enum',
        'interface',
        'struct',
        'typeParameter',
        'parameter',
        'variable',
        'property',
        'enumMember',
        'event',
        'function',
        'method',
        'macro',
        'keyword',
        'modifier',
        'comment',
        'string',
        'number',
        'regexp',
        'operator',
        'decorator',
      ],
      'tokenModifiers': <String>[
        'declaration',
        'definition',
        'readonly',
        'static',
        'deprecated',
        'abstract',
        'async',
        'modification',
        'documentation',
        'defaultLibrary',
      ],
      'formats': <String>['relative'],
      'overlappingTokenSupport': false,
      'multilineTokenSupport': false,
      'serverCancelSupport': true,
      'augmentsSyntaxTokens': false,
    },
    'linkedEditingRange': <String, Object?>{'dynamicRegistration': false},
    'diagnostic': <String, Object?>{
      'dynamicRegistration': false,
      'relatedDocumentSupport': true,
    },
  },
};
