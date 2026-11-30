// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/indentRangeProvider.test.ts
// @bfbf12b
// Translated 1:1. Suite/test order and every expected range preserved.
//
// Scope note: the source uses `createTextModel(lines.join('\n'))` from
// `editor/test/common/testTextModel.ts` (still pending). Here a minimal
// [FakeTextModel] supplies exactly the ITextModel surface indentRangeProvider
// reads: lineCount, lineContent, tabSize (default 4, matching
// testTextModel.ts's ModelOptions default), languageId.
// The `Markers with stateful flags` case exercises `g`/`gi` flag combinations:
// Dart RegExp has no `.flags`, so `/g` -> isMultiLine:false + caseSensitive:true
// and `/gi` -> isMultiLine:false + caseSensitive:false reproduce each variant.
// ---------------------------------------------------------------------------

import '../../../../common/languages/language_configuration.dart'
    show FoldingMarkers;
import '../../browser/folding_ranges.dart' show FoldingRegions;
import '../../browser/indent_range_provider.dart'
    show
        ITextModelForIndentRanges,
        ITextModelOptionsForIndentRanges,
        computeRanges;

// ---------------------------------------------------------------------------
// Minimal model double (replaces createTextModel for this suite)
// ---------------------------------------------------------------------------

class _FakeOptions implements ITextModelOptionsForIndentRanges {
  _FakeOptions(this.tabSize);
  @override
  final int tabSize;
}

class FakeTextModel implements ITextModelForIndentRanges {
  FakeTextModel(String text, {this.tabSize = 4}) : _lines = text.split('\n');

  final List<String> _lines;
  final int tabSize;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  String getLanguageId() => 'plaintext';

  @override
  ITextModelOptionsForIndentRanges getOptions() => _FakeOptions(tabSize);
}

// 1:1: `interface ExpectedIndentRange`
class ExpectedIndentRange {
  ExpectedIndentRange(this.startLineNumber, this.endLineNumber, this.parentIndex);

  final int startLineNumber;
  final int endLineNumber;
  final int parentIndex;

  @override
  bool operator ==(Object other) =>
      other is ExpectedIndentRange &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumber == endLineNumber &&
      other.parentIndex == parentIndex;

  @override
  int get hashCode =>
      Object.hash(startLineNumber, endLineNumber, parentIndex);

  @override
  String toString() => '($startLineNumber,$endLineNumber,$parentIndex)';
}

/// 1:1: `function r(startLineNumber, endLineNumber, parentIndex, marker = false)`
ExpectedIndentRange r(int startLineNumber, int endLineNumber, int parentIndex,
        [bool marker = false]) =>
    ExpectedIndentRange(startLineNumber, endLineNumber, parentIndex);

/// 1:1: `function assertRanges(lines, expected, offside, markers?)`
void assertRanges(List<String> lines, List<ExpectedIndentRange> expected,
    bool offside, [FoldingMarkers? markers]) {
  final FakeTextModel model = FakeTextModel(lines.join('\n'));
  final FoldingRegions actual = computeRanges(model, offside, markers);

  final List<ExpectedIndentRange> actualRanges = <ExpectedIndentRange>[];
  for (int i = 0; i < actual.length; i++) {
    actualRanges.add(r(actual.getStartLineNumber(i),
        actual.getEndLineNumber(i), actual.getParentIndex(i)));
  }
  assert(_listEquals(actualRanges, expected),
      'expected $expected, got $actualRanges');
}

