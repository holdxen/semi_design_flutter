// Google-style upstream completion parity tests for the CSS language core.
//
// Expectations come from `reference/upstream_css_reference.json`
// (`completion.cases` + `completion.documentationSamples`), captured from
// `vscode-css-languageservice@6.2.14` by `tools/capture_upstream.mjs`. Every
// captured case compares the full item list (labels, kinds, replace ranges,
// insert text, sort text, tags, commands, `isIncomplete`, `itemDefaults`)
// field by field; documentation is compared for the captured samples (and for
// every item where the reference recorded documentation).
//
// Additional expectations in this file cover edge semantics that the reference
// samples only indirectly:
//   * `-` vendor-prefix sort text (`x…`/`x_…`) and vendor pseudo selectors;
//   * case sensitivity of property data lookup (upstream completion uses the
//     property text as written, unlike validation);
//   * the semicolon boundary rule and the `$0;` snippet for empty blocks;
//   * unit proposals (`isIncomplete`, numeric prefix) and unknown properties'
//     collected values.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();
  final List<Map<String, dynamic>> cases = referenceCompletionCases();

  group('completion parity with upstream reference', () {
    for (final Map<String, dynamic> entry in cases) {
      test(entry['name'] as String, () {
        final String text = entry['text'] as String;
        final List<int> position = (entry['position'] as List<dynamic>)
            .cast<int>();
        final CssParseResult parsed = service.parse(text);
        final CssCompletionList list = service.completion(
          text,
          Position(position[0], position[1]),
          parsed: parsed,
        );
        final Map<String, dynamic> actual = completionListToJson(list);
        expect(actual['isIncomplete'], entry['isIncomplete']);
        expectJsonEquals(
          actual['itemDefaults'],
          entry['itemDefaults'],
          reason: '${entry['name']} itemDefaults',
        );
        final List<Map<String, dynamic>> actualItems =
            (actual['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        final List<Map<String, dynamic>> expectedItems =
            (entry['items'] as List<dynamic>).cast<Map<String, dynamic>>();
        expect(actualItems.length, expectedItems.length,
            reason: '${entry['name']} item count');
        for (int i = 0; i < expectedItems.length; i++) {
          final Map<String, dynamic> expected = expectedItems[i];
          final Map<String, dynamic> received = actualItems[i];
          for (final String key in expected.keys) {
            expectJsonEquals(
              received[key],
              expected[key],
              reason: '${entry['name']} item $i ($key, '
                  'label=${expected['label']})',
            );
          }
        }
      });
    }
  });

  group('completion documentation samples', () {
    final List<Map<String, dynamic>> samples =
        referenceCompletionDocumentationSamples();
    for (final Map<String, dynamic> sample in samples) {
      test('${sample['case']}: ${sample['label']}', () {
        final Map<String, dynamic> entry = cases.firstWhere(
          (Map<String, dynamic> item) => item['name'] == sample['case'],
        );
        final String text = entry['text'] as String;
        final List<int> position = (entry['position'] as List<dynamic>)
            .cast<int>();
        final CssCompletionList list = service.completion(
          text,
          Position(position[0], position[1]),
        );
        final List<CssCompletionItem> matching = <CssCompletionItem>[
          for (final CssCompletionItem item in list.items)
            if (item.label == sample['label']) item,
        ];
        expect(matching, isNotEmpty,
            reason: 'no item labelled ${sample['label']}');
        expectJsonEquals(
          completionDocumentationToJson(matching.first.documentation),
          sample['documentation'],
          reason: '${sample['case']}/${sample['label']} documentation',
        );
      });
    }
  });

  group('completion semantics beyond the reference samples', () {
    CssCompletionList complete(String text, int line, int column) {
      return service.completion(text, Position(line, column));
    }

    test('vendor-prefixed property sort text uses the x prefix', () {
      final CssCompletionList list = complete('a {\n  \n}\n', 2, 3);
      final CssCompletionItem vendor = list.items.firstWhere(
        (CssCompletionItem item) => item.label == '-webkit-transform',
      );
      final CssCompletionItem standard = list.items.firstWhere(
        (CssCompletionItem item) => item.label == 'transform',
      );
      expect(vendor.sortText, startsWith('x_'));
      expect(standard.sortText, startsWith('d_'));
    });

    test('property lookup for values is case-sensitive like upstream', () {
      // Upstream completion looks up `getFullPropertyName()` (text as written);
      // validation is case-insensitive instead.
      final CssCompletionList upper = complete(
        'a {\n  COLOR: \n}\n',
        2,
        10,
      );
      expect(upper.items, isEmpty);
      final CssCompletionList lower = complete(
        'a {\n  color: \n}\n',
        2,
        10,
      );
      expect(lower.items.length, greaterThan(100));
    });

    test('empty declaration block completes properties with a snippet', () {
      final CssCompletionList list = complete('a {  }', 1, 7);
      expect(list.items.length, cssPropertyEntries.length);
      final CssCompletionItem first = list.items.first;
      expect(first.textEdit!.newText, endsWith(r': $0;'));
      expect(first.kind, CssCompletionItemKind.property);
      expect(first.command?.command, 'editor.action.triggerSuggest');
    });

    test('property completion keeps upstream retrigger + snippet semantics', () {
      // Incomplete property at the end of the word: upstream appends `: ` and
      // `$0;` and asks the client to retrigger suggestions.
      final CssCompletionList list = complete('a {\n  col\n}\n', 2, 6);
      final CssCompletionItem item = list.items.first;
      expect(item.label, 'additive-symbols');
      expect(item.textEdit!.newText, r'additive-symbols: $0;');
      expect(item.command?.command, 'editor.action.triggerSuggest');
      expect(item.textEdit!.range.endColumn, 6);
    });

    test('property completion with an existing colon does not retrigger', () {
      // The property already has its colon: upstream inserts just the name (or
      // the name plus `$0;` when the caret is at the end of the property) and
      // never asks for a retrigger.
      final CssCompletionList inside = complete('a {\n  col: \n}\n', 2, 5);
      final CssCompletionItem insideItem = inside.items.first;
      expect(insideItem.label, 'additive-symbols');
      expect(insideItem.textEdit!.newText, 'additive-symbols');
      expect(insideItem.command, isNull);

      final CssCompletionList atEnd = complete('a {\n  col: \n}\n', 2, 6);
      final CssCompletionItem atEndItem = atEnd.items.first;
      expect(atEndItem.textEdit!.newText, r'additive-symbols$0;');
      expect(atEndItem.command, isNull);
      expect(atEndItem.textEdit!.range.endColumn, 6);
    });

    test('semicolon boundary produces no items right after a semicolon', () {
      final CssCompletionList list = complete('a { color: red; }', 1, 16);
      expect(list.items, isEmpty);
    });

    test('unknown property proposes values collected from the document', () {
      final CssCompletionList list = complete(
        'a {\n  foo: bar;\n  foo: \n}\n',
        3,
        8,
      );
      expect(list.items.map((CssCompletionItem item) => item.label),
          contains('bar'));
      expect(list.items.first.kind, CssCompletionItemKind.value);
    });

    test('vendor-prefixed value enum sort text is " x"', () {
      final CssCompletionList list = complete(
        'a {\n  display: \n}\n',
        2,
        13,
      );
      final Iterable<CssCompletionItem> vendor = list.items.where(
        (CssCompletionItem item) => item.label.startsWith('-'),
      );
      expect(vendor, isNotEmpty);
      for (final CssCompletionItem item in vendor) {
        expect(item.sortText, ' x');
      }
    });

    test('units carry the numeric prefix and mark the list incomplete', () {
      final CssCompletionList list = complete('a {\n  width: 10\n}\n', 2, 12);
      expect(list.isIncomplete, isTrue);
      final Iterable<CssCompletionItem> units = list.items.where(
        (CssCompletionItem item) => item.kind == CssCompletionItemKind.unit,
      );
      expect(units, isNotEmpty);
      for (final CssCompletionItem item in units) {
        expect(item.label, startsWith('10'));
        expect(item.textEdit!.newText, item.label);
      }
      expect(units.map((CssCompletionItem item) => item.label), contains('10px'));
    });

    test('empty value word makes the unit list incomplete', () {
      final CssCompletionList list = complete('a {\n  width: \n}\n', 2, 10);
      expect(list.isIncomplete, isTrue);
      final Iterable<CssCompletionItem> units = list.items.where(
        (CssCompletionItem item) => item.kind == CssCompletionItemKind.unit,
      );
      expect(units.map((CssCompletionItem item) => item.label),
          contains('0px'));
    });

    test('vendor-prefixed pseudo selectors use the x sort text', () {
      final CssCompletionList list = complete('a\n', 1, 2);
      final CssCompletionItem vendor = list.items.firstWhere(
        (CssCompletionItem item) => item.label == ':-moz-any()',
      );
      expect(vendor.sortText, 'x');
      expect(vendor.insertTextFormat, CssInsertTextFormat.snippet);
      expect(vendor.textEdit!.newText, r':-moz-any($1)');
    });

    test('functional pseudo class insert text is a snippet', () {
      final CssCompletionList list = complete('a\n', 1, 2);
      final CssCompletionItem item = list.items.firstWhere(
        (CssCompletionItem item) => item.label == ':nth-child()',
      );
      expect(item.kind, CssCompletionItemKind.function);
      expect(item.textEdit!.newText, r':nth-child($1)');
      expect(item.insertTextFormat, CssInsertTextFormat.snippet);
    });

    test('pseudo completion after a colon replaces the typed colon prefix', () {
      final CssCompletionList list = complete(':ho\n', 1, 4);
      final CssCompletionItem item = list.items.first;
      expect(item.textEdit!.range.startColumn, 1);
      expect(list.itemDefaults.editRange.startColumn, 2);
    });

    test('top-level completion provenance: at-directives then selectors', () {
      final CssCompletionList list = complete('', 1, 1);
      expect(list.items.length,
          cssAtDirectiveEntries.length +
              cssPseudoClassEntries.length +
              cssPseudoElementEntries.length +
              cssHtml5Tags.length +
              cssSvgElements.length);
      expect(list.items.first.label, '@charset');
      expect(list.items.first.kind, CssCompletionItemKind.keyword);
    });
  });

  group('CSS @import literal path semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return service.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    test('a cursor inside an @import string literal yields no items', () {
      // Upstream `isImportPathParent(Import)` -> `getCompletionForImportPath`
      // only calls completion participants; Monaco's CSS worker has none, so
      // the list is empty (there is no built-in file-path completion).
      for (final String marked in <String>[
        '@import "|";',
        '@import "fo|";',
        '@import "foo"|;',
        '@import "|',
        "@import '|';",
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items, isEmpty, reason: marked);
        expect(list.isIncomplete, isFalse, reason: marked);
      }
    });

    test('@import url(...) literals are participant-only upstream too', () {
      // `URILiteral` -> `getCompletionForUriLiteralValue`, also participant
      // only. The Dart AST keeps the prelude for navigation and adds the
      // literal as the innermost completion node.
      for (final String marked in <String>[
        '@import url("|");',
        '@import url(|);',
        '@import url("fol|");',
      ]) {
        expect(completeMarked(marked).items, isEmpty, reason: marked);
      }
    });

    test('a cursor outside the literal falls back to the top-level list', () {
      final int topLevelCount =
          cssAtDirectiveEntries.length +
          cssPseudoClassEntries.length +
          cssPseudoElementEntries.length +
          cssHtml5Tags.length +
          cssSvgElements.length;
      for (final String marked in <String>[
        '@import |;',
        '@import "a" |;',
        '@import "a" scr|;',
        '@import url("a") scr|;',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(labels(list).take(4), <String>[
          '@charset',
          '@counter-style',
          '@font-face',
          '@font-feature-values',
        ], reason: marked);
        expect(list.items, hasLength(topLevelCount), reason: marked);
      }
    });

    test('CSS @import parses only the first literal (no comma list)', () {
      // Upstream CSS `_parseImport` has no comma loop: the second string is
      // not an Import child, so a cursor there falls through to top-level.
      final CssCompletionList second = completeMarked('@import "a", "fo|";');
      expect(second.items.first.label, '@charset');
      expect(
        second.items,
        hasLength(
          cssAtDirectiveEntries.length +
              cssPseudoClassEntries.length +
              cssPseudoElementEntries.length +
              cssHtml5Tags.length +
              cssSvgElements.length,
        ),
      );

      // The first literal is still an empty import-path list.
      expect(completeMarked('@import "a"|;').items, isEmpty);
    });
  });
}
