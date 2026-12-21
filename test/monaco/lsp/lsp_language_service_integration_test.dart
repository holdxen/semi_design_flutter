// Full integration: existing language feature services → LspLanguageFeatureBinding
// → bridge providers → LspClient → fake in-memory LSP server.
//
// The per-provider tests call the provider objects directly; these tests go
// through the public service APIs (`HoverService`, `CompletionService`, …)
// exactly as the editor does, proving that registration, provider selection,
// projection and request mapping all line up with the existing feature services.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_highlight.dart';
import 'package:semi_design_flutter/src/monaco/language/document_link.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/on_type_formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/language/signature_help.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'support/fake_lsp_server.dart';
import 'support/lsp_language_test_support.dart';
import 'support/lsp_test_utils.dart';

class _Integration {
  _Integration({
    required this.harness,
    required this.client,
    required this.controller,
    required this.features,
    required this.binding,
    required this.services,
  });

  final FakeLspServerHarness harness;
  final LspClient client;
  final MonacoEditorController controller;
  final LspLanguageFeatures features;
  final LspLanguageFeatureBinding binding;
  final LspLanguageServiceSet services;

  FakeLspServer get server => harness.latest;

  Future<void> dispose() async {
    binding.detach();
    await client.dispose();
    await harness.closeAll();
    controller.dispose();
  }
}

Future<_Integration> _startIntegration() async {
  final FakeLspServerHarness harness = FakeLspServerHarness(
    capabilities: allFeatureCapabilities(),
    customize: registerDefaultBridgeHandlers,
  );
  final LspClient client = LspClient(
    id: 'integration',
    createTransport: harness.createTransport,
    restartPolicy: const LspRestartPolicy.disabled(),
    initializeTimeout: const Duration(seconds: 2),
    shutdownTimeout: const Duration(seconds: 2),
    defaultRequestTimeout: const Duration(seconds: 2),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: bridgeText,
    languageId: 'dart',
  );
  client.trackDocument(bridgeUri, 'dart', controller.model);
  await client.start();
  await pumpLsp();

  final LspLanguageFeatures features = LspLanguageFeatures(client: client);
  final LspLanguageServiceSet services = LspLanguageServiceSet(
    completion: CompletionService(),
    hover: HoverService(),
    definition: DefinitionService(),
    declaration: DeclarationService(),
    implementation: ImplementationService(),
    typeDefinition: TypeDefinitionService(),
    references: ReferenceService(),
    rename: RenameService(),
    documentSymbols: DocumentSymbolService(),
    foldingRanges: FoldingRangeService(),
    formatting: DocumentFormattingService(),
    rangeFormatting: DocumentRangeFormattingService(),
    codeActions: CodeActionService(),
    signatureHelp: SignatureHelpService(),
    documentHighlight: DocumentHighlightService(),
    selectionRange: SelectionRangeService(),
    documentLinks: DocumentLinkService(),
    onTypeFormatting: OnTypeFormattingService(),
  );
  final LspLanguageFeatureBinding binding = LspLanguageFeatureBinding(
    features: features,
    services: services,
  )..attach();
  expect(binding.isRegistered, isTrue);
  expect(binding.registrationCount, 18);
  return _Integration(
    harness: harness,
    client: client,
    controller: controller,
    features: features,
    binding: binding,
    services: services,
  );
}

