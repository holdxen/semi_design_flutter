// 1:1 replay of editor/test/browser/testCommand.ts.
// Truth: tool/ts2dart/_batch578_truth.cjs -> batch578_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/test/browser/test_command.dart'
    show ICommandForTest, IEditOperationBuilder, getEditOperation;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch578_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Command implements ICommandForTest {
  _Command(this.kind);
  final String kind;
  @override
  void getEditOperations(Object model, Object builder) {
    final dynamic b = builder as IEditOperationBuilder;
    final Range range = Range(1, 1, 1, 5);
    if (kind == 'ops') {
      b.addEditOperation(range, 'a');
      b.addTrackedEditOperation(range, 'b', true);
    } else {
      b.addEditOperation(range, 'x', false);
    }
  }
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  for (final String name in <String>['ops', 'defaults']) {
    test('getEditOperation $name matches real TS truth', () {
      final List<dynamic> actual = getEditOperation(
        const <String, Object>{},
        _Command(name),
      ).map((Object op) {
        final dynamic o = op;
        if (name == 'ops') {
          return <String, Object?>{
            'range': <String, Object?>{
              'startLineNumber': o.range.startLineNumber,
              'startColumn': o.range.startColumn,
              'endLineNumber': o.range.endLineNumber,
              'endColumn': o.range.endColumn,
            },
            'text': o.text,
            'forceMoveMarkers': o.forceMoveMarkers,
          };
        }
        return <String, Object?>{
          'text': o.text,
          'forceMoveMarkers': o.forceMoveMarkers,
        };
      }).toList();
      expect(actual, expected[name]);
    });
  }
}
