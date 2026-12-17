// Upstream-derived tests for `DiffEditorViewModel.serializeState` /
// `restoreSerializedState` and the `IDiffEditorViewState.modelState` slot.
//
// Expectations come from VS Code `bfbf12b35b9` (1.148.0):
//   * `browser/widget/diffEditor/diffEditorViewModel.ts`:
//     `serializeState()` returns
//     `{ collapsedRegions: regions.map(r => ({ range: r.getHiddenModifiedRange(undefined).serialize() })) }`,
//     `restoreSerializedState(state)` maps each serialized range onto the
//     unchanged region whose `modifiedUnchangedRange.intersect(range)` is
//     non-empty and calls `setHiddenModifiedRange(range)`;
//   * `common/core/ranges/lineRange.ts` `LineRange.serialize()` →
//     `{ startLineNumber, endLineNumberExclusive }`;
//   * `browser/widget/diffEditor/diffEditorWidget.ts` `saveViewState()` stores
//     `this._diffModel.get()?.serializeState()` as `modelState` and
//     `restoreViewState()` calls `restoreSerializedState` after restoring the
//     two inner editors — only when the saved `modelState` is truthy;
//   * `DiffEditorWidget.collapseAllUnchangedRegions()` /
//     `showAllUnchangedRegions()` (`diffEditor.collapseAllUnchangedRegions` /
//     `diffEditor.showAllUnchangedRegions`) collapse / reveal every unchanged
//     region.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_model_state.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_pane.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart'
    show clearFontMeasurementCache;

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 400, child: child),
    ),
  ),
);

/// 40 lines with a single change on the last line: exactly one collapsible
/// unchanged run (lines 1..39 keep 3 context lines at the change and hide the
/// 33-line middle, `UnchangedRegion.fromDiffs`).
const List<String> _originalLines = <String>[
  'line 1',
  'line 2',
  'line 3',
  'line 4',
  'line 5',
  'line 6',
  'line 7',
  'line 8',
  'line 9',
  'line 10',
  'line 11',
  'line 12',
  'line 13',
  'line 14',
  'line 15',
  'line 16',
  'line 17',
  'line 18',
  'line 19',
  'line 20',
  'line 21',
  'line 22',
  'line 23',
  'line 24',
  'line 25',
  'line 26',
  'line 27',
  'line 28',
  'line 29',
  'line 30',
  'line 31',
  'line 32',
  'line 33',
  'line 34',
  'line 35',
  'line 36',
  'line 37',
  'line 38',
  'line 39',
  'line 40',
];

const List<String> _modifiedLines = <String>[
  'line 1',
  'line 2',
  'line 3',
  'line 4',
  'line 5',
  'line 6',
  'line 7',
  'line 8',
  'line 9',
  'line 10',
  'line 11',
  'line 12',
  'line 13',
  'line 14',
  'line 15',
  'line 16',
  'line 17',
  'line 18',
  'line 19',
  'line 20',
  'line 21',
  'line 22',
  'line 23',
  'line 24',
  'line 25',
  'line 26',
  'line 27',
  'line 28',
  'line 29',
  'line 30',
  'line 31',
  'line 32',
  'line 33',
  'line 34',
  'line 35',
  'line 36',
  'line 37',
  'line 38',
  'line 39',
  'line 40 changed',
];

String _text(List<String> lines) => lines.join('\n');

