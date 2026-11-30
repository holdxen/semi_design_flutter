// 1:1 replay of pieceTreeTextBuffer.ts + pieceTreeTextBufferBuilder.ts:
// builder chunk assembly, EOL selection/normalization, applyEdits (sorting,
// reverse edits, undo deltas, trim candidates), range value APIs, character
// counting, snapshots, equality, search passthrough, inverse edit ranges.
// Truth: tool/ts2dart/_batch658_truth.cjs -> batch658_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/misc/eol_counter.dart'
    show countEOL;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show DefaultEndOfLine, SearchData, ValidAnnotatedEditOperation;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer.dart'
    show
        IInternalModelContentChange,
        IReverseSingleEditOperation,
        IValidatedEditOperation,
        PieceTreeTextBuffer;
import 'package:semi_design_flutter/src/monaco/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart'
    show PieceTreeTextBufferBuilder;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch658_truth.json').readAsStringSync())
        as Map<String, Object?>;
final Map<String, Object?> _t = <String, Object?>{
  for (final Object? raw in (_truth['cases'] as List))
    (raw as List)[0] as String: (raw as List)[1],
};

ValidAnnotatedEditOperation _mkOp(Object? id, Range range, String text,
    [bool forceMoveMarkers = false,
    bool isAutoWhitespaceEdit = false,
    bool isTracked = false]) {
  // 1:1: the TS harness constructs model.ts's ValidAnnotatedEditOperation;
  // applyEdits computes the validated shape itself.
  return ValidAnnotatedEditOperation(id, range, text, forceMoveMarkers,
      isAutoWhitespaceEdit, isTracked);
}

List<IValidatedEditOperation> _mkValidated(
    List<ValidAnnotatedEditOperation> ops) {
  return ops.map((ValidAnnotatedEditOperation op) {
    final (int e, int fl, int ll, int _) = countEOL(op.text ?? '');
    return IValidatedEditOperation(
      sortIndex: 0,
      identifier: op.identifier,
      range: op.range,
      rangeOffset: 0,
      rangeLength: 0,
      text: op.text ?? '',
      eolCount: e,
      firstLineLength: fl,
      lastLineLength: ll,
      forceMoveMarkers: op.forceMoveMarkers,
      isAutoWhitespaceEdit: op.isAutoWhitespaceEdit,
    );
  }).toList();
}

