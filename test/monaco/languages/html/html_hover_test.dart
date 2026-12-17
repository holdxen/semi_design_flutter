// HTML hover tests.
//
// Reference parity: every case in the `hover` section of
// `reference/upstream_html_reference.json` captured from
// `vscode-html-languageservice@5.2.0#HTMLHover.doHover` (contents shape
// `markup{kind,value}` / raw string, and the hover range).
//
// Additional expectations are derived from the captured data provider table
// (descriptions/references) and from the upstream lookup order, not from this
// port's implementation.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/html/html.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'html_test_support.dart';

void main() {
  final HtmlLanguageService service = HtmlLanguageService();

  group('hover reference parity', () {
    for (final Map<String, dynamic> hoverCase in referenceSection('hover')) {
      final String name = hoverCase['name'] as String;
      test(name, () {
        final HtmlHover? hover = service.hover(
          hoverCase['text'] as String,
          referencePosition(hoverCase['position'] as List<dynamic>),
          options: documentationOptionsFromJson(
            hoverCase['options'] as Map<String, dynamic>,
          ),
        );
        final Object? expected = hoverCase['hover'];
        if (expected == null) {
          expect(hover, isNull);
        } else {
          expectJsonEquals(
            hoverToJson(hover!),
            expected as Map<String, dynamic>,
            reason: name,
          );
        }
      });
    }
  });

  group('documentation content (derived from the captured data table)', () {
    test('tag hover markdown is description + MDN reference link', () {
      final HtmlHover hover = service.hover(
        '<div></div>',
        const Position(1, 3),
      )!;
      final HtmlTagData tag = HtmlData.defaults.provideTags().firstWhere(
        (HtmlTagData tag) => tag.name == 'div',
      );
      expect(hover.value, startsWith(tag.description!.value));
      expect(hover.value, contains('[MDN Reference](${tag.references.first.url})'));
      expect(hover.kind, HtmlHoverContentsKind.markdown);
      expect(hover.range, Range(1, 2, 1, 5));
    });

    test('attribute hover uses the attribute documentation and range', () {
      final HtmlHover hover = service.hover(
        '<div class="a"></div>',
        const Position(1, 7),
      )!;
      final HtmlAttributeData attribute = HtmlData.defaults
          .provideAttributes('div')
          .firstWhere((HtmlAttributeData attribute) => attribute.name == 'class');
      expect(hover.value, startsWith(attribute.description!.value));
      expect(hover.range, Range(1, 6, 1, 11));
    });

    test('entity hover uses the l10n message and the entity range', () {
      final HtmlHover hover = service.hover(
        '<div>&amp;</div>',
        const Position(1, 7),
      )!;
      expect(hover.kind, HtmlHoverContentsKind.string);
      expect(
        hover.value,
        "Character entity representing '&', unicode equivalent 'U+0026'",
      );
      expect(hover.range, Range(1, 7, 1, 11));
    });

    test('entity hover pads the unicode code point to four hex digits', () {
      // `&lt;` is U+003C (0x3C -> '003C'), `&nbsp;` is U+00A0 (0xA0 -> '00A0').
      final HtmlHover lt = service.hover(
        '<div>&lt;</div>',
        const Position(1, 7),
      )!;
      expect(lt.value, "Character entity representing '<', unicode equivalent 'U+003C'");
      final HtmlHover nbsp = service.hover(
        '<div>&nbsp;</div>',
        const Position(1, 7),
      )!;
      expect(
        nbsp.value,
        "Character entity representing '\u00a0', unicode equivalent 'U+00A0'",
      );
    });

    test('client without markdown gets plaintext contents and references', () {
      final HtmlLanguageService plaintextService =
          HtmlLanguageService(supportsMarkdown: false);
      final HtmlHover hover = plaintextService.hover(
        '<div></div>',
        const Position(1, 3),
      )!;
      final HtmlTagData tag = HtmlData.defaults.provideTags().firstWhere(
        (HtmlTagData tag) => tag.name == 'div',
      );
      expect(hover.kind, HtmlHoverContentsKind.plaintext);
      expect(
        hover.value,
        endsWith('MDN Reference: ${tag.references.first.url}'),
      );
    });

    test('toMarkdownString renders the contents value', () {
      final HtmlHover hover = service.hover(
        '<div></div>',
        const Position(1, 3),
      )!;
      expect(hover.toMarkdownString(), hover.value);
    });
  });

  group('lookup order and boundaries (upstream behavior)', () {
    test('just after `</` does not hover (the end tag name scan fails)', () {
      // `<div></div>`: position 7 is the `/`; `getTagNameRange(EndTag, ...)`
      // starts at `endTagStart` and needs a token ending at/after the cursor.
      expect(service.hover('<div></div>', const Position(1, 7)), isNull);
      // Inside the end tag name it hovers, on the end-tag name range.
      final HtmlHover hover = service.hover(
        '<div></div>',
        const Position(1, 9),
      )!;
      expect(hover.range, Range(1, 8, 1, 11));
    });

    test('content text and tagless nodes do not hover', () {
      expect(service.hover('<div>x</div>', const Position(1, 6)), isNull);
      expect(service.hover('just text', const Position(1, 3)), isNull);
      expect(service.hover('', const Position(1, 1)), isNull);
    });

    test('unknown tags and undescribed attributes do not hover', () {
      expect(service.hover('<foo></foo>', const Position(1, 3)), isNull);
      expect(
        service.hover('<div disabled></div>', const Position(1, 7)),
        isNull,
      );
      expect(
        service.hover('<div foo="x"></div>', const Position(1, 12)),
        isNull,
      );
    });

    test('attribute value hover resolves the attribute by scanning the tag', () {
      final HtmlHover hover = service.hover(
        '<img loading="lazy">',
        const Position(1, 15),
      )!;
      final HtmlAttributeValueData value = HtmlData.defaults
          .provideValues('img', 'loading')
          .firstWhere((HtmlAttributeValueData value) => value.name == 'lazy');
      expect(hover.value, startsWith(value.description!.value));
      expect(hover.range, Range(1, 14, 1, 20));
    });

    test('entity without a trailing semicolon still resolves', () {
      // `filterEntity` always appends `;`, and the range stops at the last
      // alphanumeric character when no `;` follows.
      final HtmlHover hover = service.hover(
        '<div>&amp</div>',
        const Position(1, 7),
      )!;
      expect(
        hover.value,
        "Character entity representing '&', unicode equivalent 'U+0026'",
      );
      expect(hover.range, Range(1, 7, 1, 10));
    });

    test('documentation/references switches follow generateDocumentation', () {
      final HtmlHover noDocumentation = service.hover(
        '<div></div>',
        const Position(1, 3),
        options: const HtmlDocumentationOptions(documentation: false),
      )!;
      expect(noDocumentation.value, startsWith('[MDN Reference]('));
      final HtmlHover noReferences = service.hover(
        '<div></div>',
        const Position(1, 3),
        options: const HtmlDocumentationOptions(references: false),
      )!;
      expect(noReferences.value, isNot(contains('MDN Reference')));
      final HtmlHover none = service.hover(
        '<div></div>',
        const Position(1, 3),
        options: const HtmlDocumentationOptions(
          documentation: false,
          references: false,
        ),
      )!;
      expect(none.value, isEmpty);
    });
  });
}
