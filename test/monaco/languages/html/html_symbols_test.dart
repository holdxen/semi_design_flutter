// HTML document symbol parity tests.
//
// Compares hierarchical (`findDocumentSymbols2`) and flat
// (`findDocumentSymbols`) symbols with the captured upstream output:
// `nodeToName`-style names (tag + `#id` + `.class`), `SymbolKind.Field` (8 ->
// `field`), whole-node ranges, selectionRange == range, and container names
// (`''` at the root).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

import 'html_test_support.dart';

void main() {
  final HtmlLanguageService service = HtmlLanguageService();
  final List<Map<String, dynamic>> symbolCases = referenceSection('symbols');

  group('HTML document symbols match upstream', () {
    for (final Map<String, dynamic> entry in symbolCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      test(name, () {
        final List<HtmlDocumentSymbol> hierarchical = service.documentSymbols(
          text,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final HtmlDocumentSymbol symbol in hierarchical)
              documentSymbolToJson(symbol),
          ],
          entry['hierarchical'],
        );
        final List<HtmlSymbolInformation> flat = service.symbolInformations(
          text,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final HtmlSymbolInformation symbol in flat)
              symbolInformationToJson(symbol),
          ],
          entry['flat'],
        );
      });
    }
  });

  group('HTML symbol naming rules (upstream nodeToName)', () {
    test('id and class are appended to the raw tag name', () {
      final List<HtmlDocumentSymbol> symbols = service.documentSymbols(
        '<div id="main" class="a b"><span class="c">x</span></div>',
      );
      expect(symbols.single.name, 'div#main.a.b');
      expect(symbols.single.children.single.name, 'span.c');
    });

    test('quotes are stripped, empty class yields a trailing dot', () {
      expect(
        service.documentSymbols('<div id=\'q\'>x</div>').single.name,
        'div#q',
      );
      expect(
        service.documentSymbols('<div class="">x</div>').single.name,
        'div.',
      );
    });

    test('upper-case attribute names are not matched (case sensitive)', () {
      final List<HtmlDocumentSymbol> symbols = service.documentSymbols(
        '<DIV ID="x" CLASS="a">y</DIV>',
      );
      expect(symbols.single.name, 'DIV');
    });

    test('flat symbols keep the upstream depth-first order and container names',
        () {
      final List<HtmlSymbolInformation> flat = service.symbolInformations(
        '<div><b>a</b><i>b</i></div>',
      );
      expect(
        flat.map((HtmlSymbolInformation s) => s.name),
        <String>['div', 'b', 'i'],
      );
      expect(
        flat.map((HtmlSymbolInformation s) => s.containerName),
        <String>['', 'div', 'div'],
      );
    });

    test('kind is upstream SymbolKind.Field', () {
      expect(HtmlSymbolKind.field.lspValue, 8);
      expect(HtmlSymbolKind.field.kindName, 'field');
      final HtmlDocumentSymbol symbol = service.documentSymbols('<p>x</p>').single;
      expect(symbol.kind, HtmlSymbolKind.field);
      expect(symbol.selectionRange, symbol.range);
    });

    test('empty document has no symbols', () {
      expect(service.documentSymbols(''), isEmpty);
      expect(service.symbolInformations(''), isEmpty);
    });
  });
}
