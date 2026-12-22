// Upstream reference tests for the bundled draft-04 / draft-07 JSON Schema
// meta-schema bodies.
//
// Expected values come from
// `reference/upstream_json_schema_bundled_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` by
// `tools/capture_schema_bundled.mjs` (the bodies are the exact
// `schemaContributions.schemas` entries from `configuration.js`,
// 5,942 and 7,109 bytes).
//
// Covered:
//   * the bundled bodies themselves (byte lengths, exact decoded JSON, ids and
//     trailing-`#` lookup, private copies);
//   * draft-07/draft-04 schema documents validated against the bundled
//     meta-schema through `JsonLanguageService.validateAsync` (and
//     `JsonSchemaResolver.resolveAsync`): valid docs produce 0 diagnostics,
//     meta-schema violations produce the upstream type/enum/array
//     diagnostics, nested schemas validate through the meta-schema's
//     recursive `#` refs, and the recording host is never called (including
//     fixtures with no request service at all);
//   * trailing-`#` normalization, `fileMatch`/`$ref` selection of a bundled
//     contribution handle, and the unbundled `https` draft id;
//   * `resetSchema` semantics (true once then false, then the host load is
//     requested/cached or the no-request-service 768 error is reported),
//     draft-04/draft-07 independence, and configured inline content overriding
//     a bundled id (with and without `#`);
//   * `$schema` completion (still exactly the two bundled ids in registration
//     order) and completion/hover against the bundled meta-schema body.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'json_test_support.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_bundled_reference.json',
  );
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<JsonSchemaAssociation> _associationsFromJson(List<dynamic> raw) {
  return <JsonSchemaAssociation>[
    for (final dynamic entry in raw)
      JsonSchemaAssociation(
        uri: (entry as Map<String, dynamic>)['uri'] as String,
        fileMatch: <String>[
          for (final dynamic pattern
              in (entry['fileMatch'] as List<dynamic>? ?? <dynamic>[]))
            pattern as String,
        ],
        schema: entry['schema'] == null
            ? null
            : Map<String, Object?>.from(entry['schema'] as Map),
      ),
  ];
}

/// Thrown by the fake host; [text] is the displayable error text upstream
/// would see after `error.toString()`.
class _ThrownText {
  _ThrownText(this.text);

  final String text;

  @override
  String toString() => text;
}

/// Fake `SchemaRequestService` replaying a fixture's request map (missing
/// entries fail like a host 404, which upstream formats as
/// `Unable to load schema from '…': HTTP 404.`).
class _FakeHost {
  _FakeHost(Map<String, dynamic> request, this.calls) : _request = request;

  final Map<String, dynamic> _request;
  final List<String> calls;

  Future<String?> call(String uri) async {
    calls.add(uri);
    if (_request.containsKey(uri)) return _request[uri] as String?;
    throw _ThrownText('Error: HTTP 404');
  }
}

JsonLanguageService _serviceFor(
  Map<String, dynamic> fixture,
  List<String> calls,
) {
  final Map<String, dynamic> request =
      fixture['request'] as Map<String, dynamic>? ?? <String, dynamic>{};
  final _FakeHost host = _FakeHost(request, calls);
  final bool withHost = fixture['requestService'] as bool? ?? true;
  return JsonLanguageService(
    languageId: 'json',
    diagnostics: withHost
        ? JsonDiagnosticsOptions.json.copyWith(schemaRequestService: host.call)
        : JsonDiagnosticsOptions.json,
    schemas: _associationsFromJson(
      fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
    ),
  );
}

List<Map<String, dynamic>> _diagnosticsToJson(
  List<JsonDiagnostic> list,
) => <Map<String, dynamic>>[
  for (final JsonDiagnostic diagnostic in list) diagnosticToJson(diagnostic),
];

// Completion comparison helpers, identical to
// `json_completion_hover_reference_test.dart` so both references use the same
// field set and markup normalization.
String _kindName(JsonCompletionItemKind kind) => kind.name;

