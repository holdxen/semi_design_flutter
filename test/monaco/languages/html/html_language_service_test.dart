// HTML language service facade tests.
//
// The facade mirrors the upstream `LanguageService` surface this slice claims
// (`createScanner`, `parseHTMLDocument`, `findDocumentSymbols`,
// `findDocumentSymbols2`, `getFoldingRanges`, `findDocumentLinks`) plus the
// documented validation extension, and must stay pure (text in, values out).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'html_test_support.dart';

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('HtmlLanguageService facade', () {
    test('language metadata is resolved by language id', () {
      expect(service.language.id, 'html');
      final HtmlLanguageService razor = HtmlLanguageService(
        languageId: 'razor',
      );
      expect(razor.language.id, 'html', reason: 'unknown ids fall back to html');
    });

    test('createScanner mirrors createScanner defaults', () {
      final HtmlScanner scanner = service.createScanner('<p>x</p>');
      expect(scanner.scan(), HtmlTokenType.startTagOpen);
      expect(scanner.scan(), HtmlTokenType.startTag);
      expect(scanner.getTokenText(), 'p');
    });

    test('createScanner forwards initial offset/state and pseudo close mode',
        () {
      final HtmlScanner scanner = service.createScanner(
        'xxx<div <span>',
        initialOffset: 3,
        emitPseudoCloseTags: true,
      );
      final List<HtmlTokenType> types = <HtmlTokenType>[];
      HtmlTokenType token = scanner.scan();
      while (token != HtmlTokenType.eos) {
        types.add(token);
        token = scanner.scan();
      }
      expect(types, contains(HtmlTokenType.startTagClose));
    });

    test('parseDocument and parseTextDocument agree', () {
      const String text = '<div id="a">x</div>';
      final HtmlDocument parsed = service.parseDocument(text);
      final HtmlDocument parsedTwice = service.parseTextDocument(
        service.textDocumentOf(text),
      );
      expect(
        nodeToJson(parsed.roots.single),
        nodeToJson(parsedTwice.roots.single),
      );
      expect(service.textDocument(text).text, text);
    });

    test('documentSymbols and symbolInformations accept a parsed document',
        () {
      const String text = '<div><span>x</span></div>';
      final HtmlDocument parsed = service.parseDocument(text);
      final List<HtmlDocumentSymbol> symbols = service.documentSymbols(
        text,
        parsed: parsed,
      );
      expect(symbols.single.name, 'div');
      final List<HtmlSymbolInformation> flat = service.symbolInformations(
        text,
        parsed: parsed,
      );
      expect(flat.map((HtmlSymbolInformation s) => s.name), <String>[
        'div',
        'span',
      ]);
    });

    test('foldingRanges is limited through rangeLimit', () {
      expect(
        service.foldingRanges(
          '<a>\n<b>\n<c>\nx\n</c>\n</b>\n</a>\n',
          rangeLimit: 1,
        ),
      hasLength(1),
      );
    });

    test('documentLinks default document URI is used for #fragments', () {
      final List<HtmlDocumentLink> links = service.documentLinks(
        '<a href="#x">x</a>',
      );
      expect(links.single.target, 'file:///untitled.html');
    });

    test('nodeAt resolves the node at a 1-based position', () {
      const String text = '<div><span>x</span></div>';
      expect(service.nodeAt(text, const Position(1, 7)).tag, 'span');
      expect(service.nodeAt(text, const Position(1, 2)).tag, 'div');
      expect(service.nodeAt(text, const Position(1, 1)).tag, isNull);
    });

    test('validate is wired to the default options', () {
      final HtmlLanguageService disabled = HtmlLanguageService(
        validationOptions: const HtmlValidationOptions(validate: false),
      );
      expect(disabled.validate('<div>'), isEmpty);
      expect(service.validate('<div>'), hasLength(1));
      expect(
        service.validate('<div>', options: const HtmlValidationOptions()),
        hasLength(1),
      );
    });

    test('void element data is injectable', () {
      const HtmlData data = HtmlData(voidElements: <String>['br', 'component']);
      final HtmlLanguageService custom = HtmlLanguageService(data: data);
      expect(
        custom.validate('<component>x'),
        isEmpty,
        reason: 'a custom data provider can mark elements as void',
      );
      expect(service.validate('<component>x'), hasLength(1));
    });
  });
}
