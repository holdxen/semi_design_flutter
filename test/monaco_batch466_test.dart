// 1:1 replay of editor/test/browser/view/viewLayer.test.ts RenderedLinesCollection suites.
// Truth: tool/ts2dart/_batch466_truth.cjs -> batch466_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/view/view_layer.dart'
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

class _Factory implements ILineFactory<TestLine> {
  @override
  TestLine createLine() => TestLine('new');
}

RenderedLinesCollection<TestLine> _fresh() {
  final RenderedLinesCollection<TestLine> col =
      RenderedLinesCollection<TestLine>(_Factory());
  col.setForTest(6, <TestLine>[
    TestLine('old6'),
    TestLine('old7'),
    TestLine('old8'),
    TestLine('old9'),
  ]);
  return col;
}

Map<String, Object?> _state(RenderedLinesCollection<TestLine> col) {
  final ({int rendLineNumberStart, List<TestLine> lines}) g = col.getForTest();
  return <String, Object?>{
    'start': g.rendLineNumberStart,
    'lines': g.lines.map((TestLine l) => l.id).toList(),
    'pinged': g.lines.map((TestLine l) => l.pinged).toList(),
  };
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch466_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  for (final List<dynamic> c in <List<dynamic>>[
    <dynamic>['A1', 3, 3],
    <dynamic>['A3', 3, 5],
    <dynamic>['A4', 3, 6],
    <dynamic>['A5', 3, 7],
    <dynamic>['A7', 3, 9],
    <dynamic>['A8', 3, 10],
    <dynamic>['B1', 5, 5],
    <dynamic>['B2', 5, 6],
    <dynamic>['B5', 5, 9],
    <dynamic>['C1', 6, 6],
    <dynamic>['C3', 6, 8],
    <dynamic>['C5', 6, 10],
    <dynamic>['D1', 7, 7],
    <dynamic>['D3', 7, 9],
    <dynamic>['E2', 8, 9],
    <dynamic>['F1', 9, 9],
    <dynamic>['G1', 10, 10],
    <dynamic>['H1', 11, 13],
  ]) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final List<TestLine>? deleted =
        col.onLinesDeleted(c[1] as int, c[2] as int);
    add('del_${c[0]}', <String, Object?>{
      'deleted': (deleted ?? <TestLine>[]).map((TestLine l) => l.id).toList(),
      'state': _state(col),
    });
  }

  for (final int n in <int>[3, 5, 6, 7, 8, 9, 10, 11]) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final bool pinged = col.onLinesChanged(n, 1);
    add('chg_$n', <String, Object?>{'pinged': pinged, 'state': _state(col)});
  }

  for (final List<dynamic> c in <List<dynamic>>[
    <dynamic>['A1', 3, 3],
    <dynamic>['A4', 3, 6],
    <dynamic>['A8', 3, 10],
    <dynamic>['B3', 5, 7],
    <dynamic>['C1', 6, 6],
    <dynamic>['C5', 6, 10],
    <dynamic>['D1', 7, 7],
    <dynamic>['D2', 7, 8],
    <dynamic>['D3', 7, 9],
    <dynamic>['D4', 7, 10],
    <dynamic>['E1', 8, 8],
    <dynamic>['E2', 8, 9],
    <dynamic>['F1', 9, 9],
    <dynamic>['G1', 10, 10],
    <dynamic>['H1', 11, 13],
  ]) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final List<TestLine>? deleted =
        col.onLinesInserted(c[1] as int, c[2] as int);
    add('ins_${c[0]}', <String, Object?>{
      'deleted': (deleted ?? <TestLine>[]).map((TestLine l) => l.id).toList(),
      'state': _state(col),
    });
  }

  for (final List<dynamic> c in <List<dynamic>>[
    <dynamic>['outsideAbove', 1, 5],
    <dynamic>['partialStart', 5, 7],
    <dynamic>['inside', 7, 8],
    <dynamic>['partialEnd', 8, 11],
    <dynamic>['outsideBelow', 10, 12],
    <dynamic>['spanAll', 1, 20],
  ]) {
    final RenderedLinesCollection<TestLine> col = _fresh();
    final bool notified = col.onTokensChanged(<({int fromLineNumber, int toLineNumber})>[
      (fromLineNumber: c[1] as int, toLineNumber: c[2] as int)
    ]);
    add('tok_${c[0]}', <String, Object?>{
      'notified': notified,
      'state': _state(col),
    });
  }

  test('RenderedLinesCollection matches the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
