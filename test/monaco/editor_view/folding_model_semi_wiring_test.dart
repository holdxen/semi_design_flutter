// wave158 `FoldingModel` production wiring for `SemiCodeEditor` (MON-F-55 /
// MON-F-20): the semi folding state is owned by one `FoldingModel` bound to
// `_controller.model` and `foldingRegionsForTest` is its `regions()`
// projection; every command mutates the model and re-reads that projection.
//
// Upstream references (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/folding.ts:331-333`:
//    `foldingModel.update(foldingRanges, toSelectedLines(selections))` — the
//    selection-start-line argument is what uncollapses a fold whose hidden
//    area the caret moved into, even when the span is unchanged
//    (`foldingModel.ts:213-236` `_currentFoldedOrManualRanges`).
//  * `foldingModel.ts:138-159` (`updatePost`) / `225-236` (`sanitizeAndMerge`
//    B list): a collapsed provider range the new provider list omits becomes
//    `FoldSource.recovered` instead of popping open.
//  * `foldingModel.ts:100-131` (`removeManualRanges`): "non-provider" includes
//    recovered ranges, so `editor.removeManualFoldingRanges` removes them.
//  * `folding.ts:1124-1168` (`FoldRangeFromSelectionAction`): manual ranges
//    are `FoldSource.userDefined` list B of `sanitizeAndMerge`, installed with
//    `updatePost`; a user-defined range wins an equal start and a crossing.
//  * `folding.ts:191-203` / `207-223` + `foldingModel.ts:238-292`:
//    `saveViewState` stores `foldingModel.getMemento()` and
//    `restoreViewState` calls `foldingModel.applyMemento(...)`; the folding
//    model exists before the async provider ranges arrive and a checksum
//    keeps a memento from folding unrelated text.
//  * `folding.ts:305-335`: the provider result is merged into the model, and
//    `foldingImportsByDefault` folds imports once before that merge.
//  * `stickyScrollWidget.ts:155-175` `_renderFoldingIconForLine`: the sticky
//    fold icon looks the row line up in the live folding projection
//    (`_stickyFoldRegionAt` -> `_sortedFoldRegions`).
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/folding_range.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

List<FoldingRegion> _regions(WidgetTester tester) =>
    _state(tester).foldingRegionsForTest;

List<(int, int)> _spans(WidgetTester tester) =>
    _regions(tester)
        .map((FoldingRegion region) => (region.startLine, region.endLine))
        .toList();

List<(int, int, bool)> _spansCollapsed(WidgetTester tester) => _regions(tester)
    .map(
      (FoldingRegion region) =>
          (region.startLine, region.endLine, region.isCollapsed),
    )
    .toList();

List<int> _rows(WidgetTester tester) {
  final List<int> rows = tester
      .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
      .map((EditorLineWidget widget) => widget.line.lineNumber)
      .toList();
  rows.sort();
  return rows;
}

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

Future<void> _select(WidgetTester tester, int line) async {
  _controller(tester)
      .setSelections(<Selection>[Selection.collapsed(Position(line, 1))]);
  await tester.pump();
}

MonacoEditorController _controller(WidgetTester tester) =>
    _state(tester).controllerForTest;

/// The projection the view/commands/sticky scroll read is exactly the folding
/// model's current regions: no hand-built parallel list survives a command.
void _expectProjectionIsModel(WidgetTester tester) {
  final SemiCodeEditorStateOf state = _state(tester);
  expect(
    state.foldingRegionsForTest,
    state.foldingModelForTest.regions(),
    reason:
        'foldingRegionsForTest must be the FoldingModel.regions() projection; '
        'every fold mutation must go through the model',
  );
}

class _MutableFoldingProvider implements FoldingRangeProvider {
  _MutableFoldingProvider(this.ranges);

  List<MonacoFoldingRange> ranges;
  int calls = 0;

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) async {
    calls++;
    if (token.isCancelled) return null;
    return ranges;
  }
}

/// Never answers until the test completes it, so the computed fold model is
/// still empty when view state is restored.
class _PendingFoldingProvider implements FoldingRangeProvider {
  final List<Completer<List<MonacoFoldingRange>?>> pending =
      <Completer<List<MonacoFoldingRange>?>>[];

  @override
  Future<List<MonacoFoldingRange>?> provideFoldingRanges(
    Document model,
    CancellationToken token,
  ) {
    final Completer<List<MonacoFoldingRange>?> completer =
        Completer<List<MonacoFoldingRange>?>();
    pending.add(completer);
    return completer.future;
  }
}

