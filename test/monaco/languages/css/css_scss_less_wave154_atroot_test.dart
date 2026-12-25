// Wave154 SCSS `@at-root` residual tests.
//
// Upstream parses `@at-root` through `_parseRuleset`, so the two residuals
// wave153 left behind are parser-shape driven:
//
//   * comma-separated at-root selectors (`@at-root .a, .b`) are separate
//     `Selector` children of one RuleSet: `collectDocumentSymbols` emits one
//     Class symbol per selector (`@at-root .a`, `.b`) with range from that
//     selector's offset to the rule set end (`from .a` starts at column 1,
//     `.b` at column 14); the declaration body is the body of every selector,
//     so nested symbols attach to the last selector (`@at-root .a, .b { .c
//     {} $v: 1; }` -> `.c` and `$v` children of `.b`);
//   * a multi-condition header is not one query: `_parseSelectorPlaceholder`
//     reads a single `(with|without: <ident>)`. On the comma form the failed
//     `accept(ParenthesisR)` reports `css-rparentexpected` at the `,` and
//     resyncs `[CurlyR]`, so the placeholder swallows `{ .a { color: red; }`
//     through the first `}`; `_parseBody` then sees the last `}` instead of
//     `{`, reports `css-lcurlyexpected` and consumes it. The only Class
//     symbol is named for the swallowed selector text and there is no body,
//     so document colors stay empty. On the `and` form the query parses, `and`
//     is a trailing ElementName selector, the second `(` ends the selector
//     list and `_parseBody` reports `css-lcurlyexpected` at it and resyncs
//     `[CurlyR, SemiColon]` through the `.a` body's `;`; the two trailing `}`
//     tokens are Stylesheet recovery (the first reports
//     `css-ruleorselectorexpected`, the second is silent).
//
// Every expectation below was captured from
// `vscode-css-languageservice@6.2.14` `getSCSSLanguageService`
// (`findDocumentSymbols2` / `findDocumentSymbols` / `findDocumentColors` /
// `getSelectionRanges` / `doValidation`) and is also pinned by the symbol,
// selection/color and validation oracle fixtures added in wave154.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

CssLanguageService _service() => CssLanguageService(languageId: 'scss');

