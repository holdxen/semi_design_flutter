// Middle-button drag scrolling (`contrib/middleScroll/browser/middleScrollController.ts`).
//
// Thresholds, per-frame speed, direction, option gating, release/keydown
// termination, lingering-session handling and suppression of the middle
// button's default behavior (column selection / native paste) are all covered
// here. Upstream is the source of truth:
//   * `Point.withThreshold(5)` on `mousePos - initialPos`;
//   * `scrollDelta = mouseDelta * frameDurationMs / 32` per animation frame;
//   * `data-scroll-direction` = `n`/`s` + `w`/`e`;
//   * mouse up only clears the session when `didScroll`;
//   * any keydown clears the session;
//   * `scrollOnMiddleClick` gates the whole contribution.
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/middle_scroll.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

const EditorLineMetrics _metrics = EditorLineMetrics(
  fontSize: 14,
  lineHeight: 20,
  charWidth: 8,
  letterSpacing: 0,
);

String _document(int lines, {String firstLine = 'line 1'}) {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    sb.write(i == 1 ? firstLine : 'line $i');
    if (i < lines) sb.write('\n');
  }
  return sb.toString();
}

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 400, height: 200, child: child),
    ),
  ),
);

class _Harness {
  _Harness({bool scrollOnMiddleClick = true, String text = 'placeholder'})
    : controller = MonacoEditorController(
        text: text,
        options: MonacoEditorOptions(
          extraOptions: <String, Object?>{
            'scrollOnMiddleClick': scrollOnMiddleClick,
          },
        ),
      ) {
    scroll = EditorScrollState();
  }

  final MonacoEditorController controller;
  late final EditorScrollState scroll;
  final List<String> directions = <String>[];

  Widget get widget => _host(
    MonacoEditorView(
      document: controller.model,
      controller: controller,
      metrics: _metrics,
      textStyle: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
      colors: EditorLayerPalettes.light,
      scrollState: scroll,
      onMiddleScrollDirectionChanged: directions.add,
    ),
  );

  void dispose() {
    controller.dispose();
    scroll.dispose();
  }
}

const ValueKey<String> _dotKey = ValueKey<String>('middle-scroll-dot');

Offset _centerOfEditor(WidgetTester tester) {
  final Rect editor = tester.getRect(find.byType(MonacoEditorView));
  return editor.topLeft + const Offset(120, 100);
}

