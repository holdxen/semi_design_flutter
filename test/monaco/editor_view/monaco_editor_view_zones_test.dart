// WP3-D: view zones and custom line heights wired into the real
// `MonacoEditorView` (not only `EditorViewport`).
//
// The pure layout/zone/line-height model is pinned by `view_zones_test.dart`
// and `line_heights_test.dart`; the viewport-level wiring by
// `view_zones_widget_test.dart`. These tests exercise the assembled editor:
//
//   * `MonacoEditorView(lineHeights: ..., viewZoneController: ...)` builds one
//     zone/custom-height-aware `ViewLayout` and hands it to the viewport, the
//     layer geometry and the scroll extent;
//   * zone builders render in the row container at the resolved content top;
//   * controller changes rebuild without a host `setState`;
//   * pointer hits honour `capture` / `nearestLine` / `passthrough` and land on
//     the visually correct row when rows moved (zones, tall lines);
//   * folding hides zones unless `showInHiddenAreas`, wrapping composes;
//   * caret reveal and scroll clamping include zone/custom-height offsets;
//   * layer geometry, the gutter and `EditorScrollState` expose the same
//     zone-aware geometry; with no zones/heights the fixed-height fast path is
//     unchanged.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer_metrics_bridge.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/line_heights.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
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

Widget _view(
  Document doc, {
  EditorScrollState? scroll,
  ViewModel? viewModel,
  LineHeightsManager? lineHeights,
  ViewZoneController? viewZoneController,
  MonacoEditorController? controller,
  ValueChanged<Position>? onCaretMoved,
  ValueChanged<double>? onContentWidthChanged,
  double height = 200,
  int scrollBeyondLastColumn = 4,
  bool showScrollbars = true,
  bool scrollBeyondLastLine = false,
}) {
  return _host(
    MonacoEditorView(
      document: doc,
      controller: controller,
      viewModel: viewModel,
      lineHeights: lineHeights,
      viewZoneController: viewZoneController,
      metrics: _metrics,
      textStyle: _textStyle,
      colors: EditorLayerPalettes.light,
      scrollState: scroll,
      showIndentGuides: false,
      showScrollbars: showScrollbars,
      scrollBeyondLastLine: scrollBeyondLastLine,
      scrollBeyondLastColumn: scrollBeyondLastColumn,
      overscanRows: 0,
      selection: Range(1, 1, 1, 1),
      onCaretMoved: onCaretMoved,
      onContentWidthChanged: onContentWidthChanged,
    ),
    height: height,
  );
}

/// Collects `(offsetY, height)` for every materialised row, sorted by offset.
List<({double top, double? height})> _rows(WidgetTester tester) {
  final List<EditorLineSlot> slots = tester
      .widgetList<EditorLineSlot>(find.byType(EditorLineSlot))
      .toList();
  slots.sort((EditorLineSlot a, EditorLineSlot b) {
    return a.offsetY.compareTo(b.offsetY);
  });
  return <({double top, double? height})>[
    for (final EditorLineSlot slot in slots)
      (top: slot.offsetY, height: slot.height),
  ];
}

List<double> _rowTops(WidgetTester tester) =>
    _rows(tester).map((({double top, double? height}) r) => r.top).toList();

List<double?> _rowHeights(WidgetTester tester) =>
    _rows(tester).map((({double top, double? height}) r) => r.height).toList();

ViewLayout _layoutOf(WidgetTester tester) {
  final dynamic state = tester.state(find.byType(MonacoEditorView));
  return state.debugLayout as ViewLayout;
}

ViewLayout _viewportLayout(WidgetTester tester) {
  final dynamic state = tester.state(find.byType(EditorViewport));
  return state.debugLayout as ViewLayout;
}

EditorLayerGeometry _underlayGeometry(WidgetTester tester) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
    find.byKey(const ValueKey<String>('editor-underlays')),
  );
  return stack.geometry;
}

ViewZoneSpec _zone(
  String id, {
  required int afterModelLine,
  int? afterColumn,
  double? heightInPx,
  ViewZoneKind kind = ViewZoneKind.custom,
  ViewZoneHitPolicy hitPolicy = ViewZoneHitPolicy.nearestLine,
  bool showInHiddenAreas = false,
  double minWidthInPx = 0,
  WidgetBuilder? builder,
}) {
  return ViewZoneSpec(
    id: id,
    afterModelLine: afterModelLine,
    afterColumn: afterColumn,
    heightInPx: heightInPx,
    kind: kind,
    hitPolicy: hitPolicy,
    showInHiddenAreas: showInHiddenAreas,
    minWidthInPx: minWidthInPx,
    builder: builder,
  );
}

