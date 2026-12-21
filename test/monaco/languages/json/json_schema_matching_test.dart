// Unit tests for schema *matching* combinators in `JsonSchemaMatcher`.
//
// Upstream `JSONDocument.getMatchingSchemas(schema, focusOffset, exclude)` is
// the `validate` traversal run with a `SchemaCollector`
// (`vscode-json-languageservice@5.3.11`, `parser/jsonParser.js:280-289`,
// `:333-414`, `:643-780`, `:777-985`). These tests pin the matcher-level
// contract directly:
//   * `not` marks every submatch `inverted` (completion/hover filter them);
//     nested `not` toggles the flag twice;
//   * `if` contributes always, `then`/`else` only for the selected branch;
//   * `dependentSchemas` / legacy `dependencies` contribute only when the
//     trigger property is present (a present property with a null value still
//     triggers);
//   * `anyOf` / `oneOf` select the best branch by validation result metrics
//     and merge equally valid/equally invalid branches;
//   * `focusOffset`/`exclude` filtering and combined (`allOf`) schema matching;
//   * matching follows the schema root's draft for array-form `items`;
//   * `contains` validates items with a no-op collector, so it contributes no
//     item matches;
//   * `unevaluatedItems`/`unevaluatedProperties` schemas match the item/value
//     nodes upstream leaves unprocessed (`false` contributes no match), and
//     `contains` marks items processed for `unevaluatedItems` only in
//     2020-12+ (2019-09 still matches them through `unevaluatedItems`).
//
// The observable completion/hover consequences are covered against the
// upstream-captured reference in `json_schema_matching_reference_test.dart`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

JsonDocument _parse(String text) => JsonLanguageService().parse(text);

JsonNode _valueNodeAt(JsonDocument doc, String text, String literal) {
  final int index = text.indexOf(literal);
  if (index < 0) {
    throw StateError('literal $literal not found in $text');
  }
  final JsonNode? node = doc.getNodeFromOffset(index + 1);
  if (node == null) {
    throw StateError('no node at literal $literal in $text');
  }
  return node;
}

/// Descriptions of the non-inverted schemas matching the node at [literal].
List<String?> _descriptionsFor(
  JsonDocument doc,
  String text,
  List<Map<String, Object?>> schemas,
  String literal,
) {
  final JsonNode node = _valueNodeAt(doc, text, literal);
  return <String?>[
    for (final JsonSchemaMatch match
        in JsonSchemaMatcher.matchingSchemasForNode(doc.root!, schemas, node))
      match.schema['description'] as String?,
  ];
}

