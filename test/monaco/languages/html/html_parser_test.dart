// HTML parser parity tests.
//
// Every case compares the Dart `parseDocument` tree against the captured
// upstream `parseHTMLDocument` tree (`vscode-html-languageservice@5.2.0`):
// raw tag names, start/startTagEnd/end/endTagStart offsets, `closed`, raw
// attribute name/value pairs (quotes included, valueless attributes null) and
// children order.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'html_test_support.dart';

void main() {
  final HtmlParser parser = HtmlParser();
  final List<Map<String, dynamic>> parserCases = referenceSection('parser');

  group('HTML parser matches upstream', () {
    for (final Map<String, dynamic> entry in parserCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      test(name, () {
        final HtmlDocument document = parser.parseDocument(
          HtmlTextDocument(text),
        );
        final List<Map<String, dynamic>> roots = <Map<String, dynamic>>[
          for (final HtmlNode root in document.roots) nodeToJson(root),
        ];
        expectJsonEquals(roots, entry['roots']);
      });
    }
  });

  group('HTML parser node helpers', () {
    test('attributes keep raw case and quotes; valueless attributes are null',
        () {
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument('<DIV CLASS="A" disabled>y</DIV>'),
      );
      final HtmlNode node = document.roots.single;
      expect(node.tag, 'DIV');
      expect(node.attributes, <String, String?>{
        'CLASS': '"A"',
        'disabled': null,
      });
      expect(node.attributeNames, <String>['CLASS', 'disabled']);
      expect(node.startTagEnd, 24);
      expect(node.endTagStart, 25);
      expect(node.closed, isTrue);
    });

    test('findNodeAt and findNodeBefore walk the tree', () {
      const String text = '<div><span>x</span></div>';
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument(text),
      );
      final HtmlNode div = document.roots.single;
      final HtmlNode span = div.children.single;
      // Upstream `findNodeAt(0)` finds no child start >= 0 and returns the
      // (tag-less) document root.
      expect(document.findNodeAt(0).tag, isNull);
      expect(document.findNodeAt(1), div, reason: 'offset inside <div');
      expect(document.findNodeAt(7), span, reason: 'offset inside <span>');
      // Upstream findNodeAt uses `offset > child.start && offset <= child.end`.
      expect(document.findNodeAt(span.end), span);
      expect(document.findNodeAt(text.length), div);
      expect(document.findNodeBefore(5), div);
      expect(document.findNodeBefore(12), span);
      expect(document.findNodeBefore(0).tag, isNull);
    });

    test('nodes exposes a depth-first snapshot', () {
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument('<a><b>x</b><c>y</c></a>'),
      );
      expect(
        document.nodes.map((HtmlNode node) => node.tag),
        <String?>['a', 'b', 'c'],
      );
    });

    test('void elements close immediately and ignore stray end tags', () {
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument('<div><br>x</br></div>'),
      );
      final HtmlNode div = document.roots.single;
      final HtmlNode br = div.children.single;
      expect(br.closed, isTrue);
      expect(br.end, br.startTagEnd);
      expect(div.closed, isTrue);
    });

    test('mismatched end tag force-closes inner nodes', () {
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument('<div><span>x</div></span>'),
      );
      final HtmlNode div = document.roots.single;
      final HtmlNode span = div.children.single;
      expect(div.closed, isTrue);
      expect(div.endTagStart, 12);
      expect(span.closed, isFalse);
      expect(span.end, 12, reason: 'force-closed at the ancestor end tag');
    });

    test('empty document has no roots', () {
      final HtmlDocument document = parser.parseDocument(
        HtmlTextDocument(''),
      );
      expect(document.roots, isEmpty);
      expect(document.text, '');
    });

    test('offsetOfPosition helper', () {
      final HtmlTextDocument document = HtmlTextDocument('<div>\nx\n</div>');
      expect(offsetOfPosition(document, const Position(1, 1)), 0);
      expect(offsetOfPosition(document, const Position(2, 1)), 6);
      expect(offsetOfPosition(document, const Position(3, 1)), 8);
    });
  });
}
