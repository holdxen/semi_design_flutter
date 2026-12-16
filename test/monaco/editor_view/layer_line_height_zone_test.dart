// WP3-F: the canvas layers consume the resolved row geometry.
//
// `ViewLayout`/`EditorLayerGeometry` already know each row's top, height and
// zone offsets; these tests pin that every layer *uses* that geometry instead of
// the fixed `lineHeight` arithmetic:
//
//   * current-line background and content-decoration backgrounds span the row;
//   * selection pieces and carets are as tall as the row (and follow zones);
//   * indent guides run from the row's top to its bottom;
//   * view lines cull with the row's real height;
//   * the row render object centres glyphs in the height the slot assigned.
//
// A `layout`-less geometry is checked alongside to prove the fixed-height
// behaviour is unchanged.
import 'dart:ui'
    show Canvas, ClipOp, Offset, Paint, Paragraph, Path, Rect, Size;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_decoration.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/background_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/content_decorations_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/indent_guides_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/selections_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/view_cursors_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/layers/view_lines_layer.dart';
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

const double _viewportWidth = 400;
const double _viewportHeight = 100;

List<String> _plainLines() => <String>[for (int i = 1; i <= 12; i++) 'line $i'];

/// Lines with indentation so indent guides exist on rows 2, 3 and 4.
List<String> _indentedLines() => <String>[
  'zero',
  '  one',
  '    two',
  '  three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
];

/// Records the drawing calls the layers make.
class _CanvasRecorder implements Canvas {
  final List<Rect> rects = <Rect>[];
  final List<Rect> pathBounds = <Rect>[];
  final List<({Offset from, Offset to})> lines = <({Offset from, Offset to})>[];
  final List<Offset> paragraphOffsets = <Offset>[];

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);

  @override
  void drawPath(Path path, Paint paint) => pathBounds.add(path.getBounds());

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      lines.add((from: p1, to: p2));

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) =>
      paragraphOffsets.add(offset);

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = ClipOp.intersect,
    bool doAntiAlias = true,
  }) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A document plus the WP3 layout a layer would be handed.
class _Fixture {
  _Fixture({
    required this.document,
    required this.model,
    required this.viewModel,
    required this.lineHeights,
    required this.zones,
    required this.layout,
    required this.geometry,
  });

  final Document document;
  final TextModel model;
  final ViewModel viewModel;
  final LineHeightsManager lineHeights;
  final ViewZoneController zones;
  final ViewLayout layout;
  final EditorLayerGeometry geometry;

  void dispose() {
    zones.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
  }
}

