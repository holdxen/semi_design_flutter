// Unit tests for JSON Schema URI canonicalization and handle reset semantics
// (upstream vscode-json-languageservice@5.3.11 `normalizeId`,
// `normalizeResourceForMatching`, `workspaceContext.resolveRelativePath` and
// `JSONSchemaService.onResourceChange` / `JSONLanguageService.resetSchema`).
//
// The upstream oracle lives in
// `reference/upstream_json_schema_uri_reset_reference.json` (captured by
// `tools/capture_schema_uri_reset.mjs`); `json_schema_uri_reset_reference_test.dart`
// replays it. These tests pin the cache/service mechanics directly:
// inline-only handles return `true` once, clearing removes inline content and
// drops transitive dependents, `clear()`/`resetSchemas()` restore configured
// inline schemas, and standalone `JsonSchemaCache` use through
// `JsonSchemaResolver.resolveAsync` registers every inline association.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

const String _project = 'file:///work/project';
const String _configUri = '$_project/config.json';
const String _itemUri = '$_project/item.json';
const String _inlineUri = '$_project/inline-schema.json';

const String _declineText =
    '{"type":"object","required":["a"],"properties":{"a":{"type":"number"}}}';

Map<String, Object?> _declineSchema() =>
    Map<String, Object?>.from(jsonDecode(_declineText) as Map);

class _Host {
  _Host(this.responses);

  final Map<String, String> responses;
  final List<String> requests = <String>[];

  Future<String?> call(String uri) async {
    requests.add(uri);
    if (responses.containsKey(uri)) return responses[uri];
    throw Exception('HTTP 404');
  }
}

