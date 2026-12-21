// Provider bindings, executor and JsonLanguageMode integration for the JSON
// completion/hover slice.
//
// Covers:
//   * raw snippet templates + `CompletionItemInsertTextRule.insertAsSnippet`
//     in the JsonCompletionItem adapter (the legacy `jsonSnippetToPlainText`
//     helper is tested separately) and Hover adapters;
//   * JsonCompletionProvider / JsonHoverProvider through CompletionService /
//     HoverService and direct provider calls (trigger characters, cancellation,
//     staleness, uriResolver);
//   * JsonLanguageMode.complete / hover request methods, per-call extension
//     switches, config switches, register(...) into the existing feature
//     services, JSONC preset and executor request payloads;
//   * SynchronousJsonLanguageExecutor / JsonLanguageExecutorRunner handling of
//     JsonCompletionRequest and JsonHoverRequest.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _testUri = 'file:///test.json';

CancellationToken _activeToken() => CancellationTokenSource().token;

/// Replaces the whole document text through a normal edit (bumps the version).
void _replaceText(Document model, String text) {
  model.applyEdits(<ValidAnnotatedEditOperation>[
    ValidAnnotatedEditOperation(
      null,
      model.getFullModelRange(),
      text,
      false,
      false,
      false,
    ),
  ]);
}

Map<String, Object?> _demoSchema() {
  return <String, Object?>{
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
      'role': <String, Object?>{
        'type': 'string',
        'enum': <String>['admin', 'user'],
        'enumDescriptions': <String>['Administrator', 'Regular user'],
      },
      'tags': <String, Object?>{
        'type': 'array',
        'items': <String, Object?>{'type': 'string'},
      },
    },
    'required': <String>['name', 'age'],
  };
}

List<JsonSchemaAssociation> _demoAssociations({
  List<String> fileMatch = const <String>['*.json'],
}) {
  return <JsonSchemaAssociation>[
    JsonSchemaAssociation(
      uri: 'http://example.com/schema.json',
      fileMatch: fileMatch,
      schema: _demoSchema(),
    ),
  ];
}

JsonLanguageService _demoService({
  List<String> fileMatch = const <String>['*.json'],
}) {
  return JsonLanguageService(schemas: _demoAssociations(fileMatch: fileMatch));
}

JsonLanguageMode _demoMode({
  JsonLanguageModeConfig config = const JsonLanguageModeConfig(),
  JsonLanguageService? service,
  JsonLanguageExecutor? executor,
}) {
  return JsonLanguageMode(
    config: config,
    service: service,
    executor: executor,
    markers: MarkerService(),
  );
}

