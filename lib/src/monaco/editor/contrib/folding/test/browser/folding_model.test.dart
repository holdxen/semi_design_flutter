// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/folding/test/browser/foldingModel.test.ts
// @bfbf12b
// Translated 1:1. All 22 mocha cases, helpers and assertions preserved.
//
// Scope note: `createTextModel` (testTextModel.ts, still pending) is replaced
// by [FakeTextModel], which implements exactly the surface these cases use:
// getLineCount/getLineContent/getLineMaxColumn/getDecorationRange,
// changeDecorations/deltaDecorations/removeDecorations/getAllDecorations, and
// `applyEdits` (offset-based insert/delete, matching Monaco's Position/Range
// -> offset rules, including the source's `endColumn == 0` normalization).
// `TestDecorationProvider` uses three identity-marked option instances so
// `assertDecorations` can classify hidden/collapsed/expanded exactly as the
// source does.
// ---------------------------------------------------------------------------

import '../../../../common/core/edit_operation.dart'
    show EditOperation, ISingleEditOperation;
import '../../../../common/core/position.dart' show Position;
import '../../../../common/core/range.dart' show IRange, Range;
import '../../../../common/core/selection.dart' show Selection;
import '../../../../common/languages/language_configuration.dart'
    show FoldingMarkers;
import '../../../../../base/common/strings.dart' show escapeRegExpCharacters;
import '../../browser/folding.dart' show SelectedLines;
import '../../browser/folding_model.dart'
    show
        FoldingModel,
        IDecorationProvider,
        IModelDecorationOptions,
        IModelDecorationsChangeAccessor,
        IModelDeltaDecoration,
        ITextModelForFoldingModel,
        getNextFoldLine,
        getParentFoldLine,
        getPreviousFoldLine,
        setCollapseStateAtLevel,
        setCollapseStateForMatchingLines,
        setCollapseStateForRest,
        setCollapseStateLevelsDown,
        setCollapseStateLevelsUp,
        setCollapseStateUp;
import '../../browser/folding_ranges.dart'
    show FoldRange, FoldSource, FoldingRegion, FoldingRegions;
import '../../browser/indent_range_provider.dart'
    show
        ITextModelForIndentRanges,
        ITextModelOptionsForIndentRanges,
        computeRanges;

// ---------------------------------------------------------------------------
// Value carriers
// ---------------------------------------------------------------------------

/// 1:1: `interface ExpectedRegion`
class ExpectedRegion {
  ExpectedRegion(this.startLineNumber, this.endLineNumber,
      [this.isCollapsed = false]);
  final int startLineNumber;
  final int endLineNumber;
  final bool isCollapsed;

  @override
  bool operator ==(Object other) =>
      other is ExpectedRegion &&
      other.startLineNumber == startLineNumber &&
      other.endLineNumber == endLineNumber &&
      other.isCollapsed == isCollapsed;

  @override
  int get hashCode =>
      Object.hash(startLineNumber, endLineNumber, isCollapsed);

  @override
  String toString() =>
      '($startLineNumber,$endLineNumber,${isCollapsed ? '+' : '-'})';
}

/// 1:1: `interface ExpectedDecoration`
class ExpectedDecoration {
  ExpectedDecoration(this.line, this.type);
  final int line;
  final String type;

  @override
  bool operator ==(Object other) =>
      other is ExpectedDecoration && other.line == line && other.type == type;

  @override
  int get hashCode => Object.hash(line, type);

  @override
  String toString() => '($line,$type)';
}

/// 1:1: `function r(startLineNumber, endLineNumber, isCollapsed = false)`
ExpectedRegion r(int startLineNumber, int endLineNumber,
        [bool isCollapsed = false]) =>
    ExpectedRegion(startLineNumber, endLineNumber, isCollapsed);

/// 1:1: `function d(line, type)`
ExpectedDecoration d(int line, String type) => ExpectedDecoration(line, type);

// ---------------------------------------------------------------------------
// Model double
// ---------------------------------------------------------------------------

class _FakeOptions implements ITextModelOptionsForIndentRanges {
  _FakeOptions(this.tabSize);
  @override
  final int tabSize;
}

class _Decoration {
  _Decoration(this.startLine, this.startColumn, this.endLine, this.endColumn,
      this.options);
  int startLine;
  int startColumn;
  int endLine;
  int endColumn;
  IModelDecorationOptions options;

  Range toRange() => Range(startLine, startColumn, endLine, endColumn);
}

