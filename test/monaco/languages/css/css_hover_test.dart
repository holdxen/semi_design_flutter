// Upstream hover parity tests for the CSS language core.
//
// Expectations come from `reference/upstream_css_reference.json` (`hover`),
// captured from `vscode-css-languageservice@6.2.14` by
// `tools/capture_upstream.mjs`: every case compares the upstream hover
// contents (markdown object or marked-string array) and range, including the
// HTML element skeleton and specificity of selector hovers.
//
// Additional expectations cover the markdown rendering used by this package's
// single-string hover interface and the null outcomes:

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  group('hover parity with upstream reference', () {
    for (final Map<String, dynamic> entry in referenceHoverCases()) {
      test(entry['name'] as String, () {
        final String text = entry['text'] as String;
        final List<int> position = (entry['position'] as List<dynamic>)
            .cast<int>();
        final CssHover? hover = service.hover(
          text,
          Position(position[0], position[1]),
        );
        expectJsonEquals(
          hoverToJson(hover),
          entry['hover'],
          reason: '${entry['name']} hover',
        );
      });
    }
  });

  group('hover semantics beyond the reference samples', () {
    test('declaration hover range covers the property and value', () {
      final CssHover? hover = service.hover(
        'a {\n  color: red;\n}\n',
        const Position(2, 3),
      );
      expect(hover, isNotNull);
      expect(hover!.kind, CssHoverContentsKind.markdown);
      expect(hover.range!.startLineNumber, 2);
      expect(hover.range!.startColumn, 3);
      expect(hover.range!.endColumn, 13);
    });

    test('markdown hover is rendered verbatim for MonacoHover.contents', () {
      final CssHover? hover = service.hover(
        'a {\n  color: red;\n}\n',
        const Position(2, 3),
      );
      expect(hover!.toMarkdownString(), hover.markdown);
      expect(hover.toMarkdownString(), contains('Sets the color of an element'));
      expect(hover.toMarkdownString(), contains('MDN Reference'));
    });

    test('selector hover renders marked strings as html code + specificity', () {
      final CssHover? hover = service.hover('.foo {}\n', const Position(1, 3));
      expect(hover, isNotNull);
      expect(hover!.kind, CssHoverContentsKind.markedStrings);
      expect(hover.markedStrings.length, 2);
      expect(hover.markedStrings.first.language, 'html');
      expect(hover.markedStrings.first.value, '<element class="foo">');
      expect(hover.markedStrings.last.value, contains('(0, 1, 0)'));
      expect(
        hover.toMarkdownString(),
        '```html\n<element class="foo">\n```\n\n'
        '[Selector Specificity](https://developer.mozilla.org/docs/Web/CSS/'
        'Specificity): (0, 1, 0)',
      );
    });

    test('media selector hover prefixes the media rule text', () {
      final CssHover? hover = service.hover(
        '@media screen {\n  .foo { color: red; }\n}\n',
        const Position(2, 4),
      );
      expect(hover, isNotNull);
      expect(hover!.kind, CssHoverContentsKind.markedStrings);
      final String html = hover.markedStrings.first.value;
      expect(html, startsWith('@media screen \n … '));
      expect(html, contains('<element class="foo">'));
      expect(hover.range!.startLineNumber, 2);
    });

    test('unknown at-rule without data has no hover', () {
      expect(
        service.hover('@foo {}\n', const Position(1, 3)),
        isNull,
      );
    });

    test('media at-rule name has no data hover', () {
      expect(
        service.hover('@media screen {}\n', const Position(1, 3)),
        isNull,
      );
    });

    test('empty declaration has no hover', () {
      expect(
        service.hover('a {\n  \n}\n', const Position(2, 3)),
        isNull,
      );
    });

    test('uppercase property name has no hover (data lookup is exact)', () {
      expect(
        service.hover('a {\n  COLOR: red;\n}\n', const Position(2, 3)),
        isNull,
      );
    });

    test('keyframes selectors have no hover', () {
      expect(
        service.hover(
          '@keyframes x {\n  from { opacity: 0; }\n}\n',
          const Position(2, 2),
        ),
        isNull,
      );
    });

    test('hover outside any node returns null', () {
      expect(
        service.hover('/* comment */\n', const Position(1, 5)),
        isNull,
      );
    });

    test('unknown at-rule with data returns markdown + at-keyword range', () {
      final CssHover? hover = service.hover(
        '@counter-style foo {}\n',
        const Position(1, 3),
      );
      expect(hover, isNotNull);
      expect(hover!.kind, CssHoverContentsKind.markdown);
      expect(hover.range!.startColumn, 1);
      expect(hover.range!.endColumn, 15);
      expect(hover.markdown, contains('Defines a custom counter style'));
    });

    test('selector specificity parser covers pseudo elements and :where', () {
      expect(
        service.hover('a::before {}\n', const Position(1, 4))!.markedStrings.last.value,
        contains('(0, 0, 2)'),
      );
      expect(
        service.hover(':where(.a) {}\n', const Position(1, 2))!.markedStrings.last.value,
        contains('(0, 0, 0)'),
      );
    });
  });
}
