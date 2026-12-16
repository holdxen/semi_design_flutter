// JSON document symbol tests.
//
// Expectations come from captured upstream `findDocumentSymbols2` output
// (`reference/upstream_json_reference.json`) plus explicit assertions for the
// hierarchy, kind/detail/name mapping, malformed input and `resultLimit`.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/json/json.dart';

import 'json_test_support.dart';

void main() {
  final JsonLanguageService service = JsonLanguageService();

  group('upstream reference: symbols', () {
    for (final Map<String, dynamic> f in referenceSection('symbols')) {
      test(f['name'] as String, () {
        final List<Map<String, dynamic>> actual = service
            .documentSymbols(f['text'] as String)
            .map(symbolToJson)
            .toList();
        expect(actual, f['symbols']);
      });
    }
  });

  group('hierarchy and ordering', () {
    test('BFS order: top-level properties first, then children of each', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"a":{"x":1},"b":[2,3],"c":4}',
      );
      expect(
        symbols.map((JsonDocumentSymbol s) => s.name),
        <String>['a', 'b', 'c'],
      );
      expect(symbols[0].kind, JsonSymbolKind.module);
      expect(
        symbols[0].children.map((JsonDocumentSymbol s) => s.name),
        <String>['x'],
      );
      expect(symbols[1].kind, JsonSymbolKind.array);
      expect(
        symbols[1].children.map((JsonDocumentSymbol s) => s.name),
        <String>['0', '1'],
      );
      expect(symbols[2].children, isEmpty);
    });

    test('nested object/array children keep property order and indices', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"outer":{"first":1,"second":[{"deep":true},null]}}',
      );
      expect(symbols, hasLength(1));
      final JsonDocumentSymbol outer = symbols.single;
      expect(outer.name, 'outer');
      expect(outer.kind, JsonSymbolKind.module);
      expect(outer.detail, isNull);
      expect(
        outer.children.map((JsonDocumentSymbol s) => s.name),
        <String>['first', 'second'],
      );
      final JsonDocumentSymbol second = outer.children[1];
      expect(second.kind, JsonSymbolKind.array);
      expect(
        second.children.map((JsonDocumentSymbol s) => s.name),
        <String>['0', '1'],
      );
      expect(second.children[0].kind, JsonSymbolKind.module);
      expect(second.children[0].children.single.name, 'deep');
      expect(second.children[0].children.single.kind, JsonSymbolKind.boolean);
      expect(second.children[1].kind, JsonSymbolKind.variable);
      // Array-item symbols never carry a detail (upstream findDocumentSymbols2
      // only sets detail for object properties).
      expect(second.children[1].detail, isNull);
    });

    test('root arrays become top-level symbols with index names', () {
      final List<JsonDocumentSymbol> symbols =
          service.documentSymbols('[{"a": 1}, 2, "x", null, [1], {}]');
      expect(
        symbols.map((JsonDocumentSymbol s) => s.name),
        <String>['0', '1', '2', '3', '4', '5'],
      );
      expect(symbols[0].kind, JsonSymbolKind.module);
      expect(symbols[0].children.single.name, 'a');
      expect(symbols[1].kind, JsonSymbolKind.number);
      expect(symbols[2].kind, JsonSymbolKind.string);
      expect(symbols[3].kind, JsonSymbolKind.variable);
      expect(symbols[4].kind, JsonSymbolKind.array);
      expect(symbols[5].kind, JsonSymbolKind.module);
      // Array item selection range equals its full range.
      for (final JsonDocumentSymbol s in symbols) {
        expect(s.selectionRange, s.range);
      }
    });
  });

  group('kind, detail and name mapping', () {
    test('kinds follow upstream SymbolKind mapping', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"obj":{},"arr":[],"str":"s","num":1,"bool":false,"nil":null}',
      );
      final Map<String, JsonSymbolKind> kinds = <String, JsonSymbolKind>{
        for (final JsonDocumentSymbol s in symbols) s.name: s.kind,
      };
      expect(kinds, <String, JsonSymbolKind>{
        'obj': JsonSymbolKind.module,
        'arr': JsonSymbolKind.array,
        'str': JsonSymbolKind.string,
        'num': JsonSymbolKind.number,
        'bool': JsonSymbolKind.boolean,
        'nil': JsonSymbolKind.variable,
      });
    });

    test('details: primitives as text, empty containers as {} / []', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"str":"demo","num":1,"bool":true,"nil":null,"obj":{},"arr":[],'
        '"nonEmptyObj":{"a":1},"nonEmptyArr":[1]}',
      );
      final Map<String, String?> details = <String, String?>{
        for (final JsonDocumentSymbol s in symbols) s.name: s.detail,
      };
      expect(details, <String, String?>{
        'str': 'demo',
        'num': '1',
        'bool': 'true',
        'nil': 'null',
        'obj': '{}',
        'arr': '[]',
        'nonEmptyObj': null,
        'nonEmptyArr': null,
      });
    });

    test('number details use JS String(number) formatting', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"int":1,"oneDotZero":1.0,"exp":1e2,"neg":-2.5}',
      );
      expect(
        <String, String?>{
          for (final JsonDocumentSymbol s in symbols) s.name: s.detail,
        },
        <String, String?>{
          'int': '1',
          'oneDotZero': '1',
          'exp': '100',
          'neg': '-2.5',
        },
      );
    });

    test('name labels: empty and whitespace keys are quoted; newline becomes ↵',
        () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '{"": "empty key", " ": 1, "multi\\nline": 2, "normal": 3}',
      );
      expect(
        symbols.map((JsonDocumentSymbol s) => s.name),
        <String>['""', '" "', 'multi↵line', 'normal'],
      );
      // Non-newline whitespace in the middle is kept verbatim.
      expect(symbols[2].name, 'multi↵line');
    });

    test('unicode and emoji keys are kept; ranges use UTF-16 columns', () {
      final List<JsonDocumentSymbol> symbols =
          service.documentSymbols('{"😀": 1, "café": 2}');
      expect(symbols.map((JsonDocumentSymbol s) => s.name),
          <String>['😀', 'café']);
      // Emoji key occupies 4 UTF-16 units including quotes.
      expect(symbols[0].selectionRange.startColumn, 2);
      expect(symbols[0].selectionRange.endColumn, 6);
      expect(symbols[1].selectionRange.startColumn, 11);
    });
  });

  group('ranges', () {
    test('property range spans key..value; selectionRange covers only the key',
        () {
      const String text = '{\n  "name": "demo"\n}';
      final JsonDocumentSymbol symbol = service.documentSymbols(text).single;
      expect(
        rangeList(symbol.range),
        <int>[2, 3, 2, 17],
      );
      expect(
        rangeList(symbol.selectionRange),
        <int>[2, 3, 2, 9],
      );
      final String rangeText = text
          .split('\n')[1]
          .substring(symbol.range.startColumn - 1,
              symbol.range.endColumn - 1);
      expect(rangeText, '"name": "demo"');
      final String keyText = text
          .split('\n')[1]
          .substring(symbol.selectionRange.startColumn - 1,
              symbol.selectionRange.endColumn - 1);
      expect(keyText, '"name"');
    });

    test('array item range covers the full item and selection is the same', () {
      final JsonDocumentSymbol symbol = service
          .documentSymbols('[\n  {"a": 1},\n  2\n]')
          .first;
      expect(symbol.name, '0');
      expect(rangeList(symbol.range), <int>[2, 3, 2, 11]);
      expect(symbol.selectionRange, symbol.range);
    });
  });

  group('boundaries and malformed input', () {
    test('empty, whitespace and scalar roots produce no symbols', () {
      for (final String text in <String>['', '   ', '42', '"hello"', 'true', 'null']) {
        expect(service.documentSymbols(text), isEmpty, reason: text);
      }
    });

    test('empty objects/arrays as root produce no symbols', () {
      expect(service.documentSymbols('{}'), isEmpty);
      expect(service.documentSymbols('[]'), isEmpty);
    });

    test('valid properties are kept after a syntax error', () {
      final List<JsonDocumentSymbol> symbols =
          service.documentSymbols('{"a": 1, "b": }');
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'a');
      expect(symbols.single.detail, '1');
    });

    test('comments are ignored; symbols still come from the parsed AST', () {
      final List<JsonDocumentSymbol> symbols = service.documentSymbols(
        '// lead\n{\n  /* block */\n  "a": 1\n}',
      );
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'a');
    });

    test('number with scanner error gets detail NaN / Infinity (upstream)', () {
      final List<JsonDocumentSymbol> nan =
          service.documentSymbols('{"a": 1.}');
      expect(nan.single.detail, 'NaN');
      final List<JsonDocumentSymbol> inf =
          service.documentSymbols('{"a": 1e999}');
      expect(inf.single.detail, 'Infinity');
    });
  });

  group('resultLimit', () {
    const String text = '{"a":{"x":1},"b":[2,3],"c":4}';

    test('limits total symbol count and stops adding children', () {
      List<String> flatten(List<JsonDocumentSymbol> symbols) => <String>[
            for (final JsonDocumentSymbol s in symbols) ...<String>[
              s.name,
              ...flatten(s.children),
            ],
          ];
      expect(flatten(service.documentSymbols(text, resultLimit: 1)), <String>['a']);
      expect(
        flatten(service.documentSymbols(text, resultLimit: 2)),
        <String>['a', 'b'],
      );
      expect(
        flatten(service.documentSymbols(text, resultLimit: 3)),
        <String>['a', 'b', 'c'],
      );
    });

    test('0 or null means unlimited; negative returns no symbols', () {
      expect(
        service.documentSymbols(text, resultLimit: 0).map((JsonDocumentSymbol s) => s.name),
        <String>['a', 'b', 'c'],
      );
      expect(
        service.documentSymbols(text, resultLimit: null)
            .map((JsonDocumentSymbol s) => s.name),
        <String>['a', 'b', 'c'],
      );
      expect(service.documentSymbols(text, resultLimit: -1), isEmpty);
    });
  });
}