class _AppliedEdit {
  _AppliedEdit(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

/// Minimal ITextModel double: supports the full surface the Folding Model
/// cases read plus offset-based `applyEdits`.
class FakeTextModel implements ITextModelForFoldingModel,
    ITextModelForIndentRanges {
  FakeTextModel(String text) : _lines = text.split('\n');

  List<String> _lines;
  final Map<String, _Decoration> _decorations = <String, _Decoration>{};
  int _nextDecorationId = 0;

  @override
  int getLineCount() => _lines.length;

  @override
  String getLineContent(int lineNumber) => _lines[lineNumber - 1];

  @override
  int getLineMaxColumn(int lineNumber) => _lines[lineNumber - 1].length + 1;

  @override
  String getLanguageId() => 'plaintext';

  @override
  ITextModelOptionsForIndentRanges getOptions() => _FakeOptions(4);

  @override
  IRange? getDecorationRange(String id) => _decorations[id]?.toRange();

  /// Monaco Position -> offset (1-based line/column). Source uses
  /// `endColumn == 0` to mean "end of the previous line" (offset - 1).
  int _offset(int line, int column, [List<String>? lines]) {
    final List<String> ls = lines ?? _lines;
    int o = 0;
    final int clampedLine = line.clamp(1, ls.length);
    for (int i = 1; i < clampedLine; i++) {
      o += ls[i - 1].length + 1;
    }
    return (o + column - 1).clamp(0, _lengthOf(ls));
  }

  int _lengthOf(List<String> ls) {
    int n = 0;
    for (int i = 0; i < ls.length; i++) {
      n += ls[i].length;
      if (i > 0) n += 1;
    }
    return n;
  }

  /// Convert an offset back to (line, column) for a given snapshot of lines.
  ({int line, int column}) _lineCol(int offset, List<String> ls) {
    int o = 0;
    for (int i = 0; i < ls.length; i++) {
      final int end = o + ls[i].length;
      if (offset <= end) {
        return (line: i + 1, column: offset - o + 1);
      }
      o = end + 1; // consume the newline
    }
    return (line: ls.length, column: ls.last.length + 1);
  }

  int get _fullTextLength {
    int n = 0;
    for (int i = 0; i < _lines.length; i++) {
      n += _lines[i].length;
      if (i > 0) n += 1;
    }
    return n;
  }

  /// 1:1: `textModel.applyEdits([...])` using insert/delete operations.
  void applyEdits(List<ISingleEditOperation> edits) {
    final List<String> oldLines = List<String>.from(_lines);
    // Capture decoration endpoints as offsets in the OLD text.
    final Map<String, ({int start, int end})> decOffsets =
        <String, ({int start, int end})>{};
    for (final MapEntry<String, _Decoration> entry in _decorations.entries) {
      final _Decoration dec = entry.value;
      decOffsets[entry.key] = (
        start: _offset(dec.startLine, dec.startColumn, oldLines),
        end: _offset(dec.endLine, dec.endColumn, oldLines),
      );
    }

    final String text = oldLines.join('\n');
    final List<_AppliedEdit> applied = <_AppliedEdit>[];
    for (final ISingleEditOperation edit in edits) {
      final IRange range = edit.range;
      if (edit.text == null) {
        // Monaco validateRange clamps column 0 -> 1 (line 9, column 1).
        final int endCol =
            range.endColumn == 0 ? 1 : range.endColumn;
        applied.add(_AppliedEdit(
          _offset(range.startLineNumber, range.startColumn, oldLines),
          _offset(range.endLineNumber, endCol, oldLines),
          '',
        ));
      } else if (range.startLineNumber == range.endLineNumber &&
          range.startColumn == range.endColumn) {
        final int at = _offset(range.startLineNumber, range.startColumn, oldLines);
        applied.add(_AppliedEdit(at, at, edit.text!));
      } else {
        applied.add(_AppliedEdit(
          _offset(range.startLineNumber, range.startColumn, oldLines),
          _offset(range.endLineNumber, range.endColumn, oldLines),
          edit.text!,
        ));
      }
    }
    applied.sort((_AppliedEdit a, _AppliedEdit b) => b.start.compareTo(a.start));
    String result = text;
    for (final _AppliedEdit e in applied) {
      result = result.substring(0, e.start) + e.text + result.substring(e.end);
      // Shift every decoration offset past this edit point (JS stickiness:
      // content at/after the insertion moves; deletions remove the span).
      final int delta = e.text.length - (e.end - e.start);
      for (final String key in decOffsets.keys.toList()) {
        final ({int start, int end}) o = decOffsets[key]!;
        int ns = o.start, ne = o.end;
        if (o.start > e.start) ns = (ns + delta).clamp(0, result.length);
        if (o.end > e.start) ne = (ne + delta).clamp(0, result.length);
        decOffsets[key] = (start: ns, end: ne);
      }
    }
    _lines = result.split('\n');
    // Convert offsets back to line/column in the NEW text.
    for (final MapEntry<String, ({int start, int end})> entry
        in decOffsets.entries) {
      final _Decoration dec = _decorations[entry.key]!;
      final ({int line, int column}) s = _lineCol(entry.value.start, _lines);
      final ({int line, int column}) e = _lineCol(entry.value.end, _lines);
      dec.startLine = s.line;
      dec.startColumn = s.column;
      dec.endLine = e.line;
      dec.endColumn = e.column;
    }
  }

  // -------------------------------------------------------------------------
  // decoration store (mirrors IModelDecorationsChangeAccessor)
  // -------------------------------------------------------------------------

  void changeDecorationOptions(String id, IModelDecorationOptions options) {
    final _Decoration? dec = _decorations[id];
    if (dec != null) dec.options = options;
  }

  List<String> deltaDecorations(List<String> oldIds,
      List<IModelDeltaDecoration> newDecorations) {
    for (final String id in oldIds) {
      _decorations.remove(id);
    }
    final List<String> ids = <String>[];
    for (final IModelDeltaDecoration d in newDecorations) {
      final String id = 'dec${_nextDecorationId++}';
      _decorations[id] = _Decoration(
          d.range.startLineNumber,
          d.range.startColumn,
          d.range.endLineNumber,
          d.range.endColumn,
          d.options);
      ids.add(id);
    }
    return ids;
  }

  void removeDecorations(List<String> ids) {
    for (final String id in ids) {
      _decorations.remove(id);
    }
  }

  List<_Decoration> getAllDecorations() => _decorations.values.toList();
}

// ---------------------------------------------------------------------------
// TestDecorationProvider (1:1 of source class)
// ---------------------------------------------------------------------------

/// Identity-marked option instances (source uses three static registrations).
class _TestDecorationOption implements IModelDecorationOptions {
  _TestDecorationOption(this.type);
  final String type;
}

/// 1:1: `export class TestDecorationProvider`
class TestDecorationProvider implements IDecorationProvider {
  TestDecorationProvider(this.model);

  final FakeTextModel model;

  static final _TestDecorationOption collapsedDecoration =
      _TestDecorationOption('collapsed');
  static final _TestDecorationOption expandedDecoration =
      _TestDecorationOption('expanded');
  static final _TestDecorationOption hiddenDecoration =
      _TestDecorationOption('hidden');

  /// Source signature is `(isCollapsed, isHidden)`; the interface adds
  /// `isManual`, which this provider ignores (same as source).
  @override
  IModelDecorationOptions getDecorationOption(
      bool isCollapsed, bool isHidden, bool isManual) {
    if (isHidden) return hiddenDecoration;
    if (isCollapsed) return collapsedDecoration;
    return expandedDecoration;
  }

  @override
  T? changeDecorations<T>(
      T? Function(IModelDecorationsChangeAccessor accessor) callback) {
    return callback(_TestAccessor(model));
  }

  @override
  void removeDecorations(List<String> decorationIds) {
    model.removeDecorations(decorationIds);
  }

  /// 1:1: `getDecorations()`
  List<ExpectedDecoration> getDecorations() {
    final List<ExpectedDecoration> res = <ExpectedDecoration>[];
    for (final _Decoration decoration in model.getAllDecorations()) {
      final String? type =
          (decoration.options as _TestDecorationOption?)?.type;
      if (type != null) {
        res.add(ExpectedDecoration(decoration.toRange().startLineNumber, type));
      }
    }
    return res;
  }
}

class _TestAccessor implements IModelDecorationsChangeAccessor {
  _TestAccessor(this.model);
  final FakeTextModel model;

  @override
  void changeDecorationOptions(String id, IModelDecorationOptions options) =>
      model.changeDecorationOptions(id, options);

  @override
  List<String> deltaDecorations(List<String> oldIds,
          List<IModelDeltaDecoration> newDecorations) =>
      model.deltaDecorations(oldIds, newDecorations);
}

/// 1:1: `toSelectedLines` (source: ./folding.ts) for the delete case.
class _SelectedLines implements SelectedLines {
  _SelectedLines(this.selections);
  final List<Selection> selections;

  @override
  bool startsInside(int startLine, int endLine) {
    for (final Selection s in selections) {
      if (s.startLineNumber >= startLine && s.startLineNumber <= endLine) {
        return true;
      }
    }
    return false;
  }
}

// ---------------------------------------------------------------------------
// suite helpers
// ---------------------------------------------------------------------------

void _assertRegion(FoldingRegion? actual, ExpectedRegion? expected,
        [String? message]) =>
    _eq(actual != null, expected != null, message);

void _assertRanges(FoldingModel foldingModel, List<ExpectedRegion> expected,
        [String? message]) {
  final List<ExpectedRegion> actualRanges = <ExpectedRegion>[];
  final FoldingRegions actual = foldingModel.regions;
  for (int i = 0; i < actual.length; i++) {
    actualRanges.add(r(actual.getStartLineNumber(i), actual.getEndLineNumber(i),
        actual.isCollapsed(i)));
  }
  _eq(actualRanges, expected, message);
}

void _assertFoldedRanges(FoldingModel foldingModel,
        List<ExpectedRegion> expectedRegions,
        [String? message]) {
  final List<ExpectedRegion> actualRanges = <ExpectedRegion>[];
  final FoldingRegions actual = foldingModel.regions;
  for (int i = 0; i < actual.length; i++) {
    if (actual.isCollapsed(i)) {
      actualRanges.add(r(actual.getStartLineNumber(i),
          actual.getEndLineNumber(i)));
    }
  }
  _eq(actualRanges, expectedRegions, message);
}

void _assertDecorations(FoldingModel foldingModel,
        List<ExpectedDecoration> expectedDecoration,
        [String? message]) {
  final TestDecorationProvider provider =
      foldingModel.decorationProvider as TestDecorationProvider;
  _eq(provider.getDecorations(), expectedDecoration, message);
}

void _assertRegions(List<FoldingRegion> actual,
        List<ExpectedRegion> expectedRegions,
        [String? message]) {
  _eq(
      actual
          .map((FoldingRegion x) =>
              r(x.startLineNumber, x.endLineNumber, x.isCollapsed))
          .toList(),
      expectedRegions,
      message);
}

void _eq(Object? actual, Object? expected, [String? message]) {
  final bool same = (actual is List && expected is List)
      ? _listEquals(actual, expected)
      : actual == expected;
  assert(same, '${message ?? ''}: expected $expected, got $actual');
}

bool _listEquals(List a, List b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    final Object? x = a[i], y = b[i];
    final bool same = (x is List && y is List)
        ? _listEquals(x, y)
        : (x == y || (x.toString() == y.toString() && x.runtimeType == y.runtimeType));
    if (!same) return false;
  }
  return true;
}

FoldingModel _makeModel(List<String> lines) {
  final FakeTextModel textModel = FakeTextModel(lines.join('\n'));
  return FoldingModel(textModel, TestDecorationProvider(textModel));
}

const List<String> _javaLines = <String>[
  '/**',
  ' * Comment',
  ' */',
  'class A {',
  '  void foo() {',
  '    // comment {',
  '  }',
  '}',
];

final FoldingMarkers _hashMarkers = FoldingMarkers(
  start: RegExp(r'^//#region$'),
  end: RegExp(r'^//#endregion$'),
);

final FoldingMarkers _indentHashMarkers = FoldingMarkers(
  start: RegExp(r'^\s*//#region$'),
  end: RegExp(r'^\s*//#endregion$'),
);

// ---------------------------------------------------------------------------
// 1:1: `test('getRegionAtLine')`
// ---------------------------------------------------------------------------

void testGetRegionAtLine() {
  final FoldingModel foldingModel = _makeModel(_javaLines);
  foldingModel.update(computeRanges(foldingModel.textModel as dynamic, false, null));

  final ExpectedRegion r1 = r(1, 3, false);
  final ExpectedRegion r2 = r(4, 7, false);
  final ExpectedRegion r3 = r(5, 6, false);

  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3]);

  _assertRegion(foldingModel.getRegionAtLine(1), r1, '1');
  _assertRegion(foldingModel.getRegionAtLine(2), r1, '2');
  _assertRegion(foldingModel.getRegionAtLine(3), r1, '3');
  _assertRegion(foldingModel.getRegionAtLine(4), r2, '4');
  _assertRegion(foldingModel.getRegionAtLine(5), r3, '5');
  _assertRegion(foldingModel.getRegionAtLine(6), r3, '6');
  _assertRegion(foldingModel.getRegionAtLine(7), r2, '7');
  _assertRegion(foldingModel.getRegionAtLine(8), null, '8');
}

