// End-to-end tests for MonacoLanguageRuntime's LSP bridge:
// real MonacoEditorController + runtime services + LspClient +
// LspLanguageFeatures + LspLanguageFeatureBinding + fake in-memory server.
//
// Covered:
//   * automatic track/untrack of attached documents (didOpen/didChange/didClose)
//     with URI, language id and version assertions; multiple controllers;
//   * initialize params (workspace rootUri, initializationOptions) and provider
//     registration only once the client is running (8 providers, priority 100);
//   * hover, completion, document symbols, folding, selection ranges and
//     document colors through the runtime's existing services, asserting the
//     request params and the returned projections;
//   * editor.action.formatDocument / editor.action.formatSelection routed
//     through LSP providers wired into the controller;
//   * LSP diagnostics entering MarkerService under lsp:<id> with URI/version
//     guards, didChange incremental payloads and empty-list clearing;
//   * language switching (with a languageIds filter), detach, runtime dispose
//     (didClose + shutdown/exit + provider/marker cleanup), reconnect after an
//     unexpected disconnect, LSP priority over builtin JSON with fallback, and
//     adopting an external LspClient via attachLspClient.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/lsp/lsp.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import '../lsp/support/fake_lsp_server.dart';
import '../lsp/support/lsp_test_utils.dart'
    show applyLspContentChanges, pumpLsp, waitFor;
import 'runtime_test_support.dart';

// `demoJsonSchemas()` requires `name` and `age`; this document satisfies the
// demo schema so the builtin JSON diagnostics asserted below are the trailing
// comma policy marker, not the two schema warnings.
const String _validJsonTrailingComma = '{"name": "demo", "age": 30, "a": 1,}';

/// Runtime + fake LSP server fixture.
class _LspFixture {
  _LspFixture({
    Set<String>? languageIds = const <String>{'dart'},
    LspRestartPolicy restartPolicy = const LspRestartPolicy.disabled(),
    String? workspaceRoot = runtimeWorkspaceRoot,
    bool isBuiltin = false,
  }) : harness = FakeLspServerHarness(
         capabilities: runtimeLspCapabilities(),
         customize: (FakeLspServer server) {
           registerRuntimeLspHandlers(server);
         },
       ) {
    runtime = MonacoLanguageRuntime(
      options: MonacoLanguageRuntimeOptions(
        workspaceRoot: workspaceRoot,
        schemas: demoJsonSchemas(),
      ),
      lspServers: <MonacoLspServerConfig>[
        MonacoLspServerConfig(
          id: 'fake',
          createTransport: harness.createTransport,
          languageIds: languageIds,
          restartPolicy: restartPolicy,
          isBuiltin: isBuiltin,
          initializationOptions: <String, Object?>{'runtime': true},
          featureOptions: const LspLanguageFeatureOptions(
            formattingOptions: MonacoFormattingOptions(
              tabSize: 2,
              insertSpaces: false,
            ),
            requestTimeout: Duration(seconds: 2),
          ),
        ),
      ],
    );
  }

  final FakeLspServerHarness harness;
  late final MonacoLanguageRuntime runtime;
  final List<MonacoEditorController> controllers = <MonacoEditorController>[];

  FakeLspServer get server => harness.latest;

  MonacoLspClientHandle get handle => runtime.lspClient('fake')!;

  MonacoEditorController create({
    required String text,
    String languageId = 'dart',
    String? documentName,
    String? uri,
  }) {
    final MonacoEditorController controller = runtime.createController(
      text: text,
      languageId: languageId,
      documentName: documentName,
      uri: uri,
    );
    controllers.add(controller);
    return controller;
  }

  Future<void> dispose() async {
    await runtime.dispose();
    for (final MonacoEditorController controller in controllers) {
      controller.dispose();
    }
    await harness.closeAll();
  }
}

Map<String, Object?> _diag(
  int startLine,
  int startCharacter,
  int endLine,
  int endCharacter,
  String message, {
  int severity = 1,
  Object? code,
  String? source,
}) {
  return <String, Object?>{
    'range': <String, Object?>{
      'start': <String, Object?>{
        'line': startLine,
        'character': startCharacter,
      },
      'end': <String, Object?>{'line': endLine, 'character': endCharacter},
    },
    'severity': severity,
    'message': message,
    'code': ?code,
    'source': ?source,
  };
}

