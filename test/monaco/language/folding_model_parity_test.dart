// wave151 F-55/F-20 folding model parity (VS Code bfbf12b35b9).
//
// Upstream truth:
//  * `contrib/folding/browser/indentRangeProvider.ts:38-112,126-225`
//    (`RangesCollector`, `computeRanges`, `IndentRangeProvider`): marker regex
//    flags are compared (`start.flags === end.flags`) and `lastIndex` is reset
//    before every line; the `editor.foldingMaximumRegions` limit is applied
//    inside the collector's `toIndentRanges` histogram branch.
//  * `contrib/folding/test/browser/indentRangeProvider.test.ts:34-372`: all
//    indentation and marker fixtures, including `Markers with stateful flags`.
//  * `contrib/folding/test/browser/indentFold.test.ts:22-80`: `Limit by
//    indent` (limits 1000..0, deep nesting).
//  * `contrib/folding/browser/syntaxRangeProvider.ts:91-210`: the syntax
//    `RangesCollector` nesting-level limit and `sanitizeRanges` (sort by start
//    then rank, equal-start dedupe, crossing-range handling, collector limit).
//  * `contrib/folding/test/browser/syntaxFold.test.ts:35-110`: `Limit by
//    nesting level` (limits 1000..0).
//  * `contrib/folding/browser/foldingRanges.ts:33-35`: `MAX_LINE_NUMBER`.
//
// The port's `FoldingMarkers` carries the regex source plus JS flag strings
// (`startFlags` / `endFlags`); `computeIndentRanges` maps `g/i/m/s/u/y/d`
// (and `v`) onto Dart's stateless `RegExp` while keeping upstream's per-line
// `lastIndex = 0` semantics. `FoldingRangeService` runs the upstream
// `sanitizeRanges` pipeline; `sanitizeFoldingRanges` is that pure helper.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_configuration.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/sticky_scroll_model.dart'
    as sticky;
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

typedef _Range = (int start, int end, int parent);

_Range _r(int start, int end, int parent) => (start, end, parent);

/// Upstream `markers` in `indentRangeProvider.test.ts:150-153`.
const String _regionStart = r'^\s*#region\b';
const String _regionEnd = r'^\s*#endregion\b';
const FoldingMarkers _markers = FoldingMarkers(
  start: _regionStart,
  end: _regionEnd,
);
const FoldingRules _markerRules = FoldingRules(markers: _markers);
const FoldingRules _offSideRules = FoldingRules(offSide: true);
const FoldingRules _offSideMarkerRules = FoldingRules(
  offSide: true,
  markers: _markers,
);

/// Upstream `FoldingRegions.ensureParentIndices` (`foldingRanges.ts:86-109`):
/// each range's parent is the innermost preceding range that contains it.
List<int> _parentIndexes(List<MonacoFoldingRange> ranges) {
  final List<int> parents = <int>[];
  final List<int> stack = <int>[];
  for (int i = 0; i < ranges.length; i++) {
    while (stack.isNotEmpty) {
      final int top = stack.last;
      if (ranges[top].startLine <= ranges[i].startLine &&
          ranges[top].endLine >= ranges[i].endLine) {
        break;
      }
      stack.removeLast();
    }
    parents.add(stack.isEmpty ? -1 : stack.last);
    stack.add(i);
  }
  return parents;
}

/// Upstream `assertRanges` (`indentRangeProvider.test.ts:18-28`) for the
/// port's folding path: `(startLine, endLine, parentIndex)` triples, 1-based.
List<_Range> _foldingRanges(
  List<String> lines, {
  FoldingRules? rules,
  int tabSize = 4,
  int limit = maxFoldingRegionsForIndentDefault,
}) {
  final Document model = Document.create(lines.join('\n'));
  addTearDown(model.dispose);
  final List<MonacoFoldingRange> ranges = computeIndentRanges(
    model,
    tabSize: tabSize,
    foldingRules: rules,
    foldingMaximumRegions: limit,
  );
  final List<int> parents = _parentIndexes(ranges);
  return <_Range>[
    for (int i = 0; i < ranges.length; i++)
      (ranges[i].startLine, ranges[i].endLine, parents[i]),
  ];
}

List<(int, int)> _foldingPairs(
  List<String> lines, {
  FoldingRules? rules,
  int tabSize = 4,
  int limit = maxFoldingRegionsForIndentDefault,
}) => <(int, int)>[
  for (final _Range range in _foldingRanges(
    lines,
    rules: rules,
    tabSize: tabSize,
    limit: limit,
  ))
    (range.$1, range.$2),
];

void _expectRanges(
  List<String> lines,
  List<_Range> expected, {
  FoldingRules? rules,
  int tabSize = 4,
  int limit = maxFoldingRegionsForIndentDefault,
  required String reason,
}) {
  expect(
    _foldingRanges(lines, rules: rules, tabSize: tabSize, limit: limit),
    expected,
    reason: reason,
  );
}

