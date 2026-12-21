// JSON document color tests.
//
// Upstream JSON colors only exist when a schema with `format: "color"` /
// `"color-hex"` matches a string node (`findDocumentColors`), so these tests
// configure schemas both through `fileMatch` associations and through a
// document's `$schema`. Hex parsing/presentation expectations come from
// captured upstream output (`reference/upstream_json_reference.json`) plus
// explicit checks of the `#RGB/#RGBA/#RRGGBB/#RRGGBBAA` forms and the
// upstream invalid-digit leniency.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'json_test_support.dart';

/// Captured from `findDocumentColors` in `capture_schema_matching.mjs`; the
/// same `getMatchingSchemas` traversal also drives completion/hover.
Map<String, dynamic> _loadSchemaMatchingReference() {
  final File file = File(
    'test/monaco/languages/json/reference/'
    'upstream_json_schema_matching_reference.json',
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

final Map<String, Object?> _schema = <String, Object?>{
  'type': 'object',
  'properties': <String, Object?>{
    'color': <String, Object?>{'type': 'string', 'format': 'color'},
    'bg': <String, Object?>{'type': 'string', 'format': 'color-hex'},
    'name': <String, Object?>{'type': 'string'},
    'nested': <String, Object?>{
      'type': 'object',
      'properties': <String, Object?>{
        'c': <String, Object?>{'type': 'string', 'format': 'color'},
      },
    },
    'list': <String, Object?>{
      'type': 'array',
      'items': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'tint': <String, Object?>{'type': 'string', 'format': 'color'},
        },
      },
    },
  },
};

JsonSchemaAssociation _association({
  String uri = 'http://example.com/color-schema.json',
  List<String> fileMatch = const <String>['*.json'],
  Map<String, Object?>? schema,
}) {
  return JsonSchemaAssociation(
    uri: uri,
    fileMatch: fileMatch,
    schema: schema ?? _schema,
  );
}

List<Map<String, dynamic>> _presentationsToJson(
  JsonLanguageService service,
  List<JsonColorInformation> colors,
) {
  return <Map<String, dynamic>>[
    for (final JsonColorInformation info in colors)
      for (final JsonColorPresentation presentation
          in service.colorPresentations(info.color, info.range))
        <String, dynamic>{
          'label': presentation.label,
          'newText': presentation.textEdit.newText,
          'range': rangeList(presentation.textEdit.range),
        },
  ];
}

