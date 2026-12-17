// Behaviour matrix for decoration management.
//
// The two things that matter: `deltaDecorations` must reuse ids positionally
// (so a caller can swap a decoration's options without losing track of it), and
// decoration ranges must follow text edits.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_text_buffer_builder.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/piece_tree_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

/// A decoration host over a real buffer.
class _Host extends DecorationHost {
  _Host(this.buffer);

  final PieceTreeTextBuffer buffer;

  /// Bumped by the test after every buffer edit, as the model would.
  int version = 0;

  @override
  int getVersionId() => version;

  @override
  int getLineCount() => buffer.getLineCount();

  @override
  int getLineMaxColumn(int lineNumber) => buffer.getLineMaxColumn(lineNumber);

  @override
  int getOffsetAt(int lineNumber, int column) =>
      buffer.getOffsetAt(lineNumber, column);

  @override
  Range? getRangeAt(int startOffset, int endOffset) {
    final pos1 = buffer.getPositionAt(startOffset);
    final pos2 = buffer.getPositionAt(endOffset);
    return Range(pos1.lineNumber, pos1.column, pos2.lineNumber, pos2.column);
  }
}

PieceTreeTextBuffer _buffer(String text) {
  final PieceTreeTextBufferBuilder b = PieceTreeTextBufferBuilder()
    ..acceptChunk(text);
  return b.finish().create(DefaultEndOfLine.lf).textBuffer;
}

