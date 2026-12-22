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
// Failed no-request-service loads materialize upstream's `UnresolvedSchema`
// error handle (root `$schema`, `fileMatch` branches and `$ref` targets) so
// `resetSchema` is true once then false and a retry after reset can load from
// a host; several matched `fileMatch` ids materialize upstream's synthetic
// `schemaservice://combinedSchema/<encodeURIComponent(resource)>` handle with
// `{allOf: [{$ref: id}, ...]}` content and resolve that content as the schema
// root (each branch `$ref` node replaced by the merged branch content — root
// `id`/`$id` dropped, branch-root `$ref` merged, failed branch left as `{}`;
// the stored handle content stays unresolved). Reset semantics: true once
// then false, branch reset clears the combined handle, synthetic reset leaves
// branches cached. A `$ref` naming the normalized synthetic id resolves the
// combined content (a port extension; upstream's raw-id handle is unreachable
// through normalized `$ref`s — see `json_schema_combined_reference_test.dart`
// for the upstream-observable combined cases).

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

  group('JsonSchemaCache failed no-request-service handles', () {
    test(
      'root failure materializes a reset-able handle; retry after reset loads',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonDocument doc = parseJson('{"\$schema":"./missing.json"}');
        const String missingUri = '$_project/missing.json';

        final JsonSchemaResolution failed =
            await JsonSchemaResolver.resolveAsync(
              document: doc,
              uri: _configUri,
              cache: cache,
            );
        expect(failed.resolveErrors, <String>[
          "Unable to load schema from '/work/project/missing.json'. "
              'No schema request service available',
        ]);
        expect(failed.schemas, isEmpty);
        // Upstream `loadSchema` resolves `UnresolvedSchema({}, [error])` into
        // the handle, so the failed load is a handle with content: reset true
        // once then false, counted like any cached failure.
        expect(cache.length, 1);
        expect(cache.contains(missingUri), isTrue);
        expect(cache.resetSchema(missingUri), isTrue);
        expect(cache.resetSchema(missingUri), isFalse);
        expect(cache.contains(missingUri), isFalse);

        // After the reset the same cache can load the schema from a host.
        final _Host host = _Host(<String, String>{missingUri: _declineText});
        final JsonSchemaResolution loaded =
            await JsonSchemaResolver.resolveAsync(
              document: doc,
              uri: _configUri,
              requestService: host.call,
              cache: cache,
            );
        expect(host.requests, <String>[missingUri]);
        expect(loaded.resolveErrors, isEmpty);
        expect(loaded.schemas, hasLength(1));
        expect(cache.length, 1);
        expect(cache.resetSchema(missingUri), isTrue);
        expect(cache.resetSchema(missingUri), isFalse);
      },
    );

    test(
      'failed handle is reused until reset; reset then host retry succeeds',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonDocument doc = parseJson('{"\$schema":"./missing.json"}');
        const String missingUri = '$_project/missing.json';
        final _Host host = _Host(<String, String>{missingUri: _declineText});
        Future<JsonSchemaResolution> resolve(
          JsonSchemaRequestService? requestService,
        ) {
          return JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _configUri,
            requestService: requestService,
            cache: cache,
          );
        }

        final JsonSchemaResolution failed = await resolve(null);
        expect(
          failed.resolveErrors.single,
          contains('No schema request service available'),
        );
        expect(cache.length, 1);

        // Upstream keeps the failed `unresolvedSchema` promise in the handle:
        // a second resolution reuses it instead of loading from the host.
        final JsonSchemaResolution reused = await resolve(host.call);
        expect(host.requests, isEmpty);
        expect(reused.resolveErrors, failed.resolveErrors);
        expect(cache.resetSchema(missingUri), isTrue);
        expect(cache.resetSchema(missingUri), isFalse);

        // Clearing the handle lets the next resolution reload from the host.
        final JsonSchemaResolution loaded = await resolve(host.call);
        expect(host.requests, <String>[missingUri]);
        expect(loaded.resolveErrors, isEmpty);
        expect(loaded.schemas, hasLength(1));
        expect(cache.resetSchema(missingUri), isTrue);
        expect(cache.resetSchema(missingUri), isFalse);
      },
    );

    test('host failure then success after resetSchema', () async {
      const String schemaUri = '$_project/schema.json';
      final List<String> requests = <String>[];
      Future<String?> host(String uri) async {
        requests.add(uri);
        if (requests.length == 1) throw Exception('HTTP 500');
        return _declineText;
      }

      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument doc = parseJson(
        '{"\$schema":"./schema.json","a":"x"}',
      );
      Future<JsonSchemaResolution> resolve() {
        return JsonSchemaResolver.resolveAsync(
          document: doc,
          uri: _configUri,
          requestService: host,
          cache: cache,
        );
      }

      final JsonSchemaResolution failed = await resolve();
      expect(failed.resolveErrors.single, contains('HTTP 500'));
      expect(cache.contains(schemaUri), isTrue);
      expect(cache.resetSchema(schemaUri), isTrue);
      expect(cache.resetSchema(schemaUri), isFalse);

      final JsonSchemaResolution loaded = await resolve();
      expect(requests, <String>[schemaUri, schemaUri]);
      expect(loaded.resolveErrors, isEmpty);
      expect(loaded.schemas, hasLength(1));
      expect(cache.resetSchema(schemaUri), isTrue);
      expect(cache.resetSchema(schemaUri), isFalse);
    });

    test(
      'fileMatch branch and external \$ref target failures are reset-able handles',
      () async {
        const String branchUri = '$_project/branch.json';
        final JsonSchemaCache fileMatchCache = JsonSchemaCache();
        final JsonSchemaResolution branchResolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"a":1}'),
              uri: _itemUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: branchUri,
                  fileMatch: <String>['*.json'],
                ),
              ],
              cache: fileMatchCache,
            );
        expect(
          branchResolution.resolveErrors.single,
          contains('No schema request service available'),
        );
        expect(fileMatchCache.contains(branchUri), isTrue);
        expect(fileMatchCache.resetSchema(branchUri), isTrue);
        expect(fileMatchCache.resetSchema(branchUri), isFalse);

        const String rootUri = '$_project/root.json';
        const String leafUri = '$_project/leaf.json';
        final JsonSchemaCache refCache = JsonSchemaCache();
        final JsonSchemaResolution refResolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"\$schema":"./root.json","x":1}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: rootUri,
                  schema: <String, Object?>{
                    'type': 'object',
                    'properties': <String, Object?>{
                      'x': <String, Object?>{r'$ref': './leaf.json'},
                    },
                  },
                ),
              ],
              cache: refCache,
            );
        expect(
          refResolution.resolveErrors.first,
          contains(
            "Problems loading reference '$leafUri': "
            'Unable to load schema',
          ),
        );
        // `resolveExternalLink` created the failed target handle; resetting it
        // also clears the inline root handle that depends on it.
        expect(refCache.contains(leafUri), isTrue);
        expect(refCache.resetSchema(leafUri), isTrue);
        expect(refCache.resetSchema(leafUri), isFalse);
        expect(refCache.resetSchema(rootUri), isFalse);

        // The cleared root reloads (and fails without a request service); that
        // failed load is a reset-able handle in turn.
        final JsonSchemaResolution again =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"\$schema":"./root.json","x":1}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: rootUri,
                  schema: <String, Object?>{
                    'type': 'object',
                    'properties': <String, Object?>{
                      'x': <String, Object?>{r'$ref': './leaf.json'},
                    },
                  },
                ),
              ],
              cache: refCache,
            );
        expect(
          again.resolveErrors.single,
          contains('No schema request service available'),
        );
        expect(refCache.contains(rootUri), isTrue);
        expect(refCache.resetSchema(rootUri), isTrue);
        expect(refCache.resetSchema(rootUri), isFalse);
      },
    );
  });

  group('JsonSchemaCache synthetic combinedSchema handles', () {
    const String s1Uri = '$_project/schema-1.json';
    const String s2Uri = '$_project/schema-2.json';
    const String s2Text =
        '{"type":"object","properties":{"b":{"type":"number"}}}';

    List<JsonSchemaAssociation> inlineAssociations() =>
        <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: s1Uri,
            fileMatch: const <String>['*.json'],
            schema: _declineSchema(),
          ),
          JsonSchemaAssociation(
            uri: s2Uri,
            fileMatch: const <String>['*.json'],
            schema: Map<String, Object?>.from(
              jsonDecode(s2Text) as Map,
            ),
          ),
        ];

    String syntheticId(String resource) =>
        'schemaservice://combinedSchema/${Uri.encodeComponent(resource)}';

    test(
      'multi-fileMatch materializes {allOf: [\$ref]} content; reset true once then false',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"a":1,"b":"x"}'),
              uri: _itemUri,
              schemas: inlineAssociations(),
              cache: cache,
            );
        expect(resolution.schemas, hasLength(2));
        expect(resolution.resolveErrors, isEmpty);

        final String id = syntheticId(_itemUri);
        expect(cache.combinedSchemaContent(_itemUri), <String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': s1Uri},
            <String, Object?>{r'$ref': s2Uri},
          ],
        });
        expect(cache.combinedSchemaContent(id), isNotNull);
        // The synthetic handle is not a host load.
        expect(cache.length, 0);
        expect(cache.contains(id), isFalse);

        expect(cache.resetSchema(id), isTrue);
        expect(cache.resetSchema(id), isFalse);
        expect(cache.combinedSchemaContent(id), isNull);

        // The dependency direction is combined -> branch: resetting the
        // synthetic handle leaves the matched branch handles cached.
        expect(cache.resetSchema(s1Uri), isTrue);
        expect(cache.resetSchema(s2Uri), isTrue);
        expect(cache.resetSchema(id), isFalse);
      },
    );

    test('a later resolve recreates the combined handle after a reset', () async {
      final JsonSchemaCache cache = JsonSchemaCache();
      Future<JsonSchemaResolution> resolve() {
        return JsonSchemaResolver.resolveAsync(
          document: parseJson('{"a":1,"b":"x"}'),
          uri: _itemUri,
          schemas: inlineAssociations(),
          cache: cache,
        );
      }

      final String id = syntheticId(_itemUri);
      await resolve();
      expect(cache.resetSchema(id), isTrue);
      expect(cache.resetSchema(id), isFalse);
      // The inline branches were not cleared by the synthetic reset.
      final JsonSchemaResolution second = await resolve();
      expect(second.schemas, hasLength(2));
      expect(second.resolveErrors, isEmpty);
      expect(cache.combinedSchemaContent(id), isNotNull);
      expect(cache.resetSchema(id), isTrue);
      expect(cache.resetSchema(id), isFalse);
    });

    test(
      'host-loaded branches: synthetic reset keeps branches; branch reset clears synthetic',
      () async {
        final _Host host = _Host(<String, String>{
          s1Uri: _declineText,
          s2Uri: s2Text,
        });
        final JsonSchemaCache cache = JsonSchemaCache();
        final List<JsonSchemaAssociation> external =
            <JsonSchemaAssociation>[
              const JsonSchemaAssociation(
                uri: s1Uri,
                fileMatch: <String>['*.json'],
              ),
              const JsonSchemaAssociation(
                uri: s2Uri,
                fileMatch: <String>['*.json'],
              ),
            ];
        Future<JsonSchemaResolution> resolve() {
          return JsonSchemaResolver.resolveAsync(
            document: parseJson('{"a":1,"b":"x"}'),
            uri: _itemUri,
            schemas: external,
            requestService: host.call,
            cache: cache,
          );
        }

        final String id = syntheticId(_itemUri);
        final JsonSchemaResolution first = await resolve();
        // Combined branches load in upstream LIFO traversal order.
        expect(host.requests, <String>[s2Uri, s1Uri]);
        expect(first.resolveErrors, isEmpty);
        expect(cache.length, 2);
        expect(cache.combinedSchemaContent(id), isNotNull);

        // Clearing only the combined handle leaves the branches cached.
        expect(cache.resetSchema(id), isTrue);
        expect(cache.resetSchema(id), isFalse);
        expect(cache.resetSchema(s1Uri), isTrue);
        expect(cache.resetSchema(s2Uri), isTrue);

        host.requests.clear();
        await resolve();
        expect(host.requests, <String>[s2Uri, s1Uri]);
        expect(cache.combinedSchemaContent(id), isNotNull);

        // Clearing a branch clears the combined handle as its dependent...
        expect(cache.resetSchema(s1Uri), isTrue);
        expect(cache.combinedSchemaContent(id), isNull);
        expect(cache.resetSchema(id), isFalse);
        // ...and leaves the other branch cached.
        expect(cache.resetSchema(s2Uri), isTrue);
        expect(host.requests, <String>[s2Uri, s1Uri]);
      },
    );

    test('JsonLanguageService.resetSchema clears the synthetic id', () async {
      final JsonLanguageService service = JsonLanguageService(
        schemas: inlineAssociations(),
      );
      final String id = syntheticId(_itemUri);
      final List<JsonDiagnostic> before = await service.validateAsync(
        '{"a":"x"}',
        uri: _itemUri,
      );
      expect(before, hasLength(1));
      expect(service.schemaCache.combinedSchemaContent(_itemUri), isNotNull);
      expect(service.resetSchema(id), isTrue);
      expect(service.resetSchema(id), isFalse);
      expect(service.schemaCache.combinedSchemaContent(_itemUri), isNull);

      // Clearing the synthetic handle did not clear the inline branches, so
      // validation still reports the same problem and the handle is recreated.
      final List<JsonDiagnostic> after = await service.validateAsync(
        '{"a":"x"}',
        uri: _itemUri,
      );
      expect(
        after.map((JsonDiagnostic d) => d.message).toList(),
        before.map((JsonDiagnostic d) => d.message).toList(),
      );
      expect(service.schemaCache.combinedSchemaContent(_itemUri), isNotNull);
      expect(service.resetSchema(id), isTrue);
      expect(service.resetSchema(id), isFalse);
    });

    test(
      'a \$ref to the materialized synthetic id resolves its combined content',
      () async {
        final JsonSchemaCache cache = JsonSchemaCache();
        final List<JsonSchemaAssociation> branches = inlineAssociations();
        await JsonSchemaResolver.resolveAsync(
          document: parseJson('{"a":1,"b":1}'),
          uri: _itemUri,
          schemas: branches,
          cache: cache,
        );
        final String id = syntheticId(_itemUri);
        expect(cache.combinedSchemaContent(id), isNotNull);

        // Port extension: the synthetic handle is keyed by the normalized
        // synthetic id, so an external `$ref` naming it resolves the handle's
        // unresolved content (`allOf` of the branch `$ref`s) through the same
        // cache — the combined content is then resolved like any schema root.
        // Upstream keys the handle by the raw synthetic id while `$ref`
        // normalization lowercases/decodes it, so upstream loads the
        // normalized synthetic URI from the host instead of finding the
        // combined handle; the port keeps the normalized-key extension for
        // reset-ability and synthetic `$ref`s (see `json_schema.dart`).
        const String wrapperUri = '$_project/wrapper.json';
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"\$schema":"$wrapperUri","a":"x"}'),
              uri: '$_project/other.json',
              schemas: <JsonSchemaAssociation>[
                ...branches,
                JsonSchemaAssociation(
                  uri: wrapperUri,
                  schema: <String, Object?>{r'$ref': id},
                ),
              ],
              cache: cache,
            );
        expect(resolution.resolveErrors, isEmpty);
        expect(resolution.schemas, hasLength(1));
        final Object? allOf = resolution.schemas.single['allOf'];
        expect(allOf, isA<List<Object?>>());
        expect(allOf as List<Object?>, hasLength(2));
        expect(
          (allOf[0] as Map<String, Object?>)['properties'],
          isNotNull,
        );
        expect(
          (allOf[1] as Map<String, Object?>)['properties'],
          isNotNull,
        );
      },
    );
    test(
      'combined content is resolved as the root: merged allOf branch nodes',
      () async {
        const String localRefUri = '$_project/schema-1.json';
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"a":1,"c":"x","b":"y"}'),
              uri: _itemUri,
              schemas: <JsonSchemaAssociation>[
                JsonSchemaAssociation(
                  uri: localRefUri,
                  fileMatch: const <String>['*.json'],
                  schema: <String, Object?>{
                    'id': 'legacy-id-1',
                    r'$id': '#anchor-1',
                    r'$ref': r'#/$defs/Base',
                    'description': 'sibling-desc',
                    'required': <Object?>['c'],
                    r'$defs': <String, Object?>{
                      'Base': <String, Object?>{
                        'type': 'object',
                        'properties': <String, Object?>{
                          'a': <String, Object?>{'type': 'string'},
                          'c': <String, Object?>{'type': 'number'},
                        },
                      },
                    },
                  },
                ),
                JsonSchemaAssociation(
                  uri: s2Uri,
                  fileMatch: const <String>['*.json'],
                  schema: <String, Object?>{
                    'id': 'legacy-id-2',
                    r'$id': 'http://example.com/s2',
                    'title': 'Second',
                    'type': 'object',
                    'properties': <String, Object?>{
                      'b': <String, Object?>{'type': 'number'},
                    },
                    'required': <Object?>['b'],
                  },
                ),
              ],
              cache: cache,
            );
        expect(resolution.resolveErrors, isEmpty);
        expect(resolution.schemas, hasLength(2));

        // Upstream `resolveExternalLink` replaced the allOf `$ref` node with
        // the branch content: root id/$id dropped, branch-root `$ref` merged
        // over the held sibling keys (target keys win, siblings stay).
        final Map<String, Object?> branch1 = resolution.schemas[0];
        expect(branch1.containsKey('id'), isFalse);
        expect(branch1.containsKey(r'$id'), isFalse);
        expect(branch1.containsKey(r'$ref'), isFalse);
        expect(branch1['description'], 'sibling-desc');
        expect(branch1['required'], <Object?>['c']);
        expect(branch1['type'], 'object');
        expect((branch1['properties']! as Map<String, Object?>).keys, <String>[
          'a',
          'c',
        ]);
        expect(branch1[r'$defs'], isNotNull);

        final Map<String, Object?> branch2 = resolution.schemas[1];
        expect(branch2.containsKey('id'), isFalse);
        expect(branch2.containsKey(r'$id'), isFalse);
        expect(branch2['title'], 'Second');
        expect((branch2['properties']! as Map<String, Object?>).keys, <String>[
          'b',
        ]);

        // The stored handle content stays the unresolved `{allOf: [$ref]}`;
        // resolution reads a copy as the root and returns its allOf entries.
        expect(cache.combinedSchemaContent(_itemUri), <String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': localRefUri},
            <String, Object?>{r'$ref': s2Uri},
          ],
        });
        // The combined root is rebuilt by consumers from the entries.
        expect(
          JsonSchemaMatcher.combinedSchema(resolution.schemas),
          <String, Object?>{'allOf': resolution.schemas},
        );
      },
    );

    test(
      'failed branch keeps an empty allOf entry and default draft',
      () async {
        const String missingUri = '$_project/missing-branch.json';
        const String draft07Uri = '$_project/draft07-branch.json';
        final _Host host = _Host(<String, String>{
          draft07Uri:
              '{"\$schema":"http://json-schema.org/draft-07/schema#",'
              '"type":"object","properties":{"arr":{"type":"array",'
              '"items":[{"type":"string"},{"type":"number"}]}}}',
        });
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: parseJson('{"arr":[2,"s"]}'),
              uri: _itemUri,
              schemas: const <JsonSchemaAssociation>[
                JsonSchemaAssociation(
                  uri: draft07Uri,
                  fileMatch: <String>['*.json'],
                ),
                JsonSchemaAssociation(
                  uri: missingUri,
                  fileMatch: <String>['*.json'],
                ),
              ],
              requestService: host.call,
              cache: cache,
            );
        // Combined branches load in upstream LIFO traversal order.
        expect(host.requests, <String>[missingUri, draft07Uri]);
        expect(
          resolution.resolveErrors.single,
          startsWith(
            "Problems loading reference '$missingUri': "
            'Unable to load schema from ',
          ),
        );
        // Two `allOf` entries: the loaded draft-07 branch (its own `$schema`
        // retained) and `{}` for the failed load.
        expect(resolution.schemas, hasLength(2));
        expect(
          resolution.schemas[0][r'$schema'],
          'http://json-schema.org/draft-07/schema#',
        );
        expect(
          (resolution.schemas[0]['properties']! as Map<String, Object?>)['arr'],
          isNotNull,
        );
        expect(resolution.schemas[1], <String, Object?>{});

        // The combined root has no `$schema`, so validation defaults to
        // 2020-12: the draft-07 array-form `items` are ignored (no type
        // error for `arr`), unlike resolving only the single loaded branch.
        final List<JsonDiagnostic> diagnostics = JsonSchemaValidator.validate(
          document: JsonTextDocument('{"arr":[2,"s"]}'),
          jsonDocument: parseJson('{"arr":[2,"s"]}'),
          schemas: resolution.schemas,
        );
        expect(diagnostics, isEmpty);
      },
    );

    test(
      'synthetic id uses encodeURIComponent of the raw document resource',
      () async {
        const String resource = 'file:///work/My%20Docs/item.json?v=1#frag';
        final JsonSchemaCache cache = JsonSchemaCache();
        await JsonSchemaResolver.resolveAsync(
          document: parseJson('{"a":1}'),
          uri: resource,
          schemas: inlineAssociations(),
          cache: cache,
        );
        final String id = syntheticId(resource);
        expect(
          id,
          'schemaservice://combinedSchema/'
          'file%3A%2F%2F%2Fwork%2FMy%2520Docs%2Fitem.json%3Fv%3D1%23frag',
        );
        expect(cache.combinedSchemaContent(resource), isNotNull);
        expect(cache.combinedSchemaContent(id), isNotNull);
        expect(cache.resetSchema(id), isTrue);
        expect(cache.resetSchema(id), isFalse);
        expect(cache.combinedSchemaContent(id), isNull);
      },
    );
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
