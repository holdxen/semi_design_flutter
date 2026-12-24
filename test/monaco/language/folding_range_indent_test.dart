// Indentation folding, derived from upstream
// `src/vs/editor/contrib/folding/test/browser/indentRangeProvider.test.ts`.
//
// Upstream `computeRanges(model, offSide: false)` (`contrib/folding/browser/
// indentRangeProvider.ts`) walks the document bottom-up and closes a block one
// line above the first line whose indent is smaller than the block's. Blank /
// whitespace-only lines (`computeIndentLevel` returns -1) are skipped, so they
// stay inside the enclosing block, and tabs expand to the next `tabSize` stop.
//
// wave151: `computeIndentRanges` now ports the full upstream `computeRanges`
// (off-side rule, region markers with JS regex flags, collector-internal
// `editor.foldingMaximumRegions` limit). This file keeps the original quick
// indentation smoke tests; `folding_model_parity_test.dart` holds every
// upstream fixture, the marker fixtures, flag fixtures and the limit fixtures.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

/// Upstream `assertRanges`: `(startLineNumber, endLineNumber)` pairs, 1-based.
List<(int, int)> _ranges(String text, {int tabSize = 4}) {
  final Document model = Document.create(text);
  addTearDown(model.dispose);
  final List<MonacoFoldingRange> ranges = computeIndentRanges(
    model,
    tabSize: tabSize,
  );
  return <(int, int)>[
    for (final MonacoFoldingRange range in ranges)
      (range.startLine, range.endLine),
  ];
}

void main() {
  test('fold one level', () {
    expect(
      _ranges(<String>['A', '  A', '  A', '  A'].join('\n')),
      <(int, int)>[(1, 4)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold one level',
    );
  });

  test('fold two levels (nested)', () {
    expect(
      _ranges(<String>['A', '  A', '  A', '    A', '    A'].join('\n')),
      <(int, int)>[(1, 5), (3, 5)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold two levels',
    );
  });

  test('fold three levels', () {
    expect(
      _ranges(<String>['A', '  A', '    A', '      A', 'A'].join('\n')),
      <(int, int)>[(1, 4), (2, 4), (3, 4)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold three levels',
    );
  });

  test('blank lines stay inside the enclosing block', () {
    // Upstream `Fold Java`: line 6 is empty and line 10 closes the class, so
    // the two method blocks and the interface block are separate regions.
    expect(
      _ranges(<String>[
        /* 1*/ 'class A {',
        /* 2*/ '  void foo() {',
        /* 3*/ '    console.log();',
        /* 4*/ '    console.log();',
        /* 5*/ '  }',
        /* 6*/ '',
        /* 7*/ '  void bar() {',
        /* 8*/ '    console.log();',
        /* 9*/ '  }',
        /*10*/ '}',
        /*11*/ 'interface B {',
        /*12*/ '  void bar();',
        /*13*/ '}',
      ].join('\n')),
      <(int, int)>[(1, 9), (2, 4), (7, 8), (11, 12)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold Java',
    );
  });

  test('comment lines fold with the indented block', () {
    // Upstream `Fold Javadoc`: the comment and the class body are two
    // top-level blocks.
    expect(
      _ranges(<String>[
        '/**',
        ' * Comment',
        ' */',
        'class A {',
        '  void foo() {',
        '  }',
        '}',
      ].join('\n')),
      <(int, int)>[(1, 3), (4, 6)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold Javadoc',
    );
  });

  test('tabs expand to the next tab stop', () {
    // Upstream `Fold Tabs` (tabSize 4): `\t` and `\t    ` are both indent 8,
    // `\t \t` is also 8, and `  \t` is 4.
    expect(
      _ranges(
        <String>[
          'class A {',
          '\t\t',
          '\tvoid foo() {',
          '\t \t//hello',
          '\t    return 0;',
          '  \t}',
          '      ',
          '}',
        ].join('\n'),
      ),
      <(int, int)>[(1, 7), (3, 5)],
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold Tabs',
    );
  });

  test('a decreasing indent has no folds', () {
    expect(
      _ranges(<String>['    A', '  A', 'A'].join('\n')),
      isEmpty,
      reason: 'upstream `IndentRangeProvider.test.ts` — Fold decreasing indent',
    );
  });

  test('the provider wrapper computes the same ranges', () {
    final Document model = Document.create('A\n  A\n  A\n  A');
    addTearDown(model.dispose);
    expect(
      IndentRangeProvider(model, tabSize: 4).compute().map(
        (MonacoFoldingRange range) => (range.startLine, range.endLine),
      ),
      <(int, int)>[(1, 4)],
    );
  });
}