void main() {
  group('completion/hover adapters', () {
    test('jsonSnippetToPlainText expands placeholders and unescapes', () {
      expect(jsonSnippetToPlainText(r'$1'), '');
      expect(jsonSnippetToPlainText(r'${1:30}'), '30');
      expect(jsonSnippetToPlainText(r'${1:null}'), 'null');
      expect(jsonSnippetToPlainText(r'${1:fixed}'), 'fixed');
      expect(jsonSnippetToPlainText(r'"${1:demo}"'), '"demo"');
      expect(jsonSnippetToPlainText(r'{$1}'), '{}');
      expect(jsonSnippetToPlainText(r'[$1]'), '[]');
      expect(jsonSnippetToPlainText(r'"\$schema": $1'), '"\$schema": ');
      expect(jsonSnippetToPlainText('{\n\t"a": 1\n\\}'), '{\n\t"a": 1\n}');
      // Escaped dollar and brace become literals; nested defaults are kept.
      expect(jsonSnippetToPlainText(r'price \$5 \} ${1:ok}'), 'price \$5 } ok');
    });

    test(
      'JsonCompletionItem -> CompletionItem maps kind/text/range/required',
      () {
        final JsonLanguageService service = _demoService();
        final JsonCompletionList list = service.complete(
          '{\n  ""\n}',
          const Position(2, 4),
          uri: _testUri,
        );
        JsonCompletionItem find(String label) => list.items.firstWhere(
          (JsonCompletionItem item) => item.label == label,
        );

        final JsonCompletionItem rawName = find('name');
        expect(rawName.kind, JsonCompletionItemKind.property);
        expect(rawName.isRequired, isTrue);
        expect(rawName.insertText, r'"name": "${1:demo}"');
        final CompletionItem name = jsonCompletionItemToCompletionItem(rawName);
        expect(name.label, 'name');
        expect(name.kind, CompletionItemKind.property);
        // The raw snippet template is kept and the snippet rule is set; the
        // accept path expands it (Monaco's `CompletionAdapter` behavior).
        expect(name.insertText, r'"name": "${1:demo}"');
        expect(
          name.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(name.insertAsSnippet, isTrue);
        expect(name.range, Range(2, 3, 2, 5));
        expect(name.filterText, '"name"');
        expect(name.documentation, 'The name');
        expect(name.sortText, '0_name');

        final JsonCompletionItem rawAge = find('age');
        expect(rawAge.insertText, r'"age": ${1:30}');
        final CompletionItem age = jsonCompletionItemToCompletionItem(rawAge);
        expect(age.insertText, r'"age": ${1:30}');
        expect(
          age.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(age.sortText, '0_age');

        final JsonCompletionItem rawRole = find('role');
        final CompletionItem role = jsonCompletionItemToCompletionItem(rawRole);
        expect(role.insertText, r'"role": $1');
        expect(
          role.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(role.sortText, isNull);
        expect(role.detail, isNull);

        final JsonCompletionItem rawTags = find('tags');
        final CompletionItem tags = jsonCompletionItemToCompletionItem(rawTags);
        expect(tags.insertText, r'"tags": [$1]');
        expect(
          tags.insertTextRules,
          CompletionItemInsertTextRule.insertAsSnippet,
        );
        expect(tags.kind, CompletionItemKind.property);
      },
    );

    test(
      'labelDetails preferred over detail and mapped to CompletionItem.detail',
      () {
        final JsonCompletionItem item = JsonCompletionItem(
          label: '30',
          kind: JsonCompletionItemKind.value,
          insertText: '30',
          textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: '30'),
          labelDetails: const JsonCompletionLabelDetails(
            description: 'Default value',
          ),
          detail: 'fallback detail',
          documentation: const JsonMarkupContent.plainText('doc'),
          filterText: '30',
          isRequired: false,
        );
        final CompletionItem mapped = jsonCompletionItemToCompletionItem(item);
        expect(mapped.detail, 'Default value');
        expect(mapped.kind, CompletionItemKind.value);
        expect(mapped.documentation, 'doc');
        expect(mapped.sortText, isNull);
        expect(mapped.range, Range(1, 1, 1, 1));

        final JsonCompletionItem withoutLabelDetails = JsonCompletionItem(
          label: 'x',
          kind: JsonCompletionItemKind.value,
          insertText: 'x',
          textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: 'x'),
          detail: 'plain detail',
        );
        expect(
          jsonCompletionItemToCompletionItem(withoutLabelDetails).detail,
          'plain detail',
        );
      },
    );

    test('JsonHover -> MonacoHover carries markdown and range', () {
      final JsonLanguageService service = _demoService();
      final JsonHover hover = service.hover(
        '{"name": "x"}',
        const Position(1, 5),
        uri: _testUri,
      )!;
      final MonacoHover monaco = jsonHoverToMonacoHover(hover);
      expect(monaco.range, Range(1, 2, 1, 8));
      expect(monaco.contents, contains('The name'));
      expect(monaco.contents, contains('Type: `string`'));
      expect(monaco.contents, contains('Path: `\$.name`'));
    });

    test('no-schema hover converts AST details into markdown', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonHover hover = service.hover(
        '{"name": "x"}',
        const Position(1, 5),
      )!;
      final MonacoHover monaco = jsonHoverToMonacoHover(hover);
      expect(monaco.contents, startsWith('Property `name`'));
      expect(monaco.range, Range(1, 2, 1, 8));
    });
  });

  group('JsonCompletionProvider', () {
    test('registers Monaco JSON trigger characters', () {
      final JsonCompletionProvider provider = JsonCompletionProvider(
        _demoService(),
      );
      expect(provider, isA<CompletionTriggerCharacterProvider>());
      expect(provider.triggerCharacters, <String>{' ', ':', '"'});
      expect(provider.triggerCharacters, jsonCompletionTriggerCharacters);
    });

    test('provideCompletionItems returns adapted items and range', () async {
      final JsonCompletionProvider provider = JsonCompletionProvider(
        _demoService(),
        uri: _testUri,
      );
      final Document model = Document.create('{\n  ""\n}');
      final CompletionList? list = await provider.provideCompletionItems(
        model,
        const Position(2, 4),
        _activeToken(),
      );
      expect(list, isNotNull);
      expect(list!.items.map((CompletionItem item) => item.label), <String>[
        'name',
        'age',
        'role',
        'tags',
      ]);
      final CompletionItem name = list.items.first;
      expect(name.insertText, r'"name": "${1:demo}"');
      expect(
        name.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(name.range, Range(2, 3, 2, 5));
      expect(name.sortText, '0_name');
      expect(list.isIncomplete, isFalse);
    });

    test('uriResolver resolves fileMatch schemas', () async {
      final JsonCompletionProvider provider = JsonCompletionProvider(
        _demoService(),
        uriResolver: (Document model) => _testUri,
      );
      final CompletionList? list = await provider.provideCompletionItems(
        Document.create('{\n  ""\n}'),
        const Position(2, 4),
        _activeToken(),
      );
      expect(
        list!.items.map((CompletionItem item) => item.label),
        contains('name'),
      );
    });

    test('respects cancellation and returns null', () async {
      final JsonCompletionProvider provider = JsonCompletionProvider(
        _demoService(),
        uri: _testUri,
      );
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      expect(
        await provider.provideCompletionItems(
          Document.create('{"a": 1}'),
          const Position(1, 7),
          source.token,
        ),
        isNull,
      );
    });

    test(
      'throws JsonRequestStaleException when the document changes',
      () async {
        final JsonLanguageService service = _demoService();
        final Document model = Document.create('{"name": "x"}');
        final JsonCompletionProvider provider = JsonCompletionProvider(
          service,
          uri: _testUri,
          executor: CallbackJsonLanguageExecutor((
            JsonLanguageRequest<Object?> request,
            CancellationToken? token,
          ) async {
            final JsonCompletionRequest completion =
                request as JsonCompletionRequest;
            final JsonCompletionList result = service.complete(
              completion.text,
              completion.position,
              uri: completion.uri,
            );
            _replaceText(model, '{"name": "changed"}');
            return result;
          }),
        );
        await expectLater(
          provider.provideCompletionItems(
            model,
            const Position(1, 5),
            _activeToken(),
          ),
          throwsA(isA<JsonRequestStaleException>()),
        );
      },
    );

    test('works through CompletionService on a controller', () async {
      final CompletionService completion = CompletionService();
      final JsonCompletionProvider provider = JsonCompletionProvider(
        _demoService(),
        uriResolver: (Document model) => _testUri,
      );
      completion.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: provider,
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"name": "x"}',
        languageId: 'json',
      );
      final CompletionList? list = await completion.provideCompletions(
        controller: controller,
        position: const Position(1, 10), // value position of "name"
      );
      expect(list, isNotNull);
      expect(
        list!.items.map((CompletionItem item) => item.label),
        contains('"demo"'),
      );
      expect(
        completion.registry
            .providersFor('json')
            .whereType<CompletionTriggerCharacterProvider>()
            .single
            .triggerCharacters,
        <String>{' ', ':', '"'},
      );
      controller.dispose();
    });
  });

  group('JsonHoverProvider', () {
    test('provideHover returns markdown and range', () async {
      final JsonHoverProvider provider = JsonHoverProvider(
        _demoService(),
        uri: _testUri,
      );
      final MonacoHover? hover = await provider.provideHover(
        Document.create('{"name": "x"}'),
        const Position(1, 5),
        _activeToken(),
      );
      expect(hover, isNotNull);
      expect(hover!.range, Range(1, 2, 1, 8));
      expect(hover.contents, contains('The name'));
      expect(hover.contents, contains('Required: true'));
    });

    test(
      'returns null for whitespace/interior positions and cancellation',
      () async {
        final JsonHoverProvider provider = JsonHoverProvider(
          _demoService(),
          uri: _testUri,
        );
        expect(
          await provider.provideHover(
            Document.create('{\n  "name": "x",\n  \n}'),
            const Position(3, 3),
            _activeToken(),
          ),
          isNull,
        );
        final CancellationTokenSource source = CancellationTokenSource()
          ..cancel();
        expect(
          await provider.provideHover(
            Document.create('{"name": "x"}'),
            const Position(1, 5),
            source.token,
          ),
          isNull,
        );
      },
    );

    test(
      'throws JsonRequestStaleException when the document changes',
      () async {
        final JsonLanguageService service = _demoService();
        final Document model = Document.create('{"name": "x"}');
        final JsonHoverProvider provider = JsonHoverProvider(
          service,
          uri: _testUri,
          executor: CallbackJsonLanguageExecutor((
            JsonLanguageRequest<Object?> request,
            CancellationToken? token,
          ) async {
            final JsonHoverRequest hoverRequest = request as JsonHoverRequest;
            final JsonHover? result = service.hover(
              hoverRequest.text,
              hoverRequest.position,
              uri: hoverRequest.uri,
            );
            _replaceText(model, '{"name": "changed"}');
            return result;
          }),
        );
        await expectLater(
          provider.provideHover(model, const Position(1, 5), _activeToken()),
          throwsA(isA<JsonRequestStaleException>()),
        );
      },
    );

    test('works through HoverService on a controller', () async {
      final HoverService hoverService = HoverService();
      hoverService.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: JsonHoverProvider(
          _demoService(),
          uriResolver: (Document model) => _testUri,
        ),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: '{"name": "x"}',
        languageId: 'json',
      );
      final MonacoHover? hover = await hoverService.provideHover(
        controller: controller,
        position: const Position(1, 5),
      );
      expect(hover, isNotNull);
      expect(hover!.contents, contains('The name'));
      expect(hover.range, Range(1, 2, 1, 8));
      controller.dispose();
    });
  });

  group('JsonLanguageMode completion/hover', () {
    test('request methods return pure results with document URIs', () async {
      final JsonLanguageMode mode = _demoMode(
        config: JsonLanguageModeConfig(
          uri: _testUri,
          schemas: _demoAssociations(),
        ),
      );
      final JsonCompletionList completion = await mode.complete(
        Document.create('{\n  ""\n}'),
        const Position(2, 4),
      );
      expect(
        completion.items.map((JsonCompletionItem item) => item.label),
        <String>['name', 'age', 'role', 'tags'],
      );
      expect(completion.items.first.insertText, r'"name": "${1:demo}"');
      expect(completion.items.first.isRequired, isTrue);

      final JsonHover? hover = await mode.hover(
        Document.create('{"name": "x"}'),
        const Position(1, 5),
      );
      expect(hover, isNotNull);
      expect(hover!.description, 'The name');
      expect(hover.required, isTrue);
      expect(hover.path, <Object?>['name']);
      expect(hover.upstreamMarkdown, 'The name');
      mode.dispose();
    });

    test('config and per-call extension switches', () async {
      final JsonLanguageMode defaults = _demoMode(
        config: JsonLanguageModeConfig(uri: _testUri),
      );
      final Document valueDoc = Document.create('{"a": }');
      expect(
        (await defaults.complete(valueDoc, const Position(1, 7))).items,
        isNotEmpty,
      );
      expect(
        (await defaults.complete(
          valueDoc,
          const Position(1, 7),
          includeValueTemplates: false,
        )).items,
        isEmpty,
      );
      expect(
        (await defaults.complete(
          valueDoc,
          const Position(1, 7),
          includeColorHexTemplates: false,
        )).items.map((JsonCompletionItem item) => item.label),
        isNot(contains('"#RRGGBB"')),
      );

      final JsonLanguageMode noTemplates = _demoMode(
        config: const JsonLanguageModeConfig(
          uri: _testUri,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        ),
      );
      expect(
        (await noTemplates.complete(valueDoc, const Position(1, 7))).items,
        isEmpty,
      );
      final JsonCompletionList color = await noTemplates.complete(
        Document.create('{"color": }'),
        const Position(1, 11),
      );
      expect(color.items, isEmpty);
      // Per-call override re-enables the templates.
      final JsonCompletionList enabled = await noTemplates.complete(
        Document.create('{"color": }'),
        const Position(1, 11),
        includeValueTemplates: true,
        includeColorHexTemplates: true,
      );
      expect(
        enabled.items.map((JsonCompletionItem item) => item.label),
        contains('"#RRGGBB"'),
      );
      defaults.dispose();
      noTemplates.dispose();
    });

    test('per-call uri overrides the configured document URI', () async {
      final JsonLanguageMode mode = _demoMode(
        config: JsonLanguageModeConfig(
          uri: 'file:///other.txt',
          schemas: _demoAssociations(),
        ),
      );
      final Document keyDoc = Document.create('{\n  ""\n}');
      final JsonCompletionList withoutUri = await mode.complete(
        keyDoc,
        const Position(2, 4),
      );
      expect(
        withoutUri.items.map((JsonCompletionItem item) => item.label),
        <String>[r'$schema'],
      );
      final JsonCompletionList withUri = await mode.complete(
        keyDoc,
        const Position(2, 4),
        uri: _testUri,
      );
      expect(
        withUri.items.map((JsonCompletionItem item) => item.label),
        <String>['name', 'age', 'role', 'tags'],
      );

      final Document hoverDoc = Document.create('{"name": "x"}');
      final JsonHover? withoutSchema = await mode.hover(
        hoverDoc,
        const Position(1, 5),
      );
      expect(withoutSchema!.schemaPresent, isFalse);
      expect(withoutSchema.description, isNull);
      final JsonHover? withSchema = await mode.hover(
        hoverDoc,
        const Position(1, 5),
        uri: _testUri,
      );
      expect(withSchema!.schemaPresent, isTrue);
      expect(withSchema.description, 'The name');
      mode.dispose();
    });

    test('register(...) wires CompletionService and HoverService', () async {
      final JsonLanguageMode mode = _demoMode(
        config: JsonLanguageModeConfig(
          uriResolver: (Document model) => _testUri,
          schemas: _demoAssociations(),
        ),
      );
      final CompletionService completion = CompletionService();
      final HoverService hover = HoverService();
      final JsonLanguageModeRegistration registration = mode.register(
        completion: completion,
        hover: hover,
        priority: 5,
      );
      expect(registration.providerCount, 2);
      expect(mode.registrationCount, 1);
      expect(completion.registry.hasProvidersFor('json'), isTrue);
      expect(hover.registry.hasProvidersFor('json'), isTrue);

      final MonacoEditorController completionController =
          MonacoEditorController(text: '{\n  ""\n}', languageId: 'json');
      final CompletionList? list = await completion.provideCompletions(
        controller: completionController,
        position: const Position(2, 4),
      );
      // `provideSuggestionItems` sorts by (sortText, label, kind) upstream, so
      // the provider order is not preserved; look the item up instead.
      final CompletionItem nameItem = list!.items.firstWhere(
        (CompletionItem item) => item.label == 'name',
      );
      expect(nameItem.insertText, r'"name": "${1:demo}"');
      expect(
        nameItem.insertTextRules,
        CompletionItemInsertTextRule.insertAsSnippet,
      );
      expect(nameItem.sortText, '0_name');
      completionController.dispose();

      final MonacoEditorController hoverController = MonacoEditorController(
        text: '{"name": "x"}',
        languageId: 'json',
      );
      final MonacoHover? monacoHover = await hover.provideHover(
        controller: hoverController,
        position: const Position(1, 5),
      );
      expect(monacoHover, isNotNull);
      expect(monacoHover!.contents, contains('The name'));
      expect(monacoHover.range, Range(1, 2, 1, 8));
      hoverController.dispose();

      registration.dispose();
      expect(mode.registrationCount, 0);
      expect(completion.registry.hasProvidersFor('json'), isFalse);
      expect(hover.registry.hasProvidersFor('json'), isFalse);
      mode.dispose();
    });

    test(
      'JSONC preset: comments suppress completion, hover still works',
      () async {
        final JsonLanguageMode mode = JsonLanguageMode(
          config: JsonLanguageModeConfig.jsonc(
            uri: _testUri,
            schemas: _demoAssociations(),
          ),
          markers: MarkerService(),
        );
        expect(mode.languageId, 'jsonc');
        expect(mode.handlesLanguageId('jsonc'), isTrue);
        expect(mode.definition.id, 'jsonc');

        final JsonCompletionList inComment = await mode.complete(
          Document.create('{\n  // comment\n  "na": "x"\n}'),
          const Position(2, 8),
        );
        expect(inComment.items, isEmpty);

        final JsonCompletionList keys = await mode.complete(
          Document.create('{\n  // comment\n  ""\n}'),
          const Position(3, 4),
        );
        expect(
          keys.items.map((JsonCompletionItem item) => item.label),
          contains('name'),
        );

        final JsonHover? hover = await mode.hover(
          Document.create('{\n  // comment\n  "name": "x"\n}'),
          const Position(3, 5),
        );
        expect(hover, isNotNull);
        expect(hover!.description, 'The name');
        mode.dispose();
      },
    );

    test(
      'executor receives JsonCompletionRequest/JsonHoverRequest payloads',
      () async {
        final JsonLanguageService service = _demoService();
        final List<JsonLanguageRequest<Object?>> requests =
            <JsonLanguageRequest<Object?>>[];
        final JsonLanguageMode mode = _demoMode(
          service: service,
          config: const JsonLanguageModeConfig(uri: _testUri),
          executor: CallbackJsonLanguageExecutor((
            JsonLanguageRequest<Object?> request,
            CancellationToken? token,
          ) async {
            requests.add(request);
            if (request is JsonCompletionRequest) {
              return service.complete(
                request.text,
                request.position,
                uri: request.uri,
                includeValueTemplates: request.includeValueTemplates,
                includeColorHexTemplates: request.includeColorHexTemplates,
              );
            }
            if (request is JsonHoverRequest) {
              return service.hover(
                request.text,
                request.position,
                uri: request.uri,
              );
            }
            throw StateError('unexpected request ${request.runtimeType}');
          }),
        );
        final Document model = Document.create('{"name": "x"}');
        await mode.complete(model, const Position(1, 5));
        await mode.hover(model, const Position(1, 5));
        expect(requests, hasLength(2));
        final JsonCompletionRequest completion =
            requests[0] as JsonCompletionRequest;
        expect(completion.method, JsonLanguageMethod.completion);
        expect(completion.label, 'completion@json#v0');
        expect(completion.uri, _testUri);
        expect(completion.position, const Position(1, 5));
        expect(completion.includeValueTemplates, isTrue);
        expect(completion.includeColorHexTemplates, isTrue);
        final JsonHoverRequest hover = requests[1] as JsonHoverRequest;
        expect(hover.method, JsonLanguageMethod.hover);
        expect(hover.label, 'hover@json#v0');
        expect(hover.uri, _testUri);
        expect(hover.position, const Position(1, 5));
        mode.dispose();
      },
    );

    test('staleness and cancellation are surfaced by the mode', () async {
      final JsonLanguageService service = _demoService();
      final Document model = Document.create('{"name": "x"}');
      final JsonLanguageMode staleMode = _demoMode(
        service: service,
        config: const JsonLanguageModeConfig(uri: _testUri),
        executor: CallbackJsonLanguageExecutor((
          JsonLanguageRequest<Object?> request,
          CancellationToken? token,
        ) async {
          final JsonCompletionRequest completion =
              request as JsonCompletionRequest;
          final JsonCompletionList result = service.complete(
            completion.text,
            completion.position,
            uri: completion.uri,
          );
          _replaceText(model, '{"name": "changed"}');
          return result;
        }),
      );
      await expectLater(
        staleMode.complete(model, const Position(1, 5)),
        throwsA(isA<JsonRequestStaleException>()),
      );
      staleMode.dispose();

      final JsonLanguageMode cancelMode = _demoMode(
        service: service,
        config: const JsonLanguageModeConfig(uri: _testUri),
      );
      final CancellationTokenSource source = CancellationTokenSource()
        ..cancel();
      await expectLater(
        cancelMode.complete(
          Document.create('{"name": "x"}'),
          const Position(1, 5),
          token: source.token,
        ),
        throwsA(isA<JsonRequestCancelledException>()),
      );
      await expectLater(
        cancelMode.hover(
          Document.create('{"name": "x"}'),
          const Position(1, 5),
          token: source.token,
        ),
        throwsA(isA<JsonRequestCancelledException>()),
      );
      cancelMode.dispose();
    });

    test('disposed mode rejects register/requests', () async {
      final JsonLanguageMode mode = _demoMode(
        config: const JsonLanguageModeConfig(uri: _testUri),
      );
      mode.dispose();
      expect(mode.isDisposed, isTrue);
      expect(
        () => mode.register(completion: CompletionService()),
        throwsStateError,
      );
      // Request methods still run through the executor; their runner is not
      // bound to the mode's disposed flag.
      expect(
        (await mode.complete(
          Document.create('{}'),
          const Position(1, 2),
        )).items,
        isNotEmpty,
      );
    });
  });

  group('executor requests', () {
    test(
      'SynchronousJsonLanguageExecutor runs completion and hover requests',
      () async {
        final JsonLanguageService service = _demoService();
        final SynchronousJsonLanguageExecutor executor =
            SynchronousJsonLanguageExecutor(service);
        final JsonCompletionList completion = await executor.execute(
          const JsonCompletionRequest(
            languageId: 'json',
            text: '{"name": "x"}',
            documentVersion: 4,
            position: Position(1, 10),
            uri: _testUri,
          ),
        );
        expect(
          completion.items.map((JsonCompletionItem item) => item.label),
          <String>['"demo"'],
        );

        final JsonHover? hover = await executor.execute(
          const JsonHoverRequest(
            languageId: 'json',
            text: '{"name": "x"}',
            documentVersion: 4,
            position: Position(1, 5),
            uri: _testUri,
          ),
        );
        expect(hover, isNotNull);
        expect(hover!.description, 'The name');

        // No hover -> `null` result still satisfies `JsonHover?`.
        final JsonHover? none = await executor.execute(
          const JsonHoverRequest(
            languageId: 'json',
            text: '',
            documentVersion: 1,
            position: Position(1, 1),
          ),
        );
        expect(none, isNull);

        // Language mismatch is rejected like the other requests.
        await expectLater(
          executor.execute(
            const JsonHoverRequest(
              languageId: 'jsonc',
              text: '{}',
              documentVersion: 1,
              position: Position(1, 2),
            ),
          ),
          throwsA(isA<JsonLanguageMismatchException>()),
        );
      },
    );

    test('fromDocument captures text, version, position and uri', () {
      final Document model = Document.create('{"a": 1}');
      final JsonCompletionRequest completion =
          JsonCompletionRequest.fromDocument(
            model,
            languageId: 'json',
            position: const Position(1, 7),
            uri: _testUri,
            includeValueTemplates: false,
            includeColorHexTemplates: false,
          );
      expect(completion.method, JsonLanguageMethod.completion);
      expect(completion.text, '{"a": 1}');
      expect(completion.documentVersion, model.getVersionId());
      expect(completion.position, const Position(1, 7));
      expect(completion.uri, _testUri);
      expect(completion.includeValueTemplates, isFalse);
      expect(completion.includeColorHexTemplates, isFalse);

      final JsonHoverRequest hover = JsonHoverRequest.fromDocument(
        model,
        languageId: 'jsonc',
        position: const Position(1, 5),
        uri: _testUri,
      );
      expect(hover.method, JsonLanguageMethod.hover);
      expect(hover.languageId, 'jsonc');
      expect(hover.text, '{"a": 1}');
      expect(hover.documentVersion, model.getVersionId());
      expect(hover.position, const Position(1, 5));
      expect(hover.uri, _testUri);
    });
  });
}
