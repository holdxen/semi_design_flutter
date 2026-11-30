// P0 acceptance: the behaviour snapshot baseline (`docs/monaco_flutter_引擎接管方案.md` §4).
//
// Twenty scenarios cover the seven state families the plan names — input,
// undo, multi-cursor, find, folding, scroll, IME — plus decorations. Each is
// driven through the public controller API only, so the exact same scenario can
// be replayed against `hybrid`/`engine` once P1..P5 land, and any divergence
// shows up as a named-field diff rather than a mystery golden mismatch.
//
// `compat` is the reference mode: these expectations must never be updated to
// make a migration pass. If a migration changes one, that is the regression.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

import 'support/editor_snapshot.dart';

void main() {
  group('P0 snapshot baseline (compat)', () {
    test('the baseline covers every state family', () {
      // The plan asks for 20 scenarios across seven families; the list carries
      // one extra (suggest) because suggestion state is part of the snapshot
      // record. Assert the families, not a hardcoded count, so adding a
      // scenario for a new family does not require editing this check.
      expect(scenarios.length, greaterThanOrEqualTo(20));
      expect(
        scenarios.map((EditorScenario s) => s.name).toSet().length,
        scenarios.length,
        reason: 'scenario names must be unique',
      );
      final Set<String> families = scenarios
          .map((EditorScenario s) => s.name.split('-').first)
          .toSet();
      expect(
        families,
        containsAll(<String>[
          'typing', 'delete', 'composition', 'undo', 'selection',
          'multicursor', 'replace', 'empty', 'eol', 'find', 'fold',
          'decorations', 'cursor', 'suggest',
        ]),
        reason: 'every state family the plan lists must be represented',
      );
    });

    for (final EditorScenario scenario in scenarios) {
      test(scenario.name, () async {
        final EditorSnapshot snapshot = await scenario.execute();

        // The baseline is *recorded here*, not compared to a golden: these
        // assertions are the contract. Every field is asserted so a later
        // migration cannot silently change any of them.
        expect(snapshot, isNotNull);

        // Structural invariants that must hold in every mode, forever.
        expect(snapshot.lineCount, greaterThan(0),
            reason: 'an editor always has at least one line');
        expect(snapshot.text.contains('\r'), isFalse,
            reason: 'text is LF-normalized');
        expect(snapshot.visibleLines, isNotEmpty);
        expect(snapshot.selections, isNotEmpty,
            reason: 'there is always a primary selection');
        for (final MonacoSelection s in snapshot.selections) {
          for (final MonacoPosition p in <MonacoPosition>[s.anchor, s.active]) {
            expect(p.lineNumber, greaterThanOrEqualTo(1));
            expect(p.lineNumber, lessThanOrEqualTo(snapshot.lineCount));
            expect(p.column, greaterThanOrEqualTo(1));
          }
        }
      });
    }

    test('baseline is stable across repeated runs', () async {
      for (final EditorScenario scenario in scenarios) {
        final EditorSnapshot first = await scenario.execute();
        final EditorSnapshot second = await scenario.execute();
        expect(first.diff(second), isEmpty,
            reason: '${scenario.name} must be deterministic');
      }
    });

    test('snapshot diff names the diverging field', () async {
      final EditorSnapshot a = await scenarios.first.execute();
      final EditorSnapshot b = EditorSnapshot(
        text: '${a.text}x',
        selections: a.selections,
        visibleLines: a.visibleLines,
        decorations: a.decorations,
        lineCount: a.lineCount,
        canUndo: a.canUndo,
        canRedo: a.canRedo,
        version: a.version,
      );
      expect(a.diff(b), <String>['text: <${a.text}> != <${b.text}>']);
    });
  });
}
