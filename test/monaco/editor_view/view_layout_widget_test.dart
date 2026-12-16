// End-to-end consistency for the ViewLayout single-authority migration.
//
// These widget tests prove the rows, layer geometry, scroll extent and caret
// reveal all agree with the same `ViewLayout` for a frame — including padding,
// folding and sub-row scrolling. Pure geometry/grep-gate tests live in
// `view_layout_test.dart`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

const EditorLineMetrics _paddedMetrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
  paddingTop: 10,
  paddingBottom: 6,
);

const TextStyle _textStyle = TextStyle(fontSize: 14, fontFamily: 'monospace');

Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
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

List<EditorLineSlot> _slots(WidgetTester tester) {
  final List<EditorLineSlot> slots = tester
      .widgetList<EditorLineSlot>(find.byType(EditorLineSlot))
      .toList();
  slots.sort((EditorLineSlot a, EditorLineSlot b) {
    return a.offsetY.compareTo(b.offsetY);
  });
  return slots;
}

void main() {
  group('EditorViewport — consumes ViewLayout', () {
    testWidgets(
      'rows are offset by layout.lineTop and the window comes from the layout',
      (WidgetTester tester) async {
        final Document doc = _doc(100);
        addTearDown(doc.dispose);

        await tester.pumpWidget(
          _host(
            EditorViewport(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              scrollOffset: const Offset(0, 100),
              overscanRows: 0,
            ),
            height: 200,
          ),
        );

        final dynamic state = tester.state(find.byType(EditorViewport));
        final ViewLayout layout = state.debugLayout as ViewLayout;
        expect(layout.firstVisibleLine, 6);
        expect(layout.lastVisibleLine, 15);
        expect(layout.firstBuiltLine, 6);
        expect(layout.lastBuiltLine, 15);

        final List<EditorLineSlot> slots = _slots(tester);
        expect(slots.length, 10);
        expect(slots.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
          for (int row = 6; row <= 15; row++) layout.lineTop(row),
        ]);
        expect(slots.first.offsetY, 100);
        expect(slots.last.offsetY, 280);
        expect(slots.every((EditorLineSlot s) => s.height == 20), isTrue);
      },
    );

    testWidgets('folded rows use the same layout and the folded extent', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(6);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });

      // Collapse lines 2..5: view lines are 1, 2 (fold head), 6.
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 2, endLine: 5),
      ]);

      await tester.pumpWidget(
        _host(
          EditorViewport(
            document: doc,
            metrics: _metrics,
            textStyle: _textStyle,
            viewModel: viewModel,
            scrollOffset: const Offset(0, 20),
            overscanRows: 0,
          ),
          height: 60,
        ),
      );

      final dynamic state = tester.state(find.byType(EditorViewport));
      final ViewLayout layout = state.debugLayout as ViewLayout;
      expect(layout.viewLineCount, 3);
      expect(layout.contentHeight, 60);
      expect(layout.firstVisibleLine, 2);
      expect(layout.lastVisibleLine, 3);

      final List<EditorLineSlot> slots = _slots(tester);
      expect(slots.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
        layout.lineTop(2),
        layout.lineTop(3),
      ]);
      expect(slots.first.offsetY, 20);
      expect(slots.last.offsetY, 40);
      final List<int> modelLines = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .map((EditorLineWidget w) => w.line.lineNumber)
          .toList();
      expect(modelLines, <int>[2, 6]);
    });
  });

  group('MonacoEditorView — one layout for rows, layers, scroll and caret', () {
    testWidgets(
      'slots, layer geometry and scroll extent agree with the layout',
      (WidgetTester tester) async {
        final Document doc = _doc(100);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(doc.dispose);
        addTearDown(scroll.dispose);

        await tester.pumpWidget(
          _host(
            MonacoEditorView(
              document: doc,
              metrics: _metrics,
              textStyle: _textStyle,
              colors: EditorLayerPalettes.light,
              scrollState: scroll,
              showIndentGuides: false,
              scrollBeyondLastLine: false,
              overscanRows: 0,
            ),
            height: 200,
          ),
        );
        await tester.pump();

        scroll.setScrollPosition(top: 100);
        await tester.pump();

        final dynamic viewState = tester.state(find.byType(MonacoEditorView));
        final ViewLayout layout = viewState.debugLayout as ViewLayout;
        final dynamic viewportState = tester.state(find.byType(EditorViewport));
        expect(
          identical(viewportState.debugLayout, layout),
          isTrue,
          reason:
              'the viewport must consume the parent layout, not recompute one',
        );

        expect(layout.scrollTop, 100);
        expect(layout.contentHeight, 2000);
        expect(layout.maxScrollTop, 1800);
        expect(scroll.contentHeight, layout.contentHeight);
        expect(scroll.maxScrollTop, layout.maxScrollTop);
        expect(layout.firstVisibleLine, 6);
        expect(layout.lastVisibleLine, 15);

        final List<EditorLineSlot> slots = _slots(tester);
        expect(slots.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
          for (int row = 6; row <= 15; row++) layout.lineTop(row),
        ]);
        expect(slots.first.offsetY, 100);

        final EditorLayerStackView underlays = tester
            .widget<EditorLayerStackView>(
              find.byKey(const ValueKey<String>('editor-underlays')),
            );
        final EditorLayerGeometry geometry = underlays.geometry;
        expect(geometry.firstVisibleLine, layout.firstVisibleLine);
        expect(geometry.lastVisibleLine, layout.lastVisibleLine);
        expect(geometry.lineHeight, layout.defaultLineHeight);
        expect(geometry.scrollTop, layout.scrollTop);
        expect(geometry.paddingTop, layout.paddingTop);
      },
    );

    testWidgets('padding flows from the layout into extent, rows and layers', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(20);
      // Construct with the offset directly: `setScrollPosition` would clamp to
      // the not-yet-populated extent before the first layout pass.
      final EditorScrollState scroll = EditorScrollState(scrollTop: 100);
      addTearDown(doc.dispose);
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            metrics: _paddedMetrics,
            textStyle: _textStyle,
            colors: EditorLayerPalettes.light,
            scrollState: scroll,
            showIndentGuides: false,
            scrollBeyondLastLine: false,
            overscanRows: 0,
          ),
          height: 200,
        ),
      );
      await tester.pump();

      final dynamic viewState = tester.state(find.byType(MonacoEditorView));
      final ViewLayout layout = viewState.debugLayout as ViewLayout;
      expect(layout.contentHeight, 10 + 20 * 20 + 6);
      expect(layout.maxScrollTop, 216);
      expect(scroll.contentHeight, layout.contentHeight);
      expect(scroll.maxScrollTop, layout.maxScrollTop);

      // contentTop = 100 - paddingTop(10) = 90 -> row 5; bottom 290 -> row 15.
      expect(layout.firstVisibleLine, 5);
      expect(layout.lastVisibleLine, 15);
      expect(layout.lineTop(1), 10);

      final List<EditorLineSlot> slots = _slots(tester);
      expect(slots.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
        for (int row = 5; row <= 15; row++) layout.lineTop(row),
      ]);
      expect(slots.first.offsetY, 90);
      expect(slots.last.offsetY, 290);

      final EditorLayerStackView underlays = tester
          .widget<EditorLayerStackView>(
            find.byKey(const ValueKey<String>('editor-underlays')),
          );
      expect(underlays.geometry.paddingTop, 10);
      expect(underlays.geometry.firstVisibleLine, 5);
      expect(underlays.geometry.lastVisibleLine, 15);
    });

    testWidgets('caret reveal uses the layout minimal-scroll rule', (
      WidgetTester tester,
    ) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: List<String>.generate(80, (int i) => 'line $i').join('\n'),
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
            showIndentGuides: false,
          ),
          height: 200,
        ),
      );
      await tester.pump();

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(70, 1)),
      ]);
      await tester.pump();

      final double expected = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: 80,
        scrollTop: 0,
        viewportHeight: 200,
      ).scrollOffsetToRevealLine(70)!;
      expect(expected, 1200);
      expect(scroll.scrollTop, expected);

      // A caret that is already visible must not move the scroll offset.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(66, 1)),
      ]);
      await tester.pump();
      expect(scroll.scrollTop, expected);

      // Moving back above the viewport scrolls up to the line top.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(scroll.scrollTop, 0);
    });

    testWidgets('caret reveal accounts for folded view lines', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(60);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      final MonacoEditorController controller = MonacoEditorController(
        model: doc,
      );
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(() {
        viewModel.dispose();
        controller.dispose();
        model.dispose();
      });
      addTearDown(scroll.dispose);

      // Collapse 10..40: model 41 becomes view 11, so model 50 becomes view 20.
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 10, endLine: 40),
      ]);
      expect(viewModel.viewLineCount, 30);
      expect(viewModel.modelToViewLine(50, 1), 20);

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            controller: controller,
            viewModel: viewModel,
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

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(50, 1)),
      ]);
      await tester.pump();

      final double expected = ViewLayout.forRowCount(
        metrics: _metrics,
        viewLineCount: viewModel.viewLineCount,
        scrollTop: 0,
        viewportHeight: 200,
      ).scrollOffsetToRevealLine(20)!;
      expect(expected, 200);
      expect(scroll.scrollTop, expected);

      final dynamic viewState = tester.state(find.byType(MonacoEditorView));
      final ViewLayout layout = viewState.debugLayout as ViewLayout;
      expect(layout.scrollTop, expected);
      expect(layout.contentHeight, 600);
      expect(layout.firstVisibleLine, 11);
    });
  });
}
