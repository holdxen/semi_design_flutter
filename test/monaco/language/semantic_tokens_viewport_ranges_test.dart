// Upstream-derived tests for `getVisibleRangesPlusViewportAboveBelow`.
//
// Upstream: VS Code `bfbf12b35b9`
//   * `src/vs/editor/common/viewModel/viewModelImpl.ts:635-647`
//     (`getVisibleRangesPlusViewportAboveBelow`): the completely-visible band
//     expanded by `Math.max(20, Math.round(layoutInfo.height / lineHeight))`
//     view lines above and below, clamped to the view line count, then
//     converted to model ranges with hidden areas removed
//     (`_toModelVisibleRanges`, :658-695);
//   * `src/vs/editor/common/viewLayout/linesLayout.ts:613-732`
//     (`getLinesViewportData`): the `completelyVisibleStartLineNumber` /
//     `completelyVisibleEndLineNumber` trimming of partially visible edges;
//   * `src/vs/editor/contrib/semanticTokens/browser/viewportSemanticTokens.ts:160`
//     — the viewport contribution requests exactly these ranges.
//
// Dart target: `getVisibleRangesPlusViewportAboveBelow` in
// `lib/src/monaco/language/semantic_tokens_viewport_rendering.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/language/semantic_tokens_viewport_rendering.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart'
    show FoldingRegion;
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

Document _documentWithLines(int count) => Document.create(
  List<String>.generate(count, (int i) => 'line ${i + 1}').join('\n'),
);

/// A `ViewModel` + `TextModel` + `ViewLayout` trio for one document.
class _Harness {
  _Harness(int lineCount, {this.scrollTop = 0, this.viewportHeight = 200})
    : document = _documentWithLines(lineCount) {
    model = TextModel.wrap(document);
    viewModel = ViewModel(model);
  }

  final Document document;
  final double scrollTop;
  final double viewportHeight;
  late final TextModel model;
  late final ViewModel viewModel;

  ViewLayout layout() => ViewLayout(
    metrics: _metrics,
    viewLineCount: viewModel.getLineCount(),
    scrollTop: scrollTop,
    viewportHeight: viewportHeight,
  );

  List<Range> ranges() => getVisibleRangesPlusViewportAboveBelow(
    layout: layout(),
    viewModel: viewModel,
    document: document,
  );

  void dispose() {
    viewModel.dispose();
    model.dispose();
  }
}

void main() {
  group(
    'getVisibleRangesPlusViewportAboveBelow (viewModelImpl.ts:635-647)',
    () {
      test('expands the completely-visible band by max(20, height/lineHeight) '
          'view lines above and below', () {
        // 100 lines of 20px, a 200px viewport scrolled to 1010:
        //   visible band: 51..61 (1010 falls inside line 51, 1210 inside 61)
        //   completely visible: 52..60 (line 51 is cut at the top, 61 at the
        //   bottom)
        //   linesAround = max(20, round(200 / 20)) = 20
        //   -> view lines 32..80
        final _Harness harness = _Harness(100, scrollTop: 1010);
        addTearDown(harness.dispose);
        final Document document = harness.document;
        expect(harness.ranges(), <Range>[
          Range(32, 1, 80, document.getLineMaxColumn(80)),
        ]);
      });

      test('clamps the expanded span to the view line count at both ends', () {
        // At the top: view lines 1..10 visible, completely visible 1..10,
        // 1 - 20 clamps to 1, 10 + 20 = 30.
        final _Harness top = _Harness(100);
        addTearDown(top.dispose);
        expect(top.ranges(), <Range>[
          Range(1, 1, 30, top.document.getLineMaxColumn(30)),
        ]);

        // At the bottom: scrollTop 1800 shows 91..100 completely; 91 - 20 = 71,
        // 100 + 20 clamps to 100.
        final _Harness bottom = _Harness(100, scrollTop: 1800);
        addTearDown(bottom.dispose);
        expect(bottom.ranges(), <Range>[
          Range(71, 1, 100, bottom.document.getLineMaxColumn(100)),
        ]);
      });

      test('linesAround scales with the viewport when height/lineHeight '
          'exceeds 20', () {
        // 600px / 20px = 30 > 20 -> 30 view lines around.
        final _Harness harness = _Harness(
          200,
          scrollTop: 0,
          viewportHeight: 600,
        );
        addTearDown(harness.dispose);
        expect(harness.ranges(), <Range>[
          Range(1, 1, 60, harness.document.getLineMaxColumn(60)),
        ]);
      });

      test('only trims the end edge when the start edge did not consume the '
          'single visible line', () {
        // 20px viewport scrolled to 10: visible band 1..2, line 1 is cut at the
        // top so the completely-visible start advances to 2; upstream's
        // `if (completelyVisibleStartLineNumber < completelyVisibleEndLineNumber)`
        // guard then skips the end trim, leaving 2..2 -> 2 - 20 = 1 .. 2 + 20.
        final _Harness harness = _Harness(
          100,
          scrollTop: 10,
          viewportHeight: 20,
        );
        addTearDown(harness.dispose);
        expect(harness.ranges(), <Range>[
          Range(1, 1, 22, harness.document.getLineMaxColumn(22)),
        ]);
      });

      test('hidden areas split the expanded span into model ranges '
          '(_toModelVisibleRanges)', () {
        // Hide model lines 5..9 (`[5, 10)`). The view then has 35 view lines:
        // view 1..4 -> model 1..4, view 5..30 -> model 10..35.
        // Visible band 1..10, expanded by 20: view 1..30 ->
        // model ranges 1..4 and 10..35, exactly what subtracting the hidden
        // area from the converted 1..35 model range produces upstream.
        final _Harness harness = _Harness(40);
        addTearDown(harness.dispose);
        harness.viewModel.setHiddenAreas(
          <({int startLineNumber, int endLineNumberExclusive})>[
            (startLineNumber: 5, endLineNumberExclusive: 10),
          ],
        );
        final Document document = harness.document;
        expect(harness.ranges(), <Range>[
          Range(1, 1, 4, document.getLineMaxColumn(4)),
          Range(10, 1, 35, document.getLineMaxColumn(35)),
        ]);
      });

      test('a collapsed fold hides its body lines but keeps its head row', () {
        // Fold 5..9 collapsed: view lines 1..5 -> model 1..5, view 6..36 ->
        // model 10..40. Expanded view 1..30 -> model 1..5 and 10..34.
        final _Harness harness = _Harness(40);
        addTearDown(harness.dispose);
        harness.viewModel.setCollapsedRegions(<FoldingRegion>[
          const FoldingRegion(startLine: 5, endLine: 9, isCollapsed: true),
        ]);
        final Document document = harness.document;
        expect(harness.ranges(), <Range>[
          Range(1, 1, 5, document.getLineMaxColumn(5)),
          Range(10, 1, 34, document.getLineMaxColumn(34)),
        ]);
      });

      test(
        'a model with no hidden areas yields one contiguous model range',
        () {
          final _Harness harness = _Harness(5);
          addTearDown(harness.dispose);
          // Whole document visible: view 1..5 completely visible; 5 + 20 clamps
          // to 5.
          expect(harness.ranges(), <Range>[
            Range(1, 1, 5, harness.document.getLineMaxColumn(5)),
          ]);
        },
      );
    },
  );
}