// ---------------------------------------------------------------------------
// 1:1: `test('collapse')`
// ---------------------------------------------------------------------------

void testCollapse() {
  final FoldingModel foldingModel = _makeModel(_javaLines);
  final FoldingRegions ranges =
      computeRanges(foldingModel.textModel as dynamic, false, null);
  foldingModel.update(ranges);

  final ExpectedRegion r1 = r(1, 3, false);
  final ExpectedRegion r2 = r(4, 7, false);
  final ExpectedRegion r3 = r(5, 6, false);

  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(1)!
  ]);
  foldingModel.update(ranges);
  _assertRanges(foldingModel,
      <ExpectedRegion>[r(1, 3, true), r2, r3]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(5)!
  ]);
  foldingModel.update(ranges);
  _assertRanges(foldingModel,
      <ExpectedRegion>[r(1, 3, true), r2, r(5, 6, true)]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(7)!
  ]);
  foldingModel.update(ranges);
  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 3, true),
    r(4, 7, true),
    r(5, 6, true)
  ]);
}

// ---------------------------------------------------------------------------
// 1:1: `test('update')`
// ---------------------------------------------------------------------------

void testUpdate() {
  final FakeTextModel textModel = FakeTextModel(_javaLines.join('\n'));
  final FoldingModel foldingModel =
      FoldingModel(textModel, TestDecorationProvider(textModel));
  foldingModel.update(computeRanges(textModel, false, null));

  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 3, false),
    r(4, 7, false),
    r(5, 6, false)
  ]);
  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(2)!,
    foldingModel.getRegionAtLine(5)!,
  ]);

  textModel.applyEdits(<ISingleEditOperation>[
    EditOperation.insert(Position(4, 1), '//hello\n'),
  ]);
  foldingModel.update(computeRanges(textModel, false, null));

  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 3, true),
    r(5, 8, false),
    r(6, 7, true)
  ]);
}

