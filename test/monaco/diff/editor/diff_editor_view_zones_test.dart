// Upstream-derived tests for the side-by-side editor-space projection
// (`lib/src/monaco/diff/editor/diff_editor_view_zones.dart`).
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `components/diffEditorViewZones/diffEditorViewZones.ts` side-by-side
//     alignment zones:
//
//     ```ts
//     const delta = a.modifiedHeightInPx - a.originalHeightInPx;
//     if (delta > 0) {
//       origViewZones.push({ afterLineNumber: a.originalRange.endLineNumberExclusive - 1,
//                            domNode: createFakeLinesDiv(), heightInPx: delta,
//                            showInHiddenAreas: true, suppressMouseDown: true });
//     } else {
//       modViewZones.push({ afterLineNumber: a.modifiedRange.endLineNumberExclusive - 1,
//                           domNode: createFakeLinesDiv(), heightInPx: -delta, ... });
//     }
//     ```
//
//     with `createFakeLinesDiv()` a `diagonal-fill` div (`style.css:445`);
//   * `components/diffEditorDecorations.ts`: model-space `line-delete` /
//     `line-insert` decorations, `char-delete` / `char-insert` inner-change
//     decorations and the `diff-range-empty` variant for empty ranges;
//   * `features/hideUnchangedRegionsFeature.ts`:
//     `setHiddenAreas(getHiddenOriginalRange/getHiddenModifiedRange)` and
//     `new PlaceholderViewZone(d, compactControl ? 40 : 24)` band zones (`12` for
//     the compact overlay);
//   * `diffEditorViewModel.ts` `UnchangedRegion.getHiddenModifiedRange` semantics.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_moved_blocks.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_unchanged_runs.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/diff/line_range.dart';

const double _lineHeight = 20;
final SemiDiffTheme _theme = SemiDiffTheme.light;

DiffModel _model(List<String> original, List<String> modified) =>
    DiffModel.compute(originalLines: original, modifiedLines: modified);

List<String> _lines(int count, {int? changedAt}) => <String>[
  for (int i = 1; i <= count; i++)
    i == changedAt ? 'line $i changed' : 'line $i',
];

