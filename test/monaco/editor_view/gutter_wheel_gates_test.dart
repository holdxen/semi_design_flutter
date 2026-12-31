// `EditorLineNumberGutter`'s wheel gates + `mouseWheelZoom` over the gutter
// (MON-F-59, wave187).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * the gutter has **no wheel listener of its own**: everything goes through
//     the one listener the scrollable element attaches to the whole view node
//     — `editorScrollbar.ts:45` `listenOnDomNode: viewDomNode.domNode`,
//     `:58-63` feeding it `handleMouseWheel`, `alwaysConsumeMouseWheel`,
//     `mouseWheelScrollSensitivity`, `fastScrollSensitivity` and
//     `scrollPredominantAxis`, applied in `scrollableElement.ts:487-488` and
//     `:572-577` (`consumeMouseWheel = didScroll || alwaysConsumeMouseWheel`);
//   * the zoom half comes from `mouseHandler.ts:149-188`: a second listener on
//     that same node (`:188`, `{capture: true}`), gated on
//     `EditorOption.mouseWheelZoom` (`:152`), which is independent of the
//     scroll listener's `handleMouseWheel` gate;
//
// so all four regions — content, gutter, minimap strip, scrollbar bar — behave
// uniformly. The port distributes wheel listeners per region (the gutter is a
// sibling of `MonacoEditorView`), and before wave187 `EditorLineNumberGutter`
// registered `registerWheelScroll` unconditionally: it ignored
// `handleMouseWheel` / `alwaysConsumeMouseWheel` and had no zoom claim at all.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

/// The line-number gutter's hit box.
Finder get _gutter => find.byType(EditorLineNumberGutter);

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
  double? sensitivity,
  bool handleMouseWheel = true,
  bool alwaysConsumeMouseWheel = true,
  bool scrollBeyondLastLine = true,
  bool mouseWheelZoom = false,
  bool scrollPredominantAxis = true,
}) => MonacoEditorOptions(
  fontSize: 14,
  lineHeight: 20,
  scrollBeyondLastLine: scrollBeyondLastLine,
  mouseWheelScrollSensitivity: sensitivity ?? 1,
  mouseWheelZoom: mouseWheelZoom,
  scrollPredominantAxis: scrollPredominantAxis,
  extraOptions: <String, Object?>{
    'scrollbar': <String, Object?>{
      'handleMouseWheel': handleMouseWheel,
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

  group('wheel over the line-number gutter', () {
    testWidgets('editor.scrollbar.handleMouseWheel: false leaves it alone', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(handleMouseWheel: false),
      );
      final Rect gutter = tester.getRect(_gutter);
      final Rect view = tester.getRect(find.byType(MonacoEditorView));
      expect(gutter.width, greaterThan(0));

      expect(
        await _wheelAt(tester, scroll, gutter.center),
        0,
        reason:
            'the gate is the editor-wide `editor.scrollbar.handleMouseWheel` '
            '(`editorScrollbar.ts:58`), which upstream applies to the one '
            'view-node listener the gutter wheel also reaches',
      );
      expect(
        await _wheelAt(tester, scroll, view.center),
        0,
        reason: 'the content obeys the same gate',
      );
    });

    testWidgets(
      'alwaysConsumeMouseWheel: false lets the page take the gutter wheel',
      (WidgetTester tester) async {
        final ScrollController page = ScrollController();
        addTearDown(page.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'one\ntwo',
          options: _options(
            alwaysConsumeMouseWheel: false,
            scrollBeyondLastLine: false,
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
        expect(scroll.canScrollVertically, isFalse);
        final Rect gutter = tester.getRect(_gutter);

        await _wheelAt(tester, scroll, gutter.center);

        expect(
          page.offset,
          greaterThan(0),
          reason:
              '`consumeMouseWheel = didScroll` (`scrollableElement.ts: '
              '572-577`): a wheel that changes nothing is not claimed',
        );
      },
    );

    testWidgets(
      'alwaysConsumeMouseWheel default: the editor claims the gutter wheel',
      (WidgetTester tester) async {
        final ScrollController page = ScrollController();
        addTearDown(page.dispose);
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        final MonacoEditorController controller = MonacoEditorController(
          text: 'one\ntwo',
          options: _options(scrollBeyondLastLine: false),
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
        expect(scroll.canScrollVertically, isFalse);
        final Rect gutter = tester.getRect(_gutter);

        await _wheelAt(tester, scroll, gutter.center);

        expect(page.offset, 0);
      },
    );

    testWidgets('honours editor.scrollbar.mouseWheelScrollSensitivity', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(sensitivity: 2),
      );
      final Rect gutter = tester.getRect(_gutter);

      final double after = await _wheelAt(
        tester,
        scroll,
        gutter.center,
        delta: const Offset(0, 60),
      );
      expect(after, closeTo(120, 0.01));
    });

    testWidgets('honours editor.scrollbar.scrollPredominantAxis', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(
        tester,
        text: '${'x' * 400}\nsecond line',
        scrollState: scroll,
        options: _options(),
      );
      final Rect gutter = tester.getRect(_gutter);
      expect(scroll.maxScrollLeft, greaterThan(0));

      // A horizontal-dominant notch: the vertical component is dropped
      // (`scrollableElement.ts` predominant-axis rule, applied at `:487-488`).
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(gutter.center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(100, 30)));
      await tester.pump();

      expect(scroll.scrollLeft, greaterThan(0), reason: 'dx survives');
      expect(scroll.scrollTop, 0, reason: 'dy is dropped');
    });
  });

  group('mouseWheelZoom over the gutter', () {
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
      final Rect gutter = tester.getRect(_gutter);
      scroll.setScrollPosition(top: 120);
      await tester.pump();
      expect(scroll.scrollTop, 120);

      await _ctrlWheelAt(tester, gutter.center);

      expect(
        controller.options.zoomLevel,
        greaterThan(0),
        reason:
            'upstream zooms from the same view node the gutter belongs to '
            '(`mouseHandler.ts:149-188`)',
      );
      expect(scroll.scrollTop, 120, reason: 'zooming never scrolls');
    });

    testWidgets('the zoom half is not gated by handleMouseWheel', (
      WidgetTester tester,
    ) async {
      // `handleMouseWheel` belongs to the scrollable element's listener
      // (`editorScrollbar.ts:58`); the zoom listener is a separate capture
      // listener on the same node (`mouseHandler.ts:188`), so it still runs.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(handleMouseWheel: false, mouseWheelZoom: true),
      );
      final Rect gutter = tester.getRect(_gutter);
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      await _ctrlWheelAt(tester, gutter.center);

      expect(controller.options.zoomLevel, greaterThan(0));
      expect(scroll.scrollTop, 120, reason: 'the scroll half is gated off');
    });

    testWidgets('with the option off (default) the gutter wheel scrolls', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pumpEditor(
        tester,
        scrollState: scroll,
      );
      final Rect gutter = tester.getRect(_gutter);
      expect(controller.options.mouseWheelZoom, isFalse);

      expect(await _wheelAt(tester, scroll, gutter.center), closeTo(60, 0.01));
      await _ctrlWheelAt(tester, gutter.center, delta: const Offset(0, 60));
      expect(scroll.scrollTop, 120);
      expect(controller.options.zoomLevel, 0);
    });
  });
}
