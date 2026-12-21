// Upstream reference tests for JSON schema *matching* combinators.
//
// Expected values come from
// `reference/upstream_json_schema_matching_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` (the implementation
// behind Monaco's JSON worker) by
// `tools/capture_schema_matching.mjs`.
//
// Upstream completion/hover call `JSONDocument.getMatchingSchemas`, i.e. the
// full `validate` traversal with a `SchemaCollector`. These fixtures pin the
// observable consequences for:
//   * `if` / `then` / `else`: the `if` subschema always contributes matches,
//     `then` only when the condition validates, `else` otherwise;
//   * `dependentSchemas` / legacy `dependencies`: schema dependencies
//     contribute matches only when the trigger property is present, including
//     chained triggers;
//   * `not`: submatch inversion (no completion/hover contribution) and its
//     effect on `anyOf` best-branch selection;
//   * `anyOf` / `oneOf`: best-branch selection through `ValidationResult`
//     metrics, with equal/no-problem branches merged.
//   * `unevaluatedProperties` / `unevaluatedItems`: the unevaluated schema's
//     matches supply hover descriptions for keys/items left unprocessed by
//     `properties`/`allOf`/`prefixItems`; `false` contributes no match;
//     `contains` marks matching items processed for `unevaluatedItems` only
//     from 2020-12 on (2019-09 still lets `unevaluatedItems` match them);
//   * `contains`: item validation uses upstream's `NoOpSchemaCollector`, so
//     `contains` never contributes item matches to context completion/hover
//     (the hover contents are empty, while `prefixItems` still matches the
//     first item).
//
// The pure completion computer is run with its documented extensions disabled
// (`includeValueTemplates: false`, `includeColorHexTemplates: false`) so the
// upstream-shaped part is compared directly.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_matching_reference.json',
  );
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

Map<String, dynamic> _completionItemToJson(JsonCompletionItem item) {
  return <String, dynamic>{
    'label': item.label,
    'kind': item.kind.name,
    'insertTextFormat': 'snippet',
    'insertText': item.insertText,
    'filterText': item.filterText,
    'sortText': item.sortText,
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
    'commitCharacters': null,
  };
}

/// Compares the fields captured from upstream against the Dart item.
///
/// Documentation is normalized to `{kind, value}` in the reference while the
/// Dart item stores the flattened string; only the text is compared.
List<String> _diffCompletionItem(
  Map<String, dynamic> actual,
  Map<String, dynamic> expected,
) {
  final List<String> diffs = <String>[];
  void check(String field, Object? a, Object? e) {
    if (jsonEncode(a) != jsonEncode(e)) {
      diffs.add('$field: actual=${jsonEncode(a)} expected=${jsonEncode(e)}');
    }
  }

  check('label', actual['label'], expected['label']);
  check('kind', actual['kind'], expected['kind']);
  check(
    'insertTextFormat',
    actual['insertTextFormat'],
    expected['insertTextFormat'],
  );
  check('insertText', actual['insertText'], expected['insertText']);
  check('filterText', actual['filterText'], expected['filterText']);
  check('sortText', actual['sortText'], expected['sortText']);
  check('detail', actual['detail'], expected['detail']);
  check('labelDetails', actual['labelDetails'], expected['labelDetails']);
  check('documentation', actual['documentation'], expected['documentation']);
  check('textEdit', actual['textEdit'], expected['textEdit']);
  check('command', actual['command'], expected['command']);
  check(
    'commitCharacters',
    actual['commitCharacters'],
    expected['commitCharacters'],
  );
  return diffs;
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> completionCases =
      (reference['completion'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> hoverCases =
      (reference['hover'] as List<dynamic>).cast<Map<String, dynamic>>();

  group('upstream schema matching reference (completion)', () {
    test('reference has the expected sections', () {
      expect(
        (reference['meta'] as Map<String, dynamic>)['schema'],
        'monaco-json-schema-matching-reference/v1',
      );
      expect(completionCases, isNotEmpty);
      expect(hoverCases, isNotEmpty);
    });

    for (final Map<String, dynamic> fixture in completionCases) {
      final String name = fixture['name'] as String;
      test(name, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final String uri = fixture['uri'] as String;
        final List<JsonSchemaAssociation> schemas = _associationsFromJson(
          fixture['schemas'] as List<dynamic>,
        );
        final JsonLanguageService service = JsonLanguageService(
          languageId: fixture['languageId'] as String,
          schemas: schemas,
        );
        final JsonCompletionList result = service.complete(
          text,
          Position(position[0] as int, position[1] as int),
          uri: uri,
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
            '  actual labels: ${result.items.map((JsonCompletionItem i) => i.label).toList()}\n'
            '  expected labels: ${expectedItems.map((Map<String, dynamic> i) => i['label']).toList()}',
          );
        }
        final int count = result.items.length < expectedItems.length
            ? result.items.length
            : expectedItems.length;
        for (int i = 0; i < count; i++) {
          final List<String> itemDiffs = _diffCompletionItem(
            _completionItemToJson(result.items[i]),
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

  group('upstream schema matching reference (hover)', () {
    for (final Map<String, dynamic> fixture in hoverCases) {
      final String name = fixture['name'] as String;
      test(name, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final String uri = fixture['uri'] as String;
        final List<JsonSchemaAssociation> schemas = _associationsFromJson(
          fixture['schemas'] as List<dynamic>,
        );
        final JsonLanguageService service = JsonLanguageService(
          languageId: fixture['languageId'] as String,
          schemas: schemas,
        );
        final JsonHover? hover = service.hover(
          text,
          Position(position[0] as int, position[1] as int),
          uri: uri,
        );
        final Map<String, dynamic>? expected =
            fixture['hover'] as Map<String, dynamic>?;

        if (expected == null) {
          expect(
            hover?.upstreamMarkdown,
            isNull,
            reason: 'no schema contribution expected',
          );
          expect(hover?.fromSchema ?? false, isFalse);
          expect(hover?.schemaPresent ?? false, isFalse);
          return;
        }

        expect(hover, isNotNull, reason: 'upstream produced a hover');
        final List<int> expectedRange = (expected['range'] as List<dynamic>)
            .cast<int>();
        expect(<int>[
          hover!.range.startLineNumber,
          hover.range.startColumn,
          hover.range.endLineNumber,
          hover.range.endColumn,
        ], expectedRange);
        final List<dynamic> contents = expected['contents'] as List<dynamic>;
        final String expectedMarkdown = contents
            .map((dynamic c) => (c as Map<String, dynamic>)['value'] as String)
            .join('\n\n');
        expect(hover.upstreamMarkdown, expectedMarkdown);
      });
    }
  });
}
