// Upstream reference tests for the JSON completion residual gaps.
//
// Expected values come from
// `reference/upstream_json_completion_residual_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` (the implementation
// behind Monaco's JSON worker) by
// `tools/capture_completion_hover.mjs`:
//
//   * `defaultSnippets`: root schema snippets, property value snippets (object,
//     array, scalar, `^` caret bodies, `bodyText`), array `items` snippets with
//     `arrayDepth` wrapping, documentation precedence, duplicate-label
//     merging, boundaries (no `defaultSnippets`, snippet without `body`) and
//     the single-body shortcut used when a property key is inserted;
//   * `resolve`: `doResolve` is captured per item; the reference stores the
//     item before and after. Monaco registers no completion contributions, so
//     every pair is identical and no documentation is added; two fixtures
//     register a test contribution to pin the documented extension point
//     (one resolves documentation, one defers by returning nothing);
//   * `commitCharacters`: upstream defines `propertyCommitCharacters` /
//     `valueCommitCharacters` but 5.3.11 hardcodes the collector flag off, so
//     the captured items never carry them (null). The same reference section
//     records the upstream source definitions and the hardcoded flag, which the
//     opt-in tests below pin.
//
// The pure completion computer runs with its documented extensions disabled
// (`includeValueTemplates: false`, `includeColorHexTemplates: false`) for
// strict upstream parity, as in `json_completion_hover_reference_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _residualReferencePath =
    'test/monaco/languages/json/reference/'
    'upstream_json_completion_residual_reference.json';

const String _testUri = 'file:///test.json';

CancellationToken _activeToken() => CancellationTokenSource().token;