/// Builds rows:
///
///   line 1: 0..20
///   line 2: 20..60   (custom height x2)
///   line 3: 60..80
///   zone  : 80..110  (30px, "CodeLens" before line 4)
///   line 4: 110..130
///   line 5: 130..150
///
/// With [scrollTop] the canvas tops are `contentTop - scrollTop`.
/// [legacyGeometry] builds an `EditorLayerGeometry` without a `layout`, the
/// fixed-height path before WP3.
_Fixture _fixture({
  List<String>? lines,
  double scrollTop = 0,
  bool tallLine2 = true,
  bool zoneBeforeLine4 = true,
  bool legacyGeometry = false,
}) {
  final Document document = Document.create(
    (lines ?? _plainLines()).join('\n'),
  );
  final TextModel model = TextModel.wrap(document);
  final ViewModel viewModel = ViewModel(model);
  final LineHeightsManager lineHeights = LineHeightsManager(
    defaultLineHeight: _metrics.lineHeight,
  );
  if (tallLine2) {
    lineHeights.apply(<EditorLineHeightDecoration>[
      EditorLineHeightDecoration(
        id: 'tall-2',
        range: Range(2, 1, 2, 1 << 20),
        multiplier: 2.0,
      ),
    ], viewModel);
  }
  final ViewZoneController zones = ViewZoneController(
    zones: <ViewZoneSpec>[
      if (zoneBeforeLine4)
        ViewZoneSpec.beforeLine(4, id: 'lens', heightInPx: 30),
    ],
  );
  final ViewLayout layout = ViewLayout.compute(
    metrics: _metrics,
    viewModel: viewModel,
    scrollTop: scrollTop,
    viewportHeight: _viewportHeight,
    lineHeights: lineHeights,
    viewZoneController: zones,
  );
  final ({int startLineNumber, int endLineNumber}) range = legacyGeometry
      ? ViewLayout.fixedVisibleRowRange(
          paddingTop: _metrics.paddingTop,
          lineHeight: _metrics.lineHeight,
          scrollTop: scrollTop,
          viewportHeight: _viewportHeight,
          totalLines: viewModel.viewLineCount,
        )
      : (
          startLineNumber: layout.firstVisibleLine,
          endLineNumber: layout.lastVisibleLine,
        );
  final EditorLayerGeometry geometry = EditorLayerGeometry(
    viewport: const Size(_viewportWidth, _viewportHeight),
    scrollTop: scrollTop,
    scrollLeft: 0,
    lineHeight: legacyGeometry ? _metrics.lineHeight : layout.defaultLineHeight,
    charWidth: _metrics.charWidth,
    contentLeft: 0,
    paddingTop: legacyGeometry ? _metrics.paddingTop : layout.paddingTop,
    firstVisibleLine: range.startLineNumber,
    lastVisibleLine: range.endLineNumber,
    layout: legacyGeometry ? null : layout,
  );
  return _Fixture(
    document: document,
    model: model,
    viewModel: viewModel,
    lineHeights: lineHeights,
    zones: zones,
    layout: layout,
    geometry: geometry,
  );
}

EditorLayerContext _context(
  _CanvasRecorder canvas,
  _Fixture fixture, {
  Range? selection,
  bool focused = true,
  bool withViewModel = true,
}) {
  final Range range = selection ?? Range(1, 1, 1, 1);
  return EditorLayerContext(
    canvas: canvas,
    document: fixture.document,
    geometry: fixture.geometry,
    selection: range,
    selections: <Range>[range],
    focused: focused,
    viewModel: withViewModel ? fixture.viewModel : null,
  );
}

void _expectRect(Rect actual, Rect expected, {String? reason}) {
  expect(actual.left, closeTo(expected.left, 0.001), reason: reason);
  expect(actual.top, closeTo(expected.top, 0.001), reason: reason);
  expect(actual.width, closeTo(expected.width, 0.001), reason: reason);
  expect(actual.height, closeTo(expected.height, 0.001), reason: reason);
}

