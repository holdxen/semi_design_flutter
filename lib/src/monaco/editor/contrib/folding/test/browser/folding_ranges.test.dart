// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/foldingRanges.test.ts
// @bfbf12b
// Translated 1:1. Suite/test structure and every assertion preserved.
//
// All seven source cases are active: indentRangeProvider.ts is now ported,
// which unblocked 'test max folding regions', 'findRange' and 'setCollapsed'.
// `createTextModel` (testTextModel.ts, still pending) is replaced by a minimal
// model double exposing exactly the ITextModel surface the three cases read.
// ---------------------------------------------------------------------------

import '../../../../common/languages/language_configuration.dart'
    show FoldingMarkers;
import '../../browser/folding.dart' show FoldingLimitReporter;
import '../../browser/folding_ranges.dart'
    show
        FoldRange,
        FoldSource,
        FoldingRegions,
        MAX_FOLDING_REGIONS;
import '../../browser/indent_range_provider.dart'
    show
        ITextModelForIndentRanges,
        ITextModelOptionsForIndentRanges,
        RangesCollector,
        computeRanges;

// 1:1: `const foldRange = (from, to, collapsed = undefined, source = provider, type = undefined) => ({...})`
FoldRange foldRange(
  int from,
  int to, [
  bool? collapsed,
  int source = FoldSource.provider,
  String? type,
]) {
  return FoldRange(
    startLineNumber: from,
    endLineNumber: to,
    type: type,
    isCollapsed: collapsed ?? false, // 1:1: `collapsed || false`
    source: source,
  );
}

/// 1:1: `const assertEqualRanges = (range1, range2, msg) => { ... }`
void assertEqualRanges(FoldRange range1, FoldRange range2, String msg) {
  assert(range1.startLineNumber == range2.startLineNumber, '$msg start');
  assert(range1.endLineNumber == range2.endLineNumber, '$msg end');
  assert(range1.type == range2.type, '$msg type');
  assert(range1.isCollapsed == range2.isCollapsed, '$msg collapsed');
  assert(range1.source == range2.source, '$msg source');
}

/// 1:1: `test('sanitizeAndMerge1')`
void testSanitizeAndMerge1() {
  final List<FoldRange> regionSet1 = <FoldRange>[
    foldRange(0, 100), // invalid, should be removed
    foldRange(1, 100, false, FoldSource.provider, 'A'), // valid
    foldRange(1, 100, false, FoldSource.provider, 'Z'), // invalid, duplicate start
    foldRange(10, 10, false), // invalid, should be removed
    foldRange(20, 80, false, FoldSource.provider, 'C1'), // valid inside 'B'
    foldRange(22, 80, true, FoldSource.provider, 'D1'), // valid inside 'C1'
    foldRange(90, 101), // invalid, should be removed
  ];
  final List<FoldRange> regionSet2 = <FoldRange>[
    foldRange(20, 80, true), // should merge with C1
    foldRange(18, 80, true), // invalid, out of order
    foldRange(21, 81, true, FoldSource.provider, 'Z'), // invalid, overlapping
    foldRange(22, 80, true, FoldSource.provider, 'D2'), // should merge with D1
  ];
  final List<FoldRange> result =
      FoldingRegions.sanitizeAndMerge(regionSet1, regionSet2, 100);
  assert(result.length == 3, 'result length1');
  assertEqualRanges(
      result[0], foldRange(1, 100, false, FoldSource.provider, 'A'), 'A1');
  assertEqualRanges(
      result[1], foldRange(20, 80, true, FoldSource.provider, 'C1'), 'C1');
  assertEqualRanges(
      result[2], foldRange(22, 80, true, FoldSource.provider, 'D1'), 'D1');
}

