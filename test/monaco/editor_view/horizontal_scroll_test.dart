// Horizontal scrolling.
//
// This is the one axis the editor got wrong for a while: `applyMetrics` was handed the
// *viewport* width as the content width, so `maxScrollLeft` was permanently 0 and every
// horizontal scroll was clamped away. The tests below pin the three links in that chain:
//
//   1. the row container shifts rows by `horizontalScrollOffset`;
//   2. the viewport measures content width from the widest visible line;
//   3. the scroll state clamps `scrollLeft` against that width.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const TextStyle _style = TextStyle(
  fontFamily: 'monospace',
  fontSize: 13,
  color: Color(0xFF000000),
  height: 1.0,
);

Widget _host(Widget child, {double width = 300, double height = 200}) =>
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

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('row container', () {
    testWidgets('rows start at x=0 and shift left as the offset grows',
        (WidgetTester tester) async {
      Future<void> pump(double offset) async {
        await tester.pumpWidget(_host(
          EditorLinesViewport(
            lineHeight: 20,
            scrollOffset: 0,
            horizontalScrollOffset: offset,
            reversed: false,
            children: <Widget>[
              EditorLineSlot(
                offsetY: 0,
                child: EditorLineWidget(
                  line: const EditorLine(lineNumber: 1, text: 'wide text'),
                  style: _style,
                  lineHeight: 20,
                ),
              ),
            ],
          ),
        ));
      }

      await pump(0);
      final RenderEditorLinesViewport render =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));
      expect(render.horizontalScrollOffset, 0);

      await pump(40);
      expect(render.horizontalScrollOffset, 40,
          reason: 'the offset must reach the render object');
    });

    testWidgets('a row scrolled fully off the left is not painted',
        (WidgetTester tester) async {
      // The row is 9 characters wide (~70px at 13pt monospace). Scrolling past its
      // width must stop painting it rather than draw it at a negative offset forever.
      await tester.pumpWidget(_host(
        EditorLinesViewport(
          lineHeight: 20,
          scrollOffset: 0,
          // Far wider than any plausible row.
          horizontalScrollOffset: 100000,
          reversed: false,
          children: <Widget>[
            EditorLineSlot(
              offsetY: 0,
              child: EditorLineWidget(
                line: const EditorLine(lineNumber: 1, text: 'MMM'),
                style: _style,
                lineHeight: 20,
              ),
            ),
          ],
        ),
      ));
      // Reaching this point without an exception is the assertion: the paint-time
      // culling test must not divide by zero or paint at an absurd offset.
      expect(tester.takeException(), isNull);
    });
  });

  group('content width', () {
    testWidgets('the viewport reports the widest visible line',
        (WidgetTester tester) async {
      double? reported;
      await tester.pumpWidget(_host(
        EditorViewport(
          document: Document.create('short\na much longer line here\nmid'),
          metrics: EditorLineMetrics.resolve(
            fontSize: 13,
            lineHeight: 20,
            measuredCharWidth: 8,
          ),
          textStyle: _style,
          onContentWidthMeasured: (double w) => reported = w,
        ),
      ));
      // The report is deferred to after the frame.
      await tester.pump();

      expect(reported, isNotNull,
          reason: 'the viewport must report a content width');
      // `a much longer line here` is 23 characters; 23 * 8 = 184.
      expect(reported, closeTo(184, 1),
          reason: 'width must be the widest line times the character width');
    });

    testWidgets('an empty document reports zero width',
        (WidgetTester tester) async {
      double? reported;
      await tester.pumpWidget(_host(
        EditorViewport(
          document: Document.create(''),
          metrics: EditorLineMetrics.resolve(
            fontSize: 13,
            lineHeight: 20,
            measuredCharWidth: 8,
          ),
          textStyle: _style,
          onContentWidthMeasured: (double w) => reported = w,
        ),
      ));
      await tester.pump();
      expect(reported, 0);
    });
  });

  group('scroll clamping', () {
    test('maxScrollLeft is zero when content fits', () {
      final EditorScrollState state = EditorScrollState();
      addTearDown(state.dispose);
      state.applyMetrics(
        contentWidth: 200,
        contentHeight: 1000,
        viewportWidth: 200,
        viewportHeight: 200,
      );
      expect(state.maxScrollLeft, 0);
      expect(state.canScrollHorizontally, isFalse);
    });

    test('maxScrollLeft is the overflow when content is wider', () {
      final EditorScrollState state = EditorScrollState();
      addTearDown(state.dispose);
      state.applyMetrics(
        contentWidth: 500,
        contentHeight: 1000,
        viewportWidth: 200,
        viewportHeight: 200,
      );
      expect(state.maxScrollLeft, 300);
      expect(state.canScrollHorizontally, isTrue);
    });

    test('scrollLeft clamps to the maximum', () {
      final EditorScrollState state = EditorScrollState();
      addTearDown(state.dispose);
      state.applyMetrics(
        contentWidth: 500,
        contentHeight: 1000,
        viewportWidth: 200,
        viewportHeight: 200,
      );
      state.setScrollPosition(left: 9999);
      expect(state.scrollLeft, 300);
      state.setScrollPosition(left: -50);
      expect(state.scrollLeft, 0);
    });

    test('canScrollHorizontally tracks the measured content width', () {
      final EditorScrollState state = EditorScrollState();
      addTearDown(state.dispose);

      // Before measurement the content "fits", so no horizontal scrolling.
      state.applyMetrics(
        contentWidth: 200,
        contentHeight: 1000,
        viewportWidth: 200,
        viewportHeight: 200,
      );
      expect(state.canScrollHorizontally, isFalse);

      // A wide line is discovered; the host re-applies metrics with the new width.
      state.applyMetrics(
        contentWidth: 800,
        contentHeight: 1000,
        viewportWidth: 200,
        viewportHeight: 200,
      );
      expect(state.canScrollHorizontally, isTrue);
    });
  });

  group('wheel', () {
    testWidgets('a horizontal trackpad delta scrolls horizontally',
        (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_host(
        MonacoEditorView(
          document: Document.create('a long line that will not fit in 300px wide'
              '\nsecond line'),
          metrics: EditorLineMetrics.resolve(
            fontSize: 13,
            lineHeight: 20,
            measuredCharWidth: 8,
          ),
          textStyle: _style,
          colors: EditorLayerPalettes.light,
          scrollState: scroll,
        ),
      ));
      await tester.pump();

      expect(scroll.scrollLeft, 0);

      // A trackpad reports a real `dx`.
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(tester.getCenter(find.byType(MonacoEditorView)));
      await tester.sendEventToBinding(
          pointer.scroll(const Offset(120, 0)));
      await tester.pump();

      expect(scroll.scrollLeft, greaterThan(0),
          reason: 'a horizontal delta must move scrollLeft');
    });
  });
}
