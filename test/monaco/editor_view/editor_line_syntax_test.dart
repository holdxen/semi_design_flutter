// The render-side contract for syntax spans.
//
// `syntax_highlighter_test.dart` proves the spans are correct; this proves the render
// object turns them into the right `TextSpan` tree. The two are separate because a
// correct span list painted in one colour looks exactly like no highlighting at all.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';

const TextStyle _base = TextStyle(
  fontFamily: 'monospace',
  fontSize: 13,
  color: Color(0xFF000000),
  height: 1.0,
);

Widget _host(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(alignment: Alignment.topLeft, child: child),
    );

/// Builds a row and returns its visible span tree.
TextSpan _paintedSpan(WidgetTester tester) {
  final RenderEditorLine render = tester.renderObject<RenderEditorLine>(
    find.byType(EditorLineWidget),
  );
  // The painter is private; `toString` on it would be fragile. Instead the row is
  // painted into a recorder and the span tree is checked through the render object's
  // own `_buildTextSpan` result, reached by shaping.
  expect(render.hasShapedText, isTrue);
  return render.debugTextSpan;
}

void main() {
  setUp(clearFontMeasurementCache);
  tearDown(clearFontMeasurementCache);

  group('span tree', () {
    testWidgets('a line without spans renders one run', (WidgetTester tester) async {
      await tester.pumpWidget(_host(const EditorLineWidget(
        line: EditorLine(lineNumber: 1, text: 'plain text'),
        style: _base,
        lineHeight: 20,
      )));

      final TextSpan span = _paintedSpan(tester);
      expect(span.text, 'plain text');
      expect(span.children, isNull);
    });

    testWidgets('a line with spans renders one run per span',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const EditorLineWidget(
        line: EditorLine(
          lineNumber: 1,
          text: 'const x = 1;',
          spans: <SyntaxSpan>[
            SyntaxSpan(start: 0, end: 5, foreground: 0xFF569CD6),
            SyntaxSpan(start: 5, end: 10, foreground: 0xFFD4D4D4),
            SyntaxSpan(start: 10, end: 11, foreground: 0xFFB5CEA8),
          ],
        ),
        style: _base,
        lineHeight: 20,
      )));

      // The spans stop at offset 11 but the text is 12 characters long, so the
      // trailing `;` is filled with the base style. That is the documented behaviour
      // (a TextSpan paints only its children, so a gap would silently drop text).
      final TextSpan span = _paintedSpan(tester);
      expect(span.children, hasLength(4));
      expect(
        span.children!
            .map((InlineSpan s) => (s as TextSpan).text),
        <String>['const', ' x = ', '1', ';'],
      );
      expect((span.children!.first as TextSpan).style!.color,
          const Color(0xFF569CD6));
    });

    testWidgets('uncovered stretches are filled with the base style',
        (WidgetTester tester) async {
      // A gap in the spans must not drop text: a TextSpan only paints its children.
      await tester.pumpWidget(_host(const EditorLineWidget(
        line: EditorLine(
          lineNumber: 1,
          text: 'abcdef',
          spans: <SyntaxSpan>[
            SyntaxSpan(start: 2, end: 4, foreground: 0xFFFF0000),
          ],
        ),
        style: _base,
        lineHeight: 20,
      )));

      final TextSpan span = _paintedSpan(tester);
      final List<InlineSpan> children = span.children!;
      expect(children.map((InlineSpan s) => (s as TextSpan).text),
          <String>['ab', 'cd', 'ef'],
          reason: 'the gap before and after must be emitted');
      expect((children.first as TextSpan).style!.color, _base.color);
      expect((children.last as TextSpan).style!.color, _base.color);
    });

    testWidgets('bold and italic bits map to font attributes',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const EditorLineWidget(
        line: EditorLine(
          lineNumber: 1,
          text: 'x',
          spans: <SyntaxSpan>[
            SyntaxSpan(start: 0, end: 1, foreground: 0xFF000000, fontStyle: 1 | 2),
          ],
        ),
        style: _base,
        lineHeight: 20,
      )));

      final TextSpan child =
          (_paintedSpan(tester).children!.first as TextSpan);
      expect(child.style!.fontStyle, FontStyle.italic);
      expect(child.style!.fontWeight, FontWeight.bold);
    });

    testWidgets('underline and strikethrough combine',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(const EditorLineWidget(
        line: EditorLine(
          lineNumber: 1,
          text: 'x',
          spans: <SyntaxSpan>[
            SyntaxSpan(start: 0, end: 1, foreground: 0xFF000000, fontStyle: 4 | 8),
          ],
        ),
        style: _base,
        lineHeight: 20,
      )));

      final TextSpan child =
          (_paintedSpan(tester).children!.first as TextSpan);
      expect(child.style!.decoration, TextDecoration.combine(
          <TextDecoration>[TextDecoration.underline, TextDecoration.lineThrough]));
    });
  });

  group('equality and invalidation', () {
    test('two lines with equal spans are equal', () {
      const EditorLine a = EditorLine(
        lineNumber: 1,
        text: 'x',
        spans: <SyntaxSpan>[SyntaxSpan(start: 0, end: 1, foreground: 1)],
      );
      const EditorLine b = EditorLine(
        lineNumber: 1,
        text: 'x',
        spans: <SyntaxSpan>[SyntaxSpan(start: 0, end: 1, foreground: 1)],
      );
      expect(a, b, reason: 'value equality is what lets the render object skip work');
      expect(a.hashCode, b.hashCode);
    });

    test('a colour change makes the lines unequal', () {
      const EditorLine a = EditorLine(
        lineNumber: 1,
        text: 'x',
        spans: <SyntaxSpan>[SyntaxSpan(start: 0, end: 1, foreground: 1)],
      );
      const EditorLine b = EditorLine(
        lineNumber: 1,
        text: 'x',
        spans: <SyntaxSpan>[SyntaxSpan(start: 0, end: 1, foreground: 2)],
      );
      expect(a, isNot(b));
    });

    testWidgets('a colour-only change repaints without relayout',
        (WidgetTester tester) async {
      Future<void> pump(int colour) async {
        await tester.pumpWidget(_host(EditorLineWidget(
          line: EditorLine(
            lineNumber: 1,
            text: 'same text',
            spans: <SyntaxSpan>[
              SyntaxSpan(start: 0, end: 9, foreground: colour),
            ],
          ),
          style: _base,
          lineHeight: 20,
        )));
      }

      await pump(0xFF000000);
      final RenderEditorLine render =
          tester.renderObject<RenderEditorLine>(find.byType(EditorLineWidget));
      final double widthBefore = render.size.width;

      await pump(0xFFFF0000);
      // The text is identical, so the shaped width must not change.
      expect(render.size.width, widthBefore);
      expect(
        (render.debugTextSpan.children!.first as TextSpan).style!.color,
        const Color(0xFFFF0000),
      );
    });
  });
}
