// Upstream: `src/vs/editor/test/common/model/bracketPairColorizer/beforeEditPositionMapper.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart targets (both new for this file, ported 1:1 from
// `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/`):
//  * `lib/src/monaco/textbuffer/length.dart` — `length.ts` (`toLength`,
//    `lengthOfString`, `lengthToObj`, `lengthToPosition`, `positionToLength`,
//    `lengthAdd`, `lengthDiffNonNegative`, `lengthLessThanEqual`);
//  * `lib/src/monaco/textbuffer/before_edit_position_mapper.dart` —
//    `beforeEditPositionMapper.ts` (`TextEditInfo`, `BeforeEditPositionMapper`).
//
// Every expectation is the upstream expected `string[]` of `compute(...)`,
// copied verbatim (including the U+221E `∞` markers and the two-space padding),
// and `compute` below is a 1:1 transcription of the upstream helper of the same
// name: split the edited text, then for every line and every column emit the
// line text, the mapped old line number, the mapped old column, and the line /
// column distance to the next change.
//
// Observation-surface mapping (documented, because it is not 1:1):
//  * upstream `export class TextEdit extends TextEditInfo` (its `newLength` is
//    `lengthOfString(newText)`) is built by the local `_textEdit` helper, which
//    calls the same `lengthOfString`;
//  * upstream `applyLineColumnEdits` (the test-local `PositionOffsetTransformer`
//    + reverse-order splicing) is kept verbatim, over `StringText`'s
//    `PositionOffsetTransformer` (the production class) for `getOffset`;
//  * the test-local `splitLines` is transcribed next to this helper (this repo
//    keeps no copy of `base/common/strings.splitLines`); it splits on
//    `\r\n|\r|\n`, one entry per line, no trailing empty entry;
//  * `assert.deepStrictEqual(actual, expected)` -> `expect(compute(...), expected)`
//    (element-wise string equality of the same list).
//
// The whole file is ported: 1 upstream `suite` (`Bracket Pair Colorizer -
// BeforeEditPositionMapper`) with 9 `test(...)` cases, 0 skips.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/abstract_text.dart';
import 'package:semi_design_flutter/src/monaco/diff/text_text_length.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/before_edit_position_mapper.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/length.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// Upstream test-local `export class TextEdit extends TextEditInfo`, which adds
/// `public readonly newText` to the info (`super(startOffset, endOffset,
/// lengthOfString(newText))`).
class _UpstreamTextEdit {
  _UpstreamTextEdit(Length startOffset, Length endOffset, this.newText)
      : info = TextEditInfo(
            startOffset, endOffset, lengthOfString(newText));

  final TextEditInfo info;
  final String newText;
}

/// Upstream `new TextEdit(startOffset, endOffset, newText)`.
_UpstreamTextEdit _textEdit(
        Length startOffset, Length endOffset, String newText) =>
    _UpstreamTextEdit(startOffset, endOffset, newText);

/// 1:1: the upstream test helper `compute(inputArr, edits)`.
///
/// The upstream body is reproduced step by step: `applyLineColumnEdits` builds
/// the edited text, `splitLines` gives the new lines, and for every line and
/// every column the mapper reports the offset before the change plus the
/// distance to the next change (both rendered through `lengthToObj`).
///
/// Upstream reads the replacement text back from the public `newText` field of
/// its test-local `TextEdit extends TextEditInfo`; the pair list [edits] keeps
/// that field next to the info (see [_UpstreamTextEdit]).
List<String> _compute(List<String> inputArr, List<_UpstreamTextEdit> edits) {
  final List<String> newLines = _splitLines(_applyLineColumnEdits(
    inputArr.join('\n'),
    <({Range range, String text})>[
      for (final _UpstreamTextEdit e in edits)
        (
          range: Range.fromPositions(lengthToPosition(e.info.startOffset),
              lengthToPosition(e.info.endOffset)),
          text: e.newText,
        ),
    ],
  ));

  final BeforeEditPositionMapper mapper = BeforeEditPositionMapper(
      <TextEditInfo>[for (final _UpstreamTextEdit e in edits) e.info]);

  final List<String> result = <String>[];

  int lineIdx = 0;
  for (final String line in newLines) {
    String lineLine = '';
    String colLine = '';
    String lineStr = '';

    String colDist = '';
    String lineDist = '';

    for (int colIdx = 0; colIdx <= line.length; colIdx++) {
      final Length before =
          mapper.getOffsetBeforeChange(toLength(lineIdx, colIdx));
      final TextLength beforeObj = lengthToObj(before);
      if (colIdx < line.length) {
        lineStr += _rightPad(line[colIdx], 3);
      }
      lineLine += _rightPad('${beforeObj.lineCount}', 3);
      colLine += _rightPad('${beforeObj.columnCount}', 3);

      final Length? distLen =
          mapper.getDistanceToNextChange(toLength(lineIdx, colIdx));
      if (distLen == null) {
        lineDist += '\u221E  ';
        colDist += '\u221E  ';
      } else {
        final TextLength dist = lengthToObj(distLen);
        lineDist += _rightPad('${dist.lineCount}', 3);
        colDist += _rightPad('${dist.columnCount}', 3);
      }
    }
    result.add(lineStr);

    result.add(lineLine);
    result.add(colLine);

    result.add(lineDist);
    result.add(colDist);

    lineIdx++;
  }

  return result;
}

