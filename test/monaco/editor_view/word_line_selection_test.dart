// Word and line ranges, as pure functions.
//
// Double-click and triple-click are only as good as these two functions, and both have
// rules that are easy to state vaguely and get wrong in edge cases: what happens on
// punctuation, on whitespace, past the end of a line, and on the last line of the document.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/cursor_movement.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

void main() {
  group('wordRangeAt', () {
    late Document doc;

    setUp(() {
      doc = Document.create('foo bar.baz qux');
    });

    tearDown(() => doc.dispose());

    test('selects the word under the caret', () {
      // Column 2 is the `o` in `foo`.
      expect(
        wordRangeAt(doc, const Position(1, 2)),
        const PositionRange(Position(1, 1), Position(1, 4)),
      );
    });

    test('selects the same word from any of its characters', () {
      const PositionRange expected =
          PositionRange(Position(1, 5), Position(1, 8));
      for (int column = 5; column <= 7; column++) {
        expect(wordRangeAt(doc, Position(1, column)), expected,
            reason: 'column $column is inside "bar"');
      }
    });

    test('punctuation is its own run', () {
      // `.` is at column 8.
      expect(
        wordRangeAt(doc, const Position(1, 8)),
        const PositionRange(Position(1, 8), Position(1, 9)),
      );
    });

    test('a word after punctuation is not merged with it', () {
      // `baz` starts at column 9.
      expect(
        wordRangeAt(doc, const Position(1, 10)),
        const PositionRange(Position(1, 9), Position(1, 12)),
      );
    });

    test('whitespace selects the whole whitespace run', () {
      // Column 4 is the space between `foo` and `bar`.
      expect(
        wordRangeAt(doc, const Position(1, 4)),
        const PositionRange(Position(1, 4), Position(1, 5)),
      );
    });

    test('multiple spaces are selected as one run', () {
      final Document spaced = Document.create('a    b');
      addTearDown(spaced.dispose);
      expect(
        wordRangeAt(spaced, const Position(1, 3)),
        const PositionRange(Position(1, 2), Position(1, 6)),
      );
    });

    test('past the end of a line has no word', () {
      // The text is 15 characters, so its max column is 16; 17 is past the end. (My first
      // version of this test said 13/14, miscounting the string.)
      expect(wordRangeAt(doc, const Position(1, 17)), isNull);
    });

    test('an empty line has no word', () {
      final Document empty = Document.create('a\n\nb');
      addTearDown(empty.dispose);
      expect(wordRangeAt(empty, const Position(2, 1)), isNull);
    });

    test('the last character of a line is included', () {
      // Column 15 is `x` in `qux`, which spans columns 13..15.
      expect(
        wordRangeAt(doc, const Position(1, 15)),
        const PositionRange(Position(1, 13), Position(1, 16)),
      );
    });

    test('a custom separator splits words differently', () {
      final Document code = Document.create('foo_bar');
      addTearDown(code.dispose);
      // With `_` as a separator, `foo` and `bar` are two runs.
      expect(
        wordRangeAt(code, const Position(1, 2), wordSeparators: '_'),
        const PositionRange(Position(1, 1), Position(1, 4)),
      );
      expect(
        wordRangeAt(code, const Position(1, 6), wordSeparators: '_'),
        const PositionRange(Position(1, 5), Position(1, 8)),
      );
    });

    test('a position past the document clamps', () {
      expect(wordRangeAt(doc, const Position(99, 99)), isNull,
          reason: 'clamped to the last line, and column 99 is past its end');
    });
  });

  group('lineRangeAt', () {
    late Document doc;

    setUp(() {
      doc = Document.create('abc\ndef\nghi');
    });

    tearDown(() => doc.dispose());

    test('includes the line break for a non-final line', () {
      // The end is the *next* line's column 1, so the newline is inside the range.
      expect(
        lineRangeAt(doc, const Position(1, 2)),
        const PositionRange(Position(1, 1), Position(2, 1)),
      );
    });

    test('the last line has no break to include', () {
      expect(
        lineRangeAt(doc, const Position(3, 2)),
        const PositionRange(Position(3, 1), Position(3, 4)),
      );
    });

    test('any column on the line yields the same range', () {
      const PositionRange expected =
          PositionRange(Position(2, 1), Position(3, 1));
      expect(lineRangeAt(doc, const Position(2, 1)), expected);
      expect(lineRangeAt(doc, const Position(2, 2)), expected);
      expect(lineRangeAt(doc, const Position(2, 4)), expected);
    });

    test('a single-line document selects the whole line', () {
      final Document one = Document.create('only');
      addTearDown(one.dispose);
      expect(
        lineRangeAt(one, const Position(1, 3)),
        const PositionRange(Position(1, 1), Position(1, 5)),
      );
    });

    test('an empty line selects nothing but still spans the break', () {
      final Document gapped = Document.create('a\n\nb');
      addTearDown(gapped.dispose);
      expect(
        lineRangeAt(gapped, const Position(2, 1)),
        const PositionRange(Position(2, 1), Position(3, 1)),
      );
    });

    test('a position past the document clamps to the last line', () {
      expect(
        lineRangeAt(doc, const Position(99, 99)),
        const PositionRange(Position(3, 1), Position(3, 4)),
      );
    });
  });
}
