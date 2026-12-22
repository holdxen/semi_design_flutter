// Upstream reference tests for JSON Schema transitive remote `$ref`
// resolution.
//
// Expected values come from
// `reference/upstream_json_schema_transitive_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `jsonc-parser` (the implementation
// behind Monaco's JSON worker) by `tools/capture_schema_transitive.mjs`. The
// package is configured with the same `workspaceContext.resolveRelativePath`
// callback the VS Code JSON language server installs, and a fake
// `schemaRequestService` that returns or throws the per-fixture `request` map.
//
// Covered:
//   * remote A -> relative B -> relative C (`B`'s own absolute URI is the base
//     for `B`'s relative `$ref`s), whole-schema and fragment references,
//     absolute URLs inside a remote schema and nested relative directories;
//   * LIFO request order for sibling refs and nested remotes, and one request
//     for repeated references to the same target;
//   * `$id` in a remote schema is anchor-only: relative refs still resolve
//     against the handle URI (upstream 5.3.11 does not use `$id` as base);
//   * cycles (`A -> B -> A` through properties and at the root) terminate;
//   * unknown/failed nested remotes, wrapped load errors (`Problems loading
//     reference '...': ...`), partial parse results that still load nested
//     refs, and fragment-scoped traversal (unused remote sections not loaded);
//   * inline root associations and `fileMatch` associations using transitive
//     remotes, plus upstream's no-request-service wrapper for inline schemas;
//   * cache hits across validations and `resetSchema` transitive dependency
//     invalidation (resetting B re-requests A and B but keeps C; resetting C
//     re-requests all three), failed-load caching;
//   * completion, hover and document colors using schemas supplied through a
//     transitive remote chain.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'json_test_support.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_transitive_reference.json',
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

/// Thrown by the fake host; [toString] is the displayable error text upstream
/// would see after `error.toString()`.
class _ThrownText {
  _ThrownText(this.text);

  final String text;

  @override
  String toString() => text;
}

/// Fake `SchemaRequestService` replaying one reference fixture's `request` map
/// and recording every requested URI in [calls].
class _FakeHost {
  _FakeHost(Map<String, dynamic> request, this.calls) : _request = request;

  final Map<String, dynamic> _request;
  final List<String> calls;

  Future<String?> call(String uri) async {
    calls.add(uri);
    final dynamic entry = _request[uri];
    if (entry == null) {
      throw _ThrownText('Error: unexpected schema request: $uri');
    }
    final Map<String, dynamic> map = entry as Map<String, dynamic>;
    if (map.containsKey('throwString')) {
      throw _ThrownText(map['throwString'] as String);
    }
    if (map.containsKey('throwError')) {
      throw _ThrownText('Error: ${map['throwError']}');
    }
    if (map.containsKey('throwObject')) {
      throw _ThrownText(map['throwObject'] as String);
    }
    return map['content'] as String?;
  }
}

JsonSchemaRequestService? _hostFor(
  Map<String, dynamic> fixture,
  List<String> calls,
) {
  if (fixture['noRequestService'] == true) return null;
  final _FakeHost host = _FakeHost(
    fixture['request'] as Map<String, dynamic>? ?? <String, dynamic>{},
    calls,
  );
  return host.call;
}

