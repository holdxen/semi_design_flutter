// Upstream-derived widget tests for the side-by-side editor pane
// (`lib/src/monaco/diff/editor/diff_editor_pane.dart`).
//
// The pane is the port's counterpart of one inner `CodeEditorWidget` inside
// `DiffEditorWidget` (`components/diffEditorEditors.ts` +
// `components/diffEditorViewZones/diffEditorViewZones.ts` +
// `features/hideUnchangedRegionsFeature.ts`):
//
//   * it renders the **real model document** through `MonacoEditorView`
//     (+ `ViewModel`), so the document line count is the model's line count and
//     alignment is not achieved by spacer lines in a document;
//   * alignment comes from `ViewZoneSpec`s (`kind: diffSpacer`, a `diagonal-fill`
//     placeholder like upstream `createFakeLinesDiv()`), whose heights make both
//     panes' content heights equal;
//   * collapsed unchanged regions are hidden through
//     `ViewModel.setCollapsedRegions` (the port's `setHiddenAreas` hook) and the
//     band is a `diffCollapsed` zone of 24 px whose builder renders the shared
//     `DiffCollapsedBandWidget`;
//   * decorations are applied in model coordinates.
//
// These tests pump the pane directly (no `SemiDiffEditor`) so the architecture is
// verified independently of the widget wiring.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_collapsed_band.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 13,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);
const double _lineHeight = 20;
const TextStyle _textStyle = TextStyle(fontSize: 13, height: 1.0);
final SemiDiffTheme _theme = SemiDiffTheme.light;

DiffModel _model(List<String> original, List<String> modified) =>
    DiffModel.compute(originalLines: original, modifiedLines: modified);

List<String> _lines(int count, {int? changedAt}) => <String>[
  for (int i = 1; i <= count; i++)
    i == changedAt ? 'line $i changed' : 'line $i',
];

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: SizedBox(width: 600, height: 300, child: child),
  ),
);

({DiffEditorProjection original, DiffEditorProjection modified}) _project(
  DiffModel model, {
  bool hideUnchangedRegions = false,
  Map<int, DiffCollapseReveal> revealed = const <int, DiffCollapseReveal>{},
  Set<int> expanded = const <int>{},
}) => buildDiffEditorSideProjections(
  model: model,
  theme: _theme,
  lineHeight: _lineHeight,
  hideUnchangedRegions: hideUnchangedRegions,
  contextLineCount: 3,
  minimumLineCount: 3,
  revealed: revealed,
  expanded: expanded,
);

