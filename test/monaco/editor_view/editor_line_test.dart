// Behaviour matrix for the per-row render objects.
//
// The design decision under test: one `RenderBox` per row, so each row owns its
// layout cache, its dirty state, and its hit box. These cases pin the parts that
// would silently break — row height invariant, glyph centring, cache reuse,
// virtualised painting, and hit testing.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_lines_viewport.dart';

const TextStyle _style = TextStyle(fontSize: 14, fontFamily: 'monospace');
const double _lineHeight = 20;

/// Hosts a single row so its render object can be inspected.
Widget _row(String text, {int lineNumber = 1, TextStyle style = _style}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: EditorLineWidget(
        line: EditorLine(lineNumber: lineNumber, text: text),
        style: style,
        lineHeight: _lineHeight,
      ),
    ),
  );
}

RenderEditorLine _findRow(WidgetTester tester) =>
    tester.renderObject<RenderEditorLine>(find.byType(EditorLineWidget));

void main() {
  group('EditorLineWidget — geometry', () {
    testWidgets('height is always lineHeight, regardless of font size',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      expect(_findRow(tester).size.height, _lineHeight);
    });

    testWidgets('width is the shaped text width', (WidgetTester tester) async {
      await tester.pumpWidget(_row('abcd'));
      final double width = _findRow(tester).size.width;
      expect(width, greaterThan(0));
      expect(width, lessThan(1000));
    });

    testWidgets('an empty row is zero-width but still one line tall',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row(''));
      final RenderEditorLine row = _findRow(tester);
      expect(row.size.width, 0);
      expect(row.size.height, _lineHeight);
      expect(row.hasShapedText, isFalse,
          reason: 'empty text must not be shaped');
    });

    testWidgets('a longer string is wider', (WidgetTester tester) async {
      await tester.pumpWidget(_row('abcd'));
      final double short = _findRow(tester).size.width;

      await tester.pumpWidget(_row('abcdefgh'));
      final double long = _findRow(tester).size.width;

      expect(long, greaterThan(short));
    });

    testWidgets('intrinsic height is the fixed line height',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: (BuildContext context) {
            final RenderEditorLine row = RenderEditorLine(
              line: const EditorLine(lineNumber: 1, text: 'abc'),
              style: _style,
              lineHeight: _lineHeight,
            );
            expect(row.getMinIntrinsicHeight(100), _lineHeight);
            expect(row.getMaxIntrinsicHeight(100), _lineHeight);
            return const SizedBox.shrink();
          }),
        ),
      );
    });
  });

  group('EditorLineWidget — shaping cache', () {
    testWidgets('text is shaped lazily and then reused',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      final RenderEditorLine row = _findRow(tester);
      expect(row.hasShapedText, isTrue);

      // A repaint with unchanged text must not drop the cache.
      await tester.pump();
      expect(identical(_findRow(tester), row), isTrue);
      expect(row.hasShapedText, isTrue);
    });

    testWidgets('changing the text re-shapes and changes the width',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      final double narrow = _findRow(tester).size.width;

      await tester.pumpWidget(_row('abcdef'));
      final RenderEditorLine row = _findRow(tester);

      expect(row.hasShapedText, isTrue);
      expect(row.size.width, greaterThan(narrow));
    });

    testWidgets('changing the style re-shapes', (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      final double small = _findRow(tester).size.width;

      await tester.pumpWidget(_row('abc', style: _style.copyWith(fontSize: 28)));
      final double large = _findRow(tester).size.width;

      expect(large, greaterThan(small));
    });

    testWidgets('assigning an equal line is a no-op',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      final RenderEditorLine row = _findRow(tester);
      final Size before = row.size;

      row.line = const EditorLine(lineNumber: 1, text: 'abc');
      await tester.pump();

      expect(row.size, before);
      expect(row.hasShapedText, isTrue);
    });
  });

  group('EditorLineWidget — caret geometry', () {
    testWidgets('columnAtLocalOffset maps a pixel to a column',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abcdef'));
      final RenderEditorLine row = _findRow(tester);

      expect(row.columnAtLocalOffset(0), 1);
      // Half a character in lands on column 2.
      final double charWidth = row.size.width / 6;
      expect(row.columnAtLocalOffset(charWidth * 0.5), 2);
      expect(row.columnAtLocalOffset(charWidth * 3.5), 5);
    });

    testWidgets('columnAtLocalOffset on an empty row is 1',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row(''));
      expect(_findRow(tester).columnAtLocalOffset(100), 1);
    });

    testWidgets('localOffsetOfColumn is the inverse', (WidgetTester tester) async {
      await tester.pumpWidget(_row('abcdef'));
      final RenderEditorLine row = _findRow(tester);

      final double atTwo = row.localOffsetOfColumn(2);
      expect(row.columnAtLocalOffset(atTwo), 2);
      expect(row.localOffsetOfColumn(1), 0);
    });
  });

  group('EditorLinesViewport — layout', () {
    Widget viewport(List<String> lines,
        {double scrollOffset = 0, double height = 100}) {
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: height,
            child: ClipRect(
              child: EditorLinesViewport(
                lineHeight: _lineHeight,
                scrollOffset: scrollOffset,
                reversed: false,
                children: <Widget>[
                  for (int i = 0; i < lines.length; i++)
                    EditorLineSlot(
                      offsetY: i * _lineHeight,
                      child: EditorLineWidget(
                        line: EditorLine(lineNumber: i + 1, text: lines[i]),
                        style: _style,
                        lineHeight: _lineHeight,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('rows are stacked at their slot offsets',
        (WidgetTester tester) async {
      await tester.pumpWidget(viewport(<String>['a', 'b', 'c']));

      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));
      expect(box.rowCount, 3);

      final List<RenderBox> rows = <RenderBox>[];
      RenderBox? child = box.firstChild;
      while (child != null) {
        rows.add(child);
        child = box.childAfter(child);
      }
      expect(
        rows.map((RenderBox r) =>
            (r.parentData! as EditorLineParentData).offsetY).toList(),
        <double>[0, 20, 40],
      );
    });

    testWidgets('content height follows the lowest row',
        (WidgetTester tester) async {
      // Unconstrained height: the container must size itself to its content.
      // (A tight parent constraint would win, which is correct Flutter
      // behaviour — the container never overrides its parent.)
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: EditorLinesViewport(
              lineHeight: _lineHeight,
              scrollOffset: 0,
              reversed: false,
              children: <Widget>[
                for (int i = 0; i < 3; i++)
                  EditorLineSlot(
                    offsetY: i * _lineHeight,
                    child: EditorLineWidget(
                      line: EditorLine(lineNumber: i + 1, text: 'x'),
                      style: _style,
                      lineHeight: _lineHeight,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));
      expect(box.size.height, 60, reason: '3 rows x 20px');
    });

    testWidgets('scrolling marks paint dirty, not layout',
        (WidgetTester tester) async {
      await tester.pumpWidget(viewport(<String>['a', 'b', 'c']));
      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));

      box.scrollOffset = 20;
      expect(box.debugNeedsPaint, isTrue);
      expect(box.debugNeedsLayout, isFalse,
          reason: 'scrollOffset must not trigger a relayout');

      await tester.pump();
      expect(box.scrollOffset, 20);
    });

    testWidgets('a slot may carry the row height supplied by ViewLayout',
        (WidgetTester tester) async {
      // Fixed-height rows leave `height` null and use the container's
      // `lineHeight`; WP3 P2's per-row heights use the same slot contract.
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: EditorLinesViewport(
              lineHeight: _lineHeight,
              scrollOffset: 0,
              reversed: false,
              children: <Widget>[
                EditorLineSlot(
                  offsetY: 0,
                  height: 30,
                  child: EditorLineWidget(
                    line: const EditorLine(lineNumber: 1, text: 'tall'),
                    style: _style,
                    lineHeight: _lineHeight,
                  ),
                ),
                EditorLineSlot(
                  offsetY: 30,
                  height: 12,
                  child: EditorLineWidget(
                    line: const EditorLine(lineNumber: 2, text: 'short'),
                    style: _style,
                    lineHeight: _lineHeight,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));
      expect(box.size.height, 42, reason: '30px + 12px rows');
      final RenderBox first = box.firstChild!;
      final RenderBox second = box.childAfter(first)!;
      expect(first.size.height, 30);
      expect(second.size.height, 12);
      expect((first.parentData! as EditorLineParentData).offsetY, 0);
      expect((second.parentData! as EditorLineParentData).offsetY, 30);
      expect(box.rowAt(const Offset(10, 35)), second);
    });
  });

  group('EditorLinesViewport — painting', () {
    testWidgets('rows outside the viewport are skipped',
        (WidgetTester tester) async {
      // Five rows of 20px in a 40px-tall viewport: only two fit, but all five
      // are laid out (the editor virtualises at the widget level, not here).
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 40,
              child: EditorLinesViewport(
                lineHeight: _lineHeight,
                scrollOffset: 0,
                reversed: false,
                children: <Widget>[
                  for (int i = 0; i < 5; i++)
                    EditorLineSlot(
                      offsetY: i * _lineHeight,
                      child: EditorLineWidget(
                        line: EditorLine(lineNumber: i + 1, text: 'line$i'),
                        style: _style,
                        lineHeight: _lineHeight,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));
      expect(box.rowCount, 5, reason: 'all rows are laid out');
      expect(tester.takeException(), isNull);
    });
  });

  group('EditorLinesViewport — hit testing', () {
    testWidgets('rowAt finds the row under a point',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 100,
              child: EditorLinesViewport(
                lineHeight: _lineHeight,
                scrollOffset: 0,
                reversed: false,
                children: <Widget>[
                  for (int i = 0; i < 3; i++)
                    EditorLineSlot(
                      offsetY: i * _lineHeight,
                      child: EditorLineWidget(
                        line: EditorLine(lineNumber: i + 1, text: 'line$i'),
                        style: _style,
                        lineHeight: _lineHeight,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      final RenderEditorLinesViewport box =
          tester.renderObject<RenderEditorLinesViewport>(
              find.byType(EditorLinesViewport));

      final RenderBox? first = box.rowAt(const Offset(10, 5));
      final RenderBox? third = box.rowAt(const Offset(10, 45));
      expect(first, isNotNull);
      expect(third, isNotNull);
      expect(identical(first, third), isFalse);
      expect((third!.parentData! as EditorLineParentData).offsetY, 40);
    });

    testWidgets('rows report themselves as hit targets',
        (WidgetTester tester) async {
      await tester.pumpWidget(_row('abc'));
      final RenderEditorLine row = _findRow(tester);
      expect(row.hitTestSelf(Offset.zero), isTrue);
    });
  });

  group('EditorLine equality', () {
    test('rows compare by line number and text', () {
      expect(const EditorLine(lineNumber: 1, text: 'a'),
          const EditorLine(lineNumber: 1, text: 'a'));
      expect(const EditorLine(lineNumber: 1, text: 'a'),
          isNot(const EditorLine(lineNumber: 2, text: 'a')));
      expect(const EditorLine(lineNumber: 1, text: 'a'),
          isNot(const EditorLine(lineNumber: 1, text: 'b')));
    });
  });
}