void main() {
  group('LSP tracking and feature providers', () {
    test('start sends initialize/didOpen and registers providers for tracked '
        'documents', () async {
      final _LspFixture it = _LspFixture();
      addTearDown(it.dispose);
      final MonacoEditorController one = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      final MonacoEditorController two = it.create(
        text: dartSourceTwo,
        documentName: 'two.dart',
      );
      final MonacoLspClientHandle handle = it.handle;

      // Documents are tracked client-side before start, but nothing is
      // registered or sent until initialize succeeds.
      expect(handle.trackedUris, <String>[oneDartUri, twoDartUri]);
      expect(handle.binding.isAttached, isTrue);
      expect(handle.binding.isRegistered, isFalse);
      expect(it.harness.createdCount, 0);
      expect(runtimeJsonProviders(it.runtime), isTrue);

      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => handle.binding.isRegistered,
        description: 'binding registers providers once the client is running',
      );

      // initialize: workspace rootUri + initializationOptions.
      final Map<String, Object?> init = it.server
          .requestsFor('initialize')
          .single
          .paramsMap!;
      expect(init['rootUri'], 'file:///workspace/project/');
      expect(init['initializationOptions'], <String, Object?>{'runtime': true});
      expect(init['processId'], isNull);
      expect(init['clientInfo'], isA<Map<String, Object?>>());

      // didOpen for both controllers, in attach order, with version 1.
      final List<JsonRpcNotification> opens = it.server.notificationsFor(
        'textDocument/didOpen',
      );
      expect(opens, hasLength(2));
      expect(opens[0].paramsMap!['textDocument'], <String, Object?>{
        'uri': oneDartUri,
        'languageId': 'dart',
        'version': one.model.getVersionId(),
        'text': dartSource,
      });
      expect(opens[1].paramsMap!['textDocument'], <String, Object?>{
        'uri': twoDartUri,
        'languageId': 'dart',
        'version': two.model.getVersionId(),
        'text': dartSourceTwo,
      });

      // Eight advertised features registered for the tracked language only.
      expect(handle.binding.registrationCount, 8);
      expect(handle.binding.registeredLanguages, <String>['dart']);
      expect(handle.markerOwner, 'lsp:fake');
      expect(handle.binding.isRegistered, isTrue);
      // Builtin JSON providers remain registered alongside the LSP providers.
      expect(
        it.runtime.services.hover.registry.hasProvidersFor('json'),
        isTrue,
      );
      expect(
        it.runtime.services.hover.registry.hasProvidersFor('dart'),
        isTrue,
      );

      // hover through the real HoverService.
      final MonacoHover? hover = await it.runtime.services.hover.provideHover(
        controller: one,
        position: const Position(1, 7),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, '**void** main()');
      expect(hover.range, Range(1, 1, 1, 5));
      expect(
        it.server.lastRequestParams('textDocument/hover'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': oneDartUri},
          'position': <String, Object?>{'line': 0, 'character': 6},
        },
      );

      // completion through CompletionService on the second controller.
      final CompletionList? completions = await it.runtime.services.completion
          .provideCompletions(controller: two, position: const Position(1, 7));
      expect(completions, isNotNull);
      expect(completions!.isIncomplete, isTrue);
      expect(
        completions.items.map((CompletionItem item) => item.label),
        <String>['log', 'print'],
      );
      expect(completions.items.first.detail, 'dart:core');
      expect(
        it.server.lastRequestParams('textDocument/completion'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': twoDartUri},
          'position': <String, Object?>{'line': 0, 'character': 6},
        },
      );

      // document symbols.
      final List<DocumentSymbol> symbols = await it
          .runtime
          .services
          .documentSymbols
          .provideSymbols(controller: one);
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'main');
      expect(symbols.single.kind, 'function');
      expect(symbols.single.range, Range(1, 1, 3, 1));
      expect(symbols.single.selectionRange, Range(1, 6, 1, 10));
      expect(symbols.single.children.single.name, 'local');
      expect(
        it.server.lastRequestParams('textDocument/documentSymbol'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': oneDartUri},
        },
      );

      // folding ranges.
      final List<MonacoFoldingRange> folding = await it
          .runtime
          .services
          .foldingRanges
          .provideFoldingRanges(controller: one);
      expect(folding, hasLength(2));
      expect(folding[0].startLine, 1);
      expect(folding[0].endLine, 3);
      expect(folding[0].kind, FoldingRangeKind.comment);
      expect(folding[1].startLine, 2);
      expect(folding[1].endLine, 3);
      expect(folding[1].kind, isNull);
      expect(
        it.server.lastRequestParams('textDocument/foldingRange'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': oneDartUri},
        },
      );

      // selection ranges.
      final List<List<Range>> selection = await it
          .runtime
          .services
          .selectionRange
          .provideSelectionRanges(
            controller: one,
            positions: const <Position>[Position(1, 7)],
          );
      expect(selection.single, <Range>[
        Range(1, 6, 1, 10),
        Range(1, 1, 1, 10),
        // `provideSelectionRanges` adds the line range without leading/trailing
        // whitespace before the document range (`smartSelect.ts`).
        Range(1, 1, 1, 14),
        Range(1, 1, 3, 2),
      ]);
      expect(
        it.server.lastRequestParams('textDocument/selectionRange'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': oneDartUri},
          'positions': <Object?>[
            <String, Object?>{'line': 0, 'character': 6},
          ],
        },
      );

      // document colors.
      final List<MonacoColorInformation> colors = await it
          .runtime
          .services
          .documentColors
          .provideColors(controller: one);
      expect(colors, hasLength(1));
      expect(colors.single.color.argb, 0xFFFF8000);
      expect(colors.single.range, Range(1, 1, 1, 8));
      expect(
        it.server.lastRequestParams('textDocument/documentColor'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': oneDartUri},
        },
      );
    });

    test(
      'formatDocument and formatSelection commands use LSP providers',
      () async {
        final _LspFixture it = _LspFixture();
        addTearDown(it.dispose);
        final MonacoEditorController documentController = it.create(
          text: dartSource,
          documentName: 'one.dart',
        );
        final MonacoEditorController rangeController = it.create(
          text: dartSource,
          documentName: 'two.dart',
        );
        await it.runtime.startLsp();
        await pumpLsp();
        await waitFor(
          () => it.handle.binding.isRegistered,
          description: 'LSP providers are registered',
        );
        expect(documentController.hasDocumentFormattingProvider, isTrue);

        expect(
          documentController.executeCommand('editor.action.formatDocument'),
          isTrue,
        );
        await waitFor(
          () => documentController.value == 'void main() {}\n',
          description: 'formatDocument applies the LSP full-document edit',
        );
        expect(
          it.server.lastRequestParams('textDocument/formatting'),
          <String, Object?>{
            'textDocument': <String, Object?>{'uri': oneDartUri},
            'options': <String, Object?>{'tabSize': 2, 'insertSpaces': false},
          },
        );

        // Empty selection on line 2: the controller formats the whole line and
        // the range formatter replaces it.
        rangeController.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 1)),
        ]);
        expect(
          rangeController.executeCommand('editor.action.formatSelection'),
          isTrue,
        );
        await waitFor(
          () => rangeController.value == 'void main() {\n  print("bye");\n}',
          description: 'formatSelection applies the LSP range edit',
        );
        expect(
          it.server.lastRequestParams('textDocument/rangeFormatting'),
          <String, Object?>{
            'textDocument': <String, Object?>{'uri': twoDartUri},
            'range': <String, Object?>{
              'start': <String, Object?>{'line': 1, 'character': 0},
              'end': <String, Object?>{'line': 1, 'character': 14},
            },
            'options': <String, Object?>{'tabSize': 2, 'insertSpaces': false},
          },
        );
      },
    );
  });

  group('LSP diagnostics and document synchronization', () {
    test('publishDiagnostics enters MarkerService; didChange and stale/empty '
        'guards use URI and version', () async {
      final _LspFixture it = _LspFixture();
      addTearDown(it.dispose);
      final MonacoEditorController controller = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers are registered',
      );
      final MarkerService markers = it.runtime.markerService;
      expect(controller.markerService, same(markers));

      it.server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'bad', code: 'E1', source: 'fake'),
      ], version: controller.model.getVersionId());
      await waitFor(
        () =>
            markers.markersFor(controller.model, owner: 'lsp:fake').isNotEmpty,
        description: 'pushed diagnostics enter MarkerService',
      );
      List<MarkerData> published = markers.markersFor(
        controller.model,
        owner: 'lsp:fake',
      );
      expect(published, hasLength(1));
      expect(published.single.range, Range(1, 1, 1, 5));
      expect(published.single.severity, MarkerSeverity.error);
      expect(published.single.message, 'bad');
      expect(published.single.code, 'E1');
      expect(published.single.source, 'fake');
      expect(markers.ownersFor(controller.model).toList(), <String>[
        'lsp:fake',
      ]);
      expect(
        controller.navigateMarker(next: true),
        isNotNull,
        reason: 'controller marker navigation reads the shared MarkerService',
      );

      // Edit the document: didChange carries the URI, the new version and
      // incremental content changes that reproduce the new text.
      controller.value = 'void main() {\n  print("bye");\n}';
      final int editedVersion = controller.model.getVersionId();
      expect(editedVersion, greaterThan(0));
      await waitFor(
        () => it.server.notificationsFor('textDocument/didChange').isNotEmpty,
        description: 'didChange is sent after a document edit',
      );
      final Map<String, Object?> change = it.server
          .notificationsFor('textDocument/didChange')
          .single
          .paramsMap!;
      expect(change['textDocument'], <String, Object?>{
        'uri': oneDartUri,
        'version': editedVersion,
      });
      final List<Map<String, Object?>> contentChanges = <Map<String, Object?>>[
        for (final Object? raw in (change['contentChanges']! as List<Object?>))
          Map<String, Object?>.from(raw! as Map<Object?, Object?>),
      ];
      expect(contentChanges, isNotEmpty);
      expect(
        applyLspContentChanges(dartSource, contentChanges),
        controller.value,
      );

      // Diagnostics computed for the old version are dropped.
      it.server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'stale', code: 'E0', source: 'fake'),
      ], version: 0);
      await pumpLsp();
      expect(
        markers.markersFor(controller.model, owner: 'lsp:fake').single.message,
        'bad',
      );

      // Diagnostics for the current version replace the owner's list.
      it.server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(1, 2, 1, 7, 'warned', severity: 2, code: 42, source: 'fake'),
      ], version: editedVersion);
      await waitFor(() {
        final List<MarkerData> current = markers.markersFor(
          controller.model,
          owner: 'lsp:fake',
        );
        return current.isNotEmpty && current.single.message == 'warned';
      }, description: 'current-version diagnostics replace the old markers');
      published = markers.markersFor(controller.model, owner: 'lsp:fake');
      expect(published, hasLength(1));
      expect(published.single.severity, MarkerSeverity.warning);
      expect(published.single.range, Range(2, 3, 2, 8));
      expect(published.single.code, 42);

      // Unknown URIs are ignored.
      it.server.publishDiagnostics(
        'file:///workspace/project/unknown.dart',
        <Map<String, Object?>>[_diag(0, 0, 0, 1, 'nobody')],
        version: 1,
      );
      await pumpLsp();
      final List<MarkerData> afterUnknown = markers.markersFor(
        controller.model,
        owner: 'lsp:fake',
      );
      expect(afterUnknown, hasLength(1));
      expect(afterUnknown.single.message, 'warned');
      expect(markers.read(owner: 'lsp:fake'), hasLength(1));

      // An empty diagnostics list clears the owner's markers.
      it.server.publishDiagnostics(
        oneDartUri,
        <Map<String, Object?>>[],
        version: editedVersion,
      );
      await waitFor(
        () => markers.markersFor(controller.model, owner: 'lsp:fake').isEmpty,
        description: 'empty publishDiagnostics clears markers',
      );
      expect(markers.ownersFor(controller.model), isEmpty);
    });
  });

  group('language switching, detach and dispose', () {
    test('languageIds filter tracks/untracks documents and reconciles provider '
        'languages and JSON diagnostics', () async {
      final _LspFixture it = _LspFixture(languageIds: <String>{'dart'});
      addTearDown(it.dispose);
      final MonacoEditorController dartController = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      final MonacoEditorController jsonController = it.create(
        text: _validJsonTrailingComma,
        languageId: 'json',
        documentName: 'settings.json',
      );
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers register for dart',
      );
      await it.runtime.bindingFor(jsonController)!.initialJsonValidation;

      // Only the dart document is tracked by the server.
      expect(it.handle.trackedUris, <String>[oneDartUri]);
      expect(
        it.server
            .notificationsFor('textDocument/didOpen')
            .map(
              (JsonRpcNotification n) =>
                  (n.paramsMap!['textDocument']!
                      as Map<String, Object?>)['uri'],
            ),
        <Object?>[oneDartUri],
      );
      expect(it.handle.binding.registeredLanguages, <String>['dart']);
      // JSON builtin diagnostics work independently of the LSP server.
      expect(
        it.runtime.markerService.markersFor(
          jsonController.model,
          owner: 'builtin:json',
        ),
        hasLength(1),
      );

      // dart -> json on the selected controller: untracked (didClose) and the
      // binding has no tracked language left, so all LSP providers unregister.
      dartController.languageId = 'json';
      dartController.value = '{"a": 1}';
      await waitFor(
        () => !it.handle.binding.isRegistered,
        description: 'LSP providers unregister when no tracked doc remains',
      );
      expect(it.handle.binding.registrationCount, 0);
      expect(it.handle.binding.registeredLanguages, isEmpty);
      expect(it.handle.trackedUris, isEmpty);
      expect(
        it.server
            .notificationsFor('textDocument/didClose')
            .map(
              (JsonRpcNotification n) =>
                  (n.paramsMap!['textDocument']!
                      as Map<String, Object?>)['uri'],
            ),
        <Object?>[oneDartUri],
      );
      // The switched controller now uses the builtin JSON providers.
      await it.runtime.bindingFor(dartController)!.initialJsonValidation;
      final List<DocumentSymbol> jsonSymbols = await it
          .runtime
          .services
          .documentSymbols
          .provideSymbols(controller: dartController);
      expect(jsonSymbols.single.name, 'a');
      expect(jsonSymbols.single.kind, 'number');
      expect(
        (await it.runtime.services.hover.provideHover(
          controller: dartController,
          position: const Position(1, 3),
        ))!.contents,
        contains('Property `a`'),
      );

      // The second controller (json -> dart) starts being tracked.
      jsonController.languageId = 'dart';
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers register when a dart document appears',
      );
      expect(it.handle.binding.registeredLanguages, <String>['dart']);
      expect(it.handle.binding.registrationCount, 8);
      expect(it.handle.trackedUris, <String>[
        'file:///workspace/project/settings.json',
      ]);
      final Map<String, Object?> opened = it.server
          .notificationsFor('textDocument/didOpen')
          .last
          .paramsMap!;
      expect(opened['textDocument'], <String, Object?>{
        'uri': 'file:///workspace/project/settings.json',
        'languageId': 'dart',
        'version': jsonController.model.getVersionId(),
        'text': _validJsonTrailingComma,
      });
      // Its builtin JSON diagnostics were cleared when it left json.
      expect(
        it.runtime.markerService.markersFor(jsonController.model),
        isEmpty,
      );

      // And back: dartController is tracked again with its current version.
      dartController.languageId = 'dart';
      await waitFor(
        () => it.handle.hasDocument(oneDartUri),
        description: 'the dart document is tracked again',
      );
      final Map<String, Object?> reopened = it.server
          .notificationsFor('textDocument/didOpen')
          .last
          .paramsMap!;
      expect(reopened['textDocument'], <String, Object?>{
        'uri': oneDartUri,
        'languageId': 'dart',
        'version': dartController.model.getVersionId(),
        'text': '{"a": 1}',
      });
      expect(it.handle.binding.registrationCount, 8);
    });

    test('without a language filter, language switch reopens the same URI '
        'under the new language', () async {
      final _LspFixture it = _LspFixture(languageIds: null);
      addTearDown(it.dispose);
      final MonacoEditorController controller = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers register for dart',
      );
      expect(it.handle.binding.registeredLanguages, <String>['dart']);
      expect(it.handle.binding.registrationCount, 8);
      expect(it.handle.trackedUris, <String>[oneDartUri]);

      // The document stays tracked and the synchronizer follows upstream:
      // didClose under the old language, then didOpen under the new language.
      controller.languageId = 'json';
      await waitFor(
        () =>
            it.handle.binding.registeredLanguages.length == 1 &&
            it.handle.binding.registeredLanguages.single == 'json',
        description: 'LSP providers move from dart to json',
      );
      expect(it.handle.trackedUris, <String>[oneDartUri]);
      expect(
        it.handle.client.documents.entryForUri(oneDartUri)!.languageId,
        'json',
      );
      await waitFor(
        () =>
            it.server.notificationsFor('textDocument/didClose').length == 1 &&
            it.server.notificationsFor('textDocument/didOpen').length == 2,
        description: 'language switch sends didClose + didOpen',
      );
      expect(
        it.server
            .notificationsFor('textDocument/didClose')
            .single
            .paramsMap!['textDocument'],
        <String, Object?>{'uri': oneDartUri},
      );
      expect(
        it.server
            .notificationsFor('textDocument/didOpen')
            .last
            .paramsMap!['textDocument'],
        <String, Object?>{
          'uri': oneDartUri,
          'languageId': 'json',
          'version': controller.model.getVersionId(),
          'text': dartSource,
        },
      );
      expect(it.handle.binding.registrationCount, 8);
      // LSP and builtin JSON providers now coexist for json; hover merges the
      // LSP provider first.
      expect(
        it.runtime.services.hover.registry.providersFor('json'),
        hasLength(2),
      );
      final MonacoHover? hover = await it.runtime.services.hover.provideHover(
        controller: controller,
        position: const Position(1, 7),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, startsWith('**void** main()'));

      controller.languageId = 'dart';
      await waitFor(
        () =>
            it.handle.binding.registeredLanguages.length == 1 &&
            it.handle.binding.registeredLanguages.single == 'dart',
        description: 'LSP providers move back to dart',
      );
      await waitFor(
        () =>
            it.server.notificationsFor('textDocument/didClose').length == 2 &&
            it.server.notificationsFor('textDocument/didOpen').length == 3,
        description: 'switching back sends didClose + didOpen again',
      );
      expect(
        it.server
            .notificationsFor('textDocument/didOpen')
            .last
            .paramsMap!['textDocument'],
        <String, Object?>{
          'uri': oneDartUri,
          'languageId': 'dart',
          'version': controller.model.getVersionId(),
          'text': dartSource,
        },
      );
      expect(it.handle.binding.registrationCount, 8);
    });

    test('detach sends didClose and clears markers; dispose shuts down the '
        'owned client and unregisters everything', () async {
      final _LspFixture it = _LspFixture(languageIds: <String>{'dart'});
      addTearDown(it.dispose);
      final MonacoEditorController one = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      final MonacoEditorController two = it.create(
        text: dartSourceTwo,
        documentName: 'two.dart',
      );
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers are registered',
      );
      final MarkerService markers = it.runtime.markerService;
      it.server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'bad'),
      ], version: one.model.getVersionId());
      await waitFor(
        () => markers.markersFor(one.model, owner: 'lsp:fake').isNotEmpty,
        description: 'one.dart has LSP diagnostics',
      );

      // Detach one controller: didClose + its markers are removed; the other
      // controller keeps tracking and the binding stays registered for dart.
      it.runtime.detach(one);
      expect(it.runtime.bindingFor(one), isNull);
      expect(markers.markersFor(one.model, owner: 'lsp:fake'), isEmpty);
      expect(it.handle.trackedUris, <String>[twoDartUri]);
      expect(it.handle.binding.isRegistered, isTrue);
      await waitFor(
        () => it.server.notificationsFor('textDocument/didClose').isNotEmpty,
        description: 'detach sends didClose for the detached document',
      );
      expect(
        it.server
            .notificationsFor('textDocument/didClose')
            .map(
              (JsonRpcNotification n) =>
                  (n.paramsMap!['textDocument']!
                      as Map<String, Object?>)['uri'],
            ),
        <Object?>[oneDartUri],
      );
      // Diagnostics for the detached document are ignored now.
      it.server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'late'),
      ], version: one.model.getVersionId());
      await pumpLsp();
      expect(markers.markersFor(one.model, owner: 'lsp:fake'), isEmpty);

      // Re-attaching re-opens the document with its current version.
      final MonacoLanguageRuntimeBinding reattached = it.runtime.attachTo(
        one,
        documentName: 'one.dart',
      );
      await waitFor(
        () => it.handle.hasDocument(oneDartUri),
        description: 'one.dart is tracked again',
      );
      expect(reattached.uri, oneDartUri);
      expect(reattached.isLspTracked, isTrue);
      expect(reattached.lspClientIdsTracking, <String>['fake']);
      await waitFor(
        () => it.server.notificationsFor('textDocument/didOpen').length == 3,
        description: 're-attaching sends didOpen again',
      );
      final Map<String, Object?> reopened = it.server
          .notificationsFor('textDocument/didOpen')
          .last
          .paramsMap!;
      expect(reopened['textDocument'], <String, Object?>{
        'uri': oneDartUri,
        'languageId': 'dart',
        'version': one.model.getVersionId(),
        'text': dartSource,
      });
      expect(
        await it.runtime.services.hover.provideHover(
          controller: one,
          position: const Position(1, 7),
        ),
        isNotNull,
      );

      final MonacoLspClientHandle handle = it.handle;
      // Both documents are tracked; dispose untracks them (didClose) and then
      // shuts down the owned client (shutdown/exit).
      await it.runtime.dispose();
      expect(it.runtime.isDisposed, isTrue);
      expect(it.runtime.attachedControllers, isEmpty);
      expect(it.runtime.bindings, isEmpty);
      expect(handle.binding.isAttached, isFalse);
      expect(handle.binding.isRegistered, isFalse);
      expect(handle.binding.registrationCount, 0);
      expect(it.runtime.lspClients, isEmpty);
      expect(handle.client.state, LspClientState.stopped);
      await waitFor(
        () => it.server.notificationsFor('textDocument/didClose').length == 3,
        description: 'dispose untracks both remaining documents',
      );
      expect(
        it.server.notificationsFor('textDocument/didClose').length,
        3,
        reason: 'detach(one), then dispose untracks one and two',
      );
      expect(it.server.requestsFor('shutdown'), hasLength(1));
      expect(it.server.exitReceived, isTrue);
      expect(markers.read(), isEmpty);
      expect(runtimeJsonProviders(it.runtime), isFalse);
      expect(it.runtime.markerService.read(), isEmpty);
      // Attached controllers are not disposed by the runtime.
      expect(two.value, dartSourceTwo);
      await it.runtime.dispose();
    });
  });

  group('reconnect', () {
    test('unexpected disconnect re-initializes, reopens documents and '
        're-registers providers', () async {
      final _LspFixture it = _LspFixture(
        restartPolicy: const LspRestartPolicy(
          delays: <Duration>[
            Duration(milliseconds: 10),
            Duration(milliseconds: 10),
          ],
        ),
      );
      addTearDown(it.dispose);
      final MonacoEditorController controller = it.create(
        text: dartSource,
        documentName: 'one.dart',
      );
      final MarkerService markers = it.runtime.markerService;
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'first connection registers providers',
      );
      final FakeLspServer firstServer = it.server;
      firstServer.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'first'),
      ], version: controller.model.getVersionId());
      await waitFor(
        () =>
            markers.markersFor(controller.model, owner: 'lsp:fake').isNotEmpty,
        description: 'first connection publishes diagnostics',
      );

      // Edit before the crash: the version is preserved for the re-open.
      controller.value = 'void main() {}\n';
      final int version = controller.model.getVersionId();
      await waitFor(
        () => firstServer.notificationsFor('textDocument/didChange').isNotEmpty,
        description: 'didChange reaches the first server',
      );

      final MonacoLspClientHandle handle = it.handle;
      await firstServer.crash();
      await waitFor(
        () =>
            it.harness.createdCount == 2 &&
            handle.client.isRunning &&
            handle.binding.isRegistered,
        description: 'client reconnects and providers re-register',
      );
      await pumpLsp();

      expect(handle.client.generation, 2);
      expect(handle.client.state, LspClientState.running);
      expect(handle.binding.isRegistered, isTrue);
      expect(handle.binding.registrationCount, 8);
      expect(handle.binding.registeredLanguages, <String>['dart']);
      final FakeLspServer secondServer = it.server;
      expect(secondServer, isNot(same(firstServer)));
      expect(secondServer.requestsFor('initialize'), hasLength(1));
      await waitFor(
        () => secondServer.notificationsFor('textDocument/didOpen').isNotEmpty,
        description: 'the reconnected server re-opens the tracked document',
      );
      expect(
        secondServer
            .notificationsFor('textDocument/didOpen')
            .single
            .paramsMap!['textDocument'],
        <String, Object?>{
          'uri': oneDartUri,
          'languageId': 'dart',
          'version': version,
          'text': 'void main() {}\n',
        },
      );
      // The disconnect cleared the old server's markers; the new connection
      // republishes diagnostics into the same owner.
      expect(markers.markersFor(controller.model, owner: 'lsp:fake'), isEmpty);
      secondServer.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
        _diag(0, 0, 0, 4, 'second'),
      ], version: version);
      await waitFor(() {
        final List<MarkerData> current = markers.markersFor(
          controller.model,
          owner: 'lsp:fake',
        );
        return current.isNotEmpty && current.single.message == 'second';
      }, description: 'new connection publishes diagnostics');
      // Providers serve requests on the new connection.
      final MonacoHover? hover = await it.runtime.services.hover.provideHover(
        controller: controller,
        position: const Position(1, 7),
      );
      expect(hover?.contents, '**void** main()');
      expect(secondServer.requestsFor('textDocument/hover'), hasLength(1));
      expect(firstServer.requestsFor('textDocument/hover'), isEmpty);
    });
  });

  group('LSP + builtin coexistence and external clients', () {
    test('LSP providers win over builtin JSON while running and JSON serves '
        'again after the client stops', () async {
      final _LspFixture it = _LspFixture(languageIds: <String>{'json'});
      addTearDown(it.dispose);
      final MonacoEditorController controller = it.create(
        text: '{"name": "x"}',
        languageId: 'json',
        documentName: 'settings.json',
      );
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(
        () => it.handle.binding.isRegistered,
        description: 'LSP providers register for json',
      );
      expect(it.handle.binding.registeredLanguages, <String>['json']);
      expect(it.handle.binding.registrationCount, 8);
      expect(
        it.runtime.services.hover.registry.providersFor('json'),
        hasLength(2),
        reason: 'builtin JSON provider + LSP provider coexist',
      );
      expect(
        it.runtime.services.hover.registry.providersFor('json').first,
        isA<LspHoverProvider>(),
      );
      expect(
        it.runtime.services.hover.registry.providersFor('json').last,
        isA<JsonHoverProvider>(),
      );

      // HoverService merges providers in priority order, so the LSP hover
      // (priority 100) comes first and the builtin JSON schema hover follows.
      final MonacoHover? lspHover = await it.runtime.services.hover
          .provideHover(controller: controller, position: const Position(1, 5));
      expect(lspHover, isNotNull);
      expect(lspHover!.contents, startsWith('**void** main()'));
      expect(lspHover.contents, contains('The name'));
      expect(lspHover.range, Range(1, 1, 1, 5));
      expect(
        it.server.lastRequestParams('textDocument/hover')!['textDocument'],
        <String, Object?>{'uri': settingsJsonUri},
      );

      // Formatting selects the highest-priority provider (LSP 100 over JSON
      // 0): the command applies the server's edit, not JSON formatting.
      it.server.registerRequestHandler('textDocument/formatting', (
        JsonRpcRequest request,
      ) {
        return <Object?>[
          <String, Object?>{
            'range': <String, Object?>{
              'start': <String, Object?>{'line': 0, 'character': 0},
              'end': <String, Object?>{'line': 0, 'character': 13},
            },
            'newText': '{\n  "name": "x"\n}',
          },
        ];
      });
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await waitFor(
        () => controller.value == '{\n  "name": "x"\n}',
        description: 'formatDocument uses the LSP provider while running',
      );
      expect(
        it.server.lastRequestParams('textDocument/formatting'),
        <String, Object?>{
          'textDocument': <String, Object?>{'uri': settingsJsonUri},
          'options': <String, Object?>{'tabSize': 2, 'insertSpaces': false},
        },
      );

      // Stopping the client unregisters the LSP providers; the builtin JSON
      // provider takes over again.
      await it.handle.client.shutdown();
      await waitFor(
        () => !it.handle.binding.isRegistered,
        description: 'stopping the client unregisters LSP providers',
      );
      expect(it.handle.binding.registrationCount, 0);
      expect(
        it.runtime.services.hover.registry.providersFor('json'),
        hasLength(1),
      );
      controller.value = '{"name": "x"}';
      final MonacoHover? jsonHover = await it.runtime.services.hover
          .provideHover(controller: controller, position: const Position(1, 5));
      expect(jsonHover, isNotNull);
      expect(jsonHover!.contents, contains('The name'));
      expect(jsonHover.contents, isNot(contains('**void**')));
      expect(jsonHover.range, Range(1, 2, 1, 8));
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await waitFor(
        () => controller.value == '{\n    "name": "x"\n}',
        description: 'JSON formatting serves again after the client stops',
      );
    });

    test(
      'attachLspClient adopts an existing client without taking ownership',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness(
          capabilities: runtimeLspCapabilities(),
          customize: registerRuntimeLspHandlers,
        );
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: runtimeWorkspaceRoot,
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: dartSource,
          languageId: 'dart',
          documentName: 'one.dart',
        );
        final LspClient client = LspClient(
          id: 'external',
          createTransport: harness.createTransport,
          markerService: runtime.markerService,
          restartPolicy: const LspRestartPolicy.disabled(),
          initializeTimeout: const Duration(seconds: 2),
          shutdownTimeout: const Duration(seconds: 2),
          defaultRequestTimeout: const Duration(seconds: 2),
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
          await client.dispose();
          await harness.closeAll();
        });

        final MonacoLspClientHandle handle = runtime.attachLspClient(
          client,
          languageIds: <String>{'dart'},
        );
        expect(handle.ownsClient, isFalse);
        expect(runtime.lspClient('external'), same(handle));
        expect(handle.trackedUris, <String>[oneDartUri]);
        expect(handle.binding.isAttached, isTrue);
        expect(handle.binding.isRegistered, isFalse);
        expect(
          () => runtime.attachLspClient(client),
          throwsArgumentError,
          reason: 'the same client cannot be attached twice',
        );
        expect(
          () => runtime.addLspServer(
            MonacoLspServerConfig(
              id: 'external',
              createTransport: harness.createTransport,
            ),
          ),
          throwsArgumentError,
          reason: 'client ids are unique',
        );

        await runtime.startLsp();
        await pumpLsp();
        await waitFor(
          () => handle.binding.isRegistered,
          description: 'external client registers providers once running',
        );
        final FakeLspServer server = harness.latest;
        expect(
          server
              .notificationsFor('textDocument/didOpen')
              .single
              .paramsMap!['textDocument'],
          <String, Object?>{
            'uri': oneDartUri,
            'languageId': 'dart',
            'version': controller.model.getVersionId(),
            'text': dartSource,
          },
        );
        server.publishDiagnostics(oneDartUri, <Map<String, Object?>>[
          _diag(0, 0, 0, 4, 'external'),
        ], version: controller.model.getVersionId());
        await waitFor(
          () => runtime.markerService
              .markersFor(controller.model, owner: 'lsp:external')
              .isNotEmpty,
          description: 'external client diagnostics reach the runtime markers',
        );
        expect(
          runtime.markerService
              .markersFor(controller.model, owner: 'lsp:external')
              .single
              .message,
          'external',
        );
        expect(
          (await runtime.services.hover.provideHover(
            controller: controller,
            position: const Position(1, 7),
          ))!.contents,
          '**void** main()',
        );

        // Runtime dispose detaches the binding and untracks the document, but
        // leaves the externally owned client running.
        await runtime.dispose();
        expect(runtime.isDisposed, isTrue);
        expect(handle.binding.isAttached, isFalse);
        expect(handle.binding.isRegistered, isFalse);
        expect(client.state, LspClientState.running);
        expect(
          server
              .notificationsFor('textDocument/didClose')
              .single
              .paramsMap!['textDocument'],
          <String, Object?>{'uri': oneDartUri},
        );
        expect(runtime.markerService.markersFor(controller.model), isEmpty);
      },
    );
  });

  // Upstream `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) is
  // stamped per extension by the extension host (`extHostTypeConverters.ts:
  // 190-206`) and folded into every selector filter
  // (`extHostLanguageFeatures.ts:2243-2245`); equal-priority non-builtin
  // providers sort ahead of builtin ones (`languageFeatureRegistry.ts:217-223`).
  // Explicitly attached LSP servers are not builtin extensions by default and
  // opt in through `MonacoLspServerConfig.isBuiltin` / `attachLspClient(...,
  // isBuiltin: true)`.
  group('builtin flag wiring', () {
    test('MonacoLspServerConfig is non-builtin by default', () async {
      final _LspFixture it = _LspFixture();
      addTearDown(it.dispose);
      it.create(text: dartSource, documentName: 'one.dart');
      await it.runtime.startLsp();
      await pumpLsp();
      await waitFor(() => it.handle.binding.isRegistered);

      expect(it.handle.binding.isBuiltin, isFalse);
      final List<LanguageFeatureEntry<HoverProvider>> entries = it
          .runtime
          .services
          .hover
          .registry
          .orderedEntriesFor('dart');
      expect(entries, hasLength(1));
      expect(entries.single.isBuiltin, isFalse);
      expect(entries.single.priority, 100);
    });

    test(
      'MonacoLspServerConfig.isBuiltin: true de-prioritises the LSP providers '
      'at equal priority',
      () async {
        final _LspFixture it = _LspFixture(isBuiltin: true);
        addTearDown(it.dispose);
        it.create(text: dartSource, documentName: 'one.dart');
        // A non-builtin provider registered before the client starts; the LSP
        // providers register later but must still sort after it.
        it.runtime.services.hover.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: const _FixedHover(),
          priority: 100,
        );
        await it.runtime.startLsp();
        await pumpLsp();
        await waitFor(() => it.handle.binding.isRegistered);

        expect(it.handle.binding.isBuiltin, isTrue);
        final List<LanguageFeatureEntry<HoverProvider>> entries = it
            .runtime
            .services
            .hover
            .registry
            .orderedEntriesFor('dart');
        expect(entries, hasLength(2));
        expect(entries.first.provider, isA<_FixedHover>());
        expect(entries.first.isBuiltin, isFalse);
        expect(entries.first.priority, 100);
        expect(entries.last.provider, isA<LspHoverProvider>());
        expect(entries.last.isBuiltin, isTrue);
        expect(entries.last.priority, 100);
      },
    );

    test(
      'attachLspClient(isBuiltin: true) marks adopted providers builtin',
      () async {
        final FakeLspServerHarness harness = FakeLspServerHarness(
          capabilities: runtimeLspCapabilities(),
          customize: registerRuntimeLspHandlers,
        );
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: const MonacoLanguageRuntimeOptions(
            workspaceRoot: runtimeWorkspaceRoot,
          ),
        );
        final MonacoEditorController controller = runtime.createController(
          text: dartSource,
          languageId: 'dart',
          documentName: 'one.dart',
        );
        final LspClient client = LspClient(
          id: 'external-builtin',
          createTransport: harness.createTransport,
          markerService: runtime.markerService,
          restartPolicy: const LspRestartPolicy.disabled(),
          initializeTimeout: const Duration(seconds: 2),
          shutdownTimeout: const Duration(seconds: 2),
          defaultRequestTimeout: const Duration(seconds: 2),
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
          await client.dispose();
          await harness.closeAll();
        });

        final MonacoLspClientHandle handle = runtime.attachLspClient(
          client,
          languageIds: <String>{'dart'},
          isBuiltin: true,
        );
        expect(handle.binding.isBuiltin, isTrue);
        expect(handle.binding.isRegistered, isFalse);

        await runtime.startLsp();
        await pumpLsp();
        await waitFor(
          () => handle.binding.isRegistered,
          description: 'external builtin client registers providers',
        );
        final LanguageFeatureEntry<HoverProvider> entry = runtime
            .services
            .hover
            .registry
            .orderedEntriesFor('dart')
            .single;
        expect(entry.provider, isA<LspHoverProvider>());
        expect(entry.isBuiltin, isTrue);
        expect(entry.priority, 100);
      },
    );

    test('attachLspClient defaults to non-builtin', () async {
      final FakeLspServerHarness harness = FakeLspServerHarness(
        capabilities: runtimeLspCapabilities(),
        customize: registerRuntimeLspHandlers,
      );
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: runtimeWorkspaceRoot,
        ),
      );
      final MonacoEditorController controller = runtime.createController(
        text: dartSource,
        languageId: 'dart',
        documentName: 'one.dart',
      );
      final LspClient client = LspClient(
        id: 'external',
        createTransport: harness.createTransport,
        markerService: runtime.markerService,
        restartPolicy: const LspRestartPolicy.disabled(),
        initializeTimeout: const Duration(seconds: 2),
        shutdownTimeout: const Duration(seconds: 2),
        defaultRequestTimeout: const Duration(seconds: 2),
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
        await client.dispose();
        await harness.closeAll();
      });

      final MonacoLspClientHandle handle = runtime.attachLspClient(
        client,
        languageIds: <String>{'dart'},
      );
      expect(handle.binding.isBuiltin, isFalse);
      await runtime.startLsp();
      await pumpLsp();
      await waitFor(() => handle.binding.isRegistered);
      expect(
        runtime.services.hover.registry
            .orderedEntriesFor('dart')
            .single
            .isBuiltin,
        isFalse,
      );
    });
  });
}

/// Minimal non-builtin hover provider used to observe equal-priority ordering.
class _FixedHover implements HoverProvider {
  const _FixedHover();

  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const MonacoHover(contents: 'fixed');
}

/// True when both JSON modes still have their providers registered.
bool runtimeJsonProviders(MonacoLanguageRuntime runtime) {
  return runtime.services.completion.registry.hasProvidersFor('json') &&
      runtime.services.hover.registry.hasProvidersFor('json') &&
      runtime.services.documentSymbols.registry.hasProvidersFor('json') &&
      runtime.services.foldingRanges.registry.hasProvidersFor('json') &&
      runtime.services.formatting.registry.hasProvidersFor('json') &&
      runtime.services.rangeFormatting.registry.hasProvidersFor('json') &&
      runtime.services.selectionRange.registry.hasProvidersFor('json') &&
      runtime.services.documentColors.registry.hasProvidersFor('json') &&
      runtime.services.completion.registry.hasProvidersFor('jsonc');
}