/// 1:1: `test('sanitizeAndMerge2')`
void testSanitizeAndMerge2() {
  final List<FoldRange> regionSet1 = <FoldRange>[
    foldRange(1, 100, false, FoldSource.provider, 'a1'), // valid
    foldRange(2, 100, false, FoldSource.provider, 'a2'), // valid
    foldRange(3, 19, false, FoldSource.provider, 'a3'), // valid
    foldRange(20, 71, false, FoldSource.provider, 'a4'), // overlaps b3
    foldRange(21, 29, false, FoldSource.provider, 'a5'), // valid
    foldRange(81, 91, false, FoldSource.provider, 'a6'), // overlaps b4
  ];
  final List<FoldRange> regionSet2 = <FoldRange>[
    foldRange(30, 39, true, FoldSource.provider, 'b1'), // valid, will be recovered
    foldRange(40, 49, true, FoldSource.userDefined, 'b2'), // valid
    foldRange(50, 100, true, FoldSource.userDefined, 'b3'), // overlaps a4
    foldRange(80, 90, true, FoldSource.userDefined, 'b4'), // overlaps a6
    foldRange(92, 100, true, FoldSource.userDefined, 'b5'), // valid
  ];
  final List<FoldRange> result =
      FoldingRegions.sanitizeAndMerge(regionSet1, regionSet2, 100);
  assert(result.length == 9, 'result length1');
  assertEqualRanges(
      result[0], foldRange(1, 100, false, FoldSource.provider, 'a1'), 'P1');
  assertEqualRanges(
      result[1], foldRange(2, 100, false, FoldSource.provider, 'a2'), 'P2');
  assertEqualRanges(
      result[2], foldRange(3, 19, false, FoldSource.provider, 'a3'), 'P3');
  assertEqualRanges(
      result[3], foldRange(21, 29, false, FoldSource.provider, 'a5'), 'P4');
  assertEqualRanges(
      result[4], foldRange(30, 39, true, FoldSource.recovered, 'b1'), 'P5');
  assertEqualRanges(
      result[5], foldRange(40, 49, true, FoldSource.userDefined, 'b2'), 'P6');
  assertEqualRanges(
      result[6], foldRange(50, 100, true, FoldSource.userDefined, 'b3'), 'P7');
  assertEqualRanges(
      result[7], foldRange(80, 90, true, FoldSource.userDefined, 'b4'), 'P8');
  assertEqualRanges(
      result[8], foldRange(92, 100, true, FoldSource.userDefined, 'b5'), 'P9');
}

/// 1:1: `test('sanitizeAndMerge3')`
void testSanitizeAndMerge3() {
  final List<FoldRange> regionSet1 = <FoldRange>[
    foldRange(1, 100, false, FoldSource.provider, 'a1'), // valid
    foldRange(10, 29, false, FoldSource.provider, 'a2'), // matches manual hidden
    foldRange(35, 39, true, FoldSource.recovered, 'a3'), // valid
  ];
  final List<FoldRange> regionSet2 = <FoldRange>[
    foldRange(10, 29, true, FoldSource.recovered, 'b1'), // matches a
    foldRange(20, 28, true, FoldSource.provider, 'b2'), // should remain
    foldRange(30, 39, true, FoldSource.recovered, 'b3'), // should remain
  ];
  final List<FoldRange> result =
      FoldingRegions.sanitizeAndMerge(regionSet1, regionSet2, 100);
  assert(result.length == 5, 'result length3');
  assertEqualRanges(
      result[0], foldRange(1, 100, false, FoldSource.provider, 'a1'), 'R1');
  assertEqualRanges(
      result[1], foldRange(10, 29, true, FoldSource.provider, 'a2'), 'R2');
  assertEqualRanges(
      result[2], foldRange(20, 28, true, FoldSource.recovered, 'b2'), 'R3');
  assertEqualRanges(
      result[3], foldRange(30, 39, true, FoldSource.recovered, 'b3'), 'R3');
  assertEqualRanges(
      result[4], foldRange(35, 39, true, FoldSource.recovered, 'a3'), 'R4');
}

/// 1:1: `test('sanitizeAndMerge4')`
void testSanitizeAndMerge4() {
  final List<FoldRange> regionSet1 = <FoldRange>[
    foldRange(1, 100, false, FoldSource.provider, 'a1'), // valid
  ];
  final List<FoldRange> regionSet2 = <FoldRange>[
    foldRange(20, 28, true, FoldSource.provider, 'b1'), // hidden
    foldRange(30, 38, true, FoldSource.provider, 'b2'), // hidden
  ];
  final List<FoldRange> result =
      FoldingRegions.sanitizeAndMerge(regionSet1, regionSet2, 100);
  assert(result.length == 3, 'result length4');
  assertEqualRanges(
      result[0], foldRange(1, 100, false, FoldSource.provider, 'a1'), 'R1');
  assertEqualRanges(
      result[1], foldRange(20, 28, true, FoldSource.recovered, 'b1'), 'R2');
  assertEqualRanges(
      result[2], foldRange(30, 38, true, FoldSource.recovered, 'b2'), 'R3');
}