Map<String, dynamic> _completionItemToJson(JsonCompletionItem item) {
  return <String, dynamic>{
    'label': item.label,
    'kind': _kindName(item.kind),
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
  final Map<String, dynamic> schemaBodies =
      reference['schemaBodies'] as Map<String, dynamic>;
  final List<Map<String, dynamic>> diagnosticCases =
      (reference['diagnostics'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> sequences =
      (reference['sequences'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> completionCases =
      (reference['completion'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> hoverCases =
      (reference['hover'] as List<dynamic>).cast<Map<String, dynamic>>();

  group('bundled meta-schema bodies', () {
    test('reference has the expected sections', () {
      expect(reference['meta'], isA<Map<String, dynamic>>());
      expect(schemaBodies.keys, <String>[
        'http://json-schema.org/draft-04/schema',
        'http://json-schema.org/draft-07/schema',
      ]);
      expect(diagnosticCases, isNotEmpty);
      expect(sequences, isNotEmpty);
      expect(completionCases, isNotEmpty);
      expect(hoverCases, isNotEmpty);
    });

    test('bundledJsonSchemaIds is the upstream contribution order', () {
      expect(
        bundledJsonSchemaIds,
        schemaBodies.keys.toList(),
        reason: 'draft-04 first, then draft-07 (configuration.js order)',
      );
    });

    for (final MapEntry<String, dynamic> entry in schemaBodies.entries) {
      final String id = entry.key;
      final Map<String, dynamic> expected = entry.value as Map<String, dynamic>;
      test('$id matches the upstream body byte-for-byte', () {
        final String text = bundledJsonSchemaTexts[id]!;
        expect(text.length, expected['bytes']);
        expect(utf8.encode(text).length, expected['bytes']);
        expect(jsonDecode(text), expected['json']);
        final Map<String, Object?> body = bundledJsonSchemaBody(id)!;
        expect(body, expected['json']);
        expect(body, isNot(same(bundledJsonSchemaBody(id))));
        // Trailing `#` is the same handle after upstream normalizeId.
        expect(bundledJsonSchemaBody('$id#'), expected['json']);
      });
    }

    test('bundled bodies carry the upstream ids and descriptions', () {
      final Map<String, Object?> d04 = bundledJsonSchemaBody(
        'http://json-schema.org/draft-04/schema',
      )!;
      final Map<String, Object?> d07 = bundledJsonSchemaBody(
        'http://json-schema.org/draft-07/schema',
      )!;
      expect(d04[r'$schema'], 'http://json-schema.org/draft-04/schema#');
      expect(d07[r'$schema'], isNull);
      expect((d04['definitions'] as Map).keys, <String>[
        'schemaArray',
        'positiveInteger',
        'positiveIntegerDefault0',
        'simpleTypes',
        'stringArray',
      ]);
      expect((d07['definitions'] as Map).keys, <String>[
        'schemaArray',
        'nonNegativeInteger',
        'nonNegativeIntegerDefault0',
        'simpleTypes',
        'stringArray',
      ]);
      final Map<dynamic, dynamic> d07Properties =
          d07['properties'] as Map<dynamic, dynamic>;
      expect(
        (d07Properties['type'] as Map<dynamic, dynamic>)['description'],
        startsWith('Either a string of one of the basic schema types'),
      );
      expect(
        (d04['properties'] as Map<dynamic, dynamic>).containsKey('id'),
        isTrue,
      );
      expect(
        (d04['properties'] as Map<dynamic, dynamic>).containsKey(r'$id'),
        isFalse,
      );
    });

    test('non-bundled ids return null', () {
      expect(bundledJsonSchemaBody(''), isNull);
      expect(bundledJsonSchemaBody('file:///schema.json'), isNull);
      expect(
        bundledJsonSchemaBody('http://json-schema.org/draft-06/schema'),
        isNull,
      );
      expect(
        bundledJsonSchemaBody('https://json-schema.org/draft-07/schema'),
        isNull,
      );
    });
  });

  group('upstream reference: draft meta-validation diagnostics', () {
    for (final Map<String, dynamic> fixture in diagnosticCases) {
      test(fixture['name'] as String, () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          fixture['text'] as String,
          uri: fixture['uri'] as String,
        );
        expect(_diagnosticsToJson(diagnostics), fixture['diagnostics']);
        expect(calls, fixture['requests']);
      });
    }
  });

  group(
    'upstream reference: bundled contribution reset/override sequences',
    () {
      for (final Map<String, dynamic> fixture in sequences) {
        test(fixture['name'] as String, () async {
          final List<String> calls = <String>[];
          final JsonLanguageService service = _serviceFor(fixture, calls);
          int requestCursor = 0;
          for (final Map<String, dynamic> step
              in (fixture['steps'] as List<dynamic>)
                  .cast<Map<String, dynamic>>()) {
            final int stepStart = requestCursor;
            final String op = step['op'] as String;
            if (op == 'validate') {
              final List<JsonDiagnostic> diagnostics = await service
                  .validateAsync(
                    step['text'] as String,
                    uri: step['uri'] as String,
                  );
              expect(_diagnosticsToJson(diagnostics), step['diagnostics']);
            } else if (op == 'resetSchema') {
              expect(
                service.resetSchema(step['uri'] as String),
                step['result'],
                reason: 'resetSchema(${step['uri']})',
              );
            } else {
              fail('unknown sequence op $op');
            }
            requestCursor = calls.length;
            expect(
              calls.sublist(stepStart),
              step['requests'],
              reason: 'requests made by step $op',
            );
          }
        });
      }
    },
  );

  group('upstream reference: completion with bundled meta-schemas', () {
    for (final Map<String, dynamic> fixture in completionCases) {
      test(fixture['name'] as String, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonLanguageService service = JsonLanguageService(
          languageId: fixture['languageId'] as String,
          schemas: _associationsFromJson(fixture['schemas'] as List<dynamic>),
        );
        final JsonCompletionList result = service.complete(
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

    test('reference completion has exactly the two bundled \$schema ids', () {
      final Map<String, dynamic> fixture = completionCases.firstWhere(
        (Map<String, dynamic> c) =>
            c['name'] == 'dollar_schema_completion_two_bundled_ids',
      );
      final List<Map<String, dynamic>> items =
          ((fixture['result'] as Map<String, dynamic>)['items']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>();
      expect(items.map((Map<String, dynamic> i) => i['label']), <String>[
        '"http://json-schema.org/draft-04/schema#"',
        '"http://json-schema.org/draft-07/schema#"',
      ]);
      expect(items.map((Map<String, dynamic> i) => i['kind']), <String>[
        'module',
        'module',
      ]);
    });
  });

  group('upstream reference: hover with bundled meta-schemas', () {
    for (final Map<String, dynamic> fixture in hoverCases) {
      test(fixture['name'] as String, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonLanguageService service = JsonLanguageService(
          languageId: fixture['languageId'] as String,
          schemas: _associationsFromJson(fixture['schemas'] as List<dynamic>),
        );
        final JsonHover? hover = service.hover(
          text,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
        );
        final Map<String, dynamic> expected =
            fixture['hover'] as Map<String, dynamic>;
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
        expect(hover.fromSchema, isTrue);
      });
    }
  });
}