void main() {
  group('service integration', () {
    test('hover, completion, go-to family and references', () async {
      final _Integration it = await _startIntegration();
      addTearDown(it.dispose);

      final MonacoHover? hover = await it.services.hover!.provideHover(
        controller: it.controller,
        position: const Position(1, 7),
      );
      expect(hover!.contents, '**void** main()');
      expect(hover.range, Range(1, 1, 1, 5));
      // The tracked URI (original mixed-case spelling) is sent.
      expect(
        it.server.lastRequestParams('textDocument/hover')!['textDocument'],
        <String, Object?>{'uri': bridgeUri},
      );

      final CompletionList? completions = await it.services.completion!
          .provideCompletions(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(completions, isNotNull);
      expect(completions!.isIncomplete, isTrue);
      expect(completions.items.map((CompletionItem i) => i.label), <String>[
        'log',
        'print',
      ]);
      // The snippet template stays raw and the `InsertAsSnippet` rule tells
      // the suggest accept path to expand it (extension-host conversion).
      expect(completions.items[0].insertText, r'log(${1:msg})$0');
      expect(
        completions.items[0].insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(completions.items[1].range, Range(1, 1, 1, 6));

      final List<MonacoLocation> definitions = await it.services.definition!
          .findDefinitions(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(definitions.single.uri, bridgeUri);
      expect(definitions.single.range, Range(1, 6, 1, 10));

      final List<MonacoLocation> declarations = await it.services.declaration!
          .findDeclarations(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(declarations.single.uri, bridgeOtherUri);
      expect(declarations.single.range, Range(3, 2, 3, 5));

      final List<MonacoLocation> implementations = await it
          .services
          .implementation!
          .findImplementations(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(implementations.single.uri, bridgeOtherUri);
      expect(implementations.single.range, Range(1, 3, 1, 7));

      final List<MonacoLocation> typeDefinitions = await it
          .services
          .typeDefinition!
          .findTypeDefinitions(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(typeDefinitions.single.uri, bridgeUri);
      expect(typeDefinitions.single.range, Range(2, 3, 2, 9));

      final List<MonacoLocation> references = await it.services.references!
          .findReferences(
            controller: it.controller,
            position: const Position(1, 7),
            includeDeclaration: false,
          );
      expect(references, hasLength(2));
      expect(references[0].uri, bridgeUri);
      expect(references[1].uri, bridgeOtherUri);
      expect(
        (it.server.lastRequestParams('textDocument/references')!['context']!
            as Map<String, Object?>)['includeDeclaration'],
        isFalse,
      );
    });

    test('rename, document symbols, folding ranges and formatting', () async {
      final _Integration it = await _startIntegration();
      addTearDown(it.dispose);

      final List<MonacoTextEdit>? rename = await it.services.rename!
          .provideRename(
            controller: it.controller,
            position: const Position(1, 7),
            newName: 'renamed',
          );
      expect(rename, hasLength(2));
      expect(rename![0].range, Range(1, 6, 1, 10));
      expect(rename[0].newText, 'renamed');
      expect(rename[1].range, Range(2, 3, 2, 7));
      expect(rename[1].newText, 'renamed2');
      expect(
        it.server.lastRequestParams('textDocument/rename')!['newName'],
        'renamed',
      );

      final RenamePrepareResult? prepared = await it.services.rename!
          .prepareRename(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(prepared!.range, Range(1, 6, 1, 10));
      expect(prepared.placeholder, 'main');
      expect(it.server.requestsFor('textDocument/prepareRename'), hasLength(1));

      final List<DocumentSymbol> symbols = await it.services.documentSymbols!
          .provideSymbols(controller: it.controller);
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'main');
      expect(symbols.single.kind, 'function');
      expect(symbols.single.children.single.name, 'local');

      // FoldingRangeService filters impossible ranges: the third server range
      // (3..3) is dropped, the other two survive sorted by start line.
      final List<MonacoFoldingRange> folding = await it.services.foldingRanges!
          .provideFoldingRanges(controller: it.controller);
      expect(folding, hasLength(2));
      expect(folding[0].startLine, 1);
      expect(folding[0].endLine, 3);
      expect(folding[0].kind, FoldingRangeKind.comment);
      expect(folding[1].startLine, 2);
      expect(folding[1].endLine, 3);
      expect(folding[1].kind, isNull);

      final List<MonacoTextEdit>? formatted = await it.services.formatting!
          .provideFormatting(controller: it.controller);
      expect(formatted, hasLength(1));
      expect(formatted!.single.range, Range(1, 1, 3, 1));
      expect(formatted.single.newText, 'void main() {}\n');
      expect(
        it.server.lastRequestParams('textDocument/formatting')!['options'],
        <String, Object?>{'tabSize': 4, 'insertSpaces': true},
      );

      final List<MonacoTextEdit>? rangeFormatted = await it
          .services
          .rangeFormatting!
          .provideFormatting(
            controller: it.controller,
            range: Range(1, 1, 2, 6),
          );
      expect(rangeFormatted, hasLength(1));
      expect(rangeFormatted!.single.range, Range(2, 1, 2, 6));
      expect(
        it.server.lastRequestParams('textDocument/rangeFormatting')!['range'],
        <String, Object?>{
          'start': <String, Object?>{'line': 0, 'character': 0},
          'end': <String, Object?>{'line': 1, 'character': 5},
        },
      );
    });

    test('code actions, signature help, highlights, selection ranges, links '
        'and on-type formatting', () async {
      final _Integration it = await _startIntegration();
      addTearDown(it.dispose);

      final List<CodeAction> actions = await it.services.codeActions!
          .provideCodeActions(
            controller: it.controller,
            range: Range(1, 6, 1, 10),
          );
      expect(actions, hasLength(2));
      expect(actions[0].title, 'Fix it');
      expect(actions[0].kind, 'quickfix');
      expect(actions[0].isPreferred, isTrue);
      expect(actions[0].disabled, 'not yet');
      expect(actions[0].command, 'fix.apply');
      // Only the current document's edit is representable.
      expect(actions[0].edit, hasLength(1));
      expect(actions[0].edit.single.range, Range(1, 6, 1, 10));
      expect(actions[0].edit.single.newText, 'fixed');
      expect(actions[1].title, 'Run tool');
      expect(actions[1].command, 'tool.run');
      expect(actions[1].edit, isEmpty);
      expect(
        (it.server.lastRequestParams('textDocument/codeAction')!['context']!
            as Map<String, Object?>)['triggerKind'],
        1,
      );

      final SignatureHelp? signature = await it.services.signatureHelp!
          .provideSignatureHelp(
            controller: it.controller,
            position: const Position(1, 8),
          );
      expect(signature!.signatures.single.label, 'print(Object? object)');
      expect(signature.signatures.single.documentation, 'Prints.');
      expect(
        signature.signatures.single.parameters.single.label,
        'Object? object',
      );

      final List<DocumentHighlight> highlights = await it
          .services
          .documentHighlight!
          .provideHighlights(
            controller: it.controller,
            position: const Position(1, 7),
          );
      expect(highlights, hasLength(3));
      expect(highlights[0].kind, DocumentHighlightKind.read);
      expect(highlights[1].kind, DocumentHighlightKind.write);
      expect(highlights[2].kind, DocumentHighlightKind.text);
      expect(highlights[0].range, Range(1, 6, 1, 10));

      final List<List<Range>> selection = await it.services.selectionRange!
          .provideSelectionRanges(
            controller: it.controller,
            positions: <Position>[const Position(1, 7)],
          );
      expect(selection, hasLength(1));
      expect(selection.single, <Range>[
        Range(1, 6, 1, 10),
        Range(1, 1, 1, 10),
        // `provideSelectionRanges` adds the line range without leading/trailing
        // whitespace before the document range (`smartSelect.ts`).
        Range(1, 1, 1, 14),
        Range(1, 1, 3, 2),
      ]);

      final List<MonacoDocumentLink> links = await it.services.documentLinks!
          .provideLinks(controller: it.controller);
      expect(links.single.range, Range(1, 6, 1, 10));
      expect(links.single.target, bridgeOtherUri);
      expect(links.single.tooltip, 'other');

      expect(
        it.services.onTypeFormatting!.triggerCharactersFor('dart'),
        <String>['}', ';'],
      );
      final List<MonacoTextEdit>? onType = await it.services.onTypeFormatting!
          .provideFormatting(
            controller: it.controller,
            position: const Position(2, 2),
            ch: '}',
          );
      expect(onType, hasLength(2));
      expect(onType![0].range, Range(2, 1, 2, 1));
      expect(onType[0].newText, '  ');
      expect(onType[1].range, Range(2, 3, 2, 4));
      expect(onType[1].newText, ';');
      expect(
        it.server.lastRequestParams('textDocument/onTypeFormatting'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': bridgeUri},
          'position': <String, Object?>{'line': 1, 'character': 1},
          'ch': '}',
          'options': <String, Object?>{'tabSize': 4, 'insertSpaces': true},
        },
      );
    });
  });
}