void main() {
  group('alignment view zones (diffEditorViewZones.ts)', () {
    test('a pure insertion pads the original pane after the line above it', () {
      final DiffModel model = _model(
        <String>['x', 'y'],
        <String>['x', 'n', 'y'],
      );
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.original.spacers, hasLength(1));
      final DiffSpacerZone spacer = projections.original.spacers.single;
      // The original range is empty at line 2 -> endLineNumberExclusive - 1 == 1.
      expect(spacer.afterModelLine, 1);
      expect(spacer.heightPx, _lineHeight);
      expect(projections.modified.spacers, isEmpty);
      // The insertion is decorated and signed on the modified pane only.
      expect(projections.modified.signLines, <int>{2});
      expect(projections.original.signLines, isEmpty);
      expect(projections.original.decorations, isEmpty);
    });

    test('a pure deletion pads the modified pane', () {
      final DiffModel model = _model(
        <String>['x', 'n', 'y'],
        <String>['x', 'y'],
      );
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.modified.spacers, hasLength(1));
      expect(projections.modified.spacers.single.afterModelLine, 1);
      expect(projections.modified.spacers.single.heightPx, _lineHeight);
      expect(projections.original.spacers, isEmpty);
      expect(projections.original.signLines, <int>{2});
      expect(projections.modified.signLines, isEmpty);
    });

    test('an insertion above line 1 anchors the spacer at line 0', () {
      final DiffModel model = _model(<String>['b'], <String>['a', 'b']);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.original.spacers.single.afterModelLine, 0);
    });

    test('equal line counts need no spacer', () {
      final DiffModel model = _model(<String>['a'], <String>['b']);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.original.spacers, isEmpty);
      expect(projections.modified.spacers, isEmpty);
      expect(projections.original.decorations, isNotEmpty);
      expect(projections.modified.decorations, isNotEmpty);
    });

    test('a 2:1 replacement pads the modified pane by one line', () {
      final DiffModel model = _model(
        <String>['keep', 'x', 'y', 'keep2'],
        <String>['keep', 'xy', 'keep2'],
      );
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.modified.spacers, hasLength(1));
      expect(projections.modified.spacers.single.afterModelLine, 2);
      expect(projections.modified.spacers.single.heightPx, _lineHeight);
      expect(projections.original.spacers, isEmpty);
    });
  });

  group('model-space decorations (diffEditorDecorations.ts)', () {
    test('line and char decorations use model coordinates', () {
      final DiffModel model = _model(<String>['foo'], <String>['foobar']);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      final EditorDecoration originalLine = projections.original.decorations
          .firstWhere(
            (EditorDecoration d) => d.kind == EditorDecorationKind.line,
          );
      expect(originalLine.range.startLineNumber, 1);
      expect(originalLine.range.endLineNumber, 1);
      expect(originalLine.color, _theme.removedLine);
      final EditorDecoration modifiedLine = projections.modified.decorations
          .firstWhere(
            (EditorDecoration d) => d.kind == EditorDecorationKind.line,
          );
      expect(modifiedLine.color, _theme.insertedLine);
      final EditorDecoration inlineInsert = projections.modified.decorations
          .firstWhere(
            (EditorDecoration d) => d.kind == EditorDecorationKind.inline,
          );
      expect(inlineInsert.range.startLineNumber, 1);
      expect(inlineInsert.range.startColumn, 4);
      expect(inlineInsert.range.endColumn, 7);
    });

    test('an empty inner range gets the range-empty marker by default', () {
      final DiffModel model = _model(<String>['foo'], <String>['foobar']);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
      );
      final anchors = projections.original.decorations
          .where((EditorDecoration d) => d.kind == EditorDecorationKind.anchor)
          .toList();
      expect(anchors, hasLength(1));
      expect(anchors.single.range.startLineNumber, 1);
      expect(anchors.single.range.startColumn, 4);
      expect(anchors.single.range.isEmptyRange(), isTrue);
      expect(anchors.single.color, _theme.removedText);

      final hidden = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        showEmptyDecorations: false,
      );
      expect(
        hidden.original.decorations.where(
          (EditorDecoration d) => d.kind == EditorDecorationKind.anchor,
        ),
        isEmpty,
      );
    });
  });

  group('hidden areas and band zones (hideUnchangedRegionsFeature.ts)', () {
    DiffModel collapsedFixture() =>
        _model(_lines(40), _lines(40, changedAt: 40));

    ({DiffEditorProjection original, DiffEditorProjection modified}) buildFor({
      Set<int> expanded = const <int>{},
      Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
      bool persistentCollapseControl = false,
      bool compactMode = false,
    }) => buildDiffEditorSideProjections(
      model: collapsedFixture(),
      theme: _theme,
      lineHeight: _lineHeight,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
      expanded: expanded,
      revealed: revealed,
      persistentCollapseControl: persistentCollapseControl,
      compactMode: compactMode,
    );

    test('collapsing hides the run on both sides and adds one band zone', () {
      final projections = buildFor();
      // The run touches the document start and keeps 3 context lines before the
      // change on line 40: hidden lines 1..36.
      expect(projections.original.hiddenRanges, <LineRange>[LineRange(1, 37)]);
      expect(projections.modified.hiddenRanges, <LineRange>[LineRange(1, 37)]);
      expect(projections.original.bands, hasLength(1));
      expect(projections.modified.bands, hasLength(1));
      final DiffBandZone band = projections.original.bands.single;
      expect(band.afterModelLine, 0);
      expect(band.heightPx, diffCollapsedBandHeight);
      expect(band.band.hiddenLineCount, 36);
      expect(band.band.hiddenModifiedRange, LineRange(1, 37));
      expect(
        projections.modified.bands.single.heightPx,
        diffCollapsedBandHeight,
      );
    });

    test('partial reveal shrinks the hidden range and moves the band', () {
      final int runId = computeDiffUnchangedRuns(
        collapsedFixture().rows,
        contextLineCount: 3,
        minimumLineCount: 3,
      ).single.id;
      final projections = buildFor(
        revealed: <int, DiffCollapseReveal>{
          runId: const DiffCollapseReveal(top: 5),
        },
      );
      expect(projections.original.hiddenRanges, <LineRange>[LineRange(6, 37)]);
      expect(projections.original.bands.single.afterModelLine, 5);
      expect(projections.original.bands.single.band.revealedTop, 5);
      expect(projections.original.bands.single.band.hiddenLineCount, 31);
    });

    test('expanded runs drop the band in the default variant', () {
      final int runId = computeDiffUnchangedRuns(
        collapsedFixture().rows,
        contextLineCount: 3,
        minimumLineCount: 3,
      ).single.id;
      final projections = buildFor(expanded: <int>{runId});
      expect(projections.original.hiddenRanges, isEmpty);
      expect(projections.original.bands, isEmpty);
      expect(projections.modified.bands, isEmpty);
    });

    test('the compactControl variant keeps a 40px disclosure band', () {
      final int runId = computeDiffUnchangedRuns(
        collapsedFixture().rows,
        contextLineCount: 3,
        minimumLineCount: 3,
      ).single.id;
      final projections = buildFor(
        expanded: <int>{runId},
        persistentCollapseControl: true,
      );
      expect(projections.original.hiddenRanges, isEmpty);
      expect(
        projections.original.bands.single.heightPx,
        diffCollapsedControlBandHeight,
      );
      expect(projections.original.bands.single.afterModelLine, 0);
      expect(projections.original.bands.single.band.fullyRevealed, isTrue);
    });

    test('compact mode only puts overlays on inner unchanged regions', () {
      // Changes at lines 10 and 30 leave three regions, all hidden.
      final DiffModel model = _model(_lines(40), <String>[
        for (int i = 1; i <= 40; i++)
          (i == 10 || i == 30) ? 'line $i changed' : 'line $i',
      ]);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
        compactMode: true,
      );
      expect(projections.original.bands, hasLength(1));
      expect(
        projections.original.bands.single.heightPx,
        diffCompactOverlayHeight,
      );
      expect(projections.original.bands.single.band.compact, isTrue);
      expect(projections.original.hiddenRanges, <LineRange>[
        LineRange(1, 7), LineRange(14, 27), LineRange(34, 41),
      ]);
      expect(projections.modified.hiddenRanges, projections.original.hiddenRanges);
      final disclosure = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        hideUnchangedRegions: true,
        contextLineCount: 3,
        minimumLineCount: 3,
        compactMode: true,
        persistentCollapseControl: true,
      );
      expect(disclosure.modified.bands, hasLength(3));
      expect(disclosure.modified.bands.map((band) => band.heightPx),
          everyElement(diffCollapsedControlBandHeight));
    });
  });

  // ---------------------------------------------------------------------------
  // `movedBlocksLinesFeature.ts` placeholders + `diffEditorDecorations.ts` moved
  // branch. The full upstream derivations live in
  // `diff_moved_blocks_test.dart`; here only the projection wiring is checked.
  // ---------------------------------------------------------------------------

  group('moved blocks (movedBlocksLinesFeature.ts / diffEditorDecorations.ts)', () {
    test('a moved block yields one zone + one decoration per side', () {
      final MovedText move = MovedText(
        LineRangeMapping(LineRange(3, 6), LineRange(20, 23)),
        const <DetailedLineRangeMapping>[],
      );
      final projections = buildDiffEditorSideProjections(
        model: _model(<String>['a', 'b', 'c'], <String>['a', 'b', 'c']),
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: <MovedBlockPlaceholder>[
          MovedBlockPlaceholder(
            move: move,
            originalAfterModelLine: 2,
            modifiedAfterModelLine: 19,
          ),
        ],
      );
      // `new PlaceholderViewZone(startLineNumber - 1, 18)` per side.
      final DiffMovedBlockZone originalZone =
          projections.original.movedBlockZones.single;
      final DiffMovedBlockZone modifiedZone =
          projections.modified.movedBlockZones.single;
      expect(originalZone.afterModelLine, 2);
      expect(modifiedZone.afterModelLine, 19);
      expect(originalZone.heightPx, 18);
      expect(modifiedZone.heightPx, 18);
      expect(originalZone.text, 'Code moved to line 20-22');
      expect(modifiedZone.text, 'Code moved from line 3-5');
      // `blockClassName: 'movedOriginal'/'movedModified'`.
      expect(
        projections.original.movedBlockDecorations.single.range.startLineNumber,
        3,
      );
      expect(
        projections.modified.movedBlockDecorations.single.range.startLineNumber,
        20,
      );
    });

    test('no placeholders -> no moved zones or decorations', () {
      final projections = buildDiffEditorSideProjections(
        model: _model(<String>['a'], <String>['b']),
        theme: _theme,
        lineHeight: _lineHeight,
      );
      expect(projections.original.movedBlockZones, isEmpty);
      expect(projections.modified.movedBlockZones, isEmpty);
      expect(projections.original.movedBlockDecorations, isEmpty);
      expect(projections.modified.movedBlockDecorations, isEmpty);
    });
  });
}
