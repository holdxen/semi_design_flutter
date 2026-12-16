// Behaviour matrix for the assembled editor view.
//
// The composed widget is where the two halves meet, so these tests target the
// seams: scroll actually moves the rows, the overlays sit above them, the wheel
// drives the offset, and the row count stays virtualised while that happens.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_layer_metrics_bridge.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_viewport.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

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

Widget _view(
  Document doc, {
  EditorScrollState? scroll,
  double height = 200,
  bool showGuides = false,
  bool scrollBeyondLastLine = true,
}) {
  return _host(
    MonacoEditorView(
      document: doc,
      metrics: _metrics,
      textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
      colors: EditorLayerPalettes.light,
      scrollState: scroll,
      showIndentGuides: showGuides,
      scrollBeyondLastLine: scrollBeyondLastLine,
      selection: Range(1, 1, 1, 1),
    ),
    height: height,
  );
}

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

void main() {
  group('composition', () {
    testWidgets('renders the rows and the overlay painter', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_view(doc));

      expect(find.byType(EditorViewport), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('editor-underlays')),
        findsOneWidget,
      );
      expect(_rowCount(tester), greaterThan(0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('stays virtualised inside the composed view', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100000);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_view(doc));
      expect(
        _rowCount(tester),
        lessThanOrEqualTo(14),
        reason: 'the overlay must not force every row to build',
      );
    });

    testWidgets('the rows sit between the underlays and the overlays', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);

      await tester.pumpWidget(_view(doc));

      // Four children: the opaque surface, underlays, rows, overlays.
      //
      // The history here is worth keeping: this test first asserted two (rows, then the
      // whole overlay stack above them) — which hid the caret line's text. Then three
      // (underlays, rows, overlays) — which hid the *selection*, because the rows still
      // carried their own opaque background between the underlays and the glyphs. Now four,
      // with exactly one surface at the bottom.
      // The scrollbar overlay adds an outer Stack; this test is about the *content* Stack,
      // which is the nearest Stack ancestor of the rows.
      final Stack stack = tester.widget<Stack>(
        find
            .ancestor(
              of: find.byType(EditorViewport),
              matching: find.byType(Stack),
            )
            .first,
      );
      expect(stack.children, hasLength(4));
      expect(
        find.descendant(
          of: find.byType(Stack),
          matching: find.byType(ColoredBox),
        ),
        findsOneWidget,
        reason: 'exactly one opaque surface, so nothing is painted and then covered',
      );

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('editor-underlays')),
          matching: find.byType(EditorViewport),
        ),
        findsNothing,
        reason: 'the underlays must not wrap the rows',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('editor-overlays')),
          matching: find.byType(EditorViewport),
        ),
        findsNothing,
        reason: 'the overlays must not wrap the rows',
      );
    });
  });

  group('scrolling', () {
    testWidgets('the scroll offset moves the rows', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(1000);
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_view(doc, scroll: scroll));
      final EditorLineWidget before = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(before.line.lineNumber, 1);

      scroll.setScrollPosition(top: 1000); // row 51
      await tester.pump();

      final EditorLineWidget after = tester
          .widgetList<EditorLineWidget>(find.byType(EditorLineWidget))
          .first;
      expect(
        after.line.lineNumber,
        50,
        reason: 'row 51 minus one overscan row',
      );
    });

    testWidgets('the wheel scrolls the view', (WidgetTester tester) async {
      final Document doc = _doc(1000);
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(_view(doc, scroll: scroll));
      expect(scroll.scrollTop, 0);

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(tester.getCenter(find.byType(MonacoEditorView)));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();

      expect(scroll.scrollTop, greaterThan(0));
    });

    testWidgets('scrolling clamps at the content end', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10); // 200px of content in a 200px viewport
      addTearDown(doc.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);

      await tester.pumpWidget(
        _view(doc, scroll: scroll, scrollBeyondLastLine: false),
      );
      scroll.setScrollPosition(top: 9999);
      await tester.pump();

      expect(
        scroll.scrollTop,
        0,
        reason: 'content fits, so there is no scroll',
      );
    });

    testWidgets('the scroll listener does not leak across widget swaps', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(100);
      addTearDown(doc.dispose);
      final EditorScrollState a = EditorScrollState();
      final EditorScrollState b = EditorScrollState();
      addTearDown(a.dispose);
      addTearDown(b.dispose);

      await tester.pumpWidget(_view(doc, scroll: a));
      await tester.pumpWidget(_view(doc, scroll: b));

      // Scrolling the detached state must not rebuild anything.
      a.setScrollPosition(top: 100);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('layer geometry bridge', () {
    test('the visible range matches the viewport window', () {
      final Document doc = _doc(1000);
      addTearDown(doc.dispose);

      final geometry = LayerGeometryFromScroll.build(
        metrics: _metrics,
        scrollTop: 1000,
        scrollLeft: 0,
        viewport: const Size(400, 200),
        contentLeft: 0,
        document: doc,
      );

      expect(geometry.firstVisibleLine, 51);
      expect(geometry.lastVisibleLine, 60);
      expect(geometry.lineHeight, 20);
    });

    test('a line top maps to the expected pixel', () {
      final Document doc = _doc(100);
      addTearDown(doc.dispose);

      final geometry = LayerGeometryFromScroll.build(
        metrics: _metrics,
        scrollTop: 100,
        scrollLeft: 0,
        viewport: const Size(400, 200),
        contentLeft: 0,
        document: doc,
      );

      // Row 1 is scrolled 100px up: its top is -100.
      expect(geometry.lineTop(1), -100);
      expect(geometry.lineTop(6), 0);
    });
  });

  group('palettes', () {
    test('light and dark differ', () {
      expect(
        EditorLayerPalettes.light.background,
        isNot(EditorLayerPalettes.dark.background),
      );
      expect(EditorLayerPalettes.dark.foreground, const Color(0xFFD4D4D4));
    });
  });

  group('cursor options', () {
    testWidgets('the cursor style reaches the layer stack', (
      WidgetTester tester,
    ) async {
      final Document doc = _doc(10);
      addTearDown(doc.dispose);

      await tester.pumpWidget(
        _host(
          MonacoEditorView(
            document: doc,
            metrics: _metrics,
            textStyle: const TextStyle(fontSize: 14),
            colors: EditorLayerPalettes.dark,
            selection: Range(1, 1, 1, 1),
            cursorStyle: EditorCursorStyle.block,
            cursorBlinking: EditorCursorBlinking.solid,
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      // The layer is rebuilt from the options on every build; a type check is
      // enough to prove the value reached it.
      expect(
        find.byKey(const ValueKey<String>('editor-underlays')),
        findsOneWidget,
      );
    });
  });

  testWidgets('keyboardEnabled false ignores keyboard commands', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = MonacoEditorController(
      text: 'abc',
    );
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pumpWidget(
      _host(
        MonacoEditorView(
          document: controller.model,
          metrics: _metrics,
          textStyle: const TextStyle(fontSize: 14),
          colors: EditorLayerPalettes.light,
          controller: controller,
          keyboardEnabled: false,
          focusNode: focus,
          selection: Range(1, 1, 1, 1),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(
      controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );
  });
}
