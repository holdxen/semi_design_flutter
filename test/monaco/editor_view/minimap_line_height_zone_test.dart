// WP3-F: the minimap maps custom row heights and view zones.
//
// The minimap is a window over the document rather than a scrollbar, so when
// the editor's vertical geometry stops being uniform the mapping has to follow
// it. `MinimapVerticalMapping` keeps the legacy fixed-height arithmetic when no
// dynamic inputs are supplied and switches to a linear content-space scale when
// custom line heights, view zones or a projection are present:
//
//   * a taller row occupies proportionally more minimap space;
//   * a zone (CodeLens row, diff spacer) leaves a real gap, shifting later bars;
//   * clicks / drags / section headers use the same mapping;
//   * the editor's scroll offset maps to the minimap window exactly.
//
// The legacy path is pinned unchanged in the same suite.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/line_heights.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/section_headers.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart';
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

const EditorLayerColors _colors = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF000000),
  selection: Color(0xFF0000FF),
  currentLine: Color(0xFFEEEEEE),
);

/// Rows for a 20-line document:
///
///   line 1: 0..20
///   line 2: 20..60   (custom height x2 -> 40px)
///   line 3: 60..80
///   zone  : 80..110  (30px before line 4)
///   line 4: 110..130
///   line 5: 130..150
///   ...
///   line 20: 430..450  (content height 450)
const double _contentHeight = 450;

class _RectRecorder implements Canvas {
  final List<Rect> rects = <Rect>[];
  final List<({Offset from, Offset to})> lines = <({Offset from, Offset to})>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      lines.add((from: p1, to: p2));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Fixture {
  _Fixture({double scrollTop = 0}) {
    document = Document.create(
      List<String>.generate(20, (int i) => 'line ${i + 1}').join('\n'),
    );
    model = TextModel.wrap(document);
    viewModel = ViewModel(model);
    lineHeights = LineHeightsManager(defaultLineHeight: _metrics.lineHeight)
      ..apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'tall-2',
          range: Range(2, 1, 2, 1 << 20),
          multiplier: 2.0,
        ),
      ], viewModel);
    zones = ViewZoneController(
      zones: <ViewZoneSpec>[
        ViewZoneSpec.beforeLine(4, id: 'lens', heightInPx: 30),
      ],
    );
    scroll = EditorScrollState()
      ..applyMetrics(
        contentWidth: 400,
        contentHeight: _contentHeight,
        viewportWidth: 400,
        viewportHeight: 100,
      )
      ..setScrollPosition(top: scrollTop);
  }

  late final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final LineHeightsManager lineHeights;
  late final ViewZoneController zones;
  late final EditorScrollState scroll;

  MinimapVerticalMapping mapping({double? scrollTop}) =>
      MinimapVerticalMapping.resolve(
        lineHeight: _metrics.lineHeight,
        scrollTop: scrollTop ?? scroll.scrollTop,
        viewportHeight: 100,
        documentLineCount: document.getLineCount(),
        metrics: _metrics,
        lineHeights: lineHeights,
        viewZoneController: zones,
        viewModel: viewModel,
      );

  MinimapVerticalMapping legacyMapping({double scrollTop = 0}) =>
      MinimapVerticalMapping.resolve(
        lineHeight: _metrics.lineHeight,
        scrollTop: scrollTop,
        viewportHeight: 100,
        documentLineCount: document.getLineCount(),
      );

  MinimapPainter painter({
    double scrollTop = 0,
    bool dynamic = true,
    ViewZoneController? zoneController,
    double contentHeight = 0,
  }) => MinimapPainter(
    document: document,
    colors: _colors,
    width: 84,
    height: 200,
    versionId: document.getVersionId(),
    scrollTop: scrollTop,
    maxScrollTop: 350,
    contentHeight: contentHeight,
    viewportHeight: 100,
    lineHeight: _metrics.lineHeight,
    metrics: dynamic ? _metrics : null,
    lineHeights: dynamic ? lineHeights : null,
    viewZoneController: dynamic ? (zoneController ?? zones) : null,
    viewModel: dynamic ? viewModel : null,
    // These tests pin the solid-bar map; the glyph renderer covers the same
    // dynamic row mapping in `minimap_character_rendering_test.dart`.
    renderCharacters: false,
  );

  void dispose() {
    scroll.dispose();
    zones.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
  }
}

