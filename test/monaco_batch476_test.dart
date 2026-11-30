// 1:1 replay of wordPartOperations.ts command behavior.
// Truth: tool/ts2dart/_batch476_truth.cjs -> batch476_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/core/range.dart' show Range;
import '../lib/src/monaco/editor/common/core/selection.dart' show Selection;
import '../lib/src/monaco/editor/common/languages/language_configuration.dart'
    show AutoClosingPairs, StandardAutoClosingPairConditional;
import '../lib/src/monaco/editor/common/core/word_character_classifier.dart'
    show getMapForWordSeparators;
import '../lib/src/monaco/editor/common/cursor/cursor_word_operations.dart'
    show DeleteWordContext, ITextModelForWordOperations;
import '../lib/src/monaco/editor/contrib/word_part_operations/browser/word_part_operations.dart'
    show
        CursorWordPartLeft,
        CursorWordPartRight,
        DeleteWordPartLeft,
        DeleteWordPartRight;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch476_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _Model implements ITextModelForWordOperations {
  @override
  int getLineCount() => 1;

  @override
  String getLineContent(int lineNumber) => 'abc def';

  @override
  int getLineMinColumn(int lineNumber) => 1;

  @override
  int getLineMaxColumn(int lineNumber) => 6;

  @override
  int getLineFirstNonWhitespaceColumn(int lineNumber) => 1;

  @override
  int getLineLastNonWhitespaceColumn(int lineNumber) => 7;

  @override
  Position normalizePosition(Position position, int affinity) => position;

  @override
  int getLineIndentColumn(int lineNumber) => 1;

  @override
  String getValueInRange(Range range) => '';
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  final sep = getMapForWordSeparators('', <String>[]);
  final model = _Model();
  final selection = Selection(1, 4, 1, 4);
  DeleteWordContext ctx() => DeleteWordContext(
        wordSeparators: sep,
        model: model,
        selection: selection,
        whitespaceHeuristics: true,
        autoClosingDelete: 'never',
        autoClosingBrackets: 'never',
        autoClosingQuotes: 'never',
        autoClosingPairs: AutoClosingPairs(const <StandardAutoClosingPairConditional>[]),
        autoClosedCharacters: <Range>[],
      );

  test('word part commands match the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{};
    final Range left = DeleteWordPartLeft().delete(ctx(), 0);
    actual['delete_left'] = <int>[
      left.startLineNumber,
      left.startColumn,
      left.endLineNumber,
      left.endColumn,
    ];
    final Range right = DeleteWordPartRight().delete(ctx(), 2);
    actual['delete_right'] = <int>[
      right.startLineNumber,
      right.startColumn,
      right.endLineNumber,
      right.endColumn,
    ];
    final Position ml = CursorWordPartLeft()
        .move(sep, model, Position(1, 5), 0, false);
    actual['move_left'] = <int>[ml.lineNumber, ml.column];
    final Position mr = CursorWordPartRight()
        .move(sep, model, Position(1, 5), 2, false);
    actual['move_right'] = <int>[mr.lineNumber, mr.column];

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}

