// Semantics tests for remote/relative `\$schema` loading in the JSON core.
//
// Reference-captured upstream expectations live in
// `json_schema_loading_reference_test.dart`; this file exercises the
// host-facing seams and the service/mode/executor wiring directly:
//   * `JsonDiagnosticsOptions.schemaRequestService` /
//     `relativePathResolver`, service-level overrides, `copyWith`;
//   * `resolveJsonSchemaRelativePath` / `jsonSchemaHasScheme` /
//     `jsonSchemaRequestErrorText` (upstream `workspaceContext` and load error
//     formatting);
//   * `JsonSchemaResolver.resolveAsync`: relative `\$schema` resolution,
//     `http(s)`, request URI, failures/null/throw/no-service, external
//     `fileMatch` associations, per-URI caching and `resetSchema`;
//   * `JsonLanguageService.validateAsync` / `validateMarkersAsync` /
//     `completeAsync` / `hoverAsync` / `documentColorsAsync` with one shared
//     cache, plus the sync entry points staying local-association-only;
//   * `SynchronousJsonLanguageExecutor`, `JsonLanguageMode` and
//     `JsonDiagnosticsPublisher.validateAsync` using a fake host callback.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/color.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/marker_service.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json_bindings.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const String _project = 'file:///work/project';
const String _configUri = '$_project/config.json';
const String _schemaUri = '$_project/schema.json';

/// Schema used by most tests: a `name` string property, an `age` integer and a
/// `color` string with `format: color`.
const Map<String, Object?> _schema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'name': <String, Object?>{
      'type': 'string',
      'description': 'The person name',
    },
    'age': <String, Object?>{'type': 'integer', 'description': 'Age in years'},
    'color': <String, Object?>{
      'type': 'string',
      'format': 'color',
      'description': 'A color',
    },
  },
};

final String _schemaText = jsonStringify(_schema);

/// Fake host callback: `responses[uri]` is the returned content (`String` or
/// `null`), or a `_HostThrow` carrying the object/error to throw. Unknown URIs
/// throw a `StateError` carrying the URI (diagnostics/tests make it visible).
class _FakeHost {
  _FakeHost(this.responses);

  final Map<String, Object?> responses;
  final List<String> requests = <String>[];