/// 1:1: `applyLineColumnEdits(text, edits)` (test-local).
String _applyLineColumnEdits(String text, List<({Range range, String text})> edits) {
  final PositionOffsetTransformer transformer = PositionOffsetTransformer(text);
  final List<({int startOffset, int endOffset, String text})> offsetEdits =
      <({int startOffset, int endOffset, String text})>[
    for (final ({Range range, String text}) e in edits)
      (
        startOffset: transformer.getOffset(e.range.getStartPosition()),
        endOffset: transformer.getOffset(e.range.getEndPosition()),
        text: e.text,
      ),
  ];

  offsetEdits.sort((a, b) => b.startOffset - a.startOffset);

  String result = text;
  for (final ({int startOffset, int endOffset, String text}) edit
      in offsetEdits) {
    result = result.substring(0, edit.startOffset) +
        edit.text +
        result.substring(edit.endOffset);
  }

  return result;
}

/// 1:1: `rightPad(str, len)` (test-local).
String _rightPad(String str, int len) {
  String result = str;
  while (result.length < len) {
    result += ' ';
  }
  return result;
}

/// 1:1: `base/common/strings.ts` `splitLines(str)` (`\r\n|\r|\n`).
List<String> _splitLines(String str) {
  final List<String> result = <String>[];
  int start = 0;
  int i = 0;
  while (i < str.length) {
    final String ch = str[i];
    if (ch == '\r') {
      result.add(str.substring(start, i));
      if (i + 1 < str.length && str[i + 1] == '\n') i++;
      i++;
      start = i;
    } else if (ch == '\n') {
      result.add(str.substring(start, i));
      i++;
      start = i;
    } else {
      i++;
    }
  }
  result.add(str.substring(start));
  return result;
}

