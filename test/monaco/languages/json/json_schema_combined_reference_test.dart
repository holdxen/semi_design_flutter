// Upstream reference tests for combined `fileMatch` schema resolution.
//
// Expected values come from
// `reference/upstream_json_schema_combined_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `vscode-uri@3.0.8` (the implementation
// behind Monaco's JSON worker) by `tools/capture_schema_combined.mjs`.
//
// Upstream `getSchemaForResource` -> `createCombinedSchema` returns the
// resolved synthetic handle whose content is `{allOf: [{$ref: id}, ...]}`;
// `resolveSchemaContent` resolves that combined content as the schema root:
// `resolveRefs` walks the `allOf` entries last-first, `resolveExternalLink`
// deletes each branch `$ref` and merges the branch content into the entry
// (root `id`/`$id` dropped, sibling keys kept, branch root `$ref`s merged),
// a failed branch load merges an empty `{}` entry plus the wrapped
// `Problems loading reference` error, and `ref.split('#', 2)` splits a
// fragment-bearing branch id. These fixtures pin the observable consequences:
//   * `validationCases` — diagnostics from both branches, `$ref` replacement
//     with sibling keywords, external relative branch-root refs, duplicate
//     allOf + nested refs, failed branches (including the default 2020-12
//     combined draft that ignores a draft-07 branch's array-form `items`),
//     cross-branch refs, fragment fileMatch ids and LIFO request order,
//     including the mixed-branch interleaving cases (`combined_request_order_*`:
//     an earlier inline branch's nested refs start before a later remote
//     branch's nested refs, while both-remote / both-inline orders follow
//     traversal and load-completion order; duplicate nested targets load once;
//     single-fileMatch and missing-branch cases);
//   * `resolutionCases` — `getMatchingSchemas` match schemas: the resolved
//     combined root and its merged branch nodes (root `id`/`$id` removed,
//     branch root `$ref` content merged, failed branch `{}` kept);
//   * `completionCases` / `hoverCases` — completion/hover across two matched
//     branches (property union order, first-branch hover wins, empty failed
//     branch contributes nothing);
//   * `resetCases` — `resetSchema` after a combined resolution: resetting a
//     branch's external-ref target clears that inline branch and the combined
//     handle; fragment ids reset by exact normalized id, and a reset of a
//     branch target without a hit leaves the combined handle re-resolved from
//     the cached handle (no request). The mixed inline/remote branch sequence
//     also pins reset counts and the next validation's request order after
//     both branches were cleared / only the remote branch was cleared.
//
// The pure completion computer runs with its documented extensions disabled
// (`includeValueTemplates: false`, `includeColorHexTemplates: false`) so the
// upstream-shaped part is compared directly; sync `service.hover` is used for
// the hover fixtures (all schemas are inline, the missing-branch case is a
// 404 upstream and a no-service error in the sync path; neither affects the
// hover contents).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_combined_reference.json',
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

class _FakeHost {
  _FakeHost(this.request, this.calls);

  final Map<String, dynamic> request;
  final List<String> calls;

  Future<String?> call(String uri) async {
    calls.add(uri);
    if (request.containsKey(uri)) return request[uri] as String?;
    // Upstream capture throws `new Error('HTTP 404')`, formatted by loadSchema
    // as `HTTP 404`; `jsonSchemaRequestErrorText` strips this Exception prefix.
    throw Exception('HTTP 404');
  }
}

JsonLanguageService _serviceFor(
  Map<String, dynamic> fixture,
  List<String> calls,
) {
  final _FakeHost host = _FakeHost(
    fixture['request'] as Map<String, dynamic>? ?? <String, dynamic>{},
    calls,
  );
  return JsonLanguageService(
    languageId: 'json',
    diagnostics: JsonDiagnosticsOptions.json.copyWith(
      schemaRequestService: host.call,
    ),
    schemas: _associationsFromJson(
      fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
    ),
  );
}

List<String> _messages(List<JsonDiagnostic> diagnostics) =>
    diagnostics.map((JsonDiagnostic d) => d.message).toList();

