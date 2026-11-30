// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/view_model/glyphLanesModel.test.ts
// @bfbf12b
// Translated 1:1. All four cases preserved.
// ---------------------------------------------------------------------------

import '../../../common/core/range.dart' show Range;
import '../../../common/model.dart' show GlyphMarginLane;
import '../../../common/view_model/glyph_lanes_model.dart'
    show GlyphMarginLanesModel;

late GlyphMarginLanesModel _model;
Range lineRange(int startLineNumber, int endLineNumber) =>
    Range(startLineNumber, 1, endLineNumber, 1);

void _assertLines(int fromLine, int n, List<List<int>> expected, String msg) {
  final List<List<int>> result = <List<int>>[];
  for (int i = 0; i < n; i++) {
    result.add(_model.getLanesAtLine(fromLine + i));
  }
  final bool ok = _listEquals(result, expected);
  assert(ok, '$msg (fromLine: $fromLine, n: $n): expected $expected, got $result');
}

bool _listEquals(List<List<int>> a, List<List<int>> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].length != b[i].length) return false;
    for (int j = 0; j < a[i].length; j++) {
      if (a[i][j] != b[i][j]) return false;
    }
  }
  return true;
}

void _setup() => _model = GlyphMarginLanesModel(10);

/// 1:1: `test('handles empty')`
void testHandlesEmpty() {
  _setup();
  assert(_model.requiredLanes == 1, 'requiredLanes');
  _assertLines(1, 1, <List<int>>[
    <int>[GlyphMarginLane.Center],
  ], 'handles empty');
}

/// 1:1: `test('works with a single line range')`
void testSingleLineRange() {
  _setup();
  _model.push(GlyphMarginLane.Left, lineRange(2, 3));
  assert(_model.requiredLanes == 1, 'requiredLanes');
  _assertLines(1, 5, <List<int>>[
    <int>[GlyphMarginLane.Center], // 1
    <int>[GlyphMarginLane.Left], // 2
    <int>[GlyphMarginLane.Left], // 3
    <int>[GlyphMarginLane.Center], // 4
    <int>[GlyphMarginLane.Center], // 5
  ], 'single line range');
}

/// 1:1: `test('persists ranges')`
void testPersistsRanges() {
  _setup();
  _model.push(GlyphMarginLane.Left, lineRange(2, 3), true);
  assert(_model.requiredLanes == 1, 'requiredLanes');
  _assertLines(1, 5, <List<int>>[
    <int>[GlyphMarginLane.Left], // 1
    <int>[GlyphMarginLane.Left], // 2
    <int>[GlyphMarginLane.Left], // 3
    <int>[GlyphMarginLane.Left], // 4
    <int>[GlyphMarginLane.Left], // 5
  ], 'persists ranges');
}

/// 1:1: `test('handles overlaps')`
void testHandlesOverlaps() {
  _setup();
  _model.push(GlyphMarginLane.Left, lineRange(6, 9));
  _model.push(GlyphMarginLane.Right, lineRange(5, 7));
  _model.push(GlyphMarginLane.Center, lineRange(7, 8));
  assert(_model.requiredLanes == 3, 'requiredLanes');
  _assertLines(5, 6, <List<int>>[
    <int>[GlyphMarginLane.Right], // 5
    <int>[GlyphMarginLane.Left, GlyphMarginLane.Right], // 6
    <int>[
      GlyphMarginLane.Left,
      GlyphMarginLane.Center,
      GlyphMarginLane.Right
    ], // 7
    <int>[GlyphMarginLane.Left, GlyphMarginLane.Center], // 8
    <int>[GlyphMarginLane.Left], // 9
    <int>[GlyphMarginLane.Center], // 10
  ], 'handles overlaps');
}

void runAll() {
  testHandlesEmpty();
  testSingleLineRange();
  testPersistsRanges();
  testHandlesOverlaps();
}
