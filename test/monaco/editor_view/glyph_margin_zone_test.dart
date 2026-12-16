// WP3-F: glyph-margin markers follow custom row heights and view zones.
//
// The reported bug: with `glyphMargin` and CodeLens both on, markers sat above
// their lines. CodeLens rows are per-line view zones anchored before the line,
// and the margin positioned markers with fixed `metrics.rowTop`, ignoring both
// the zones and any custom row heights.
//
// These tests paint the glyph margin's painter into a recording canvas and
// assert the marker centres:
//   * with a CodeLens-like zone before line 2, every marker below it shifts down
//     by the zone height (line 1 stays put);
//   * a taller decorated row centres its marker in the tall row and moves all
//     following markers down;
//   * scroll offsets, zone updates and line-height revision bumps are tracked;
//   * without any zones/heights the fixed-height centres are unchanged.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_glyph_margin.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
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

const EditorLayerColors _colors = EditorLayerColors(
  background: Color(0xFFFFFFFF),
  foreground: Color(0xFF000000),
  selection: Color(0xFF0000FF),
  currentLine: Color(0xFFEEEEEE),
);

const Size _paintSize = Size(20, 200);

class _CircleRecorder implements Canvas {
  final List<({Offset center, double radius})> circles =
      <({Offset center, double radius})>[];

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      circles.add((center: c, radius: radius));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 20, height: 200, child: child),
  ),
);

List<EditorGlyphMarker> _markers(List<int> lines) => <EditorGlyphMarker>[
  for (final int line in lines)
    EditorGlyphMarker(lineNumber: line, color: const Color(0xFFE53935)),
];

class _Fixture {
  _Fixture({double scrollTop = 0}) {
    document = Document.create(
      List<String>.generate(8, (int i) => 'line ${i + 1}').join('\n'),
    );
    model = TextModel.wrap(document);
    viewModel = ViewModel(model);
    lineHeights = LineHeightsManager(defaultLineHeight: _metrics.lineHeight)
      ..apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'tall-4',
          range: Range(4, 1, 4, 1 << 20),
          multiplier: 2.0,
        ),
      ], viewModel);
    zones = ViewZoneController(
      zones: <ViewZoneSpec>[
        // CodeLens row before line 2: 22px, the editor's code-lens zone height.
        ViewZoneSpec.beforeLine(2, id: 'codeLens:2', heightInPx: 22),
      ],
    );
    scroll = EditorScrollState()
      ..applyMetrics(
        contentWidth: 400,
        contentHeight: 1000,
        viewportWidth: 400,
        viewportHeight: 200,
      )
      ..setScrollPosition(top: scrollTop);
    this.scrollTop = scrollTop;
  }

  late final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final LineHeightsManager lineHeights;
  late final ViewZoneController zones;
  late final EditorScrollState scroll;
  late double scrollTop;

  void dispose() {
    scroll.dispose();
    zones.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
  }
}

/// Paints the current glyph-margin painter and returns the recorded circles.
({CustomPainter painter, List<({Offset center, double radius})> circles})
_paintGlyph(WidgetTester tester) {
  final CustomPaint paint = tester.widget<CustomPaint>(
    find.byKey(const ValueKey<String>('monaco-glyph-margin')),
  );
  final _CircleRecorder recorder = _CircleRecorder();
  paint.painter!.paint(recorder, _paintSize);
  return (painter: paint.painter!, circles: recorder.circles);
}

List<double> _centers(List<({Offset center, double radius})> circles) =>
    <double>[
      for (final ({Offset center, double radius}) c in circles) c.center.dy,
    ];

Widget _glyph(
  _Fixture f, {
  List<EditorGlyphMarker>? markers,
  bool withViewModel = true,
  bool withZones = true,
  bool withLineHeights = true,
  ViewLayout? layout,
}) => _host(
  EditorGlyphMargin(
    document: f.document,
    metrics: _metrics,
    scroll: f.scroll,
    colors: _colors,
    markers: markers ?? _markers(<int>[1, 2, 4, 5]),
    width: 20,
    viewModel: withViewModel ? f.viewModel : null,
    lineHeights: withLineHeights ? f.lineHeights : null,
    viewZoneController: withZones ? f.zones : null,
    layout: layout,
  ),
);

