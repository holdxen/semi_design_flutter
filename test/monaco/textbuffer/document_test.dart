// Behaviour matrix for the document layer.
//
// This is the integration point, so the tests target the *interactions*: an edit
// must move decorations, record undo, and fire exactly one change event; undo must
// restore text, decorations, and remain redoable.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/decorations.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/interval_tree.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

/// Builds one insert-at-caret operation.
List<ValidAnnotatedEditOperation> insertOp(int line, int column, String text) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
          null, Range(line, column, line, column), text, false, false, false),
    ];

List<ValidAnnotatedEditOperation> deleteOp(
        int sl, int sc, int el, int ec) =>
    <ValidAnnotatedEditOperation>[
      ValidAnnotatedEditOperation(
          null, Range(sl, sc, el, ec), null, false, false, false),
    ];

void main() {
  group('reads', () {
    test('text and geometry', () {
      final Document d = Document.create('abc\ndef');
      expect(d.getValue(), 'abc\ndef');
      expect(d.getLineCount(), 2);
      expect(d.getLength(), 7);
      expect(d.getLineContent(2), 'def');
      expect(d.getLineMaxColumn(1), 4);
      expect(d.getPositionAt(4).lineNumber, 2);
      expect(d.getOffsetAt(2, 1), 4);
      expect(d.getEOL(), '\n');
    });

    test('getFullModelRange spans the document', () {
      final Document d = Document.create('abc\nde');
      final Range r = d.getFullModelRange();
      expect(r.startLineNumber, 1);
      expect(r.startColumn, 1);
      expect(r.endLineNumber, 2);
      expect(r.endColumn, 3);
    });
  });

  group('edits', () {
    test('an insert changes the text and bumps the version', () {
      final Document d = Document.create('abc');
      final int before = d.getVersionId();
      d.applyEdits(insertOp(1, 2, 'X'));
      expect(d.getValue(), 'aXbc');
      expect(d.getVersionId(), greaterThan(before));
    });

    test('a delete removes text', () {
      final Document d = Document.create('abcdef');
      d.applyEdits(deleteOp(1, 2, 1, 5));
      expect(d.getValue(), 'aef');
    });

    test('a multi-line insert splits lines', () {
      final Document d = Document.create('abcdef');
      d.applyEdits(insertOp(1, 4, '\n'));
      expect(d.getLineCount(), 2);
      expect(d.getLineContent(2), 'def');
    });

    test('pushEditOperations returns the computed cursor state', () {
      final Document d = Document.create('abc');
      final List<Selection>? after = d.pushEditOperations(
        <Selection>[Selection.collapsed(const Position(1, 2))],
        insertOp(1, 2, 'XY'),
        (List<IValidEditOperation> inverses) =>
            <Selection>[Selection.collapsed(const Position(1, 4))],
      );

      expect(d.getValue(), 'aXYbc');
      expect(after, isNotNull);
      expect(after!.single.positionColumn, 4);
    });

    test('a content change event describes what happened', () {
      final Document d = Document.create('abc');
      final List<DocumentContentChangedEvent> events =
          <DocumentContentChangedEvent>[];
      d.addContentListener(events.add);

      d.applyEdits(insertOp(1, 2, 'X'));

      expect(events, hasLength(1));
      expect(events.single.changes, hasLength(1));
      expect(events.single.changes.single.rangeOffset, 1);
      expect(events.single.changes.single.text, 'X');
      expect(events.single.isUndoing, isFalse);
      expect(events.single.isRedoing, isFalse);
    });

    test('an empty edit fires no event', () {
      final Document d = Document.create('abc');
      int fired = 0;
      d.addContentListener((_) => fired++);
      d.applyEdits(insertOp(1, 2, ''));
      expect(fired, 0);
    });
  });

  group('undo / redo', () {
    test('undo restores the text', () {
      final Document d = Document.create('abc');
      d.pushEditOperations(null, insertOp(1, 2, 'XY'), null);
      expect(d.getValue(), 'aXYbc');

      d.undo();
      expect(d.getValue(), 'abc');
      expect(d.canRedo, isTrue);
    });

    test('redo replays the edit', () {
      final Document d = Document.create('abc');
      d.pushEditOperations(null, insertOp(1, 2, 'XY'), null);
      d.undo();
      d.redo();
      expect(d.getValue(), 'aXYbc');
    });

    test('consecutive typing undoes as one step', () {
      final Document d = Document.create('');
      d.pushEditOperations(null, insertOp(1, 1, 'a'), null);
      d.pushEditOperations(null, insertOp(1, 2, 'b'), null);
      d.pushEditOperations(null, insertOp(1, 3, 'c'), null);
      expect(d.getValue(), 'abc');

      d.undo();
      expect(d.getValue(), '', reason: 'all three were one group');
    });

    test('pushStackElement splits the group', () {
      final Document d = Document.create('');
      d.pushEditOperations(null, insertOp(1, 1, 'a'), null);
      d.pushStackElement();
      d.pushEditOperations(null, insertOp(1, 2, 'b'), null);
      expect(d.getValue(), 'ab');

      d.undo();
      expect(d.getValue(), 'a', reason: 'only the second group undid');
    });

    test('undo does not record itself in history', () {
      final Document d = Document.create('abc');
      d.pushEditOperations(null, insertOp(1, 2, 'X'), null);
      final int depth = d.canUndo ? 1 : 0;

      d.undo();
      d.redo();
      d.undo();

      // One original edit: after undo+redo+undo we are back at the original and
      // the redo stack holds exactly one entry.
      expect(depth, 1);
      expect(d.getValue(), 'abc');
      expect(d.canRedo, isTrue);
    });

    test('a multi-line edit undoes correctly', () {
      final Document d = Document.create('aaa\nbbb');
      // Deleting (1,2)-(2,2) removes "aa\nb", leaving "a" + "bb".
      d.pushEditOperations(null, deleteOp(1, 2, 2, 2), null);
      expect(d.getValue(), 'abb');
      d.undo();
      expect(d.getValue(), 'aaa\nbbb');
    });
  });

  group('decorations follow edits', () {
    test('a decoration moves when a line is inserted above it', () {
      final Document d = Document.create('aaa\nbbb\nccc');
      final String id = d.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(3, 1, 3, 2), options: const DecorationOptionsLike()),
      ]).single;

      d.applyEdits(insertOp(1, 1, 'new\n'));

      final Range? range = d.getDecorationRange(id);
      expect(range, isNotNull);
      expect(range!.startLineNumber, 4);
    });

    test('a decoration survives undo', () {
      final Document d = Document.create('aaa\nbbb');
      final String id = d.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(2, 1, 2, 3), options: const DecorationOptionsLike()),
      ]).single;

      d.pushEditOperations(null, insertOp(1, 1, 'x\n'), null);
      expect(d.getDecorationRange(id)!.startLineNumber, 3);

      d.undo();
      expect(d.getDecorationRange(id)!.startLineNumber, 2,
          reason: 'the decoration returns with the text');
    });

    test('decoration listeners fire on decoration changes', () {
      final Document d = Document.create('abc');
      int fired = 0;
      d.addDecorationListener(() => fired++);

      d.deltaDecorations(const <String>[], <DecorationSpec>[
        DecorationSpec(range: Range(1, 1, 1, 2), options: const DecorationOptionsLike()),
      ]);
      expect(fired, 1);
    });

    test('tracked ranges move with the text', () {
      final Document d = Document.create('aaa\nbbb');
      final String id = d.setTrackedRange(null, Range(2, 1, 2, 2),
          TrackedRangeStickiness.neverGrowsWhenTypingAtEdges)!;

      d.applyEdits(insertOp(1, 1, 'new\n'));
      expect(d.getTrackedRange(id)!.startLineNumber, 3);
    });
  });

  group('version tracking', () {
    test('each edit batch bumps the version once', () {
      final Document d = Document.create('abc');
      final int v0 = d.getVersionId();
      d.applyEdits(insertOp(1, 1, 'X'));
      final int v1 = d.getVersionId();
      d.applyEdits(insertOp(1, 1, 'Y'));
      final int v2 = d.getVersionId();

      expect(v1, v0 + 1);
      expect(v2, v1 + 1);
    });

    test('an empty edit does not bump the version', () {
      final Document d = Document.create('abc');
      final int v0 = d.getVersionId();
      d.applyEdits(insertOp(1, 1, ''));
      expect(d.getVersionId(), v0);
    });
  });
}
