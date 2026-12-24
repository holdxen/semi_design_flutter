// JsonLanguageMode tests:
//   * every upstream reference fixture (validation, formatting, symbols,
//     folding, selection, colors) driven through the mode's real providers on a
//     real `Document`, compared to the captured Monaco 0.57 reference;
//   * provider registration/unregistration into the existing feature services
//     and real service calls on a `MonacoEditorController`;
//   * JSONC configuration (metadata, diagnostics defaults, language
//     configuration registration) and configuration/injected-service rules.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_mode_test_support.dart';
import 'json_test_support.dart';

JsonSchemaAssociation _colorSchemaAssociation({
  String uri = 'http://example.com/color-schema.json',
  List<String> fileMatch = const <String>['*.json'],
}) {
  return JsonSchemaAssociation(
    uri: uri,
    fileMatch: fileMatch,
    schema: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'c': <String, Object?>{'type': 'string', 'format': 'color'},
      },
    },
  );
}

void main() {
  // ---------------------------------------------------------------------------
  // Upstream reference, driven through the mode's providers on real Documents.
  // ---------------------------------------------------------------------------
  group('upstream reference through JsonLanguageMode', () {
    group('validation', () {
      for (final Map<String, dynamic> f in referenceSection('validation')) {
        test(f['name'] as String, () async {
          final String languageId = f['languageId'] as String;
          final MarkerService markers = MarkerService();
          final JsonLanguageMode mode = JsonLanguageMode(
            config: JsonLanguageModeConfig(
              languageId: languageId,
              diagnosticsOptions: diagnosticsOptionsFromJson(
                f['options'] as Map<String, dynamic>,
              ),
            ),
            markers: markers,
          );
          expect(mode.languageId, languageId);
          expect(mode.markerOwner, 'builtin:$languageId');
          final Document model = Document.create(f['text'] as String);

          final List<JsonDiagnostic> diagnostics = await mode.validate(model);
          expect(diagnostics.map(diagnosticToJson).toList(), f['diagnostics']);

          final JsonDiagnosticsPublishResult published = await mode
              .publishDiagnostics(model);
          final List<Map<String, dynamic>> expectedMarkers =
              expectedMarkersFromReference(f['diagnostics'] as List<dynamic>);
          expect(published.status, JsonDiagnosticsPublishStatus.published);
          expect(published.published, isTrue);
          expect(published.documentVersion, model.getVersionId());
          expect(published.markers.map(markerToJson).toList(), expectedMarkers);
          expect(
            markers
                .markersFor(model, owner: 'builtin:$languageId')
                .map(markerToJson)
                .toList(),
            expectedMarkers,
          );
          expect(
            markers.ownersFor(model).toList(),
            expectedMarkers.isEmpty ? isEmpty : <String>['builtin:$languageId'],
          );
          mode.dispose();
        });
      }
    });

    group('formatting', () {
      for (final Map<String, dynamic> f in referenceSection('formatting')) {
        test(f['name'] as String, () async {
          final JsonLanguageMode mode = JsonLanguageMode(
            config: JsonLanguageModeConfig(
              formattingOptions: formattingOptionsFromJson(
                f['options'] as Map<String, dynamic>,
              ),
            ),
            markers: MarkerService(),
          );
          final String text = f['text'] as String;
          final Document model = Document.create(text);
          final CancellationToken token = activeToken();
          final List<MonacoTextEdit>? providerEdits;
          if (f['range'] == null) {
            providerEdits = await mode.formattingProvider
                .provideDocumentFormattingEdits(model, token);
            final List<JsonTextEdit> direct = await mode.format(model);
            expect(jsonEditsToJson(direct), monacoEditsToJson(providerEdits!));
          } else {
            final Range range = rangeFromReference(f['range'] as List<dynamic>);
            providerEdits = await mode.rangeFormattingProvider
                .provideDocumentRangeFormattingEdits(model, range, token);
            final List<JsonTextEdit> direct = await mode.formatRange(
              model,
              range,
            );
            expect(jsonEditsToJson(direct), monacoEditsToJson(providerEdits!));
          }
          expect(providerEdits, isNotNull);
          expect(monacoEditsToJson(providerEdits), f['edits']);
          expect(applyMonacoEdits(text, providerEdits), f['result']);
          mode.dispose();
        });
      }
    });

    group('document symbols', () {
      for (final Map<String, dynamic> f in referenceSection('symbols')) {
        test(f['name'] as String, () async {
          final JsonLanguageMode mode = JsonLanguageMode(
            markers: MarkerService(),
          );
          final Document model = Document.create(f['text'] as String);
          final List<DocumentSymbol>? providerSymbols = await mode
              .documentSymbolProvider
              .provideDocumentSymbols(model, activeToken());
          expect(providerSymbols, isNotNull);
          expect(
            providerSymbols!.map(documentSymbolToJson).toList(),
            f['symbols'],
          );
          final List<JsonDocumentSymbol> direct = await mode.documentSymbols(
            model,
          );
          expect(direct.map(symbolToJson).toList(), f['symbols']);
          mode.dispose();
        });
      }
    });

    group('folding ranges', () {
      for (final Map<String, dynamic> f in referenceSection('folding')) {
        test(f['name'] as String, () async {
          final JsonLanguageMode mode = JsonLanguageMode(
            config: JsonLanguageModeConfig(
              foldingRangeLimit: f['rangeLimit'] as int?,
            ),
            markers: MarkerService(),
          );
          final Document model = Document.create(f['text'] as String);
          final List<MonacoFoldingRange>? providerRanges = await mode
              .foldingRangeProvider
              .provideFoldingRanges(model, activeToken());
          expect(providerRanges, isNotNull);
          expect(
            foldingRangesToJson(providerRanges!),
            expectedFoldingRangesFromReference(f['ranges'] as List<dynamic>),
          );
          final List<JsonFoldingRange> direct = await mode.foldingRanges(model);
          expect(direct.map(foldingRangeToJson).toList(), f['ranges']);
          mode.dispose();
        });
      }
    });

    group('selection ranges', () {
      for (final Map<String, dynamic> f in referenceSection('selection')) {
        test(f['name'] as String, () async {
          final JsonLanguageMode mode = JsonLanguageMode(
            markers: MarkerService(),
          );
          final List<Position> positions = <Position>[
            for (final dynamic raw in f['positions'] as List<dynamic>)
              Position((raw as List<dynamic>)[0] as int, raw[1] as int),
          ];
          final Document model = Document.create(f['text'] as String);
          final List<List<SelectionRange>>? providerChains = await mode
              .selectionRangeProvider
              .provideSelectionRanges(model, positions, activeToken());
          expect(providerChains, isNotNull);
          expect(selectionChainsToJson(providerChains!), f['chains']);
          final List<JsonSelectionRange> direct = await mode.selectionRanges(
            model,
            positions,
          );
          expect(direct.map(selectionChainToJson).toList(), f['chains']);
          mode.dispose();
        });
      }
    });

    group('document colors', () {
      for (final Map<String, dynamic> f in referenceSection('colors')) {
        test(f['name'] as String, () async {
          final JsonLanguageMode mode = JsonLanguageMode(
            config: JsonLanguageModeConfig(
              schemas: schemaAssociationsFromJson(
                f['schemas'] as List<dynamic>,
              ),
              uri: f['uri'] as String,
            ),
            markers: MarkerService(),
          );
          final Document model = Document.create(f['text'] as String);
          final List<MonacoColorInformation>? providerColors = await mode
              .documentColorProvider
              .provideDocumentColors(model, activeToken());
          expect(providerColors, isNotNull);
          final List<Map<String, dynamic>> expectedColors =
              (f['colors'] as List<dynamic>).cast<Map<String, dynamic>>();
          expect(providerColors, hasLength(expectedColors.length));
          for (int i = 0; i < expectedColors.length; i++) {
            expect(
              rangeList(providerColors![i].range),
              expectedColors[i]['range'],
            );
            expect(
              providerColors[i].color.argb,
              expectedArgbFromReferenceColor(expectedColors[i]),
            );
          }
          final List<JsonColorInformation> direct = await mode.documentColors(
            model,
          );
          expect(direct, hasLength(expectedColors.length));
          for (int i = 0; i < expectedColors.length; i++) {
            expect(rangeList(direct[i].range), expectedColors[i]['range']);
            expect(
              jsonToMonacoColor(direct[i].color).argb,
              expectedArgbFromReferenceColor(expectedColors[i]),
            );
          }
          mode.dispose();
        });
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Registration / unregistration.
  // ---------------------------------------------------------------------------
  group('provider registration', () {
    test(
      'registers all providers under the mode language and unregisters them',
      () {
        final DocumentSymbolService documentSymbols = DocumentSymbolService();
        final FoldingRangeService foldingRanges = FoldingRangeService();
        final DocumentFormattingService formatting =
            DocumentFormattingService();
        final DocumentRangeFormattingService rangeFormatting =
            DocumentRangeFormattingService();
        final SelectionRangeService selectionRanges = SelectionRangeService();
        final DocumentColorService documentColors = DocumentColorService();
        final JsonLanguageMode mode = JsonLanguageMode(
          markers: MarkerService(),
        );

        final JsonLanguageModeRegistration registration = mode.register(
          documentSymbols: documentSymbols,
          foldingRanges: foldingRanges,
          formatting: formatting,
          rangeFormatting: rangeFormatting,
          selectionRanges: selectionRanges,
          documentColors: documentColors,
        );
        expect(mode.registrationCount, 1);
        expect(mode.hasRegistrations, isTrue);
        expect(registration.providerCount, 6);
        expect(registration.isDisposed, isFalse);

        expect(
          documentSymbols.registry.providersFor('json'),
          <DocumentSymbolProvider>[mode.documentSymbolProvider],
        );
        expect(
          foldingRanges.registry.providersFor('json'),
          <FoldingRangeProvider>[mode.foldingRangeProvider],
        );
        expect(
          formatting.registry.providersFor('json'),
          <DocumentFormattingProvider>[mode.formattingProvider],
        );
        expect(
          rangeFormatting.registry.providersFor('json'),
          <DocumentRangeFormattingProvider>[mode.rangeFormattingProvider],
        );
        expect(
          selectionRanges.registry.providersFor('json'),
          <SelectionRangeProvider>[mode.selectionRangeProvider],
        );
        expect(
          documentColors.registry.providersFor('json'),
          <DocumentColorProvider>[mode.documentColorProvider],
        );
        // Nothing registered for jsonc/other languages.
        for (final String other in <String>['jsonc', 'plaintext', 'json5']) {
          expect(documentSymbols.registry.hasProvidersFor(other), isFalse);
          expect(foldingRanges.registry.hasProvidersFor(other), isFalse);
          expect(formatting.registry.hasProvidersFor(other), isFalse);
          expect(rangeFormatting.registry.hasProvidersFor(other), isFalse);
          expect(selectionRanges.registry.hasProvidersFor(other), isFalse);
          expect(documentColors.registry.hasProvidersFor(other), isFalse);
        }

        registration.dispose();
        expect(registration.isDisposed, isTrue);
        expect(mode.registrationCount, 0);
        expect(mode.hasRegistrations, isFalse);
        for (final bool present in <bool>[
          documentSymbols.registry.hasProvidersFor('json'),
          foldingRanges.registry.hasProvidersFor('json'),
          formatting.registry.hasProvidersFor('json'),
          rangeFormatting.registry.hasProvidersFor('json'),
          selectionRanges.registry.hasProvidersFor('json'),
          documentColors.registry.hasProvidersFor('json'),
        ]) {
          expect(present, isFalse);
        }
        // Disposing twice is harmless.
        registration.dispose();
        registration.unregister();
        expect(mode.registrationCount, 0);
      },
    );

    test(
      'the document-symbol label follows the provider and register override',
      () {
        // Upstream `DocumentSymbolProvider.displayName`
        // (`editor/common/languages.ts:1766`) is assigned by the extension host
        // (`extHostLanguageFeatures.ts:2316`
        // `(metadata && metadata.label) || _extLabel(extension)`). The JSON
        // symbols come from the JSON language server, so this port has no
        // built-in label: the provider starts without one and a host can pass
        // the label it registered with.
        final JsonLanguageMode mode = JsonLanguageMode(markers: MarkerService());
        addTearDown(mode.dispose);
        final DocumentSymbolService documentSymbols = DocumentSymbolService();
        expect(mode.documentSymbolProvider.displayName, isNull);

        mode.register(documentSymbols: documentSymbols);
        expect(
          documentSymbols.orderedOutlineProviders('json').single.displayName,
          isNull,
          reason: 'no label, so outline groups use the Unknown fallback',
        );

        mode.register(
          documentSymbols: documentSymbols,
          documentSymbolLabel: 'JSON Language Features',
        );
        // Later registration first: the labelled one leads.
        expect(
          documentSymbols
              .orderedOutlineProviders('json')
              .map((OutlineProviderEntry e) => e.displayName),
          <String?>['JSON Language Features', null],
        );
      },
    );

    test(
      'unregister removes only its own registration; subsets are supported',
      () {
        final DocumentSymbolService documentSymbols = DocumentSymbolService();
        final FoldingRangeService foldingRanges = FoldingRangeService();
        final JsonLanguageMode mode = JsonLanguageMode(
          markers: MarkerService(),
        );

        final JsonLanguageModeRegistration first = mode.register(
          documentSymbols: documentSymbols,
          foldingRanges: foldingRanges,
        );
        expect(first.providerCount, 2);
        expect(mode.registrationCount, 1);

        final JsonLanguageModeRegistration subset = mode.register(
          documentSymbols: documentSymbols,
        );
        expect(subset.providerCount, 1);
        expect(mode.registrationCount, 2);
        // Two independent registrations in the same registry.
        expect(
          documentSymbols.registry.providersFor('json'),
          <DocumentSymbolProvider>[
            mode.documentSymbolProvider,
            mode.documentSymbolProvider,
          ],
        );

        subset.unregister();
        expect(subset.isDisposed, isTrue);
        expect(mode.registrationCount, 1);
        expect(
          documentSymbols.registry.providersFor('json'),
          <DocumentSymbolProvider>[mode.documentSymbolProvider],
        );
        expect(foldingRanges.registry.hasProvidersFor('json'), isTrue);

        first.dispose();
        expect(mode.registrationCount, 0);
        expect(documentSymbols.registry.hasProvidersFor('json'), isFalse);
        expect(foldingRanges.registry.hasProvidersFor('json'), isFalse);
        mode.dispose();
      },
    );

    test('mode.dispose removes all registrations and rejects further use', () {
      final DocumentSymbolService documentSymbols = DocumentSymbolService();
      final FoldingRangeService foldingRanges = FoldingRangeService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: MarkerService());
      final JsonLanguageModeRegistration registration = mode.register(
        documentSymbols: documentSymbols,
        foldingRanges: foldingRanges,
      );

      mode.dispose();
      expect(mode.isDisposed, isTrue);
      expect(mode.registrationCount, 0);
      expect(registration.isDisposed, isTrue);
      expect(documentSymbols.registry.hasProvidersFor('json'), isFalse);
      expect(foldingRanges.registry.hasProvidersFor('json'), isFalse);

      // Idempotent.
      mode.dispose();
      expect(
        () => mode.register(documentSymbols: documentSymbols),
        throwsStateError,
      );
      expect(
        () => mode.bindDiagnostics(Document.create('{}')),
        throwsStateError,
      );
    });

    test('jsonc mode registers only under jsonc and keeps json separate', () {
      final DocumentSymbolService documentSymbols = DocumentSymbolService();
      final MarkerService markers = MarkerService();
      final JsonLanguageMode jsonMode = JsonLanguageMode(markers: markers);
      final JsonLanguageMode jsoncMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig.jsonc(),
        markers: markers,
      );
      jsonMode.register(documentSymbols: documentSymbols);
      jsoncMode.register(documentSymbols: documentSymbols);

      expect(
        documentSymbols.registry.providersFor('json'),
        <DocumentSymbolProvider>[jsonMode.documentSymbolProvider],
      );
      expect(
        documentSymbols.registry.providersFor('jsonc'),
        <DocumentSymbolProvider>[jsoncMode.documentSymbolProvider],
      );
      expect(
        identical(
          jsonMode.documentSymbolProvider,
          jsoncMode.documentSymbolProvider,
        ),
        isFalse,
      );

      jsoncMode.dispose();
      expect(documentSymbols.registry.hasProvidersFor('jsonc'), isFalse);
      expect(documentSymbols.registry.hasProvidersFor('json'), isTrue);
      jsonMode.dispose();
      expect(documentSymbols.registry.hasProvidersFor('json'), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // Real feature services on a real controller/Document.
  // ---------------------------------------------------------------------------
  group('existing services with registered providers', () {
    test('DocumentSymbolService returns JSON symbols', () async {
      final DocumentSymbolService documentSymbols = DocumentSymbolService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: MarkerService());
      mode.register(documentSymbols: documentSymbols);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": {"b": 1}}',
        languageId: 'json',
      );
      final List<DocumentSymbol> result = await documentSymbols.provideSymbols(
        controller: controller,
      );
      expect(result, hasLength(1));
      expect(result.single.name, 'a');
      expect(result.single.kind, 'module');
      expect(result.single.children.single.name, 'b');
      expect(result.single.children.single.kind, 'number');
      expect(result.single.children.single.detail, '1');
      controller.dispose();
      mode.dispose();
    });

    test(
      'FoldingRangeService returns sorted JSON folding ranges with kinds',
      () async {
        final FoldingRangeService folding = FoldingRangeService();
        final JsonLanguageMode mode = JsonLanguageMode(
          markers: MarkerService(),
        );
        mode.register(foldingRanges: folding);
        final MonacoEditorController controller = MonacoEditorController(
          text:
              '{\n'
              '  // #region R\n'
              '  "a": [\n'
              '    1\n'
              '  ]\n'
              '  // #endregion R\n'
              '}',
          languageId: 'json',
        );
        final List<MonacoFoldingRange> ranges = await folding
            .provideFoldingRanges(controller: controller);
        expect(foldingRangesToJson(ranges), <Map<String, dynamic>>[
          <String, dynamic>{'startLine': 1, 'endLine': 6, 'kind': null},
          <String, dynamic>{'startLine': 2, 'endLine': 6, 'kind': 'region'},
          <String, dynamic>{'startLine': 3, 'endLine': 4, 'kind': null},
        ]);
        controller.dispose();
        mode.dispose();
      },
    );

    test('SelectionRangeService returns a containment chain', () async {
      final SelectionRangeService selection = SelectionRangeService();
      final JsonLanguageMode mode = JsonLanguageMode(markers: MarkerService());
      mode.register(selectionRanges: selection);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": 1}',
        languageId: 'json',
      );
      final List<List<Range>> chains = await selection.provideSelectionRanges(
        controller: controller,
        positions: const <Position>[Position(1, 7)],
      );
      expect(chains.single, <Range>[
        Range(1, 7, 1, 8),
        Range(1, 2, 1, 8),
        Range(1, 1, 1, 9),
      ]);
      controller.dispose();
      mode.dispose();
    });

    test('formatting provider feeds editor.action.formatDocument', () async {
      final DocumentFormattingService formatting = DocumentFormattingService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(
          formattingOptions: JsonFormattingOptions(tabSize: 2),
        ),
        markers: MarkerService(),
      );
      mode.register(formatting: formatting);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a":1,"b":[2,3]}',
        languageId: 'json',
        formattingService: formatting,
      );
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(controller.value, '{\n  "a": 1,\n  "b": [\n    2,\n    3\n  ]\n}');
      controller.dispose();
      mode.dispose();
    });

    test('range formatting provider edits only the selected lines', () async {
      final DocumentRangeFormattingService rangeFormatting =
          DocumentRangeFormattingService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(
          formattingOptions: JsonFormattingOptions(tabSize: 2),
        ),
        markers: MarkerService(),
      );
      mode.register(rangeFormatting: rangeFormatting);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n"a":1,\n"b":{"c":2}\n}',
        languageId: 'json',
      );
      final List<MonacoTextEdit>? edits = await rangeFormatting
          .provideFormatting(controller: controller, range: Range(2, 1, 2, 7));
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      expect(edits!.single.newText, ' ');
      expect(edits.single.range, Range(2, 5, 2, 5));
      controller.dispose();
      mode.dispose();
    });

    test('DocumentColorService returns schema-matched colors', () async {
      final DocumentColorService colors = DocumentColorService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(
          schemas: <JsonSchemaAssociation>[_colorSchemaAssociation()],
          uri: 'file:///test.json',
        ),
        markers: MarkerService(),
      );
      mode.register(documentColors: colors);
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"c": "#fff"}',
        languageId: 'json',
      );
      final List<MonacoColorInformation> result = await colors.provideColors(
        controller: controller,
      );
      expect(result, hasLength(1));
      expect(result.single.color.argb, 0xFFFFFFFF);
      expect(result.single.range, Range(1, 7, 1, 13));
      controller.dispose();
      mode.dispose();
    });
  });

  // ---------------------------------------------------------------------------
  // JSONC configuration / metadata.
  // ---------------------------------------------------------------------------
  group('JSONC configuration', () {
    test('jsonc preset selects jsonc metadata, defaults and marker owner', () {
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig.jsonc(),
        markers: MarkerService(),
      );
      expect(mode.languageId, 'jsonc');
      expect(mode.definition, same(jsoncLanguage));
      expect(mode.languageConfiguration, same(jsoncLanguage.configuration));
      expect(mode.diagnosticsOptions, same(JsonDiagnosticsOptions.jsonc));
      expect(mode.markerOwner, 'builtin:jsonc');
      expect(mode.handlesLanguageId('jsonc'), isTrue);
      expect(mode.handlesLanguageId('json'), isFalse);
      // JSON mode uses the json metadata/diagnostics defaults.
      final JsonLanguageMode jsonMode = JsonLanguageMode(
        markers: MarkerService(),
      );
      expect(jsonMode.definition, same(jsonLanguage));
      expect(jsonMode.diagnosticsOptions, same(JsonDiagnosticsOptions.json));
      expect(jsonMode.markerOwner, 'builtin:json');
      jsonMode.dispose();
      mode.dispose();
    });

    test(
      'jsonc ignores comments and warns on trailing commas; json errors',
      () async {
        const String text = '// note\n{"a": 1,}';
        final MarkerService markers = MarkerService();
        final JsonLanguageMode jsoncMode = JsonLanguageMode(
          config: const JsonLanguageModeConfig.jsonc(),
          markers: markers,
        );
        final JsonLanguageMode jsonMode = JsonLanguageMode(markers: markers);
        final Document jsoncDoc = Document.create(text);
        final Document jsonDoc = Document.create(text);

        final List<JsonDiagnostic> jsoncDiagnostics = await jsoncMode.validate(
          jsoncDoc,
        );
        expect(jsoncDiagnostics, hasLength(1));
        final JsonDiagnostic trailing = jsoncDiagnostics.single;
        expect(trailing.message, 'Trailing comma');
        expect(trailing.severity, MarkerSeverity.warning);
        expect(trailing.code, JsonErrorCode.trailingComma);
        expect(trailing.source, 'jsonc');
        expect(trailing.range, Range(2, 8, 2, 9));

        final List<JsonDiagnostic> jsonDiagnostics = await jsonMode.validate(
          jsonDoc,
        );
        expect(jsonDiagnostics, hasLength(2));
        // Parser (syntax) diagnostics come first, then comment errors (upstream
        // order in `doValidation`).
        expect(jsonDiagnostics[0].message, 'Trailing comma');
        expect(jsonDiagnostics[0].severity, MarkerSeverity.error);
        expect(jsonDiagnostics[0].code, JsonErrorCode.trailingComma);
        expect(jsonDiagnostics[0].source, 'json');
        expect(jsonDiagnostics[0].range, Range(2, 8, 2, 9));
        expect(
          jsonDiagnostics[1].message,
          'Comments are not permitted in JSON.',
        );
        expect(jsonDiagnostics[1].severity, MarkerSeverity.error);
        expect(jsonDiagnostics[1].code, JsonErrorCode.commentNotPermitted);
        expect(jsonDiagnostics[1].source, isNull);

        // Markers land under the language-specific owner; JSONC keeps only the
        // warning, JSON keeps both errors.
        final JsonDiagnosticsPublishResult jsoncPublished = await jsoncMode
            .publishDiagnostics(jsoncDoc);
        expect(jsoncPublished.published, isTrue);
        expect(jsoncPublished.markers, hasLength(1));
        expect(jsoncPublished.markers.single.source, 'jsonc');
        expect(jsoncPublished.markers.single.severity, MarkerSeverity.warning);
        expect(
          markers.markersFor(jsoncDoc, owner: 'builtin:jsonc'),
          hasLength(1),
        );
        expect(markers.markersFor(jsoncDoc, owner: 'builtin:json'), isEmpty);

        final JsonDiagnosticsPublishResult jsonPublished = await jsonMode
            .publishDiagnostics(jsonDoc);
        expect(jsonPublished.published, isTrue);
        expect(jsonPublished.markers, hasLength(2));
        expect(jsonPublished.markers.map((MarkerData m) => m.code), <String?>[
          '519',
          '521',
        ]);
        expect(jsonPublished.markers.map((MarkerData m) => m.source), <String?>[
          'json',
          null,
        ]);
        expect(
          markers.markersFor(jsonDoc, owner: 'builtin:json'),
          hasLength(2),
        );

        jsonMode.dispose();
        jsoncMode.dispose();
      },
    );

    test(
      'registerLanguageConfiguration wraps registerJsonLanguageConfigurations',
      () {
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig.jsonc(),
          markers: MarkerService(),
        );
        final LanguageConfigurationRegistry registry =
            LanguageConfigurationRegistry();
        mode.registerLanguageConfiguration(registry);
        expect(registry.get('json'), same(jsonLanguageConfiguration));
        expect(registry.get('jsonc'), same(jsoncLanguage.configuration));
        expect(registry.languageIds.toSet(), <String>{'json', 'jsonc'});

        final LanguageConfigurationRegistry jsonOnly =
            LanguageConfigurationRegistry();
        mode.registerLanguageConfiguration(jsonOnly, includeJsonc: false);
        expect(jsonOnly.get('json'), same(jsonLanguageConfiguration));
        expect(jsonOnly.get('jsonc'), isNull);
        expect(jsonOnly.languageIds.toSet(), <String>{'json'});

        // The mode's own configuration matches what was registered.
        expect(mode.languageConfiguration, same(registry.get('jsonc')));
        mode.dispose();
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Mode configuration / injected service rules.
  // ---------------------------------------------------------------------------
  group('mode configuration', () {
    test(
      'config formatting options override injected service defaults',
      () async {
        final JsonLanguageService service = JsonLanguageService(
          formattingOptions: const JsonFormattingOptions(tabSize: 4),
        );
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(
            formattingOptions: JsonFormattingOptions(tabSize: 2),
          ),
          service: service,
          markers: MarkerService(),
        );
        expect(mode.service, same(service));
        expect(mode.formattingOptions.tabSize, 2);
        final Document model = Document.create('{"a":1}');
        final List<JsonTextEdit> edits = await mode.format(model);
        expect(JsonFormatter.applyEdits('{"a":1}', edits), '{\n  "a": 1\n}');
        // The injected service keeps its own defaults untouched.
        expect(service.formattingOptions.tabSize, 4);
        mode.dispose();
      },
    );

    test(
      'null config options fall back to injected service defaults',
      () async {
        final JsonLanguageService service = JsonLanguageService(
          formattingOptions: const JsonFormattingOptions(tabSize: 2),
        );
        final JsonLanguageMode mode = JsonLanguageMode(
          service: service,
          markers: MarkerService(),
        );
        expect(mode.formattingOptions.tabSize, 2);
        final Document model = Document.create('{"a":1}');
        final List<JsonTextEdit> edits = await mode.format(model);
        expect(JsonFormatter.applyEdits('{"a":1}', edits), '{\n  "a": 1\n}');
        mode.dispose();
      },
    );

    test('injected jsonc service requires a jsonc config', () {
      final JsonLanguageService jsoncService = JsonLanguageService(
        languageId: 'jsonc',
      );
      expect(
        () => JsonLanguageMode(service: jsoncService, markers: MarkerService()),
        throwsArgumentError,
      );
      final JsonLanguageMode mode = JsonLanguageMode(
        config: const JsonLanguageModeConfig.jsonc(),
        service: jsoncService,
        markers: MarkerService(),
      );
      expect(mode.languageId, 'jsonc');
      expect(mode.definition, same(jsoncLanguage));
      expect(mode.diagnosticsOptions, same(JsonDiagnosticsOptions.jsonc));
      expect(mode.markerOwner, 'builtin:jsonc');
      mode.dispose();
    });

    test('config schemas cannot be combined with an injected service', () {
      expect(
        () => JsonLanguageMode(
          config: const JsonLanguageModeConfig(
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(uri: 'http://example.com/s.json'),
            ],
          ),
          service: JsonLanguageService(),
          markers: MarkerService(),
        ),
        throwsArgumentError,
      );
    });

    test(
      'symbol/folding limits from config apply to providers and direct API',
      () async {
        final JsonLanguageMode mode = JsonLanguageMode(
          config: const JsonLanguageModeConfig(
            symbolResultLimit: 1,
            foldingRangeLimit: 1,
          ),
          markers: MarkerService(),
        );
        final Document symbolsDoc = Document.create('{"a": 1, "b": 2}');
        final List<DocumentSymbol>? providerSymbols = await mode
            .documentSymbolProvider
            .provideDocumentSymbols(symbolsDoc, activeToken());
        expect(providerSymbols!.map((DocumentSymbol s) => s.name), <String>[
          'a',
        ]);
        expect(
          (await mode.documentSymbols(symbolsDoc))
              .map((JsonDocumentSymbol s) => s.name),
          <String>['a'],
        );

        final Document foldingDoc = Document.create(
          '{\n  "a": [\n    1\n  ],\n  "b": {\n    "c": 2\n  }\n}',
        );
        final List<MonacoFoldingRange>? providerFolding = await mode
            .foldingRangeProvider
            .provideFoldingRanges(foldingDoc, activeToken());
        expect(providerFolding, hasLength(1));
        expect(providerFolding!.single.startLine, 1);
        expect(await mode.foldingRanges(foldingDoc), hasLength(1));
        mode.dispose();
      },
    );

    test(
      'uriResolver resolves colors when no fixed uri is configured',
      () async {
        final JsonLanguageMode mode = JsonLanguageMode(
          config: JsonLanguageModeConfig(
            schemas: <JsonSchemaAssociation>[_colorSchemaAssociation()],
            uriResolver: (Document model) => 'file:///resolved.json',
          ),
          markers: MarkerService(),
        );
        final Document model = Document.create('{"c": "#123456"}');
        final List<MonacoColorInformation>? providerColors = await mode
            .documentColorProvider
            .provideDocumentColors(model, activeToken());
        expect(providerColors, hasLength(1));
        expect(providerColors!.single.color.argb, 0xFF123456);
        expect(providerColors.single.range, Range(1, 7, 1, 16));
        final List<JsonColorInformation> direct = await mode.documentColors(
          model,
        );
        expect(direct, hasLength(1));
        expect(jsonToMonacoColor(direct.single.color).argb, 0xFF123456);
        // An explicit URI argument overrides the resolver for the direct API.
        expect(
          await mode.documentColors(model, uri: 'file:///other.txt'),
          isEmpty,
        );
        mode.dispose();
      },
    );
  });

  // Upstream `json` / `jsonc` are served by the builtin
  // `json-language-features` extension, whose document selectors are stamped
  // `isBuiltin: true` by the extension host (`extHostTypeConverters.ts:190-206`,
  // `extHostLanguageFeatures.ts:2243-2245`; `isBuiltin` is set from
  // `IExtensionDescription.isBuiltin` in
  // `extensionsScannerService.ts:725`). Equal-priority non-builtin providers
  // sort ahead of builtin ones (`languageFeatureRegistry.ts:217-223`).
  group('builtin registration', () {
    test('JSON and JSONC register every provider as builtin by default', () {
      final DocumentSymbolService documentSymbols = DocumentSymbolService();
      final FoldingRangeService foldingRanges = FoldingRangeService();
      final DocumentFormattingService formatting = DocumentFormattingService();
      final DocumentRangeFormattingService rangeFormatting =
          DocumentRangeFormattingService();
      final SelectionRangeService selectionRanges = SelectionRangeService();
      final DocumentColorService documentColors = DocumentColorService();
      final CompletionService completion = CompletionService();
      final HoverService hover = HoverService();
      final MarkerService markers = MarkerService();
      final JsonLanguageMode jsonMode = JsonLanguageMode(markers: markers);
      final JsonLanguageMode jsoncMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig.jsonc(),
        markers: markers,
      );
      addTearDown(jsonMode.dispose);
      addTearDown(jsoncMode.dispose);

      expect(const JsonLanguageModeConfig().isBuiltin, isTrue);
      expect(const JsonLanguageModeConfig.jsonc().isBuiltin, isTrue);
      expect(jsonMode.config.isBuiltin, isTrue);
      expect(jsoncMode.config.isBuiltin, isTrue);

      for (final JsonLanguageMode mode in <JsonLanguageMode>[
        jsonMode,
        jsoncMode,
      ]) {
        mode.register(
          documentSymbols: documentSymbols,
          foldingRanges: foldingRanges,
          formatting: formatting,
          rangeFormatting: rangeFormatting,
          selectionRanges: selectionRanges,
          documentColors: documentColors,
          completion: completion,
          hover: hover,
        );
      }

      for (final String languageId in <String>['json', 'jsonc']) {
        final JsonLanguageMode mode = languageId == 'json'
            ? jsonMode
            : jsoncMode;
        expect(
          documentSymbols.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          documentSymbols.registry
              .orderedEntriesFor(languageId)
              .single
              .provider,
          same(mode.documentSymbolProvider),
        );
        expect(
          foldingRanges.registry.orderedEntriesFor(languageId).single.isBuiltin,
          isTrue,
        );
        expect(
          formatting.registry.orderedEntriesFor(languageId).single.isBuiltin,
          isTrue,
        );
        expect(
          rangeFormatting.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          selectionRanges.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        expect(
          documentColors.registry
              .orderedEntriesFor(languageId)
              .single
              .isBuiltin,
          isTrue,
        );
        for (final LanguageFeatureEntry<CompletionProvider> entry
            in completion.registry.orderedEntriesFor(languageId)) {
          expect(entry.isBuiltin, isTrue);
          expect(entry.priority, 0);
        }
        for (final LanguageFeatureEntry<HoverProvider> entry
            in hover.registry.orderedEntriesFor(languageId)) {
          expect(entry.isBuiltin, isTrue);
          expect(entry.priority, 0);
        }
      }
    });

    test('equal-priority non-builtin providers sort ahead of builtin JSON '
        'providers regardless of registration time', () {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode builtinMode = JsonLanguageMode(markers: markers);
      final JsonLanguageMode nonBuiltinMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(isBuiltin: false),
        markers: markers,
      );
      addTearDown(builtinMode.dispose);
      addTearDown(nonBuiltinMode.dispose);

      // Non-builtin registered first, builtin registered later: without the
      // builtin flag the later registration would sort first.
      final DocumentSymbolService nonBuiltinFirst = DocumentSymbolService();
      nonBuiltinMode.register(documentSymbols: nonBuiltinFirst);
      builtinMode.register(documentSymbols: nonBuiltinFirst);
      expect(
        nonBuiltinFirst.registry.providersFor('json'),
        <DocumentSymbolProvider>[
          nonBuiltinMode.documentSymbolProvider,
          builtinMode.documentSymbolProvider,
        ],
      );
      final List<LanguageFeatureEntry<DocumentSymbolProvider>> entries =
          nonBuiltinFirst.registry.orderedEntriesFor('json');
      expect(
        entries.map(
          (LanguageFeatureEntry<DocumentSymbolProvider> e) => e.isBuiltin,
        ),
        <bool>[false, true],
      );
      expect(
        entries.map(
          (LanguageFeatureEntry<DocumentSymbolProvider> e) => e.provider,
        ),
        <DocumentSymbolProvider>[
          nonBuiltinMode.documentSymbolProvider,
          builtinMode.documentSymbolProvider,
        ],
      );

      // Builtin registered first, non-builtin registered later: the
      // non-builtin provider still sorts first.
      final DocumentSymbolService builtinFirst = DocumentSymbolService();
      builtinMode.register(documentSymbols: builtinFirst);
      nonBuiltinMode.register(documentSymbols: builtinFirst);
      expect(
        builtinFirst.registry.providersFor('json'),
        <DocumentSymbolProvider>[
          nonBuiltinMode.documentSymbolProvider,
          builtinMode.documentSymbolProvider,
        ],
      );
      expect(
        builtinFirst.registry
            .orderedEntriesFor('json')
            .map(
              (LanguageFeatureEntry<DocumentSymbolProvider> e) => e.isBuiltin,
            ),
        <bool>[false, true],
      );

      // De-prioritisation is only a tie-break: a higher-priority builtin
      // provider still sorts ahead of a lower-priority non-builtin one.
      final DocumentSymbolService priorities = DocumentSymbolService();
      nonBuiltinMode.register(documentSymbols: priorities, priority: 0);
      builtinMode.register(documentSymbols: priorities, priority: 1);
      expect(priorities.registry.providersFor('json'), <DocumentSymbolProvider>[
        builtinMode.documentSymbolProvider,
        nonBuiltinMode.documentSymbolProvider,
      ]);
    });

    test('isBuiltin: false is the host-level opt-out for JSON and JSONC', () {
      final DocumentSymbolService symbols = DocumentSymbolService();
      final MarkerService markers = MarkerService();
      final JsonLanguageMode jsonMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig(isBuiltin: false),
        markers: markers,
      );
      final JsonLanguageMode jsoncMode = JsonLanguageMode(
        config: const JsonLanguageModeConfig.jsonc(isBuiltin: false),
        markers: markers,
      );
      addTearDown(jsonMode.dispose);
      addTearDown(jsoncMode.dispose);
      expect(jsonMode.config.isBuiltin, isFalse);
      expect(jsoncMode.config.isBuiltin, isFalse);

      jsonMode.register(documentSymbols: symbols);
      jsoncMode.register(documentSymbols: symbols);
      expect(
        symbols.registry.orderedEntriesFor('json').single.isBuiltin,
        isFalse,
      );
      expect(
        symbols.registry.orderedEntriesFor('jsonc').single.isBuiltin,
        isFalse,
      );
    });
  });
}
