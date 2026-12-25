// Wave154 SCSS `@content(...)` inside-argument completion tests.
//
// Upstream `doComplete` walks into the `@content(...)` argument subtree even
// though the port keeps the `FunctionArgument` nodes in
// `CssAtRule.colorOnlyChildren` (no inline children, so selection ranges and
// document colors keep the captured shape). Completion now visits that
// subtree explicitly; the non-throwing offsets propose exactly what upstream
// proposes:
//
//   * `#{...}` interpolation inside an argument: offsets at/after
//     `interpolation.start + 2` propose the in-scope `$variables` (kind
//     `variable`, sortText `z`, documentation = value); the `{` position is
//     empty and the `#` start stays in the wave151
//     `func.getIdentifier is not a function` throw zone;
//   * the first argument of a nested `var()` inside `@content(...)` proposes
//     the declared custom properties with `var()`'s replace ranges and
//     documentation/kind (color for a color value);
//   * non-`var` functions (`rgb`, `calc`) inside `@content(...)` still
//     propose nothing; empty slots and offsets after `)` / on `;` stay empty.
//
// Every expectation below was captured from
// `vscode-css-languageservice@6.2.14` `getSCSSLanguageService.doComplete`
// (default Monaco completion settings) at the listed 1-based positions.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

CssCompletionList _complete(
  String text,
  int line,
  int column, {
  String language = 'scss',
}) {
  final CssLanguageService service = CssLanguageService(languageId: language);
  return service.completion(
    text,
    Position(line, column),
    parsed: service.parse(text),
  );
}

List<String> _labels(CssCompletionList list) => <String>[
  for (final CssCompletionItem item in list.items) item.label,
];

CssCompletionItem _item(CssCompletionList list, String label) {
  return list.items.firstWhere((CssCompletionItem i) => i.label == label);
}