/// The same fixtures through the sticky indentation path
/// (`computeIndentationScopes` -> `stickyElementFromIndentationScopes`),
/// converted back into upstream's flat `(start, end, parentIndex)` list: the
/// sticky tree stores `end + 1` (the half-open convention), so the inclusive
/// end is `endLineNumber - 1`, and the DFS pre-order index is the position in
/// upstream's ascending-start `FoldingRegions` array.
List<_Range> _stickyRanges(
  List<String> lines, {
  FoldingRules? rules,
  int tabSize = 4,
  int limit = sticky.maxIndentationRegionsDefault,
}) {
  final List<sticky.StickyRange> scopes = sticky.computeIndentationScopes(
    lines,
    tabSize: tabSize,
    foldingRules: rules,
    foldingMaximumRegions: limit,
  );
  final sticky.StickyElement root = sticky.stickyElementFromIndentationScopes(
    scopes,
  );
  final List<_Range> result = <_Range>[];
  void visit(sticky.StickyElement node, int parentIndex) {
    for (final sticky.StickyElement child in node.children) {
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

/// Upstream `foldingRanges.ts:33-35` `MAX_LINE_NUMBER`.
const int _maxLineNumber = 0xFFFFFF;

MonacoFoldingRange _mr(
  int start,
  int end, {
  FoldingRangeKind? kind,
  int rank = 0,
}) =>
    MonacoFoldingRange(startLine: start, endLine: end, kind: kind, rank: rank);

List<(int, int)> _pairs(List<MonacoFoldingRange> ranges) => <(int, int)>[
  for (final MonacoFoldingRange range in ranges)
    (range.startLine, range.endLine),
];

class _Provider implements FoldingRangeProvider {
  _Provider(this.ranges);

  final List<MonacoFoldingRange>? ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    return ranges;
  }
}

MonacoEditorController _controller(int lines) => MonacoEditorController(
  text: List<String>.generate(lines, (int i) => 'line ${i + 1}').join('\n'),
  languageId: 'dart',
);

void main() {
  // ---------------------------------------------------------------------
  // (1) Upstream indentation fixtures (`indentRangeProvider.test.ts:34-148`)
  // ---------------------------------------------------------------------
  group('indentRangeProvider indentation fixtures (folding path)', () {
    test('Fold one level (offSide true and false)', () {
      const List<String> lines = <String>['A', '  A', '  A', '  A'];
      _expectRanges(
        lines,
        <_Range>[_r(1, 4, -1)],
        rules: _offSideRules,
        reason: 'upstream — Fold one level (offSide true)',
      );
      _expectRanges(lines, <_Range>[
        _r(1, 4, -1),
      ], reason: 'upstream — Fold one level (offSide false)');
    });

    test('Fold two levels', () {
      const List<String> lines = <String>['A', '  A', '  A', '    A', '    A'];
      _expectRanges(
        lines,
        <_Range>[_r(1, 5, -1), _r(3, 5, 0)],
        rules: _offSideRules,
        reason: 'upstream — Fold two levels (offSide true)',
      );
      _expectRanges(lines, <_Range>[
        _r(1, 5, -1),
        _r(3, 5, 0),
      ], reason: 'upstream — Fold two levels (offSide false)');
    });

    test('Fold three levels', () {
      const List<String> lines = <String>['A', '  A', '    A', '      A', 'A'];
      _expectRanges(
        lines,
        <_Range>[_r(1, 4, -1), _r(2, 4, 0), _r(3, 4, 1)],
        rules: _offSideRules,
        reason: 'upstream — Fold three levels (offSide true)',
      );
      _expectRanges(lines, <_Range>[
        _r(1, 4, -1),
        _r(2, 4, 0),
        _r(3, 4, 1),
      ], reason: 'upstream — Fold three levels (offSide false)');
    });

    test('Fold decreasing indent has no ranges', () {
      const List<String> lines = <String>['    A', '  A', 'A'];
      _expectRanges(
        lines,
        const <_Range>[],
        rules: _offSideRules,
        reason: 'upstream — Fold decreasing indent (offSide true)',
      );
      _expectRanges(
        lines,
        const <_Range>[],
        reason: 'upstream — Fold decreasing indent (offSide false)',
      );
    });

    test('Fold Java', () {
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
        <_Range>[_r(1, 9, -1), _r(2, 4, 0), _r(7, 8, 0), _r(11, 12, -1)],
        reason: 'upstream — Fold Java',
      );
    });

    test('Fold Javadoc', () {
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
        <_Range>[_r(1, 3, -1), _r(4, 6, -1)],
        reason: 'upstream — Fold Javadoc',
      );
    });

    test('Fold Whitespace Java', () {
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
        <_Range>[_r(1, 7, -1), _r(3, 5, 0)],
        reason: 'upstream — Fold Whitespace Java',
      );
    });

    test('Fold Whitespace Python (offSide true)', () {
      // Upstream's off-side fixture: blank/whitespace-only lines belong to the
      // previous block in the bottom-up scan, so the `def a:` block ends at
      // line 5 and the `def b:` block ends at line 5 too.
      _expectRanges(
        <String>[
          /* 1*/ 'def a:',
          /* 2*/ '  pass',
          /* 3*/ '   ',
          /* 4*/ '  def b:',
          /* 5*/ '    pass',
          /* 6*/ '  ',
          /* 7*/ '      ',
          /* 8*/ 'def c: # since there was a deintent here',
        ],
        <_Range>[_r(1, 5, -1), _r(4, 5, 0)],
        rules: _offSideRules,
        reason: 'upstream — Fold Whitespace Python',
      );
      // The algorithm with offSide: false keeps the trailing whitespace runs
      // inside the blocks, extending both to line 7. Not an upstream fixture
      // but fixed by the same code path and covered by the sticky parity
      // comparison below.
      _expectRanges(
        <String>[
          'def a:',
          '  pass',
          '   ',
          '  def b:',
          '    pass',
          '  ',
          '      ',
          'def c: # since there was a deintent here',
        ],
        <_Range>[_r(1, 7, -1), _r(4, 7, 0)],
        reason: 'offSide false: trailing whitespace stays inside both blocks',
      );
    });

    test('Fold Tabs', () {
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
        <_Range>[_r(1, 7, -1), _r(3, 5, 0)],
        reason: 'upstream — Fold Tabs',
      );
    });
  });

  // ---------------------------------------------------------------------
  // Upstream marker fixtures (`indentRangeProvider.test.ts:150-334`)
  // ---------------------------------------------------------------------
  group('indentRangeProvider marker fixtures (folding path)', () {
    test('Inside region, indented', () {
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
        <_Range>[_r(1, 7, -1), _r(2, 7, 0), _r(3, 5, 1)],
        rules: _markerRules,
        reason: 'upstream — Inside region, indented',
      );
    });

    test('Inside region, not indented', () {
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
        <_Range>[_r(2, 7, -1), _r(3, 6, 0)],
        rules: _markerRules,
        reason: 'upstream — Inside region, not indented',
      );
    });

    test('Empty Regions', () {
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
        <_Range>[_r(2, 3, -1), _r(4, 6, -1)],
        rules: _markerRules,
        reason: 'upstream — Empty Regions',
      );
    });

    test('Nested Regions', () {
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
        <_Range>[_r(2, 6, -1), _r(3, 5, 0)],
        rules: _markerRules,
        reason: 'upstream — Nested Regions',
      );
    });

    test('Nested Regions 2', () {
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
        <_Range>[_r(1, 8, -1), _r(2, 8, 0), _r(4, 6, 1)],
        rules: _markerRules,
        reason: 'upstream — Nested Regions 2',
      );
    });

    test('Incomplete Regions', () {
      _expectRanges(
        <String>[
          /* 1*/ 'class A {',
          /* 2*/ '#region',
          /* 3*/ '  // comment',
          /* 4*/ '}',
        ],
        <_Range>[_r(2, 3, -1)],
        rules: _markerRules,
        reason: 'upstream — Incomplete Regions',
      );
    });

    test('Incomplete Regions 2', () {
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
        <_Range>[_r(3, 7, -1), _r(4, 6, 0)],
        rules: _markerRules,
        reason: 'upstream — Incomplete Regions 2',
      );
    });

    test('Indented region before', () {
      _expectRanges(
        <String>[
          /* 1*/ 'if (x)',
          /* 2*/ '  return;',
          /* 3*/ '',
          /* 4*/ '#region',
          /* 5*/ '  // comment',
          /* 6*/ '#endregion',
        ],
        <_Range>[_r(1, 3, -1), _r(4, 6, -1)],
        rules: _markerRules,
        reason: 'upstream — Indented region before',
      );
    });

    test('Indented region before 2', () {
      _expectRanges(
        <String>[
          /* 1*/ 'if (x)',
          /* 2*/ '  log();',
          /* 3*/ '',
          /* 4*/ '    #region',
          /* 5*/ '      // comment',
          /* 6*/ '    #endregion',
          /* 7*/ '}',
        ],
        <_Range>[_r(1, 6, -1), _r(2, 6, 0), _r(4, 6, 1)],
        rules: _markerRules,
        reason: 'upstream — Indented region before 2',
      );
    });

    test('Indented region in-between', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '  if (x)',
          /* 4*/ '    return;',
          /* 5*/ '',
          /* 6*/ '#endregion',
        ],
        <_Range>[_r(1, 6, -1), _r(3, 5, 0)],
        rules: _markerRules,
        reason: 'upstream — Indented region in-between',
      );
    });

    test('Indented region after', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  // comment',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '  if (x)',
          /* 6*/ '    return;',
        ],
        <_Range>[_r(1, 4, -1), _r(5, 6, -1)],
        rules: _markerRules,
        reason: 'upstream — Indented region after',
      );
    });

    test('With off-side', () {
      _expectRanges(
        <String>[
          /* 1*/ '#region',
          /* 2*/ '  ',
          /* 3*/ '',
          /* 4*/ '#endregion',
          /* 5*/ '',
        ],
        <_Range>[_r(1, 4, -1)],
        rules: _offSideMarkerRules,
        reason: 'upstream — With off-side',
      );
    });

    test('Nested with off-side', () {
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
        <_Range>[_r(1, 7, -1), _r(3, 5, 0)],
        rules: _offSideMarkerRules,
        reason: 'upstream — Nested with off-side',
      );
    });

    test('Issue 35981', () {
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
        <_Range>[_r(1, 4, -1), _r(2, 4, 0), _r(7, 8, -1)],
        rules: _markerRules,
        reason: 'upstream — Issue 35981',
      );
    });

    test('Misspelled Markers', () {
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
        const <_Range>[],
        rules: _offSideMarkerRules,
        reason: 'upstream — Misspelled Markers',
      );
    });

    test('Issue 79359', () {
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
        <_Range>[_r(1, 9, -1), _r(3, 4, 0), _r(6, 7, 0)],
        rules: _offSideMarkerRules,
        reason: 'upstream — Issue 79359',
      );
    });
  });

  // ---------------------------------------------------------------------
  // Upstream `Markers with stateful flags` (`indentRangeProvider.test.ts:
  // 335-371`) plus the flag-mapping edge cases.
  // ---------------------------------------------------------------------
  group('FoldingMarkers flags (JS RegExp flags mapped to Dart)', () {
    const List<String> statefulLines = <String>[
      '#region',
      'content',
      '#endregion',
    ];

    test('upstream: equal global flags, both lowercase match', () {
      _expectRanges(
        statefulLines,
        <_Range>[_r(1, 3, -1)],
        rules: FoldingRules(
          markers: FoldingMarkers(
            start: _regionStart,
            end: _regionEnd,
            startFlags: 'g',
            endFlags: 'g',
          ),
        ),
        reason: 'upstream — Markers with stateful flags fixture 1',
      );
    });

    test(
      'upstream: start case-insensitive, end case-sensitive (flags differ)',
      () {
        _expectRanges(
          <String>['#REGION', 'content', '#endregion'],
          <_Range>[_r(1, 3, -1)],
          rules: FoldingRules(
            markers: FoldingMarkers(
              start: _regionStart,
              end: _regionEnd,
              startFlags: 'gi',
              endFlags: 'g',
            ),
          ),
          reason: 'upstream — Markers with stateful flags fixture 2',
        );
      },
    );

    test('upstream: end flags without i do not match uppercase', () {
      _expectRanges(
        <String>['#REGION', 'content', '#ENDREGION'],
        const <_Range>[],
        rules: FoldingRules(
          markers: FoldingMarkers(
            start: _regionStart,
            end: _regionEnd,
            startFlags: 'gi',
            endFlags: 'g',
          ),
        ),
        reason: 'upstream — Markers with stateful flags fixture 3',
      );
    });

    test('upstream: start flags without i do not match uppercase', () {
      _expectRanges(
        <String>['#REGION', 'content', '#ENDREGION'],
        const <_Range>[],
        rules: FoldingRules(
          markers: FoldingMarkers(
            start: _regionStart,
            end: _regionEnd,
            startFlags: 'g',
            endFlags: 'gi',
          ),
        ),
        reason: 'upstream — Markers with stateful flags fixture 4',
      );
    });

    test(
      'global lastIndex is reset before every line: no leak inside a document',
      () {
        // The source is not `^`-anchored, so a global regex's `lastIndex` would
        // sit after the first match. If it leaked to the next line, the end
        // marker at index 0 would be missed. Upstream resets lastIndex = 0
        // before every line, so both regions close at their end marker.
        _expectRanges(
          <String>[
            '  #region foo',
            '#endregion',
            '  #region bar',
            '#endregion',
          ],
          <_Range>[_r(1, 2, -1), _r(3, 4, -1)],
          rules: const FoldingRules(
            markers: FoldingMarkers(
              start: '#region',
              end: '#endregion',
              startFlags: 'g',
              endFlags: 'g',
            ),
          ),
          reason:
              'upstream computeRanges resets pattern.lastIndex = 0 per line',
        );
        // Control: identical sources without flags produce the same ranges
        // (the g flag must not change the per-line answer).
        _expectRanges(
          <String>[
            '  #region foo',
            '#endregion',
            '  #region bar',
            '#endregion',
          ],
          <_Range>[_r(1, 2, -1), _r(3, 4, -1)],
          rules: const FoldingRules(
            markers: FoldingMarkers(start: '#region', end: '#endregion'),
          ),
          reason: 'control: no flags yields the same ranges',
        );
      },
    );

    test('sticky y requires a match at index 0 (Dart has no sticky mode)', () {
      // `#endregion` matches at index 2 of line 3; with `y` (lastIndex = 0)
      // upstream's regex only tries position 0, so line 3 is NOT an end
      // marker and the region closes on line 4 instead.
      const FoldingRules stickyRules = FoldingRules(
        markers: FoldingMarkers(
          start: '#region',
          end: '#endregion',
          startFlags: 'y',
          endFlags: 'y',
        ),
      );
      _expectRanges(
        <String>['#region', 'content', '  #endregion', '#endregion'],
        <_Range>[_r(1, 4, -1), _r(2, 3, 0)],
        rules: stickyRules,
        reason: 'upstream y flag: match must start at lastIndex 0',
      );
      // Control with `g` (searches from 0, not sticky): line 3 closes the
      // region, leaving the final end marker unmatched.
      _expectRanges(
        <String>['#region', 'content', '  #endregion', '#endregion'],
        <_Range>[_r(1, 3, -1)],
        rules: const FoldingRules(
          markers: FoldingMarkers(
            start: '#region',
            end: '#endregion',
            startFlags: 'g',
            endFlags: 'g',
          ),
        ),
        reason: 'global regex searches from 0, so the indented end matches',
      );
    });

    test('flags are compared in canonical JS order (ig == gi)', () {
      // Upstream compares `start.flags === end.flags`; JS `.flags` returns the
      // canonical alphabetical order, so `/.../ig` and `/.../gi` are equal
      // and take the COMBINED branch `(start)|(?:end)`. On a line containing
      // both markers the combined regex returns the EARLIEST match (here the
      // end marker at index 2), while the separate branch tests `start` first
      // and would classify the line as a start marker. Upstream's combined
      // branch is only observable through that difference.
      const List<String> lines = <String>[
        '#region',
        'x #endregion y #region z',
        'content',
      ];
      _expectRanges(
        lines,
        <_Range>[_r(1, 2, -1)],
        rules: const FoldingRules(
          markers: FoldingMarkers(
            start: '#region',
            end: '#endregion',
            startFlags: 'ig',
            endFlags: 'gi',
          ),
        ),
        reason:
            'canonical flags equal -> combined alternation (first match wins)',
      );
      // Different flags (i only vs g only) take the separate branch: start is
      // tested first and matches the later `#region`, so line 2 is a start
      // marker (no end marker above -> regular line) and nothing folds.
      _expectRanges(
        lines,
        const <_Range>[],
        rules: const FoldingRules(
          markers: FoldingMarkers(
            start: '#region',
            end: '#endregion',
            startFlags: 'ig',
            endFlags: 'g',
          ),
        ),
        reason: 'different flags -> separate start/end tests, start wins',
      );
    });

    test('d flag (hasIndices) is accepted and does not affect matching', () {
      final Document model = Document.create(statefulLines.join('\n'));
      addTearDown(model.dispose);
      final List<MonacoFoldingRange> ranges = computeIndentRanges(
        model,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: _regionStart,
            end: _regionEnd,
            startFlags: 'd',
            endFlags: 'd',
          ),
        ),
      );
      expect(_pairs(ranges), <(int, int)>[(1, 3)]);
    });

    test('s and u flags are accepted and still fold the region', () {
      final Document model = Document.create(statefulLines.join('\n'));
      addTearDown(model.dispose);
      final List<MonacoFoldingRange> ranges = computeIndentRanges(
        model,
        tabSize: 4,
        foldingRules: const FoldingRules(
          markers: FoldingMarkers(
            start: _regionStart,
            end: _regionEnd,
            startFlags: 'su',
            endFlags: 'su',
          ),
        ),
      );
      expect(_pairs(ranges), <(int, int)>[(1, 3)]);
    });

    test('stateful flags do not leak across documents or repeated scans', () {
      const FoldingRules rules = FoldingRules(
        markers: FoldingMarkers(
          start: '#region',
          end: '#endregion',
          startFlags: 'g',
          endFlags: 'g',
        ),
      );
      final List<String> a = <String>[
        '  #region a',
        '#endregion',
        '  #region a2',
        '#endregion',
      ];
      final List<String> b = <String>['  #region b', '#endregion'];
      // Same `FoldingRules` instance (and therefore the same source/flags)
      // reused across documents in interleaved order, both repeatedly: every
      // scan must produce the same answer as a fresh scan (Dart RegExp has no
      // lastIndex; the matcher resets state per line by construction).
      for (int round = 0; round < 2; round++) {
        expect(_foldingPairs(a, rules: rules), <(int, int)>[
          (1, 2),
          (3, 4),
        ], reason: 'document A round $round');
        expect(_foldingPairs(b, rules: rules), <(int, int)>[
          (1, 2),
        ], reason: 'document B round $round');
      }
    });

    test('computeIndentRangesFromLines matches the Document path (flags incl.)', () {
      // The line-list entry point is what the sticky `computeIndentationScopes`
      // can delegate to; it must run the exact same scanner and collector.
      const FoldingRules rules = FoldingRules(
        markers: FoldingMarkers(
          start: '#region',
          end: '#endregion',
          startFlags: 'g',
          endFlags: 'g',
        ),
      );
      const List<String> lines = <String>[
        '  #region a',
        '#endregion',
        '  #region b',
        '#endregion',
      ];
      final Document model = Document.create(lines.join('\n'));
      addTearDown(model.dispose);
      expect(
        _pairs(
          computeIndentRangesFromLines(lines, tabSize: 4, foldingRules: rules),
        ),
        _pairs(computeIndentRanges(model, tabSize: 4, foldingRules: rules)),
      );
      expect(
        _pairs(
          computeIndentRangesFromLines(lines, tabSize: 4, foldingRules: rules),
        ),
        <(int, int)>[(1, 2), (3, 4)],
      );
      // Limits flow through the line-list variant identically.
      for (final int limit in <int>[0, 1, 2, 3]) {
        expect(
          _pairs(
            computeIndentRangesFromLines(
              lines,
              tabSize: 4,
              foldingRules: rules,
              foldingMaximumRegions: limit,
            ),
          ),
          _pairs(
            computeIndentRanges(
              model,
              tabSize: 4,
              foldingRules: rules,
              foldingMaximumRegions: limit,
            ),
          ),
          reason: 'line-list path parity at limit $limit',
        );
      }
    });

    test(
      'invalid, duplicated and conflicting JS flags throw FormatException',
      () {
        final Document model = Document.create(statefulLines.join('\n'));
        addTearDown(model.dispose);
        for (final String bad in <String>['q', 'gg', 'uv']) {
          expect(
            () => computeIndentRanges(
              model,
              tabSize: 4,
              foldingRules: FoldingRules(
                markers: FoldingMarkers(
                  start: _regionStart,
                  end: _regionEnd,
                  startFlags: bad,
                  endFlags: '',
                ),
              ),
            ),
            throwsA(isA<FormatException>()),
            reason: 'startFlags "$bad" should be rejected like JS SyntaxError',
          );
        }
        // `endFlags` is validated too (even when the start would never match).
        expect(
          () => computeIndentRanges(
            model,
            tabSize: 4,
            foldingRules: const FoldingRules(
              markers: FoldingMarkers(
                start: _regionStart,
                end: _regionEnd,
                endFlags: 'x',
              ),
            ),
          ),
          throwsA(isA<FormatException>()),
        );
        // An empty flags string is valid (the default original markers).
        expect(
          computeIndentRanges(model, tabSize: 4, foldingRules: _markerRules),
          hasLength(1),
        );
      },
    );

    test('FoldingMarkers.hasSameFlags / copyWith', () {
      const FoldingMarkers markers = FoldingMarkers(
        start: 'a',
        end: 'b',
        startFlags: 'g',
        endFlags: 'i',
      );
      expect(markers.hasSameFlags, isFalse);
      expect(markers.copyWith(endFlags: 'g').hasSameFlags, isTrue);
      expect(markers.copyWith(start: 'x').start, 'x');
      expect(markers.copyWith(startFlags: 'gi').startFlags, 'gi');
      expect(markers.copyWith(end: 'y').end, 'y');
      // Upstream compares the canonical JS `.flags` strings: ig == gi.
      const FoldingMarkers reordered = FoldingMarkers(
        start: 'a',
        end: 'b',
        startFlags: 'ig',
        endFlags: 'gi',
      );
      expect(reordered.hasSameFlags, isTrue);
      expect(reordered.startFlags, 'ig', reason: 'raw strings preserved');
    });
  });

  // ---------------------------------------------------------------------
  // (2) Indentation collector internal limit
  // ---------------------------------------------------------------------
  group('RangesCollector internal limit (indentFold.test.ts:22-80)', () {
    // Upstream `Limit by indent`: 16 lines, 9 ranges over 4 indent depths
    // (r8 at indent 17 is the deepest, r5/r6/r7 at 8/8/2... see upstream).
    const List<String> lines = <String>[
      /* 1*/ 'A',
      /* 2*/ '  A',
      /* 3*/ '  A',
      /* 4*/ '    A',
      /* 5*/ '      A',
      /* 6*/ '    A',
      /* 7*/ '      A',
      /* 8*/ '      A',
      /* 9*/ '         A',
      /*10*/ '      A',
      /*11*/ '         A',
      /*12*/ '  A',
      /*13*/ '              A',
      /*14*/ '                 A',
      /*15*/ 'A',
      /*16*/ '  A',
    ];
    const (int, int) r1 = (1, 14);
    const (int, int) r2 = (3, 11);
    const (int, int) r3 = (4, 5);
    const (int, int) r4 = (6, 11);
    const (int, int) r5 = (8, 9);
    const (int, int) r6 = (10, 11);
    const (int, int) r7 = (12, 14);
    const (int, int) r8 = (13, 14);
    const (int, int) r9 = (15, 16);

    test('1000 and 9 keep every range', () {
      for (final int limit in <int>[1000, 9]) {
        expect(
          _foldingPairs(lines, rules: _offSideRules, limit: limit),
          <(int, int)>[r1, r2, r3, r4, r5, r6, r7, r8, r9],
          reason: 'upstream Limit by indent — limit $limit',
        );
      }
    });

    test('8 removes the deepest indent level only', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 8), <(int, int)>[
        r1,
        r2,
        r3,
        r4,
        r5,
        r6,
        r7,
        r9,
      ], reason: 'upstream Limit by indent — limit 8');
    });

    test('7 removes indent 17 and one of the indent 11 ranges', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 7), <(int, int)>[
        r1,
        r2,
        r3,
        r4,
        r5,
        r7,
        r9,
      ], reason: 'upstream Limit by indent — limit 7');
    });

    test('6 removes indent 11 entirely', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 6), <(int, int)>[
        r1,
        r2,
        r3,
        r4,
        r7,
        r9,
      ], reason: 'upstream Limit by indent — limit 6');
    });

    test('5 removes one of the indent 8 ranges', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 5), <(int, int)>[
        r1,
        r2,
        r3,
        r7,
        r9,
      ], reason: 'upstream Limit by indent — limit 5');
    });

    test('4 removes indent 8 entirely', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 4), <(int, int)>[
        r1,
        r2,
        r7,
        r9,
      ], reason: 'upstream Limit by indent — limit 4');
    });

    test('3 keeps the two indent-0 ranges and one indent-2 range', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 3), <(int, int)>[
        r1,
        r2,
        r9,
      ], reason: 'upstream Limit by indent — limit 3');
    });

    test('2 keeps the indent-0 ranges', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 2), <(int, int)>[
        r1,
        r9,
      ], reason: 'upstream Limit by indent — limit 2');
    });

    test('1 keeps only the first indent-0 range; 0 keeps nothing', () {
      expect(_foldingPairs(lines, rules: _offSideRules, limit: 1), <(int, int)>[
        r1,
      ], reason: 'upstream Limit by indent — limit 1');
      expect(
        _foldingPairs(lines, rules: _offSideRules, limit: 0),
        isEmpty,
        reason: 'upstream Limit by indent — limit 0',
      );
    });

    test('Java fixture: limit 4/3/2/1/0 keeps the shallow indent levels', () {
      const List<String> java = <String>[
        'class A {',
        '  void foo() {',
        '    console.log();',
        '    console.log();',
        '  }',
        '',
        '  void bar() {',
        '    console.log();',
        '  }',
        '}',
        'interface B {',
        '  void bar();',
        '}',
      ];
      expect(_foldingPairs(java, limit: 4), <(int, int)>[
        (1, 9),
        (2, 4),
        (7, 8),
        (11, 12),
      ]);
      expect(_foldingPairs(java, limit: 3), <(int, int)>[
        (1, 9),
        (2, 4),
        (11, 12),
      ]);
      expect(_foldingPairs(java, limit: 2), <(int, int)>[(1, 9), (11, 12)]);
      expect(_foldingPairs(java, limit: 1), <(int, int)>[(1, 9)]);
      expect(_foldingPairs(java, limit: 0), isEmpty);
    });

    test('a limit at or above the collected count keeps everything (even with markers)', () {
      const List<String> lines = <String>[
        '#region',
        'a',
        'b',
        '#endregion',
        '#region',
        'c',
        '#endregion',
      ];
      expect(
        _foldingPairs(lines, rules: _markerRules, limit: 2),
        _foldingPairs(lines, rules: _markerRules),
      );
      expect(
        _foldingPairs(lines, rules: _markerRules, limit: 1000),
        <(int, int)>[(1, 4), (5, 7)],
      );
    });

    test('RangesCollector.toIndentRanges recomputes start-line indents from content', () {
      final FoldingRangesCollector collector = FoldingRangesCollector(limit: 3);
      // Bottom-up insertion (descending starts); starts 7, 5, 3, 1 have
      // indents 2, 2, 1, 0 respectively.
      collector.insertFirst(7, 8, 2);
      collector.insertFirst(5, 6, 2);
      collector.insertFirst(3, 4, 1);
      collector.insertFirst(1, 4, 0);
      expect(collector.length, 4);
      final Document model = Document.create(
        <String>[
          'a', // 1 -> indent 0
          '', // 2
          ' c', // 3 -> indent 1
          '', // 4
          '  e', // 5 -> indent 2
          '', // 6
          '  g', // 7 -> indent 2
        ].join('\n'),
      );
      addTearDown(model.dispose);
      // occurrences: {0: 1, 1: 1, 2: 2}; maxIndent 2, entries 2 (indents 0,1);
      // ascending order: (1,4) and (3,4) are below maxIndent, (5,6) fills the
      // boundary slot, (7,8) does not.
      expect(_pairs(collector.toIndentRanges(model, tabSize: 4)), <(int, int)>[
        (1, 4),
        (3, 4),
        (5, 6),
      ]);
      // A non-positive limit keeps nothing (upstream limit: 0 arrays).
      final FoldingRangesCollector zero = FoldingRangesCollector(limit: 0);
      zero.insertFirst(1, 4, 0);
      expect(zero.toIndentRanges(model, tabSize: 4), isEmpty);
      // The unfiltered path reverses bottom-up insertion (ascending starts).
      final FoldingRangesCollector all = FoldingRangesCollector(limit: 10);
      all.insertFirst(7, 8, 2);
      all.insertFirst(1, 4, 0);
      expect(_pairs(all.toIndentRanges(model, tabSize: 4)), <(int, int)>[
        (1, 4),
        (7, 8),
      ]);
    });

    test('regions past MAX_LINE_NUMBER are dropped, the boundary is kept', () {
      final FoldingRangesCollector collector = FoldingRangesCollector();
      // Upstream `MAX_LINE_NUMBER = 0xFFFFFF` (`foldingRanges.ts:34`).
      collector.insertFirst(0x1000000, 0x1000000, 0);
      expect(collector.length, 0);
      collector.insertFirst(_maxLineNumber, _maxLineNumber, 0);
      expect(collector.length, 1);
      // Only the start line is past the limit: also dropped.
      collector.insertFirst(0x1000000, 2, 0);
      expect(collector.length, 1);
      // Only the end line is past the limit: also dropped.
      collector.insertFirst(2, 0x1000000, 0);
      expect(collector.length, 1);
    });

    test('deep nesting: indent histogram, not tree depth, selects the kept ranges', () {
      // Ranges: (1,6) indent 0, (2,5) indent 2, (3,4) indent 4, (7,8) indent 0
      // (4 levels deep). The histogram counts indent 0 -> 2 and indents 2/4
      // -> 1 each. With limit 3 only the indent-0 ranges plus the single
      // indent-2 range fit; the indent-4 range is dropped — proof that the
      // collector's indent histogram is used rather than tree depth.
      const List<String> lines = <String>[
        'A',
        '  a',
        '    b',
        '      c',
        '    d',
        '  e',
        'F',
        '  g',
      ];
      expect(_foldingPairs(lines), <(int, int)>[
        (1, 6),
        (2, 5),
        (3, 4),
        (7, 8),
      ]);
      for (final int limit in <int>[0, 1, 2, 3, 4, 5]) {
        expect(
          _foldingPairs(lines, limit: limit),
          _pairsOf(
            sticky.computeIndentationScopes(
              lines,
              tabSize: 4,
              foldingMaximumRegions: limit,
            ),
          ),
          reason:
              'folding and sticky indent paths must share the collector '
              'limit (limit $limit)',
        );
      }
      expect(_foldingPairs(lines, limit: 2), <(int, int)>[
        (1, 6),
        (7, 8),
      ], reason: 'only the indent-0 ranges survive a limit of 2');
      expect(_foldingPairs(lines, limit: 3), <(int, int)>[
        (1, 6),
        (2, 5),
        (7, 8),
      ], reason: 'boundary indent level 2 is filled in ascending start order');
    });

    test(
      'indents >= 1000 are not counted in the histogram (indent < 1000 guard)',
      () {
        final String deep = ' ' * 1000;
        const List<String> top = <String>['A', 'D'];
        final List<String> lines = <String>[
          top[0],
          '$deep  a',
          '$deep  b',
          top[1],
          '$deep  c',
          '$deep  d',
        ];
        // Indents: 0 (two start lines), 1000 (two start lines); the collector
        // histogram only sees indent 0 -> `_indentOccurrences.length == 1`, so
        // the boundary maxIndent is 1: only the indent-0 ranges (1,3),(4,6)
        // survive a limit of 2; deep ranges with indent 1000 are dropped.
        expect(_foldingPairs(lines, limit: 2), <(int, int)>[(1, 3), (4, 6)]);
        // parity with sticky for limits 0..2
        for (final int limit in <int>[0, 1, 2]) {
          expect(
            _foldingPairs(lines, limit: limit),
            _pairsOf(
              sticky.computeIndentationScopes(
                lines,
                tabSize: 4,
                foldingMaximumRegions: limit,
              ),
            ),
            reason: 'sticky parity for >= 1000 indents at limit $limit',
          );
        }
      },
    );
  });

  // ---------------------------------------------------------------------
  // Code + sticky indentation paths agree on the upstream fixtures/limits
  // ---------------------------------------------------------------------
  group('folding path == sticky path parity (indentation fixtures)', () {
    test('all upstream indentation and non-stateful marker fixtures', () {
      final List<({String name, List<String> lines, FoldingRules? rules})>
      fixtures = <({String name, List<String> lines, FoldingRules? rules})>[
        (
          name: 'one level',
          lines: <String>['A', '  A', '  A', '  A'],
          rules: null,
        ),
        (
          name: 'two levels',
          lines: <String>['A', '  A', '  A', '    A', '    A'],
          rules: null,
        ),
        (
          name: 'three levels',
          lines: <String>['A', '  A', '    A', '      A', 'A'],
          rules: null,
        ),
        (
          name: 'Java',
          lines: <String>[
            'class A {',
            '  void foo() {',
            '    console.log();',
            '    console.log();',
            '  }',
            '',
            '  void bar() {',
            '    console.log();',
            '  }',
            '}',
            'interface B {',
            '  void bar();',
            '}',
          ],
          rules: null,
        ),
        (
          name: 'markers nested',
          lines: <String>[
            'var x;',
            '#region',
            '#region',
            '',
            '#endregion',
            '#endregion',
            'var y;',
          ],
          rules: _markerRules,
        ),
        (
          name: 'markers Java-shaped',
          lines: <String>[
            'class A {',
            '  #region',
            '',
            '  #region',
            '',
            '  #endregion',
            '  // comment',
            '  #endregion',
            '}',
          ],
          rules: _markerRules,
        ),
        (
          name: 'issue 79359',
          lines: <String>[
            '#region',
            '',
            'class A',
            '  foo',
            '',
            'class A',
            '  foo',
            '',
            '#endregion',
          ],
          rules: _offSideMarkerRules,
        ),
        (
          name: 'Python off-side',
          lines: <String>[
            'def a:',
            '  pass',
            '   ',
            '  def b:',
            '    pass',
            '  ',
            '      ',
            'def c:',
          ],
          rules: _offSideRules,
        ),
      ];
      for (final fixture in fixtures) {
        expect(
          _foldingRanges(fixture.lines, rules: fixture.rules),
          _stickyRanges(fixture.lines, rules: fixture.rules),
          reason: 'folding/sticky parity — ${fixture.name}',
        );
      }
    });
  });

  // ---------------------------------------------------------------------
  // (3) Pure `sanitizeFoldingRanges` == upstream `sanitizeRanges`
  // ---------------------------------------------------------------------
  group('sanitizeFoldingRanges (upstream syntaxRangeProvider.ts:91-210)', () {
    test('syntaxFold.test.ts Limit by nesting level (1000..0)', () {
      // upstream `syntaxFold.test.ts:35-110`: r1..r8 nest, r9 is a sibling.
      final List<MonacoFoldingRange> ranges = <MonacoFoldingRange>[
        _mr(1, 20, rank: 0), // r1 level 0
        _mr(3, 19, rank: 0), // r2 level 1
        _mr(4, 5, rank: 0), // r3 level 2
        _mr(7, 18, rank: 0), // r4 level 2
        _mr(9, 10, rank: 0), // r5 level 3
        _mr(12, 17, rank: 0), // r6 level 4
        _mr(13, 16, rank: 0), // r7 level 5
        _mr(14, 15, rank: 0), // r8 level 6
        _mr(22, 23, rank: 0), // r9 level 0
      ];
      const (int, int) r1 = (1, 20);
      const (int, int) r2 = (3, 19);
      const (int, int) r3 = (4, 5);
      const (int, int) r4 = (7, 18);
      const (int, int) r5 = (9, 10);
      const (int, int) r6 = (12, 17);
      const (int, int) r7 = (13, 16);
      const (int, int) r8 = (14, 15);
      const (int, int) r9 = (22, 23);
      final Map<int, List<(int, int)>> expected = <int, List<(int, int)>>{
        1000: <(int, int)>[r1, r2, r3, r4, r5, r6, r7, r8, r9],
        9: <(int, int)>[r1, r2, r3, r4, r5, r6, r7, r8, r9],
        8: <(int, int)>[r1, r2, r3, r4, r5, r6, r7, r9],
        7: <(int, int)>[r1, r2, r3, r4, r5, r6, r9],
        6: <(int, int)>[r1, r2, r3, r4, r5, r9],
        5: <(int, int)>[r1, r2, r3, r4, r9],
        4: <(int, int)>[r1, r2, r3, r9],
        3: <(int, int)>[r1, r2, r9],
        2: <(int, int)>[r1, r9],
        1: <(int, int)>[r1],
        0: <(int, int)>[],
      };
      for (final MapEntry<int, List<(int, int)>> entry in expected.entries) {
        expect(
          _pairs(sanitizeFoldingRanges(ranges, limit: entry.key)),
          entry.value,
          reason: 'upstream Limit by nesting level — limit ${entry.key}',
        );
      }
    });

    test(
      'equal start lines: only the first after start/rank sort survives',
      () {
        // upstream `sanitizeRanges`: `if (entry.start > top.start)` — equal
        // starts add nothing. Sort is by start then rank.
        expect(
          _pairs(
            sanitizeFoldingRanges(<MonacoFoldingRange>[
              _mr(1, 10, rank: 2),
              _mr(1, 5, rank: 1),
              _mr(2, 4, rank: 0),
            ]),
          ),
          <(int, int)>[(1, 5), (2, 4)],
          reason: 'rank 1 wins the equal start over rank 2; (2,4) is nested',
        );
        // A range with the same start as the current `top` is skipped even if
        // it extends further (only the first ranked/longer? no: first by sort).
        expect(
          _pairs(
            sanitizeFoldingRanges(<MonacoFoldingRange>[
              _mr(1, 10, rank: 0),
              _mr(1, 20, rank: 1),
              _mr(2, 4, rank: 0),
            ]),
          ),
          <(int, int)>[(1, 10), (2, 4)],
          reason: 'equal start keeps the higher-ranked (first) range only',
        );
        // Out-of-order input is sorted by start; a second range with the same
        // start as the current top is dropped even when it arrived first.
        expect(
          _pairs(
            sanitizeFoldingRanges(<MonacoFoldingRange>[
              _mr(2, 9, rank: 0),
              _mr(1, 10, rank: 0),
              _mr(2, 4, rank: 1),
            ]),
          ),
          <(int, int)>[(1, 10), (2, 9)],
          reason: 'sort first, then compare each entry against the current top',
        );
      },
    );

    test(
      'crossing ranges are kept at the current nesting level, not dropped',
      () {
        // [1,4] is top; [2,8] starts inside it and ends after it (a crossing
        // range). Upstream adds it with `previous.length` (= 0) WITHOUT
        // replacing top, so [3,5] is also compared with top [1,4] and added at
        // level 0 too. All three are kept; a naive overlap filter would drop
        // some. With a limit of 2, the first two level-0 ranges are kept.
        final List<MonacoFoldingRange> crossing = <MonacoFoldingRange>[
          _mr(1, 4),
          _mr(2, 8),
          _mr(3, 5),
        ];
        expect(_pairs(sanitizeFoldingRanges(crossing, limit: 10)), <(int, int)>[
          (1, 4),
          (2, 8),
          (3, 5),
        ], reason: 'crossing ranges stay at top level (levels 0,0,0)');
        expect(_pairs(sanitizeFoldingRanges(crossing, limit: 2)), <(int, int)>[
          (1, 4),
          (2, 8),
        ], reason: 'all three are nesting level 0 -> boundary fills first two');
        // A range that starts after `top` ends pops the previous stack and is
        // added as a fresh top-level range at `previous.length` (0).
        final List<MonacoFoldingRange> afterEnd = <MonacoFoldingRange>[
          _mr(1, 4),
          _mr(2, 3),
          _mr(5, 8),
        ];
        expect(_pairs(sanitizeFoldingRanges(afterEnd)), <(int, int)>[
          (1, 4),
          (2, 3),
          (5, 8),
        ]);
        // levels: (1,4)=0, (2,3)=1, (5,8)=0 -> limit 2 keeps both level-0
        // ranges and drops the nested one.
        expect(_pairs(sanitizeFoldingRanges(afterEnd, limit: 2)), <(int, int)>[
          (1, 4),
          (5, 8),
        ], reason: 'limit 2 keeps both top-level ranges, not the nested one');
      },
    );

    test('overlap: a crossing range is kept, a range equal to top start is deduped', () {
      final List<MonacoFoldingRange> ranges = <MonacoFoldingRange>[
        _mr(1, 10),
        _mr(2, 8),
        _mr(3, 9), // overlaps (2,8) but crosses its end
        _mr(4, 5), // nested in top (2,8)
        _mr(
          2,
          4,
        ), // equal start to current top (2,8)? no: top is now (2,8) until (3,9)
      ];
      // Sorted: (1,10),(2,4),(2,8),(3,9),(4,5). Wait: equal start (2,4)
      // precedes (2,8) at the same rank, so it would become top. Give ranks
      // so (2,8) is ranked first among start 2: see the next expectation.
      expect(
        _pairs(
          sanitizeFoldingRanges(<MonacoFoldingRange>[
            _mr(1, 10),
            _mr(2, 8, rank: 0),
            _mr(2, 4, rank: 1),
            _mr(3, 9),
            _mr(4, 5),
          ]),
        ),
        <(int, int)>[(1, 10), (2, 8), (3, 9), (4, 5)],
        reason:
            'top [1,10] -> [2,8] (level1); [2,4] same start as top '
            'dropped; [3,9] crosses top (level1); [4,5] nested in [2,8] '
            '(level2)',
      );
      expect(
        _pairs(sanitizeFoldingRanges(ranges)),
        <(int, int)>[(1, 10), (2, 8), (3, 9), (4, 5)],
        reason:
            'without ranks the input order breaks the equal start: '
            '(2,8) is top, (2,4) is dropped, (3,9) crosses (2,8) -> kept at '
            'level 1, (4,5) is contained in (2,8) -> kept at level 2',
      );
    });

    test('all-invalid / impossible ranges: collect filter yields an empty list', () {
      // Upstream `collectSyntaxRanges` filter: start > 0, end > start,
      // end <= lineCount. With lineCount supplied the helper applies it.
      final List<MonacoFoldingRange> impossible = <MonacoFoldingRange>[
        _mr(0, 2), // start must be > 0
        _mr(2, 2), // end must be > start
        _mr(5, 4), // end must be > start
        _mr(4, 11), // end must be <= lineCount (10)
        _mr(-1, 4),
      ];
      expect(
        sanitizeFoldingRanges(impossible, lineCount: 10),
        isEmpty,
        reason: 'all ranges impossible -> sanitizeRanges([]) is empty',
      );
      expect(
        sanitizeFoldingRanges(impossible, lineCount: 10, limit: 0),
        isEmpty,
      );
      // Without a lineCount this is the bare sanitizeRanges step: it still
      // drops nothing except MAX_LINE_NUMBER (upstream sanitizeRanges does
      // not filter; the caller's collect step does).
      expect(
        _pairs(sanitizeFoldingRanges(impossible)),
        <(int, int)>[(-1, 4), (0, 2), (2, 2), (4, 11), (5, 4)],
        reason:
            'bare sanitizeRanges sorts; negative start sorts first and '
            'crossing/impossible ranges are kept as the caller did not filter',
      );
    });

    test(
      'impossible-only array from a provider is a valid empty result',
      () async {
        // `collectSyntaxRanges` initialises rangeData for any array result;
        // `sanitizeRanges([])` is a valid (empty) FoldingRegions, not null.
        final FoldingRangeService service = FoldingRangeService();
        service.registry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _Provider(<MonacoFoldingRange>[
            _mr(0, 2),
            _mr(2, 2),
            _mr(5, 4),
            _mr(4, 11),
          ]),
        );
        final MonacoEditorController controller = _controller(10);
        addTearDown(controller.dispose);
        final List<MonacoFoldingRange>? ranges = await service
            .provideFoldingRangesOrNull(controller: controller);
        expect(ranges, isNotNull);
        expect(ranges, isEmpty);
      },
    );

    test('kinds survive sanitation and truncation', () {
      final List<MonacoFoldingRange> ranges = <MonacoFoldingRange>[
        _mr(1, 12, kind: FoldingRangeKind.comment),
        _mr(2, 10, kind: FoldingRangeKind.imports),
        _mr(3, 4, kind: FoldingRangeKind.region),
        _mr(6, 7),
      ];
      final List<MonacoFoldingRange> kept = sanitizeFoldingRanges(
        ranges,
        limit: 2,
      );
      expect(_pairs(kept), <(int, int)>[
        (1, 12),
        (2, 10),
      ], reason: 'level 0 + first level 1 range fit the limit');
      expect(kept[0].kind, FoldingRangeKind.comment);
      expect(kept[1].kind, FoldingRangeKind.imports);
      // Rank is carried through so a caller (the semi host explicit list) can
      // map the kept ranges back to its sorted input entries by `rank`.
      final List<MonacoFoldingRange> ranked = sanitizeFoldingRanges(
        <MonacoFoldingRange>[
          _mr(5, 6, rank: 2),
          _mr(1, 10, rank: 0),
          _mr(2, 4, rank: 1),
        ],
      );
      expect(
        <int>[for (final MonacoFoldingRange r in ranked) r.rank],
        <int>[0, 1, 2],
        reason: 'output ranks are the input ranks, in start-line order',
      );
      // No limit: kind of every range is preserved.
      expect(
        sanitizeFoldingRanges(ranges)
            .map((MonacoFoldingRange r) => r.kind)
            .toList(),
        <FoldingRangeKind?>[
          FoldingRangeKind.comment,
          FoldingRangeKind.imports,
          FoldingRangeKind.region,
          null,
        ],
      );
    });

    test('input list is not mutated (pure helper)', () {
      final List<MonacoFoldingRange> input = <MonacoFoldingRange>[
        _mr(3, 5),
        _mr(1, 10),
        _mr(2, 4),
      ];
      final List<MonacoFoldingRange> before = List<MonacoFoldingRange>.of(
        input,
      );
      final List<MonacoFoldingRange> result = sanitizeFoldingRanges(input);
      expect(input, before, reason: 'caller list order/content unchanged');
      expect(identical(result, input), isFalse);
      expect(_pairs(result), <(int, int)>[(1, 10), (2, 4), (3, 5)]);
    });

    test('sanitizeFoldingRanges drops ranges past MAX_LINE_NUMBER', () {
      // `RangesCollector.add` (`syntaxRangeProvider.ts:111-113`): start or end
      // past `MAX_LINE_NUMBER` are silently dropped, even without lineCount.
      expect(
        _pairs(
          sanitizeFoldingRanges(<MonacoFoldingRange>[
            _mr(0xFFFFFE, _maxLineNumber),
            _mr(0x1000000, 0x1000001),
          ]),
        ),
        <(int, int)>[(0xFFFFFE, _maxLineNumber)],
      );
      expect(
        sanitizeFoldingRanges(<MonacoFoldingRange>[_mr(0x1000000, 0x1000001)]),
        isEmpty,
      );
    });

    test('deep nesting across the < 30 nesting-level histogram guard', () {
      // 40 nested ranges (levels 0..39): the collector counts only
      // `nestingLevel < 30` in `_nestingLevelCounts`
      // (`syntaxRangeProvider.ts:120-122`). With a limit of 35, upstream
      // keeps levels 0..29 (30 ranges), then the boundary level 30 contributes
      // its one range (the single chain has only one range at each level) ->
      // 31 kept; levels 31..39 are not counted in the histogram and are
      // dropped. (Without the `< 30` guard the histogram would reach level 34
      // and 35 ranges would survive.)
      final List<MonacoFoldingRange> nested = <MonacoFoldingRange>[
        for (int i = 0; i < 40; i++) _mr(i + 1, 100 - i),
      ];
      expect(_pairs(sanitizeFoldingRanges(nested, limit: 35)), <(int, int)>[
        for (int i = 0; i < 31; i++) (i + 1, 100 - i),
      ], reason: 'nesting levels >= 30 are absent from the histogram');
      expect(sanitizeFoldingRanges(nested, limit: 0), isEmpty);
    });

    test('service integration: sanitizeRanges pipeline + limit', () async {
      // A provider returning a crossing arrangement that the old port merge
      // (sort + equal-start dedupe only) would classify differently. The
      // upstream walk compares equal starts with the current `top`: after
      // [1,4] -> crossing [2,8] (top unchanged) another start-2 crossing
      // [2,5] is also added at level 0 rather than being deduped.
      final FoldingRangeService service = FoldingRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoFoldingRange>[
          _mr(1, 4, kind: FoldingRangeKind.comment),
          _mr(2, 8, rank: 0),
          _mr(2, 5, rank: 0),
        ]),
      );
      final MonacoEditorController controller = _controller(10);
      addTearDown(controller.dispose);
      final List<MonacoFoldingRange> ranges = await service
          .provideFoldingRanges(controller: controller);
      expect(
        _pairs(ranges),
        <(int, int)>[(1, 4), (2, 8), (2, 5)],
        reason:
            'upstream sanitizeRanges keeps crossing ranges and only '
            'dedupes starts against the current top',
      );
      expect(ranges.first.kind, FoldingRangeKind.comment);

      // Provider ranges go through the collector nesting-level limit via the
      // service's `foldingMaximumRegions` argument (upstream
      // SyntaxRangeProvider is constructed with the editor's RangesLimitReporter).
      final FoldingRangeService capped = FoldingRangeService();
      capped.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider(<MonacoFoldingRange>[
          _mr(1, 20),
          _mr(3, 19),
          _mr(4, 5),
          _mr(7, 18),
          _mr(9, 10),
          _mr(12, 17),
          _mr(13, 16),
          _mr(14, 15),
          _mr(22, 23),
        ]),
      );
      final MonacoEditorController wide = _controller(30);
      addTearDown(wide.dispose);
      expect(
        _pairs(
          await capped.provideFoldingRanges(
            controller: wide,
            foldingMaximumRegions: 4,
          ),
        ),
        <(int, int)>[(1, 20), (3, 19), (4, 5), (22, 23)],
        reason: 'syntaxFold.test.ts — limit 4',
      );
      expect(
        _pairs(
          await capped.provideFoldingRanges(
            controller: wide,
            foldingMaximumRegions: 1,
          ),
        ),
        <(int, int)>[(1, 20)],
      );
      expect(
        await capped.provideFoldingRanges(
          controller: wide,
          foldingMaximumRegions: 0,
        ),
        isEmpty,
      );
    });
  });
}

/// Convert sticky scopes into upstream `(start, end)` pairs for parity checks.
List<(int, int)> _pairsOf(List<sticky.StickyRange> scopes) => <(int, int)>[
  for (final sticky.StickyRange scope in scopes)
    (scope.startLineNumber, scope.endLineNumber),
];
