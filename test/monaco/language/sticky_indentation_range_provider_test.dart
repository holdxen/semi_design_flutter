// Upstream-derived tests for the sticky indentation model's range provider:
// `IndentRangeProvider` / `RangesCollector` / `computeRanges` /
// `computeIndentLevel` from VS Code `contrib/folding/browser/
// indentRangeProvider.ts` and `common/model/utils.ts`, consumed by
// `StickyModelFromCandidateIndentationFoldingProvider`
// (`contrib/stickyScroll/browser/stickyScrollModelProvider.ts:369-388`).
//
// Every fixture below is copied from
// `src/vs/editor/contrib/folding/test/browser/indentRangeProvider.test.ts`
// (HEAD bfbf12b35b9): the expected `(startLine, endLine, parentIndex)` triples
// are upstream's `assertRanges` expectations. Parent indices come from
// `FoldingRegions.ensureParentIndices`, which the sticky model mirrors with
// `stickyElementFromIndentationScopes` (the tree is built from the ranges and
// its depth-first pre-order is the flat ascending-start order).
//
// Upstream's `Markers with stateful flags` test is included below: the sticky
// `computeIndentationScopes` adapter delegates to the folding model's
// `computeIndentRangesFromLines`, which models `FoldingMarkers.startFlags`/
// `endFlags` (JS `g`/`i` stateful flags). The `RangesCollector` limit fixtures
// use the shared `FoldingRangesCollector` (`folding_range.dart`).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart';

/// Upstream `markers` in `indentRangeProvider.test.ts:150-153`.
const FoldingMarkers _markers = FoldingMarkers(
  start: r'^\s*#region\b',
  end: r'^\s*#endregion\b',
);

const FoldingRules _markerRules = FoldingRules(markers: _markers);

const FoldingRules _offSideRules = FoldingRules(offSide: true);

const FoldingRules _offSideMarkerRules = FoldingRules(
  offSide: true,
  markers: _markers,
);

/// One upstream `ExpectedIndentRange`: `(startLineNumber, endLineNumber,
/// parentIndex)`.
typedef _IndentRange = (int, int, int);

_IndentRange _r(int startLineNumber, int endLineNumber, int parentIndex) =>
    (startLineNumber, endLineNumber, parentIndex);

/// Runs [computeIndentationScopes] and converts the resulting sticky tree
/// back into upstream's flat `(start, end, parentIndex)` list.
///
/// `stickyElementFromIndentationScopes` stores `end + 1` (the half-open
/// `_fromFoldingRegions` convention), so the inclusive end is restored with
/// `- 1`. The parent index is the DFS pre-order index, i.e. the position in
/// upstream's ascending-start `FoldingRegions` array.
List<_IndentRange> _indentRanges(
  List<String> lines, {
  int tabSize = 4,
  FoldingRules? foldingRules,
  int foldingMaximumRegions = maxIndentationRegionsDefault,
}) {
  final List<StickyRange> scopes = computeIndentationScopes(
    lines,
    tabSize: tabSize,
    foldingRules: foldingRules,
    foldingMaximumRegions: foldingMaximumRegions,
  );
  final StickyElement root = stickyElementFromIndentationScopes(scopes);
  final List<_IndentRange> result = <_IndentRange>[];
  void visit(StickyElement node, int parentIndex) {
    for (final StickyElement child in node.children) {
      final int index = result.length;
      result.add((
        child.range!.startLineNumber,
        child.range!.endLineNumber - 1,
        parentIndex,
      ));
      visit(child, index);
    }
  }

  visit(root, -1);
  return result;
}

void _expectRanges(
  List<String> lines,
  List<_IndentRange> expected, {
  int tabSize = 4,
  FoldingRules? foldingRules,
  int foldingMaximumRegions = maxIndentationRegionsDefault,
  required String reason,
}) {
  expect(
    _indentRanges(
      lines,
      tabSize: tabSize,
      foldingRules: foldingRules,
      foldingMaximumRegions: foldingMaximumRegions,
    ),
    expected,
    reason: reason,
  );
}

