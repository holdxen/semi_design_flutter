// P1 — what the engine cursor seam can do, and what it cannot yet.
//
// ## Proven
//
// `CursorTarget.executeEdits` closes the loop at the **seam level**:
//
//   setSelections → executeEdits → read back the engine's cursors
//
// The engine takes the current selections as `beforeCursorState`, applies the
// edits, runs the cursor-state computer, and records one undo element. Two
// cursors, three cursors, undo — all correct.
//
// ## Not proven
//
// Wiring that seam into `MonacoEditorController._applyEdits` was attempted and
// **reverted**: it changed caret placement for multi-character inserts and
// same-line cursors (a caret landed on the inserted text instead of after it,
// and one case put text on the wrong line). The controller's manual path handles
// those correctly, so it stays authoritative; only the *undo* hookup differs by
// mode (the manual path now routes through `pushEditOperations` when the engine
// owns history).
//
// The seam is therefore ready for a future migration, not a drop-in replacement.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/common/core/selection.dart'
    show Selection;
import 'package:semi_design_flutter/src/monaco/editor/common/model.dart'
    show ValidAnnotatedEditOperation;

EngineAdoptionConfig engineCursors() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{EngineFeature.model, EngineFeature.viewModel},
    );

/// The engine cursor target for a controller, or null when not enabled.
EditorCursorTarget? _cursorsOf(MonacoEditorController controller) {
  // The host is created lazily; touching `renderTarget` forces it.
  if (controller.renderTarget == null) return null;
  return (controller as dynamic).cursorTargetForTest as EditorCursorTarget?;
}

