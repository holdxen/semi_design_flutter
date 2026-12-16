// WP3-F: the cursor layer consumes resolved row heights.
//
// `EditorCaret` already carries its own `top` / `lineHeight`, and this suite
// pins the two halves that were missing:
//
//   * `EditorCaret.fromGeometry` builds a caret from a `ViewLookup`-aware
//     `EditorLayerGeometry` (custom row heights + view zones + exact columns),
//     in content coordinates like every other `EditorCaret`;
//   * `RenderEditorCursors.caretRect` uses that per-caret height for every
//     cursor style (line, thin, underline, block) instead of a shared default.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursors.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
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

const Color _black = Color(0xFF000000);

Widget _host(Widget child, {double width = 400, double height = 200}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(children: <Widget>[Positioned.fill(child: child)]),
      ),
    ),
  );
}

/// Rows: line 2 is 40px tall, a 30px zone sits before line 4.
/// At scrollTop 40: line 2 = -20..20, line 3 = 20..40, line 4 = 70..90.
class _Fixture {
  _Fixture({required this.document}) {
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
    layout = ViewLayout.compute(
      metrics: _metrics,
      viewModel: viewModel,
      scrollTop: 40,
      viewportHeight: 100,
      lineHeights: lineHeights,
      viewZoneController: zones,
    );
    geometry = EditorLayerGeometry(
      viewport: const Size(400, 100),
      scrollTop: 40,
      scrollLeft: 4,
      lineHeight: layout.defaultLineHeight,
      charWidth: _metrics.charWidth,
      contentLeft: 20,
      paddingTop: layout.paddingTop,
      firstVisibleLine: layout.firstVisibleLine,
      lastVisibleLine: layout.lastVisibleLine,
      layout: layout,
    );
  }

  final Document document;
  late final TextModel model;
  late final ViewModel viewModel;
  late final LineHeightsManager lineHeights;
  late final ViewZoneController zones;
  late final ViewLayout layout;
  late final EditorLayerGeometry geometry;

  void dispose() {
    zones.dispose();
    viewModel.dispose();
    model.dispose();
    document.dispose();
  }
}

_Fixture _fixture() => _Fixture(
  document: Document.create(
    List<String>.generate(12, (int i) => 'line ${i + 1}').join('\n'),
  ),
);