void main() {
  group('IndentRangeProvider indentation fixtures', () {
    test('fold one level', () {
      const List<String> lines = <String>['A', '  A', '  A', '  A'];
      _expectRanges(
        lines,
        <_IndentRange>[_r(1, 4, -1)],
        foldingRules: _offSideRules,
        reason: 'upstream — Fold one level (offSide true)',
      );
      _expectRanges(lines, <_IndentRange>[
        _r(1, 4, -1),
      ], reason: 'upstream — Fold one level (offSide false)');
    });

    test('fold two levels', () {
      const List<String> lines = <String>['A', '  A', '  A', '    A', '    A'];
      _expectRanges(
        lines,
        <_IndentRange>[_r(1, 5, -1), _r(3, 5, 0)],
        foldingRules: _offSideRules,
        reason: 'upstream — Fold two levels (offSide true)',
      );
      _expectRanges(lines, <_IndentRange>[
        _r(1, 5, -1),
        _r(3, 5, 0),
      ], reason: 'upstream — Fold two levels (offSide false)');
    });

    test('fold three levels', () {
      const List<String> lines = <String>['A', '  A', '    A', '      A', 'A'];
      _expectRanges(
        lines,
        <_IndentRange>[_r(1, 4, -1), _r(2, 4, 0), _r(3, 4, 1)],
        foldingRules: _offSideRules,
        reason: 'upstream — Fold three levels (offSide true)',
      );
      _expectRanges(lines, <_IndentRange>[
        _r(1, 4, -1),
        _r(2, 4, 0),
        _r(3, 4, 1),
      ], reason: 'upstream — Fold three levels (offSide false)');
    });

    test('fold decreasing indent', () {
      const List<String> lines = <String>['    A', '  A', 'A'];
      _expectRanges(
        lines,
        const <_IndentRange>[],
        foldingRules: _offSideRules,
        reason: 'upstream — Fold decreasing indent (offSide true)',
      );
      _expectRanges(
        lines,
        const <_IndentRange>[],
        reason: 'upstream — Fold decreasing indent (offSide false)',
      );
    });

    test('fold Java', () {
      _expectRanges(
        <String>[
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
        ],
        <_IndentRange>[_r(1, 9, -1), _r(2, 4, 0), _r(7, 8, 0), _r(11, 12, -1)],
        reason: 'upstream — Fold Java',
      );
    });

    test('fold Javadoc', () {
      _expectRanges(
        <String>[
          /* 1*/ '/**',
          /* 2*/ ' * Comment',
          /* 3*/ ' */',
          /* 4*/ 'class A {',
          /* 5*/ '  void foo() {',
          /* 6*/ '  }',
          /* 7*/ '}',
        ],
        <_IndentRange>[_r(1, 3, -1), _r(4, 6, -1)],
        reason: 'upstream — Fold Javadoc',
      );
    });

    test('fold whitespace Java: blank lines stay inside the block above', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '',
          /* 3*/ '  void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '      ',
          /* 8*/ '}',
        ],
        <_IndentRange>[_r(1, 7, -1), _r(3, 5, 0)],
        reason: 'upstream — Fold Whitespace Java (offSide false)',
      );
    });

    test(
      'fold whitespace Python: offSide gives empty lines to the next block',
      () {
        const List<String> lines = <String>[
          /* 1*/ 'def a:',
          /* 2*/ '  pass',
          /* 3*/ '   ',
          /* 4*/ '  def b:',
          /* 5*/ '    pass',
          /* 6*/ '  ',
          /* 7*/ '      ',
          /* 8*/ 'def c: # since there was a deintent here',
        ];
        _expectRanges(
          lines,
          <_IndentRange>[_r(1, 5, -1), _r(4, 5, 0)],
          foldingRules: _offSideRules,
          reason: 'upstream — Fold Whitespace Python (offSide true)',
        );
        // The same document without the off-side rule: the blank lines 6-7
        // stay inside the block above, so both ranges end on line 7 instead.
        _expectRanges(lines, <_IndentRange>[
          _r(1, 7, -1),
          _r(4, 7, 0),
        ], reason: 'offSide false leaves the blank tail inside the blocks');
      },
    );

    test('fold tabs', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '\t\t',
          /* 3*/ '\tvoid foo() {',
          /* 4*/ '\t \t//hello',
          /* 5*/ '\t    return 0;',
          /* 6*/ '  \t}',
          /* 7*/ '      ',
          /* 8*/ '}',
        ],
        <_IndentRange>[_r(1, 7, -1), _r(3, 5, 0)],
        reason: 'upstream — Fold Tabs (tabSize 4)',
      );
    });

    test('a single body line is enough for a range', () {
      // Upstream `if (endLineNumber - line >= 1)`: `(1, 2)` spans one body
      // line (line 2) and is kept. The previous heuristic required two body
      // lines (`end <= start + 1`) and dropped this shape.
      _expectRanges(
        const <String>['A', '  B'],
        <_IndentRange>[_r(1, 2, -1)],
        reason:
            'upstream `RangesCollector.insertFirst` min size `end - line >= 1`',
      );
      _expectRanges(
        <String>['A', '  B', '    C', '  D'],
        <_IndentRange>[_r(1, 4, -1), _r(2, 3, 0)],
        reason: 'upstream: `D` dedents but remains inside `A`',
      );
    });

    test('a lone line has no ranges', () {
      expect(
        computeIndentationScopes(const <String>['A'], tabSize: 4),
        isEmpty,
      );
      expect(computeIndentationScopes(const <String>[], tabSize: 4), isEmpty);
    });
  });

  group('IndentRangeProvider marker fixtures', () {
    test('inside region, indented', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '  #region',
          /* 3*/ '  void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '  #endregion',
          /* 8*/ '}',
        ],
        <_IndentRange>[_r(1, 7, -1), _r(2, 7, 0), _r(3, 5, 1)],
        foldingRules: _markerRules,
        reason: 'upstream — Inside region, indented',
      );
    });

    test('inside region, not indented', () {
      _expectRanges(
        <String>[
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ 'void foo() {',
          /* 4*/ '     ',
          /* 5*/ '     return 0;',
          /* 6*/ '  }',
          /* 7*/ '#endregion',
          /* 8*/ '',
        ],
        <_IndentRange>[_r(2, 7, -1), _r(3, 6, 0)],
        foldingRules: _markerRules,
        reason: 'upstream — Inside region, not indented',
      );
    });

    test('empty regions', () {
      _expectRanges(
        <String>[
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ '#endregion',
          /* 4*/ '#region',
          /* 5*/ '',
          /* 6*/ '#endregion',
          /* 7*/ 'var y;',
        ],
        <_IndentRange>[_r(2, 3, -1), _r(4, 6, -1)],
        foldingRules: _markerRules,
        reason: 'upstream — Empty Regions',
      );
    });

    test('nested regions', () {
      _expectRanges(
        <String>[
          /* 1*/ 'var x;',
          /* 2*/ '#region',
          /* 3*/ '#region',
          /* 4*/ '',
          /* 5*/ '#endregion',
          /* 6*/ '#endregion',
          /* 7*/ 'var y;',
        ],
        <_IndentRange>[_r(2, 6, -1), _r(3, 5, 0)],
        foldingRules: _markerRules,
        reason: 'upstream — Nested Regions',
      );
    });

    test('nested regions 2', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '  #region',
          /* 3*/ '',
          /* 4*/ '  #region',
          /* 5*/ '',
          /* 6*/ '  #endregion',
          /* 7*/ '  // comment',
          /* 8*/ '  #endregion',
          /* 9*/ '}',
        ],
        <_IndentRange>[_r(1, 8, -1), _r(2, 8, 0), _r(4, 6, 1)],
        foldingRules: _markerRules,
        reason: 'upstream — Nested Regions 2',
      );
    });

    test('incomplete regions: a start marker without an end marker is a '
        'regular line', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '#region',
          /* 3*/ '  // comment',
          /* 4*/ '}',
        ],
        <_IndentRange>[_r(2, 3, -1)],
        foldingRules: _markerRules,
        reason: 'upstream — Incomplete Regions',
      );
    });

    test('incomplete regions 2', () {
      _expectRanges(
        <String>[
          /* 1*/ '',
          /* 2*/ '#region',
          /* 3*/ '#region',
          /* 4*/ '#region',
          /* 5*/ '  // comment',
          /* 6*/ '#endregion',
          /* 7*/ '#endregion',
          /* 8*/ ' // hello',
        ],
        <_IndentRange>[_r(3, 7, -1), _r(4, 6, 0)],
        foldingRules: _markerRules,
        reason: 'upstream — Incomplete Regions 2',
      );
    });

    test('indented region before', () {
      _expectRanges(
        <String>[
          /* 1*/ 'if (x)',
          /* 2*/ '  return;',
          /* 3*/ '',
          /* 4*/ '#region',
          /* 5*/ '  // comment',
          /* 6*/ '#endregion',
        ],
        <_IndentRange>[_r(1, 3, -1), _r(4, 6, -1)],
        foldingRules: _markerRules,
        reason: 'upstream — Indented region before',
      );
    });

    test('indented region before 2', () {
      _expectRanges(
        <String>[
          /* 1*/ 'if (x)',
          /* 2*/ '  log();',
          /* 3*/ '',
          /* 4*/ '    #region',
          /* 5*/ '      // comment',
          /* 6*/ '    #endregion',
        ],
        <_IndentRange>[_r(1, 6, -1), _r(2, 6, 0), _r(4, 6, 1)],
        foldingRules: _markerRules,
        reason: 'upstream — Indented region before 2',
      );
    });

    test('indented region in-between', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '  if (x)',
          /* 4*/ '    return;',
          /* 5*/ '',
          /* 6*/ '#endregion',
        ],
        <_IndentRange>[_r(1, 6, -1), _r(3, 5, 0)],
        foldingRules: _markerRules,
        reason: 'upstream — Indented region in-between',
      );
    });

    test('indented region after', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '  if (x)',
          /* 6*/ '    return;',
        ],
        <_IndentRange>[_r(1, 4, -1), _r(5, 6, -1)],
        foldingRules: _markerRules,
        reason: 'upstream — Indented region after',
      );
    });

    test('markers with off-side', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  ',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '',
        ],
        <_IndentRange>[_r(1, 4, -1)],
        foldingRules: _offSideMarkerRules,
        reason: 'upstream — With off-side',
      );
    });

    test('nested markers with off-side', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  ',
          /* 3*/ '#region',
          /* 4*/ '',
          /* 5*/ '#endregion',
          /* 6*/ '',
          /* 7*/ '#endregion',
          /* 8*/ '',
        ],
        <_IndentRange>[_r(1, 7, -1), _r(3, 5, 0)],
        foldingRules: _offSideMarkerRules,
        reason: 'upstream — Nested with off-side',
      );
    });

    test('issue 35981', () {
      _expectRanges(
        <String>[
          /* 1*/ 'function thisFoldsToEndOfPage() {',
          /* 2*/ '  const variable = []',
          /* 3*/ '    // #region',
          /* 4*/ '    .reduce((a, b) => a,[]);',
          /* 5*/ '}',
          /* 6*/ '',
          /* 7*/ 'function thisFoldsProperly() {',
          /* 8*/ '  const foo = "bar"',
          /* 9*/ '}',
        ],
        <_IndentRange>[_r(1, 4, -1), _r(2, 4, 0), _r(7, 8, -1)],
        foldingRules: _markerRules,
        reason: 'upstream — Issue 35981',
      );
    });

    test('misspelled markers', () {
      _expectRanges(
        <String>[
          /* 1*/ '#Region',
          /* 2*/ '#endregion',
          /* 3*/ '#regionsandmore',
          /* 4*/ '#endregion',
          /* 5*/ '#region',
          /* 6*/ '#end region',
          /* 7*/ '#region',
          /* 8*/ '#endregionff',
        ],
        const <_IndentRange>[],
        foldingRules: _offSideMarkerRules,
        reason: 'upstream — Misspelled Markers',
      );
    });

    test('issue 79359', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '',
          /* 3*/ 'class A',
          /* 4*/ '  foo',
          /* 5*/ '',
          /* 6*/ 'class A',
          /* 7*/ '  foo',
          /* 8*/ '',
          /* 9*/ '#endregion',
        ],
        <_IndentRange>[_r(1, 9, -1), _r(3, 4, 0), _r(6, 7, 0)],
        foldingRules: _offSideMarkerRules,
        reason: 'upstream — Issue 79359',
      );
    });

    test('upstream: markers with stateful flags', () {
      // `indentRangeProvider.test.ts:335-371` — the four upstream
      // `Markers with stateful flags` assertions. The sticky adapter shares
      // the folding scanner (`computeIndentRangesFromLines`), so the JS `g`/`i`
      // flags reach the marker matcher and `start.flags === end.flags` is no
      // longer assumed.
      _expectRanges(
        const <String>['#region', 'content', '#endregion'],
        <_IndentRange>[_r(1, 3, -1)],
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*#region\b',
            end: r'^\s*#endregion\b',
            startFlags: 'g',
            endFlags: 'g',
          ),
        ),
        reason: 'upstream — Markers with stateful flags: both /g',
      );
      _expectRanges(
        const <String>['#REGION', 'content', '#endregion'],
        <_IndentRange>[_r(1, 3, -1)],
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*#region\b',
            end: r'^\s*#endregion\b',
            startFlags: 'gi',
            endFlags: 'g',
          ),
        ),
        reason: 'upstream — Markers with stateful flags: start /gi, end /g',
      );
      _expectRanges(
        const <String>['#REGION', 'content', '#ENDREGION'],
        const <_IndentRange>[],
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*#region\b',
            end: r'^\s*#endregion\b',
            startFlags: 'gi',
            endFlags: 'g',
          ),
        ),
        reason:
            'upstream — Markers with stateful flags: end /g misses #ENDREGION',
      );
      _expectRanges(
        const <String>['#REGION', 'content', '#ENDREGION'],
        const <_IndentRange>[],
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: r'^\s*#region\b',
            end: r'^\s*#endregion\b',
            startFlags: 'g',
            endFlags: 'gi',
          ),
        ),
        reason:
            'upstream — Markers with stateful flags: start /g misses #REGION',
      );
    });

    test('delegates to computeIndentRangesFromLines (flags and limit)', () {
      const List<String> lines = <String>[
        /* 1*/ '#REGION',
        /* 2*/ '  class A {',
        /* 3*/ '    void foo() {',
        /* 4*/ '      log();',
        /* 5*/ '    }',
        /* 6*/ '  }',
        /* 7*/ '#endregion',
      ];
      const FoldingRules rules = FoldingRules(
        markers: FoldingMarkers(
          start: r'^\s*#region\b',
          end: r'^\s*#endregion\b',
          startFlags: 'gi',
          endFlags: 'g',
        ),
      );
      final List<MonacoFoldingRange> folding = computeIndentRangesFromLines(
        lines,
        tabSize: 4,
        foldingRules: rules,
        foldingMaximumRegions: 2,
      );
      final List<StickyRange> sticky = computeIndentationScopes(
        lines,
        tabSize: 4,
        foldingRules: rules,
        foldingMaximumRegions: 2,
      );
      expect(
        sticky.map(
          (StickyRange range) => (range.startLineNumber, range.endLineNumber),
        ),
        folding.map(
          (MonacoFoldingRange range) => (range.startLine, range.endLine),
        ),
        reason: 'the sticky adapter maps inclusive folding ranges 1:1',
      );
      expect(sticky, isNotEmpty);
    });
  });

  group('IndentRangeProvider limit (foldingMaximumRegions)', () {
    const List<String> javaLines = <String>[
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
    ];

    test(
      'limit 2 keeps both top-level class regions and drops the methods',
      () {
        // `_indentOccurrences`: indent 0 -> 2, indent 2 -> 2. With limit 2 the
        // histogram stops at maxIndent 2 (entries already 2), so only indent 0
        // regions survive; this is by indentation depth, not tree depth.
        _expectRanges(
          javaLines,
          <_IndentRange>[_r(1, 9, -1), _r(11, 12, -1)],
          foldingMaximumRegions: 2,
          reason: 'upstream RangesCollector.toIndentRanges limit branch',
        );
      },
    );

    test('limit 3 keeps the first region at the boundary indent', () {
      // entries starts at 2 for indent 0; indent 2 has 2 candidates but only
      // one fits (`entries++ < limit`), and the boundary weight is iterated in
      // ascending start order.
      _expectRanges(
        javaLines,
        <_IndentRange>[_r(1, 9, -1), _r(2, 4, 0), _r(11, 12, -1)],
        foldingMaximumRegions: 3,
        reason: 'upstream RangesCollector.toIndentRanges boundary fill',
      );
    });

    test('limit 1 keeps only the first top-level region', () {
      // maxIndent becomes 0 (2 occurrences would exceed limit 1); the first
      // indent-0 region in ascending order is accepted, the second is not.
      _expectRanges(
        javaLines,
        <_IndentRange>[_r(1, 9, -1)],
        foldingMaximumRegions: 1,
        reason: 'upstream RangesCollector.toIndentRanges limit 1',
      );
    });

    test('limit 0 keeps nothing', () {
      expect(
        _indentRanges(javaLines, foldingMaximumRegions: 0),
        isEmpty,
        reason: 'upstream toIndentRanges with limit 0 yields zero entries',
      );
    });

    test('a limit at or above the collected count keeps everything', () {
      expect(
        _indentRanges(javaLines, foldingMaximumRegions: 4),
        _indentRanges(javaLines),
        reason: '`_length <= limit` takes the unfiltered reverse path',
      );
    });

    test('RangesCollector.toIndentRanges limit branch recomputes indents from '
        'line content', () {
      // The shared collector from the folding path (`folding_range.dart`) is
      // the one `computeIndentationScopes` now delegates to.
      final FoldingRangesCollector collector = FoldingRangesCollector(limit: 3);
      // Bottom-up insertion (descending starts); indents 0, 1, 2, 2.
      collector.insertFirst(7, 8, 2);
      collector.insertFirst(5, 6, 2);
      collector.insertFirst(3, 4, 1);
      collector.insertFirst(1, 4, 0);
      expect(collector.length, 4);
      const List<String> lines = <String>[
        'a', // 1 -> indent 0
        '', // 2
        ' c', // 3 -> indent 1
        '', // 4
        '  e', // 5 -> indent 2
        '', // 6
        '  g', // 7 -> indent 2
      ];
      // occurrences: {0: 1, 1: 1, 2: 2}; maxIndent 2, entries 2 (indents 0,1);
      // ascending order: (1,4) and (3,4) are below maxIndent, (5,6) fits the
      // boundary slot, (7,8) does not.
      expect(
        <(int, int)>[
          for (final MonacoFoldingRange range
              in collector.toIndentRangesFromLineContent(
                (int lineNumber) => lines[lineNumber - 1],
                tabSize: 4,
              ))
            (range.startLine, range.endLine),
        ],
        <(int, int)>[(1, 4), (3, 4), (5, 6)],
      );
    });

    test('RangesCollector drops regions past MAX_LINE_NUMBER', () {
      final FoldingRangesCollector collector = FoldingRangesCollector();
      // Upstream `MAX_LINE_NUMBER = 0xFFFFFF`.
      collector.insertFirst(0x1000000, 0x1000000, 0);
      expect(collector.length, 0);
      collector.insertFirst(0xFFFFFF, 0xFFFFFF, 0);
      expect(collector.length, 1);
    });
  });

  group('computeIndentLevel', () {
    test('spaces count one column and tabs advance to the next tab stop', () {
      expect(computeIndentationLevel('', 4), -1);
      expect(computeIndentationLevel('    ', 4), -1);
      expect(computeIndentationLevel('\t\t', 4), -1);
      // All-spaces/tabs lines are whitespace-only (`-1`) even when a tab is
      // not at a tab stop.
      expect(computeIndentationLevel(' \t', 4), -1);
      expect(computeIndentationLevel('\t ', 4), -1);
      expect(computeIndentationLevel('  \t x', 4), 5);
      expect(computeIndentationLevel('  \tx', 4), 4);
      expect(computeIndentationLevel(' \tx', 4), 4);
      expect(computeIndentationLevel('x', 4), 0);
    });

    test('only spaces and tabs make a line whitespace-only', () {
      // Upstream `computeIndentLevel` checks only `CharCode.Space` and
      // `CharCode.Tab`; a non-breaking space is content at indent 0, so the
      // old `trim().isEmpty` heuristic disagreed with upstream.
      expect(computeIndentationLevel('\u00a0x', 4), 0);
      expect(computeIndentationLevel('\r', 4), 0);
      expect(
        computeIndentationScopes(const <String>['A', '\u00a0B'], tabSize: 4),
        isEmpty,
        reason: 'NBSP is content at indent 0, not a whitespace-only line',
      );
    });
  });
}
