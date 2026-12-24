// Wave153 direct completion-parity tests for the exotic forms.
//
// All expected counts / labels / replace ranges below were captured from
// `vscode-css-languageservice@6.2.14` (`getSCSSLanguageService` /
// `getLESSLanguageService`, default document settings) with a positional
// probe sweep, then asserted against `CssLanguageService(languageId: ...)`.
// They pin the completion side of the wave153 AST work:
//
//   * upstream parses `@at-root ...` as a RuleSet, so selector completion
//     (`SCSS selector list`) applies inside its header: HTML tags, pseudo
//     classes/elements, SCSS selector functions and `.class` labels pulled
//     from the at-root selectors; a query's value (`media`) is a plain
//     `Identifier` (not an ElementNameSelector), so it does not become the
//     existing replace node;
//   * LESS selector-level guards complete value expressions inside `(...)`;
//   * SCSS `@use ... with (...)`, `@forward ... show/hide` and
//     `@include module.mixin` keep upstream's completion behavior (top-level
//     list / value list / empty list).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

CssCompletionList _complete(String text, String language, int line, int col) {
  final CssLanguageService service = CssLanguageService(languageId: language);
  return service.completion(
    text,
    Position(line, col),
    parsed: service.parse(text),
  );
}

CssCompletionItem _item(CssCompletionList list, String label) {
  return list.items.firstWhere((CssCompletionItem i) => i.label == label);
}

