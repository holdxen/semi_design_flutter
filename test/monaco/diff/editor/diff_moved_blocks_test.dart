// Upstream-derived tests for the moved-blocks lines feature.
//
// Upstream: VS Code `bfbf12b35b9`
// `src/vs/editor/browser/widget/diffEditor/features/movedBlocksLinesFeature.ts`
// (`LinesLayout.compute` 260-295, the state/geometry block 60-125,
// `MovedBlockOverlayWidget` text 320-345 and `setActiveMovedTextFromCursor`
// 215-245), plus `diffEditorOptions.ts` `showMoves` and
// `diffEditorViewModel.ts` `computeMoves`.
//
// Dart target: `lib/src/monaco/diff/editor/diff_moved_blocks.dart` (the pure
// layout/geometry half) and `DiffModel.compute(computeMoves:)`.
//
// Every expectation below is copied from the upstream formulas, not from the
// Dart implementation.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_moved_blocks.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/semi_diff_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/diff/offset_range.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';

final SemiDiffTheme _theme = SemiDiffTheme.light;

/// A real move corpus: `function a` sits above `function b` in the original and
/// below it in the modified text, so `computeMoves` reports original `[1,4)` ->
/// modified `[7,10)` (see the `DiffModel.compute(computeMoves)` group).
const String _movedOriginal =
    'function a() {\n  return 1;\n}\n\n\n\nfunction b() {\n  return 2;\n}';
const String _movedModified =
    '\n\n\nfunction b() {\n  return 2;\n}\nfunction a() {\n  return 1;\n}';

/// Pumps a side-by-side `SemiDiffEditor` wide enough for the moved-blocks
/// feature and returns the tester's inner editors through [_innerViews].
Future<void> _pumpMovedDiff(
  WidgetTester tester, {
  required bool showMoves,
  double width = 1200,
  MonacoEditorController? originalController,
  MonacoEditorController? modifiedController,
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
        ),
      ),
    ),
  );
  await tester.pump();
}

List<MonacoEditorView> _innerViews(WidgetTester tester) => tester
    .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
    .toList();

/// Number of moved-block outlines currently painted with the `.currentMove`
/// colour (`diffEditor.moveActive.border`, #FFA500) instead of
/// `diffEditor.move.border` (#8b8b8b9c).
///
/// The outline painter is private to `diff_editor_pane.dart`, so the test reads
/// the value the pane resolved: a pane whose `resolveActiveMovedMove` yields the
/// move paints it active. Both panes are inspected through the widget tree.
int _activeOutlineCount(WidgetTester tester) {
  int count = 0;
  for (final DiffEditorPane pane
      in tester.widgetList<DiffEditorPane>(find.byType(DiffEditorPane))) {
    final MovedText? active = pane.resolveActiveMovedMove?.call();
    if (active == null) continue;
    for (final MovedBlockDecoration block in pane.projection.movedBlockDecorations) {
      if (block.move == active) count++;
    }
  }
  return count;
}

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
        ? <DetailedLineRangeMapping>[DetailedLineRangeMapping(original, modified, null)]
        : const <DetailedLineRangeMapping>[],
  );
}