// ---------------------------------------------------------------------------
// 1:1: `test('delete')`
// ---------------------------------------------------------------------------

void testDelete() {
  const List<String> lines = <String>[
    'function foo() {',
    '  switch (x) {',
    '    case 1:',
    '      //hello1',
    '      break;',
    '    case 2:',
    '      //hello2',
    '      break;',
    '    case 3:',
    '      //hello3',
    '      break;',
    '  }',
    '}',
  ];

  final FakeTextModel textModel = FakeTextModel(lines.join('\n'));
  final FoldingModel foldingModel =
      FoldingModel(textModel, TestDecorationProvider(textModel));
  foldingModel.update(computeRanges(textModel, false, null));

  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 12, false),
    r(2, 11, false),
    r(3, 5, false),
    r(6, 8, false),
    r(9, 11, false),
  ]);
  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(6)!
  ]);

  textModel.applyEdits(<ISingleEditOperation>[
    EditOperation.delete(Range(6, 11, 9, 0)),
  ]);

  foldingModel.update(
    computeRanges(textModel, true, null),
    _SelectedLines(<Selection>[Selection(7, 1, 7, 1)]),
  );

  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 9, false),
    r(2, 8, false),
    r(3, 5, false),
    r(6, 8, false),
  ]);
}

// ---------------------------------------------------------------------------
// 1:1: `test('getRegionsInside')`
// ---------------------------------------------------------------------------

void testGetRegionsInside() {
  final FoldingModel foldingModel = _makeModel(_javaLines);
  foldingModel.update(computeRanges(foldingModel.textModel as dynamic, false, null));

  final ExpectedRegion r1 = r(1, 3, false);
  final ExpectedRegion r2 = r(4, 7, false);
  final ExpectedRegion r3 = r(5, 6, false);

  final FoldingRegion region1 = foldingModel.getRegionAtLine(r1.startLineNumber)!;
  final FoldingRegion region2 = foldingModel.getRegionAtLine(r2.startLineNumber)!;
  final FoldingRegion region3 = foldingModel.getRegionAtLine(r3.startLineNumber)!;

  _assertRegions(foldingModel.getRegionsInside(null),
      <ExpectedRegion>[r1, r2, r3], '1');
  _assertRegions(foldingModel.getRegionsInside(region1), <ExpectedRegion>[],
      '2');
  _assertRegions(foldingModel.getRegionsInside(region2), <ExpectedRegion>[r3],
      '3');
  _assertRegions(foldingModel.getRegionsInside(region3), <ExpectedRegion>[],
      '4');
}

