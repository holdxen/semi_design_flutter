// Unit tests for JSON Schema `$ref` resolution.
//
// The behavior mirrors upstream `vscode-json-languageservice@5.3.11`
// `JSONSchemaService.resolveSchemaContent` (see
// `node_modules/vscode-json-languageservice/lib/esm/services/jsonSchemaService.js`
// and `extensions/json-language-features/server/src/jsonServer.ts` for the
// relative-path context): local JSON pointers (`#/definitions/...`,
// `#/$defs/...`, `~0`/`~1`, percent-decoded paths, list indices), `$anchor` /
// `$id: '#foo'` / legacy `id: '#foo'` anchors, chained and recursive
// references, sibling keyword merge, and external absolute/relative references
// against locally registered schemas, plus unsupported meta-schema feature
// tracking (`$recursiveRef`/`$dynamicRef` during traversal;
// `$recursiveAnchor`/`$dynamicAnchor` only when an anchor `$ref` triggers
// anchor collection) for the code 769 warning. Observable completion/hover/color
// parity with the real upstream implementation is asserted separately in
// `json_schema_refs_reference_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

const String _mainUri = 'https://example.com/schemas/main.json';
const String _sharedUri = 'https://example.com/schemas/shared.json';
const String _thirdUri = 'https://example.com/schemas/third.json';

JsonSchemaRefResolution _resolve(
  Map<String, Object?> schema, {
  String uri = _mainUri,
  List<JsonSchemaSource> registry = const <JsonSchemaSource>[],
}) {
  return JsonSchemaRefResolver.resolve(
    schema,
    schemaUri: uri,
    registry: registry,
  );
}

/// Looks up a nested value by string map keys, failing the test with a clear
/// message when the path is missing.
Object? _at(Object? root, List<String> path) {
  Object? current = root;
  for (final String key in path) {
    if (current is List) {
      final int? index = int.tryParse(key);
      expect(
        index,
        isNotNull,
        reason: 'expected a list index for $key in $path',
      );
      expect(
        index! >= 0 && index < current.length,
        isTrue,
        reason: 'list index $key out of range in $path',
      );
      current = current[index];
    } else {
      expect(
        current,
        isA<Map>(),
        reason: 'expected a map before $key in $path',
      );
      final Map<Object?, Object?> map = current! as Map<Object?, Object?>;
      expect(map.containsKey(key), isTrue, reason: 'missing $key in $path');
      current = map[key];
    }
  }
  return current;
}

