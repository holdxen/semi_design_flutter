// Upstream-derived tests for `ICodeEditor.getOffsetForColumn` and
// `ICodeEditor.getWidthOfLine` (`MON-CORE-02` D5 / `MON-F-06`).
//
// Upstream sources:
// * `src/vs/editor/browser/editorBrowser.ts:1221-1228` — interface doc:
//   `getOffsetForColumn` is horizontal left offset "w.r.t to the beginning of
//   the line" and works only while the line is rendered in the viewport.
// * `src/vs/editor/browser/widget/codeEditor/codeEditorWidget.ts:1670-1699` —
//   public `getOffsetForColumn`/`getWidthOfLine` `hasRealView` guard returning
//   `-1`; public `getWidthOfLine` delegates to `view.getLineWidth`; DOM `left`
//   conversion at `:1678` is `getOffsetForColumn(...) + glyphMarginWidth +
//   lineNumbersWidth + decorationsWidth - getScrollLeft()`.
// * `src/vs/editor/browser/view.ts:683-705` — `validatePosition` then
//   `convertModelPositionToViewPosition` then `visibleRangeForPosition` →
//   `visibleRange.left` (`getOffsetForColumn`); EOL model position → view line →
//   `_viewLines.getLineWidth(viewLine)` (`getLineWidth`).
// * `src/vs/editor/browser/viewParts/viewLines/viewLines.ts:400-413,482-508` —
//   `getLineWidth` and `_visibleRangesForLineRange` return `-1`/`null` outside
//   `[rendStartLineNumber, rendEndLineNumber]`; `visibleRangeForPosition` returns
//   `HorizontalPosition(..., ranges[0].left)` (rounded, `renderingContext.ts:201-207`).
// * `src/vs/editor/browser/viewParts/viewLines/viewLine.ts:292-315,386-396` —
//   `ranges[0].left` is `_getColumnPixelOffset(lineNumber, column)` from the
//   start of the VIEW line's content; columns past `stopRenderingLineAfter + 1`
//   yield `left = getWidth(context)`; `getWidth` is rounded to integer px.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_horizontal_geometry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

class _Source {
  _Source(String text, {int tabSize = 4}) : document = Document.create(text) {
    model = TextModel.wrap(document, tabSize: tabSize);
    viewModel = ViewModel(model);
  }

  final Document document;
  late final TextModel model;
  late final ViewModel viewModel;

  void dispose() {
    viewModel.dispose();
    model.dispose();
  }
}

