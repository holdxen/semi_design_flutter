// Semantics tests for transitive remote `$ref` resolution in the JSON core.
//
// The upstream-oracle tests live in `json_schema_transitive_reference_test.dart`
// (captured by `tools/capture_schema_transitive.mjs`). This file exercises the
// seams and edge cases the diagnostics-only oracle cannot express:
//   * `JsonSchemaRefResolver.resolveAsync`: relative refs from a remote schema
//     resolve against the remote handle URI (via the supplied
//     `relativePathResolver`), nested remotes, one loader call for duplicate
//     refs to the same target, partial schemas with load/parse errors, the
//     complete `errors` list for a failed nested remote, cycles, and the
//     `_maxLinkDepth` bound for a long chain;
//   * dependency edges recorded for `JsonSchemaCache.resetSchema` (A -> B -> C
//     invalidation, including an inline root association and a failed load);
//   * `JsonLanguageService` async requests with a delayed host, shared cache
//     across validate/completion/hover, and full error text without a request
//     service.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _project = 'file:///work/project';
const String _schemas = '$_project/schemas';
const String _aUri = '$_schemas/a.json';
const String _bUri = '$_schemas/nested/b.json';
const String _cUri = '$_schemas/c.json';
const String _configUri = '$_project/config.json';

/// Host returning [responses] entries after an optional per-call delay; records
/// every requested URI in [requests].
class _Host {
  _Host(this.responses, {this.delay});

  final Map<String, Object?> responses;
  final Duration? delay;
  final List<String> requests = <String>[];

  Future<String?> call(String uri) async {
    requests.add(uri);
    if (delay != null) await Future<void>.delayed(delay!);
    if (!responses.containsKey(uri)) {
      throw Exception('unexpected schema request: $uri');
    }
    final Object? value = responses[uri];
    if (value is _HostThrow) throw value.error;
    return value as String?;
  }
}

class _HostThrow {
  _HostThrow(this.error);

  final Object error;
}

/// Loader map for direct `JsonSchemaRefResolver.resolveAsync` tests.
JsonSchemaRefLoadService _loader(
  Map<String, JsonSchemaRefLoad> loads,
  List<String> calls,
) {
  return (String uri) async {
    calls.add(uri);
    final JsonSchemaRefLoad? load = loads[uri];
    if (load == null) {
      return const JsonSchemaRefLoad(
        schema: null,
        errors: <String>['unexpected'],
      );
    }
    return load;
  };
}

JsonSchemaRefLoad _ok(Map<String, Object?> schema) {
  return JsonSchemaRefLoad(schema: schema);
}

Map<String, Map<String, Object?>> _chainSchemas() {
  return <String, Map<String, Object?>>{
    _aUri: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'x': <String, Object?>{r'$ref': 'nested/b.json'},
      },
    },
    _bUri: <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'thing': <String, Object?>{r'$ref': '../c.json#/definitions/leaf'},
      },
    },
    _cUri: <String, Object?>{
      'definitions': <String, Object?>{
        'leaf': <String, Object?>{
          'type': 'string',
          'description': 'Leaf from C',
        },
      },
    },
  };
}