// ---------------------------------------------------------------------------
// 1:1: `test('getRegionsInsideWithLevel')`
// ---------------------------------------------------------------------------

void testGetRegionsInsideWithLevel() {
  const List<String> lines = <String>[
    '//#region',
    '//#endregion',
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '        return;',
    '    }',
    '    if (true) {',
    '      return;',
    '    }',
    '  }',
    '}',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(
      computeRanges(foldingModel.textModel as dynamic, false, _hashMarkers));

  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 11, false);
  final ExpectedRegion r3 = r(4, 10, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(8, 9, false);

  final FoldingRegion region1 = foldingModel.getRegionAtLine(r1.startLineNumber)!;
  final FoldingRegion region2 = foldingModel.getRegionAtLine(r2.startLineNumber)!;
  final FoldingRegion region3 = foldingModel.getRegionAtLine(r3.startLineNumber)!;

  _assertRanges(foldingModel,
      <ExpectedRegion>[r1, r2, r3, r4, r5]);

  _assertRegions(
      foldingModel.getRegionsInside(
          null, (FoldingRegion r, int level) => level == 1),
      <ExpectedRegion>[r1, r2],
      '1');
  _assertRegions(
      foldingModel.getRegionsInside(
          null, (FoldingRegion r, int level) => level == 2),
      <ExpectedRegion>[r3],
      '2');
  _assertRegions(
      foldingModel.getRegionsInside(
          null, (FoldingRegion r, int level) => level == 3),
      <ExpectedRegion>[r4, r5],
      '3');

  _assertRegions(
      foldingModel.getRegionsInside(
          region2, (FoldingRegion r, int level) => level == 1),
      <ExpectedRegion>[r3],
      '4');
  _assertRegions(
      foldingModel.getRegionsInside(
          region2, (FoldingRegion r, int level) => level == 2),
      <ExpectedRegion>[r4, r5],
      '5');
  _assertRegions(
      foldingModel.getRegionsInside(
          region3, (FoldingRegion r, int level) => level == 1),
      <ExpectedRegion>[r4, r5],
      '6');

  _assertRegions(
      foldingModel.getRegionsInside(
          region2, (FoldingRegion r, int level) => r.hidesLine(9)),
      <ExpectedRegion>[r3, r5],
      '7');

  _assertRegions(
      foldingModel.getRegionsInside(
          region1, (FoldingRegion r, int level) => level == 1),
      <ExpectedRegion>[],
      '8');
}

// ---------------------------------------------------------------------------
// 1:1: `test('getRegionAtLine2')`
// ---------------------------------------------------------------------------

void testGetRegionAtLine2() {
  const List<String> lines = <String>[
    '//#region',
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '      //hello',
    '    }',
    '',
    '  }',
    '}',
    '//#endregion',
    '',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(
      computeRanges(foldingModel.textModel as dynamic, false, _hashMarkers));

  final ExpectedRegion r1 = r(1, 10, false);
  final ExpectedRegion r2 = r(2, 8, false);
  final ExpectedRegion r3 = r(3, 7, false);
  final ExpectedRegion r4 = r(4, 5, false);

  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4]);

  _assertRegions(foldingModel.getAllRegionsAtLine(1), <ExpectedRegion>[r1],
      '1');
  _assertRegions(foldingModel.getAllRegionsAtLine(2),
      <ExpectedRegion>[r2, r1], '2');
  _assertRegions(foldingModel.getAllRegionsAtLine(3),
      <ExpectedRegion>[r3, r2, r1], '3');
  _assertRegions(foldingModel.getAllRegionsAtLine(4),
      <ExpectedRegion>[r4, r3, r2, r1], '4');
  _assertRegions(foldingModel.getAllRegionsAtLine(5),
      <ExpectedRegion>[r4, r3, r2, r1], '5');
  _assertRegions(foldingModel.getAllRegionsAtLine(6),
      <ExpectedRegion>[r3, r2, r1], '6');
  _assertRegions(foldingModel.getAllRegionsAtLine(7),
      <ExpectedRegion>[r3, r2, r1], '7');
  _assertRegions(foldingModel.getAllRegionsAtLine(8),
      <ExpectedRegion>[r2, r1], '8');
  _assertRegions(foldingModel.getAllRegionsAtLine(9), <ExpectedRegion>[r1],
      '9');
  _assertRegions(foldingModel.getAllRegionsAtLine(10), <ExpectedRegion>[r1],
      '10');
  _assertRegions(foldingModel.getAllRegionsAtLine(11), <ExpectedRegion>[],
      '11');
}

// ---------------------------------------------------------------------------
// Shared fixture for the collapse-state cases
// ---------------------------------------------------------------------------

const List<String> _collapseLines = <String>[
  '//#region',
  '//#endregion',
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

FoldingModel _collapseModel() {
  final FoldingModel m = _makeModel(_collapseLines);
  m.update(computeRanges(m.textModel as dynamic, false, _hashMarkers));
  return m;
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateRecursivly')`
// ---------------------------------------------------------------------------

void testSetCollapseStateRecursivly() {
  final FoldingModel foldingModel = _collapseModel();
  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 12, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  setCollapseStateLevelsDown(foldingModel, true, double.maxFinite, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r4, r5], '1');
  setCollapseStateLevelsDown(foldingModel, false, double.maxFinite, <int>[8]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '2');
  setCollapseStateLevelsDown(foldingModel, true, double.maxFinite, <int>[12]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2, r3, r4, r5], '3');
  setCollapseStateLevelsDown(foldingModel, false, double.maxFinite, <int>[7]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2], '4');
  setCollapseStateLevelsDown(foldingModel, false);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '5');
  setCollapseStateLevelsDown(foldingModel, true);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5], '6');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateAtLevel')`