bool _listEquals(List<ExpectedIndentRange> a, List<ExpectedIndentRange> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// suite('Indentation Folding')
// ---------------------------------------------------------------------------

/// 1:1: `test('Fold one level')`
void testFoldOneLevel() {
  final List<String> range = <String>['A', '  A', '  A', '  A'];
  assertRanges(range, <ExpectedIndentRange>[r(1, 4, -1)], true);
  assertRanges(range, <ExpectedIndentRange>[r(1, 4, -1)], false);
}

/// 1:1: `test('Fold two levels')`
void testFoldTwoLevels() {
  final List<String> range = <String>['A', '  A', '  A', '    A', '    A'];
  assertRanges(range, <ExpectedIndentRange>[r(1, 5, -1), r(3, 5, 0)], true);
  assertRanges(range, <ExpectedIndentRange>[r(1, 5, -1), r(3, 5, 0)], false);
}

/// 1:1: `test('Fold three levels')`
void testFoldThreeLevels() {
  final List<String> range = <String>['A', '  A', '    A', '      A', 'A'];
  assertRanges(
      range, <ExpectedIndentRange>[r(1, 4, -1), r(2, 4, 0), r(3, 4, 1)], true);
  assertRanges(
      range, <ExpectedIndentRange>[r(1, 4, -1), r(2, 4, 0), r(3, 4, 1)], false);
}

/// 1:1: `test('Fold decreasing indent')`
void testFoldDecreasingIndent() {
  final List<String> range = <String>['    A', '  A', 'A'];
  assertRanges(range, <ExpectedIndentRange>[], true);
  assertRanges(range, <ExpectedIndentRange>[], false);
}

/// 1:1: `test('Fold Java')`
void testFoldJava() {
  assertRanges(<String>[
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
  ], <ExpectedIndentRange>[r(1, 9, -1), r(2, 4, 0), r(7, 8, 0), r(11, 12, -1)], false);
}

/// 1:1: `test('Fold Javadoc')`
void testFoldJavadoc() {
  assertRanges(<String>[
    '/**',
    ' * Comment',
    ' */',
    'class A {',
    '  void foo() {',
    '  }',
    '}',
  ], <ExpectedIndentRange>[r(1, 3, -1), r(4, 6, -1)], false);
}

/// 1:1: `test('Fold Whitespace Java')`
void testFoldWhitespaceJava() {
  assertRanges(<String>[
    'class A {',
    '',
    '  void foo() {',
    '     ',
    '     return 0;',
    '  }',
    '      ',
    '}',
  ], <ExpectedIndentRange>[r(1, 7, -1), r(3, 5, 0)], false);
}

/// 1:1: `test('Fold Whitespace Python')`
void testFoldWhitespacePython() {
  assertRanges(<String>[
    'def a:',
    '  pass',
    '   ',
    '  def b:',
    '    pass',
    '  ',
    '      ',
    'def c: # since there was a deintent here',
  ], <ExpectedIndentRange>[r(1, 5, -1), r(4, 5, 0)], true);
}

/// 1:1: `test('Fold Tabs')`
void testFoldTabs() {
  assertRanges(<String>[
    'class A {',
    '\t\t',
    '\tvoid foo() {',
    '\t \t//hello',
    '\t    return 0;',
    '  \t}',
    '      ',
    '}',
  ], <ExpectedIndentRange>[r(1, 7, -1), r(3, 5, 0)], false);
}

// ---------------------------------------------------------------------------
// suite('Folding with regions')
// ---------------------------------------------------------------------------

/// 1:1: `const markers: FoldingMarkers = { start: /^\s*#region\b/, end: /^\s*#endregion\b/ }`
final FoldingMarkers markers = FoldingMarkers(
  start: RegExp(r'^\s*#region\b'),
  end: RegExp(r'^\s*#endregion\b'),
);

/// 1:1: `test('Inside region, indented')`
void testInsideRegionIndented() {
  assertRanges(<String>[
    'class A {',
    '  #region',
    '  void foo() {',
    '     ',
    '     return 0;',
    '  }',
    '  #endregion',
    '}',
  ], <ExpectedIndentRange>[r(1, 7, -1), r(2, 7, 0, true), r(3, 5, 1)], false, markers);
}

/// 1:1: `test('Inside region, not indented')`
void testInsideRegionNotIndented() {
  assertRanges(<String>[
    'var x;',
    '#region',
    'void foo() {',
    '     ',
    '     return 0;',
    '  }',
    '#endregion',
    '',
  ], <ExpectedIndentRange>[r(2, 7, -1, true), r(3, 6, 0)], false, markers);
}

/// 1:1: `test('Empty Regions')`
void testEmptyRegions() {
  assertRanges(<String>[
    'var x;',
    '#region',
    '#endregion',
    '#region',
    '',
    '#endregion',
    'var y;',
  ], <ExpectedIndentRange>[r(2, 3, -1, true), r(4, 6, -1, true)], false, markers);
}

/// 1:1: `test('Nested Regions')`
void testNestedRegions() {
  assertRanges(<String>[
    'var x;',
    '#region',
    '#region',
    '',
    '#endregion',
    '#endregion',
    'var y;',
  ], <ExpectedIndentRange>[r(2, 6, -1, true), r(3, 5, 0, true)], false, markers);
}

/// 1:1: `test('Nested Regions 2')`
void testNestedRegions2() {
  assertRanges(<String>[
    'class A {',
    '  #region',
    '',
    '  #region',
    '',
    '  #endregion',
    '  // comment',
    '  #endregion',
    '}',
  ], <ExpectedIndentRange>[
    r(1, 8, -1),
    r(2, 8, 0, true),
    r(4, 6, 1, true)
  ], false, markers);
}

/// 1:1: `test('Incomplete Regions')`
void testIncompleteRegions() {
  assertRanges(<String>[
    'class A {',
    '#region',
    '  // comment',
    '}',
  ], <ExpectedIndentRange>[r(2, 3, -1)], false, markers);
}

/// 1:1: `test('Incomplete Regions 2')`
void testIncompleteRegions2() {
  assertRanges(<String>[
    '',
    '#region',
    '#region',
    '#region',
    '  // comment',
    '#endregion',
    '#endregion',
    ' // hello',
  ], <ExpectedIndentRange>[r(3, 7, -1, true), r(4, 6, 0, true)], false, markers);
}

/// 1:1: `test('Indented region before')`
void testIndentedRegionBefore() {
  assertRanges(<String>[
    'if (x)',
    '  return;',
    '',
    '#region',
    '  // comment',
    '#endregion',
  ], <ExpectedIndentRange>[r(1, 3, -1), r(4, 6, -1, true)], false, markers);
}

/// 1:1: `test('Indented region before 2')`
void testIndentedRegionBefore2() {
  assertRanges(<String>[
    'if (x)',
    '  log();',
    '',
    '    #region',
    '      // comment',
    '    #endregion',
  ], <ExpectedIndentRange>[
    r(1, 6, -1),
    r(2, 6, 0),
    r(4, 6, 1, true)
  ], false, markers);
}

/// 1:1: `test('Indented region in-between')`
void testIndentedRegionInBetween() {
  assertRanges(<String>[
    '#region',
    '  // comment',
    '  if (x)',
    '    return;',
    '',
    '#endregion',
  ], <ExpectedIndentRange>[r(1, 6, -1, true), r(3, 5, 0)], false, markers);
}

/// 1:1: `test('Indented region after')`
void testIndentedRegionAfter() {
  assertRanges(<String>[
    '#region',
    '  // comment',
    '',
    '#endregion',
    '  if (x)',
    '    return;',
  ], <ExpectedIndentRange>[r(1, 4, -1, true), r(5, 6, -1)], false, markers);
}

/// 1:1: `test('With off-side')`
void testWithOffSide() {
  assertRanges(<String>[
    '#region',
    '  ',
    '',
    '#endregion',
    '',
  ], <ExpectedIndentRange>[r(1, 4, -1, true)], true, markers);
}

/// 1:1: `test('Nested with off-side')`
void testNestedWithOffSide() {
  assertRanges(<String>[
    '#region',
    '  ',
    '#region',
    '',
    '#endregion',
    '',
    '#endregion',
    '',
  ], <ExpectedIndentRange>[r(1, 7, -1, true), r(3, 5, 0, true)], true, markers);
}

/// 1:1: `test('Issue 35981')`
void testIssue35981() {
  assertRanges(<String>[
    'function thisFoldsToEndOfPage() {',
    '  const variable = []',
    '    // #region',
    '    .reduce((a, b) => a,[]);',
    '}',
    '',
    'function thisFoldsProperly() {',
    '  const foo = "bar"',
    '}',
  ], <ExpectedIndentRange>[r(1, 4, -1), r(2, 4, 0), r(7, 8, -1)], false, markers);
}

/// 1:1: `test('Misspelled Markers')`
void testMisspelledMarkers() {
  assertRanges(<String>[
    '#Region',
    '#endregion',
    '#regionsandmore',
    '#endregion',
    '#region',
    '#end region',
    '#region',
    '#endregionff',
  ], <ExpectedIndentRange>[], true, markers);
}

/// 1:1: `test('Issue 79359')`
void testIssue79359() {
  assertRanges(<String>[
    '#region',
    '',
    'class A',
    '  foo',
    '',
    'class A',
    '  foo',
    '',
    '#endregion',
  ], <ExpectedIndentRange>[r(1, 9, -1, true), r(3, 4, 0), r(6, 7, 0)], true,
      markers);
}

/// 1:1: `test('Markers with stateful flags')`
/// `/g` -> multiLine:false, caseSensitive:true ; `/gi` -> caseSensitive:false.
void testMarkersWithStatefulFlags() {
  assertRanges(<String>[
    '#region',
    'content',
    '#endregion',
  ], <ExpectedIndentRange>[r(1, 3, -1, true)], false,
      FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: true),
          end: RegExp(r'^\s*#endregion\b', caseSensitive: true)));

  assertRanges(<String>[
    '#REGION',
    'content',
    '#endregion',
  ], <ExpectedIndentRange>[r(1, 3, -1, true)], false,
      FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: false),
          end: RegExp(r'^\s*#endregion\b', caseSensitive: true)));

  assertRanges(<String>[
    '#REGION',
    'content',
    '#ENDREGION',
  ], <ExpectedIndentRange>[], false,
      FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: false),
          end: RegExp(r'^\s*#endregion\b', caseSensitive: true)));

  assertRanges(<String>[
    '#REGION',
    'content',
    '#ENDREGION',
  ], <ExpectedIndentRange>[], false,
      FoldingMarkers(
          start: RegExp(r'^\s*#region\b', caseSensitive: true),
          end: RegExp(r'^\s*#endregion\b', caseSensitive: false)));
}

void runIndentationFoldingSuite() {
  testFoldOneLevel();
  testFoldTwoLevels();
  testFoldThreeLevels();
  testFoldDecreasingIndent();
  testFoldJava();
  testFoldJavadoc();
  testFoldWhitespaceJava();
  testFoldWhitespacePython();
  testFoldTabs();
}

void runFoldingWithRegionsSuite() {
  testInsideRegionIndented();
  testInsideRegionNotIndented();
  testEmptyRegions();
  testNestedRegions();
  testNestedRegions2();
  testIncompleteRegions();
  testIncompleteRegions2();
  testIndentedRegionBefore();
  testIndentedRegionBefore2();
  testIndentedRegionInBetween();
  testIndentedRegionAfter();
  testWithOffSide();
  testNestedWithOffSide();
  testIssue35981();
  testMisspelledMarkers();
  testIssue79359();
  testMarkersWithStatefulFlags();
}

void runAll() {
  runIndentationFoldingSuite();
  runFoldingWithRegionsSuite();
}
