// Upstream-derived request-interleaving tests for combined `fileMatch`
// schemas with mixed inline/remote branches and nested remote `$ref`s.
//
// Upstream: `vscode-json-languageservice@5.3.11`
// `JSONSchemaService.createCombinedSchema` / `resolveSchemaContent` /
// `resolveRefs` / `resolveExternalLink` (`lib/esm/services/jsonSchemaService.js`).
// `resolveRefs` walks `allOf` last-first (LIFO) and calls `resolveExternalLink`
// for each branch `$ref`, which chains a `.then` on the referenced handle's
// `getUnresolvedSchema()` promise. For an already-resolved handle (inline
// schema, cached host load or bundled contribution) that reaction is queued
// during traversal; for a loading remote branch `getUnresolvedSchema()` is
// `loadSchema(uri)`, which is itself `requestService(url).then(...)`, so its
// continuation is queued one promise reaction later. Consequently, with an
// earlier inline branch `a` and a later remote branch `b` (both with nested
// remote refs), upstream requests are `[b root, a-nested, b-nested]` — not
// `[b root, b-nested, a-nested]`; depth 2 gives `[b, a1, b1, a2, b2]`,
// both-remote depth 2 gives `[b, a, b1, a1, b2, a2]`, and an earlier remote +
// later inline branch gives `[a, b-nested, a-nested]`.
//
// Expected request orders, diagnostics, matches and reset booleans are captured
// from upstream by `tools/capture_schema_combined.mjs` into
// `reference/upstream_json_schema_combined_reference.json`
// (`combined_request_order_*` validation/resolution cases and
// `combined_reset_mixed_inline_remote_branch_sequence`); the tests below pin
// the interleaving directly, including the resolver-level scheduling seam
// (`availableSchema` targets behave like already-resolved handles, and
// concurrent refs to one remote target still issue a single load).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

const String _project = 'file:///work/project';
const String _itemUri = '$_project/item.json';

class _Host {
  _Host(this.request, this.calls);

  final Map<String, String> request;
  final List<String> calls;

  Future<String?> call(String uri) async {
    calls.add(uri);
    if (request.containsKey(uri)) return request[uri];
    throw Exception('HTTP 404');
  }
}

JsonLanguageService _service(
  List<Map<String, Object?>> associations,
  Map<String, String> request,
  List<String> calls,
) {
  return JsonLanguageService(
    languageId: 'json',
    diagnostics: JsonDiagnosticsOptions.json.copyWith(
      schemaRequestService: _Host(request, calls).call,
    ),
    schemas: <JsonSchemaAssociation>[
      for (final Map<String, Object?> entry in associations)
        JsonSchemaAssociation(
          uri: entry['uri'] as String,
          fileMatch: (entry['fileMatch'] as List<dynamic>).cast<String>(),
          schema: entry['schema'] == null
              ? null
              : Map<String, Object?>.from(entry['schema'] as Map),
        ),
    ],
  );
}

List<String> _messages(List<JsonDiagnostic> diagnostics) =>
    diagnostics.map((JsonDiagnostic d) => d.message).toList();

Map<String, Object?> _nestedBranch(String property, String nestedUri) {
  return <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      property: <String, Object?>{r'$ref': nestedUri},
    },
  };
}