void main() {
  group('glyph margin markers — custom heights and view zones', () {
    testWidgets('CodeLens zone shifts every marker below it and keeps line 1', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);

      await tester.pumpWidget(_glyph(f, withZones: false));
      final List<double> withoutZones = _centers(_paintGlyph(tester).circles);
      // Tall line 4, no zone, scrollTop 0:
      // line1 0..20 -> 10; line2 20..40 -> 30; line4 60..100 -> 80;
      // line5 100..120 -> 110.
      expect(withoutZones, <Matcher>[
        closeTo(10, 0.001),
        closeTo(30, 0.001),
        closeTo(80, 0.001),
        closeTo(110, 0.001),
      ]);

      await tester.pumpWidget(_glyph(f));
      final List<double> withZone = _centers(_paintGlyph(tester).circles);
      // Zone (22px) before line 2:
      // line1 0..20 -> 10 (unchanged); line2 42..62 -> 52;
      // line4 82..122 -> 102; line5 122..142 -> 132.
      expect(withZone, <Matcher>[
        closeTo(10, 0.001),
        closeTo(52, 0.001),
        closeTo(102, 0.001),
        closeTo(132, 0.001),
      ]);
      // Every marker below the zone moved down by exactly the zone height.
      for (int i = 1; i < withZone.length; i++) {
        expect(withZone[i] - withoutZones[i], closeTo(22, 0.001));
      }
    });

    testWidgets('a tall row centres its marker and moves later rows', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);

      await tester.pumpWidget(
        _glyph(f, withZones: false, withLineHeights: false),
      );
      final List<double> plain = _centers(_paintGlyph(tester).circles);
      // No custom height: line 4 is 20px, content 60..80 -> centre 70.
      expect(plain[2], closeTo(70, 0.001));

      await tester.pumpWidget(_glyph(f, withZones: false));
      final ({
        CustomPainter painter,
        List<({Offset center, double radius})> circles,
      })
      tall = _paintGlyph(tester);
      final List<double> tallCenters = _centers(tall.circles);
      // Tall line 4: content 60..100 -> centre 80; line 5 moves from 90 to 110.
      expect(tallCenters[2], closeTo(80, 0.001));
      expect(tallCenters[3], closeTo(110, 0.001));
      // Radius scales with the row height and stays clamped to [2.5, 5.0].
      expect(tall.circles[2].radius, closeTo(5.0, 0.001));
      expect(tall.circles[1].radius, closeTo(20 * 0.18, 0.001));
    });

    testWidgets('scroll state moves the markers', (WidgetTester tester) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      await tester.pumpWidget(_glyph(f));

      expect(_centers(_paintGlyph(tester).circles), <Matcher>[
        closeTo(10, 0.001),
        closeTo(52, 0.001),
        closeTo(102, 0.001),
        closeTo(132, 0.001),
      ]);

      f.scroll.setScrollPosition(top: 15);
      await tester.pump();
      // Scrolling down 15px moves every marker up 15px on the canvas.
      expect(_centers(_paintGlyph(tester).circles), <Matcher>[
        closeTo(-5, 0.001),
        closeTo(37, 0.001),
        closeTo(87, 0.001),
        closeTo(117, 0.001),
      ]);
    });

    testWidgets('adding a zone at runtime rebuilds and repaints the margin', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      f.zones.setZones(const <ViewZoneSpec>[]);
      await tester.pumpWidget(_glyph(f));
      final CustomPainter before = _paintGlyph(tester).painter;
      expect(_centers(_paintGlyph(tester).circles)[1], closeTo(30, 0.001));

      // Simulates CodeLens resolving after the first frame.
      f.zones.setZones(<ViewZoneSpec>[
        ViewZoneSpec.beforeLine(2, id: 'codeLens:2', heightInPx: 22),
      ]);
      await tester.pump();
      final ({
        CustomPainter painter,
        List<({Offset center, double radius})> circles,
      })
      after = _paintGlyph(tester);
      expect(identical(before, after.painter), isFalse);
      expect(after.painter.shouldRepaint(before), isTrue);
      expect(_centers(after.circles)[1], closeTo(52, 0.001));
    });

    testWidgets('a line-height revision bump repaints in place', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      await tester.pumpWidget(_glyph(f));
      final CustomPainter before = _paintGlyph(tester).painter;
      expect(_centers(_paintGlyph(tester).circles)[2], closeTo(102, 0.001));

      // Same manager identity, taller line 4 (multiplier 3 -> 60px).
      f.lineHeights.apply(<EditorLineHeightDecoration>[
        EditorLineHeightDecoration(
          id: 'tall-4',
          range: Range(4, 1, 4, 1 << 20),
          multiplier: 3.0,
        ),
      ], f.viewModel);
      // The host rebuilds the widget (as SemiCodeEditor does on line-height
      // changes); the painter must notice the revision bump.
      await tester.pumpWidget(_glyph(f));
      final ({
        CustomPainter painter,
        List<({Offset center, double radius})> circles,
      })
      after = _paintGlyph(tester);
      expect(after.painter.shouldRepaint(before), isTrue);
      // Tall line 4: content 82..142 -> centre 112.
      expect(_centers(after.circles)[2], closeTo(112, 0.001));
    });

    testWidgets('an explicit ViewLayout argument gives the same centres', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      final ViewLayout layout = ViewLayout.compute(
        metrics: _metrics,
        viewModel: f.viewModel,
        scrollTop: f.scroll.scrollTop,
        viewportHeight: 200,
        lineHeights: f.lineHeights,
        viewZoneController: f.zones,
      );

      await tester.pumpWidget(
        _glyph(f, withLineHeights: false, withZones: false, layout: layout),
      );
      expect(_centers(_paintGlyph(tester).circles), <Matcher>[
        closeTo(10, 0.001),
        closeTo(52, 0.001),
        closeTo(102, 0.001),
        closeTo(132, 0.001),
      ]);
    });

    testWidgets('without zones or custom heights the fixed path is unchanged', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);

      // No view model either: pure `metrics.rowTop` legacy path.
      await tester.pumpWidget(
        _glyph(
          f,
          markers: _markers(<int>[1, 2, 4, 5]),
          withViewModel: false,
          withZones: false,
          withLineHeights: false,
        ),
      );
      expect(_centers(_paintGlyph(tester).circles), <Matcher>[
        closeTo(10, 0.001),
        closeTo(30, 0.001),
        closeTo(70, 0.001),
        closeTo(90, 0.001),
      ]);
    });

    testWidgets('the margin paints markers only for lines in the document', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _Fixture();
      addTearDown(f.dispose);
      await tester.pumpWidget(
        _glyph(
          f,
          markers: _markers(<int>[1, 99]),
          withZones: false,
          withLineHeights: false,
        ),
      );
      expect(_paintGlyph(tester).circles, hasLength(1));
    });
  });
}
