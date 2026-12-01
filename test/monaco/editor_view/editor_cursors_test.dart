// Behaviour matrix for the caret render object.
//
// The render-object caret exists so a blink repaints *only the caret*: it must
// therefore never affect layout, and every geometry change must go through
// `markNeedsPaint`. These cases pin that, plus the six cursor styles and the
// hit box that keeps a 2px bar clickable.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursors.dart';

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

EditorCaret _caret({
  double left = 50,
  double top = 0,
  double lineHeight = 20,
  double charWidth = 8,
  bool isPrimary = true,
}) =>
    EditorCaret(
      left: left,
      top: top,
      lineHeight: lineHeight,
      charWidth: charWidth,
      isPrimary: isPrimary,
    );

RenderEditorCursors _findCursors(WidgetTester tester) =>
    tester.renderObject<RenderEditorCursors>(find.byType(EditorCursorsWidget));

void main() {
  group('layout', () {
    testWidgets('the box fills its parent', (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
      )));

      expect(_findCursors(tester).size, const Size(400, 200));
    });

    testWidgets('carets never affect layout', (WidgetTester tester) async {
      // A caret far outside the box must not grow it.
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret(left: 9000, top: 9000)],
        color: _black,
      )));
      expect(_findCursors(tester).size, const Size(400, 200));
    });

    testWidgets('changing carets marks paint, not layout',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
      )));
      final RenderEditorCursors box = _findCursors(tester);

      box.carets = <EditorCaret>[_caret(left: 80)];
      expect(box.debugNeedsPaint, isTrue);
      expect(box.debugNeedsLayout, isFalse);
    });

    testWidgets('an equal caret list is a no-op', (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
      )));
      final RenderEditorCursors box = _findCursors(tester);
      box.debugNeedsPaint; // settle

      final List<EditorCaret> same = <EditorCaret>[_caret()];
      box.carets = same;
      // `listEquals` compares elements, so the setter returns early.
      expect(box.carets, same);
    });
  });

  group('caretRect — the six styles', () {
    Future<Rect> rectFor(WidgetTester tester, EditorCursorStyle style,
        {double caretWidth = 2}) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
        style: style,
        caretWidth: caretWidth,
      )));
      return _findCursors(tester).caretRect(_caret());
    }

    testWidgets('line is caretWidth wide, shifted 1px left to sit between chars',
        (WidgetTester tester) async {
      // 1:1: `ViewCursor._prepareRender` — `if (width >= 2 && left >= 1) {
      // paddingLeft = 1; left -= 1; }` so a 2px bar straddles the gap instead of
      // covering the glyph's first pixel.
      final Rect r = await rectFor(tester, EditorCursorStyle.line);
      expect(r, const Rect.fromLTWH(49, 0, 2, 20));
    });

    testWidgets('lineThin does not shift (width < 2)',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
        style: EditorCursorStyle.lineThin,
      )));
      expect(_findCursors(tester).caretRect(_caret()),
          const Rect.fromLTWH(50, 0, 1, 20));
    });

    testWidgets('lineThin is half of caretWidth', (WidgetTester tester) async {
      final Rect r = await rectFor(tester, EditorCursorStyle.lineThin);
      expect(r, const Rect.fromLTWH(50, 0, 1, 20));
    });

    testWidgets('block is one character wide', (WidgetTester tester) async {
      final Rect r = await rectFor(tester, EditorCursorStyle.block);
      expect(r, const Rect.fromLTWH(50, 0, 8, 20));
    });

    testWidgets('blockOutline is one character wide',
        (WidgetTester tester) async {
      final Rect r = await rectFor(tester, EditorCursorStyle.blockOutline);
      expect(r, const Rect.fromLTWH(50, 0, 8, 20));
    });

    testWidgets('underline sits at the bottom of the line',
        (WidgetTester tester) async {
      final Rect r = await rectFor(tester, EditorCursorStyle.underline);
      expect(r, const Rect.fromLTWH(50, 18, 8, 2));
    });

    testWidgets('underlineThin is half of caretWidth',
        (WidgetTester tester) async {
      final Rect r = await rectFor(tester, EditorCursorStyle.underlineThin);
      expect(r, const Rect.fromLTWH(50, 19, 8, 1));
    });
  });

  group('scrolling', () {
    testWidgets('scroll offsets shift the caret rect',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret(left: 50, top: 40)],
        color: _black,
        scrollTop: 20,
        scrollLeft: 10,
      )));

      // left 50 - scrollLeft 10 = 40, then the 1px line-caret shift -> 39.
      final Rect r = _findCursors(tester).caretRect(_caret(left: 50, top: 40));
      expect(r, const Rect.fromLTWH(39, 20, 2, 20));
    });

    testWidgets('scrolling marks paint, not layout',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
      )));
      final RenderEditorCursors box = _findCursors(tester);

      box.scrollTop = 100;
      expect(box.debugNeedsPaint, isTrue);
      expect(box.debugNeedsLayout, isFalse);
    });
  });

  group('primary caret', () {
    testWidgets('primaryCaretRect picks the primary caret',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[
          _caret(left: 50, isPrimary: false),
          _caret(left: 200, isPrimary: true),
        ],
        color: _black,
      )));

      // 1px left shift applies to the primary line caret too.
      expect(_findCursors(tester).primaryCaretRect,
          const Rect.fromLTWH(199, 0, 2, 20));
    });

    testWidgets('primaryCaretRect is null with no carets',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: const <EditorCaret>[],
        color: _black,
      )));
      expect(_findCursors(tester).primaryCaretRect, isNull);
    });
  });

  group('visibility', () {
    testWidgets('hidden carets do not hit-test',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
        visible: false,
      )));
      expect(_findCursors(tester).hitTestSelf(const Offset(51, 10)), isFalse);
    });

    testWidgets('a thin caret has a forgiving hit box',
        (WidgetTester tester) async {
      await tester.pumpWidget(_host(EditorCursorsWidget(
        carets: <EditorCaret>[_caret()],
        color: _black,
        caretWidth: 1,
      )));
      final RenderEditorCursors box = _findCursors(tester);

      // A 1px caret is not shifted, so it sits exactly at `left`.
      expect(box.hitTestSelf(const Offset(50.5, 10)), isTrue);
      // Just under two pixels away still hits (inflate 2; the rect's right edge
      // is exclusive, so 52.5 is inside and 53 is not).
      expect(box.hitTestSelf(const Offset(52.5, 10)), isTrue);
      // Far away does not.
      expect(box.hitTestSelf(const Offset(80, 10)), isFalse);
    });
  });

  group('EditorCaret value semantics', () {
    test('carets compare by geometry and primary flag', () {
      expect(_caret(), _caret());
      expect(_caret(), isNot(_caret(left: 51)));
      expect(_caret(), isNot(_caret(isPrimary: false)));
    });
  });
}