  Future<String?> call(String uri) async {
    requests.add(uri);
    if (!responses.containsKey(uri)) {
      throw StateError('unexpected schema request: $uri');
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

Map<String, Object?> _okSchema([String uri = _schemaUri, String? text]) {
  return <String, Object?>{uri: text ?? _schemaText};
}

JsonDiagnosticsOptions _options(
  JsonSchemaRequestService? requestService, {
  JsonSeverity? schemaRequest,
}) {
  return JsonDiagnosticsOptions.json.copyWith(
    schemaRequestService: requestService,
    schemaRequest: schemaRequest,
  );
}

JsonDocument _parse(String text) => parseJson(text);

void main() {
  group('schema request seam helpers', () {
    test('resolveJsonSchemaRelativePath mirrors workspaceContext', () {
      expect(
        resolveJsonSchemaRelativePath('./schema.json', _configUri),
        'file:///work/project/schema.json',
      );
      expect(
        resolveJsonSchemaRelativePath('../shared/schema.json', _configUri),
        'file:///work/shared/schema.json',
      );
      expect(
        resolveJsonSchemaRelativePath('schema.json', _configUri),
        'file:///work/project/schema.json',
      );
      expect(
        resolveJsonSchemaRelativePath('/root-schema.json', _configUri),
        'file:///root-schema.json',
      );
      expect(
        resolveJsonSchemaRelativePath(
          '../x.json',
          'http://example.com/dir/a.json',
        ),
        'http://example.com/x.json',
      );
    });

    test('jsonSchemaHasScheme mirrors getSchemaFromProperty scheme test', () {
      expect(jsonSchemaHasScheme('./schema.json'), isFalse);
      expect(jsonSchemaHasScheme('../shared/schema.json'), isFalse);
      expect(jsonSchemaHasScheme('schema.json'), isFalse);
      expect(jsonSchemaHasScheme('/root.json'), isFalse);
      expect(jsonSchemaHasScheme('file:///schema.json'), isTrue);
      expect(jsonSchemaHasScheme('http://example.com/s.json'), isTrue);
      expect(jsonSchemaHasScheme('https://example.com/s.json'), isTrue);
      expect(jsonSchemaHasScheme('foo+bar:baz'), isTrue);
    });

    test(
      'jsonSchemaRequestErrorText mirrors upstream rejection formatting',
      () {
        expect(jsonSchemaRequestErrorText('HTTP 404'), 'HTTP 404');
        expect(jsonSchemaRequestErrorText('HTTP 404.'), 'HTTP 404');
        expect(
          jsonSchemaRequestErrorText(_ThrownText('Error: HTTP 500.')),
          'HTTP 500',
        );
        expect(jsonSchemaRequestErrorText(Exception('HTTP 503.')), 'HTTP 503');
        expect(
          jsonSchemaRequestErrorText(
            _ThrownText('Error: first. Error: second'),
          ),
          'first. ',
        );
      },
    );

    test(
      'jsonSchemaDisplayUri shows file URIs as paths and drops query/hash',
      () {
        expect(
          jsonSchemaDisplayUri('file:///schemas/missing.json'),
          '/schemas/missing.json',
        );
        expect(
          jsonSchemaDisplayUri('file:///schemas/schema.json#/definitions/x'),
          '/schemas/schema.json',
        );
        expect(
          jsonSchemaDisplayUri('file:///schemas/schema.json?v=1'),
          '/schemas/schema.json',
        );
        expect(
          jsonSchemaDisplayUri('http://example.com/missing.json'),
          'http://example.com/missing.json',
        );
      },
    );

    test(
      'JsonDiagnosticsOptions carries and clears request callbacks',
      () async {
        expect(JsonDiagnosticsOptions.json.schemaRequestService, isNull);
        expect(JsonDiagnosticsOptions.json.relativePathResolver, isNull);
        final _FakeHost host = _FakeHost(_okSchema());
        String resolver(String relativePath, String resource) =>
            'custom://$relativePath';
        Future<String?> callback(String uri) => host.call(uri);
        final JsonDiagnosticsOptions withHooks = JsonDiagnosticsOptions.json
            .copyWith(
              schemaRequestService: callback,
              relativePathResolver: resolver,
              schemaRequest: JsonSeverity.error,
            );
        expect(withHooks.schemaRequestService, same(callback));
        expect(withHooks.relativePathResolver, same(resolver));
        expect(withHooks.schemaRequest, JsonSeverity.error);
        final JsonDiagnosticsOptions preserved = withHooks.copyWith(
          validate: false,
        );
        expect(preserved.schemaRequestService, same(callback));
        expect(preserved.relativePathResolver, same(resolver));
        final JsonDiagnosticsOptions cleared = withHooks.copyWith(
          schemaRequestService: null,
          relativePathResolver: null,
        );
        expect(cleared.schemaRequestService, isNull);
        expect(cleared.relativePathResolver, isNull);
        expect(cleared.schemaRequest, JsonSeverity.error);
      },
    );
  });

  group('JsonSchemaResolver.resolveAsync', () {
    test(
      'resolves relative \$schema against the document URI before request',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"\$schema": "./schema.json", "name": "x"}'),
              uri: _configUri,
              requestService: host.call,
            );
        expect(host.requests, <String>[_schemaUri]);
        expect(resolution.hasDollarSchema, isTrue);
        expect(resolution.schemas, hasLength(1));
        expect(resolution.resolveErrors, isEmpty);
      },
    );

    test('resolves ../ and bare relative \$schema values', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        'file:///work/shared/schema.json': _schemaText,
        '$_project/other.json': _schemaText,
      });
      final JsonSchemaResolution parent = await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "../shared/schema.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      final JsonSchemaResolution bare = await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "other.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      expect(parent.resolveErrors, isEmpty);
      expect(bare.resolveErrors, isEmpty);
      expect(host.requests, <String>[
        'file:///work/shared/schema.json',
        '$_project/other.json',
      ]);
    });

    test('http(s) \$schema values are requested unchanged', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        'http://example.com/schema.json': _schemaText,
        'https://example.com/schema.json': _schemaText,
      });
      await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "http://example.com/schema.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "https://example.com/schema.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      expect(host.requests, <String>[
        'http://example.com/schema.json',
        'https://example.com/schema.json',
      ]);
    });

    test('http://json-schema.org schema ids are rewritten to https', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        'https://json-schema.org/custom-schema.json': _schemaText,
      });
      final JsonSchemaResolution resolution =
          await JsonSchemaResolver.resolveAsync(
            document: _parse(
              '{"\$schema": "http://json-schema.org/custom-schema.json"}',
            ),
            uri: _configUri,
            requestService: host.call,
          );
      expect(host.requests, <String>[
        'https://json-schema.org/custom-schema.json',
      ]);
      expect(resolution.resolveErrors, isEmpty);
    });

    test('a custom relativePathResolver is used before the request', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        'https://cdn.example.com/schemas/schema.json': _schemaText,
      });
      final List<String> seen = <String>[];
      final JsonSchemaResolution resolution =
          await JsonSchemaResolver.resolveAsync(
            document: _parse('{"\$schema": "./schema.json", "name": "x"}'),
            uri: _configUri,
            requestService: host.call,
            relativePathResolver: (String relativePath, String resource) {
              seen.add('$relativePath|$resource');
              return 'https://cdn.example.com/schemas/schema.json';
            },
          );
      expect(seen, <String>['./schema.json|$_configUri']);
      expect(host.requests, <String>[
        'https://cdn.example.com/schemas/schema.json',
      ]);
      expect(resolution.resolveErrors, isEmpty);
    });

    test(
      'a relative \$schema without a document URI is normalized, not resolved',
      () async {
        final _FakeHost host = _FakeHost(<String, Object?>{
          'file:///./schema.json': _schemaText,
        });
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"\$schema": "./schema.json"}'),
              requestService: host.call,
            );
        // Without a document URI there is no base to resolve the relative
        // `$schema` against; upstream `getSchemaForResource` applies
        // `normalizeId` and requests the canonical handle id, where a
        // scheme-less path becomes a `file:` URI (no dot-segment collapse).
        expect(host.requests, <String>['file:///./schema.json']);
        expect(resolution.resolveErrors, isEmpty);
      },
    );

    test(
      'inline association content wins and the host is not called',
      () async {
        final _FakeHost host = _FakeHost(<String, Object?>{});
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"\$schema": "./schema.json", "name": "x"}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                JsonSchemaAssociation(uri: _schemaUri, schema: _schema),
              ],
              requestService: host.call,
            );
        expect(host.requests, isEmpty);
        expect(resolution.schemas, hasLength(1));
        expect(resolution.resolveErrors, isEmpty);
      },
    );

    test(
      'a registered association without content is fetched through the host',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"\$schema": "./schema.json", "name": "x"}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(uri: _schemaUri),
              ],
              requestService: host.call,
            );
        expect(host.requests, <String>[_schemaUri]);
        expect(resolution.schemas, hasLength(1));
        expect(resolution.resolveErrors, isEmpty);
      },
    );

    test(
      'null/empty content and thrown errors produce upstream messages',
      () async {
        Future<JsonSchemaResolution> resolve(
          Object? response, {
          bool noService = false,
        }) {
          final _FakeHost host = _FakeHost(<String, Object?>{
            '$_project/schema.json': response,
          });
          return JsonSchemaResolver.resolveAsync(
            document: _parse('{"\$schema": "./schema.json"}'),
            uri: _configUri,
            requestService: noService ? null : host.call,
          );
        }

        expect((await resolve(null)).resolveErrors, <String>[
          "Unable to load schema from '/work/project/schema.json': No content.",
        ]);
        expect((await resolve('')).resolveErrors, <String>[
          "Unable to load schema from '/work/project/schema.json': No content.",
        ]);
        expect((await resolve(_HostThrow('HTTP 404'))).resolveErrors, <String>[
          "Unable to load schema from '/work/project/schema.json': HTTP 404.",
        ]);
        expect(
          (await resolve(_HostThrow(Exception('HTTP 500.')))).resolveErrors,
          <String>[
            "Unable to load schema from '/work/project/schema.json': HTTP 500.",
          ],
        );
        expect((await resolve('', noService: true)).resolveErrors, <String>[
          "Unable to load schema from '/work/project/schema.json'. "
              'No schema request service available',
        ]);
        final JsonSchemaResolution noService = await resolve(
          '',
          noService: true,
        );
        expect(noService.schemas, isEmpty);
        expect(noService.hasDollarSchema, isTrue);
        expect(noService.isPresent, isTrue);
      },
    );

    test('loads are cached per requested URI; failures included; resetSchema clears', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        _schemaUri: _schemaText,
        '$_project/bad.json': _HostThrow('HTTP 404'),
      });
      final JsonSchemaCache cache = JsonSchemaCache();
      final JsonDocument good = _parse('{"\$schema": "./schema.json"}');
      final JsonDocument goodAgain = _parse(
        '{"\$schema": "./schema.json", "name": "x"}',
      );
      await JsonSchemaResolver.resolveAsync(
        document: good,
        uri: _configUri,
        requestService: host.call,
        cache: cache,
      );
      final JsonSchemaResolution cached = await JsonSchemaResolver.resolveAsync(
        document: goodAgain,
        uri: _configUri,
        requestService: host.call,
        cache: cache,
      );
      expect(host.requests, <String>[_schemaUri]);
      expect(cached.resolveErrors, isEmpty);
      expect(cache.length, 1);
      expect(cache.contains(_schemaUri), isTrue);
      expect(cache.contains('http://example.com/nope.json'), isFalse);

      final JsonDocument bad = _parse('{"\$schema": "./bad.json"}');
      await JsonSchemaResolver.resolveAsync(
        document: bad,
        uri: _configUri,
        requestService: host.call,
        cache: cache,
      );
      await JsonSchemaResolver.resolveAsync(
        document: bad,
        uri: _configUri,
        requestService: host.call,
        cache: cache,
      );
      expect(host.requests, <String>[_schemaUri, '$_project/bad.json']);
      expect(cache.length, 2);

      expect(cache.resetSchema('$_project/not-loaded.json'), isFalse);
      expect(cache.resetSchema(_schemaUri), isTrue);
      expect(cache.contains(_schemaUri), isFalse);
      await JsonSchemaResolver.resolveAsync(
        document: good,
        uri: _configUri,
        requestService: host.call,
        cache: cache,
      );
      expect(host.requests, <String>[
        _schemaUri,
        '$_project/bad.json',
        _schemaUri,
      ]);
      cache.clear();
      expect(cache.length, 0);
    });

    test('without a shared cache each call requests again', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "./schema.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      await JsonSchemaResolver.resolveAsync(
        document: _parse('{"\$schema": "./schema.json"}'),
        uri: _configUri,
        requestService: host.call,
      );
      expect(host.requests, <String>[_schemaUri, _schemaUri]);
    });

    test(
      'external fileMatch associations are fetched through the host',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final JsonSchemaResolution resolution =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"name": "x"}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: _schemaUri,
                  fileMatch: <String>['*.json'],
                ),
              ],
              requestService: host.call,
            );
        expect(host.requests, <String>[_schemaUri]);
        expect(resolution.hasAssociatedSchema, isTrue);
        expect(resolution.schemas, hasLength(1));
        expect(resolution.resolveErrors, isEmpty);
      },
    );

    test(
      'fileMatch without content and no host reports upstream errors',
      () async {
        final JsonSchemaResolution single =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"a": 1}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: '$_project/missing-fm.json',
                  fileMatch: <String>['*.json'],
                ),
              ],
            );
        expect(single.isPresent, isTrue);
        expect(single.hasAssociatedSchema, isTrue);
        expect(single.schemas, isEmpty);
        expect(single.resolveErrors, <String>[
          "Unable to load schema from '/work/project/missing-fm.json'. "
              'No schema request service available',
        ]);

        final JsonSchemaResolution combined =
            await JsonSchemaResolver.resolveAsync(
              document: _parse('{"a": 1}'),
              uri: _configUri,
              schemas: <JsonSchemaAssociation>[
                const JsonSchemaAssociation(
                  uri: '$_project/missing-fm-1.json',
                  fileMatch: <String>['*.json'],
                ),
                const JsonSchemaAssociation(
                  uri: '$_project/missing-fm-2.json',
                  fileMatch: <String>['*.json'],
                ),
              ],
            );
        expect(combined.isPresent, isTrue);
        expect(
          combined.resolveErrors.first,
          startsWith(
            "Problems loading reference 'file:///work/project/missing-fm-2.json': ",
          ),
        );
      },
    );

    test('empty \$schema still falls back to fileMatch', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{});
      final JsonSchemaResolution resolution =
          await JsonSchemaResolver.resolveAsync(
            document: _parse('{"\$schema": "", "name": "x"}'),
            uri: _configUri,
            schemas: <JsonSchemaAssociation>[
              JsonSchemaAssociation(
                uri: _schemaUri,
                fileMatch: <String>['*.json'],
                schema: _schema,
              ),
            ],
            requestService: host.call,
          );
      expect(host.requests, isEmpty);
      expect(resolution.hasDollarSchema, isFalse);
      expect(resolution.hasAssociatedSchema, isTrue);
      expect(resolution.schemas, hasLength(1));
    });
  });

  group('JsonLanguageService async schema loading', () {
    test(
      'validateAsync and validateMarkersAsync use the loaded schema',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final JsonLanguageService service = JsonLanguageService(
          diagnostics: _options(host.call),
        );
        const String text = '{"\$schema": "./schema.json", "name": 1}';
        final List<JsonDiagnostic> diagnostics = await service.validateAsync(
          text,
          uri: _configUri,
        );
        expect(host.requests, <String>[_schemaUri]);
        expect(diagnostics, hasLength(1));
        expect(
          diagnostics.single.message,
          'Incorrect type. Expected "string".',
        );
        expect(diagnostics.single.code, JsonErrorCode.undefined);
        expect(diagnostics.single.source, isNull);

        final List<MarkerData> markers = await service.validateMarkersAsync(
          text,
          uri: _configUri,
        );
        expect(host.requests, <String>[_schemaUri]);
        expect(markers, hasLength(1));
        expect(markers.single.code, '0');
        expect(markers.single.severity, MarkerSeverity.warning);
      },
    );

    test('validateMarkersAsync reports load errors with code 768', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        '$_project/missing.json': _HostThrow('HTTP 404.'),
      });
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(host.call),
      );
      final List<MarkerData> markers = await service.validateMarkersAsync(
        '{"\$schema": "./missing.json", "a": 1}',
        uri: _configUri,
      );
      expect(markers, hasLength(1));
      expect(markers.single.code, '768');
      expect(markers.single.severity, MarkerSeverity.warning);
      expect(markers.single.message, contains('HTTP 404.'));
      expect(markers.single.source, isNull);
    });

    test('resolveSchemaAsync exposes loaded schemas and errors', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      final JsonLanguageService service = JsonLanguageService(
        schemaRequestService: host.call,
      );
      final JsonSchemaResolution resolution = await service.resolveSchemaAsync(
        '{"\$schema": "./schema.json", "name": "x"}',
        uri: _configUri,
      );
      expect(host.requests, <String>[_schemaUri]);
      expect(resolution.schemas, hasLength(1));
      expect(resolution.resolveErrors, isEmpty);
    });

    test('completion, hover and colors all use the loaded schema', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(host.call),
      );

      const String completionText =
          '{\n  "\$schema": "./schema.json",\n  ""\n}';
      final JsonCompletionList completions = await service.completeAsync(
        completionText,
        const Position(3, 3),
        uri: _configUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      );
      expect(host.requests, <String>[_schemaUri]);
      expect(
        completions.items.map((JsonCompletionItem i) => i.label),
        containsAll(<String>['name', 'age', 'color']),
      );
      final JsonCompletionItem nameItem = completions.items.firstWhere(
        (JsonCompletionItem i) => i.label == 'name',
      );
      expect(nameItem.documentation?.value, 'The person name');
      expect(nameItem.documentation?.kind, JsonMarkupKind.plaintext);

      const String hoverText = '{"\$schema": "./schema.json", "name": "Bob"}';
      final int nameOffset = hoverText.indexOf('"name"') + 2;
      final JsonHover? hover = await service.hoverAsync(
        hoverText,
        Position(1, nameOffset + 1),
        uri: _configUri,
      );
      expect(hover, isNotNull);
      expect(hover!.upstreamMarkdown, contains('The person name'));

      final List<JsonColorInformation> colors = await service
          .documentColorsAsync(
            '{"\$schema": "./schema.json", "color": "#ff0000"}',
            uri: _configUri,
          );
      expect(colors, hasLength(1));
      expect(colors.single.color.red, 1);
      expect(colors.single.color.green, 0);

      // Validation also uses the same loaded schema; the cache is shared by
      // every feature on the service.
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"\$schema": "./schema.json", "name": "Bob"}',
        uri: _configUri,
      );
      expect(diagnostics, isEmpty);
      expect(host.requests, <String>[_schemaUri]);
    });

    test('service-level callback overrides options; per-call options override both', () async {
      final _FakeHost serviceHost = _FakeHost(<String, Object?>{
        _schemaUri: jsonStringify(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'fromService': <String, Object?>{'type': 'string'},
          },
        }),
      });
      final _FakeHost optionsHost = _FakeHost(<String, Object?>{
        _schemaUri: jsonStringify(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'fromOptions': <String, Object?>{'type': 'string'},
          },
        }),
      });
      final _FakeHost callHost = _FakeHost(<String, Object?>{
        _schemaUri: jsonStringify(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'fromCall': <String, Object?>{'type': 'string'},
          },
        }),
      });
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(optionsHost.call),
        schemaRequestService: serviceHost.call,
      );
      const String text = '{\n  "\$schema": "./schema.json",\n  ""\n}';
      final JsonCompletionList fromService = await service.completeAsync(
        text,
        const Position(3, 3),
        uri: _configUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      );
      expect(serviceHost.requests, hasLength(1));
      expect(optionsHost.requests, isEmpty);
      expect(
        fromService.items.map((JsonCompletionItem i) => i.label),
        contains('fromService'),
      );

      final JsonCompletionList cachedCompletion = await service.completeAsync(
        text,
        const Position(3, 3),
        uri: _configUri,
        includeValueTemplates: false,
        includeColorHexTemplates: false,
      );
      expect(serviceHost.requests, hasLength(1));
      expect(
        cachedCompletion.items.map((JsonCompletionItem i) => i.label),
        contains('fromService'),
      );

      // A non-null per-call callback on validateAsync wins over the service
      // default.
      service.resetSchemas();
      final List<JsonDiagnostic> diagnostics = await service.validateAsync(
        '{"\$schema": "./schema.json", "fromCall": "x"}',
        options: _options(callHost.call),
        uri: _configUri,
      );
      expect(callHost.requests, hasLength(1));
      expect(diagnostics, isEmpty);
    });

    test('resetSchema/resetSchemas clear the service cache', () async {
      final _FakeHost host = _FakeHost(<String, Object?>{
        _schemaUri: _schemaText,
        '$_project/other.json': _schemaText,
      });
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(host.call),
      );
      const String text = '{"\$schema": "./schema.json", "name": "x"}';
      await service.validateAsync(text, uri: _configUri);
      await service.validateAsync(
        '{"\$schema": "./other.json", "name": "x"}',
        uri: _configUri,
      );
      expect(host.requests, <String>[_schemaUri, '$_project/other.json']);
      expect(service.schemaCache.length, 2);
      expect(service.resetSchema(_schemaUri), isTrue);
      expect(service.resetSchema(_schemaUri), isFalse);
      await service.validateAsync(text, uri: _configUri);
      expect(host.requests, <String>[
        _schemaUri,
        '$_project/other.json',
        _schemaUri,
      ]);
      service.resetSchemas();
      expect(service.schemaCache.length, 0);
      await service.validateAsync(
        '{"\$schema": "./other.json", "name": "x"}',
        uri: _configUri,
      );
      expect(host.requests.last, '$_project/other.json');
    });

    test('synchronous entry points stay local (never call the host)', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(host.call),
      );
      const String text = '{"\$schema": "./schema.json", "name": 1}';
      final List<JsonDiagnostic> syncDiagnostics = service.validate(
        text,
        uri: _configUri,
      );
      expect(host.requests, isEmpty);
      expect(syncDiagnostics, hasLength(1));
      expect(syncDiagnostics.single.code, JsonErrorCode.schemaResolveError);
      expect(
        syncDiagnostics.single.message,
        "Unable to load schema from '/work/project/schema.json'. "
        'No schema request service available',
      );

      final List<JsonDiagnostic> asyncDiagnostics = await service.validateAsync(
        text,
        uri: _configUri,
      );
      expect(host.requests, <String>[_schemaUri]);
      expect(asyncDiagnostics.single.code, JsonErrorCode.undefined);
    });
  });

  group('executor / mode / publisher integration', () {
    test('SynchronousJsonLanguageExecutor awaits schema loading and shares the cache', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      final JsonLanguageService service = JsonLanguageService(
        diagnostics: _options(host.call),
      );
      final SynchronousJsonLanguageExecutor executor =
          SynchronousJsonLanguageExecutor(service);
      final CancellationToken token = CancellationTokenSource().token;

      final Document completionModel = Document.create(
        '{\n  "\$schema": "./schema.json",\n  ""\n}',
      );
      final Document validateModel = Document.create(
        '{"\$schema": "./schema.json", "name": "Bob"}',
      );
      final List<JsonDiagnostic> diagnostics = await executor.execute(
        JsonValidateRequest.fromDocument(
          validateModel,
          languageId: 'json',
          uri: _configUri,
        ),
        token: token,
      );
      expect(host.requests, <String>[_schemaUri]);
      // The loaded schema accepts this document, so validation is clean.
      expect(diagnostics, isEmpty);

      final JsonCompletionList completions = await executor.execute(
        JsonCompletionRequest.fromDocument(
          completionModel,
          languageId: 'json',
          position: const Position(3, 3),
          uri: _configUri,
          includeValueTemplates: false,
          includeColorHexTemplates: false,
        ),
        token: token,
      );
      expect(
        completions.items.map((JsonCompletionItem i) => i.label),
        containsAll(<String>['name', 'age', 'color']),
      );

      final Document hoverModel = Document.create(
        '{"\$schema": "./schema.json", "name": "Bob"}',
      );
      const String hoverText = '{"\$schema": "./schema.json", "name": "Bob"}';
      final JsonHover? hover = await executor.execute(
        JsonHoverRequest.fromDocument(
          hoverModel,
          languageId: 'json',
          position: Position(1, hoverText.indexOf('"name"') + 3),
          uri: _configUri,
        ),
        token: token,
      );
      expect(hover, isNotNull);
      expect(hover!.upstreamMarkdown, contains('The person name'));

      final Document colorModel = Document.create(
        '{"\$schema": "./schema.json", "color": "#ff0000"}',
      );
      final List<JsonColorInformation> colors = await executor.execute(
        JsonDocumentColorsRequest.fromDocument(
          colorModel,
          languageId: 'json',
          uri: _configUri,
        ),
        token: token,
      );
      expect(colors, hasLength(1));
      expect(host.requests, <String>[_schemaUri]);
    });

    test('JsonLanguageMode publishes markers and serves providers with loaded schemas', () async {
      final _FakeHost host = _FakeHost(_okSchema());
      final MarkerService markers = MarkerService();
      final JsonLanguageMode mode = JsonLanguageMode(
        config: JsonLanguageModeConfig(diagnosticsOptions: _options(host.call)),
        markers: markers,
      );
      final Document model = Document.create(
        '{"\$schema": "./schema.json", "name": 1}',
      );
      final JsonDiagnosticsPublishResult published = await mode
          .publishDiagnostics(model, uri: _configUri);
      expect(published.status, JsonDiagnosticsPublishStatus.published);
      expect(published.markers, hasLength(1));
      expect(
        published.markers.single.message,
        'Incorrect type. Expected "string".',
      );
      expect(host.requests, <String>[_schemaUri]);
      expect(
        markers
            .markersFor(model, owner: mode.markerOwner)
            .map((MarkerData m) => m.message),
        <String>['Incorrect type. Expected "string".'],
      );

      const String completionText =
          '{\n  "\$schema": "./schema.json",\n  ""\n}';
      final Document completionModel = Document.create(completionText);
      final JsonCompletionList completions = await mode.complete(
        completionModel,
        const Position(3, 3),
        uri: _configUri,
      );
      expect(
        completions.items.map((JsonCompletionItem i) => i.label),
        containsAll(<String>['name', 'age', 'color']),
      );

      const String hoverText = '{"\$schema": "./schema.json", "name": "Bob"}';
      final Document hoverModel = Document.create(hoverText);
      final JsonHover? hover = await mode.hover(
        hoverModel,
        Position(1, hoverText.indexOf('"name"') + 3),
        uri: _configUri,
      );
      expect(hover, isNotNull);
      expect(hover!.upstreamMarkdown, contains('The person name'));
      expect(host.requests, <String>[_schemaUri]);
      mode.dispose();
    });

    test(
      'JsonCompletionProvider/HoverProvider/ColorProvider use host loading',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final JsonLanguageService service = JsonLanguageService(
          diagnostics: _options(host.call),
        );
        final CancellationToken token = CancellationTokenSource().token;

        const String completionText =
            '{\n  "\$schema": "./schema.json",\n  ""\n}';
        final JsonCompletionProvider completionProvider =
            JsonCompletionProvider(service, uri: _configUri);
        final CompletionList? completions = await completionProvider
            .provideCompletionItems(
              Document.create(completionText),
              const Position(3, 3),
              token,
            );
        expect(
          completions!.items.map((CompletionItem i) => i.label),
          containsAll(<String>['name', 'age', 'color']),
        );

        const String hoverText = '{"\$schema": "./schema.json", "name": "Bob"}';
        final JsonHoverProvider hoverProvider = JsonHoverProvider(
          service,
          uri: _configUri,
        );
        final MonacoHover? hover = await hoverProvider.provideHover(
          Document.create(hoverText),
          Position(1, hoverText.indexOf('"name"') + 3),
          token,
        );
        expect(hover, isNotNull);
        expect(hover!.contents, contains('The person name'));

        final JsonDocumentColorProvider colorProvider =
            JsonDocumentColorProvider(service, uri: _configUri);
        final List<MonacoColorInformation>? colors = await colorProvider
            .provideDocumentColors(
              Document.create(
                '{"\$schema": "./schema.json", "color": "#ff0000"}',
              ),
              token,
            );
        expect(colors, hasLength(1));
        expect(host.requests, <String>[_schemaUri]);
      },
    );

    test(
      'JsonDiagnosticsPublisher validateAsync publishes loaded-schema markers',
      () async {
        final _FakeHost host = _FakeHost(_okSchema());
        final MarkerService markers = MarkerService();
        final JsonLanguageService service = JsonLanguageService(
          diagnostics: _options(host.call),
        );
        final Document model = Document.create(
          '{"\$schema": "./schema.json", "name": 1}',
        );
        final JsonDiagnosticsPublisher publisher = JsonDiagnosticsPublisher(
          service: service,
          markers: markers,
          owner: 'custom:json',
          uri: _configUri,
        );
        final List<MarkerData> data = await publisher.validateAsync(model);
        expect(host.requests, <String>[_schemaUri]);
        expect(data, hasLength(1));
        expect(data.single.message, 'Incorrect type. Expected "string".');
        expect(markers.markersFor(model, owner: 'custom:json'), hasLength(1));
        publisher.clear(model);
        expect(markers.markersFor(model, owner: 'custom:json'), isEmpty);

        // The synchronous publisher path stays local.
        final List<MarkerData> syncData = publisher.validate(model);
        expect(host.requests, <String>[_schemaUri]);
        expect(syncData.single.code, '768');
        expect(
          syncData.single.message,
          contains('No schema request service available'),
        );
      },
    );
  });
}

/// Minimal thrown-text helper for the error-formatting unit test.
class _ThrownText {
  _ThrownText(this.text);

  final String text;

  @override
  String toString() => text;
}
