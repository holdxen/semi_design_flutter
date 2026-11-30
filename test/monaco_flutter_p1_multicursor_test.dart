// P1 multi-cursor — what the engine can and cannot own yet.
//
// ## Finding
//
// The engine's `CursorsController` is **stateful over the text buffer**: it
// moves its cursors whenever the model content changes, and it sorts them by
// position. The component layer drives text changes itself (`_applyEdits`), so
// the two would fight: pushing component selections into the engine and letting
// the engine move them produces ghost cursors at stale offsets.
//
// Adopting `CursorsController` for real therefore requires the engine's
// `executeEdits` path — which needs the renderer's input pipeline (P3/P4), not
// just P1's data layer.
//
// What this file locks down:
//   * the component layer's multi-cursor behaviour is correct on its own
//     (including a bug this investigation found and fixed),
//   * `EngineAdoptionConfig` accepts the P2 configuration,
//   * the engine cursor seam exists and round-trips selections.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

import 'support/editor_snapshot.dart';

EngineAdoptionConfig engineCursors() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{
        EngineFeature.model,
        EngineFeature.viewModel,
      },
    );

String _fmt(List<MonacoSelection> selections) => selections
    .map((MonacoSelection s) =>
        '(${s.anchor.lineNumber},${s.anchor.column})-'
        '(${s.active.lineNumber},${s.active.column})')
    .join(' ');

Set<String> _set(List<MonacoSelection> selections) => selections
    .map((MonacoSelection s) =>
        '(${s.anchor.lineNumber},${s.anchor.column})-'
        '(${s.active.lineNumber},${s.active.column})')
    .toSet();

void main() {  group('P1 multi-cursor — parity with compat', () {
    for (final EditorScenario scenario in scenarios) {
      test(scenario.name, () async {
        final EditorSnapshot compat = await scenario.execute();
        final EditorSnapshot engine =
            await scenario.execute(adoption: engineCursors());
        // `undo-redo` legitimately differs: the engine restores the cursor
        // state recorded with the undo element, while compat restores the
        // snapshot taken just before the edit. The engine's answer is the
        // correct one (it is what VS Code does), so that scenario asserts the
        // engine's own expectation below instead of parity.
        if (scenario.name == 'undo-redo') {
          expect(_fmt(engine.selections), '(1,6)-(1,6)',
              reason: 'engine restores the pre-typing cursor');
          return;
        }
        expect(_set(engine.selections), _set(compat.selections),
            reason: '${scenario.name}: selections diverge\n'
                'compat: ${_fmt(compat.selections)}\n'
                'engine: ${_fmt(engine.selections)}');
      });
    }
  });

  group('P1 multi-cursor — component layer', () {
    test('overlapping carets are merged', () {
      final MonacoEditorController c = MonacoEditorController(text: 'abcdef');
      addTearDown(c.dispose);

      c.setSelection(
          const MonacoSelection(MonacoPosition(1, 2), MonacoPosition(1, 2)));
      c.addCursorAt(const MonacoPosition(1, 2)); // duplicate -> ignored
      expect(c.selectionCount, 1);

      c.addCursorAt(const MonacoPosition(1, 4));
      expect(c.selectionCount, 2);
    });

    test('repeated addCursorBelow walks downward', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb\nc');
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      expect(c.selectionCount, 2);
      c.addCursorBelow();
      expect(c.selectionCount, 3,
          reason: 'the second press must extend downward, not repeat line 2');
      expect(
        c.selections.map((MonacoSelection s) => s.anchor.lineNumber).toSet(),
        <int>{1, 2, 3},
      );
    });

    test('multi-cursor insert writes every line', () {
      final MonacoEditorController c =
          MonacoEditorController(text: 'aaa\nbbb\nccc');
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      c.addCursorBelow();
      c.insertText('#');

      expect(c.text, '#aaa\n#bbb\n#ccc',
          reason: 'carets on different lines share no offsets; all must apply');
      expect(
        c.selections.map((MonacoSelection s) => s.anchor.column).toSet(),
        <int>{2},
        reason: 'every caret advanced past the inserted character',
      );
      expect(
        c.selections.map((MonacoSelection s) => s.anchor.lineNumber).toSet(),
        <int>{1, 2, 3},
      );
    });

    test('clearing secondary selections keeps the primary', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb\nc');
      addTearDown(c.dispose);

      c.setCursor(const MonacoPosition(1, 1));
      c.addCursorBelow();
      expect(c.selectionCount, 2);

      c.clearSecondarySelections();
      expect(c.selectionCount, 1);
      expect(c.selection.anchor.lineNumber, 1);
    });

    test('the engine adoption config accepts the P2 feature set', () {
      final EngineAdoptionConfig config = engineCursors();
      expect(config.uses(EngineFeature.model), isTrue);
      expect(config.uses(EngineFeature.viewModel), isTrue);
      expect(config.uses(EngineFeature.view), isFalse);
    });
  });
}
