// Selection rectangles must cover the glyphs they claim to cover.
//
// The bug this file exists for: the layers computed rectangle edges as
// `column * charWidth`, while the glyphs were laid out by a different font than the one
// `charWidth` was measured from. The rectangle was therefore short on the right and shifted
// on some words — "sometimes offset left, sometimes not, and the right edge never covers the
// whole word".
//
// The fix has two halves, and both are tested here:
//   1. measurement uses the same font *description* as the rows (family + fallback);
//   2. when the font turns out not to be monospaced, the geometry asks the shaped row for
//      the exact offsets instead of assuming an advance.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

Widget _host(Widget child, {double width = 500, double height = 300}) =>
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

/// The left and right edges the selection layer would paint for [range], read from the
/// geometry the layer is given.
({double left, double right}) _edges(
  WidgetTester tester,
  int startColumn,
  int endColumn, {
  int line = 1,
}) {
  final EditorLayerStackView stack = tester.widget<EditorLayerStackView>(
      find.byKey(const ValueKey<String>('editor-underlays')));
  final EditorLayerGeometry g = stack.geometry;
  return (
    left: g.columnLeft(startColumn, lineNumber: line),
    right: g.columnLeft(endColumn, lineNumber: line),
  );
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('measured width matches the rendered glyphs', () {
    testWidgets('with the default font, charWidth * length equals the shaped width',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'iiiiiiiiii MMMMMMMMMM')));
      await tester.pump();

      final MonacoEditorView view =
          tester.widget<MonacoEditorView>(find.byType(MonacoEditorView));
      final RenderEditorLine row = tester
          .renderObject<RenderEditorLine>(find.byType(EditorLineWidget).first);

      // 21 characters. A proportional font makes this assertion fail loudly, which is the
      // point: it would mean the measurement and the glyphs disagree.
      final double shaped = row.localOffsetOfColumn(row.line.text.length + 1);
      expect(
        (shaped - row.line.text.length * view.metrics.charWidth).abs(),
        lessThan(0.5),
        reason: 'measured charWidth must match the font the rows actually use',
      );
    });

    testWidgets('a custom monospace family measures to its real advance',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(
        text: 'abcdefgh',
        fontFamily: 'monospace',
      )));
      await tester.pump();

      final MonacoEditorView view =
          tester.widget<MonacoEditorView>(find.byType(MonacoEditorView));
      final RenderEditorLine row = tester
          .renderObject<RenderEditorLine>(find.byType(EditorLineWidget).first);
      expect(
        (row.localOffsetOfColumn(9) - 8 * view.metrics.charWidth).abs(),
        lessThan(0.5),
      );
    });
  });

  group('rectangle covers the word', () {
    testWidgets('edges land on the first and last glyph boundaries',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'foo bar baz')));
      await tester.pump();

      final RenderEditorLine row = tester
          .renderObject<RenderEditorLine>(find.byType(EditorLineWidget).first);

      // `bar` is columns 5..7, so its rectangle runs from the column-5 boundary to the
      // column-8 boundary.
      final ({double left, double right}) edges =
          _edges(tester, 5, 8);
      expect(edges.left, closeTo(row.localOffsetOfColumn(5), 0.01));
      expect(edges.right, closeTo(row.localOffsetOfColumn(8), 0.01));
    });

    testWidgets('the right edge is not short of the last character',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const SemiCodeView(text: 'foo bar baz')));
      await tester.pump();

      final RenderEditorLine row = tester
          .renderObject<RenderEditorLine>(find.byType(EditorLineWidget).first);
      final ({double left, double right}) edges = _edges(tester, 5, 8);
      final double lastGlyphRight = row.localOffsetOfColumn(8);

      expect(edges.right, greaterThanOrEqualTo(lastGlyphRight - 0.01),
          reason: 'a short right edge is the reported bug: the box cuts the word');
    });
  });

  group('after a real drag', () {
    testWidgets('the painted range matches the drag', (WidgetTester tester) async {
      final List<Range?> reported = <Range?>[];
      await tester.pumpWidget(_host(SemiCodeView(
        text: 'alpha beta gamma',
        onSelectionChanged: reported.add,
      )));
      await tester.pump();

      final MonacoEditorView view =
          tester.widget<MonacoEditorView>(find.byType(MonacoEditorView));
      final Rect box = tester.getRect(find.byType(MonacoEditorView));
      final double cw = view.metrics.charWidth;

      // Sweep cells 0..4 (`alpha`).
      Offset at(int cell) => Offset(box.left + cell * cw + cw / 2,
          box.top + view.metrics.lineHeight / 2);
      final TestGesture g =
          await tester.startGesture(at(0), kind: PointerDeviceKind.mouse);
      await tester.pump();
      for (int cell = 1; cell <= 4; cell++) {
        await g.moveTo(at(cell));
        await tester.pump();
      }
      await g.up();
      await tester.pump();

      final Range last = reported.last!;
      expect(last.startColumn, 1);
      // Sweeping cells 0..4 anchors at column 1 and ends at column 5 — the caret sits *before*
      // cell 4's character, i.e. column 5, so a 5-character word swept by its 5 cells ends at
      // column 6 only if the sweep reaches cell 5 (the space).
      expect(last.endColumn, 5,
          reason: 'the caret after cell 4 is column 5, not 6');

      // And the geometry for that range must line up with the shaped text.
      final RenderEditorLine row = tester
          .renderObject<RenderEditorLine>(find.byType(EditorLineWidget).first);
      final ({double left, double right}) edges =
          _edges(tester, last.startColumn, last.endColumn);
      expect(edges.left, closeTo(row.localOffsetOfColumn(1), 0.01));
      expect(edges.right, closeTo(row.localOffsetOfColumn(last.endColumn), 0.01));
    });
  });
}
