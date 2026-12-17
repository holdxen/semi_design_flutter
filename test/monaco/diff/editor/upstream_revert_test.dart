// The diff editor's revert chain, derived from upstream `bfbf12b35b9`:
//
//   * `diffEditorWidget.ts` `revert(diff)`:
//     `[{ range: diff.modified.toExclusiveRange(),
//         text: original.getValueInRange(diff.original.toExclusiveRange()) }]`;
//   * `revertRangeMappings(diffs)`: `[{ range: c.modifiedRange,
//     text: original.getValueInRange(c.originalRange) }]` per inner mapping;
//   * `revertFocusedRangeMappings()`: mappings whose `modified` line range
//     intersects `LineRange.fromRange(modifiedEditor.getSelection())` (the
//     inclusive-end `LineRange.intersect`, so a collapsed cursor inside a hunk
//     still selects it);
//   * `features/revertButtonsFeature.ts` `_selectedDiffs` / hunk-button filter
//     and `gutterFeature.ts` `_currentDiff` (see `diff_revert_feature.dart`).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_revert.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_revert_feature.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_text.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('diffTextInRange (model.getValueInRange)', () {
    test('single-line slice', () {
      expect(diffTextInRange(<String>['abc', 'def'], Range(1, 2, 1, 4)), 'bc');
    });

    test('multi-line range joins with \\n', () {
      // The range end column is exclusive, so `(3, 2)` covers only the first
      // character of the last line.
      expect(
        diffTextInRange(<String>['abc', 'def', 'ghi'], Range(1, 2, 3, 2)),
        'bc\ndef\ng',
      );
    });

    test('empty range', () {
      expect(diffTextInRange(<String>['abc'], Range(1, 2, 1, 2)), '');
    });

    test('columns clamp to the line max column', () {
      expect(diffTextInRange(<String>['abc'], Range(1, 1, 1, 99)), 'abc');
      // `validateRange`: an end position past the last line clamps to the last
      // line's max column, so `LineRange.toExclusiveRange()`'s `(3, 1)` selects
      // the full two-line document.
      expect(
        diffTextInRange(<String>['abc', 'def'], Range(1, 1, 3, 1)),
        'abc\ndef',
      );
    });
  });

  group('revertEditForMapping (revert(diff))', () {
    test('replacement hunk replaces the modified range with original text', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'B', 'c'],
      );
      final DiffRevertEdit edit = revertEditForMapping(
        model.changes.single,
        model.originalSource,
      );
      expect(edit.range, Range(2, 1, 3, 1));
      expect(edit.text, 'b\n');
      expect(
        applyDiffRevertEditsToText('a\nB\nc', <DiffRevertEdit>[edit]),
        'a\nb\nc',
      );
    });

    test('insertion hunk deletes the inserted modified range', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'c'],
        modifiedLines: <String>['a', 'b', 'c'],
      );
      final DetailedLineRangeMapping mapping = model.changes.single;
      expect(mapping.original.isEmpty, isTrue);
      final DiffRevertEdit edit = revertEditForMapping(
        mapping,
        model.originalSource,
      );
      expect(edit.range, Range(2, 1, 3, 1));
      expect(edit.text, '');
      expect(
        applyDiffRevertEditsToText('a\nb\nc', <DiffRevertEdit>[edit]),
        'a\nc',
      );
    });

    test('deletion hunk inserts the deleted original text', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'c'],
      );
      final DetailedLineRangeMapping mapping = model.changes.single;
      expect(mapping.modified.isEmpty, isTrue);
      final DiffRevertEdit edit = revertEditForMapping(
        mapping,
        model.originalSource,
      );
      expect(edit.range, Range(2, 1, 2, 1));
      expect(edit.text, 'b\n');
      expect(
        applyDiffRevertEditsToText('a\nc', <DiffRevertEdit>[edit]),
        'a\nb\nc',
      );
    });
  });

  group('revertEditsForRangeMappings (revertRangeMappings)', () {
    test('one edit per inner change', () {
      final DiffModel model = DiffModel.compute(
        originalLines: <String>['abcdef'],
        modifiedLines: <String>['abXef'],
      );
      final List<DiffRevertEdit> edits = revertEditsForRangeMappings(
        model.changes.single.innerChanges!,
        model.originalSource,
      );
      expect(edits, hasLength(1));
      expect(edits.single.range, Range(1, 3, 1, 4));
      expect(edits.single.text, 'cd');
      expect(applyDiffRevertEditsToText('abXef', edits), 'abcdef');
    });

    test('multiple range mappings are applied as one batch', () {
      final List<DiffRevertEdit> edits = revertEditsForRangeMappings(
        <RangeMapping>[
          RangeMapping(Range(1, 2, 1, 3), Range(1, 2, 1, 3)),
          RangeMapping(Range(2, 4, 2, 5), Range(2, 4, 2, 5)),
        ],
        <String>['abcd', 'wxyz'],
      );
      expect(applyDiffRevertEditsToText('aXcd\nwxyZ', edits), 'abcd\nwxyz');
    });
  });

  group('revertEditsForFocusedRangeMappings (revertFocusedRangeMappings)', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', 'b', 'c', 'd', 'e'],
      modifiedLines: <String>['a', 'B', 'c', 'd', 'E'],
    );

    test('finds hunks in the diff', () {
      expect(model.changes, hasLength(2));
    });

    test('a collapsed cursor inside a hunk reverts that hunk only', () {
      final List<DiffRevertEdit> edits = revertEditsForFocusedRangeMappings(
        mappings: model.changes,
        originalLines: model.originalSource,
        selectionRange: Range(2, 1, 2, 1),
      );
      expect(edits, hasLength(1));
      expect(
        applyDiffRevertEditsToText('a\nB\nc\nd\nE', edits),
        'a\nb\nc\nd\nE',
      );
    });

    test('a multi-line selection reverts every intersected hunk', () {
      final List<DiffRevertEdit> edits = revertEditsForFocusedRangeMappings(
        mappings: model.changes,
        originalLines: model.originalSource,
        selectionRange: Range(1, 1, 5, 1),
      );
      expect(edits, hasLength(2));
      expect(
        applyDiffRevertEditsToText('a\nB\nc\nd\nE', edits),
        'a\nb\nc\nd\ne',
      );
    });

    test('a cursor at the interactive end boundary still intersects the hunk above', () {
      // Upstream `LineRange.intersect` accepts `start <= endLineNumberExclusive`,
      // and `LineRange.fromRange` of a collapsed cursor turns it into an empty
      // `[3, 3)` range: a cursor on line 3 therefore still intersects the hunk
      // `[2, 3)` above it. This is upstream's inclusive-end behaviour, mirrored
      // here (a cursor on unchanged line 3 reverts that hunk).
      final List<DiffRevertEdit> edits = revertEditsForFocusedRangeMappings(
        mappings: model.changes,
        originalLines: model.originalSource,
        selectionRange: Range(3, 1, 3, 1),
      );
      expect(edits, hasLength(1));
      expect(
        applyDiffRevertEditsToText('a\nB\nc\nd\nE', edits),
        'a\nb\nc\nd\nE',
      );
    });

    test(
      'a cursor on an unchanged line inside the document reverts nothing',
      () {
        final DiffModel wide = DiffModel.compute(
          originalLines: <String>['a', 'b', 'c', 'd', 'e', 'f'],
          modifiedLines: <String>['a', 'B', 'c', 'd', 'E', 'f'],
        );
        // The hunks are `[2, 3)` and `[5, 6)`. Line 4 is neither the boundary of a
        // hunk above nor inside one, so no hunk intersects the `[4, 4)` cursor
        // range.
        final List<DiffRevertEdit> edits = revertEditsForFocusedRangeMappings(
          mappings: wide.changes,
          originalLines: wide.originalSource,
          selectionRange: Range(4, 1, 4, 1),
        );
        expect(edits, isEmpty);
      },
    );

    test('the selection end line is inclusive (LineRange.fromRange)', () {
      // A selection that starts on the last line of the second hunk: upstream
      // `LineRange.fromRange` keeps `endLineNumberExclusive = endLineNumber`, and
      // `intersect` accepts `start <= endLineNumberExclusive`.
      final List<DiffRevertEdit> edits = revertEditsForFocusedRangeMappings(
        mappings: model.changes,
        originalLines: model.originalSource,
        selectionRange: Range(5, 1, 5, 1),
      );
      expect(edits, hasLength(1));
      expect(
        applyDiffRevertEditsToText('a\nB\nc\nd\nE', edits),
        'a\nB\nc\nd\ne',
      );
    });
  });

  group('diff_revert_feature (revertButtonsFeature / gutterFeature)', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>['a', 'b', 'c', 'd'],
      modifiedLines: <String>['a', 'B', 'c', 'D'],
    );

    test('selected diffs filter inner changes by selection intersection', () {
      final List<DiffSelectedHunk> selected = computeSelectedDiffHunks(
        mappings: model.changes,
        selections: <Range>[Range(2, 1, 2, 2)],
      );
      expect(selected, hasLength(1));
      expect(selected.single.mapping, model.changes.first);
      expect(selected.single.rangeMappings, hasLength(1));
    });

    test('empty selections select nothing (upstream early return)', () {
      expect(
        computeSelectedDiffHunks(
          mappings: model.changes,
          selections: <Range>[Range(2, 1, 2, 1)],
        ),
        isEmpty,
      );
    });

    test('hunk buttons require a non-empty modified range and inner changes', () {
      final List<DetailedLineRangeMapping> hunks = revertHunkMappings(
        mappings: model.changes,
        selectedDiffs: const <DiffSelectedHunk>[],
      );
      expect(hunks, hasLength(2));
      for (final DetailedLineRangeMapping mapping in hunks) {
        expect(mapping.modified.isEmpty, isFalse);
        expect(mapping.innerChanges, isNotNull);
      }

      // A pure deletion (empty modified range) gets no revert button; upstream
      // renders the deleted-code view zone instead.
      final DiffModel deletion = DiffModel.compute(
        originalLines: <String>['a', 'b', 'c'],
        modifiedLines: <String>['a', 'c'],
      );
      expect(
        revertHunkMappings(
          mappings: deletion.changes,
          selectedDiffs: const <DiffSelectedHunk>[],
        ),
        isEmpty,
      );
    });

    test('selected mappings are excluded from the hunk buttons', () {
      final List<DiffSelectedHunk> selected = computeSelectedDiffHunks(
        mappings: model.changes,
        selections: <Range>[Range(2, 1, 2, 2)],
      );
      final List<DetailedLineRangeMapping> hunks = revertHunkMappings(
        mappings: model.changes,
        selectedDiffs: selected,
      );
      expect(hunks, hasLength(1));
      expect(hunks.single, model.changes.last);
    });

    test('mappingAtModifiedLine finds the hunk under the cursor', () {
      expect(
        mappingAtModifiedLine(mappings: model.changes, modifiedLineNumber: 2),
        model.changes.first,
      );
      expect(
        mappingAtModifiedLine(mappings: model.changes, modifiedLineNumber: 4),
        model.changes.last,
      );
      expect(
        mappingAtModifiedLine(mappings: model.changes, modifiedLineNumber: 3),
        isNull,
      );
    });
  });
}
