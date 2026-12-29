// Tests for the public `setHiddenAreas` / `getHiddenAreas` /
// `onDidChangeHiddenAreas` surface (`MON-CORE-02` D5 residual
// "`setHiddenAreas`（仅 diff pane）": the API used to exist only inside the
// diff pane's projection).
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/browser/editorBrowser.ts:835`
//    (`readonly onDidChangeHiddenAreas: Event<void>`) and `:1146`
//    (`setHiddenAreas(ranges: IRange[], source?: unknown): void;`).
//  * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:206-207`
//    (the `_onDidChangeHiddenAreas` emitter), `:637-639` (`setHiddenAreas` ->
//    `viewModel.setHiddenAreas(ranges.map(Range.lift(r)), source, forceUpdate)`),
//    `:1807-1808` (fires `_onDidChangeHiddenAreas` on the outgoing
//    `HiddenAreasChangedEvent`).
//  * `src/vs/editor/common/viewModel/viewModelImpl.ts:595-633`
//    (`setHiddenAreas(ranges, source, forceUpdate)`: per-source
//    `hiddenAreasModel.setHiddenAreas`, merged ranges, rebuild only when the
//    merged set changed or `forceUpdate`, `HiddenAreasChangedEvent` only when
//    the line mapping changed), `:654-656` (`getHiddenAreas()`),
//    `:1395` (`HiddenAreasModel.hiddenAreas = new Map<unknown, Range[]>()`).
//  * `src/vs/editor/common/viewModel/viewModelLines.ts:172`
//    (`getHiddenAreas()`), `:178-200` (`setHiddenAreas` validates + normalises
//    and returns whether anything changed), `:1035-1060` (`normalizeLineRanges`:
//    sorted, overlapping/adjacent runs merged, every run rewritten to
//    `Range(start, 1, end, 1)`).
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollProvider.ts:103,
//    228` (`onDidChangeHiddenAreas -> update()`; candidates filtered against
//    `viewModel.getHiddenAreas()`).
//  * `src/vs/editor/common/model/textModel.ts:1110-1122` (`validateRange`
//    clamps an `IRange`'s lines to `[1, lineCount]`).
//
// Public surface under test (the port's `getLayoutInfo()` layering, wave173):
//  * `SemiCodeEditorStateOf.setHiddenAreas` / `getHiddenAreas` /
//    `onDidChangeHiddenAreas` (state facade, `tester.state<...>`);
//  * `SemiCodeEditorHandle.setHiddenAreas` / `getHiddenAreas` /
//    `onDidChangeHiddenAreas` (imperative handle; detached -> no-op / `[]`);
//  * `ViewModel.setHiddenAreas(areas, source:, forceUpdate:)` /
//    `ViewModel.getHiddenAreas()` (the projection layer, directly).
//
// The widget tests observe the projection through the public
// `SemiCodeEditorHandle.visibleRanges` (`getVisibleRangesPlusViewportAboveBelow`):
// every hidden line splits one visible run into two.
//
// Needs the clone-only `semi_code_editor.dart` hunk (`/tmp/wave174-bb-semi.diff`).

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line ${i + 1}').join('\n');

typedef _Span = ({int startLineNumber, int endLineNumberExclusive});

// --- Model-layer harness -----------------------------------------------------

class _Vm {
  _Vm(int lineCount) {
    final Document document = Document.create(_lines(lineCount));
    model = TextModel.wrap(document);
    viewModel = ViewModel(model);
  }

  late final TextModel model;
  late final ViewModel viewModel;

  void dispose() {
    viewModel.dispose();
    model.dispose();
  }
}

/// The view lines' model line numbers, i.e. which model lines survived the
/// projection.
List<int> _projectedModelLines(ViewModel viewModel) => <int>[
  for (final ViewLine line in viewModel.viewLines) line.modelLineNumber,
];

// --- Widget harness -----------------------------------------------------------

Widget _host(Widget child, {double width = 600, double height = 600}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: width, height: height, child: child),
        ),
      ),
    );