void main() {
  /// Pumps one pane and returns its view + scroll state.
  ///
  /// Every call owns its controller/scroll state and disposes them at teardown,
  /// so a test can pump several panes and compare them.
  Future<
    ({MonacoEditorView view, EditorScrollState scroll, Finder band})
  >
  pumpPane(
    WidgetTester tester, {
    required DiffModel model,
    required bool isOriginal,
    required DiffEditorProjection projection,
    required String sideLabel,
  }) async {
    final String text = isOriginal
        ? model.originalSource.join('\n')
        : model.modifiedSource.join('\n');
    final MonacoEditorController controller = MonacoEditorController(
      text: text,
      options: MonacoEditorOptions(readOnly: true),
    );
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(() {
      controller.dispose();
      scroll.dispose();
    });
    await tester.pumpWidget(
      _host(
        DiffEditorPane(
          controller: controller,
          document: controller.model,
          metrics: _metrics,
          textStyle: _textStyle,
          colors: SemiCodeTheme.vs.colors,
          scroll: scroll,
          gutterWidth: 50,
          projection: projection,
          isOriginal: isOriginal,
          sideLabel: sideLabel,
          theme: _theme,
          showLineNumbers: true,
          showIndentGuides: false,
          showScrollbars: false,
          renderIndicators: true,
          persistentCollapseControl: false,
          onExpand: (int id) {},
          onRevealAbove: (DiffCollapsedBand band) {},
          onRevealBelow: (DiffCollapsedBand band) {},
        ),
      ),
    );
    await tester.pump();
    return (
      view: tester.widget<MonacoEditorView>(find.byType(MonacoEditorView)),
      scroll: scroll,
      band: find.byType(DiffCollapsedBandWidget),
    );
  }

  testWidgets('renders the real model document, not materialised rows', (
    WidgetTester tester,
  ) async {
    // A 20-line block inserted after line 20 of a 60-line file: the original
    // pane must pad with a 20-line spacer *view zone* instead of 20 synthetic
    // lines in its document.
    final List<String> original = _lines(60);
    final List<String> modified = <String>[
      ..._lines(20),
      for (int i = 21; i <= 40; i++) 'inserted $i',
      for (int i = 21; i <= 60; i++) 'line $i',
    ];
    final DiffModel model = _model(original, modified);
    final p = _project(model);
    final originalPane = await pumpPane(
      tester,
      model: model,
      isOriginal: true,
      projection: p.original,
      sideLabel: 'original',
    );
    expect(tester.takeException(), isNull);
    expect(originalPane.view.document.getLineCount(), 60);
    expect(originalPane.view.document.getLineContent(21), 'line 21');
    // The spacer is a view zone (upstream `createFakeLinesDiv`), not a document
    // line: its placeholder carries a stable key.
    expect(
      find.byKey(const ValueKey<String>('diff-spacer-original-0')),
      findsOneWidget,
    );

    // Alignment: the original pane (60 lines + one 20-line spacer zone) has the
    // same content height as the modified pane (80 lines) — upstream's invariant
    // that keeps both inner editors' scroll extents equal.
    final modifiedPane = await pumpPane(
      tester,
      model: model,
      isOriginal: false,
      projection: p.modified,
      sideLabel: 'modified',
    );
    expect(modifiedPane.view.document.getLineCount(), 80);
    expect(
      modifiedPane.scroll.contentHeight,
      closeTo(originalPane.scroll.contentHeight, 0.001),
    );
  });

  testWidgets('applies model-space decorations', (WidgetTester tester) async {
    final DiffModel model = _model(
      <String>['x', 'y'],
      <String>['x', 'n', 'y'],
    );
    final p = _project(model);
    final modified = await pumpPane(
      tester,
      model: model,
      isOriginal: false,
      projection: p.modified,
      sideLabel: 'modified',
    );
    await tester.pump();
    final List<EditorDecoration> decorations = modified.view.decorations;
    final EditorDecoration line = decorations.firstWhere(
      (EditorDecoration d) => d.kind == EditorDecorationKind.line,
    );
    // The inserted model line 2, in model coordinates (a display-row mapping
    // would have produced a different row first).
    expect(line.range.startLineNumber, 2);
    expect(line.range.endLineNumber, 2);
    expect(line.color, _theme.insertedLine);
  });

  testWidgets('hides a collapsed unchanged run and renders its band zone', (
    WidgetTester tester,
  ) async {
    final DiffModel model = _model(_lines(40), _lines(40, changedAt: 40));
    final p = _project(model, hideUnchangedRegions: true);
    final original = await pumpPane(
      tester,
      model: model,
      isOriginal: true,
      projection: p.original,
      sideLabel: 'original',
    );
    expect(tester.takeException(), isNull);
    // The document is untouched: 40 model lines, no synthetic placeholder row.
    expect(original.view.document.getLineCount(), 40);
    // The band is a 24px placeholder view zone with the shared band widget.
    expect(find.byType(DiffCollapsedBandWidget), findsOneWidget);
    expect(find.text('36 hidden lines'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('diff-unchanged-band-original')),
      findsOneWidget,
    );
    // Top/bottom reveal strips live in the same overlay.
    expect(
      find.byKey(const ValueKey<String>('diff-reveal-above-original-0')),
      findsOneWidget,
    );

    // The projection keeps only the 4 visible model lines in the view model
    // (`setHiddenAreas` removes the hidden middle), plus the 24px band zone.
    expect(original.view.viewModel!.viewLineCount, 4);
  });

  testWidgets('a partial reveal shrinks what is hidden', (
    WidgetTester tester,
  ) async {
    final DiffModel model = _model(_lines(40), _lines(40, changedAt: 40));
    final int runId = model
        .unchangedRuns(contextLineCount: 3, minimumLineCount: 3)
        .single
        .id;
    final p = _project(
      model,
      hideUnchangedRegions: true,
      revealed: <int, DiffCollapseReveal>{
        runId: const DiffCollapseReveal(top: 5),
      },
    );
    final original = await pumpPane(
      tester,
      model: model,
      isOriginal: true,
      projection: p.original,
      sideLabel: 'original',
    );
    expect(find.text('31 hidden lines'), findsOneWidget);
    // 4 context lines + the 5 revealed rows stay visible.
    expect(original.view.viewModel!.viewLineCount, 9);
  });

  testWidgets('a fully revealed run leaves no band zone', (
    WidgetTester tester,
  ) async {
    final DiffModel model = _model(_lines(40), _lines(40, changedAt: 40));
    final int runId = model
        .unchangedRuns(contextLineCount: 3, minimumLineCount: 3)
        .single
        .id;
    final p = _project(
      model,
      hideUnchangedRegions: true,
      expanded: <int>{runId},
    );
    final original = await pumpPane(
      tester,
      model: model,
      isOriginal: true,
      projection: p.original,
      sideLabel: 'original',
    );
    expect(find.byType(DiffCollapsedBandWidget), findsNothing);
    // No hidden area and no band zone: every model line is projected.
    expect(original.view.viewModel!.viewLineCount, 40);
  });
}