void main() {
  group('JsonSchemaRefResolver.resolveAsync', () {
    test(
      'resolves nested relative refs against the remote handle URI',
      () async {
        final Map<String, Object?> root = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': 'nested/b.json'},
          },
        };
        final List<String> loaded = <String>[];
        final List<(String, String)> dependencies = <(String, String)>[];
        final JsonSchemaRefResolution result =
            await JsonSchemaRefResolver.resolveAsync(
              root,
              schemaUri: _aUri,
              loadSchema: _loader(<String, JsonSchemaRefLoad>{
                _bUri: _ok(<String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'thing': <String, Object?>{
                      r'$ref': '../c.json#/definitions/leaf',
                    },
                  },
                }),
                _cUri: _ok(<String, Object?>{
                  'definitions': <String, Object?>{
                    'leaf': <String, Object?>{
                      'type': 'string',
                      'description': 'Leaf from C',
                    },
                  },
                }),
              }, loaded),
              onDependency: (String parent, String target) =>
                  dependencies.add((parent, target)),
            );
        expect(loaded, <String>[_bUri, _cUri]);
        expect(dependencies, <(String, String)>[
          (_aUri, _bUri),
          (_bUri, _cUri),
        ]);
        expect(result.errors, isEmpty);
        final Map<Object?, Object?> x =
            (result.schema['properties']! as Map<Object?, Object?>)['x']!
                as Map<Object?, Object?>;
        final Map<Object?, Object?> thing =
            (x['properties']! as Map<Object?, Object?>)['thing']!
                as Map<Object?, Object?>;
        expect(thing['type'], 'string');
        expect(thing['description'], 'Leaf from C');
      },
    );

    test('relativePathResolver receives the referencing handle URI', () async {
      final Map<String, Object?> root = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': 'b.json'},
        },
      };
      final List<String> seen = <String>[];
      final List<String> loaded = <String>[];
      final JsonSchemaRefResolution result =
          await JsonSchemaRefResolver.resolveAsync(
            root,
            schemaUri: 'custom://root/a.json',
            relativePathResolver: (String relativePath, String resource) {
              seen.add('$relativePath|$resource');
              return resource.startsWith('custom://root')
                  ? 'custom://root/$relativePath'
                  : 'custom://nested/$relativePath';
            },
            loadSchema: _loader(<String, JsonSchemaRefLoad>{
              'custom://root/b.json': _ok(<String, Object?>{
                'properties': <String, Object?>{
                  'y': <String, Object?>{r'$ref': 'c.json'},
                },
              }),
              'custom://root/c.json': _ok(<String, Object?>{
                'type': 'number',
                'description': 'C via custom resolver',
              }),
            }, loaded),
          );
      expect(seen, <String>[
        'b.json|custom://root/a.json',
        'c.json|custom://root/b.json',
      ]);
      expect(loaded, <String>['custom://root/b.json', 'custom://root/c.json']);
      expect(result.errors, isEmpty);
      final Map<Object?, Object?> x =
          (result.schema['properties']! as Map<Object?, Object?>)['x']!
              as Map<Object?, Object?>;
      final Map<Object?, Object?> y =
          (x['properties']! as Map<Object?, Object?>)['y']!
              as Map<Object?, Object?>;
      expect(y['description'], 'C via custom resolver');
    });

    test(
      'failed nested load reports the wrapper and the fragment error',
      () async {
        final Map<String, Object?> root = <String, Object?>{
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': 'nested/b.json'},
          },
        };
        final JsonSchemaRefResolution
        result = await JsonSchemaRefResolver.resolveAsync(
          root,
          schemaUri: _aUri,
          loadSchema: _loader(<String, JsonSchemaRefLoad>{
            _bUri: _ok(<String, Object?>{
              'properties': <String, Object?>{
                'thing': <String, Object?>{
                  r'$ref': '../c.json#/definitions/leaf',
                },
              },
            }),
            _cUri: const JsonSchemaRefLoad(
              schema: null,
              errors: <String>[
                "Unable to load schema from '/work/project/schemas/c.json': "
                    'HTTP 404.',
              ],
            ),
          }, <String>[]),
        );
        expect(result.errors, <String>[
          "Problems loading reference '$_cUri#/definitions/leaf': "
              "Unable to load schema from '/work/project/schemas/c.json': "
              'HTTP 404.',
          "\$ref '/definitions/leaf' in '$_cUri' can not be resolved.",
        ]);
        final Map<Object?, Object?> x =
            (result.schema['properties']! as Map<Object?, Object?>)['x']!
                as Map<Object?, Object?>;
        expect(
          (x['properties']! as Map<Object?, Object?>)['thing'],
          <String, Object?>{},
        );
      },
    );

    test(
      'partial schema with load errors is merged and the wrapper kept',
      () async {
        final Map<String, Object?> root = <String, Object?>{
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': 'nested/b.json'},
          },
        };
        final JsonSchemaRefResolution result =
            await JsonSchemaRefResolver.resolveAsync(
              root,
              schemaUri: _aUri,
              loadSchema: _loader(<String, JsonSchemaRefLoad>{
                _bUri: const JsonSchemaRefLoad(
                  schema: <String, Object?>{
                    'type': 'object',
                    'properties': <String, Object?>{
                      'thing': <String, Object?>{
                        r'$ref': '../c.json#/definitions/leaf',
                      },
                    },
                  },
                  errors: <String>[
                    "Unable to parse content from '/work/project/schemas/"
                        "nested/b.json': Parse error at offset 4.",
                  ],
                ),
                _cUri: _ok(<String, Object?>{
                  'definitions': <String, Object?>{
                    'leaf': <String, Object?>{'type': 'string'},
                  },
                }),
              }, <String>[]),
            );
        expect(result.errors, <String>[
          "Problems loading reference '$_bUri': "
              "Unable to parse content from '/work/project/schemas/nested/b.json': "
              'Parse error at offset 4.',
        ]);
        final Map<Object?, Object?> x =
            (result.schema['properties']! as Map<Object?, Object?>)['x']!
                as Map<Object?, Object?>;
        final Map<Object?, Object?> thing =
            (x['properties']! as Map<Object?, Object?>)['thing']!
                as Map<Object?, Object?>;
        expect(thing['type'], 'string');
      },
    );

    test('duplicate refs to one target share a single load', () async {
      final Map<String, Object?> root = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'p1': <String, Object?>{r'$ref': 'b.json#/definitions/leaf'},
          'p2': <String, Object?>{r'$ref': 'b.json#/definitions/leaf'},
        },
      };
      final List<String> loaded = <String>[];
      final JsonSchemaRefResolution result =
          await JsonSchemaRefResolver.resolveAsync(
            root,
            schemaUri: _aUri,
            loadSchema: _loader(<String, JsonSchemaRefLoad>{
              '$_schemas/b.json': _ok(<String, Object?>{
                'definitions': <String, Object?>{
                  'leaf': <String, Object?>{'type': 'string'},
                },
              }),
            }, loaded),
          );
      expect(loaded, <String>['$_schemas/b.json']);
      expect(result.errors, isEmpty);
      final Map<Object?, Object?> p1 =
          (result.schema['properties']! as Map<Object?, Object?>)['p1']!
              as Map<Object?, Object?>;
      final Map<Object?, Object?> p2 =
          (result.schema['properties']! as Map<Object?, Object?>)['p2']!
              as Map<Object?, Object?>;
      expect(p1['type'], 'string');
      expect(p2['type'], 'string');
    });

    test('relative query refs become canonical path escapes; host case is canonical', () async {
      final Map<String, Object?> root = <String, Object?>{
        'properties': <String, Object?>{
          'v1': <String, Object?>{r'$ref': 'b.json?v=1'},
          'v2': <String, Object?>{r'$ref': 'b.json?v=2'},
          'hostCase': <String, Object?>{
            r'$ref': 'https://EXAMPLE.com/schemas/shared.json',
          },
          'hostCaseAgain': <String, Object?>{
            r'$ref': 'https://example.com/schemas/shared.json',
          },
        },
      };
      final List<String> loaded = <String>[];
      final JsonSchemaRefResolution result =
          await JsonSchemaRefResolver.resolveAsync(
            root,
            schemaUri: _aUri,
            loadSchema: _loader(<String, JsonSchemaRefLoad>{
              // Upstream `workspaceContext.resolveRelativePath` treats a
              // relative `$ref` as a literal path (`Utils.resolvePath`),
              // so `b.json?v=1` resolves to `…/b.json%3Fv%3D1` and
              // `normalizeId` (`toString(true)`) canonicalizes it to
              // `…/b.json%3Fv=1`; the query-looking suffix is part of the
              // path, not a query component.
              '$_schemas/b.json%3Fv=1': _ok(<String, Object?>{
                'type': 'string',
                'description': 'v1',
              }),
              '$_schemas/b.json%3Fv=2': _ok(<String, Object?>{
                'type': 'number',
                'description': 'v2',
              }),
              'https://example.com/schemas/shared.json': _ok(<String, Object?>{
                'type': 'boolean',
                'description': 'shared',
              }),
            }, loaded),
          );
      expect(loaded, <String>[
        'https://example.com/schemas/shared.json',
        '$_schemas/b.json%3Fv=2',
        '$_schemas/b.json%3Fv=1',
      ]);
      expect(result.errors, isEmpty);
      final Map<Object?, Object?> props =
          result.schema['properties']! as Map<Object?, Object?>;
      expect((props['v1']! as Map<Object?, Object?>)['description'], 'v1');
      expect((props['v2']! as Map<Object?, Object?>)['description'], 'v2');
      expect(
        (props['hostCase']! as Map<Object?, Object?>)['description'],
        'shared',
      );
      expect(
        (props['hostCaseAgain']! as Map<Object?, Object?>)['description'],
        'shared',
      );
    });

    test(
      'property cycle A -> B -> A terminates with one load per target',
      () async {
        final Map<String, Object?> root = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': 'b.json'},
          },
        };
        final List<String> loaded = <String>[];
        final JsonSchemaRefResolution result =
            await JsonSchemaRefResolver.resolveAsync(
              root,
              schemaUri: _aUri,
              loadSchema: _loader(<String, JsonSchemaRefLoad>{
                '$_schemas/b.json': _ok(<String, Object?>{
                  'type': 'object',
                  'properties': <String, Object?>{
                    'back': <String, Object?>{r'$ref': 'a.json#/properties/x'},
                    'kind': <String, Object?>{'type': 'string'},
                  },
                }),
              }, loaded),
            );
        expect(loaded, <String>['$_schemas/b.json']);
        expect(result.errors, isEmpty);
        final Map<Object?, Object?> x =
            (result.schema['properties']! as Map<Object?, Object?>)['x']!
                as Map<Object?, Object?>;
        final Map<Object?, Object?> props =
            x['properties']! as Map<Object?, Object?>;
        expect((props['kind']! as Map<Object?, Object?>)['type'], 'string');
        expect(props.containsKey('back'), isTrue);
      },
    );

    test('a long external ref chain stops at the max link depth guard', () async {
      const int count = 100;
      final Map<String, JsonSchemaRefLoad> loads =
          <String, JsonSchemaRefLoad>{};
      for (int i = 1; i < count; i++) {
        loads['$_schemas/$i.json'] = _ok(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'v': <String, Object?>{
              r'$ref': i + 1 < count ? '${i + 1}.json' : 'final.json',
            },
          },
        });
      }
      loads['$_schemas/final.json'] = _ok(<String, Object?>{'type': 'boolean'});
      final List<String> loaded = <String>[];
      final JsonSchemaRefResolution result =
          await JsonSchemaRefResolver.resolveAsync(
            <String, Object?>{
              'properties': <String, Object?>{
                'v': <String, Object?>{r'$ref': '1.json'},
              },
            },
            schemaUri: _aUri,
            loadSchema: _loader(loads, loaded),
          );
      // More than the synchronous `_maxLinkDepth` (64) stops the walk; without
      // the guard all 100 schemas would be loaded.
      expect(loaded.length, lessThan(count));
      expect(loaded.length, lessThanOrEqualTo(33));
      expect(result.schema, isA<Map<String, Object?>>());
    });
  });

  group('JsonSchemaResolver.resolveAsync transitive cache', () {
    test(
      'inline root association loads its remote refs and caches them',
      () async {
        final Map<String, Map<String, Object?>> chain = _chainSchemas();
        final _Host host = _Host(<String, Object?>{
          _aUri: jsonEncode(chain[_aUri]),
          _bUri: jsonEncode(chain[_bUri]),
          _cUri: jsonEncode(chain[_cUri]),
        });
        final JsonSchemaCache cache = JsonSchemaCache();
        final List<JsonSchemaAssociation> associations =
            <JsonSchemaAssociation>[
              JsonSchemaAssociation(uri: _aUri, schema: chain[_aUri]),
            ];
        final JsonDocument doc = parseJson(
          '{"\$schema":"./schemas/a.json","x":{"thing":123}}',
        );
        Future<JsonSchemaResolution> resolve() {
          return JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _configUri,
            schemas: associations,
            requestService: host.call,
            cache: cache,
          );
        }

        final JsonSchemaResolution first = await resolve();
        expect(host.requests, <String>[_bUri, _cUri]);
        expect(first.resolveErrors, isEmpty);
        expect(cache.length, 2);
        expect(cache.contains(_bUri), isTrue);
        expect(cache.contains(_cUri), isTrue);

        final JsonSchemaResolution second = await resolve();
        expect(host.requests, <String>[_bUri, _cUri]);
        expect(second.resolveErrors, isEmpty);

        // Resetting the leaf clears its dependent remote B as well as the
        // inline root A (A -> B -> C), so the next validation loads A, B and
        // C again (upstream `onResourceChange` clears inline handles too).
        expect(cache.resetSchema(_cUri), isTrue);
        await resolve();
        expect(host.requests, <String>[_bUri, _cUri, _aUri, _bUri, _cUri]);

        // Resetting B clears A and B but leaves C cached.
        expect(cache.resetSchema(_bUri), isTrue);
        await resolve();
        expect(host.requests, <String>[
          _bUri,
          _cUri,
          _aUri,
          _bUri,
          _cUri,
          _aUri,
          _bUri,
        ]);
        expect(cache.resetSchema('$_schemas/unknown.json'), isFalse);
      },
    );

    test(
      'failed nested load is cached and reports the same error twice',
      () async {
        final Map<String, Map<String, Object?>> chain = _chainSchemas();
        final _Host host = _Host(<String, Object?>{
          _aUri: jsonEncode(chain[_aUri]),
          _bUri: jsonEncode(chain[_bUri]),
          _cUri: _HostThrow('HTTP 404'),
        });
        final JsonSchemaCache cache = JsonSchemaCache();
        final JsonDocument doc = parseJson(
          '{"\$schema":"./schemas/a.json","x":{"thing":123}}',
        );
        Future<JsonSchemaResolution> resolve() {
          return JsonSchemaResolver.resolveAsync(
            document: doc,
            uri: _configUri,
            requestService: host.call,
            cache: cache,
          );
        }

        final JsonSchemaResolution first = await resolve();
        final JsonSchemaResolution second = await resolve();
        expect(host.requests, <String>[_aUri, _bUri, _cUri]);
        expect(cache.length, 3);
        const String expected =
            "Problems loading reference 'file:///work/project/schemas/c.json"
            "#/definitions/leaf': Unable to load schema from "
            "'/work/project/schemas/c.json': HTTP 404.";
        expect(first.resolveErrors.first, expected);
        expect(second.resolveErrors.first, expected);
        expect(
          first.resolveErrors,
          contains(
            "\$ref '/definitions/leaf' in '$_cUri' can not be resolved.",
          ),
        );
      },
    );
  });

  group('JsonSchemaResolver.resolveAsync without a request service', () {
    test('inline root association reports wrapped no-service errors', () async {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': 'b.json#/definitions/leaf'},
        },
      };
      final JsonSchemaResolution resolution =
          await JsonSchemaResolver.resolveAsync(
            document: parseJson('{"\$schema":"./schemas/a.json","x":1}'),
            uri: _configUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(uri: _aUri, schema: schema),
            ],
          );
      expect(resolution.resolveErrors, <String>[
        "Problems loading reference "
            "'file:///work/project/schemas/b.json#/definitions/leaf': "
            "Unable to load schema from "
            "'/work/project/schemas/b.json'. "
            'No schema request service available',
        "\$ref '/definitions/leaf' in "
            "'file:///work/project/schemas/b.json' can not be resolved.",
      ]);
    });
  });

  group('JsonLanguageService transitive async loading', () {
    test(
      'delayed host is awaited and one cache serves validate/complete/hover',
      () async {
        final Map<String, Map<String, Object?>> chain = _chainSchemas();
        final _Host host = _Host(<String, Object?>{
          _aUri: jsonEncode(chain[_aUri]),
          _bUri: jsonEncode(<String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'thing': <String, Object?>{
                r'$ref': '../c.json#/definitions/thing',
              },
            },
          }),
          _cUri: jsonEncode(<String, Object?>{
            'definitions': <String, Object?>{
              'thing': <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'leaf': <String, Object?>{
                    'type': 'string',
                    'description': 'Leaf from C',
                  },
                },
              },
            },
          }),
        }, delay: const Duration(milliseconds: 5));
        final JsonLanguageService service = JsonLanguageService(
          languageId: 'json',
          diagnostics: JsonDiagnosticsOptions.json.copyWith(
            schemaRequestService: host.call,
          ),
        );
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          '{"\$schema":"./schemas/a.json","x":{"thing":{"leaf":1}}}',
          uri: _configUri,
        );
        expect(host.requests, <String>[_aUri, _bUri, _cUri]);
        expect(
          diagnostics.single.message,
          'Incorrect type. Expected "string".',
        );
        const String completeText =
            '{"\$schema":"./schemas/a.json","x":{"thing":{"|"}}}';
        final JsonCompletionList completion = await service.completeAsync(
          completeText.replaceFirst('|', ''),
          Position(1, completeText.indexOf('|') + 1),
          uri: _configUri,
        );
        expect(
          completion.items.map((JsonCompletionItem i) => i.label),
          contains('leaf'),
        );
        const String hoverText =
            '{"\$schema":"./schemas/a.json","x":{"thing":{"leaf":"v"}}}';
        final JsonHover? hover = await service.hoverAsync(
          hoverText,
          Position(1, hoverText.indexOf('leaf') + 3),
          uri: _configUri,
        );
        expect(hover?.upstreamMarkdown, 'Leaf from C');
        expect(host.requests, <String>[_aUri, _bUri, _cUri]);
      },
    );
  });
}
