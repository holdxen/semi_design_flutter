// Upstream-derived tests for the **compare alignment padding**: while a moved
// block is selected for comparison, both panes are realigned so the compared
// segments start at the same viewport offset.
//
// Upstream: VS Code `bfbf12b35b9` (1.148.0)
// `src/vs/editor/browser/widget/diffEditor/components/diffEditorViewZones/diffEditorViewZones.ts`
//   * the top-offset sync (lines 425-454):
//
//     ```ts
//     const m = this._diffModel.read(reader)?.movedTextToCompare.read(reader);
//     let deltaOrigToMod = 0;
//     if (m) {
//       const trueTopOriginal = this._editors.original.getTopForLineNumber(m.lineRangeMapping.original.startLineNumber, true) - this._originalTopPadding.read(undefined);
//       const trueTopModified = this._editors.modified.getTopForLineNumber(m.lineRangeMapping.modified.startLineNumber, true) - this._modifiedTopPadding.read(undefined);
//       deltaOrigToMod = trueTopModified - trueTopOriginal;
//     }
//     if (deltaOrigToMod > 0) { modifiedTopPadding = 0; originalTopPadding = deltaOrigToMod; }
//     else if (deltaOrigToMod < 0) { modifiedTopPadding = -deltaOrigToMod; originalTopPadding = 0; }
//     else { both 0 }
//     ```
//   * the padding zones those observables feed (lines 145-164):
//
//     ```ts
//     if (modifiedTopPaddingVal > 0) modViewZones.push({ afterLineNumber: 0, domNode: document.createElement('div'), heightInPx: modifiedTopPaddingVal, showInHiddenAreas: true, suppressMouseDown: true });
//     if (originalTopPaddingVal > 0) origViewZones.push({ afterLineNumber: 0, domNode: document.createElement('div'), heightInPx: originalTopPaddingVal, showInHiddenAreas: true, suppressMouseDown: true });
//     ```
//   * the alignment identity the sync maintains (line 396):
//     `origExtraHeight + origOffset - origScrollTop = modExtraHeight + modOffset - modScrollTop`;
//   * the `showMoves` gate: `diffEditorOptions.ts` derives
//     `showMoves = experimental.showMoves && renderSideBySide`, and a compare
//     selection is only ever created by the `Compare` action of a moved block's
//     `MovedBlockOverlayWidget`, which only exists while moves are shown.
//
// Dart target: `lib/src/monaco/diff/editor/diff_moved_blocks.dart`
// (`compareAlignmentPadding`, `compareAlignmentStart`),
// `diff_editor_view_zones.dart` (`DiffEditorProjection.topPadding`,
// `buildDiffEditorSideProjections`, `diffLineTopIncludingZones`) and
// `diff_editor_pane.dart` (the `afterLineNumber: 0` zone).
//
// Documented deviations (also recorded in `diff_moved_blocks.dart` /
// `diff_editor_view_zones.dart`):
//  * upstream cancels the visual cost of its padding by shifting its own
//    `_originalScrollOffset` / `_modifiedScrollOffset` (lines 449-453), which
//    only exist because its two inner editors scroll independently. The port's
//    panes share one `EditorScrollState`: the alignment then holds at *every*
//    shared scroll position (a constant per-side shift), so there is no offset
//    bookkeeping — and the inserted padding is capped at `viewportHeight -
//    lineHeight` so the padded pane never becomes pure blank space.
//  * upstream appends a bare `document.createElement('div')` inside the padding
//    zone; the port reserves the same zone height with an empty builder
//    (`SizedBox.shrink`). No `diagonal-fill` hatch, exactly like upstream
//    (unlike the alignment spacers, which use `createFakeLinesDiv`).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_moved_blocks.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/semi_diff_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';

const double _lineHeight = 20;
final SemiDiffTheme _theme = SemiDiffTheme.light;

