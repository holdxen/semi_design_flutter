// `mouseWheelZoom` over the minimap strip (MON-F-59, wave187): the strip is a
// viewpart-level sibling of `MonacoEditorView`, so the view's zoom claim never
// sees a wheel that lands there — before wave187 a Ctrl+wheel over the strip
// scrolled instead of zooming.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `src/vs/editor/browser/controller/mouseHandler.ts:149-188` —
//     `_setupMouseWheelZoomListener` registers ONE `mousewheel` listener on
//     `viewHelper.viewDomNode` with `{capture: true, passive: false}` (`:188`);
//     `:152` gates it on `EditorOption.mouseWheelZoom`; `:159-165` claims the
//     event (`preventDefault`/`stopPropagation`, `:164-165`/`:183-184`) and
//     `:168-184` accumulates the deltas of one gesture (50 ms window,
//     `:171-175`) into the zoom level. The gesture locals
//     (`prevMouseWheelTime`, `gestureAccumulatedDelta`) are a **single**
//     closure for every region of the editor;
//   * the minimap node has no wheel listener of its own (no `wheel` match
//     anywhere in `minimap.ts`) and is a descendant of that same view node
//     (`view.ts:290,292`), so a wheel over the strip reaches the zoom
//     listener exactly like a wheel over the content.
//
// The port hands each region its own `Listener` (wave186 added the strip's),
// so the strip must forward the zoom half too — through the accumulator it
// shares with the view and the gutter (`EditorWheelZoomGesture`), because the
// gesture state upstream keeps in one closure cannot live inside a widget the
// strip's signal never enters.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

/// The `EditorMinimap` subtree — the strip's hit box.
Finder get _strip => find.byType(EditorMinimap);

Widget _host(Widget child, {double width = 500, double height = 240}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

String _lines(int count) =>
    List<String>.generate(count, (int i) => 'line $i').join('\n');

MonacoEditorOptions _options({
  bool alwaysConsumeMouseWheel = true,
  bool scrollBeyondLastLine = true,
  bool mouseWheelZoom = false,
}) => MonacoEditorOptions(
  fontSize: 14,
  lineHeight: 20,
  scrollBeyondLastLine: scrollBeyondLastLine,
  mouseWheelZoom: mouseWheelZoom,
  extraOptions: <String, Object?>{
    'scrollbar': <String, Object?>{
      'alwaysConsumeMouseWheel': alwaysConsumeMouseWheel,
    },
  },
);

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String? text,
  MonacoEditorOptions? options,
  double width = 500,
  double height = 240,
  EditorScrollState? scrollState,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text ?? _lines(300),
    options: options ?? _options(),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(controller: controller, scrollState: scrollState),
      width: width,
      height: height,
    ),
  );
  await tester.pump();
  return controller;
}

/// Sends one wheel notch at [position] and returns the new scroll offset.
Future<double> _wheelAt(
  WidgetTester tester,
  EditorScrollState scroll,
  Offset position, {
  Offset delta = const Offset(0, 60),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
  return scroll.scrollTop;
}

/// One Ctrl+wheel notch at [position] with the pointer already hovering there.
Future<void> _ctrlWheelAt(
  WidgetTester tester,
  Offset position, {
  Offset delta = const Offset(0, -120),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('mouseWheelZoom over the minimap strip', () {
    testWidgets('a Ctrl+wheel zooms instead of scrolling when it is on', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(mouseWheelZoom: true),
      );
      final Rect strip = tester.getRect(_strip);

      // Start mid-scroll so "did not scroll" is observable in both directions.
      scroll.setScrollPosition(top: 120);
      await tester.pump();
      expect(scroll.scrollTop, 120);

      await _ctrlWheelAt(tester, strip.center);

      expect(
        controller.options.zoomLevel,
        greaterThan(0),
        reason:
            'upstream zooms from the same view node the strip belongs to '
            '(`mouseHandler.ts:149-188`, gated on `mouseWheelZoom` at `:152`)',
      );
      expect(
        scroll.scrollTop,
        120,
        reason:
            'the zoom gesture must not scroll as well (upstream '
            '`preventDefault`/`stopPropagation`, `mouseHandler.ts:164-165,183-184`)',
      );
    });

    testWidgets('the same Ctrl+wheel over the content still zooms', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(mouseWheelZoom: true),
      );
      final Rect view = tester.getRect(find.byType(MonacoEditorView));
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      await _ctrlWheelAt(tester, view.center);

      expect(controller.options.zoomLevel, greaterThan(0));
      expect(scroll.scrollTop, 120, reason: 'zooming never scrolls');
    });

    testWidgets('with the option off (default) the strip wheel still scrolls', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
      );
      final Rect strip = tester.getRect(_strip);
      expect(controller.options.mouseWheelZoom, isFalse);

      // The wave186 pin: one notch over the strip scrolls 60 px.
      expect(await _wheelAt(tester, scroll, strip.center), closeTo(60, 0.01));

      // ... and a Ctrl+wheel does not zoom when the option is off; it scrolls
      // exactly like any other wheel (`mouseHandler.ts:152` returns early).
      await _ctrlWheelAt(tester, strip.center, delta: const Offset(0, 60));
      expect(scroll.scrollTop, 120);
      expect(controller.options.zoomLevel, 0);
    });

    testWidgets('the gesture accumulator is shared by strip and content', (
      WidgetTester tester,
    ) async {
      // Upstream accumulates one gesture in a single closure
      // (`mouseHandler.ts:147,168-184`), so deltas that start over the strip
      // and continue over the content add up in the same accumulator.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(mouseWheelZoom: true),
      );
      final Rect strip = tester.getRect(_strip);
      final Rect view = tester.getRect(find.byType(MonacoEditorView));

      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      pointer.hover(strip.center);
      for (int i = 0; i < 3; i++) {
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
      }
      await tester.pump();
      expect(
        controller.options.zoomLevel,
        0,
        reason: '3 x 10 px is below the 40 px step threshold',
      );

      pointer.hover(view.center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -10)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        controller.options.zoomLevel,
        1,
        reason:
            'one gesture: strip 30 px + content 10 px = 40 px = one zoom step',
      );
    });

    testWidgets(
      'a zoom gesture is consumed even when alwaysConsumeMouseWheel is false',
      (WidgetTester tester) async {
        // Inside a `ListView`, with an editor that cannot scroll: the scroll
        // half would leave the wheel to the page (`scrollableElement.ts:
        // 572-577`), but the zoom claim runs first and consumes it.
        final ScrollController page = ScrollController();
        addTearDown(page.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'one\ntwo',
          options: _options(
            alwaysConsumeMouseWheel: false,
            scrollBeyondLastLine: false,
            mouseWheelZoom: true,
          ),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: MediaQuery(
                data: const MediaQueryData(),
                child: ListView(
                  controller: page,
                  children: <Widget>[
                    SizedBox(
                      height: 100,
                      child: SemiCodeEditor(
                        controller: controller,
                        scrollState: scroll,
                      ),
                    ),
                    const SizedBox(height: 2000),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(EditorMinimap), findsOneWidget);
        expect(scroll.canScrollVertically, isFalse);

        await _ctrlWheelAt(tester, tester.getRect(_strip).center);

        expect(
          controller.options.zoomLevel,
          greaterThan(0),
          reason: 'the zoom half runs before the scroll gates',
        );
        expect(page.offset, 0, reason: 'the zoom claim consumes the wheel');
      },
    );
  });
}