void main() {
  group('URI canonicalization helpers', () {
    test('normalizeJsonSchemaId mirrors upstream normalizeId', () {
      // Scheme case is preserved; host is lowercased; percent escapes decode.
      expect(
        normalizeJsonSchemaId('HTTP://Example.COM/Schema%20A.json'),
        'HTTP://example.com/Schema A.json',
      );
      expect(
        normalizeJsonSchemaId('http://user:Pass@Example.COM:8080/A%2Fb.json'),
        'http://user:Pass@example.com:8080/A/b.json',
      );
      // Dot segments are not collapsed (literal or percent-encoded).
      expect(
        normalizeJsonSchemaId('http://example.com/a/../b.json'),
        'http://example.com/a/../b.json',
      );
      expect(
        normalizeJsonSchemaId('http://example.com/a/%2E%2E/b.json'),
        'http://example.com/a/../b.json',
      );
      // Decoded #/? in path/query are re-encoded; query is preserved.
      expect(
        normalizeJsonSchemaId('http://example.com/a%23b?q=%2F%20x'),
        'http://example.com/a%23b?q=/ x',
      );
      // Fragment is percent-decoded and emitted raw; trailing empty # drops.
      expect(
        normalizeJsonSchemaId('http://example.com/a#Frag%20Ment'),
        'http://example.com/a#Frag Ment',
      );
      expect(
        normalizeJsonSchemaId('http://example.com/a#'),
        'http://example.com/a',
      );
      expect(
        normalizeJsonSchemaId('http://example.com/a?x=1#'),
        'http://example.com/a?x=1',
      );
      // Implicit file scheme for scheme-less inputs; drive letter lowercased.
      expect(normalizeJsonSchemaId('foo/bar.json'), 'file:///foo/bar.json');
      expect(
        normalizeJsonSchemaId('file:///C:/Users/X.json'),
        'file:///c:/Users/X.json',
      );
      // Invalid URI: upstream catch returns the raw input.
      expect(
        normalizeJsonSchemaId(' http://example.com/a '),
        ' http://example.com/a ',
      );
      expect(normalizeJsonSchemaId(''), 'file:///');
    });

    test('normalizeJsonSchemaResourceForMatching drops query and fragment', () {
      expect(
        normalizeJsonSchemaResourceForMatching(
          'HTTP://Example.COM/a%20b/Item.json?v=1#x',
        ),
        'HTTP://example.com/a b/Item.json',
      );
      expect(
        normalizeJsonSchemaResourceForMatching('file:///work/a%2Fb.json?x=1'),
        'file:///work/a/b.json',
      );
      expect(
        normalizeJsonSchemaResourceForMatching(
          'file:///work/My%20Docs/../item.json#/foo',
        ),
        'file:///work/My Docs/../item.json',
      );
    });

    test(
      'resolveJsonSchemaRelativePath treats the value as a literal POSIX path',
      () {
        expect(
          resolveJsonSchemaRelativePath('./schema.json?x=1', _configUri),
          'file:///work/project/schema.json%3Fx%3D1',
        );
        expect(
          normalizeJsonSchemaId(
            resolveJsonSchemaRelativePath('./schema.json?x=1', _configUri),
          ),
          'file:///work/project/schema.json%3Fx=1',
        );
        expect(
          resolveJsonSchemaRelativePath('./schema.json#frag', _configUri),
          'file:///work/project/schema.json%23frag',
        );
        expect(
          resolveJsonSchemaRelativePath('Schema%20A.json', _configUri),
          'file:///work/project/Schema%2520A.json',
        );
        expect(
          resolveJsonSchemaRelativePath('./a/../b.json', _configUri),
          'file:///work/project/b.json',
        );
      },
    );

    test('jsonSchemaDisplayUri mirrors upstream toDisplayString/fsPath', () {
      expect(
        jsonSchemaDisplayUri('file:///work/a/../b.json'),
        '/work/a/../b.json',
      );
      expect(jsonSchemaDisplayUri('file:///C:/X.json'), 'c:/X.json');
      expect(
        jsonSchemaDisplayUri('file://Server/Share/a.json'),
        '//Server/Share/a.json',
      );
      expect(
        jsonSchemaDisplayUri('file:///work/a b/c.json'),
        '/work/a b/c.json',
      );
      expect(jsonSchemaDisplayUri('FILE:///C:/X.json'), 'FILE:///C:/X.json');
      expect(
        jsonSchemaDisplayUri('http://example.com/a%20b'),
        'http://example.com/a%20b',
      );
    });
  });

  group('JsonSchemaCache inline association handles', () {
    test('resetSchema is true for inline-only handles, then false', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      final _Host host = _Host(<String, String>{_inlineUri: _declineText});
      final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
        JsonSchemaAssociation(
          uri: _inlineUri,
          fileMatch: <String>['item.json'],
          schema: _declineSchema(),
        ),
      ];
      final JsonDocument doc = parseJson('{"a":"x"}');

      final JsonSchemaResolution first = await JsonSchemaResolver.resolveAsync(
        document: doc,
        uri: _itemUri,
        schemas: schemas,
        requestService: host.call,
        cache: cache,
      );
      expect(host.requests, isEmpty);
      expect(first.schemas, hasLength(1));
      expect(first.resolveErrors, isEmpty);
      // Inline handles are not load entries.
      expect(cache.contains(_inlineUri), isFalse);
      expect(cache.length, 0);

      expect(cache.resetSchema(_inlineUri), isTrue);
      expect(cache.resetSchema(_inlineUri), isFalse);

      // Clearing the inline handle removed its content: the next resolve
      // loads the URI through the host callback, and caches that load.
      final JsonSchemaResolution second = await JsonSchemaResolver.resolveAsync(
        document: doc,
        uri: _itemUri,
        schemas: schemas,
        requestService: host.call,
        cache: cache,
      );
      expect(host.requests, <String>[_inlineUri]);
      expect(second.schemas, hasLength(1));
      expect(second.resolveErrors, isEmpty);
      expect(cache.contains(_inlineUri), isTrue);
      expect(cache.length, 1);

      // A loaded handle is cleared like any upstream resolved handle.
      expect(cache.resetSchema(_inlineUri), isTrue);
      expect(cache.resetSchema(_inlineUri), isFalse);
    });

    test(
      'resolveAsync registers every inline association, matched or not',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final _Host host = _Host(<String, String>{});
        final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _inlineUri,
            fileMatch: <String>['*.txt'],
            schema: _declineSchema(),
          ),
        ];
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{}'),
              uri: _itemUri,
              schemas: schemas,
              requestService: host.call,
              cache: cache,
            );
        expect(resolution.schemas, isEmpty);
        expect(host.requests, isEmpty);
        // The association never matched a document, but upstream registers a
        // handle for it at configuration time.
        expect(cache.resetSchema(_inlineUri), isTrue);
        expect(cache.resetSchema(_inlineUri), isFalse);
      },
    );

    test('resetting a remote target clears the inline root and its dependents', () async {
      const String aUri = '$_project/schemas/a.json';
      const String bUri = '$_project/schemas/nested/b.json';
      const String cUri = '$_project/schemas/c.json';
      final _Host host = _Host(<String, String>{
        aUri: '{"type":"object","required":["a"],"properties":{"a":{"\$ref":"nested/b.json#/definitions/thing"}}}',
        bUri:
            '{"definitions":{"thing":{"\$ref":"../c.json#/definitions/num"}}}',
        cUri: '{"definitions":{"num":{"type":"number"}}}',
      });
      final JsonSchemaCache cache = JsonSchemaCache();
      final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
        JsonSchemaAssociation(
          uri: aUri,
          schema: Map<String, Object?>.from(
            jsonDecode(
              '{"type":"object","required":["a"],"properties":{"a":{"\$ref":"nested/b.json#/definitions/thing"}}}',
            ) as Map,
          ),
        ),
      ];
      final JsonDocument doc = parseJson(
        '{"\$schema":"./schemas/a.json","a":"x"}',
      );
      Future<JsonSchemaResolution> resolve() => JsonSchemaResolver.resolveAsync(
        document: doc,
        uri: _configUri,
        schemas: schemas,
        requestService: host.call,
        cache: cache,
      );

      final JsonSchemaResolution first = await resolve();
      expect(host.requests, <String>[bUri, cUri]);
      expect(first.resolveErrors, isEmpty);
      expect(cache.contains(bUri), isTrue);
      expect(cache.contains(cUri), isTrue);

      // C is cleared with its dependent B and the inline root A (A -> B -> C).
      expect(cache.resetSchema(cUri), isTrue);
      expect(cache.contains(bUri), isFalse);
      expect(cache.contains(cUri), isFalse);
      await resolve();
      expect(host.requests, <String>[bUri, cUri, aUri, bUri, cUri]);

      // Resetting B clears A and B but keeps C cached.
      expect(cache.resetSchema(bUri), isTrue);
      await resolve();
      expect(host.requests, <String>[bUri, cUri, aUri, bUri, cUri, aUri, bUri]);
      expect(cache.resetSchema('$_project/schemas/unknown.json'), isFalse);
    });

    test(
      'clear() forgets loads and re-registers inline associations',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final _Host host = _Host(<String, String>{_inlineUri: _declineText});
        final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _inlineUri,
            fileMatch: <String>['item.json'],
            schema: _declineSchema(),
          ),
        ];
        Future<JsonSchemaResolution> resolve() =>
            JsonSchemaResolver.resolveAsync(
              document: parseJson('{"a":"x"}'),
              uri: _itemUri,
              schemas: schemas,
              requestService: host.call,
              cache: cache,
            );

        await resolve();
        expect(host.requests, isEmpty);
        expect(cache.resetSchema(_inlineUri), isTrue);

        cache.clear();
        await resolve();
        // The inline content is registered again after the reset-all.
        expect(host.requests, isEmpty);
        expect(cache.length, 0);
      },
    );

    test('bundled draft contribution handles mirror upstream', () {
      final JsonSchemaCache cache = JsonSchemaCache();
      expect(
        cache.resetSchema('http://json-schema.org/draft-04/schema'),
        isTrue,
      );
      expect(
        cache.resetSchema('http://json-schema.org/draft-04/schema#'),
        isFalse,
      );
      expect(
        cache.resetSchema('http://json-schema.org/draft-07/schema'),
        isTrue,
      );
      expect(cache.resetSchema('file:///no/handle.json'), isFalse);
      expect(cache.resetSchema(''), isFalse);
    });
  });

  group('JsonLanguageService resetSchema / resetSchemas', () {
    test(
      'inline-only reset returns true; resetSchemas restores inline',
      () async {
        final _Host host = _Host(<String, String>{_inlineUri: _declineText});
        final JsonLanguageService service = JsonLanguageService(
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: _inlineUri,
              fileMatch: <String>['item.json'],
              schema: _declineSchema(),
            ),
          ],
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host.call,
          ),
        );

        // Configured inline handles exist before any validation.
        expect(service.resetSchema(_inlineUri), isTrue);
        expect(service.resetSchema(_inlineUri), isFalse);

        // The cleared inline handle now loads from the host.
        final List<JsonDiagnostic> afterReset = await service.validateAsync(
          '{"a":"x"}',
          uri: _itemUri,
        );
        expect(afterReset.single.message, 'Incorrect type. Expected "number".');
        expect(host.requests, <String>[_inlineUri]);

        service.resetSchemas();
        host.requests.clear();
        final List<JsonDiagnostic> restored = await service.validateAsync(
          '{"a":"x"}',
          uri: _itemUri,
        );
        expect(restored.single.message, 'Incorrect type. Expected "number".');
        expect(host.requests, isEmpty);
        expect(service.resetSchema(_inlineUri), isTrue);
      },
    );
  });
}