void main() {
  group('mixed inline/remote combined branch request interleaving', () {
    test('earlier inline branch nested refs start before a later remote branch\'s', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/a-nested.json'),
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b-nested.json"}}}',
          '$_project/a-nested.json': '{"type":"string"}',
          '$_project/b-nested.json': '{"type":"number"}',
        },
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":1,"b":"x"}',
        uri: _itemUri,
      );
      // Upstream order: later remote branch root (LIFO), earlier inline
      // branch's nested load (queued during traversal), then the remote
      // branch's nested load (queued after its root load settles).
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a-nested.json',
        '$_project/b-nested.json',
      ]);
      expect(_messages(diagnostics), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
      ]);
      expect(service.schemaCache.length, 3);

      // A second resolution re-reads the same cache: no extra host requests,
      // and both branches merge their nested schemas into the resolved nodes.
      final JsonSchemaResolution resolution = await service.resolveSchemaAsync(
        '{"a":1,"b":"x"}',
        uri: _itemUri,
      );
      expect(calls, hasLength(3));
      expect(resolution.schemas, hasLength(2));
      expect(
        ((resolution.schemas[0]['properties'] as Map)['a'] as Map)['type'],
        'string',
      );
      expect(
        ((resolution.schemas[1]['properties'] as Map)['b'] as Map)['type'],
        'number',
      );
    });

    test('earlier remote branch nested refs follow its root before the later inline branch nested refs', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('b', '$_project/b-nested.json'),
          },
        ],
        <String, String>{
          '$_project/a.json':
              '{"type":"object","properties":{"a":{"\$ref":"$_project/a-nested.json"}}}',
          '$_project/a-nested.json': '{"type":"string"}',
          '$_project/b-nested.json': '{"type":"number"}',
        },
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":1,"b":"x"}',
        uri: _itemUri,
      );
      // The later inline branch `b` is visited first and its continuation is
      // queued during traversal; it starts b-nested before a's remote root
      // load can resume and start a-nested.
      expect(calls, <String>[
        '$_project/a.json',
        '$_project/b-nested.json',
        '$_project/a-nested.json',
      ]);
      expect(_messages(diagnostics), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
      ]);
    });

    test('mixed inline/remote depth 2 interleaves per load completion order', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/a1.json'),
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/a1.json':
              '{"type":"object","properties":{"a2":{"\$ref":"$_project/a2.json"}}}',
          '$_project/a2.json': '{"type":"string"}',
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b1.json"}}}',
          '$_project/b1.json':
              '{"type":"object","properties":{"b2":{"\$ref":"$_project/b2.json"}}}',
          '$_project/b2.json': '{"type":"number"}',
        },
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":{"a2":1},"b":{"b2":"x"}}',
        uri: _itemUri,
      );
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a1.json',
        '$_project/b1.json',
        '$_project/a2.json',
        '$_project/b2.json',
      ]);
      expect(_messages(diagnostics), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
      ]);
    });

    test('remote then inline depth 2 keeps load-completion order', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('b', '$_project/b1.json'),
          },
        ],
        <String, String>{
          '$_project/a.json':
              '{"type":"object","properties":{"a":{"\$ref":"$_project/a1.json"}}}',
          '$_project/a1.json':
              '{"type":"object","properties":{"a2":{"\$ref":"$_project/a2.json"}}}',
          '$_project/a2.json': '{"type":"string"}',
          '$_project/b1.json':
              '{"type":"object","properties":{"b2":{"\$ref":"$_project/b2.json"}}}',
          '$_project/b2.json': '{"type":"number"}',
        },
        calls,
      );
      await service.validateAsync(
        '{"a":{"a2":1},"b":{"b2":"x"}}',
        uri: _itemUri,
      );
      expect(calls, <String>[
        '$_project/a.json',
        '$_project/b1.json',
        '$_project/a1.json',
        '$_project/b2.json',
        '$_project/a2.json',
      ]);
    });

    test('both-remote depth 2 stays load-completion ordered', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/a.json':
              '{"type":"object","properties":{"a":{"\$ref":"$_project/a1.json"}}}',
          '$_project/a1.json':
              '{"type":"object","properties":{"a2":{"\$ref":"$_project/a2.json"}}}',
          '$_project/a2.json': '{"type":"string"}',
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b1.json"}}}',
          '$_project/b1.json':
              '{"type":"object","properties":{"b2":{"\$ref":"$_project/b2.json"}}}',
          '$_project/b2.json': '{"type":"number"}',
        },
        calls,
      );
      await service.validateAsync(
        '{"a":{"a2":1},"b":{"b2":"x"}}',
        uri: _itemUri,
      );
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a.json',
        '$_project/b1.json',
        '$_project/a1.json',
        '$_project/b2.json',
        '$_project/a2.json',
      ]);
    });

    test(
      'duplicate branches referencing one nested remote target load it once',
      () async {
        final List<String> calls = <String>[];
        final JsonLanguageService service = _service(
          <Map<String, Object?>>[
            <String, Object?>{
              'uri': '$_project/a.json',
              'fileMatch': <String>['*.json'],
              'schema': _nestedBranch('a', '$_project/shared-nested.json'),
            },
            <String, Object?>{
              'uri': '$_project/b.json',
              'fileMatch': <String>['*.json'],
              'schema': _nestedBranch('b', '$_project/shared-nested.json'),
            },
          ],
          <String, String>{'$_project/shared-nested.json': '{"type":"string"}'},
          calls,
        );
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          '{"a":1,"b":2}',
          uri: _itemUri,
        );
        expect(calls, <String>['$_project/shared-nested.json']);
        expect(service.schemaCache.length, 1);
        expect(_messages(diagnostics), <String>[
          'Incorrect type. Expected "string".',
          'Incorrect type. Expected "string".',
        ]);
      },
    );

    test('mixed branches sharing one nested remote target still load it once', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/shared-nested.json'),
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/shared-nested.json"}}}',
          '$_project/shared-nested.json': '{"type":"string"}',
        },
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":1,"b":2}',
        uri: _itemUri,
      );
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/shared-nested.json',
      ]);
      expect(service.schemaCache.length, 2);
      expect(_messages(diagnostics), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "string".',
      ]);
    });

    test('inline branch nested refs are visited last-first before a remote branch', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{r'$ref': '$_project/a1.json'},
                'c': <String, Object?>{r'$ref': '$_project/a2.json'},
              },
            },
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/a1.json': '{"type":"string"}',
          '$_project/a2.json': '{"type":"number"}',
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b1.json"}}}',
          '$_project/b1.json': '{"type":"boolean"}',
        },
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":1,"c":"x","b":"y"}',
        uri: _itemUri,
      );
      // `traverseNodes` pushes property entries in order and pops last-first:
      // c's a2-nested before a's a1-nested, both before the remote b-nested.
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a2.json',
        '$_project/a1.json',
        '$_project/b1.json',
      ]);
      expect(_messages(diagnostics), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
        'Incorrect type. Expected "boolean".',
      ]);
    });

    test('single fileMatch inline and remote branches with nested remote refs', () async {
      final List<String> inlineCalls = <String>[];
      final JsonLanguageService inline = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/a-nested.json'),
          },
        ],
        <String, String>{'$_project/a-nested.json': '{"type":"string"}'},
        inlineCalls,
      );
      final List<JsonDiagnostic> inlineDiagnostics = await inline.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      expect(inlineCalls, <String>['$_project/a-nested.json']);
      expect(_messages(inlineDiagnostics), <String>[
        'Incorrect type. Expected "string".',
      ]);

      final List<String> remoteCalls = <String>[];
      final JsonLanguageService remote = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b-nested.json"}}}',
          '$_project/b-nested.json': '{"type":"number"}',
        },
        remoteCalls,
      );
      final List<JsonDiagnostic> remoteDiagnostics = await remote.validateAsync(
        '{"b":"x"}',
        uri: _itemUri,
      );
      expect(remoteCalls, <String>[
        '$_project/b.json',
        '$_project/b-nested.json',
      ]);
      expect(_messages(remoteDiagnostics), <String>[
        'Incorrect type. Expected "number".',
      ]);
    });

    test('inline nested refs start before a later branch that fails to load', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/a-nested.json'),
          },
          <String, Object?>{
            'uri': '$_project/missing.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{'$_project/a-nested.json': '{"type":"string"}'},
        calls,
      );
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"a":1}',
        uri: _itemUri,
      );
      expect(calls, <String>[
        '$_project/missing.json',
        '$_project/a-nested.json',
      ]);
      expect(_messages(diagnostics), <String>[
        "Problems loading reference '$_project/missing.json': Unable to load schema "
            "from '/work/project/missing.json': HTTP 404.",
      ]);
    });
  });

  group('mixed branch reset counts', () {
    test('resetting nested targets clears the inline and remote branches', () async {
      final List<String> calls = <String>[];
      final JsonLanguageService service = _service(
        <Map<String, Object?>>[
          <String, Object?>{
            'uri': '$_project/a.json',
            'fileMatch': <String>['*.json'],
            'schema': _nestedBranch('a', '$_project/a-nested.json'),
          },
          <String, Object?>{
            'uri': '$_project/b.json',
            'fileMatch': <String>['*.json'],
          },
        ],
        <String, String>{
          '$_project/a.json':
              '{"type":"object","properties":{"a":{"\$ref":"$_project/a-nested.json"}}}',
          '$_project/b.json':
              '{"type":"object","properties":{"b":{"\$ref":"$_project/b-nested.json"}}}',
          '$_project/a-nested.json': '{"type":"string"}',
          '$_project/b-nested.json': '{"type":"number"}',
        },
        calls,
      );
      await service.validateAsync('{"a":1,"b":"x"}', uri: _itemUri);
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a-nested.json',
        '$_project/b-nested.json',
      ]);

      final List<String> todo = <String>[
        '$_project/a-nested.json',
        '$_project/b-nested.json',
        '$_project/a.json',
        '$_project/b.json',
        '$_project/a-nested.json',
      ];
      final List<bool> expected = <bool>[true, true, false, false, false];
      for (int i = 0; i < todo.length; i++) {
        expect(service.resetSchema(todo[i]), expected[i], reason: todo[i]);
      }

      calls.clear();
      final List<JsonDiagnostic> second = await service.validateAsync(
        '{"a":1,"b":"x"}',
        uri: _itemUri,
      );
      // Both branches were cleared (leaf reset clears the combined handle and
      // its branches): the later remote branch root loads first, then the
      // cleared inline branch is fetched from the host, then their nested
      // targets in load-completion order.
      expect(calls, <String>[
        '$_project/b.json',
        '$_project/a.json',
        '$_project/b-nested.json',
        '$_project/a-nested.json',
      ]);
      expect(_messages(second), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
      ]);

      expect(service.resetSchema('$_project/b-nested.json'), isTrue);
      calls.clear();
      final List<JsonDiagnostic> third = await service.validateAsync(
        '{"a":1,"b":"x"}',
        uri: _itemUri,
      );
      // Only the remote branch (and its nested target) was cleared; the cached
      // inline branch and its nested target stay cached.
      expect(calls, <String>['$_project/b.json', '$_project/b-nested.json']);
      expect(_messages(third), <String>[
        'Incorrect type. Expected "string".',
        'Incorrect type. Expected "number".',
      ]);
    });
  });

  group('JsonSchemaRefResolver.resolveAsync scheduling seam', () {
    const String combinedUri = 'schemaservice://combinedSchema/item';
    const String aUri = '$_project/a.json';
    const String bUri = '$_project/b.json';
    const String aNestedUri = '$_project/a-nested.json';
    const String bNestedUri = '$_project/b-nested.json';

    Map<String, Object?> combinedRoot([String second = bUri]) {
      return <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{r'$ref': aUri},
          <String, Object?>{r'$ref': second},
        ],
      };
    }

    test(
      'registered inline branch continuation precedes a pending host load',
      () async {
        final List<String> calls = <String>[];
        final JsonSchemaRefResolution
        result = await JsonSchemaRefResolver.resolveAsync(
          combinedRoot(),
          schemaUri: combinedUri,
          registry: <JsonSchemaSource>[
            JsonSchemaSource(uri: aUri, schema: _nestedBranch('a', aNestedUri)),
          ],
          loadSchema: (String uri) async {
            calls.add(uri);
            if (uri == bUri) {
              return JsonSchemaRefLoad(schema: _nestedBranch('b', bNestedUri));
            }
            if (uri == aNestedUri) {
              return const JsonSchemaRefLoad(
                schema: <String, Object?>{'type': 'string'},
              );
            }
            if (uri == bNestedUri) {
              return const JsonSchemaRefLoad(
                schema: <String, Object?>{'type': 'number'},
              );
            }
            throw StateError('unexpected load $uri');
          },
        );
        expect(calls, <String>[bUri, aNestedUri, bNestedUri]);
        expect(result.errors, isEmpty);
        final List<dynamic> allOf = result.schema['allOf'] as List<dynamic>;
        expect(((allOf[0] as Map)['properties'] as Map)['a']['type'], 'string');
        expect(((allOf[1] as Map)['properties'] as Map)['b']['type'], 'number');
      },
    );

    test(
      'availableSchema targets continue during traversal like inline handles',
      () async {
        final List<String> calls = <String>[];
        final List<String> availableCalls = <String>[];
        final JsonSchemaRefResolution
        result = await JsonSchemaRefResolver.resolveAsync(
          combinedRoot(),
          schemaUri: combinedUri,
          registry: <JsonSchemaSource>[
            JsonSchemaSource(uri: aUri, schema: _nestedBranch('a', aNestedUri)),
          ],
          availableSchema: (String uri) {
            availableCalls.add(uri);
            if (uri == bUri) {
              return JsonSchemaRefLoad(schema: _nestedBranch('b', bNestedUri));
            }
            return null;
          },
          loadSchema: (String uri) async {
            calls.add(uri);
            if (uri == aNestedUri) {
              return const JsonSchemaRefLoad(
                schema: <String, Object?>{'type': 'string'},
              );
            }
            if (uri == bNestedUri) {
              return const JsonSchemaRefLoad(
                schema: <String, Object?>{'type': 'number'},
              );
            }
            throw StateError('unexpected load $uri');
          },
        );
        // b is visited first (LIFO) and its handle is synchronously available:
        // both branches queue their continuations during traversal, so b's
        // nested request starts before a's nested request — the same order
        // upstream gets from `.then` on already-resolved handle promises.
        expect(calls, <String>[bNestedUri, aNestedUri]);
        expect(availableCalls.where((String uri) => uri == bUri), hasLength(1));
        expect(result.errors, isEmpty);
      },
    );
  });
}
