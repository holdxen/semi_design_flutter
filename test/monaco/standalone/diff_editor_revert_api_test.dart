// `IDiffEditor.revert` / `revertRangeMappings` / `revertFocusedRangeMappings`,
// derived from upstream `bfbf12b35b9` `diffEditorWidget.ts` (see
// `lib/src/monaco/diff/editor/diff_revert.dart`) and
// `commands.ts` `RevertHunkOrSelection` (`diffEditor.revert`).
//
// Upstream `executeEdits`:
//   * replaces the modified range with the original text,
//   * is undoable (the widget wraps it in `pushUndoStop()` before/after),
//   * is rejected by a read-only modified editor.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_api.dart'
    show revertCommandId;
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart'
    show DetailedLineRangeMapping, RangeMapping;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

({Monaco monaco, MonacoDiffEditor diff}) _diff({
  required String originalText,
  required String modifiedText,
  MonacoEditorOptions? options,
}) {
  final Monaco monaco = Monaco();
  addTearDown(monaco.dispose);
  final MonacoModel original = monaco.createModel(
    id: 'original.txt',
    text: originalText,
  );
  final MonacoModel modified = monaco.createModel(
    id: 'modified.txt',
    text: modifiedText,
  );
  final MonacoDiffEditor diff = monaco.createDiffEditor(
    original: original,
    modified: modified,
    options: options,
  );
  return (monaco: monaco, diff: diff);
}