void main() {
  group('LinesLayout (movedBlocksLinesFeature.ts:260-295)', () {
    test('non-intersecting ranges share one track', () {
      final MovedBlocksLayout layout = MovedBlocksLayout.compute(<OffsetRange>[
        OffsetRange(0, 10),
        OffsetRange(20, 30),
        OffsetRange(40, 50),
      ]);
      expect(layout.getTrackCount(), 1);
      expect(layout.getTrack(0), 0);
      expect(layout.getTrack(1), 0);
      expect(layout.getTrack(2), 0);
      // `lineAreaWidth = (trackCount - 1) * 10 + padding * 2`.
      expect(layout.lineAreaWidth, 20);
    });

    test('strictly intersecting ranges get separate tracks', () {
      final MovedBlocksLayout layout = MovedBlocksLayout.compute(<OffsetRange>[
        OffsetRange(0, 100),
        OffsetRange(50, 150),
        OffsetRange(60, 70),
      ]);
      // All three ranges strictly overlap, and the cap (6) is not reached, so
      // upstream adds a new track for each (`setsPerTrack.push`).
      expect(layout.getTrackCount(), 3);
      expect(layout.getTrack(0), 0);
      expect(layout.getTrack(1), 1);
      expect(layout.getTrack(2), 2);
      expect(layout.lineAreaWidth, (3 - 1) * 10 + 20);
    });

    test('touching ranges do not strictly intersect (reuse the track)', () {
      // `intersectsStrict` is half-open: [0,10) and [10,20) do not intersect.
      final MovedBlocksLayout layout = MovedBlocksLayout.compute(<OffsetRange>[
        OffsetRange(0, 10),
        OffsetRange(10, 20),
      ]);
      expect(layout.getTrackCount(), 1);
      expect(layout.getTrack(1), 0);
    });

    test('track count is capped at 6 and the least-overlapping track wins', () {
      // Seven ranges all overlapping the same span: the first six get their own
      // track, the seventh reuses the track it overlaps the least.
      final List<OffsetRange> ranges = <OffsetRange>[
        for (int i = 0; i < 6; i++) OffsetRange(i, 1000),
        // `[0,1)` overlaps track 0 (`[0,1000)`) but not track 1 (`[1,1000)`):
        // `intersectsStrict` is half-open, so the first non-intersecting track
        // is track 1.
        OffsetRange(0, 1),
      ];
      final MovedBlocksLayout layout = MovedBlocksLayout.compute(ranges);
      expect(layout.getTrackCount(), movedBlockMaxTracks);
      expect(layout.getTrackCount(), 6);
      expect(layout.getTrack(6), 1);
    });

    test('trackVerticalY is padding + track * 10', () {
      final MovedBlocksLayout layout = MovedBlocksLayout.compute(<OffsetRange>[
        OffsetRange(0, 100),
        OffsetRange(0, 100),
      ]);
      expect(layout.trackVerticalY(0), movedBlockTrackPadding);
      expect(layout.trackVerticalY(1), movedBlockTrackPadding + 10);
    });
  });

  group('geometry (movedBlocksLinesFeature.ts:60-125)', () {
    test('from/to are the range centres minus each side scroll', () {
      // Two 20px lines per range: line 1 top = 0, line 3 top = 40 -> centre 20.
      final MovedBlocksGeometry geometry = MovedBlocksGeometry.compute(
        moves: <MovedText>[
          _move(LineRange(1, 3), LineRange(5, 7)),
        ],
        originalLineTop: (int line) => (line - 1) * 20.0,
        modifiedLineTop: (int line) => (line - 1) * 20.0,
        originalScrollTop: 5,
        modifiedScrollTop: 10,
        originalVerticalScrollbarWidth: 14,
        modifiedContentLeft: 62,
      )!;
      final MovedBlockConnector connector = geometry.connectors.single;
      // `start = (top(1) + top(3)) / 2 = (0 + 40) / 2 = 20`.
      expect(connector.fromWithoutScroll, 20);
      // `end = (top(5) + top(7)) / 2 = (80 + 120) / 2 = 100`.
      expect(connector.toWithoutScroll, 100);
      expect(connector.from, 20 - 5);
      expect(connector.to, 100 - 10);
      expect(connector.range.start, 15);
      expect(connector.range.endExclusive, 90);
    });

    test('width = scrollbar + lineArea + (contentLeft - padding)', () {
      final MovedBlocksGeometry geometry = MovedBlocksGeometry.compute(
        moves: <MovedText>[_move(LineRange(1, 2), LineRange(3, 4))],
        originalLineTop: (int line) => (line - 1) * 20.0,
        modifiedLineTop: (int line) => (line - 1) * 20.0,
        originalScrollTop: 0,
        modifiedScrollTop: 0,
        originalVerticalScrollbarWidth: 14,
        modifiedContentLeft: 62,
      )!;
      // One track: lineAreaWidth = 0 * 10 + 20 = 20.
      expect(geometry.lineAreaWidth, 20);
      expect(geometry.lineAreaLeft, 14);
      expect(geometry.width, 14 + 20 + (62 - movedCodeBlockPadding));
      expect(geometry.width, 14 + 20 + 58);
    });

    test('rect/arrow offsets follow to - height/2 and + height/2', () {
      final MovedBlocksGeometry geometry = MovedBlocksGeometry.compute(
        moves: <MovedText>[_move(LineRange(1, 2), LineRange(3, 4))],
        originalLineTop: (int line) => (line - 1) * 20.0,
        modifiedLineTop: (int line) => (line - 1) * 20.0,
        originalScrollTop: 0,
        modifiedScrollTop: 0,
        originalVerticalScrollbarWidth: 14,
        modifiedContentLeft: 62,
      )!;
      final MovedBlockConnector connector = geometry.connectors.single;
      expect(connector.to, 50); // (40 + 60) / 2
      expect(connector.rectTop, 50 - movedBlockRectHeight / 2);
      expect(connector.rectTop, 41);
      expect(connector.arrowTop, 50 - movedBlockArrowSize / 2);
      expect(connector.arrowTop, 42.5);
      expect(connector.arrowBottom, 50 + movedBlockArrowSize / 2);
      expect(connector.arrowBottom, 57.5);
    });

    test('upstream tie-break order: downward connectors first, then ascending', () {
      // Upstream sorts by (from > to) and then by (from > to ? from : -to).
      final MovedBlocksGeometry geometry = MovedBlocksGeometry.compute(
        moves: <MovedText>[
          // Downward (from 0 -> to 100).
          _move(LineRange(1, 2), LineRange(11, 12)),
          // Upward (from 200 -> to 0).
          _move(LineRange(21, 22), LineRange(1, 2)),
        ],
        originalLineTop: (int line) => (line - 1) * 20.0,
        modifiedLineTop: (int line) => (line - 1) * 20.0,
        originalScrollTop: 0,
        modifiedScrollTop: 0,
        originalVerticalScrollbarWidth: 14,
        modifiedContentLeft: 62,
      )!;
      // Downward connectors (`from > to` false) sort before upward ones
      // (`from > to` true).
      expect(
        geometry.connectors.map((MovedBlockConnector c) => c.from > c.to),
        <bool>[false, true],
      );
      // `start = (top(1) + top(2)) / 2 = (0 + 20) / 2 = 10` for the first move
      // and `(top(21) + top(22)) / 2 = (400 + 420) / 2 = 410` for the second.
      expect(geometry.connectors.first.fromWithoutScroll, 10);
      expect(geometry.connectors.last.fromWithoutScroll, 410);
    });

    test('no moves -> no geometry', () {
      expect(
        MovedBlocksGeometry.compute(
          moves: const <MovedText>[],
          originalLineTop: (int line) => 0,
          modifiedLineTop: (int line) => 0,
          originalScrollTop: 0,
          modifiedScrollTop: 0,
          originalVerticalScrollbarWidth: 14,
          modifiedContentLeft: 62,
        ),
        isNull,
      );
    });

    test('line tops include the view zones above the line', () {
      // `movedBlocksLinesFeature.ts` `computeLineStart` calls
      // `editor.getTopForLineNumber(line, true)` — `includeViewZones: true`
      // (`codeEditorWidget.ts:593`). The moved-block placeholders this very
      // feature inserts are 18px zones, so they shift every later line down.
      //
      // `movedBlockViewZones`: `new PlaceholderViewZone(startLineNumber - 1,
      // 18)` per side per move. A placeholder anchored after line 4 occupies
      // the gap between line 4 and line 5.
      final MovedText move = _move(LineRange(5, 8), LineRange(20, 23));
      final MovedBlockPlaceholder placeholder = MovedBlockPlaceholder(
        move: move,
        originalAfterModelLine: 4,
        modifiedAfterModelLine: 19,
      );
      final DiffEditorProjection projection = DiffEditorProjection(
        spacers: const <DiffSpacerZone>[],
        bands: const <DiffBandZone>[],
        hiddenRanges: const <LineRange>[],
        decorations: const <EditorDecoration>[],
        signLines: const <int>{},
        movedBlocks: <MovedBlockPlaceholder>[placeholder],
        movedBlockZones: <DiffMovedBlockZone>[
          DiffMovedBlockZone(
            index: 0,
            afterModelLine: 4,
            placeholder: placeholder,
            isOriginal: true,
          ),
        ],
      );
      expect(
        diffLineTopIncludingZones(
          projection,
          4,
          lineHeight: 20,
        ),
        3 * 20,
        reason: 'a zone anchored after line N does not shift line N',
      );
      expect(
        diffLineTopIncludingZones(
          projection,
          5,
          lineHeight: 20,
        ),
        4 * 20 + 18,
        reason: 'line N + 1 sits below the 18px placeholder',
      );
    });

    test('line tops subtract collapsed (hidden) lines', () {
      // `setHiddenAreas` removes rows from the projection, so
      // `getTopForLineNumber` counts only the visible lines above.
      final DiffEditorProjection projection = DiffEditorProjection(
        spacers: const <DiffSpacerZone>[],
        bands: const <DiffBandZone>[],
        hiddenRanges: <LineRange>[LineRange(3, 8)],
        decorations: const <EditorDecoration>[],
        signLines: const <int>{},
      );
      // Lines 3..7 are hidden: line 8 has 2 visible rows above it (lines 1, 2).
      expect(
        diffLineTopIncludingZones(projection, 8, lineHeight: 20),
        2 * 20,
      );
      // A hidden line clamps to the same count (lines above it are 1, 2).
      expect(
        diffLineTopIncludingZones(projection, 5, lineHeight: 20),
        2 * 20,
      );
    });
  });

  group('overlay text (movedBlocksLinesFeature.ts:320-345)', () {
    test('plain move', () {
      final MovedText move = _move(LineRange(3, 6), LineRange(20, 23));
      expect(movedBlockText(move, isOriginal: true), 'Code moved to line 20-22');
      expect(
        movedBlockText(move, isOriginal: false),
        'Code moved from line 3-5',
      );
    });

    test('move with changes', () {
      final MovedText move =
          _move(LineRange(1, 3), LineRange(4, 6), withChanges: true);
      expect(
        movedBlockText(move, isOriginal: true),
        'Code moved with changes to line 4-5',
      );
      expect(
        movedBlockText(move, isOriginal: false),
        'Code moved with changes from line 1-2',
      );
    });
  });

  group('active moved text (movedBlocksLinesFeature.ts:215-245)', () {
    test('cursor inside the original range activates that move', () {
      final MovedText move = _move(LineRange(3, 6), LineRange(20, 23));
      expect(
        activeMovedTextAt(
          moves: <MovedText>[move],
          lineNumber: 4,
          isOriginal: true,
        ),
        move,
      );
      // The modified side uses the modified range.
      expect(
        activeMovedTextAt(
          moves: <MovedText>[move],
          lineNumber: 21,
          isOriginal: false,
        ),
        move,
      );
      // Outside both ranges: nothing active.
      expect(
        activeMovedTextAt(
          moves: <MovedText>[move],
          lineNumber: 10,
          isOriginal: true,
        ),
        isNull,
      );
      // The exclusive end line is not inside the range.
      expect(
        activeMovedTextAt(
          moves: <MovedText>[move],
          lineNumber: 6,
          isOriginal: true,
        ),
        isNull,
      );
    });
  });

  group('DiffModel.compute(computeMoves) and showMoves gating', () {
    test('moves are only computed when computeMoves is on', () {
      const List<String> original = <String>[
        'function a() {',
        '  return 1;',
        '}',
        '',
        '',
        '',
        'function b() {',
        '  return 2;',
        '}',
      ];
      // `function a` body moved after `b`: the default computer reports the
      // moved block.
      const List<String> modified = <String>[
        '',
        '',
        '',
        'function b() {',
        '  return 2;',
        '}',
        'function a() {',
        '  return 1;',
        '}',
      ];
      final DiffModel withoutMoves = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
      );
      expect(withoutMoves.moves, isEmpty);

      final DiffModel withMoves = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
        computeMoves: true,
      );
      expect(withMoves.moves, isNotEmpty);
      // Same changes either way: `computeMoves` must not alter the diff.
      expect(
        withMoves.changes.length,
        withoutMoves.changes.length,
      );
    });

    test('SemiDiffEditor defaults showMoves to false and exposes the flag', () {
      const SemiDiffEditor editor = SemiDiffEditor(originalText: 'a', modifiedText: 'b');
      expect(editor.showMoves, isFalse);
      const SemiDiffEditor enabled =
          SemiDiffEditor(originalText: 'a', modifiedText: 'b', showMoves: true);
      expect(enabled.showMoves, isTrue);
    });
  });

  group('widget rendering gating', () {
    testWidgets('showMoves paints the connector overlay, off does not', (
      WidgetTester tester,
    ) async {
      // Wider than `renderSideBySideInlineBreakpoint` (900) so the diff stays
      // side by side; the default 800x600 test surface would fall back to the
      // inline view, where `movedBlocksLinesFeature` does not render.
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
      const String original = 'function a() {\n  return 1;\n}\n\n\n\n'
          'function b() {\n  return 2;\n}';
      const String modified = '\n\n\nfunction b() {\n  return 2;\n}\n'
          'function a() {\n  return 1;\n}';
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: original,
              modifiedText: modified,
              showMoves: true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('diff-moved-blocks-lines')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 1200,
            height: 400,
            child: SemiDiffEditor(
              originalText: original,
              modifiedText: modified,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('diff-moved-blocks-lines')),
        findsNothing,
      );
    });

    testWidgets('showMoves renders the caption in an 18px zone on both panes', (
      WidgetTester tester,
    ) async {
      await _pumpMovedDiff(tester, showMoves: true);

      final List<MonacoEditorView> views = _innerViews(tester);
      expect(views, hasLength(2));
      for (int pane = 0; pane < 2; pane++) {
        final List<ViewZoneSpec> movedZones = views[pane]
            .viewZoneController!
            .zones
            .where(
              (ViewZoneSpec zone) =>
                  zone.id.startsWith('diff-moved-block-'),
            )
            .toList();
        expect(movedZones, hasLength(1), reason: 'pane $pane');
        final ViewZoneSpec zone = movedZones.single;
        // `new PlaceholderViewZone(constObservable(startLineNumber - 1), 18)`.
        expect(zone.heightInPx, 18);
        // `PlaceholderViewZone` sets `showInHiddenAreas = true`.
        expect(zone.showInHiddenAreas, isTrue);
        // The caption is rendered by the zone's own builder.
        expect(zone.builder, isNotNull);
      }
      // Original pane: `Code moved to line 7-9`; modified: `... from line 1-3`.
      expect(find.text('Code moved to line 7-9'), findsOneWidget);
      expect(find.text('Code moved from line 1-3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the caption zone is anchored after startLineNumber - 1', (
      WidgetTester tester,
    ) async {
      await _pumpMovedDiff(tester, showMoves: true);
      final List<MonacoEditorView> views = _innerViews(tester);
      final ViewZoneSpec originalZone = views[0].viewZoneController!.zones
          .firstWhere(
            (ViewZoneSpec zone) => zone.id.startsWith('diff-moved-block-'),
          );
      final ViewZoneSpec modifiedZone = views[1].viewZoneController!.zones
          .firstWhere(
            (ViewZoneSpec zone) => zone.id.startsWith('diff-moved-block-'),
          );
      // `computeMoves` reports original [1,4) -> modified [7,10).
      expect(originalZone.afterModelLine, 0);
      expect(modifiedZone.afterModelLine, 6);
      expect(originalZone.id, 'diff-moved-block-original-0');
      expect(modifiedZone.id, 'diff-moved-block-modified-0');
    });

    testWidgets(
      'connector width includes the modified pane split gutter '
      '(infoMod.contentLeft)',
      (WidgetTester tester) async {
        // `movedBlocksLinesFeature.ts:103`: `width = lineAreaLeft +
        // lineAreaWidth + (infoMod.contentLeft - padding)`. The port's
        // modified pane reserves the 35px split gutter (`renderGutterMenu`)
        // on its own left edge before `[glyph][line numbers][text]`, so the
        // connector must span that extra 35px to reach the content edge.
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
        Future<double> widthFor({required bool renderGutterMenu}) async {
          final Size size = Size(1200, 400);
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: SemiDiffEditor(
                  originalText: _movedOriginal,
                  modifiedText: _movedModified,
                  showMoves: true,
                  renderGutterMenu: renderGutterMenu,
                  // The split gutter only renders while the modified pane is
                  // writable (`shouldRenderGutterMenu`).
                  readOnly: false,
                ),
              ),
            ),
          );
          await tester.pump();
          return tester
              .renderObject<RenderBox>(
                find.byKey(const ValueKey<String>('diff-moved-blocks-lines')),
              )
              .size
              .width;
        }

        final double withGutter = await widthFor(renderGutterMenu: true);
        final double withoutGutter = await widthFor(renderGutterMenu: false);
        expect(withGutter - withoutGutter, diffGutterMenuWidth);
        expect(diffGutterMenuWidth, 35);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('showMoves paints a block outline on both panes', (
      WidgetTester tester,
    ) async {
      await _pumpMovedDiff(tester, showMoves: true);
      expect(
        find.byKey(const ValueKey<String>('diff-moved-block-outlines-original')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-moved-block-outlines-modified')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('showMoves off renders neither caption nor outline', (
      WidgetTester tester,
    ) async {
      await _pumpMovedDiff(tester, showMoves: false);
      expect(find.textContaining('Code moved'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('diff-moved-block-outlines-original')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('diff-moved-block-outlines-modified')),
        findsNothing,
      );
      for (final MonacoEditorView view in _innerViews(tester)) {
        expect(
          view.viewZoneController!.zones.where(
            (ViewZoneSpec zone) => zone.id.startsWith('diff-moved-block-'),
          ),
          isEmpty,
        );
      }
    });

    testWidgets('the inline layout renders no moved-block zone', (
      WidgetTester tester,
    ) async {
      // Narrower than `renderSideBySideInlineBreakpoint` (900): the diff falls
      // back to the inline layout, which instantiates no `DiffEditorPane` and
      // therefore materialises no moved-block zone (upstream
      // `showMoves = experimental.showMoves && renderSideBySide`).
      await _pumpMovedDiff(tester, showMoves: true, width: 700);
      expect(find.textContaining('Code moved'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('diff-moved-block-outlines-original')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cursor inside the moved range activates its outline', (
      WidgetTester tester,
    ) async {
      // `setActiveMovedTextFromCursor` (`movedBlocksLinesFeature.ts:215-245`)
      // makes the move under the last focused editor's cursor the active one,
      // and `diffEditorDecorations.ts` adds `currentMove` to its block
      // decoration — painted with `diffEditor.moveActive.border`.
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
        showMoves: true,
        originalController: original,
        modifiedController: modified,
      );
      // No cursor in a moved range yet: no `.currentMove` outline.
      expect(_activeOutlineCount(tester), 0);

      // The modified move lives on lines 7-9; put the cursor on line 8.
      modified.setSelections(<Selection>[
        Selection.collapsed(const Position(8, 1)),
      ]);
      await tester.pump();
      // `diffEditorDecorations.ts` marks the active move on **both** sides
      // (`originalDecorations.push(... 'movedOriginal' + currentMove)` and
      // `modifiedDecorations.push(... 'movedModified' + currentMove)`), so both
      // panes' outlines switch to `diffEditor.moveActive.border`.
      expect(_activeOutlineCount(tester), 2);
      expect(tester.takeException(), isNull);
    });
  });

  group('theme keys', () {
    test('move.border and moveActive.border resolve from the theme', () {
      // `editorColorRegistry` defaults: `diffEditor.move.border` #8b8b8b9c,
      // `diffEditor.moveActive.border` #FFA500.
      expect(
        SemiDiffTheme.light.moveBorder,
        const Color(0x8B8B8B9C),
      );
      expect(
        SemiDiffTheme.light.moveActiveBorder,
        const Color(0xFFFFA500),
      );
    });
  });

  // ---------------------------------------------------------------------------
  // `diffEditorDecorations.ts` moved branch (block decorations).
  // ---------------------------------------------------------------------------

  group('moved block decorations (diffEditorDecorations.ts:105-126)', () {
    test('a move decorates both sides with blockClassName moved*', () {
      final MovedText move = _move(LineRange(3, 6), LineRange(20, 23));
      final MovedBlockDecoration original = MovedBlockDecoration(
        move: move,
        isOriginal: true,
      );
      final MovedBlockDecoration modified = MovedBlockDecoration(
        move: move,
        isOriginal: false,
      );
      // `blockClassName: 'movedOriginal' + (m === activeMovedText ? ' currentMove' : '')`
      expect(original.blockClassName(active: false), 'movedOriginal');
      expect(original.blockClassName(active: true), 'movedOriginal currentMove');
      expect(modified.blockClassName(active: false), 'movedModified');
      expect(
        modified.blockClassName(active: true),
        'movedModified currentMove',
      );
      // The decorated range is `m.lineRangeMapping.<side>.toInclusiveRange()`.
      expect(original.range.startLineNumber, 3);
      expect(original.range.endLineNumberExclusive, 6);
      expect(modified.range.startLineNumber, 20);
      expect(modified.range.endLineNumberExclusive, 23);
    });

    test('blockPadding is [4, 0, 4, 4] on both sides', () {
      // `blockPadding: [MovedBlocksLinesFeature.movedCodeBlockPadding, 0,
      //  movedCodeBlockPadding, movedCodeBlockPadding]` (original) and
      // `blockPadding: [4, 0, 4, 4]` (modified) are the same values:
      // `movedCodeBlockPadding = 4`.
      expect(movedCodeBlockPadding, 4);
      expect(movedBlockDecorationPadding, <double>[4, 0, 4, 4]);
      final MovedText move = _move(LineRange(1, 2), LineRange(3, 4));
      expect(
        MovedBlockDecoration(move: move, isOriginal: true).blockPadding,
        <double>[4, 0, 4, 4],
      );
      expect(
        MovedBlockDecoration(move: move, isOriginal: false).blockPadding,
        <double>[4, 0, 4, 4],
      );
    });

    test('the outline is a 2px border, not a background tint', () {
      // `style.css`: `.monaco-editor .movedOriginal { border: 2px solid
      // var(--vscode-diffEditor-move-border); }` — there is no
      // `background-color` rule for `.movedOriginal` / `.movedModified`, so a
      // moved block is an outline only.
      expect(movedBlockBorderWidth, 2);
    });

    test('the connector path is stroked 2px wide', () {
      // `style.css` `.monaco-diff-editor .moved-blocks-lines path
      // { fill: none; stroke: var(--vscode-diffEditor-move-border);
      //   stroke-width: 2; }` — the polyline is a 2px stroke, not a hairline.
      expect(movedBlockStrokeWidth, 2);
    });

    test('the gutter rectangle is a background knockout', () {
      // `style.css` `.monaco-diff-editor .moved-blocks-lines .arrow-rectangle
      // { fill: var(--vscode-editor-background); }` — the rect that closes the
      // connector's path paints the *editor background*, not the connector
      // colour, so the arrow head reads as a knockout over the gutter text.
      //
      // The rect's geometry comes from `movedBlocksLinesFeature.ts`:
      // `x = right - (glyphMarginWidth + lineNumbersWidth)`, `y = to - 9`,
      // `width = glyphMarginWidth + lineNumbersWidth`, `height = 18`.
      final MovedText move = _move(LineRange(3, 6), LineRange(20, 23));
      final MovedBlocksGeometry? geometry = MovedBlocksGeometry.compute(
        moves: <MovedText>[move],
        originalLineTop: (int line) => (line - 1) * 20.0,
        modifiedLineTop: (int line) => (line - 1) * 20.0,
        originalScrollTop: 0,
        modifiedScrollTop: 0,
        originalVerticalScrollbarWidth: 14,
        modifiedContentLeft: 60,
        rectWidth: 50,
      );
      expect(geometry, isNotNull);
      final MovedBlockConnector line = geometry!.connectors.single;
      // `to` is the modified range centre: lines [20, 23) -> tops 380..440.
      expect(line.to, (380.0 + 440.0) / 2);
      // `rect.setAttribute('y', to - rectHeight / 2)` with rectHeight 18.
      expect(line.rectTop, line.to - 9);
      expect(movedBlockRectHeight, 18);
      expect(geometry.rectWidth, 50);
    });

    test('rect() follows BlockDecorations.render', () {
      // `block.setLeft(contentLeft - paddingLeft)`,
      // `block.setWidth(contentWidth + paddingLeft + paddingRight)`,
      // `block.setTop(top - scrollTop - paddingTop)`,
      // `block.setHeight(bottom - top + paddingTop + paddingBottom)`.
      //
      // Range [3, 6): `top = getVerticalOffsetForLineNumber(3, true)` and
      // `bottom = getVerticalOffsetAfterLineNumber(5, true)`.
      final MovedText move = _move(LineRange(3, 6), LineRange(20, 23));
      final MovedBlockDecoration decoration = MovedBlockDecoration(
        move: move,
        isOriginal: true,
      );
      // 20px rows: line 3 top = 40, line 5 bottom = 100.
      double lineTop(int line) => (line - 1) * 20.0;
      double lineBottom(int line) => line * 20.0;
      final Rect? rect = decoration.rect(
        lineTop: lineTop,
        lineBottom: lineBottom,
        scrollTop: 10,
        contentLeft: 60,
        contentWidth: 400,
      );
      expect(rect, isNotNull);
      // padding = [top 4, right 0, bottom 4, left 4].
      expect(rect!.left, 60 - 4);
      expect(rect.width, 400 + 4 + 0);
      expect(rect.top, 40 - 10 - 4);
      // height = (100 - 40) + 4 + 4.
      expect(rect.height, 60 + 4 + 4);
    });

    test('rect() is null for an empty moved range', () {
      // `lineRangeMapping.<side>.toInclusiveRange()` is `null` for an empty
      // range, so upstream never decorates it.
      final MovedText move = _move(LineRange(3, 3), LineRange(20, 23));
      expect(
        MovedBlockDecoration(move: move, isOriginal: true).rect(
          lineTop: (int line) => 0,
          lineBottom: (int line) => 20,
          scrollTop: 0,
          contentLeft: 60,
          contentWidth: 400,
        ),
        isNull,
      );
    });

    test('the outline colour switches on .currentMove', () {
      // `style.css`:
      //   `.monaco-editor .movedOriginal  { border: 2px solid var(--vscode-diffEditor-move-border); }`
      //   `.monaco-editor .movedOriginal.currentMove { border: 2px solid var(--vscode-diffEditor-moveActive-border); }`
      const Color moveBorder = Color(0x8B8B8B9C);
      const Color moveActiveBorder = Color(0xFFFFA500);
      expect(
        movedBlockOutlineColor(
          active: false,
          moveBorder: moveBorder,
          moveActiveBorder: moveActiveBorder,
        ),
        moveBorder,
      );
      expect(
        movedBlockOutlineColor(
          active: true,
          moveBorder: moveBorder,
          moveActiveBorder: moveActiveBorder,
        ),
        moveActiveBorder,
      );
    });

    test('the projection generates one decoration per side per move', () {
      final DiffModel model = DiffModel.compute(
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
      expect(model.moves, hasLength(1));
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedBlocks: <MovedBlockPlaceholder>[
          for (final MovedText move in model.moves)
            MovedBlockPlaceholder(
              move: move,
              originalAfterModelLine:
                  move.lineRangeMapping.original.startLineNumber - 1,
              modifiedAfterModelLine:
                  move.lineRangeMapping.modified.startLineNumber - 1,
            ),
        ],
      );
      expect(projections.original.movedBlockDecorations, hasLength(1));
      expect(projections.modified.movedBlockDecorations, hasLength(1));
      final MovedBlockDecoration original =
          projections.original.movedBlockDecorations.single;
      final MovedBlockDecoration modified =
          projections.modified.movedBlockDecorations.single;
      expect(original.isOriginal, isTrue);
      expect(modified.isOriginal, isFalse);
      // `computeMoves` reports original [1,4) -> modified [7,10).
      expect(original.range.startLineNumber, 1);
      expect(original.range.endLineNumberExclusive, 4);
      expect(modified.range.startLineNumber, 7);
      expect(modified.range.endLineNumberExclusive, 10);
    });

    test('showMoves off -> no decorations at all', () {
      final DiffModel model = DiffModel.compute(
        originalLines: const <String>[
          'function a() {', '  return 1;', '}', '', '', '',
          'function b() {', '  return 2;', '}',
        ],
        modifiedLines: const <String>[
          '', '', '', 'function b() {', '  return 2;', '}',
          'function a() {', '  return 1;', '}',
        ],
      );
      expect(model.moves, isEmpty);
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
      );
      expect(projections.original.movedBlockDecorations, isEmpty);
      expect(projections.modified.movedBlockDecorations, isEmpty);
      expect(projections.original.movedBlockZones, isEmpty);
      expect(projections.modified.movedBlockZones, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // `MovedBlockOverlayWidget` caption inside the 18 px placeholder zone.
  // ---------------------------------------------------------------------------

  group('moved block zone caption (movedBlocksLinesFeature.ts:297-345)', () {
    test('each side gets an 18px zone anchored after startLineNumber - 1', () {
      final DiffModel model = DiffModel.compute(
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
      final projections = buildDiffEditorSideProjections(
        model: model,
        theme: _theme,
        lineHeight: 20,
        movedBlocks: <MovedBlockPlaceholder>[
          for (final MovedText move in model.moves)
            MovedBlockPlaceholder(
              move: move,
              originalAfterModelLine:
                  move.lineRangeMapping.original.startLineNumber - 1,
              modifiedAfterModelLine:
                  move.lineRangeMapping.modified.startLineNumber - 1,
            ),
        ],
      );
      final DiffMovedBlockZone original =
          projections.original.movedBlockZones.single;
      final DiffMovedBlockZone modified =
          projections.modified.movedBlockZones.single;
      // `new PlaceholderViewZone(constObservable(startLineNumber - 1), 18)`.
      expect(original.afterModelLine, 0);
      expect(modified.afterModelLine, 6);
      expect(original.heightPx, 18);
      expect(modified.heightPx, 18);
      expect(movedBlockZoneHeight, 18);
      // `MovedBlockOverlayWidget`'s `_kind` picks the wording.
      expect(original.text, 'Code moved to line 7-9');
      expect(modified.text, 'Code moved from line 1-3');
      // The zone ids are stable and side-qualified.
      expect(original.zoneId, 'diff-moved-block-original-0');
      expect(modified.zoneId, 'diff-moved-block-modified-0');
    });

    test('the "with changes" wording reaches the zone', () {
      final MovedText move =
          _move(LineRange(1, 3), LineRange(4, 6), withChanges: true);
      final projections = buildDiffEditorSideProjections(
        model: DiffModel.compute(
          originalLines: const <String>['a', 'b', 'c', 'd', 'e'],
          modifiedLines: const <String>['a', 'b', 'c', 'd', 'e'],
        ),
        theme: _theme,
        lineHeight: 20,
        movedBlocks: <MovedBlockPlaceholder>[
          MovedBlockPlaceholder(
            move: move,
            originalAfterModelLine: 0,
            modifiedAfterModelLine: 3,
          ),
        ],
      );
      expect(
        projections.original.movedBlockZones.single.text,
        'Code moved with changes to line 4-5',
      );
      expect(
        projections.modified.movedBlockZones.single.text,
        'Code moved with changes from line 1-2',
      );
    });

    test('a move at line 1 anchors the original zone before line 1', () {
      // `startLineNumber - 1 == 0` is upstream's "before the first line".
      final MovedText move = _move(LineRange(1, 2), LineRange(9, 10));
      final MovedBlockPlaceholder placeholder = MovedBlockPlaceholder(
        move: move,
        originalAfterModelLine: 0,
        modifiedAfterModelLine: 8,
      );
      expect(placeholder.afterModelLineFor(isOriginal: true), 0);
      expect(placeholder.afterModelLineFor(isOriginal: false), 8);
    });
  });
}
