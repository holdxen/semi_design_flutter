// JSON Schema validation diagnostics tests.
//
// Every expected diagnostic comes from the upstream reference captured in
// `reference/upstream_json_schema_validation_reference.json`, generated from
// `vscode-json-languageservice@5.3.11` (`JSONValidation.doValidation` +
// `JSONDocument.validate`) by `tools/capture_schema_validation.mjs`. The
// assertions compare full diagnostic records (range, severity, message,
// numeric code, source), not just counts.
//
// The reference covers the supported keyword subset (type, enum, const,
// required, properties/patternProperties/additionalProperties/propertyNames,
// dependentRequired/dependentSchemas/dependencies, min/maxProperties,
// items/prefixItems/additionalItems, min/maxItems, uniqueItems,
// contains/minContains/maxContains, unevaluatedItems, unevaluatedProperties,
// numeric/string constraints, string `format` (color-hex, date-time, date,
// time, email, hostname, ipv4, ipv6, uri, uri-reference), allOf/anyOf/oneOf/
// not/if-then-else, deprecated),
// draft selection (draft-07 array items vs default 2020-12, contains'
// 2019-09-vs-2020-12 processed-item marking), fileMatch/root `$schema`
// selection, resolve errors (code 768), draft-03 root rejection,
// unsupported meta-schema feature warnings (`$recursiveRef`/`$dynamicRef` and
// lazily collected `$recursiveAnchor`/`$dynamicAnchor`, code 769, including
// combined-branch pooling/order), schemaRequest/schemaValidation severities,
// schema-selected comment / trailing-comma allowances and
// diagnostic ordering. Remaining gaps are listed in the header of
// `json_schema_validation.dart`. The "upstream parser.test.ts: property
// dependencies" group replays the upstream unit tests for `dependentRequired`
// / `dependentSchemas` / `dependencies`; the "upstream parser.test.ts:
// contains / minContains / maxContains", ": unevaluatedItems" and
// ": unevaluatedProperties" groups replay the corresponding upstream tests
// (including their raw `JSONDocument.validate` problem counts before
// `doValidation` deduplicates identical range-start+message diagnostics).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

import 'json_test_support.dart';

const String _schemaUri = 'https://example.com/schema.json';

Map<String, dynamic> _loadReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_validation_reference.json',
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

JsonSchemaAssociation _requiredXAssociation({
  String uri = _schemaUri,
  List<String> fileMatch = const <String>['*.json'],
}) {
  return JsonSchemaAssociation(
    uri: uri,
    fileMatch: fileMatch,
    schema: const <String, Object?>{
      'required': <Object?>['x'],
    },
  );
}

/// Validates [text] directly with [JsonSchemaValidator] — the port of upstream
/// `JSONDocument.validate` — before `JSONValidation.doValidation` drops
/// problems whose range start and message are duplicates.
List<JsonDiagnostic> _validateRaw(String text, Map<String, Object?> schema) {
  final JsonTextDocument document = JsonTextDocument(text);
  final JsonDocument jsonDocument = JsonParser.parse(
    document,
    languageId: 'json',
    collectComments: true,
  );
  return JsonSchemaValidator.validate(
    document: document,
    jsonDocument: jsonDocument,
    schemas: <Map<String, Object?>>[schema],
  );
}

/// Validates [text] through [JsonLanguageService.validate] with one inline
/// `*.json` association, like the reference cases at the top of this file.
List<JsonDiagnostic> _validateSchema(String text, Map<String, Object?> schema) {
  return JsonLanguageService(
    languageId: 'json',
    schemas: <JsonSchemaAssociation>[
      JsonSchemaAssociation(
        uri: _schemaUri,
        fileMatch: const <String>['*.json'],
        schema: schema,
      ),
    ],
  ).validate(text, uri: 'file:///test.json');
}

