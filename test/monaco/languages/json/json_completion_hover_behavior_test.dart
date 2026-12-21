// Behavior tests for the JSON completion/hover extensions and details that
// upstream does not capture in the reference file:
//
//   * schema-less JSON literal value templates (`true`/`false`/`null`/`""`/`0`
//     and `{}`/`[]`) and their `includeValueTemplates` switch;
//   * schema-less color hex templates (`#RRGGBB`/`#RRGGBBAA`), the color-key
//     heuristic and the schema `format: color`/`color-hex` trigger;
//   * required-property flags (extension) and their ordering impact;
//   * schema composition (`allOf`/`anyOf`), `$schema` unknown/fileMatch
//     fallbacks and JSONC comment suppression for the extension paths;
//   * hover AST details (type/key/value/path), schema type/default/const/
//     required/enum values, the property-schema fallback and exact markdown.
//
// Schema-driven upstream parity (labels, insert text, ranges, documentation,
// assert-key filtering, enum/default/const/patternProperties/additionalProperties
// and hover title/description/enum description) is covered by
// `json_completion_hover_reference_test.dart` against captured upstream output.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

List<JsonSchemaAssociation> _schemaAssoc(
  Map<String, Object?> schema, {
  String uri = 'http://example.com/schema.json',
  List<String> fileMatch = const <String>['*.json'],
}) {
  return <JsonSchemaAssociation>[
    JsonSchemaAssociation(uri: uri, fileMatch: fileMatch, schema: schema),
  ];
}

List<String> _labels(JsonCompletionList list) =>
    list.items.map((JsonCompletionItem item) => item.label).toList();

JsonCompletionItem _item(JsonCompletionList list, String label) =>
    list.items.firstWhere((JsonCompletionItem item) => item.label == label);

const String _testUri = 'file:///test.json';

/// Calls [JsonLanguageService.complete] with the test document URI (so
/// `fileMatch` associations resolve, like a real `Document` with a URI).
JsonCompletionList _complete(
  JsonLanguageService service,
  String text,
  Position position, {
  String? uri = _testUri,
  bool includeValueTemplates = true,
  bool includeColorHexTemplates = true,
}) {
  return service.complete(
    text,
    position,
    uri: uri,
    includeValueTemplates: includeValueTemplates,
    includeColorHexTemplates: includeColorHexTemplates,
  );
}

/// Calls [JsonLanguageService.hover] with the test document URI.
JsonHover? _hover(
  JsonLanguageService service,
  String text,
  Position position, {
  String? uri = _testUri,
}) {
  return service.hover(text, position, uri: uri);
}

