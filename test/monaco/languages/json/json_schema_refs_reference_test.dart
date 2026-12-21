// Upstream reference tests for JSON schema `$ref` resolution.
//
// Expected values come from
// `reference/upstream_json_schema_ref_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` (the implementation
// behind Monaco's JSON worker) by `tools/capture_schema_refs.mjs`. The
// package is configured with the same `workspaceContext.resolveRelativePath`
// callback the VS Code JSON language server installs, so relative references
// resolve against the schema's registered URI.
//
// Upstream `JSONSchemaService.resolveSchemaContent` dereferences schema `$ref`s
// before completion/hover/colors run: local JSON pointers (`#/definitions/x`,
// `#/$defs/x`), `$anchor` / `$id: '#foo'` anchors, sibling keyword merge,
// `allOf` and external absolute / relative references. These tests assert the
// Dart port produces the same observable completion, hover and color results.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_ref_reference.json',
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
        : <String, dynamic>{'kind': 'plaintext', 'value': item.documentation},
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
  // The pure item flattens documentation to text; compare the text and ignore
  // the upstream plaintext/markdown kind.
  check(
    'documentation',
    (actual['documentation'] as Map<String, dynamic>?)?['value'],
    (expected['documentation'] as Map<String, dynamic>?)?['value'],
  );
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
  final List<Map<String, dynamic>> colorCases =
      (reference['colors'] as List<dynamic>).cast<Map<String, dynamic>>();

  test('reference has the expected sections', () {
    expect(reference['meta'], isA<Map<String, dynamic>>());
    expect(completionCases, isNotEmpty);
    expect(hoverCases, isNotEmpty);
    expect(colorCases, isNotEmpty);
  });

  group('upstream completion reference (schema \$ref)', () {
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

  group('upstream hover reference (schema \$ref)', () {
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
        expect(expected, isNotNull, reason: 'captured upstream hover');
        expect(hover, isNotNull, reason: 'port produced a hover');
        final List<dynamic> contents = expected!['contents'] as List<dynamic>;
        final String expectedMarkdown = contents
            .map((dynamic c) => (c as Map<String, dynamic>)['value'] as String)
            .join('\n\n');
        expect(hover!.upstreamMarkdown, expectedMarkdown);
        final List<int> expectedRange = (expected['range'] as List<dynamic>)
            .cast<int>();
        expect(<int>[
          hover.range.startLineNumber,
          hover.range.startColumn,
          hover.range.endLineNumber,
          hover.range.endColumn,
        ], expectedRange);
      });
    }
  });

  group('upstream colors reference (schema \$ref)', () {
    for (final Map<String, dynamic> fixture in colorCases) {
      final String name = fixture['name'] as String;
      test(name, () {
        final String text = fixture['text'] as String;
        final String uri = fixture['uri'] as String;
        final List<JsonSchemaAssociation> schemas = _associationsFromJson(
          fixture['schemas'] as List<dynamic>,
        );
        final JsonLanguageService service = JsonLanguageService(
          schemas: schemas,
        );
        final List<JsonColorInformation> colors = service.documentColors(
          text,
          uri: uri,
        );
        final List<dynamic> expected = fixture['colors'] as List<dynamic>;
        final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
          for (final JsonColorInformation info in colors)
            <String, dynamic>{
              'range': <int>[
                info.range.startLineNumber,
                info.range.startColumn,
                info.range.endLineNumber,
                info.range.endColumn,
              ],
              'red': info.color.red,
              'green': info.color.green,
              'blue': info.color.blue,
              'alpha': info.color.alpha,
            },
        ];
        // `equals` compares numbers with `==`, so the captured integer `1`
        // equals Dart's `1.0` channel value.
        expect(actual, expected);
      });
    }
  });
}
