// Upstream `ViewLayout._computeContentWidth` (`common/viewLayout/viewLayout.ts:313-333`):
//
//   const extraHorizontalSpace = options.get(EditorOption.scrollBeyondLastColumn) * fontInfo.typicalHalfwidthCharacterWidth;
//   const whitespaceMinWidth = this._linesLayout.getWhitespaceMinWidth();
//   return Math.max(maxLineWidth + extraHorizontalSpace + layoutInfo.verticalScrollbarWidth, whitespaceMinWidth, this._overlayWidgetsMinWidth);
//
// `layoutInfo.verticalScrollbarWidth` is `scrollbar.verticalScrollbarSize`
// (`common/config/editorOptions.ts:3042`, written into the layout at
// `:3152`), independent of the `scrollbar.vertical` visibility setting and of
// the arrow settings (`verticalArrowSize` only offsets the overview ruler,
// `:3108-3110` / `:3155-3160`). The scrollable viewport is `width -
// verticalScrollbarWidth`: the vertical bar's visible size is always
// `verticalScrollbarSize` (`base/browser/ui/scrollbar/verticalScrollbar.ts:86`,
// `:111`; `HorizontalScrollbar.updateOptions` passes 0 to
// `oppositeScrollbarSize` only for `vertical === ScrollbarVisibility.Hidden`,
// `horizontalScrollbar.ts:112`).
//
// The diff editor's inner `CodeEditorWidget`s keep the user's scrollbar options
// (`browser/widget/diffEditor/components/diffEditorEditors.ts` clones the
// construction options for both inner editors, `_adjustOptionsForSubEditor`)
// — they are not hidden, so each inner editor reserves the vertical scrollbar
// width like any other editor.
//
// The port's diff panes pass `showScrollbars: false` to their inner
// `MonacoEditorView` because the pane draws its own bars over it. That switch
// used to also drop the reservation: `contentWidth = widestRow +
// scrollBeyondLastColumn * charWidth + (showScrollbars ? verticalScrollbarSize
// : 0)`. Now the inner view reserves `verticalScrollbarSize` (the pane's
// configured `editor.scrollbar.verticalScrollbarSize`) regardless of whether
// the port draws its overlay bars, matching the upstream inner editors, and
// the reveal viewport end subtracts it
// (`viewParts/viewLines/viewLines.ts:789`).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_pane.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_editor_view_zones.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

Widget _host(Widget child, {double width = 400, double height = 200}) =>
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