Widget _host(Widget child, {double width = 400, double height = 200}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  );
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('EditorLineHorizontalGeometry pure rules', () {
    test('validateModelPosition clamps line and column like TextModel', () {
      final Document doc = Document.create('abcd\nef\nghi');
      addTearDown(doc.dispose);

      expect(
        EditorLineHorizontalGeometry.validateModelPosition(
          document: doc,
          lineNumber: 0,
          column: 3,
        ),
        const Position(1, 3),
      );
      expect(
        EditorLineHorizontalGeometry.validateModelPosition(
          document: doc,
          lineNumber: 99,
          column: 2,
        ),
        const Position(3, 2),
      );
      expect(
        EditorLineHorizontalGeometry.validateModelPosition(
          document: doc,
          lineNumber: 2,
          column: 0,
        ),
        const Position(2, 1),
      );
      expect(
        EditorLineHorizontalGeometry.validateModelPosition(
          document: doc,
          lineNumber: 2,
          column: 999,
        ),
        Position(2, doc.getLineMaxColumn(2)),
      );

      final TextModel model = TextModel.wrap(doc);
      addTearDown(model.dispose);
      expect(
        EditorLineHorizontalGeometry.validateModelPosition(
          document: doc,
          model: model,
          lineNumber: 99,
          column: 999,
        ),
        Position(3, model.getLineMaxColumn(3)),
      );
    });

    test('rendered range check is inclusive and excludes outside lines', () {
      // `viewLines.ts:401-405` and `:482-486`.
      for (final int line in <int>[10, 15, 20]) {
        expect(
          EditorLineHorizontalGeometry.isWithinRenderedRange(
            viewLineNumber: line,
            rendStartLineNumber: 10,
            rendEndLineNumber: 20,
          ),
          isTrue,
        );
      }
      for (final int line in <int>[9, 21]) {
        expect(
          EditorLineHorizontalGeometry.isWithinRenderedRange(
            viewLineNumber: line,
            rendStartLineNumber: 10,
            rendEndLineNumber: 20,
          ),
          isFalse,
        );
      }

      expect(
        EditorLineHorizontalGeometry.widthInRenderedViewLine(
          viewLineNumber: 21,
          viewLineCount: 100,
          rendStartLineNumber: 10,
          rendEndLineNumber: 20,
          renderedLineWidth: (_) => 123.4,
        ),
        -1,
      );
      expect(
        EditorLineHorizontalGeometry.widthInRenderedViewLine(
          viewLineNumber: 20,
          viewLineCount: 100,
          rendStartLineNumber: 10,
          rendEndLineNumber: 20,
          renderedLineWidth: (_) => 123.6,
        ),
        124.0,
      );
    });

    test('offsetInRenderedViewLine returns -1 outside range and line width past truncation', () {
      final Position vpos = Position(5, 2);
      expect(
        EditorLineHorizontalGeometry.offsetInRenderedViewLine(
          viewPosition: vpos,
          viewLineCount: 10,
          rendStartLineNumber: 6,
          rendEndLineNumber: 10,
          rawViewLineText: 'abcde',
          stopRenderingLineAfter: -1,
          columnOffset: (int l, int c) => (c - 1) * 8,
          renderedLineWidth: (_) => 40,
        ),
        -1,
      );

      // Rounded `HorizontalPosition.left` (`renderingContext.ts:201-207`).
      expect(
        EditorLineHorizontalGeometry.offsetInRenderedViewLine(
          viewPosition: Position(5, 2),
          viewLineCount: 10,
          rendStartLineNumber: 5,
          rendEndLineNumber: 10,
          rawViewLineText: 'abcde',
          stopRenderingLineAfter: -1,
          columnOffset: (int l, int c) => 10.6,
          renderedLineWidth: (_) => 40,
        ),
        11.0,
      );

      // `viewLine.ts:302-304`: past `stopRenderingLineAfter + 1`, `left` is the
      // rendered line width (not -1).
      expect(
        EditorLineHorizontalGeometry.offsetInRenderedViewLine(
          viewPosition: const Position(5, 9),
          viewLineCount: 10,
          rendStartLineNumber: 5,
          rendEndLineNumber: 10,
          rawViewLineText: 'abcdefghij',
          stopRenderingLineAfter: 4,
          columnOffset: (int l, int c) => 999,
          renderedLineWidth: (_) => 88.4,
        ),
        88.0,
      );
    });

    test('endOfLineModelPosition clamps line before reading maxColumn', () {
      final Document doc = Document.create('abcdef\nxy');
      addTearDown(doc.dispose);
      expect(
        EditorLineHorizontalGeometry.endOfLineModelPosition(
          document: doc,
          lineNumber: 0,
        ),
        const Position(1, 7),
      );
      expect(
        EditorLineHorizontalGeometry.endOfLineModelPosition(
          document: doc,
          lineNumber: 42,
        ),
        const Position(2, 3),
      );
    });
  });

  group('MonacoEditorView.getOffsetForColumn / getWidthOfLine', () {
    testWidgets('typed GlobalKey<MonacoEditorViewStateOf> call path works', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('abcde\nsecond line');
      addTearDown(doc.dispose);
      final GlobalKey<MonacoEditorViewStateOf> key =
          GlobalKey<MonacoEditorViewStateOf>();

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            key: key,
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            showIndentGuides: false,
          ),
        ),
      );
      await tester.pump();

      final MonacoEditorViewStateOf? state = key.currentState;
      expect(state, isNotNull);
      expect(state!.getOffsetForColumn(1, 1), 0);
      expect(state.getWidthOfLine(1), greaterThan(0));
      // Same facade via `tester.state<MonacoEditorViewStateOf>` with static types.
      final MonacoEditorViewStateOf viaFinder = tester
          .state<MonacoEditorViewStateOf>(find.byType(MonacoEditorView));
      expect(
        viaFinder.getOffsetForColumn(1, 3),
        state.getOffsetForColumn(1, 3),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'outside rendered viewport range returns -1, scrolling restores',
      (WidgetTester tester) async {
        final String text = List<String>.generate(
          200,
          (int i) => 'line ${i + 1} abcdefghij',
        ).join('\n');
        final Document doc = Document.create(text);
        addTearDown(doc.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final GlobalKey<MonacoEditorViewStateOf> key =
            GlobalKey<MonacoEditorViewStateOf>();

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              key: key,
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              scrollState: scroll,
              overscanRows: 2,
              showIndentGuides: false,
            ),
            height: 200,
          ),
        );
        await tester.pump();

        final MonacoEditorViewStateOf state = key.currentState!;
        final ViewLayout layout = state.debugLayout!;
        expect(layout.lastVisibleLine, lessThan(150));
        // Line 150 is far outside the rendered range → -1 (`viewLines.ts:401-405`
        // and `_visibleRangesForLineRange` null → `view.ts:691-693`).
        expect(state.getWidthOfLine(150), -1);
        expect(state.getOffsetForColumn(150, 1), -1);

        // A line built only in the overscan band (outside `firstVisibleLine ..
        // lastVisibleLine`, i.e. outside upstream `getLinesViewportData`'s
        // rendered range) also returns -1 even though a row slot exists.
        final int overscanOnlyLine = layout.lastVisibleLine + 1;
        if (overscanOnlyLine < layout.lastBuiltLine &&
            overscanOnlyLine <= 200) {
          expect(state.getWidthOfLine(overscanOnlyLine), -1);
          expect(state.getOffsetForColumn(overscanOnlyLine, 2), -1);
        }

        expect(state.getWidthOfLine(1), greaterThan(0));

        // Scroll line 150 into the viewport: widths/offsets become non-negative.
        scroll.setScrollPosition(top: 149 * 20.0);
        await tester.pump();
        await tester.pump();

        expect(state.getWidthOfLine(150), greaterThan(0));
        expect(state.getOffsetForColumn(150, 2), greaterThan(0));
        // Line 1 is now above the rendered range.
        expect(state.getWidthOfLine(1), -1);
        expect(state.getOffsetForColumn(1, 1), -1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('validatePosition clamping matches clamped positions', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('first\nabcde\nthird');
      addTearDown(doc.dispose);
      final GlobalKey<MonacoEditorViewStateOf> key =
          GlobalKey<MonacoEditorViewStateOf>();

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            key: key,
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            showIndentGuides: false,
          ),
        ),
      );
      await tester.pump();

      final MonacoEditorViewStateOf state = key.currentState!;
      expect(state.getOffsetForColumn(0, 4), state.getOffsetForColumn(1, 4));
      expect(state.getOffsetForColumn(-5, 4), state.getOffsetForColumn(1, 4));
      expect(state.getOffsetForColumn(999, 4), state.getOffsetForColumn(3, 4));
      expect(state.getOffsetForColumn(2, 0), state.getOffsetForColumn(2, 1));
      expect(
        state.getOffsetForColumn(2, 999),
        state.getOffsetForColumn(2, doc.getLineMaxColumn(2)),
      );
      expect(
        state.getOffsetForColumn(999, 999),
        state.getOffsetForColumn(3, doc.getLineMaxColumn(3)),
      );
    });

    testWidgets('ASCII column progression is uniform and shaped-consistent', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('abcde\nshort');
      addTearDown(doc.dispose);
      final GlobalKey<MonacoEditorViewStateOf> key =
          GlobalKey<MonacoEditorViewStateOf>();

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            key: key,
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            showIndentGuides: false,
          ),
        ),
      );
      await tester.pump();

      final MonacoEditorViewStateOf state = key.currentState!;
      final List<double> xs = <double>[
        for (int col = 1; col <= 6; col++) state.getOffsetForColumn(1, col),
      ];
      expect(xs.first, 0);
      for (int i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]));
      }
      // Uniform monospace advance (allow 1px rounding tolerance like upstream).
      final double total = xs.last - xs.first;
      for (int i = 1; i < xs.length; i++) {
        expect(xs[i] - xs[i - 1], closeTo(total / 5, 1.0));
      }

      // EOL position offset is relative to content origin and consistent with
      // the rendered row's shaped width (same coordinate frame, not beyond line).
      final double lineWidth = state.getWidthOfLine(1);
      expect(xs.last, lessThanOrEqualTo(lineWidth + 1));
      expect(lineWidth, greaterThan(0));

      // Inverse consistency with hit-test's shaped caret lookup on the row.
      final RenderEditorLine row = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .map((EditorLineWidget w) => w)
          .where((EditorLineWidget w) => w.line.text.startsWith('abcde'))
          .map(
            (EditorLineWidget w) =>
                tester.renderObject<RenderEditorLine>(find.byWidget(w)),
          )
          .first;
      for (int col = 1; col <= 6; col++) {
        expect(
          state.getOffsetForColumn(1, col),
          row.localOffsetOfColumn(col).roundToDouble(),
        );
      }
    });

    testWidgets('tab expansion advances by rendered tab width, not one char', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('a\tb\nnext');
      addTearDown(doc.dispose);
      final GlobalKey<MonacoEditorViewStateOf> key =
          GlobalKey<MonacoEditorViewStateOf>();

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            key: key,
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            tabSize: 4,
            showIndentGuides: false,
          ),
        ),
      );
      await tester.pump();

      final MonacoEditorViewStateOf state = key.currentState!;
      final double c1 = state.getOffsetForColumn(1, 1); // before 'a'
      final double c2 = state.getOffsetForColumn(1, 2); // tab start
      final double c3 = state.getOffsetForColumn(1, 3); // after tab ('b')
      final double c4 = state.getOffsetForColumn(1, 4); // EOL after 'b'

      expect(c1, 0);
      final double charStep = c2 - c1;
      final double tabSpan = c3 - c2;
      final double bStep = c4 - c3;
      expect(charStep, greaterThan(0));
      // Tab at visual column 1 with tabSize 4 expands to 3 spaces: rendered tab
      // width is ~3 character advances (and definitely not 1 char).
      expect(tabSpan, greaterThan(2 * charStep));
      expect(tabSpan, closeTo(3 * charStep, 2.0));
      expect(bStep, closeTo(charStep, 2.0));

      // Also compare with fallback grid formula `visualColumnForRawIndex`:
      // at col 2 visual=1, at col 3 visual=4 → 3 grid cells.
      expect(state.getWidthOfLine(1), greaterThanOrEqualTo(c4 - 1));
    });

    testWidgets('CJK offsets follow shaped row caret advances', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('你ab\nnext');
      addTearDown(doc.dispose);
      final GlobalKey<MonacoEditorViewStateOf> key =
          GlobalKey<MonacoEditorViewStateOf>();

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            key: key,
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            showIndentGuides: false,
          ),
        ),
      );
      await tester.pump();

      final MonacoEditorViewStateOf state = key.currentState!;
      final List<double> xs = <double>[
        for (int col = 1; col <= 4; col++) state.getOffsetForColumn(1, col),
      ];
      expect(xs.first, 0);
      for (int i = 1; i < xs.length; i++) {
        expect(xs[i], greaterThan(xs[i - 1]));
      }

      // Port uses shaped caret offsets (`TextPainter.getOffsetForCaret` via
      // `RenderEditorLine.localOffsetOfColumn`) on materialised rows, so CJK
      // advance is the shaped glyph advance (a monospace CJK glyph normally
      // advances ~2x halfwidth, and never collapses to 0 or 1 grid cell of the
      // raw code-unit index). Verify exact equality with shaped caret offsets:
      final Iterable<EditorLineWidget> widgets = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget));
      final EditorLineWidget target = widgets.firstWhere(
        (EditorLineWidget w) => w.line.text.startsWith('你ab'),
      );
      final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
        find.byWidget(target),
      );
      for (int col = 1; col <= 4; col++) {
        expect(
          state.getOffsetForColumn(1, col),
          row.localOffsetOfColumn(col).roundToDouble(),
        );
      }
      // Non-monospace / fallback check: shaped CJK width is >0 and fullwidth
      // CJK in the host monospace font is wider than a bare ASCII space cell if
      // the test platform font shapes it so; guard only non-degeneracy:
      expect(xs[1], greaterThan(0));
    });

    testWidgets(
      'word wrap: getWidthOfLine returns last segment width, not full line',
      (WidgetTester tester) async {
        // Line 1 wraps into 40 'a's (view line 1) and 'x' (view line 2).
        final String line1 = '${'a' * 40}x';
        final String text = '$line1\nx\n${List.filled(30, 'tail').join('\n')}';
        final _Source src = _Source(text);
        addTearDown(src.dispose);
        src.viewModel.setWrapColumn(40);
        expect(src.viewModel.getLine(1).content, 'a' * 40);
        expect(src.viewModel.getLine(2).content, 'x');
        expect(src.viewModel.getLine(2).modelLineNumber, 1);

        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final GlobalKey<MonacoEditorViewStateOf> key =
            GlobalKey<MonacoEditorViewStateOf>();

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              key: key,
              document: src.document,
              viewModel: src.viewModel,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              scrollState: scroll,
              showIndentGuides: false,
            ),
            height: 200,
          ),
        );
        await tester.pump();

        final MonacoEditorViewStateOf state = key.currentState!;
        final double w1 = state.getWidthOfLine(1);
        final double wLineOfJustX = state.getWidthOfLine(2);
        // Model line 1's EOL is on view line 2 ('x'), so its reported line width
        // is the width of 'x', NOT the 41-character logical line width!
        expect(w1, greaterThan(0));
        expect(w1, wLineOfJustX);
        expect(w1, lessThan(10 * _metrics.charWidth));

        // Offset of model EOL is relative to the start of its VIEW line (view
        // line 2), whereas col 41 (wrap boundary owned by segment 1 per
        // `ViewModel.modelToViewLine`) maps to view line 1's right edge.
        final double eolOffset = state.getOffsetForColumn(1, 42);
        final double boundaryOffset = state.getOffsetForColumn(1, 41);
        final double startOffset = state.getOffsetForColumn(1, 1);
        expect(startOffset, 0);
        expect(eolOffset, closeTo(w1, 2.0));
        expect(boundaryOffset, greaterThan(eolOffset * 10));

        // View line 1 scrolled out of rendered range, view line 2 still rendered:
        // model column 1 maps to view line 1 → -1; model EOL maps to view line 2 →
        // non-negative width (upstream `view.ts:688-702`).
        scroll.setScrollPosition(top: 20);
        await tester.pump();
        await tester.pump();
        final ViewLayout scrolledLayout = state.debugLayout!;
        expect(scrolledLayout.firstVisibleLine, greaterThanOrEqualTo(2));
        if (scrolledLayout.lastVisibleLine >= 2) {
          expect(state.getOffsetForColumn(1, 1), -1);
          expect(state.getWidthOfLine(1), greaterThan(0));
        }

        // Scrolling past view line 2 as well makes `getWidthOfLine(1)` -1.
        scroll.setScrollPosition(top: 40 * 5.0);
        await tester.pump();
        await tester.pump();
        expect(state.debugLayout!.firstVisibleLine, greaterThan(2));
        expect(state.getWidthOfLine(1), -1);
        expect(state.getOffsetForColumn(1, 42), -1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'offset excludes gutter and scrollLeft and satisfies codeEditorWidget :1678 formula',
      (WidgetTester tester) async {
        final String longLine = 'abcdefghij' * 20;
        final Document doc = Document.create(
          List<String>.generate(60, (_) => longLine).join('\n'),
        );
        addTearDown(doc.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: doc.getValue(),
          options: MonacoEditorOptions(
            lineNumbers: 'on',
            lineNumbersMinChars: 5,
            lineDecorationsWidth: 10,
          ),
        );
        addTearDown(controller.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final GlobalKey<MonacoEditorViewStateOf> key =
            GlobalKey<MonacoEditorViewStateOf>();

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              key: key,
              document: doc,
              controller: controller,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              scrollState: scroll,
              showIndentGuides: false,
            ),
            width: 300,
            height: 200,
          ),
        );
        await tester.pump();

        final MonacoEditorViewStateOf state = key.currentState!;

        double contentLeftOf(
          MonacoEditorOptions o, {
          int lineNumbersDigitCount = 2,
        }) {
          // Upstream `editorOptions.ts:3050-3074` layoutInfo gutter computation.
          final double lineDecorationsWidth = o.lineDecorationsWidth.toDouble();
          final double lineNumbersWidth = o.lineNumbers.isRendered
              ? (lineNumbersDigitCount < o.lineNumbersMinChars
                        ? o.lineNumbersMinChars
                        : lineNumbersDigitCount) *
                    _metrics.charWidth
              : 0.0;
          final double glyphMarginWidth = o.glyphMargin
              ? _metrics.lineHeight
              : 0.0;
          return glyphMarginWidth + lineNumbersWidth + lineDecorationsWidth;
        }

        double domLeftFromUpstream1678(double offset, double scrollLeft) {
          // codeEditorWidget.ts:1678:
          // `left = view.getOffsetForColumn(...) + layoutInfo.glyphMarginWidth +
          //         layoutInfo.lineNumbersWidth + layoutInfo.decorationsWidth -
          //         getScrollLeft()`
          return offset + contentLeftOf(controller.options) - scrollLeft;
        }

        final double baseOffset = state.getOffsetForColumn(5, 11);
        expect(baseOffset, greaterThan(0));
        expect(scroll.scrollLeft, 0);
        final double baseDomX = domLeftFromUpstream1678(
          baseOffset,
          scroll.scrollLeft,
        );
        expect(baseDomX, greaterThan(baseOffset));

        // Toggle lineNumbers off and widen lineDecorationsWidth + glyphMargin:
        // the view's content-space offset does NOT change, while the upstream
        // DOM x formula's contentLeft changes.
        final double oldContentLeft = contentLeftOf(controller.options);
        controller.options = controller.options.copyWith(
          lineNumbers: 'off',
          lineDecorationsWidth: 42,
          glyphMargin: true,
        );
        await tester.pump();
        final double newContentLeft = contentLeftOf(controller.options);
        expect(newContentLeft, isNot(oldContentLeft));
        expect(state.getOffsetForColumn(5, 11), baseOffset);
        expect(
          domLeftFromUpstream1678(
            state.getOffsetForColumn(5, 11),
            scroll.scrollLeft,
          ),
          closeTo(baseDomX - oldContentLeft + newContentLeft, 0.001),
        );

        // Scroll horizontally: getOffsetForColumn is UNSCROLLED content x so it
        // must not move; only the upstream DOM x subtracts scrollLeft.
        final double prevContentLeft = contentLeftOf(controller.options);
        scroll.setScrollPosition(left: 60);
        await tester.pump();
        await tester.pump();
        expect(scroll.scrollLeft, greaterThan(0));
        final double actualScrollLeft = scroll.scrollLeft;
        expect(state.getOffsetForColumn(5, 11), baseOffset);
        expect(
          state.getOffsetForColumn(5, 11) + prevContentLeft - actualScrollLeft,
          closeTo(
            baseDomX - oldContentLeft + newContentLeft - actualScrollLeft,
            0.001,
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'stopRenderingLineAfter truncation: columns past limit return rendered line width',
      (WidgetTester tester) async {
        // `viewLine.ts:292-315`: on a truncated line, a position strictly past
        // `stopRenderingLineAfter + 1` has `outsideRenderedLine` true with
        // `ranges[0].left = getWidth(context)` — the rendered (truncated) line
        // width, NOT -1. Prefix columns inside the limit still map normally.
        final Document doc = Document.create('${'a' * 100}\nshort');
        addTearDown(doc.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: doc.getValue(),
        );
        addTearDown(controller.dispose);
        controller.options = controller.options.copyWith(
          extraOptions: <String, Object?>{'stopRenderingLineAfter': 5},
        );
        final GlobalKey<MonacoEditorViewStateOf> key =
            GlobalKey<MonacoEditorViewStateOf>();

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              key: key,
              document: doc,
              controller: controller,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              showIndentGuides: false,
            ),
          ),
        );
        await tester.pump();

        final MonacoEditorViewStateOf state = key.currentState!;
        final double w = state.getWidthOfLine(1);
        expect(w, greaterThan(0));
        expect(w, lessThan(100 * _metrics.charWidth));

        final double pastLimit = state.getOffsetForColumn(1, 50);
        expect(pastLimit, w);
        final double insidePrefix = state.getOffsetForColumn(1, 3);
        expect(insidePrefix, greaterThan(0));
        expect(insidePrefix, lessThan(pastLimit));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
