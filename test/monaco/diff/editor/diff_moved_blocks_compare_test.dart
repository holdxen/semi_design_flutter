// Upstream-derived tests for the moved-block **Compare** action and
// `diffEditor.exitCompareMove`.
//
// Upstream: VS Code `bfbf12b35b9` (1.148.0)
//   * `browser/widget/diffEditor/features/movedBlocksLinesFeature.ts`
//     `MovedBlockOverlayWidget` (the `Compare` action, lines 360-378) and
//     `setActiveMovedTextFromCursor` (lines 215-250);
//   * `browser/widget/diffEditor/diffEditorViewModel.ts`
//     `movedTextToCompare` (line 52), `activeMovedText`
//     (`movedTextToCompare ?? _hoveredMovedText ?? _activeMovedText`, line 58),
//     `setActiveMovedText` (60-62) and the re-mapping of the compare selection
//     after a recompute (lines 235-236 / 254-255 / 319-320);
//   * `browser/widget/diffEditor/components/diffEditorDecorations.ts` the
//     `if (!movedTextToCompare) { ... }` / `if (movedTextToCompare) { ... }`
//     branches (lines 38-104);
//   * `browser/widget/diffEditor/diffEditorWidget.ts`
//     `bindContextKey(EditorContextKeys.comparingMovedCode, ...)` (267-269) and
//     `exitCompareMove()` (810-814);
//   * `browser/widget/diffEditor/commands.ts` `ExitCompareMove` (108-128):
//     `precondition: EditorContextKeys.comparingMovedCode`,
//     `keybinding: { weight: 10000, primary: KeyCode.Escape }`;
//   * `browser/widget/diffEditor/features/revertButtonsFeature.ts:38`
//     (`if (model.movedTextToCompare.read(reader)) { return; }`);
//   * `browser/widget/diffEditor/components/diffEditorViewZones/diffEditorViewZones.ts`
//     `alignmentsSyncedMovedText` (113-130) — the decoration half is covered
//     here, the top-padding sync and its `afterLineNumber: 0` zones (145-164,
//     347-370, 425-454) by `diff_compare_alignment_test.dart`.
//
// Dart target: `lib/src/monaco/diff/editor/diff_moved_blocks.dart` (the pure
// state helpers + `DiffMovedBlockCompareHandle`), `diff_editor_view_zones.dart`
// (the compare decoration branch), `diff_editor_pane.dart` (the `Compare`
// action), `semi_diff_editor.dart` (widget state / command / Escape) and
// `lib/src/monaco/standalone/monaco.dart` (facade).
//
// Every expectation is copied from the upstream formulas, not from the Dart
// implementation.
//
// Documented deviations (also recorded in `diff_moved_blocks.dart`):
//  * upstream hosts the `Compare` action inside the `MovedBlockOverlayWidget`
//    DOM node, which lives in the moved-block `PlaceholderViewZone`. The port
//    renders the caption from the zone builder but the *action* as a pane
//    overlay: the port's zone content sits inside the editor's own pointer
//    surface, so a click there would also move the caret, and the resulting
//    `setActiveMovedTextFromCursor` run would immediately clear the compare
//    selection it just set. Position and label styling are the same.
//  * upstream's `alignmentsSyncedMovedText` re-aligns the two panes on the
//    compared move with view zones plus a top padding of `deltaOrigToMod`, and
//    cancels the padding's visual cost by shifting its own
//    `_originalScrollOffset` / `_modifiedScrollOffset` (425-454). The port's
//    panes share one `EditorScrollState`, so the same per-side padding zone
//    (`DiffEditorProjection.topPadding`, see `diff_compare_alignment_test.dart`)
//    already aligns both compared segments at *every* scroll offset and needs no
//    offset bookkeeping; the inserted padding is additionally capped at
//    `viewportHeight - lineHeight` (see `compareAlignmentPadding`).
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_context_keys.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_moved_blocks.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/semi_diff_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/standalone/monaco.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

final SemiDiffTheme _theme = SemiDiffTheme.light;

