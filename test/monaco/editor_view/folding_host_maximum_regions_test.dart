// `editor.foldingMaximumRegions` applies to host-supplied folding lists.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//  * `src/vs/editor/contrib/folding/browser/foldingRanges.ts:167-201`
//    (`RangesCollector.toIndentRanges`): when the collected range count
//    exceeds `FoldingLimitReporter.limit`, shallower nesting levels are kept
//    whole and the level that crosses the cap is filled until `limit` ranges
//    are kept (`foldingRangeNestingLevels` in the port's `folding_range.dart`).
//  * `syntaxRangeProvider.ts:155-208` (`sanitizeRanges`) and
//    `indentRangeProvider.ts` both feed that same collector;
//    `folding.ts:517-525` (`RangesLimitReporter.limit`) reads
//    `EditorOption.foldingMaximumRegions` (default 5000, `editorOptions.ts:6520`).
//  * `FoldingModel.updatePost` (`foldingModel.ts:225-251`) then decorates
//    exactly the truncated `FoldingRegions` set.
//
// The port's provider and indentation paths already call
// `limitFoldingRanges`; a host `foldingRegions` / `collapsedRegions` list
// stands in for that provider result, so the same cap applies to it (shallow
// nesting levels first, sorted by start line like `sanitizeRanges`), and an
// `editor.foldingMaximumRegions` change re-truncates it. The full host list is
// kept so raising the cap restores the dropped ranges with their live collapse
// state.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';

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

Finder _foldToggle(int startLine) =>
    find.byKey(ValueKey<String>('monaco-fold-toggle-$startLine'));

List<EditorLine> _rows(WidgetTester tester) => tester
    .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
    .map((EditorLineWidget widget) => widget.line)
    .toList();

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

List<FoldingRegion> _foldModel(WidgetTester tester) =>
    _state(tester).foldingRegionsForTest;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump();
}

Future<void> _tapToggle(WidgetTester tester, int startLine) async {
  await tester.tap(_foldToggle(startLine));
  await tester.pump();
}