void main() {
  group('pieceTreeTextBuffer + builder (1:1 truth replay)', () {
    test('builder chunk assembly: BOM + trailing CR suspension', () {
      final PieceTreeTextBufferBuilder b1 = PieceTreeTextBufferBuilder();
      b1.acceptChunk('\uFEFFfirst\r');
      b1.acceptChunk('\nsecond\r\n');
      b1.acceptChunk('third');
      final factory = b1.finish();
      final buf1 =
          factory.create(DefaultEndOfLine.CRLF).textBuffer as PieceTreeTextBuffer;
      expect(buf1.getLinesContent().join('\n'), _t['b1:raw']);
      expect(buf1.getBOM(), _t['b1:bom']);
      expect(buf1.getEOL(), _t['b1:eol']);
      expect(jsonEncode(buf1.getLinesContent()), _t['b1:lines']);
      expect(buf1.getLength(), _t['b1:len']);
      expect(buf1.getLineCount(), _t['b1:lineCnt']);
      expect(buf1.mightContainRTL(), _t['b1:mightRTL']);
      expect(buf1.mightContainUnusualLineTerminators(), _t['b1:mightUnusual']);
      expect(buf1.mightContainNonBasicASCII(), _t['b1:mightNonASCII']);
    });

    test('EOL majority logic + empty default', () {
      final PieceTreeTextBufferBuilder b2 = PieceTreeTextBufferBuilder();
      b2.acceptChunk('a\r\nb\r\nc\nd');
      expect((b2.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getEOL(),
          _t['b2:eol']);
      final PieceTreeTextBufferBuilder b3 = PieceTreeTextBufferBuilder();
      b3.acceptChunk('a\r\nb\nc\nd');
      expect((b3.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getEOL(),
          _t['b3:eol']);
      final PieceTreeTextBufferBuilder b4 = PieceTreeTextBufferBuilder();
      b4.acceptChunk('plain');
      expect((b4.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer).getEOL(),
          _t['b4:eol']);
      expect((b4.finish().create(DefaultEndOfLine.CRLF).textBuffer as PieceTreeTextBuffer).getEOL(),
          _t['b4:eolCRLFDefault']);
    });

    test('first line text', () {
      final PieceTreeTextBufferBuilder b1 = PieceTreeTextBufferBuilder();
      b1.acceptChunk('\uFEFFfirst\r');
      b1.acceptChunk('\nsecond\r\n');
      b1.acceptChunk('third');
      final factory = b1.finish();
      expect(factory.getFirstLineText(9), _t['b1:firstLineText']);
    });

    test('applyEdits: insert / delete / replace + undo edits + event fire',
        () {
      final PieceTreeTextBufferBuilder b1 = PieceTreeTextBufferBuilder();
      b1.acceptChunk('\uFEFFfirst\r');
      b1.acceptChunk('\nsecond\r\n');
      b1.acceptChunk('third');
      final buf1 =
          b1.finish().create(DefaultEndOfLine.CRLF).textBuffer as PieceTreeTextBuffer;
      int fires = 0;
      buf1.onDidChangeContent(() => fires++);
      final rIns = buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 6, 1, 6), ' INSERTED'),
      ], false, true);
      expect(buf1.getLinesContent().join('\n'), _t['ae:insertRaw']);
      expect(jsonEncode((rIns.reverseEdits!
              .cast<IReverseSingleEditOperation>())
          .map((ro) => <Object?>[
                ro.range.startLineNumber, ro.range.startColumn, ro.text,
              ]).toList()), _t['ae:insertReverse']);
      expect(jsonEncode((rIns.reverseEdits!
              .cast<IReverseSingleEditOperation>())
          .map((ro) => <Object?>[
                ro.textChange.oldPosition, ro.textChange.oldText,
                ro.textChange.newPosition, ro.textChange.newText,
              ]).toList()), _t['ae:insertTextChange']);
      expect(jsonEncode((rIns.changes.cast<IInternalModelContentChange>())
          .map((c) => <Object?>[c.range.startLineNumber, c.rangeOffset, c.text])
          .toList()), _t['ae:changes']);
      expect(fires, _t['ae:fires']);

      final rDel = buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 6, 1, 15), ''),
      ], false, true);
      expect(buf1.getLinesContent().join('\n'), _t['ae:deleteRaw']);
      expect(jsonEncode((rDel.reverseEdits!
              .cast<IReverseSingleEditOperation>())
          .map((ro) => ro.text)
          .toList()), _t['ae:deleteReverseText']);

      final rRep = buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 1, 1, 6), '1st'),
      ], false, true);
      expect(buf1.getLinesContent().join('\n'), _t['ae:replaceRaw']);
      expect(jsonEncode((rRep.reverseEdits!
              .cast<IReverseSingleEditOperation>())
          .map((ro) => ro.text)
          .toList()), _t['ae:replaceReverse']);
    });

    test('multi-edit ascending sort + reverse deltas', () {
      final PieceTreeTextBufferBuilder b1 = PieceTreeTextBufferBuilder();
      b1.acceptChunk('\uFEFFfirst\r');
      b1.acceptChunk('\nsecond\r\n');
      b1.acceptChunk('third');
      final buf1 =
          b1.finish().create(DefaultEndOfLine.CRLF).textBuffer as PieceTreeTextBuffer;
      buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 6, 1, 6), ' INSERTED'),
      ], false, true);
      buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 6, 1, 15), ''),
      ], false, true);
      buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 1, 1, 6), '1st'),
      ], false, true);
      final rMulti = buf1.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 4, 1, 4), '-A-'),
        _mkOp(null, Range(2, 1, 2, 1), '-B-'),
        _mkOp(null, Range(3, 6, 3, 6), '-C-'),
      ], false, true);
      expect(buf1.getLinesContent().join('\n'), _t['ae:multiRaw']);
      expect(jsonEncode((rMulti.reverseEdits!
              .cast<IReverseSingleEditOperation>())
          .map((ro) => ro.sortIndex)
          .toList()), _t['ae:multiReverseOrder']);
      expect(jsonEncode((rMulti.changes.cast<IInternalModelContentChange>())
          .map((c) => <Object?>[c.rangeOffset])
          .toList()), _t['ae:multiChanges']);
    });

    test('trim auto whitespace candidates', () {
      final PieceTreeTextBufferBuilder b6 = PieceTreeTextBufferBuilder();
      b6.acceptChunk('a\n   \nb');
      final buf6 =
          b6.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      final rTrim = buf6.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(2, 1, 2, 1), 'text', false, true),
      ], true, false);
      expect(buf6.getLinesContent().join('\n'), _t['trim:raw']);
      expect(jsonEncode(rTrim.trimAutoWhitespaceLineNumbers), _t['trim:lines']);
    });

    test('no-op edit + overlapping error', () {
      final PieceTreeTextBufferBuilder b6 = PieceTreeTextBufferBuilder();
      b6.acceptChunk('a\n   \nb');
      final buf6 =
          b6.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      buf6.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(2, 1, 2, 1), 'text', false, true),
      ], true, false);
      final rNoop = buf6.applyEdits(<ValidAnnotatedEditOperation>[
        _mkOp(null, Range(2, 5, 2, 5), ''),
      ], false, false);
      expect(rNoop.changes.length, _t['noop:changes']);
      Object? overlapErr;
      try {
        buf6.applyEdits(<ValidAnnotatedEditOperation>[
          _mkOp(null, Range(1, 1, 1, 3), 'x'),
          _mkOp(null, Range(1, 2, 1, 4), 'y'),
        ], false, false);
      } catch (e) {
        overlapErr = e is StateError ? e.message : e.toString();
      }
      expect(overlapErr, _t['noop:overlapErr']);
    });

    test('range value APIs + EOL compensation', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      expect(buf8.getValueInRange(Range(1, 3, 3, 3)), _t['range:value']);
      expect(buf8.getValueInRange(Range(1, 3, 3, 3), 1), _t['range:valueLF']);
      expect(buf8.getValueInRange(Range(1, 3, 3, 3), 2), _t['range:valueCRLF']);
      expect(buf8.getValueLengthInRange(Range(1, 3, 3, 3)), _t['range:len']);
      expect(buf8.getValueLengthInRange(Range(1, 3, 3, 3), 2), _t['range:lenCRLF']);
      expect(buf8.getValueInRange(Range(2, 2, 2, 2)), _t['range:empty']);
      expect(jsonEncode(<int>[
        buf8.getRangeAt(0, 5).startLineNumber, buf8.getRangeAt(0, 5).endColumn,
      ]), _t['range:rangeAt']);
      expect(buf8.getValueLengthInRange(Range(2, 1, 2, 5)), _t['range:singleLineLen']);
    });

    test('character counting (surrogate-aware path)', () {
      final PieceTreeTextBufferBuilder b9 = PieceTreeTextBufferBuilder();
      b9.acceptChunk('a\uD83D\uDE00b\ncd');
      final buf9 =
          b9.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      expect(buf9.getCharacterCountInRange(Range(1, 1, 2, 3), 0),
          _t['char:nonAscii']);
      final PieceTreeTextBufferBuilder b9b = PieceTreeTextBufferBuilder();
      b9b.acceptChunk('abcd\nef');
      final buf9b =
          b9b.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      expect(buf9b.getCharacterCountInRange(Range(1, 1, 2, 3), 0),
          _t['char:ascii']);
    });

    test('whitespace columns + min/max columns', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      expect(buf8.getLineFirstNonWhitespaceColumn(2), _t['ws:first']);
      expect(buf8.getLineLastNonWhitespaceColumn(2), _t['ws:last']);
      expect(jsonEncode(<int>[
        buf8.getLineMinColumn(2), buf8.getLineMaxColumn(2),
      ]), _t['ws:minMax']);
    });

    test('snapshot through the buffer', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      final snap = buf8.createSnapshot(false);
      final List<String> parts = <String>[];
      while (true) {
        final String? part = snap.read();
        if (part == null) {
          break;
        }
        parts.add(part);
      }
      expect(parts.join(''), _t['snap:joined']);
    });

    test('equals (same content, different chunking)', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      final PieceTreeTextBufferBuilder b12a = PieceTreeTextBufferBuilder();
      b12a.acceptChunk('alpha\nbeta\ngamma');
      final buf12a =
          b12a.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      final PieceTreeTextBufferBuilder b12c = PieceTreeTextBufferBuilder();
      b12c.acceptChunk('other');
      expect(buf8.equals(buf12a), _t['equals:same']);
      expect(buf8.equals(b12c.finish().create(DefaultEndOfLine.LF).textBuffer),
          _t['equals:diff']);
      expect(buf8.equals(Object()), _t['equals:nonBuffer']);
    });

    test('search passthrough', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      final matches = buf8.findMatchesLineByLine(
          Range(1, 1, 3, 6), _mkSearchData('a'), false, 100);
      expect(matches.length, _t['search:count']);
      expect(jsonEncode(<int>[
        matches[0].range.startLineNumber, matches[0].range.startColumn,
      ]), _t['search:first']);
    });

    test('static inverse edit range helpers', () {
      expect(jsonEncode(<Object?>[
        PieceTreeTextBuffer.getInverseEditRange(Range(1, 2, 1, 2), 'abc'),
      ].map((Object? r) {
        final Range rr = r! as Range;
        return <int>[rr.startLineNumber, rr.startColumn, rr.endColumn];
      }).toList()), _t['inv:insertSingle']);
      expect(jsonEncode(<Object?>[
        PieceTreeTextBuffer.getInverseEditRange(Range(1, 2, 1, 2), 'ab\ncd'),
      ].map((Object? r) {
        final Range rr = r! as Range;
        return <int>[rr.startLineNumber, rr.endLineNumber, rr.endColumn];
      }).toList()), _t['inv:insertMulti']);
      expect(jsonEncode(<Object?>[
        PieceTreeTextBuffer.getInverseEditRange(Range(1, 2, 1, 5), ''),
      ].map((Object? r) {
        final Range rr = r! as Range;
        return <int>[rr.startLineNumber, rr.startColumn, rr.endColumn];
      }).toList()), _t['inv:delete']);
      final List<Range> invRanges = PieceTreeTextBuffer.getInverseEditRanges(_mkValidated(
          <ValidAnnotatedEditOperation>[
        _mkOp(null, Range(1, 1, 1, 3), 'XY'),
        _mkOp(null, Range(2, 1, 2, 4), 'Z\nW'),
      ]));
      expect(jsonEncode(invRanges.map((Range r) => <int?>[
            r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn,
          ]).toList()), _t['inv:ranges']);
    });

    test('setEOL through the buffer', () {
      final PieceTreeTextBufferBuilder b8 = PieceTreeTextBufferBuilder();
      b8.acceptChunk('alpha\nbeta\ngamma');
      final buf8 =
          b8.finish().create(DefaultEndOfLine.LF).textBuffer as PieceTreeTextBuffer;
      buf8.setEOL('\r\n');
      expect(buf8.getLinesContent().join('\n'), _t['setEol:raw']);
      expect(buf8.getEOL(), _t['setEol:eol']);
    });
  });
}

SearchData _mkSearchData(String searchString) {
  // 1:1: SearchData { regex, wordSeparators: null, simpleSearch: searchString }
  return SearchData(RegExp(searchString), null, searchString);
}
