// HTML document link parity tests.
//
// Two modes are compared against the captured upstream output
// (`vscode-html-languageservice@5.2.0` `findDocumentLinks`):
//   * `documentContext: null` — what the Monaco HTML worker passes
//     (`findDocumentLinks(document, null! /*TODO*/)`);
//   * the VS Code server `getDocumentContext(document, folders)` resolver,
//     ported as [HtmlWorkspaceDocumentContext].
// Both must reproduce upstream's ranges (attribute value without quotes) and
// targets exactly, including the vscode-uri `resolvePath`/`skipEncoding`
// behavior (`#id` -> `<uri>#line,column`, `<base href>` handling,
// `a.html?v=1#top` target rewriting).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';

import 'html_test_support.dart';

void main() {
  final List<Map<String, dynamic>> linkCases = referenceSection('links');

  group('HTML document links match upstream (no documentContext)', () {
    for (final Map<String, dynamic> entry in linkCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final String documentUri = entry['uri'] as String;
      final String languageId = entry['languageId'] as String;
      test(name, () {
        final HtmlLanguageService service = HtmlLanguageService(
          languageId: languageId,
        );
        final List<HtmlDocumentLink> links = service.documentLinks(
          text,
          documentUri: documentUri,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final HtmlDocumentLink link in links) linkToJson(link),
          ],
          entry['withoutContext'],
        );
      });
    }
  });

  group('HTML document links match upstream (VS Code documentContext)', () {
    for (final Map<String, dynamic> entry in linkCases) {
      final String name = entry['name'] as String;
      final String text = entry['text'] as String;
      final String documentUri = entry['uri'] as String;
      final String languageId = entry['languageId'] as String;
      test(name, () {
        final HtmlLanguageService service = HtmlLanguageService(
          languageId: languageId,
        );
        final HtmlWorkspaceDocumentContext context =
            HtmlWorkspaceDocumentContext(
              documentUri: documentUri,
              workspaceFolders: <String>['file:///project'],
            );
        final List<HtmlDocumentLink> links = service.documentLinks(
          text,
          documentUri: documentUri,
          context: context,
        );
        expectJsonEquals(
          <Map<String, dynamic>>[
            for (final HtmlDocumentLink link in links) linkToJson(link),
          ],
          entry['withContext'],
        );
      });
    }
  });

  group('HTML document link semantics', () {
    test('link ranges exclude the attribute value quotes', () {
      final HtmlLanguageService service = HtmlLanguageService();
      final List<HtmlDocumentLink> links = service.documentLinks(
        '<a href="a.html">x</a>',
        documentUri: 'file:///project/index.html',
      );
      expect(
        rangeList(links.single.range),
        <int>[1, 10, 1, 16],
        reason: 'upstream adds 1 to the start / removes 1 from the end',
      );
      expect(links.single.target, 'a.html');
    });

    test('same-document fragment links become <uri>#line,column of the id', () {
      final HtmlLanguageService service = HtmlLanguageService();
      final List<HtmlDocumentLink> links = service.documentLinks(
        '<div id="target"></div>\n<a href="#target">x</a>',
        documentUri: 'file:///project/index.html',
      );
      expect(
        links.single.target,
        'file:///project/index.html#1,9',
        reason: '1-based line/column of the id attribute value token',
      );
    });

    test('missing fragments fall back to the document URI', () {
      final HtmlLanguageService service = HtmlLanguageService();
      final List<HtmlDocumentLink> links = service.documentLinks(
        '<a href="#missing">x</a>',
        documentUri: 'file:///project/index.html',
      );
      expect(links.single.target, 'file:///project/index.html');
    });

    test('path attributes are tag-specific beyond src/href', () {
      final HtmlLanguageService service = HtmlLanguageService();
      expect(
        service
            .documentLinks('<video poster="p.png"></video>')
            .single
            .target,
        'p.png',
      );
      expect(service.documentLinks('<a src="a.html">x</a>').single.target,
          'a.html',
          reason: 'upstream accepts src/href on any tag');
      expect(
        service.documentLinks('<img href="a.html">').single.target,
        'a.html',
        reason: 'upstream accepts src/href on any tag',
      );
      expect(
        service.documentLinks('<div title="a.html">x</div>'),
        isEmpty,
        reason: 'title is not a path attribute',
      );
    });

    test('javascript:, newline and empty values are not links', () {
      final HtmlLanguageService service = HtmlLanguageService();
      expect(
        service.documentLinks('<a href="javascript:void(0)">x</a>'),
        isEmpty,
      );
      expect(
        service.documentLinks('<a href="a\nb.html">x</a>'),
        isEmpty,
        reason: 'upstream rejects values containing line breaks',
      );
      expect(service.documentLinks('<a href="">x</a>'), isEmpty);
      expect(service.documentLinks('<a href=" ">x</a>'), isEmpty);
    });

    test('handlebars values are rejected for the handlebars language id', () {
      final HtmlLanguageService handlebars = HtmlLanguageService(
        languageId: 'handlebars',
      );
      expect(
        handlebars.documentLinks(
          '<a href="{{url}}">x</a>',
          documentUri: 'file:///project/index.html',
        ),
        isEmpty,
      );
      final HtmlLanguageService html = HtmlLanguageService();
      expect(
        html.documentLinks(
          '<a href="{{url}}">x</a>',
          documentUri: 'file:///project/index.html',
        ),
        hasLength(1),
        reason: 'upstream only rejects {{...}} for handlebars',
      );
    });

    test('the first <base> wins and its own href is not a link', () {
      final HtmlLanguageService service = HtmlLanguageService();
      final List<HtmlDocumentLink> links = service.documentLinks(
        '<base href="sub/">\n<a href="a.html">x</a>',
        documentUri: 'file:///project/index.html',
      );
      expect(links, hasLength(1));
      expect(links.single.target, 'a.html');
    });

    test('non-hierarchical <base> schemes cannot resolve relative links', () {
      final HtmlWorkspaceDocumentContext context = HtmlWorkspaceDocumentContext(
        documentUri: 'file:///project/index.html',
        workspaceFolders: const <String>['file:///project'],
      );
      // `command:` bases are rejected by `isHierarchicalBase` (upstream).
      expect(
        context.resolveReference('command:x', 'file:///project/index.html'),
        'command:x',
      );
      expect(
        HtmlLanguageService().documentLinks(
          '<a href="a.html">x</a>',
          documentUri: 'file:///project/index.html',
          context: context,
        ),
        hasLength(1),
      );
    });
  });
}