void main() {
  group('Bracket Pair Colorizer - BeforeEditPositionMapper', () {
    test('Single-Line 1', () {
      expect(
        _compute(
            [
            '0123456789',
            ]
        ,
            [
            _textEdit(toLength(0, 4), toLength(0, 7), 'xy')
            ]
        ),
        [
        '0  1  2  3  x  y  7  8  9  ', // The line

        '0  0  0  0  0  0  0  0  0  0  ', // the old line numbers
        '0  1  2  3  4  5  7  8  9  10 ', // the old columns

        '0  0  0  0  0  0  ∞  ∞  ∞  ∞  ', // line count until next change
        '4  3  2  1  0  0  ∞  ∞  ∞  ∞  ', // column count until next change
        ]
      );
    });

    test('Single-Line 2', () {
      expect(
        _compute(
            [
            '0123456789',
            ]
        ,
            [
            _textEdit(toLength(0, 2), toLength(0, 4), 'xxxx'),
            _textEdit(toLength(0, 6), toLength(0, 6), 'yy')
            ]
        ),
        [
        '0  1  x  x  x  x  4  5  y  y  6  7  8  9  ',

        '0  0  0  0  0  0  0  0  0  0  0  0  0  0  0  ',
        '0  1  2  3  4  5  4  5  6  7  6  7  8  9  10 ',

        '0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ',
        '2  1  0  0  0  0  2  1  0  0  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Replace 1', () {
      expect(
        _compute(
            [
            '₀₁₂₃₄₅₆₇₈₉',
            '0123456789',
            '⁰¹²³⁴⁵⁶⁷⁸⁹',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(1, 3), 'xy'),
            ]
        ),
        [
        '₀  ₁  ₂  x  y  3  4  5  6  7  8  9  ',

        '0  0  0  0  0  1  1  1  1  1  1  1  1  ',
        '0  1  2  3  4  3  4  5  6  7  8  9  10 ',

        '0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '3  2  1  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        // ------------------
        '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

        '2  2  2  2  2  2  2  2  2  2  2  ',
        '0  1  2  3  4  5  6  7  8  9  10 ',

        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Replace 2', () {
      expect(
        _compute(
            [
            '₀₁₂₃₄₅₆₇₈₉',
            '012345678',
            '⁰¹²³⁴⁵⁶⁷⁸⁹',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(1, 0), 'ab'),
            _textEdit(toLength(1, 5), toLength(1, 7), 'c'),
            ]
        ),
        [
        '₀  ₁  ₂  a  b  0  1  2  3  4  c  7  8  ',

        '0  0  0  0  0  1  1  1  1  1  1  1  1  1  ',
        '0  1  2  3  4  0  1  2  3  4  5  7  8  9  ',

        '0  0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ',
        '3  2  1  0  0  5  4  3  2  1  0  ∞  ∞  ∞  ',
        // ------------------
        '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

        '2  2  2  2  2  2  2  2  2  2  2  ',
        '0  1  2  3  4  5  6  7  8  9  10 ',

        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Replace 3', () {
      expect(
        _compute(
            [
            '₀₁₂₃₄₅₆₇₈₉',
            '012345678',
            '⁰¹²³⁴⁵⁶⁷⁸⁹',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(1, 0), 'ab'),
            _textEdit(toLength(1, 5), toLength(1, 7), 'c'),
            _textEdit(toLength(1, 8), toLength(2, 4), 'd'),
            ]
        ),
        [
        '₀  ₁  ₂  a  b  0  1  2  3  4  c  7  d  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

        '0  0  0  0  0  1  1  1  1  1  1  1  1  2  2  2  2  2  2  2  ',
        '0  1  2  3  4  0  1  2  3  4  5  7  8  4  5  6  7  8  9  10 ',

        '0  0  0  0  0  0  0  0  0  0  0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '3  2  1  0  0  5  4  3  2  1  0  1  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Insert 1', () {
      expect(
        _compute(
            [
            '012345678',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(0, 5), 'a\nb'),
            ]
        ),
        [
        '0  1  2  a  ',

        '0  0  0  0  0  ',
        '0  1  2  3  4  ',

        '0  0  0  0  0  ',
        '3  2  1  0  0  ',
        // ------------------
        'b  5  6  7  8  ',

        '1  0  0  0  0  0  ',
        '0  5  6  7  8  9  ',

        '0  ∞  ∞  ∞  ∞  ∞  ',
        '0  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Insert 2', () {
      expect(
        _compute(
            [
            '012345678',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(0, 5), 'a\nb'),
            _textEdit(toLength(0, 7), toLength(0, 8), 'x\ny'),
            ]
        ),
        [
        '0  1  2  a  ',

        '0  0  0  0  0  ',
        '0  1  2  3  4  ',

        '0  0  0  0  0  ',
        '3  2  1  0  0  ',
        // ------------------
        'b  5  6  x  ',

        '1  0  0  0  0  ',
        '0  5  6  7  8  ',

        '0  0  0  0  0  ',
        '0  2  1  0  0  ',
        // ------------------
        'y  8  ',

        '1  0  0  ',
        '0  8  9  ',

        '0  ∞  ∞  ',
        '0  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Replace/Insert 1', () {
      expect(
        _compute(
            [
            '₀₁₂₃₄₅₆₇₈₉',
            '012345678',
            '⁰¹²³⁴⁵⁶⁷⁸⁹',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(1, 1), 'aaa\nbbb'),
            ]
        ),
        [
        '₀  ₁  ₂  a  a  a  ',
        '0  0  0  0  0  0  0  ',
        '0  1  2  3  4  5  6  ',

        '0  0  0  0  0  0  0  ',
        '3  2  1  0  0  0  0  ',
        // ------------------
        'b  b  b  1  2  3  4  5  6  7  8  ',

        '1  1  1  1  1  1  1  1  1  1  1  1  ',
        '0  1  2  1  2  3  4  5  6  7  8  9  ',

        '0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '0  0  0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        // ------------------
        '⁰  ¹  ²  ³  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

        '2  2  2  2  2  2  2  2  2  2  2  ',
        '0  1  2  3  4  5  6  7  8  9  10 ',

        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

    test('Multi-Line Replace/Insert 2', () {
      expect(
        _compute(
            [
            '₀₁₂₃₄₅₆₇₈₉',
            '012345678',
            '⁰¹²³⁴⁵⁶⁷⁸⁹',

            ]
        ,
            [
            _textEdit(toLength(0, 3), toLength(1, 1), 'aaa\nbbb'),
            _textEdit(toLength(1, 5), toLength(1, 5), 'x\ny'),
            _textEdit(toLength(1, 7), toLength(2, 4), 'k\nl'),
            ]
        ),
        [
        '₀  ₁  ₂  a  a  a  ',

        '0  0  0  0  0  0  0  ',
        '0  1  2  3  4  5  6  ',

        '0  0  0  0  0  0  0  ',
        '3  2  1  0  0  0  0  ',
        // ------------------
        'b  b  b  1  2  3  4  x  ',

        '1  1  1  1  1  1  1  1  1  ',
        '0  1  2  1  2  3  4  5  6  ',

        '0  0  0  0  0  0  0  0  0  ',
        '0  0  0  4  3  2  1  0  0  ',
        // ------------------
        'y  5  6  k  ',

        '2  1  1  1  1  ',
        '0  5  6  7  8  ',

        '0  0  0  0  0  ',
        '0  2  1  0  0  ',
        // ------------------
        'l  ⁴  ⁵  ⁶  ⁷  ⁸  ⁹  ',

        '2  2  2  2  2  2  2  2  ',
        '0  4  5  6  7  8  9  10 ',

        '0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        '0  ∞  ∞  ∞  ∞  ∞  ∞  ∞  ',
        ]
      );
    });

  });
}