void main() {
  group('pure helpers', () {
    test('threshold swallows the first 5px on each axis independently', () {
      const Offset initial = Offset(100, 100);
      expect(middleScrollDelta(const Offset(104, 104), initial), Offset.zero);
      expect(middleScrollDelta(const Offset(105, 95), initial), Offset.zero);
      expect(
        middleScrollDelta(const Offset(106, 100), initial),
        const Offset(1, 0),
      );
      expect(
        middleScrollDelta(const Offset(100, 107), initial),
        const Offset(0, 2),
      );
      expect(
        middleScrollDelta(const Offset(94, 96), initial),
        const Offset(-1, 0),
      );
      expect(
        middleScrollDelta(const Offset(130, 70), initial),
        const Offset(25, -25),
      );
    });

    test('frame delta scales by frameMs / 32', () {
      expect(
        middleScrollFrameDelta(
          const Offset(20, 10),
          const Duration(milliseconds: 16),
        ),
        const Offset(10, 5),
      );
      expect(
        middleScrollFrameDelta(
          const Offset(20, 10),
          const Duration(milliseconds: 32),
        ),
        const Offset(20, 10),
      );
      expect(
        middleScrollFrameDelta(
          const Offset(20, 10),
          const Duration(milliseconds: 64),
        ),
        const Offset(40, 20),
      );
      expect(
        middleScrollFrameDelta(const Offset(20, 10), Duration.zero),
        Offset.zero,
      );
    });

    test('direction uses n/s then w/e, like data-scroll-direction', () {
      expect(middleScrollDirection(Offset.zero), '');
      expect(middleScrollDirection(const Offset(0, -3)), 'n');
      expect(middleScrollDirection(const Offset(0, 3)), 's');
      expect(middleScrollDirection(const Offset(-3, 0)), 'w');
      expect(middleScrollDirection(const Offset(3, 0)), 'e');
      expect(middleScrollDirection(const Offset(3, 3)), 'se');
      expect(middleScrollDirection(const Offset(-3, -3)), 'nw');
      expect(middleScrollDirection(const Offset(3, -3)), 'ne');
      expect(middleScrollDirection(const Offset(-3, 3)), 'sw');
    });

    test('option gate only accepts the boolean true', () {
      expect(middleScrollEnabled(true), isTrue);
      expect(middleScrollEnabled(false), isFalse);
      expect(middleScrollEnabled(null), isFalse);
      expect(middleScrollEnabled('true'), isFalse);
    });

    test('session tracks thresholded delta and direction', () {
      final MiddleScrollSession session = MiddleScrollSession(
        pointer: 7,
        initialPosition: const Offset(10, 10),
      );
      expect(session.deltaAfterThreshold, Offset.zero);
      expect(session.direction, '');
      session.mousePosition = const Offset(13, 13);
      expect(session.deltaAfterThreshold, Offset.zero);
      expect(session.direction, '');
      session.mousePosition = const Offset(25, 30);
      expect(session.deltaAfterThreshold, const Offset(10, 15));
      expect(session.direction, 'se');
      expect(session.pointerDown, isTrue);
      expect(session.didScroll, isFalse);
    });
  });

  group('widget behavior', () {
    testWidgets('middle press scrolls per frame and release ends the session', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      expect(find.byKey(_dotKey), findsOneWidget);
      expect(h.scroll.scrollTop, 0);

      // Move 25px down: 5px are thresholded -> 20px delta.
      await gesture.moveTo(start + const Offset(0, 25));
      await tester.pump();
      // First tick uses the nominal 16ms frame: 20 * 16/32 = 10.
      expect(h.scroll.scrollTop, closeTo(10, 0.01));
      expect(h.directions, contains('s'));

      await tester.pump(const Duration(milliseconds: 16));
      // Each 16ms frame adds another 20 * 16/32 = 10.
      expect(h.scroll.scrollTop, closeTo(20, 0.01));
      await tester.pump(const Duration(milliseconds: 16));
      expect(h.scroll.scrollTop, closeTo(30, 0.01));

      await gesture.up();
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);
      expect(h.directions.last, '');
      final double afterRelease = h.scroll.scrollTop;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        h.scroll.scrollTop,
        afterRelease,
        reason: 'release must stop per-frame scrolling',
      );
    });

    testWidgets('disabled option leaves middle drag to column selection', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(
        scrollOnMiddleClick: false,
        text: _document(500),
      );
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);
      await gesture.moveTo(start + const Offset(0, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      expect(h.scroll.scrollTop, 0, reason: 'scrollOnMiddleClick is off');
      expect(h.scroll.scrollLeft, 0);
      expect(find.byKey(_dotKey), findsNothing);
      // Upstream falls back to column selection when the option is off.
      expect(h.controller.selections.length, greaterThan(1));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('movement inside the 5px dead zone does not scroll', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(start + const Offset(0, 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(h.scroll.scrollTop, 0);
      expect(h.directions, isEmpty);
      expect(find.byKey(_dotKey), findsOneWidget);

      // Past the threshold: a 10px movement yields a 5px delta.
      await gesture.moveTo(start + const Offset(0, 10));
      await tester.pump();
      expect(h.scroll.scrollTop, closeTo(2.5, 0.01));
      expect(h.directions.last, 's');
      await gesture.up();
      await tester.pump();
    });

    testWidgets('scrolls both axes and reports a combined direction', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500, firstLine: 'x' * 300));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(start + const Offset(25, 25));
      await tester.pump();
      expect(h.directions.last, 'se');
      expect(h.scroll.scrollTop, closeTo(10, 0.01));
      expect(h.scroll.scrollLeft, closeTo(10, 0.01));

      await tester.pump(const Duration(milliseconds: 16));
      expect(h.scroll.scrollTop, closeTo(20, 0.01));
      expect(h.scroll.scrollLeft, closeTo(20, 0.01));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('moving up scrolls up and reports north', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();
      h.scroll.setScrollPosition(top: 1000);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(start + const Offset(0, -25));
      await tester.pump();
      expect(h.directions.last, 'n');
      expect(h.scroll.scrollTop, closeTo(990, 0.01));
      await tester.pump(const Duration(milliseconds: 16));
      expect(h.scroll.scrollTop, closeTo(980, 0.01));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('keydown ends the session and stops scrolling', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(start + const Offset(0, 25));
      await tester.pump();
      expect(find.byKey(_dotKey), findsOneWidget);
      expect(h.scroll.scrollTop, greaterThan(0));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);
      expect(h.directions.last, '');
      final double afterKey = h.scroll.scrollTop;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        h.scroll.scrollTop,
        afterKey,
        reason: 'the keydown cancelled the middle-scroll session',
      );
      await gesture.up();
      await tester.pump();
    });

    testWidgets(
      'release without scrolling keeps the session until the next press',
      (WidgetTester tester) async {
        final _Harness h = _Harness(text: _document(500));
        addTearDown(h.dispose);
        await tester.pumpWidget(h.widget);
        await tester.pump();

        final Offset start = _centerOfEditor(tester);
        final TestGesture gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(h.scroll.scrollTop, 0);
        // Upstream only clears the session on mouseup when it scrolled.
        expect(find.byKey(_dotKey), findsOneWidget);

        // The next press clears the lingering session and is still handled
        // normally (a left click moves the caret).
        await tester.tapAt(start + const Offset(150, 0));
        await tester.pump();
        expect(find.byKey(_dotKey), findsNothing);
        expect(
          h.controller.primarySelection.getPosition().lineNumber,
          greaterThan(1),
        );
      },
    );

    testWidgets(
      'middle drag does not paste or move the selection when scrolling is on',
      (WidgetTester tester) async {
        final _Harness h = _Harness(
          text: 'abc\ndef\nghi\njkl\nmno\npqr\nstu\nvwx\nyz',
        );
        addTearDown(h.dispose);
        await tester.pumpWidget(h.widget);
        await tester.pump();
        final String before = h.controller.model.getValue();
        final Position caretBefore = h.controller.primarySelection
            .getPosition();

        final Offset start = _centerOfEditor(tester);
        final TestGesture gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await tester.pump();
        await gesture.moveTo(start + const Offset(0, 25));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        // Flutter has no native middle-button paste (upstream suppresses the
        // browser's `auxclick`/paste path with preventDefault/stopPropagation).
        // Consuming the press before any text-input handling is the equivalent
        // guarantee: no content and no selection change.
        expect(h.controller.model.getValue(), before);
        expect(h.controller.primarySelection.getPosition(), caretBefore);
        expect(h.directions, contains('s'));
      },
    );

    testWidgets('turning the option off ends an active session', (
      WidgetTester tester,
    ) async {
      final _Harness h = _Harness(text: _document(500));
      addTearDown(h.dispose);
      await tester.pumpWidget(h.widget);
      await tester.pump();

      final Offset start = _centerOfEditor(tester);
      final TestGesture gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(start + const Offset(0, 25));
      await tester.pump();
      expect(find.byKey(_dotKey), findsOneWidget);

      h.controller.options = h.controller.options.copyWith(
        extraOptions: <String, Object?>{
          ...h.controller.options.extraOptions,
          'scrollOnMiddleClick': false,
        },
      );
      await tester.pump();
      expect(find.byKey(_dotKey), findsNothing);
      final double before = h.scroll.scrollTop;
      await tester.pump(const Duration(milliseconds: 16));
      expect(h.scroll.scrollTop, before);
      await gesture.up();
      await tester.pump();
    });

    testWidgets(
      'primary-button presses still reach the editor while scrolling is enabled',
      (WidgetTester tester) async {
        final _Harness h = _Harness(text: _document(10));
        addTearDown(h.dispose);
        await tester.pumpWidget(h.widget);
        await tester.pump();
        final Offset start = _centerOfEditor(tester);
        // A plain primary click is untouched by the middle-scroll contribution.
        await tester.tapAt(start);
        await tester.pump();
        expect(h.scroll.scrollTop, 0);
        expect(h.controller.primarySelection.getPosition().lineNumber, 6);
      },
    );

    testWidgets(
      'SemiCodeEditor (real editable editor) middle-drags the shared scroll state',
      (WidgetTester tester) async {
        final MonacoEditorController controller = MonacoEditorController(
          text: _document(500),
          options: MonacoEditorOptions(
            extraOptions: <String, Object?>{'scrollOnMiddleClick': true},
          ),
        );
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(controller.dispose);
        addTearDown(scroll.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                width: 640,
                height: 300,
                child: SemiCodeEditor(
                  controller: controller,
                  theme: SemiCodeTheme.vsDark,
                  scrollState: scroll,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final Rect editor = tester.getRect(find.byType(MonacoEditorView));
        final Offset start = editor.center;
        final TestGesture gesture = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
          buttons: kMiddleMouseButton,
        );
        await tester.pump();
        await gesture.moveTo(start + const Offset(0, 25));
        await tester.pump();
        expect(scroll.scrollTop, greaterThan(0));
        await gesture.up();
        await tester.pump();
      },
    );
  });
}