/// The same move corpus as `diff_moved_blocks_test.dart`: `function a` sits
/// above `function b` in the original and below it in the modified text, so
/// `computeMoves` reports original `[1,4)` -> modified `[7,10)`.
const String _movedOriginal =
    'function a() {\n  return 1;\n}\n\n\n\nfunction b() {\n  return 2;\n}';
const String _movedModified =
    '\n\n\nfunction b() {\n  return 2;\n}\nfunction a() {\n  return 1;\n}';

/// Builds a `MovedText` whose original range is [original] and modified range
/// [modified] (both 1-based, end exclusive), with [withChanges] inner changes.
MovedText _move(
  LineRange original,
  LineRange modified, {
  bool withChanges = false,
}) {
  final LineRangeMapping mapping = LineRangeMapping(original, modified);
  return MovedText(
    mapping,
    withChanges
        ? <DetailedLineRangeMapping>[
            DetailedLineRangeMapping(original, modified, null),
          ]
        : const <DetailedLineRangeMapping>[],
  );
}

/// Pumps a side-by-side `SemiDiffEditor` wide enough for the moved-blocks
/// feature (1200 > the 900 inline breakpoint).
Future<void> _pumpMovedDiff(
  WidgetTester tester, {
  bool showMoves = true,
  double width = 1200,
  MonacoEditorController? originalController,
  MonacoEditorController? modifiedController,
  DiffMovedBlockCompareHandle? compareHandle,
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
        ),
      ),
    ),
  );
  await tester.pump();
}

/// The two inner editors of the pumped diff.
List<MonacoEditorView> _innerViews(WidgetTester tester) => tester
    .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
    .toList();

/// The `Compare` action labels currently in the tree.
Finder get _compareLabels => find.text(movedBlockCompareActionLabel);

