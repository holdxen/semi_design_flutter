// CSS document symbol tests.
//
// Upstream parity for both hierarchical symbols (`findDocumentSymbols2`) and
// flat symbols (`findDocumentSymbols`, the shape the upstream CSS worker
// returns), plus direct assertions for hierarchy/nesting behaviour.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('upstream symbols parity', () {
    for (final Map<String, dynamic> entry in referenceSection('symbols')) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      test('$name (hierarchical)', () {
        final List<Map<String, dynamic>> actual = service
            .documentSymbols(text)
            .map(symbolToJson)
            .toList();
        expectJsonEquals(
          actual,
          entry['hierarchical'],
          reason: 'symbols/$name/hierarchical',
        );
      });
      test('$name (flat worker shape)', () {
        final List<Map<String, dynamic>> actual = service
            .symbolInformations(text)
            .map(flatSymbolToJson)
            .toList();
        expectJsonEquals(
          actual,
          entry['flat'],
          reason: 'symbols/$name/flat',
        );
      });
    }
  });

  group('hierarchy and kinds', () {
    test('media rules are parented by the @media module symbol', () {
      const String text = '@media screen {\n'
          '  .a { color: red; }\n'
          '  @supports (display: grid) {\n'
          '    .b { display: grid; }\n'
          '  }\n'
          '}\n';
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols, hasLength(1));
      final CssDocumentSymbol media = symbols.single;
      expect(media.name, '@media screen');
      expect(media.kind, CssSymbolKind.module);
      expect(media.children.map((CssDocumentSymbol s) => s.name), <String>[
        '.a',
        '.b',
      ]);
      // `@supports` is not a symbol upstream; `.b` attaches to the enclosing
      // @media body.
      expect(media.children.every((CssDocumentSymbol s) => s.children.isEmpty),
          isTrue);
    });

    test('nested rules attach to the enclosing rule', () {
      const String text = 'a {\n  & b {\n    color: red;\n  }\n}\n';
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols, hasLength(1));
      expect(symbols.single.name, 'a');
      expect(symbols.single.children, hasLength(1));
      expect(symbols.single.children.single.name, '& b');
      expect(symbols.single.children.single.kind, CssSymbolKind.classKind);
    });

    test('selector names, ranges and selection ranges', () {
      const String text = 'body, html {\n  color: red;\n}\n';
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        'body',
        'html',
      ]);
      expect(rangeList(symbols[0].range), <int>[1, 1, 3, 2]);
      expect(rangeList(symbols[0].selectionRange), <int>[1, 1, 1, 5]);
      expect(rangeList(symbols[1].selectionRange), <int>[1, 7, 1, 11]);
    });

    test('keyframes and font-face symbols', () {
      const String text = '@keyframes fade {\n'
          '  from { opacity: 0; }\n'
          '  to { opacity: 1; }\n'
          '}\n'
          '@font-face {\n'
          '  font-family: "Demo";\n'
          '}\n';
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '@keyframes fade',
        '@font-face',
      ]);
      expect(symbols[0].kind, CssSymbolKind.classKind);
      expect(rangeList(symbols[0].selectionRange), <int>[1, 12, 1, 16]);
      // No name node for @font-face: collapsed at the rule start.
      expect(rangeList(symbols[1].selectionRange), <int>[5, 1, 5, 1]);
      expect(symbols[0].children, isEmpty);
    });

    test('empty and comment-only documents', () {
      expect(service.documentSymbols(''), isEmpty);
      expect(service.documentSymbols('/* hi */\n'), isEmpty);
    });
  });
}
