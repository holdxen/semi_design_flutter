// P1 acceptance (`docs/monaco_flutter_引擎接管方案.md` §4).
//
// Two things must hold before the hand-rolled state can be deleted:
//
//  1. **No regression** — with `EngineFeature.model` on, every P0 scenario
//     produces the same *document* and the same *selection* as `compat`.
//  2. **New capability** — decoration ranges follow edits, and undo follows
//     VS Code's typing-coalescing rule instead of one-step-per-keystroke.
//
// ## Why the snapshot comparison excludes undo bookkeeping
//
// `compat` records one undo entry per edit; the engine merges consecutive
// typing into a single stack element until `pushStackElement()` closes the
// group. That is not a regression — it is the behaviour the migration is
// buying — so `canUndo`/`canRedo`/post-undo text are asserted per mode instead
// of being compared across modes. Everything a user can *see* (text, selection,
// decorations) is still compared byte-for-byte.
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

import 'support/editor_snapshot.dart';

EngineAdoptionConfig engineModel() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{EngineFeature.model},
    );

/// Fields that legitimately differ between the two undo implementations.
///
/// `version` is the edit counter: the engine applies an undo as an edit too, so
/// its counter advances differently. Neither is user-visible.
const Set<String> undoBookkeepingFields = <String>{
  'canUndo',
  'canRedo',
  'version',
};

/// The subset of a snapshot both modes must agree on.
EditorSnapshot _userVisibleOnly(EditorSnapshot s) => EditorSnapshot(
      text: s.text,
      selections: s.selections,
      visibleLines: s.visibleLines,
      decorations: s.decorations,
      lineCount: s.lineCount,
      // Normalised away: the undo-bookkeeping fields are excluded from parity.
      canUndo: false,
      canRedo: false,
      version: 0,
      foldingCollapsed: s.foldingCollapsed,
      findMatchCount: s.findMatchCount,
      currentFindMatch: s.currentFindMatch,
      suggestVisible: s.suggestVisible,
    );

