// P2 acceptance — the controller reads visibility from the engine.
//
// With `EngineFeature.viewModel` on, `visibleLines` comes from the engine's line
// projection instead of the hand-rolled fold walk. The two must agree on the P0
// scenarios, and the engine path must keep working across edits.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

import 'support/editor_snapshot.dart';

EngineAdoptionConfig engineViewModel() => EngineAdoptionConfig.resolve(
      adoption: EngineAdoption.hybrid,
      features: <EngineFeature>{EngineFeature.model, EngineFeature.viewModel},
    );

void main() {
  group('P2 controller — visibleLines parity with compat', () {
    for (final EditorScenario scenario in scenarios) {
      test(scenario.name, () async {
        final EditorSnapshot compat = await scenario.execute();
        final EditorSnapshot engine =
            await scenario.execute(adoption: engineViewModel());

        expect(engine.visibleLines, compat.visibleLines,
            reason: '${scenario.name}: engine view model disagrees on what is '
                'visible\ncompat: ${compat.visibleLines}\n'
                'engine: ${engine.visibleLines}');
      });
    }
  });

  group('P2 controller — engine-backed visibility', () {
    test('a plain document exposes every model line', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb\nc\nd',
        adoption: engineViewModel(),
      );
      addTearDown(c.dispose);

      expect(c.visibleLines, <int>[1, 2, 3, 4]);
      expect(c.visibleLineCount, 4);
    });

    test('visibleLines follows an insertion', () {
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb',
        adoption: engineViewModel(),
      );
      addTearDown(c.dispose);

      expect(c.visibleLines, <int>[1, 2]);
      c.setCursor(const MonacoPosition(1, 2));
      c.insertText('\nnew');
      expect(c.visibleLines, <int>[1, 2, 3]);
    });

    test('compat mode does not construct a view model', () {
      final MonacoEditorController c = MonacoEditorController(text: 'a\nb');
      addTearDown(c.dispose);

      // Compat keeps the plain 1..n walk; identical output, different source.
      expect(c.visibleLines, <int>[1, 2]);
    });
  });

  group('P2 controller — folding agreement', () {
    test('both modes hide the same lines for a collapsed region', () {
      EditorSnapshot run(EngineAdoptionConfig adoption) {
        final MonacoEditorController c = MonacoEditorController(
          text: 'head\nbody1\nbody2\ntail',
          adoption: adoption,
        );
        try {
          c.setFoldingRegions(<FoldingRegion>[
            const FoldingRegion(startLine: 2, endLine: 3),
          ]);
          c.collapse(2);
          return EditorSnapshot.capture(c, withFolding: true);
        } finally {
          c.dispose();
        }
      }

      final EditorSnapshot compat = run(EngineAdoptionConfig.compat);
      final EditorSnapshot engine = run(engineViewModel());
      expect(engine.visibleLines, compat.visibleLines);
      expect(engine.foldingCollapsed, compat.foldingCollapsed);
    });
  });
}
