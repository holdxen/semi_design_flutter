// Behaviour matrix for `PieceTreeTextBuffer` and its builder.
//
// Covers the layer above the raw tree: EOL detection/normalization, BOM
// handling, chunk-boundary CRLF, `getValueLengthInRange`'s EOL compensation, and
// `applyEdits` (including inverse operations and multi-edit batches).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

PieceTreeTextBuffer bufferOf(String text, {bool normalize = true}) {
  final PieceTreeTextBufferBuilder builder = PieceTreeTextBufferBuilder()
    ..acceptChunk(text);
  return builder.finish(normalize).create(DefaultEndOfLine.lf).textBuffer;
}

void main() {
  group('builder — EOL detection', () {
    test('LF-only document yields LF', () {
      expect(bufferOf('a\nb').getEOL(), '\n');
    });

    test('CRLF-majority document yields CRLF', () {
      expect(bufferOf('a\r\nb\r\nc').getEOL(), '\r\n');
    });

    test('no line breaks falls back to the requested default', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('single');
      expect(b.finish().create(DefaultEndOfLine.crlf).textBuffer.getEOL(),
          '\r\n');
    });

    test('a trailing lone CR is counted after finish', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('a\r');
      final PieceTreeTextBuffer buffer =
          b.finish().create(DefaultEndOfLine.lf).textBuffer;
      expect(buffer.getLineCount(), 2);
    });
  });

  group('builder — chunk boundaries', () {
    test('a CRLF split across chunks is one line break', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('abc\r')
        ..acceptChunk('\ndef');
      final PieceTreeTextBuffer buffer =
          b.finish().create(DefaultEndOfLine.lf).textBuffer;

      expect(buffer.getLineCount(), 2,
          reason: 'the \\r and \\n must pair across the chunk boundary');
      expect(buffer.getLineContent(1), 'abc');
      expect(buffer.getLineContent(2), 'def');
      expect(buffer.getEOL(), '\r\n');
    });

    test('a surrogate pair split across chunks is kept intact', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('a\uD83D')
        ..acceptChunk('\uDE00b');
      final PieceTreeTextBuffer buffer =
          b.finish().create(DefaultEndOfLine.lf).textBuffer;

      expect(buffer.getLength(), 4, reason: 'a + surrogate pair + b');
      expect(buffer.getLineContent(1), 'a\uD83D\uDE00b');
    });

    test('a BOM on the first chunk is captured and stripped', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('\uFEFFabc');
      final PieceTreeTextBuffer buffer =
          b.finish().create(DefaultEndOfLine.lf).textBuffer;

      expect(buffer.getBOM(), utf8BomCharacter);
      expect(buffer.getLength(), 3, reason: 'the BOM is not part of the text');
      expect(buffer.getLineContent(1), 'abc');
    });
  });

  group('builder — normalization', () {
    test('mixed EOLs normalize to the detected EOL', () {
      // Two CRLF vs one LF → CRLF wins, and the lone LF must be rewritten.
      final PieceTreeTextBuffer buffer = bufferOf('a\r\nb\r\nc\nd');
      expect(buffer.getEOL(), '\r\n');
      expect(buffer.getLineCount(), 4);
      for (int line = 1; line <= 4; line++) {
        expect(buffer.getLineContent(line).contains('\r'), isFalse);
      }
    });

    test('normalize=false keeps the original characters', () {
      final PieceTreeTextBuffer buffer =
          bufferOf('a\r\nb\r\nc\nd', normalize: false);
      expect(buffer.getEOL(), '\r\n');
      // The raw content still contains the mixed terminators.
      expect(buffer.getValueInRange(Range(1, 1, 4, 2)), contains('\n'));
    });
  });

  group('flags', () {
    test('isBasicASCII is false for non-ASCII text', () {
      expect(bufferOf('abc').mightContainNonBasicASCII(), isFalse);
      expect(bufferOf('中文').mightContainNonBasicASCII(), isTrue);
    });

    test('RTL is detected', () {
      expect(bufferOf('abc').mightContainRTL(), isFalse);
      expect(bufferOf('\u05D0\u05D1').mightContainRTL(), isTrue,
          reason: 'Hebrew');
    });

    test('unusual line terminators are detected and resettable', () {
      final PieceTreeTextBuffer buffer = bufferOf('a\u2028b');
      expect(buffer.mightContainUnusualLineTerminators(), isTrue);
      buffer.resetMightContainUnusualLineTerminators();
      expect(buffer.mightContainUnusualLineTerminators(), isFalse);
    });
  });

  group('reads', () {
    test('line accessors', () {
      final PieceTreeTextBuffer b = bufferOf('abc\ndef');
      expect(b.getLineCount(), 2);
      expect(b.getLineContent(1), 'abc');
      expect(b.getLineMinColumn(1), 1);
      expect(b.getLineMaxColumn(1), 4);
      expect(b.getLineFirstNonWhitespaceColumn(1), 1);
      expect(b.getLineLastNonWhitespaceColumn(1), 4);
    });

    test('first/last non-whitespace column on an all-blank line is 0', () {
      final PieceTreeTextBuffer b = bufferOf('   ');
      expect(b.getLineFirstNonWhitespaceColumn(1), 0);
      expect(b.getLineLastNonWhitespaceColumn(1), 0);
    });

    test('getRangeAt converts offset + length', () {
      final PieceTreeTextBuffer b = bufferOf('abc\ndef');
      final Range r = b.getRangeAt(2, 3); // "c\nd"
      expect(r.startLineNumber, 1);
      expect(r.startColumn, 3);
      expect(r.endLineNumber, 2);
      expect(r.endColumn, 2);
    });

    test('getValueLengthInRange compensates for EOL length differences', () {
      final PieceTreeTextBuffer b = bufferOf('ab\r\ncd');
      // Text EOL is CRLF: 'ab' + '\r\n' + 'cd' is 6 units. Asking for LF
      // drops one unit per line break.
      expect(b.getValueLengthInRange(Range(1, 1, 2, 3)), 6);
      expect(
          b.getValueLengthInRange(
              Range(1, 1, 2, 3), EndOfLinePreference.lf),
          5);
    });

    test('getCharacterCountInRange counts a surrogate pair as one', () {
      final PieceTreeTextBuffer b = bufferOf('\uD83D\uDE00x');
      expect(b.getLength(), 3, reason: 'two code units for the emoji');
      expect(b.getCharacterCountInRange(Range(1, 1, 1, 4)), 2);
    });
  });

  group('applyEdits', () {
    List<ValidAnnotatedEditOperation> op(
        int sl, int sc, int el, int ec, String? text) {
      return <ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
            null, Range(sl, sc, el, ec), text, false, false, false),
      ];
    }

    test('a single insert changes the text', () {
      final PieceTreeTextBuffer b = bufferOf('abc');
      b.applyEdits(op(1, 2, 1, 2, 'X'), false, false);
      expect(b.getLineContent(1), 'aXbc');
    });

    test('a single delete changes the text', () {
      final PieceTreeTextBuffer b = bufferOf('abcdef');
      b.applyEdits(op(1, 2, 1, 5, null), false, false);
      expect(b.getLineContent(1), 'aef');
    });

    test('a replacement changes the text', () {
      final PieceTreeTextBuffer b = bufferOf('abcdef');
      b.applyEdits(op(1, 2, 1, 5, 'XY'), false, false);
      expect(b.getLineContent(1), 'aXYef');
    });

    test('inserting a newline splits the line', () {
      final PieceTreeTextBuffer b = bufferOf('abcdef');
      b.applyEdits(op(1, 4, 1, 4, '\n'), false, false);
      expect(b.getLineCount(), 2);
      expect(b.getLineContent(1), 'abc');
      expect(b.getLineContent(2), 'def');
    });

    test('multiple disjoint edits apply together', () {
      final PieceTreeTextBuffer b = bufferOf('aaa\nbbb\nccc');
      b.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
            null, Range(1, 1, 1, 1), 'X', false, false, false),
        ValidAnnotatedEditOperation(
            null, Range(3, 4, 3, 4), 'Y', false, false, false),
      ], false, false);
      expect(b.getLineContent(1), 'Xaaa');
      expect(b.getLineContent(3), 'cccY');
    });

    test('overlapping edits are rejected', () {
      final PieceTreeTextBuffer b = bufferOf('abcdef');
      expect(
        () => b.applyEdits(<ValidAnnotatedEditOperation>[
          ValidAnnotatedEditOperation(
              null, Range(1, 1, 1, 4), 'X', false, false, false),
          ValidAnnotatedEditOperation(
              null, Range(1, 2, 1, 5), 'Y', false, false, false),
        ], false, false),
        throwsStateError,
      );
    });

    test('computeUndoEdits returns inverse operations', () {
      final PieceTreeTextBuffer b = bufferOf('abcdef');
      final ApplyEditsResult result =
          b.applyEdits(op(1, 2, 1, 5, 'XY'), false, true);

      expect(result.reverseEdits, isNotNull);
      expect(result.reverseEdits, hasLength(1));
      final IValidEditOperation inverse = result.reverseEdits!.single;
      expect(inverse.text, 'bcd', reason: 'the removed text');
      expect(inverse.textChange.oldText, 'bcd');
      expect(inverse.textChange.newText, 'XY');
    });

    test('no undo edits are produced when computeUndoEdits is false', () {
      final PieceTreeTextBuffer b = bufferOf('abc');
      final ApplyEditsResult result =
          b.applyEdits(op(1, 2, 1, 2, 'X'), false, false);
      expect(result.reverseEdits, isNull);
    });

    test('change listeners fire once per applyEdits', () {
      final PieceTreeTextBuffer b = bufferOf('abc');
      int fired = 0;
      b.addChangeListener(() => fired++);
      b.applyEdits(op(1, 2, 1, 2, 'X'), false, false);
      expect(fired, 1);
    });

    test('an edit with a different EOL is normalized to the buffer EOL', () {
      final PieceTreeTextBuffer b = bufferOf('a\r\nb');
      b.applyEdits(op(1, 2, 1, 2, '\n'), false, false);
      // The buffer uses CRLF, so the inserted \n must become \r\n.
      expect(b.getLineCount(), 3);
      expect(b.getValueInRange(Range(1, 1, 3, 2)), contains('\r\n'));
    });

    test('edits keep offset↔position round-trips valid', () {
      final PieceTreeTextBuffer b = bufferOf('aaa\nbbb\nccc');
      b.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
            null, Range(1, 2, 1, 2), 'XY', false, false, false),
        ValidAnnotatedEditOperation(
            null, Range(2, 1, 2, 3), '', false, false, false),
      ], false, false);

      for (int offset = 0; offset <= b.getLength(); offset++) {
        final pos = b.getPositionAt(offset);
        expect(b.getOffsetAt(pos.lineNumber, pos.column), offset,
            reason: 'offset $offset');
      }
    });
  });

  group('equality', () {
    test('same text, BOM and EOL compare equal', () {
      expect(bufferOf('a\nb').equals(bufferOf('a\nb')), isTrue);
    });

    test('different text compares unequal', () {
      expect(bufferOf('a\nb').equals(bufferOf('a\nc')), isFalse);
    });

    test('different BOM compares unequal', () {
      final PieceTreeTextBufferBuilder withBom = PieceTreeTextBufferBuilder()
        ..acceptChunk('\uFEFFabc');
      final PieceTreeTextBuffer a =
          withBom.finish().create(DefaultEndOfLine.lf).textBuffer;
      expect(a.equals(bufferOf('abc')), isFalse);
    });
  });

  group('snapshot', () {
    test('preserveBOM includes it, otherwise not', () {
      final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
        ..acceptChunk('\uFEFFabc');
      final PieceTreeTextBuffer buffer =
          b.finish().create(DefaultEndOfLine.lf).textBuffer;

      String drain(ITextSnapshot s) {
        final StringBuffer sb = StringBuffer();
        String? chunk = s.read();
        while (chunk != null) {
          sb.write(chunk);
          chunk = s.read();
        }
        return sb.toString();
      }

      expect(drain(buffer.createSnapshot(true)), '\uFEFFabc');
      expect(drain(buffer.createSnapshot(false)), 'abc');
    });
  });
}
