// Behaviour matrix for the ported `PieceTreeBase`.
//
// The tree is the heart of the buffer, so these cases pin the semantics the rest
// of the stack relies on: offset↔position round-trips, line content, edits at
// boundaries, and the CRLF handling that makes `\r\n` behave as one break.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_base.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

PieceTreeBase tree(String text, {String eol = '\n'}) {
  final List<int> lineStarts = createLineStartsFast(text);
  return PieceTreeBase(
    <StringBufferHolder>[StringBufferHolder(text, lineStarts)],
    eol,
    true,
  );
}

void main() {
  group('construction and metadata', () {
    test('empty document is one empty line', () {
      final PieceTreeBase t = tree('');
      expect(t.getLength(), 0);
      expect(t.getLineCount(), 1);
      expect(t.getLineContent(1), '');
      expect(t.getLinesRawContent(), '');
    });

    test('single line', () {
      final PieceTreeBase t = tree('abc');
      expect(t.getLength(), 3);
      expect(t.getLineCount(), 1);
      expect(t.getLineContent(1), 'abc');
    });

    test('multiple lines', () {
      final PieceTreeBase t = tree('abc\ndef\nghi');
      expect(t.getLength(), 11);
      expect(t.getLineCount(), 3);
      expect(t.getLineContent(1), 'abc');
      expect(t.getLineContent(2), 'def');
      expect(t.getLineContent(3), 'ghi');
    });

    test('trailing newline adds an empty last line', () {
      final PieceTreeBase t = tree('abc\n');
      expect(t.getLineCount(), 2);
      expect(t.getLineContent(1), 'abc');
      expect(t.getLineContent(2), '');
    });

    test('CRLF document keeps the EOL', () {
      final PieceTreeBase t = tree('ab\r\ncd', eol: '\r\n');
      expect(t.getEOL(), '\r\n');
      expect(t.getLineCount(), 2);
      expect(t.getLineContent(1), 'ab');
      expect(t.getLineContent(2), 'cd');
      expect(t.getLength(), 6);
    });

    test('a lone CR is its own line break', () {
      // A document containing a lone `\r` is by definition *not* EOL-normalized
      // against `\r\n`: the normalized flag promises every break is the
      // configured EOL, and `getLineContent` relies on that to know how many
      // characters to drop.
      final PieceTreeBase t =
          PieceTreeBase(
              <StringBufferHolder>[
                StringBufferHolder('ab\rcd', createLineStartsFast('ab\rcd')),
              ],
              '\r\n',
              false);
      expect(t.getLineCount(), 2);
      expect(t.getLineContent(1), 'ab');
      expect(t.getLineContent(2), 'cd');
    });

    test('empty first line', () {
      final PieceTreeBase t = tree('\nabc');
      expect(t.getLineCount(), 2);
      expect(t.getLineContent(1), '');
      expect(t.getLineContent(2), 'abc');
    });
  });

  group('offset / position conversion', () {
    test('getOffsetAt', () {
      final PieceTreeBase t = tree('abc\ndef');
      expect(t.getOffsetAt(1, 1), 0);
      expect(t.getOffsetAt(1, 4), 3); // end of line 1
      expect(t.getOffsetAt(2, 1), 4); // start of line 2
      expect(t.getOffsetAt(2, 4), 7); // end of document
    });

    test('getPositionAt', () {
      final PieceTreeBase t = tree('abc\ndef');
      expect(t.getPositionAt(0).lineNumber, 1);
      expect(t.getPositionAt(0).column, 1);
      expect(t.getPositionAt(3).lineNumber, 1);
      expect(t.getPositionAt(3).column, 4);
      expect(t.getPositionAt(4).lineNumber, 2);
      expect(t.getPositionAt(4).column, 1);
      expect(t.getPositionAt(7).lineNumber, 2);
      expect(t.getPositionAt(7).column, 4);
    });

    test('round-trips every offset', () {
      final PieceTreeBase t = tree('abc\ndef\nghi');
      for (int offset = 0; offset <= t.getLength(); offset++) {
        final pos = t.getPositionAt(offset);
        final back = t.getOffsetAt(pos.lineNumber, pos.column);
        expect(back, offset,
            reason: 'offset $offset -> ${pos.lineNumber}:${pos.column} -> $back');
      }
    });

    test('getLineLength excludes the terminator', () {
      final PieceTreeBase t = tree('abc\nde');
      expect(t.getLineLength(1), 3);
      expect(t.getLineLength(2), 2);
    });

    test('CRLF line length excludes both characters', () {
      final PieceTreeBase t = tree('abc\r\nde', eol: '\r\n');
      expect(t.getLineLength(1), 3, reason: 'abc, without \r\n');
      // 'abc\r\nde' is 7 UTF-16 units: abc(3) + \r(1) + \n(1) + de(2).
      expect(t.getLength(), 7);
    });
  });

  group('getValueInRange', () {
    test('single line slice', () {
      final PieceTreeBase t = tree('abcdef');
      expect(t.getValueInRange(Range(1, 2, 1, 5)), 'bcd');
    });

    test('multi-line slice keeps the terminator', () {
      final PieceTreeBase t = tree('abc\ndef');
      expect(t.getValueInRange(Range(1, 2, 2, 3)), 'bc\nde');
    });

    test('empty range is empty', () {
      final PieceTreeBase t = tree('abcdef');
      expect(t.getValueInRange(Range(2, 2, 2, 2)), '');
      expect(t.getValueInRange(Range(1, 1, 1, 1)), '');
    });

    test('whole document', () {
      final PieceTreeBase t = tree('abc\ndef');
      expect(t.getValueInRange(Range(1, 1, 2, 4)), 'abc\ndef');
    });
  });

  group('insert', () {
    test('into an empty document', () {
      final PieceTreeBase t = tree('');
      t.insert(0, 'abc');
      expect(t.getLinesRawContent(), 'abc');
      expect(t.getLineCount(), 1);
    });

    test('at the start of an existing line', () {
      final PieceTreeBase t = tree('abc');
      t.insert(0, 'X');
      expect(t.getLinesRawContent(), 'Xabc');
    });

    test('at the end', () {
      final PieceTreeBase t = tree('abc');
      t.insert(3, 'X');
      expect(t.getLinesRawContent(), 'abcX');
    });

    test('in the middle', () {
      final PieceTreeBase t = tree('abcdef');
      t.insert(3, 'X');
      expect(t.getLinesRawContent(), 'abcXdef');
    });

    test('with a newline', () {
      final PieceTreeBase t = tree('abcdef');
      t.insert(3, '\n');
      expect(t.getLineCount(), 2);
      expect(t.getLineContent(1), 'abc');
      expect(t.getLineContent(2), 'def');
    });

    test('multiple newlines', () {
      final PieceTreeBase t = tree('');
      t.insert(0, 'a\nb\nc');
      expect(t.getLineCount(), 3);
      expect(t.getLineContent(2), 'b');
    });

    test('appending repeatedly grows the change buffer', () {
      final PieceTreeBase t = tree('a');
      for (int i = 0; i < 100; i++) {
        t.insert(t.getLength(), 'x');
      }
      expect(t.getLength(), 101);
      expect(t.getLinesRawContent(), 'a${'x' * 100}');
    });

    test('insert at a line boundary', () {
      final PieceTreeBase t = tree('ab\ncd');
      t.insert(3, 'X'); // start of line 2
      expect(t.getLineContent(2), 'Xcd');
    });
  });

  group('delete', () {
    test('the whole document', () {
      final PieceTreeBase t = tree('abc');
      t.delete(0, 3);
      expect(t.getLength(), 0);
      expect(t.getLineCount(), 1);
      expect(t.getLinesRawContent(), '');
    });

    test('at the start', () {
      final PieceTreeBase t = tree('abcdef');
      t.delete(0, 2);
      expect(t.getLinesRawContent(), 'cdef');
    });

    test('in the middle', () {
      final PieceTreeBase t = tree('abcdef');
      t.delete(2, 2);
      expect(t.getLinesRawContent(), 'abef');
    });

    test('at the end', () {
      final PieceTreeBase t = tree('abcdef');
      t.delete(4, 2);
      expect(t.getLinesRawContent(), 'abcd');
    });

    test('across a line break joins the lines', () {
      final PieceTreeBase t = tree('abc\ndef');
      t.delete(3, 1); // the \n
      expect(t.getLinesRawContent(), 'abcdef');
      expect(t.getLineCount(), 1);
    });

    test('multiple lines at once', () {
      final PieceTreeBase t = tree('abc\ndef\nghi');
      t.delete(3, 4); // "\ndef"
      expect(t.getLinesRawContent(), 'abc\nghi');
      expect(t.getLineCount(), 2);
    });

    test('zero or negative count is a no-op', () {
      final PieceTreeBase t = tree('abc');
      t.delete(1, 0);
      t.delete(1, -3);
      expect(t.getLinesRawContent(), 'abc');
    });

    test('a multi-line delete, then re-insert', () {
      final PieceTreeBase t = tree('aaa\nbbb\nccc');
      t.delete(0, 7); // "aaa\nbbb"
      expect(t.getLinesRawContent(), '\nccc');
      t.insert(0, 'zzz');
      expect(t.getLinesRawContent(), 'zzz\nccc');
      expect(t.getLineCount(), 2);
    });
  });

  group('edit sequences', () {
    test('insert, delete, insert round-trip', () {
      final PieceTreeBase t = tree('hello');
      t.insert(5, ' world');
      expect(t.getLinesRawContent(), 'hello world');
      t.delete(5, 6);
      expect(t.getLinesRawContent(), 'hello');
      t.insert(0, '> ');
      expect(t.getLinesRawContent(), '> hello');
    });

    test('many small edits keep line metadata correct', () {
      final PieceTreeBase t = tree('');
      for (int i = 0; i < 20; i++) {
        t.insert(t.getLength(), 'line$i\n');
      }
      expect(t.getLineCount(), 21, reason: '20 lines plus the trailing empty');
      for (int i = 1; i <= 20; i++) {
        expect(t.getLineContent(i), 'line${i - 1}');
      }
    });

    test('edits keep offset/position round-trips valid', () {
      final PieceTreeBase t = tree('abc\ndef');
      t.insert(3, 'XYZ');
      t.delete(0, 2);
      for (int offset = 0; offset <= t.getLength(); offset++) {
        final pos = t.getPositionAt(offset);
        expect(t.getOffsetAt(pos.lineNumber, pos.column), offset,
            reason: 'offset $offset');
      }
    });
  });

  group('snapshot', () {
    test('reads the whole document in chunks', () {
      final PieceTreeBase t = tree('abc\ndef');
      final ITextSnapshot snapshot = t.createSnapshot('');
      final StringBuffer sb = StringBuffer();
      String? chunk = snapshot.read();
      while (chunk != null) {
        sb.write(chunk);
        chunk = snapshot.read();
      }
      expect(sb.toString(), 'abc\ndef');
    });

    test('prepends the BOM to the first chunk', () {
      final PieceTreeBase t = tree('abc');
      final ITextSnapshot snapshot = t.createSnapshot('\uFEFF');
      final String? first = snapshot.read();
      expect(first, '\uFEFFabc');
    });
  });

  group('equal', () {
    test('identical documents compare equal', () {
      expect(tree('abc\ndef').equal(tree('abc\ndef')), isTrue);
    });

    test('different content compares unequal', () {
      expect(tree('abc').equal(tree('abd')), isFalse);
    });

    test('different lengths compare unequal', () {
      expect(tree('abc').equal(tree('abcd')), isFalse);
    });
  });
}