void main() {
  group('upstream reference: schema validation', () {
    for (final Map<String, dynamic> c
        in _loadReference()['cases'].cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final JsonLanguageService service = JsonLanguageService(
          languageId: c['languageId'] as String,
          diagnostics: diagnosticsOptionsFromJson(
            c['options'] as Map<String, dynamic>,
          ),
          schemas: _associationsFromJson(c['schemas'] as List<dynamic>),
        );
        final List<Map<String, dynamic>> actual = <Map<String, dynamic>>[
          for (final JsonDiagnostic d in service.validate(
            c['text'] as String,
            uri: c['uri'] as String,
          ))
            diagnosticToJson(d),
        ];
        expect(actual, c['diagnostics']);
      });
    }
  });

  // Upstream `src/test/parser.test.ts` (vscode-json-languageservice@5.3.11)
  // "dependencies with array / dependentRequired" (lines 2179-2249) and
  // "dependencies with schema / dependentSchemas" (lines 2251-2333). The
  // valid/invalid counts, messages and ranges are the upstream assertions;
  // full diagnostic shapes (severity, code, source) come from the captured
  // reference cases above, which cover the same keyword blocks.
  group('upstream parser.test.ts: property dependencies', () {
    List<JsonDiagnostic> validateDependencies(
      String text,
      Map<String, Object?> schema,
    ) {
      return JsonLanguageService(
        languageId: 'json',
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _schemaUri,
            fileMatch: const <String>['*.json'],
            schema: schema,
          ),
        ],
      ).validate(text, uri: 'file:///test.json');
    }

    const Map<String, Object?> legacyArraySchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': 'boolean'},
      },
      'dependencies': <String, Object?>{
        'a': <Object?>['b'],
      },
    };

    const Map<String, Object?> dependentRequiredSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'name': <String, Object?>{'type': 'string'},
        'credit_card': <String, Object?>{'type': 'number'},
        'billing_address': <String, Object?>{'type': 'string'},
      },
      'required': <Object?>['name'],
      'dependentRequired': <String, Object?>{
        'credit_card': <Object?>['billing_address'],
      },
    };

    const Map<String, Object?> legacySchemaDependency = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{'type': 'boolean'},
      },
      'dependencies': <String, Object?>{
        'a': <String, Object?>{
          'properties': <String, Object?>{
            'b': <String, Object?>{'type': 'integer'},
          },
        },
      },
    };

    const Map<String, Object?> dependentSchemasSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'name': <String, Object?>{'type': 'string'},
        'credit_card': <String, Object?>{'type': 'number'},
      },
      'required': <Object?>['name'],
      'dependentSchemas': <String, Object?>{
        'credit_card': <String, Object?>{
          'properties': <String, Object?>{
            'billing_address': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['billing_address'],
        },
      },
    };

    const String creditCardValid =
        '{"name": "John Doe", "credit_card": 5555555555555555, '
        '"billing_address": "555 Debtor\'s Lane"}';
    const String creditCardMissingBilling =
        '{"name": "John Doe", "credit_card": 5555555555555555}';
    const String creditCardNoCard =
        '{"name": "John Doe", "billing_address": "555 Debtor\'s Lane"}';

    test('dependencies with array / dependentRequired', () {
      expect(
        validateDependencies('{"a":true, "b":42}', legacyArraySchema),
        isEmpty,
      );
      expect(validateDependencies('{}', legacyArraySchema), isEmpty);
      final List<JsonDiagnostic> missing = validateDependencies(
        '{"a":true}',
        legacyArraySchema,
      );
      expect(missing, hasLength(1));
      expect(
        missing.single.message,
        'Object is missing property b required by property a.',
      );
      expect(rangeList(missing.single.range), <int>[1, 1, 1, 11]);
      expect(missing.single.code, 0);
      expect(missing.single.source, isNull);

      expect(
        validateDependencies(creditCardValid, dependentRequiredSchema),
        isEmpty,
      );
      expect(
        validateDependencies(creditCardMissingBilling, dependentRequiredSchema),
        hasLength(1),
      );
      expect(
        validateDependencies(creditCardNoCard, dependentRequiredSchema),
        isEmpty,
      );
    });

    test('dependencies with schema / dependentSchemas', () {
      expect(
        validateDependencies('{"a":true, "b":42}', legacySchemaDependency),
        isEmpty,
      );
      expect(validateDependencies('{}', legacySchemaDependency), isEmpty);
      expect(
        validateDependencies('{"a":true}', legacySchemaDependency),
        isEmpty,
      );
      final List<JsonDiagnostic> violation = validateDependencies(
        '{"a":true, "b": "string"}',
        legacySchemaDependency,
      );
      expect(violation, hasLength(1));
      expect(violation.single.message, 'Incorrect type. Expected "integer".');

      expect(
        validateDependencies(creditCardValid, dependentSchemasSchema),
        isEmpty,
      );
      final List<JsonDiagnostic> requiredMissing = validateDependencies(
        creditCardMissingBilling,
        dependentSchemasSchema,
      );
      expect(requiredMissing, hasLength(1));
      expect(
        requiredMissing.single.message,
        'Missing property "billing_address".',
      );
      expect(rangeList(requiredMissing.single.range), <int>[1, 1, 1, 2]);
      expect(
        validateDependencies(creditCardNoCard, dependentSchemasSchema),
        isEmpty,
      );
    });
  });

  group('property dependencies: keyword fan-out and edge semantics', () {
    List<JsonDiagnostic> validateWith(
      String text,
      Map<String, Object?> schema,
    ) {
      return JsonLanguageService(
        languageId: 'json',
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _schemaUri,
            fileMatch: const <String>['*.json'],
            schema: schema,
          ),
        ],
      ).validate(text, uri: 'file:///test.json');
    }

    test('dependentRequired reports every missing property in list order', () {
      final List<JsonDiagnostic> diagnostics = validateWith(
        '{"a": true}',
        <String, Object?>{
          'dependentRequired': <String, Object?>{
            'a': <Object?>['b', 'c'],
          },
        },
      );
      expect(
        <String>[for (final JsonDiagnostic d in diagnostics) d.message],
        <String>[
          'Object is missing property b required by property a.',
          'Object is missing property c required by property a.',
        ],
      );
      expect(diagnostics, hasLength(2));
      expect(
        <List<int>>[
          for (final JsonDiagnostic d in diagnostics) rangeList(d.range),
        ],
        <List<int>>[
          <int>[1, 1, 1, 12],
          <int>[1, 1, 1, 12],
        ],
      );
    });

    test('a property present with a null value still triggers', () {
      final List<JsonDiagnostic> diagnostics = validateWith(
        '{"credit_card": null}',
        <String, Object?>{
          'dependentRequired': <String, Object?>{
            'credit_card': <Object?>['billing_address'],
          },
        },
      );
      expect(diagnostics, hasLength(1));
      expect(rangeList(diagnostics.single.range), <int>[1, 1, 1, 22]);
      expect(
        diagnostics.single.message,
        'Object is missing property billing_address required by property '
        'credit_card.',
      );
    });

    test('only arrays in dependentRequired and objects in dependentSchemas trigger', () {
      expect(
        validateWith('{"a": 1}', <String, Object?>{
          'dependentRequired': <String, Object?>{
            'a': <String, Object?>{
              'required': <Object?>['b'],
            },
          },
        }),
        isEmpty,
      );
      expect(
        validateWith('{"a": 1}', <String, Object?>{
          'dependentSchemas': <String, Object?>{
            'a': <Object?>['b'],
          },
        }),
        isEmpty,
      );
      expect(
        validateWith('{"a": 1}', <String, Object?>{
          'dependentSchemas': <String, Object?>{'a': false},
        }),
        isEmpty,
      );
    });

    test('dependencies accepts boolean schemas (unlike dependentSchemas)', () {
      final List<JsonDiagnostic> rejected = validateWith(
        '{"a": 1}',
        <String, Object?>{
          'dependencies': <String, Object?>{'a': false},
        },
      );
      expect(rejected, hasLength(1));
      expect(rejected.single.message, 'Matches a schema that is not allowed.');
      expect(rangeList(rejected.single.range), <int>[1, 1, 1, 9]);
      expect(
        validateWith('{}', <String, Object?>{
          'dependencies': <String, Object?>{'a': false},
        }),
        isEmpty,
      );
      expect(
        validateWith('{"a": 1}', <String, Object?>{
          'dependencies': <String, Object?>{'a': true},
        }),
        isEmpty,
      );
    });

    test(
      'nested dependency diagnostic covers the object node, not the key',
      () {
        final List<JsonDiagnostic> diagnostics = validateWith(
          '{"user": {"a": 1}}',
          <String, Object?>{
            'properties': <String, Object?>{
              'user': <String, Object?>{
                'dependentRequired': <String, Object?>{
                  'a': <Object?>['b'],
                },
              },
            },
          },
        );
        expect(diagnostics, hasLength(1));
        expect(rangeList(diagnostics.single.range), <int>[1, 10, 1, 18]);
        expect(
          diagnostics.single.message,
          'Object is missing property b required by property a.',
        );
      },
    );
  });

  // Upstream `src/test/parser.test.ts` (vscode-json-languageservice@5.3.11)
  // "containsItem" (lines 1809-1825) and "minContains / maxContains"
  // (lines 1827-1878). The upstream assertions are error counts; the full
  // diagnostic shapes (range, severity, message, code, source) for the same
  // inputs come from the captured reference cases above.
  group('upstream parser.test.ts: contains / minContains / maxContains', () {
    test('containsItem', () {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'array',
        'contains': <String, Object?>{'type': 'number', 'const': 3},
      };
      expect(_validateSchema('[1, 2, 3]', schema), isEmpty);
      final List<JsonDiagnostic> errors = _validateSchema('[1, 2, 5]', schema);
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Array does not contain required item.');
      expect(rangeList(errors.single.range), <int>[1, 1, 1, 10]);
      expect(errors.single.severity, MarkerSeverity.warning);
      expect(errors.single.code, 0);
      expect(errors.single.source, isNull);
    });

    test('minContains / maxContains', () {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'array',
        'contains': <String, Object?>{'type': 'string'},
        'minContains': 1,
        'maxContains': 3,
      };
      expect(_validateSchema('["1", 2, 3]', schema), isEmpty);
      final List<JsonDiagnostic> tooFew = _validateSchema('[1, 2, 3]', schema);
      expect(tooFew, hasLength(1));
      expect(
        tooFew.single.message,
        'Array has too few items that match the contains contraint. '
        'Expected 1 or more.',
      );
      expect(rangeList(tooFew.single.range), <int>[1, 1, 1, 10]);
      expect(_validateSchema('["1", "2", "3", 4]', schema), isEmpty);
      final List<JsonDiagnostic> tooMany = _validateSchema(
        '["1", "2", "3", "4"]',
        schema,
      );
      expect(tooMany, hasLength(1));
      expect(
        tooMany.single.message,
        'Array has too many items that match the contains contraint. '
        'Expected 3 or less.',
      );
      expect(rangeList(tooMany.single.range), <int>[1, 1, 1, 21]);

      final Map<String, Object?> atLeastZero = <String, Object?>{
        'type': 'array',
        'contains': <String, Object?>{'type': 'string'},
        'minContains': 0,
        'maxContains': 1,
      };
      expect(_validateSchema('[ 1 ]', atLeastZero), isEmpty);
      expect(_validateSchema('[ 1, "1" ]', atLeastZero), isEmpty);
      final List<JsonDiagnostic> exceeded = _validateSchema(
        '[ 1, "1", "2" ]',
        atLeastZero,
      );
      expect(exceeded, hasLength(1));
      expect(
        exceeded.single.message,
        'Array has too many items that match the contains contraint. '
        'Expected 1 or less.',
      );
    });
  });

  // Upstream `_validateArrayNode` `contains` block (jsonParser.js:691-723).
  group('contains: upstream edge semantics', () {
    test('a numeric minContains replaces the default empty-count problem', () {
      final List<JsonDiagnostic> defaultMessage = _validateSchema(
        '[1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
        },
      );
      expect(defaultMessage, hasLength(1));
      expect(
        defaultMessage.single.message,
        'Array does not contain required item.',
      );
      expect(
        _validateSchema('[1]', <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': 0,
        }),
        isEmpty,
      );
      final List<JsonDiagnostic> minOne = _validateSchema(
        '[1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': 1,
        },
      );
      expect(
        minOne.single.message,
        'Array has too few items that match the contains contraint. '
        'Expected 1 or more.',
      );
    });

    test('maxContains without a numeric minContains still reports empty', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '[1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'maxContains': 1,
        },
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Array does not contain required item.');
    });

    test('non-numeric minContains/maxContains are ignored (isNumber)', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '[1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': '2',
          'maxContains': '0',
        },
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Array does not contain required item.');
    });

    test('fractional minContains/maxContains use JSON number spelling', () {
      final List<JsonDiagnostic> tooFew = _validateSchema(
        '["a", 1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': 1.5,
        },
      );
      expect(
        tooFew.single.message,
        'Array has too few items that match the contains contraint. '
        'Expected 1.5 or more.',
      );
      final List<JsonDiagnostic> tooMany = _validateSchema(
        '["a", "b", 1]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': 0,
          'maxContains': 1.5,
        },
      );
      expect(tooMany, hasLength(1));
      expect(
        tooMany.single.message,
        'Array has too many items that match the contains contraint. '
        'Expected 1.5 or less.',
      );
    });

    test('boolean contains schemas follow asSchema semantics', () {
      // `true` becomes `{}` (every item matches); `false` becomes `{not: {}}`
      // (no item ever matches), so `contains: false` always reports the
      // empty-count problem, even for [].
      expect(
        _validateSchema('[1, "a"]', <String, Object?>{'contains': true}),
        isEmpty,
      );
      final List<JsonDiagnostic> emptyTrue = _validateSchema(
        '[]',
        <String, Object?>{'contains': true},
      );
      expect(emptyTrue.single.message, 'Array does not contain required item.');
      expect(
        _validateSchema('[1]', <String, Object?>{'contains': false}),
        hasLength(1),
      );
      expect(
        _validateSchema('[]', <String, Object?>{'contains': false}),
        hasLength(1),
      );
    });

    test('too few then too many are reported in upstream order', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '["a", "b"]',
        <String, Object?>{
          'contains': <String, Object?>{'type': 'string'},
          'minContains': 3,
          'maxContains': 1,
        },
      );
      expect(errors, hasLength(2));
      expect(
        errors[0].message,
        'Array has too few items that match the contains contraint. '
        'Expected 3 or more.',
      );
      expect(
        errors[1].message,
        'Array has too many items that match the contains contraint. '
        'Expected 1 or less.',
      );
      expect(rangeList(errors[0].range), <int>[1, 1, 1, 11]);
      expect(rangeList(errors[1].range), <int>[1, 1, 1, 11]);
      expect(errors[0].severity, MarkerSeverity.warning);
      expect(errors[0].code, 0);
      expect(errors[0].source, isNull);
    });

    test('errorMessage overrides all three contains messages', () {
      final List<(String, Map<String, Object?>)> cases =
          <(String, Map<String, Object?>)>[
            ('[1]', <String, Object?>{'minContains': 2}),
            ('[1]', <String, Object?>{}),
            ('["a", "b"]', <String, Object?>{'maxContains': 1}),
          ];
      for (final (String text, Map<String, Object?> constraints) in cases) {
        final List<JsonDiagnostic> errors = _validateSchema(
          text,
          <String, Object?>{
            'contains': <String, Object?>{'type': 'string'},
            ...constraints,
            'errorMessage': 'Custom contains failure.',
          },
        );
        expect(errors, hasLength(1));
        expect(errors.single.message, 'Custom contains failure.');
        expect(errors.single.code, 0);
        expect(errors.single.severity, MarkerSeverity.warning);
        expect(errors.single.source, isNull);
      }
    });

    test('minContains/maxContains are ignored without a contains schema', () {
      expect(
        _validateSchema('[1]', <String, Object?>{
          'minContains': 2,
          'maxContains': 0,
        }),
        isEmpty,
      );
    });

    test('contains honours a resolved \$ref schema', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$defs': <String, Object?>{
          'nonNegative': <String, Object?>{'type': 'number', 'minimum': 0},
        },
        'type': 'array',
        'contains': <String, Object?>{r'$ref': r'#/$defs/nonNegative'},
      };
      expect(_validateSchema('["a", 1]', schema), isEmpty);
      final List<JsonDiagnostic> errors = _validateSchema('["a", -1]', schema);
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Array does not contain required item.');
      expect(rangeList(errors.single.range), <int>[1, 1, 1, 10]);
    });

    test('contains only counts items whose nested schema fully validates', () {
      final Map<String, Object?> schema = <String, Object?>{
        'type': 'array',
        'contains': <String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'a': <String, Object?>{'type': 'string'},
          },
          'required': <Object?>['a'],
        },
      };
      expect(_validateSchema('[{"a": 1}, {"a": "x"}]', schema), isEmpty);
      expect(_validateSchema('[{"a": 1}]', schema), hasLength(1));
    });
  });

  // Upstream `src/test/parser.test.ts` "unevaluatedItems" (lines 2005-2120),
  // including the explicit draft-2019-09/2020-12 comparisons, plus the
  // `_validateArrayNode` block at jsonParser.js:724-743.
  group('upstream parser.test.ts: unevaluatedItems', () {
    final Map<String, Object?> draft2019Items = <String, Object?>{
      r'$schema': 'https://json-schema.org/draft/2019-09/schema',
      'type': 'array',
      'items': <Object?>[
        <String, Object?>{'type': 'integer'},
        <String, Object?>{'type': 'boolean'},
      ],
      'unevaluatedItems': false,
    };

    test('draft 2019-09 array-form items mark their positions processed', () {
      expect(_validateSchema('[1, true]', draft2019Items), isEmpty);
      final List<JsonDiagnostic> raw = _validateRaw(
        '[1, true, "string", 42]',
        draft2019Items,
      );
      expect(raw, hasLength(2));
      expect(
        raw.every(
          (JsonDiagnostic d) =>
              d.message ==
              'Item does not match any validation rule from the array.',
        ),
        isTrue,
      );
      expect(rangeList(raw[0].range), <int>[1, 1, 1, 24]);
      expect(rangeList(raw[1].range), <int>[1, 1, 1, 24]);
      expect(raw[0].severity, MarkerSeverity.warning);
      expect(raw[0].code, 0);
      expect(raw[0].source, isNull);
      // `JSONValidation.doValidation` drops duplicate range-start+message
      // diagnostics, so the service reports only the first.
      expect(
        _validateSchema('[1, true, "string", 42]', draft2019Items),
        hasLength(1),
      );
    });

    test('one raw problem per unprocessed item; service dedupes', () {
      final Map<String, Object?> schema = <String, Object?>{
        'unevaluatedItems': false,
      };
      final List<JsonDiagnostic> raw = _validateRaw('[1, 2]', schema);
      expect(raw, hasLength(2));
      expect(
        raw.every(
          (JsonDiagnostic d) =>
              d.message ==
              'Item does not match any validation rule from the array.',
        ),
        isTrue,
      );
      expect(rangeList(raw[0].range), <int>[1, 1, 1, 7]);
      expect(rangeList(raw[1].range), <int>[1, 1, 1, 7]);
      expect(_validateSchema('[1, 2]', schema), hasLength(1));
    });

    test('anyOf picks the branch whose processed items cover the array', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$schema': 'https://json-schema.org/draft/2019-09/schema',
        'anyOf': <Object?>[
          <String, Object?>{
            'type': 'array',
            'items': <Object?>[
              <String, Object?>{'type': 'integer'},
              <String, Object?>{'type': 'integer'},
            ],
          },
          <String, Object?>{
            'type': 'array',
            'items': <Object?>[
              <String, Object?>{'type': 'integer'},
              <String, Object?>{'type': 'boolean'},
              <String, Object?>{'type': 'boolean'},
            ],
          },
        ],
        'unevaluatedItems': false,
      };
      expect(_validateSchema('[1, 1]', schema), isEmpty);
      expect(_validateSchema('[1, true, true]', schema), isEmpty);
      final List<JsonDiagnostic> raw = _validateRaw(
        '[1, true, true, true, "Hello"]',
        schema,
      );
      expect(raw, hasLength(2));
      expect(
        raw.every(
          (JsonDiagnostic d) =>
              d.message ==
              'Item does not match any validation rule from the array.',
        ),
        isTrue,
      );
      expect(rangeList(raw[0].range), <int>[1, 1, 1, 31]);
    });

    test(
      'contains marks processed items for unevaluatedItems only in 2020-12+',
      () {
        final Map<String, Object?> draft2019 = <String, Object?>{
          r'$schema': 'https://json-schema.org/draft/2019-09/schema',
          'type': 'array',
          'items': <Object?>[
            <String, Object?>{'type': 'string'},
            <String, Object?>{'type': 'string'},
          ],
          'contains': <String, Object?>{'type': 'string', 'minLength': 3},
          'unevaluatedItems': false,
        };
        expect(
          _validateSchema('["Hello", "Hello", "1"]', draft2019),
          hasLength(1),
        );
        expect(
          _validateSchema('["Hello", "Hello", "Hello"]', draft2019),
          hasLength(1),
        );

        final Map<String, Object?> draft2020 = <String, Object?>{
          r'$schema': 'https://json-schema.org/draft/2020-12/schema',
          'type': 'array',
          'prefixItems': <Object?>[
            <String, Object?>{'type': 'string'},
            <String, Object?>{'type': 'string'},
          ],
          'contains': <String, Object?>{'type': 'string', 'minLength': 3},
          'unevaluatedItems': false,
        };
        expect(
          _validateSchema('["Hello", "Hello", "1"]', draft2020),
          hasLength(1),
        );
        expect(
          _validateSchema('["Hello", "Hello", "Hello"]', draft2020),
          isEmpty,
        );
        expect(
          _validateSchema('["Hello", "Hello", "1", "Hello"]', draft2020),
          hasLength(1),
        );
      },
    );

    test(
      'an unevaluatedItems schema validates remaining items at item ranges',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'prefixItems': <Object?>[
            <String, Object?>{'type': 'integer'},
          ],
          'unevaluatedItems': <String, Object?>{'type': 'string'},
        };
        expect(_validateSchema('[1, "a", "b"]', schema), isEmpty);
        final List<JsonDiagnostic> errors = _validateSchema(
          '[1, "a", 2]',
          schema,
        );
        expect(errors, hasLength(1));
        expect(errors.single.message, 'Incorrect type. Expected "string".');
        expect(rangeList(errors.single.range), <int>[1, 10, 1, 11]);
      },
    );

    test('unevaluatedItems true accepts everything', () {
      expect(
        _validateSchema('[1, "a", true]', <String, Object?>{
          'unevaluatedItems': true,
        }),
        isEmpty,
      );
    });

    test(
      'a non-array items schema marks items processed even when invalid',
      () {
        final List<JsonDiagnostic> errors = _validateSchema(
          '[1, "a"]',
          <String, Object?>{
            'type': 'array',
            'items': <String, Object?>{'type': 'number'},
            'unevaluatedItems': false,
          },
        );
        expect(errors, hasLength(1));
        expect(errors.single.message, 'Incorrect type. Expected "number".');
        expect(rangeList(errors.single.range), <int>[1, 5, 1, 8]);
      },
    );

    test(
      'additionalItems false still marks every remaining item processed',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          r'$schema': 'http://json-schema.org/draft-07/schema#',
          'items': <Object?>[
            <String, Object?>{'type': 'integer'},
          ],
          'additionalItems': false,
          'unevaluatedItems': false,
        };
        final List<JsonDiagnostic> errors = _validateSchema('[1, "a"]', schema);
        expect(errors, hasLength(1));
        expect(
          errors.single.message,
          'Array has too many items according to schema. Expected 1 or fewer.',
        );
        expect(rangeList(errors.single.range), <int>[1, 1, 1, 9]);
      },
    );

    test('unevaluatedItems per-item value matches decide a oneOf branch', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '["x"]',
        <String, Object?>{
          'oneOf': <Object?>[
            <String, Object?>{
              'type': 'array',
              'items': <String, Object?>{
                'type': 'number',
                'errorMessage': 'branch A error',
              },
            },
            <String, Object?>{
              'type': 'array',
              'unevaluatedItems': <String, Object?>{
                'type': 'number',
                'errorMessage': 'branch B error',
              },
            },
          ],
        },
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'branch B error');
      expect(rangeList(errors.single.range), <int>[1, 2, 1, 5]);
    });

    test('unevaluatedItems honours a resolved \$ref schema', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$defs': <String, Object?>{
          'rest': <String, Object?>{'type': 'string'},
        },
        'prefixItems': <Object?>[
          <String, Object?>{'type': 'integer'},
        ],
        'unevaluatedItems': <String, Object?>{r'$ref': r'#/$defs/rest'},
      };
      final List<JsonDiagnostic> errors = _validateSchema(
        '[1, "a", 2]',
        schema,
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Incorrect type. Expected "string".');
      expect(rangeList(errors.single.range), <int>[1, 10, 1, 11]);
    });
  });

  // Upstream `src/test/parser.test.ts` "unevaluatedProperties" (lines
  // 1440-1607), plus the `_validateObjectNode` block at jsonParser.js:885-909.
  group('upstream parser.test.ts: unevaluatedProperties', () {
    test('properties with unevaluatedProperties false / schema', () {
      final Map<String, Object?> falseSchema = <String, Object?>{
        'properties': <String, Object?>{
          'prop1': <String, Object?>{'type': 'number'},
        },
        'unevaluatedProperties': false,
      };
      expect(_validateSchema('{"prop1": 42}', falseSchema), isEmpty);
      final List<JsonDiagnostic> extra = _validateSchema(
        '{"prop1": 42, "prop2": true}',
        falseSchema,
      );
      expect(extra, hasLength(1));
      expect(extra.single.message, 'Property prop2 is not allowed.');
      expect(rangeList(extra.single.range), <int>[1, 15, 1, 22]);
      expect(extra.single.severity, MarkerSeverity.warning);
      expect(extra.single.code, 0);
      expect(extra.single.source, isNull);

      final Map<String, Object?> valueSchema = <String, Object?>{
        'properties': <String, Object?>{
          'prop1': <String, Object?>{'type': 'number'},
        },
        'unevaluatedProperties': <String, Object?>{'type': 'number'},
      };
      final List<JsonDiagnostic> typeErrors = _validateSchema(
        '{"prop1": true, "prop2": true}',
        valueSchema,
      );
      expect(typeErrors, hasLength(2));
      expect(
        typeErrors.every(
          (JsonDiagnostic d) =>
              d.message == 'Incorrect type. Expected "number".',
        ),
        isTrue,
      );
      expect(rangeList(typeErrors[0].range), <int>[1, 11, 1, 15]);
      expect(rangeList(typeErrors[1].range), <int>[1, 26, 1, 30]);
    });

    test('allOf branches contribute processed properties', () {
      final Map<String, Object?> schema = <String, Object?>{
        'allOf': <Object?>[
          <String, Object?>{
            'properties': <String, Object?>{
              'prop1': <String, Object?>{'type': 'number'},
            },
          },
          <String, Object?>{
            'properties': <String, Object?>{
              'prop2': <String, Object?>{'type': 'number'},
            },
          },
        ],
        'unevaluatedProperties': false,
      };
      expect(_validateSchema('{"prop1": 23, "prop2": 42}', schema), isEmpty);
      final List<JsonDiagnostic> extra = _validateSchema(
        '{"prop3": true}',
        schema,
      );
      expect(extra, hasLength(1));
      expect(extra.single.message, 'Property prop3 is not allowed.');
      expect(rangeList(extra.single.range), <int>[1, 2, 1, 9]);
    });

    test('anyOf merges processed properties of valid branches', () {
      final Map<String, Object?> schema = <String, Object?>{
        'anyOf': <Object?>[
          <String, Object?>{
            'properties': <String, Object?>{
              'prop1': <String, Object?>{'type': 'number'},
            },
            'patternProperties': <String, Object?>{
              '^x': <String, Object?>{'type': 'boolean'},
            },
          },
          <String, Object?>{
            'properties': <String, Object?>{
              'prop2': <String, Object?>{'type': 'number'},
            },
          },
        ],
        'unevaluatedProperties': false,
      };
      final List<JsonDiagnostic> errors = _validateSchema(
        '{"prop1": 12, "prop2": 23, "x": true, "y": 23}',
        schema,
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Property y is not allowed.');
      expect(rangeList(errors.single.range), <int>[1, 39, 1, 42]);
    });

    test('oneOf picks a branch and honours additionalProperties', () {
      final Map<String, Object?> schema = <String, Object?>{
        'oneOf': <Object?>[
          <String, Object?>{
            'properties': <String, Object?>{
              'prop1': <String, Object?>{'type': 'number'},
            },
            'additionalProperties': <String, Object?>{'type': 'boolean'},
          },
          <String, Object?>{
            'properties': <String, Object?>{
              'prop2': <String, Object?>{'type': 'number'},
            },
            'required': <Object?>['prop2'],
          },
        ],
        'unevaluatedProperties': false,
      };
      expect(_validateSchema('{"prop1": 12, "prop3": true}', schema), isEmpty);
    });

    test(
      'oneOf vehicle example: only the selected branch\'s keys are processed',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'title': 'Vehicle',
          'type': 'object',
          'oneOf': <Object?>[
            <String, Object?>{
              'title': 'Car',
              'required': <Object?>['wheels', 'headlights'],
              'properties': <String, Object?>{
                'wheels': <String, Object?>{},
                'headlights': <String, Object?>{},
              },
            },
            <String, Object?>{
              'title': 'Boat',
              'required': <Object?>['pontoons'],
              'properties': <String, Object?>{'pontoons': <String, Object?>{}},
            },
            <String, Object?>{
              'title': 'Plane',
              'required': <Object?>['wings'],
              'properties': <String, Object?>{'wings': <String, Object?>{}},
            },
          ],
          'unevaluatedProperties': false,
        };
        expect(_validateSchema('{"pontoons": 1}', schema), isEmpty);
        final List<JsonDiagnostic> extra = _validateSchema(
          '{"pontoons": 1, "wheels": 2}',
          schema,
        );
        expect(extra, hasLength(1));
        expect(extra.single.message, 'Property wheels is not allowed.');
        expect(rangeList(extra.single.range), <int>[1, 17, 1, 25]);
      },
    );

    test('if merges processed properties and selects then / else', () {
      final Map<String, Object?> schema = <String, Object?>{
        'if': <String, Object?>{
          'properties': <String, Object?>{
            'prop1': <String, Object?>{'type': 'number'},
          },
        },
        'then': <String, Object?>{
          'required': <Object?>['prop2'],
          'properties': <String, Object?>{
            'prop2': <String, Object?>{'type': 'boolean'},
          },
        },
        'else': <String, Object?>{
          'required': <Object?>['prop3'],
          'properties': <String, Object?>{
            'prop3': <String, Object?>{'type': 'boolean'},
          },
        },
        'unevaluatedProperties': false,
      };
      expect(_validateSchema('{"prop1": 12, "prop2": true}', schema), isEmpty);
      // A failing `if` still contributes its processed property (`prop1`),
      // while its problems are discarded and only `else` is validated.
      expect(
        _validateSchema('{"prop1": "oops", "prop3": true}', schema),
        isEmpty,
      );
    });

    test('true accepts silently; false rejects only unprocessed keys', () {
      expect(
        _validateSchema('{"a": 1}', <String, Object?>{
          'unevaluatedProperties': true,
        }),
        isEmpty,
      );
      expect(
        _validateSchema('{}', <String, Object?>{
          'unevaluatedProperties': false,
        }),
        isEmpty,
      );
    });

    test('errorMessage overrides the false-key message', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '{"a": 1}',
        <String, Object?>{
          'unevaluatedProperties': false,
          'errorMessage': 'No extras allowed.',
        },
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'No extras allowed.');
      expect(rangeList(errors.single.range), <int>[1, 2, 1, 5]);
      expect(errors.single.code, 0);
      expect(errors.single.source, isNull);
    });

    test(
      'the unevaluatedProperties schema matches value nodes recursively',
      () {
        final Map<String, Object?> schema = <String, Object?>{
          'properties': <String, Object?>{
            'a': <String, Object?>{
              'properties': <String, Object?>{
                'x': <String, Object?>{'type': 'number'},
              },
              'unevaluatedProperties': false,
            },
          },
        };
        final List<JsonDiagnostic> errors = _validateSchema(
          '{"a": {"x": 1, "y": 2}}',
          schema,
        );
        expect(errors, hasLength(1));
        expect(errors.single.message, 'Property y is not allowed.');
        expect(rangeList(errors.single.range), <int>[1, 16, 1, 19]);
      },
    );

    test('unevaluatedProperties honours a resolved \$ref schema', () {
      final Map<String, Object?> schema = <String, Object?>{
        r'$defs': <String, Object?>{
          'str': <String, Object?>{'type': 'string'},
        },
        'properties': <String, Object?>{
          'a': <String, Object?>{'type': 'number'},
        },
        'unevaluatedProperties': <String, Object?>{r'$ref': r'#/$defs/str'},
      };
      final List<JsonDiagnostic> errors = _validateSchema(
        '{"a": 1, "b": 2}',
        schema,
      );
      expect(errors, hasLength(1));
      expect(errors.single.message, 'Incorrect type. Expected "string".');
      expect(rangeList(errors.single.range), <int>[1, 15, 1, 16]);
    });

    test('patternProperties marks matched keys processed', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '{"a": 1, "x1": "s", "z": 2}',
        <String, Object?>{
          'patternProperties': <String, Object?>{
            '^x': <String, Object?>{'type': 'string'},
          },
          'unevaluatedProperties': false,
        },
      );
      expect(errors, hasLength(2));
      expect(errors.map((JsonDiagnostic d) => d.message).toList(), <String>[
        'Property a is not allowed.',
        'Property z is not allowed.',
      ]);
      expect(rangeList(errors[0].range), <int>[1, 2, 1, 5]);
      expect(rangeList(errors[1].range), <int>[1, 21, 1, 24]);
    });

    test(
      'a schema dependency does not mark the keys it validates processed',
      () {
        // Upstream merges the dependency branch through `mergePropertyMatch`,
        // which does not copy `processedProperties` (jsonParser.js:208-223).
        final List<JsonDiagnostic> errors = _validateSchema(
          '{"a": 1, "b": "x"}',
          <String, Object?>{
            'dependencies': <String, Object?>{
              'a': <String, Object?>{
                'properties': <String, Object?>{
                  'b': <String, Object?>{'type': 'string'},
                },
              },
            },
            'unevaluatedProperties': false,
          },
        );
        expect(errors, hasLength(2));
        expect(errors.map((JsonDiagnostic d) => d.message).toList(), <String>[
          'Property a is not allowed.',
          'Property b is not allowed.',
        ]);
        expect(rangeList(errors[0].range), <int>[1, 2, 1, 5]);
        expect(rangeList(errors[1].range), <int>[1, 10, 1, 13]);
      },
    );

    test('required and properties:false keys do not double-report', () {
      final List<JsonDiagnostic> requiredOnly = _validateSchema(
        '{"a": 1}',
        <String, Object?>{
          'required': <Object?>['a'],
          'unevaluatedProperties': false,
        },
      );
      expect(requiredOnly, hasLength(1));
      expect(requiredOnly.single.message, 'Property a is not allowed.');

      final List<JsonDiagnostic> propertiesFalse = _validateSchema(
        '{"a": 1}',
        <String, Object?>{
          'properties': <String, Object?>{'a': false},
          'unevaluatedProperties': false,
        },
      );
      expect(propertiesFalse, hasLength(1));
      expect(propertiesFalse.single.message, 'Property a is not allowed.');
      expect(rangeList(propertiesFalse.single.range), <int>[1, 2, 1, 5]);
    });

    test('additionalProperties: true marks every remaining key processed', () {
      expect(
        _validateSchema('{"a": 1}', <String, Object?>{
          'additionalProperties': true,
          'unevaluatedProperties': false,
        }),
        isEmpty,
      );
    });

    test('unevaluatedProperties value matches decide an anyOf branch', () {
      final List<JsonDiagnostic> errors = _validateSchema(
        '{"a": "x", "b": 1}',
        <String, Object?>{
          'anyOf': <Object?>[
            <String, Object?>{
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
              'required': <Object?>['z'],
              'unevaluatedProperties': false,
            },
            <String, Object?>{
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'number'},
              },
              'required': <Object?>['z'],
              'unevaluatedProperties': <String, Object?>{'type': 'number'},
            },
          ],
        },
      );
      expect(errors, hasLength(2));
      expect(errors[0].message, 'Missing property "z".');
      expect(rangeList(errors[0].range), <int>[1, 1, 1, 2]);
      expect(errors[1].message, 'Incorrect type. Expected "number".');
      expect(rangeList(errors[1].range), <int>[1, 7, 1, 10]);
    });
  });

  // Upstream `src/test/parser.test.ts` (vscode-json-languageservice@5.3.11)
  // "Strings" test's `format` block: URI / URI-reference / hostname / IPv4 /
  // IPv6 / email / color-hex / date-time / date / time. The valid/invalid
  // counts and messages are the upstream assertions; the captured reference
  // cases above pin the full diagnostic shapes (range, warning, code 0, null
  // source) and cover more accepted/rejected values, override precedence and
  // `schemaValidation` severities.
  group('upstream parser.test.ts: string formats', () {
    List<JsonDiagnostic> validate(String text, Map<String, Object?> schema) {
      return _validateRaw(text, schema);
    }

    void expectMessages(
      String text,
      Map<String, Object?> schema,
      List<String> messages,
    ) {
      expect(
        validate(text, schema).map((JsonDiagnostic d) => d.message).toList(),
        messages,
      );
    }

    const Map<String, Object?> schemaWithUri = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'one': <String, Object?>{'type': 'string', 'format': 'uri'},
      },
    };
    const Map<String, Object?> schemaWithUriReference = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'one': <String, Object?>{'type': 'string', 'format': 'uri-reference'},
      },
    };
    const Map<String, Object?> schemaWithHostname = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'hostname': <String, Object?>{'type': 'string', 'format': 'hostname'},
      },
    };
    const Map<String, Object?> schemaWithIpv4 = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'hostaddr4': <String, Object?>{'type': 'string', 'format': 'ipv4'},
      },
    };
    const Map<String, Object?> schemaWithIpv6 = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'hostaddr6': <String, Object?>{'type': 'string', 'format': 'ipv6'},
      },
    };
    const Map<String, Object?> schemaWithEMail = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'mail': <String, Object?>{'type': 'string', 'format': 'email'},
      },
    };
    const Map<String, Object?> schemaWithColor = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'color': <String, Object?>{'type': 'string', 'format': 'color-hex'},
      },
    };
    const Map<String, Object?> schemaWithDateTime = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'date-time': <String, Object?>{'type': 'string', 'format': 'date-time'},
        'date': <String, Object?>{'type': 'string', 'format': 'date'},
        'time': <String, Object?>{'type': 'string', 'format': 'time'},
      },
    };

    test('uri and uri-reference', () {
      expectMessages('{"one":"test"}', schemaWithUri, <String>[
        'String is not a URI: URI with a scheme is expected.',
      ]);
      expect(validate('{"one":"http://foo/bar"}', schemaWithUri), isEmpty);
      expectMessages('{"one":""}', schemaWithUri, <String>[
        'String is not a URI: URI expected.',
      ]);
      expectMessages('{"one":"//foo/bar"}', schemaWithUri, <String>[
        'String is not a URI: URI with a scheme is expected.',
      ]);

      expectMessages('{"one":""}', schemaWithUriReference, <String>[
        'String is not a URI: URI expected.',
      ]);
      expect(validate('{"one":"//foo/bar"}', schemaWithUriReference), isEmpty);
    });

    test('hostname, ipv4 and ipv6', () {
      expect(
        validate('{"hostname":"code.visualstudio.com"}', schemaWithHostname),
        isEmpty,
      );
      expectMessages('{"hostname":"foo/bar"}', schemaWithHostname, <String>[
        'String is not a hostname.',
      ]);

      expect(validate('{"hostaddr4":"127.0.0.1"}', schemaWithIpv4), isEmpty);
      expectMessages(
        '{"hostaddr4":"1916:0:0:0:0:F00:1:81AE"}',
        schemaWithIpv4,
        <String>['String is not an IPv4 address.'],
      );

      expect(
        validate('{"hostaddr6":"1916:0:0:0:0:F00:1:81AE"}', schemaWithIpv6),
        isEmpty,
      );
      expectMessages('{"hostaddr6":"127.0.0.1"}', schemaWithIpv6, <String>[
        'String is not an IPv6 address.',
      ]);
    });

    test('email and color-hex', () {
      expect(validate('{"mail":"foo@bar.com"}', schemaWithEMail), isEmpty);
      expectMessages('{"mail":"foo"}', schemaWithEMail, <String>[
        'String is not an e-mail address.',
      ]);

      expect(validate('{"color":"#FF00FF"}', schemaWithColor), isEmpty);
      expectMessages('{"color":"#FF00F"}', schemaWithColor, <String>[
        'Invalid color format. Use #RGB, #RGBA, #RRGGBB or #RRGGBBAA.',
      ]);
    });

    test('date-time, date and time', () {
      expect(
        validate('{"date-time":"1985-04-12T23:20:50.52Z"}', schemaWithDateTime),
        isEmpty,
      );
      expect(
        validate(
          '{"date-time":"1996-12-19T16:39:57-08:00"}',
          schemaWithDateTime,
        ),
        isEmpty,
      );
      expect(
        validate('{"date-time":"1990-12-31T23:59:60Z"}', schemaWithDateTime),
        isEmpty,
      );
      expect(
        validate(
          '{"date-time":"1937-01-01T12:00:27.87+00:20"}',
          schemaWithDateTime,
        ),
        isEmpty,
      );
      expectMessages(
        '{"date-time":"198a-04-12T23:20:50.52Z"}',
        schemaWithDateTime,
        <String>['String is not a RFC3339 date-time.'],
      );
      expectMessages('{"date-time":"198a-04-12"}', schemaWithDateTime, <String>[
        'String is not a RFC3339 date-time.',
      ]);
      expectMessages('{"date-time":""}', schemaWithDateTime, <String>[
        'String is not a RFC3339 date-time.',
      ]);

      expect(validate('{"date":"1937-01-01"}', schemaWithDateTime), isEmpty);
      expectMessages('{"date":"23:20:50.52Z"}', schemaWithDateTime, <String>[
        'String is not a RFC3339 date.',
      ]);

      expect(validate('{"time":"23:20:50.52Z"}', schemaWithDateTime), isEmpty);
      expectMessages(
        '{"time":"198a-04-12T23:20:50.52Z"}',
        schemaWithDateTime,
        <String>['String is not a RFC3339 time.'],
      );
    });
  });

  group('resolver: root \$schema without locally available content', () {
    JsonDocument parse(String text) {
      return JsonParser.parse(
        JsonTextDocument(text),
        languageId: 'json',
        collectComments: true,
      );
    }

    test('reports the upstream no-request-service load error', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse(
          '{"\$schema": "http://example.com/missing.json#", "a": 1}',
        ),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
      );
      expect(resolution.hasDollarSchema, isTrue);
      expect(resolution.isPresent, isTrue);
      expect(resolution.schemas, isEmpty);
      expect(resolution.resolveErrors, <String>[
        "Unable to load schema from 'http://example.com/missing.json'. "
            'No schema request service available',
      ]);
    });

    test('file: ids display as filesystem paths in the load error', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"\$schema": "file:///schemas/missing.json"}'),
        schemas: const <JsonSchemaAssociation>[],
      );
      expect(resolution.resolveErrors, <String>[
        "Unable to load schema from '/schemas/missing.json'. "
            'No schema request service available',
      ]);
    });

    test('a known \$schema association still resolves without errors', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"\$schema": "$_schemaUri", "a": 1}'),
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: '$_schemaUri#',
            fileMatch: const <String>[],
            schema: const <String, Object?>{'type': 'object'},
          ),
        ],
      );
      expect(resolution.hasDollarSchema, isTrue);
      expect(resolution.isPresent, isTrue);
      expect(resolution.schemas, hasLength(1));
      expect(resolution.resolveErrors, isEmpty);
    });

    test('jsonSchemaDisplayUri mirrors upstream toDisplayString', () {
      expect(
        jsonSchemaDisplayUri('file:///schemas/missing.json'),
        '/schemas/missing.json',
      );
      expect(
        jsonSchemaDisplayUri('http://example.com/missing.json'),
        'http://example.com/missing.json',
      );
    });
  });

  group('service: options and diagnostic shapes', () {
    test('copyWith keeps and clears the schema severities', () {
      const JsonDiagnosticsOptions base = JsonDiagnosticsOptions(
        schemaValidation: JsonSeverity.error,
        schemaRequest: JsonSeverity.ignore,
      );
      final JsonDiagnosticsOptions kept = base.copyWith(validate: false);
      expect(kept.validate, isFalse);
      expect(kept.schemaValidation, JsonSeverity.error);
      expect(kept.schemaRequest, JsonSeverity.ignore);
      final JsonDiagnosticsOptions cleared = base.copyWith(
        schemaValidation: null,
        schemaRequest: null,
      );
      expect(cleared.schemaValidation, isNull);
      expect(cleared.schemaRequest, isNull);
    });

    test('schema diagnostics use the upstream error codes', () {
      expect(JsonErrorCode.enumValueMismatch, 1);
      expect(JsonErrorCode.deprecated, 2);
      expect(JsonErrorCode.schemaResolveError, 768);
      expect(JsonErrorCode.schemaUnsupportedFeature, 769);
    });

    test('fileMatch is only applied when a URI is supplied', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
      );
      expect(service.validate('{"y": 1}'), isEmpty);

      final List<JsonDiagnostic> diagnostics = service.validate(
        '{"y": 1}',
        uri: 'file:///project/foo.json',
      );
      expect(diagnostics, hasLength(1));
      final JsonDiagnostic d = diagnostics.single;
      expect(d.message, 'Missing property "x".');
      expect(d.severity, MarkerSeverity.warning);
      expect(d.code, 0);
      expect(d.source, isNull);
      expect(rangeList(d.range), <int>[1, 1, 1, 2]);
    });

    test('validateMarkers keeps schema codes, severity and null source', () {
      final JsonLanguageService enumService = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _schemaUri,
            fileMatch: const <String>['*.json'],
            schema: const <String, Object?>{
              'enum': <Object?>['a', 'b'],
            },
          ),
        ],
      );
      final MarkerData marker = enumService
          .validateMarkers('"c"', uri: 'file:///test.json')
          .single;
      expect(marker.code, '1');
      expect(marker.severity, MarkerSeverity.warning);
      expect(marker.source, isNull);
      expect(marker.message, 'Value is not accepted. Valid values: "a", "b".');
      expect(rangeList(marker.range), <int>[1, 1, 1, 4]);

      final MarkerData resolveMarker = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _schemaUri,
            fileMatch: const <String>['*.json'],
            schema: const <String, Object?>{r'$ref': '#/definitions/missing'},
          ),
        ],
      ).validateMarkers('{"a": 1}', uri: 'file:///test.json').single;
      expect(resolveMarker.code, '768');
      expect(resolveMarker.severity, MarkerSeverity.warning);
      expect(resolveMarker.source, isNull);
      expect(
        resolveMarker.message,
        "\$ref '/definitions/missing' in '$_schemaUri' can not be resolved.",
      );
      expect(rangeList(resolveMarker.range), <int>[1, 1, 1, 2]);
    });

    test('validate: false disables schema validation too', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
      );
      expect(
        service.validate(
          '{"y": 1}',
          uri: 'file:///test.json',
          options: const JsonDiagnosticsOptions(validate: false),
        ),
        isEmpty,
      );
    });

    test(
      'deprecated diagnostics stay warnings under schemaValidation: error',
      () {
        final JsonLanguageService service = JsonLanguageService(
          diagnostics: const JsonDiagnosticsOptions(
            schemaValidation: JsonSeverity.error,
          ),
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: _schemaUri,
              fileMatch: const <String>['*.json'],
              schema: const <String, Object?>{'deprecated': true},
            ),
          ],
        );
        final JsonDiagnostic d = service
            .validate('1', uri: 'file:///test.json')
            .single;
        expect(d.severity, MarkerSeverity.warning);
        expect(d.code, JsonErrorCode.deprecated);
        expect(d.message, 'Value is deprecated');
      },
    );
  });

  group('tryJsonSchemaRegex: upstream extendedRegExp behavior', () {
    test('supports the (?i) prefix and rejects invalid patterns', () {
      final RegExp? insensitive = tryJsonSchemaRegex('(?i)^x');
      expect(insensitive, isNotNull);
      expect(insensitive!.hasMatch('X'), isTrue);
      expect(insensitive.hasMatch('y'), isFalse);
      expect(tryJsonSchemaRegex('('), isNull);
    });
  });

  group('executor: JsonValidateRequest carries the document URI', () {
    test('fromDocument captures uri and the executor forwards it', () async {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
      );
      final SynchronousJsonLanguageExecutor executor =
          SynchronousJsonLanguageExecutor(service);
      final Document model = Document.create('{"y": 1}');

      final JsonValidateRequest request = JsonValidateRequest.fromDocument(
        model,
        languageId: 'json',
        uri: 'file:///project/foo.json',
      );
      expect(request.uri, 'file:///project/foo.json');
      final List<JsonDiagnostic> diagnostics = await executor.execute(request);
      expect(diagnostics.single.message, 'Missing property "x".');

      final JsonValidateRequest noUri = JsonValidateRequest.fromDocument(
        model,
        languageId: 'json',
      );
      expect(noUri.uri, isNull);
      expect(await executor.execute(noUri), isEmpty);
    });
  });

  group('mode: validation URI wiring and markers', () {
    JsonLanguageMode modeWith({
      required MarkerService markers,
      String? uri,
      String? Function(Document model)? uriResolver,
    }) {
      return JsonLanguageMode(
        config: JsonLanguageModeConfig(
          uri: uri,
          uriResolver: uriResolver,
          schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
        ),
        markers: markers,
      );
    }

    test('config uri selects fileMatch for validate and markers', () async {
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = modeWith(
        markers: markers,
        uri: 'file:///project/foo.json',
      );
      final Document model = Document.create('{"y": 1}');

      final List<JsonDiagnostic> diagnostics = await mode.validate(model);
      expect(diagnostics.single.message, 'Missing property "x".');

      final JsonDiagnosticsPublishResult published = await mode
          .publishDiagnostics(model);
      expect(published.status, JsonDiagnosticsPublishStatus.published);
      expect(published.markers, hasLength(1));
      final MarkerData marker = markers.markersFor(model).single;
      expect(marker.code, '0');
      expect(marker.severity, MarkerSeverity.warning);
      expect(marker.source, isNull);
      expect(marker.message, 'Missing property "x".');
      expect(rangeList(marker.range), <int>[1, 1, 1, 2]);

      // An explicit URI override takes precedence and clears the markers
      // when the overridden document matches no schema.
      final List<JsonDiagnostic> other = await mode.validate(
        model,
        uri: 'file:///project/foo.yaml',
      );
      expect(other, isEmpty);
      final JsonDiagnosticsPublishResult cleared = await mode
          .publishDiagnostics(model, uri: 'file:///project/foo.yaml');
      expect(cleared.published, isTrue);
      expect(cleared.markers, isEmpty);
      expect(markers.markersFor(model), isEmpty);
      mode.dispose();
    });

    test(
      'uriResolver supplies the URI for validate and bindDiagnostics',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = modeWith(
          markers: markers,
          uriResolver: (Document model) => 'file:///project/foo.json',
        );
        final Document model = Document.create('{"y": 1}');

        expect(
          (await mode.validate(model)).single.message,
          'Missing property "x".',
        );

        final JsonDocumentDiagnosticsHandle handle = mode.bindDiagnostics(
          model,
          debounce: const Duration(milliseconds: 1),
        );
        final JsonDiagnosticsPublishResult initial =
            await handle.initialValidation;
        expect(initial.status, JsonDiagnosticsPublishStatus.published);
        expect(initial.markers, hasLength(1));
        expect(markers.markersFor(model), hasLength(1));
        handle.dispose();
        expect(markers.markersFor(model), isEmpty);
        mode.dispose();
      },
    );

    test(
      'without a uri fileMatch schemas do not produce diagnostics',
      () async {
        final MarkerService markers = MarkerService();
        final JsonLanguageMode mode = modeWith(markers: markers);
        final Document model = Document.create('{"y": 1}');
        expect(await mode.validate(model), isEmpty);
        final JsonDiagnosticsPublishResult published = await mode
            .publishDiagnostics(model);
        expect(published.published, isTrue);
        expect(markers.markersFor(model), isEmpty);
        mode.dispose();
      },
    );
  });

  group('JsonDiagnosticsPublisher: optional uri for schema validation', () {
    test('fileMatch validation only runs with the publisher uri', () {
      final MarkerService markers = MarkerService();
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_requiredXAssociation()],
      );
      final Document model = Document.create('{"y": 1}');

      final JsonDiagnosticsPublisher noUri = JsonDiagnosticsPublisher(
        service: service,
        markers: markers,
      );
      expect(noUri.validate(model), isEmpty);
      expect(markers.markersFor(model), isEmpty);

      final JsonDiagnosticsPublisher withUri = JsonDiagnosticsPublisher(
        service: service,
        markers: markers,
        uri: 'file:///project/foo.json',
        owner: 'custom:json',
      );
      final List<MarkerData> data = withUri.validate(model);
      expect(data, hasLength(1));
      expect(data.single.message, 'Missing property "x".');
      expect(data.single.code, '0');
      expect(markers.markersFor(model, owner: 'custom:json'), hasLength(1));
    });
  });

  group('unsupported meta-schema features (code 769) and draft-03', () {
    const String schema2Uri = 'https://example.com/schema2.json';
    const String dynamicRefWarning =
        r'The schema uses meta-schema features ($dynamicRef) that are not yet supported by the validator.';
    const String combinedWarning =
        r'The schema uses meta-schema features ($dynamicRef, $recursiveRef) that are not yet supported by the validator.';
    const String draft03Error = 'Draft-03 schemas are not supported.';

    JsonDocument parse(String text) {
      return JsonParser.parse(
        JsonTextDocument(text),
        languageId: 'json',
        collectComments: true,
      );
    }

    JsonSchemaAssociation association(
      Map<String, Object?> schema, {
      String uri = _schemaUri,
      List<String> fileMatch = const <String>['*.json'],
    }) {
      return JsonSchemaAssociation(
        uri: uri,
        fileMatch: fileMatch,
        schema: schema,
      );
    }

    const Map<String, Object?> dynamicRefSchema = <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'a': <String, Object?>{r'$dynamicRef': '#x'},
      },
    };

    test('resolver exposes warnings for \$recursiveRef / \$dynamicRef', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'a': <String, Object?>{
                r'$recursiveRef': '#',
                r'$dynamicRef': '#x',
              },
            },
          }),
        ],
      );
      expect(resolution.resolveErrors, isEmpty);
      expect(resolution.resolveWarnings, <String>[
        r'The schema uses meta-schema features ($recursiveRef, $dynamicRef) that are not yet supported by the validator.',
      ]);
    });

    test('resolver collects warnings even when resolve errors exist', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            r'$dynamicRef': '#x',
            r'$ref': '#/definitions/missing',
          }),
        ],
      );
      expect(resolution.resolveErrors, <String>[
        "\$ref '/definitions/missing' in '$_schemaUri' can not be resolved.",
      ]);
      // Upstream `resolveSchemaContent` always builds the warning list; only
      // `JSONValidation` suppresses it when `schema.errors` is non-empty.
      expect(resolution.resolveWarnings, <String>[dynamicRefWarning]);

      final List<JsonDiagnostic> diagnostics = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            r'$dynamicRef': '#x',
            r'$ref': '#/definitions/missing',
          }),
        ],
      ).validate('{"a": 1}', uri: 'file:///test.json');
      expect(diagnostics, hasLength(1));
      expect(diagnostics.single.code, JsonErrorCode.schemaResolveError);
      expect(diagnostics.single.message, contains('can not be resolved'));
    });

    test('combined fileMatch branches pool features in LIFO order', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'a': <String, Object?>{r'$recursiveRef': '#'},
            },
          }),
          association(dynamicRefSchema, uri: schema2Uri),
        ],
      );
      expect(resolution.resolveErrors, isEmpty);
      expect(resolution.schemas, hasLength(2));
      expect(resolution.resolveWarnings, <String>[combinedWarning]);
    });

    test('draft-03 root resolves to {} with the upstream error only', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            r'$schema': 'http://json-schema.org/draft-03/schema#',
            r'$ref': '#/definitions/missing',
            'type': 'object',
          }),
        ],
      );
      expect(resolution.schemas, <Map<String, Object?>>[<String, Object?>{}]);
      // The early draft-03 return happens before ref resolution: only the
      // draft-03 error is kept.
      expect(resolution.resolveErrors, <String>[draft03Error]);
      expect(resolution.resolveWarnings, isEmpty);
    });

    test('combined fileMatch draft-03 branch is not rejected', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            r'$schema': 'http://json-schema.org/draft-03/schema#',
            'type': 'object',
          }),
          association(const <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'a': <String, Object?>{'type': 'number'},
            },
          }, uri: schema2Uri),
        ],
      );
      expect(resolution.resolveErrors, isEmpty);
      expect(resolution.schemas, hasLength(2));
      expect(resolution.resolveWarnings, isEmpty);
    });

    test('draft-03 reached through an external \$ref is not rejected', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parse('{"a": 1}'),
        uri: 'file:///test.json',
        schemas: <JsonSchemaAssociation>[
          association(<String, Object?>{r'$ref': schema2Uri}),
          JsonSchemaAssociation(
            uri: schema2Uri,
            schema: const <String, Object?>{
              r'$schema': 'http://json-schema.org/draft-03/schema#',
              'type': 'string',
            },
          ),
        ],
      );
      // Upstream resolves external refs through `getUnresolvedSchema`, so the
      // target's `$schema` is merged into the node instead of being checked as
      // a root; the merged `type` still validates.
      expect(resolution.resolveErrors, isEmpty);
      expect(resolution.schemas, hasLength(1));
      expect(resolution.schemas.single['type'], 'string');
    });

    test('service reports 769 with schemaRequest severity and null source', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[association(dynamicRefSchema)],
      );
      final JsonDiagnostic d = service
          .validate('{"a": 1}', uri: 'file:///test.json')
          .single;
      expect(d.message, dynamicRefWarning);
      expect(d.code, JsonErrorCode.schemaUnsupportedFeature);
      expect(d.severity, MarkerSeverity.warning);
      expect(d.source, isNull);
      expect(rangeList(d.range), <int>[1, 1, 1, 2]);
    });

    test('warning uses schemaRequest severity; ignores gate warnings only', () {
      const Map<String, Object?> schema = <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'a': <String, Object?>{r'$dynamicRef': '#x', 'type': 'number'},
        },
      };
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[association(schema)],
      );
      final List<JsonDiagnostic> error = service.validate(
        '{"a": "s"}',
        uri: 'file:///test.json',
        options: const JsonDiagnosticsOptions(
          schemaRequest: JsonSeverity.error,
        ),
      );
      expect(error.map((JsonDiagnostic d) => d.code), <int>[769, 0]);
      expect(error.first.severity, MarkerSeverity.error);
      expect(error.first.message, dynamicRefWarning);
      expect(error.last.message, 'Incorrect type. Expected "number".');

      final List<JsonDiagnostic> ignoreRequest = service.validate(
        '{"a": "s"}',
        uri: 'file:///test.json',
        options: const JsonDiagnosticsOptions(
          schemaRequest: JsonSeverity.ignore,
        ),
      );
      expect(ignoreRequest, hasLength(1));
      expect(ignoreRequest.single.code, 0);
      expect(
        ignoreRequest.single.message,
        'Incorrect type. Expected "number".',
      );

      expect(
        service.validate(
          '{"a": "s"}',
          uri: 'file:///test.json',
          options: const JsonDiagnosticsOptions(
            schemaValidation: JsonSeverity.ignore,
          ),
        ),
        isEmpty,
      );
      expect(
        service.validate(
          '{"a": "s"}',
          uri: 'file:///test.json',
          options: const JsonDiagnosticsOptions(validate: false),
        ),
        isEmpty,
      );
    });

    test('draft-03 error skips semantics and targets the \$schema value', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          association(const <String, Object?>{
            r'$schema': 'http://json-schema.org/draft-03/schema#',
            'required': <Object?>['x'],
          }),
        ],
      );
      final JsonDiagnostic d = service
          .validate(
            '{"\$schema": "$_schemaUri", "a": 1}',
            uri: 'file:///test.json',
          )
          .single;
      expect(d.message, draft03Error);
      expect(d.code, JsonErrorCode.schemaResolveError);
      expect(d.severity, MarkerSeverity.warning);
      expect(d.source, isNull);
      expect(rangeList(d.range), <int>[1, 13, 1, 46]);
    });

    test('validateMarkers keeps code 769 and null source', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[association(dynamicRefSchema)],
      );
      final MarkerData marker = service
          .validateMarkers('{"a": 1}', uri: 'file:///test.json')
          .single;
      expect(marker.code, '769');
      expect(marker.severity, MarkerSeverity.warning);
      expect(marker.source, isNull);
      expect(marker.message, dynamicRefWarning);
      expect(rangeList(marker.range), <int>[1, 1, 1, 2]);
    });

    test('validateAsync reports draft-03 from a loaded schema', () async {
      final List<String> requested = <String>[];
      JsonDiagnosticsOptions options() {
        return JsonDiagnosticsOptions(
          schemaRequestService: (String uri) async {
            requested.add(uri);
            // A BOM load error is recorded before resolution; upstream
            // `resolveSchemaContent`'s draft-03 early return drops it.
            return '\uFEFF{"\$schema": "http://json-schema.org/draft-03/schema#", "type": "string"}';
          },
        );
      }

      final JsonLanguageService service = JsonLanguageService();
      final JsonDiagnostic d = (await service.validateAsync(
        '{"\$schema": "$_schemaUri", "a": 1}',
        options: options(),
      )).single;
      expect(d.message, draft03Error);
      expect(d.code, JsonErrorCode.schemaResolveError);
      expect(d.severity, MarkerSeverity.warning);
      expect(rangeList(d.range), <int>[1, 13, 1, 46]);
      expect(requested, <String>[_schemaUri]);

      // The loaded schema is cached per service; the host is not asked again.
      final List<JsonDiagnostic> again = await service.validateAsync(
        '{"\$schema": "$_schemaUri", "a": 1}',
        options: options(),
      );
      expect(again.single.message, draft03Error);
      expect(requested, <String>[_schemaUri]);
    });

    test('validateAsync warns before semantics for loaded schemas', () async {
      final JsonLanguageService service = JsonLanguageService();
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"\$schema": "$_schemaUri", "a": "s"}',
        options: JsonDiagnosticsOptions(
          schemaRequestService: (String uri) async => '{"type": "object", "properties": {"a": {"\$dynamicRef": "#x", "type": "number"}}}',
        ),
      );
      expect(diagnostics.map((JsonDiagnostic d) => d.code), <int>[769, 0]);
      expect(diagnostics.first.message, dynamicRefWarning);
      expect(diagnostics.first.severity, MarkerSeverity.warning);
      expect(rangeList(diagnostics.first.range), <int>[1, 13, 1, 46]);
      expect(diagnostics.last.message, 'Incorrect type. Expected "number".');
    });

    test('validateAsync pools loaded combined fileMatch warnings', () async {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: _schemaUri,
            fileMatch: const <String>['*.json'],
          ),
          JsonSchemaAssociation(
            uri: schema2Uri,
            fileMatch: const <String>['*.json'],
          ),
        ],
      );
      final JsonDiagnostic d = (await service.validateAsync(
        '{"a": 1}',
        uri: 'file:///test.json',
        options: JsonDiagnosticsOptions(
          schemaRequestService: (String uri) async => uri == schema2Uri
              ? '{"type":"object","properties":{"a":{"\$dynamicRef":"#x"}}}'
              : '{"type":"object","properties":{"a":{"\$recursiveRef":"#"}}}',
        ),
      )).single;
      expect(d.code, JsonErrorCode.schemaUnsupportedFeature);
      expect(d.message, combinedWarning);
      expect(rangeList(d.range), <int>[1, 1, 1, 2]);
    });

    test(
      'validateAsync rejects a single loaded fileMatch draft-03 root',
      () async {
        final JsonLanguageService service = JsonLanguageService(
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: _schemaUri,
              fileMatch: const <String>['*.json'],
            ),
          ],
        );
        final JsonDiagnostic d = (await service.validateAsync(
          '{"a": 1}',
          uri: 'file:///test.json',
          options: JsonDiagnosticsOptions(
            schemaRequestService: (String uri) async => '{"\$schema": "http://json-schema.org/draft-03/schema", "type": "object"}',
          ),
        )).single;
        expect(d.code, JsonErrorCode.schemaResolveError);
        expect(d.message, draft03Error);
        expect(rangeList(d.range), <int>[1, 1, 1, 2]);
      },
    );

    test(
      'validateAsync leaves a loaded draft-03 combined branch alone',
      () async {
        final JsonLanguageService service = JsonLanguageService(
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: _schemaUri,
              fileMatch: const <String>['*.json'],
            ),
            JsonSchemaAssociation(
              uri: schema2Uri,
              fileMatch: const <String>['*.json'],
            ),
          ],
        );
        JsonDiagnosticsOptions options() {
          return JsonDiagnosticsOptions(
            schemaRequestService: (String uri) async => uri == schema2Uri
                ? '{"type":"object","properties":{"a":{"type":"number"}}}'
                : '{"\$schema":"http://json-schema.org/draft-03/schema#","type":"object"}',
          );
        }

        expect(
          await service.validateAsync(
            '{"a": 1}',
            uri: 'file:///test.json',
            options: options(),
          ),
          isEmpty,
        );
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          '{"a": "s"}',
          uri: 'file:///test.json',
          options: options(),
        );
        expect(diagnostics.single.code, 0);
        expect(
          diagnostics.single.message,
          'Incorrect type. Expected "number".',
        );
      },
    );
  });
}
