// Behaviour matrix for virtualisation.
//
// The whole point of this layer: a 100k-line document must put roughly a dozen
// rows in the widget tree, and scrolling must build the newly visible ones while
// dropping the rest. These tests assert the counts, not just "it renders".
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_row_window.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart'
    show SyntaxSpan;
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/model_types.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

/// Builds a document of [lines] numbered lines.
Document _doc(int lines) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write('line $i');
    if (i < lines) sb.write('\n');
  }
  return Document.create(sb.toString());
}

Widget _host(Widget child, {double width = 400, double height = 200}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: height, child: child),
    ),
  );
}

Widget _viewport(
  Document doc, {
  double scrollTop = 0,
  double height = 200,
  int overscan = 2,
}) {
  return _host(
    EditorViewport(
      document: doc,
      metrics: _metrics,
      textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
      scrollOffset: Offset(0, scrollTop),
      overscanRows: overscan,
    ),
    height: height,
  );
}

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

EditorRowWindow _windowOf(WidgetTester tester) {
  final State<EditorViewport> state = tester.state<State<EditorViewport>>(
    find.byType(EditorViewport),
  );
  // ignore: avoid_dynamic_calls
  return (state as dynamic).debugWindow as EditorRowWindow;
}

void main() {
  testWidgets('visible whitespace markers use editorWhitespace.foreground', (
    WidgetTester tester,
  ) async {
    final Document doc = Document.create(' \tx');
    addTearDown(doc.dispose);
    await tester.pumpWidget(
      _host(
        EditorViewport(
          document: doc,
          metrics: _metrics,
          textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
          renderWhitespace: MonacoRenderWhitespace.all,
          whitespaceColor: const Color(0xFF123456),
        ),
      ),
    );

    final EditorLineWidget row = tester.widget<EditorLineWidget>(
      find.byType(EditorLineWidget).first,
    );
    expect(row.line.text, '·→··x');
    expect(
      row.line.spans
          .where((SyntaxSpan span) => span.foreground == 0xFF123456)
          .map(
            (SyntaxSpan span) => row.line.text.substring(span.start, span.end),
          )
          .join(),
      '·→··',
    );
  });

  group('window arithmetic', () {
    test('a 200px viewport at 20px rows shows 10 rows plus overscan', () {
      final EditorRowWindow w = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 100000,
        overscanRows: 2,
      );
      expect(w.firstVisible, 1);
      expect(w.lastVisible, 10);
      expect(w.firstBuilt, 1, reason: 'clamped at the document start');
      expect(w.lastBuilt, 12);
      expect(w.builtCount, 12);
    });

    test('overscan is symmetric away from the edges', () {
      final EditorRowWindow w = computeRowWindow(
        metrics: _metrics,
        scrollTop: 1000, // row 51
        viewportHeight: 200,
        totalLines: 100000,
        overscanRows: 2,
      );
      expect(w.firstVisible, 51);
      expect(w.lastVisible, 60);
      expect(w.firstBuilt, 49);
      expect(w.lastBuilt, 62);
      expect(w.builtCount, 14);
    });

    test('overscan clamps at the document end', () {
      final EditorRowWindow w = computeRowWindow(
        metrics: _metrics,
        scrollTop: 1900, // rows 96..100
        viewportHeight: 200,
        totalLines: 100,
        overscanRows: 5,
      );
      expect(w.lastBuilt, 100);
      expect(w.lastVisible, 100);
    });

    test('zero overscan builds exactly the visible band', () {
      final EditorRowWindow w = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 1000,
        overscanRows: 0,
      );
      expect(w.builtCount, w.visibleCount);
    });

    test('builtTop and builtBottom agree with the row height', () {
      final EditorRowWindow w = computeRowWindow(
        metrics: _metrics,
        scrollTop: 1000,
        viewportHeight: 200,
        totalLines: 100000,
        overscanRows: 2,
      );
      expect(w.builtTop, (w.firstBuilt - 1) * 20.0);
      expect(w.builtBottom, w.lastBuilt * 20.0);
    });
  });

  group('rebuild decision', () {
    test('an unchanged window needs no rebuild', () {
      final EditorRowWindow a = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 1000,
      );
      final EditorRowWindow b = computeRowWindow(
        metrics: _metrics,
        scrollTop: 1, // sub-row scroll
        viewportHeight: 200,
        totalLines: 1000,
      );

      expect(
        needsWindowRebuild(a, b),
        isFalse,
        reason: 'a 1px scroll must not touch the widget tree',
      );
    });

    test('scrolling past a row boundary needs a rebuild', () {
      final EditorRowWindow a = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 1000,
      );
      final EditorRowWindow b = computeRowWindow(
        metrics: _metrics,
        scrollTop: 20,
        viewportHeight: 200,
        totalLines: 1000,
      );

      expect(needsWindowRebuild(a, b), isTrue);
    });

    test('a line count change needs a rebuild', () {
      final EditorRowWindow a = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 1000,
      );
      final EditorRowWindow b = computeRowWindow(
        metrics: _metrics,
        scrollTop: 0,
        viewportHeight: 200,
        totalLines: 50000,
      );

      expect(needsWindowRebuild(a, b), isTrue);
    });
  });

  group('EditorViewport — materialisation', () {
    testWidgets('100k lines materialise only the window', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100000);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc));

      // 10 visible + 2 overscan at the top.
      expect(_rowCount(tester), 12);
      expect(_windowOf(tester).totalLines, 100000);
    });

    testWidgets('the first row is line 1, not an offset placeholder', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(1000);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc));

      final EditorLineWidget first = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(first.line.lineNumber, 1);
      expect(first.line.text, 'line 1');
    });

    testWidgets('scrolling builds the new band and drops the old', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100000);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc));
      expect(_rowCount(tester), 12);

      // Scroll to row 501 (10_000px / 20px + 1).
      await tester.pumpWidget(_viewport(doc, scrollTop: 10000));

      expect(
        _rowCount(tester),
        lessThanOrEqualTo(14),
        reason: 'the count stays bounded by the viewport, not the file',
      );
      final EditorRowWindow w = _windowOf(tester);
      expect(w.firstVisible, 501);
      expect(w.firstBuilt, 499);
    });

    testWidgets('a document edit that grows the file rebuilds', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(3);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc));
      expect(_windowOf(tester).totalLines, 3);

      // Insert a newline at the end of line 3: the document now has 4 lines.
      doc.applyEdits(<ValidAnnotatedEditOperation>[
        ValidAnnotatedEditOperation(
          null,
          Range(3, 7, 3, 7),
          '\nline 4',
          false,
          false,
          false,
        ),
      ]);
      await tester.pump();

      expect(doc.getLineCount(), 4);
      expect(_windowOf(tester).totalLines, 4);
      expect(_rowCount(tester), 4);
    });

    testWidgets('an empty document still builds one row', (
      WidgetTester tester,
    ) async {
      final Document doc = Document.create('');
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc));
      expect(_rowCount(tester), 1);
    });
  });

  group('EditorViewport — scrolling stays within bounds', () {
    testWidgets('scrolling past the end clamps to the last row', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(50);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_viewport(doc, scrollTop: 99999));

      final EditorRowWindow w = _windowOf(tester);
      expect(w.lastVisible, 50);
      expect(w.firstVisible, greaterThanOrEqualTo(1));
      expect(_rowCount(tester), lessThanOrEqualTo(50));
    });

    testWidgets('row offsets follow the fixed line height', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100);
      addTearDown(doc.dispose);

      // 1000px / 20px per row = row 51 is at the top.
      await tester.pumpWidget(_viewport(doc, scrollTop: 1000));

      final EditorLineWidget first = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(first.line.lineNumber, 49, reason: 'row 51 minus 2 overscan');
      expect(first.lineHeight, 20);
      // Row 49 sits at 48 * 20 = 960px in content space.
      expect(_metrics.rowTop(49), 960);
    });
  });
}