void main() {
  group('schema-less completion extensions', () {
    test('value position inside an object offers JSON literal templates', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList result = _complete(
        service,
        '{"a": }',
        const Position(1, 7),
      );
      expect(_labels(result), <String>[
        'true',
        'false',
        'null',
        '""',
        '0',
        '{}',
        '[]',
      ]);
      for (final JsonCompletionItem item in result.items) {
        expect(item.textEdit.range.startLineNumber, 1);
        expect(item.textEdit.range.startColumn, 7);
        expect(item.textEdit.range.endLineNumber, 1);
        expect(item.textEdit.range.endColumn, 7);
        expect(item.insertText, item.textEdit.newText);
        expect(
          item.kind,
          item.label == '{}'
              ? JsonCompletionItemKind.module
              : JsonCompletionItemKind.value,
        );
      }
      expect(_item(result, 'true').insertText, 'true');
      expect(_item(result, 'false').insertText, 'false');
      expect(_item(result, 'null').insertText, 'null');
      expect(_item(result, '""').insertText, r'"${1:}"');
      expect(_item(result, '0').insertText, r'${1:0}');
      expect(_item(result, '{}').insertText, r'{$1}');
      expect(_item(result, '[]').insertText, r'[$1]');
    });

    test('templates can be disabled for upstream parity', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList result = _complete(
        service,
        '{"a": }',
        const Position(1, 7),
        includeValueTemplates: false,
      );
      expect(result.items, isEmpty);
    });

    test(
      'empty document keeps upstream Empty object/array and adds literals',
      () {
        final JsonLanguageService service = JsonLanguageService();
        final JsonCompletionList result = _complete(
          service,
          '',
          const Position(1, 1),
        );
        expect(_labels(result), <String>[
          'Empty object',
          'Empty array',
          'true',
          'false',
          'null',
          '""',
          '0',
        ]);
        // No duplicate {} / [] templates when upstream already offers the
        // "Empty object"/"Empty array" fillers.
        expect(_labels(result), isNot(contains('{}')));
        expect(_labels(result), isNot(contains('[]')));
      },
    );

    test('array element and string value positions get templates', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList array = _complete(
        service,
        '[1, ]',
        const Position(1, 5),
      );
      expect(_labels(array), <String>[
        'true',
        'false',
        'null',
        '""',
        '0',
        '{}',
        '[]',
      ]);
      final JsonCompletionList stringValue = _complete(
        service,
        '{"a": ""}',
        const Position(1, 8),
      );
      // The whole string (quotes included) is replaced.
      expect(_labels(stringValue), <String>[
        'true',
        'false',
        'null',
        '""',
        '0',
        '{}',
        '[]',
      ]);
      expect(_item(stringValue, 'true').textEdit.range, Range(1, 7, 1, 9));
    });

    test('templates never appear at key positions or inside comments', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList key = _complete(
        service,
        '{"name": 1}',
        const Position(1, 5),
      );
      expect(_labels(key), <String>[r'$schema']);
      expect(_labels(key), isNot(contains('true')));

      final JsonCompletionList comment = _complete(
        service,
        '{\n  // \n  "a": 1\n}',
        const Position(2, 6),
      );
      expect(comment.items, isEmpty);

      // JSONC comment right before the value: the cursor is still in the
      // comment, so no value templates are offered.
      final JsonCompletionList jsoncComment = _complete(
        JsonLanguageService(languageId: 'jsonc'),
        '{\n  "a": // \n}',
        const Position(2, 11),
      );
      expect(jsoncComment.items, isEmpty);
    });

    test('templates de-duplicate against similar-value suggestions', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList result = _complete(
        service,
        '[true, ]',
        const Position(1, 8),
      );
      // Upstream adds the boolean complement "false"; the template set must
      // not add it a second time, and "true" comes from the templates.
      expect(_labels(result), <String>[
        'false',
        'true',
        'null',
        '""',
        '0',
        '{}',
        '[]',
      ]);
    });

    test('unknown \$schema behaves as a present-but-empty schema', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{'type': 'string'},
          },
        }),
      );
      // `$schema` cannot be loaded: upstream treats the schema as truthy with
      // no content, so neither schema-less property completion nor the
      // literal templates fire.
      final JsonCompletionList result = _complete(
        service,
        '{\n  "\$schema": "http://example.com/missing.json",\n  "a": \n}',
        const Position(3, 8),
      );
      expect(result.items, isEmpty);
    });

    test('empty \$schema falls back to schema-less templates', () {
      final JsonCompletionList result = _complete(
        JsonLanguageService(),
        '{\n  "\$schema": "",\n  "a": }\n',
        const Position(3, 8),
      );
      expect(_labels(result), <String>[
        'true',
        'false',
        'null',
        '""',
        '0',
        '{}',
        '[]',
      ]);
    });
  });

  group('schema-less color hex templates', () {
    test('color-like property keys offer hex templates', () {
      final JsonLanguageService service = JsonLanguageService();
      for (final String key in <String>[
        'color',
        'colour',
        'bg',
        'backgroundColor',
        'foreground',
        'borderColor',
        'tint',
      ]) {
        final JsonCompletionList result = _complete(
          service,
          '{"$key": }',
          Position(1, key.length + 6),
        );
        expect(
          _labels(result),
          containsAll(<String>['"#RRGGBB"', '"#RRGGBBAA"']),
          reason: 'key $key',
        );
        final JsonCompletionItem item = _item(result, '"#RRGGBB"');
        expect(item.insertText, r'"#${1:RRGGBB}"');
        expect(item.filterText, '"#RRGGBB"');
        expect(item.documentation?.value, 'Hex color');
        expect(item.documentation?.kind, JsonMarkupKind.plaintext);
        expect(item.kind, JsonCompletionItemKind.value);
      }
    });

    test('non-color keys do not offer hex templates', () {
      final JsonLanguageService service = JsonLanguageService();
      for (final String key in <String>['name', 'borderWidth', 'fillMode']) {
        final JsonCompletionList result = _complete(
          service,
          '{"$key": }',
          Position(1, key.length + 6),
        );
        expect(
          _labels(result),
          isNot(contains('"#RRGGBB"')),
          reason: 'key $key',
        );
      }
    });

    test('hex templates replace a color string being edited', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList result = _complete(
        service,
        '{"color": "#"}',
        const Position(1, 13),
      );
      final JsonCompletionItem item = _item(result, '"#RRGGBB"');
      expect(item.textEdit.range, Range(1, 11, 1, 14));
      expect(item.textEdit.newText, r'"#${1:RRGGBB}"');
    });

    test('hex templates can be disabled', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonCompletionList result = _complete(
        service,
        '{"color": }',
        const Position(1, 12),
        includeColorHexTemplates: false,
      );
      expect(_labels(result), isNot(contains('"#RRGGBB"')));
    });

    test('schema format color/color-hex triggers hex templates', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'c': <String, Object?>{'type': 'string', 'format': 'color'},
            'h': <String, Object?>{'type': 'string', 'format': 'color-hex'},
            'plain': <String, Object?>{'type': 'string'},
          },
        }),
      );
      for (final String key in <String>['c', 'h']) {
        final JsonCompletionList value = _complete(
          service,
          '{"$key": }',
          Position(1, key.length + 6),
        );
        expect(
          _labels(value),
          containsAll(<String>['"#RRGGBB"', '"#RRGGBBAA"']),
          reason: 'value of $key',
        );
        expect(_item(value, '"#RRGGBB"').insertText, r'"#${1:RRGGBB}"');
        // Schema-present documents must not get the schema-less literal
        // templates.
        expect(_labels(value), isNot(contains('true')));
      }
      final JsonCompletionList plain = _complete(
        service,
        '{"plain": }',
        const Position(1, 12),
      );
      expect(_labels(plain), isNot(contains('"#RRGGBB"')));
    });
  });

  group('schema composition and required extension', () {
    test('allOf unions property and value completions', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'allOf': <Object?>[
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'string', 'description': 'A'},
              },
              'required': <String>['a'],
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'b': <String, Object?>{'type': 'number', 'default': 5},
              },
            },
          ],
        }),
      );
      final JsonCompletionList keys = _complete(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
      );
      expect(_labels(keys), <String>['a', 'b']);
      expect(_item(keys, 'a').isRequired, isTrue);
      expect(_item(keys, 'b').isRequired, isFalse);
      expect(_item(keys, 'a').insertText, r'"a": "$1"');
      expect(_item(keys, 'b').insertText, r'"b": ${1:5}');

      final JsonCompletionList value = _complete(
        service,
        '{\n  "b": \n}',
        const Position(2, 8),
      );
      expect(_labels(value), <String>['5']);
      expect(_item(value, '5').labelDetails!.description, 'Default value');
    });

    test('anyOf merges equally valid branches (upstream best-match)', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'anyOf': <Object?>[
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'a': <String, Object?>{'type': 'string'},
              },
            },
            <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'b': <String, Object?>{'type': 'boolean'},
              },
            },
          ],
        }),
      );
      final JsonCompletionList keys = _complete(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
      );
      expect(_labels(keys), <String>['a', 'b']);
    });

    test('required names without a property schema are not suggested', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'present': <String, Object?>{'type': 'string'},
          },
          'required': <String>['present', 'missing'],
        }),
      );
      final JsonCompletionList keys = _complete(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
      );
      expect(_labels(keys), <String>['present']);
      expect(_item(keys, 'present').isRequired, isTrue);
    });

    test('isRequired follows the matching parent object schema', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{'type': 'string'},
            'age': <String, Object?>{'type': 'integer'},
            'role': <String, Object?>{'type': 'string'},
            'meta': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'x': <String, Object?>{'type': 'number'},
                'y': <String, Object?>{'type': 'number'},
              },
              'required': <String>['x'],
            },
          },
          'required': <String>['name'],
          'propertyNames': <String, Object?>{
            'enum': <String>['name', 'age', 'role', 'meta', 'extra'],
          },
        }),
      );
      final JsonCompletionList keys = _complete(
        service,
        '{\n  ""\n}',
        const Position(2, 4),
      );
      expect(_item(keys, 'name').isRequired, isTrue);
      expect(_item(keys, 'age').isRequired, isFalse);
      expect(_item(keys, 'role').isRequired, isFalse);
      // propertyNames-only keys are optional.
      expect(_item(keys, 'extra').isRequired, isFalse);

      final JsonCompletionList nested = _complete(
        service,
        '{\n  "meta": {\n    ""\n  }\n}',
        const Position(3, 6),
      );
      expect(_labels(nested), <String>['x', 'y']);
      expect(_item(nested, 'x').isRequired, isTrue);
      expect(_item(nested, 'y').isRequired, isFalse);
    });
  });

  group('hover AST and schema details', () {
    test('schema-less key hover reports property/type/value/path', () {
      final JsonHover hover = _hover(
        JsonLanguageService(),
        '{"name": "x"}',
        const Position(1, 5),
      )!;
      expect(hover.isKey, isTrue);
      expect(hover.nodeType, JsonNodeType.string);
      expect(hover.propertyKey, 'name');
      expect(hover.value, 'x');
      expect(hover.valueText, '"x"');
      expect(hover.path, <Object?>['name']);
      expect(hover.schemaPresent, isFalse);
      expect(hover.fromSchema, isFalse);
      expect(hover.upstreamMarkdown, isNull);
      expect(
        hover.markdown,
        'Property `name`\n'
        'Type: `string`\n'
        'Value: `"x"`\n'
        'Path: `\$.name`',
      );
    });

    test('schema-less value hover reports scalars and array paths', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonHover number = _hover(
        service,
        '{"age": 30}',
        const Position(1, 9),
      )!;
      expect(number.isKey, isFalse);
      expect(number.nodeType, JsonNodeType.number);
      expect(number.propertyKey, 'age');
      expect(number.value, 30);
      expect(number.valueText, '30');
      expect(number.path, <Object?>['age']);
      expect(
        number.markdown,
        'Type: `number`\n'
        'Value: `30`\n'
        'Path: `\$.age`',
      );

      final JsonHover boolean = _hover(
        service,
        '{"active": true}',
        const Position(1, 13),
      )!;
      expect(boolean.nodeType, JsonNodeType.boolean);
      expect(boolean.value, isTrue);
      expect(boolean.valueText, 'true');

      final JsonHover nil = _hover(
        service,
        '{"nil": null}',
        const Position(1, 11),
      )!;
      expect(nil.nodeType, JsonNodeType.nullValue);
      expect(nil.value, isNull);
      expect(nil.valueText, 'null');

      final JsonHover item = _hover(
        service,
        '{"a": [1, 2]}',
        const Position(1, 11),
      )!;
      expect(item.nodeType, JsonNodeType.number);
      expect(item.propertyKey, isNull);
      expect(item.value, 2);
      expect(item.path, <Object?>['a', 1]);
      expect(
        item.markdown,
        'Type: `number`\n'
        'Value: `2`\n'
        'Path: `\$.a[1]`',
      );
    });

    test('schema-less container and key-of-object hover', () {
      final JsonLanguageService service = JsonLanguageService();
      final JsonHover root = _hover(service, '{}', const Position(1, 2))!;
      expect(root.nodeType, JsonNodeType.object);
      expect(root.path, isEmpty);
      expect(root.upstreamMarkdown, isNull);
      expect(
        root.markdown,
        'Object\n'
        'Type: `object`\n'
        'Path: `\$`',
      );

      final JsonHover key = _hover(
        service,
        '{"meta": {"x": 1}}',
        const Position(1, 5),
      )!;
      expect(key.isKey, isTrue);
      expect(key.nodeType, JsonNodeType.object);
      expect(key.propertyKey, 'meta');
      expect(key.value, <String, Object?>{'x': 1});
      expect(key.valueText, isNull);
      expect(key.path, <Object?>['meta']);
      expect(
        key.markdown,
        'Property `meta`\n'
        'Type: `object`\n'
        'Path: `\$.meta`',
      );

      // Whitespace before the closing brace hovers the root object; interior
      // whitespace and comments return null.
      final JsonHover whitespace = _hover(
        service,
        '{"a": 1, }',
        const Position(1, 10),
      )!;
      expect(whitespace.nodeType, JsonNodeType.object);
      expect(whitespace.path, isEmpty);
      expect(
        _hover(service, '{\n  "a": 1,\n  \n}', const Position(3, 3)),
        isNull,
      );
      expect(
        _hover(service, '{\n  // comment\n  "a": 1\n}', const Position(2, 8)),
        isNull,
      );
      expect(_hover(service, '', const Position(1, 1)), isNull);
    });

    test(
      'schema hover includes description/type/default/required/value/path',
      () {
        final JsonLanguageService service = JsonLanguageService(
          schemas: _schemaAssoc(<String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'name': <String, Object?>{
                'type': 'string',
                'description': 'The name',
                'default': 'demo',
              },
              'role': <String, Object?>{
                'type': 'string',
                'description': 'Role',
                'enum': <String>['admin', 'user'],
                'enumDescriptions': <String>['Administrator', 'Regular user'],
              },
              'kind': <String, Object?>{
                'type': 'string',
                'const': 'fixed',
                'description': 'Fixed kind',
              },
            },
            'required': <String>['name'],
          }),
        );
        final JsonHover name = _hover(
          service,
          '{"name": "x"}',
          const Position(1, 5),
        )!;
        expect(name.fromSchema, isTrue);
        expect(name.schemaPresent, isTrue);
        expect(name.title, isNull);
        expect(name.description, 'The name');
        expect(name.descriptionIsMarkdown, isFalse);
        expect(name.schemaType, 'string');
        expect(name.hasDefault, isTrue);
        expect(name.defaultValue, 'demo');
        expect(name.required, isTrue);
        expect(name.enumValueDescription, isNull);
        expect(name.upstreamMarkdown, 'The name');
        expect(
          name.markdown,
          'The name\n\n'
          'Type: `string`\n'
          'Default: `"demo"`\n'
          'Required: true\n'
          'Value: `"x"`\n'
          'Path: `\$.name`',
        );

        final JsonHover role = _hover(
          service,
          '{"role": "admin"}',
          const Position(1, 13),
        )!;
        expect(role.description, 'Role');
        expect(role.enumValueLabel, 'admin');
        expect(role.enumValueDescription, 'Administrator');
        expect(role.enumValueDescriptionIsMarkdown, isFalse);
        expect(role.enumValues, <Object?>['admin', 'user']);
        expect(role.upstreamMarkdown, 'Role\n\n`admin`: Administrator');
        expect(role.markdown, startsWith('Role\n\n`admin`: Administrator\n\n'));
        expect(role.markdown, contains('Allowed values: `"admin"`, `"user"`'));
        expect(role.markdown, contains('Value: `"admin"`'));
        expect(role.markdown, contains('Path: `\$.role`'));

        final JsonHover kind = _hover(
          service,
          '{"kind": "fixed"}',
          const Position(1, 13),
        )!;
        expect(kind.hasConst, isTrue);
        expect(kind.constValue, 'fixed');
        expect(kind.description, 'Fixed kind');
        expect(kind.upstreamMarkdown, 'Fixed kind');
        expect(kind.markdown, contains('Const: `"fixed"`'));
      },
    );

    test('schema hover renders root title/description and markdown fields', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'title': 'Demo config',
          'description': 'A demo schema',
          'properties': <String, Object?>{
            'markdown': <String, Object?>{
              'type': 'string',
              'markdownDescription': 'Use **markdown** here',
            },
            'tier': <String, Object?>{
              'type': 'string',
              'enum': <String>['free', 'pro'],
              'markdownEnumDescriptions': <String>[
                '**Free** tier',
                '**Pro** tier',
              ],
            },
          },
        }),
      );
      final JsonHover root = _hover(service, '{}', const Position(1, 2))!;
      expect(root.title, 'Demo config');
      expect(root.description, 'A demo schema');
      expect(root.descriptionIsMarkdown, isFalse);
      expect(root.schemaType, 'object');
      expect(root.required, isNull);
      expect(root.path, isEmpty);
      expect(root.upstreamMarkdown, 'Demo config\n\nA demo schema');
      expect(
        root.markdown,
        'Demo config\n\nA demo schema\n\n'
        'Type: `object`\n'
        'Path: `\$`',
      );

      final JsonHover markdown = _hover(
        service,
        '{"markdown": "x"}',
        const Position(1, 6),
      )!;
      expect(markdown.description, 'Use **markdown** here');
      expect(markdown.descriptionIsMarkdown, isTrue);
      expect(markdown.upstreamMarkdown, 'Use **markdown** here');
      expect(markdown.required, isFalse);

      final JsonHover tier = _hover(
        service,
        '{"tier": "free"}',
        const Position(1, 5),
      )!;
      expect(tier.enumValueDescription, '**Free** tier');
      expect(tier.enumValueDescriptionIsMarkdown, isTrue);
      expect(tier.enumValueLabel, 'free');
      expect(tier.upstreamMarkdown, '`free`: **Free** tier');
      expect(tier.markdown, startsWith('`free`: **Free** tier\n\n'));
    });

    test('schema hover without description still reports schema details', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'ratio': <String, Object?>{'type': 'number'},
          },
        }),
      );
      final JsonHover hover = _hover(
        service,
        '{"ratio": 12}',
        const Position(1, 12),
      )!;
      expect(hover.fromSchema, isTrue);
      expect(hover.description, isNull);
      expect(hover.schemaType, 'number');
      expect(hover.required, isFalse);
      expect(hover.upstreamMarkdown, '');
      expect(
        hover.markdown,
        'Type: `number`\n'
        'Required: false\n'
        'Value: `12`\n'
        'Path: `\$.ratio`',
      );
    });

    test('missing value after colon resolves the property schema fallback', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{
              'type': 'string',
              'description': 'The name',
              'default': 'demo',
            },
            'role': <String, Object?>{
              'type': 'string',
              'enum': <String>['admin', 'user'],
            },
          },
          'required': <String>['name'],
        }),
      );
      final JsonHover hover = _hover(
        service,
        '{"name": }',
        const Position(1, 10),
      )!;
      expect(hover.nodeType, JsonNodeType.property);
      expect(hover.isKey, isFalse);
      expect(hover.propertyKey, 'name');
      expect(hover.fromSchema, isFalse);
      expect(hover.schemaPresent, isTrue);
      expect(hover.upstreamMarkdown, '');
      // Extension fallback: schema details still describe the missing value.
      expect(hover.description, 'The name');
      expect(hover.schemaType, 'string');
      expect(hover.hasDefault, isTrue);
      expect(hover.required, isTrue);
      expect(hover.path, <Object?>['name']);
      expect(
        hover.markdown,
        'Property `name`\n'
        'Type: `string`\n'
        'Default: `"demo"`\n'
        'Required: true\n'
        'Path: `\$.name`',
      );

      // Hovering the key of a property without a value matches upstream: null.
      expect(_hover(service, '{"name": }', const Position(1, 5)), isNull);
    });

    test('unknown property / unknown \$schema / fileMatch mismatch', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{'type': 'string'},
          },
        }),
      );
      final JsonHover unknown = _hover(
        service,
        '{"unknown": 1}',
        const Position(1, 5),
      )!;
      expect(unknown.fromSchema, isFalse);
      expect(unknown.schemaPresent, isTrue);
      expect(unknown.upstreamMarkdown, '');
      expect(unknown.required, isFalse);
      expect(unknown.schemaType, isNull);
      expect(
        unknown.markdown,
        'Type: `number`\n'
        'Required: false\n'
        'Value: `1`\n'
        'Path: `\$.unknown`',
      );

      final JsonHover unknownDollar = _hover(
        service,
        '{"\$schema": "http://example.com/missing.json", "name": "x"}',
        const Position(1, 51),
      )!;
      expect(unknownDollar.schemaPresent, isTrue);
      expect(unknownDollar.fromSchema, isFalse);
      expect(unknownDollar.upstreamMarkdown, '');
      expect(unknownDollar.description, isNull);
      expect(unknownDollar.required, isFalse);
      expect(unknownDollar.markdown, contains('Type: `string`'));

      final JsonHover mismatch = _hover(
        service,
        '{"name": "x"}',
        const Position(1, 5),
        uri: 'file:///other.txt',
      )!;
      expect(mismatch.schemaPresent, isFalse);
      expect(mismatch.fromSchema, isFalse);
      expect(mismatch.upstreamMarkdown, isNull);
      expect(mismatch.description, isNull);
      expect(mismatch.markdown, startsWith('Property `name`'));
    });

    test('hover resolves \$schema associations and mapped array items', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: <JsonSchemaAssociation>[
          JsonSchemaAssociation(
            uri: 'http://example.com/s.json',
            fileMatch: const <String>['*.json'],
            schema: <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'name': <String, Object?>{
                  'type': 'string',
                  'description': 'The name',
                },
                'tags': <String, Object?>{
                  'type': 'array',
                  'items': <String, Object?>{
                    'type': 'string',
                    'enum': <String>['red', 'green'],
                    'enumDescriptions': <String>['Red color', 'Green color'],
                  },
                },
              },
              'required': <String>['name'],
            },
          ),
        ],
      );
      // Mapped by the root `$schema` value with no fileMatch.
      final JsonHover mapped = _hover(
        service,
        '{"\$schema": "http://example.com/s.json", "name": "x"}',
        const Position(1, 43),
      )!;
      expect(mapped.fromSchema, isTrue);
      expect(mapped.description, 'The name');
      expect(mapped.required, isTrue);
      expect(mapped.upstreamMarkdown, 'The name');

      final JsonHover item = _hover(
        service,
        '{"tags": ["red"]}',
        const Position(1, 14),
      )!;
      expect(item.nodeType, JsonNodeType.string);
      expect(item.propertyKey, isNull);
      expect(item.required, isNull);
      expect(item.path, <Object?>['tags', 0]);
      expect(item.enumValueLabel, 'red');
      expect(item.enumValueDescription, 'Red color');
      expect(item.upstreamMarkdown, '`red`: Red color');
      expect(item.markdown, contains('Allowed values: `"red"`, `"green"`'));
      expect(item.markdown, contains('Path: `\$.tags[0]`'));
    });

    test('hover supports nested arrays and prefixItems schemas', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'pair': <String, Object?>{
              'type': 'array',
              'prefixItems': <Object?>[
                <String, Object?>{'type': 'string', 'description': 'First'},
                <String, Object?>{'type': 'boolean', 'description': 'Second'},
              ],
              'items': <String, Object?>{'type': 'number'},
            },
            'matrix': <String, Object?>{
              'type': 'array',
              'items': <String, Object?>{
                'type': 'array',
                'items': <String, Object?>{
                  'type': 'string',
                  'enum': <String>['a', 'b'],
                  'enumDescriptions': <String>['A item', 'B item'],
                },
              },
            },
          },
        }),
      );
      final JsonHover second = _hover(
        service,
        '{"pair": ["a", true]}',
        const Position(1, 18),
      )!;
      expect(second.nodeType, JsonNodeType.boolean);
      expect(second.description, 'Second');
      expect(second.path, <Object?>['pair', 1]);
      expect(second.upstreamMarkdown, 'Second');
      expect(second.required, isNull);

      final JsonHover matrix = _hover(
        service,
        '{"matrix": [["a"]]}',
        const Position(1, 16),
      )!;
      expect(matrix.path, <Object?>['matrix', 0, 0]);
      expect(matrix.enumValueDescription, 'A item');
      expect(matrix.upstreamMarkdown, '`a`: A item');
    });

    test('hover inside comments, whitespace and empty documents is null', () {
      final JsonLanguageService service = JsonLanguageService(
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{'type': 'string'},
          },
        }),
      );
      expect(_hover(service, '', const Position(1, 1)), isNull);
      expect(
        _hover(
          service,
          '{\n  // comment\n  "name": "x"\n}',
          const Position(2, 8),
        ),
        isNull,
      );
      expect(
        _hover(service, '{\n  "name": "x",\n  \n}', const Position(3, 3)),
        isNull,
      );
      // JSONC comments do not change hover behavior.
      final JsonLanguageService jsonc = JsonLanguageService(
        languageId: 'jsonc',
        schemas: _schemaAssoc(<String, Object?>{
          'type': 'object',
          'properties': <String, Object?>{
            'name': <String, Object?>{
              'type': 'string',
              'description': 'The name',
            },
          },
        }),
      );
      final JsonHover hover = _hover(
        jsonc,
        '{\n  // comment\n  "name": "x"\n}',
        const Position(3, 5),
      )!;
      expect(hover.description, 'The name');
      expect(hover.upstreamMarkdown, 'The name');
    });
  });
}