void main() {
  group('EditorCaret.fromGeometry', () {
    test('inherits the row top and height (tall row + zone)', () {
      final _Fixture f = _fixture();
      addTearDown(f.dispose);

      // Line 2: content top 20, height 40, column 2 -> content x 20+8 = 28.
      final EditorCaret tall = EditorCaret.fromGeometry(
        geometry: f.geometry,
        lineNumber: 2,
        column: 2,
      );
      expect(tall.top, closeTo(20, 0.001));
      expect(tall.lineHeight, closeTo(40, 0.001));
      expect(tall.left, closeTo(28, 0.001));
      expect(tall.charWidth, 8);

      // Line 4: content top 110 (after the 30px zone above it), height 20.
      final EditorCaret belowZone = EditorCaret.fromGeometry(
        geometry: f.geometry,
        lineNumber: 4,
        column: 2,
      );
      expect(belowZone.top, closeTo(110, 0.001));
      expect(belowZone.lineHeight, closeTo(20, 0.001));
      expect(belowZone.left, closeTo(28, 0.001));
    });

    test('a geometry without a layout keeps the fixed line height', () {
      final EditorLayerGeometry fixed = EditorLayerGeometry(
        viewport: const Size(400, 100),
        scrollTop: 40,
        scrollLeft: 4,
        lineHeight: 20,
        charWidth: 8,
        contentLeft: 20,
        paddingTop: 0,
        firstVisibleLine: 1,
        lastVisibleLine: 10,
      );
      final EditorCaret caret = EditorCaret.fromGeometry(
        geometry: fixed,
        lineNumber: 2,
        column: 2,
      );
      expect(caret.top, closeTo(20, 0.001));
      expect(caret.lineHeight, closeTo(20, 0.001));
      expect(caret.left, closeTo(28, 0.001));
    });
  });

  group('RenderEditorCursors with per-caret heights', () {
    testWidgets('line carets are as tall as their rows', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _fixture();
      addTearDown(f.dispose);
      final List<EditorCaret> carets = <EditorCaret>[
        EditorCaret.fromGeometry(
          geometry: f.geometry,
          lineNumber: 2,
          column: 2,
          isPrimary: false,
        ),
        EditorCaret.fromGeometry(
          geometry: f.geometry,
          lineNumber: 4,
          column: 2,
        ),
      ];

      await tester.pumpWidget(
        _host(
          EditorCursorsWidget(
            carets: carets,
            color: _black,
            scrollTop: f.geometry.scrollTop,
            scrollLeft: f.geometry.scrollLeft,
          ),
        ),
      );
      final RenderEditorCursors box = tester.renderObject<RenderEditorCursors>(
        find.byType(EditorCursorsWidget),
      );

      // Tall row: content top 20 - scroll 40 = -20; x 28 - 4 = 24, shifted 1px
      // left for a 2px line caret -> 23.
      expect(box.caretRect(carets[0]), const Rect.fromLTWH(23, -20, 2, 40));
      // Row below the zone: content top 110 - 40 = 70.
      expect(box.caretRect(carets[1]), const Rect.fromLTWH(23, 70, 2, 20));
    });

    testWidgets('underline and block styles use the row height', (
      WidgetTester tester,
    ) async {
      final _Fixture f = _fixture();
      addTearDown(f.dispose);
      final EditorCaret tall = EditorCaret.fromGeometry(
        geometry: f.geometry,
        lineNumber: 2,
        column: 2,
      );

      Future<RenderEditorCursors> pumpWith(EditorCursorStyle style) async {
        await tester.pumpWidget(
          _host(
            EditorCursorsWidget(
              carets: <EditorCaret>[tall],
              color: _black,
              style: style,
              scrollTop: f.geometry.scrollTop,
              scrollLeft: f.geometry.scrollLeft,
            ),
          ),
        );
        return tester.renderObject<RenderEditorCursors>(
          find.byType(EditorCursorsWidget),
        );
      }

      final RenderEditorCursors underline = await pumpWith(
        EditorCursorStyle.underline,
      );
      // y = top + height - 2 = -20 + 40 - 2 = 18; x unshifted = 24.
      expect(underline.caretRect(tall), const Rect.fromLTWH(24, 18, 8, 2));

      final RenderEditorCursors block = await pumpWith(EditorCursorStyle.block);
      expect(block.caretRect(tall), const Rect.fromLTWH(24, -20, 8, 40));

      final RenderEditorCursors thin = await pumpWith(
        EditorCursorStyle.lineThin,
      );
      expect(thin.caretRect(tall), const Rect.fromLTWH(24, -20, 1, 40));
    });

    testWidgets('a uniform fixed-height geometry keeps the legacy carets', (
      WidgetTester tester,
    ) async {
      final EditorLayerGeometry fixed = EditorLayerGeometry(
        viewport: const Size(400, 100),
        scrollTop: 0,
        scrollLeft: 0,
        lineHeight: 20,
        charWidth: 8,
        contentLeft: 0,
        paddingTop: 0,
        firstVisibleLine: 1,
        lastVisibleLine: 10,
      );
      final List<EditorCaret> carets = <EditorCaret>[
        EditorCaret.fromGeometry(geometry: fixed, lineNumber: 2, column: 1),
      ];
      await tester.pumpWidget(
        _host(EditorCursorsWidget(carets: carets, color: _black)),
      );
      final RenderEditorCursors box = tester.renderObject<RenderEditorCursors>(
        find.byType(EditorCursorsWidget),
      );
      expect(box.caretRect(carets.single), const Rect.fromLTWH(0, 20, 2, 20));
    });
  });
}