JsonDiagnosticsOptions _optionsFor(
  Map<String, dynamic> fixture,
  JsonSchemaRequestService? requestService,
) {
  JsonDiagnosticsOptions options = JsonDiagnosticsOptions.json.copyWith(
    schemaRequestService: requestService,
  );
  final Map<String, dynamic> raw =
      fixture['options'] as Map<String, dynamic>? ?? <String, dynamic>{};
  if (raw['schemaValidation'] != null) {
    options = options.copyWith(
      schemaValidation: JsonSeverity.values.byName(
        raw['schemaValidation'] as String,
      ),
    );
  }
  if (raw['schemaRequest'] != null) {
    options = options.copyWith(
      schemaRequest: JsonSeverity.values.byName(raw['schemaRequest'] as String),
    );
  }
  return options;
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
  final List<Map<String, dynamic>> validationCases =
      (reference['validation'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> cacheCases =
      (reference['cache'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> completionCases =
      (reference['completion'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> hoverCases =
      (reference['hover'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> colorCases =
      (reference['colors'] as List<dynamic>).cast<Map<String, dynamic>>();

  test('reference has the expected sections', () {
    expect(reference['meta'], isA<Map<String, dynamic>>());
    expect(
      reference['meta']['captureScript'],
      'test/monaco/languages/json/tools/capture_schema_transitive.mjs',
    );
    expect(validationCases, isNotEmpty);
    expect(cacheCases, isNotEmpty);
    expect(completionCases, isNotEmpty);
    expect(hoverCases, isNotEmpty);
    expect(colorCases, isNotEmpty);
  });

  group('upstream validation reference (transitive schema refs)', () {
    for (final Map<String, dynamic> fixture in validationCases) {
      test(fixture['name'] as String, () async {
        final List<String> requests = <String>[];
        final JsonSchemaRequestService? host = _hostFor(fixture, requests);
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: _optionsFor(fixture, host),
          schemas: _associationsFromJson(
            fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
          ),
        );
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          fixture['text'] as String,
          uri: fixture['uri'] as String,
        );
        expect(requests, fixture['requests']);
        expect(<Map<String, dynamic>>[
          for (final JsonDiagnostic d in diagnostics) diagnosticToJson(d),
        ], fixture['diagnostics']);
      });
    }
  });

  group('upstream cache reference (transitive schema refs)', () {
    for (final Map<String, dynamic> fixture in cacheCases) {
      test(fixture['name'] as String, () async {
        final List<String> requests = <String>[];
        final _FakeHost host = _FakeHost(
          fixture['request'] as Map<String, dynamic>? ?? <String, dynamic>{},
          requests,
        );
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host.call,
          ),
          schemas: _associationsFromJson(
            fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
          ),
        );
        final List<Map<String, dynamic>> steps =
            (fixture['steps'] as List<dynamic>).cast<Map<String, dynamic>>();
        int seen = 0;
        for (final Map<String, dynamic> step in steps) {
          final String op = step['op'] as String;
          if (op == 'validate') {
            final int start = seen;
            final List<JsonDiagnostic> diagnostics = await service
                .validateAsync(
                  step['text'] as String,
                  uri: step['uri'] as String,
                );
            expect(
              requests.sublist(start),
              step['requests'],
              reason: 'requests during step ${steps.indexOf(step)}',
            );
            seen = requests.length;
            expect(
              <Map<String, dynamic>>[
                for (final JsonDiagnostic d in diagnostics) diagnosticToJson(d),
              ],
              step['diagnostics'],
              reason: 'diagnostics during step ${steps.indexOf(step)}',
            );
          } else if (op == 'resetSchema') {
            final bool reset = service.resetSchema(step['uri'] as String);
            expect(reset, step['result']);
            expect(requests.sublist(seen), isEmpty);
            expect(requests.sublist(seen), step['requests']);
            seen = requests.length;
          } else {
            fail('unhandled cache step: $op');
          }
        }
      });
    }
  });

  group('upstream completion reference (transitive schema refs)', () {
    for (final Map<String, dynamic> fixture in completionCases) {
      test(fixture['name'] as String, () async {
        final List<String> requests = <String>[];
        final JsonSchemaRequestService? host = _hostFor(fixture, requests);
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host,
          ),
          schemas: _associationsFromJson(
            fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
          ),
        );
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonCompletionList result = await service.completeAsync(
          fixture['text'] as String,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        );
        expect(requests, fixture['requests']);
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

  group('upstream hover reference (transitive schema refs)', () {
    for (final Map<String, dynamic> fixture in hoverCases) {
      test(fixture['name'] as String, () async {
        final List<String> requests = <String>[];
        final JsonSchemaRequestService? host = _hostFor(fixture, requests);
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host,
          ),
          schemas: _associationsFromJson(
            fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
          ),
        );
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final JsonHover? hover = await service.hoverAsync(
          fixture['text'] as String,
          Position(position[0] as int, position[1] as int),
          uri: fixture['uri'] as String,
        );
        expect(requests, fixture['requests']);
        final Map<String, dynamic>? expected =
            fixture['hover'] as Map<String, dynamic>?;
        expect(expected, isNotNull);
        expect(hover, isNotNull);
        final List<dynamic> contents = expected!['contents'] as List<dynamic>;
        final String expectedMarkdown = contents
            .map((dynamic c) => (c as Map<String, dynamic>)['value'] as String)
            .join('\n\n');
        expect(hover!.upstreamMarkdown, expectedMarkdown);
        expect(<int>[
          hover.range.startLineNumber,
          hover.range.startColumn,
          hover.range.endLineNumber,
          hover.range.endColumn,
        ], (expected['range'] as List<dynamic>).cast<int>());
      });
    }
  });

  group('upstream colors reference (transitive schema refs)', () {
    for (final Map<String, dynamic> fixture in colorCases) {
      test(fixture['name'] as String, () async {
        final List<String> requests = <String>[];
        final JsonSchemaRequestService? host = _hostFor(fixture, requests);
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host,
          ),
          schemas: _associationsFromJson(
            fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
          ),
        );
        final List<JsonColorInformation> colors = await service
            .documentColorsAsync(
              fixture['text'] as String,
              uri: fixture['uri'] as String,
            );
        expect(requests, fixture['requests']);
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
        expect(actual, fixture['colors']);
      });
    }
  });
}
