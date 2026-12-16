// Caret movement, as arithmetic.
//
// These are the tests that matter for keyboard feel, and they are pure: no widget, no
// canvas. Each case states a position and an intent and asserts the result, so a wrong
// rule reads as one failing line rather than a mystery in a running editor.
//
// Two behaviours get most of the attention because they are the ones that separate a
// usable editor from an annoying one:
//   * column memory, which makes up/down on unequal line lengths behave;
//   * word boundaries, which is the rule most often written plausibly and wrongly.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/cursor_movement.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Position _move(
  Document doc,
  int line,
  int column,
  CursorMove move, {
  CursorColumnMemory? memory,
  int viewportLines = 0,
}) =>
    moveCursor(doc, Position(line, column),
        move: move, memory: memory, viewportLines: viewportLines);

void main() {
  group('horizontal', () {
    test('left and right step one column', () {
      final Document doc = Document.create('abcdef');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 3, CursorMove.left), const Position(1, 2));
      expect(_move(doc, 1, 3, CursorMove.right), const Position(1, 4));
    });

    test('left at column 1 wraps to the previous line end', () {
      final Document doc = Document.create('ab\ncd');
      addTearDown(doc.dispose);
      // Line 2 column 1 is before `c`; left goes to after `b` = column 3.
      expect(_move(doc, 2, 1, CursorMove.left), const Position(1, 3));
    });

    test('right at the line end wraps to the next line start', () {
      final Document doc = Document.create('ab\ncd');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 3, CursorMove.right), const Position(2, 1));
    });

    test('left at the document start stays put', () {
      final Document doc = Document.create('ab');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 1, CursorMove.left), const Position(1, 1));
    });

    test('right at the document end stays put', () {
      final Document doc = Document.create('ab');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 3, CursorMove.right), const Position(1, 3));
    });
  });

  group('line bounds', () {
    test('lineStart goes to column 1', () {
      final Document doc = Document.create('    indented');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 9, CursorMove.lineStart), const Position(1, 1));
    });

    test('lineEnd goes to the position after the last character', () {
      final Document doc = Document.create('abc');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 1, CursorMove.lineEnd), const Position(1, 4));
    });

    test('lineStartNonWhitespace finds the first non-blank', () {
      final Document doc = Document.create('    indented');
      addTearDown(doc.dispose);
      expect(
        _move(doc, 1, 12, CursorMove.lineStartNonWhitespace),
        const Position(1, 5),
      );
    });

    test('lineStartNonWhitespace toggles to column 1 when already there', () {
      final Document doc = Document.create('    indented');
      addTearDown(doc.dispose);
      // Pressing Home twice must leave the line's indent, which is the whole point of
      // the toggle.
      expect(
        _move(doc, 1, 5, CursorMove.lineStartNonWhitespace),
        const Position(1, 1),
      );
    });

    test('a blank line has no first non-whitespace column', () {
      final Document doc = Document.create('   ');
      addTearDown(doc.dispose);
      expect(
        _move(doc, 1, 4, CursorMove.lineStartNonWhitespace),
        const Position(1, 1),
      );
    });
  });

  group('vertical', () {
    test('up and down move one line', () {
      final Document doc = Document.create('aaa\nbbb\nccc');
      addTearDown(doc.dispose);
      expect(_move(doc, 2, 2, CursorMove.up), const Position(1, 2));
      expect(_move(doc, 2, 2, CursorMove.down), const Position(3, 2));
    });

    test('up at the first line stays put', () {
      final Document doc = Document.create('aaa\nbbb');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 2, CursorMove.up), const Position(1, 2));
    });

    test('down at the last line stays put', () {
      final Document doc = Document.create('aaa\nbbb');
      addTearDown(doc.dispose);
      expect(_move(doc, 2, 2, CursorMove.down), const Position(2, 2));
    });

    test('a short target line clamps the column', () {
      final Document doc = Document.create('long line here\nab\nlong line here');
      addTearDown(doc.dispose);
      // Column 10 does not exist on `ab` (max column 3).
      expect(_move(doc, 1, 10, CursorMove.down), const Position(2, 3));
    });

    test('column memory restores the column after crossing a short line', () {
      final Document doc = Document.create('long line here\nab\nlong line here');
      addTearDown(doc.dispose);
      final CursorColumnMemory memory = CursorColumnMemory();

      // Down from column 10 onto `ab` clamps to 3…
      final Position onShort = moveCursor(
        doc,
        const Position(1, 10),
        move: CursorMove.down,
        memory: memory,
      );
      expect(onShort, const Position(2, 3));

      // …but the goal is still 10, so moving down again lands at column 10.
      final Position onLong = moveCursor(
        doc,
        onShort,
        move: CursorMove.down,
        memory: memory,
      );
      expect(onLong, const Position(3, 10),
          reason: 'the caret must return to where it was, not stay at the clamp');
    });

    test('a horizontal move clears the remembered column', () {
      final Document doc = Document.create('long line here\nab\nlong line here');
      addTearDown(doc.dispose);
      final CursorColumnMemory memory = CursorColumnMemory();

      moveCursor(doc, const Position(1, 10), move: CursorMove.down, memory: memory);
      expect(memory.preferredColumn, 10);

      moveCursor(doc, const Position(2, 3), move: CursorMove.left, memory: memory);
      expect(memory.preferredColumn, isNull,
          reason: 'typing intent replaced the vertical goal');
    });

    test('pageDown moves by the viewport height', () {
      final StringBuffer sb = StringBuffer();
      for (int i = 1; i <= 50; i++) {
        sb.writeln('line $i');
      }
      final Document doc = Document.create(sb.toString());
      addTearDown(doc.dispose);

      expect(
        _move(doc, 1, 1, CursorMove.pageDown, viewportLines: 20),
        const Position(21, 1),
      );
      expect(
        _move(doc, 21, 1, CursorMove.pageUp, viewportLines: 20),
        const Position(1, 1),
      );
    });

    test('pageDown with no viewport size moves one line', () {
      final Document doc = Document.create('a\nb\nc');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 1, CursorMove.pageDown), const Position(2, 1));
    });
  });

  group('word movement', () {
    test('right from a word start jumps to the next word', () {
      final Document doc = Document.create('foo bar baz');
      addTearDown(doc.dispose);
      // From the start of `foo`, forward lands on the start of `bar`.
      expect(_move(doc, 1, 1, CursorMove.wordRight), const Position(1, 5));
    });

    test('left from the end of a word jumps to the word start', () {
      final Document doc = Document.create('foo bar');
      addTearDown(doc.dispose);
      // From after `bar` (column 8), backwards lands on the `b` (column 5).
      expect(_move(doc, 1, 8, CursorMove.wordLeft), const Position(1, 5));
    });

    test('word movement crosses punctuation as its own run', () {
      final Document doc = Document.create('foo.bar');
      addTearDown(doc.dispose);
      // From the end (column 8), left stops at `.` (column 5), not at `foo`'s start.
      expect(_move(doc, 1, 8, CursorMove.wordLeft), const Position(1, 5));
    });

    test('word right crosses to the next line when the line ends', () {
      final Document doc = Document.create('foo\nbar');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 4, CursorMove.wordRight), const Position(2, 1));
    });

    test('word left continues to the previous word start at the line start', () {
      final Document doc = Document.create('foo\nbar');
      addTearDown(doc.dispose);
      // Upstream `moveWordLeft` jumps to the previous line's end and then
      // keeps searching for the word start, so from (2,1) it lands on `foo`'s
      // start, not at the previous line's end.
      expect(_move(doc, 2, 1, CursorMove.wordLeft), const Position(1, 1));
    });

    test('word left at the document start stays put', () {
      final Document doc = Document.create('foo');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 1, CursorMove.wordLeft), const Position(1, 1));
    });

    test('word right at the document end stays put', () {
      final Document doc = Document.create('foo');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 4, CursorMove.wordRight), const Position(1, 4));
    });
  });

  group('document bounds', () {
    test('documentStart goes to 1:1', () {
      final Document doc = Document.create('aaa\nbbb\nccc');
      addTearDown(doc.dispose);
      expect(_move(doc, 3, 2, CursorMove.documentStart), const Position(1, 1));
    });

    test('documentEnd goes to the last line end', () {
      final Document doc = Document.create('aaa\nbbb\nccc');
      addTearDown(doc.dispose);
      expect(_move(doc, 1, 1, CursorMove.documentEnd), const Position(3, 4));
    });
  });

  group('robustness', () {
    test('a position past the end clamps instead of throwing', () {
      final Document doc = Document.create('ab');
      addTearDown(doc.dispose);
      // A stale caret after a deletion can arrive out of range. `(99, 99)` clamps to
      // `(1, 3)` — the position after `ab` — and one step left is `(1, 2)`. My first
      // expectation said `(1, 3)`, forgetting that `left` still moves.
      expect(_move(doc, 99, 99, CursorMove.left), const Position(1, 2));
    });

    test('a negative position clamps to the start', () {
      final Document doc = Document.create('ab');
      addTearDown(doc.dispose);
      expect(_move(doc, -5, -5, CursorMove.right), const Position(1, 2));
    });

    test('every intent terminates on an empty document', () {
      final Document doc = Document.create('');
      addTearDown(doc.dispose);
      for (final CursorMove move in CursorMove.values) {
        final Position result = _move(doc, 1, 1, move);
        expect(result.lineNumber, 1, reason: '$move');
        expect(result.column, 1, reason: '$move');
      }
    });
  });
}