void main() {
  group('wave154 at-root comma symbol splitting', () {
    const String text = '@at-root .a, .b { color: red; }\n';

    test('emits one Class symbol per comma-separated selector', () {
      final CssLanguageService service = _service();
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '@at-root .a',
        '.b',
      ]);
      expect(symbols.map((CssDocumentSymbol s) => s.kind), <CssSymbolKind>[
        CssSymbolKind.classKind,
        CssSymbolKind.classKind,
      ]);
      // Range = selector start .. RuleSet end; selection = the Selector.
      expect(symbols[0].range, hasRange(1, 1, 1, 32));
      expect(symbols[0].selectionRange, hasRange(1, 1, 1, 12));
      expect(symbols[1].range, hasRange(1, 14, 1, 32));
      expect(symbols[1].selectionRange, hasRange(1, 14, 1, 16));
      expect(symbols[0].children, isEmpty);
      expect(symbols[1].children, isEmpty);

      final List<CssSymbolInformation> flat = service.symbolInformations(text);
      expect(flat.map((CssSymbolInformation s) => s.name), <String>[
        '@at-root .a',
        '.b',
      ]);
      expect(flat[0].range, hasRange(1, 1, 1, 32));
      expect(flat[1].range, hasRange(1, 14, 1, 32));
    });

    test('nested symbols attach to the last selector, like upstream', () {
      const String nested = '@at-root .a, .b { .c { color: red; } \$v: 1; }\n';
      final List<CssDocumentSymbol> symbols = _service().documentSymbols(
        nested,
      );
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '@at-root .a',
        '.b',
      ]);
      expect(symbols[0].children, isEmpty);
      expect(symbols[1].children.map((CssDocumentSymbol s) => s.name), <String>[
        '.c',
        '\$v',
      ]);
      expect(symbols[1].children[0].kind, CssSymbolKind.classKind);
      expect(symbols[1].children[1].kind, CssSymbolKind.variable);
    });

    test('colors and selection stay upstream-shaped for the comma form', () {
      final CssLanguageService service = _service();
      final List<CssColorInformation> colors = service.documentColors(text);
      expect(colors, hasLength(1));
      expect(colors.single.range, hasRange(1, 26, 1, 29));

      final List<CssSelectionRange> ranges = service.selectionRanges(
        text,
        <Position>[const Position(1, 1), const Position(1, 14)],
      );
      expect(selectionChainToJson(ranges[0]), <List<int>>[
        <int>[1, 1, 1, 9],
        <int>[1, 1, 1, 12],
        <int>[1, 1, 1, 16],
        <int>[1, 1, 1, 32],
      ]);
      expect(selectionChainToJson(ranges[1]), <List<int>>[
        <int>[1, 14, 1, 16],
        <int>[1, 1, 1, 16],
        <int>[1, 1, 1, 32],
      ]);
    });
  });

  group('wave154 at-root invalid multi-condition recovery', () {
    const String comma =
        '@at-root (without: media, supports) { .a { color: red; } }\n';

    test(
      'comma query: rparent resync swallows the body through the first }',
      () {
        final CssLanguageService service = _service();
        final List<CssDiagnostic> diagnostics = service.validate(comma);
        expect(
          diagnostics.map(
            (CssDiagnostic d) => '${d.code}@${rangeList(d.range)}',
          ),
          <String>[
            'css-lcurlyexpected@[1, 58, 1, 59]',
            'css-rparentexpected@[1, 25, 1, 26]',
          ],
        );
        expect(diagnostics.map((CssDiagnostic d) => d.message), <String>[
          '{ expected',
          ') expected',
        ]);

        final List<CssDocumentSymbol> symbols = service.documentSymbols(comma);
        expect(symbols, hasLength(1));
        expect(
          symbols.single.name,
          '@at-root (without: media, supports) { .a { color: red; }',
        );
        expect(symbols.single.kind, CssSymbolKind.classKind);
        expect(symbols.single.range, hasRange(1, 1, 1, 59));
        expect(symbols.single.selectionRange, hasRange(1, 1, 1, 57));
        expect(symbols.single.children, isEmpty);
        expect(
          service.symbolInformations(comma).single.range,
          hasRange(1, 1, 1, 59),
        );

        // No body is parsed: the nested `.a` rule and its `red` declaration are
        // swallowed by the placeholder resync, so there are no colors.
        expect(service.documentColors(comma), isEmpty);

        final List<CssSelectionRange> ranges = service.selectionRanges(
          comma,
          <Position>[
            const Position(1, 1),
            const Position(1, 20),
            const Position(1, 58),
            const Position(2, 1),
          ],
        );
        expect(selectionChainToJson(ranges[0]), <List<int>>[
          <int>[1, 1, 1, 57],
          <int>[1, 1, 1, 59],
        ]);
        expect(selectionChainToJson(ranges[1]), <List<int>>[
          <int>[1, 20, 1, 25],
          <int>[1, 1, 1, 57],
          <int>[1, 1, 1, 59],
        ]);
        // The closing `}` (column 58) and the EOF-side column 59 both resolve
        // to the RuleSet range only.
        expect(selectionChainToJson(ranges[2]), <List<int>>[
          <int>[1, 1, 1, 59],
        ]);
        expect(selectionChainToJson(ranges[3]), <List<int>>[
          <int>[2, 1, 2, 1],
        ]);
      },
    );

    const String andForm =
        '@at-root (with: rule) and (without: media) { .a { color: red; } }\n';

    test('and query: body resync through ; leaves the braces to recovery', () {
      final CssLanguageService service = _service();
      final List<CssDiagnostic> diagnostics = service.validate(andForm);
      // Stylesheet-level recovery errors are listed before child-node
      // markers: the stray `}` at column 63, then the RuleSet `{` marker at
      // the second `(` (column 27).
      expect(
        diagnostics.map((CssDiagnostic d) => '${d.code}@${rangeList(d.range)}'),
        <String>[
          'css-ruleorselectorexpected@[1, 63, 1, 64]',
          'css-lcurlyexpected@[1, 27, 1, 28]',
        ],
      );
      expect(diagnostics.map((CssDiagnostic d) => d.message), <String>[
        'at-rule or selector expected',
        '{ expected',
      ]);

      final List<CssDocumentSymbol> symbols = service.documentSymbols(andForm);
      expect(symbols, hasLength(1));
      expect(symbols.single.name, '@at-root (with: rule) and');
      expect(symbols.single.kind, CssSymbolKind.classKind);
      expect(symbols.single.range, hasRange(1, 1, 1, 62));
      expect(symbols.single.selectionRange, hasRange(1, 1, 1, 26));
      expect(symbols.single.children, isEmpty);
      expect(
        service.symbolInformations(andForm).single.range,
        hasRange(1, 1, 1, 62),
      );

      expect(service.documentColors(andForm), isEmpty);

      final List<CssSelectionRange> ranges = service.selectionRanges(
        andForm,
        <Position>[
          const Position(1, 1),
          const Position(1, 17),
          const Position(1, 23),
          const Position(1, 27),
          const Position(1, 63),
        ],
      );
      // Placeholder (0..21) -> trailing `and` Selector (0..25) -> RuleSet
      // (0..61) -> Stylesheet recovery range (0..65).
      expect(selectionChainToJson(ranges[0]), <List<int>>[
        <int>[1, 1, 1, 22],
        <int>[1, 1, 1, 26],
        <int>[1, 1, 1, 62],
        <int>[1, 1, 1, 66],
      ]);
      // Query identifier `rule`.
      expect(selectionChainToJson(ranges[1]), <List<int>>[
        <int>[1, 17, 1, 21],
        <int>[1, 1, 1, 22],
        <int>[1, 1, 1, 26],
        <int>[1, 1, 1, 62],
        <int>[1, 1, 1, 66],
      ]);
      // Trailing ElementName selector `and`.
      expect(selectionChainToJson(ranges[2]), <List<int>>[
        <int>[1, 23, 1, 26],
        <int>[1, 1, 1, 26],
        <int>[1, 1, 1, 62],
        <int>[1, 1, 1, 66],
      ]);
      // Inside the resynced range after the selector list.
      expect(selectionChainToJson(ranges[3]), <List<int>>[
        <int>[1, 1, 1, 62],
        <int>[1, 1, 1, 66],
      ]);
      // Stray `}` at column 63: Stylesheet recovery consumes it, so the
      // position is outside the RuleSet (and outside the Stylesheet's
      // `findChildAtOffset` children) and collapses.
      expect(selectionChainToJson(ranges[4]), <List<int>>[
        <int>[1, 63, 1, 63],
      ]);
    });
  });
}

/// Matcher for a 1-based inclusive/exclusive range (start/end line+column).
Matcher hasRange(int startLine, int startColumn, int endLine, int endColumn) {
  return isA<Range>()
      .having((Range r) => r.startLineNumber, 'startLine', startLine)
      .having((Range r) => r.startColumn, 'startColumn', startColumn)
      .having((Range r) => r.endLineNumber, 'endLine', endLine)
      .having((Range r) => r.endColumn, 'endColumn', endColumn);
}
