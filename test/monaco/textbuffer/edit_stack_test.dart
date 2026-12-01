// Behaviour matrix for the undo stack.
//
// The contract that matters to users: consecutive typing undoes as one step, a
// boundary (`pushStackElement`) splits them, and redo replays exactly what undo
// removed. The byte serialization has to round-trip because undo elements are
// stored serialized once closed.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/edit_stack.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/text_change.dart';

/// Records what undo/redo asked the model to do.
class _Host implements UndoRedoModelHost {
  final List<String> calls = <String>[];

  @override
  void applyUndo(List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection) {
    calls.add('undo(changes=${changes.length}, v$resultingVersionId)');
  }

  @override
  void applyRedo(List<TextChange> changes, int eol, int resultingVersionId,
      List<Selection>? resultingSelection) {
    calls.add('redo(changes=${changes.length}, v$resultingVersionId)');
  }
}

Selection caret(int line, int column) =>
    Selection.collapsed(Position(line, column));

void main() {
  group('element lifecycle', () {
    test('a fresh element is open and appendable', () {
      final SingleModelEditStackElement e = SingleModelEditStackElement(
        'Typing',
        'undoredo.textBufferEdit',
        null,
        alternativeVersionId: 1,
        eol: 0,
      );
      expect(e.canAppend(), isTrue);
    });

    test('close() makes it non-appendable, open() restores it', () {
      final SingleModelEditStackElement e = SingleModelEditStackElement(
        'Typing',
        'undoredo.textBufferEdit',
        null,
        alternativeVersionId: 1,
        eol: 0,
      )..append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);

      e.close();
      expect(e.canAppend(), isFalse);
      expect(e.data.changes, hasLength(1));

      e.open();
      expect(e.canAppend(), isTrue);
    });

    test('append compresses consecutive changes', () {
      final SingleModelEditStackElement e = SingleModelEditStackElement(
        'Typing',
        'undoredo.textBufferEdit',
        null,
        alternativeVersionId: 1,
        eol: 0,
      )
        ..append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null)
        ..append(const <TextChange>[TextChange(1, '', 1, 'b')], 0, 3, null);

      expect(e.data.changes, hasLength(1),
          reason: 'two inserts at adjacent offsets merge');
      expect(e.data.changes.single.newText, 'ab');
      expect(e.data.afterVersionId, 3);
    });

    test('append records the after cursor state', () {
      final SingleStateHolder h = SingleStateHolder();
      final SingleModelEditStackElement e = h.element
        ..append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2,
            <Selection>[caret(1, 2)]);

      expect(e.data.afterCursorState, hasLength(1));
      expect(e.data.afterCursorState!.single.positionColumn, 2);
    });
  });

  group('serialization', () {
    test('round-trips every field', () {
      final SingleModelEditStackData original = SingleModelEditStackData(
        11,
        42,
        1,
        2,
        <Selection>[Selection(1, 2, 3, 4)],
        <Selection>[Selection(5, 6, 7, 8)],
        const <TextChange>[
          TextChange(0, 'old', 0, 'new'),
          TextChange(10, '', 12, 'x'),
        ],
      );

      final SingleModelEditStackData back =
          SingleModelEditStackData.deserialize(original.serialize());

      expect(back.beforeVersionId, 11);
      expect(back.afterVersionId, 42);
      expect(back.beforeEOL, 1);
      expect(back.afterEOL, 2);
      expect(back.beforeCursorState, hasLength(1));
      expect(back.beforeCursorState!.single.selectionStartLineNumber, 1);
      expect(back.beforeCursorState!.single.positionColumn, 4);
      expect(back.afterCursorState!.single.positionLineNumber, 7);
      expect(back.changes, hasLength(2));
      expect(back.changes[0].oldText, 'old');
      expect(back.changes[1].newText, 'x');
    });

    test('null cursor states round-trip as empty lists', () {
      final SingleModelEditStackData original = SingleModelEditStackData(
          1, 2, 0, 0, null, null, const <TextChange>[]);
      final SingleModelEditStackData back =
          SingleModelEditStackData.deserialize(original.serialize());
      expect(back.beforeCursorState, isEmpty);
      expect(back.afterCursorState, isEmpty);
    });

    test('an empty change list round-trips', () {
      final SingleModelEditStackData original =
          SingleModelEditStackData(1, 1, 0, 0, null, null, <TextChange>[]);
      final SingleModelEditStackData back =
          SingleModelEditStackData.deserialize(original.serialize());
      expect(back.changes, isEmpty);
    });
  });

  group('EditStack', () {
    test('an empty stack cannot undo or redo', () {
      final EditStack s = EditStack(_Host());
      expect(s.canUndo, isFalse);
      expect(s.canRedo, isFalse);
    });

    test('consecutive typing appends to one element', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement first =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      first.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);

      final SingleModelEditStackElement second =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 2)]);
      expect(identical(first, second), isTrue,
          reason: 'typing continues the open element');
      second.append(const <TextChange>[TextChange(1, '', 1, 'b')], 0, 3, null);

      expect(s.past, hasLength(1));
      expect(host.calls, isEmpty);
    });

    test('pushStackElement starts a new element', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement a =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      a.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);

      s.pushStackElement();

      final SingleModelEditStackElement b =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 2)]);
      expect(identical(a, b), isFalse,
          reason: 'the boundary closed the previous element');
      b.append(const <TextChange>[TextChange(1, '', 1, 'c')], 0, 3, null);

      expect(s.past, hasLength(2));
    });

    test('undo applies the newest element and moves it to future', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement e =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      e.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);
      s.pushStackElement();

      expect(s.canUndo, isTrue);
      s.undo();

      expect(host.calls.single, startsWith('undo('));
      expect(s.past, isEmpty);
      expect(s.future, hasLength(1));
    });

    test('redo replays the undone element', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement e =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      e.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);
      s.pushStackElement();

      s.undo();
      host.calls.clear();
      s.redo();

      expect(host.calls.single, startsWith('redo('));
      expect(s.past, hasLength(1));
      expect(s.future, isEmpty);
    });

    test('a new edit after undo clears the redo stack', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement e =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      e.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);
      s.pushStackElement();

      s.undo();
      expect(s.future, hasLength(1));

      final SingleModelEditStackElement next =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      next.append(const <TextChange>[TextChange(0, '', 0, 'b')], 0, 3, null);

      expect(s.future, isEmpty, reason: 'a new edit invalidates redo');
    });

    test('undo closes an open element first', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement e =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      e.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);
      // Deliberately no pushStackElement: undo must still work.
      s.undo();

      expect(host.calls, hasLength(1));
      expect(e.canAppend(), isFalse, reason: 'undo closed it');
    });

    test('undo and redo are no-ops when the stacks are empty', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);
      s.undo();
      s.redo();
      expect(host.calls, isEmpty);
    });

    test('clear drops both stacks', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      final SingleModelEditStackElement e =
          s.getOrCreateEditStackElement(<Selection>[caret(1, 1)]);
      e.append(const <TextChange>[TextChange(0, '', 0, 'a')], 0, 2, null);
      s.pushStackElement();
      s.undo();
      s.clear();

      expect(s.canUndo, isFalse);
      expect(s.canRedo, isFalse);
    });
  });

  group('multiple undo steps', () {
    test('three separate edits undo in reverse order', () {
      final _Host host = _Host();
      final EditStack s = EditStack(host);

      for (int i = 0; i < 3; i++) {
        final SingleModelEditStackElement e =
            s.getOrCreateEditStackElement(<Selection>[caret(1, i + 1)]);
        e.append(
            <TextChange>[TextChange(i, '', i, 'x')], 0, i + 2, null);
        s.pushStackElement();
      }

      expect(s.past, hasLength(3));
      s.undo();
      s.undo();
      s.undo();
      expect(s.past, isEmpty);
      expect(s.future, hasLength(3));
      expect(host.calls, hasLength(3));
    });
  });
}

/// Small helper so a test can build an element without repeating the arguments.
class SingleStateHolder {
  final SingleModelEditStackElement element = SingleModelEditStackElement(
    'Typing',
    'undoredo.textBufferEdit',
    null,
    alternativeVersionId: 1,
    eol: 0,
  );
}