void main() {
  testWidgets(
    'an unchanged span still uncollapses when a selection moves into its '
    'hidden area',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, foldingRangeService: service),
        ),
      );
      await _settle(tester);
      expect(_spans(tester), <(int, int)>[(1, 4)]);
      _expectProjectionIsModel(tester);

      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_spansCollapsed(tester), <(int, int, bool)>[(1, 4, true)]);
      expect(_rows(tester), <int>[1, 5, 6]);

      // An edit outside the fold with the caret on the head: the span is
      // unchanged, so `sanitizeAndMerge` keeps it collapsed.
      controller.value = 'a\nb\nc\nd\ne\nf!';
      await _settle(tester);
      expect(provider.calls, 2);
      expect(_spanOf(tester), (1, 4));
      expect(_spansCollapsed(tester), <(int, int, bool)>[(1, 4, true)]);
      expect(_rows(tester), <int>[1, 5, 6]);

      // Move the caret into the hidden area (line 3 is inside 2..4) and edit
      // again. The provider still reports the *same* 1..4 span; upstream
      // `_currentFoldedOrManualRanges(selection)` uncollapses list B and
      // `sanitizeAndMerge` keeps A expanded because B is no longer collapsed.
      await _select(tester, 3);
      controller.value = 'a\nb\nc\nd\ne\nf!!';
      await _settle(tester);
      expect(provider.calls, 3);
      expect(_spansCollapsed(tester), <(int, int, bool)>[(1, 4, false)]);
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 6]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'a collapsed fold follows a line inserted above it (tracked model)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, foldingRangeService: service),
        ),
      );
      await _settle(tester);
      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rows(tester), <int>[1, 5, 6]);

      // Insert a line above the fold: the model's tracked decoration moves
      // 1..4 -> 2..5 with its collapsed flag, and the provider reports the
      // moved range. The old line-list path compared start lines (1 != 2) and
      // reopened the fold; `FoldingModel.setRegions` sees B collapsed 2..5 at
      // the same start as A 2..5 and keeps it collapsed.
      provider.ranges = <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 2, endLine: 5),
      ];
      controller.value = 'header\na\nb\nc\nd\ne\nf';
      await _settle(tester);
      expect(provider.calls, 2);
      expect(
        _regions(tester).single,
        const FoldingRegion(
          startLine: 2,
          endLine: 5,
          isCollapsed: true,
          source: FoldingRegionSource.provider,
        ),
      );
      expect(_rows(tester), <int>[1, 2, 6, 7]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'an omitted collapsed range becomes recovered and stays folded across '
    'refreshes',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, foldingRangeService: service),
        ),
      );
      await _settle(tester);
      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rows(tester), <int>[1, 5, 6]);

      // The provider momentarily stops reporting the range: upstream
      // `sanitizeAndMerge` keeps a previously collapsed provider range as
      // `FoldSource.recovered`, so the fold does not pop open.
      provider.ranges = const <MonacoFoldingRange>[];
      controller.value = 'a\nb\nc\nd\ne\nf!';
      await _settle(tester);
      expect(provider.calls, 2);
      expect(_regions(tester), hasLength(1));
      expect(
        _regions(tester).single,
        const FoldingRegion(
          startLine: 1,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.recovered,
        ),
      );
      expect(_regions(tester).single.isRecovered, isTrue);
      expect(_rows(tester), <int>[1, 5, 6]);
      _expectProjectionIsModel(tester);

      // The provider reports the same span again: recovered becomes provider
      // again and the unchanged span stays collapsed.
      provider.ranges = <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 1, endLine: 4),
      ];
      controller.value = 'a\nb\nc\nd\ne\nf!!';
      await _settle(tester);
      expect(provider.calls, 3);
      expect(_regions(tester).single.isCollapsed, isTrue);
      expect(_regions(tester).single.isRecovered, isFalse);
      expect(_rows(tester), <int>[1, 5, 6]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'host explicit manual ranges install as userDefined and sit outside the '
    'foldingMaximumRegions cap',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: MonacoEditorOptions(foldingMaximumRegions: 2),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 1, endLine: 8),
              FoldingRegion(startLine: 2, endLine: 7),
              FoldingRegion(
                startLine: 3,
                endLine: 5,
                isManual: true,
                isCollapsed: true,
              ),
            ],
          ),
        ),
      );
      await _settle(tester);

      // The capped provider list keeps levels 0/1 (1..8, 2..7); the manual
      // 3..5 range is list B of `sanitizeAndMerge` and stays `userDefined`.
      expect(
        _regions(tester)
            .map(
              (FoldingRegion r) =>
                  (r.startLine, r.endLine, r.source, r.isCollapsed),
            )
            .toList(),
        <(int, int, FoldingRegionSource, bool)>[
          (1, 8, FoldingRegionSource.provider, false),
          (2, 7, FoldingRegionSource.provider, false),
          (3, 5, FoldingRegionSource.userDefined, true),
        ],
      );
      expect(_rows(tester), <int>[1, 2, 3, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      // Lowering the cap to 0 drops every provider range but the manual range
      // does not consume that budget, so it survives, still userDefined and
      // collapsed (`FoldingModel.update` merges the user-defined list after
      // the provider cap).
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 0,
      );
      await _settle(tester);
      expect(
        _regions(tester)
            .map(
              (FoldingRegion r) =>
                  (r.startLine, r.endLine, r.source, r.isCollapsed),
            )
            .toList(),
        <(int, int, FoldingRegionSource, bool)>[
          (3, 5, FoldingRegionSource.userDefined, true),
        ],
      );
      expect(_rows(tester), <int>[1, 2, 3, 6, 7, 8]);
      expect(_foldToggle(3), findsOneWidget);
      expect(_foldToggle(1), findsNothing);
      _expectProjectionIsModel(tester);

      // Raising the cap restores the capped provider ranges with their live
      // collapse state; the manual range stays userDefined.
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 2,
      );
      await _settle(tester);
      expect(
        _regions(tester)
            .map(
              (FoldingRegion r) =>
                  (r.startLine, r.endLine, r.source, r.isCollapsed),
            )
            .toList(),
        <(int, int, FoldingRegionSource, bool)>[
          (1, 8, FoldingRegionSource.provider, false),
          (2, 7, FoldingRegionSource.provider, false),
          (3, 5, FoldingRegionSource.userDefined, true),
        ],
      );
      expect(_rows(tester), <int>[1, 2, 3, 6, 7, 8]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets('host explicit manual range wins an equal start as userDefined', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng\nh',
      options: MonacoEditorOptions(foldingMaximumRegions: 1),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 7),
            FoldingRegion(startLine: 3, endLine: 5),
            FoldingRegion(startLine: 6, endLine: 8),
            FoldingRegion(
              startLine: 1,
              endLine: 4,
              isManual: true,
              isCollapsed: true,
            ),
            FoldingRegion(startLine: 3, endLine: 8, isManual: true),
          ],
        ),
      ),
    );
    await _settle(tester);

    // Provider cap keeps 1..7; `addManualRanges` merges the manual list as
    // list B: 1..4 wins the equal start (userDefined), 3..8 crosses 1..4 and
    // is rejected, the capped provider 1..7 was consumed at the equal start.
    expect(
      _regions(tester)
          .map(
            (FoldingRegion r) =>
                (r.startLine, r.endLine, r.source, r.isCollapsed),
          )
          .toList(),
      <(int, int, FoldingRegionSource, bool)>[
        (1, 4, FoldingRegionSource.userDefined, true),
      ],
    );
    expect(_rows(tester), <int>[1, 5, 6, 7, 8]);
    _expectProjectionIsModel(tester);
  });

  testWidgets(
    'collapse commands mutate the folding model and re-read its projection',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(
                startLine: 1,
                endLine: 4,
                kind: FoldingRegionKind.comment,
              ),
              FoldingRegion(
                startLine: 5,
                endLine: 6,
                kind: FoldingRegionKind.imports,
              ),
              FoldingRegion(startLine: 7, endLine: 8),
            ],
          ),
        ),
      );
      await _settle(tester);
      SemiCodeEditorStateOf state() => _state(tester);
      Set<int> collapsedStarts() => <int>{
        for (final FoldingRegion r in _regions(tester))
          if (r.isCollapsed) r.startLine,
      };
      expect(collapsedStarts(), isEmpty);
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      // `_toggleFold` (gutter click): `FoldingModel.toggle(1)`.
      await tester.tap(_foldToggle(1));
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(state().foldingModelForTest.isCollapsed(1), isTrue);
      expect(_rows(tester), <int>[1, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      await tester.tap(_foldToggle(1));
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      expect(state().foldingModelForTest.isCollapsed(1), isFalse);
      _expectProjectionIsModel(tester);

      // `_foldAtCursor`: fold / toggleFold / recursive variants call
      // `FoldingModel.setCollapsed`.
      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(_rows(tester), <int>[1, 5, 6, 7, 8]);
      expect(controller.executeCommand('editor.toggleFold'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      expect(controller.executeCommand('editor.foldRecursively'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(controller.executeCommand('editor.unfoldRecursively'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      expect(controller.executeCommand('editor.toggleFoldRecursively'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(controller.executeCommand('editor.unfold'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      _expectProjectionIsModel(tester);

      // `_foldAll`: `FoldingModel.collapseAll` / `expandAll`.
      expect(controller.executeCommand('editor.foldAll'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1, 5, 7});
      expect(_rows(tester), <int>[1, 5, 7]);
      _expectProjectionIsModel(tester);
      expect(controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      // `_setFoldCollapseState` (kind filter): foldAllBlockComments sets only
      // the comment range through `FoldingModel.setCollapsed`.
      expect(controller.executeCommand('editor.foldAllBlockComments'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(_rows(tester), <int>[1, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      // `_toggleImportFold` toggles the imports range through the model.
      expect(controller.executeCommand('editor.toggleImportFold'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1, 5});
      expect(_rows(tester), <int>[1, 5, 7, 8]);
      _expectProjectionIsModel(tester);
      expect(controller.executeCommand('editor.toggleImportFold'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});

      // `foldAllExcept` / `unfoldAllExcept` set every other region through
      // the model, keeping the selection's region.
      expect(controller.executeCommand('editor.foldAll'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1, 5, 7});
      expect(controller.executeCommand('editor.unfoldAllExcept'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{1});
      expect(_rows(tester), <int>[1, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);

      expect(controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(controller.executeCommand('editor.foldAllExcept'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{5, 7});
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 7]);
      _expectProjectionIsModel(tester);
      expect(controller.executeCommand('editor.unfoldAllExcept'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);

      // `_foldAtLevel`: level 1 collapses the ranges not containing a
      // selection through `FoldingModel.setCollapsed`.
      expect(controller.executeCommand('editor.foldLevel1'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), <int>{5, 7});
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 7]);
      _expectProjectionIsModel(tester);
      expect(controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(collapsedStarts(), isEmpty);

      // `_createFoldingRangeFromSelection`: `FoldingModel.addManualRanges`
      // runs `sanitizeAndMerge` (manual is list B) and installs the result.
      controller.setSelections(<Selection>[Selection(2, 1, 4, 1)]);
      expect(
        controller.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();
      expect(
        _regions(tester)
            .map(
              (FoldingRegion r) =>
                  (r.startLine, r.endLine, r.source, r.isCollapsed),
            )
            .toList(),
        <(int, int, FoldingRegionSource, bool)>[
          (1, 4, FoldingRegionSource.provider, false),
          (2, 3, FoldingRegionSource.userDefined, true),
          (5, 6, FoldingRegionSource.provider, false),
          (7, 8, FoldingRegionSource.provider, false),
        ],
        reason:
            'the manual 2..3 range is nested inside the provider 1..4 range '
            '(contained manual ranges keep both), unlike the old overlap-only '
            'merge that dropped the containing provider range',
      );
      expect(_rows(tester), <int>[1, 2, 4, 5, 6, 7, 8]);
      expect(
        state().foldingModelForTest
            .regions()
            .where((FoldingRegion r) => r.startLine == 2)
            .single
            .isManual,
        isTrue,
      );
      _expectProjectionIsModel(tester);

      // `_removeManualFoldingRanges`: `FoldingModel.removeManualRanges`.
      expect(
        controller.executeCommand('editor.removeManualFoldingRanges'),
        isTrue,
      );
      await tester.pump();
      expect(collapsedStarts(), isEmpty);
      expect(_spans(tester), <(int, int)>[(1, 4), (5, 6), (7, 8)]);
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 6, 7, 8]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'view-state memento restores into an empty folding model before the '
    'provider answers',
    (WidgetTester tester) async {
      // Editor 1: a provider range folded, so the saved state carries the
      // real `FoldingModel.getMemento()` (span + source + checksum).
      final MonacoEditorController first = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(first.dispose);
      final FoldingRangeService firstService = FoldingRangeService();
      firstService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _MutableFoldingProvider(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 4),
        ]),
      );
      final SemiCodeEditorHandle firstHandle = SemiCodeEditorHandle();
      addTearDown(firstHandle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: first,
            foldingRangeService: firstService,
            handle: firstHandle,
          ),
        ),
      );
      await _settle(tester);
      await _select(tester, 1);
      expect(first.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      final MonacoEditorViewState state = firstHandle.saveViewState()!;
      expect(state.foldedImports, isFalse);
      expect(state.collapsedFoldStartLines, <int>[1]);
      expect(state.foldingMemento, isNotNull);
      final FoldingLineMemento saved = state.foldingMemento!.single;
      expect(saved.startLine, 1);
      expect(saved.endLine, 4);
      expect(saved.isCollapsed, isTrue);
      expect(saved.source, FoldingRegionSource.provider);
      expect(saved.checksum, isNotNull);

      // Editor 2: a pending provider leaves the computed folding model empty
      // when `restoreViewState` runs; upstream applies the memento to the
      // folding model, which exists before the ranges arrive.
      final MonacoEditorController second = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(second.dispose);
      final FoldingRangeService secondService = FoldingRangeService();
      final _PendingFoldingProvider pendingProvider = _PendingFoldingProvider();
      secondService.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: pendingProvider,
      );
      final SemiCodeEditorHandle secondHandle = SemiCodeEditorHandle();
      addTearDown(secondHandle.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: second,
            foldingRangeService: secondService,
            handle: secondHandle,
          ),
        ),
      );
      await tester.pump();
      expect(
        _regions(tester),
        isEmpty,
        reason: 'the pending provider has not answered: no region list yet',
      );

      secondHandle.restoreViewState(state);
      await tester.pump();
      // Entries applied to the empty model become recovered collapsed ranges
      // (list B of `sanitizeAndMerge` with an empty list A).
      expect(
        _regions(tester).single,
        const FoldingRegion(
          startLine: 1,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.recovered,
        ),
      );
      expect(_rows(tester), <int>[1, 5, 6]);
      _expectProjectionIsModel(tester);

      // When the provider answers, the recovered memento entry merges with
      // the provider range at the same start: the span stays collapsed and
      // becomes provider again.
      // The zero-delay folding timer queries the provider on the next elapsed
      // tick; answer that query with the same 1..4 range.
      await tester.pump(const Duration(milliseconds: 1));
      expect(pendingProvider.pending, isNotEmpty);
      for (final Completer<List<MonacoFoldingRange>?> c
          in pendingProvider.pending.toList()) {
        c.complete(<MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 4),
        ]);
      }
      await tester.pump();
      await tester.pump();
      expect(_regions(tester).single.isCollapsed, isTrue);
      expect(_regions(tester).single.isRecovered, isFalse);
      expect(_regions(tester).single.source, FoldingRegionSource.provider);
      expect(_rows(tester), <int>[1, 5, 6]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'view-state memento restores a collapsed manual fold with no provider '
    'range',
    (WidgetTester tester) async {
      // Editor 1: no provider and a flat text -> the indentation fallback
      // yields no ranges; a manual fold is the only folding state.
      final MonacoEditorController first = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(first.dispose);
      final SemiCodeEditorHandle firstHandle = SemiCodeEditorHandle();
      addTearDown(firstHandle.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: first, handle: firstHandle)),
      );
      await _settle(tester);
      expect(_regions(tester), isEmpty);
      first.setSelections(<Selection>[Selection(2, 1, 5, 1)]);
      expect(
        first.executeCommand('editor.createFoldingRangeFromSelection'),
        isTrue,
      );
      await tester.pump();
      expect(
        _regions(tester).single,
        const FoldingRegion(
          startLine: 2,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.userDefined,
        ),
      );
      final MonacoEditorViewState state = firstHandle.saveViewState()!;
      final FoldingLineMemento saved = state.foldingMemento!.single;
      expect(saved.startLine, 2);
      expect(saved.endLine, 4);
      expect(saved.source, FoldingRegionSource.userDefined);
      expect(saved.isCollapsed, isTrue);

      // Editor 2: same flat text, no provider; the indentation fallback
      // refreshes to an empty provider list. The memento's user-defined entry
      // is list B, so it survives the empty refresh as a manual fold.
      final MonacoEditorController second = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(second.dispose);
      final SemiCodeEditorHandle secondHandle = SemiCodeEditorHandle();
      addTearDown(secondHandle.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: second, handle: secondHandle)),
      );
      secondHandle.restoreViewState(state);
      await tester.pump();
      await _settle(tester);
      expect(
        _regions(tester).single,
        const FoldingRegion(
          startLine: 2,
          endLine: 4,
          isCollapsed: true,
          source: FoldingRegionSource.userDefined,
        ),
      );
      expect(_regions(tester).single.isManual, isTrue);
      expect(_rows(tester), <int>[1, 2, 5, 6]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'removeManualFoldingRanges removes a recovered range (non-provider) '
    'through FoldingModel.removeManualRanges',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf',
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[MonacoFoldingRange(startLine: 1, endLine: 4)],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, foldingRangeService: service),
        ),
      );
      await _settle(tester);
      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rows(tester), <int>[1, 5, 6]);

      // The provider now omits the collapsed range: it becomes recovered.
      provider.ranges = const <MonacoFoldingRange>[];
      controller.value = 'a\nb\nc\nd\ne\nf!';
      await _settle(tester);
      expect(_regions(tester).single.isRecovered, isTrue);
      expect(_regions(tester).single.isCollapsed, isTrue);
      expect(_rows(tester), <int>[1, 5, 6]);

      // With a collapsed cursor on line 2 (inside the recovered range),
      // upstream `removeManualRanges` removes the recovered range too: the
      // keep test is `source === FoldSource.provider`, and recovered is not
      // provider.
      await _select(tester, 2);
      expect(
        controller.executeCommand('editor.removeManualFoldingRanges'),
        isTrue,
      );
      await tester.pump();
      expect(_regions(tester), isEmpty);
      expect(_rows(tester), <int>[1, 2, 3, 4, 5, 6]);
      _expectProjectionIsModel(tester);
    },
  );

  testWidgets(
    'sticky scroll fold projection follows model collapse and range changes',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng\nh',
        options: MonacoEditorOptions(stickyScroll: true),
      );
      addTearDown(controller.dispose);
      final FoldingRangeService service = FoldingRangeService();
      final _MutableFoldingProvider provider = _MutableFoldingProvider(
        <MonacoFoldingRange>[
          MonacoFoldingRange(startLine: 1, endLine: 4),
          MonacoFoldingRange(startLine: 5, endLine: 6),
        ],
      );
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: provider,
      );
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, foldingRangeService: service),
        ),
      );
      await _settle(tester);
      final SemiCodeEditorStateOf state = _state(tester);
      expect(
        state.sortedFoldRegionsForTest
            .map((FoldingRegion r) => (r.startLine, r.endLine))
            .toList(),
        <(int, int)>[(1, 4), (5, 6)],
      );
      expect(state.stickyFoldRegionAtForTest(1)?.isCollapsed, isFalse);
      expect(state.stickyFoldRegionAtForTest(5)?.endLine, 6);
      expect(state.stickyFoldRegionAtForTest(2), isNull);

      // A model-backed collapse bumps `_foldingRegionsRevision`, so the cached
      // sticky start-line lookup re-reads the collapsed flag.
      await _select(tester, 1);
      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(state.stickyFoldRegionAtForTest(1)?.isCollapsed, isTrue);
      expect(state.stickyFoldRegionAtForTest(5)?.isCollapsed, isFalse);

      // Expand again before the provider stops reporting 1..4: an expanded
      // provider range the new list omits is not recovered.
      expect(controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(state.stickyFoldRegionAtForTest(1)?.isCollapsed, isFalse);

      // A provider refresh changes the range set: the sticky lookup cache and
      // the sorted projection follow the new `FoldingModel.regions()`
      // projection (no stale 1..4/5..6 entries).
      provider.ranges = <MonacoFoldingRange>[
        MonacoFoldingRange(startLine: 2, endLine: 3),
      ];
      controller.value = 'a\nb\nc\nd\ne\nf\ng\nh!';
      await _settle(tester);
      expect(
        state.foldingRegionsForTest
            .map((FoldingRegion r) => (r.startLine, r.endLine))
            .toList(),
        <(int, int)>[(2, 3)],
      );
      expect(
        state.sortedFoldRegionsForTest
            .map((FoldingRegion r) => (r.startLine, r.endLine))
            .toList(),
        <(int, int)>[(2, 3)],
      );
      expect(state.stickyFoldRegionAtForTest(1), isNull);
      expect(state.stickyFoldRegionAtForTest(2)?.endLine, 3);
      expect(state.stickyFoldRegionAtForTest(5), isNull);
      expect(_foldToggle(2), findsOneWidget);
      expect(_foldToggle(1), findsNothing);
      _expectProjectionIsModel(tester);
    },
  );
}

(int, int) _spanOf(WidgetTester tester) {
  final FoldingRegion region = _regions(tester).single;
  return (region.startLine, region.endLine);
}
