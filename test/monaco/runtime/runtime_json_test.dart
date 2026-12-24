// End-to-end tests for MonacoLanguageRuntime's built-in JSON/JSONC wiring:
// real MonacoEditorController + existing language services + JsonLanguageMode
// + MarkerService, with no LSP server involved.
//
// Covered:
//   * JSON/JSONC providers auto-registered into the runtime's service set and
//     reachable through the real feature services on a controller;
//   * workspace root -> document URI -> schema fileMatch resolution for
//     hover/completion/colors;
//   * editor.action.formatDocument / editor.action.formatSelection through
//     runtime.createController and injected services;
//   * JSON diagnostics (schema + syntax/policy; initial, debounced, explicit)
//     entering MarkerService under builtin:json / builtin:jsonc, marker
//     navigation, language switch
//     clearing/rebinding, multi-controller isolation and detach/dispose;
//   * enableJson/enableJsonc/bindJsonDiagnostics options, schema/workspace/URI
//     configuration, the top-level `attachTo` one-liner and attach guards.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/marker_navigation.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/runtime/runtime.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import '../lsp/support/lsp_test_utils.dart' show waitFor;
import 'runtime_test_support.dart';

MonacoLanguageRuntimeOptions _options({
  String? workspaceRoot = runtimeWorkspaceRoot,
  List<JsonSchemaAssociation>? schemas,
  bool enableJson = true,
  bool enableJsonc = true,
  bool bindJsonDiagnostics = true,
  Duration debounce = const Duration(milliseconds: 10),
  JsonFormattingOptions? jsonFormatting,
  String? Function(Document model, String? documentName)? uriResolver,
}) {
  return MonacoLanguageRuntimeOptions(
    workspaceRoot: workspaceRoot,
    schemas: schemas ?? demoJsonSchemas(),
    enableJson: enableJson,
    enableJsonc: enableJsonc,
    bindJsonDiagnostics: bindJsonDiagnostics,
    jsonDiagnosticsDebounce: debounce,
    jsonFormatting: jsonFormatting ?? const JsonFormattingOptions(tabSize: 2),
    uriResolver: uriResolver,
  );
}

MonacoLanguageRuntime _runtime({
  bool enableJson = true,
  bool enableJsonc = true,
  bool bindJsonDiagnostics = true,
  Duration debounce = const Duration(milliseconds: 10),
  String? workspaceRoot = runtimeWorkspaceRoot,
  String? Function(Document model, String? documentName)? uriResolver,
}) {
  return MonacoLanguageRuntime(
    options: _options(
      workspaceRoot: workspaceRoot,
      enableJson: enableJson,
      enableJsonc: enableJsonc,
      bindJsonDiagnostics: bindJsonDiagnostics,
      debounce: debounce,
      uriResolver: uriResolver,
    ),
  );
}

// `demoJsonSchemas()` declares `required: ['name', 'age']`; the defaults now
// report schema violations as warnings. Documents used by the marker-plumbing
// tests below satisfy the demo schema, so the counts/messages they assert are
// the syntax/policy diagnostics they are about. Schema warnings themselves are
// asserted in 'demo schema diagnostics reach MarkerService ...' below.
const String _validA = '{"name": "demo", "age": 30, "a": 1}';
const String _validATrailingComma = '{"name": "demo", "age": 30, "a": 1,}';
const String _validAValueMissing = '{"name": "demo", "age": 30, "a": }';
const String _validB = '{"name": "demo", "age": 30, "b": 2}';
const String _validBTrailingComma = '{"name": "demo", "age": 30, "b": 2,}';
const String _validNested = '{"name": "demo", "age": 30, "a": {"b": 1}}';
const String _validMixed = '{"name": "demo", "age": 30, "a":1,"b":[2,3]}';
const String _validComment = '// note\n{"name": "demo", "age": 30, "a": 1}';

bool _hasJsonProviders(MonacoLanguageServiceSet services, String languageId) {
  return services.completion.registry.hasProvidersFor(languageId) &&
      services.hover.registry.hasProvidersFor(languageId) &&
      services.documentSymbols.registry.hasProvidersFor(languageId) &&
      services.foldingRanges.registry.hasProvidersFor(languageId) &&
      services.formatting.registry.hasProvidersFor(languageId) &&
      services.rangeFormatting.registry.hasProvidersFor(languageId) &&
      services.selectionRange.registry.hasProvidersFor(languageId) &&
      services.documentColors.registry.hasProvidersFor(languageId);
}