void main() {
  group('upstream reference: colors', () {
    for (final Map<String, dynamic> f in referenceSection('colors')) {
      test(f['name'] as String, () {
        final List<JsonSchemaAssociation> schemas = <JsonSchemaAssociation>[
          for (final dynamic raw in f['schemas'] as List<dynamic>)
            JsonSchemaAssociation(
              uri: (raw as Map<String, dynamic>)['uri'] as String,
              fileMatch: <String>[
                for (final dynamic p in raw['fileMatch'] as List<dynamic>)
                  p as String,
              ],
              schema: raw['schema'] == null
                  ? null
                  : Map<String, Object?>.from(raw['schema'] as Map),
            ),
        ];
        final JsonLanguageService service =
            JsonLanguageService(schemas: schemas);
        final List<JsonColorInformation> infos = service.documentColors(
          f['text'] as String,
          uri: f['uri'] as String,
        );

        final List<Map<String, dynamic>> expectedColors =
            (f['colors'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(infos, hasLength(expectedColors.length));
        for (int i = 0; i < infos.length; i++) {
          final JsonColorInformation info = infos[i];
          final Map<String, dynamic> expected = expectedColors[i];
          expect(rangeList(info.range), expected['range']);
          expect(info.color.red, closeTo((expected['red'] as num).toDouble(), 1e-12));
          expect(
            info.color.green,
            closeTo((expected['green'] as num).toDouble(), 1e-12),
          );
          expect(info.color.blue, closeTo((expected['blue'] as num).toDouble(), 1e-12));
          expect(
            info.color.alpha,
            closeTo((expected['alpha'] as num).toDouble(), 1e-12),
          );
        }
        expect(_presentationsToJson(service, infos), f['presentations']);
      });
    }
  });

  group('upstream reference: colors via full schema matching', () {
    final Map<String, dynamic> reference = _loadSchemaMatchingReference();
    final List<Map<String, dynamic>> fixtures =
        (reference['colors'] as List<dynamic>).cast<Map<String, dynamic>>();

    test('reference covers matching combinators and edge cases', () {
      final Set<String> names = <String>{
        for (final Map<String, dynamic> fixture in fixtures)
          fixture['name'] as String,
      };
      expect(
        names,
        containsAll(<String>[
          'colors_if_then_branch',
          'colors_if_else_branch',
          'colors_dependent_triggers_present',
          'colors_dependent_triggers_absent',
          'colors_not_forbidden_absent',
          'colors_not_forbidden_present',
          'colors_anyof_a_only',
          'colors_anyof_b_only',
          'colors_anyof_both_branches_valid',
          'colors_anyof_no_branch_valid',
          'colors_oneof_a_only',
          'colors_oneof_both_branches_valid',
          'colors_oneof_no_branch_valid',
          'colors_unevaluated_properties',
          'colors_unevaluated_properties_false',
          'colors_unevaluated_items',
          'colors_contains_no_matches',
          'colors_draft2019_items_array',
          'colors_combined_draft2019_uses_2020_wrapper',
          'colors_combined_file_match_schemas',
          'colors_combined_draft07_items_ignored_by_wrapper',
          'colors_combined_draft07_unevaluated_items',
        ]),
      );
    });

    for (final Map<String, dynamic> fixture in fixtures) {
      test(fixture['name'] as String, () {
        final JsonLanguageService service = JsonLanguageService(
          schemas: _associationsFromJson(fixture['schemas'] as List<dynamic>),
        );
        final List<JsonColorInformation> infos = service.documentColors(
          fixture['text'] as String,
          uri: fixture['uri'] as String,
        );

        final List<Map<String, dynamic>> expectedColors =
            (fixture['colors'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(infos, hasLength(expectedColors.length));
        for (int i = 0; i < infos.length; i++) {
          final JsonColorInformation info = infos[i];
          final Map<String, dynamic> expected = expectedColors[i];
          expect(rangeList(info.range), expected['range']);
          expect(
            info.color.red,
            closeTo((expected['red'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.green,
            closeTo((expected['green'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.blue,
            closeTo((expected['blue'] as num).toDouble(), 1e-12),
          );
          expect(
            info.color.alpha,
            closeTo((expected['alpha'] as num).toDouble(), 1e-12),
          );
        }
        expect(_presentationsToJson(service, infos), fixture['presentations']);
      });
    }
  });

  group('schema resolution', () {
    const String text = '{"color": "#fff", "name": "#ff0000"}';

    test('without a schema no colors are reported', () {
      expect(JsonLanguageService().documentColors(text, uri: 'file:///a.json'),
          isEmpty);
      expect(
        JsonLanguageService(schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(uri: 'http://example.com/s.json'),
        ]).documentColors(text, uri: 'file:///a.json'),
        isEmpty,
      );
    });

    test('fileMatch association resolves colors; non-color props are ignored',
        () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_association()],
      );
      final List<JsonColorInformation> colors =
          service.documentColors(text, uri: 'file:///test.json');
      expect(colors, hasLength(1));
      expect(rangeList(colors.single.range), singleLineRangeOf(text, '"#fff"'));
      expect(colors.single.color.red, 1);
      expect(colors.single.color.green, 1);
      expect(colors.single.color.blue, 1);
      expect(colors.single.color.alpha, 1);
    });

    test('fileMatch supports globs and ! exclusions', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(fileMatch: const <String>['*.json', '!test.json']),
        ],
      );
      expect(service.documentColors(text, uri: 'file:///test.json'), isEmpty);
      expect(
        service.documentColors(text, uri: 'file:///other.json'),
        hasLength(1),
      );
      final JsonLanguageService nested = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(fileMatch: const <String>['**/*.json']),
        ],
      );
      expect(
        nested.documentColors(text, uri: 'file:///dir/sub/test.json'),
        hasLength(1),
      );
    });

    test('no URI means fileMatch cannot resolve; \$schema still can', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_association()],
      );
      expect(service.documentColors(text), isEmpty);
      expect(
        service.documentColors(
          '{"\$schema": "http://example.com/color-schema.json", "color": "#fff"}',
        ),
        hasLength(1),
      );
    });

    test('\$schema takes precedence over fileMatch', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(fileMatch: const <String>['*.json']),
          JsonSchemaAssociation(
            uri: 'http://example.com/other-schema.json',
            fileMatch: const <String>[],
            schema: <String, Object?>{
              'properties': <String, Object?>{
                'only': <String, Object?>{'type': 'string', 'format': 'color'},
              },
            },
          ),
        ],
      );
      final List<JsonColorInformation> colors = service.documentColors(
        '{"\$schema": "http://example.com/other-schema.json", '
        '"color": "#fff", "only": "#000"}',
        uri: 'file:///test.json',
      );
      expect(colors, hasLength(1));
      expect(
        rangeList(colors.single.range),
        singleLineRangeOf(
          '{"\$schema": "http://example.com/other-schema.json", '
          '"color": "#fff", "only": "#000"}',
          '"#000"',
        ),
      );
      expect(colors.single.color.red, 0);
    });

    test('unknown \$schema disables color lookup (no fileMatch fallback)', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_association()],
      );
      expect(
        service.documentColors(
          '{"\$schema": "http://example.com/missing.json", "color": "#fff"}',
          uri: 'file:///test.json',
        ),
        isEmpty,
      );
    });

    test('\$schema trailing # and file URI normalization are tolerated', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'http://example.com/schema.json#',
            schema: _schema,
          ),
        ],
      );
      final List<JsonColorInformation> colors = service.documentColors(
        '{"\$schema": "http://example.com/schema.json", "color": "#fff"}',
      );
      expect(colors, hasLength(1));
    });
  });

  group('schema traversal subsets', () {
    test('nested object properties and array items are matched', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[_association()],
      );
      const String text =
          '{"nested": {"c": "#abc"}, "list": [{"tint": "#def"}, {"tint": "#000"}]}';
      final List<JsonColorInformation> colors = service.documentColors(
        text,
        uri: 'file:///test.json',
      );
      expect(
        colors.map((JsonColorInformation c) => rangeList(c.range)),
        <List<int>>[
          singleLineRangeOf(text, '"#abc"'),
          singleLineRangeOf(text, '"#def"'),
          singleLineRangeOf(text, '"#000"'),
        ],
      );
    });

    test('patternProperties match remaining properties in document order', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(
            schema: <String, Object?>{
              'type': 'object',
              'patternProperties': <String, Object?>{
                '^col': <String, Object?>{'type': 'string', 'format': 'color'},
              },
            },
          ),
        ],
      );
      const String text =
          '{"colA": "#abc", "other": "#def", "colB": "#123"}';
      final List<JsonColorInformation> colors = service.documentColors(
        text,
        uri: 'file:///test.json',
      );
      expect(
        colors.map((JsonColorInformation c) => rangeList(c.range)),
        <List<int>>[
          singleLineRangeOf(text, '"#abc"'),
          singleLineRangeOf(text, '"#123"'),
        ],
      );
    });

    test('additionalProperties applies to properties not covered above', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'name': <String, Object?>{'type': 'string'},
              },
              'additionalProperties': <String, Object?>{
                'type': 'string',
                'format': 'color',
              },
            },
          ),
        ],
      );
      const String text =
          '{"name": "#notcolor", "a": "#fff", "b": "#000"}';
      final List<JsonColorInformation> colors = service.documentColors(
        text,
        uri: 'file:///test.json',
      );
      expect(
        colors.map((JsonColorInformation c) => rangeList(c.range)),
        <List<int>>[
          singleLineRangeOf(text, '"#fff"'),
          singleLineRangeOf(text, '"#000"'),
        ],
      );
    });

    test('allOf is traversed before the node\'s own properties', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'own': <String, Object?>{'type': 'string', 'format': 'color'},
              },
              'allOf': <Object?>[
                <String, Object?>{
                  'properties': <String, Object?>{
                    'extra': <String, Object?>{'type': 'string', 'format': 'color'},
                  },
                },
              ],
            },
          ),
        ],
      );
      const String text = '{"own": "#111", "extra": "#222"}';
      final List<JsonColorInformation> colors = service.documentColors(
        text,
        uri: 'file:///test.json',
      );
      expect(
        colors.map((JsonColorInformation c) => rangeList(c.range)),
        <List<int>>[
          singleLineRangeOf(text, '"#222"'), // extra (allOf first)
          singleLineRangeOf(text, '"#111"'), // own
        ],
      );
    });

    test('a node matched by multiple schemas is reported once', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'color': <String, Object?>{'type': 'string', 'format': 'color'},
              },
              'allOf': <Object?>[
                <String, Object?>{
                  'properties': <String, Object?>{
                    'color': <String, Object?>{'type': 'string', 'format': 'color'},
                  },
                },
              ],
            },
          ),
        ],
      );
      const String text = '{"color": "#fff"}';
      final List<JsonColorInformation> colors = service.documentColors(
        text,
        uri: 'file:///test.json',
      );
      expect(colors, hasLength(1));
      expect(
        rangeList(colors.single.range),
        singleLineRangeOf(text, '"#fff"'),
      );
    });

    test('non-string nodes are never reported as colors', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          _association(
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'color': <String, Object?>{'format': 'color'},
                'nested': <String, Object?>{'format': 'color'},
                'list': <String, Object?>{'format': 'color'},
              },
            },
          ),
        ],
      );
      expect(
        service.documentColors(
          '{"color": 123, "nested": {"a": 1}, "list": ["#fff"]}',
          uri: 'file:///test.json',
        ),
        isEmpty,
      );
    });
  });

  group('colorFromHex', () {
    void expectColor(String input, double r, double g, double b, double a) {
      final JsonColor? color = JsonDocumentColors.colorFromHex(input);
      expect(color, isNotNull, reason: input);
      expect(color!.red, closeTo(r, 1e-12), reason: '$input red');
      expect(color.green, closeTo(g, 1e-12), reason: '$input green');
      expect(color.blue, closeTo(b, 1e-12), reason: '$input blue');
      expect(color.alpha, closeTo(a, 1e-12), reason: '$input alpha');
    }

    test('#RGB and #RGBA expand digits', () {
      expectColor('#abc', 0xaa / 255, 0xbb / 255, 0xcc / 255, 1);
      expectColor('#abcd', 0xaa / 255, 0xbb / 255, 0xcc / 255, 0xdd / 255);
      expectColor('#fff', 1, 1, 1, 1);
    });

    test('#RRGGBB and #RRGGBBAA (case-insensitive)', () {
      expectColor('#112233', 0x11 / 255, 0x22 / 255, 0x33 / 255, 1);
      expectColor('#11223344', 0x11 / 255, 0x22 / 255, 0x33 / 255, 0x44 / 255);
      expectColor('#ABCDEF', 0xab / 255, 0xcd / 255, 0xef / 255, 1);
      expectColor('#abcdef12', 0xab / 255, 0xcd / 255, 0xef / 255, 0x12 / 255);
    });

    test('len 5 uses the #RGBA expansion (upstream case 5)', () {
      expectColor('#1234', 0x11 / 255, 0x22 / 255, 0x33 / 255, 0x44 / 255);
    });

    test('upstream leniency: invalid hex digits count as 0', () {
      // #GGGGGG has length 7, so upstream parses it as opaque black.
      expectColor('#GGGGGG', 0, 0, 0, 1);
      // #zzzz has length 5, so the last invalid digit becomes alpha 0.
      expectColor('#zzzz', 0, 0, 0, 0);
      expectColor('#12G4', 0x11 / 255, 0x22 / 255, 0, 0x44 / 255);
      expectColor('#fff ', 1, 1, 1, 0);
      expectColor('##fff', 0, 1, 1, 1);
    });

    test('unsupported lengths and non-# strings return null', () {
      for (final String input in <String>[
        '',
        '#',
        '#1',
        '#12',
        '#12345',
        '#1234567',
        '#123456789',
        'fff',
        ' #fff',
        'red',
        'rgb(1, 2, 3)',
        'hsl(0, 0%, 100%)',
      ]) {
        expect(JsonDocumentColors.colorFromHex(input), isNull, reason: input);
      }
    });
  });

  group('color presentations', () {
    test('opaque color: lowercase #rrggbb, quoted replacement, same range', () {
      final JsonColor color = JsonDocumentColors.colorFromHex('#abc')!;
      final Range range = Range(2, 5, 2, 11);
      final List<JsonColorPresentation> presentations =
          JsonDocumentColors.presentations(color, range);
      expect(presentations, hasLength(1));
      expect(presentations.single.label, '#aabbcc');
      expect(presentations.single.textEdit.newText, '"#aabbcc"');
      expect(presentations.single.textEdit.range, range);
    });

    test('translucent color: #rrggbbaa label', () {
      final JsonColor color = JsonDocumentColors.colorFromHex('#11223380')!;
      final List<JsonColorPresentation> presentations =
          JsonDocumentColors.presentations(color, Range(1, 1, 1, 12));
      expect(presentations.single.label, '#11223380');
      expect(presentations.single.textEdit.newText, '"#11223380"');

      final JsonColor short = JsonDocumentColors.colorFromHex('#abcd')!;
      expect(
        JsonDocumentColors.presentations(short, Range(1, 1, 1, 7))
            .single
            .label,
        '#aabbccdd',
      );
    });

    test('presentation round-trips the parsed color', () {
      for (final String input in <String>[
        '#fff',
        '#abcd',
        '#11223344',
        '#ABCDEF',
        '#12345678',
      ]) {
        final JsonColor color = JsonDocumentColors.colorFromHex(input)!;
        final JsonColorPresentation presentation = JsonDocumentColors.presentations(
          color,
          Range(1, 1, 1, input.length + 3),
        ).single;
        final String newText = presentation.textEdit.newText;
        final String unquoted = newText.substring(1, newText.length - 1);
        final JsonColor reparsed = JsonDocumentColors.colorFromHex(unquoted)!;
        expect(reparsed.red, closeTo(color.red, 1e-12), reason: input);
        expect(reparsed.green, closeTo(color.green, 1e-12), reason: input);
        expect(reparsed.blue, closeTo(color.blue, 1e-12), reason: input);
        expect(reparsed.alpha, closeTo(color.alpha, 1e-12), reason: input);
      }
    });

    test('JsonColor 8-bit channels and value equality', () {
      final JsonColor color = JsonDocumentColors.colorFromHex('#11223344')!;
      expect(color.red256, 0x11);
      expect(color.green256, 0x22);
      expect(color.blue256, 0x33);
      expect(color.alpha256, 0x44);
      expect(
        color,
        const JsonColor(
          red: 0x11 / 255,
          green: 0x22 / 255,
          blue: 0x33 / 255,
          alpha: 0x44 / 255,
        ),
      );
      expect(color.hashCode, isNot(0));
    });
  });

  group('documentColors resultLimit / onResultLimitExceeded', () {
    // Upstream `findDocumentColors(document, doc, context)`
    // (`services/jsonDocumentSymbols.js`): limit defaults to
    // Number.MAX_VALUE; `visitedNode[offset]` is set on every first matching
    // format string (parseable or not); after `limit--` the exhausting node's
    // color is already pushed, then `onResultLimitExceeded(document.uri)` runs
    // and traversal returns. `resultLimit: 0` / negative therefore still
    // yields the first color.
    const String uri = 'file:///test.json';
    const String fourColors =
        '{"color": "#111111", "bg": "#222222", "nested": {"c": "#333333"}, '
        '"name": "no", "list": [{"tint": "#444444"}]}';

    JsonLanguageService service() =>
        JsonLanguageService(schemas: <JsonSchemaAssociation>[_association()]);

    test('limit cuts after the boundary node and calls back with the URI', () {
      final List<String?> callbacks = <String?>[];
      final List<JsonColorInformation> colors = service().documentColors(
        fourColors,
        uri: uri,
        resultLimit: 2,
        onResultLimitExceeded: callbacks.add,
      );
      expect(colors, hasLength(2));
      expect(
        colors.map((JsonColorInformation c) => rangeList(c.range)).toList(),
        <List<int>>[
          singleLineRangeOf(fourColors, '"#111111"'),
          singleLineRangeOf(fourColors, '"#222222"'),
        ],
      );
      expect(callbacks, <String?>[uri]);
    });

    test('limit above the color count never calls back', () {
      final List<String?> callbacks = <String?>[];
      final List<JsonColorInformation> colors = service().documentColors(
        fourColors,
        uri: uri,
        resultLimit: 5,
        onResultLimitExceeded: callbacks.add,
      );
      expect(colors, hasLength(4));
      expect(callbacks, isEmpty);
    });

    test(
      'null limit is unlimited (Number.MAX_VALUE) and needs no callback',
      () {
        final List<JsonColorInformation> colors = service().documentColors(
          fourColors,
          uri: uri,
        );
        expect(colors, hasLength(4));
        final List<String?> callbacks = <String?>[];
        final List<JsonColorInformation> withCallback = service()
            .documentColors(
              fourColors,
              uri: uri,
              onResultLimitExceeded: callbacks.add,
            );
        expect(withCallback, hasLength(4));
        expect(callbacks, isEmpty);
      },
    );

    test(
      'resultLimit 0 or negative still returns the first color, like upstream',
      () {
        for (final int limit in <int>[0, -1, -100]) {
          final List<String?> callbacks = <String?>[];
          final List<JsonColorInformation> colors = service().documentColors(
            fourColors,
            uri: uri,
            resultLimit: limit,
            onResultLimitExceeded: callbacks.add,
          );
          expect(colors, hasLength(1), reason: 'limit=$limit');
          expect(
            rangeList(colors.single.range),
            singleLineRangeOf(fourColors, '"#111111"'),
          );
          expect(callbacks, <String?>[uri], reason: 'limit=$limit');
        }
      },
    );

    test('limit counts format string nodes that do not parse as colors', () {
      const String text = '{"color": "red", "bg": "#222222"}';
      final List<String?> callbacks = <String?>[];
      final List<JsonColorInformation> one = service().documentColors(
        text,
        uri: uri,
        resultLimit: 1,
        onResultLimitExceeded: callbacks.add,
      );
      expect(one, isEmpty, reason: '"red" exhausts the budget without a color');
      expect(callbacks, <String?>[uri]);

      final List<String?> callbacks2 = <String?>[];
      final List<JsonColorInformation> two = service().documentColors(
        text,
        uri: uri,
        resultLimit: 2,
        onResultLimitExceeded: callbacks2.add,
      );
      expect(two, hasLength(1));
      expect(rangeList(two.single.range), singleLineRangeOf(text, '"#222222"'));
      expect(callbacks2, <String?>[uri]);

      final List<String?> callbacks3 = <String?>[];
      final List<JsonColorInformation> three = service().documentColors(
        text,
        uri: uri,
        resultLimit: 3,
        onResultLimitExceeded: callbacks3.add,
      );
      expect(three, hasLength(1));
      expect(callbacks3, isEmpty);
    });

    test('async documentColors accepts the same limit context', () async {
      final List<String?> callbacks = <String?>[];
      final List<JsonColorInformation> colors = await service()
          .documentColorsAsync(
            fourColors,
            uri: uri,
            resultLimit: 1,
            onResultLimitExceeded: callbacks.add,
          );
      expect(colors, hasLength(1));
      expect(callbacks, <String?>[uri]);
    });

    test('callback receives null when no URI was supplied (\$schema path)', () {
      final List<String?> callbacks = <String?>[];
      final List<JsonColorInformation> colors = service().documentColors(
        '{"\$schema": "http://example.com/color-schema.json", '
        '"color": "#111111", "bg": "#222222"}',
        resultLimit: 1,
        onResultLimitExceeded: callbacks.add,
      );
      expect(colors, hasLength(1));
      expect(callbacks, <String?>[null]);
    });
  });
}
