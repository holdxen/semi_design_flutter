// End-to-end tests for every bridge provider: a real in-memory LSP server
// (real framing + JSON-RPC + LspClient + document sync) receives the requests
// and the provider maps its response to the existing `language/` types.
//
// Each provider has at least one success case asserting the exact request
// method/params and the converted result, plus boundary cases (empty, null,
// malformed, server error). Lifecycle/cancellation/timeout/close and the
// registration binding are covered in the sibling test files.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/lsp_language_test_support.dart';

CancellationToken liveToken() => CancellationTokenSource().token;

Map<String, Object?> positionParams(int line, int character) =>
    <String, Object?>{
      'textDocument': <String, Object?>{'uri': bridgeUri},
      'position': <String, Object?>{'line': line, 'character': character},
    };

void main() {
  group('completion', () {
    test(
      'sends URI/position and maps snippet + InsertReplaceEdit items',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        final CompletionList? list = await f.features.completion
            .provideCompletionItems(
              f.document,
              const Position(1, 7),
              liveToken(),
            );

        expect(f.server.requestsFor('textDocument/completion'), hasLength(1));
        expect(f.singleParams('textDocument/completion'), <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'position': <String, Object?>{'line': 0, 'character': 6},
        });
        // No completion context is sent: the existing interface has none.
        expect(
          f.singleParams('textDocument/completion').containsKey('context'),
          isFalse,
        );
        expect(f.features.completion.triggerCharacters, <String>{'.', ':'});

        expect(list, isNotNull);
        expect(list!.isIncomplete, isTrue);
        expect(list.items, hasLength(2));

        final CompletionItem log = list.items[0];
        expect(log.label, 'log');
        expect(log.kind, CompletionItemKind.function);
        // LSP snippet items keep the raw template; the rule tells the suggest
        // accept path to expand placeholders (`extHostLanguageFeatures.ts`).
        expect(log.insertText, r'log(${1:msg})$0');
        expect(
          log.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(log.detail, 'dart:core');
        expect(log.documentation, '**log** message');
        expect(log.sortText, 'a_log');
        expect(log.filterText, 'log');
        expect(log.commitCharacters, <String>['.']);
        expect(log.preselect, isTrue);
        expect(log.deprecated, isTrue);
        expect(log.range, isNull);
        // LSP `command`/`data`/`insertTextMode` reach the typed CompletionItem
        // fields (a generic command is not filtered to triggerSuggest).
        expect(log.command, isNotNull);
        expect(log.command!.id, 'log.run');
        expect(log.command!.title, 'Run log');
        expect(log.command!.arguments, <Object?>[1]);
        expect(log.data, <String, Object?>{'item': 'log'});
        expect(
          log.insertTextMode,
          CompletionItemInsertTextMode.adjustIndentation,
        );

        final CompletionItem print = list.items[1];
        expect(print.label, 'print');
        expect(print.kind, CompletionItemKind.method);
        expect(print.insertText, 'print');
        expect(print.range, Range(1, 1, 1, 6));
        expect(print.insertRange, Range(1, 1, 1, 1));
        expect(print.additionalTextEdits, hasLength(1));
        expect(print.additionalTextEdits.single.range, Range(3, 1, 3, 1));
        expect(print.additionalTextEdits.single.newText, '// add');

        // Rich result keeps the fields the existing type drops.
        final LspCompletionResult? rich = await f.features.completion
            .provideCompletion(f.document, const Position(1, 7), liveToken());
        final LspCompletionItem richLog = rich!.items[0];
        expect(richLog.isSnippet, isTrue);
        expect(richLog.preselect, isTrue);
        expect(richLog.tags, <int>[1]);
        expect(richLog.command!.command, 'log.run');
        expect(richLog.command!.title, 'Run log');
        expect(richLog.command!.arguments, <Object?>[1]);
        final LspCompletionItem richPrint = rich.items[1];
        expect(richPrint.insertRange, Range(1, 1, 1, 1));
        expect(richPrint.replaceRange, Range(1, 1, 1, 6));
        expect(richPrint.additionalTextEdits.single.range, Range(3, 1, 3, 1));
        expect(richPrint.additionalTextEdits.single.newText, '// add');
        expect(f.server.requestsFor('textDocument/completion'), hasLength(2));
      },
    );

    test('empty, null, malformed and server-error outcomes', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/completion',
        (JsonRpcRequest _) => <String, Object?>{
          'isIncomplete': false,
          'items': <Object?>[],
        },
      );
      final CompletionList? empty = await f.features.completion
          .provideCompletionItems(
            f.document,
            const Position(1, 7),
            liveToken(),
          );
      expect(empty, isNotNull);
      expect(empty!.items, isEmpty);
      expect(empty.isIncomplete, isFalse);

      f.server.registerRequestHandler(
        'textDocument/completion',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.completion.provideCompletionItems(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'textDocument/completion',
        (JsonRpcRequest _) => <String, Object?>{'items': 'nope'},
      );
      final Object? malformed = await captureThrown(
        f.features.completion.provideCompletionItems(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
      );
      expect(malformed, isA<LspFeatureException>());
      final LspFeatureException malformedError =
          malformed! as LspFeatureException;
      expect(malformedError.method, 'textDocument/completion');
      expect(malformedError.cause, isA<FormatException>());

      f.server.registerRequestHandler(
        'textDocument/completion',
        (JsonRpcRequest _) => throw const LspResponseError(-32603, 'boom'),
      );
      final Object? serverError = await captureThrown(
        f.features.completion.provideCompletionItems(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
      );
      expect(serverError, isA<LspFeatureException>());
      final LspFeatureException error = serverError! as LspFeatureException;
      expect(error.cause, isA<LspResponseError>());
      expect(error.errorCode, -32603);
      expect(error.message, contains('boom'));
    });
  });

  group('hover', () {
    test('sends URI/position and maps contents + range', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final MonacoHover? hover = await f.features.hover.provideHover(
        f.document,
        const Position(1, 7),
        liveToken(),
      );

      expect(f.server.requestsFor('textDocument/hover'), hasLength(1));
      expect(f.singleParams('textDocument/hover'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'position': <String, Object?>{'line': 0, 'character': 6},
      });
      expect(hover, isNotNull);
      expect(hover!.contents, '**void** main()');
      expect(hover.range, Range(1, 1, 1, 5));
    });

    test('null hover and MarkedString arrays', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/hover',
        (JsonRpcRequest _) => <String, Object?>{
          'contents': <Object?>[
            <String, Object?>{'language': 'dart', 'value': 'void main()'},
            'details',
          ],
        },
      );
      final MonacoHover? hover = await f.features.hover.provideHover(
        f.document,
        const Position(1, 7),
        liveToken(),
      );
      expect(hover!.contents, '```dart\nvoid main()\n```\n\ndetails');
      expect(hover.range, isNull);

      f.server.registerRequestHandler(
        'textDocument/hover',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.hover.provideHover(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
    });
  });

  group('go-to family and references', () {
    test(
      'definition / declaration / implementation / typeDefinition',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final Map<String, Object?> params = positionParams(0, 6);

        final List<MonacoLocation>? definition = await f.features.definition
            .provideDefinition(f.document, const Position(1, 7), liveToken());
        expect(f.server.requestsFor('textDocument/definition'), hasLength(1));
        expect(f.singleParams('textDocument/definition'), params);
        expect(definition!.single.uri, bridgeUri);
        expect(definition.single.range, Range(1, 6, 1, 10));

        final List<MonacoLocation>? declaration = await f.features.declaration
            .provideDeclaration(f.document, const Position(1, 7), liveToken());
        expect(f.server.requestsFor('textDocument/declaration'), hasLength(1));
        expect(f.singleParams('textDocument/declaration'), params);
        expect(declaration!.single.uri, bridgeOtherUri);
        expect(declaration.single.range, Range(3, 2, 3, 5));

        final List<MonacoLocation>? implementation = await f
            .features
            .implementation
            .provideImplementation(
              f.document,
              const Position(1, 7),
              liveToken(),
            );
        expect(
          f.server.requestsFor('textDocument/implementation'),
          hasLength(1),
        );
        expect(f.singleParams('textDocument/implementation'), params);
        // LocationLink: targetUri + targetSelectionRange.
        expect(implementation!.single.uri, bridgeOtherUri);
        expect(implementation.single.range, Range(1, 3, 1, 7));

        final List<MonacoLocation>? typeDefinition = await f
            .features
            .typeDefinition
            .provideTypeDefinition(
              f.document,
              const Position(1, 7),
              liveToken(),
            );
        expect(
          f.server.requestsFor('textDocument/typeDefinition'),
          hasLength(1),
        );
        expect(f.singleParams('textDocument/typeDefinition'), params);
        // Single-object result is normalised to a one-element list.
        expect(typeDefinition!.single.uri, bridgeUri);
        expect(typeDefinition.single.range, Range(2, 3, 2, 9));
      },
    );

    test('definition null / empty / malformed results', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/definition',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.definition.provideDefinition(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'textDocument/definition',
        (JsonRpcRequest _) => <Object?>[],
      );
      expect(
        await f.features.definition.provideDefinition(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isEmpty,
      );

      f.server.registerRequestHandler(
        'textDocument/definition',
        (JsonRpcRequest _) => 'nope',
      );
      final Object? error = await captureThrown(
        f.features.definition.provideDefinition(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
      );
      expect(error, isA<LspFeatureException>());
      expect((error! as LspFeatureException).cause, isA<FormatException>());
    });

    test(
      'declaration / implementation / typeDefinition null and empty results',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final List<String> methods = <String>[
          'textDocument/declaration',
          'textDocument/implementation',
          'textDocument/typeDefinition',
        ];

        for (final String method in methods) {
          f.server.registerRequestHandler(method, (JsonRpcRequest _) => null);
        }
        expect(
          await f.features.declaration.provideDeclaration(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.implementation.provideImplementation(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isNull,
        );
        expect(
          await f.features.typeDefinition.provideTypeDefinition(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isNull,
        );

        for (final String method in methods) {
          f.server.registerRequestHandler(
            method,
            (JsonRpcRequest _) => <Object?>[],
          );
        }
        expect(
          await f.features.declaration.provideDeclaration(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isEmpty,
        );
        expect(
          await f.features.implementation.provideImplementation(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isEmpty,
        );
        expect(
          await f.features.typeDefinition.provideTypeDefinition(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isEmpty,
        );
      },
    );

    test(
      'references sends includeDeclaration context and maps locations',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);
        final Map<String, Object?> base = positionParams(0, 6);

        final List<MonacoLocation>? withoutDecl = await f.features.references
            .provideReferences(
              f.document,
              const Position(1, 7),
              liveToken(),
              includeDeclaration: false,
            );
        expect(f.server.requestsFor('textDocument/references'), hasLength(1));
        expect(f.singleParams('textDocument/references'), <String, Object?>{
          ...base,
          'context': <String, Object?>{'includeDeclaration': false},
        });
        expect(withoutDecl, hasLength(2));
        expect(withoutDecl![0].uri, bridgeUri);
        expect(withoutDecl[0].range, Range(1, 6, 1, 10));
        expect(withoutDecl[1].uri, bridgeOtherUri);
        expect(withoutDecl[1].range, Range(2, 1, 2, 4));

        await f.features.references.provideReferences(
          f.document,
          const Position(1, 7),
          liveToken(),
          includeDeclaration: true,
        );
        expect(f.server.requestsFor('textDocument/references'), hasLength(2));
        expect(
          (f.server
                  .requestsFor('textDocument/references')
                  .last
                  .paramsMap!['context']!
              as Map<String, Object?>)['includeDeclaration'],
          isTrue,
        );

        f.server.registerRequestHandler(
          'textDocument/references',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.references.provideReferences(
            f.document,
            const Position(1, 7),
            liveToken(),
            includeDeclaration: true,
          ),
          isNull,
        );
      },
    );
  });

  group('rename', () {
    test('local edits, full workspace edit and prepareRename', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<MonacoTextEdit>? local = await f.features.rename
          .provideRenameEdits(
            f.document,
            const Position(1, 7),
            'renamed',
            liveToken(),
          );
      expect(f.server.requestsFor('textDocument/rename'), hasLength(1));
      expect(f.singleParams('textDocument/rename'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'position': <String, Object?>{'line': 0, 'character': 6},
        'newName': 'renamed',
      });
      // Only the current document's edits fit the existing type: one from
      // `changes`, one from `documentChanges`.
      expect(local, hasLength(2));
      expect(local![0].range, Range(1, 6, 1, 10));
      expect(local[0].newText, 'renamed');
      expect(local[1].range, Range(2, 3, 2, 7));
      expect(local[1].newText, 'renamed2');

      final LspWorkspaceEdit? workspace = await f.features.rename
          .provideRenameWorkspaceEdit(
            f.document,
            const Position(1, 7),
            'renamed',
            liveToken(),
          );
      expect(workspace!.edits, hasLength(3));
      expect(workspace.uris, <String>[bridgeUri, bridgeOtherUri]);
      expect(workspace.unsupportedResourceOperations, 1);
      expect(workspace.editsForUri(bridgeUri), hasLength(2));
      expect(workspace.editsForUri(bridgeUri)[1].version, 3);
      expect(
        workspace.editsForUri(bridgeOtherUri).single.newText,
        'renamedOther',
      );

      final RenamePrepareResult? prepared = await f.features.rename
          .prepareRename(f.document, const Position(1, 7), liveToken());
      expect(f.server.requestsFor('textDocument/prepareRename'), hasLength(1));
      expect(f.singleParams('textDocument/prepareRename'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'position': <String, Object?>{'line': 0, 'character': 6},
      });
      expect(prepared!.range, Range(1, 6, 1, 10));
      expect(prepared.placeholder, 'main');
      expect(prepared.rejectReason, isNull);
    });

    test(
      'null rename result and prepareRename disabled without capability',
      () async {
        // `renameProvider: true` (boolean) means no `prepareProvider`.
        final Map<String, Object?> capabilities = allFeatureCapabilities()
          ..['renameProvider'] = true;
        final BridgeFixture f = await startBridge(capabilities: capabilities);
        addTearDown(f.dispose);

        expect(f.features.supportsPrepareRename, isFalse);
        expect(
          await f.features.rename.prepareRename(
            f.document,
            const Position(1, 7),
            liveToken(),
          ),
          isNull,
        );
        expect(f.server.requestsFor('textDocument/prepareRename'), isEmpty);

        f.server.registerRequestHandler(
          'textDocument/rename',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.rename.provideRenameEdits(
            f.document,
            const Position(1, 7),
            'x',
            liveToken(),
          ),
          isNull,
        );
      },
    );

    test('prepareRename defaultBehavior and rejection mapping', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/prepareRename',
        (JsonRpcRequest _) => <String, Object?>{'defaultBehavior': true},
      );
      final RenamePrepareResult? fallback = await f.features.rename
          .prepareRename(f.document, const Position(1, 7), liveToken());
      expect(fallback, isNotNull);
      expect(fallback!.range, isNull);
      expect(fallback.placeholder, isNull);
      expect(fallback.rejectReason, isNull);

      f.server.registerRequestHandler(
        'textDocument/prepareRename',
        (JsonRpcRequest _) => <String, Object?>{'defaultBehavior': false},
      );
      final RenamePrepareResult? rejected = await f.features.rename
          .prepareRename(f.document, const Position(1, 7), liveToken());
      expect(rejected!.rejectReason, isNotNull);
    });
  });

  group('document symbols and folding ranges', () {
    test('hierarchical symbols with children', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<DocumentSymbol>? symbols = await f.features.documentSymbols
          .provideDocumentSymbols(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/documentSymbol'), hasLength(1));
      expect(f.singleParams('textDocument/documentSymbol'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(symbols, hasLength(1));
      final DocumentSymbol main = symbols!.single;
      expect(main.name, 'main');
      expect(main.detail, 'void');
      expect(main.kind, 'function');
      expect(main.range, Range(1, 1, 3, 1));
      expect(main.selectionRange, Range(1, 6, 1, 10));
      expect(main.children, hasLength(1));
      expect(main.children.single.name, 'local');
      expect(main.children.single.kind, 'variable');
      expect(main.children.single.range, Range(2, 3, 2, 7));
    });

    test(
      'SymbolInformation filtered by document URI, null and empty',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        f.server.registerRequestHandler(
          'textDocument/documentSymbol',
          (JsonRpcRequest _) => <Object?>[
            <String, Object?>{
              'name': 'mine',
              'kind': 12,
              'location': <String, Object?>{
                'uri': bridgeUri,
                'range': <String, Object?>{
                  'start': <String, Object?>{'line': 0, 'character': 5},
                  'end': <String, Object?>{'line': 0, 'character': 9},
                },
              },
            },
            <String, Object?>{
              'name': 'theirs',
              'kind': 5,
              'location': <String, Object?>{
                'uri': bridgeOtherUri,
                'range': <String, Object?>{
                  'start': <String, Object?>{'line': 1, 'character': 0},
                  'end': <String, Object?>{'line': 1, 'character': 4},
                },
              },
            },
          ],
        );
        final List<DocumentSymbol>? symbols = await f.features.documentSymbols
            .provideDocumentSymbols(f.document, liveToken());
        expect(symbols, hasLength(1));
        expect(symbols!.single.name, 'mine');
        expect(symbols.single.kind, 'function');
        expect(symbols.single.range, Range(1, 6, 1, 10));
        expect(symbols.single.selectionRange, Range(1, 6, 1, 10));

        f.server.registerRequestHandler(
          'textDocument/documentSymbol',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.documentSymbols.provideDocumentSymbols(
            f.document,
            liveToken(),
          ),
          isNull,
        );

        f.server.registerRequestHandler(
          'textDocument/documentSymbol',
          (JsonRpcRequest _) => <Object?>[],
        );
        expect(
          await f.features.documentSymbols.provideDocumentSymbols(
            f.document,
            liveToken(),
          ),
          isEmpty,
        );
      },
    );

    test('folding ranges shift to one-based lines and map kinds', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<MonacoFoldingRange>? ranges = await f.features.foldingRanges
          .provideFoldingRanges(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/foldingRange'), hasLength(1));
      expect(f.singleParams('textDocument/foldingRange'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(ranges, hasLength(3));
      expect(ranges![0].startLine, 1);
      expect(ranges[0].endLine, 3);
      expect(ranges[0].kind, FoldingRangeKind.comment);
      expect(ranges[1].startLine, 2);
      expect(ranges[1].endLine, 3);
      expect(ranges[1].kind, isNull);
      expect(ranges[2].startLine, 3);
      expect(ranges[2].endLine, 3);
      expect(ranges[2].kind, isNull);

      f.server.registerRequestHandler(
        'textDocument/foldingRange',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.foldingRanges.provideFoldingRanges(
          f.document,
          liveToken(),
        ),
        isNull,
      );

      f.server.registerRequestHandler(
        'textDocument/foldingRange',
        (JsonRpcRequest _) => <Object?>[],
      );
      expect(
        await f.features.foldingRanges.provideFoldingRanges(
          f.document,
          liveToken(),
        ),
        isEmpty,
      );
    });
  });

  group('formatting', () {
    test('document formatting sends tabSize/insertSpaces options', () async {
      final BridgeFixture f = await startBridge(
        options: const LspLanguageFeatureOptions(
          formattingOptions: MonacoFormattingOptions(
            tabSize: 2,
            insertSpaces: false,
          ),
        ),
      );
      addTearDown(f.dispose);

      final List<MonacoTextEdit>? edits = await f.features.formatting
          .provideDocumentFormattingEdits(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/formatting'), hasLength(1));
      expect(f.singleParams('textDocument/formatting'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'options': <String, Object?>{'tabSize': 2, 'insertSpaces': false},
      });
      expect(edits, hasLength(1));
      expect(edits!.single.range, Range(1, 1, 3, 1));
      expect(edits.single.newText, 'void main() {}\n');
    });

    test(
      'formattingOptionsFor overrides static options and null result',
      () async {
        final BridgeFixture f = await startBridge(
          options: LspLanguageFeatureOptions(
            formattingOptions: const MonacoFormattingOptions(tabSize: 2),
            formattingOptionsFor: (dynamic _) =>
                const MonacoFormattingOptions(tabSize: 8, insertSpaces: false),
          ),
        );
        addTearDown(f.dispose);

        expect(
          f.features.formattingOptionsFor(f.document),
          const MonacoFormattingOptions(tabSize: 8, insertSpaces: false),
        );
        await f.features.formatting.provideDocumentFormattingEdits(
          f.document,
          liveToken(),
        );
        expect(
          (f.singleParams('textDocument/formatting')['options']!
              as Map<String, Object?>)['tabSize'],
          8,
        );

        f.server.registerRequestHandler(
          'textDocument/formatting',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.formatting.provideDocumentFormattingEdits(
            f.document,
            liveToken(),
          ),
          isNull,
        );
      },
    );

    test('range formatting sends the converted range and options', () async {
      final BridgeFixture f = await startBridge(
        options: const LspLanguageFeatureOptions(
          formattingOptions: MonacoFormattingOptions(
            tabSize: 2,
            insertSpaces: true,
          ),
        ),
      );
      addTearDown(f.dispose);

      final List<MonacoTextEdit>? edits = await f.features.rangeFormatting
          .provideDocumentRangeFormattingEdits(
            f.document,
            Range(2, 1, 2, 6),
            liveToken(),
          );
      expect(
        f.server.requestsFor('textDocument/rangeFormatting'),
        hasLength(1),
      );
      expect(f.singleParams('textDocument/rangeFormatting'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'range': <String, Object?>{
          'start': <String, Object?>{'line': 1, 'character': 0},
          'end': <String, Object?>{'line': 1, 'character': 5},
        },
        'options': <String, Object?>{'tabSize': 2, 'insertSpaces': true},
      });
      expect(edits!.single.range, Range(2, 1, 2, 6));
      expect(edits.single.newText, '  print();');

      f.server.registerRequestHandler(
        'textDocument/rangeFormatting',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.rangeFormatting.provideDocumentRangeFormattingEdits(
          f.document,
          Range(2, 1, 2, 6),
          liveToken(),
        ),
        isNull,
      );
    });

    test('on-type formatting uses capability trigger characters', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      expect(f.features.onTypeFormatting.autoFormatTriggerCharacters, <String>[
        '}',
        ';',
      ]);
      final List<MonacoTextEdit>? edits = await f.features.onTypeFormatting
          .provideOnTypeFormattingEdits(
            f.document,
            const Position(2, 2),
            '}',
            const MonacoFormattingOptions(tabSize: 3, insertSpaces: true),
            liveToken(),
          );
      expect(
        f.server.requestsFor('textDocument/onTypeFormatting'),
        hasLength(1),
      );
      expect(f.singleParams('textDocument/onTypeFormatting'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'position': <String, Object?>{'line': 1, 'character': 1},
        'ch': '}',
        'options': <String, Object?>{'tabSize': 3, 'insertSpaces': true},
      });
      expect(edits, hasLength(2));
      expect(edits![0].range, Range(2, 1, 2, 1));
      expect(edits[0].newText, '  ');
      expect(edits[1].range, Range(2, 3, 2, 4));
      expect(edits[1].newText, ';');

      f.server.registerRequestHandler(
        'textDocument/onTypeFormatting',
        (JsonRpcRequest _) => <Object?>[],
      );
      expect(
        await f.features.onTypeFormatting.provideOnTypeFormattingEdits(
          f.document,
          const Position(2, 2),
          '}',
          const MonacoFormattingOptions(),
          liveToken(),
        ),
        isEmpty,
      );

      f.server.registerRequestHandler(
        'textDocument/onTypeFormatting',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.onTypeFormatting.provideOnTypeFormattingEdits(
          f.document,
          const Position(2, 2),
          '}',
          const MonacoFormattingOptions(),
          liveToken(),
        ),
        isNull,
      );
    });
  });

  group('code actions', () {
    test('sends range + context and projects actions and commands', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<CodeAction>? actions = await f.features.codeActions
          .provideCodeActions(f.document, Range(1, 6, 1, 10), liveToken());
      expect(f.server.requestsFor('textDocument/codeAction'), hasLength(1));
      expect(f.singleParams('textDocument/codeAction'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
        'range': <String, Object?>{
          'start': <String, Object?>{'line': 0, 'character': 5},
          'end': <String, Object?>{'line': 0, 'character': 9},
        },
        'context': <String, Object?>{
          'diagnostics': <Object?>[],
          'triggerKind': 1,
        },
      });
      expect(actions, hasLength(2));

      final CodeAction fix = actions![0];
      expect(fix.title, 'Fix it');
      expect(fix.kind, 'quickfix');
      expect(fix.isPreferred, isTrue);
      expect(fix.disabled, 'not yet');
      expect(fix.command, 'fix.apply');
      // Only the current document's edit survives the existing type.
      expect(fix.edit, hasLength(1));
      expect(fix.edit.single.range, Range(1, 6, 1, 10));
      expect(fix.edit.single.newText, 'fixed');

      final CodeAction command = actions[1];
      expect(command.title, 'Run tool');
      expect(command.command, 'tool.run');
      expect(command.edit, isEmpty);
      expect(command.disabled, isNull);
      expect(command.isPreferred, isFalse);

      final List<LspCodeAction>? rich = await f.features.codeActions
          .provideCodeActionsDetailed(
            f.document,
            Range(1, 6, 1, 10),
            liveToken(),
          );
      final LspCodeAction richFix = rich![0];
      expect(richFix.edit!.edits, hasLength(2));
      expect(richFix.edit!.uris, <String>[bridgeUri, bridgeOtherUri]);
      expect(richFix.command!.arguments, <Object?>[
        <String, Object?>{'id': 1},
      ]);
      expect(richFix.data, <String, Object?>{'action': 'fix'});
      expect(rich[1].edit, isNull);
      expect(rich[1].command!.arguments, <Object?>['--flag']);
    });

    test('triggerKind option, empty and null results', () async {
      final BridgeFixture f = await startBridge(
        options: const LspLanguageFeatureOptions(codeActionTriggerKind: 2),
      );
      addTearDown(f.dispose);

      f.server.registerRequestHandler(
        'textDocument/codeAction',
        (JsonRpcRequest _) => <Object?>[],
      );
      final List<CodeAction>? empty = await f.features.codeActions
          .provideCodeActions(f.document, Range(1, 1, 1, 2), liveToken());
      expect(empty, isEmpty);
      expect(
        (f.singleParams('textDocument/codeAction')['context']!
            as Map<String, Object?>)['triggerKind'],
        2,
      );

      f.server.registerRequestHandler(
        'textDocument/codeAction',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.codeActions.provideCodeActions(
          f.document,
          Range(1, 1, 1, 2),
          liveToken(),
        ),
        isNull,
      );
    });
  });

  group('signature help, highlights, selection ranges and links', () {
    test(
      'signature help maps parameter offsets and clamps active indices',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        final SignatureHelp? help = await f.features.signatureHelp
            .provideSignatureHelp(
              f.document,
              const Position(1, 8),
              liveToken(),
            );
        expect(
          f.server.requestsFor('textDocument/signatureHelp'),
          hasLength(1),
        );
        expect(
          f.singleParams('textDocument/signatureHelp'),
          positionParams(0, 7),
        );
        expect(help, isNotNull);
        expect(help!.signatures, hasLength(1));
        final SignatureInformation signature = help.signatures.single;
        expect(signature.label, 'print(Object? object)');
        expect(signature.documentation, 'Prints.');
        expect(signature.parameters.single.label, 'Object? object');
        expect(signature.parameters.single.documentation, 'thing');
        expect(help.activeSignature, 0);
        expect(help.activeParameter, 0);

        f.server.registerRequestHandler(
          'textDocument/signatureHelp',
          (JsonRpcRequest _) => <String, Object?>{
            'signatures': <Object?>[],
            'activeSignature': 3,
            'activeParameter': 2,
          },
        );
        expect(
          await f.features.signatureHelp.provideSignatureHelp(
            f.document,
            const Position(1, 8),
            liveToken(),
          ),
          isNull,
        );

        f.server.registerRequestHandler(
          'textDocument/signatureHelp',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.signatureHelp.provideSignatureHelp(
            f.document,
            const Position(1, 8),
            liveToken(),
          ),
          isNull,
        );
      },
    );

    test('document highlights map kinds', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<DocumentHighlight>? highlights = await f
          .features
          .documentHighlight
          .provideDocumentHighlights(
            f.document,
            const Position(1, 7),
            liveToken(),
          );
      expect(
        f.server.requestsFor('textDocument/documentHighlight'),
        hasLength(1),
      );
      expect(
        f.singleParams('textDocument/documentHighlight'),
        positionParams(0, 6),
      );
      expect(highlights, hasLength(3));
      expect(highlights![0].range, Range(1, 6, 1, 10));
      expect(highlights[0].kind, DocumentHighlightKind.read);
      expect(highlights[1].range, Range(2, 3, 2, 8));
      expect(highlights[1].kind, DocumentHighlightKind.write);
      expect(highlights[2].range, Range(1, 1, 1, 5));
      expect(highlights[2].kind, DocumentHighlightKind.text);

      f.server.registerRequestHandler(
        'textDocument/documentHighlight',
        (JsonRpcRequest _) => <Object?>[],
      );
      expect(
        await f.features.documentHighlight.provideDocumentHighlights(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isEmpty,
      );

      f.server.registerRequestHandler(
        'textDocument/documentHighlight',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.documentHighlight.provideDocumentHighlights(
          f.document,
          const Position(1, 7),
          liveToken(),
        ),
        isNull,
      );
    });

    test(
      'selection ranges send all positions and build parent chains',
      () async {
        final BridgeFixture f = await startBridge();
        addTearDown(f.dispose);

        final List<List<SelectionRange>>? chains = await f
            .features
            .selectionRange
            .provideSelectionRanges(f.document, <Position>[
              const Position(1, 7),
            ], liveToken());
        expect(
          f.server.requestsFor('textDocument/selectionRange'),
          hasLength(1),
        );
        expect(f.singleParams('textDocument/selectionRange'), <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'positions': <Object?>[
            <String, Object?>{'line': 0, 'character': 6},
          ],
        });
        expect(chains, hasLength(1));
        expect(chains!.single.map((SelectionRange r) => r.range), <Range>[
          Range(1, 6, 1, 10),
          Range(1, 1, 1, 10),
          Range(1, 1, 3, 2),
        ]);

        f.server.registerRequestHandler(
          'textDocument/selectionRange',
          (JsonRpcRequest _) => <Object?>[],
        );
        expect(
          await f.features.selectionRange.provideSelectionRanges(
            f.document,
            <Position>[const Position(1, 7)],
            liveToken(),
          ),
          isEmpty,
        );

        f.server.registerRequestHandler(
          'textDocument/selectionRange',
          (JsonRpcRequest _) => null,
        );
        expect(
          await f.features.selectionRange.provideSelectionRanges(
            f.document,
            <Position>[const Position(1, 7)],
            liveToken(),
          ),
          isNull,
        );
      },
    );

    test('document links map target/tooltip and handle empty', () async {
      final BridgeFixture f = await startBridge();
      addTearDown(f.dispose);

      final List<MonacoDocumentLink>? links = await f.features.documentLinks
          .provideDocumentLinks(f.document, liveToken());
      expect(f.server.requestsFor('textDocument/documentLink'), hasLength(1));
      expect(f.singleParams('textDocument/documentLink'), <String, Object?>{
        'textDocument': <String, Object?>{'uri': bridgeUri},
      });
      expect(links, hasLength(1));
      expect(links!.single.range, Range(1, 6, 1, 10));
      expect(links.single.target, bridgeOtherUri);
      expect(links.single.tooltip, 'other');

      f.server.registerRequestHandler(
        'textDocument/documentLink',
        (JsonRpcRequest _) => <Object?>[],
      );
      expect(
        await f.features.documentLinks.provideDocumentLinks(
          f.document,
          liveToken(),
        ),
        isEmpty,
      );

      f.server.registerRequestHandler(
        'textDocument/documentLink',
        (JsonRpcRequest _) => null,
      );
      expect(
        await f.features.documentLinks.provideDocumentLinks(
          f.document,
          liveToken(),
        ),
        isNull,
      );
    });
  });
}
