// The mouse wheel scrolls the document — from anywhere over the viewer.
//
// The bug this file exists for: only the content area had a `Listener`, so a wheel over the
// line-number gutter did nothing. The gutter is a separate widget inside `SemiCodeView`
// (it lives in the margin, not the content), so it needed its own handler; the gutter also
// has to drive the *same* `EditorScrollState`, or the numbers would move independently of
// the text.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

/// A document long enough to scroll.
String _document(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.writeln('line $i');
  }
  return sb.toString();
}

Widget _host(Widget child, {double width = 600, double height = 300}) =>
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

/// Sends one wheel notch at [position] and returns the new scroll offset.
Future<double> _wheelAt(
  WidgetTester tester,
  EditorScrollState scroll,
  Offset position, {
  Offset delta = const Offset(0, 120),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
  return scroll.scrollTop;
}

void main() {
  group('wheel over the content', () {
    testWidgets('scrolls vertically', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(SemiCodeView(text: _document(500), scrollState: scroll)),
      );
      await tester.pump();
      expect(scroll.scrollTop, 0);

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      final double after = await _wheelAt(tester, scroll, editor.center);
      expect(after, greaterThan(0));
    });

    testWidgets('scrolling moves the rows', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(SemiCodeView(text: _document(500), scrollState: scroll)),
      );
      await tester.pump();

      int firstLine() {
        final List<(double, int)> rows = <(double, int)>[];
        for (final EditorLineWidget row in tester.widgetList<EditorLineWidget>(
          find.byType(EditorLineWidget),
        )) {
          final EditorLineSlot slot = tester.widget<EditorLineSlot>(
            find.ancestor(
              of: find.byWidget(row),
              matching: find.byType(EditorLineSlot),
            ),
          );
          rows.add((slot.offsetY, row.line.lineNumber));
        }
        rows.sort(((double, int) a, (double, int) b) => a.$1.compareTo(b.$1));
        return rows.first.$2;
      }

      expect(firstLine(), 1);
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      await _wheelAt(tester, scroll, editor.center);
      expect(
        firstLine(),
        greaterThan(1),
        reason: 'the window must follow the wheel',
      );
    });
  });

  group('wheel over the gutter', () {
    testWidgets('scrolls the same as the content', (WidgetTester tester) async {
      // The gutter is its own widget in `SemiCodeView`; a wheel there used to be ignored.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(SemiCodeView(text: _document(500), scrollState: scroll)),
      );
      await tester.pump();

      final Rect semi = tester.getRect(find.byType(SemiCodeView));
      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      // Inside the gutter: left of the content area.
      final Offset inGutter = Offset(
        (semi.left + editor.left) / 2,
        semi.top + 100,
      );
      expect(
        editor.left,
        greaterThan(semi.left),
        reason:
            'the gutter must occupy some width for this test to mean anything',
      );

      final double after = await _wheelAt(tester, scroll, inGutter);
      expect(
        after,
        greaterThan(0),
        reason: 'a wheel over the line numbers must scroll the document',
      );
    });
  });

  group('wheel inside a scrollable page', () {
    testWidgets('scrolls the editor, not the surrounding page', (
      WidgetTester tester,
    ) async {
      // The demo page is a `ListView` that stacks several editors. A wheel over an editor
      // used to be handled by both the editor *and* the page (a `Listener` handles the
      // signal directly, and so does the outer `Scrollable`), so the page jumped while the
      // code tried to scroll. Registering with the pointer-signal resolver makes the
      // deepest handler — the editor — win.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final ScrollController page = ScrollController();
      addTearDown(page.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: ListView(
              controller: page,
              children: <Widget>[
                const SizedBox(height: 200),
                SizedBox(
                  height: 300,
                  child: SemiCodeView(
                    text: _document(500),
                    scrollState: scroll,
                  ),
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      await _wheelAt(tester, scroll, editor.center);

      expect(
        scroll.scrollTop,
        greaterThan(0),
        reason: 'the wheel over the editor must scroll the editor',
      );
      expect(
        page.offset,
        0,
        reason: 'the wheel must not also scroll the page the editor sits in',
      );
    });
  });

  group('wheel modifiers', () {
    testWidgets('shift+wheel scrolls horizontally when there is overflow', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _host(
          SemiCodeView(text: '${'x' * 400}\nsecond line', scrollState: scroll),
        ),
      );
      await tester.pump();

      final Rect editor = tester.getRect(find.byType(MonacoEditorView));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await _wheelAt(
        tester,
        scroll,
        editor.center,
        delta: const Offset(0, 120),
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(
        scroll.scrollTop,
        0,
        reason: 'shift+wheel must not scroll vertically',
      );
      expect(
        scroll.scrollLeft,
        greaterThan(0),
        reason: 'shift+wheel must scroll the long line into view',
      );
    });
  });

  test('wheel sensitivity, alt fast-scroll and predominant axis', () {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    scroll.applyMetrics(
      contentWidth: 5000,
      contentHeight: 10000,
      viewportWidth: 500,
      viewportHeight: 500,
    );
    applyWheelScroll(
      scroll,
      dx: 10,
      dy: 100,
      shiftPressed: false,
      sensitivity: 2,
    );
    expect(scroll.scrollTop, 200);
    expect(scroll.scrollLeft, 0);

    scroll.setScrollPosition(top: 0, left: 0);
    applyWheelScroll(
      scroll,
      dx: 0,
      dy: 100,
      shiftPressed: false,
      altPressed: true,
      fastSensitivity: 5,
    );
    expect(scroll.scrollTop, 500);
  });
}
