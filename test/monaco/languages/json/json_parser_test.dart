// JSONC AST / parser tests.
//
// The parser is a port of vscode-json-languageservice's `parser/jsonParser.js`;
// syntax-error expectations are asserted in `json_validation_test.dart` and in
// the upstream reference. These tests pin the AST shape consumed by symbols,
// folding, selection ranges and colors, plus number/comment behavior.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('AST shape', () {
    final String text = '{\n'
        '  "name": "demo",\n'
        '  "count": 3,\n'
        '  "ratio": 1.5,\n'
        '  "ok": true,\n'
        '  "nil": null,\n'
        '  "items": [1, {"x": 2}]\n'
        '}';
    final JsonDocument document = parseJson(text);

    test('root object covers the document and owns properties in order', () {
      final JsonNode root = document.root!;
      expect(root.type, JsonNodeType.object);
      expect(root.offset, 0);
      expect(root.length, text.length);
      expect(root.parent, isNull);
      expect(root.properties, hasLength(6));
      expect(
        root.properties.map((JsonNode p) => p.keyNode!.value),
        <String>['name', 'count', 'ratio', 'ok', 'nil', 'items'],
      );
      expect(root.children, same(root.properties));
      expect(document.syntaxErrors, isEmpty);
    });

    test('property node layout: key, colonOffset, value, length, parent', () {
      final JsonNode root = document.root!;
      final JsonNode nameProperty = root.properties.first;

      final int keyStart = text.indexOf('"name"');
      final int valueStart = text.indexOf('"demo"');
      final int valueEnd = valueStart + '"demo"'.length;
      final int colon = text.indexOf(':', keyStart);

      expect(nameProperty.type, JsonNodeType.property);
      expect(nameProperty.parent, same(root));
      expect(nameProperty.offset, keyStart);
      expect(nameProperty.length, valueEnd - keyStart);
      expect(nameProperty.colonOffset, colon);
      expect(nameProperty.children, hasLength(2));
      expect(nameProperty.children[0], same(nameProperty.keyNode));
      expect(nameProperty.children[1], same(nameProperty.valueNode));

      final JsonNode key = nameProperty.keyNode!;
      expect(key.type, JsonNodeType.string);
      expect(key.offset, keyStart);
      expect(key.length, '"name"'.length);
      expect(key.value, 'name');
      expect(key.parent, same(nameProperty));

      final JsonNode value = nameProperty.valueNode!;
      expect(value.type, JsonNodeType.string);
      expect(value.offset, valueStart);
      expect(value.length, '"demo"'.length);
      expect(value.value, 'demo');
      expect(value.parent, same(nameProperty));
    });

    test('primitive values and number isInteger', () {
      final List<JsonNode> properties = document.root!.properties;
      final JsonNode count = properties[1].valueNode!;
      expect(count.type, JsonNodeType.number);
      expect(count.value, 3.0);
      expect(count.isInteger, isTrue);

      final JsonNode ratio = properties[2].valueNode!;
      expect(ratio.value, 1.5);
      expect(ratio.isInteger, isFalse);

      final JsonNode ok = properties[3].valueNode!;
      expect(ok.type, JsonNodeType.boolean);
      expect(ok.value, isTrue);

      final JsonNode nil = properties[4].valueNode!;
      expect(nil.type, JsonNodeType.nullValue);
      expect(nil.value, isNull);
      expect(nil.children, isEmpty);
    });

    test('array items and nested objects', () {
      final JsonNode items = document.root!.properties[5].valueNode!;
      expect(items.type, JsonNodeType.array);
      expect(items.children, same(items.items));
      expect(items.items, hasLength(2));
      expect(items.items[0].type, JsonNodeType.number);
      expect(items.items[0].parent, same(items));
      expect(items.items[1].type, JsonNodeType.object);
      final JsonNode nested = items.items[1];
      expect(nested.properties.single.keyNode!.value, 'x');
      expect(nested.properties.single.valueNode!.value, 2.0);
      expect(items.offset, text.indexOf('[1,'));
      expect(
        items.length,
        text.indexOf(']') - text.indexOf('[1,') + 1,
      );
    });

    test('getNodeValue evaluates plain Dart values', () {
      expect(document.root!.getNodeValue(), <String, Object?>{
        'name': 'demo',
        'count': 3.0,
        'ratio': 1.5,
        'ok': true,
        'nil': null,
        'items': <Object?>[
          1.0,
          <String, Object?>{'x': 2.0},
        ],
      });
    });

    test('getNodeFromOffset finds the innermost node', () {
      final int nameKey = text.indexOf('"name"');
      final int demoValue = text.indexOf('"demo"');
      final int colon = text.indexOf(':', nameKey);

      // Inside the key string.
      final JsonNode keyNode = document.getNodeFromOffset(nameKey + 2)!;
      expect(keyNode.type, JsonNodeType.string);
      expect(keyNode.value, 'name');

      // Colon between key and value belongs to the property node.
      final JsonNode propertyNode = document.getNodeFromOffset(colon)!;
      expect(propertyNode.type, JsonNodeType.property);
      expect(propertyNode.offset, nameKey);

      // Inside the value string.
      final JsonNode valueNode = document.getNodeFromOffset(demoValue + 2)!;
      expect(valueNode.type, JsonNodeType.string);
      expect(valueNode.value, 'demo');

      // Inside the nested object property value.
      final int nestedX = text.indexOf('"x"');
      final JsonNode nestedValue = document.getNodeFromOffset(nestedX + 5)!;
      expect(nestedValue.type, JsonNodeType.number);
      expect(nestedValue.value, 2.0);
    });

    test('getNodeFromOffset includes right bounds only when requested', () {
      // Offset at the end of the document (right after `}`).
      expect(document.getNodeFromOffset(text.length), isNull);
      expect(
        document.getNodeFromOffset(text.length, includeRightBound: true)!.type,
        JsonNodeType.object,
      );

      final int demoValue = text.indexOf('"demo"');
      final int afterString = demoValue + '"demo"'.length;
      // Right after the closing quote is the comma. Without the right bound
      // the innermost node is the enclosing object; with it the value string
      // matches at its exact end (upstream `contains` behavior).
      expect(document.getNodeFromOffset(afterString)!.type, JsonNodeType.object);
      final JsonNode valueAtRightBound =
          document.getNodeFromOffset(afterString, includeRightBound: true)!;
      expect(valueAtRightBound.type, JsonNodeType.string);
      expect(valueAtRightBound.value, 'demo');
    });
  });

  group('scalars and empty documents', () {
    test('top-level scalar roots', () {
      expect(parseJson('42').root!.type, JsonNodeType.number);
      expect(parseJson('"hi"').root!.type, JsonNodeType.string);
      expect(parseJson('true').root!.type, JsonNodeType.boolean);
      expect(parseJson('null').root!.type, JsonNodeType.nullValue);
      expect(parseJson('[]').root!.type, JsonNodeType.array);
    });

    test('empty and whitespace-only documents have no root', () {
      final JsonDocument empty = parseJson('');
      expect(empty.root, isNull);
      expect(empty.syntaxErrors, isEmpty);
      expect(empty.comments, isEmpty);
      expect(empty.getNodeFromOffset(0), isNull);

      final JsonDocument whitespace = parseJson('  \n\t ');
      expect(whitespace.root, isNull);
      expect(whitespace.syntaxErrors, isEmpty);
    });
  });

  group('comments and errors', () {
    const String commented = '// lead\n'
        '{\n'
        '  /* block\n'
        '     end */\n'
        '  "a": 1 // tail\n'
        '}';

    test('collectComments captures line and block comment ranges', () {
      final JsonDocument document =
          parseJson(commented, languageId: 'jsonc');
      expect(document.root!.type, JsonNodeType.object);
      expect(document.syntaxErrors, isEmpty);
      expect(document.comments, hasLength(3));
      expect(
        document.comments.map((Range r) => <int>[
              r.startLineNumber,
              r.startColumn,
              r.endLineNumber,
              r.endColumn,
            ]),
        <List<int>>[
          <int>[1, 1, 1, 8],
          <int>[3, 3, 4, 12],
          <int>[5, 10, 5, 17],
        ],
      );
    });

    test('collectComments: false skips comment ranges', () {
      final JsonDocument document = parseJson(
        commented,
        languageId: 'jsonc',
        collectComments: false,
      );
      expect(document.comments, isEmpty);
      expect(document.root!.type, JsonNodeType.object);
    });

    test('syntax errors are recorded with 1-based ranges and source', () {
      final JsonDocument document = parseJson('{"a": }', languageId: 'json');
      expect(document.syntaxErrors, hasLength(1));
      expect(document.syntaxErrors.single.message, 'Value expected');
      expect(document.syntaxErrors.single.source, 'json');
      expect(document.root!.type, JsonNodeType.object);
      expect(document.root!.properties, hasLength(1));
      expect(document.root!.properties.single.valueNode, isNull);
    });

    test('parser keeps parsing valid properties after a syntax error', () {
      final JsonDocument document = parseJson('{"a": 1 "b": 2}');
      expect(document.syntaxErrors, hasLength(1));
      expect(document.root!.properties, hasLength(2));
      expect(document.root!.properties[1].keyNode!.value, 'b');
      expect(document.root!.properties[1].valueNode!.value, 2.0);
    });

    test('malformed number nodes keep upstream NaN/Infinity values', () {
      final JsonNode dot = parseJson('{"a": 1.}').root!.properties.single.valueNode!;
      expect(dot.type, JsonNodeType.number);
      expect((dot.value as double).isNaN, isTrue);

      final JsonNode exp = parseJson('{"a": 1e}').root!.properties.single.valueNode!;
      expect((exp.value as double).isNaN, isTrue);

      final JsonNode infinite =
          parseJson('{"a": 1e999}').root!.properties.single.valueNode!;
      expect((infinite.value as double).isInfinite, isTrue);
    });
  });

  group('jsonNumberToString (JS String(number) parity for symbol details)', () {
    test('integer-valued doubles drop the .0', () {
      expect(jsonNumberToString(1.0), '1');
      expect(jsonNumberToString(100.0), '100');
      expect(jsonNumberToString(-0.0), '0');
      expect(jsonNumberToString(1e20), '100000000000000000000');
      expect(jsonNumberToString(1e21), '1e+21');
      expect(jsonNumberToString(9007199254740992.0), '9007199254740992');
    });

    test('fractions and special values', () {
      expect(jsonNumberToString(1.5), '1.5');
      expect(jsonNumberToString(-2.5), '-2.5');
      expect(jsonNumberToString(0.1), '0.1');
      expect(jsonNumberToString(1e-7), '1e-7');
      expect(jsonNumberToString(double.nan), 'NaN');
      expect(jsonNumberToString(double.infinity), 'Infinity');
      expect(jsonNumberToString(double.negativeInfinity), '-Infinity');
      expect(jsonNumberToString(3), '3');
    });
  });
}
