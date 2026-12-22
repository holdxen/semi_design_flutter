// Unit tests for the bundled JSON Schema draft-04 / draft-07 meta-schema
// bodies (`lib/src/monaco/languages/json/bundled_meta_schemas.dart`).
//
// The upstream-derived oracle lives in
// `json_schema_bundled_reference_test.dart` /
// `reference/upstream_json_schema_bundled_reference.json` (captured from
// `vscode-json-languageservice@5.3.11`). These tests pin the service/cache
// mechanics directly:
//   * bundled contribution bodies are local handles, not host loads
//     (`cache.length` stays 0, `contains` stays false, no request callback);
//   * `validate` (sync) and `validateAsync` both resolve a bundled draft
//     `$schema` without a request service; https draft ids stay unbundled;
//   * `resetSchema` clears a bundled contribution (`true` then `false`), makes
//     the next async resolution load from the host (or report the no-service
//     768 error), and `clear()` / `resetSchemas()` restore the bundled bodies;
//   * a fresh service re-registers the bundled contributions;
//   * `fileMatch`, `$ref`, and configured inline overrides under a bundled id
//     follow the upstream handle precedence (inline content overrides the
//     bundle both with and without `#`);
//   * `registeredSchemaIds` / `$schema` completion still expose exactly the
//     two bundled draft ids in registration order.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _d04 = 'http://json-schema.org/draft-04/schema#';
const String _d07 = 'http://json-schema.org/draft-07/schema#';
const String _d04Id = 'http://json-schema.org/draft-04/schema';
const String _d07Id = 'http://json-schema.org/draft-07/schema';
const String _httpsD07 = 'https://json-schema.org/draft-07/schema';
const String _uri = 'file:///work/project/schema.json';

List<String> _messages(List<JsonDiagnostic> list) =>
    list.map((JsonDiagnostic d) => d.message).toList();

