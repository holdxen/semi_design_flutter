// Viewport-level widget integration for WP3-C (custom line heights + view zones).
//
// The layout core is pinned by pure tests in `view_zones_test.dart` and
// `line_heights_test.dart`. These tests cover the limited wiring that is in
// scope for WP3-C: `EditorViewport` accepts a `LineHeightsManager` /
// `ViewZoneController`, sizes rows with `ViewLayout.lineHeightFor`, positions
// zone builders at `ResolvedViewZone.top`, reports `minWidthInPx` through the
// content-width callback, and rebuilds when the controller changes.
//
// Deliberately NOT covered here:
//   * `MonacoEditorView` host wiring (injection, hit policy, layers, reveal) —
//     covered by `monaco_editor_view_zones_test.dart` (WP3-D);
//   * `SemiCodeEditor` / `SemiCodeView` / diff hosts — covered by
//     `semi_code_editor_view_zones_test.dart` and `editable_diff_editor_test.dart`
//     (WP3-E: CodeLens per-line zones, EditableDiff spacer zones, host
//     `LineHeightsManager` / `ViewZoneController` parameters);
//   * inlay-hint wrapping continuation and section headers (still on the old
//     paths).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/line_heights.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_layout.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_model.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/view_zones.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

ViewLayout _layoutOf(WidgetTester tester) {
  final dynamic state = tester.state(find.byType(EditorViewport));
  return state.debugLayout as ViewLayout;
}

List<EditorLineSlot> _lineSlots(WidgetTester tester) {
  final List<EditorLineSlot> slots = tester
      .widgetList<EditorLineSlot>(find.byType(EditorLineSlot))
      .toList();
  slots.sort((EditorLineSlot a, EditorLineSlot b) {
    return a.offsetY.compareTo(b.offsetY);
  });
  return slots;
}

