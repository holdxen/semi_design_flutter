// Upstream-derived tests for CSS `@supports` condition completion and the
// (absent) `@media` media-feature completion in
// `vscode-css-languageservice@6.2.14` (`cssCompletion.js`):
//
//   * `doComplete` dispatch for `Supports` / `SupportsCondition` nodes
//     (`getCompletionsForSupports` L909, `getCompletionsForSupportsCondition`
//     L889, `getCompletionsForStylesheet` L644);
//   * condition declarations complete properties before/at the colon and
//     values after it; a parenthesized group without a declaration (or after
//     the declaration node's end) proposes properties with a null declaration;
//     `and`/`or` chains and `not` recursion, including upstream's quirk that
//     nested parenthesized conditions are parsed but not attached as children
//     (so `((display: |))` still proposes the property list);
//   * condition declarations participate in the document-wide symbol/value /
//     color collectors (custom-property symbols, `collectValues`,
//     `ColorValueCollector`) even though they live in the prelude;
//   * media features: upstream 6.2.14 has no `getCompletionsForMediaFeature`;
//     every offset inside an `@media` prelude (`@media (|)`, `@media (min-|)`,
//     `@media screen and (|)`, feature values, range syntax) falls through to
//     the top-level at-rule/selector list, while `@media` bodies complete
//     declarations normally and a nested `@media` in an enclosing block is
//     empty.
//
// `supports_*`/`media_*` cases in `reference/upstream_css_reference.json`
// (captured by `tools/capture_upstream.mjs`) are the item-by-item oracle; the
// tests here pin further offsets, item details and collector interactions the
// reference samples do not spell out.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  final CssLanguageService service = CssLanguageService();

  /// Completes at the `|` caret marker (removed from the document text).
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

  String? plainDocumentation(CssCompletionItem item) =>
      item.documentation == null || item.documentation!.isMarkdown
      ? null
      : item.documentation!.value;

  group('@supports condition completion', () {
    test('empty ( ... ) proposes properties with a null declaration', () {
      final CssCompletionList list = completeMarked('@supports (|) {}');
      expect(list.items.length, cssPropertyEntries.length);
      expect(list.isIncomplete, isFalse);
      final CssCompletionItem first = list.items.first;
      expect(first.label, 'additive-symbols');
      expect(first.kind, CssCompletionItemKind.property);
      expect(first.textEdit!.newText, r'additive-symbols: $0;');
      expect(first.textEdit!.range, Range(1, 12, 1, 12));
      expect(first.insertTextFormat, CssInsertTextFormat.snippet);
      expect(first.command?.command, 'editor.action.triggerSuggest');
    });

    test('property prefix inside ( ... ) replaces the typed word', () {
      final CssCompletionList list = completeMarked('@supports (dis|) {}');
      expect(list.items.length, cssPropertyEntries.length);
      final CssCompletionItem first = list.items.first;
      expect(first.textEdit!.range, Range(1, 12, 1, 15));
      expect(first.textEdit!.newText, r'additive-symbols: $0;');
      expect(first.command?.command, 'editor.action.triggerSuggest');
    });

    test(
      'a declaration child switches to value completion after the colon',
      () {
        final CssCompletionList empty = completeMarked(
          '@supports (display: |) {}',
        );
        expect(empty.items.length, 53);
        expect(empty.isIncomplete, isTrue);
        expect(empty.items.first.label, 'block');
        expect(empty.items.first.kind, CssCompletionItemKind.value);
        expect(empty.items.first.textEdit!.range, Range(1, 21, 1, 21));

        final CssCompletionList prefix = completeMarked(
          '@supports (display: gr|) {}',
        );
        expect(prefix.items.length, 53);
        expect(prefix.isIncomplete, isFalse);
        expect(prefix.items.first.textEdit!.range, Range(1, 21, 1, 23));

        final CssCompletionList noSpace = completeMarked(
          '@supports (display:| ) {}',
        );
        expect(noSpace.items.length, 53);
        expect(noSpace.isIncomplete, isTrue);

        final CssCompletionList fullWord = completeMarked(
          '@supports (display: grid|) {}',
        );
        expect(fullWord.items.length, 53);
        expect(fullWord.isIncomplete, isFalse);

        // A width declaration uses the regular unit/restriction proposals
        // with the numeric word as insert prefix (54 = enums + keywords +
        // functions + units + CSS-wide keywords).
        final CssCompletionList widthEmpty = completeMarked(
          '@supports (width: |) {}',
        );
        expect(widthEmpty.items.length, 54);
        expect(widthEmpty.isIncomplete, isTrue);
        expect(widthEmpty.items.first.label, 'auto');
        expect(labels(widthEmpty).sublist(52), <String>['0%', '0fr']);

        final CssCompletionList widthPrefix = completeMarked(
          '@supports (width: 10|) {}',
        );
        expect(widthPrefix.items.length, 54);
        expect(widthPrefix.isIncomplete, isTrue);
        expect(labels(widthPrefix).sublist(52), <String>['10%', '10fr']);

        final CssCompletionList widthUnitPrefix = completeMarked(
          '@supports (width: 10p|) {}',
        );
        expect(widthUnitPrefix.items.length, 54);
        expect(widthUnitPrefix.isIncomplete, isFalse);
        expect(labels(widthUnitPrefix).sublist(52), <String>['10%', '10fr']);
      },
    );

    test('and / or chains and not negation recurse into each operand', () {
      final CssCompletionList andEmpty = completeMarked(
        '@supports (display: grid) and (|) {}',
      );
      expect(andEmpty.items.length, cssPropertyEntries.length);
      expect(andEmpty.items.first.label, 'additive-symbols');
      expect(andEmpty.items.first.textEdit!.newText, r'additive-symbols: $0;');

      final CssCompletionList andValue = completeMarked(
        '@supports (display: grid) and (display: |) {}',
      );
      expect(andValue.items.length, 53);
      expect(andValue.isIncomplete, isTrue);

      // A third operand still gets the condition's operand handling.
      final CssCompletionList thirdOperand = completeMarked(
        '@supports (display: grid) or (color: |) {}',
      );
      expect(thirdOperand.items.length, 175);
      expect(thirdOperand.items.first.kind, CssCompletionItemKind.color);

      final CssCompletionList trailingOperand = completeMarked(
        '@supports (display: grid) and (|) and (color: red) {}',
      );
      expect(trailingOperand.items.length, cssPropertyEntries.length);

      final CssCompletionList notEmpty = completeMarked('@supports not (|) {}');
      expect(notEmpty.items.length, cssPropertyEntries.length);
      expect(notEmpty.items.first.label, 'additive-symbols');

      final CssCompletionList notValue = completeMarked(
        '@supports not (display: |) {}',
      );
      expect(notValue.items.length, 53);

      // Upstream only accepts `supports_condition_in_parens` after `and`, so
      // `and not (...)` yields no items rather than recursing.
      expect(
        completeMarked('@supports (display: grid) and not (|) {}').items,
        isEmpty,
      );
    });

    test(
      'nested parenthesized conditions are parsed but not attached (quirk)',
      () {
        // Upstream `_parseSupportsConditionInParens` parses the inner
        // condition without adding it as a child, so the outer group has no
        // declaration child and proposes the property list.
        expect(
          completeMarked('@supports ((display: |)) {}').items.length,
          cssPropertyEntries.length,
        );
        expect(
          completeMarked('@supports ((|)) {}').items.length,
          cssPropertyEntries.length,
        );
        expect(
          completeMarked('@supports ((display: grid) and (color: |)) {}')
              .items
              .length,
          cssPropertyEntries.length,
        );
        expect(
          completeMarked('@supports (display: grid) and (not (color: |)) {}')
              .items
              .length,
          cssPropertyEntries.length,
        );
        // The first operand is still a normal attached condition, so a value
        // cursor there completes the declaration value.
        expect(
          completeMarked('@supports (display: |) and (color: red) {}')
              .items
              .length,
          53,
        );
      },
    );

    test('selector() general-enclosed groups propose nothing', () {
      expect(completeMarked('@supports selector(|) {}').items, isEmpty);
      expect(completeMarked('@supports selector(h1|) {}').items, isEmpty);
    });

    test('unknown property in a condition collects values from conditions', () {
      final CssCompletionList list = completeMarked(
        '@supports (foo: red) {} @supports (foo: |) {}',
      );
      expect(labels(list), <String>['red']);
      expect(list.items.single.kind, CssCompletionItemKind.value);
      expect(list.items.single.textEdit!.newText, 'red');
    });

    test('custom properties declared in conditions are document-global', () {
      final CssCompletionList list = completeMarked(
        '@supports (--x: red) {} a { color: var(--|); }',
      );
      final CssCompletionItem variable = list.items.single;
      expect(variable.label, '--x');
      expect(variable.kind, CssCompletionItemKind.color);
      expect(variable.textEdit!.newText, '--x');
      expect(variable.textEdit!.range, Range(1, 40, 1, 42));
      expect(variable.sortText, isNull);
      expect(plainDocumentation(variable), 'red');
    });

    test('condition declaration values are visible to var() proposals', () {
      final CssCompletionList withDecl = completeMarked(
        'a { --x: red; } @supports (color: var(--|)) {}',
      );
      final CssCompletionItem variable = withDecl.items.single;
      expect(variable.label, '--x');
      expect(variable.kind, CssCompletionItemKind.color);
      expect(variable.textEdit!.newText, '--x');
      expect(variable.textEdit!.range, Range(1, 39, 1, 41));
      expect(plainDocumentation(variable), 'red');

      // No declaration anywhere: the nested var() still yields no proposals.
      expect(completeMarked('@supports (color: var(--|)) {}').items, isEmpty);
    });

    test('condition declarations feed the color value collector', () {
      final CssCompletionList base = completeMarked('a { color: | }');
      expect(base.items.length, 175);

      final CssCompletionList hex = completeMarked(
        '@supports (color: #abc) {} a { color: | }',
      );
      expect(hex.items.length, base.items.length + 1);
      // Collected colors follow the named colors/color keywords (150 items)
      // and precede the color functions (`rgb`, `rgba`, ...).
      expect(labels(hex)[150], '#abc');
      expect(hex.items[150].kind, CssCompletionItemKind.color);
      expect(labels(hex)[151], 'rgb');

      final CssCompletionList rgb = completeMarked(
        '@supports (color: rgb(1, 2, 3)) {} a { color: | }',
      );
      expect(rgb.items.length, base.items.length + 1);
      expect(labels(rgb)[150], 'rgb(1, 2, 3)');
      expect(rgb.items[150].kind, CssCompletionItemKind.color);
    });

    test('malformed unclosed conditions resync to the last declaration', () {
      // Upstream `_parseSupportsConditionInParens` resyncs to the next `)` or
      // EOF when the closing parenthesis is missing, so the following braces
      // are not parsed as the at-rule block and the cursor still routes
      // through the last declaration child.
      expect(completeMarked('@supports (display: | { }').items.length, 53);
      expect(
        completeMarked('@supports (| { }').items.length,
        cssPropertyEntries.length,
      );
      expect(
        completeMarked('@supports (display: grid { a { color: | } }')
            .items
            .length,
        53,
      );
      expect(completeMarked('@supports not (display: |').items.length, 53);
    });

    test('support condition declarations take precedence over the body', () {
      // The first cursor is inside the condition, the second inside a rule
      // in the body; both complete independently.
      final CssCompletionList condition = completeMarked(
        '@supports (display: |) {} a { color: | }',
      );
      expect(condition.items.length, 53);
      expect(condition.items.first.label, 'block');

      final CssCompletionList body = completeMarked(
        '@supports (display: grid) { a { color: | } }',
      );
      expect(body.items.length, 175);
      expect(body.items.first.kind, CssCompletionItemKind.color);

      final CssCompletionList emptyBody = completeMarked(
        '@supports (display: grid) { | }',
      );
      expect(emptyBody.items.length, cssPropertyEntries.length);
    });

    test('boundaries around the condition and the block', () {
      // A space after the closed condition leaves the offset before the
      // block's `{`: upstream still routes through the condition and the last
      // declaration child, so display values are proposed.
      expect(completeMarked('@supports (display: grid) | {}').items.length, 53);
      expect(completeMarked('@supports (display: grid)| {}').items.length, 53);
      expect(
        completeMarked('@supports not (display: grid) | {}').items.length,
        53,
      );
      // At the block's `{` the declarations node handles the offset
      // (`offset === declarations.offset`) and the supports handler sees the
      // block child, so the list is empty.
      expect(completeMarked('@supports (display: grid) |{}').items, isEmpty);
      expect(completeMarked('@supports (display: grid)|{}').items, isEmpty);
      // An unclosed condition at EOF still completes the declaration value.
      final CssCompletionList unclosed = completeMarked(
        '@supports (display: gr|',
      );
      expect(unclosed.items.length, 53);
      expect(unclosed.isIncomplete, isFalse);
    });

    test('conditions inside enclosing at-rule blocks', () {
      final CssCompletionList inMedia = completeMarked(
        '@media screen { @supports (|) {} }',
      );
      expect(inMedia.items.length, cssPropertyEntries.length);

      final CssCompletionList inMediaValue = completeMarked(
        '@media screen { @supports (display: |) {} }',
      );
      expect(inMediaValue.items.length, 53);
      expect(inMediaValue.isIncomplete, isTrue);

      final CssCompletionList inSupportsBlock = completeMarked(
        '@supports (display: grid) { @supports (|) {} }',
      );
      expect(inSupportsBlock.items.length, cssPropertyEntries.length);
    });
  });

  group('@media preludes have no media-feature completion upstream 6.2.14', () {
    test('top-level list is the fallback for every prelude position', () {
      final CssCompletionList topLevel = service.completion(
        '',
        const Position(1, 1),
      );
      final List<String> topLevelLabels = labels(topLevel);
      expect(topLevelLabels.length, 374);
      expect(topLevelLabels.first, '@charset');
      expect(topLevelLabels, contains('@media'));

      final Map<String, Range> expectedRanges = <String, Range>{
        '@media (|) {}': Range(1, 9, 1, 9),
        '@media (min-|) {}': Range(1, 9, 1, 13),
        '@media screen and (|) {}': Range(1, 20, 1, 20),
        '@media screen and (min-|) {}': Range(1, 20, 1, 24),
        '@media screen and (width|) {}': Range(1, 20, 1, 25),
        '@media (min-width: |) {}': Range(1, 20, 1, 20),
        '@media (orientation: |) {}': Range(1, 22, 1, 22),
        '@media (width >= |) {}': Range(1, 18, 1, 18),
        '@media (color) or (|) {}': Range(1, 20, 1, 20),
        '@media not (|) {}': Range(1, 13, 1, 13),
        '@media screen, (|) {}': Range(1, 17, 1, 17),
      };
      final Set<String> mediaFeatureLabels = <String>{
        'min-width',
        'max-width',
        'orientation',
        'aspect-ratio',
        'prefers-color-scheme',
        'resolution',
        'hover',
        'pointer',
      };
      for (final MapEntry<String, Range> entry in expectedRanges.entries) {
        final CssCompletionList list = completeMarked(entry.key);
        expect(list.items.length, topLevelLabels.length, reason: entry.key);
        expect(list.isIncomplete, isFalse, reason: entry.key);
        expect(labels(list), topLevelLabels, reason: entry.key);
        expect(
          labels(list).any(mediaFeatureLabels.contains),
          isFalse,
          reason: '${entry.key} proposed a media feature',
        );
        final CssCompletionItem first = list.items.first;
        expect(first.kind, CssCompletionItemKind.keyword, reason: entry.key);
        expect(first.textEdit!.newText, '@charset', reason: entry.key);
        expect(first.textEdit!.range, entry.value, reason: entry.key);
      }
    });

    test('feature values and range syntax do not propose value enums', () {
      for (final String marked in <String>[
        '@media (min-width: |) {}',
        '@media (color: |) {}',
        '@media (width: 10|) {}',
        '@media (width >= |) {}',
        '@media screen and (color: |) {}',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items.length, 374, reason: marked);
        // No declaration-value enums (e.g. display's `block`) leak in.
        expect(labels(list), isNot(contains('block')), reason: marked);
        expect(labels(list).first, '@charset', reason: marked);
      }
    });

    test('media bodies still complete declarations and rules normally', () {
      final CssCompletionList emptyBody = completeMarked('@media screen { | }');
      expect(emptyBody.items.length, cssPropertyEntries.length);
      expect(emptyBody.items.first.kind, CssCompletionItemKind.property);

      final CssCompletionList displayValue = completeMarked(
        '@media screen { a { display: | } }',
      );
      expect(displayValue.items.length, 53);
      expect(displayValue.isIncomplete, isTrue);

      final CssCompletionList mediaFeatureValue = completeMarked(
        '@media (min-width: 10px) { a { display: | } }',
      );
      expect(mediaFeatureValue.items.length, 53);

      final CssCompletionList colorValue = completeMarked(
        '@media screen { a { color: | } }',
      );
      expect(colorValue.items.length, 175);
      expect(colorValue.items.first.kind, CssCompletionItemKind.color);
    });

    test('a cursor inside the query is independent from the body', () {
      final CssCompletionList query = completeMarked(
        '@media (|) { a { color: | } }',
      );
      expect(query.items.length, 374);
      expect(query.items.first.label, '@charset');

      final CssCompletionList body = completeMarked(
        '@media () { a { color: | } }',
      );
      expect(body.items.length, 175);
      expect(body.items.first.kind, CssCompletionItemKind.color);
    });

    test('nested @media comma-separated queries also fall through', () {
      expect(completeMarked('@media screen and (|) { }').items.length, 374);
      expect(
        completeMarked('@media (min-width: 10px) and (|) {}').items.length,
        374,
      );
    });

    test('a nested @media inside an enclosing block produces no items', () {
      expect(completeMarked('@media screen { @media (|) {} }').items, isEmpty);
      expect(
        completeMarked('@supports (display: grid) { @media (|) {} }').items,
        isEmpty,
      );
      // The enclosing block's declarations handler finalizes empty at the
      // nested at-rule, unlike a top-level @media which reaches the
      // stylesheet and proposes the top-level list.
      expect(
        completeMarked('@media screen { @media (min-|) {} }').items,
        isEmpty,
      );
    });
  });
}