void main() {
  group('wave154 @content argument var() custom property completion', () {
    const String text =
        '.x { --a: red; }\n@mixin foo { @content(var(--a)); }\n';

    test('first var() argument proposes declared custom properties', () {
      // Cursor on the three characters of `--a`, plus the closing `)` of
      // `var(--a)`: upstream `getCompletionsForFunctionArgument` treats the
      // whole first argument range as the proposal zone.
      for (final int column in <int>[27, 28, 29, 30]) {
        final CssCompletionList list = _complete(text, 2, column);
        expect(list.isIncomplete, isFalse, reason: '2:$column');
        expect(_labels(list), <String>['--a'], reason: '2:$column');
        final CssCompletionItem item = list.items.single;
        expect(item.kind, CssCompletionItemKind.color, reason: '2:$column');
        expect(item.documentation?.value, 'red', reason: '2:$column');
        expect(item.sortText, isNull, reason: '2:$column');
        expect(rangeList(item.textEdit!.range), <int>[
          2,
          27,
          2,
          column,
        ], reason: '2:$column');
        expect(rangeList(list.itemDefaults.editRange), <int>[
          2,
          27,
          2,
          column,
        ], reason: '2:$column');
      }
    });

    test('opening paren and offsets after var() propose nothing', () {
      // At the `(` of `var(` upstream reaches the Function node and produces
      // no items (`arg` is not a FunctionArgument and the first argument
      // child is not null); after `)` the cursor is past the function.
      final CssCompletionList atParen = _complete(text, 2, 26);
      expect(atParen.items, isEmpty);
      expect(atParen.itemDefaults.editRange, Range(2, 23, 2, 26));
      final CssCompletionList afterClose = _complete(text, 2, 31);
      expect(afterClose.items, isEmpty);
      expect(afterClose.itemDefaults.editRange, Range(2, 31, 2, 31));
    });
  });

  group('wave154 @content argument interpolation variable completion', () {
    const String text = '\$v: 1; \$w: 2;\n@mixin foo { @content(#{\$v}); }\n';

    test('positions past the interpolation opener propose variables', () {
      // `2:25`..`2:28` are the `$`, `v`, `}` and `)` offsets of the complete
      // argument. Upstream `getCompletionsForInterpolation` proposes the
      // variables for `offset >= interpolation.offset + 2`; the replace
      // range follows the current word (`$v`, `$v}`, ...), except at the `)`
      // which is outside the interpolation word and gets a zero-width range.
      for (final List<int> entry in <List<int>>[
        <int>[25, 25, 25, 25],
        <int>[26, 25, 26, 26],
        <int>[27, 25, 27, 27],
        <int>[28, 28, 28, 28],
      ]) {
        final CssCompletionList list = _complete(text, 2, entry[0]);
        expect(list.isIncomplete, isFalse, reason: '2:${entry[0]}');
        expect(_labels(list), <String>['\$v', '\$w'], reason: '2:${entry[0]}');
        expect(rangeList(list.itemDefaults.editRange), <int>[
          2,
          entry[1],
          2,
          entry[2],
        ], reason: '2:${entry[0]}');
        final CssCompletionItem first = _item(list, '\$v');
        final CssCompletionItem second = _item(list, '\$w');
        expect(first.kind, CssCompletionItemKind.variable);
        expect(second.kind, CssCompletionItemKind.variable);
        expect(first.sortText, 'z');
        expect(first.documentation?.value, '1');
        expect(second.documentation?.value, '2');
        expect(rangeList(first.textEdit!.range), <int>[
          2,
          entry[1],
          2,
          entry[2],
        ], reason: '2:${entry[0]}');
      }
    });

    test('the interpolation `{` offset completes nothing', () {
      // At `{` (`offset = interpolation.offset + 1`) the Interpolation
      // handler's `offset >= node.offset + 2` guard fails; the walk then
      // returns because `offset > node.offset`.
      final CssCompletionList list = _complete(text, 2, 24);
      expect(list.items, isEmpty);
      expect(list.itemDefaults.editRange, Range(2, 23, 2, 24));
    });

    test('the `#` start, `;` and after-argument offsets stay empty/throw', () {
      // `2:23` is the interpolation's `#` (offset == node.offset): the walk
      // continues to the argument Expression and reproduces the wave151
      // upstream TypeError.
      expect(
        () => _complete(text, 2, 23),
        throwsA(
          isA<CssCompletionException>().having(
            (CssCompletionException e) => e.message,
            'message',
            'func.getIdentifier is not a function',
          ),
        ),
      );
      // `;` after the call is outside the argument nodes.
      final CssCompletionList atSemicolon = _complete(text, 2, 29);
      expect(atSemicolon.items, isEmpty);
      expect(atSemicolon.itemDefaults.editRange, Range(2, 29, 2, 29));
    });
  });

  group('wave154 @content argument completion after a mixin parameter', () {
    const String text =
        '\$v: 1; \$w: 2;\n@mixin foo(\$x) { @content(\$x, #{\$v}); }\n';

    test('mixin parameter shadows outer variables in the interpolation', () {
      for (final List<int> entry in <List<int>>[
        <int>[33, 33, 33],
        <int>[34, 33, 34],
        <int>[35, 33, 35],
        <int>[36, 36, 36],
      ]) {
        final CssCompletionList list = _complete(text, 2, entry[0]);
        expect(_labels(list), <String>[
          '\$x',
          '\$v',
          '\$w',
        ], reason: '2:${entry[0]}');
        expect(rangeList(list.itemDefaults.editRange), <int>[
          2,
          entry[1],
          2,
          entry[2],
        ], reason: '2:${entry[0]}');
        expect(_item(list, '\$x').detail, "argument from 'foo'");
        expect(_item(list, '\$v').documentation?.value, '1');
        expect(_item(list, '\$w').documentation?.value, '2');
      }
    });

    test('whitespace after the comma and the closing paren stay empty', () {
      for (final List<int> entry in <List<int>>[
        <int>[32, 2, 31, 2, 32],
        <int>[37, 2, 37, 2, 37],
        <int>[38, 2, 37, 2, 38],
      ]) {
        final CssCompletionList list = _complete(text, 2, entry[0]);
        expect(list.items, isEmpty, reason: '2:${entry[0]}');
        expect(
          rangeList(list.itemDefaults.editRange),
          entry.sublist(1),
          reason: '2:${entry[0]}',
        );
      }
    });
  });

  group(
    'wave154 referenced custom properties from SCSS selector identifiers',
    () {
      test(
        'a top-level `--name: value` RuleSet selector is referenced-only',
        () {
          // Upstream parses a top-level SCSS `--a: red;` as a RuleSet (not a
          // declaration), so there is no custom-property symbol for it; its
          // ElementName/Identifier still has `isCustomProperty`, and upstream's
          // `VariableCollector` collects it as a referenced-only `--name`.
          const String text = '--a: red;\n.a { color: var(--a); }\n';
          final CssCompletionList list = _complete(text, 2, 17);
          expect(list.isIncomplete, isFalse);
          expect(_labels(list), <String>['--a']);
          final CssCompletionItem item = list.items.single;
          expect(item.kind, CssCompletionItemKind.variable);
          expect(item.documentation, isNull);
          expect(item.sortText, isNull);
          expect(rangeList(item.textEdit!.range), <int>[2, 17, 2, 17]);
          expect(rangeList(list.itemDefaults.editRange), <int>[2, 17, 2, 17]);
        },
      );

      test('scoped rule selectors do not become custom property proposals', () {
        // `.a { --b: red; }` is a declaration (documented); `.a { .--c {} }`
        // would be a class name `--c` (Invalid in CSS selectors) — the
        // referenced scan only fires for identifiers that actually start with
        // `--`. A plain `--foo` outside `var()` stays unaffected here.
        const String text = '--a: red;\n.a { color: var(--); }\n';
        final CssCompletionList list = _complete(text, 2, 17);
        expect(_labels(list), <String>['--a']);
      });
    },
  );

  group('wave154 SCSS @at-root stylesheet fallback completion', () {
    // Upstream's SCSS `@at-root` is a RuleSet, so when it is the last
    // Stylesheet child before the cursor, `getCompletionsForStylesheet` →
    // `getCompletionsForRuleSet` applies. After a closed body the top-level
    // list is proposed (incl. the at-root selector classes); an invalid
    // multi-condition header has no declarations, so selector completion is
    // proposed at EOF and inside the resynced header.
    test('EOF after a valid at-root body proposes the top-level list', () {
      final CssCompletionList comma = _complete(
        '@at-root .a, .b { color: red; }\n',
        2,
        1,
      );
      expect(comma.items, hasLength(398));
      expect(comma.itemDefaults.editRange, Range(2, 1, 2, 1));
      expect(_labels(comma).take(6), <String>[
        '@extend',
        '@at-root',
        '@debug',
        '@warn',
        '@error',
        '@if',
      ]);
      expect(_labels(comma), contains('.a'));
      expect(_labels(comma), contains('.b'));

      final CssCompletionList query = _complete(
        '@at-root (without: media) { .b { color: red; } }\n',
        2,
        1,
      );
      expect(query.items, hasLength(397));
      expect(_labels(query), contains('.b'));
      expect(_labels(query), isNot(contains('.a')));

      final CssCompletionList bare = _complete(
        '@at-root {\n .a { color: red; }\n}\n',
        4,
        1,
      );
      expect(bare.items, hasLength(397));
      expect(_labels(bare), contains('.a'));
    });

    test('EOF after an invalid multi-condition at-root proposes selectors', () {
      for (final String text in <String>[
        '@at-root (without: media, supports) { .a { color: red; } }\n',
        '@at-root (with: rule) and (without: media) { .a { color: red; } }\n',
      ]) {
        final CssCompletionList list = _complete(text, 2, 1);
        expect(list.items, hasLength(364), reason: text);
        expect(list.itemDefaults.editRange, Range(2, 1, 2, 1), reason: text);
        expect(_labels(list).take(6), <String>[
          'selector-nest',
          'selector-append',
          'selector-extend',
          'selector-replace',
          'selector-unify',
          'is-superselector',
        ], reason: text);
        expect(
          list.items.first.kind,
          CssCompletionItemKind.function,
          reason: text,
        );
        expect(_labels(list), isNot(contains('.a')), reason: text);
      }
    });

    test('invalid multi-condition headers complete selectors at their tokens', () {
      const String comma =
          '@at-root (without: media, supports) { .a { color: red; } }\n';
      for (final List<int> expected in <List<int>>[
        <int>[20, 20], // inside `media`
        <int>[37, 37], // the `{` after the resynced query
      ]) {
        final CssCompletionList list = _complete(comma, 1, expected[0]);
        expect(list.items, hasLength(364), reason: '1:${expected[0]}');
        expect(rangeList(list.itemDefaults.editRange), <int>[
          1,
          expected[1],
          1,
          expected[1],
        ], reason: '1:${expected[0]}');
        expect(
          list.items.first.kind,
          CssCompletionItemKind.function,
          reason: '1:${expected[0]}',
        );
      }

      const String andForm =
          '@at-root (with: rule) and (without: media) { .a { color: red; } }\n';
      for (final List<int> expected in <List<int>>[
        <int>[23, 23], // `and` (trailing ElementName selector)
        <int>[27, 27], // the second `(`
      ]) {
        final CssCompletionList list = _complete(andForm, 1, expected[0]);
        expect(list.items, hasLength(364), reason: '1:${expected[0]}');
        expect(rangeList(list.itemDefaults.editRange), <int>[
          1,
          expected[1],
          1,
          expected[1],
        ], reason: '1:${expected[0]}');
      }
    });
  });

  group('wave154 @content argument non-var functions stay empty', () {
    test('rgb() and calc() inside @content complete nothing', () {
      const String rgb = '@mixin foo { @content(rgb(1, 2, 3)); }\n';
      // Offsets `1:` are inside the rgb() arguments (after the function
      // name); upstream reaches `getCompletionsForFunctionArgument` with the
      // non-`var` rgb Function and returns no items.
      for (final int column in <int>[27, 28, 29, 30, 31, 32, 33]) {
        final CssCompletionList list = _complete(rgb, 1, column);
        expect(list.items, isEmpty, reason: '1:$column');
      }
      const String calc = '@mixin foo { @content(calc(1px + 2px)); }\n';
      for (final int column in <int>[28, 29, 30, 31, 32, 33, 34]) {
        final CssCompletionList list = _complete(calc, 1, column);
        expect(list.items, isEmpty, reason: '1:$column');
      }
    });
  });
}