void main() {
  group('revert (diffEditorWidget.ts revert(diff))', () {
    test('reverts a replacement hunk', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nB\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.modifiedController.value, 'a\nB\nc');
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isTrue,
      );
      expect(diff.modifiedController.value, 'a\nb\nc');
    });

    test('reverts an insertion hunk by deleting the inserted range', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nc',
        modifiedText: 'a\nb\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isTrue,
      );
      expect(diff.modifiedController.value, 'a\nc');
    });

    test('reverts a deletion hunk by inserting the original lines', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isTrue,
      );
      expect(diff.modifiedController.value, 'a\nb\nc');
    });

    test('a last-line deletion follows upstream validateRange clamping', () {
      // A pure deletion has an empty modified range at the boundary after the
      // document (here `[2, 2)`, i.e. `Range(2, 1, 2, 1)`). Upstream
      // `executeEdits` runs the edit through `model.validateRange`, which clamps
      // a position past the last line to `(lineCount, lineMaxColumn)` —
      // `(1, 2)` here — and the original slice is just `b` (no newline), so the
      // literal upstream result is `ab`. This path is only reachable through the
      // API: `revertButtonsFeature.ts` skips mappings with an empty modified
      // range, so the hunk/selection UI never calls `revert(diff)` for a pure
      // deletion (the selection path uses `revertRangeMappings`, which is exact:
      // `Range(1,2,2,2)` -> `\nb`).
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb',
        modifiedText: 'a',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isTrue,
      );
      expect(diff.modifiedController.value, 'ab');
      // `revertRangeMappings` with the hunk's inner changes restores the
      // document exactly.
      diff.modifiedController.undo();
      expect(diff.modifiedController.value, 'a');
      expect(
        diff.revertRangeMappings(
          diff.getDiffComputationResult()!.changes2.single.innerChanges!,
        ),
        isTrue,
      );
      expect(diff.modifiedController.value, 'a\nb');
    });

    test('the revert is undoable (upstream pushUndoStop before/after)', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nB\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isTrue,
      );
      expect(diff.modifiedController.value, 'a\nb\nc');
      expect(diff.modifiedController.canUndo, isTrue);
      diff.modifiedController.undo();
      expect(diff.modifiedController.value, 'a\nB\nc');
    });

    test('a read-only modified editor rejects the revert', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nB\nc',
        options: MonacoEditorOptions(readOnly: true),
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.modifiedController.readOnly, isTrue);
      expect(
        diff.revert(diff.getDiffComputationResult()!.changes2.single),
        isFalse,
      );
      expect(diff.modifiedController.value, 'a\nB\nc');
    });

    test('after dispose the revert is a no-op', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nB\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      final List<dynamic> changes = diff.getDiffComputationResult()!.changes2;
      diff.dispose();
      expect(diff.revert(changes.single), isFalse);
    });
  });

  group('revertRangeMappings (diffEditorWidget.ts revertRangeMappings)', () {
    test('reverts the selected inner changes', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'abcdef',
        modifiedText: 'abXef',
      );
      final MonacoDiffEditor diff = d.diff;
      final List<RangeMapping> inner = diff
          .getDiffComputationResult()!
          .changes2
          .single
          .innerChanges!;
      expect(diff.revertRangeMappings(inner), isTrue);
      expect(diff.modifiedController.value, 'abcdef');
    });

    test('an empty selection list is a no-op', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc',
        modifiedText: 'a\nB\nc',
      );
      final MonacoDiffEditor diff = d.diff;
      expect(diff.revertRangeMappings(const <RangeMapping>[]), isFalse);
      expect(diff.modifiedController.value, 'a\nB\nc');
    });
  });

  group('revertFocusedRangeMappings (diffEditorWidget.ts)', () {
    test('reverts the hunk under the modified cursor', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc\nd\ne',
        modifiedText: 'a\nB\nc\nd\nE',
      );
      final MonacoDiffEditor diff = d.diff;
      diff.modifiedController.setSelections(<Selection>[
        Selection.collapsed(Position(2, 1)),
      ]);
      expect(diff.revertFocusedRangeMappings(), isTrue);
      expect(diff.modifiedController.value, 'a\nb\nc\nd\nE');
    });

    test('the upstream hasTextFocus precondition is honoured', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc\nd\ne',
        modifiedText: 'a\nB\nc\nd\nE',
      );
      final MonacoDiffEditor diff = d.diff;
      diff.modifiedController.setSelections(<Selection>[
        Selection.collapsed(Position(2, 1)),
      ]);
      expect(diff.revertFocusedRangeMappings(hasTextFocus: false), isFalse);
      expect(diff.modifiedController.value, 'a\nB\nc\nd\nE');
    });

    test('a multi-line selection reverts every intersected hunk', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc\nd\ne',
        modifiedText: 'a\nB\nc\nd\nE',
      );
      final MonacoDiffEditor diff = d.diff;
      diff.modifiedController.setSelections(<Selection>[Selection(1, 1, 5, 1)]);
      expect(diff.revertFocusedRangeMappings(), isTrue);
      expect(diff.modifiedController.value, 'a\nb\nc\nd\ne');
    });

    test('a cursor outside every hunk changes nothing', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc\nd\ne\nf',
        modifiedText: 'a\nB\nc\nd\nE\nf',
      );
      final MonacoDiffEditor diff = d.diff;
      diff.modifiedController.setSelections(<Selection>[
        Selection.collapsed(Position(4, 1)),
      ]);
      expect(diff.revertFocusedRangeMappings(), isFalse);
      expect(diff.modifiedController.value, 'a\nB\nc\nd\nE\nf');
    });

    test('a cursor on the first unchanged line after a hunk reverts it '
        '(upstream inclusive LineRange.intersect)', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'a\nb\nc\nd\ne',
        modifiedText: 'a\nB\nc\nd\nE',
      );
      final MonacoDiffEditor diff = d.diff;
      // `LineRange.fromRange(Range(3,1,3,1))` = `[3, 3)`, which upstream's
      // `intersect` still matches against the `[2, 3)` hunk.
      diff.modifiedController.setSelections(<Selection>[
        Selection.collapsed(Position(3, 1)),
      ]);
      expect(diff.revertFocusedRangeMappings(), isTrue);
      expect(diff.modifiedController.value, 'a\nb\nc\nd\nE');
    });
  });

  group('diffEditor.revert command (commands.ts RevertHunkOrSelection)', () {
    test('the command id is the upstream one', () {
      expect(revertCommandId, 'diffEditor.revert');
    });

    test('the toolbar context path reverts the hunk\'s inner changes', () {
      final ({Monaco monaco, MonacoDiffEditor diff}) d = _diff(
        originalText: 'abcdef',
        modifiedText: 'abXef',
      );
      final MonacoDiffEditor diff = d.diff;
      final DetailedLineRangeMapping mapping = diff
          .getDiffComputationResult()!
          .changes2
          .single;
      // `runViaToolbarContext` → `revertRangeMappings(arg.mapping.innerChanges)`.
      expect(diff.revertRangeMappings(mapping.innerChanges!), isTrue);
      expect(diff.modifiedController.value, 'abcdef');
    });
  });
}