Map<String, dynamic> _loadReference() {
  final File file = File(_residualReferencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<JsonSchemaAssociation> _associationsFromJson(List<dynamic> raw) {
  return <JsonSchemaAssociation>[
    for (final dynamic entry in raw)
      JsonSchemaAssociation(
        uri: (entry as Map<String, dynamic>)['uri'] as String,
        fileMatch: <String>[
          for (final dynamic pattern in entry['fileMatch'] as List<dynamic>)
            pattern as String,
        ],
        schema: entry['schema'] == null
            ? null
            : Map<String, Object?>.from(entry['schema'] as Map),
      ),
  ];
}

/// Serializes a pure item the same way the residual capture script does.
Map<String, dynamic> _itemToJson(JsonCompletionItem item) {
  return <String, dynamic>{
    'label': item.label,
    'kind': item.kind.name,
    'insertTextFormat': 'snippet',
    'insertText': item.insertText,
    'filterText': item.filterText,
    'sortText': item.sortText,
    'preselect': item.preselect,
    'detail': item.detail,
    'labelDetails': item.labelDetails == null
        ? null
        : <String, dynamic>{
            'description': item.labelDetails!.description,
            'detail': item.labelDetails!.detail,
          },
    'documentation': item.documentation == null
        ? null
        : <String, dynamic>{
            'kind': item.documentation!.kind.lspValue,
            'value': item.documentation!.value,
          },
    'textEdit': <String, dynamic>{
      'range': <int>[
        item.textEdit.range.startLineNumber,
        item.textEdit.range.startColumn,
        item.textEdit.range.endLineNumber,
        item.textEdit.range.endColumn,
      ],
      'newText': item.textEdit.newText,
    },
    'command': item.triggerSuggest
        ? <String, dynamic>{
            'title': 'Suggest',
            'command': 'editor.action.triggerSuggest',
          }
        : null,
    'commitCharacters': item.commitCharacters.isEmpty
        ? null
        : item.commitCharacters,
  };
}

/// Compares the fields captured from upstream against the Dart item.
///
/// Documentation is compared as `{kind, value}` (`JsonMarkupContent`); the
/// capture used ClientCapabilities.LATEST, so schema `markdownDescription`
/// items carry `kind: markdown` while plain strings carry `kind: plaintext`.
List<String> _diffItem(
  Map<String, dynamic> actual,
  Map<String, dynamic> expected,
) {
  final List<String> diffs = <String>[];
  void check(String field, Object? a, Object? e) {
    if (jsonEncode(a) != jsonEncode(e)) {
      diffs.add('$field: actual=${jsonEncode(a)} expected=${jsonEncode(e)}');
    }
  }

  for (final String field in <String>[
    'label',
    'kind',
    'insertTextFormat',
    'insertText',
    'filterText',
    'sortText',
    'preselect',
    'detail',
    'labelDetails',
    'textEdit',
    'command',
    'commitCharacters',
  ]) {
    check(field, actual[field], expected[field]);
  }
  check('documentation', actual['documentation'], expected['documentation']);
  return diffs;
}

JsonLanguageService _serviceFor(Map<String, dynamic> fixture) {
  return JsonLanguageService(
    languageId: fixture['languageId'] as String,
    schemas: _associationsFromJson(fixture['schemas'] as List<dynamic>),
  );
}

String _fixtureName(Map<String, dynamic> fixture) => fixture['name'] as String;

/// Dart equivalent of the capture script's completion contributions.
///
/// Upstream `doResolve` asks each contribution's `resolveCompletion(item)` for
/// a resolver; returning one wins and returning nothing defers. The synchronous
/// Dart contribution returns the resolved item directly (`null` = no resolver).
List<JsonCompletionResolveContribution> _contributionsFor(Object? name) {
  switch (name) {
    case null:
      return const <JsonCompletionResolveContribution>[];
    case 'addDocumentation':
      return <JsonCompletionResolveContribution>[
        (JsonCompletionItem item) => item.copyWith(
          documentation: const JsonMarkupContent.plainText(
            'Resolved documentation',
          ),
        ),
      ];
    case 'defer':
      return <JsonCompletionResolveContribution>[
        (JsonCompletionItem item) => null,
      ];
  }
  throw StateError('unknown reference contribution: $name');
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final Map<String, dynamic> meta = reference['meta'] as Map<String, dynamic>;
  final List<Map<String, dynamic>> snippetCases =
      (reference['defaultSnippets'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> resolveCases =
      (reference['resolve'] as List<dynamic>).cast<Map<String, dynamic>>();
  final Map<String, dynamic> commitCharacters =
      reference['commitCharacters'] as Map<String, dynamic>;
  final List<Map<String, dynamic>> commitCases =
      (commitCharacters['observations'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final Map<String, dynamic> commitSource =
      commitCharacters['source'] as Map<String, dynamic>;

  group('residual reference integrity', () {
    test('reference has the versioned residual sections', () {
      expect(meta['schema'], 'monaco-json-completion-residual-reference/v1');
      expect(
        meta['jsonLanguageServiceVersion'],
        '5.3.11',
        reason: 'the oracle package version must be pinned',
      );
      expect(snippetCases, isNotEmpty);
      expect(resolveCases, isNotEmpty);
      expect(commitCases, isNotEmpty);
      expect(commitSource['definitions'], isA<Map<String, dynamic>>());
    });

    test('defaultSnippets cases all pin the snippet item shape', () {
      final Set<String> names = <String>{
        for (final Map<String, dynamic> fixture in snippetCases)
          _fixtureName(fixture),
      };
      expect(names, hasLength(snippetCases.length));
      for (final Map<String, dynamic> fixture in snippetCases) {
        final List<dynamic> items =
            (fixture['result'] as Map<String, dynamic>)['items']
                as List<dynamic>;
        for (final dynamic item in items) {
          final Map<String, dynamic> itemJson = item as Map<String, dynamic>;
          expect(itemJson['insertTextFormat'], 'snippet');
          expect(itemJson['preselect'], isFalse);
          expect(itemJson['commitCharacters'], isNull);
        }
      }
    });
  });

  group('upstream defaultSnippets reference', () {
    for (final Map<String, dynamic> fixture in snippetCases) {
      test(_fixtureName(fixture), () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonCompletionList result = _serviceFor(fixture).complete(
          text,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        final Map<String, dynamic> expected =
            fixture['result'] as Map<String, dynamic>;
        final List<Map<String, dynamic>> expectedItems =
            (expected['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        final List<String> diffs = <String>[];
        if (result.isIncomplete != expected['isIncomplete']) {
          diffs.add(
            'isIncomplete: actual=${result.isIncomplete} '
            'expected=${expected['isIncomplete']}',
          );
        }
        if (result.items.length != expectedItems.length) {
          diffs.add(
            'item count: actual=${result.items.length} '
            'expected=${expectedItems.length}\n'
            '  actual labels: '
            '${result.items.map((JsonCompletionItem i) => i.label).toList()}\n'
            '  expected labels: '
            '${expectedItems.map((Map<String, dynamic> i) => i['label']).toList()}',
          );
        }
        final int count = result.items.length < expectedItems.length
            ? result.items.length
            : expectedItems.length;
        for (int i = 0; i < count; i++) {
          final List<String> itemDiffs = _diffItem(
            _itemToJson(result.items[i]),
            expectedItems[i],
          );
          if (itemDiffs.isNotEmpty) {
            diffs.add(
              'item[$i] ${expectedItems[i]['label']}: ${itemDiffs.join('; ')}',
            );
          }
        }
        expect(diffs, isEmpty, reason: diffs.join('\n'));
      });
    }
  });

  group('upstream completion resolve reference', () {
    for (final Map<String, dynamic> fixture in resolveCases) {
      test(_fixtureName(fixture), () {
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonLanguageService service = _serviceFor(fixture);
        final JsonCompletionList completed = service.complete(
          fixture['text'] as String,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        final List<Map<String, dynamic>> expectedItems =
            (fixture['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(
          completed.items.length,
          expectedItems.length,
          reason: 'resolve fixtures complete the items they resolve',
        );
        final List<String> diffs = <String>[];
        for (int i = 0; i < completed.items.length; i++) {
          final JsonCompletionItem item = completed.items[i];
          final List<JsonCompletionResolveContribution> contributions =
              _contributionsFor(fixture['contributions']);
          final JsonCompletionItem resolved = service.resolveCompletionItem(
            item,
            contributions: contributions,
          );
          final Map<String, dynamic> expectedItem =
              expectedItems[i]['item'] as Map<String, dynamic>;
          final Map<String, dynamic> expectedResolved =
              expectedItems[i]['resolved'] as Map<String, dynamic>;
          final List<String> beforeDiffs = _diffItem(
            _itemToJson(item),
            expectedItem,
          );
          if (beforeDiffs.isNotEmpty) {
            diffs.add('item[$i] ${item.label}: ${beforeDiffs.join('; ')}');
          }
          final List<String> afterDiffs = _diffItem(
            _itemToJson(resolved),
            expectedResolved,
          );
          if (afterDiffs.isNotEmpty) {
            diffs.add('resolved[$i] ${item.label}: ${afterDiffs.join('; ')}');
          }
          final bool actualChanged =
              jsonEncode(_itemToJson(item)) !=
              jsonEncode(_itemToJson(resolved));
          if (actualChanged != (expectedItems[i]['changed'] as bool)) {
            diffs.add(
              'resolved[$i] ${item.label}: changed=$actualChanged '
              'expected=${expectedItems[i]['changed']}',
            );
          }
        }
        expect(diffs, isEmpty, reason: diffs.join('\n'));
      });
    }

    test('resolve is the identity when no contributions are registered', () {
      final JsonCompletionItem item = JsonCompletionItem(
        label: 'x',
        kind: JsonCompletionItemKind.property,
        textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: r'"x": $1'),
        insertText: r'"x": $1',
        documentation: const JsonMarkupContent.plainText('doc'),
      );
      final JsonCompletionItem resolved = JsonCompletionComputer.resolve(item);
      expect(identical(resolved, item), isTrue);
    });

    test('resolve contributions run last-registered first', () {
      final JsonCompletionItem first = JsonCompletionItem(
        label: 'first',
        kind: JsonCompletionItemKind.value,
        textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: '1'),
        insertText: '1',
      );
      final JsonCompletionItem second = JsonCompletionItem(
        label: 'second',
        kind: JsonCompletionItemKind.value,
        textEdit: JsonTextEdit(range: Range(1, 1, 1, 1), newText: '2'),
        insertText: '2',
      );
      final JsonCompletionItem resolved = JsonCompletionComputer.resolve(
        JsonCompletionComputer.complete(
          text: '{"a": |}',
          position: const Position(1, 7),
        ).items.first,
        contributions: <JsonCompletionResolveContribution>[
          (JsonCompletionItem item) => first,
          (JsonCompletionItem item) => second,
        ],
      );
      expect(resolved.label, 'second');

      // A contribution that returns null defers to the earlier one.
      final JsonCompletionItem deferred = JsonCompletionComputer.resolve(
        first,
        contributions: <JsonCompletionResolveContribution>[
          (JsonCompletionItem item) => first,
          (JsonCompletionItem item) => null,
        ],
      );
      expect(deferred.label, 'first');
    });
  });

  group('upstream commitCharacters reference', () {
    test('upstream defines the commit characters but never emits them', () {
      final Map<String, dynamic> definitions =
          commitSource['definitions'] as Map<String, dynamic>;
      expect(definitions['property'], <String>[':']);
      expect(definitions['value'], <String>[',', '}', ']']);
      final Map<String, dynamic> application =
          commitSource['application'] as Map<String, dynamic>;
      expect(application['emitted'], isFalse);
      expect(
        (application['flagLine'] as Map<String, dynamic>)['text'],
        contains('supportsCommitCharacters = false'),
      );
      expect(jsonPropertyCommitCharacters, definitions['property']);
      expect(jsonValueCommitCharacters, definitions['value']);
    });

    for (final Map<String, dynamic> fixture in commitCases) {
      test(_fixtureName(fixture), () {
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        // Upstream never emits commit characters, even when the client advertises
        // `commitCharactersSupport`; the default port behavior matches that.
        final JsonCompletionList result = _serviceFor(fixture).complete(
          fixture['text'] as String,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        final List<Map<String, dynamic>> expectedItems =
            (fixture['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        final List<String> diffs = <String>[];
        if (result.items.length != expectedItems.length) {
          diffs.add(
            'item count: actual=${result.items.length} '
            'expected=${expectedItems.length}',
          );
        }
        final int count = result.items.length < expectedItems.length
            ? result.items.length
            : expectedItems.length;
        for (int i = 0; i < count; i++) {
          final List<String> itemDiffs = _diffItem(
            _itemToJson(result.items[i]),
            expectedItems[i],
          );
          if (itemDiffs.isNotEmpty) {
            diffs.add(
              'item[$i] ${expectedItems[i]['label']}: ${itemDiffs.join('; ')}',
            );
          }
          expect(
            result.items[i].commitCharacters,
            isEmpty,
            reason: 'upstream (and the default port) never emits them',
          );
        }
        expect(diffs, isEmpty, reason: diffs.join('\n'));
      });
    }
  });

  group('opt-in commit characters (upstream dormant definitions)', () {
    test('property items get ":" and value items get ",", "}", "]"', () {
      final List<JsonSchemaAssociation> schemas = _associationsFromJson(
        commitCases.first['schemas'] as List<dynamic>,
      );
      final JsonLanguageService service = JsonLanguageService(schemas: schemas);
      final JsonCompletionList keys = service.complete(
        '{"|',
        const Position(1, 3),
        uri: _testUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
        supportsCommitCharacters: true,
      );
      expect(keys.items, isNotEmpty);
      for (final JsonCompletionItem item in keys.items) {
        expect(
          item.commitCharacters,
          jsonPropertyCommitCharacters,
          reason: 'property item ${item.label}',
        );
      }

      final JsonCompletionList values = service.complete(
        '{"hero": |}',
        const Position(1, 10),
        uri: _testUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
        supportsCommitCharacters: true,
      );
      expect(values.items, isNotEmpty);
      for (final JsonCompletionItem item in values.items) {
        expect(
          item.commitCharacters,
          jsonValueCommitCharacters,
          reason: 'value item ${item.label}',
        );
      }
    });

    test('the default keeps upstream behavior (no commit characters)', () {
      final List<JsonSchemaAssociation> schemas = _associationsFromJson(
        commitCases.first['schemas'] as List<dynamic>,
      );
      final JsonLanguageService service = JsonLanguageService(schemas: schemas);
      final JsonCompletionList keys = service.complete(
        '{"|',
        const Position(1, 3),
        uri: _testUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      );
      expect(
        keys.items.every(
          (JsonCompletionItem item) => item.commitCharacters.isEmpty,
        ),
        isTrue,
      );
    });

    test(
      'JsonCompletionProvider forwards the opt-in flag and bindings',
      () async {
        final List<JsonSchemaAssociation> schemas = _associationsFromJson(
          commitCases.first['schemas'] as List<dynamic>,
        );
        final JsonLanguageService service = JsonLanguageService(
          schemas: schemas,
        );
        final Document model = Document.create('{"|');
        final JsonCompletionProvider optIn = JsonCompletionProvider(
          service,
          uri: _testUri,
          supportsCommitCharacters: true,
        );
        final CompletionList? list = await optIn.provideCompletionItems(
          model,
          const Position(1, 3),
          _activeToken(),
        );
        expect(list, isNotNull);
        for (final CompletionItem item in list!.items) {
          expect(item.commitCharacters, jsonPropertyCommitCharacters);
        }

        final JsonCompletionProvider upstreamDefault = JsonCompletionProvider(
          service,
          uri: _testUri,
        );
        final CompletionList? defaultList = await upstreamDefault
            .provideCompletionItems(
              model,
              const Position(1, 3),
              _activeToken(),
            );
        expect(
          defaultList!.items.every(
            (CompletionItem item) => item.commitCharacters.isEmpty,
          ),
          isTrue,
        );
      },
    );

    test('the executor request carries supportsCommitCharacters', () async {
      final List<JsonSchemaAssociation> schemas = _associationsFromJson(
        commitCases.first['schemas'] as List<dynamic>,
      );
      final JsonLanguageService service = JsonLanguageService(schemas: schemas);
      final Document model = Document.create('{"|');
      final JsonCompletionRequest request = JsonCompletionRequest.fromDocument(
        model,
        languageId: 'json',
        position: const Position(1, 3),
        uri: _testUri,
        supportsCommitCharacters: true,
      );
      expect(request.supportsCommitCharacters, isTrue);
      final JsonCompletionList result = await SynchronousJsonLanguageExecutor(
        service,
      ).execute(request);
      expect(result.items, isNotEmpty);
      expect(
        result.items.every(
          (JsonCompletionItem item) =>
              item.commitCharacters == jsonPropertyCommitCharacters,
        ),
        isTrue,
      );
    });

    test('jsonResolveCompletionItem adapts the resolved item', () {
      final JsonCompletionItem item = JsonCompletionItem(
        label: 'hero',
        kind: JsonCompletionItemKind.property,
        textEdit: JsonTextEdit(
          range: Range(1, 1, 1, 1),
          newText: r'"hero": $1',
        ),
        insertText: r'"hero": $1',
        documentation: const JsonMarkupContent.plainText('Hero object'),
        commitCharacters: jsonPropertyCommitCharacters,
      );
      final JsonCompletionItem resolved = JsonCompletionComputer.resolve(item);
      final CompletionItem adapted = jsonResolveCompletionItem(resolved);
      expect(adapted.label, 'hero');
      expect(adapted.documentation, 'Hero object');
      expect(adapted.commitCharacters, jsonPropertyCommitCharacters);
      expect(adapted.preselect, isFalse);
    });
  });

  group('JsonLanguageMode wiring for the residual surface', () {
    test('config and per-call switches reach the completion request', () async {
      final List<JsonSchemaAssociation> schemas = _associationsFromJson(
        commitCases.first['schemas'] as List<dynamic>,
      );
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(
          schemas: schemas,
          supportsCommitCharacters: true,
          uri: _testUri,
        ),
        markers: MarkerService(),
      );
      final Document model = Document.create('{"|');
      final JsonCompletionList enabled = await mode.complete(
        model,
        const Position(1, 3),
      );
      expect(
        enabled.items.every(
          (JsonCompletionItem item) =>
              item.commitCharacters == jsonPropertyCommitCharacters,
        ),
        isTrue,
      );

      final JsonCompletionList overridden = await mode.complete(
        model,
        const Position(1, 3),
        supportsCommitCharacters: false,
      );
      expect(
        overridden.items.every(
          (JsonCompletionItem item) => item.commitCharacters.isEmpty,
        ),
        isTrue,
      );
    });

    test(
      'resolveCompletionItem is the identity without contributions',
      () async {
        final List<JsonSchemaAssociation> schemas = _associationsFromJson(
          snippetCases.first['schemas'] as List<dynamic>,
        );
        final JsonLanguageMode mode = JsonLanguageMode(
          config: JsonLanguageModeConfig(schemas: schemas, uri: _testUri),
          markers: MarkerService(),
        );
        final JsonCompletionList list = await mode.complete(
          Document.create('{"hero": |}'),
          const Position(1, 10),
        );
        expect(list.items, isNotEmpty);
        for (final JsonCompletionItem item in list.items) {
          expect(identical(mode.resolveCompletionItem(item), item), isTrue);
        }
      },
    );
  });
}