// ---------------------------------------------------------------------------

void testSetCollapseStateAtLevel() {
  const List<String> lines = <String>[
    '//#region',
    '//#endregion',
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
    '  //#region',
    '  const bar = 9;',
    '  //#endregion',
    '}',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(
      computeRanges(foldingModel.textModel as dynamic, false,
          _indentHashMarkers));

  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 15, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  final ExpectedRegion r6 = r(13, 15, false);
  _assertRanges(foldingModel,
      <ExpectedRegion>[r1, r2, r3, r4, r5, r6]);

  setCollapseStateAtLevel(foldingModel, 1, true, <int>[]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r1, r2], '1');
  setCollapseStateAtLevel(foldingModel, 1, false, <int>[5]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2], '2');
  setCollapseStateAtLevel(foldingModel, 1, false, <int>[1]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '3');
  setCollapseStateAtLevel(foldingModel, 2, true, <int>[]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r6], '4');
  setCollapseStateAtLevel(foldingModel, 2, false, <int>[5, 6]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3], '5');
  setCollapseStateAtLevel(foldingModel, 3, true, <int>[4, 9]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r4], '6');
  setCollapseStateAtLevel(foldingModel, 3, false, <int>[4, 9]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3], '7');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateLevelsDown')`
// ---------------------------------------------------------------------------

void testSetCollapseStateLevelsDown() {
  final FoldingModel foldingModel = _collapseModel();
  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 12, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  setCollapseStateLevelsDown(foldingModel, true, 1, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3], '1');
  setCollapseStateLevelsDown(foldingModel, true, 2, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r4, r5], '2');
  setCollapseStateLevelsDown(foldingModel, false, 2, <int>[3]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r4, r5], '3');
  setCollapseStateLevelsDown(foldingModel, false, 2, <int>[2]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r4, r5], '4');
  setCollapseStateLevelsDown(foldingModel, true, 4, <int>[2]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r1, r4, r5], '5');
  setCollapseStateLevelsDown(foldingModel, false, 4, <int>[2, 3]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '6');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateLevelsUp')`
// ---------------------------------------------------------------------------

void testSetCollapseStateLevelsUp() {
  final FoldingModel foldingModel = _collapseModel();
  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 12, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  setCollapseStateLevelsUp(foldingModel, true, 1, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3], '1');
  setCollapseStateLevelsUp(foldingModel, true, 2, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2, r3], '2');
  setCollapseStateLevelsUp(foldingModel, false, 4, <int>[1, 3, 4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '3');
  setCollapseStateLevelsUp(foldingModel, true, 2, <int>[10]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r5], '4');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateUp')`
// ---------------------------------------------------------------------------

void testSetCollapseStateUp() {
  final FoldingModel foldingModel = _collapseModel();
  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 12, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  setCollapseStateUp(foldingModel, true, <int>[5]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r4], '1');
  setCollapseStateUp(foldingModel, true, <int>[5]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r3, r4], '2');
  setCollapseStateUp(foldingModel, true, <int>[4]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2, r3, r4], '3');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateForMatchingLines')`
// ---------------------------------------------------------------------------

void testSetCollapseStateForMatchingLines() {
  const List<String> lines = <String>[
    '/**',
    ' * the class',
    ' */',
    'class A {',
    '  /**',
    '   * the foo',
    '   */',
    '  void foo() {',
    '    /*',
    '     * the comment',
    '     */',
    '  }',
    '}',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(computeRanges(foldingModel.textModel as dynamic, false,
      _hashMarkers));

  final ExpectedRegion r1 = r(1, 3, false);
  final ExpectedRegion r2 = r(4, 12, false);
  final ExpectedRegion r3 = r(5, 7, false);
  final ExpectedRegion r4 = r(8, 11, false);
  final ExpectedRegion r5 = r(9, 11, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  // 1:1: `new RegExp('^\\s*' + escapeRegExpCharacters('/*'))`
  final RegExp regExp =
      RegExp('^\\s*' + escapeRegExpCharacters('/*'));
  setCollapseStateForMatchingLines(foldingModel, regExp, true);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r1, r3, r5], '1');
}

// ---------------------------------------------------------------------------
// 1:1: `test('setCollapseStateForRest')`
// ---------------------------------------------------------------------------

void testSetCollapseStateForRest() {
  final FoldingModel foldingModel = _collapseModel();
  final ExpectedRegion r1 = r(1, 2, false);
  final ExpectedRegion r2 = r(3, 12, false);
  final ExpectedRegion r3 = r(4, 11, false);
  final ExpectedRegion r4 = r(5, 6, false);
  final ExpectedRegion r5 = r(9, 10, false);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5]);

  setCollapseStateForRest(foldingModel, true, <int>[5]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r1, r5], '1');
  setCollapseStateForRest(foldingModel, false, <int>[5]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[], '2');
  setCollapseStateForRest(foldingModel, true, <int>[1]);
  _assertFoldedRanges(foldingModel, <ExpectedRegion>[r2, r3, r4, r5], '3');
  setCollapseStateForRest(foldingModel, true, <int>[3]);
  _assertFoldedRanges(
      foldingModel, <ExpectedRegion>[r1, r2, r3, r4, r5], '4');
}