({SemiCodeEditorHandle handle, MonacoEditorController controller}) _editor({
  String? text,
  String languageId = 'plaintext',
}) {
  final MonacoEditorController controller = MonacoEditorController(
    text: text ?? _lines(10),
    languageId: languageId,
  );
  final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
  addTearDown(controller.dispose);
  addTearDown(handle.dispose);
  return (handle: handle, controller: controller);
}

Future<void> _pump(
  WidgetTester tester, {
  required SemiCodeEditorHandle handle,
  required MonacoEditorController controller,
  double height = 600,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, handle: handle),
      height: height,
    ),
  );
  await tester.pump();
}

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

/// The visible model runs the editor reports
/// (`SemiCodeEditorHandle.visibleRanges` -> `getVisibleRangesPlusViewportAboveBelow`):
/// the tests use a document that fits the viewport entirely, so each hidden
/// line splits one run into two and the runs spell out exactly which model
/// lines still have a view line.
List<(int, int)> _visibleRuns(SemiCodeEditorHandle handle) => <(int, int)>[
  for (final Range range in handle.visibleRanges)
    (range.startLineNumber, range.endLineNumber),
];

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group(
    'ViewModel.setHiddenAreas / getHiddenAreas (viewModelImpl.ts:595-633)',
    () {
      test('a single-line range hides exactly that line', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);

        expect(
          vm.viewModel.setHiddenAreas(<_Span>[
            (startLineNumber: 3, endLineNumberExclusive: 4),
          ]),
          isTrue,
        );
        expect(vm.viewModel.hiddenAreas, <int>{3});
        expect(vm.viewModel.getLineCount(), 9);
        expect(vm.viewModel.getHiddenAreas(), <Range>[Range(3, 1, 3, 1)]);
        // The hidden line has no view line of its own: `_modelToViewFirst[3]`
        // is -1, so no row carries it and the mapping jumps over it.
        expect(_projectedModelLines(vm.viewModel), isNot(contains(3)));
        expect(_projectedModelLines(vm.viewModel).length, 9);
        expect(vm.viewModel.getModelLineNumber(3), 4);
        expect(vm.viewModel.modelToViewLine(3), 2);
      });

      test('a multi-line range hides the whole span', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);

        expect(
          vm.viewModel.setHiddenAreas(<_Span>[
            (startLineNumber: 3, endLineNumberExclusive: 7),
          ]),
          isTrue,
        );
        expect(vm.viewModel.hiddenAreas, <int>{3, 4, 5, 6});
        expect(vm.viewModel.getLineCount(), 6);
        expect(vm.viewModel.getHiddenAreas(), <Range>[Range(3, 1, 6, 1)]);
        expect(_projectedModelLines(vm.viewModel), <int>[1, 2, 7, 8, 9, 10]);
      });

      test('overlapping and out-of-order areas merge into one run', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);

        expect(
          vm.viewModel.setHiddenAreas(<_Span>[
            (startLineNumber: 5, endLineNumberExclusive: 8),
            (startLineNumber: 1, endLineNumberExclusive: 3),
            (startLineNumber: 2, endLineNumberExclusive: 5),
          ]),
          isTrue,
        );
        // 1..2 + 2..4 + 5..7 -> the merged run 1..7 (normalizeLineRanges).
        expect(vm.viewModel.hiddenAreas, <int>{1, 2, 3, 4, 5, 6, 7});
        expect(vm.viewModel.getLineCount(), 3);
        expect(vm.viewModel.getHiddenAreas(), <Range>[Range(1, 1, 7, 1)]);
        expect(_projectedModelLines(vm.viewModel), <int>[8, 9, 10]);
      });

      test('an empty list clears the hidden lines again', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);
        vm.viewModel.setHiddenAreas(<_Span>[
          (startLineNumber: 3, endLineNumberExclusive: 7),
        ]);
        expect(vm.viewModel.getLineCount(), 6);

        expect(vm.viewModel.setHiddenAreas(const <_Span>[]), isTrue);
        expect(vm.viewModel.hiddenAreas, isEmpty);
        expect(vm.viewModel.getHiddenAreas(), isEmpty);
        expect(vm.viewModel.getLineCount(), 10);
      });

      test(
        'an unchanged set reports no change and leaves the projection clean',
        () {
          final _Vm vm = _Vm(10);
          addTearDown(vm.dispose);
          const List<_Span> area = <_Span>[
            (startLineNumber: 3, endLineNumberExclusive: 4),
          ];
          vm.viewModel.setHiddenAreas(area);
          vm.viewModel.markClean();

          // Same lines again: upstream's `mergedRanges === previousHiddenAreas`
          // short-circuit, so nothing is rebuilt.
          expect(vm.viewModel.setHiddenAreas(area), isFalse);
          expect(vm.viewModel.isDirty, isFalse);
          expect(vm.viewModel.getHiddenAreas(), <Range>[Range(3, 1, 3, 1)]);
        },
      );

      test(
        'forceUpdate rebuilds an unchanged set but still reports no change',
        () {
          final _Vm vm = _Vm(10);
          addTearDown(vm.dispose);
          const List<_Span> area = <_Span>[
            (startLineNumber: 3, endLineNumberExclusive: 4),
          ];
          vm.viewModel.setHiddenAreas(area);
          vm.viewModel.markClean();

          expect(vm.viewModel.setHiddenAreas(area, forceUpdate: true), isFalse);
          // `viewModelImpl.ts:595-598`: the rebuild runs although the merged
          // set is identical...
          expect(vm.viewModel.isDirty, isTrue);
          // ...but `lineMappingChanged` stays false, so no
          // `HiddenAreasChangedEvent` is emitted for it.
          expect(vm.viewModel.getLineCount(), 9);
          expect(vm.viewModel.getHiddenAreas(), <Range>[Range(3, 1, 3, 1)]);
        },
      );

      test(
        'one source replaces only its own ranges (hiddenAreasModel, :1395)',
        () {
          final _Vm vm = _Vm(10);
          addTearDown(vm.dispose);
          const List<_Span> none = <_Span>[];

          expect(
            vm.viewModel.setHiddenAreas(<_Span>[
              (startLineNumber: 3, endLineNumberExclusive: 5),
            ], source: 'regions'),
            isTrue,
          );
          expect(
            vm.viewModel.setHiddenAreas(<_Span>[
              (startLineNumber: 8, endLineNumberExclusive: 10),
            ], source: 'other'),
            isTrue,
          );
          expect(vm.viewModel.hiddenAreas, <int>{3, 4, 8, 9});
          expect(vm.viewModel.getHiddenAreas(), <Range>[
            Range(3, 1, 4, 1),
            Range(8, 1, 9, 1),
          ]);

          // Replacing `regions` must not touch `other`'s contribution.
          expect(
            vm.viewModel.setHiddenAreas(<_Span>[
              (startLineNumber: 1, endLineNumberExclusive: 2),
            ], source: 'regions'),
            isTrue,
          );
          expect(vm.viewModel.hiddenAreas, <int>{1, 8, 9});

          // Clearing one source keeps the other's lines.
          expect(vm.viewModel.setHiddenAreas(none, source: 'regions'), isTrue);
          expect(vm.viewModel.hiddenAreas, <int>{8, 9});
          expect(vm.viewModel.getHiddenAreas(), <Range>[Range(8, 1, 9, 1)]);

          // A caller with no `source` shares the `null` entry (upstream's
          // `undefined` key) and cannot disturb a named source. Its very
          // first (empty) set leaves the merged set identical, so — like
          // upstream's `mergedRanges === previousHiddenAreas` — there is
          // nothing to report.
          expect(vm.viewModel.setHiddenAreas(none), isFalse);
          expect(vm.viewModel.hiddenAreas, <int>{8, 9});
          expect(vm.viewModel.setHiddenAreas(none, source: 'other'), isTrue);
          expect(vm.viewModel.hiddenAreas, isEmpty);
        },
      );

      test('getHiddenAreas normalises columns and merges adjacent runs', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);

        // The caller's columns are irrelevant: `normalizeLineRanges`
        // (`viewModelLines.ts:1051,1058`) rewrites every run to
        // `Range(start, 1, end, 1)`.
        vm.viewModel.setHiddenAreas(<_Span>[
          (startLineNumber: 2, endLineNumberExclusive: 3),
        ]);
        expect(vm.viewModel.getHiddenAreas(), <Range>[Range(2, 1, 2, 1)]);

        // 4..5 + 5..6 (two areas of a second source) come back as one run,
        // while the first source's line 2 stays its own range.
        vm.viewModel.setHiddenAreas(<_Span>[
          (startLineNumber: 4, endLineNumberExclusive: 6),
          (startLineNumber: 5, endLineNumberExclusive: 7),
        ], source: 'second');
        expect(vm.viewModel.getHiddenAreas(), <Range>[
          Range(2, 1, 2, 1),
          Range(4, 1, 6, 1),
        ]);
        expect(
          vm.viewModel
              .getHiddenAreas()
              .map((Range range) => range.startColumn)
              .toList(),
          <int>[1, 1],
        );
      });

      test('folding and explicit hidden areas merge in the projection', () {
        final _Vm vm = _Vm(10);
        addTearDown(vm.dispose);
        // Fold 3..6 collapsed: the head row (3) stays, 4..6 vanish.
        vm.viewModel.setCollapsedRegions(<FoldingRegion>[
          const FoldingRegion(startLine: 3, endLine: 6, isCollapsed: true),
        ]);
        // Plus an explicit hidden area 7..8 (the diff pane's path).
        vm.viewModel.setHiddenAreas(<_Span>[
          (startLineNumber: 7, endLineNumberExclusive: 9),
        ]);

        // View lines: 1, 2, 3 (head), 9, 10.
        expect(vm.viewModel.getLineCount(), 5);
        expect(_projectedModelLines(vm.viewModel), <int>[1, 2, 3, 9, 10]);
        // Both kinds of hidden line map to the nearest visible line above...
        expect(vm.viewModel.modelToViewLine(4), 3); // folded body
        expect(vm.viewModel.modelToViewLine(7), 3); // explicitly hidden
        expect(vm.viewModel.modelToViewLine(9), 4);
        // ...but `getHiddenAreas()` lists only the explicit hidden areas:
        // folding is not a hidden-area decoration upstream.
        expect(vm.viewModel.getHiddenAreas(), <Range>[Range(7, 1, 8, 1)]);
      });
    },
  );

  group('setHiddenAreas()/getHiddenAreas() public API', () {
    testWidgets('a detached handle is a safe no-op and reports no ranges', (
      WidgetTester tester,
    ) async {
      final SemiCodeEditorHandle handle = SemiCodeEditorHandle();
      int events = 0;
      handle.onDidChangeHiddenAreas.addListener(() => events++);
      addTearDown(handle.dispose);
      expect(handle.isAttached, isFalse);

      handle.setHiddenAreas(<Range>[Range(2, 1, 2, 1)]);
      expect(handle.getHiddenAreas(), isEmpty);
      expect(events, 0);
    });

    testWidgets(
      'IRange -> line spans: single, multi, overlapping, out of order, '
      'empty clears',
      (WidgetTester tester) async {
        final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
        e = _editor();
        await _pump(tester, handle: e.handle, controller: e.controller);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 10)]);

        // Single line.
        e.handle.setHiddenAreas(<Range>[Range(3, 1, 3, 1)]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 2), (4, 10)]);
        expect(e.handle.getHiddenAreas(), <Range>[Range(3, 1, 3, 1)]);

        // A second call through the same (default) source *replaces* the
        // first one's ranges: the multi-line span 5..7.
        e.handle.setHiddenAreas(<Range>[Range(5, 1, 7, 1)]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 4), (8, 10)]);
        expect(e.handle.getHiddenAreas(), <Range>[Range(5, 1, 7, 1)]);

        // Overlapping + out-of-order in one call merge into one run
        // (`normalizeLineRanges`), still replacing the `null` source.
        e.handle.setHiddenAreas(<Range>[
          Range(6, 1, 9, 1),
          Range(1, 1, 2, 1),
          Range(2, 1, 4, 1),
        ]);
        expect(_visibleRuns(e.handle), <(int, int)>[(5, 5), (10, 10)]);
        expect(e.handle.getHiddenAreas(), <Range>[
          Range(1, 1, 4, 1),
          Range(6, 1, 9, 1),
        ]);

        // Empty list clears.
        e.handle.setHiddenAreas(const <Range>[]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 10)]);
        expect(e.handle.getHiddenAreas(), isEmpty);
      },
    );

    testWidgets(
      'ranges outside the document clamp like TextModel.validateRange',
      (WidgetTester tester) async {
        final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
        e = _editor();
        await _pump(tester, handle: e.handle, controller: e.controller);

        // An end corner past EOF clamps onto the last line (validateRange,
        // `textModel.ts:1110-1122`), so lines 9 and 10 hide.
        e.handle.setHiddenAreas(<Range>[Range(9, 1, 99, 1)]);
        expect(e.handle.getHiddenAreas(), <Range>[Range(9, 1, 10, 1)]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 8)]);

        // A range entirely past EOF collapses onto the boundary line too.
        e.handle.setHiddenAreas(const <Range>[]);
        e.handle.setHiddenAreas(<Range>[Range(99, 1, 99, 1)]);
        expect(e.handle.getHiddenAreas(), <Range>[Range(10, 1, 10, 1)]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 9)]);
      },
    );

    testWidgets('getHiddenAreas() round-trips the lines that are hidden', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editor();
      await _pump(tester, handle: e.handle, controller: e.controller);

      // Upstream's stored shape round-trips exactly: `normalizeLineRanges`
      // writes `Range(start, 1, end, 1)`, so those are the ranges back out.
      e.handle.setHiddenAreas(<Range>[Range(2, 1, 3, 1), Range(6, 1, 6, 1)]);
      expect(e.handle.getHiddenAreas(), <Range>[
        Range(2, 1, 3, 1),
        Range(6, 1, 6, 1),
      ]);
      expect(_visibleRuns(e.handle), <(int, int)>[(1, 1), (4, 5), (7, 10)]);

      // Narrow columns are normalised to `1..1` on the way back, exactly like
      // upstream's hidden-area decorations.
      e.handle.setHiddenAreas(const <Range>[]);
      e.handle.setHiddenAreas(<Range>[Range(2, 1, 3, 5)]);
      expect(e.handle.getHiddenAreas(), <Range>[Range(2, 1, 3, 1)]);
      expect(_visibleRuns(e.handle), <(int, int)>[(1, 1), (4, 10)]);
    });

    testWidgets('onDidChangeHiddenAreas fires once per real change only', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editor();
      await _pump(tester, handle: e.handle, controller: e.controller);
      final SemiCodeEditorStateOf state = _state(tester);

      int handleEvents = 0;
      int stateEvents = 0;
      e.handle.onDidChangeHiddenAreas.addListener(() => handleEvents++);
      state.onDidChangeHiddenAreas.addListener(() => stateEvents++);

      // A real change: one event on each surface.
      e.handle.setHiddenAreas(<Range>[Range(3, 1, 4, 1)]);
      expect(handleEvents, 1);
      expect(stateEvents, 1);

      // The same lines again (the Range factory even swaps the inverted
      // corners back): no event.
      e.handle.setHiddenAreas(<Range>[Range(4, 1, 3, 1)]);
      expect(handleEvents, 1);
      expect(stateEvents, 1);

      // `forceUpdate` rebuilds an unchanged set but must not fire: upstream's
      // `lineMappingChanged` is false there (`viewModelImpl.ts:630-632`).
      e.handle.setHiddenAreas(<Range>[Range(3, 1, 4, 1)], forceUpdate: true);
      expect(handleEvents, 1);
      expect(stateEvents, 1);

      // Clearing is a real change again.
      e.handle.setHiddenAreas(const <Range>[]);
      expect(handleEvents, 2);
      expect(stateEvents, 2);
    });

    testWidgets('only a change of the *merged* set fires (per-source)', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editor();
      await _pump(tester, handle: e.handle, controller: e.controller);

      int events = 0;
      e.handle.onDidChangeHiddenAreas.addListener(() => events++);

      e.handle.setHiddenAreas(<Range>[Range(3, 1, 4, 1)], source: 'a');
      expect(events, 1);
      // A second source hiding the very same lines changes nothing visible:
      // upstream's `getMergedRanges()` hands back the same array.
      e.handle.setHiddenAreas(<Range>[Range(3, 1, 4, 1)], source: 'b');
      expect(events, 1);
      // Dropping `a` keeps `b`'s lines: still the same merged set.
      e.handle.setHiddenAreas(const <Range>[], source: 'a');
      expect(events, 1);
      expect(e.handle.getHiddenAreas(), <Range>[Range(3, 1, 4, 1)]);
      // Dropping `b` too is a real change.
      e.handle.setHiddenAreas(const <Range>[], source: 'b');
      expect(events, 2);
      expect(e.handle.getHiddenAreas(), isEmpty);
    });

    testWidgets(
      'a source replaces only its own ranges through the public API',
      (WidgetTester tester) async {
        final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
        e = _editor();
        await _pump(tester, handle: e.handle, controller: e.controller);

        e.handle.setHiddenAreas(<Range>[Range(3, 1, 4, 1)], source: 'regions');
        e.handle.setHiddenAreas(<Range>[Range(8, 1, 9, 1)], source: 'other');
        expect(e.handle.getHiddenAreas(), <Range>[
          Range(3, 1, 4, 1),
          Range(8, 1, 9, 1),
        ]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 2), (5, 7), (10, 10)]);

        e.handle.setHiddenAreas(<Range>[Range(1, 1, 1, 1)], source: 'regions');
        expect(e.handle.getHiddenAreas(), <Range>[
          Range(1, 1, 1, 1),
          Range(8, 1, 9, 1),
        ]);
        expect(_visibleRuns(e.handle), <(int, int)>[(2, 7), (10, 10)]);

        e.handle.setHiddenAreas(const <Range>[], source: 'regions');
        expect(e.handle.getHiddenAreas(), <Range>[Range(8, 1, 9, 1)]);
        expect(_visibleRuns(e.handle), <(int, int)>[(1, 7), (10, 10)]);
      },
    );

    testWidgets('setHiddenAreasForTest shares the production path', (
      WidgetTester tester,
    ) async {
      final ({SemiCodeEditorHandle handle, MonacoEditorController controller})
      e = _editor();
      await _pump(tester, handle: e.handle, controller: e.controller);
      final SemiCodeEditorStateOf state = _state(tester);

      int events = 0;
      e.handle.onDidChangeHiddenAreas.addListener(() => events++);

      state.setHiddenAreasForTest(<_Span>[
        (startLineNumber: 3, endLineNumberExclusive: 5),
      ]);
      expect(e.handle.getHiddenAreas(), <Range>[Range(3, 1, 4, 1)]);
      expect(_visibleRuns(e.handle), <(int, int)>[(1, 2), (5, 10)]);
      expect(events, 1);

      state.setHiddenAreasForTest(const <_Span>[]);
      expect(e.handle.getHiddenAreas(), isEmpty);
      expect(_visibleRuns(e.handle), <(int, int)>[(1, 10)]);
      expect(events, 2);
    });
  });

  group(
    'sticky scroll through the public API (stickyScrollProvider.ts:103,228)',
    () {
      // 20 lines; hiding the whole model range 13..17 (no visible head row)
      // leaves 15 view lines. Outline: top-level `A` (13..17) and top-level
      // `B` (15..20); candidates A (13, 16) and B (15, 19). A sits fully
      // inside the hidden area and must be filtered before the `maxLineCount`
      // cap, B stays.
      testWidgets(
        'hidden areas set through handle.setHiddenAreas filter sticky '
        'candidates',
        (WidgetTester tester) async {
          final DocumentSymbolService service = DocumentSymbolService();
          service.registry.register(
            selector: const LanguageSelector.language('dart'),
            provider: _FixedSymbolProvider(<DocumentSymbol>[
              _symbol('A', 13, 17),
              _symbol('B', 15, 20),
            ]),
          );
          final ({
            SemiCodeEditorHandle handle,
            MonacoEditorController controller,
          })
          e = _editor(text: _lines(20), languageId: 'dart');
          e.controller.options = MonacoEditorOptions(
            stickyScroll: true,
            extraOptions: <String, Object?>{
              'stickyScroll': <String, Object?>{'maxLineCount': 1},
            },
          );
          final EditorScrollState scroll = EditorScrollState();
          addTearDown(scroll.dispose);
          int hiddenAreaEvents = 0;
          e.handle.onDidChangeHiddenAreas.addListener(() => hiddenAreaEvents++);

          await tester.pumpWidget(
            _host(
              SemiCodeEditor(
                controller: e.controller,
                scrollState: scroll,
                handle: e.handle,
                documentSymbolService: service,
              ),
              width: 500,
              height: 240,
            ),
          );
          await tester.pump();
          await _settleChain(tester);
          e.handle.setHiddenAreas(<Range>[Range(13, 1, 17, 1)]);
          await tester.pump();
          scroll.setScrollPosition(top: 240);
          await tester.pump();
          await _settleChain(tester);

          expect(_stickyRows(), findsNWidgets(1));
          expect(_stickyRow(15), findsOneWidget);
          expect(_rowText(15, 'line 15'), findsOneWidget);
          expect(_stickyRow(13), findsNothing);
          expect(hiddenAreaEvents, 1);

          // Removing the hidden area restores the first outline candidate.
          e.handle.setHiddenAreas(const <Range>[]);
          await tester.pump();
          scroll.setScrollPosition(top: 260);
          await tester.pump();
          await _settleChain(tester);
          expect(_stickyRow(13), findsOneWidget);
          expect(_rowText(13, 'line 13'), findsOneWidget);
          expect(_stickyRow(15), findsNothing);
          expect(hiddenAreaEvents, 2);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}

// --- Sticky-scroll helpers (same shapes as sticky_folding_source_wiring_test) --

Finder _stickyRow(int line) =>
    find.byKey(ValueKey<String>('monaco-sticky-line-$line'));

Finder _stickyRows() => find.byWidgetPredicate((Widget widget) {
  final Key? key = widget.key;
  if (key is! ValueKey<String>) return false;
  final String value = key.value;
  return value.startsWith('monaco-sticky-line-') &&
      !value.startsWith('monaco-sticky-line-bg-') &&
      !value.startsWith('monaco-sticky-line-text-') &&
      !value.startsWith('monaco-sticky-fold-');
});

Finder _rowText(int rowLine, String text) =>
    find.descendant(of: _stickyRow(rowLine), matching: find.text(text));

/// Past the 300 ms `StickyModelProvider` delayer.
Future<void> _settleChain(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

class _FixedSymbolProvider implements DocumentSymbolProvider {
  _FixedSymbolProvider(this.symbols);

  final List<DocumentSymbol> symbols;

  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => symbols;
}

DocumentSymbol _symbol(String name, int startLine, int endLine) =>
    DocumentSymbol(
      name: name,
      kind: 'class',
      range: Range(startLine, 1, endLine, 1),
      selectionRange: Range(startLine, 1, startLine, 6),
    );