void main() {
  group('background layer', () {
    test('current-line highlight covers the tall row and follows zones', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
      );

      // Line 2 is 40px tall and starts at content y=20: -20..20 on canvas.
      layer.paint(_context(canvas, f, selection: Range(2, 1, 2, 1)));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, -20, _viewportWidth, 40),
      );

      // Line 4 starts after the 30px zone: 110-40 = 70..90.
      canvas.rects.clear();
      layer.paint(_context(canvas, f, selection: Range(4, 1, 4, 1)));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, 70, _viewportWidth, 20),
      );
    });

    test('current-line highlight border also uses the resolved height', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0x00000000),
        borderColor: Color(0xFFCCCCCC),
      );

      layer.paint(_context(canvas, f, selection: Range(2, 1, 2, 1)));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, -20, _viewportWidth, 40).deflate(1),
      );
    });

    test('without a layout the current-line strip keeps the fixed height', () {
      final _Fixture f = _fixture(
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorCurrentLineLayer layer = EditorCurrentLineLayer(
        color: Color(0xFFEEEEEE),
      );

      layer.paint(_context(canvas, f, selection: Range(2, 1, 2, 1)));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, 20, _viewportWidth, 20),
      );
    });
  });

  group('selections layer', () {
    test('pieces are as tall as each row and shift with the zone', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      // One selection on the tall row: columns 2..4 -> 8..24, -20..20.
      layer.paint(_context(canvas, f, selection: Range(2, 2, 2, 4)));
      expect(canvas.pathBounds, hasLength(1));
      _expectRect(
        canvas.pathBounds.single,
        const Rect.fromLTRB(8, -20, 24, 20),
      );

      // One selection below the zone: columns 1..3, top 70, height 20.
      canvas.pathBounds.clear();
      layer.paint(_context(canvas, f, selection: Range(4, 1, 4, 3)));
      _expectRect(canvas.pathBounds.single, const Rect.fromLTRB(0, 70, 16, 90));
    });

    test('a multi-line selection uses each row height (tall + normal)', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      layer.paint(_context(canvas, f, selection: Range(2, 1, 4, 3)));
      expect(canvas.pathBounds, hasLength(3));
      // Row 2: tall, -20..20. Row 3: 20..40. Row 4: after the zone, 70..90.
      expect(canvas.pathBounds[0].top, closeTo(-20, 0.001));
      expect(canvas.pathBounds[0].height, closeTo(40, 0.001));
      expect(canvas.pathBounds[1].top, closeTo(20, 0.001));
      expect(canvas.pathBounds[1].height, closeTo(20, 0.001));
      expect(canvas.pathBounds[2].top, closeTo(70, 0.001));
      expect(canvas.pathBounds[2].height, closeTo(20, 0.001));
    });

    test('without a layout each piece is one default line tall', () {
      final _Fixture f = _fixture(
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorSelectionsLayer layer = EditorSelectionsLayer(
        color: Color(0xFF0000FF),
      );

      layer.paint(_context(canvas, f, selection: Range(2, 2, 2, 4)));
      _expectRect(canvas.pathBounds.single, const Rect.fromLTRB(8, 20, 24, 40));
    });
  });

  group('view cursors layer', () {
    test('line caret spans the tall row and the zone-shifted row', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        caretWidth: 2,
      );

      // Tall row: top -20, height 40; column 2 -> x = 8.
      layer.paint(_context(canvas, f, selection: Range(2, 2, 2, 2)));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, -20, 2, 40));

      // Row below the zone: top 70, height 20.
      canvas.rects.clear();
      layer.paint(_context(canvas, f, selection: Range(4, 2, 4, 2)));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, 70, 2, 20));
    });

    test('underline and block carets use the row height', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();

      const EditorViewCursorsLayer underline = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        style: EditorCursorStyle.underline,
        caretWidth: 2,
      );
      underline.paint(_context(canvas, f, selection: Range(2, 2, 2, 2)));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(8, 18, 8, 2), // -20 + 40 - 2
      );

      canvas.rects.clear();
      const EditorViewCursorsLayer block = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        style: EditorCursorStyle.block,
      );
      block.paint(_context(canvas, f, selection: Range(4, 2, 4, 2)));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, 70, 8, 20));
    });

    test('without a layout the caret is one default line tall', () {
      final _Fixture f = _fixture(
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorViewCursorsLayer layer = EditorViewCursorsLayer(
        color: Color(0xFF000000),
        caretWidth: 2,
      );

      layer.paint(_context(canvas, f, selection: Range(2, 2, 2, 2)));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, 20, 2, 20));
    });
  });

  group('indent guides layer', () {
    test('guides run to the row bottom (tall row and zone-shifted row)', () {
      final _Fixture f = _fixture(lines: _indentedLines(), scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
        tabSize: 2,
      );

      layer.paint(_context(canvas, f));

      // Row 2 (tall): -20..20, one guide at column 1 -> x=0.5.
      // Row 3: 20..40, two guides at columns 1 and 3 -> x=0.5, 16.5.
      // Row 4 (after the zone): 70..90, one guide at column 1.
      expect(canvas.lines, hasLength(4));
      final List<({Offset from, Offset to})> expected =
          <({Offset from, Offset to})>[
            (from: const Offset(0.5, -20), to: const Offset(0.5, 20)),
            (from: const Offset(0.5, 20), to: const Offset(0.5, 40)),
            (from: const Offset(16.5, 20), to: const Offset(16.5, 40)),
            (from: const Offset(0.5, 70), to: const Offset(0.5, 90)),
          ];
      for (int i = 0; i < expected.length; i++) {
        expect(canvas.lines[i].from.dx, closeTo(expected[i].from.dx, 0.001));
        expect(canvas.lines[i].from.dy, closeTo(expected[i].from.dy, 0.001));
        expect(canvas.lines[i].to.dx, closeTo(expected[i].to.dx, 0.001));
        expect(canvas.lines[i].to.dy, closeTo(expected[i].to.dy, 0.001));
      }
    });

    test('without a layout guides stop at the default line height', () {
      final _Fixture f = _fixture(
        lines: _indentedLines(),
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      const EditorIndentGuidesLayer layer = EditorIndentGuidesLayer(
        guideColor: Color(0xFFCCCCCC),
        tabSize: 2,
      );

      layer.paint(_context(canvas, f));

      // Fixed rows: row 2 is 20..40, row 3 40..60, row 4 60..80.
      expect(canvas.lines, hasLength(4));
      expect(canvas.lines[0].from.dy, closeTo(20, 0.001));
      expect(canvas.lines[0].to.dy, closeTo(40, 0.001));
      expect(canvas.lines[1].to.dy, closeTo(60, 0.001));
      expect(canvas.lines[3].from.dy, closeTo(60, 0.001));
      expect(canvas.lines[3].to.dy, closeTo(80, 0.001));
    });
  });

  group('content decorations layer', () {
    test('line backgrounds use the row height and zone-aware top', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      final EditorContentDecorationsLayer layer = EditorContentDecorationsLayer(
        decorations: <EditorDecoration>[
          EditorDecoration.line(
            range: Range(2, 1, 4, 1),
            color: Color(0x22FF0000),
          ),
        ],
      );

      layer.paint(_context(canvas, f));

      expect(canvas.rects, hasLength(3));
      _expectRect(
        canvas.rects[0],
        const Rect.fromLTWH(0, -20, _viewportWidth, 40),
      );
      _expectRect(
        canvas.rects[1],
        const Rect.fromLTWH(0, 20, _viewportWidth, 20),
      );
      _expectRect(
        canvas.rects[2],
        const Rect.fromLTWH(0, 70, _viewportWidth, 20),
      );
    });

    test('inline, underline and anchor decorations follow row geometry', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();

      final EditorContentDecorationsLayer inline =
          EditorContentDecorationsLayer(
            decorations: <EditorDecoration>[
              EditorDecoration.inline(
                range: Range(4, 2, 4, 4),
                color: Color(0x2200FF00),
              ),
            ],
          );
      inline.paint(_context(canvas, f));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, 70, 16, 20));

      canvas.rects.clear();
      canvas.lines.clear();
      final EditorContentDecorationsLayer underline =
          EditorContentDecorationsLayer(
            decorations: <EditorDecoration>[
              EditorDecoration.underline(
                range: Range(4, 2, 4, 4),
                color: Color(0xFF0000FF),
              ),
            ],
          );
      underline.paint(_context(canvas, f));
      expect(canvas.lines, hasLength(1));
      expect(canvas.lines.single.from.dx, closeTo(8, 0.001));
      expect(canvas.lines.single.to.dx, closeTo(24, 0.001));
      expect(canvas.lines.single.from.dy, closeTo(88.5, 0.001)); // 70+20-1.5

      canvas.rects.clear();
      canvas.lines.clear();
      final EditorContentDecorationsLayer anchor =
          EditorContentDecorationsLayer(
            decorations: <EditorDecoration>[
              EditorDecoration.anchor(
                range: Range(4, 2, 4, 2),
                color: Color(0xFF0000FF),
              ),
            ],
          );
      anchor.paint(_context(canvas, f));
      _expectRect(canvas.rects.single, const Rect.fromLTWH(8, 70, 2, 20));
    });

    test('the non-view-aware path also uses per-line heights', () {
      final _Fixture f = _fixture(scrollTop: 40);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      final EditorContentDecorationsLayer layer = EditorContentDecorationsLayer(
        decorations: <EditorDecoration>[
          EditorDecoration.line(
            range: Range(2, 1, 2, 1),
            color: Color(0x22FF0000),
          ),
        ],
      );

      layer.paint(_context(canvas, f, withViewModel: false));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, -20, _viewportWidth, 40),
      );
    });

    test('without a layout decorations keep the fixed line height', () {
      final _Fixture f = _fixture(
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      final EditorContentDecorationsLayer layer = EditorContentDecorationsLayer(
        decorations: <EditorDecoration>[
          EditorDecoration.line(
            range: Range(2, 1, 2, 1),
            color: Color(0x22FF0000),
          ),
        ],
      );

      layer.paint(_context(canvas, f));
      _expectRect(
        canvas.rects.single,
        const Rect.fromLTWH(0, 20, _viewportWidth, 20),
      );
    });
  });

  group('view lines layer', () {
    test('culls with the row height: a tall row peeking into view paints', () {
      final _Fixture f = _fixture(scrollTop: 55);
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 14),
      );

      // Row 2 (tall 40px) has canvas top 20-55 = -35 and bottom 5: visible, but
      // `top + defaultLineHeight < 0` would have skipped it before.
      layer.paint(_context(canvas, f, withViewModel: false));
      expect(canvas.paragraphOffsets, hasLength(5));
      layer.disposeLayer();
    });

    test('without a layout the fixed-height culling is unchanged', () {
      final _Fixture f = _fixture(
        scrollTop: 55,
        tallLine2: false,
        zoneBeforeLine4: false,
        legacyGeometry: true,
      );
      addTearDown(f.dispose);
      final _CanvasRecorder canvas = _CanvasRecorder();
      final EditorViewLinesLayer layer = EditorViewLinesLayer(
        textStyle: const TextStyle(fontSize: 14),
      );

      layer.paint(_context(canvas, f, withViewModel: false));
      // Fixed rows: row 2 is completely above the viewport (20-55 = -35..-15),
      // so it is skipped; the fixed visible range is rows 3..8.
      expect(canvas.paragraphOffsets, hasLength(6));
      layer.disposeLayer();
    });
  });

  group('editor row glyph centring', () {
    testWidgets('glyphs centre in the slot-assigned row height', (
      WidgetTester tester,
    ) async {
      const TextStyle style = TextStyle(fontSize: 14, fontFamily: 'monospace');
      const String text = 'hello';
      final TextPainter measure = TextPainter(
        text: const TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final double glyphHeight = measure.height;
      measure.dispose();

      Future<double> paintOffsetFor(double slotHeight) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 200,
                height: 100,
                child: EditorLinesViewport(
                  lineHeight: 20,
                  scrollOffset: 0,
                  reversed: false,
                  children: <Widget>[
                    EditorLineSlot(
                      offsetY: 0,
                      height: slotHeight,
                      child: EditorLineWidget(
                        line: const EditorLine(lineNumber: 1, text: text),
                        style: style,
                        lineHeight: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final RenderEditorLine row = tester.renderObject<RenderEditorLine>(
          find.byType(EditorLineWidget),
        );
        expect(row.size.height, slotHeight);
        final _CanvasRecorder canvas = _CanvasRecorder();
        row.paintToCanvas(canvas, Offset.zero);
        expect(canvas.paragraphOffsets, hasLength(1));
        return canvas.paragraphOffsets.single.dy;
      }

      // Default row: centred in 20px.
      expect(await paintOffsetFor(20), closeTo((20 - glyphHeight) / 2, 0.001));
      // Custom tall row: centred in the real 40px box, not the default 20px.
      expect(await paintOffsetFor(40), closeTo((40 - glyphHeight) / 2, 0.001));
    });
  });
}
