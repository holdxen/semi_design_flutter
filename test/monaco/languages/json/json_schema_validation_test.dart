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
// numeric/string constraints, allOf/anyOf/oneOf/not/if-then-else, deprecated),
// draft selection (draft-07 array items vs default 2020-12),
// fileMatch/root `$schema` selection, resolve errors (code 768),
// schemaRequest/schemaValidation severities, schema-selected comment /
// trailing-comma allowances and diagnostic ordering. Remaining gaps are listed
// in the header of `json_schema_validation.dart`. The "upstream parser.test.ts:
// property dependencies" group replays the upstream unit tests for
// `dependentRequired` / `dependentSchemas` / `dependencies`.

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
}
