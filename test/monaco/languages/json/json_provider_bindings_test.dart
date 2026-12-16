// Adapter tests: JSON language core results bound to the existing provider
// interfaces and MarkerService.
//
// These tests exercise the real services (`DocumentSymbolService`,
// `FoldingRangeService`, `DocumentFormattingService`,
// `DocumentRangeFormattingService`, `SelectionRangeService`,
// `DocumentColorService`) and the controller's format commands, proving the
// pure JSON core can be registered without changing the existing services.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CancellationToken _activeToken() => CancellationTokenSource().token;

void main() {
  final JsonLanguageService service = JsonLanguageService();
  final CancellationToken token = _activeToken();

  group('conversion helpers', () {
    test('JsonDocumentSymbol -> DocumentSymbol keeps hierarchy, kind and ranges',
        () {
      final JsonDocumentSymbol source = service
          .documentSymbols('{"outer": {"inner": [1, 2]}}')
          .single;
      final DocumentSymbol symbol = jsonToDocumentSymbol(source);
      expect(symbol.name, 'outer');
      expect(symbol.detail, isNull);
      expect(symbol.kind, 'module');
      expect(symbol.range, source.range);
      expect(symbol.selectionRange, source.selectionRange);
      expect(symbol.children, hasLength(1));
      expect(symbol.children.single.name, 'inner');
      expect(symbol.children.single.kind, 'array');
      expect(symbol.children.single.children.map((DocumentSymbol s) => s.name),
          <String>['0', '1']);
      // Primitive symbol kind names are the upstream SymbolKind names.
      expect(
        service
            .documentSymbols('{"s":"x","n":1,"b":true,"z":null}')
            .map((JsonDocumentSymbol s) => jsonToDocumentSymbol(s).kind),
        <String>['string', 'number', 'boolean', 'variable'],
      );
    });

    test('JsonFoldingRange -> MonacoFoldingRange maps only comment/region kinds',
        () {
      const JsonFoldingRange object = JsonFoldingRange(
        startLine: 1,
        endLine: 3,
        kind: JsonFoldingRangeKind.object,
      );
      const JsonFoldingRange array = JsonFoldingRange(
        startLine: 2,
        endLine: 4,
        kind: JsonFoldingRangeKind.array,
      );
      const JsonFoldingRange comment = JsonFoldingRange(
        startLine: 1,
        endLine: 2,
        kind: JsonFoldingRangeKind.comment,
      );
      const JsonFoldingRange region = JsonFoldingRange(
        startLine: 1,
        endLine: 5,
        kind: JsonFoldingRangeKind.region,
      );
      expect(jsonToMonacoFoldingRange(object).kind, isNull);
      expect(jsonToMonacoFoldingRange(array).kind, isNull);
      expect(
        jsonToMonacoFoldingRange(comment).kind,
        FoldingRangeKind.comment,
      );
      expect(jsonToMonacoFoldingRange(region).kind, FoldingRangeKind.region);
      final MonacoFoldingRange range = jsonToMonacoFoldingRange(region);
      expect(range.startLine, 1);
      expect(range.endLine, 5);
    });

    test('JsonTextEdit -> MonacoTextEdit', () {
      final MonacoTextEdit edit = jsonToMonacoTextEdit(
        JsonTextEdit(range: Range(1, 2, 1, 3), newText: ' '),
      );
      expect(edit.range, Range(1, 2, 1, 3));
      expect(edit.newText, ' ');
    });

    test('JsonColor -> MonacoColor converts 0..1 channels to 8-bit ARGB', () {
      final JsonColor color = JsonDocumentColors.colorFromHex('#11223344')!;
      final MonacoColor monaco = jsonToMonacoColor(color);
      expect(monaco.argb, 0x44112233);
      expect(monaco.red, 0x11);
      expect(monaco.green, 0x22);
      expect(monaco.blue, 0x33);
      expect(monaco.alpha, 0x44);
      final MonacoColor opaque =
          jsonToMonacoColor(JsonDocumentColors.colorFromHex('#abc')!);
      expect(opaque.argb, 0xFFAABBCC);
    });
  });

  group('DocumentSymbolProvider', () {
    test('provides DocumentSymbols through DocumentSymbolService', () async {
      final DocumentSymbolService symbols = DocumentSymbolService();
      symbols.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonDocumentSymbolProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a": {"b": 1}}',
        languageId: 'json',
      );
      final List<DocumentSymbol> result =
          await symbols.provideSymbols(controller: controller);
      expect(result, hasLength(1));
      expect(result.single.name, 'a');
      expect(result.single.kind, 'module');
      expect(result.single.children.single.name, 'b');
      expect(result.single.children.single.kind, 'number');
      expect(result.single.children.single.detail, '1');
      controller.dispose();
    });

    test('respects cancellation and resultLimit', () async {
      final JsonDocumentSymbolProvider provider =
          JsonDocumentSymbolProvider(service, resultLimit: 1);
      final Document model = Document.create('{"a": 1, "b": 2}');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await provider.provideDocumentSymbols(model, source.token),
        isNull,
      );
      final List<DocumentSymbol>? limited =
          await provider.provideDocumentSymbols(model, token);
      expect(limited, hasLength(1));
      expect(limited!.single.name, 'a');
    });
  });

  group('FoldingRangeProvider', () {
    test('provides MonacoFoldingRanges through FoldingRangeService', () async {
      final FoldingRangeService folding = FoldingRangeService();
      folding.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonFoldingRangeProvider(service),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n'
            '  // #region R\n'
            '  "a": [\n'
            '    1\n'
            '  ]\n'
            '  // #endregion R\n'
            '}',
        languageId: 'json',
      );
      final List<MonacoFoldingRange> ranges =
          await folding.provideFoldingRanges(controller: controller);
      expect(ranges, hasLength(3));
      // FoldingRangeService sorts by start line (upstream collector order);
      // the provider itself emits inner-close first.
      expect(ranges[0].kind, isNull); // object
      expect(ranges[0].startLine, 1);
      expect(ranges[0].endLine, 6);
      expect(ranges[1].kind, FoldingRangeKind.region);
      expect(ranges[1].startLine, 2);
      expect(ranges[1].endLine, 6);
      expect(ranges[2].kind, isNull); // array
      expect(ranges[2].startLine, 3);
      expect(ranges[2].endLine, 4);
      controller.dispose();
    });

    test('comment folding maps to FoldingRangeKind.comment', () async {
      final JsonFoldingRangeProvider provider = JsonFoldingRangeProvider(service);
      final Document model = Document.create('{\n  /*\n   * c\n   */\n  "a": 1\n}');
      final List<MonacoFoldingRange>? ranges =
          await provider.provideFoldingRanges(model, token);
      expect(ranges!.first.kind, FoldingRangeKind.comment);
      expect(ranges.first.startLine, 2);
      expect(ranges.first.endLine, 4);
    });
  });

  group('formatting providers', () {
    test('DocumentFormattingProvider feeds the formatDocument command', () async {
      final JsonLanguageService formatted = JsonLanguageService(
        formattingOptions: const JsonFormattingOptions(tabSize: 2),
      );
      final DocumentFormattingService formatting = DocumentFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonFormattingProvider(formatted),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"a":1,"b":[2,3]}',
        languageId: 'json',
        formattingService: formatting,
      );
      expect(controller.executeCommand('editor.action.formatDocument'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.value,
        '{\n  "a": 1,\n  "b": [\n    2,\n    3\n  ]\n}',
      );
      controller.dispose();
    });

    test('DocumentRangeFormattingProvider only edits the selected lines',
        () async {
      final JsonLanguageService formatted = JsonLanguageService(
        formattingOptions: const JsonFormattingOptions(tabSize: 2),
      );
      final DocumentRangeFormattingService formatting =
          DocumentRangeFormattingService();
      formatting.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonRangeFormattingProvider(formatted),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{\n"a":1,\n"b":{"c":2}\n}',
        languageId: 'json',
      );
      final List<MonacoTextEdit>? edits = await formatting.provideFormatting(
        controller: controller,
        range: Range(2, 1, 2, 7),
      );
      expect(edits, isNotNull);
      expect(edits, hasLength(1));
      expect(edits!.single.newText, ' ');
      expect(edits.single.range, Range(2, 5, 2, 5));
      controller.dispose();
    });

    test('formatting provider respects cancellation', () async {
      final Document model = Document.create('{"a":1}');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await JsonFormattingProvider(service)
            .provideDocumentFormattingEdits(model, source.token),
        isNull,
      );
      expect(
        await JsonRangeFormattingProvider(service)
            .provideDocumentRangeFormattingEdits(
                model, Range(1, 1, 1, 2), source.token),
        isNull,
      );
    });
  });

  group('SelectionRangeProvider', () {
    test('returns chains innermost-first per position', () async {
      final JsonSelectionRangeProvider provider =
          JsonSelectionRangeProvider(service);
      final Document model = Document.create('{"a": 1}');
      final List<List<SelectionRange>>? ranges =
          await provider.provideSelectionRanges(
        model,
        const <Position>[Position(1, 7)],
        token,
      );
      expect(ranges, hasLength(1));
      expect(
        ranges!.single.map((SelectionRange r) => r.range).toList(),
        <Range>[
          Range(1, 7, 1, 8),
          Range(1, 2, 1, 8),
          Range(1, 2, 1, 8), // object content range equals property range
          Range(1, 1, 1, 9),
        ],
      );
    });

    test('SelectionRangeService filters duplicates and keeps containment chain',
        () async {
      final SelectionRangeService selection = SelectionRangeService();
      selection.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonSelectionRangeProvider(service),
      );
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
    });

    test('provider respects cancellation and empty positions', () async {
      final JsonSelectionRangeProvider provider =
          JsonSelectionRangeProvider(service);
      final Document model = Document.create('{"a": 1}');
      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await provider.provideSelectionRanges(
            model, const <Position>[Position(1, 7)], source.token),
        isNull,
      );
      expect(
        await provider.provideSelectionRanges(model, const <Position>[], token),
        isEmpty,
      );
    });
  });

  group('DocumentColorProvider', () {
    test('resolves colors via fileMatch URI through DocumentColorService',
        () async {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'c': <String, Object?>{'type': 'string', 'format': 'color'},
        },
      };
      final JsonLanguageService colored = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'http://example.com/schema.json',
            fileMatch: const <String>['*.json'],
            schema: schema,
          ),
        ],
      );
      final DocumentColorService colors = DocumentColorService();
      colors.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonDocumentColorProvider(
          colored,
          uriResolver: (Document model) => 'file:///test.json',
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"c": "#fff"}',
        languageId: 'json',
      );
      final List<MonacoColorInformation> result =
          await colors.provideColors(controller: controller);
      expect(result, hasLength(1));
      expect(result.single.color.argb, 0xFFFFFFFF);
      expect(result.single.range, Range(1, 7, 1, 13));
      controller.dispose();
    });

    test('fixed uri/base and cancellation behave', () async {
      final JsonLanguageService colored = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'http://example.com/schema.json',
            fileMatch: const <String>['*.json'],
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'c': <String, Object?>{'type': 'string', 'format': 'color'},
              },
            },
          ),
        ],
      );
      final Document model = Document.create('{"c": "#11223344"}');
      final JsonDocumentColorProvider provider = JsonDocumentColorProvider(
        colored,
        uri: 'file:///test.json',
      );
      final List<MonacoColorInformation>? colors =
          await provider.provideDocumentColors(model, token);
      expect(colors!.single.color.argb, 0x44112233);

      // Without a URI (and no $schema) fileMatch cannot resolve.
      final List<MonacoColorInformation>? noUri =
          await JsonDocumentColorProvider(colored)
              .provideDocumentColors(model, token);
      expect(noUri, isEmpty);

      final CancellationTokenSource source = CancellationTokenSource()..cancel();
      expect(
        await provider.provideDocumentColors(model, source.token),
        isNull,
      );
    });
  });

  group('JsonDiagnosticsPublisher', () {
    test('publishes markers under builtin:json and clears when valid', () {
      final MarkerService markers = MarkerService();
      final JsonDiagnosticsPublisher publisher = JsonDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      final Document model = Document.create('{"a": 1,}');

      final List<MarkerData> data = publisher.validate(model);
      expect(data, hasLength(1));
      expect(data.single.message, 'Trailing comma');
      expect(data.single.code, '519');
      expect(data.single.source, 'json');
      expect(data.single.severity, MarkerSeverity.error);
      expect(data.single.range, Range(1, 8, 1, 9));
      expect(
        markers.markersFor(model, owner: 'builtin:json'),
        hasLength(1),
      );
      expect(markers.ownersFor(model), contains('builtin:json'));

      // Fix the document (remove the trailing comma); markers are replaced
      // and the owner is removed when the list becomes empty.
      model.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(1, 8, 1, 9),
          '',
          false,
          false,
          false,
        ),
      ]);
      expect(publisher.validate(model), isEmpty);
      expect(markers.markersFor(model), isEmpty);
      expect(markers.ownersFor(model), isEmpty);
    });

    test('jsonc publisher uses defaults and builtin:jsonc owner', () {
      final MarkerService markers = MarkerService();
      final JsonDiagnosticsPublisher publisher = JsonDiagnosticsPublisher(
        service: JsonLanguageService(languageId: 'jsonc'),
        markers: markers,
      );
      expect(publisher.owner, 'builtin:jsonc');
      final Document model = Document.create('{"a": 1,}');
      final List<MarkerData> data = publisher.validate(model);
      expect(data.single.severity, MarkerSeverity.warning);
      expect(data.single.source, 'jsonc');
      expect(data.single.code, '519');

      publisher.clear(model);
      expect(markers.markersFor(model), isEmpty);
    });

    test('comment diagnostics have no source in markers, syntax ones carry it',
        () {
      final MarkerService markers = MarkerService();
      final JsonDiagnosticsPublisher publisher = JsonDiagnosticsPublisher(
        service: service,
        markers: markers,
        owner: 'custom:json',
      );
      final Document model = Document.create('// c\n{"a": }');
      final List<MarkerData> data = publisher.validate(model);
      expect(publisher.owner, 'custom:json');
      expect(data.map((MarkerData m) => m.source), <String?>['json', null]);
      expect(data.map((MarkerData m) => m.code), <String?>['516', '521']);
      expect(
        markers.markersFor(model, owner: 'custom:json'),
        hasLength(2),
      );
    });
  });
}
