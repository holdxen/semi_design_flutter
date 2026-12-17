// Port of the `UnchangedRegion` suite in upstream
// `src/vs/editor/test/browser/widget/diffEditorWidget.test.ts`:
//
//   * Everything changed
//   * Nothing changed
//   * Change in the middle  -> regions `[1,47) - [1,47)` and `[63,101) - [63,101)`
//   * Change at the end     -> region `[1,96) - [1,96)`
//
// Upstream asserts `UnchangedRegion.fromDiffs(changes, lineCount, lineCount,
// minimumLineCount: 3, minContext: 3)` directly. `DiffModel.render` is the Dart
// equivalent: it keeps `contextLineCount` rows next to each change (and at a
// touched document edge), hides the middle only when it is at least
// `minimumLineCount` rows long, and reports each band's hidden original /
// modified ranges. The `Nothing changed` case never renders a band: upstream's
// `HideUnchangedRegionsFeature` filters out the single full-document region, so
// identical documents stay fully visible.
//
// The widget assertions at the bottom check the same regions through
// `SemiDiffEditor`'s display rows.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';

List<String> _lines(int count) => <String>[
  for (int i = 1; i <= count; i++) 'line $i',
];

/// Copies [lines] and replaces 1-based lines `start..start+count-1` with
/// `[prefix][lineNumber]`.
List<String> _changedLines(
  List<String> lines, {
  required int start,
  required int count,
  required String prefix,
}) {
  final List<String> result = List<String>.of(lines);
  for (int line = start; line < start + count; line++) {
    result[line - 1] = '$prefix$line';
  }
  return result;
}

String _bandRanges(DiffModel model) {
  final DiffRender render = model.render(
    theme: SemiDiffTheme.light,
    hideUnchangedRegions: true,
    contextLineCount: 3,
    minimumLineCount: 3,
  );
  return render.collapsedBands
      .map(
        (DiffCollapsedBand band) =>
            '${band.hiddenOriginalRange} - ${band.hiddenModifiedRange}',
      )
      .join(', ');
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 1000, height: 700, child: child),
    ),
  ),
);

void main() {
  setUp(() {
    clearFontMeasurementCache();
    // Wider than the default 800px test surface so the diff stays above
    // `renderSideBySideInlineBreakpoint` (900) and renders side by side.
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

  test('Everything changed', () {
    final DiffModel model = DiffModel.compute(
      originalLines: <String>[for (int i = 0; i < 10; i++) 'original $i'],
      modifiedLines: <String>[for (int i = 0; i < 10; i++) 'modified $i'],
    );
    expect(_bandRanges(model), '');
  });

  test('Nothing changed', () {
    final DiffModel model = DiffModel.compute(
      originalLines: _lines(10),
      modifiedLines: _lines(10),
    );
    // Upstream `fromDiffs` yields `[1,11) - [1,11)`; `HideUnchangedRegions`
    // then drops a region covering the whole document, so nothing collapses.
    expect(_bandRanges(model), '');
  });

  test('Change in the middle', () {
    final List<String> original = _lines(100);
    final DiffModel model = DiffModel.compute(
      originalLines: _changedLines(
        original,
        start: 50,
        count: 10,
        prefix: 'original ',
      ),
      modifiedLines: _changedLines(
        original,
        start: 50,
        count: 10,
        prefix: 'modified ',
      ),
    );
    // Change covers rows 49..58; unchanged rows 0..48 and 59..99.
    expect(_bandRanges(model), '[1,47) - [1,47), [63,101) - [63,101)');
    // 46 hidden rows before + 13 visible rows + 38 hidden rows + 3 context
    // rows => 18 display rows with two bands.
    final DiffRender render = model.render(
      theme: SemiDiffTheme.light,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
    );
    expect(render.rows, hasLength(18));
    expect(render.collapsedBands, hasLength(2));
    expect(render.collapsedBands[0].hiddenLineCount, 46);
    expect(render.collapsedBands[1].hiddenLineCount, 38);
  });

  test('Change at the end', () {
    // Line 99 changes; line 100 stays unchanged (upstream mapping changes
    // original line 99 and leaves the trailing line untouched, yielding
    // `[1,96) - [1,96)`).
    final List<String> modified = _lines(100);
    modified[98] = 'changed 99';
    final DiffModel model = DiffModel.compute(
      originalLines: _lines(100),
      modifiedLines: modified,
    );
    expect(_bandRanges(model), '[1,96) - [1,96)');
    final DiffRender render = model.render(
      theme: SemiDiffTheme.light,
      hideUnchangedRegions: true,
      contextLineCount: 3,
      minimumLineCount: 3,
    );
    // band + lines 96..98 + changed 99 + line 100.
    expect(render.rows, hasLength(6));
    expect(render.collapsedBands.single.hiddenLineCount, 95);
  });

  testWidgets(
    'SemiDiffEditor renders the middle-change regions and their bands',
    (WidgetTester tester) async {
      final List<String> original = _changedLines(
        _lines(100),
        start: 50,
        count: 10,
        prefix: 'original ',
      );
      final List<String> modified = _changedLines(
        _lines(100),
        start: 50,
        count: 10,
        prefix: 'modified ',
      );
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: original.join('\n'),
            modifiedText: modified.join('\n'),
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();

      // One band per pane per region, with the upstream hidden counts.
      expect(find.text('46 hidden lines'), findsNWidgets(2));
      expect(find.text('38 hidden lines'), findsNWidgets(2));
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      // The panes are real inner editors over the 100-line model documents; the
      // 18 "rows" of the previous display-document renderer were the 16 visible
      // model lines plus the two band placeholder rows.
      expect(views[0].document.getLineCount(), 100);
      expect(views[1].document.getLineCount(), 100);
      expect(views[0].viewModel!.viewLineCount, 16);
      expect(views[1].viewModel!.viewLineCount, 16);
      // The visible sequence: 3 context lines, the 10 changed lines and the 3
      // context lines before the second hidden run.
      String contentAt(MonacoEditorView view, int viewRow) =>
          view.viewModel!.getLine(viewRow).content;
      expect(
        <String>[
          for (int row = 1; row <= 16; row++) contentAt(views[0], row),
        ],
        <String>[
          'line 47',
          'line 48',
          'line 49',
          'original 50',
          'original 51',
          'original 52',
          'original 53',
          'original 54',
          'original 55',
          'original 56',
          'original 57',
          'original 58',
          'original 59',
          'line 60',
          'line 61',
          'line 62',
        ],
      );
      expect(contentAt(views[1], 4), 'modified 50');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SemiDiffEditor keeps identical documents fully visible (no full-doc band)',
    (WidgetTester tester) async {
      final List<String> lines = _lines(10);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: lines.join('\n'),
            modifiedText: lines.join('\n'),
            hideUnchangedRegions: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('hidden lines'), findsNothing);
      final List<MonacoEditorView> views = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .toList();
      expect(views[0].document.getLineCount(), 10);
      expect(views[1].document.getLineCount(), 10);
      expect(tester.takeException(), isNull);
    },
  );
}