/// The same corpus as `diff_moved_blocks_compare_test.dart`: `function a`
/// sits above `function b` in the original and below it in the modified text, so
/// `computeMoves` reports original `[1,4)` -> modified `[7,10)`.
const String _movedOriginal =
    'function a() {\n  return 1;\n}\n\n\n\nfunction b() {\n  return 2;\n}';
const String _movedModified =
    '\n\n\nfunction b() {\n  return 2;\n}\nfunction a() {\n  return 1;\n}';

MovedText _move(LineRange original, LineRange modified) => MovedText(
  LineRangeMapping(original, modified),
  const <DetailedLineRangeMapping>[],
);

MovedText _comparison({LineRange? original, LineRange? modified}) =>
    _move(original ?? LineRange(1, 2), modified ?? LineRange(2, 3));

DiffModel _model() => DiffModel.compute(
  originalLines: _movedOriginal.split('\n'),
  modifiedLines: _movedModified.split('\n'),
  // `diffEditorOptions.ts` `showMoves = experimental.showMoves &&
  // renderSideBySide` feeds `computeMoves`.
  computeMoves: true,
);

/// `compareAlignmentPadding` with constant document tops, so the expected values
/// below are the upstream formula written out by hand.
({double originalTopPadding, double modifiedTopPadding}) _padding({
  required double originalTop,
  required double modifiedTop,
  double lineHeight = _lineHeight,
  double viewportHeight = 0,
  MovedText? compare,
}) => compareAlignmentPadding(
  compare: compare ?? _comparison(),
  originalLineTop: (int lineNumber) => originalTop,
  modifiedLineTop: (int lineNumber) => modifiedTop,
  lineHeight: lineHeight,
  viewportHeight: viewportHeight,
);

