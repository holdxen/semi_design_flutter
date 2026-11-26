// 1:1 replay of `editor/common/cursor/cursor.ts` (1126 lines) pure algorithms.
// Truth: tool/ts2dart/_batch455_truth.cjs -> batch455_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/cursor/cursor.dart'
    show CommandExecutor, CompositionState;

class _LineModel {
  _LineModel(this.lines);
  final List<String> lines;
  String getLineContent(int lineNumber) => lines[lineNumber - 1];
}

List<Selection> _selections(List<List<int>> sels) => sels
    .map((s) => Selection(s[0], s[1], s[2], s[3]))
    .toList();

List<dynamic>? _compose(List<String> originalLines, List<List<int>> originalSel,
    List<String> currentLines, List<List<int>> currentSel) {
  final CompositionState state =
      CompositionState(_LineModel(originalLines), _selections(originalSel));
  final List<dynamic>? outcome = state.deduceOutcome(
      _LineModel(currentLines), _selections(currentSel));
  if (outcome == null) return null;
  return outcome.map((dynamic o) {
    final Range r = o.insertedTextRange as Range;
    return <dynamic>[
      o.deletedText,
      o.deletedSelectionStart,
      o.deletedSelectionEnd,
      o.insertedText,
      o.insertedSelectionStart,
      o.insertedSelectionEnd,
      <int>[
        r.startLineNumber,
        r.startColumn,
        r.endLineNumber,
        r.endColumn,
      ],
    ];
  }).toList();
}

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch455_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _TestId {
  _TestId(this.major, this.minor);
  final int major;
  final int minor;
}

class _TestOp {
  _TestOp(this.identifier, this.range);
  final _TestId identifier;
  final Range range;
}

Object? _op(int major, List<int> start, List<int> end) => _TestOp(
      _TestId(major, 0),
      Range(start[0], start[1], end[0], end[1]),
    );

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };
  final Map<String, dynamic> actual = <String, dynamic>{};
  void add(String name, Object? value) => actual[name] = value;

  add('composition_pure_insert', _compose(<String>['hello world'],
      <List<int>>[<int>[1, 6, 1, 6]], <String>['hello brave world'],
      <List<int>>[<int>[1, 6, 1, 11]]));
  add('composition_replace', _compose(<String>['hello world'],
      <List<int>>[<int>[1, 7, 1, 9]], <String>['hello brave world'],
      <List<int>>[<int>[1, 7, 1, 12]]));
  add('composition_multiline_selection', _compose(
      <String>['hello', 'world'],
      <List<int>>[<int>[1, 1, 2, 1]],
      <String>['hello', 'world'],
      <List<int>>[<int>[1, 1, 2, 1]]));
  add('composition_changed_line', _compose(<String>['hello'],
      <List<int>>[<int>[1, 1, 1, 1]], <String>['hello', 'world'],
      <List<int>>[<int>[1, 1, 1, 1]]));

  List<int> losers(List<Object?> ops) {
    final Map<String, bool> m = CommandExecutor.getLoserCursorMapForTest(ops);
    final List<int> result = m.keys.map(int.parse).toList()..sort();
    return result;
  }

  add('losers_no_overlap', losers(<Object?>[
        _op(0, <int>[1, 1], <int>[1, 3]),
        _op(1, <int>[1, 4], <int>[1, 6]),
      ]));
  add('losers_overlap', losers(<Object?>[
        _op(0, <int>[1, 1], <int>[1, 5]),
        _op(1, <int>[1, 4], <int>[1, 8]),
      ]));
  add('losers_three_overlap', losers(<Object?>[
        _op(0, <int>[1, 1], <int>[1, 4]),
        _op(1, <int>[1, 3], <int>[1, 6]),
        _op(2, <int>[1, 5], <int>[1, 9]),
      ]));
  add('losers_empty', losers(<Object?>[]));

  add('arrayEmpty_allNull',
      CommandExecutor.arrayIsEmptyForTest(<Object?>[null, null]));
  add('arrayEmpty_withOp', CommandExecutor.arrayIsEmptyForTest(<Object?>[
        null,
        _op(0, <int>[1, 1], <int>[1, 2]),
      ]));

  test('cursor.ts pure algorithms match the real TS results', () {
    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