void main() {
  setUp(() {
    clearFontMeasurementCache();
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 800);
    view.devicePixelRatio = 1.0;
  });
  tearDown(() {
    final TestFlutterView view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
    clearFontMeasurementCache();
  });

  group('DiffEditorModelState serialization shapes', () {
    test('a collapsed region serializes its hidden modified line range', () {
      final DiffEditorModelState state =
          DiffEditorModelState.fromHiddenModifiedRanges(<LineRange>[
            LineRange(4, 37),
          ]);
      expect(state.toJson(), <String, Object?>{
        'collapsedRegions': <Object?>[
          <String, Object?>{
            'range': <String, Object?>{
              'startLineNumber': 4,
              'endLineNumberExclusive': 37,
            },
          },
        ],
      });
      expect(state.collapsedLineRanges.single, LineRange(4, 37));
    });

    test('empty and absent region lists stay distinct', () {
      const DiffEditorModelState absent = DiffEditorModelState();
      const DiffEditorModelState empty = DiffEditorModelState(
        collapsedRegions: <DiffCollapsedRegion>[],
      );
      // Upstream `collapsedRegions` is `undefined` without a diff model and an
      // empty array when every region is revealed.
      expect(absent.collapsedRegions, isNull);
      expect(empty.collapsedRegions, isEmpty);
      expect(absent, isNot(empty));
      expect(absent.toJson()['collapsedRegions'], isNull);
      expect(empty.toJson()['collapsedRegions'], isEmpty);
    });

    test('toJson / fromJson round-trip the upstream shape', () {
      final DiffEditorModelState state =
          DiffEditorModelState.fromHiddenModifiedRanges(<LineRange>[
            LineRange(2, 5),
            LineRange(10, 12),
          ]);
      final DiffEditorModelState decoded = DiffEditorModelState.fromJson(
        state.toJson(),
      );
      expect(decoded, state);
      expect(decoded.collapsedLineRanges, <LineRange>[
        LineRange(2, 5),
        LineRange(10, 12),
      ]);
    });
  });

  group('modelState without a mounted widget', () {
    test('saveViewState reports null and commands are no-ops', () {
      final Monaco monaco = Monaco();
      addTearDown(monaco.dispose);
      final MonacoModel original = monaco.createModel(
        id: 'original.txt',
        text: _text(_originalLines),
      );
      final MonacoModel modified = monaco.createModel(
        id: 'modified.txt',
        text: _text(_modifiedLines),
      );
      final MonacoDiffEditor diff = monaco.createDiffEditor(
        original: original,
        modified: modified,
        diffOptions: DiffEditorOptions(
          hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
            enabled: true,
          ),
        ),
      );
      addTearDown(diff.dispose);

      // No view model exists headlessly, like `this._diffModel.get()` being
      // undefined upstream before a widget is mounted.
      expect(diff.saveViewState().modelState, isNull);
      expect(diff.modelStateHandle.isAttached, isFalse);
      expect(diff.modelStateHandle.saveModelState(), isNull);
      expect(diff.collapseAllUnchangedRegions(), isFalse);
      expect(diff.showAllUnchangedRegions(), isFalse);
      expect(diff.modelStateHandle.restoreModelState(null), isFalse);
    });
  });

  group('mounted widget publishes and restores the unchanged-region state', () {
    late Monaco monaco;
    late MonacoDiffEditor diff;

    Future<void> pumpEditor(WidgetTester tester, {double width = 1000}) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                height: 400,
                child: SemiDiffEditor(
                  originalText: _text(_originalLines),
                  modifiedText: _text(_modifiedLines),
                  hideUnchangedRegions: true,
                  // One top-strip click reveals the whole run (`revealLineCount`
                  // >= the 32 hidden lines) instead of the default 20.
                  revealLineCount: 40,
                  useInlineViewWhenSpaceIsLimited: false,
                  renderSideBySideInlineBreakpoint: 100,
                  modelStateHandle: diff.modelStateHandle,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Finder bands(String side) => find.byKey(
      ValueKey<String>('diff-unchanged-band-$side'),
    );

    setUp(() {
      monaco = Monaco();
      final MonacoModel original = monaco.createModel(
        id: 'original.txt',
        text: _text(_originalLines),
      );
      final MonacoModel modified = monaco.createModel(
        id: 'modified.txt',
        text: _text(_modifiedLines),
      );
      diff = monaco.createDiffEditor(
        original: original,
        modified: modified,
        diffOptions: DiffEditorOptions(
          hideUnchangedRegions: DiffHideUnchangedRegionsOptions(
            enabled: true,
          ),
        ),
      );
    });

    tearDown(() {
      diff.dispose();
      monaco.dispose();
    });

    testWidgets('saveViewState captures the collapsed hidden modified range', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      expect(bands('original'), findsOneWidget);
      expect(bands('modified'), findsOneWidget);

      expect(diff.modelStateHandle.isAttached, isTrue);
      final DiffEditorViewState state = diff.saveViewState();
      final DiffEditorModelState? modelState = state.modelState;
      expect(modelState, isNotNull);
      final List<LineRange> ranges = modelState!.collapsedLineRanges;
      expect(ranges, hasLength(1));
      // The run touches the document start, so `UnchangedRegion.fromDiffs`
      // keeps the 3 context lines at the side touching the change only: the
      // hidden middle starts at modified line 1 and ends before line 37
      // (lines 37..39 are the context of the change on line 40).
      expect(ranges.single.startLineNumber, 1);
      expect(ranges.single.endLineNumberExclusive, 37);
    });

    testWidgets('expanding the band removes it from the saved state', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      expect(bands('original'), findsOneWidget);

      // `UnchangedRegion.showMoreAbove`-style unfold: the top strip reveals
      // `revealLineCount` lines, which covers the whole 32-line run here.
      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-0')),
      );
      await tester.pump();
      await tester.pump();
      expect(bands('original'), findsNothing);
      expect(bands('modified'), findsNothing);

      final DiffEditorModelState? expanded =
          diff.saveViewState().modelState;
      expect(expanded, isNotNull);
      expect(expanded!.collapsedRegions, isEmpty);
    });

    testWidgets('restoreViewState re-collapses the saved run', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      final DiffEditorViewState collapsedState = diff.saveViewState();
      expect(collapsedState.modelState, isNotNull);

      await tester.tap(
        find.byKey(const ValueKey<String>('diff-reveal-above-original-0')),
      );
      await tester.pump();
      await tester.pump();
      expect(bands('original'), findsNothing);

      diff.restoreViewState(collapsedState);
      await tester.pump();
      expect(bands('original'), findsOneWidget);
      expect(bands('modified'), findsOneWidget);
      // The restored state round-trips: the hidden range is the same one.
      expect(
        diff.saveViewState().modelState!.collapsedLineRanges,
        collapsedState.modelState!.collapsedLineRanges,
      );
    });

    testWidgets('an empty collapsedRegions list leaves every run untouched', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      expect(bands('original'), findsOneWidget);

      final DiffEditorViewState saved = diff.saveViewState();
      diff.restoreViewState(
        DiffEditorViewState(
          original: saved.original,
          modified: saved.modified,
          modelState: const DiffEditorModelState(
            collapsedRegions: <DiffCollapsedRegion>[],
          ),
        ),
      );
      await tester.pump();
      // 1:1: `DiffEditorViewModel.restoreSerializedState` only applies the
      // serialized ranges to the regions that intersect them — an empty list
      // matches nothing and changes nothing.
      expect(bands('original'), findsOneWidget);
    });

    testWidgets('restoreViewState without modelState leaves the runs alone', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      final DiffEditorViewState saved = diff.saveViewState();
      diff.restoreViewState(
        DiffEditorViewState(original: saved.original, modified: saved.modified),
      );
      await tester.pump();
      // Upstream only restores when `diffEditorState.modelState` is truthy.
      expect(bands('original'), findsOneWidget);
    });

    testWidgets('showAll then collapseAll toggles every unchanged region', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      expect(bands('original'), findsOneWidget);

      expect(diff.showAllUnchangedRegions(), isTrue);
      await tester.pump();
      expect(bands('original'), findsNothing);
      expect(diff.saveViewState().modelState!.collapsedRegions, isEmpty);

      expect(diff.collapseAllUnchangedRegions(), isTrue);
      await tester.pump();
      expect(bands('original'), findsOneWidget);
      expect(diff.saveViewState().modelState!.collapsedRegions, hasLength(1));
    });

    testWidgets('the handle detaches when the widget unmounts', (
      WidgetTester tester,
    ) async {
      await pumpEditor(tester);
      expect(diff.modelStateHandle.isAttached, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(diff.modelStateHandle.isAttached, isFalse);
      expect(diff.saveViewState().modelState, isNull);
      expect(diff.collapseAllUnchangedRegions(), isFalse);
    });
  });
}
