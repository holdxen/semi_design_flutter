// Regression for the "two diffs stacked + Bad state: No element" bug seen in
// SVNexus' changes view when switching between diff tabs.
//
// A `SemiDiffEditor` that is reused in place (no key) updates its inner
// editors' text with `controller.value = ...` in `didUpdateWidget`. That is an
// incremental `pushEditOperations` in the text buffer, so the pane's
// `ViewModel` outlives the replacement and keeps the previous document's
// hidden unchanged-region ranges. When the new document is shorter those stale
// ranges can cover every new line: upstream `viewModelLines.ts` prevents that
// (`_ensureAtLeastOneVisibleLine` / `Cannot have everything be hidden =>
// reveal everything`), the port used to end up with an empty projection and
// `ViewModel._lineAt` then threw `Bad state: No element` on `.last`.
//
// These tests pin the upstream-visible behaviours: the editor must not throw,
// and the new document's text must be visible / selected cleanly.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';

String _lines(int n, String prefix) =>
    List<String>.generate(n, (int i) => '$prefix ${i + 1}').join('\n');

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 600, child: child),
    ),
  ),
);

void main() {
  testWidgets(
    'reusing SemiDiffEditor for a shorter document drops stale hidden areas',
    (WidgetTester tester) async {
      // Old document: 400 lines, one change -> hideUnchangedRegions collapses
      // 1..196 and 204..400 on both sides.
      final String oldOriginal = _lines(400, 'A');
      final String oldModified = oldOriginal.replaceFirst('A 200', 'A changed');
      // New document: 60 lines, shorter than the old hidden range.
      final String newOriginal = _lines(60, 'B');
      final String newModified = newOriginal.replaceFirst('B 30', 'B changed');

      Widget build(String original, String modified) => _host(
        SemiDiffEditor(
          originalText: original,
          modifiedText: modified,
          hideUnchangedRegions: true,
          contextLineCount: 3,
          renderSideBySide: true,
          useInlineViewWhenSpaceIsLimited: false,
        ),
      );

      await tester.pumpWidget(build(oldOriginal, oldModified));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);

      // Move the caret into the collapsed tail, like a user who clicked a
      // change further down.
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      for (final MonacoEditorView view in views) {
        view.controller?.setSelections(<Selection>[
          Selection.collapsed(const Position(350, 1)),
        ]);
      }
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.takeException(), isNull);

      // Same State (no key): `didUpdateWidget` replaces both texts in place.
      await tester.pumpWidget(build(newOriginal, newModified));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // The stale hidden ranges must not leave the new document with an empty
      // projection; the upstream fallback keeps at least one visible line.
      // No exception is the primary contract.
      expect(tester.takeException(), isNull);

      final List<DiffEditorPane> panes = tester
          .widgetList<DiffEditorPane>(find.byType(DiffEditorPane))
          .toList();
      expect(panes, hasLength(2));
      for (int i = 0; i < panes.length; i++) {
        final DiffEditorPaneStateTestApi api = tester.state(
          find.byType(DiffEditorPane).at(i),
        ) as DiffEditorPaneStateTestApi;
        expect(
          api.viewModelForTest!.viewLineCount,
          greaterThan(0),
          reason: 'a non-empty model can never project to zero view lines',
        );
      }
      // Both inner controllers hold the new document text.
      expect(panes[0].controller.value, newOriginal);
      expect(panes[1].controller.value, newModified);
    },
  );

  testWidgets(
    'setHiddenAreas covering every line reveals everything (upstream rule)',
    (WidgetTester tester) async {
      // Direct ViewModel-level check of `viewModelLines.ts:246-249`.
      final Document document = Document.create(_lines(10, 'L'));
      addTearDown(document.dispose);
      final TextModel model = TextModel.wrap(document);
      addTearDown(model.dispose);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);

      // Hide all 10 lines: upstream calls `setHiddenAreas([])` internally and
      // every line becomes visible again, with no hidden range left.
      viewModel.setHiddenAreas(<({int startLineNumber, int endLineNumberExclusive})>[
        (startLineNumber: 1, endLineNumberExclusive: 11),
      ]);
      expect(viewModel.viewLineCount, 10);
      expect(viewModel.getHiddenAreas(), isEmpty);
      expect(viewModel.hiddenAreas, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a content flush (setValue) resets hidden areas and folds',
    (WidgetTester tester) async {
      final Document document = Document.create(_lines(100, 'L'));
      addTearDown(document.dispose);
      final TextModel model = TextModel.wrap(document);
      addTearDown(model.dispose);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(viewModel.dispose);

      viewModel.setHiddenAreas(<({int startLineNumber, int endLineNumberExclusive})>[
        (startLineNumber: 1, endLineNumberExclusive: 90),
      ]);
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 95, endLine: 99, isCollapsed: true),
      ]);
      expect(viewModel.viewLineCount, lessThan(100));

      // Whole-document replacement: upstream's `onModelFlushed` clears both.
      model.setValue(_lines(30, 'N'));
      expect(viewModel.viewLineCount, 30);
      expect(viewModel.getHiddenAreas(), isEmpty);
      expect(viewModel.hiddenAreas, isEmpty);
      expect(viewModel.collapsedRegions, isEmpty);
      expect(viewModel.getLineContent(1), 'N 1');
      expect(tester.takeException(), isNull);
    },
  );
}
