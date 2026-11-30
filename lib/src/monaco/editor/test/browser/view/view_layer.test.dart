// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/view/viewLayer.test.ts
// @bfbf12b (247 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../browser/view/view_layer.dart'
    show ILine, ILineFactory, RenderedLinesCollection;

class TestLine implements ILine {
  TestLine(this.id);

  final String id;
  bool pinged = false;

  @override
  void onContentChanged() => pinged = true;

  @override
  void onTokensChanged() => pinged = true;
}

class LinesState {
  LinesState(this.startLineNumber, this.lines, this.pinged);

  final int startLineNumber;
  final List<String> lines;
  final List<bool> pinged;

  @override
  bool operator ==(Object other) =>
      other is LinesState &&
      other.startLineNumber == startLineNumber &&
      _listEquals(other.lines, lines) &&
      _listEquals(other.pinged, pinged);

  @override
  int get hashCode => Object.hash(startLineNumber, lines, pinged);
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

RenderedLinesCollection<TestLine> _fresh() {
  final RenderedLinesCollection<TestLine> col =
      RenderedLinesCollection<TestLine>(
          _Factory()); // { createLine: () => new TestLine('new') }
  col.setForTest(6, <TestLine>[
    TestLine('old6'),
    TestLine('old7'),
    TestLine('old8'),
    TestLine('old9'),
  ]);
  return col;
}

class _Factory implements ILineFactory<TestLine> {
  @override
  TestLine createLine() => TestLine('new');
}

LinesState _state(RenderedLinesCollection<TestLine> col) {
  final List<String> lines = <String>[];
  final List<bool> pinged = <bool>[];
  for (int lineNumber = col.getStartLineNumber();
      lineNumber <= col.getEndLineNumber();
      lineNumber++) {
    lines.add(col.getLine(lineNumber).id);
    pinged.add(col.getLine(lineNumber).pinged);
  }
  return LinesState(col.getStartLineNumber(), lines, pinged);
}

LinesState _s(int start, List<String> lines, [List<bool>? pinged]) =>
    LinesState(start, lines, pinged ?? List<bool>.filled(lines.length, false));

void _assertState(RenderedLinesCollection<TestLine> col, LinesState expected) {
  final LinesState actual = _state(col);
  if (actual != expected) {
    throw StateError('state mismatch: $actual != $expected');
  }
}

void _assertEq(Object? actual, Object? expected) {
  final bool equal = actual is List && expected is List
      ? _listEquals(actual, expected)
      : actual == expected;
  if (!equal) {
    throw StateError('mismatch: $actual != $expected');
  }
}

void runAll() {
  final List<List<Object?>> deleteCases = <List<Object?>>[
    <Object?>['A1', 3, 3, <String>[], _s(5, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['A2', 3, 4, <String>[], _s(4, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['A3', 3, 5, <String>[], _s(3, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['A4', 3, 6, <String>['old6'], _s(3, <String>['old7', 'old8', 'old9'])],
    <Object?>['A5', 3, 7, <String>['old6', 'old7'], _s(3, <String>['old8', 'old9'])],
    <Object?>['A6', 3, 8, <String>['old6', 'old7', 'old8'], _s(3, <String>['old9'])],
    <Object?>['A7', 3, 9, <String>['old6', 'old7', 'old8', 'old9'], _s(3, <String>[])],
    <Object?>['A8', 3, 10, <String>['old6', 'old7', 'old8', 'old9'], _s(3, <String>[])],
    <Object?>['B1', 5, 5, <String>[], _s(5, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['B2', 5, 6, <String>['old6'], _s(5, <String>['old7', 'old8', 'old9'])],
    <Object?>['B3', 5, 7, <String>['old6', 'old7'], _s(5, <String>['old8', 'old9'])],
    <Object?>['B4', 5, 8, <String>['old6', 'old7', 'old8'], _s(5, <String>['old9'])],
    <Object?>['B5', 5, 9, <String>['old6', 'old7', 'old8', 'old9'], _s(5, <String>[])],
    <Object?>['B6', 5, 10, <String>['old6', 'old7', 'old8', 'old9'], _s(5, <String>[])],
    <Object?>['C1', 6, 6, <String>['old6'], _s(6, <String>['old7', 'old8', 'old9'])],
    <Object?>['C2', 6, 7, <String>['old6', 'old7'], _s(6, <String>['old8', 'old9'])],
    <Object?>['C3', 6, 8, <String>['old6', 'old7', 'old8'], _s(6, <String>['old9'])],
    <Object?>['C4', 6, 9, <String>['old6', 'old7', 'old8', 'old9'], _s(6, <String>[])],
    <Object?>['C5', 6, 10, <String>['old6', 'old7', 'old8', 'old9'], _s(6, <String>[])],
    <Object?>['D1', 7, 7, <String>['old7'], _s(6, <String>['old6', 'old8', 'old9'])],
    <Object?>['D2', 7, 8, <String>['old7', 'old8'], _s(6, <String>['old6', 'old9'])],
    <Object?>['D3', 7, 9, <String>['old7', 'old8', 'old9'], _s(6, <String>['old6'])],
    <Object?>['D4', 7, 10, <String>['old7', 'old8', 'old9'], _s(6, <String>['old6'])],
    <Object?>['E1', 8, 8, <String>['old8'], _s(6, <String>['old6', 'old7', 'old9'])],
    <Object?>['E2', 8, 9, <String>['old8', 'old9'], _s(6, <String>['old6', 'old7'])],
    <Object?>['E3', 8, 10, <String>['old8', 'old9'], _s(6, <String>['old6', 'old7'])],
    <Object?>['F1', 9, 9, <String>['old9'], _s(6, <String>['old6', 'old7', 'old8'])],
    <Object?>['F2', 9, 10, <String>['old9'], _s(6, <String>['old6', 'old7', 'old8'])],
    <Object?>['G1', 10, 10, <String>[], _s(6, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['G2', 10, 11, <String>[], _s(6, <String>['old6', 'old7', 'old8', 'old9'])],
    <Object?>['H1', 11, 13, <String>[], _s(6, <String>['old6', 'old7', 'old8', 'old9'])],
  ];
  for (final List<Object?> c in deleteCases) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final List<TestLine>? deleted =
        col.onLinesDeleted(c[1] as int, c[2] as int);
    _assertEq((deleted ?? <TestLine>[]).map((TestLine l) => l.id).toList(), c[3]);
    _assertState(col, c[4] as LinesState);
  }

  final List<List<Object?>> changeCases = <List<Object?>>[
    <Object?>[3, false, <bool>[false, false, false, false]],
    <Object?>[4, false, <bool>[false, false, false, false]],
    <Object?>[5, false, <bool>[false, false, false, false]],
    <Object?>[6, true, <bool>[true, false, false, false]],
    <Object?>[7, true, <bool>[false, true, false, false]],
    <Object?>[8, true, <bool>[false, false, true, false]],
    <Object?>[9, true, <bool>[false, false, false, true]],
    <Object?>[10, false, <bool>[false, false, false, false]],
    <Object?>[11, false, <bool>[false, false, false, false]],
  ];
  for (final List<Object?> c in changeCases) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final bool pinged = col.onLinesChanged(c[0] as int, 1);
    _assertEq(pinged, c[1]);
    _assertState(col, _s(6, <String>['old6', 'old7', 'old8', 'old9'], c[2] as List<bool>));
  }

  final List<List<Object?>> insertCases = <List<Object?>>[
    <Object?>['A1', 3, 3, <String>[], 7],
    <Object?>['A2', 3, 4, <String>[], 8],
    <Object?>['A3', 3, 5, <String>[], 9],
    <Object?>['A4', 3, 6, <String>[], 10],
    <Object?>['A5', 3, 7, <String>[], 11],
    <Object?>['A6', 3, 8, <String>[], 12],
    <Object?>['A7', 3, 9, <String>[], 13],
    <Object?>['A8', 3, 10, <String>[], 14],
    <Object?>['B1', 5, 5, <String>[], 7],
    <Object?>['B2', 5, 6, <String>[], 8],
    <Object?>['B3', 5, 7, <String>[], 9],
    <Object?>['B4', 5, 8, <String>[], 10],
    <Object?>['B5', 5, 9, <String>[], 11],
    <Object?>['B6', 5, 10, <String>[], 12],
    <Object?>['C1', 6, 6, <String>[], 7],
    <Object?>['C2', 6, 7, <String>[], 8],
    <Object?>['C3', 6, 8, <String>[], 9],
    <Object?>['C4', 6, 9, <String>[], 10],
    <Object?>['C5', 6, 10, <String>[], 11],
    <Object?>['D1', 7, 7, <String>['old9'], 6],
    <Object?>['D2', 7, 8, <String>['old8', 'old9'], 6],
    <Object?>['D3', 7, 9, <String>['old7', 'old8', 'old9'], 6],
    <Object?>['D4', 7, 10, <String>['old7', 'old8', 'old9'], 6],
    <Object?>['E1', 8, 8, <String>['old9'], 6],
    <Object?>['E2', 8, 9, <String>['old8', 'old9'], 6],
    <Object?>['E3', 8, 10, <String>['old8', 'old9'], 6],
    <Object?>['F1', 9, 9, <String>['old9'], 6],
    <Object?>['F2', 9, 10, <String>['old9'], 6],
    <Object?>['G1', 10, 10, <String>[], 6],
    <Object?>['G2', 10, 11, <String>[], 6],
    <Object?>['H1', 11, 13, <String>[], 6],
  ];
  final Map<String, List<String>> insertExpectedLines = <String, List<String>>{
    'A1': <String>['old6', 'old7', 'old8', 'old9'],
    'A2': <String>['old6', 'old7', 'old8', 'old9'],
    'A3': <String>['old6', 'old7', 'old8', 'old9'],
    'A4': <String>['old6', 'old7', 'old8', 'old9'],
    'A5': <String>['old6', 'old7', 'old8', 'old9'],
    'A6': <String>['old6', 'old7', 'old8', 'old9'],
    'A7': <String>['old6', 'old7', 'old8', 'old9'],
    'A8': <String>['old6', 'old7', 'old8', 'old9'],
    'B1': <String>['old6', 'old7', 'old8', 'old9'],
    'B2': <String>['old6', 'old7', 'old8', 'old9'],
    'B3': <String>['old6', 'old7', 'old8', 'old9'],
    'B4': <String>['old6', 'old7', 'old8', 'old9'],
    'B5': <String>['old6', 'old7', 'old8', 'old9'],
    'B6': <String>['old6', 'old7', 'old8', 'old9'],
    'C1': <String>['old6', 'old7', 'old8', 'old9'],
    'C2': <String>['old6', 'old7', 'old8', 'old9'],
    'C3': <String>['old6', 'old7', 'old8', 'old9'],
    'C4': <String>['old6', 'old7', 'old8', 'old9'],
    'C5': <String>['old6', 'old7', 'old8', 'old9'],
    'D1': <String>['old6', 'new', 'old7', 'old8'],
    'D2': <String>['old6', 'new', 'new', 'old7'],
    'D3': <String>['old6'],
    'D4': <String>['old6'],
    'E1': <String>['old6', 'old7', 'new', 'old8'],
    'E2': <String>['old6', 'old7'],
    'E3': <String>['old6', 'old7'],
    'F1': <String>['old6', 'old7', 'old8'],
    'F2': <String>['old6', 'old7', 'old8'],
    'G1': <String>['old6', 'old7', 'old8', 'old9'],
    'G2': <String>['old6', 'old7', 'old8', 'old9'],
    'H1': <String>['old6', 'old7', 'old8', 'old9'],
  };
  for (final List<Object?> c in insertCases) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final List<TestLine>? deleted =
        col.onLinesInserted(c[1] as int, c[2] as int);
    _assertEq((deleted ?? <TestLine>[]).map((TestLine l) => l.id).toList(), c[3]);
    _assertState(col, _s(c[4] as int, insertExpectedLines[c[0] as String]!));
  }

  final List<List<Object?>> tokenCases = <List<Object?>>[
    <Object?>[3, 3, false, <bool>[false, false, false, false]],
    <Object?>[3, 5, false, <bool>[false, false, false, false]],
    <Object?>[3, 6, true, <bool>[true, false, false, false]],
    <Object?>[6, 6, true, <bool>[true, false, false, false]],
    <Object?>[5, 10, true, <bool>[true, true, true, true]],
    <Object?>[8, 9, true, <bool>[false, false, true, true]],
    <Object?>[8, 11, true, <bool>[false, false, true, true]],
    <Object?>[10, 10, false, <bool>[false, false, false, false]],
    <Object?>[10, 11, false, <bool>[false, false, false, false]],
  ];
  for (final List<Object?> c in tokenCases) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final bool pinged = col.onTokensChanged(<({int fromLineNumber, int toLineNumber})>[
      (fromLineNumber: c[0] as int, toLineNumber: c[1] as int)
    ]);
    _assertEq(pinged, c[2]);
    _assertState(col, _s(6, <String>['old6', 'old7', 'old8', 'old9'], c[3] as List<bool>));
  }
}