void main() {
  // ---------------------------------------------------------------------------
  // `diffEditorViewModel.ts` `movedTextToCompare`
  // ---------------------------------------------------------------------------
  group('movedTextToCompare state (diffEditorViewModel.ts:52)', () {
    test('the initial value is undefined', () {
      // `public readonly movedTextToCompare = observableValue<MovedText |
      // undefined>(this, undefined);`
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      expect(handle.movedTextToCompare, isNull);
      expect(handle.comparingMovedCode, isFalse);
      expect(handle.isAttached, isFalse);
    });

    test('set then clear mirrors movedTextToCompare.set(value, tx)', () {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      final MovedText move = _move(LineRange(1, 4), LineRange(7, 10));
      expect(handle.setMovedTextToCompare(move), isFalse);
      expect(handle.movedTextToCompare, same(move));
      expect(handle.comparingMovedCode, isTrue);
      expect(handle.exitCompareMove(), isTrue);
      expect(handle.movedTextToCompare, isNull);
      expect(handle.comparingMovedCode, isFalse);
    });

    test('exitCompareMove is a no-op without a compare selection', () {
      // `ExitCompareMove` has `precondition: EditorContextKeys.comparingMovedCode`.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      expect(handle.exitCompareMove(), isFalse);
      expect(handle.movedTextToCompare, isNull);
    });

    test('an attached widget receives the write', () {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      MovedText? widgetValue;
      handle.attach(read: () => widgetValue, write: (MovedText? v) {
        widgetValue = v;
      });
      final MovedText move = _move(LineRange(1, 4), LineRange(7, 10));
      expect(handle.setMovedTextToCompare(move), isTrue);
      expect(widgetValue, same(move));
      expect(handle.movedTextToCompare, same(move));
      expect(handle.exitCompareMove(), isTrue);
      expect(widgetValue, isNull);
      // Detaching keeps the last widget value, so the facade keeps reporting it.
      handle.setMovedTextToCompare(move);
      handle.detach();
      expect(handle.isAttached, isFalse);
      expect(handle.movedTextToCompare, same(move));
    });
  });

  // ---------------------------------------------------------------------------
  // `MovedBlockOverlayWidget`'s `Compare` action toggle
  // (`movedBlocksLinesFeature.ts:365-375`)
  // ---------------------------------------------------------------------------
  group('Compare action toggle (movedBlocksLinesFeature.ts:365-375)', () {
    test('the action label and icon match upstream', () {
      // `new Action('', 'Compare', ThemeIcon.asClassName(Codicon.compareChanges),
      //   true, () => ...)` pushed with `{ icon: false, label: true }`.
      expect(movedBlockCompareActionLabel, 'Compare');
      expect(movedBlockCompareActionIcon, 'compare-changes');
    });

    test('a first click selects the move', () {
      // `movedTextToCompare.set(get() === _move ? undefined : _move, undefined)`
      // with `get() === undefined` -> the move.
      final MovedText move = _move(LineRange(1, 4), LineRange(7, 10));
      expect(toggledMovedTextToCompare(null, move), same(move));
    });

    test('a second click on the same move clears it', () {
      final MovedText move = _move(LineRange(1, 4), LineRange(7, 10));
      expect(toggledMovedTextToCompare(move, move), isNull);
    });

    test('clicking another move replaces the selection', () {
      final MovedText first = _move(LineRange(1, 4), LineRange(7, 10));
      final MovedText second = _move(LineRange(12, 14), LineRange(1, 3));
      expect(toggledMovedTextToCompare(first, second), same(second));
    });
  });

  // ---------------------------------------------------------------------------
  // `setActiveMovedTextFromCursor`'s exclusion
  // (`movedBlocksLinesFeature.ts:246-250`)
  // ---------------------------------------------------------------------------
  group('active vs compare mutual exclusion (movedBlocksLinesFeature.ts:246)', () {
    test('a cursor in a different move clears the compare selection', () {
      // ```ts
      // if (movedText !== m.movedTextToCompare.read(undefined)) {
      //   m.movedTextToCompare.set(undefined, undefined);
      // }
      // ```
      final MovedText compared = _move(LineRange(1, 4), LineRange(7, 10));
      final MovedText cursor = _move(LineRange(12, 14), LineRange(1, 3));
      expect(
        shouldExitCompareMove(
          movedTextToCompare: compared,
          cursorMovedText: cursor,
        ),
        isTrue,
      );
    });

    test('a cursor in no move clears the compare selection', () {
      final MovedText compared = _move(LineRange(1, 4), LineRange(7, 10));
      expect(
        shouldExitCompareMove(
          movedTextToCompare: compared,
          cursorMovedText: null,
        ),
        isTrue,
      );
    });

    test('a cursor in the compared move keeps it', () {
      final MovedText compared = _move(LineRange(1, 4), LineRange(7, 10));
      expect(
        shouldExitCompareMove(
          movedTextToCompare: compared,
          cursorMovedText: compared,
        ),
        isFalse,
      );
    });

    test('no compare selection is never cleared', () {
      final MovedText cursor = _move(LineRange(1, 4), LineRange(7, 10));
      expect(
        shouldExitCompareMove(
          movedTextToCompare: null,
          cursorMovedText: cursor,
        ),
        isFalse,
      );
      expect(
        shouldExitCompareMove(movedTextToCompare: null, cursorMovedText: null),
        isFalse,
      );
    });

    test('activeMovedText prefers the compare selection', () {
      // `derived(this, r => this.movedTextToCompare.read(r)
      //   ?? this._hoveredMovedText.read(r) ?? this._activeMovedText.read(r))`
      final MovedText compared = _move(LineRange(1, 4), LineRange(7, 10));
      final MovedText cursor = _move(LineRange(12, 14), LineRange(1, 3));
      expect(
        activeMovedTextFor(
          movedTextToCompare: compared,
          cursorMovedText: cursor,
        ),
        same(compared),
      );
      // Without a compare selection the cursor's move wins (no hovered state).
      expect(
        activeMovedTextFor(
          movedTextToCompare: null,
          cursorMovedText: cursor,
        ),
        same(cursor),
      );
      expect(
        activeMovedTextFor(movedTextToCompare: null, cursorMovedText: null),
        isNull,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Re-mapping after a recompute (`diffEditorViewModel.ts:235-236`)
  // ---------------------------------------------------------------------------
  group('compare selection survives a recompute (diffEditorViewModel.ts:235)', () {
    test('a move whose modified range intersects the old one is kept', () {
      // ```ts
      // const currentSyncedMovedText = this.movedTextToCompare.get();
      // this.movedTextToCompare.set(currentSyncedMovedText
      //   ? this._lastDiff!.moves.find(m =>
      //       m.lineRangeMapping.modified.intersect(currentSyncedMovedText.lineRangeMapping.modified))
      //   : undefined, tx);
      // ```
      final MovedText old = _move(LineRange(1, 4), LineRange(7, 10));
      // After an edit above the move the modified range shifted to 9-12, which
      // still intersects [7, 10) (upstream's `LineRange.intersect` treats a
      // touching edge as an intersection: `s <= e`).
      final MovedText shifted = _move(LineRange(1, 4), LineRange(9, 12));
      expect(
        syncedMovedTextToCompare(
          movedTextToCompare: old,
          moves: <MovedText>[shifted],
        ),
        same(shifted),
      );
    });

    test('a move whose modified range no longer intersects is dropped', () {
      final MovedText old = _move(LineRange(1, 4), LineRange(7, 10));
      final MovedText elsewhere = _move(LineRange(20, 23), LineRange(30, 33));
      expect(
        syncedMovedTextToCompare(
          movedTextToCompare: old,
          moves: <MovedText>[elsewhere],
        ),
        isNull,
      );
      expect(
        syncedMovedTextToCompare(
          movedTextToCompare: old,
          moves: const <MovedText>[],
        ),
        isNull,
      );
    });

    test('no compare selection stays null', () {
      final MovedText move = _move(LineRange(1, 4), LineRange(7, 10));
      expect(
        syncedMovedTextToCompare(
          movedTextToCompare: null,
          moves: <MovedText>[move],
        ),
        isNull,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // `diffEditorDecorations.ts` compare branch
  // ---------------------------------------------------------------------------
  group('compare decorations (diffEditorDecorations.ts:38-104)', () {
    DiffModel modelWithMoves() => DiffModel.compute(
      originalLines: const <String>[
        'function a() {', '  return 1;', '}', '', '', '',
        'function b() {', '  return 2;', '}',
      ],
      modifiedLines: const <String>[
        '', '', '', 'function b() {', '  return 2;', '}',
        'function a() {', '  return 1;', '}',
      ],
      computeMoves: true,
    );

    List<MovedBlockPlaceholder> placeholders(DiffModel model) =>
        <MovedBlockPlaceholder>[
          for (final MovedText move in model.moves)
            MovedBlockPlaceholder(
              move: move,
              originalAfterModelLine:
                  move.lineRangeMapping.original.startLineNumber - 1,
              modifiedAfterModelLine:
                  move.lineRangeMapping.modified.startLineNumber - 1,
            ),
        ];

    test('without a compare selection the diff decorations are emitted', () {
      final DiffModel model = modelWithMoves();
      expect(model.moves, isNotEmpty);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedBlocks: placeholders(model),
      );
      expect(projections.original.movedTextToCompare, isNull);
      expect(projections.modified.movedTextToCompare, isNull);
      // The corpus also has a pure deletion (`orig 1-4 -> mod 1-1`), which the
      // normal branch decorates with a `line-delete` strip on the original side
      // and a `line-insert` strip on the modified side.
      expect(projections.original.decorations, isNotEmpty);
      expect(projections.modified.decorations, isNotEmpty);
    });

    test('a compare selection decorates only its changes on both sides', () {
      final DiffModel model = modelWithMoves();
      final MovedText move = model.moves.single;
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedBlocks: placeholders(model),
        movedTextToCompare: move,
      );
      expect(projections.original.movedTextToCompare, same(move));
      expect(projections.modified.movedTextToCompare, same(move));

      // `diffEditorDecorations.ts` wraps the mapping loop in
      // `if (!movedTextToCompare) { ... }` and then decorates only
      // `movedTextToCompare.changes`; this move is pure (`changes` empty), so
      // the diff's own `line-delete` / `line-insert` strips disappear.
      expect(move.changes, isEmpty);
      expect(projections.original.decorations, isEmpty);
      expect(projections.modified.decorations, isEmpty);
      // The moved-block *outline* decorations
      // (`diffEditorDecorations.ts` moved branch, which runs regardless) still
      // exist on both sides.
      expect(projections.original.movedBlockDecorations, hasLength(1));
      expect(projections.modified.movedBlockDecorations, hasLength(1));
    });

    test('a compare selection with changes decorates the whole ranges', () {
      // `for (const m of movedTextToCompare.changes)` pushes
      // `diffLineDeleteDecorationBackground[WithIndicator]` for
      // `m.original.toInclusiveRange()` and the add variant for
      // `m.modified.toInclusiveRange()`, then `diffDeleteDecoration` /
      // `diffAddDecoration` for every inner change.
      final MovedText compared = _move(
        LineRange(1, 4),
        LineRange(7, 10),
        withChanges: true,
      );
      final DiffModel model = modelWithMoves();
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedTextToCompare: compared,
      );
      // The compared move is not one of the model's own moves, so the compare
      // branch still decorates its `changes` (upstream does not check that).
      expect(compared.changes, hasLength(1));
      expect(projections.original.decorations, isNotEmpty);
      expect(projections.modified.decorations, isNotEmpty);
    });

    test('the normal diff decorations disappear while comparing', () {
      // `diffEditorDecorations.ts` wraps the mapping loop in
      // `if (!movedTextToCompare) { ... }`, so a document with real changes has
      // its `line-insert` / `line-delete` decorations replaced.
      final DiffModel model = DiffModel.compute(
        originalLines: const <String>['a', 'b', 'c', 'd'],
        modifiedLines: const <String>['a', 'B', 'c', 'd'],
      );
      final projectionsWithout = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
      );
      expect(projectionsWithout.original.decorations, isNotEmpty);
      expect(projectionsWithout.modified.decorations, isNotEmpty);

      final projectionsWith = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedTextToCompare: _move(
          LineRange(2, 3),
          LineRange(2, 3),
          withChanges: true,
        ),
      );
      // Only the compare move's own change survives.
      expect(projectionsWith.original.decorations.length, lessThan(
        projectionsWithout.original.decorations.length,
      ));
      expect(projectionsWith.modified.decorations.length, lessThan(
        projectionsWithout.modified.decorations.length,
      ));
    });
  });

  // ---------------------------------------------------------------------------
  // `comparingMovedCode` context key (`diffEditorWidget.ts:267-269`)
  // ---------------------------------------------------------------------------
  group('comparingMovedCode context key (diffEditorWidget.ts:267)', () {
    test('the key string is upstream RawContextKey', () {
      // `common/editorContextKeys.ts`:
      // `new RawContextKey<boolean>('comparingMovedCode', false, ...)`.
      final ContextKeyService context = ContextKeyService();
      applyDiffEditorContextKeys(
        context,
        const DiffEditorContextKeyValues(comparingMovedCode: true),
      );
      expect(context.getBool('comparingMovedCode'), isTrue);
      applyDiffEditorContextKeys(
        context,
        const DiffEditorContextKeyValues(comparingMovedCode: false),
      );
      expect(context.getBool('comparingMovedCode'), isFalse);
    });

    test('the facade reports the handle value', () {
      // `bindContextKey(EditorContextKeys.comparingMovedCode, ...,
      //   reader => !!this._diffModel.read(reader)?.movedTextToCompare.read(reader))`
      final Monaco monaco = Monaco();
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: monaco.createModel(id: 'original.txt', text: 'a\nb'),
        modified: monaco.createModel(id: 'modified.txt', text: 'a\nB'),
      );
      addTearDown(() {
        diff.dispose();
        monaco.dispose();
      });
      expect(diff.comparingMovedCode, isFalse);
      expect(diff.contextKeyValues().comparingMovedCode, isFalse);

      final MovedText move = _move(LineRange(1, 2), LineRange(1, 2));
      diff.movedBlockCompareHandle.setMovedTextToCompare(move);
      expect(diff.movedTextToCompare, same(move));
      expect(diff.comparingMovedCode, isTrue);
      expect(diff.contextKeyValues().comparingMovedCode, isTrue);

      final ContextKeyService context = ContextKeyService();
      diff.applyContextKeys(context);
      expect(context.getBool('comparingMovedCode'), isTrue);

      expect(diff.exitCompareMove(), isTrue);
      expect(diff.movedTextToCompare, isNull);
      expect(diff.comparingMovedCode, isFalse);
      diff.applyContextKeys(context);
      expect(context.getBool('comparingMovedCode'), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  // `ExitCompareMove` command (`commands.ts:108-128`)
  // ---------------------------------------------------------------------------
  group('diffEditor.exitCompareMove command (commands.ts:108)', () {
    test('the command id matches upstream', () {
      expect(exitCompareMoveCommandId, 'diffEditor.exitCompareMove');
    });

    testWidgets('a mounted widget registers it on both inner editors', (
      WidgetTester tester,
    ) async {
      // `ExitCompareMove` runs in the focused diff editor's context; upstream
      // finds the diff editor through `findFocusedDiffEditor(accessor)`, which
      // works from either inner editor.
      await _pumpMovedDiff(tester);
      for (final MonacoEditorView view in _innerViews(tester)) {
        expect(
          view.controller!.registeredCommandIds,
          contains(exitCompareMoveCommandId),
        );
      }
    });

    testWidgets('the command clears the compare selection', (
      WidgetTester tester,
    ) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      expect(handle.isAttached, isTrue);
      expect(handle.movedTextToCompare, isNull);

      // The `Compare` action's toggle is what sets it.
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);
      expect(handle.comparingMovedCode, isTrue);

      final List<MonacoEditorView> views = _innerViews(tester);
      expect(
        views.first.controller!.executeCommand(exitCompareMoveCommandId),
        isTrue,
      );
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(handle.comparingMovedCode, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the command is a no-op without a compare selection', (
      WidgetTester tester,
    ) async {
      // Upstream's `precondition: EditorContextKeys.comparingMovedCode`.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      expect(handle.movedTextToCompare, isNull);
      expect(
        _innerViews(tester).first.controller!.executeCommand(
          exitCompareMoveCommandId,
        ),
        isTrue,
      );
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Escape exits the compare move', (WidgetTester tester) async {
      // `ExitCompareMove` keybinding: `{ weight: 10000, primary: KeyCode.Escape }`.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Escape does not reach the panes without a compare selection', (
      WidgetTester tester,
    ) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // The `Compare` action's rendering (`movedBlocksLinesFeature.ts:360-378`)
  // ---------------------------------------------------------------------------
  group('Compare action rendering (movedBlocksLinesFeature.ts:360)', () {
    testWidgets('each moved block gets a Compare action on both panes', (
      WidgetTester tester,
    ) async {
      await _pumpMovedDiff(tester);
      // One action per moved block per side (`autorunWithStore` creates one
      // `MovedBlockOverlayWidget` for the original and one for the modified
      // editor).
      expect(_compareLabels, findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('showMoves off renders no Compare action', (
      WidgetTester tester,
    ) async {
      // `movedBlockViewZones` is empty without moves, so no overlay widget (and
      // therefore no action) exists.
      await _pumpMovedDiff(tester, showMoves: false);
      expect(_compareLabels, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('clicking it checks the action and highlights the move', (
      WidgetTester tester,
    ) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      expect(handle.movedTextToCompare, isNull);

      await tester.tap(_compareLabels.first);
      await tester.pump();

      final MovedText? comparing = handle.movedTextToCompare;
      expect(comparing, isNotNull);
      // `actionCompare.checked = movedTextToCompare.read(reader) === _move`.
      for (final DiffEditorPane pane
          in tester.widgetList<DiffEditorPane>(find.byType(DiffEditorPane))) {
        expect(pane.projection.movedTextToCompare, same(comparing));
      }
      // `diffEditorDecorations.ts` moved branch: the compared move is the
      // `activeMovedText`, so its block decoration carries `.currentMove` on
      // both sides and is painted with `diffEditor.moveActive.border`.
      int active = 0;
      for (final DiffEditorPane pane
          in tester.widgetList<DiffEditorPane>(find.byType(DiffEditorPane))) {
        final MovedText? activeMove = pane.resolveActiveMovedMove?.call();
        expect(activeMove, same(comparing));
        for (final MovedBlockDecoration block
            in pane.projection.movedBlockDecorations) {
          if (identical(block.move, activeMove)) active++;
        }
      }
      expect(active, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('clicking it twice clears the selection (toggle)', (
      WidgetTester tester,
    ) async {
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cursor move into another move clears the comparison', (
      WidgetTester tester,
    ) async {
      // `setActiveMovedTextFromCursor` (`movedBlocksLinesFeature.ts:246-250`).
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_movedOriginal));
      modified.setModel(Document.create(_movedModified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(
        tester,
        compareHandle: handle,
        originalController: original,
        modifiedController: modified,
      );
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);

      // Move the cursor *inside* the move first (line 8 is in the modified
      // range 7-9), which is a real selection change; the compare selection has
      // to survive it.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(8, 1)),
      ]);
      await tester.pump();
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);

      // Line 1 is outside both moved ranges (the original move is 1-3, the
      // modified one 7-9): the cursor lands in no move, so the compare
      // selection is cleared.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cursor move inside the compared move keeps it', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_movedOriginal));
      modified.setModel(Document.create(_movedModified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(
        tester,
        compareHandle: handle,
        originalController: original,
        modifiedController: modified,
      );
      await tester.tap(_compareLabels.first);
      await tester.pump();
      final MovedText? comparing = handle.movedTextToCompare;
      expect(comparing, isNotNull);

      // The move's modified range is 7-9; put the cursor on line 8.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(8, 1)),
      ]);
      await tester.pump();
      await tester.pump();
      expect(handle.movedTextToCompare, same(comparing));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the checked action paints actionBar.toggledBackground', (
      WidgetTester tester,
    ) async {
      // `highlightToggledItems: true` + `.action-label.checked {
      //   background: var(--vscode-actionBar-toggledBackground) !important; }`.
      // `actionWidget.ts` registers the key as `inputActiveOptionBackground`
      // (`transparent(focusBorder, 0.4)` dark / `transparent(focusBorder, 0.2)`
      // light); `vs` / `vs-dark` therefore carry #330090F1 / #66007FD4.
      expect(
        SemiDiffTheme.light.toggledActionBackground,
        const Color(0x330090F1),
      );
      expect(
        SemiDiffTheme.dark.toggledActionBackground,
        const Color(0x66007FD4),
      );
      await _pumpMovedDiff(tester);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      // Both panes' actions are checked for the compared move, so the toggled
      // background is painted twice.
      final Iterable<Container> checked = tester
          .widgetList<Container>(find.byType(Container))
          .where(
            (Container c) =>
                c.color == SemiDiffTheme.light.toggledActionBackground,
          );
      expect(checked, hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning showMoves off drops the compare selection', (
      WidgetTester tester,
    ) async {
      // `showMoves` feeds the diff computer's `computeMoves`
      // (`diffEditorViewModel.ts:297`); with no moves the re-mapping sets
      // `movedTextToCompare` to `undefined` and no action is left to click.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);

      final TestFlutterView view = TestWidgetsFlutterBinding
          .ensureInitialized()
          .platformDispatcher
          .views
          .first;
      view.physicalSize = const Size(1200, 800);
      view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: _movedOriginal,
              modifiedText: _movedModified,
              showMoves: false,
              movedBlockCompareHandle: handle,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(_compareLabels, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an inline layout drops the compare selection', (
      WidgetTester tester,
    ) async {
      // `diffEditorOptions.ts` derives `showMoves = experimental.showMoves &&
      // renderSideBySide`; the inline layout has no moved blocks, so
      // `diffEditorViewModel.ts` re-maps `movedTextToCompare` to `undefined`.
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      await _pumpMovedDiff(tester, compareHandle: handle);
      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);

      // Narrower than the 900 px inline breakpoint.
      final TestFlutterView view = TestWidgetsFlutterBinding
          .ensureInitialized()
          .platformDispatcher
          .views
          .first;
      view.physicalSize = const Size(700, 800);
      view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 700,
            height: 400,
            child: SemiDiffEditor(
              originalText: _movedOriginal,
              modifiedText: _movedModified,
              showMoves: true,
              movedBlockCompareHandle: handle,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(handle.movedTextToCompare, isNull);
      expect(_compareLabels, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the facade and a mounted widget share the compare state', (
      WidgetTester tester,
    ) async {
      // `movedBlockCompareHandle: diff.movedBlockCompareHandle` is the upstream
      // `IDiffEditor` ↔ `DiffEditorWidget` relationship: the widget owns the view
      // model, the facade exposes `exitCompareMove()` / `movedTextToCompare`.
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel originalModel = monaco.createModel(
        id: 'original.txt',
        text: _movedOriginal,
      );
      final MonacoModel modifiedModel = monaco.createModel(
        id: 'modified.txt',
        text: _movedModified,
      );
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: originalModel,
        modified: modifiedModel,
        diffOptions: DiffEditorOptions(
          experimental: DiffExperimentalOptions(showMoves: true),
        ),
      );
      addTearDown(diff.dispose);
      diff.setWidth(1200);

      final TestFlutterView view = TestWidgetsFlutterBinding
          .ensureInitialized()
          .platformDispatcher
          .views
          .first;
      view.physicalSize = const Size(1200, 800);
      view.devicePixelRatio = 1.0;
      addTearDown(() {
        view.resetPhysicalSize();
        view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: _movedOriginal,
              modifiedText: _movedModified,
              showMoves: true,
              layoutController: diff.layoutController,
              scrollState: diff.scrollState,
              originalController: diff.getOriginalEditor(),
              modifiedController: diff.getModifiedEditor(),
              movedBlockCompareHandle: diff.movedBlockCompareHandle,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(diff.movedBlockCompareHandle.isAttached, isTrue);
      expect(diff.comparingMovedCode, isFalse);

      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(diff.movedTextToCompare, isNotNull);
      expect(diff.comparingMovedCode, isTrue);
      final ContextKeyService context = ContextKeyService();
      diff.applyContextKeys(context);
      expect(context.getBool('comparingMovedCode'), isTrue);

      // `MonacoDiffEditor.exitCompareMove()` drives the mounted widget.
      expect(diff.exitCompareMove(), isTrue);
      await tester.pump();
      expect(diff.movedTextToCompare, isNull);
      expect(diff.comparingMovedCode, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // `revertButtonsFeature.ts:38` gating
  // ---------------------------------------------------------------------------
  group('revert buttons pause while comparing (revertButtonsFeature.ts:38)', () {
    testWidgets('the compare selection hides the revert affordances', (
      WidgetTester tester,
    ) async {
      // ```ts
      // if (!this._options.shouldRenderOldRevertArrows.read(reader)) { return; }
      // ...
      // if (model.movedTextToCompare.read(reader)) { return; }
      // ```
      final MonacoEditorController original = MonacoEditorController();
      final MonacoEditorController modified = MonacoEditorController();
      original.setModel(Document.create(_movedOriginal));
      modified.setModel(Document.create(_movedModified));
      addTearDown(() {
        original.dispose();
        modified.dispose();
      });
      final DiffMovedBlockCompareHandle handle = DiffMovedBlockCompareHandle();
      final TestFlutterView view =
          TestWidgetsFlutterBinding.ensureInitialized()
              .platformDispatcher
              .views
              .first;
      view.physicalSize = const Size(1200, 800);
      view.devicePixelRatio = 1.0;
      addTearDown(() {
        view.resetPhysicalSize();
        view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: _movedOriginal,
              modifiedText: _movedModified,
              showMoves: true,
              renderMarginRevertIcon: true,
              renderGutterMenu: false,
              readOnly: false,
              originalController: original,
              modifiedController: modified,
              movedBlockCompareHandle: handle,
            ),
          ),
        ),
      );
      await tester.pump();
      DiffEditorPane modifiedPane() => tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .firstWhere((DiffEditorPane pane) => !pane.isOriginal);
      expect(modifiedPane().showRevertButtons, isTrue);

      await tester.tap(_compareLabels.first);
      await tester.pump();
      expect(handle.movedTextToCompare, isNotNull);
      expect(modifiedPane().showRevertButtons, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
