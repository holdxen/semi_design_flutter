// Upstream reference tests for JSON Schema URI normalization and handle
// reset semantics.
//
// Expected values come from
// `reference/upstream_json_schema_uri_reset_reference.json`, captured from
// `vscode-json-languageservice@5.3.11` + `vscode-uri@3.0.8` by
// `tools/capture_schema_uri_reset.mjs` with the workspaceContext.resolveRelativePath
// callback the VS Code JSON server / Monaco JSON worker install.
//
// Covered:
//   * `normalizeJsonSchemaId` = upstream `normalizeId`
//     (`URI.parse(id).toString(true)`): scheme case preserved, authority
//     lowercased, percent-decoded path/query minimally re-encoded (`#`/`?`),
//     raw fragment + trailing `#` dropped, dot segments untouched, implicit
//     `file` scheme for scheme-less inputs, drive-letter lowercasing, invalid
//     URIs returned raw;
//   * `normalizeJsonSchemaResourceForMatching` (query/fragment stripped) and
//     `resolveJsonSchemaRelativePath` (`Utils.resolvePath` literal-path
//     semantics + `toString()` encoding before the normalizer);
//   * inline association selection through real validation: host-case and
//     percent canonicalization, scheme case significance, query/fragment as
//     part of the handle key, relative `./schema.json?x=1` becoming
//     `schema.json%3Fx=1` (not a query), exact handle lookup for `$ref`s;
//   * `resetSchema` (= upstream `onResourceChange`): inline-only handles
//     return `true` then `false`, configured-but-never-matched inline handles
//     count, clearing an inline handle removes its content so the next
//     validation loads it from the host, clearing a dependency clears the
//     inline root and transitive loaded dependents, bundled draft contribution
//     handles and unknown/empty URIs;
//   * failed no-request-service loads: a root `$schema`, a `fileMatch` branch
//     and an external `$ref` target materialize upstream `UnresolvedSchema`
//     error handles (`loadSchema` resolves the error into the handle), so
//     `resetSchema` returns `true` then `false` and the next validation
//     reloads; resetting a failed `$ref` target clears the inline parent;
//   * multi-`fileMatch` documents: combined `{allOf: [...]}` validation and
//     external `$ref` loads match upstream (requests in LIFO branch order).
//     Deeper combined-root resolution (merged branch nodes, failed-branch `{}`
//     entries, duplicate/fragment ids, completion/hover and reset sequences)
//     is pinned by `json_schema_combined_reference_test.dart`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_uri_reset_reference.json',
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

/// Fake `SchemaRequestService` replaying a fixture's `request` map (missing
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
  final _FakeHost host = _FakeHost(
    fixture['request'] as Map<String, dynamic>? ?? <String, dynamic>{},
    calls,
  );
  // `noRequestService` fixtures configure a service without a
  // schemaRequestService, like upstream `getLanguageService({...})` without
  // one; the failed load still materializes a handle.
  final bool noRequestService = fixture['noRequestService'] == true;
  return JsonLanguageService(
    languageId: 'json',
    diagnostics: JsonDiagnosticsOptions.json.copyWith(
      schemaRequestService: noRequestService ? null : host.call,
    ),
    schemas: _associationsFromJson(
      fixture['schemas'] as List<dynamic>? ?? <dynamic>[],
    ),
  );
}

List<String> _messages(List<JsonDiagnostic> diagnostics) =>
    diagnostics.map((JsonDiagnostic d) => d.message).toList();

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> normalizeCases =
      (reference['normalizeCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> resourceCases =
      (reference['resourceCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> relativeCases =
      (reference['relativeCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> resolutionCases =
      (reference['resolutionCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
  final List<Map<String, dynamic>> sequenceCases =
      (reference['sequenceCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

  test('reference has the expected sections', () {
    expect(
      reference['upstream'],
      contains('vscode-json-languageservice@5.3.11'),
    );
    expect(normalizeCases, isNotEmpty);
    expect(resourceCases, isNotEmpty);
    expect(relativeCases, isNotEmpty);
    expect(resolutionCases, isNotEmpty);
    expect(sequenceCases, isNotEmpty);
  });

  group('upstream URI normalization reference', () {
    for (final Map<String, dynamic> fixture in normalizeCases) {
      final String id = fixture['id'] as String;
      test('normalizeJsonSchemaId ${jsonEncode(id)}', () {
        expect(normalizeJsonSchemaId(id), fixture['normalized']);
      });
    }

    for (final Map<String, dynamic> fixture in resourceCases) {
      final String uri = fixture['uri'] as String;
      test('normalizeJsonSchemaResourceForMatching ${jsonEncode(uri)}', () {
        expect(
          normalizeJsonSchemaResourceForMatching(uri),
          fixture['normalized'],
        );
      });
    }

    for (final Map<String, dynamic> fixture in relativeCases) {
      final String relativePath = fixture['relativePath'] as String;
      final String resource = fixture['resource'] as String;
      test('resolveJsonSchemaRelativePath '
          '${jsonEncode(relativePath)} against ${jsonEncode(resource)}', () {
        final String resolved = resolveJsonSchemaRelativePath(
          relativePath,
          resource,
        );
        expect(resolved, fixture['resolved']);
        expect(normalizeJsonSchemaId(resolved), fixture['normalized']);
      });
    }
  });

  group('upstream inline association URI reference', () {
    for (final Map<String, dynamic> fixture in resolutionCases) {
      test(fixture['name'] as String, () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _serviceFor(fixture, calls);
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          fixture['text'] as String,
          uri: fixture['uri'] as String? ?? 'file:///work/project/config.json',
        );
        expect(calls, fixture['requests']);
        expect(
          _messages(diagnostics),
          (fixture['diagnostics'] as List<dynamic>).cast<String>(),
        );
      });
    }
  });

  group('upstream resetSchema / onResourceChange reference', () {
    for (final Map<String, dynamic> fixture in sequenceCases) {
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
