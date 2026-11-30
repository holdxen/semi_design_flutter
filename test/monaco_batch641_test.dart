// 1:1 replay of combineTextEditInfos.test.ts (50 randomized seeds).
// Truth: tool/ts2dart/_batch641_truth.cjs -> batch641_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/src/monaco/editor/test/common/model/bracket_pair_colorizer/combine_text_edit_infos.test.dart' as official;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/edits/text_edit.dart'
    show TextReplacement;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/before_edit_position_mapper.dart'
    show TextEditInfo;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/combine_text_edit_infos.dart'
    show combineTextEditInfos;
import 'package:semi_design_flutter/src/monaco/editor/common/model/bracket_pairs_text_model_part/bracket_pairs_tree/length.dart'
    show
      Length,
      lengthToObj,
      lengthToPosition,
      positionToLength,
      toLength;
import 'package:semi_design_flutter/src/monaco/editor/test/common/core/random.dart'
    show Random;

final List<Object?> _cases =
    ((jsonDecode(File('tool/ts2dart/batch641_truth.json').readAsStringSync())
            as Map<String, dynamic>)['cases'] as List)
        .cast<Object?>();

class _TextModel {
  _TextModel(this._text);
  String _text;
  String getValue() => _text;
  int getValueLength() => _text.length;

  ({int lineNumber, int column}) getPositionAt(int offset) {
    int line = 1;
    int column = 1;
    for (int i = 0; i < offset && i < _text.length; i++) {
      if (_text.codeUnitAt(i) == 10) {
        line++;
        column = 1;
      } else {
        column++;
      }
    }
    return (lineNumber: line, column: column);
  }

  int getOffsetAt(Position position) {
    final List<String> lines = _text.split('\n');
    int offset = 0;
    for (int line = 1; line < position.lineNumber; line++) {
      offset += lines[line - 1].length + 1;
    }
    return offset + position.column - 1;
  }

  String getValueInRange(Range range) {
    final int start = getOffsetAt(range.getStartPosition());
    final int end = getOffsetAt(range.getEndPosition());
    return _text.substring(start, end);
  }

  void applyEdits(List<TextReplacement> edits) {
    final List<TextReplacement> sorted = List<TextReplacement>.from(edits)
      ..sort((TextReplacement a, TextReplacement b) {
        final int line = b.range.startLineNumber - a.range.startLineNumber;
        return line != 0 ? line : b.range.startColumn - a.range.startColumn;
      });
    for (final TextReplacement edit in sorted) {
      final int start = getOffsetAt(edit.range.getStartPosition());
      final int end = getOffsetAt(edit.range.getEndPosition());
      _text = _text.substring(0, start) + edit.text + _text.substring(end);
    }
  }
}

TextEditInfo _getRandomEdit(_TextModel model, int rangeOffsetStart, Random rng) {
  final int textModelLength = model.getValueLength();
  final int offsetStart = rng.nextIntRange(rangeOffsetStart, textModelLength);
  final int offsetEnd = rng.nextIntRange(offsetStart, textModelLength);
  final int lineCount = rng.nextIntRange(0, 3);
  final int columnCount = rng.nextIntRange(0, 5);
  return TextEditInfo(
    positionToLength(_pos(model.getPositionAt(offsetStart))),
    positionToLength(_pos(model.getPositionAt(offsetEnd))),
    toLength(lineCount, columnCount),
  );
}

// Bridges the record returned by [_TextModel.getPositionAt] to Position.
Position _pos(({int lineNumber, int column}) p) => Position(p.lineNumber, p.column);

List<TextEditInfo> _getRandomEditInfos(
    _TextModel model, int count, Random rng) {
  final List<TextEditInfo> edits = <TextEditInfo>[];
  int i = 0;
  for (int j = 0; j < count; j++) {
    edits.add(_getRandomEdit(model, i, rng));
    i = model.getOffsetAt(lengthToPosition(edits[j].endOffset));
  }
  return edits;
}

TextReplacement _toEdit(TextEditInfo info) {
  final Object l = lengthToObj(info.newLength);
  final int lineCount = (l as dynamic).lineCount as int;
  final int columnCount = (l as dynamic).columnCount as int;
  final StringBuffer text = StringBuffer();
  for (int i = 0; i < lineCount; i++) {
    text.write('LLL\n');
  }
  for (int i = 0; i < columnCount; i++) {
    text.write('C');
  }
  return TextReplacement(
    Range.fromPositions(
      lengthToPosition(info.startOffset),
      end: lengthToPosition(info.endOffset),
    ),
    text.toString(),
  );
}

void main() {
  const String str = 'abcde\nfghij\nklmno\npqrst\n';
  group('combineTextEditInfos.test.ts (1:1 randomized replay)', () {
    test('official port runAll (50 seeds)', () => official.runAll());
    for (int seed = 0; seed < 50; seed++) {
      test('test$seed', () {
        final Random rng = Random.create(seed);
        final _TextModel m0 = _TextModel(str);
        final List<TextEditInfo> edits1 =
            _getRandomEditInfos(m0, rng.nextIntRange(1, 4), rng);
        final _TextModel m1 = _TextModel(m0.getValue());
        m1.applyEdits(edits1.map(_toEdit).toList());
        final List<TextEditInfo> edits2 =
            _getRandomEditInfos(m1, rng.nextIntRange(1, 4), rng);
        final _TextModel m2 = _TextModel(m1.getValue());
        m2.applyEdits(edits2.map(_toEdit).toList());

        final List<Object?> actual = combineTextEditInfos(edits1, edits2)
            .map((TextEditInfo e) => <Object?>[
                  e.startOffset,
                  e.endOffset,
                  e.newLength,
                ])
            .toList();
        final List<Object?> expected =
            ((_cases[seed] as List<Object?>)[1] as List).cast<Object?>();
        expect(jsonEncode(actual), jsonEncode(expected));
      });
    }
  });
}