void main() {
  group('P1 decorations — snapshot parity with compat', () {
    for (final EditorScenario scenario in scenarios) {
      test(scenario.name, () async {
        final EditorSnapshot compat = await scenario.execute();
        final EditorSnapshot engine =
            await scenario.execute(adoption: engineModel());
        final List<String> diff =
            _userVisibleOnly(engine).diff(_userVisibleOnly(compat));
        expect(diff, isEmpty,
            reason: '${scenario.name} diverged under '
                'EngineFeature.model:\n${diff.join('\n')}');
      });
    }
  });

  group('P1 undo — engine coalesces typing, compat does not', () {
    test('compat undoes one edit at a time', () async {
      final MonacoEditorController c = MonacoEditorController(text: 'x');
      addTearDown(c.dispose);
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('a');
      c.insertText('b');
      expect(c.text, 'xab');
      await c.undo();
      expect(c.text, 'xa', reason: 'compat keeps per-edit entries');
    });

    test('engine merges consecutive typing into one undo element', () async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'x', adoption: engineModel());
      addTearDown(c.dispose);
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('a');
      c.insertText('b');
      expect(c.text, 'xab');
      await c.undo();
      expect(c.text, 'x',
          reason: 'VS Code coalesces consecutive typing; one undo removes both');
      expect(c.canUndo, isFalse);
      expect(c.canRedo, isTrue);
    });

    test('redo replays the coalesced group', () async {
      final MonacoEditorController c =
          MonacoEditorController(text: 'x', adoption: engineModel());
      addTearDown(c.dispose);
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('a');
      c.insertText('b');
      await c.undo();
      expect(c.text, 'x');
      await c.redo();
      expect(c.text, 'xab');
    });
  });

  group('P1 decorations — engine-backed store', () {
    test('ranges follow an insertion above the decoration', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'alpha\nbeta\ngamma',
        adoption: engineModel(),
      );
      addTearDown(controller.dispose);

      controller.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 2,
          startColumn: 2,
          endLine: 2,
          endColumn: 4,
        ),
      ]);
      expect(controller.engineTrackedDecorations, hasLength(1));
      expect(controller.engineTrackedDecorations.single.startLine, 2);

      // Insert a new line above: the engine's tracked range must shift down.
      controller.setCursor(const MonacoPosition(1, 1));
      controller.insertText('new\n');

      final MonacoDecoration moved = controller.engineTrackedDecorations.single;
      expect(moved.startLine, 3,
          reason: 'the decoration must follow the text it decorates');
      expect(moved.endLine, 3);
      expect(moved.startColumn, 2);
      expect(moved.endColumn, 4);
    });

    test('ranges follow a deletion above the decoration', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'one\ntwo\nthree\nfour',
        adoption: engineModel(),
      );
      addTearDown(controller.dispose);

      controller.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 4,
          startColumn: 1,
          endLine: 4,
          endColumn: 5,
        ),
      ]);
      controller.replaceRange(0, 4, ''); // drop the first line
      expect(controller.engineTrackedDecorations.single.startLine, 3);
    });

    test('whole-line decorations keep their style flags', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb',
        adoption: engineModel(),
      );
      addTearDown(controller.dispose);

      controller.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 2,
          startColumn: 1,
          endLine: 2,
          endColumn: 2,
          wholeLineBackground: Color(0x22FF0000),
        ),
      ]);
      final MonacoDecoration d = controller.engineTrackedDecorations.single;
      expect(d.isWholeLine, isTrue);
      expect(d.wholeLineBackground, const Color(0x22FF0000));
    });

    test('clearing removes the engine decorations', () {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc',
        adoption: engineModel(),
      );
      addTearDown(controller.dispose);

      controller.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 1,
          startColumn: 1,
          endLine: 1,
          endColumn: 2,
        ),
      ]);
      expect(controller.engineTrackedDecorations, hasLength(1));

      controller.setDecorations(const <MonacoDecoration>[]);
      expect(controller.engineTrackedDecorations, isEmpty);
      expect(controller.decorations, isEmpty);
    });

    test('compat mode never touches the engine store', () {
      final MonacoEditorController controller =
          MonacoEditorController(text: 'a\nb');
      addTearDown(controller.dispose);

      controller.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
          startLine: 1,
          startColumn: 1,
          endLine: 1,
          endColumn: 2,
        ),
      ]);
      expect(controller.decorations, hasLength(1));
      expect(controller.engineTrackedDecorations, isEmpty,
          reason: 'compat keeps the plain list; no engine ranges exist');
    });
  });

  group('P1 parity — the excluded fields are only undo bookkeeping', () {
    test('undoBookkeepingFields is exactly {canUndo, canRedo, version}', () {
      expect(undoBookkeepingFields,
          <String>{'canUndo', 'canRedo', 'version'});
    });
  });

  group('P1 decorations — tracking through edits and undo', () {
    test('a decoration follows repeated insertions above it', () async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb\nc\nd',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 3, startColumn: 1, endLine: 3, endColumn: 2),
      ]);
      expect(c.decorations.single.startLine, 3);

      c.setCursor(const MonacoPosition(1, 1));
      c.insertText('x\n');
      expect(c.decorations.single.startLine, 4,
          reason: 'the tracked range moved with the inserted line');

      c.insertText('y\n');
      expect(c.decorations.single.startLine, 5);
    });

    test('undo moves the decoration back with the text', () async {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb\nc\nd',
        adoption: engineModel(),
      );
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 3, startColumn: 1, endLine: 3, endColumn: 2),
      ]);

      c.setCursor(const MonacoPosition(1, 1));
      c.insertText('x\n');
      c.insertText('y\n');
      expect(c.decorations.single.startLine, 5);

      // Consecutive typing coalesces into one undo element, so a single undo
      // removes both insertions — and the decoration must land back on line 3.
      await c.undo();
      expect(c.decorations.single.startLine, 3,
          reason: 'undo restores both the text and the tracked range');
    });

    test('compat decorations stay put (the behaviour P1 replaces)', () {
      // Documents the contrast: the component layer's plain list holds absolute
      // positions, so it cannot follow an edit. This is why decorations moved to
      // the engine in P1.
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb\nc\nd');
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 3, startColumn: 1, endLine: 3, endColumn: 2),
      ]);
      c.setCursor(const MonacoPosition(1, 1));
      c.insertText('x\n');
      expect(c.decorations.single.startLine, 3,
          reason: 'compat has no tracked-range tree, so the line stays 3');
    });
  });

  group('P1 undo — cursor moves do not split the group', () {
    test('two edits separated by a cursor move still coalesce', () async {
      // VS Code only closes an undo group from `pushStackElement()`, which the
      // cursor controller calls for type/edit boundaries — a plain caret move is
      // not one of them. So two insertions with a move in between undo together.
      // The component layer's per-edit snapshots are the deviation here, not the
      // engine.
      final MonacoEditorController c =
          MonacoEditorController(text: 'aaa\nbbb', adoption: engineModel());
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('X');
      c.setCursor(const MonacoPosition(2, 2));
      c.insertText('Y');
      expect(c.text, 'aXaa\nbYbb');

      await c.undo();
      expect(c.text, 'aaa\nbbb',
          reason: 'one undo removes both edits — the group was never closed');
    });

    test('compat splits them into separate steps', () async {
      final MonacoEditorController c = MonacoEditorController(text: 'aaa\nbbb');
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('X');
      c.setCursor(const MonacoPosition(2, 2));
      c.insertText('Y');

      await c.undo();
      expect(c.text, 'aXaa\nbbb',
          reason: 'compat keeps per-edit snapshots');
    });
  });

  group('P1 decorations — invalid input is normalised', () {
    test('a range past the document end is clamped', () {
      // The engine validates against the model, so an out-of-bounds decoration
      // lands on the last line instead of being kept verbatim (which is what the
      // component layer's plain list does, and what a renderer would then paint
      // outside the document).
      final MonacoEditorController c =
          MonacoEditorController(text: 'a\nb\nc', adoption: engineModel());
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 99, startColumn: 1, endLine: 99, endColumn: 2),
      ]);
      final MonacoDecoration d = c.decorations.single;
      expect(d.startLine, 3, reason: 'clamped to the last line');
      expect(d.endLine, 3);
    });

    test('an inverted range is normalised', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'a\nb\nc', adoption: engineModel());
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 3, startColumn: 1, endLine: 1, endColumn: 2),
      ]);
      final MonacoDecoration d = c.decorations.single;
      expect(d.startLine, lessThanOrEqualTo(d.endLine),
          reason: 'start must not be after end');
      expect(d.startLine, 1);
      expect(d.endLine, 3);
    });

    test('compat keeps invalid ranges verbatim (the behaviour P1 replaces)', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb\nc');
      addTearDown(c.dispose);

      c.setDecorations(<MonacoDecoration>[
        const MonacoDecoration(
            startLine: 99, startColumn: 1, endLine: 99, endColumn: 2),
      ]);
      expect(c.decorations.single.startLine, 99,
          reason: 'no validation in the component layer');
    });
  });
}