void main() {
  group('JSON built-in auto wiring', () {
    test(
      'enables json/jsonc providers by default and attaches a controller',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        final MonacoEditorController controller = runtime.createController(
          text: _validNested,
          languageId: 'json',
          documentName: 'settings.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });

        expect(runtime.isDisposed, isFalse);
        expect(runtime.jsonMode, isNotNull);
        expect(runtime.jsoncMode, isNotNull);
        expect(runtime.jsonModes, hasLength(2));
        expect(runtime.jsonMode!.languageId, 'json');
        expect(runtime.jsoncMode!.languageId, 'jsonc');
        expect(
          runtime.workspaceRootUri.toString(),
          'file:///workspace/project/',
        );

        // Providers are registered under both languages at the JSON priority.
        for (final String languageId in <String>['json', 'jsonc']) {
          expect(
            _hasJsonProviders(runtime.services, languageId),
            isTrue,
            reason: '$languageId providers should be registered',
          );
        }

        final MonacoLanguageRuntimeBinding binding = runtime.bindingFor(
          controller,
        )!;
        expect(binding.runtime, same(runtime));
        expect(binding.controller, same(controller));
        expect(binding.model, same(controller.model));
        expect(binding.uri, settingsJsonUri);
        expect(binding.isAttached, isTrue);
        expect(runtime.uriForController(controller), settingsJsonUri);
        expect(runtime.uriForModel(controller.model), settingsJsonUri);
        expect(runtime.attachedControllers, <MonacoEditorController>[
          controller,
        ]);
        expect(runtime.attachedModels, <Document>[controller.model]);
        expect(runtime.attachedControllers, hasLength(1));

        // The controller is wired to the runtime's formatting and marker
        // services.
        expect(controller.hasDocumentFormattingProvider, isTrue);
        expect(controller.markerService, same(runtime.markerService));
        expect(binding.hasJsonDiagnostics, isTrue);
        expect(binding.jsonMode, same(runtime.jsonMode));

        final JsonDiagnosticsPublishResult result =
            await binding.initialJsonValidation!;
        expect(result.status, JsonDiagnosticsPublishStatus.published);
        expect(result.published, isTrue);
        expect(result.markers, isEmpty);
        expect(
          runtime.markerService.markersFor(
            controller.model,
            owner: 'builtin:json',
          ),
          isEmpty,
        );

        await runtime.dispose();
        expect(runtime.isDisposed, isTrue);
        expect(runtime.jsonMode!.isDisposed, isTrue);
        expect(runtime.jsoncMode!.isDisposed, isTrue);
        expect(runtime.attachedControllers, isEmpty);
        expect(binding.isAttached, isFalse);
        for (final String languageId in <String>['json', 'jsonc']) {
          expect(_hasJsonProviders(runtime.services, languageId), isFalse);
        }
        // The runtime never disposes attached controllers.
        expect(controller.value, _validNested);
        // Idempotent.
        await runtime.dispose();
      },
    );

    test('symbols, folding, selection ranges and schema colors through '
        'runtime services', () async {
      final MonacoLanguageRuntime runtime = _runtime();
      final MonacoEditorController symbolsController = runtime.createController(
        text: '{"a": {"b": 1}}',
        languageId: 'json',
        documentName: 'symbols.json',
      );
      final MonacoEditorController foldingController = runtime.createController(
        text:
            '{\n'
            '  // #region R\n'
            '  "a": [\n'
            '    1\n'
            '  ]\n'
            '  // #endregion R\n'
            '}',
        languageId: 'json',
        documentName: 'folding.json',
      );
      final MonacoEditorController selectionController = runtime
          .createController(
            text: '{"a": 1}',
            languageId: 'json',
            documentName: 'selection.json',
          );
      final MonacoEditorController colorController = runtime.createController(
        text: '{"c": "#fff"}',
        languageId: 'json',
        documentName: 'color.json',
      );
      final List<MonacoEditorController> controllers = <MonacoEditorController>[
        symbolsController,
        foldingController,
        selectionController,
        colorController,
      ];
      addTearDown(() async {
        await runtime.dispose();
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });
      for (final MonacoEditorController c in controllers) {
        await runtime.bindingFor(c)!.initialJsonValidation;
      }

      final List<DocumentSymbol> symbols = await runtime
          .services
          .documentSymbols
          .provideSymbols(controller: symbolsController);
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'a');
      expect(symbols.single.kind, 'module');
      expect(symbols.single.children, hasLength(1));
      expect(symbols.single.children.single.name, 'b');
      expect(symbols.single.children.single.kind, 'number');

      final List<MonacoFoldingRange> folding = await runtime
          .services
          .foldingRanges
          .provideFoldingRanges(controller: foldingController);
      expect(folding, hasLength(3));
      expect(folding[0].startLine, 1);
      expect(folding[0].endLine, 6);
      expect(folding[0].kind, isNull);
      expect(folding[1].startLine, 2);
      expect(folding[1].endLine, 6);
      expect(folding[1].kind, FoldingRangeKind.region);
      expect(folding[2].startLine, 3);
      expect(folding[2].endLine, 4);
      expect(folding[2].kind, isNull);

      final List<List<Range>> selection = await runtime.services.selectionRange
          .provideSelectionRanges(
            controller: selectionController,
            positions: const <Position>[Position(1, 7)],
          );
      expect(selection, hasLength(1));
      expect(selection.single, <Range>[
        Range(1, 7, 1, 8),
        Range(1, 2, 1, 8),
        Range(1, 1, 1, 9),
      ]);

      // fileMatch resolves because the controller URI is derived from the
      // workspace root + documentName.
      expect(
        runtime.uriForController(colorController),
        'file:///workspace/project/color.json',
      );
      final List<MonacoColorInformation> colors = await runtime
          .services
          .documentColors
          .provideColors(controller: colorController);
      expect(colors, hasLength(1));
      expect(colors.single.color.argb, 0xFFFFFFFF);
      expect(colors.single.range, Range(1, 7, 1, 13));
    });

    test('hover and completion resolve the workspace schema', () async {
      final MonacoLanguageRuntime runtime = _runtime();
      final MonacoEditorController controller = runtime.createController(
        text: '{"name": "x"}',
        languageId: 'json',
        documentName: 'settings.json',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      await runtime.bindingFor(controller)!.initialJsonValidation;

      final MonacoHover? hover = await runtime.services.hover.provideHover(
        controller: controller,
        position: const Position(1, 5),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, contains('The name'));
      expect(hover.contents, contains('Required: true'));
      expect(hover.range, Range(1, 2, 1, 8));

      final CompletionList? completions = await runtime.services.completion
          .provideCompletions(
            controller: controller,
            position: const Position(1, 10),
          );
      expect(completions, isNotNull);
      expect(
        completions!.items.map((CompletionItem item) => item.label),
        contains('"demo"'),
      );
      expect(
        runtime.services.completion.registry
            .providersFor('json')
            .whereType<CompletionTriggerCharacterProvider>()
            .single
            .triggerCharacters,
        <String>{' ', ':', '"'},
      );
    });

    test(
      'formatDocument and formatSelection commands use JSON providers',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        final MonacoEditorController documentController = runtime
            .createController(
              text: '{"a":1,"b":[2,3]}',
              languageId: 'json',
              documentName: 'document.json',
            );
        final MonacoEditorController rangeController = runtime.createController(
          text: '{\n"a":1,\n"b":{"c":2}\n}',
          languageId: 'json',
          documentName: 'range.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          documentController.dispose();
          rangeController.dispose();
        });
        await runtime.bindingFor(documentController)!.initialJsonValidation;
        await runtime.bindingFor(rangeController)!.initialJsonValidation;

        // Tab size 2 comes from the runtime's jsonFormatting option.
        expect(
          documentController.executeCommand('editor.action.formatDocument'),
          isTrue,
        );
        await waitFor(
          () =>
              documentController.value ==
              '{\n  "a": 1,\n  "b": [\n    2,\n    3\n  ]\n}',
          description: 'formatDocument applies JSON formatting edits',
        );

        rangeController.setSelections(<Selection>[Selection(2, 1, 2, 7)]);
        expect(
          rangeController.executeCommand('editor.action.formatSelection'),
          isTrue,
        );
        await waitFor(
          () => rangeController.value == '{\n"a": 1,\n"b":{"c":2}\n}',
          description: 'formatSelection formats only the selected lines',
        );
      },
    );

    test(
      'JSON diagnostics enter MarkerService and marker navigation',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        final MonacoEditorController controller = runtime.createController(
          text: _validATrailingComma,
          languageId: 'json',
          documentName: 'settings.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        final MonacoLanguageRuntimeBinding binding = runtime.bindingFor(
          controller,
        )!;
        final JsonDiagnosticsPublishResult initial =
            await binding.initialJsonValidation!;
        expect(initial.status, JsonDiagnosticsPublishStatus.published);
        expect(initial.markers, hasLength(1));

        List<MarkerData> markers = runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:json',
        );
        expect(markers, hasLength(1));
        expect(markers.single.message, 'Trailing comma');
        expect(markers.single.code, '519');
        expect(markers.single.source, 'json');
        expect(markers.single.severity, MarkerSeverity.error);
        expect(markers.single.range, Range(1, 35, 1, 36));
        expect(controller.markerService, same(runtime.markerService));

        // The controller's marker navigation reads the same MarkerService.
        final MarkerCoordinate? coordinate = controller.navigateMarker(
          next: true,
        );
        expect(coordinate, isNotNull);
        expect(coordinate!.marker.message, 'Trailing comma');
        expect(
          controller.primarySelection.getPosition(),
          const Position(1, 35),
        );

        // Immediate revalidation: fixing the text clears the owner's markers.
        controller.value = _validA;
        final JsonDiagnosticsPublishResult fixed = await binding
            .validateJsonNow();
        expect(fixed.status, JsonDiagnosticsPublishStatus.published);
        expect(fixed.markers, isEmpty);
        expect(
          runtime.markerService.markersFor(
            controller.model,
            owner: 'builtin:json',
          ),
          isEmpty,
        );

        // Content changes trigger the debounced validation automatically.
        controller.value = _validAValueMissing;
        await waitFor(
          () => runtime.markerService
              .markersFor(controller.model, owner: 'builtin:json')
              .isNotEmpty,
          description: 'debounced JSON validation publishes a syntax error',
        );
        markers = runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:json',
        );
        expect(markers.single.code, '516');
        expect(markers.single.severity, MarkerSeverity.error);

        controller.value = _validA;
        await waitFor(
          () => runtime.markerService
              .markersFor(controller.model, owner: 'builtin:json')
              .isEmpty,
          description: 'debounced validation clears markers after a fix',
        );
      },
    );

    test(
      'demo schema diagnostics reach MarkerService with default settings',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        final MonacoEditorController controller = runtime.createController(
          text: '{"a": 1}',
          languageId: 'json',
          documentName: 'settings.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        final JsonDiagnosticsPublishResult initial = await runtime
            .bindingFor(controller)!
            .initialJsonValidation!;
        expect(initial.status, JsonDiagnosticsPublishStatus.published);
        expect(initial.markers, hasLength(2));

        final List<MarkerData> markers = runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:json',
        );
        expect(markers, hasLength(2));
        expect(
          markers.map((MarkerData marker) => marker.message).toList(),
          <String>['Missing property "name".', 'Missing property "age".'],
        );
        for (final MarkerData marker in markers) {
          expect(marker.severity, MarkerSeverity.warning);
          expect(marker.code, '0');
          expect(marker.source, isNull);
          expect(marker.range, Range(1, 1, 1, 2));
        }

        // Supplying the required properties clears the schema warnings.
        controller.value = _validA;
        final JsonDiagnosticsPublishResult fixed = await runtime
            .bindingFor(controller)!
            .validateJsonNow();
        expect(fixed.status, JsonDiagnosticsPublishStatus.published);
        expect(fixed.markers, isEmpty);
        expect(runtime.markerService.markersFor(controller.model), isEmpty);
      },
    );

    test('language switch rebinds JSON diagnostics and clears old markers', () async {
      final MonacoLanguageRuntime runtime = _runtime();
      final MonacoEditorController controller = runtime.createController(
        text: _validATrailingComma,
        languageId: 'json',
        documentName: 'settings.json',
      );
      addTearDown(() async {
        await runtime.dispose();
        controller.dispose();
      });
      final MonacoLanguageRuntimeBinding binding = runtime.bindingFor(
        controller,
      )!;
      await binding.initialJsonValidation;
      expect(
        runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:json',
        ),
        hasLength(1),
      );

      // json -> jsonc: the JSON binding is disposed (clearing its markers) and
      // a JSONC binding validates with the jsonc defaults (warning).
      controller.languageId = 'jsonc';
      expect(binding.languageId, 'jsonc');
      expect(binding.jsonMode, same(runtime.jsoncMode));
      expect(
        runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:json',
        ),
        isEmpty,
      );
      await waitFor(
        () => runtime.markerService
            .markersFor(controller.model, owner: 'builtin:jsonc')
            .isNotEmpty,
        description:
            'jsonc diagnostics are published after the language switch',
      );
      List<MarkerData> markers = runtime.markerService.markersFor(
        controller.model,
        owner: 'builtin:jsonc',
      );
      expect(markers, hasLength(1));
      expect(markers.single.message, 'Trailing comma');
      expect(markers.single.code, '519');
      expect(markers.single.source, 'jsonc');
      expect(markers.single.severity, MarkerSeverity.warning);
      expect(
        runtime.markerService.ownersFor(controller.model).toList(),
        <String>['builtin:jsonc'],
      );

      // JSONC ignores comments; JSON reports them as errors.
      controller.value = _validComment;
      final JsonDiagnosticsPublishResult jsoncResult = await binding
          .validateJsonNow();
      expect(jsoncResult.published, isTrue);
      expect(jsoncResult.markers, isEmpty);
      expect(
        runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:jsonc',
        ),
        isEmpty,
      );

      controller.languageId = 'json';
      expect(binding.jsonMode, same(runtime.jsonMode));
      await waitFor(
        () => runtime.markerService
            .markersFor(controller.model, owner: 'builtin:json')
            .isNotEmpty,
        description: 'json diagnostics are published after switching back',
      );
      expect(
        runtime.markerService.markersFor(
          controller.model,
          owner: 'builtin:jsonc',
        ),
        isEmpty,
      );
      markers = runtime.markerService.markersFor(
        controller.model,
        owner: 'builtin:json',
      );
      expect(markers, hasLength(1));
      expect(markers.single.code, '521');
      expect(markers.single.severity, MarkerSeverity.error);

      // Switch to a non-JSON language: both owners are cleared, no JSON
      // diagnostics are bound, and JSON providers are no longer consulted.
      controller.languageId = 'plaintext';
      expect(binding.jsonMode, isNull);
      expect(binding.hasJsonDiagnostics, isFalse);
      expect(runtime.markerService.markersFor(controller.model), isEmpty);
      await expectLater(binding.validateJsonNow(), throwsStateError);
      expect(
        await runtime.services.hover.provideHover(
          controller: controller,
          position: const Position(1, 5),
        ),
        isNull,
      );
      expect(
        await runtime.services.completion.provideCompletions(
          controller: controller,
          position: const Position(1, 5),
        ),
        isNull,
      );
      expect(
        await runtime.services.documentSymbols.provideSymbols(
          controller: controller,
        ),
        isEmpty,
      );
      expect(
        await runtime.services.foldingRanges.provideFoldingRanges(
          controller: controller,
        ),
        isEmpty,
      );
      expect(
        await runtime.services.documentColors.provideColors(
          controller: controller,
        ),
        isEmpty,
      );

      // Switching back rebinds and republishes the JSON comment error.
      controller.languageId = 'json';
      expect(binding.hasJsonDiagnostics, isTrue);
      await waitFor(
        () => runtime.markerService
            .markersFor(controller.model, owner: 'builtin:json')
            .isNotEmpty,
        description: 'JSON diagnostics resume after switching back to json',
      );
    });

    test(
      'multi-controller: isolated URIs/markers and multi-file navigation',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        Object? openedModel;
        MarkerData? openedMarker;
        final MonacoEditorController a = runtime.createController(
          text: _validATrailingComma,
          languageId: 'json',
          documentName: 'a.json',
          onOpenMarkerDocument: (Object model, MarkerData marker) {
            openedModel = model;
            openedMarker = marker;
          },
        );
        final MonacoEditorController b = runtime.createController(
          text: _validB,
          languageId: 'json',
          documentName: 'b.json',
          onOpenMarkerDocument: (Object model, MarkerData marker) {
            openedModel = model;
            openedMarker = marker;
          },
        );
        addTearDown(() async {
          await runtime.dispose();
          a.dispose();
          b.dispose();
        });
        expect(runtime.attachedControllers, <MonacoEditorController>[a, b]);
        expect(runtime.uriForController(a), 'file:///workspace/project/a.json');
        expect(runtime.uriForController(b), 'file:///workspace/project/b.json');
        expect(
          runtime.bindingForModel(a.model)!.uri,
          'file:///workspace/project/a.json',
        );
        expect(
          runtime.bindingForModel(b.model)!.uri,
          'file:///workspace/project/b.json',
        );
        await runtime.bindingFor(a)!.initialJsonValidation;
        await runtime.bindingFor(b)!.initialJsonValidation;

        expect(
          runtime.markerService.markersFor(a.model, owner: 'builtin:json'),
          hasLength(1),
        );
        expect(
          runtime.markerService.markersFor(b.model, owner: 'builtin:json'),
          isEmpty,
        );

        // `createController` defaults markerModelsProvider to the runtime's
        // attached models, so navigating from b can reach a's marker. The
        // multi-file list is ordered by resource URI: a.json < b.json and b
        // has no markers. Upstream `_initIdx` binary-searches b.json's
        // insertion point == list length (markerNavigationService.ts:127-132)
        // and leaves `_nextIdx == length`: the first `move(true)` has no
        // `selected` (navigate is a no-op), and the following move wraps
        // `(length + 1) % length` to index 0 (a's marker).
        b.setSelections(<Selection>[Selection.collapsed(const Position(1, 1))]);
        final MarkerCoordinate? first = b.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(first, isNull);
        expect(openedModel, isNull);
        expect(b.markersNavigationVisible, isFalse);
        expect(b.primarySelection.getPosition(), const Position(1, 1));
        final MarkerCoordinate? coordinate = b.navigateMarker(
          next: true,
          multiFile: true,
        );
        expect(coordinate, isNotNull);
        expect(coordinate!.marker.message, 'Trailing comma');
        expect(openedModel, same(a.model));
        expect(openedMarker?.message, 'Trailing comma');
        expect(b.primarySelection.getPosition(), const Position(1, 1));

        // Detaching a clears only a's markers and tracking.
        runtime.detach(a);
        expect(runtime.bindingFor(a), isNull);
        expect(runtime.bindingForModel(a.model), isNull);
        expect(runtime.attachedControllers, <MonacoEditorController>[b]);
        expect(runtime.markerService.markersFor(a.model), isEmpty);
        expect(
          runtime.markerService.markersFor(b.model, owner: 'builtin:json'),
          isEmpty,
        );
        runtime.detach(a); // idempotent

        // Re-attaching a republishes its diagnostics and keeps the same URI.
        final MonacoLanguageRuntimeBinding reattached = runtime.attachTo(
          a,
          documentName: 'a.json',
        );
        expect(reattached.uri, 'file:///workspace/project/a.json');
        await reattached.initialJsonValidation;
        expect(
          runtime.markerService.markersFor(a.model, owner: 'builtin:json'),
          hasLength(1),
        );

        // b becoming invalid publishes only b's markers.
        b.value = _validBTrailingComma;
        await waitFor(
          () => runtime.markerService
              .markersFor(b.model, owner: 'builtin:json')
              .isNotEmpty,
          description: 'b publishes its own JSON diagnostics',
        );
        expect(
          runtime.markerService.markersFor(b.model, owner: 'builtin:json'),
          hasLength(1),
        );
        expect(
          runtime.markerService.markersFor(a.model, owner: 'builtin:json'),
          hasLength(1),
        );

        // Detaching b clears only b; disposing the runtime clears everything.
        runtime.detach(b);
        expect(runtime.markerService.markersFor(b.model), isEmpty);
        expect(
          runtime.markerService.markersFor(a.model, owner: 'builtin:json'),
          hasLength(1),
        );
        await runtime.dispose();
        expect(runtime.markerService.markersFor(a.model), isEmpty);
        expect(runtime.attachedControllers, isEmpty);
      },
    );

    test(
      'attach guards: duplicate controller/model/URI and disposed controller',
      () async {
        final MonacoLanguageRuntime runtime = _runtime();
        final MonacoEditorController a = runtime.createController(
          text: '{}',
          languageId: 'json',
          documentName: 'a.json',
        );
        final MonacoEditorController b = MonacoEditorController(
          text: '{}',
          languageId: 'json',
        );
        addTearDown(() async {
          await runtime.dispose();
          a.dispose();
          b.dispose();
        });
        await runtime.bindingFor(a)!.initialJsonValidation;

        expect(() => runtime.attachTo(a), throwsStateError);
        expect(
          () => runtime.attachTo(b, documentName: 'a.json'),
          throwsStateError,
        );
        expect(
          () => runtime.attachTo(b, uri: 'file:///workspace/project/a.json'),
          throwsStateError,
        );
        // Failed attaches did not mutate runtime state.
        expect(runtime.attachedControllers, <MonacoEditorController>[a]);
        expect(runtime.bindingFor(b), isNull);

        // Model already attached through another controller is rejected.
        final MonacoEditorController duplicateModel = MonacoEditorController(
          model: a.model,
          languageId: 'json',
        );
        expect(
          () => runtime.attachTo(duplicateModel, documentName: 'other.json'),
          throwsStateError,
        );
        duplicateModel.dispose();

        // A different URI attaches fine.
        final MonacoLanguageRuntimeBinding bBinding = runtime.attachTo(
          b,
          documentName: 'b.json',
        );
        expect(bBinding.uri, 'file:///workspace/project/b.json');
        await bBinding.initialJsonValidation;

        // A disposed controller cannot be attached; the runtime stays usable.
        final MonacoEditorController disposed = MonacoEditorController(
          text: '{}',
          languageId: 'json',
        );
        disposed.dispose();
        expect(
          () => runtime.attachTo(disposed, documentName: 'disposed.json'),
          throwsA(isA<StateError>()),
        );
        expect(runtime.attachedControllers, <MonacoEditorController>[a, b]);
      },
    );

    test(
      'enableJson / enableJsonc switch provider registration and diagnostics',
      () async {
        final MonacoLanguageRuntime jsonDisabled = _runtime(enableJson: false);
        final MonacoEditorController jsonController = jsonDisabled
            .createController(
              text: '{"a": 1,}',
              languageId: 'json',
              documentName: 'settings.json',
            );
        addTearDown(() async {
          await jsonDisabled.dispose();
          jsonController.dispose();
        });
        expect(jsonDisabled.jsonMode, isNull);
        expect(jsonDisabled.jsoncMode, isNotNull);
        expect(jsonDisabled.jsonModes, hasLength(1));
        expect(_hasJsonProviders(jsonDisabled.services, 'json'), isFalse);
        expect(_hasJsonProviders(jsonDisabled.services, 'jsonc'), isTrue);
        final MonacoLanguageRuntimeBinding binding = jsonDisabled.bindingFor(
          jsonController,
        )!;
        expect(binding.jsonMode, isNull);
        expect(binding.hasJsonDiagnostics, isFalse);
        expect(
          jsonDisabled.markerService.markersFor(jsonController.model),
          isEmpty,
        );
        expect(
          await jsonDisabled.services.documentSymbols.provideSymbols(
            controller: jsonController,
          ),
          isEmpty,
        );

        // Switching to jsonc (enabled) binds diagnostics and providers.
        jsonController.languageId = 'jsonc';
        expect(binding.jsonMode, same(jsonDisabled.jsoncMode));
        await waitFor(
          () => jsonDisabled.markerService
              .markersFor(jsonController.model, owner: 'builtin:jsonc')
              .isNotEmpty,
          description: 'jsonc diagnostics bind after the language switch',
        );
        expect(
          await jsonDisabled.services.documentSymbols.provideSymbols(
            controller: jsonController,
          ),
          hasLength(1),
        );

        final MonacoLanguageRuntime jsoncDisabled = _runtime(
          enableJsonc: false,
        );
        final MonacoEditorController jsoncController = jsoncDisabled
            .createController(
              text: '{"a": 1}',
              languageId: 'jsonc',
              documentName: 'settings.json',
            );
        addTearDown(() async {
          await jsoncDisabled.dispose();
          jsoncController.dispose();
        });
        expect(jsoncDisabled.jsonMode, isNotNull);
        expect(jsoncDisabled.jsoncMode, isNull);
        expect(_hasJsonProviders(jsoncDisabled.services, 'json'), isTrue);
        expect(_hasJsonProviders(jsoncDisabled.services, 'jsonc'), isFalse);
        expect(jsoncDisabled.bindingFor(jsoncController)!.jsonMode, isNull);
        expect(
          jsoncDisabled.bindingFor(jsoncController)!.hasJsonDiagnostics,
          isFalse,
        );
      },
    );

    test(
      'bindJsonDiagnostics: false keeps providers but no automatic markers',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(
          bindJsonDiagnostics: false,
        );
        final MonacoEditorController controller = runtime.createController(
          text: '{"name": "x"}',
          languageId: 'json',
          documentName: 'settings.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        final MonacoLanguageRuntimeBinding binding = runtime.bindingFor(
          controller,
        )!;
        expect(_hasJsonProviders(runtime.services, 'json'), isTrue);
        expect(binding.jsonMode, same(runtime.jsonMode));
        expect(binding.hasJsonDiagnostics, isFalse);
        expect(binding.initialJsonValidation, isNull);
        await expectLater(binding.validateJsonNow(), throwsStateError);
        expect(runtime.markerService.markersFor(controller.model), isEmpty);

        // Providers still serve requests.
        final MonacoHover? hover = await runtime.services.hover.provideHover(
          controller: controller,
          position: const Position(1, 5),
        );
        expect(hover, isNotNull);
        expect(hover!.contents, contains('The name'));
      },
    );
  });

  group('workspace root, schema and URI configuration', () {
    test('normalizeWorkspaceRootUri accepts paths and URIs as directories', () {
      expect(
        normalizeWorkspaceRootUri('/workspace/project').toString(),
        'file:///workspace/project/',
      );
      expect(
        normalizeWorkspaceRootUri('/workspace/project/').toString(),
        'file:///workspace/project/',
      );
      expect(
        normalizeWorkspaceRootUri('file:///workspace/project').toString(),
        'file:///workspace/project/',
      );
      expect(
        normalizeWorkspaceRootUri('file:///workspace/project/').toString(),
        'file:///workspace/project/',
      );
      expect(normalizeWorkspaceRootUri(''), isNull);
      expect(normalizeWorkspaceRootUri('   '), isNull);
      expect(normalizeWorkspaceRootUri(null), isNull);
    });

    test(
      'without a workspace root or URI, fileMatch schemas do not resolve',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(workspaceRoot: null);
        final MonacoEditorController controller = runtime.createController(
          text: '{"c": "#fff"}',
          languageId: 'json',
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        expect(runtime.workspaceRootUri, isNull);
        expect(runtime.uriForController(controller), 'inmemory://model/1');
        await runtime.bindingFor(controller)!.initialJsonValidation;
        expect(
          await runtime.services.documentColors.provideColors(
            controller: controller,
          ),
          isEmpty,
        );
      },
    );

    test(
      'explicit attach URI and options.uriResolver feed schema matching',
      () async {
        final MonacoLanguageRuntime runtime = _runtime(workspaceRoot: null);
        final MonacoEditorController explicit = MonacoEditorController(
          text: '{"c": "#fff"}',
          languageId: 'json',
        );
        final MonacoEditorController resolved = runtime.createController(
          text: '{"c": "#fff"}',
          languageId: 'json',
          documentName: 'settings.json',
        );
        addTearDown(() async {
          await runtime.dispose();
          explicit.dispose();
          resolved.dispose();
        });
        final MonacoLanguageRuntimeBinding explicitBinding = runtime.attachTo(
          explicit,
          uri: 'file:///explicit/color.json',
        );
        expect(explicitBinding.uri, 'file:///explicit/color.json');
        await explicitBinding.initialJsonValidation;
        expect(
          await runtime.services.documentColors.provideColors(
            controller: explicit,
          ),
          hasLength(1),
        );
        // No workspace root and a relative name -> inmemory URI; fileMatch
        // `*.json` still matches the basename.
        expect(
          runtime.uriForController(resolved),
          'inmemory://model/settings.json',
        );
        await runtime.bindingFor(resolved)!.initialJsonValidation;
        expect(
          await runtime.services.documentColors.provideColors(
            controller: resolved,
          ),
          hasLength(1),
        );

        final MonacoLanguageRuntime custom = _runtime(
          workspaceRoot: null,
          uriResolver: (Document model, String? documentName) =>
              documentName == null
              ? null
              : 'file:///custom/${documentName.toLowerCase()}',
        );
        final MonacoEditorController customController = custom.createController(
          text: '{"c": "#fff"}',
          languageId: 'json',
          documentName: 'Settings.JSON',
        );
        addTearDown(() async {
          await custom.dispose();
          customController.dispose();
        });
        expect(
          custom.uriForController(customController),
          'file:///custom/settings.json',
        );
        await custom.bindingFor(customController)!.initialJsonValidation;
        expect(
          await custom.services.documentColors.provideColors(
            controller: customController,
          ),
          hasLength(1),
        );
      },
    );

    test(
      'controller + runtime connect through an injected service set',
      () async {
        final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
        final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
          options: _options(),
          services: services,
        );
        final MonacoEditorController controller = MonacoEditorController(
          text: _validMixed,
          languageId: 'json',
          documentName: 'settings.json',
          formattingService: services.formatting,
          rangeFormattingService: services.rangeFormatting,
          markerService: services.markerService,
        );
        addTearDown(() async {
          await runtime.dispose();
          controller.dispose();
        });
        expect(runtime.services, same(services));
        final MonacoLanguageRuntimeBinding binding = runtime.attachTo(
          controller,
          documentName: 'settings.json',
        );
        await binding.initialJsonValidation;
        expect(binding.uri, settingsJsonUri);
        expect(controller.markerService, same(services.markerService));

        expect(
          controller.executeCommand('editor.action.formatDocument'),
          isTrue,
        );
        await waitFor(
          () =>
              controller.value ==
              '{\n  "name": "demo",\n  "age": 30,\n  "a": 1,\n'
                  '  "b": [\n    2,\n    3\n  ]\n}',
          description: 'injected formatting service feeds formatDocument',
        );
        final List<DocumentSymbol> symbols = await services.documentSymbols
            .provideSymbols(controller: controller);
        expect(symbols.map((DocumentSymbol symbol) => symbol.name), <String>[
          'name',
          'age',
          'a',
          'b',
        ]);

        // JSON diagnostics go to the service set's marker service.
        controller.value = _validATrailingComma;
        await waitFor(
          () => services.markerService
              .markersFor(controller.model, owner: 'builtin:json')
              .isNotEmpty,
          description: 'injected marker service receives JSON diagnostics',
        );
        expect(
          services.markerService.markersFor(
            controller.model,
            owner: 'builtin:json',
          ),
          hasLength(1),
        );
      },
    );

    test(
      'top-level attachTo one-liner adopts/installs the marker service',
      () async {
        // Existing marker service is adopted.
        final MarkerService existingMarkers = MarkerService();
        final MonacoEditorController withMarkers = MonacoEditorController(
          text: '{"a": 1,}',
          languageId: 'json',
          markerService: existingMarkers,
        );
        final MonacoLanguageRuntimeBinding adopted = attachTo(
          withMarkers,
          options: _options(workspaceRoot: null),
        );
        addTearDown(() async {
          await adopted.runtime.dispose();
          withMarkers.dispose();
        });
        expect(adopted.runtime.markerService, same(existingMarkers));
        expect(withMarkers.markerService, same(existingMarkers));
        expect(adopted.uri, 'inmemory://model/1');
        expect(adopted.jsonMode, same(adopted.runtime.jsonMode));
        await adopted.initialJsonValidation;
        expect(
          existingMarkers.markersFor(withMarkers.model, owner: 'builtin:json'),
          hasLength(1),
        );

        // Controller without a marker service: the runtime installs its own and
        // restores null on detach. The URI is derived from the controller's
        // document name + workspace root.
        final MonacoEditorController withoutMarkers = MonacoEditorController(
          text: _validATrailingComma,
          languageId: 'json',
          documentName: 'settings.json',
        );
        final MonacoLanguageRuntimeBinding installed = attachTo(
          withoutMarkers,
          options: _options(),
        );
        addTearDown(() async {
          await installed.runtime.dispose();
          withoutMarkers.dispose();
        });
        expect(installed.uri, settingsJsonUri);
        expect(
          withoutMarkers.markerService,
          same(installed.runtime.markerService),
        );
        await installed.initialJsonValidation;
        expect(
          installed.runtime.markerService.markersFor(
            withoutMarkers.model,
            owner: 'builtin:json',
          ),
          hasLength(1),
        );
        installed.detach();
        expect(withoutMarkers.markerService, isNull);
        expect(
          installed.runtime.markerService.markersFor(withoutMarkers.model),
          isEmpty,
        );
        expect(installed.isAttached, isFalse);
      },
    );
  });

  // Upstream `json` / `jsonc` come from the builtin `json-language-features`
  // extension; the extension host stamps `isBuiltin: extension?.isBuiltin`
  // into every document selector it registers
  // (`extHostTypeConverters.ts:190-206`, `extHostLanguageFeatures.ts:2243-2245`).
  // Equal-priority non-builtin providers sort ahead of builtin ones
  // (`languageFeatureRegistry.ts:217-223`).
  group('builtin selector flag', () {
    test('runtime JSON/JSONC providers register builtin by default', () async {
      final MonacoLanguageRuntime runtime = _runtime();
      addTearDown(runtime.dispose);

      for (final String languageId in <String>['json', 'jsonc']) {
        expect(
          runtime.services.hover.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
          reason: '$languageId hover is builtin',
        );
        expect(
          runtime.services.completion.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          runtime.services.documentSymbols.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          runtime.services.foldingRanges.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          runtime.services.formatting.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          runtime.services.rangeFormatting.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          runtime.services.selectionRange.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        // The service set also owns the default document color provider from
        // `colorPickerContribution` (built through a plain `'*'` selector, not
        // an extension), so look the JSON provider up by type.
        expect(
          runtime.services.documentColors.registry
              .orderedEntriesFor(languageId)
              .singleWhere(
                (LanguageFeatureEntry<DocumentColorProvider> entry) =>
                    entry.provider is JsonDocumentColorProvider,
              )
              .isBuiltin,
          isTrue,
        );
      }
    });

    test('equal-priority non-builtin providers sort ahead of builtin JSON '
        'providers', () {
      // Register a non-builtin provider *before* the runtime exists, then
      // let the runtime register its builtin JSON/JSONC providers later.
      // Without the builtin flag the later registration would sort first.
      final MonacoLanguageServiceSet services = MonacoLanguageServiceSet();
      services.hover.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: const _FixedHover(),
        priority: 0,
      );
      services.hover.registry.register(
        selector: const LanguageSelector.language('jsonc'),
        provider: const _FixedHover(),
        priority: 0,
      );
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: runtimeWorkspaceRoot,
        ),
        services: services,
      );
      addTearDown(runtime.dispose);

      for (final String languageId in <String>['json', 'jsonc']) {
        final List<LanguageFeatureEntry<HoverProvider>> entries = runtime
            .services
            .hover
            .registry
            .orderedEntriesFor(languageId);
        expect(entries, hasLength(2));
        expect(entries.first.provider, isA<_FixedHover>());
        expect(entries.first.isBuiltin, isFalse);
        expect(entries.first.priority, 0);
        expect(entries.last.provider, isA<JsonHoverProvider>());
        expect(entries.last.isBuiltin, isTrue);
        expect(entries.last.priority, 0);
        expect(
          runtime.services.hover.registry.providersFor(languageId).first,
          isA<_FixedHover>(),
        );
      }
    });

    test('jsonBuiltin / jsoncBuiltin opt out of the builtin flag', () {
      final MonacoLanguageRuntime runtime = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: runtimeWorkspaceRoot,
          jsonBuiltin: false,
          jsoncBuiltin: false,
        ),
      );
      addTearDown(runtime.dispose);
      expect(runtime.jsonMode!.config.isBuiltin, isFalse);
      expect(runtime.jsoncMode!.config.isBuiltin, isFalse);
      for (final String languageId in <String>['json', 'jsonc']) {
        expect(
          runtime.services.hover.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isFalse,
        );
        expect(
          runtime.services.completion.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isFalse,
        );
        expect(
          runtime.services.documentSymbols.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isFalse,
        );
      }

      // The flags are independent: opting JSON out leaves JSONC builtin.
      final MonacoLanguageRuntime mixed = MonacoLanguageRuntime(
        options: const MonacoLanguageRuntimeOptions(
          workspaceRoot: runtimeWorkspaceRoot,
          jsonBuiltin: false,
        ),
      );
      addTearDown(mixed.dispose);
      expect(
        mixed.services.hover.registry
            .orderedEntriesFor('json')
            .single
            .isBuiltin,
        isFalse,
      );
      expect(
        mixed.services.hover.registry
            .orderedEntriesFor('jsonc')
            .single
            .isBuiltin,
        isTrue,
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