List<double> _barTops(Canvas canvas) {
  final _RectRecorder recorder = canvas as _RectRecorder;
  // Bars start at upstream's `MINIMAP_GUTTER_WIDTH` = 8 (`minimap.ts:2353`);
  // the slider occupies the full width at x=0.
  return <double>[
    for (final Rect rect in recorder.rects)
      if (rect.left == 8) rect.top,
  ];
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 80, height: 200, child: child),
  ),
);

void main() {
  group('MinimapVerticalMapping — dynamic rows', () {
    test('maps custom heights and the zone into minimap space', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final MinimapVerticalMapping m = f.mapping();

      expect(m.isDynamic, isTrue);
      expect(m.scale, closeTo(2 / 20, 0.0001));
      expect(m.lineCount, 20);
      expect(m.scrollOffset, closeTo(0, 0.001));

      // 2 minimap px per editor row at the default height; the tall row adds
      // 2 extra px and the 30px zone adds 3px.
      expect(m.yForViewLine(1), closeTo(0, 0.001));
      expect(m.yForViewLine(2), closeTo(2, 0.001));
      expect(m.yForViewLine(3), closeTo(6, 0.001));
      expect(m.yForViewLine(4), closeTo(11, 0.001));
      expect(m.yForViewLine(5), closeTo(13, 0.001));
      expect(m.yForViewLine(20), closeTo(43, 0.001));

      expect(m.rowHeightForViewLine(1), closeTo(2, 0.001));
      expect(m.rowHeightForViewLine(2), closeTo(4, 0.001));
      expect(m.rowHeightForViewLine(3), closeTo(2, 0.001));
    });

    test('hit testing and scroll centring follow the same mapping', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final MinimapVerticalMapping m = f.mapping();

      // localY 12 -> contentY 120 -> line 4 (110..130).
      expect(m.viewLineAtY(12), 4);
      expect(m.modelLineAtY(12), 4);
      // localY 4 -> contentY 40 -> tall line 2 (20..60).
      expect(m.viewLineAtY(4), 2);
      // localY 9 -> contentY 90 -> inside the zone (80..110), nearest anchor 3.
      expect(m.viewLineAtY(9), 3);

      // Centre line 4: top 110 - (viewport 100 - row 20) / 2 = 70.
      expect(
        m.scrollTopToCenterViewLine(4, maxScrollTop: 350),
        closeTo(70, 0.001),
      );
      // Clamped at the top and bottom.
      expect(
        m.scrollTopToCenterViewLine(1, maxScrollTop: 350),
        closeTo(0, 0.001),
      );
      expect(
        m.scrollTopToCenterViewLine(20, maxScrollTop: 350),
        closeTo(350, 0.001),
      );

      // One minimap pixel is defaultLineHeight / 2 editor pixels.
      expect(m.editorDeltaForMinimapDelta(1), closeTo(10, 0.001));
    });

    test('scrolling shifts every bar by scrollTop * scale', () {
      final _Fixture f = _Fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final MinimapVerticalMapping m = f.mapping();
      expect(m.scrollOffset, closeTo(4, 0.001));
      // line3 content 60..80 -> (60 - 40) * 0.1 = 2.
      expect(m.yForViewLine(3), closeTo(2, 0.001));
      expect(m.yForViewLine(4), closeTo(7, 0.001));
      expect(m.yForViewLine(5), closeTo(9, 0.001));
      // Hit testing subtracts the same offset: localY 7 -> contentY 110 -> line4.
      expect(m.viewLineAtY(7), 4);
    });

    test('legacy mapping without dynamic inputs is unchanged', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final MinimapVerticalMapping legacy = f.legacyMapping();

      expect(legacy.isDynamic, isFalse);
      expect(legacy.scale, closeTo(2 / 20, 0.0001));
      expect(legacy.lineCount, 20);
      expect(legacy.yForViewLine(4), closeTo(6, 0.001));
      expect(legacy.rowHeightForViewLine(4), closeTo(2, 0.001));
      expect(legacy.viewLineAtY(12), 7); // (12 / 2).floor() + 1
      expect(
        legacy.scrollTopToCenterViewLine(4, maxScrollTop: 350),
        closeTo(20, 0.001), // (4-1)*20 - (100-20)/2
      );
      expect(legacy.editorDeltaForMinimapDelta(1), closeTo(10, 0.001));

      final MinimapVerticalMapping scrolled = f.legacyMapping(scrollTop: 40);
      expect(scrolled.scrollOffset, closeTo(4, 0.001));
      expect(scrolled.yForViewLine(4), closeTo(2, 0.001));
    });
  });

  group('MinimapPainter — bars and section headers', () {
    test('bars use the resolved row tops and heights', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final _RectRecorder recorder = _RectRecorder();
      f.painter().paint(recorder, const Size(84, 200));

      // BLOCKS rows (`_painter`'s `renderCharacters: false`): one minimap
      // row is `baseCharHeight * scale` = 3px (`editorOptions.ts:2890`), so
      // the dynamic content space is scaled by 3/20 = 0.15 and the 30px
      // zone adds 4.5px. Line 2's 40px row is 6px tall and centres its
      // 3px render line (`minimap.ts:2185-2186`), i.e. `floor((6 - 3) / 2)
      // = 1` of padding above the block.
      expect(_barTops(recorder), <double>[
        0, // line 1 @ 0
        4, // line 2 @ 3 + 1px centre padding
        9, // line 3 @ 60 * 0.15
        16.5, // line 4 @ 110 * 0.15 (past the zone)
        19.5,
        22.5,
        25.5,
        28.5,
        31.5,
        34.5,
        37.5,
        40.5,
        43.5,
        46.5,
        49.5,
        52.5,
        55.5,
        58.5,
        61.5,
        64.5,
      ]);
      // Every block glyph is upstream's fixed `BASE_CHAR_HEIGHT * scale` =
      // 2px tall (`minimapCharRenderer.ts:86-91`), tall row or not.
      final List<Rect> bars = <Rect>[
        for (final Rect rect in recorder.rects)
          if (rect.left == 8) rect,
      ];
      expect(bars[1].height, closeTo(2, 0.001));
      expect(bars[2].height, closeTo(2, 0.001));
    });

    test('bars at a scroll offset start at the first visible row', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final _RectRecorder recorder = _RectRecorder();
      f.painter(scrollTop: 40).paint(recorder, const Size(84, 200));

      // The thumb follows `minimap.ts:406-441`: sliderHeight
      // floor((100 / 20) * 3) = 15, `extraLinesAtTheBottom` = max(0,
      // 100/20 - 1) = 4, `maxTop = (0 + 20 + 4 - 5 - 1) * 3 = 54`, so at
      // scrollTop 40 the thumb top is 40 * 54 / 350 = 6.1714. The thumb is
      // untouched by the window pin below (pinned to upstream's raw value
      // by `minimap_proportional_window_aligned_test`); it is not painted
      // here (`showSlider: mouseover`, no pointer over the strip).

      // The WINDOW is upstream's all-lines-fit pin (`minimap.ts:443-446`):
      // `minimapLinesFitting` floor(200 / 3) = 66 >= `extraLinesAtTheTop` 0
      // + lineCount 20 + `extraLinesAtTheBottom` 4, so `startLineNumber = 1`
      // and `topPaddingLineCount = 0` — line 1 is painted at row 0
      // (`getYForLineNumber`, `minimap.ts:278-280`) whatever the scroll
      // position is. Before wave190 the port rode the window on the raw
      // thumb, so the window top content was `40 - 6.1714 / 0.15 = -1.14`
      // and every bar sat `6.1714` px lower than upstream; the window is now
      // anchored on `startLineNumber`, and paint (`yForViewLine`) still
      // discriminates it from an unanchored window (which would put line 1
      // at `(0 - 40) * 0.15 = -6`).
      final List<double> tops = _barTops(recorder);
      expect(tops.take(4).toList(), <Matcher>[
        closeTo(0, 0.001), // line 1 @ 0 (window pinned to line 1)
        closeTo(4, 0.001), // line 2 + 1px centre padding
        closeTo(9, 0.001), // line 3 @ 60 * 0.15
        closeTo(16.5, 0.001), // line 4 @ (110 - 0) * 0.15, past the zone
      ]);
    });

    test('the legacy painter keeps fixed rows (3px for blocks)', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final _RectRecorder recorder = _RectRecorder();
      f.painter(dynamic: false).paint(recorder, const Size(84, 200));

      // No dynamic inputs → the fixed-height path: `rowHeight =
      // baseCharHeight * scale` = 3px for the solid-block map.
      final List<double> tops = _barTops(recorder);
      expect(tops.take(5).toList(), <double>[0, 3, 6, 9, 12]);
    });

    test('section headers follow the dynamic mapping', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final SectionHeader header = SectionHeader(
        range: Range(4, 1, 4, 7),
        text: 'Header',
        hasSeparatorLine: true,
        shouldBeInComments: false,
      );

      final List<MinimapSectionHeaderLayout> dynamicLayouts =
          layoutMinimapSectionHeaders(
            <SectionHeader>[header],
            scrollTop: 0,
            lineHeight: 20,
            height: 200,
            mapping: f.mapping(),
          );
      expect(dynamicLayouts, hasLength(1));
      expect(dynamicLayouts.single.backgroundFillY, closeTo(11, 0.001));

      // Legacy layout: (4 - 1) * 2 = 6.
      final List<MinimapSectionHeaderLayout> legacyLayouts =
          layoutMinimapSectionHeaders(
            <SectionHeader>[header],
            scrollTop: 0,
            lineHeight: 20,
            height: 200,
          );
      expect(legacyLayouts.single.backgroundFillY, closeTo(6, 0.001));
    });

    test('a zone revision bumps the painter repaint check', () {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final ViewZoneController controller = ViewZoneController();
      addTearDown(controller.dispose);

      final MinimapPainter before = f.painter(zoneController: controller);
      controller.setZones(<ViewZoneSpec>[
        ViewZoneSpec.beforeLine(4, id: 'lens', heightInPx: 30),
      ]);
      final MinimapPainter after = f.painter(zoneController: controller);
      expect(after.shouldRepaint(before), isTrue);
    });
  });

  group('EditorMinimap widget — clicks follow dynamic rows', () {
    testWidgets('clicking a line centres it using the resolved row top', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);

      await tester.pumpWidget(
        _host(
          EditorMinimap(
            document: f.document,
            scroll: f.scroll,
            colors: _colors,
            width: 80,
            lineHeight: _metrics.lineHeight,
            metrics: _metrics,
            lineHeights: f.lineHeights,
            viewZoneController: f.zones,
            viewModel: f.viewModel,
          ),
        ),
      );

      // Line 4's band is minimap y 11..13; tapping 12 centres line 4 at 70.
      await tester.tapAt(
        tester.getTopLeft(
              find.byKey(const ValueKey<String>('monaco-minimap')),
            ) +
            const Offset(40, 12),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(f.scroll.scrollTop, closeTo(70, 0.01));
    });

    testWidgets('a zone added after the first frame moves the click target', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      f.zones.setZones(const <ViewZoneSpec>[]);

      await tester.pumpWidget(
        _host(
          EditorMinimap(
            document: f.document,
            scroll: f.scroll,
            colors: _colors,
            width: 80,
            lineHeight: _metrics.lineHeight,
            metrics: _metrics,
            lineHeights: f.lineHeights,
            viewZoneController: f.zones,
            viewModel: f.viewModel,
          ),
        ),
      );

      Offset minimapPoint(double y) =>
          tester.getTopLeft(
            find.byKey(const ValueKey<String>('monaco-minimap')),
          ) +
          Offset(40, y);

      // Use y=10, just past the slider. Without the zone it maps to line 5.
      await tester.tapAt(minimapPoint(10), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(f.scroll.scrollTop, closeTo(60, 0.01));

      f.scroll.setScrollPosition(top: 0);
      await tester.pump();
      // Adding the 30px zone before line 4 moves it to minimap y 11..13, so the
      // same y now lands in the zone (contentY 100); nearest anchor is line 3
      // and centring it gives 60 - 40 = 20.
      f.zones.setZones(<ViewZoneSpec>[
        ViewZoneSpec.beforeLine(4, id: 'lens', heightInPx: 30),
      ]);
      await tester.pump();
      await tester.tapAt(minimapPoint(10), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(f.scroll.scrollTop, closeTo(20, 0.01));

      // And the moved line 4 is now at minimap y 12 -> centred at 70.
      f.scroll.setScrollPosition(top: 0);
      await tester.pump();
      await tester.tapAt(minimapPoint(12), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(f.scroll.scrollTop, closeTo(70, 0.01));
    });
  });
}