Map<String, dynamic> _toJson(Object? value) =>
    jsonDecode(jsonEncode(value)) as Map<String, dynamic>;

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
      (reference['validationCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> resolutionCases =
      (reference['resolutionCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> completionCases =
      (reference['completionCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> hoverCases =
      (reference['hoverCases'] as List<dynamic>).cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> resetCases =
      (reference['resetCases'] as List<dynamic>).cast<Map<String, dynamic>>();

  test('reference has the expected sections', () {
    expect(
      (reference['meta'] as Map<String, dynamic>)['schema'],
      'monaco-json-schema-combined-reference/v1',
    );
    expect(validationCases, isNotEmpty);
    expect(resolutionCases, isNotEmpty);
    expect(completionCases, isNotEmpty);
    expect(hoverCases, isNotEmpty);
    expect(resetCases, isNotEmpty);
  });

  group('upstream combined fileMatch validation reference', () {
    for (final Map<String, dynamic> fixture in validationCases) {
      test(fixture['name'] as String, () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        final String uri =
            fixture['uri'] as String? ?? 'file:///work/project/item.json';
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          fixture['text'] as String,
          uri: uri,
        );
        expect(calls, fixture['requests']);
        expect(
          _messages(diagnostics),
          (fixture['diagnostics'] as List<dynamic>).cast<String>(),
        );
      });
    }
  });

  group('upstream combined fileMatch resolution reference', () {
    for (final Map<String, dynamic> fixture in resolutionCases) {
      test(fixture['name'] as String, () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        final String uri =
            fixture['uri'] as String? ?? 'file:///work/project/item.json';
        final String text = fixture['text'] as String;
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          text,
          uri: uri,
        );
        expect(calls, fixture['requests']);
        expect(
          _messages(diagnostics),
          (fixture['diagnostics'] as List<dynamic>).cast<String>(),
        );

        final JsonSchemaResolution resolution = await service
            .resolveSchemaAsync(text, uri: uri);
        final JsonNode? root = parseJson(text).root;
        final List<Map<String, dynamic>> actualMatches =
            root == null || resolution.schemas.isEmpty
            ? <Map<String, dynamic>>[]
            : <Map<String, dynamic>>[
                for (final JsonSchemaMatch match
                    in JsonSchemaMatcher.matchingSchemasForAll(
                      root,
                      resolution.schemas,
                    ))
                  <String, dynamic>{
                    'path': jsonNodePath(match.node),
                    'type': match.node.type.name,
                    'inverted': match.inverted,
                    'schema': _toJson(match.schema),
                  },
              ];
        final List<Map<String, dynamic>> expectedMatches =
            (fixture['matches'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(
          actualMatches.length,
          expectedMatches.length,
          reason:
              'actual match types/paths: '
              '${actualMatches.map((Map<String, dynamic> m) => '${m['path']}:${m['type']}').toList()}\n'
              'expected: '
              '${expectedMatches.map((Map<String, dynamic> m) => '${m['path']}:${m['type']}').toList()}',
        );
        for (int i = 0; i < expectedMatches.length; i++) {
          final Map<String, dynamic> actual = actualMatches[i];
          final Map<String, dynamic> expected = expectedMatches[i];
          expect(actual['path'], expected['path'], reason: 'match[$i] path');
          expect(actual['type'], expected['type'], reason: 'match[$i] type');
          expect(
            actual['inverted'],
            expected['inverted'],
            reason: 'match[$i] inverted',
          );
          expect(
            actual['schema'],
            expected['schema'],
            reason: 'match[$i] schema (path=${expected['path']})',
          );
        }
      });
    }
  });

  group('upstream combined fileMatch completion reference', () {
    for (final Map<String, dynamic> fixture in completionCases) {
      test(fixture['name'] as String, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final String uri = fixture['uri'] as String;
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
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

  group('upstream combined fileMatch hover reference', () {
    for (final Map<String, dynamic> fixture in hoverCases) {
      test(fixture['name'] as String, () {
        final String text = fixture['text'] as String;
        final List<dynamic> position = fixture['position'] as List<dynamic>;
        final String uri = fixture['uri'] as String;
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        final JsonHover? hover = service.hover(
          text,
          Position(position[0] as int, position[1] as int),
          uri: uri,
        );
        final Map<String, dynamic>? expected =
            fixture['hover'] as Map<String, dynamic>?;
        if (expected == null) {
          expect(hover?.upstreamMarkdown, isNull);
          expect(hover?.fromSchema ?? false, isFalse);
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

  group('upstream combined fileMatch resetSchema reference', () {
    for (final Map<String, dynamic> fixture in resetCases) {
      test(fixture['name'] as String, () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        for (final dynamic rawStep in fixture['steps'] as List<dynamic>) {
          final Map<String, dynamic> step = rawStep as Map<String, dynamic>;
          calls.clear();
          if (step['op'] == 'validate') {
            final List<JsonDiagnostic> diagnostics = await service
                .validateAsync(
                  step['text'] as String,
                  uri: step['uri'] as String,
                );
            expect(
              calls,
              step['requests'],
              reason: 'requests at ${jsonEncode(step)}',
            );
            expect(
              _messages(diagnostics),
              (step['diagnostics'] as List<dynamic>).cast<String>(),
              reason: 'diagnostics at ${jsonEncode(step)}',
            );
          } else if (step['op'] == 'resetSchema') {
            final bool result = service.resetSchema(step['uri'] as String);
            expect(
              result,
              step['result'],
              reason: 'resetSchema(${jsonEncode(step['uri'])})',
            );
            expect(calls, isEmpty);
          } else {
            fail('unknown sequence step: ${step['op']}');
          }
        }
      });
    }
  });
}
