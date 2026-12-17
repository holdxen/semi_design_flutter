// Upstream: `src/vs/editor/test/common/core/textLength.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: there is **no** standalone `TextLength` class in this repo (the
// only `TextLength` occurrences in `lib/` are the unrelated local variable
// `injectedTextLength` in `textbuffer/line_injected_text.dart`). Upstream's
// `TextLength` is `(lineCount, columnCount)` measured from the document start,
// and its one live projection in `lib/` is the position of the document end:
//
//     TextLength.ofText(text) == TextLength.fromPosition(positionAt(text.length))
//                             == (positionAt.lineNumber - 1, positionAt.column - 1)
//
// The lib code that consumes exactly this arithmetic is
// `lib/src/monaco/diff/editor/diff_editor_api.dart` (`addToPosition` /
// `lengthBetweenPositions` inlined as `lineCount`/`columnCount`), backed by
// `lib/src/monaco/textbuffer/document.dart` (`getPositionAt`) and
// `lib/src/monaco/textbuffer/piece_tree_text_buffer.dart`.
//
// So both upstream cases are asserted through `Document.getPositionAt`, i.e.
// against the public observation surface that actually exists, and the
// `lineCount`/`columnCount` pair is derived with upstream's own
// `fromPosition` formula. Every expected pair below is copied from the
// upstream `assert.deepStrictEqual` arrays; none was derived from the Dart
// implementation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

/// Upstream `TextLength.ofText(text)` via the projection documented above.
///
/// Returns `'<lineCount>,<columnCount>'`, which is exactly upstream's
/// `TextLength.toString()` (`${this.lineCount},${this.columnCount}`), so the
/// expected values can be written as the upstream literals verbatim.
String _textLengthOfText(String text) {
  final Document document = Document.create(text);
  final Position end = document.getPositionAt(text.length);
  // TextLength.fromPosition(pos) == new TextLength(pos.lineNumber - 1,
  // pos.column - 1).
  final int lineCount = end.lineNumber - 1;
  final int columnCount = end.column - 1;
  return '$lineCount,$columnCount';
}

void main() {
  group('TextLength (upstream common/core/textLength.test.ts)', () {
    test('ofText counts UTF-16 code units', () {
      // Upstream:
      //   new TextLength(0, 0)  // ''
      //   new TextLength(0, 3)  // 'abc'
      //   new TextLength(0, 2)  // '😀'
      //   new TextLength(0, 6)  // 'a😀𝄞b'
      //   new TextLength(0, 2)  // 'e\u0301'
      //   new TextLength(0, 1)  // '\ud83d' (lone high surrogate)
      //   new TextLength(0, 1)  // '\ude00' (lone low surrogate)
      expect(
        <String>[
          _textLengthOfText(''),
          _textLengthOfText('abc'),
          _textLengthOfText('😀'),
          _textLengthOfText('a😀𝄞b'),
          _textLengthOfText('e\u0301'),
          _textLengthOfText('\ud83d'),
          _textLengthOfText('\ude00'),
        ],
        <String>['0,0', '0,3', '0,2', '0,6', '0,2', '0,1', '0,1'],
      );
    });

    test('ofText counts UTF-16 columns after the last newline', () {
      // Upstream:
      //   new TextLength(1, 1)  // '😀\nx'
      //   new TextLength(1, 4)  // 'x\n😀𝄞'
      //   new TextLength(2, 0)  // '😀\n𝄞\n'
      expect(
        <String>[
          _textLengthOfText('😀\nx'),
          _textLengthOfText('x\n😀𝄞'),
          _textLengthOfText('😀\n𝄞\n'),
        ],
        <String>['1,1', '1,4', '2,0'],
      );
    });
  });
}