void main() {
  testWidgets('zone builder renders at the layout top and pushes rows down', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(5);
    addTearDown(doc.dispose);
    final ViewZoneController controller = ViewZoneController(
      zones: <ViewZoneSpec>[
        ViewZoneSpec(
          id: 'lens',
          afterModelLine: 2,
          heightInPx: 30,
          kind: ViewZoneKind.codeLens,
          hitPolicy: ViewZoneHitPolicy.capture,
          builder: (BuildContext context) => Container(
            key: const ValueKey<String>('zone-body'),
            color: const Color(0xFF112233),
          ),
        ),
      ],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          viewZoneController: controller,
        ),
      ),
    );

    final ViewLayout layout = _layoutOf(tester);
    // Rows 1..2 at 0..40, zone [40,70), rows 3..5 at 70..130.
    expect(layout.lineTop(3), 70);
    expect(layout.contentHeight, 130);
    expect(layout.zonesInViewport.single.id, 'lens');

    final List<EditorLineSlot> lines = _lineSlots(tester);
    expect(lines.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      0,
      20,
      70,
      90,
      110,
    ]);
    expect(
      lines.every((EditorLineSlot s) => s.height == 20),
      isTrue,
      reason: 'rows keep the default line height on the fixed path',
    );

    expect(find.byType(EditorViewZoneSlot), findsOneWidget);
    final EditorViewZoneSlot slot = tester.widget<EditorViewZoneSlot>(
      find.byType(EditorViewZoneSlot),
    );
    expect(slot.offsetY, 40);
    expect(slot.height, 30);

    // The builder child is laid out in the zone band with the viewport width.
    // (`EditorLinesViewport` paints children at `offsetY` instead of applying a
    // render transform, so `getTopLeft` only reports the paint origin; the
    // slot's `offsetY` above is the authoritative position.)
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('zone-body'))),
      const Size(400, 30),
    );
  });

  testWidgets('reuses a matching parent layout, recomputes a fixed-only one', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(5);
    addTearDown(doc.dispose);
    final ViewZoneController controller = ViewZoneController(
      zones: <ViewZoneSpec>[
        ViewZoneSpec(
          id: 'zone',
          afterModelLine: 2,
          heightInPx: 30,
          builder: (BuildContext context) => Container(
            key: const ValueKey<String>('zone-2'),
            color: const Color(0xFF223344),
          ),
        ),
      ],
    );
    addTearDown(controller.dispose);

    final ViewLayout provided = ViewLayout.forRowCount(
      metrics: _metrics,
      viewLineCount: 5,
      scrollTop: 0,
      viewportHeight: 200,
      overscanRows: 0,
      viewZoneController: controller,
    );
    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          layout: provided,
          viewZoneController: controller,
        ),
      ),
    );
    expect(identical(_layoutOf(tester), provided), isTrue);
    expect(_layoutOf(tester).lineTop(3), 70);
    expect(find.byType(EditorViewZoneSlot), findsOneWidget);

    // A parent layout that was built without the zones must not be reused: it
    // would silently drop both the height and the zone builder.
    final ViewLayout fixedOnly = ViewLayout.forRowCount(
      metrics: _metrics,
      viewLineCount: 5,
      scrollTop: 0,
      viewportHeight: 200,
      overscanRows: 0,
    );
    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          layout: fixedOnly,
          viewZoneController: controller,
        ),
      ),
    );
    expect(identical(_layoutOf(tester), fixedOnly), isFalse);
    expect(_layoutOf(tester).lineTop(3), 70);
    expect(find.byType(EditorViewZoneSlot), findsOneWidget);
  });

  testWidgets('custom line heights size rows and position them', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(6);
    addTearDown(doc.dispose);
    final TextModel model = TextModel.wrap(doc);
    final ViewModel viewModel = ViewModel(model);
    addTearDown(() {
      viewModel.dispose();
      model.dispose();
    });
    final LineHeightsManager manager = LineHeightsManager(defaultLineHeight: 20)
      ..apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'tall-line-2',
          range: Range(2, 1, 2, 1 << 20),
          multiplier: 2.0,
        ),
      ], viewModel);

    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          viewModel: viewModel,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          lineHeights: manager,
        ),
      ),
    );

    final ViewLayout layout = _layoutOf(tester);
    expect(layout.lineHeightFor(1), 20);
    expect(layout.lineHeightFor(2), 40);
    expect(layout.lineHeightFor(3), 20);
    expect(layout.lineTop(2), 20);
    expect(layout.lineTop(3), 60);
    expect(layout.contentHeight, 140);

    final List<EditorLineSlot> lines = _lineSlots(tester);
    expect(lines.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      0,
      20,
      60,
      80,
      100,
      120,
    ]);
    expect(lines.map((EditorLineSlot s) => s.height).toList(), <double>[
      20,
      40,
      20,
      20,
      20,
      20,
    ]);
  });

  testWidgets('folded anchor + showInHiddenAreas updates live via controller', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(10);
    addTearDown(doc.dispose);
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

    final ViewZoneSpec base = ViewZoneSpec.afterLine(
      5,
      id: 'hidden-anchor',
      heightInPx: 30,
      builder: (BuildContext context) => Container(
        key: const ValueKey<String>('folded-zone'),
        color: const Color(0xFF445566),
      ),
    );
    final ViewZoneController controller = ViewZoneController(
      zones: <ViewZoneSpec>[base],
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          viewModel: viewModel,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          viewZoneController: controller,
        ),
      ),
    );

    // Model line 5 is hidden and the following position is hidden too: the
    // zone is suppressed; the fold has 5 rows * 20 = 100px.
    expect(_layoutOf(tester).contentHeight, 100);
    expect(_layoutOf(tester).lineTop(4), 60);
    expect(find.byType(EditorViewZoneSlot), findsNothing);
    expect(_layoutOf(tester).resolvedZones.single.inHiddenArea, isTrue);

    // Turning on showInHiddenAreas makes it occupy height after the fold head
    // (row 3, bottom 60). The controller notifies the viewport directly.
    controller.addOrUpdate(base.copyWith(showInHiddenAreas: true));
    await tester.pump();

    final ViewLayout layout = _layoutOf(tester);
    expect(layout.contentHeight, 130);
    expect(layout.lineTop(4), 90);
    expect(layout.resolvedZones.single.inHiddenArea, isFalse);
    final List<EditorLineSlot> lines = _lineSlots(tester);
    expect(lines.map((EditorLineSlot s) => s.offsetY).toList(), <double>[
      0,
      20,
      40,
      90,
      110,
    ]);
    expect(find.byType(EditorViewZoneSlot), findsOneWidget);
    expect(
      tester
          .widget<EditorViewZoneSlot>(find.byType(EditorViewZoneSlot))
          .offsetY,
      60,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('folded-zone'))),
      const Size(400, 30),
    );
  });

  testWidgets('zone minWidthInPx is folded into the reported content width', (
    WidgetTester tester,
  ) async {
    final Document doc = _doc(3);
    addTearDown(doc.dispose);
    final ViewZoneController controller = ViewZoneController(
      zones: const <ViewZoneSpec>[
        ViewZoneSpec(
          id: 'wide',
          afterModelLine: 1,
          heightInPx: 20,
          minWidthInPx: 500,
        ),
      ],
    );
    addTearDown(controller.dispose);
    double? reported;

    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          metrics: _metrics,
          textStyle: _textStyle,
          overscanRows: 0,
          viewZoneController: controller,
          onContentWidthMeasured: (double width) => reported = width,
        ),
      ),
    );
    await tester.pump();

    expect(reported, 500);
  });
}
