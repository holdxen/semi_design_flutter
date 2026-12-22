// Upstream-derived tests for CSS custom-property completion
// (`vscode-css-languageservice@6.2.14` `cssCompletion.js`):
//
//   * `getVariableProposals` — `--name` symbols appended to every declaration
//     value as `var(--name)` items (`sortText: 'z'`, `kind: variable`/`color`,
//     plain documentation limited to 140 characters + `…`);
//   * `getVariableProposalsForCSSVarFunction` — first-argument `var()`
//     proposals: declared symbols in document order, then referenced-only
//     `--name` identifiers, with the current-word `textEdit` range and no
//     `sortText`;
//   * `getCompletionsForFunctionArgument` applicability: lower-case `var()`
//     only, first argument only, empty `var()` accepts the whole function
//     body, nested `var()` in a later outer argument still proposes.
//
// The reference cases (`var_*` in
// `reference/upstream_css_reference.json`, captured by
// `tools/capture_upstream.mjs`) cover the item-by-item oracle; the tests here
// pin cursor positions, ordering, documentation and the early-finalize
// behavior around the function node that the reference samples do not spell
// out.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  Position atOffset(String text, int offset) => Position(1, offset + 1);

  int afterLastVarOpen(String text) =>
      text.lastIndexOf('var(--') + 'var(--'.length;

  CssCompletionList completeAtOffset(String text, int offset) =>
      service.completion(text, atOffset(text, offset));

  CssCompletionItem item(CssCompletionList list, String label) =>
      list.items.firstWhere((CssCompletionItem item) => item.label == label);

  String? plainDocumentation(CssCompletionItem item) =>
      item.documentation == null || item.documentation!.isMarkdown
          ? null
          : item.documentation!.value;

  group('var() function-argument applicability', () {
    test('empty var() proposes declared variables anywhere in the function', () {
      final String text = 'a { --primary: red; color: var(); }';
      // Upstream function range is 27..32 (0-based); the empty Arguments list
      // triggers `getCompletionsForFunctionArgument(null, func)` for every
      // offset inside the function, including its name and closing `)`.
      final Map<int, List<int>> expectedRanges = <int, List<int>>{
        27: <int>[28, 28],
        28: <int>[28, 29],
        29: <int>[28, 30],
        30: <int>[28, 31],
        31: <int>[32, 32],
        32: <int>[33, 33],
      };
      for (final MapEntry<int, List<int>> entry in expectedRanges.entries) {
        final CssCompletionList list = completeAtOffset(text, entry.key);
        expect(list.isIncomplete, isFalse, reason: 'offset ${entry.key}');
        expect(list.items.map((CssCompletionItem i) => i.label),
            <String>['--primary'],
            reason: 'offset ${entry.key}');
        final CssCompletionItem variable = list.items.single;
        expect(variable.kind, CssCompletionItemKind.color);
        expect(variable.sortText, isNull);
        expect(variable.insertTextFormat, isNull);
        expect(variable.textEdit!.newText, '--primary');
        expect(
          variable.textEdit!.range,
          Range(1, entry.value[0], 1, entry.value[1]),
          reason: 'offset ${entry.key} textEdit range',
        );
        expect(plainDocumentation(variable), 'red');
      }
    });

    test('non-empty var() proposes only inside its first argument', () {
      final String text =
          'a { --primary: red; color: var(--primary, blue); }';
      // Upstream probe for offsets in the function:
      //   28..30 (inside "var") -> no items (args has children, arg == null);
      //   31..40 (after "(", first argument, up to the identifier end)
      //                         -> one item per offset;
      //   41..48 (comma, second argument, closing paren/semicolon)
      //                         -> no items.
      for (int offset = 28; offset <= 30; offset++) {
        expect(completeAtOffset(text, offset).items, isEmpty,
            reason: 'offset $offset inside the function name');
      }
      for (int offset = 31; offset <= 40; offset++) {
        final CssCompletionList list = completeAtOffset(text, offset);
        expect(list.items.map((CssCompletionItem i) => i.label),
            <String>['--primary'],
            reason: 'offset $offset in the first argument');
      }
      for (int offset = 41; offset <= 48; offset++) {
        expect(completeAtOffset(text, offset).items, isEmpty,
            reason: 'offset $offset after the first argument');
      }
    });

    test('whitespace before the comma is not part of the first argument', () {
      final String text =
          'a { --primary: red; color: var(--primary , blue); }';
      final int end = text.lastIndexOf('--primary') + '--primary'.length;
      expect(completeAtOffset(text, end).items, hasLength(1));
      expect(completeAtOffset(text, end + 1).items, isEmpty);
      expect(completeAtOffset(text, end + 2).items, isEmpty);
    });

    test('later var() arguments do not propose variables', () {
      final String text =
          'a { --primary: red; --secondary: blue; color: var(--primary, --sec); }';
      final int offset = text.lastIndexOf('--sec') + '--sec'.length;
      expect(completeAtOffset(text, offset).items, isEmpty);
    });

    test('a nested empty var() in a later outer argument still proposes', () {
      final String text =
          'a { --primary: red; color: var(--primary, var(--)); }';
      final CssCompletionList list =
          completeAtOffset(text, afterLastVarOpen(text));
      expect(list.items.map((CssCompletionItem i) => i.label),
          <String>['--primary']);
      expect(list.items.single.textEdit!.newText, '--primary');
    });

    test('the var() identifier is matched case-sensitively', () {
      final String text = 'a { --primary: red; color: VAR(--); }';
      final int offset = text.indexOf('VAR(--') + 'VAR(--'.length;
      expect(completeAtOffset(text, offset).items, isEmpty);
    });

    test('a non-var function inside the first argument short-circuits', () {
      const String firstArgument = 'a { --primary: red; color: var(rgb(), blue); }';
      final int firstOffset =
          firstArgument.indexOf('var(rgb(') + 'var(rgb('.length;
      expect(completeAtOffset(firstArgument, firstOffset).items, isEmpty);
      const String secondArgument =
          'a { --primary: red; color: var(--primary, rgb()); }';
      final int secondOffset =
          secondArgument.indexOf('var(--primary, rgb(') +
              'var(--primary, rgb('.length;
      expect(completeAtOffset(secondArgument, secondOffset).items, isEmpty);
    });

    test('var() without any custom property in the document is empty', () {
      final String text = 'a { color: var(--); }';
      expect(completeAtOffset(text, afterLastVarOpen(text)).items, isEmpty);
    });
  });

  group('var() proposal content and ordering', () {
    test('declared symbols are document-global, first declaration wins', () {
      final String text =
          'a { --b: blue; --a: red; --b: green; --c: var(--b); color: var(--); }';
      final CssCompletionList list =
          completeAtOffset(text, afterLastVarOpen(text));
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        <String>['--b', '--a', '--c'],
      );
      expect(plainDocumentation(item(list, '--b')), 'blue');
      expect(plainDocumentation(item(list, '--a')), 'red');
      expect(plainDocumentation(item(list, '--c')), 'var(--b)');
      expect(item(list, '--b').kind, CssCompletionItemKind.color);
      expect(item(list, '--a').kind, CssCompletionItemKind.color);
      expect(item(list, '--c').kind, CssCompletionItemKind.variable);
      final int start = text.lastIndexOf('var(--') + 'var('.length;
      for (final CssCompletionItem it in list.items) {
        expect(it.sortText, isNull);
        expect(it.textEdit!.newText, it.label);
        expect(it.textEdit!.range, Range(1, start + 1, 1, start + 3));
      }
    });

    test('referenced-only variables follow declared ones in document order',
        () {
      final String text =
          'a { color: var(--foo); --x: red; } b { color: var(--bar, var(--x)); } c { color: var(--); }';
      final CssCompletionList list =
          completeAtOffset(text, afterLastVarOpen(text));
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        <String>['--x', '--foo', '--bar'],
      );
      expect(plainDocumentation(item(list, '--x')), 'red');
      expect(item(list, '--x').kind, CssCompletionItemKind.color);
      for (final String name in <String>['--foo', '--bar']) {
        final CssCompletionItem referenced = item(list, name);
        expect(referenced.documentation, isNull, reason: name);
        expect(referenced.kind, CssCompletionItemKind.variable, reason: name);
        expect(referenced.sortText, isNull, reason: name);
        expect(referenced.textEdit!.newText, name, reason: name);
      }
    });

    test('proposals are not prefix-filtered server-side', () {
      final String text = 'a { --primary: red; color: var(--zzz); }';
      final int start = text.indexOf('var(') + 'var('.length;
      final int end = text.indexOf('--zzz') + '--zzz'.length;
      final CssCompletionList list = completeAtOffset(text, end);
      expect(list.items.map((CssCompletionItem i) => i.label),
          <String>['--primary']);
      final CssCompletionItem variable = list.items.single;
      expect(variable.textEdit!.newText, '--primary');
      expect(variable.textEdit!.range, Range(1, start + 1, 1, end + 1));
    });

    test('textEdit replaces the current word, not the whole argument', () {
      // Cursor inside "--pri" (a different word than the declared name).
      final String text = 'a { --primary: red; color: var(--primary); }';
      final int cursor = text.indexOf('--primary)') + '--pri'.length;
      final CssCompletionList list = completeAtOffset(text, cursor);
      expect(list.items.map((CssCompletionItem i) => i.label),
          <String>['--primary']);
      final CssCompletionItem variable = list.items.single;
      expect(variable.textEdit!.newText, '--primary');
      expect(variable.textEdit!.range,
          Range(1, text.indexOf('--primary)') + 1, 1, cursor + 1));
    });

    test('custom-property declaration values take part in var() proposals',
        () {
      final String text = 'a { --a: red; --b: var(--); }';
      final CssCompletionList list =
          completeAtOffset(text, afterLastVarOpen(text));
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        <String>['--a', '--b'],
      );
      expect(plainDocumentation(item(list, '--a')), 'red');
      expect(plainDocumentation(item(list, '--b')), 'var(--)');
      expect(item(list, '--b').kind, CssCompletionItemKind.variable);
    });
  });

  group('declaration-value variable proposals', () {
    test('variables are appended after value proposals as var(--name)', () {
      final String text = 'a { --primary: red; color: red; }';
      final int valueStart = text.indexOf('color: ') + 'color: '.length;
      final int valueEnd = valueStart + 'red'.length;
      final CssCompletionList list =
          completeAtOffset(text, valueEnd);
      expect(list.items.last.label, '--primary');
      final CssCompletionItem variable = list.items.last;
      expect(variable.kind, CssCompletionItemKind.color);
      expect(variable.sortText, 'z');
      expect(variable.insertTextFormat, isNull);
      expect(variable.textEdit!.newText, 'var(--primary)');
      expect(variable.textEdit!.range,
          Range(1, valueStart + 1, 1, valueEnd + 1));
      expect(plainDocumentation(variable), 'red');
    });

    test('an empty value uses the collapsed editRange', () {
      final String text = 'a { --primary: red; color: ; }';
      final int cursor = text.indexOf('color: ') + 'color: '.length;
      final CssCompletionList list = completeAtOffset(text, cursor);
      expect(list.isIncomplete, isTrue);
      expect(list.items.last.label, '--primary');
      final CssCompletionItem variable = list.items.last;
      expect(variable.sortText, 'z');
      expect(variable.textEdit!.newText, 'var(--primary)');
      expect(variable.textEdit!.range, Range(1, cursor + 1, 1, cursor + 1));
    });

    test('no custom properties means no variable items', () {
      final String text = 'a { color: ; }';
      final CssCompletionList list =
          completeAtOffset(text, text.indexOf('color: ') + 'color: '.length);
      expect(list.items.where((CssCompletionItem i) => i.sortText == 'z'),
          isEmpty);
    });

    test('a custom-property declaration value proposes variables too', () {
      // The declaration being typed (--pri) is itself a variable symbol with
      // empty documentation.
      final String text = 'a { --primary: red; --pri: }';
      final CssCompletionList list =
          completeAtOffset(text, text.indexOf('--pri: ') + '--pri: '.length);
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        <String>['--primary', '--pri'],
      );
      expect(item(list, '--primary').textEdit!.newText, 'var(--primary)');
      expect(item(list, '--primary').sortText, 'z');
      expect(item(list, '--pri').textEdit!.newText, 'var(--pri)');
      expect(item(list, '--pri').sortText, 'z');
      expect(plainDocumentation(item(list, '--pri')), '');
      expect(item(list, '--pri').documentation, isNotNull);
    });

    test('documentation is limited at 140 code units with an ellipsis', () {
      final Map<int, String> expected = <int, String>{
        139: 'a' * 139,
        140: '${'a' * 140}\u2026',
        141: '${'a' * 140}\u2026',
      };
      for (final MapEntry<int, String> entry in expected.entries) {
        final String text =
            'a { --long: ${'a' * entry.key}; color: var(--); }';
        final CssCompletionList list =
            completeAtOffset(text, afterLastVarOpen(text));
        expect(list.items.single.label, '--long');
        expect(plainDocumentation(list.items.single), entry.value,
            reason: 'value length ${entry.key}');
        expect(list.items.single.kind, CssCompletionItemKind.variable);
      }
    });

    test('color kind follows isColorString, case-insensitively', () {
      final String text =
          'a { --t: transparent; --c: currentColor; --h: #FFF; --n: RED; --r: rgb(1, 2, 3); color: var(--); }';
      final CssCompletionList list =
          completeAtOffset(text, afterLastVarOpen(text));
      for (final String name in <String>['--t', '--c', '--h', '--n']) {
        expect(item(list, name).kind, CssCompletionItemKind.color,
            reason: name);
      }
      expect(item(list, '--r').kind, CssCompletionItemKind.variable);
      expect(plainDocumentation(item(list, '--r')), 'rgb(1, 2, 3)');
    });
  });

  group('property-name position', () {
    test('a --name declaration name only gets the regular property list', () {
      final CssCompletionList list = service.completion(
        'a { --primary: red; --pri }',
        const Position(1, 26),
      );
      final Map<String, dynamic> propertyCase = referenceCompletionCases()
          .firstWhere(
              (Map<String, dynamic> entry) => entry['name'] == 'property_prefix');
      final List<dynamic> expectedItems =
          propertyCase['items'] as List<dynamic>;
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        expectedItems.map((dynamic i) => (i as Map<String, dynamic>)['label']),
      );
      expect(
        list.items.every(
            (CssCompletionItem i) => i.kind == CssCompletionItemKind.property),
        isTrue,
      );
      expect(
        list.items.where((CssCompletionItem i) => i.label.startsWith('--')),
        isEmpty,
      );
      expect(list.items.where((CssCompletionItem i) => i.sortText == 'z'),
          isEmpty);
    });
  });
}