// ---------------------------------------------------------------------------
// Model double (replaces createTextModel from testTextModel.ts, still pending)
// ---------------------------------------------------------------------------

class _FakeModelOptions implements ITextModelOptionsForIndentRanges {
  _FakeModelOptions(this.tabSize);
  @override
  final int tabSize;
}

class FakeTextModel implements ITextModelForIndentRanges {
  FakeTextModel(String text) : _lines = text.split('\n');

  final List<String> _lines;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  String getLanguageId() => 'plaintext';

  @override
  ITextModelOptionsForIndentRanges getOptions() => _FakeModelOptions(4);
}

class _LimitReporter implements FoldingLimitReporter {
  _LimitReporter(this.limit);
  @override
  final int limit;
  @override
  void update(int computed, Object? limited) {}
}

/// 1:1: `const markers: FoldingMarkers = { start: /^#region$/, end: /^#endregion$/ }`
final FoldingMarkers markers = FoldingMarkers(
  start: RegExp(r'^#region$'),
  end: RegExp(r'^#endregion$'),
);

/// 1:1: `test('test max folding regions')`
void testMaxFoldingRegions() {
  final List<String> lines = <String>[];
  final int nRegions = MAX_FOLDING_REGIONS;
  final RangesCollector collector = RangesCollector(_LimitReporter(MAX_FOLDING_REGIONS));
  for (int i = 0; i < nRegions; i++) {
    final int startLineNumber = lines.length;
    lines.add('#region');
    final int endLineNumber = lines.length;
    lines.add('#endregion');
    collector.insertFirst(startLineNumber, endLineNumber, 0);
  }
  final FakeTextModel model = FakeTextModel(lines.join('\n'));
  final FoldingRegions actual = collector.toIndentRanges(model);
  assert(actual.length == nRegions, 'len');
}

/// 1:1: `test('findRange')`
void testFindRange() {
  const List<String> lines = <String>[
    '#region',
    '#endregion',
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '        return;',
    '    }',
    '',
    '    if (true) {',
    '      return;',
    '    }',
    '  }',
    '}',
  ];

  final FakeTextModel model = FakeTextModel(lines.join('\n'));
  final FoldingRegions actual = computeRanges(model, false, markers);

  assert(actual.findRange(1) == 0, '1');
  assert(actual.findRange(2) == 0, '2');
  assert(actual.findRange(3) == 1, '3');
  assert(actual.findRange(4) == 2, '4');
  assert(actual.findRange(5) == 3, '5');
  assert(actual.findRange(6) == 3, '6');
  assert(actual.findRange(7) == 2, '7');
  assert(actual.findRange(8) == 2, '8');
  assert(actual.findRange(9) == 4, '9');
  assert(actual.findRange(10) == 4, '10');
  assert(actual.findRange(11) == 2, '11');
  assert(actual.findRange(12) == 1, '12');
  assert(actual.findRange(13) == -1, '13');
}

/// 1:1: `test('setCollapsed')`
void testSetCollapsed() {
  final List<String> lines = <String>[];
  final int nRegions = 500;
  for (int i = 0; i < nRegions; i++) {
    lines.add('#region');
  }
  for (int i = 0; i < nRegions; i++) {
    lines.add('#endregion');
  }
  final FakeTextModel model = FakeTextModel(lines.join('\n'));
  final FoldingRegions actual = computeRanges(model, false, markers);
  assert(actual.length == nRegions, 'len');
  for (int i = 0; i < nRegions; i++) {
    actual.setCollapsed(i, i % 3 == 0);
  }
  for (int i = 0; i < nRegions; i++) {
    assert(actual.isCollapsed(i) == (i % 3 == 0), 'line$i');
  }
}

void runAll() {
  testMaxFoldingRegions();
  testFindRange();
  testSetCollapsed();
  testSanitizeAndMerge1();
  testSanitizeAndMerge2();
  testSanitizeAndMerge3();
  testSanitizeAndMerge4();
}