void main() {
  group('deltaDecorations', () {
    test('creating decorations returns one id each', () {
      final _Host host = _Host(_buffer('aaa\nbbb\nccc'));
      final DecorationManager m = DecorationManager(host);

      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(2, 1, 2, 2), options: const DecorationOptionsLike()),
      ]);

      expect(ids, hasLength(2));
      expect(ids[0], isNot(ids[1]));
    });

    test('reusing an id keeps the same node', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      final List<String> first = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
      ]);
      final String id = first.single;

      final List<String> second = m.deltaDecorations(<String>[id], <DecorationSpec>[
        DecorationSpec(range: Range(2, 1, 2, 3), options: const DecorationOptionsLike()),
      ]);

      expect(second.single, id, reason: 'the id is reused');
      final Range? range = m.getDecorationRange(id);
      expect(range, isNotNull);
      expect(range!.startLineNumber, 2);
      expect(range.startColumn, 1);
      expect(range.endColumn, 3);
    });

    test('passing fewer new decorations than old ids deletes the extras', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(2, 1, 2, 2), options: const DecorationOptionsLike()),
      ]);

      final List<String> kept = m.deltaDecorations(ids, <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 3), options: const DecorationOptionsLike()),
      ]);

      expect(kept, hasLength(1));
      expect(m.getAllDecorations(), hasLength(1));
      expect(m.getDecorationRange(ids[1]), isNull,
          reason: 'the second decoration is gone');
    });

    test('empty in, empty out', () {
      final _Host host = _Host(_buffer('abc'));
      final DecorationManager m = DecorationManager(host);
      expect(m.deltaDecorations(const <String>[], const <DecorationSpec>[]),
          isEmpty);
    });

    test('change listeners fire once per call', () {
      final _Host host = _Host(_buffer('abc'));
      final DecorationManager m = DecorationManager(host);
      int fired = 0;
      m.addChangeListener(() => fired++);

      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
      ]);
      expect(fired, 1);
    });
  });

  group('tracking edits', () {
    test('a decoration follows an insertion above it', () {
      final _Host host = _Host(_buffer('aaa\nbbb\nccc'));
      final DecorationManager m = DecorationManager(host);

      final String id = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(3, 1, 3, 2), options: const DecorationOptionsLike()),
      ]).single;

      // Insert a new line at the very start: "x\naaa\nbbb\nccc".
      host.buffer.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
            null, Range(1, 1, 1, 1), 'x\n', false, false, false),
      ], false, false);
      m.acceptReplace(0, 0, 2, false);
      host.version++;

      final Range? range = m.getDecorationRange(id);
      expect(range, isNotNull);
      expect(range!.startLineNumber, 4, reason: 'pushed down one line');
    });

    test('a decoration follows a deletion above it', () {
      final _Host host = _Host(_buffer('aaa\nbbb\nccc'));
      final DecorationManager m = DecorationManager(host);

      final String id = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(3, 1, 3, 2), options: const DecorationOptionsLike()),
      ]).single;

      // Delete "aaa\n" (offsets 0..4).
      host.buffer.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(null, Range(1, 1, 2, 1), '', false, false, false),
      ], false, false);
      m.acceptReplace(0, 4, 0, false);
      host.version++;

      final Range? range = m.getDecorationRange(id);
      expect(range, isNotNull);
      expect(range!.startLineNumber, 2, reason: 'pulled up one line');
    });

    test('several decorations shift consistently', () {
      final _Host host = _Host(_buffer('a\nb\nc\nd'));
      final DecorationManager m = DecorationManager(host);

      final List<String> ids = m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(2, 1, 2, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(3, 1, 3, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(4, 1, 4, 2), options: const DecorationOptionsLike()),
      ]);

      // Insert "X\n" at the document start.
      host.buffer.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
            null, Range(1, 1, 1, 1), 'X\n', false, false, false),
      ], false, false);
      m.acceptReplace(0, 0, 2, false);
      host.version++;

      expect(m.getDecorationRange(ids[0])!.startLineNumber, 3);
      expect(m.getDecorationRange(ids[1])!.startLineNumber, 4);
      expect(m.getDecorationRange(ids[2])!.startLineNumber, 5);
    });
  });

  group('queries', () {
    test('getDecorationsInRange filters by overlap', () {
      final _Host host = _Host(_buffer('aaa\nbbb\nccc'));
      final DecorationManager m = DecorationManager(host);

      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(3, 1, 3, 2), options: const DecorationOptionsLike()),
      ]);

      final List<IntervalNode> hits =
          m.getDecorationsInRange(Range(1, 1, 1, 2));
      expect(hits, hasLength(1));
    });

    test('owner filtering', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
      ], 7);
      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(2, 1, 2, 2), options: const DecorationOptionsLike()),
      ], 9);

      expect(m.getAllDecorations(7), hasLength(1));
      expect(m.getAllDecorations(), hasLength(2));
    });

    test('removing a whole owner drops its decorations', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
        DecorationSpec(range: Range(2, 1, 2, 2), options: const DecorationOptionsLike()),
      ], 5);

      m.removeAllDecorationsWithOwnerId(5);
      expect(m.getAllDecorations(), isEmpty);
    });
  });

  group('overview ruler routing', () {
    test('nodes go to different trees by their options', () {
      final _Host host = _Host(_buffer('a\nb'));
      final DecorationManager m = DecorationManager(host);

      m.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
        DecorationSpec(
          range: Range(2, 1, 2, 2),
          options: const DecorationOptionsLike(overviewRuler: 'marker'),
        ),
      ]);

      expect(m.trees.tree0.getAllInOrder(), hasLength(1));
      expect(m.trees.tree1.getAllInOrder(), hasLength(1));
    });
  });

  group('tracked ranges', () {
    test('set and clear', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      final String? id = m.setTrackedRange(null, Range(1, 1, 1, 2),
          TrackedRangeStickiness.neverGrowsWhenTypingAtEdges);
      expect(id, isNotNull);
      expect(m.getDecorationRange(id!)!.startLineNumber, 1);

      m.setTrackedRange(id, null, TrackedRangeStickiness.neverGrowsWhenTypingAtEdges);
      expect(m.getDecorationRange(id), isNull);
    });

    test('updating an existing tracked range keeps its id', () {
      final _Host host = _Host(_buffer('aaa\nbbb'));
      final DecorationManager m = DecorationManager(host);

      final String id = m.setTrackedRange(null, Range(1, 1, 1, 2),
          TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges)!;
      final String? again = m.setTrackedRange(id, Range(2, 1, 2, 2),
          TrackedRangeStickiness.alwaysGrowsWhenTypingAtEdges);

      expect(again, id);
      expect(m.getDecorationRange(id)!.startLineNumber, 2);
    });

    test('a null id with a null range is a no-op', () {
      final _Host host = _Host(_buffer('abc'));
      final DecorationManager m = DecorationManager(host);
      expect(
          m.setTrackedRange(null, null,
              TrackedRangeStickiness.neverGrowsWhenTypingAtEdges),
          isNull);
    });
  });
}