void main() {
  group('local JSON pointers', () {
    test('resolves #/definitions and merges the target keys', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'person': <String, Object?>{
            'type': 'object',
            'title': 'Person',
            'description': 'A person record',
            'properties': <String, Object?>{
              'name': <String, Object?>{'type': 'string'},
            },
            'required': <Object?>['name'],
          },
        },
        'properties': <String, Object?>{
          'owner': <String, Object?>{r'$ref': '#/definitions/person'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> owner = _at(result.schema, <String>[
        'properties',
        'owner',
      ]) as Map<Object?, Object?>;
      expect(owner.containsKey(r'$ref'), isFalse);
      expect(owner['type'], 'object');
      expect(owner['title'], 'Person');
      expect(owner['description'], 'A person record');
      expect(_at(owner, <String>['properties', 'name', 'type']), 'string');
      expect(owner['required'], <Object?>['name']);
      expect(result.errors, isEmpty);
    });

    test('does not mutate the input schema or its nested maps', () {
      final Map<String, Object?> person = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'name': <String, Object?>{'type': 'string'},
        },
      };
      final Map<String, Object?> owner = <String, Object?>{
        r'$ref': '#/definitions/person',
      };
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{'person': person},
        'properties': <String, Object?>{'owner': owner},
      };

      final JsonSchemaRefResolution first = _resolve(schema);
      final JsonSchemaRefResolution second = _resolve(schema);

      expect(owner, <String, Object?>{r'$ref': '#/definitions/person'});
      expect(
        (schema['definitions']! as Map<Object?, Object?>)['person'],
        same(person),
      );
      expect(person.containsKey(r'$ref'), isFalse);

      final Map<Object?, Object?> firstOwner = _at(first.schema, <String>[
        'properties',
        'owner',
      ]) as Map<Object?, Object?>;
      final Map<Object?, Object?> secondOwner = _at(second.schema, <String>[
        'properties',
        'owner',
      ]) as Map<Object?, Object?>;
      expect(firstOwner['type'], 'object');
      expect(secondOwner['type'], 'object');
      // Separate deep copies per call, so later mutation of one resolved
      // schema cannot affect another.
      expect(firstOwner, isNot(same(secondOwner)));
      firstOwner['type'] = 'mutated';
      expect(secondOwner['type'], 'object');
    });

    test(r'resolves #/$defs and reuses one definition from several sites', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$defs': <String, Object?>{
          'tags': <String, Object?>{
            'type': 'array',
            'description': 'Tag list',
            'items': <String, Object?>{
              'type': 'string',
              'enum': <Object?>['red', 'green'],
            },
          },
        },
        'properties': <String, Object?>{
          'tags': <String, Object?>{r'$ref': r'#/$defs/tags'},
          'aliases': <String, Object?>{r'$ref': r'#/$defs/tags'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      for (final String property in <String>['tags', 'aliases']) {
        final Map<Object?, Object?> resolved = _at(result.schema, <String>[
          'properties',
          property,
        ]) as Map<Object?, Object?>;
        expect(resolved['type'], 'array');
        expect(resolved['description'], 'Tag list');
        expect(_at(resolved, <String>['items', 'enum']), <Object?>[
          'red',
          'green',
        ]);
        expect(resolved.containsKey(r'$ref'), isFalse);
      }
      expect(result.errors, isEmpty);
    });

    test('resolves a chain of local references (address -> city)', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'address': <String, Object?>{
            'type': 'object',
            'description': 'Address',
            'properties': <String, Object?>{
              'street': <String, Object?>{'type': 'string'},
              'city': <String, Object?>{r'$ref': '#/definitions/city'},
            },
          },
          'city': <String, Object?>{
            'type': 'string',
            'description': 'City name',
            'default': 'Springfield',
          },
        },
        'properties': <String, Object?>{
          'address': <String, Object?>{r'$ref': '#/definitions/address'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> address = _at(result.schema, <String>[
        'properties',
        'address',
      ]) as Map<Object?, Object?>;
      expect(address['description'], 'Address');
      final Map<Object?, Object?> city =
          _at(address, <String>['properties', 'city']) as Map<Object?, Object?>;
      expect(city['type'], 'string');
      expect(city['description'], 'City name');
      expect(city['default'], 'Springfield');
      expect(city.containsKey(r'$ref'), isFalse);
      expect(result.errors, isEmpty);
    });

    test('resolves ~0/~1 escapes and percent-encoded pointers', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'a/b': <String, Object?>{'type': 'string', 'description': 'slash'},
          'a~b': <String, Object?>{'type': 'number', 'description': 'tilde'},
          'a b': <String, Object?>{'type': 'boolean', 'description': 'space'},
        },
        'properties': <String, Object?>{
          'slash': <String, Object?>{r'$ref': '#/definitions/a~1b'},
          'tilde': <String, Object?>{r'$ref': '#/definitions/a~0b'},
          'space': <String, Object?>{r'$ref': '#/definitions/a%20b'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(
        _at(result.schema, <String>['properties', 'slash', 'type']),
        'string',
      );
      expect(
        _at(result.schema, <String>['properties', 'slash', 'description']),
        'slash',
      );
      expect(
        _at(result.schema, <String>['properties', 'tilde', 'type']),
        'number',
      );
      expect(
        _at(result.schema, <String>['properties', 'tilde', 'description']),
        'tilde',
      );
      expect(
        _at(result.schema, <String>['properties', 'space', 'type']),
        'boolean',
      );
      expect(
        _at(result.schema, <String>['properties', 'space', 'description']),
        'space',
      );
      expect(result.errors, isEmpty);
    });

    test('resolves a pointer that walks through a list (allOf/1)', () {
      final Map<String, Object?> schema = <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{'type': 'object'},
          <String, Object?>{'type': 'string', 'description': 'Second'},
        ],
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/allOf/1'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x['type'], 'string');
      expect(x['description'], 'Second');
      expect(result.errors, isEmpty);
    });

    test(r'root-level $ref is merged into the root and siblings are kept', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$ref': '#/definitions/root',
        'title': 'Root sibling',
        'definitions': <String, Object?>{
          'root': <String, Object?>{
            'type': 'object',
            'description': 'Root target',
            'properties': <String, Object?>{
              'a': <String, Object?>{'type': 'string'},
            },
          },
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.schema.containsKey(r'$ref'), isFalse);
      expect(result.schema['type'], 'object');
      expect(result.schema['description'], 'Root target');
      expect(result.schema['title'], 'Root sibling');
      expect(_at(result.schema, <String>['properties', 'a', 'type']), 'string');
      expect(result.errors, isEmpty);
    });

    test('a "#" reference merges the root schema into the node', () {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'description': 'Root description',
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x['type'], 'object');
      expect(x['description'], 'Root description');
      expect(x.containsKey(r'$ref'), isFalse);
      // `merge(root, root)` copies the root's `properties` map reference.
      expect(
        (x['properties']! as Map<Object?, Object?>).containsKey('x'),
        isTrue,
      );
      expect(result.errors, isEmpty);
    });
  });

  group('sibling keyword merge', () {
    test('target keys override siblings; other sibling keys survive', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'person': <String, Object?>{
            'type': 'object',
            'title': 'Target title',
            'description': 'Target description',
            'properties': <String, Object?>{
              'name': <String, Object?>{'type': 'string'},
            },
          },
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{
            r'$ref': '#/definitions/person',
            'title': 'Sibling title',
            'description': 'Sibling description',
            'default': 1,
          },
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      // Upstream merges the target over the node holding the `$ref`.
      expect(x['title'], 'Target title');
      expect(x['description'], 'Target description');
      // Keys the target does not define are not touched.
      expect(x['default'], 1);
      expect(x['type'], 'object');
      expect(result.errors, isEmpty);
    });

    test(r'id/$id from the target are not merged', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'def': <String, Object?>{
            r'$id': 'https://example.com/schemas/def.json',
            'id': 'legacy-id',
            'type': 'string',
          },
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/definitions/def'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x['type'], 'string');
      expect(x.containsKey(r'$id'), isFalse);
      expect(x.containsKey('id'), isFalse);
    });
  });

  group('anchors', () {
    test(r'resolves $anchor references', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'anchored': <String, Object?>{
            r'$anchor': 'personAnchor',
            'type': 'object',
            'description': 'Anchored person',
            'properties': <String, Object?>{
              'nick': <String, Object?>{'type': 'string'},
            },
          },
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#personAnchor'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x['type'], 'object');
      expect(x['description'], 'Anchored person');
      expect(_at(x, <String>['properties', 'nick', 'type']), 'string');
      // Upstream `merge` copies every key except id/$id, `$anchor` included.
      expect(x[r'$anchor'], 'personAnchor');
      expect(result.errors, isEmpty);
    });

    test(r'resolves $id: "#foo" and legacy id: "#foo" anchors', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'byId': <String, Object?>{
            r'$id': '#idAnchor',
            'type': 'object',
            'description': 'Id anchored',
          },
          'byLegacyId': <String, Object?>{
            'id': '#legacyAnchor',
            'type': 'object',
            'description': 'Legacy anchored',
          },
        },
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$ref': '#idAnchor'},
          'b': <String, Object?>{r'$ref': '#legacyAnchor'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(
        _at(result.schema, <String>['properties', 'a', 'description']),
        'Id anchored',
      );
      expect(
        _at(result.schema, <String>['properties', 'b', 'description']),
        'Legacy anchored',
      );
      expect(result.errors, isEmpty);
    });

    test(r'falls back to $anchor when $id is a non-anchor URI', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'def': <String, Object?>{
            r'$id': 'https://example.com/schemas/other.json',
            r'$anchor': 'otherAnchor',
            'type': 'string',
          },
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#otherAnchor'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(_at(result.schema, <String>['properties', 'x', 'type']), 'string');
      expect(result.errors, isEmpty);
    });

    test('duplicate anchors report an error; the first traversed wins', () {
      // Upstream `traverseNodes` is a LIFO stack over map entries, so the
      // *last* definition in insertion order is visited first.
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'first': <String, Object?>{
            r'$anchor': 'dup',
            'type': 'object',
            'description': 'First anchor',
          },
          'second': <String, Object?>{
            r'$anchor': 'dup',
            'type': 'object',
            'description': 'Second anchor',
          },
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#dup'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.errors, <String>["Duplicate anchor declaration: 'dup'"]);
      expect(
        _at(result.schema, <String>['properties', 'x', 'description']),
        'Second anchor',
      );
    });
  });

  group('chained and recursive references', () {
    test('chained references A -> B -> C resolve transitively', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'a': <String, Object?>{r'$ref': '#/definitions/b'},
          'b': <String, Object?>{r'$ref': '#/definitions/c'},
          'c': <String, Object?>{'type': 'string', 'description': 'C'},
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/definitions/a'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(
        _at(result.schema, <String>['properties', 'x', 'description']),
        'C',
      );
      expect(
        _at(result.schema, <String>['definitions', 'a', 'description']),
        'C',
      );
      expect(
        _at(result.schema, <String>['definitions', 'b', 'description']),
        'C',
      );
      expect(result.errors, isEmpty);
    });

    test('cyclic local references do not hang', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'a': <String, Object?>{r'$ref': '#/definitions/b'},
          'b': <String, Object?>{r'$ref': '#/definitions/a'},
        },
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/definitions/a'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x.containsKey(r'$ref'), isFalse);
    });

    test('a self-referential definition resolves one level and terminates', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'node': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'next': <String, Object?>{r'$ref': '#/definitions/node'},
            },
          },
        },
        'properties': <String, Object?>{
          'root': <String, Object?>{r'$ref': '#/definitions/node'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final Object? root = _at(result.schema, <String>['properties', 'root']);
      expect(_at(root, <String>['type']), 'object');
      expect(_at(root, <String>['properties', 'next', 'type']), 'object');
      // `next` -- and `root` -- point back at the same properties map, like
      // upstream's cyclic merge; walking two more levels still works.
      expect(
        _at(root, <String>['properties', 'next', 'properties', 'next', 'type']),
        'object',
      );
      expect(result.errors, isEmpty);
    });
  });

  group('external references', () {
    Map<String, Object?> sharedSchema() => <String, Object?>{
      'definitions': <String, Object?>{
        'shared': <String, Object?>{
          'type': 'object',
          'description': 'Shared object',
          'properties': <String, Object?>{
            'id': <String, Object?>{'type': 'string'},
            'inner': <String, Object?>{r'$ref': '#/definitions/inner'},
          },
        },
        'inner': <String, Object?>{
          'type': 'number',
          'description': 'Inner number',
        },
        'anchored': <String, Object?>{
          r'$anchor': 'sharedAnchor',
          'type': 'boolean',
          'description': 'Shared anchor',
        },
      },
      'properties': <String, Object?>{
        'top': <String, Object?>{'type': 'string', 'description': 'Top'},
      },
    };

    Map<String, Object?> thirdSchema() => <String, Object?>{
      'definitions': <String, Object?>{
        'leaf': <String, Object?>{'type': 'boolean', 'description': 'Leaf'},
      },
    };

    List<JsonSchemaSource> registry({
      Map<String, Object?>? shared,
      String sharedUri = _sharedUri,
    }) {
      return <JsonSchemaSource>[
        JsonSchemaSource(uri: _sharedUri, schema: shared ?? sharedSchema()),
        JsonSchemaSource(uri: _thirdUri, schema: thirdSchema()),
      ];
    }

    test('resolves an absolute external pointer', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry(),
      );
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x['type'], 'object');
      expect(x['description'], 'Shared object');
      expect(_at(x, <String>['properties', 'id', 'type']), 'string');
      expect(result.errors, isEmpty);
    });

    test('resolves a whole external schema when the ref has no fragment', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': _sharedUri},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry(),
      );
      expect(
        _at(result.schema, <String>[
          'properties',
          'x',
          'properties',
          'top',
          'description',
        ]),
        'Top',
      );
      expect(
        _at(result.schema, <String>[
          'properties',
          'x',
          'definitions',
          'shared',
          'type',
        ]),
        'object',
      );
      expect(result.errors, isEmpty);
    });

    test('resolves relative external refs against the schema URI', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'dotSlash': <String, Object?>{
            r'$ref': './shared.json#/definitions/shared',
          },
          'bare': <String, Object?>{r'$ref': 'shared.json#/definitions/shared'},
          'parent': <String, Object?>{
            r'$ref': '../schemas/shared.json#/definitions/shared',
          },
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry(),
      );
      for (final String property in <String>['dotSlash', 'bare', 'parent']) {
        expect(
          _at(result.schema, <String>['properties', property, 'description']),
          'Shared object',
          reason: property,
        );
      }
      expect(result.errors, isEmpty);
    });

    test('resolves a relative ref from a nested schema URI (../)', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '../shared.json#/definitions/shared'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        uri: 'https://example.com/schemas/sub/main.json',
        registry: registry(),
      );
      expect(
        _at(result.schema, <String>['properties', 'x', 'description']),
        'Shared object',
      );
      expect(result.errors, isEmpty);
    });

    test('resolves relative external refs for file:// schema URIs', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object>{r'$ref': './shared.json#/definitions/shared'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        uri: 'file:///workspace/schemas/main.json',
        registry: <JsonSchemaSource>[
          JsonSchemaSource(
            uri: 'file:///workspace/schemas/shared.json',
            schema: sharedSchema(),
          ),
        ],
      );
      expect(
        _at(result.schema, <String>['properties', 'x', 'description']),
        'Shared object',
      );
      expect(result.errors, isEmpty);
    });

    test(
      'nested local refs inside an external target use the external context',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'definitions': <String, Object?>{
            'mainInner': <String, Object?>{
              'type': 'string',
              'description': 'Main inner (must not be used)',
            },
          },
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
          },
        };
        final JsonSchemaRefResolution result = _resolve(
          schema,
          registry: registry(),
        );
        final Object? inner = _at(result.schema, <String>[
          'properties',
          'x',
          'properties',
          'inner',
        ]);
        expect(_at(inner, <String>['type']), 'number');
        expect(_at(inner, <String>['description']), 'Inner number');
        expect(result.errors, isEmpty);
      },
    );

    test('resolves an external anchor', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '$_sharedUri#sharedAnchor'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry(),
      );
      expect(
        _at(result.schema, <String>['properties', 'x', 'description']),
        'Shared anchor',
      );
      expect(result.errors, isEmpty);
    });

    test(
      'matches registry URIs after normalization (trailing #, host case)',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
          },
        };
        final JsonSchemaRefResolution result = _resolve(
          schema,
          registry: <JsonSchemaSource>[
            JsonSchemaSource(
              uri: 'https://Example.COM/schemas/shared.json#',
              schema: sharedSchema(),
            ),
          ],
        );
        expect(
          _at(result.schema, <String>['properties', 'x', 'description']),
          'Shared object',
        );
        expect(result.errors, isEmpty);
      },
    );

    test('unregistered external schema records upstream-shaped errors', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{
            r'$ref': 'https://example.com/schemas/missing.json#/definitions/x',
          },
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.errors, <String>[
        "Problems loading reference "
            "'https://example.com/schemas/missing.json#/definitions/x': "
            "Unable to load schema from "
            "'https://example.com/schemas/missing.json'. "
            'No schema request service available',
        "\$ref '/definitions/x' in "
            "'https://example.com/schemas/missing.json' can not be resolved.",
      ]);
      final Map<Object?, Object?> x = _at(result.schema, <String>[
        'properties',
        'x',
      ]) as Map<Object?, Object?>;
      expect(x, isEmpty);
    });

    test(
      'unregistered whole-schema external ref records only the load error',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'properties': <String, Object?>{
            'x': <String, Object?>{
              r'$ref': 'https://example.com/schemas/missing.json',
            },
          },
        };
        final JsonSchemaRefResolution result = _resolve(schema);
        // Upstream merges an empty `{}` unresolved schema for a whole-schema
        // reference; there is no second "$ref ... can not be resolved" error.
        expect(result.errors, <String>[
          "Problems loading reference "
              "'https://example.com/schemas/missing.json': "
              "Unable to load schema from "
              "'https://example.com/schemas/missing.json'. "
              'No schema request service available',
        ]);
        expect(
          _at(result.schema, <String>['properties', 'x']),
          <String, Object?>{},
        );
      },
    );

    test('a registry entry with null schema is unavailable locally', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: <JsonSchemaSource>[const JsonSchemaSource(uri: _sharedUri)],
      );
      expect(result.errors, hasLength(2));
      expect(result.errors.first, contains('Problems loading reference'));
      expect(
        result.errors.last,
        "\$ref '/definitions/shared' in '$_sharedUri' can not be resolved.",
      );
    });

    test('resolves a chain main -> shared -> third via relative ref', () {
      final Map<String, Object?> shared = sharedSchema();
      final Map<Object?, Object?> sharedDef =
          (shared['definitions']! as Map<Object?, Object?>)['shared']!
              as Map<Object?, Object?>;
      (sharedDef['properties']! as Map<Object?, Object?>)['leaf'] =
          <String, Object?>{r'$ref': 'third.json#/definitions/leaf'};
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry(shared: shared),
      );
      expect(
        _at(result.schema, <String>[
          'properties',
          'x',
          'properties',
          'leaf',
          'description',
        ]),
        'Leaf',
      );
      expect(
        _at(result.schema, <String>[
          'properties',
          'x',
          'properties',
          'leaf',
          'type',
        ]),
        'boolean',
      );
      expect(result.errors, isEmpty);
    });
  });

  group('traversal keywords', () {
    test(r'resolves $refs under every schema-bearing keyword', () {
      Map<String, Object?> ref() => <String, Object?>{
        r'$ref': r'#/$defs/string',
      };
      final Map<String, Object?> schema = <String, Object?>{
        r'$defs': <String, Object?>{
          'string': <String, Object?>{
            'type': 'string',
            'description': 'resolved',
          },
        },
        'additionalItems': ref(),
        'additionalProperties': ref(),
        'not': ref(),
        'contains': ref(),
        'propertyNames': ref(),
        'if': ref(),
        'then': ref(),
        'else': ref(),
        'unevaluatedItems': ref(),
        'unevaluatedProperties': ref(),
        'definitions': <String, Object?>{'d': ref()},
        'properties': <String, Object?>{'p': ref()},
        'patternProperties': <String, Object?>{'^x': ref()},
        'dependencies': <String, Object?>{'dep': ref()},
        'dependentSchemas': <String, Object?>{'dep2': ref()},
        'anyOf': <Object?>[ref()],
        'allOf': <Object?>[ref()],
        'oneOf': <Object?>[ref()],
        'prefixItems': <Object?>[ref()],
        // Array-form `items` and object-form `items`.
        'items': <Object?>[ref(), ref()],
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      final List<List<String>> paths = <List<String>>[
        <String>['additionalItems'],
        <String>['additionalProperties'],
        <String>['not'],
        <String>['contains'],
        <String>['propertyNames'],
        <String>['if'],
        <String>['then'],
        <String>['else'],
        <String>['unevaluatedItems'],
        <String>['unevaluatedProperties'],
        <String>['definitions', 'd'],
        <String>['properties', 'p'],
        <String>['patternProperties', '^x'],
        <String>['dependencies', 'dep'],
        <String>['dependentSchemas', 'dep2'],
        <String>['anyOf', '0'],
        <String>['allOf', '0'],
        <String>['oneOf', '0'],
        <String>['prefixItems', '0'],
        <String>['items', '0'],
        <String>['items', '1'],
      ];
      for (final List<String> path in paths) {
        expect(
          _at(result.schema, <String>[...path, 'type']),
          'string',
          reason: path.join('/'),
        );
        expect(
          _at(result.schema, <String>[...path, 'description']),
          'resolved',
          reason: path.join('/'),
        );
      }
      // The definition itself is untouched.
      expect(
        _at(result.schema, <String>[r'$defs', 'string', 'type']),
        'string',
      );
      expect(result.errors, isEmpty);
    });

    test(r'resolves $refs inside object-form items', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{
          'item': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'id': <String, Object?>{'type': 'integer'},
            },
          },
        },
        'properties': <String, Object?>{
          'list': <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{r'$ref': '#/definitions/item'},
          },
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(
        _at(result.schema, <String>[
          'properties',
          'list',
          'items',
          'properties',
          'id',
          'type',
        ]),
        'integer',
      );
      expect(result.errors, isEmpty);
    });
  });

  group('resolution errors and edge cases', () {
    test('unresolved local pointer message', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/definitions/missing'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.errors, <String>[
        "\$ref '/definitions/missing' in '$_mainUri' can not be resolved.",
      ]);
      expect(
        _at(result.schema, <String>['properties', 'x']),
        <String, Object?>{},
      );
    });

    test('missing file:// external schema displays the filesystem path', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object>{r'$ref': './missing.json#/definitions/x'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(
        schema,
        uri: 'file:///workspace/schemas/main.json',
      );
      expect(result.errors, <String>[
        "Problems loading reference "
            "'file:///workspace/schemas/missing.json#/definitions/x': "
            "Unable to load schema from "
            "'/workspace/schemas/missing.json'. "
            'No schema request service available',
        "\$ref '/definitions/x' in "
            "'file:///workspace/schemas/missing.json' can not be resolved.",
      ]);
    });

    test('unresolved anchor message', () {
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#nope'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.errors, <String>[
        "\$ref 'nope' in '$_mainUri' can not be resolved.",
      ]);
    });

    test('falsy pointer target is an error; boolean true merges nothing', () {
      final Map<String, Object?> schema = <String, Object?>{
        'definitions': <String, Object?>{'no': false, 'yes': true},
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#/definitions/no'},
          'y': <String, Object?>{r'$ref': '#/definitions/yes'},
        },
      };
      final JsonSchemaRefResolution result = _resolve(schema);
      expect(result.errors, <String>[
        "\$ref '/definitions/no' in '$_mainUri' can not be resolved.",
      ]);
      expect(
        _at(result.schema, <String>['properties', 'x']),
        <String, Object?>{},
      );
      expect(
        _at(result.schema, <String>['properties', 'y']),
        <String, Object?>{},
      );
    });

    test(r'empty or malformed $ref values are left alone', () {
      final Map<String, Object?> empty = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': ''},
        },
      };
      final JsonSchemaRefResolution emptyResult = _resolve(empty);
      expect(emptyResult.errors, isEmpty);
      expect(emptyResult.schema, empty);

      final Map<String, Object?> malformed = <String, Object?>{
        'properties': <String, Object?>{
          'x': <String, Object?>{r'$ref': '#%zz'},
        },
      };
      final JsonSchemaRefResolution malformedResult = _resolve(malformed);
      expect(malformedResult.errors, <String>[
        "\$ref '%zz' in '$_mainUri' can not be resolved.",
      ]);
      expect(
        _at(malformedResult.schema, <String>['properties', 'x']),
        <String, Object?>{},
      );
    });

    test('the input schema map is never mutated for external refs either', () {
      final Map<String, Object?> owner = <String, Object?>{
        r'$ref': '$_sharedUri#/definitions/shared',
      };
      final Map<String, Object?> schema = <String, Object?>{
        'properties': <String, Object?>{'x': owner},
      };
      final List<JsonSchemaSource> registry = <JsonSchemaSource>[
        JsonSchemaSource(
          uri: _sharedUri,
          schema: <String, Object?>{
            'definitions': <String, Object?>{
              'shared': <String, Object?>{
                'type': 'object',
                'description': 'Shared object',
              },
            },
          },
        ),
      ];
      final JsonSchemaRefResolution result = _resolve(
        schema,
        registry: registry,
      );
      expect(result.errors, isEmpty);
      expect(owner, <String, Object?>{
        r'$ref': '$_sharedUri#/definitions/shared',
      });
    });
  });

  group('JsonSchemaResolver integration', () {
    test(r'$schema-selected schema is resolved without a document URI', () {
      final Map<String, Object?> mainSchema = <String, Object?>{
        'definitions': <String, Object?>{
          'person': <String, Object?>{
            'type': 'object',
            'description': 'A person record',
            'properties': <String, Object?>{
              'name': <String, Object?>{'type': 'string'},
            },
          },
        },
        'properties': <String, Object?>{
          'owner': <String, Object?>{r'$ref': '#/definitions/person'},
        },
      };
      final Map<String, Object?> shared = <String, Object?>{
        'definitions': <String, Object?>{
          'shared': <String, Object?>{
            'type': 'string',
            'description': 'From shared',
          },
        },
      };
      mainSchema['properties'] = <String, Object?>{
        'owner': <String, Object?>{r'$ref': '#/definitions/person'},
        'remote': <String, Object?>{r'$ref': '$_sharedUri#/definitions/shared'},
      };
      final List<JsonSchemaAssociation> associations = <JsonSchemaAssociation>[
        JsonSchemaAssociation(
          uri: _mainUri,
          fileMatch: const <String>[],
          schema: mainSchema,
        ),
        JsonSchemaAssociation(uri: _sharedUri, schema: shared),
      ];
      final JsonDocument document = JsonParser.parse(
        JsonTextDocument(
          '{"\$schema": "$_mainUri", "owner": {}, "remote": "x"}',
        ),
        languageId: 'json',
        collectComments: true,
      );
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: document,
        schemas: associations,
      );
      expect(resolution.hasDollarSchema, isTrue);
      expect(resolution.isPresent, isTrue);
      expect(resolution.schemas, hasLength(1));
      expect(
        _at(resolution.schemas.single, <String>[
          'properties',
          'owner',
          'description',
        ]),
        'A person record',
      );
      expect(
        _at(resolution.schemas.single, <String>[
          'properties',
          'remote',
          'description',
        ]),
        'From shared',
      );
      expect(resolution.resolveErrors, isEmpty);
      // Caller-owned association schemas remain un-resolved.
      expect(
        (mainSchema['properties']! as Map<Object?, Object?>)['owner'],
        <String, Object?>{r'$ref': '#/definitions/person'},
      );
    });

    test(
      'fileMatch-selected schema resolves refs and exposes resolve errors',
      () {
        final Map<String, Object?> mainSchema = <String, Object?>{
          'definitions': <String, Object?>{
            'ok': <String, Object?>{'type': 'string'},
          },
          'properties': <String, Object?>{
            'a': <String, Object?>{r'$ref': '#/definitions/ok'},
            'b': <String, Object?>{r'$ref': '#/definitions/missing'},
          },
        };
        final List<JsonSchemaAssociation> associations =
            <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: _mainUri,
                fileMatch: <String>['*.json'],
                schema: mainSchema,
              ),
            ];
        final JsonDocument document = JsonParser.parse(
          JsonTextDocument('{"a": "x", "b": 1}'),
          languageId: 'json',
          collectComments: true,
        );
        final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
          document: document,
          uri: 'file:///test.json',
          schemas: associations,
        );
        expect(resolution.hasDollarSchema, isFalse);
        expect(
          _at(resolution.schemas.single, <String>['properties', 'a', 'type']),
          'string',
        );
        expect(
          _at(resolution.schemas.single, <String>['properties', 'b']),
          <String, Object?>{},
        );
        expect(resolution.resolveErrors, <String>[
          "\$ref '/definitions/missing' in '$_mainUri' can not be resolved.",
        ]);
      },
    );

    test('no matched schema => empty schemas and no resolve errors', () {
      final JsonDocument document = JsonParser.parse(
        JsonTextDocument('{"a": 1}'),
        languageId: 'json',
        collectComments: true,
      );
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: document,
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _mainUri,
            fileMatch: <String>['*.yaml'],
            schema: <String, Object?>{
              'properties': <String, Object?>{
                'a': <String, Object?>{r'$ref': '#/definitions/missing'},
              },
            },
          ),
        ],
      );
      expect(resolution.schemas, isEmpty);
      expect(resolution.isPresent, isFalse);
      expect(resolution.resolveErrors, isEmpty);
    });
  });

  group('unsupported meta-schema features (upstream usesUnsupportedFeatures)', () {
    test('records \$recursiveRef / \$dynamicRef in LIFO traversal order', () {
      final JsonSchemaRefResolution result = _resolve(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$dynamicRef': '#x'},
          'b': <String, Object?>{r'$recursiveRef': '#'},
        },
      });
      expect(result.errors, isEmpty);
      // `properties` children are pushed in key order and popped last-first by
      // upstream `traverseNodes`, so `b` is visited before `a`.
      expect(result.unsupportedFeatures, <String>[
        r'$recursiveRef',
        r'$dynamicRef',
      ]);
      // The keywords stay in the resolved schema and are ignored by validation.
      expect(
        _at(result.schema, <String>['properties', 'a', r'$dynamicRef']),
        '#x',
      );
    });

    test('same-node order is \$recursiveRef then \$dynamicRef', () {
      final JsonSchemaRefResolution result = _resolve(<String, Object?>{
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$recursiveRef': '#', r'$dynamicRef': '#x'},
        },
      });
      expect(result.unsupportedFeatures, <String>[
        r'$recursiveRef',
        r'$dynamicRef',
      ]);
    });

    test('features are deduplicated in insertion order', () {
      final JsonSchemaRefResolution result = _resolve(<String, Object?>{
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$dynamicRef': '#x'},
          'b': <String, Object?>{r'$dynamicRef': '#y'},
          'c': <String, Object?>{r'$recursiveRef': '#'},
        },
      });
      expect(result.unsupportedFeatures, <String>[
        r'$recursiveRef',
        r'$dynamicRef',
      ]);
    });

    test('a falsy \$recursiveRef / \$dynamicRef is not recorded', () {
      final JsonSchemaRefResolution result = _resolve(<String, Object?>{
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$dynamicRef': ''},
          'b': <String, Object?>{r'$recursiveRef': false},
        },
      });
      expect(result.unsupportedFeatures, isEmpty);
    });

    test('anchor keywords are only recorded when collectAnchors runs', () {
      // No anchor `$ref`: anchors are never collected, so no features.
      final JsonSchemaRefResolution unusedAnchors = _resolve(<String, Object?>{
        'type': 'object',
        r'$recursiveAnchor': true,
        r'$dynamicAnchor': 'x',
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'number'},
        },
      });
      expect(unusedAnchors.unsupportedFeatures, isEmpty);

      // An anchor `$ref` triggers `collectAnchors` over the whole root tree.
      final JsonSchemaRefResolution anchorRef = _resolve(<String, Object?>{
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$ref': '#foo'},
        },
        'definitions': <String, Object?>{
          'd': <String, Object?>{
            r'$anchor': 'foo',
            r'$recursiveAnchor': true,
            'type': 'number',
          },
        },
      });
      expect(anchorRef.errors, isEmpty);
      expect(anchorRef.unsupportedFeatures, <String>[r'$recursiveAnchor']);

      // A pointer `$ref` does not call `collectAnchors`.
      final JsonSchemaRefResolution pointerRef = _resolve(<String, Object?>{
        r'$defs': <String, Object?>{
          'd': <String, Object?>{r'$dynamicAnchor': 'foo', 'type': 'number'},
        },
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$ref': '#/\$defs/d'},
        },
      });
      expect(pointerRef.errors, isEmpty);
      expect(pointerRef.unsupportedFeatures, isEmpty);
    });

    test('features from an external \$ref target are collected', () {
      final JsonSchemaRefResolution result = _resolve(
        <String, Object?>{r'$ref': _sharedUri},
        registry: <JsonSchemaSource>[
          JsonSchemaSource(
            uri: _sharedUri,
            schema: <String, Object?>{r'$dynamicRef': '#x', 'type': 'number'},
          ),
        ],
      );
      expect(result.errors, isEmpty);
      expect(result.unsupportedFeatures, <String>[r'$dynamicRef']);
      expect(result.schema['type'], 'number');
    });
  });

  group('onResolvedHandle recorder (wave140)', () {
    test(
      'reports every touched handle with its mutated working copy',
      () async {
        final Map<String, Map<String, Object?>> observed =
            <String, Map<String, Object?>>{};
        final Map<String, Object?> branchSchema = <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'x': <String, Object?>{r'$ref': _thirdUri},
          },
        };
        final Map<String, Object?> root = <String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{r'$ref': _sharedUri},
          ],
        };
        Future<JsonSchemaRefLoad> load(String uri) async {
          if (uri == _thirdUri) {
            return const JsonSchemaRefLoad(
              schema: <String, Object?>{'type': 'string'},
            );
          }
          throw StateError('unexpected load $uri');
        }

        final JsonSchemaRefResolution result =
            await JsonSchemaRefResolver.resolveAsync(
              root,
              schemaUri: _mainUri,
              registry: <JsonSchemaSource>[
                JsonSchemaSource(uri: _sharedUri, schema: branchSchema),
              ],
              loadSchema: load,
              onResolvedHandle: (String uri, Map<String, Object?> schema) {
                observed[uri] = schema;
              },
            );
        expect(result.errors, isEmpty);

        // Caller-owned maps stay untouched: the resolver works on clones.
        expect(
          ((branchSchema['properties']! as Map<Object?, Object?>)['x']!
              as Map<Object?, Object?>)[r'$ref'],
          _thirdUri,
        );
        expect(
          ((root['allOf']! as List<Object?>)[0]!
              as Map<Object?, Object?>)[r'$ref'],
          _sharedUri,
        );

        // The recorder observed the root, the inline branch and the loaded target.
        expect(
          observed.keys,
          containsAll(<String>[_mainUri, _sharedUri, _thirdUri]),
        );
        // The branch working copy was mutated in place: its properties.x holds
        // the merged target content with no $ref left.
        final Map<Object?, Object?> x =
            (observed[_sharedUri]!['properties']!
                    as Map<Object?, Object?>)['x']!
                as Map<Object?, Object?>;
        expect(x.containsKey(r'$ref'), isFalse);
        expect(x['type'], 'string');
        // The recorded working copy shares its nested maps with the resolved root.
        final Map<Object?, Object?> entry =
            (result.schema['allOf']! as List<Object?>)[0]!
                as Map<Object?, Object?>;
        expect(
          identical(entry['properties'], observed[_sharedUri]!['properties']),
          isTrue,
        );
        // The loaded target handle's working copy is its raw loaded content.
        expect(observed[_thirdUri]!['type'], 'string');
      },
    );
  });
}