// ---------------------------------------------------------------------------
// 1:1: `test('folding decoration')`
// ---------------------------------------------------------------------------

void testFoldingDecoration() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '      hoo();',
    '    }',
    '  }',
    '}',
  ];

  final FakeTextModel textModel = FakeTextModel(lines.join('\n'));
  final FoldingModel foldingModel =
      FoldingModel(textModel, TestDecorationProvider(textModel));
  foldingModel.update(computeRanges(textModel, false, null));

  final ExpectedRegion r1 = r(1, 6, false);
  final ExpectedRegion r2 = r(2, 5, false);
  final ExpectedRegion r3 = r(3, 4, false);

  _assertRanges(foldingModel, <ExpectedRegion>[r1, r2, r3]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'expanded'),
    d(2, 'expanded'),
    d(3, 'expanded')
  ]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(2)!
  ]);
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r(2, 5, true), r3]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'expanded'),
    d(2, 'collapsed'),
    d(3, 'hidden')
  ]);

  foldingModel.update(computeRanges(textModel, false, null));
  _assertRanges(foldingModel, <ExpectedRegion>[r1, r(2, 5, true), r3]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'expanded'),
    d(2, 'collapsed'),
    d(3, 'hidden')
  ]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(1)!
  ]);
  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 6, true),
    r(2, 5, true),
    r3
  ]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'collapsed'),
    d(2, 'hidden'),
    d(3, 'hidden')
  ]);

  foldingModel.update(computeRanges(textModel, false, null));
  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 6, true),
    r(2, 5, true),
    r3
  ]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'collapsed'),
    d(2, 'hidden'),
    d(3, 'hidden')
  ]);

  foldingModel.toggleCollapseState(<FoldingRegion>[
    foldingModel.getRegionAtLine(1)!,
    foldingModel.getRegionAtLine(3)!,
  ]);
  _assertRanges(foldingModel, <ExpectedRegion>[
    r1,
    r(2, 5, true),
    r(3, 4, true)
  ]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'expanded'),
    d(2, 'collapsed'),
    d(3, 'hidden')
  ]);

  foldingModel.update(computeRanges(textModel, false, null));
  _assertRanges(foldingModel, <ExpectedRegion>[
    r1,
    r(2, 5, true),
    r(3, 4, true)
  ]);
  _assertDecorations(foldingModel, <ExpectedDecoration>[
    d(1, 'expanded'),
    d(2, 'collapsed'),
    d(3, 'hidden')
  ]);
}

// ---------------------------------------------------------------------------
// 1:1: `test('fold jumping')`
// ---------------------------------------------------------------------------

void testFoldJumping() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '    if (1) {',
    '      a();',
    '    } else if (2) {',
    '      if (true) {',
    '        b();',
    '      }',
    '    } else {',
    '      c();',
    '    }',
    '  }',
    '}',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(computeRanges(foldingModel.textModel as dynamic, false, null));

  _assertRanges(foldingModel, <ExpectedRegion>[
    r(1, 12, false),
    r(2, 11, false),
    r(3, 4, false),
    r(5, 8, false),
    r(6, 7, false),
    r(9, 10, false),
  ]);

  // Test jump to parent.
  _eq(getParentFoldLine(7, foldingModel), 6);
  _eq(getParentFoldLine(6, foldingModel), 5);
  _eq(getParentFoldLine(5, foldingModel), 2);
  _eq(getParentFoldLine(2, foldingModel), 1);
  _eq(getParentFoldLine(1, foldingModel), null);

  // Test jump to previous.
  _eq(getPreviousFoldLine(10, foldingModel), 9);
  _eq(getPreviousFoldLine(9, foldingModel), 5);
  _eq(getPreviousFoldLine(5, foldingModel), 3);
  _eq(getPreviousFoldLine(3, foldingModel), null);
  _eq(getPreviousFoldLine(4, foldingModel), 3);
  _eq(getPreviousFoldLine(7, foldingModel), 6);
  _eq(getPreviousFoldLine(8, foldingModel), 6);

  // Test jump to next.
  _eq(getNextFoldLine(3, foldingModel), 5);
  _eq(getNextFoldLine(5, foldingModel), 9);
  _eq(getNextFoldLine(9, foldingModel), null);
  _eq(getNextFoldLine(4, foldingModel), 5);
  _eq(getNextFoldLine(7, foldingModel), 9);
  _eq(getNextFoldLine(8, foldingModel), 9);
}

// ---------------------------------------------------------------------------
// 1:1: `test('fold jumping issue #129503')`
// ---------------------------------------------------------------------------

void testFoldJumpingIssue129503() {
  const List<String> lines = <String>[
    '',
    'if True:',
    '  print(1)',
    'if True:',
    '  print(1)',
    '',
  ];

  final FoldingModel foldingModel = _makeModel(lines);
  foldingModel.update(computeRanges(foldingModel.textModel as dynamic, false, null));

  _assertRanges(foldingModel, <ExpectedRegion>[r(2, 3, false), r(4, 6, false)]);

  _eq(getNextFoldLine(1, foldingModel), 2);
  _eq(getNextFoldLine(2, foldingModel), 4);
  _eq(getNextFoldLine(3, foldingModel), 4);
  _eq(getNextFoldLine(4, foldingModel), null);
  _eq(getNextFoldLine(5, foldingModel), null);
  _eq(getNextFoldLine(6, foldingModel), null);

  _eq(getPreviousFoldLine(1, foldingModel), null);
  _eq(getPreviousFoldLine(2, foldingModel), null);
  _eq(getPreviousFoldLine(3, foldingModel), 2);
  _eq(getPreviousFoldLine(4, foldingModel), 2);
  _eq(getPreviousFoldLine(5, foldingModel), 4);
  _eq(getPreviousFoldLine(6, foldingModel), 4);
}