void main() {
  group('not', () {
    const Map<String, Object?> schema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'allowed': <String, Object?>{
          'type': 'string',
          'description': 'Allowed',
        },
        'shared': <String, Object?>{
          'type': 'string',
          'description': 'Positive shared',
        },
      },
      'not': <String, Object?>{
        'properties': <String, Object?>{
          'forbidden': <String, Object?>{
            'type': 'string',
            'description': 'Forbidden field',
          },
          'shared': <String, Object?>{
            'type': 'string',
            'description': 'Shadowed by not',
          },
        },
        'required': <String>['forbidden'],
      },
    };

    test('submatches inside not are inverted and filtered by the node API', () {
      const String text = '{"shared":"x","forbidden":"y"}';
      final JsonDocument doc = _parse(text);
      final JsonNode forbidden = _valueNodeAt(doc, text, '"y"');
      final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
        focusOffset: forbidden.offset,
      );
      final List<JsonSchemaMatch> forbiddenMatches = raw
          .where((JsonSchemaMatch m) => m.node == forbidden)
          .toList();
      expect(forbiddenMatches, isNotEmpty);
      expect(
        forbiddenMatches.every((JsonSchemaMatch m) => m.inverted),
        isTrue,
        reason: 'matches under `not` must be inverted',
      );
      expect(
        forbiddenMatches.map((JsonSchemaMatch m) => m.schema['description']),
        contains('Forbidden field'),
      );
      expect(
        JsonSchemaMatcher.matchingSchemasForNode(
          doc.root!,
          <Map<String, Object?>>[schema],
          forbidden,
        ),
        isEmpty,
        reason: 'inverted matches are ignored by completion/hover',
      );
    });

    test('the positive schema outside not still matches', () {
      const String text = '{"shared":"x","forbidden":"y"}';
      final JsonDocument doc = _parse(text);
      final JsonNode shared = _valueNodeAt(doc, text, '"x"');
      final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
        focusOffset: shared.offset,
      );
      // The inverted "Shadowed by not" match is collected first (from the
      // not branch), then the positive root-properties match.
      final List<JsonSchemaMatch> sharedMatches = raw
          .where((JsonSchemaMatch m) => m.node == shared)
          .toList();
      expect(sharedMatches.map((JsonSchemaMatch m) => m.inverted), <bool>[
        true,
        false,
      ]);
      expect(
        JsonSchemaMatcher.matchingSchemasForNode(
          doc.root!,
          <Map<String, Object?>>[schema],
          shared,
        ).map((JsonSchemaMatch m) => m.schema['description']).toList(),
        <String?>['Positive shared'],
      );
    });

    test('nested not toggles inverted twice and yields positive matches', () {
      const Map<String, Object?> schema = <String, Object?>{
        'not': <String, Object?>{
          'not': <String, Object?>{
            'properties': <String, Object?>{
              'x': <String, Object?>{
                'type': 'string',
                'description': 'Double negated',
              },
            },
          },
        },
      };
      const String text = '{"x":"abc"}';
      final JsonDocument doc = _parse(text);
      final JsonNode x = _valueNodeAt(doc, text, '"abc"');
      final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
        focusOffset: x.offset,
      );
      final List<JsonSchemaMatch> xMatches = raw
          .where((JsonSchemaMatch m) => m.node == x)
          .toList();
      expect(
        xMatches.map((JsonSchemaMatch m) => m.schema['description']),
        <String?>['Double negated'],
      );
      expect(xMatches.single.inverted, isFalse);
      expect(
        raw.where((JsonSchemaMatch m) => m.node == doc.root && m.inverted),
        isNotEmpty,
        reason: 'the inner {not: ...} schema match stays inverted',
      );
      expect(
        JsonSchemaMatcher.matchingSchemasForNode(
          doc.root!,
          <Map<String, Object?>>[schema],
          x,
        ).map((JsonSchemaMatch m) => m.schema['description']).toList(),
        <String?>['Double negated'],
      );
    });
  });

  group('if / then / else', () {
    const Map<String, Object?> schema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'kind': <String, Object?>{'type': 'string'},
        'common': <String, Object?>{'type': 'string', 'description': 'Common'},
      },
      'if': <String, Object?>{
        'properties': <String, Object?>{
          'kind': <String, Object?>{'const': 'person'},
          'ifOnly': <String, Object?>{
            'type': 'string',
            'description': 'Declared in if',
          },
        },
        'required': <String>['kind'],
      },
      'then': <String, Object?>{
        'properties': <String, Object?>{
          'personOnly': <String, Object?>{
            'type': 'string',
            'description': 'Person-only field',
          },
        },
      },
      'else': <String, Object?>{
        'properties': <String, Object?>{
          'companyOnly': <String, Object?>{
            'type': 'string',
            'description': 'Company-only field',
          },
        },
      },
    };

    test('then matches when the if condition validates; if matches always', () {
      const String text =
          '{"kind":"person","ifOnly":"i","personOnly":"p","companyOnly":"c"}';
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"p"'),
        <String?>['Person-only field'],
      );
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"c"'),
        isEmpty,
      );
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"i"'),
        <String?>['Declared in if'],
      );
    });

    test('else matches when the if condition fails, including a missing trigger', () {
      const String companyText =
          '{"kind":"company","ifOnly":"i","personOnly":"p","companyOnly":"c"}';
      final JsonDocument company = _parse(companyText);
      expect(
        _descriptionsFor(company, companyText, <Map<String, Object?>>[
          schema,
        ], '"c"'),
        <String?>['Company-only field'],
      );
      expect(
        _descriptionsFor(company, companyText, <Map<String, Object?>>[
          schema,
        ], '"p"'),
        isEmpty,
      );
      expect(
        _descriptionsFor(company, companyText, <Map<String, Object?>>[
          schema,
        ], '"i"'),
        <String?>['Declared in if'],
      );

      const String missingText =
          '{"ifOnly":"i","personOnly":"p","companyOnly":"c"}';
      final JsonDocument missing = _parse(missingText);
      expect(
        _descriptionsFor(missing, missingText, <Map<String, Object?>>[
          schema,
        ], '"c"'),
        <String?>['Company-only field'],
      );
      expect(
        _descriptionsFor(missing, missingText, <Map<String, Object?>>[
          schema,
        ], '"p"'),
        isEmpty,
      );
      expect(
        _descriptionsFor(missing, missingText, <Map<String, Object?>>[
          schema,
        ], '"i"'),
        <String?>['Declared in if'],
      );
    });
  });

  group('dependentSchemas / dependencies', () {
    const Map<String, Object?> schema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'trigger': <String, Object?>{'type': 'string'},
        'base': <String, Object?>{'type': 'string'},
      },
      'dependentSchemas': <String, Object?>{
        'trigger': <String, Object?>{
          'properties': <String, Object?>{
            'dep': <String, Object?>{
              'type': 'string',
              'description': 'Dependent property',
            },
          },
        },
      },
      'dependencies': <String, Object?>{
        'base': <String, Object?>{
          'properties': <String, Object?>{
            'legacy': <String, Object?>{
              'type': 'string',
              'description': 'Legacy property',
            },
          },
        },
      },
    };

    test(
      'dependentSchemas matches only when the trigger property is present',
      () {
        const String triggered = '{"trigger":"on","dep":"x"}';
        final JsonDocument on = _parse(triggered);
        expect(
          _descriptionsFor(on, triggered, <Map<String, Object?>>[
            schema,
          ], '"x"'),
          <String?>['Dependent property'],
        );

        const String absent = '{"dep":"x"}';
        final JsonDocument off = _parse(absent);
        expect(
          _descriptionsFor(off, absent, <Map<String, Object?>>[schema], '"x"'),
          isEmpty,
        );
      },
    );

    test('a trigger property with a null value still triggers', () {
      const String text = '{"trigger":null,"dep":"x"}';
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"x"'),
        <String?>['Dependent property'],
      );
    });

    test('legacy dependencies schema form behaves the same', () {
      const String triggered = '{"base":"b","legacy":"x"}';
      final JsonDocument on = _parse(triggered);
      expect(
        _descriptionsFor(on, triggered, <Map<String, Object?>>[schema], '"x"'),
        <String?>['Legacy property'],
      );

      const String absent = '{"legacy":"x"}';
      final JsonDocument off = _parse(absent);
      expect(
        _descriptionsFor(off, absent, <Map<String, Object?>>[schema], '"x"'),
        isEmpty,
      );
    });
  });

  group('anyOf / oneOf best branch', () {
    const Map<String, Object?> anyOfSchema = <String, Object?>{
      'type': 'object',
      'anyOf': <Object?>[
        <String, Object?>{
          'properties': <String, Object?>{
            'a': <String, Object?>{'type': 'string'},
            'both': <String, Object?>{
              'type': 'string',
              'description': 'Choice A',
            },
          },
          'required': <String>['a'],
        },
        <String, Object?>{
          'properties': <String, Object?>{
            'b': <String, Object?>{'type': 'string'},
            'both': <String, Object?>{
              'type': 'string',
              'description': 'Choice B',
            },
          },
          'required': <String>['b'],
        },
      ],
    };

    const Map<String, Object?> oneOfSchema = <String, Object?>{
      'type': 'object',
      'oneOf': <Object?>[
        <String, Object?>{
          'properties': <String, Object?>{
            'a': <String, Object?>{'type': 'string'},
            'both': <String, Object?>{
              'type': 'string',
              'description': 'Choice A',
            },
          },
          'required': <String>['a'],
        },
        <String, Object?>{
          'properties': <String, Object?>{
            'b': <String, Object?>{'type': 'string'},
            'both': <String, Object?>{
              'type': 'string',
              'description': 'Choice B',
            },
          },
          'required': <String>['b'],
        },
      ],
    };

    test('anyOf picks the only valid branch instead of unioning', () {
      const String aText = '{"a":"1","both":"x"}';
      final JsonDocument aDoc = _parse(aText);
      expect(
        _descriptionsFor(aDoc, aText, <Map<String, Object?>>[
          anyOfSchema,
        ], '"x"'),
        <String?>['Choice A'],
      );
      const String bText = '{"b":"1","both":"x"}';
      final JsonDocument bDoc = _parse(bText);
      expect(
        _descriptionsFor(bDoc, bText, <Map<String, Object?>>[
          anyOfSchema,
        ], '"x"'),
        <String?>['Choice B'],
      );
    });

    test('anyOf merges equally valid and equally invalid branches', () {
      const String bothText = '{"a":"1","b":"2","both":"x"}';
      final JsonDocument both = _parse(bothText);
      expect(
        _descriptionsFor(both, bothText, <Map<String, Object?>>[
          anyOfSchema,
        ], '"x"'),
        <String?>['Choice A', 'Choice B'],
      );
      const String neitherText = '{"both":"x"}';
      final JsonDocument neither = _parse(neitherText);
      expect(
        _descriptionsFor(neither, neitherText, <Map<String, Object?>>[
          anyOfSchema,
        ], '"x"'),
        <String?>['Choice A', 'Choice B'],
      );
    });

    test('oneOf picks the only valid branch and merges when both validate', () {
      const String aText = '{"a":"1","both":"x"}';
      final JsonDocument aDoc = _parse(aText);
      expect(
        _descriptionsFor(aDoc, aText, <Map<String, Object?>>[
          oneOfSchema,
        ], '"x"'),
        <String?>['Choice A'],
      );
      const String bothText = '{"a":"1","b":"2","both":"x"}';
      final JsonDocument both = _parse(bothText);
      expect(
        _descriptionsFor(both, bothText, <Map<String, Object?>>[
          oneOfSchema,
        ], '"x"'),
        <String?>['Choice A', 'Choice B'],
      );
    });
  });

  group('focus/exclude and combined schemas', () {
    const Map<String, Object?> schema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': 'string', 'description': 'A'},
        'b': <String, Object?>{'type': 'string', 'description': 'B'},
      },
    };

    test('focusOffset limits matches to the focus path; -1 visits all', () {
      const String text = '{"a":"1","b":"2"}';
      final JsonDocument doc = _parse(text);
      final JsonNode a = _valueNodeAt(doc, text, '"1"');
      final JsonNode b = _valueNodeAt(doc, text, '"2"');
      final List<JsonSchemaMatch> focused = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
        focusOffset: a.offset,
      );
      expect(focused.where((JsonSchemaMatch m) => m.node == a), isNotEmpty);
      expect(focused.where((JsonSchemaMatch m) => m.node == b), isEmpty);
      expect(
        focused.where((JsonSchemaMatch m) => m.node == doc.root),
        hasLength(1),
      );

      final List<JsonSchemaMatch> all = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
      );
      expect(all.where((JsonSchemaMatch m) => m.node == a), hasLength(1));
      expect(all.where((JsonSchemaMatch m) => m.node == b), hasLength(1));
    });

    test('exclude skips the value being replaced', () {
      const String text = '{"a":"1","b":"2"}';
      final JsonDocument doc = _parse(text);
      final JsonNode a = _valueNodeAt(doc, text, '"1"');
      final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemas(
        doc.root!,
        schema,
        focusOffset: a.offset,
        exclude: a,
      );
      expect(raw.where((JsonSchemaMatch m) => m.node == a), isEmpty);
      expect(
        raw.where((JsonSchemaMatch m) => m.node == doc.root),
        hasLength(1),
      );
    });

    test('multiple schemas match through the combined allOf wrapper', () {
      const Map<String, Object?> schema1 = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'string', 'description': 'A'},
        },
      };
      const Map<String, Object?> schema2 = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'b': <String, Object?>{'type': 'string', 'description': 'B'},
        },
      };
      const String text = '{"a":"1","b":"2"}';
      final JsonDocument doc = _parse(text);
      final JsonNode a = _valueNodeAt(doc, text, '"1"');
      expect(
        JsonSchemaMatcher.matchingSchemasForNode(
          doc.root!,
          <Map<String, Object?>>[schema1, schema2],
          a,
        ).map((JsonSchemaMatch m) => m.schema['description']).toList(),
        <String?>['A'],
      );
      final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemasForAll(
        doc.root!,
        <Map<String, Object?>>[schema1, schema2],
        focusOffset: a.offset,
      );
      final List<JsonSchemaMatch> rootMatches = raw
          .where((JsonSchemaMatch m) => m.node == doc.root)
          .toList();
      expect(
        rootMatches.any((JsonSchemaMatch m) {
          final Object? allOf = m.schema['allOf'];
          return allOf is List && allOf.length == 2;
        }),
        isTrue,
        reason: 'upstream createCombinedSchema wraps several schemas as allOf',
      );
    });

    test('combinedSchema mirrors upstream createCombinedSchema', () {
      const Map<String, Object?> schema1 = <String, Object?>{'type': 'object'};
      const Map<String, Object?> schema2 = <String, Object?>{'type': 'array'};
      expect(
        JsonSchemaMatcher.combinedSchema(const <Map<String, Object?>>[]),
        isNull,
      );
      expect(
        JsonSchemaMatcher.combinedSchema(<Map<String, Object?>>[schema1]),
        same(schema1),
        reason: 'a single matched schema is returned unchanged (own draft)',
      );
      final Map<String, Object?>? combined = JsonSchemaMatcher.combinedSchema(
        <Map<String, Object?>>[schema1, schema2],
      );
      expect(combined, <String, Object?>{
        'allOf': <Map<String, Object?>>[schema1, schema2],
      });
    });
  });

  group('draft selection for array items', () {
    const String text = '{"arr":["1","2"]}';

    test('draft-07 array-form items match by position for a single schema', () {
      const Map<String, Object?> draft07 = <String, Object?>{
        r'$schema': 'http://json-schema.org/draft-07/schema#',
        'type': 'object',
        'properties': <String, Object?>{
          'arr': <String, Object?>{
            'type': 'array',
            'items': <Object?>[
              <String, Object?>{'type': 'string', 'description': 'First item'},
              <String, Object?>{'type': 'string', 'description': 'Second item'},
            ],
          },
        },
      };
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[draft07], '"1"'),
        <String?>['First item'],
      );
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[draft07], '"2"'),
        <String?>['Second item'],
      );
    });

    test('the default 2020-12 draft ignores array-form items', () {
      const Map<String, Object?> modern = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'arr': <String, Object?>{
            'type': 'array',
            'items': <Object?>[
              <String, Object?>{'type': 'string', 'description': 'First item'},
              <String, Object?>{'type': 'string', 'description': 'Second item'},
            ],
          },
        },
      };
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[modern], '"1"'),
        isEmpty,
      );
    });

    test('2020-12 prefixItems match by position', () {
      const Map<String, Object?> modern = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'arr': <String, Object?>{
            'type': 'array',
            'prefixItems': <Object?>[
              <String, Object?>{'type': 'string', 'description': 'First item'},
              <String, Object?>{'type': 'string', 'description': 'Second item'},
            ],
          },
        },
      };
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[modern], '"1"'),
        <String?>['First item'],
      );
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[modern], '"2"'),
        <String?>['Second item'],
      );
    });

    test('combined schemas use the 2020-12 default draft', () {
      const Map<String, Object?> draft07 = <String, Object?>{
        r'$schema': 'http://json-schema.org/draft-07/schema#',
        'type': 'object',
        'properties': <String, Object?>{
          'arr': <String, Object?>{
            'type': 'array',
            'items': <Object?>[
              <String, Object?>{'type': 'string', 'description': 'First item'},
            ],
          },
        },
      };
      const Map<String, Object?> other = <String, Object?>{'type': 'object'};
      final JsonDocument doc = _parse(text);
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[draft07], '"1"'),
        <String?>['First item'],
        reason: 'a single schema keeps its own draft-07',
      );
      expect(
        _descriptionsFor(doc, text, <Map<String, Object?>>[
          draft07,
          other,
        ], '"1"'),
        isEmpty,
        reason: 'the combined wrapper has no \$schema, so 2020-12 applies',
      );
    });
  });

  group(
    'contains / unevaluated* matching (jsonParser.js:691-743, 885-909)',
    () {
      test('contains item matches are not collected (NoOpSchemaCollector)', () {
        const Map<String, Object?> schema = <String, Object?>{
          'type': 'array',
          'prefixItems': <Object?>[
            <String, Object?>{'type': 'string', 'description': 'First item'},
          ],
          'contains': <String, Object?>{
            'type': 'string',
            'description': 'Contains only',
            'enum': <Object?>['a', 'b'],
          },
        };
        const String text = '["first", "a"]';
        final JsonDocument doc = _parse(text);
        final JsonNode second = _valueNodeAt(doc, text, '"a"');
        final List<JsonSchemaMatch> raw = JsonSchemaMatcher.matchingSchemas(
          doc.root!,
          schema,
          focusOffset: second.offset,
        );
        expect(
          raw.where((JsonSchemaMatch m) => m.node == second),
          isEmpty,
          reason: 'upstream validates contains items with NoOpSchemaCollector',
        );
        // The array root match is still collected for the focus offset.
        expect(
          raw.where((JsonSchemaMatch m) => m.node == doc.root),
          isNotEmpty,
        );
        expect(
          JsonSchemaMatcher.matchingSchemasForNode(
            doc.root!,
            <Map<String, Object?>>[schema],
            second,
          ),
          isEmpty,
        );
        // The first item keeps its positional prefixItems match.
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[
            schema,
          ], '"first"'),
          <String?>['First item'],
        );
      });

      test('unevaluatedItems schema matches unprocessed item nodes', () {
        const Map<String, Object?> schema = <String, Object?>{
          'type': 'array',
          'prefixItems': <Object?>[
            <String, Object?>{'type': 'integer', 'description': 'First item'},
          ],
          'unevaluatedItems': <String, Object?>{
            'type': 'string',
            'description': 'Rest item',
            'enum': <Object?>['aa', 'bb'],
          },
        };
        const String text = '[12, "bb"]';
        final JsonDocument doc = _parse(text);
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '12'),
          <String?>['First item'],
        );
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"bb"'),
          <String?>['Rest item'],
        );
      });

      test(
        'unevaluatedProperties schema matches unprocessed property values',
        () {
          const Map<String, Object?> schema = <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'known': <String, Object?>{
                'type': 'number',
                'description': 'Known field',
              },
            },
            'allOf': <Object?>[
              <String, Object?>{
                'properties': <String, Object?>{
                  'covered': <String, Object?>{
                    'type': 'string',
                    'description': 'From allOf',
                  },
                },
              },
            ],
            'unevaluatedProperties': <String, Object?>{
              'type': 'string',
              'description': 'Catch-all field',
              'enum': <Object?>['x', 'y'],
            },
          };
          const String text = '{"covered":"c","known":12,"extra":"x"}';
          final JsonDocument doc = _parse(text);
          expect(
            _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '12'),
            <String?>['Known field'],
          );
          expect(
            _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"c"'),
            <String?>['From allOf'],
          );
          expect(
            _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"x"'),
            <String?>['Catch-all field'],
          );
        },
      );

      test(
        'unevaluatedProperties: false does not match the rejected value',
        () {
          const Map<String, Object?> schema = <String, Object?>{
            'properties': <String, Object?>{
              'known': <String, Object?>{
                'type': 'number',
                'description': 'Known field',
              },
            },
            'unevaluatedProperties': false,
          };
          const String text = '{"known":12,"extra":"x"}';
          final JsonDocument doc = _parse(text);
          expect(
            _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '"x"'),
            isEmpty,
          );
          expect(
            _descriptionsFor(doc, text, <Map<String, Object?>>[schema], '12'),
            <String?>['Known field'],
          );
        },
      );

      test('contains marks processed items for unevaluatedItems matching only in 2020-12+', () {
        const Map<String, Object?> draft2019 = <String, Object?>{
          r'$schema': 'https://json-schema.org/draft/2019-09/schema',
          'type': 'array',
          'items': <Object?>[
            <String, Object?>{
              'type': 'string',
              'description': 'Positional item',
            },
          ],
          'contains': <String, Object?>{'type': 'string'},
          'unevaluatedItems': <String, Object?>{
            'type': 'string',
            'description': 'Unevaluated 2019 item',
            'enum': <Object?>['u1'],
          },
        };
        const Map<String, Object?> draft2020 = <String, Object?>{
          r'$schema': 'https://json-schema.org/draft/2020-12/schema',
          'type': 'array',
          'prefixItems': <Object?>[
            <String, Object?>{
              'type': 'string',
              'description': 'Positional item',
            },
          ],
          'contains': <String, Object?>{'type': 'string'},
          'unevaluatedItems': <String, Object?>{
            'type': 'string',
            'description': 'Unevaluated 2020 item',
            'enum': <Object?>['u1'],
          },
        };
        const String text = '["p1", "u1"]';
        final JsonDocument doc = _parse(text);
        // 2019-09: the second item is not processed by contains, so
        // unevaluatedItems validates (and matches) it as well.
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[
            draft2019,
          ], '"u1"'),
          <String?>['Unevaluated 2019 item'],
        );
        // 2020-12: contains marks the matching second item processed, so no
        // unevaluatedItems match exists.
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[
            draft2020,
          ], '"u1"'),
          isEmpty,
        );
        // Positional items are processed in both drafts.
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[
            draft2019,
          ], '"p1"'),
          <String?>['Positional item'],
        );
        expect(
          _descriptionsFor(doc, text, <Map<String, Object?>>[
            draft2020,
          ], '"p1"'),
          <String?>['Positional item'],
        );
      });
    },
  );
}