void main() {
  group('bundled bodies and cache registration', () {
    test('two normalized ids in upstream contribution order', () {
      expect(bundledJsonSchemaIds, <String>[_d04Id, _d07Id]);
      expect(bundledJsonSchemaTexts.keys.toList(), <String>[_d04Id, _d07Id]);
      expect(bundledJsonSchemaTexts[_d04Id]!.length, 5942);
      expect(bundledJsonSchemaTexts[_d07Id]!.length, 7109);
    });

    test('bodies decode to fresh private copies keyed with or without #', () {
      final Map<String, Object?> a = bundledJsonSchemaBody(_d07)!;
      expect(a[r'$schema'], isNull);
      expect(a['type'], <Object?>['object', 'boolean']);
      expect(
        (a['properties'] as Map<String, Object?>).keys,
        containsAll(<String>[r'$id', r'$ref', r'$schema', 'type', 'required']),
      );
      final Map<String, Object?> b = bundledJsonSchemaBody(_d07Id)!;
      expect(b, isNot(same(a)));
      expect(b, a);
      a['mutated'] = true;
      expect(bundledJsonSchemaBody(_d07Id)!.containsKey('mutated'), isFalse);
      expect(bundledJsonSchemaBody(_d04)![r'$schema'], _d04);
      expect(bundledJsonSchemaBody('$_d04Id#'), isNotNull);
      expect(bundledJsonSchemaBody(''), isNull);
      expect(bundledJsonSchemaBody(_httpsD07), isNull);
      expect(
        bundledJsonSchemaBody('http://json-schema.org/draft-06/schema'),
        isNull,
      );
    });

    test(
      'cache registers both bundled bodies as local contribution handles',
      () {
        final JsonSchemaCache cache = JsonSchemaCache();
        expect(cache.length, 0);
        expect(cache.contains(_d04Id), isFalse);
        expect(cache.contains(_d07Id), isFalse);
        expect(cache.bundledContributionSchema(_d04), isNotNull);
        expect(cache.bundledContributionSchema(_d04Id), isNotNull);
        expect(cache.bundledContributionSchema(_d07), isNotNull);
        expect((cache.bundledContributionSchema(_d07)![r'$schema']), isNull);
        expect(cache.bundledContributionSchema('file:///other.json'), isNull);

        // Resolving locally never becomes a host load entry.
        final JsonLanguageService service = JsonLanguageService();
        service.validate('{"\$schema":"$_d07","type":"string"}', uri: _uri);
        expect(service.schemaCache.length, 0);
        expect(service.schemaCache.contains(_d07Id), isFalse);
      },
    );
  });

  group('draft meta-validation without a host', () {
    test(
      'valid draft-07 and draft-04 schema documents have 0 diagnostics',
      () async {
        final JsonLanguageService service = JsonLanguageService();
        for (final String draft in <String>[_d07, _d04]) {
          final String text =
              '{"\$schema":"$draft","type":"object","properties":'
              '{"a":{"type":"string"}}}';
          expect(service.validate(text, uri: _uri), isEmpty);
          expect(await service.validateAsync(text, uri: _uri), isEmpty);
        }
      },
    );

    test('invalid draft-07 schema documents report meta-schema violations', () async {
      final JsonLanguageService service = JsonLanguageService();
      final List<JsonDiagnostic> typeErrors = service.validate(
        '{"\$schema":"$_d07","type":123}',
        uri: _uri,
      );
      expect(typeErrors, hasLength(1));
      expect(typeErrors.single.code, 1);
      expect(
        typeErrors.single.message,
        'Value is not accepted. Valid values: '
        '"array", "boolean", "integer", "null", "number", "object", "string".',
      );
      expect(typeErrors.single.range.startColumn, 61);
      expect(typeErrors.single.range.endColumn, 64);

      final List<JsonDiagnostic> requiredNotArray = await service.validateAsync(
        '{"\$schema":"$_d07","required":"foo"}',
        uri: _uri,
      );
      expect(_messages(requiredNotArray), <String>[
        'Incorrect type. Expected "array".',
      ]);
      expect(requiredNotArray.single.code, JsonErrorCode.undefined);

      expect(
        _messages(
          service.validate(
            '{"\$schema":"$_d07","required":["a","a"]}',
            uri: _uri,
          ),
        ),
        <String>['Array has duplicate items.'],
      );

      // Draft-07's stringArray has no minItems: an empty required list is valid.
      expect(
        service.validate('{"\$schema":"$_d07","required":[]}', uri: _uri),
        isEmpty,
      );

      // Nested schemas resolve through the meta-schema's recursive `#` refs.
      final List<JsonDiagnostic> nested = service.validate(
        '{"\$schema":"$_d07","properties":{"a":{"type":123}}}',
        uri: _uri,
      );
      expect(nested.single.message, contains('Value is not accepted.'));
      expect(
        _messages(
          service.validate(
            '{"\$schema":"$_d07","definitions":{"a":{"required":"x"}}}',
            uri: _uri,
          ),
        ),
        <String>['Incorrect type. Expected "array".'],
      );
    });

    test('invalid draft-04 schema documents report draft-04 violations', () async {
      final JsonLanguageService service = JsonLanguageService();
      // Draft-04's `type` is `anyOf: [simpleTypes, array-of-simpleTypes]`; the
      // first branch's string check and the enum check both surface.
      final List<JsonDiagnostic> typeErrors = service.validate(
        '{"\$schema":"$_d04","type":123}',
        uri: _uri,
      );
      expect(typeErrors.map((JsonDiagnostic d) => d.message).toList(), <String>[
        'Incorrect type. Expected "string".',
        'Value is not accepted. Valid values: '
            '"array", "boolean", "integer", "null", "number", "object", '
            '"string".',
      ]);
      expect(typeErrors.map((JsonDiagnostic d) => d.code).toList(), <int>[
        0,
        1,
      ]);

      expect(
        _messages(
          await service.validateAsync(
            '{"\$schema":"$_d04","required":[]}',
            uri: _uri,
          ),
        ),
        <String>['Array has too few items. Expected 1 or more.'],
      );
      expect(
        _messages(service.validate('{"\$schema":"$_d04","id":123}', uri: _uri)),
        <String>['Incorrect type. Expected "string".'],
      );
      expect(
        _messages(
          service.validate(
            '{"\$schema":"$_d04","dependencies":{"a":123}}',
            uri: _uri,
          ),
        ),
        <String>['Incorrect type. Expected "object".'],
      );
      // Draft-04 additionalProperties is ANYOF boolean/ref: the boolean branch
      // is reported.
      expect(
        _messages(
          service.validate(
            '{"\$schema":"$_d04","additionalProperties":123}',
            uri: _uri,
          ),
        ),
        <String>['Incorrect type. Expected "boolean".'],
      );
    });

    test('bundled http ids need no request service; https stays a host load', () async {
      // No schemaRequestService at all: bundled drafts still resolve locally.
      final JsonLanguageService service = JsonLanguageService();
      final List<JsonDiagnostic> asyncInvalid = await service.validateAsync(
        '{"\$schema":"$_d07","type":123}',
        uri: _uri,
      );
      expect(asyncInvalid, hasLength(1));
      expect(asyncInvalid.single.code, 1);

      // Upstream registers only the http ids; the https spelling is loaded via
      // `loadSchema` (http://json-schema.org/ -> https rewrite applies to
      // requests, not to the registered handle lookup).
      final List<JsonDiagnostic> httpsSync = service.validate(
        '{"\$schema":"$_httpsD07#","type":123}',
        uri: _uri,
      );
      expect(httpsSync.single.code, JsonErrorCode.schemaResolveError);
      expect(
        httpsSync.single.message,
        "Unable to load schema from '$_httpsD07'. "
        'No schema request service available',
      );
      final List<JsonDiagnostic> httpsAsync = await service.validateAsync(
        '{"\$schema":"$_httpsD07#","type":123}',
        uri: _uri,
      );
      expect(httpsAsync.single.code, JsonErrorCode.schemaResolveError);
      expect(httpsAsync.single.message, contains('No schema request service'));
    });

    test('sync JsonSchemaResolver.resolve returns the bundled meta-schema', () {
      final JsonSchemaResolution resolution = JsonSchemaResolver.resolve(
        document: parseJson('{"\$schema":"$_d07","type":"string"}'),
        uri: _uri,
      );
      expect(resolution.hasDollarSchema, isTrue);
      expect(resolution.isPresent, isTrue);
      expect(resolution.resolveErrors, isEmpty);
      expect(resolution.schemas, hasLength(1));
      final Map<String, Object?> schema = resolution.schemas.single;
      expect(schema['properties'], isA<Map<String, Object?>>());
      expect(schema['definitions'], isA<Map<String, Object?>>());

      final JsonSchemaResolution draft04 = JsonSchemaResolver.resolve(
        document: parseJson('{"\$schema":"$_d04","type":"string"}'),
        uri: _uri,
      );
      expect(draft04.resolveErrors, isEmpty);
      expect(draft04.schemas.single[r'$schema'], _d04);
    });
  });

  group('cache reset and clear semantics for bundled contributions', () {
    test('resetSchema is true once then false; clear restores both bodies', () {
      final JsonSchemaCache cache = JsonSchemaCache();
      expect(cache.bundledContributionSchema(_d04), isNotNull);
      expect(cache.bundledContributionSchema(_d07), isNotNull);

      expect(cache.resetSchema(_d04), isTrue);
      expect(cache.resetSchema(_d04), isFalse);
      expect(cache.resetSchema(_d04Id), isFalse);
      expect(cache.bundledContributionSchema(_d04), isNull);
      expect(cache.bundledContributionSchema(_d04Id), isNull);
      // Draft-07 is an independent contribution handle.
      expect(cache.bundledContributionSchema(_d07), isNotNull);

      expect(cache.resetSchema(_d07), isTrue);
      expect(cache.resetSchema(_d07), isFalse);
      expect(cache.bundledContributionSchema(_d07), isNull);
      expect(cache.resetSchema('file:///no/handle.json'), isFalse);
      expect(cache.resetSchema(''), isFalse);

      // `clear()` = upstream `clearExternalSchemas` restoring the contribution
      // handles: both bundled bodies are available again and reset-able again.
      cache.clear();
      expect(cache.bundledContributionSchema(_d04), isNotNull);
      expect(cache.bundledContributionSchema(_d07), isNotNull);
      expect(cache.length, 0);
      expect(cache.resetSchema(_d04), isTrue);
      expect(cache.resetSchema(_d04), isFalse);
    });

    test(
      'service resetSchemas restores bundled bodies; sync validate stays local',
      () async {
        final JsonLanguageService service = JsonLanguageService();
        const String valid =
            '{"\$schema":"$_d07","type":"object","properties":'
            '{"a":{"type":"string"}}}';
        const String invalid = '{"\$schema":"$_d07","type":123}';

        expect(await service.validateAsync(valid, uri: _uri), isEmpty);
        expect(service.resetSchema(_d07), isTrue);
        expect(service.resetSchema(_d07), isFalse);

        // The cleared contribution handle has no local content: the async
        // path reports the no-request-service load error.
        final List<JsonDiagnostic> afterReset = await service.validateAsync(
          invalid,
          uri: _uri,
        );
        expect(afterReset.single.code, JsonErrorCode.schemaResolveError);
        expect(
          afterReset.single.message,
          "Unable to load schema from '$_d07Id'. "
          'No schema request service available',
        );
        // The synchronous entry point has no cache and keeps using the bundled
        // contribution body (documented sync-path behavior).
        expect(service.validate(invalid, uri: _uri), hasLength(1));
        expect(service.validate(invalid, uri: _uri).single.code, 1);

        // Draft-04's contribution is independent and still active.
        expect(
          _messages(
            await service.validateAsync(
              '{"\$schema":"$_d04","type":123}',
              uri: _uri,
            ),
          ),
          hasLength(2),
        );

        service.resetSchemas();
        // Bundled bodies are re-registered by resetSchemas (a port extension
        // mirroring upstream clearExternalSchemas for the contributions).
        expect(await service.validateAsync(valid, uri: _uri), isEmpty);
        expect(await service.validateAsync(invalid, uri: _uri), hasLength(1));
        expect(service.validate(invalid, uri: _uri).single.code, 1);
        expect(service.resetSchema(_d07), isTrue);
      },
    );

    test('after reset the bundled id loads from the host, caches, and resetSchemas '
        're-registers the bundle', () async {
      final List<String> requests = <String>[];
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: JsonDiagnosticsOptions.json.copyWith(
          schemaRequestService: (String uri) async {
            requests.add(uri);
            return '{"type":"object","required":["x"]}';
          },
        ),
      );
      const String text = '{"\$schema":"$_d07","type":123}';
      expect(service.validate(text, uri: _uri), hasLength(1));
      expect(requests, isEmpty);

      expect(service.resetSchema(_d07), isTrue);
      expect(service.resetSchema(_d07), isFalse);

      final List<JsonDiagnostic> afterReset = await service.validateAsync(
        text,
        uri: _uri,
      );
      expect(requests, <String>[_httpsD07]);
      expect(_messages(afterReset), <String>['Missing property "x".']);
      expect(afterReset.single.code, JsonErrorCode.undefined);

      // Cached host load: repeated validation does not request again.
      await service.validateAsync(text, uri: _uri);
      expect(requests, <String>[_httpsD07]);

      // resetSchemas drops the host cache and re-registers the bundle: the
      // draft document is meta-validated again with no new request.
      service.resetSchemas();
      requests.clear();
      final List<JsonDiagnostic> metaErrors = await service.validateAsync(
        text,
        uri: _uri,
      );
      expect(requests, isEmpty);
      expect(metaErrors.single.code, 1);
      expect(metaErrors.single.message, contains('Value is not accepted.'));
      expect(service.resetSchema(_d07), isTrue);
    });

    test('a fresh service re-registers the bundled contributions', () async {
      final JsonLanguageService first = JsonLanguageService();
      first.resetSchema(_d07);
      first.resetSchema(_d04);
      final List<JsonDiagnostic> cleared = await first.validateAsync(
        '{"\$schema":"$_d07","type":123}',
        uri: _uri,
      );
      expect(cleared.single.code, JsonErrorCode.schemaResolveError);

      final JsonLanguageService fresh = JsonLanguageService();
      expect(
        await fresh.validateAsync(
          '{"\$schema":"$_d07","type":"object"}',
          uri: _uri,
        ),
        isEmpty,
      );
      expect(fresh.resetSchema(_d07), isTrue);
      expect(fresh.resetSchema(_d04), isTrue);
    });
  });

  group('selection and override precedence', () {
    test('fileMatch association on a bundled id without inline content uses the bundle', () async {
      final JsonLanguageService service = JsonLanguageService(
        schemas: const <JsonSchemaAssociation>[
          JsonSchemaAssociation(uri: _d07, fileMatch: <String>['schema.json']),
        ],
      );
      final List<JsonDiagnostic> sync = service.validate(
        '{"type":123}',
        uri: _uri,
      );
      expect(sync.single.code, 1);
      final List<JsonDiagnostic> async = await service.validateAsync(
        '{"type":123}',
        uri: _uri,
      );
      expect(async.single.code, 1);
      expect(service.schemaCache.length, 0);
    });

    test(r'$ref to a bundled draft id resolves locally in both paths', () async {
      final JsonLanguageService service = JsonLanguageService(
        schemas: const <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'file:///work/project/custom.json',
            fileMatch: <String>['schema.json'],
            schema: <String, Object?>{r'$ref': _d07},
          ),
        ],
      );
      final List<JsonDiagnostic> sync = service.validate(
        '{"type":123}',
        uri: _uri,
      );
      expect(sync.single.code, 1);
      expect(sync.single.message, contains('Value is not accepted.'));
      final List<JsonDiagnostic> async = await service.validateAsync(
        '{"type":123}',
        uri: _uri,
      );
      expect(async.single.code, 1);
      expect(service.schemaCache.length, 0);

      // A fileMatch schema referencing the draft can also validate a valid doc.
      final List<JsonDiagnostic> valid = service.validate(
        '{"type":"string"}',
        uri: _uri,
      );
      expect(valid, isEmpty);
      final List<JsonDiagnostic> validAsync = await service.validateAsync(
        '{"type":"string"}',
        uri: _uri,
      );
      expect(validAsync, isEmpty);
    });

    for (final String overrideUri in <String>[_d07, _d07Id]) {
      test('configured inline schema under $overrideUri overrides the bundle', () async {
        final JsonLanguageService service = JsonLanguageService(
          schemas: <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: overrideUri,
              schema: const <String, Object?>{
                'type': 'object',
                'required': <Object?>['foo'],
              },
            ),
          ],
        );
        const String text = '{"\$schema":"$_d07","type":123}';
        // The custom schema is validated instead of the bundled meta-schema.
        expect(_messages(service.validate(text, uri: _uri)), <String>[
          'Missing property "foo".',
        ]);
        expect(
          _messages(await service.validateAsync(text, uri: _uri)),
          <String>['Missing property "foo".'],
        );
        expect(service.schemaCache.length, 0);

        // Resetting the overridden handle clears the inline content; with no
        // request service the next async resolve reports the load error.
        expect(service.resetSchema(_d07), isTrue);
        expect(service.resetSchema(_d07), isFalse);
        final List<JsonDiagnostic> afterReset = await service.validateAsync(
          text,
          uri: _uri,
        );
        expect(afterReset.single.code, JsonErrorCode.schemaResolveError);
        expect(
          afterReset.single.message,
          contains('No schema request service'),
        );

        // resetSchemas re-registers the inline override (and the bundle) again.
        service.resetSchemas();
        expect(
          _messages(await service.validateAsync(text, uri: _uri)),
          <String>['Missing property "foo".'],
        );
        expect(service.resetSchema(_d07), isTrue);
      });
    }

    test(
      'registeredSchemaIds keeps the two bundled ids first and deduplicated',
      () {
        final List<String> ids = JsonSchemaResolver.registeredSchemaIds(
          const <JsonSchemaAssociation>[
            JsonSchemaAssociation(
              uri: 'https://example.com/schema.json',
              fileMatch: <String>['*.json'],
            ),
            JsonSchemaAssociation(uri: _d07),
            JsonSchemaAssociation(uri: _d04Id),
            JsonSchemaAssociation(uri: 'file:///local.json'),
          ],
        );
        expect(ids.take(2).toList(), <String>[_d04Id, _d07Id]);
        expect(ids, <String>[
          _d04Id,
          _d07Id,
          'https://example.com/schema.json',
        ]);
      },
    );

    test(r'$schema value completion still offers only the two bundled ids', () {
      final JsonLanguageService service = JsonLanguageService();
      const String text = '{"\$schema": ""}';
      final JsonCompletionList result = service.complete(
        text,
        const Position(1, 14),
        uri: _uri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      );
      expect(
        result.items.map((JsonCompletionItem i) => i.label).toList(),
        <String>[
          '"http://json-schema.org/draft-04/schema#"',
          '"http://json-schema.org/draft-07/schema#"',
        ],
      );
      expect(
        result.items.map((JsonCompletionItem i) => i.kind).toList(),
        <JsonCompletionItemKind>[
          JsonCompletionItemKind.module,
          JsonCompletionItemKind.module,
        ],
      );
    });
  });
}