void main() {
  testWidgets('host foldingRegions are truncated by nesting-level order', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 2),
            FoldingRegion(startLine: 3, endLine: 4),
            FoldingRegion(startLine: 5, endLine: 6),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _foldModel(tester).map((FoldingRegion r) => (r.startLine, r.endLine)),
      <(int, int)>[(1, 2), (3, 4)],
      reason:
          'upstream keeps shallow levels first and fills the cap level up to '
          '`limit`; here all three ranges are level 0',
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(5), findsNothing);

    await _tapToggle(tester, 1);
    await _tapToggle(tester, 3);
    expect(
      _rows(tester).map((EditorLine r) => r.lineNumber),
      <int>[1, 3, 5, 6, 7],
      reason: 'only the two kept ranges hide lines 2 and 4',
    );
  });

  testWidgets('a collapsedRegions-only host list is truncated too', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          collapsedRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 2, isCollapsed: true),
            FoldingRegion(startLine: 3, endLine: 4, isCollapsed: true),
            FoldingRegion(startLine: 5, endLine: 6, isCollapsed: true),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _foldModel(tester).map((FoldingRegion r) => r.startLine),
      <int>[1, 3],
    );
    expect(
      _rows(tester).map((EditorLine r) => r.lineNumber),
      <int>[1, 3, 5, 6, 7],
      reason: 'the dropped 5..6 range is not projected as collapsed',
    );
    expect(_foldToggle(5), findsNothing);
  });

  testWidgets('nested host ranges keep outer levels and drop the deepest', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng\nh',
      options: MonacoEditorOptions(foldingMaximumRegions: 3),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 8),
            FoldingRegion(startLine: 2, endLine: 5),
            FoldingRegion(startLine: 3, endLine: 4),
            FoldingRegion(startLine: 6, endLine: 7),
          ],
        ),
      ),
    );
    await _settle(tester);

    // Levels: 1..8 = 0, 2..5 = 1, 3..4 = 2, 6..7 = 0. Cap 3 keeps both
    // level-0 ranges and the single level-1 range; the level-2 inner range
    // crosses the cap and is dropped (`RangesCollector.toIndentRanges`).
    expect(
      _foldModel(tester)
          .map((FoldingRegion r) => (r.startLine, r.endLine))
          .toList(),
      <(int, int)>[(1, 8), (2, 5), (6, 7)],
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(2), findsOneWidget);
    expect(_foldToggle(6), findsOneWidget);
    expect(_foldToggle(3), findsNothing);
  });

  testWidgets('host ranges are ordered like sanitizeRanges before the cap', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 5, endLine: 6),
            FoldingRegion(startLine: 1, endLine: 2),
            FoldingRegion(startLine: 3, endLine: 4),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(
      _foldModel(tester).map((FoldingRegion r) => r.startLine),
      <int>[1, 3],
      reason: 'upstream sanitizeRanges sorts by start line; the input order of '
          'the host list must not decide which ranges the cap drops',
    );
    expect(_foldToggle(5), findsNothing);
  });

  testWidgets(
    'raising foldingMaximumRegions restores host ranges and keeps collapse state',
    (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'a\nb\nc\nd\ne\nf\ng',
        options: MonacoEditorOptions(foldingMaximumRegions: 2),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            foldingRegions: const <FoldingRegion>[
              FoldingRegion(startLine: 1, endLine: 2),
              FoldingRegion(startLine: 3, endLine: 4),
              FoldingRegion(startLine: 5, endLine: 6),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_foldToggle(5), findsNothing);

      // Collapse the two kept ranges, then raise the cap: 5..6 appears and the
      // existing collapsed state stays.
      await _tapToggle(tester, 1);
      await _tapToggle(tester, 3);
      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 3, 5, 6, 7],
      );

      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 4,
      );
      await _settle(tester);
      expect(
        _foldModel(tester)
            .map((FoldingRegion r) => (r.startLine, r.isCollapsed))
            .toList(),
        <(int, bool)>[(1, true), (3, true), (5, false)],
      );
      expect(_foldToggle(5), findsOneWidget);
      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 3, 5, 6, 7],
      );

      // Collapse the restored range as well, then lower the cap to 1: only the
      // first range survives, and its hidden lines stay hidden.
      await _tapToggle(tester, 5);
      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 3, 5, 7],
        reason: '5..6 collapsed hides only line 6; line 7 stays visible',
      );
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 1,
      );
      await _settle(tester);
      expect(
        _foldModel(tester)
            .map((FoldingRegion r) => (r.startLine, r.isCollapsed))
            .toList(),
        <(int, bool)>[(1, true)],
      );
      expect(_foldToggle(3), findsNothing);
      expect(_foldToggle(5), findsNothing);
      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 3, 4, 5, 6, 7],
      );

      // Raising the cap again restores both dropped ranges, still collapsed.
      controller.options = controller.options.copyWith(
        foldingMaximumRegions: 4,
      );
      await _settle(tester);
      expect(
        _foldModel(tester)
            .map((FoldingRegion r) => (r.startLine, r.isCollapsed))
            .toList(),
        <(int, bool)>[(1, true), (3, true), (5, true)],
      );
      expect(
        _rows(tester).map((EditorLine r) => r.lineNumber),
        <int>[1, 3, 5, 7],
        reason: 'the restored ranges kept the collapse state set before the cap '
            'dropped them',
      );
    },
  );

  testWidgets('foldingMaximumRegions 0 drops every host range', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 0),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 2, isCollapsed: true),
            FoldingRegion(startLine: 3, endLine: 4),
          ],
        ),
      ),
    );
    await _settle(tester);

    expect(_foldModel(tester), isEmpty);
    expect(_foldToggle(1), findsNothing);
    expect(_foldToggle(3), findsNothing);
    expect(
      _rows(tester),
      hasLength(7),
      reason: 'a zero cap hides nothing, like upstream RangesCollector',
    );
  });

  testWidgets('the sticky folding candidate gets the truncated host list', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 2),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 2),
            FoldingRegion(startLine: 3, endLine: 4),
            FoldingRegion(startLine: 5, endLine: 6),
          ],
        ),
      ),
    );
    await _settle(tester);
    SemiCodeEditorStateOf state = _state(tester);
    expect(
      state.stickyFoldingSourceForTest.regions!
          .map((FoldingRegion r) => r.startLine)
          .toList(),
      <int>[1, 3],
      reason:
          'upstream sticky `SyntaxRangeProvider` receives the sanitized '
          '(capped) `FoldingRegions`; the host explicit stand-in is capped too',
    );

    controller.options = controller.options.copyWith(
      foldingMaximumRegions: 4,
    );
    await _settle(tester);
    state = _state(tester);
    expect(
      state.stickyFoldingSourceForTest.regions!
          .map((FoldingRegion r) => r.startLine)
          .toList(),
      <int>[1, 3, 5],
      reason: 'raising the cap re-resolves the sticky source from the full list',
    );
  });

  testWidgets('manual host ranges sit outside the foldingMaximumRegions cap', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a\nb\nc\nd\ne\nf\ng',
      options: MonacoEditorOptions(foldingMaximumRegions: 1),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          foldingRegions: const <FoldingRegion>[
            FoldingRegion(startLine: 1, endLine: 2, isManual: true),
            FoldingRegion(startLine: 3, endLine: 4),
            FoldingRegion(startLine: 5, endLine: 6),
          ],
        ),
      ),
    );
    await _settle(tester);

    // Upstream `FoldingModel.update` caps the provider ranges, then merges
    // the user-defined (`FoldSource.userDefined`) ranges; a manual range does
    // not consume the provider budget. Here the one non-manual slot keeps
    // 3..4 and the manual 1..2 survives on top.
    expect(
      _foldModel(tester)
          .map((FoldingRegion r) => (r.startLine, r.isManual))
          .toList(),
      <(int, bool)>[(1, true), (3, false)],
    );
    expect(_foldToggle(1), findsOneWidget);
    expect(_foldToggle(3), findsOneWidget);
    expect(_foldToggle(5), findsNothing);
  });
}
