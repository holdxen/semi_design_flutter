// A large document stays usable.
//
// Virtualisation is the property that makes an editor able to open a big file at all: only
// the rows in the window (+ overscan) exist as render objects, regardless of how many lines
// the document has. This test drives the same shape the "Large document" demo uses, so a
// regression in the windowing algorithm shows up here rather than as a slow demo page.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';

/// The generated document the demo renders, at a smaller size so the test is quick.
String _document(int lineCount) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lineCount; i++) {
    switch (i % 7) {
      case 1:
        sb.writeln('// section $i');
      case 2:
        sb.writeln('final int value$i = $i * 3;');
      case 3:
        sb.writeln('void handler$i(int input) {');
      case 4:
        sb.writeln('  if (input > $i) return;');
      case 5:
        sb.writeln("  print('line \$i of $lineCount');");
      case 6:
        sb.writeln('}');
      default:
        sb.writeln('//  \u2500\u2500 divider \u2500\u2500');
    }
  }
  return sb.toString();
}

Widget _host(Widget child, {double height = 360}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 600, height: height, child: child),
        ),
      ),
    );

/// The line numbers currently materialised, in vertical order.
List<int> _visibleLines(WidgetTester tester) {
  final List<(double, int)> positioned = <(double, int)>[];
  for (final EditorLineWidget row
      in tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget))) {
    final EditorLineSlot slot = tester.widget<EditorLineSlot>(
      find.ancestor(of: find.byWidget(row), matching: find.byType(EditorLineSlot)),
    );
    positioned.add((slot.offsetY, row.line.lineNumber));
  }
  positioned.sort(((double, int) a, (double, int) b) => a.$1.compareTo(b.$1));
  return positioned.map(((double, int) e) => e.$2).toList();
}

void main() {
  testWidgets('a large document materialises only a window of rows',
      (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(5000),
      scrollState: scroll,
    )));
    await tester.pump();

    final int rows =
        tester.widgetList<EditorLineWidget>(find.byType(EditorLineWidget)).length;
    // 360px / 20px = 18 visible rows, plus overscan. The bound is generous; the point is
    // that it does not scale with the 5000-line document.
    expect(rows, lessThan(40),
        reason: 'only the visible window may be built');
    expect(rows, greaterThan(10), reason: 'the window must cover the viewport');
  });

  testWidgets('scrolling to the middle rebuilds a different window',
      (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(5000),
      scrollState: scroll,
    )));
    await tester.pump();

    expect(_visibleLines(tester).first, 1);

    scroll.setScrollPosition(top: 2000 * 20.0);
    await tester.pump();

    final List<int> lines = _visibleLines(tester);
    expect(lines.first, greaterThan(1900),
        reason: 'the window must follow the scroll offset');
    expect(lines.length, lessThan(40),
        reason: 'scrolling must not materialise the lines it passed');
  });

  testWidgets('the scroll extent covers the whole document',
      (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(5000),
      scrollState: scroll,
    )));
    await tester.pump();

    // ~5000 rows of ~20px, minus a 360px viewport.
    expect(scroll.maxScrollTop, greaterThan(90000),
        reason: 'a 5000-line document must be scrollable to its end');
  });

  testWidgets('the end of the document is reachable', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);

    await tester.pumpWidget(_host(SemiCodeView(
      text: _document(5000),
      scrollState: scroll,
    )));
    await tester.pump();

    scroll.setScrollPosition(top: scroll.maxScrollTop);
    await tester.pump();

    final List<int> lines = _visibleLines(tester);
    // 5000 `writeln` calls produce 5001 lines: every line ends with a newline, so the text
    // ends with one and there is a final empty line. That is what a text buffer does, and it
    // is why the assertion is 5001 rather than 5000.
    expect(lines.last, 5001,
        reason: 'scrolling to the maximum must show the last line');
    expect(lines.length, lessThan(40));
  });

  testWidgets('the document content is what the generator produced',
      (WidgetTester tester) async {
    // A cheap guard that the demo's text is well formed: line 1 is a comment, line 2 a
    // declaration, and the shape repeats every 7 lines.
    await tester.pumpWidget(_host(SemiCodeView(text: _document(14))));
    await tester.pump();

    final List<String> texts = tester
        .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
        .map((EditorLineWidget r) => r.line.text)
        .toList();
    expect(texts.first, '// section 1');
    expect(texts[1], 'final int value2 = 2 * 3;');
    expect(texts[2], 'void handler3(int input) {');
    // Line 7 is the divider (i % 7 == 0).
    expect(texts[6], contains('divider'));
  });
}
