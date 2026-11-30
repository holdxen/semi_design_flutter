// P5 acceptance — folding uses the engine's rule.
//
// `computeHiddenRanges` is `HiddenRangeModel.updateHiddenRanges` extracted: the
// fold's first line stays visible, and a region nested inside a collapsed one is
// ignored. Both the compat `visibleLines` walk and the engine `setHiddenAreas`
// hand-off now call it, so they cannot drift.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;

void main() {
  group('P5 folding — hidden range computation', () {
    test('a collapsed region keeps its first line visible', () {
      final List<Range> hidden =
          computeHiddenRanges(<FoldSpan>[const FoldSpan(2, 3)]);
      expect(hidden, hasLength(1));
      expect(hidden.single.startLineNumber, 3, reason: '2 + 1');
      expect(hidden.single.endLineNumber, 3);
    });

    test('a multi-line fold hides everything after the head', () {
      final List<Range> hidden =
          computeHiddenRanges(<FoldSpan>[const FoldSpan(1, 5)]);
      expect(hidden.single.startLineNumber, 2);
      expect(hidden.single.endLineNumber, 5);
    });

    test('a nested region is ignored', () {
      final List<Range> hidden = computeHiddenRanges(<FoldSpan>[
        const FoldSpan(1, 10),
        const FoldSpan(3, 5),
      ]);
      expect(hidden, hasLength(1), reason: 'the inner fold is contained');
      expect(hidden.single.endLineNumber, 10);
    });

    test('sibling regions are both kept', () {
      final List<Range> hidden = computeHiddenRanges(<FoldSpan>[
        const FoldSpan(1, 2),
        const FoldSpan(4, 5),
      ]);
      expect(hidden, hasLength(2));
      expect(hidden[0].startLineNumber, 2);
      expect(hidden[1].startLineNumber, 5);
    });

    test('a zero-height fold hides nothing', () {
      expect(computeHiddenRanges(<FoldSpan>[const FoldSpan(3, 3)]), isEmpty);
    });

    test('spans past the document end are clamped', () {
      final List<Range> hidden = computeHiddenRanges(
          <FoldSpan>[const FoldSpan(1, 99)],
          maxDocumentLine: 4);
      expect(hidden.single.endLineNumber, 4);
    });

    test('unsorted input is normalised', () {
      final List<Range> hidden = computeHiddenRanges(<FoldSpan>[
        const FoldSpan(4, 5),
        const FoldSpan(1, 2),
      ]);
      expect(hidden, hasLength(2));
      expect(hidden[0].startLineNumber, 2);
      expect(hidden[1].startLineNumber, 5);
    });
  });

  group('P5 folding — visible lines', () {
    test('nothing hidden means every line', () {
      expect(visibleModelLines(4, const <Range>[]), <int>[1, 2, 3, 4]);
    });

    test('a folded region skips its body', () {
      final List<Range> hidden =
          computeHiddenRanges(<FoldSpan>[const FoldSpan(2, 3)]);
      expect(visibleModelLines(4, hidden), <int>[1, 2, 4]);
    });

    test('two folded regions', () {
      final List<Range> hidden = computeHiddenRanges(<FoldSpan>[
        const FoldSpan(1, 2),
        const FoldSpan(4, 5),
      ]);
      expect(visibleModelLines(6, hidden), <int>[1, 3, 4, 6]);
    });
  });

  group('P5 folding — controller parity', () {
    test('compat and engine modes expose the same visible lines', () {
      List<int> run(EngineAdoptionConfig adoption) {
        final MonacoEditorController c = MonacoEditorController(
          text: 'a\nb\nc\nd\ne\nf',
          adoption: adoption,
        );
        try {
          c.setFoldingRegions(<FoldingRegion>[
            const FoldingRegion(startLine: 1, endLine: 2),
            const FoldingRegion(startLine: 4, endLine: 5),
          ]);
          c.collapse(1);
          c.collapse(4);
          return c.visibleLines;
        } finally {
          c.dispose();
        }
      }

      final List<int> compat = run(EngineAdoptionConfig.compat);
      final List<int> engine = run(EngineAdoptionConfig.resolve(
        adoption: EngineAdoption.hybrid,
        features: <EngineFeature>{EngineFeature.model, EngineFeature.viewModel},
      ));
      expect(engine, compat);
      expect(compat, <int>[1, 3, 4, 6]);
    });

    test('nested folds agree across modes', () {
      List<int> run(EngineAdoptionConfig adoption) {
        final MonacoEditorController c = MonacoEditorController(
          text: '1\n2\n3\n4\n5\n6\n7\n8',
          adoption: adoption,
        );
        try {
          c.setFoldingRegions(<FoldingRegion>[
            const FoldingRegion(startLine: 1, endLine: 6),
            const FoldingRegion(startLine: 3, endLine: 4),
          ]);
          c.collapse(1);
          c.collapse(3);
          return c.visibleLines;
        } finally {
          c.dispose();
        }
      }

      final List<int> compat = run(EngineAdoptionConfig.compat);
      final List<int> engine = run(EngineAdoptionConfig.resolve(
        adoption: EngineAdoption.hybrid,
        features: <EngineFeature>{EngineFeature.model, EngineFeature.viewModel},
      ));
      expect(engine, compat);
    });
  });

  group('P5 folding — lifecycle with a replaced document', () {
    test('setText clears fold regions and collapsed state', () {
      for (final EngineAdoptionConfig adoption in <EngineAdoptionConfig>[
        EngineAdoptionConfig.compat,
        EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{
            EngineFeature.model,
            EngineFeature.viewModel,
          },
        ),
      ]) {
        final MonacoEditorController c =
            MonacoEditorController(text: 'a\nb\nc\nd\ne', adoption: adoption);
        addTearDown(c.dispose);

        c.setFoldingRegions(<FoldingRegion>[
          const FoldingRegion(startLine: 2, endLine: 4),
        ]);
        c.collapse(2);
        expect(c.visibleLines, <int>[1, 2, 5]);

        // Replacing the whole document invalidates every region: they described
        // the old text. Leaving them behind kept a fold that pointed past the
        // end of the new document.
        c.setText('x\ny\nz\nw\nv\nw');
        expect(c.foldingRegions, isEmpty);
        expect(c.collapsedFoldStarts, isEmpty);
        expect(c.visibleLines, <int>[1, 2, 3, 4, 5, 6]);
      }
    });

    test('setText does not crash the engine view model', () {
      // Regression: `TextModel.setValue` emits a content change synchronously;
      // querying `visibleLines` from a listener during that window re-entered the
      // view model's projection and threw `LateInitializationError`.
      final MonacoEditorController c = MonacoEditorController(
        text: 'a\nb\nc\nd\ne',
        adoption: EngineAdoptionConfig.resolve(
          adoption: EngineAdoption.hybrid,
          features: <EngineFeature>{
            EngineFeature.model,
            EngineFeature.viewModel,
          },
        ),
      );
      addTearDown(c.dispose);

      c.setFoldingRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 4),
      ]);
      c.collapse(2);
      expect(() => c.setText('x\ny'), returnsNormally);
      expect(c.lineCount, 2);
      expect(c.visibleLines, <int>[1, 2]);
    });
  });
}