void main() {
  // ---------------------------------------------------------------------------
  // `compareAlignmentPadding` (`diffEditorViewZones.ts:425-454`)
  // ---------------------------------------------------------------------------
  group('compareAlignmentPadding (diffEditorViewZones.ts:425)', () {
    test('no compare selection means no padding', () {
      // `const m = ...?.movedTextToCompare.read(reader); let deltaOrigToMod = 0;
      // if (m) { ... }` — both paddings stay 0 without a compare selection.
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          compareAlignmentPadding(
            compare: null,
            originalLineTop: (int lineNumber) => 0,
            modifiedLineTop: (int lineNumber) => 600,
            lineHeight: _lineHeight,
            viewportHeight: 0,
          );
      expect(padding.originalTopPadding, 0);
      expect(padding.modifiedTopPadding, 0);
    });

    test('equal document tops need no padding', () {
      // The upstream `else` branch: `deltaOrigToMod === 0` sets both paddings to 0.
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: 40, modifiedTop: 40);
      expect(padding.originalTopPadding, 0);
      expect(padding.modifiedTopPadding, 0);
    });

    test(
      'a lower modified segment pads the original pane by the difference',
      () {
        // `deltaOrigToMod > 0` -> `_modifiedTopPadding = 0`,
        // `_originalTopPadding = deltaOrigToMod`.
        // A single-line compare whose modified line starts three rows lower:
        // 3 * lineHeight = 60.
        final ({double originalTopPadding, double modifiedTopPadding}) padding =
            _padding(originalTop: 0, modifiedTop: 3 * _lineHeight);
        expect(padding.originalTopPadding, 60);
        expect(padding.modifiedTopPadding, 0);
        // Only one side is ever padded (upstream's if/else-if, never both).
      },
    );

    test(
      'a lower original segment pads the modified pane by the difference',
      () {
        // `deltaOrigToMod < 0` -> `_modifiedTopPadding = -deltaOrigToMod`,
        // `_originalTopPadding = 0`.
        final ({double originalTopPadding, double modifiedTopPadding}) padding =
            _padding(originalTop: 4 * _lineHeight, modifiedTop: _lineHeight);
        expect(padding.originalTopPadding, 0);
        expect(padding.modifiedTopPadding, 3 * _lineHeight);
      },
    );

    test('multi-row segments keep the exact row difference', () {
      // Both compared ranges span three rows; the modified one starts 5 rows
      // lower (its segment also has a moved-block placeholder above it on the
      // original side is irrelevant — the tops are the *start* line tops).
      final MovedText compare = _comparison(
        original: LineRange(2, 5),
        modified: LineRange(7, 10),
      );
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(
            originalTop: _lineHeight,
            modifiedTop: 6 * _lineHeight,
            compare: compare,
          );
      expect(padding.originalTopPadding, 5 * _lineHeight);
      expect(padding.modifiedTopPadding, 0);
    });

    test('view-zone offsets are part of the delta', () {
      // `getTopForLineNumber(line, true)` includes every view zone above the
      // line; the port's tops therefore carry the 18 px moved-block placeholder
      // (`PlaceholderViewZone(startLineNumber - 1, 18)`). Expected padding =
      // (6 rows + 18 px placeholder) - (18 px placeholder) = 6 rows.
      final double originalTop = movedBlockZoneHeight; // 18
      final double modifiedTop = 6 * _lineHeight + movedBlockZoneHeight; // 138
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: originalTop, modifiedTop: modifiedTop);
      expect(padding.originalTopPadding, 6 * _lineHeight);
      expect(padding.originalTopPadding, modifiedTop - originalTop);
      expect(padding.modifiedTopPadding, 0);
    });

    test('the padding is capped at one viewport less one row', () {
      // Documented deviation: the port's shared scroll cannot move its two
      // editors independently the way upstream's `_originalScrollOffset` /
      // `_modifiedScrollOffset` do, so the padding is capped at
      // `viewportHeight - lineHeight`.
      final double viewportHeight = 400;
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(
            originalTop: 0,
            modifiedTop: 600,
            viewportHeight: viewportHeight,
          );
      expect(padding.originalTopPadding, viewportHeight - _lineHeight); // 380
      expect(padding.modifiedTopPadding, 0);
    });

    test('the cap is inert below one viewport', () {
      // Same cap, but a delta the viewport can hold: exact upstream value.
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(
            originalTop: 0,
            modifiedTop: 5 * _lineHeight,
            viewportHeight: 400,
          );
      expect(padding.originalTopPadding, 5 * _lineHeight);
    });

    test('the cap never applies when the viewport is not measured', () {
      // `viewportHeight <= 0` (first build, no layout yet) keeps the exact
      // upstream value, however far apart the two segments are.
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: 0, modifiedTop: 5000, viewportHeight: 0);
      expect(padding.originalTopPadding, 5000);
    });

    test('the cap applies symmetrically to the modified pane', () {
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: 700, modifiedTop: 0, viewportHeight: 300);
      expect(padding.originalTopPadding, 0);
      expect(padding.modifiedTopPadding, 300 - _lineHeight);
    });

    test('one padding is always zero', () {
      // Upstream's `if / else if / else`: padding is never applied to both sides.
      for (final double delta in <double>[-500, -20, 0, 20, 500]) {
        final ({double originalTopPadding, double modifiedTopPadding}) padding =
            _padding(
              originalTop: 100,
              modifiedTop: 100 + delta,
              viewportHeight: 400,
            );
        expect(
          padding.originalTopPadding == 0 || padding.modifiedTopPadding == 0,
          isTrue,
          reason: 'delta $delta must only pad one side',
        );
      }
    });
  });

  // ---------------------------------------------------------------------------
  // The alignment identity the padding reproduces (`diffEditorViewZones.ts:396`)
  // ---------------------------------------------------------------------------
  group('alignment identity (diffEditorViewZones.ts:396)', () {
    test('both compared segments start at the same document offset', () {
      final MovedText compare = _comparison(
        original: LineRange(1, 4),
        modified: LineRange(7, 10),
      );
      const double originalTop = 18;
      const double modifiedTop = 6 * _lineHeight + 18;
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: originalTop, modifiedTop: modifiedTop);
      expect(
        compareAlignmentStart(
          compare: compare,
          originalSide: true,
          originalLineTop: (_) => originalTop,
          modifiedLineTop: (_) => modifiedTop,
          originalTopPadding: padding.originalTopPadding,
          modifiedTopPadding: padding.modifiedTopPadding,
        ),
        compareAlignmentStart(
          compare: compare,
          originalSide: false,
          originalLineTop: (_) => originalTop,
          modifiedLineTop: (_) => modifiedTop,
          originalTopPadding: padding.originalTopPadding,
          modifiedTopPadding: padding.modifiedTopPadding,
        ),
      );
      // i.e. `original.start + 120 == 18 + 120 == 138 == modified.start`.
      expect(originalTop + padding.originalTopPadding, modifiedTop);
    });

    test('the identity holds the other way round too', () {
      const double originalTop = 5 * _lineHeight;
      const double modifiedTop = _lineHeight;
      final ({double originalTopPadding, double modifiedTopPadding}) padding =
          _padding(originalTop: originalTop, modifiedTop: modifiedTop);
      expect(modifiedTop + padding.modifiedTopPadding, originalTop);
      expect(originalTop + padding.originalTopPadding, originalTop);
    });

    test('already scrolled panes compute the same padding', () {
      // Both editors' `getScrollTop()` shifts every viewport offset by the same
      // amount, so the *document* tops the padding is computed from are
      // scroll-invariant: the same compare selection pads by the same amount at
      // scrollTop 0 and at scrollTop 500, and the aligned offset moves with the
      // scroll (`origExtraHeight + origOffset - origScrollTop`).
      const double originalTop = 40;
      const double modifiedTop = 240;
      final ({double originalTopPadding, double modifiedTopPadding}) atTop =
          _padding(originalTop: originalTop, modifiedTop: modifiedTop);
      final ({double originalTopPadding, double modifiedTopPadding}) scrolled =
          _padding(
            // Same document tops: the scroll cancels in
            // `getTopForLineNumber(...) - getScrollTop()`.
            originalTop: originalTop,
            modifiedTop: modifiedTop,
          );
      expect(scrolled.originalTopPadding, atTop.originalTopPadding);
      expect(scrolled.modifiedTopPadding, atTop.modifiedTopPadding);
      // The document offset the two segments align on is scroll-independent; the
      // *viewport* offset is `alignedOffset - scrollTop`, identical for both panes
      // because they share one scroll state.
      expect(originalTop + atTop.originalTopPadding, modifiedTop);
    });
  });

  // ---------------------------------------------------------------------------
  // The projection the panes consume (the `afterLineNumber: 0` zones)
  // ---------------------------------------------------------------------------
  group('side projections carry the padding', () {
    final DiffModel model = _model();
    final MovedText compare = model.moves.single;
    final List<MovedBlockPlaceholder> placeholders = <MovedBlockPlaceholder>[
      MovedBlockPlaceholder(
        move: compare,
        originalAfterModelLine:
            compare.lineRangeMapping.original.startLineNumber - 1,
        modifiedAfterModelLine:
            compare.lineRangeMapping.modified.startLineNumber - 1,
      ),
    ];

    test('no compare selection means zero padding on both panes', () {
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
      );
      expect(projections.original.movedTextToCompare, isNull);
      expect(projections.original.topPadding, 0);
      expect(projections.modified.topPadding, 0);
    });

    test('the compare selection pads only the higher pane', () {
      // Upstream reads `getTopForLineNumber(start, true)` on both panes:
      //  * original line 1: only the 18 px moved-block placeholder anchored after
      //    line 0 (the original pane's 60 px alignment spacer — the diff is
      //    `[10,10) <-> [7,10)`, a pure insertion on the modified side — sits
      //    after line 9, i.e. *below* the compared segment);
      //  * modified line 7: the 60 px spacer for the pure insertion at modified
      //    line 1 (`(3 - 0) * lineHeight`), six rows above line 7 and the 18 px
      //    placeholder anchored after line 6.
      // `_originalTopPadding = deltaOrigToMod = 198 - 18 = 180`.
      const double modifiedStartTop =
          60 + 6 * _lineHeight + movedBlockZoneHeight;
      const double originalStartTop = movedBlockZoneHeight;
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
      );
      expect(projections.original.movedTextToCompare, same(compare));
      expect(
        projections.original.topPadding,
        modifiedStartTop - originalStartTop,
      );
      expect(projections.modified.topPadding, 0);
    });

    test('the two compared segments share one document offset', () {
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
      );
      expect(
        diffLineTopIncludingZones(
          projections.original,
          compare.lineRangeMapping.original.startLineNumber,
          lineHeight: _lineHeight,
        ),
        diffLineTopIncludingZones(
          projections.modified,
          compare.lineRangeMapping.modified.startLineNumber,
          lineHeight: _lineHeight,
        ),
      );
    });

    test('line tops include the padding (getTopForLineNumber(line, true))', () {
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
      );
      final double padding = projections.original.topPadding;
      // The padding zone is anchored `afterLineNumber: 0`, so it sits above line
      // 1 (whose top therefore is the padding *plus* the moved-block placeholder
      // anchored after line 0) and is part of every later line's top.
      expect(
        diffLineTopIncludingZones(
          projections.original,
          1,
          lineHeight: _lineHeight,
        ),
        padding + movedBlockZoneHeight,
      );
      expect(
        diffLineTopIncludingZones(
          projections.original,
          2,
          lineHeight: _lineHeight,
        ),
        padding + movedBlockZoneHeight + _lineHeight,
      );
      // Line 0 is the position *above* every `afterLineNumber: 0` zone.
      expect(
        diffLineTopIncludingZones(
          projections.original,
          0,
          lineHeight: _lineHeight,
        ),
        0,
      );
      // The unpadded side keeps `getTopForLineNumber(line, true)` as before: the
      // 60 px alignment spacer for the pure insertion at modified line 1.
      expect(
        diffLineTopIncludingZones(
          projections.modified,
          1,
          lineHeight: _lineHeight,
        ),
        3 * _lineHeight,
      );
    });

    test('building without the compare selection clears the padding again', () {
      // The `Compare` action toggles `movedTextToCompare` off (and
      // `exitCompareMove` sets it to `undefined`); the projection then carries no
      // padding, i.e. the round trip is exact.
      final withCompare = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
      );
      expect(withCompare.original.topPadding, 180);
      final cleared = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
      );
      expect(cleared.original.topPadding, 0);
      expect(cleared.modified.topPadding, 0);
      // Decorations went back to the whole-diff branch as well
      // (`diffEditorDecorations.ts` `if (!movedTextToCompare) { ... }`).
      expect(cleared.original.movedTextToCompare, isNull);
    });

    test('showMoves off: no padding even with a compare selection', () {
      // `showMoves = experimental.showMoves && renderSideBySide`; a compare
      // selection can only be created through a moved block's `Compare` action,
      // which only exists while moves are shown, so the padding is gated too.
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
        alignComparedMove: false,
      );
      expect(projections.original.topPadding, 0);
      expect(projections.modified.topPadding, 0);
    });

    test('the viewport height caps the inserted padding', () {
      const double viewportHeight = 300;
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: _lineHeight,
        movedBlocks: placeholders,
        movedTextToCompare: compare,
        viewportHeight: viewportHeight,
      );
      // `180` fits into `300 - 20`, so the cap stays inert here.
      expect(projections.original.topPadding, 180);
    });
  });

  // ---------------------------------------------------------------------------
  // The widget: `SemiDiffEditor` applies / clears the padding
  // ---------------------------------------------------------------------------
  group('SemiDiffEditor compare padding', () {
    testWidgets(
      'the Compare action pads the pane whose segment starts higher',
      (WidgetTester tester) async {
        final DiffMovedBlockCompareHandle handle =
            DiffMovedBlockCompareHandle();
        await _pumpMovedDiff(tester, compareHandle: handle);
        final double lineHeight = _panes(tester).all.first.metrics.lineHeight;
        expect(_panes(tester).original.projection.topPadding, 0);

        await tester.tap(find.text(movedBlockCompareActionLabel).first);
        await tester.pump();
        expect(handle.movedTextToCompare, isNotNull);

        final DiffEditorPane original = _panes(tester).original;
        final DiffEditorPane modified = _panes(tester).modified;
        expect(
          original.projection.topPadding,
          _expectedComparePadding(lineHeight),
        );
        expect(modified.projection.topPadding, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the action toggles the padding off again', (
      WidgetTester tester,
    ) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(find.text(movedBlockCompareActionLabel).first);
      await tester.pump();
      expect(_panes(tester).original.projection.topPadding, greaterThan(0));

      await tester.tap(find.text(movedBlockCompareActionLabel).first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(_panes(tester).original.projection.topPadding, 0);
      expect(_panes(tester).modified.projection.topPadding, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('exitCompareMove zeroes the padding', (
      WidgetTester tester,
    ) async {
      // `diffEditorWidget.ts` `exitCompareMove()`:
      // `model.movedTextToCompare.set(undefined, undefined)`.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(find.text(movedBlockCompareActionLabel).first);
      await tester.pump();
      expect(_panes(tester).original.projection.topPadding, greaterThan(0));

      expect(handle.exitCompareMove(), isTrue);
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(_panes(tester).original.projection.topPadding, 0);
      expect(_panes(tester).modified.projection.topPadding, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the padding is only driven by movedTextToCompare', (
      WidgetTester tester,
    ) async {
      // `activeMovedText = movedTextToCompare ?? _hoveredMovedText ??
      // _activeMovedText` — the cursor's move is the *active* one but never pads:
      // `alignmentsSyncedMovedText` reads `movedTextToCompare` only.
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_movedOriginal));
      modified.setModel(Document.create(_movedModified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      await _pumpMovedDiff(
        tester,
        originalController: original,
        modifiedController: modified,
      );
      // Line 8 is inside the modified moved range 7-9.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(8, 1)),
      ]);
      await tester.pump();
      final DiffEditorPane modifiedPane = _panes(tester).modified;
      expect(modifiedPane.resolveActiveMovedMove?.call(), isNotNull);
      expect(modifiedPane.projection.movedTextToCompare, isNull);
      expect(_panes(tester).original.projection.topPadding, 0);
      expect(modifiedPane.projection.topPadding, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an already scrolled diff pads by the same amount', (
      WidgetTester tester,
    ) async {
      // The padding is computed from document-space line tops
      // (`getTopForLineNumber(line, true)`), so a prior scroll does not change it.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle, scrollState: scroll);
      final double lineHeight = _panes(tester).all.first.metrics.lineHeight;
      final double expected = _expectedComparePadding(lineHeight);
      scroll.setScrollPosition(top: 60);
      await tester.pump();

      // Only the lower Compare action can be on screen after scrolling; the
      // overlay is built for visible zones only.
      final Finder labels = find.text(movedBlockCompareActionLabel);
      expect(labels, findsWidgets);
      await tester.tap(labels.first);
      await tester.pump();
      // Same document-space tops as the unscrolled case: the document offsets
      // `getTopForLineNumber(line, true)` reads do not move with the scroll.
      expect(_panes(tester).original.projection.topPadding, expected);
      expect(_panes(tester).modified.projection.topPadding, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('showMoves off never pads', (WidgetTester tester) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, showMoves: false, compareHandle: handle);
      // No moves are computed (`showMoves: false`), so a compare selection set
      // through the headless handle is dropped by the `movedTextToCompare`
      // re-mapping and no padding exists.
      handle.setMovedTextToCompare(_move(LineRange(1, 4), LineRange(7, 10)));
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      for (final DiffEditorPane pane in _panes(tester).all) {
        expect(pane.projection.topPadding, 0);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the inline layout has no padding', (
      WidgetTester tester,
    ) async {
      // Width 600 < the 900 inline breakpoint: `renderSideBySide` false, the
      // compare selection is dropped by `_scheduleExitCompareMoveForInlineLayout`,
      // and the inline projection carries no compare padding
      // (`showMoves = experimental.showMoves && renderSideBySide`).
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, width: 600, compareHandle: handle);
      expect(find.byType(DiffEditorPane), findsOneWidget);
      final DiffEditorPane inlinePane = tester.widget<DiffEditorPane>(
        find.byType(DiffEditorPane),
      );
      expect(inlinePane.projection.topPadding, 0);
      expect(inlinePane.projection.movedBlockZones, isEmpty);
      expect(find.text(movedBlockCompareActionLabel), findsNothing);
      handle.setMovedTextToCompare(_move(LineRange(1, 4), LineRange(7, 10)));
      await tester.pump();
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });
  });
}

// ---------------------------------------------------------------------------
// Widget helpers
// ---------------------------------------------------------------------------

/// `deltaOrigToMod` for the pumped fixture, written out from upstream's readings:
///
///  * `original.getTopForLineNumber(1, true)` = 18 (the moved-block placeholder
///    anchored after line 0; the original pane's 60 px alignment spacer for the
///    pure insertion `[10,10) <-> [7,10)` sits after line 9, below the segment);
///  * `modified.getTopForLineNumber(7, true)` = 60 (spacer for the pure insertion
///    `[1,4) <-> [1,1)`, `(3 - 0) * lineHeight`) + 6 * lineHeight + 18 (placeholder
///    anchored after line 6).
double _expectedComparePadding(double lineHeight) {
  // `modified.getTopForLineNumber(7, true)`.
  final double modifiedStartTop =
      3 * lineHeight + 6 * lineHeight + movedBlockZoneHeight;
  // `original.getTopForLineNumber(1, true)`.
  final double originalStartTop = movedBlockZoneHeight;
  return modifiedStartTop - originalStartTop;
}

/// Pumps a side-by-side (or, with `width <= 900`, inline) `SemiDiffEditor`.
Future<void> _pumpMovedDiff(
  WidgetTester tester, {
  bool showMoves = true,
  double width = 1200,
  MonacoEditorController? originalController,
  MonacoEditorController? modifiedController,
  DiffMovedBlockCompareHandle? compareHandle,
  EditorScrollState? scrollState,
}) async {
  final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .views
      .first;
  view.physicalSize = Size(width, 800);
  view.devicePixelRatio = 1.0;
  addTearDown(() {
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: width,
        height: 400,
        child: SemiDiffEditor(
          originalText: _movedOriginal,
          modifiedText: _movedModified,
          showMoves: showMoves,
          originalController: originalController,
          modifiedController: modifiedController,
          movedBlockCompareHandle: compareHandle,
          scrollState: scrollState,
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The two panes of a side-by-side diff, by side.
({DiffEditorPane original, DiffEditorPane modified, List<DiffEditorPane> all})
_panes(WidgetTester tester) {
  final List<DiffEditorPane> all = tester
      .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
      .toList();
  return (
    original: all.firstWhere((DiffEditorPane pane) => pane.isOriginal),
    modified: all.firstWhere((DiffEditorPane pane) => !pane.isOriginal),
    all: all,
  );
}