// ---------------------------------------------------------------------------
// 1:1: `test('removeManualRanges - ...')` (5 cases)
// ---------------------------------------------------------------------------

FoldRange _foldRange(int start, int end, int source) =>
    FoldRange(
        startLineNumber: start,
        endLineNumber: end,
        type: null,
        isCollapsed: false,
        source: source);

void testRemoveManualRangesCursorOnManual() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '      return;',
    '    }',
    '  }',
    '}',
  ];
  final FoldingModel foldingModel = _makeModel(lines);
  final List<FoldRange> ranges = <FoldRange>[
    _foldRange(1, 6, FoldSource.provider),
    _foldRange(2, 5, FoldSource.userDefined),
    _foldRange(3, 4, FoldSource.userDefined),
  ];
  foldingModel.update(FoldingRegions.fromFoldRanges(ranges));
  _assertRanges(foldingModel,
      <ExpectedRegion>[r(1, 6), r(2, 5), r(3, 4)]);

  foldingModel.removeManualRanges(<IRange>[Range(4, 1, 4, 1)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(1, 6), r(2, 5)]);

  foldingModel.removeManualRanges(<IRange>[Range(3, 1, 3, 1)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(1, 6)]);
}

void testRemoveManualRangesCursorSkipsProvider() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '    return;',
    '  }',
    '}',
  ];
  final FoldingModel foldingModel = _makeModel(lines);
  final List<FoldRange> ranges = <FoldRange>[
    _foldRange(1, 5, FoldSource.userDefined),
    _foldRange(2, 4, FoldSource.provider),
  ];
  foldingModel.update(FoldingRegions.fromFoldRanges(ranges));

  foldingModel.removeManualRanges(<IRange>[Range(3, 1, 3, 1)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(2, 4)]);
}

void testRemoveManualRangesCursorNotOnManual() {
  const List<String> lines = <String>[
    '// header',
    'class A {',
    '  void foo() {',
    '  }',
    '}',
    '// footer',
  ];
  final FoldingModel foldingModel = _makeModel(lines);
  final List<FoldRange> ranges = <FoldRange>[
    _foldRange(2, 4, FoldSource.provider),
    _foldRange(3, 4, FoldSource.userDefined),
  ];
  foldingModel.update(FoldingRegions.fromFoldRanges(ranges));
  _assertRanges(foldingModel, <ExpectedRegion>[r(2, 4), r(3, 4)]);

  foldingModel.removeManualRanges(<IRange>[Range(6, 1, 6, 2)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(2, 4), r(3, 4)]);

  foldingModel.removeManualRanges(<IRange>[Range(6, 1, 6, 1)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(2, 4)]);
}

void testRemoveManualRangesSingleLineSelection() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '    if (true) {',
    '      return;',
    '    }',
    '  }',
    '}',
  ];
  final FoldingModel foldingModel = _makeModel(lines);
  final List<FoldRange> ranges = <FoldRange>[
    _foldRange(1, 6, FoldSource.provider),
    _foldRange(2, 5, FoldSource.userDefined),
    _foldRange(3, 4, FoldSource.userDefined),
  ];
  foldingModel.update(FoldingRegions.fromFoldRanges(ranges));

  foldingModel.removeManualRanges(<IRange>[Range(4, 1, 4, 2)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(1, 6)]);
}

void testRemoveManualRangesSelectionRange() {
  const List<String> lines = <String>[
    'class A {',
    '  void foo() {',
    '  }',
    '  void bar() {',
    '  }',
    '}',
  ];
  final FoldingModel foldingModel = _makeModel(lines);
  final List<FoldRange> ranges = <FoldRange>[
    _foldRange(1, 5, FoldSource.provider),
    _foldRange(2, 3, FoldSource.userDefined),
    _foldRange(4, 5, FoldSource.userDefined),
  ];
  foldingModel.update(FoldingRegions.fromFoldRanges(ranges));
  _assertRanges(foldingModel,
      <ExpectedRegion>[r(1, 5), r(2, 3), r(4, 5)]);

  foldingModel.removeManualRanges(<IRange>[Range(2, 1, 3, 1)]);
  _assertRanges(foldingModel, <ExpectedRegion>[r(1, 5), r(4, 5)]);
}

void runAll() {
  testGetRegionAtLine();
  testCollapse();
  testUpdate();
  testDelete();
  testGetRegionsInside();
  testGetRegionsInsideWithLevel();
  testGetRegionAtLine2();
  testSetCollapseStateRecursivly();
  testSetCollapseStateAtLevel();
  testSetCollapseStateLevelsDown();
  testSetCollapseStateLevelsUp();
  testSetCollapseStateUp();
  testSetCollapseStateForMatchingLines();
  testSetCollapseStateForRest();
  testFoldingDecoration();
  testFoldJumping();
  testFoldJumpingIssue129503();
  testRemoveManualRangesCursorOnManual();
  testRemoveManualRangesCursorSkipsProvider();
  testRemoveManualRangesCursorNotOnManual();
  testRemoveManualRangesSingleLineSelection();
  testRemoveManualRangesSelectionRange();
}