void main() {
  group('P1 engine cursors — executeEdits closes the loop', () {
    test('one edit per cursor, cursors advance past the insertion', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: 'aaa\nbbb\nccc', adoption: engineCursors());
      addTearDown(controller.dispose);

      final EditorCursorTarget cursors = _cursorsOf(controller)!;

      // Three carets at column 1 of lines 1..3.
      cursors.setSelections(<({int startLine, int startColumn, int endLine, int endColumn})>[
        (startLine: 1, startColumn: 1, endLine: 1, endColumn: 1),
        (startLine: 2, startColumn: 1, endLine: 2, endColumn: 1),
        (startLine: 3, startColumn: 1, endLine: 3, endColumn: 1),
      ]);
      expect(cursors.getSelections(), hasLength(3));

      // Ask the engine to insert '#' at every caret. The cursor-state computer
      // shifts each caret by one column.
      cursors.executeEdits(
        <Object?>[
          ValidAnnotatedEditOperation(
              null, Range(1, 1, 1, 1), '#', false, false, false),
          ValidAnnotatedEditOperation(
              null, Range(2, 1, 2, 1), '#', false, false, false),
          ValidAnnotatedEditOperation(
              null, Range(3, 1, 3, 1), '#', false, false, false),
        ],
        (List<Object?> undoEdits) => <Selection>[
          Selection(1, 2, 1, 2),
          Selection(2, 2, 2, 2),
          Selection(3, 2, 3, 2),
        ],
      );

      final List<({int startLine, int startColumn, int endLine, int endColumn})>
          after = cursors.getSelections();
      expect(after, hasLength(3));
      expect(
        after.map((({int startLine, int startColumn, int endLine, int endColumn}) s) =>
            '${s.startLine}:${s.startColumn}').toList(),
        <String>['1:2', '2:2', '3:2'],
      );
    });

    test('the engine records undo for executeEdits', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: 'x', adoption: engineCursors());
      addTearDown(controller.dispose);

      final EditorCursorTarget cursors = _cursorsOf(controller)!;
      cursors.setSelections(
          <({int startLine, int startColumn, int endLine, int endColumn})>[
        (startLine: 1, startColumn: 1, endLine: 1, endColumn: 1),
      ]);

      expect(controller.canUndo, isFalse);
      cursors.executeEdits(
        <Object?>[
          ValidAnnotatedEditOperation(
              null, Range(1, 1, 1, 1), 'ab', false, false, false),
        ],
        (List<Object?> undo) => <Selection>[Selection(1, 3, 1, 3)],
      );
      expect(controller.engine.text, 'abx');
      expect(controller.canUndo, isTrue);
    });
  });

  group('P1 engine cursors — controller multi-cursor path', () {
    test('multi-cursor insert is undoable under the engine model', () async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'aaa\nbbb',
        adoption: engineCursors(),
      );
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      expect(c.selectionCount, 2);

      c.insertText('#');
      expect(c.text, '#aaa\n#bbb');
      // Regression: this used to stay false — `_pushUndo` had delegated history
      // to the engine while the multi-cursor path still edited the binding
      // directly, so the edit never reached the undo stack.
      expect(c.canUndo, isTrue, reason: 'the engine recorded the edit');
      expect(
        c.selections
            .map((MonacoSelection s) =>
                '${s.anchor.lineNumber}:${s.anchor.column}')
            .toSet(),
        <String>{'1:2', '2:2'},
      );

      await c.undo();
      expect(c.text, 'aaa\nbbb');
    });

    test('three-cursor insert and undo round-trips', () async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb\nc',
        adoption: engineCursors(),
      );
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      c.addCursorBelow();
      c.insertText('>');
      expect(c.text, '>a\n>b\n>c');

      await c.undo();
      expect(c.text, 'a\nb\nc');
    });
  });

  group('P1 engine cursors — overlapping selections', () {
    test('partially overlapping ranges merge instead of throwing', () {
      // Regression: `_applyEdits` only skipped *contained* spans and called
      // `substring` with an inverted range on a partial overlap.
      for (final EngineAdoptionConfig adoption in <EngineAdoptionConfig>[
        EngineAdoptionConfig.compat,
        engineCursors(),
      ]) {
        final MonacoEditorController c =
            MonacoEditorController(text: 'abcdef', adoption: adoption);
        addTearDown(c.dispose);

        c.setSelection(
            const MonacoSelection(MonacoPosition(1, 1), MonacoPosition(1, 4)));
        c.addSelection(
            const MonacoSelection(MonacoPosition(1, 2), MonacoPosition(1, 5)));
        expect(() => c.insertText('X'), returnsNormally,
            reason: '${adoption.adoption.name} must not throw');
        expect(c.text, 'Xef',
            reason: '${adoption.adoption.name}: merged span covers 0..5');
      }
    });

    test('a contained range is absorbed by the wider one', () {
      for (final EngineAdoptionConfig adoption in <EngineAdoptionConfig>[
        EngineAdoptionConfig.compat,
        engineCursors(),
      ]) {
        final MonacoEditorController c =
            MonacoEditorController(text: 'abcdefgh', adoption: adoption);
        addTearDown(c.dispose);

        c.setSelection(
            const MonacoSelection(MonacoPosition(1, 1), MonacoPosition(1, 6)));
        c.addSelection(
            const MonacoSelection(MonacoPosition(1, 3), MonacoPosition(1, 4)));
        c.insertText('X');
        expect(c.text, 'Xfgh', reason: adoption.adoption.name);
      }
    });

    test('disjoint ranges still apply independently', () {
      for (final EngineAdoptionConfig adoption in <EngineAdoptionConfig>[
        EngineAdoptionConfig.compat,
        engineCursors(),
      ]) {
        final MonacoEditorController c =
            MonacoEditorController(text: 'abcdef', adoption: adoption);
        addTearDown(c.dispose);

        c.setSelection(
            const MonacoSelection(MonacoPosition(1, 1), MonacoPosition(1, 2)));
        c.addSelection(
            const MonacoSelection(MonacoPosition(1, 5), MonacoPosition(1, 6)));
        c.insertText('X');
        expect(c.text, 'XbcdXf', reason: adoption.adoption.name);
      }
    });
  });
}