Widget _view(
  Document doc,
  EditorScrollState scroll, {
  bool showScrollbars = false,
  double verticalScrollbarSize = 14,
  bool verticalHasArrows = false,
  double arrowSize = 11,
  ScrollbarVisibility verticalScrollbarVisibility = ScrollbarVisibility.auto,
  int scrollBeyondLastColumn = 4,
}) => _host(
  MonacoEditorView(
    document: doc,
    metrics: _metrics,
    textStyle: _textStyle,
    colors: EditorLayerPalettes.light,
    scrollState: scroll,
    showIndentGuides: false,
    showScrollbars: showScrollbars,
    verticalScrollbarSize: verticalScrollbarSize,
    verticalHasArrows: verticalHasArrows,
    arrowSize: arrowSize,
    verticalScrollbarVisibility: verticalScrollbarVisibility,
    scrollBeyondLastLine: false,
    overscanRows: 0,
    scrollBeyondLastColumn: scrollBeyondLastColumn,
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

/// `'abc'` shaped width (`3 * 14 = 42`, the flutter test font advances one em
/// per glyph at fontSize 14) + `scrollBeyondLastColumn` (4) × `charWidth` (8) +
/// `verticalScrollbarSize` (14) = 88, the upstream `ViewLayout` content width
/// (`viewLayout.ts:332`).
const double _abcWidest = 42;
const double _abcContentWidth = 88;

void main() {
  group('MonacoEditorView content width — showScrollbars: false', () {
    testWidgets(
      'showScrollbars: false still reserves verticalScrollbarSize (14)',
      (WidgetTester tester) async {
        final Document doc = Document.create('abc');
        addTearDown(doc.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);

        await tester.pumpWidget(_view(doc, scroll));
        await _settle(tester);

        // Upstream `ViewLayout._computeContentWidth` (`viewLayout.ts:332`)
        // adds `layoutInfo.verticalScrollbarWidth` = `scrollbar.verticalScrollbarSize`
        // (`editorOptions.ts:3042`) even when the port does not draw its overlay
        // bars (`showScrollbars: false`).
        expect(
          scroll.contentWidth,
          closeTo(_abcContentWidth, 0.01),
          reason: 'widestRow(42) + 4 × 8 + verticalScrollbarSize(14) = 88',
        );
        expect(scroll.maxScrollLeft, 0);
      },
    );

    testWidgets('showScrollbars: true reserves the same width (regression)', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('abc');
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_view(doc, scroll, showScrollbars: true));
      await _settle(tester);

      expect(scroll.contentWidth, closeTo(_abcContentWidth, 0.01));
    });

    testWidgets('custom verticalScrollbarSize is reserved under '
        'showScrollbars: false', (WidgetTester tester) async {
      final Document doc = Document.create('abc');
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      // `scrollbar.verticalScrollbarSize` = 20 → `layoutInfo.verticalScrollbarWidth`
      // = 20 (`editorOptions.ts:3042`).
      await tester.pumpWidget(_view(doc, scroll, verticalScrollbarSize: 20));
      await _settle(tester);

      expect(scroll.contentWidth, closeTo(_abcWidest + 4 * 8 + 20, 0.01));
    });

    testWidgets('arrows and arrowSize do not change the reservation', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('abc');
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      // `computeLayout` computes `verticalArrowSize` only for the overview
      // ruler (`overviewRuler.top`/`height`, `editorOptions.ts:3155-3160`);
      // `layoutInfo.verticalScrollbarWidth` stays `scrollbar.verticalScrollbarSize`.
      await tester.pumpWidget(
        _view(doc, scroll, verticalHasArrows: true, arrowSize: 11),
      );
      await _settle(tester);

      expect(scroll.contentWidth, closeTo(_abcContentWidth, 0.01));
    });

    testWidgets('verticalScrollbarVisibility: hidden still reserves the width', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('abc');
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      // `layoutInfo.verticalScrollbarWidth` does not read the visibility
      // (`editorOptions.ts:3042`), so `ViewLayout._computeContentWidth` adds it
      // for every visibility setting.
      await tester.pumpWidget(
        _view(
          doc,
          scroll,
          verticalScrollbarVisibility: ScrollbarVisibility.hidden,
        ),
      );
      await _settle(tester);

      expect(scroll.contentWidth, closeTo(_abcContentWidth, 0.01));
    });

    testWidgets('showScrollbars: false — maxScrollLeft matches upstream '
        'getScrollWidth - viewport', (WidgetTester tester) async {
      final Document doc = Document.create('${'x' * 200}\nsecond');
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_view(doc, scroll));
      await _settle(tester);

      // 200 * 14 (test font: 1 em per glyph) + 4 * 8 + 14 = 2846; viewport
      // 400 → maxScrollLeft 2446.
      expect(scroll.contentWidth, greaterThan(2800));
      expect(
        scroll.maxScrollLeft,
        closeTo(scroll.contentWidth - 400, 0.01),
        reason:
            'ViewLayout.getScrollWidth - viewportWidth with the vertical bar '
            'reserved',
      );
      // With the old formula (no reservation) maxScrollLeft would be 42 less.
      expect(scroll.maxScrollLeft, closeTo(200 * 14 + 4 * 8 + 14 - 400, 0.01));
    });
  });

  group('diff inner editors content width', () {
    Widget paneHost(
      List<String> original,
      List<String> modified, {
      bool isOriginal = false,
      double verticalScrollbarSize = 14,
      bool showScrollbars = false,
      required EditorScrollState scroll,
    }) {
      final DiffModel model = DiffModel.compute(
        originalLines: original,
        modifiedLines: modified,
      );
      final ({DiffEditorProjection original, DiffEditorProjection modified})
      projection = buildDiffEditorSideProjections(
        model: model,
        theme: SemiDiffTheme.light,
        lineHeight: _metrics.lineHeight,
        hideUnchangedRegions: false,
        contextLineCount: 3,
        minimumLineCount: 3,
      );
      return _host(
        DiffEditorPane(
          controller: MonacoEditorController(
            text: (isOriginal ? original : modified).join('\n'),
            options: MonacoEditorOptions(readOnly: true),
          ),
          document: Document.create(
            (isOriginal ? original : modified).join('\n'),
          ),
          metrics: _metrics,
          textStyle: _textStyle,
          colors: SemiCodeTheme.vs.colors,
          scroll: scroll,
          gutterWidth: 40,
          projection: isOriginal ? projection.original : projection.modified,
          isOriginal: isOriginal,
          sideLabel: isOriginal ? 'original' : 'modified',
          theme: SemiDiffTheme.light,
          showLineNumbers: true,
          showIndentGuides: false,
          showScrollbars: showScrollbars,
          verticalScrollbarSize: verticalScrollbarSize,
          renderIndicators: true,
          persistentCollapseControl: false,
          onExpand: (int id) {},
          onRevealAbove: (DiffCollapsedBand band) {},
          onRevealBelow: (DiffCollapsedBand band) {},
        ),
        width: 600,
        height: 200,
      );
    }

    testWidgets('DiffEditorPane inner view (showScrollbars: false) reserves '
        'verticalScrollbarSize', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final List<String> lines = List<String>.generate(
        3,
        (int i) => i == 0 ? 'abc' : 'a',
      );
      await tester.pumpWidget(paneHost(lines, lines, scroll: scroll));
      await _settle(tester);

      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      expect(view.showScrollbars, isFalse, reason: 'the pane owns the bars');
      expect(view.verticalScrollbarSize, 14);
      // widest row 'abc' (3 × 14 = 42) + 4 × 8 + 14 = 88.
      expect(scroll.contentWidth, closeTo(_abcContentWidth, 0.01));
    });

    testWidgets('DiffEditorPane forwards its configured '
        'verticalScrollbarSize to the inner view', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        paneHost(
          <String>['abc'],
          <String>['abc'],
          verticalScrollbarSize: 20,
          scroll: scroll,
        ),
      );
      await _settle(tester);

      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      expect(view.showScrollbars, isFalse);
      expect(view.verticalScrollbarSize, 20);
      expect(scroll.contentWidth, closeTo(_abcWidest + 4 * 8 + 20, 0.01));
    });

    testWidgets('SemiDiffEditor split modified pane contentWidth includes '
        'verticalScrollbarSize', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'abc',
            modifiedText: 'abc',
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
            scrollState: scroll,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await _settle(tester);

      // The inner views are showScrollbars: false (the panes draw the bars);
      // the modified pane owns the shared scroll metrics and its content width
      // still reserves the vertical scrollbar width.
      final MonacoEditorView modified = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .last;
      expect(modified.showScrollbars, isFalse);
      expect(modified.verticalScrollbarSize, 14);
      final double charWidth = modified.metrics.charWidth;
      expect(
        scroll.contentWidth,
        closeTo(3 * charWidth + 4 * charWidth + 14, 0.01),
        reason: 'ViewLayout._computeContentWidth: widest + extra + scrollbar',
      );
    });

    testWidgets('SemiDiffEditor forwards a custom verticalScrollbarSize to '
        'the inner views', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'abc',
            modifiedText: 'abc',
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
            scrollState: scroll,
            verticalScrollbarSize: 20,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await _settle(tester);

      for (final MonacoEditorView view in tester.widgetList<MonacoEditorView>(
        find.byType(MonacoEditorView),
      )) {
        expect(view.showScrollbars, isFalse);
        expect(view.verticalScrollbarSize, 20);
      }
      final MonacoEditorView modified = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .last;
      final double charWidth = modified.metrics.charWidth;
      expect(
        scroll.contentWidth,
        closeTo(3 * charWidth + 4 * charWidth + 20, 0.01),
      );
    });

    testWidgets('SemiDiffEditor inline unified pane reserves the vertical '
        'scrollbar width', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'abc',
            modifiedText: 'abc',
            renderSideBySide: false,
            useInlineViewWhenSpaceIsLimited: false,
            scrollState: scroll,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await _settle(tester);

      final MonacoEditorView view = tester.widget<MonacoEditorView>(
        find.byType(MonacoEditorView),
      );
      expect(view.showScrollbars, isFalse);
      expect(view.verticalScrollbarSize, 14);
      final double charWidth = view.metrics.charWidth;
      expect(scroll.contentWidth, closeTo(7 * charWidth + 14, 0.01));
    });

    testWidgets('SemiDiffEditor outer showScrollbars: false keeps the inner '
        'reservation', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          SemiDiffEditor(
            originalText: 'abc',
            modifiedText: 'abc',
            renderSideBySide: true,
            useInlineViewWhenSpaceIsLimited: false,
            showScrollbars: false,
            scrollState: scroll,
          ),
          width: 1000,
          height: 400,
        ),
      );
      await _settle(tester);

      final MonacoEditorView modified = tester
          .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
          .last;
      final double charWidth = modified.metrics.charWidth;
      expect(modified.showScrollbars, isFalse);
      expect(
        scroll.contentWidth,
        closeTo(7 * charWidth + 14, 0.01),
        reason: 'hiding the pane bars does not drop the upstream reservation',
      );
    });
  });

  group('content width reveal keeps subtracting the vertical bar', () {
    testWidgets('MonacoEditorView caret reveal subtracts the bar with '
        'showScrollbars: false', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'x' * 120,
        options: MonacoEditorOptions(showScrollbars: false),
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: controller.model,
            controller: controller,
            metrics: _metrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            scrollState: scroll,
            showScrollbars: false,
            focusable: false,
            keyboardEnabled: false,
          ),
        ),
      );
      await tester.pump();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 50)),
      ]);
      await tester.pump();
      // `ViewLines._computeScrollLeftToReveal` (`viewLines.ts:789`): viewport
      // end = viewportWidth - layoutInfo.verticalScrollbarWidth.
      // Column 50: left = 49 * 8 = 392, right = 400, + 15 = 415; viewport end
      // 400 - 14 = 386 → 29.
      expect(scroll.scrollLeft, 29);
    });
  });
}