void main() {
  group('wave153 @at-root selector completion', () {
    const String comma = '@at-root .a, .b { color: red; }';

    test('lists at-root class selectors with the current replace range', () {
      final CssCompletionList start = _complete(comma, 'scss', 1, 1);
      expect(start.items, hasLength(366));
      expect(start.itemDefaults.editRange, Range(1, 1, 1, 1));
      expect(rangeList(_item(start, '.a').textEdit!.range), <int>[1, 1, 1, 1]);
      expect(rangeList(_item(start, '.b').textEdit!.range), <int>[1, 1, 1, 1]);
      expect(
        rangeList(_item(start, ':active').textEdit!.range),
        <int>[1, 1, 1, 1],
      );
      expect(_item(start, '.a').kind, CssCompletionItemKind.keyword);

      // Cursor at the start of `.a`: the class selector is the existing node,
      // so every proposal replaces `.a` ([1,10]-[1,12]).
      final CssCompletionList onA = _complete(comma, 'scss', 1, 10);
      expect(onA.items, hasLength(366));
      expect(onA.itemDefaults.editRange, Range(1, 10, 1, 10));
      expect(rangeList(_item(onA, '.a').textEdit!.range), <int>[1, 10, 1, 12]);
      expect(rangeList(_item(onA, '.b').textEdit!.range), <int>[1, 10, 1, 12]);

      // On the comma the word/current node is `.a`; `.a` is filtered out by
      // the visited word, `.b` is still proposed.
      final CssCompletionList onComma = _complete(comma, 'scss', 1, 12);
      expect(onComma.items, hasLength(365));
      expect(onComma.itemDefaults.editRange, Range(1, 10, 1, 12));
      expect(
        onComma.items.any((CssCompletionItem i) => i.label == '.a'),
        isFalse,
      );
      expect(
        rangeList(_item(onComma, '.b').textEdit!.range),
        <int>[1, 10, 1, 12],
      );

      // After the comma (space) there is no existing selector node again.
      final CssCompletionList afterComma = _complete(comma, 'scss', 1, 13);
      expect(afterComma.items, hasLength(366));
      expect(
        rangeList(_item(afterComma, '.a').textEdit!.range),
        <int>[1, 13, 1, 13],
      );

      // At `.b`: the existing node is `.b` ([1,14]-[1,16]).
      final CssCompletionList onB = _complete(comma, 'scss', 1, 14);
      expect(onB.items, hasLength(366));
      expect(rangeList(_item(onB, '.b').textEdit!.range), <int>[1, 14, 1, 16]);
      expect(rangeList(_item(onB, '.a').textEdit!.range), <int>[1, 14, 1, 16]);
    });

    test('interpolation class selector label and replace range', () {
      const String text = '@at-root .a-#{\$x} { color: red; }';
      final CssCompletionList start = _complete(text, 'scss', 1, 1);
      expect(start.items, hasLength(365));
      final CssCompletionItem label = _item(start, '.a-#{\$x}');
      expect(label.kind, CssCompletionItemKind.keyword);
      expect(rangeList(label.textEdit!.range), <int>[1, 1, 1, 1]);

      final CssCompletionList onClass = _complete(text, 'scss', 1, 10);
      expect(rangeList(_item(onClass, '.a-#{\$x}').textEdit!.range),
          <int>[1, 10, 1, 18]);

      // Inside `#{...}` the interpolation handler returns no items.
      final CssCompletionList inInterp = _complete(text, 'scss', 1, 14);
      expect(inInterp.items, isEmpty);
    });

    test('query value is not an existing selector node', () {
      const String text = '@at-root (without: media) { .a { color: red; } }';
      final CssCompletionList start = _complete(text, 'scss', 1, 1);
      expect(start.items, hasLength(365));
      expect(start.itemDefaults.editRange, Range(1, 1, 1, 1));
      expect(start.items.any((CssCompletionItem i) => i.label == '.a'), isTrue);

      // At the start of `media`: plain Identifier -> no existing node, so the
      // proposal range is zero-width at the position and follows currentWord.
      final CssCompletionList atMedia = _complete(text, 'scss', 1, 20);
      expect(atMedia.items, hasLength(365));
      expect(atMedia.itemDefaults.editRange, Range(1, 20, 1, 20));
      expect(
        rangeList(_item(atMedia, ':active').textEdit!.range),
        <int>[1, 20, 1, 20],
      );

      final CssCompletionList inMedia = _complete(text, 'scss', 1, 22);
      expect(inMedia.items, hasLength(365));
      expect(inMedia.itemDefaults.editRange, Range(1, 20, 1, 22));
      expect(
        rangeList(_item(inMedia, ':active').textEdit!.range),
        <int>[1, 20, 1, 22],
      );

      // Closing `)` of the query still belongs to the selector header.
      final CssCompletionList atClose = _complete(text, 'scss', 1, 26);
      expect(atClose.items, hasLength(365));
      expect(atClose.itemDefaults.editRange, Range(1, 26, 1, 26));
    });
  });

  group('wave153 guards and module completion', () {
    test('LESS selector-level guard conditions complete value expressions', () {
      const String text = '.a when (@mode = dark) {\n  color: white;\n}\n';
      final CssCompletionList inX = _complete(text, 'less', 1, 11);
      expect(inX.items, hasLength(30));
      expect(inX.items.take(3).map((CssCompletionItem i) => i.label),
          <String>['if', 'boolean', 'length']);
      expect(inX.itemDefaults.editRange, Range(1, 10, 1, 11));

      final CssCompletionList inY = _complete(text, 'less', 1, 17);
      expect(inY.items, hasLength(30));
      expect(inY.itemDefaults.editRange, Range(1, 16, 1, 17));
      expect(
        inY.items.any((CssCompletionItem i) => i.label.startsWith('@')),
        isFalse,
      );

      final CssCompletionList atSelector = _complete(text, 'less', 1, 1);
      expect(atSelector.items, hasLength(357));
      expect(atSelector.items.first.label, ':active');
    });

    test('SCSS module with/show/hide preludes keep upstream completion lists', () {
      const String use =
          '@use "x" as m with (\$a: red !default);\n.a { color: m.\$a; }';
      final CssCompletionList atStart = _complete(use, 'scss', 1, 1);
      expect(atStart.items, hasLength(397));
      final CssCompletionList atName = _complete(use, 'scss', 1, 21);
      expect(atName.items, hasLength(397));
      expect(atName.itemDefaults.editRange, Range(1, 21, 1, 21));
      final CssCompletionList atValue = _complete(use, 'scss', 1, 25);
      expect(atValue.items, hasLength(42));
      expect(atValue.items.take(3).map((CssCompletionItem i) => i.label),
          <String>['unquote', 'quote', 'str-length']);
      expect(atValue.itemDefaults.editRange, Range(1, 25, 1, 25));

      // SCSS module member `m.$a` is not completed (no module membership
      // completion upstream 6.2.14) and the cursor inside `$a` yields nothing.
      expect(_complete(use, 'scss', 2, 15).items, isEmpty);
      expect(_complete(use, 'scss', 2, 16).items, isEmpty);

      const String fwd =
          '@forward "x" as y-* with (\$c: blue);\n'
          '@forward "y" show \$a, b;\n';
      final CssCompletionList atShow = _complete(fwd, 'scss', 2, 14);
      expect(atShow.items, hasLength(396));
      expect(atShow.itemDefaults.editRange, Range(2, 14, 2, 14));
      final CssCompletionList atVar = _complete(fwd, 'scss', 2, 19);
      expect(atVar.items, hasLength(396));
      expect(atVar.itemDefaults.editRange, Range(2, 19, 2, 19));
    });

    test('SCSS @include module.mixin completes nothing inside the reference', () {
      const String text =
          '@use "x" as m;\n.a { @include m.f(1); @include m.g; }';
      const Map<int, List<int>> ranges = <int, List<int>>{
        15: <int>[2, 15, 2, 15],
        17: <int>[2, 15, 2, 17],
        18: <int>[2, 15, 2, 18],
        19: <int>[2, 19, 2, 19],
        32: <int>[2, 32, 2, 32],
        34: <int>[2, 32, 2, 34],
        35: <int>[2, 32, 2, 35],
      };
      for (final MapEntry<int, List<int>> entry in ranges.entries) {
        final CssCompletionList list = _complete(text, 'scss', 2, entry.key);
        expect(list.items, isEmpty, reason: 'position 2:${entry.key}');
        expect(
          rangeList(list.itemDefaults.editRange),
          entry.value,
          reason: 'edit range at 2:${entry.key}',
        );
      }
    });
  });
}