Widget _zoneBody(String key, {Color color = const Color(0xFF112233)}) {
  return Container(key: ValueKey<String>(key), color: color);
}

void main() {
  group('MonacoEditorView — view zones', () {
    testWidgets(
      'zone builder renders at the resolved top; rows, extent and layers shift',
      (WidgetTester tester) async {
        final Document doc = _doc(5);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(doc.dispose);
        addTearDown(scroll.dispose);
        final ViewZoneController controller = ViewZoneController(
          zones: <ViewZoneSpec>[
            _zone(
              'lens',
              afterModelLine: 2,
              heightInPx: 30,
              kind: ViewZoneKind.codeLens,
              hitPolicy: ViewZoneHitPolicy.capture,
              builder: (BuildContext context) => _zoneBody('lens-body'),
            ),
          ],
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _view(doc, scroll: scroll, viewZoneController: controller),
        );
        await tester.pump();

        final ViewLayout layout = _layoutOf(tester);
        expect(layout.resolvedZones.single.id, 'lens');
        expect(layout.resolvedZones.single.top, 40);
        expect(layout.resolvedZones.single.height, 30);
        expect(layout.lineTop(1), 0);
        expect(layout.lineTop(3), 70);
        expect(layout.contentHeight, 130);
        // The scroll extent is the layout's content height.
        expect(scroll.contentHeight, 130);
        expect(scroll.maxScrollTop, 0);

        // The viewport consumes the parent's layout rather than recomputing one.
        expect(identical(_viewportLayout(tester), layout), isTrue);

        // Rows move down after the zone; the zone widget is mounted in the row
        // container at the resolved content offset and gets the band height.
        expect(_rowTops(tester), <double>[0, 20, 70, 90, 110]);
        expect(_rowHeights(tester), <double?>[20, 20, 20, 20, 20]);
        expect(find.byType(EditorViewZoneSlot), findsOneWidget);
        final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
          find.byType(EditorViewZoneSlot),
        );
        expect(slot.offsetY, 40);
        expect(slot.height, 30);
        expect(
          tester.getSize(find.byKey(const ValueKey<String>('lens-body'))),
          const Size(400, 30),
        );

        // Layer geometry reads the same layout: lineTop includes the zone.
        final EditorLayerGeometry geometry = _underlayGeometry(tester);
        expect(geometry.lineTop(1), 0);
        expect(geometry.lineTop(3), 70);
        expect(geometry.lineHeightFor(3), 20);
        expect(geometry.firstVisibleLine, layout.firstVisibleLine);
        expect(geometry.lastVisibleLine, layout.lastVisibleLine);
      },
    );

    testWidgets('viewZoneController changes rebuild without a host rebuild', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(5);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(scroll.dispose);
      final ViewZoneController controller = ViewZoneController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _view(doc, scroll: scroll, viewZoneController: controller),
      );
      await tester.pump();
      expect(_layoutOf(tester).contentHeight, 100);
      expect(scroll.contentHeight, 100);
      expect(find.byType(EditorViewZoneSlot), findsNothing);

      // Add a zone with a builder: the controller notifies the editor directly.
      controller.addOrUpdate(
        _zone(
          'a',
          afterModelLine: 2,
          heightInPx: 40,
          builder: (BuildContext context) => _zoneBody('a-body'),
        ),
      );
      await tester.pump();

      ViewLayout layout = _layoutOf(tester);
      expect(layout.contentHeight, 140);
      expect(layout.lineTop(3), 80);
      expect(scroll.contentHeight, 140);
      expect(_rowTops(tester), <double>[0, 20, 80, 100, 120]);
      expect(find.byType(EditorViewZoneSlot), findsOneWidget);
      expect(
        tester
            .widget<EditorViewZoneSlot>(find.byType(EditorViewZoneSlot))
            .offsetY,
        40,
      );

      // A second zone without a builder still reserves height (a spacer).
      controller.addOrUpdate(_zone('b', afterModelLine: 4, heightInPx: 10));
      await tester.pump();
      layout = _layoutOf(tester);
      expect(layout.contentHeight, 150);
      expect(layout.lineTop(5), 130);
      expect(scroll.contentHeight, 150);
      expect(_rowTops(tester), <double>[0, 20, 80, 100, 130]);
      expect(find.byType(EditorViewZoneSlot), findsOneWidget);

      // Changing a zone's height updates the geometry in place.
      controller.addOrUpdate(
        _zone(
          'a',
          afterModelLine: 2,
          heightInPx: 60,
          builder: (BuildContext context) => _zoneBody('a-body'),
        ),
      );
      await tester.pump();
      layout = _layoutOf(tester);
      expect(layout.contentHeight, 170);
      expect(layout.lineTop(3), 100);
      expect(_rowTops(tester), <double>[0, 20, 100, 120, 150]);

      // Removing the first zone collapses its space; the second stays.
      expect(controller.remove('a'), isTrue);
      await tester.pump();
      layout = _layoutOf(tester);
      expect(layout.contentHeight, 110);
      expect(find.byType(EditorViewZoneSlot), findsNothing);
      expect(_rowTops(tester), <double>[0, 20, 40, 60, 90]);

      controller.clear();
      await tester.pump();
      expect(_layoutOf(tester).contentHeight, 100);
      expect(scroll.contentHeight, 100);
    });

    testWidgets(
      'zone before the first line and a trailing zone surround every row',
      (WidgetTester tester) async {
        final Document doc = _doc(3);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(doc.dispose);
        addTearDown(scroll.dispose);
        final ViewZoneController controller = ViewZoneController(
          zones: <ViewZoneSpec>[
            ViewZoneSpec.beforeLine(
              1,
              id: 'top',
              heightInPx: 25,
              hitPolicy: ViewZoneHitPolicy.capture,
              builder: (BuildContext context) => _zoneBody('top-body'),
            ),
            ViewZoneSpec.afterLine(
              3,
              id: 'bottom',
              heightInPx: 15,
              builder: (BuildContext context) => _zoneBody('bottom-body'),
            ),
          ],
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _view(doc, scroll: scroll, viewZoneController: controller),
        );
        await tester.pump();

        final ViewLayout layout = _layoutOf(tester);
        // top zone [0,25), rows 1..3 at 25/45/65, trailing zone [85,100).
        expect(layout.lineTop(1), 25);
        expect(layout.lineTop(2), 45);
        expect(layout.lineTop(3), 65);
        expect(layout.contentHeight, 100);
        expect(scroll.contentHeight, 100);
        expect(_rowTops(tester), <double>[25, 45, 65]);

        final List<EditorViewZoneSlot> slots =
            tester
                .widgetList<EditorViewZoneSlot>(find.byType(EditorViewZoneSlot))
                .toList()
              ..sort((EditorViewZoneSlot a, EditorViewZoneSlot b) {
                return a.offsetY.compareTo(b.offsetY);
              });
        expect(
          slots.map((EditorViewZoneSlot s) => s.offsetY).toList(),
          <double>[0, 85],
        );
        expect(
          tester.getSize(find.byKey(const ValueKey<String>('top-body'))),
          const Size(400, 25),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey<String>('bottom-body'))),
          const Size(400, 15),
        );

        // Hit testing uses the same layout: y=50 is row 2 (45..65), not row 3.
        final List<Position> moved = <Position>[];
        await tester.pumpWidget(
          _view(
            doc,
            scroll: scroll,
            viewZoneController: controller,
            onCaretMoved: moved.add,
          ),
        );
        await tester.pump();
        await tester.tapAt(const Offset(1, 50));
        await tester.pump();
        expect(moved, <Position>[const Position(2, 1)]);

        // A capture zone (the top band) does not move the caret.
        moved.clear();
        await tester.tapAt(const Offset(1, 10));
        await tester.pump();
        expect(moved, isEmpty);
      },
    );

    testWidgets(
      'hit policy routes a zone click to ignore / nearest / next line',
      (WidgetTester tester) async {
        final Document doc = _doc(6);
        addTearDown(doc.dispose);
        final List<Position> moved = <Position>[];
        final ViewZoneController controller = ViewZoneController(
          zones: <ViewZoneSpec>[
            _zone(
              'band',
              afterModelLine: 2,
              heightInPx: 30,
              hitPolicy: ViewZoneHitPolicy.capture,
            ),
          ],
        );
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _view(
            doc,
            viewZoneController: controller,
            onCaretMoved: moved.add,
            onContentWidthChanged: (_) {},
          ),
        );
        await tester.pump();

        // Rows: 1 [0,20), 2 [20,40), zone [40,70), 3 [70,90), 4 [90,110), ...
        final ViewZoneSpec pin = ViewZoneSpec(
          id: 'band',
          afterModelLine: 2,
          heightInPx: 30,
          hitPolicy: ViewZoneHitPolicy.capture,
        );

        // capture: the click inside the zone is consumed.
        await tester.tapAt(const Offset(1, 55));
        await tester.pump();
        expect(moved, isEmpty);

        // nearestLine: the anchor line (2), using the click's column.
        controller.addOrUpdate(
          pin.copyWith(hitPolicy: ViewZoneHitPolicy.nearestLine),
        );
        await tester.pump();
        await tester.tapAt(const Offset(1, 57));
        await tester.pump();
        expect(moved.last, const Position(2, 1));

        // passthrough: the next visible line below the zone (3).
        controller.addOrUpdate(
          pin.copyWith(hitPolicy: ViewZoneHitPolicy.passthrough),
        );
        await tester.pump();
        await tester.tapAt(const Offset(1, 63));
        await tester.pump();
        expect(moved.last, const Position(3, 1));

        // A click on a row below the zone uses the shifted layout: y=95 is row 4
        // (90..110); the fixed-height arithmetic would have said row 5.
        await tester.tapAt(const Offset(1, 95));
        await tester.pump();
        expect(moved.last, const Position(4, 1));
      },
    );

    testWidgets('zone minWidthInPx widens the horizontal scroll extent', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(3);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(scroll.dispose);
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[
          _zone('wide', afterModelLine: 1, heightInPx: 20, minWidthInPx: 500),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _view(
          doc,
          scroll: scroll,
          viewZoneController: controller,
          height: 100,
          showScrollbars: false,
          scrollBeyondLastColumn: 0,
        ),
      );
      await tester.pump();
      // The viewport reports the zone width through `onContentWidthMeasured`;
      // the view also folds `layout.minZoneWidth` into the extent directly.
      // `showScrollbars: false` only hides the overlay bars: upstream
      // `ViewLayout._computeContentWidth` (`viewLayout.ts:332`) still reserves
      // `layoutInfo.verticalScrollbarWidth` = `scrollbar.verticalScrollbarSize`
      // (14, `editorOptions.ts:3042`), so the extent is the zone min width plus
      // the reservation.
      expect(scroll.contentWidth, 500 + 14);
      expect(_layoutOf(tester).minZoneWidth, 500);
    });

    testWidgets('removing zones clamps the scroll offset to the new extent', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(scroll.dispose);
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[_zone('gap', afterModelLine: 2, heightInPx: 100)],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _view(doc, scroll: scroll, viewZoneController: controller),
      );
      await tester.pump();
      // 10 rows * 20 + 100 zone = 300; viewport 200 -> max scroll 100.
      expect(_layoutOf(tester).contentHeight, 300);
      expect(scroll.maxScrollTop, 100);
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      expect(_layoutOf(tester).scrollTop, 100);

      // Removing the zone shrinks the content to 200: the old offset is no
      // longer reachable and must clamp back to 0 in the same rebuild.
      controller.clear();
      await tester.pump();
      await tester.pump();
      expect(_layoutOf(tester).contentHeight, 200);
      expect(scroll.scrollTop, 0);
      expect(_layoutOf(tester).scrollTop, 0);
      expect(scroll.maxScrollTop, 0);
    });
  });

  group('MonacoEditorView — custom line heights', () {
    testWidgets(
      'tall rows size/position rows, layers, extent and caret reveal',
      (WidgetTester tester) async {
        final Document doc = _doc(8);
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
          scroll.dispose();
        });
        final LineHeightsManager manager =
            LineHeightsManager(defaultLineHeight: 20)
              ..apply(<EditorLineHeightDecoration>[
                EditorLineHeightDecoration(
                  id: 'tall-2',
                  range: Range(2, 1, 2, 1 << 20),
                  multiplier: 2.0,
                ),
                EditorLineHeightDecoration(
                  id: 'medium-4',
                  range: Range(4, 1, 4, 1 << 20),
                  multiplier: 1.5,
                ),
              ], viewModel);

        await tester.pumpWidget(
          _view(
            doc,
            scroll: scroll,
            viewModel: viewModel,
            lineHeights: manager,
            controller: controller,
            height: 120,
          ),
        );
        await tester.pump();

        final ViewLayout layout = _layoutOf(tester);
        expect(layout.hasCustomLineHeights, isTrue);
        expect(layout.lineHeightFor(1), 20);
        expect(layout.lineHeightFor(2), 40);
        expect(layout.lineHeightFor(3), 20);
        expect(layout.lineHeightFor(4), 30);
        expect(layout.lineHeightFor(5), 20);
        // 20 + 40 + 20 + 30 + 4*20 = 190.
        expect(layout.contentHeight, 190);
        expect(scroll.contentHeight, 190);
        expect(identical(_viewportLayout(tester), layout), isTrue);

        // Window at scroll 0 / height 120: rows 1..5 (row 5 ends at 130 > 120).
        expect(layout.firstVisibleLine, 1);
        expect(layout.lastVisibleLine, 5);
        expect(_rowTops(tester), <double>[0, 20, 60, 80, 110]);
        expect(_rowHeights(tester), <double?>[20, 40, 20, 30, 20]);
        expect(find.byType(EditorViewZoneSlot), findsNothing);

        // Layer geometry shares the custom heights.
        final EditorLayerGeometry geometry = _underlayGeometry(tester);
        expect(geometry.lineHeight, 20);
        expect(geometry.lineHeightFor(2), 40);
        expect(geometry.lineHeightFor(4), 30);
        expect(geometry.lineTop(3), 60);
        expect(geometry.lineTop(5), 110);

        // Reveal: line 8's bottom is 190, viewport 120 -> scroll 70. Fixed-height
        // arithmetic would only need 160 - 120 = 40.
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(8, 1)),
        ]);
        await tester.pump();
        expect(scroll.scrollTop, 70);
        final ViewLayout revealed = _layoutOf(tester);
        expect(revealed.scrollTop, 70);
        expect(revealed.lineBottom(8), 190);
        expect(revealed.firstVisibleLine, 3);
        expect(revealed.lastVisibleLine, 8);
        expect(_rowTops(tester), <double>[60, 80, 110, 130, 150, 170]);

        // Rebuilding with updated decorations applies the new heights.
        manager.apply(<EditorLineHeightDecoration>[
          EditorLineHeightDecoration(
            id: 'tall-3',
            range: Range(3, 1, 3, 1 << 20),
            multiplier: 3.0,
          ),
        ], viewModel);
        await tester.pumpWidget(
          _view(
            doc,
            scroll: scroll,
            viewModel: viewModel,
            lineHeights: manager,
            controller: controller,
            height: 120,
          ),
        );
        await tester.pump();
        final ViewLayout updated = _layoutOf(tester);
        expect(updated.lineHeightFor(2), 20);
        expect(updated.lineHeightFor(3), 60);
        expect(updated.lineHeightFor(4), 20);
        // 20 + 20 + 60 + 5*20 = 200.
        expect(updated.contentHeight, 200);
        // Scroll stayed at 70 (max is 80): rows 3..8 are built.
        expect(updated.scrollTop, 70);
        expect(_rowTops(tester), <double>[40, 100, 120, 140, 160, 180]);
        expect(_rowHeights(tester), <double?>[60, 20, 20, 20, 20, 20]);
      },
    );

    testWidgets('folding hides zones unless showInHiddenAreas is set', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      // Fold 3..8: view lines are m1, m2, m3 (head), m9, m10.
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 3, endLine: 8),
      ]);
      expect(viewModel.viewLineCount, 5);

      final ViewZoneSpec hidden = _zone(
        'hidden-anchor',
        afterModelLine: 5,
        heightInPx: 30,
        builder: (BuildContext context) => _zoneBody('folded-body'),
      );
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[hidden],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _view(doc, viewModel: viewModel, viewZoneController: controller),
      );
      await tester.pump();

      ViewLayout layout = _layoutOf(tester);
      expect(layout.viewLineCount, 5);
      // Model line 5 is hidden and so is the position after it: height 0.
      expect(layout.contentHeight, 100);
      expect(layout.lineTop(4), 60);
      expect(layout.resolvedZones.single.inHiddenArea, isTrue);
      expect(find.byType(EditorViewZoneSlot), findsNothing);
      expect(_rowTops(tester), <double>[0, 20, 40, 60, 80]);

      // showInHiddenAreas keeps the height after the fold head (row 3, bottom 60).
      controller.addOrUpdate(hidden.copyWith(showInHiddenAreas: true));
      await tester.pump();
      layout = _layoutOf(tester);
      expect(layout.contentHeight, 130);
      expect(layout.lineTop(4), 90);
      expect(layout.resolvedZones.single.inHiddenArea, isFalse);
      expect(_rowTops(tester), <double>[0, 20, 40, 90, 110]);
      expect(find.byType(EditorViewZoneSlot), findsOneWidget);
      final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
        find.byType(EditorViewZoneSlot),
      );
      expect(slot.offsetY, 60);
      expect(slot.height, 30);
      expect(
        tester.getSize(find.byKey(const ValueKey<String>('folded-body'))),
        const Size(400, 30),
      );
    });

    testWidgets('zones and custom line heights compose for layout and hits', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(6);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)
            ..apply(<EditorLineHeightDecoration>[
              EditorLineHeightDecoration(
                id: 'tall-5',
                range: Range(5, 1, 5, 1 << 20),
                multiplier: 2.0,
              ),
            ], viewModel);
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[
          _zone(
            'gap',
            afterModelLine: 4,
            heightInPx: 30,
            builder: (BuildContext context) => _zoneBody('gap-body'),
          ),
        ],
      );
      addTearDown(controller.dispose);
      final List<Position> moved = <Position>[];

      await tester.pumpWidget(
        _view(
          doc,
          viewModel: viewModel,
          lineHeights: manager,
          viewZoneController: controller,
          onCaretMoved: moved.add,
        ),
      );
      await tester.pump();

      final ViewLayout layout = _layoutOf(tester);
      // rows 1..4: 0,20,40,60; zone [80,110); row 5 (tall): [110,150); row 6: 150.
      expect(layout.lineTop(5), 110);
      expect(layout.lineTop(6), 150);
      expect(layout.contentHeight, 170);
      expect(_rowTops(tester), <double>[0, 20, 40, 60, 110, 150]);
      expect(_rowHeights(tester), <double?>[20, 20, 20, 20, 40, 20]);
      final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
        find.byType(EditorViewZoneSlot),
      );
      expect(slot.offsetY, 80);
      expect(slot.height, 30);

      // y=95 is the zone -> nearestLine maps to the anchor line (4).
      await tester.tapAt(const Offset(1, 95));
      await tester.pump();
      expect(moved.last, const Position(4, 1));

      // y=120 is inside the tall row 5 ([110,150)).
      await tester.tapAt(const Offset(1, 120));
      await tester.pump();
      expect(moved.last, const Position(5, 1));
    });

    testWidgets('folding and wrapping compose with custom heights and zones', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create(
        <String>[
          'first',
          'second',
          'abcdefghijkl',
          'fourth',
          'fifth',
          'sixth',
        ].join('\n'),
      );
      addTearDown(doc.dispose);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      // Wrap model line 3 across two rows (column 10).
      viewModel.setWrapColumn(10);
      // Fold model lines 5..6 (the fold head stays visible).
      viewModel.setCollapsedRegions(<FoldingRegion>[
        const FoldingRegion(startLine: 5, endLine: 6),
      ]);
      // View lines: 1 first, 2 second, 3+4 wrapped "abcdefghijkl", 5 fourth,
      // 6 fifth (fold head; sixth is hidden).
      expect(viewModel.viewLineCount, 6);

      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)
            ..apply(<EditorLineHeightDecoration>[
              EditorLineHeightDecoration(
                id: 'tall-fold-head',
                range: Range(5, 1, 5, 1 << 20),
                multiplier: 2.0,
              ),
            ], viewModel);
      final ViewZoneController controller = ViewZoneController(
        zones: <ViewZoneSpec>[
          // Anchored after a wrapped row (model line 3, column 3 = first row).
          _zone('wrap-gap', afterModelLine: 3, afterColumn: 3, heightInPx: 10),
          // Anchored inside the fold: suppressed unless showInHiddenAreas.
          _zone('fold-gap', afterModelLine: 6, heightInPx: 5),
        ],
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _view(
          doc,
          viewModel: viewModel,
          lineHeights: manager,
          viewZoneController: controller,
        ),
      );
      await tester.pump();

      final ViewLayout layout = _layoutOf(tester);
      // View lines: 1, 2, 3+4 (wrapped), 5, 6 (fold head, tall).
      expect(layout.viewLineCount, 6);
      expect(layout.hasVisibleZones, isTrue);
      expect(layout.resolvedZones.length, 2);
      final ResolvedViewZone wrapGap = layout.resolvedZones.firstWhere(
        (ResolvedViewZone z) => z.id == 'wrap-gap',
      );
      expect(wrapGap.afterViewLine, 3);
      expect(wrapGap.height, 10);
      final ResolvedViewZone foldGap = layout.resolvedZones.firstWhere(
        (ResolvedViewZone z) => z.id == 'fold-gap',
      );
      expect(foldGap.inHiddenArea, isTrue);
      expect(foldGap.height, 0);
      expect(foldGap.afterViewLine, 6);
      expect(layout.lineHeightFor(6), 40);
      // rows: 1,2,3 at 0/20/40 (each 20), gap after row 3 -> row4 at 70,
      // row5 at 90, row6 at 110 (40 tall); the hidden fold gap adds nothing.
      expect(layout.lineTop(4), 70);
      expect(layout.lineTop(5), 90);
      expect(layout.lineTop(6), 110);
      expect(layout.contentHeight, 150);
      expect(_rowTops(tester), <double>[0, 20, 40, 70, 90, 110]);
      expect(_rowHeights(tester), <double?>[20, 20, 20, 20, 20, 40]);
    });

    testWidgets('caret reveal accounts for zones above the target line', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(30);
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
        scroll.dispose();
      });
      final ViewZoneController zones = ViewZoneController(
        zones: <ViewZoneSpec>[_zone('gap', afterModelLine: 2, heightInPx: 100)],
      );
      addTearDown(zones.dispose);

      await tester.pumpWidget(
        _view(
          doc,
          scroll: scroll,
          viewModel: viewModel,
          viewZoneController: zones,
          controller: controller,
        ),
      );
      await tester.pump();

      // Line 20: 100 (zone) + 19*20 = 480..500; viewport 200 -> scroll 300.
      // Without the zone it would be 380 - 200 = 180.
      final ViewLayout expected = ViewLayout.compute(
        metrics: _metrics,
        viewModel: viewModel,
        scrollTop: 0,
        viewportHeight: 200,
        viewZoneController: zones,
      );
      expect(expected.lineTop(20), 480);
      expect(expected.scrollOffsetToRevealLine(20), 300);

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(20, 1)),
      ]);
      await tester.pump();
      expect(scroll.scrollTop, 300);
      final ViewLayout layout = _layoutOf(tester);
      expect(layout.scrollTop, 300);
      expect(layout.lineTop(20), 480);

      // A line that is still visible does not scroll.
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(12, 1)),
      ]);
      await tester.pump();
      expect(scroll.scrollTop, 300);
    });
  });

  group('MonacoEditorView — fast path and layer/gutter/scroll wiring', () {
    testWidgets('no zones and no custom heights keep the fixed-height path', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(doc.dispose);
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_view(doc, scroll: scroll));
      await tester.pump();

      final ViewLayout layout = _layoutOf(tester);
      expect(layout.hasCustomLineHeights, isFalse);
      expect(layout.hasVisibleZones, isFalse);
      expect(layout.resolvedZones, isEmpty);
      expect(layout.zonesInViewport, isEmpty);
      expect(layout.contentHeight, 2000);
      expect(layout.lineTop(50), 980);
      expect(layout.firstVisibleLine, 1);
      expect(layout.lastVisibleLine, 10);
      expect(scroll.contentHeight, 2000);
      expect(find.byType(EditorViewZoneSlot), findsNothing);
      expect(identical(_viewportLayout(tester), layout), isTrue);
      expect(_rowTops(tester), <double>[
        for (int row = 1; row <= 10; row++) (row - 1) * 20.0,
      ]);
    });

    test('EditorLayerGeometry delegates lineTop/lineHeightFor to a layout', () {
      final Document doc = _doc(6);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)
            ..apply(<EditorLineHeightDecoration>[
              EditorLineHeightDecoration(
                id: 'tall-2',
                range: Range(2, 1, 2, 1 << 20),
                multiplier: 2.0,
              ),
            ], viewModel);
      final ViewZoneController zones = ViewZoneController(
        zones: <ViewZoneSpec>[_zone('gap', afterModelLine: 2, heightInPx: 30)],
      );
      addTearDown(zones.dispose);

      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: viewModel,
        scrollTop: 10,
        viewportHeight: 100,
        lineHeights: manager,
        viewZoneController: zones,
      );
      // rows 1:0-20, 2:20-60, zone:60-90, 3:90-110.
      expect(layout.lineTop(3), 90);

      final EditorLayerGeometry geometry = EditorLayerGeometry(
        viewport: const Size(400, 100),
        scrollTop: layout.scrollTop,
        scrollLeft: 0,
        lineHeight: layout.defaultLineHeight,
        charWidth: _metrics.charWidth,
        contentLeft: 0,
        paddingTop: layout.paddingTop,
        firstVisibleLine: layout.firstVisibleLine,
        lastVisibleLine: layout.lastVisibleLine,
        layout: layout,
      );
      expect(geometry.lineHeightFor(2), 40);
      expect(geometry.lineTop(2), 10);
      expect(geometry.lineTop(3), 80);

      // Without a layout the legacy fixed-height arithmetic is unchanged.
      final EditorLayerGeometry fixed = EditorLayerGeometry(
        viewport: const Size(400, 100),
        scrollTop: 10,
        scrollLeft: 0,
        lineHeight: 20,
        charWidth: _metrics.charWidth,
        contentLeft: 0,
        paddingTop: 0,
        firstVisibleLine: 1,
        lastVisibleLine: 5,
      );
      expect(fixed.lineHeightFor(2), 20);
      expect(fixed.lineTop(3), 30);
      expect(fixed.layout, isNull);
    });

    test('LayerGeometryFromScroll resolves zones and custom heights', () {
      final Document doc = _doc(10);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
      });
      final LineHeightsManager manager =
          LineHeightsManager(defaultLineHeight: 20)
            ..apply(<EditorLineHeightDecoration>[
              EditorLineHeightDecoration(
                id: 'tall-4',
                range: Range(4, 1, 4, 1 << 20),
                multiplier: 2.0,
              ),
            ], viewModel);
      final ViewZoneController zones = ViewZoneController(
        zones: <ViewZoneSpec>[_zone('gap', afterModelLine: 2, heightInPx: 30)],
      );
      addTearDown(zones.dispose);

      // rows: 1:0, 2:20, zone:40-70, 3:70, 4:90-130 (tall), 5:130, 6:150...
      final EditorLayerGeometry dynamic = LayerGeometryFromScroll.build(
        metrics: _metrics,
        scrollTop: 40,
        scrollLeft: 0,
        viewport: const Size(400, 100),
        contentLeft: 0,
        document: doc,
        viewModel: viewModel,
        lineHeights: manager,
        viewZoneController: zones,
      );
      expect(dynamic.layout, isNotNull);
      expect(dynamic.firstVisibleLine, 3);
      expect(dynamic.lastVisibleLine, 5);
      expect(dynamic.lineTop(3), 30); // 70 - scroll 40
      expect(dynamic.lineHeightFor(4), 40);
      expect(dynamic.lineTop(4), 50); // 90 - 40

      // No dynamic inputs: legacy fixed geometry (layout stays null).
      final EditorLayerGeometry fixed = LayerGeometryFromScroll.build(
        metrics: _metrics,
        scrollTop: 40,
        scrollLeft: 0,
        viewport: const Size(400, 100),
        contentLeft: 0,
        document: doc,
      );
      expect(fixed.layout, isNull);
      expect(fixed.firstVisibleLine, 3);
      expect(fixed.lastVisibleLine, 7);
      expect(fixed.lineTop(3), 0); // 40 - 40
      expect(fixed.lineHeightFor(4), 20);
    });

    testWidgets('gutter taps follow zone-aware row mapping', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10);
      final TextModel model = TextModel.wrap(doc);
      final ViewModel viewModel = ViewModel(model);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(() {
        viewModel.dispose();
        model.dispose();
        scroll.dispose();
      });
      final ViewZoneController zones = ViewZoneController(
        zones: <ViewZoneSpec>[_zone('gap', afterModelLine: 2, heightInPx: 30)],
      );
      addTearDown(zones.dispose);
      scroll.applyMetrics(
        contentWidth: 400,
        contentHeight: 300,
        viewportWidth: 400,
        viewportHeight: 200,
      );
      final List<int> tapped = <int>[];

      await tester.pumpWidget(
        _host(
          EditorLineNumberGutter(
            document: doc,
            metrics: _metrics,
            scroll: scroll,
            width: 40,
            padding: 8,
            colors: EditorLayerPalettes.light,
            textStyle: _textStyle,
            viewModel: viewModel,
            viewZoneController: zones,
            onLineTap: (int line, {bool extend = false}) => tapped.add(line),
          ),
        ),
      );
      await tester.pump();

      // rows: 1:0-20, 2:20-40, zone:40-70, 3:70-90, 4:90-110.
      // y=80 is row 3; fixed-height arithmetic would say row 5.
      await tester.tapAt(const Offset(5, 80));
      await tester.pump();
      expect(tapped, <int>[3]);

      // The widget exposes the same zone-aware layout the painter uses.
      final EditorLineNumberGutter gutter = tester
          .widget<EditorLineNumberGutter>(find.byType(EditorLineNumberGutter));
      final ViewLayout? layout = gutter.resolveLayout(200);
      expect(layout, isNotNull);
      expect(layout!.lineTop(3), 70);
      expect(layout.firstVisibleLine, 1);
      expect(layout.lastVisibleLine, 9);
    });

    test(
      'EditorScrollState layout-aware reveal includes zones and heights',
      () {
        final Document doc = _doc(20);
        final TextModel model = TextModel.wrap(doc);
        final ViewModel viewModel = ViewModel(model);
        addTearDown(() {
          viewModel.dispose();
          model.dispose();
        });
        final ViewZoneController zones = ViewZoneController(
          zones: <ViewZoneSpec>[
            _zone('gap', afterModelLine: 2, heightInPx: 100),
          ],
        );
        addTearDown(zones.dispose);

        final ViewLayout layout = ViewLayout.compute(
          metrics: _metrics,
          viewModel: viewModel,
          scrollTop: 0,
          viewportHeight: 100,
          viewZoneController: zones,
        );
        // Line 10: 100 + 9*20 = 280..300.
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        scroll.applyMetrics(
          contentWidth: 400,
          contentHeight: layout.contentHeight,
          viewportWidth: 400,
          viewportHeight: 100,
        );

        scroll.revealLineMinimalInLayout(10, layout);
        expect(
          scroll.scrollTop,
          200,
        ); // 300 - 100; fixed arithmetic would be 100

        scroll.setScrollPosition(top: 0);
        scroll.revealLineInLayout(10, layout);
        expect(scroll.scrollTop, 280); // line top including the zone

        // The legacy metrics-based methods are untouched for existing hosts.
        scroll.setScrollPosition(top: 0);
        scroll.revealLineMinimal(10, _metrics);
        expect(scroll.scrollTop, 100);
      },
    );
  });
}
