// 1:1 replay of editor/contrib/word_operations/test/browser/wordTestUtils.ts.
// Truth: tool/ts2dart/_batch559_truth.cjs -> batch559_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/position.dart' show IPosition, Position;
import '../lib/src/monaco/editor/contrib/word_operations/test/browser/word_test_utils.dart'
    as utils;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch559_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Editor implements utils.ITestCodeEditor {
  _Editor(this.position);
  IPosition position;
  @override
  void setPosition(IPosition p) => position = p;
  @override
  IPosition getPosition() => position;
}

String _pe(IPosition p) => '${p.lineNumber}:${p.column}';

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };
  final Map<String, String> texts = <String, String>{
    'simple': 'ab|cd|e',
    'lines': 'a|b\ncd|',
    'start': '|abc',
    'end': 'abc|',
    'none': 'abc',
    'dup': '|a|',
  };

  setUp(() {
    utils.withTestCodeEditor = (
      String text,
      Object options,
      void Function(utils.ITestCodeEditor editor) callback,
    ) {
      callback(_Editor(Position(1, 1)));
    };
  });

  for (final String name in texts.keys) {
    test('deserialize $name matches real TS truth', () {
      final result = utils.deserializePipePositions(texts[name]!);
      expect(<Object?>[
        result.text,
        result.positions.map((p) => <Object?>[p.lineNumber, p.column]).toList(),
      ], expected['deserialize:$name']);
    });
    test('serialize $name matches real TS truth', () {
      final result = utils.deserializePipePositions(texts[name]!);
      expect(utils.serializePipePositions(result.text, result.positions),
          expected['serialize:$name']);
    });
  }

  test('repeated action matches real TS truth', () {
    final List<Position> stops = utils.testRepeatedActionAndExtractPositions(
      'abc',
      Position(1, 1),
      (utils.ITestCodeEditor editor) {
        final IPosition p = editor.getPosition();
        editor.setPosition(Position(p.lineNumber, p.column + 1));
      },
      (utils.ITestCodeEditor editor) =>
          Position(editor.getPosition().lineNumber, editor.getPosition().column),
      (utils.ITestCodeEditor editor) => editor.getPosition().column >= 3,
    );
    expect(
      stops.map((p) => <Object?>[p.lineNumber, p.column]).toList(),
      expected['repeat'],
    );
  });
}
