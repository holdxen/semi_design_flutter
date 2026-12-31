// The mouse wheel scrolls the editor while the pointer is over the minimap
// strip (MON-F-59, wave186): the strip used to swallow the wheel because it
// has no `onPointerSignal` of its own and the view's wheel `Listener` is not
// on its hit path.
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `src/vs/editor/browser/viewParts/editorScrollbar/editorScrollbar.ts:
//     45` — `listenOnDomNode: viewDomNode.domNode`: the scrollable element
//     attaches **one** wheel listener to the whole editor view node, not to
//     the text area; `:58-63` feeds it `handleMouseWheel`,
//     `alwaysConsumeMouseWheel`, `mouseWheelScrollSensitivity`,
//     `fastScrollSensitivity` and `scrollPredominantAxis`;
//   * `src/vs/base/browser/ui/scrollbar/scrollableElement.ts:287,467,471`
//     — `_listenOnDomNode = options.listenOnDomNode || domNode`, a single
//     `mousewheel` listener on that node → `_onMouseWheel`; `:487-488`
//     multiplies the deltas by `mouseWheelScrollSensitivity` and `:573-577`
//     only consumes the event when it actually scrolled (or when
//     `alwaysConsumeMouseWheel` says so);
//   * the minimap node has **no** wheel listener of its own (no `wheel`
//     match anywhere in `minimap.ts`) and is a descendant of that same view
//     node (`view.ts:290` puts it in the overflow guard, `view.ts:292` puts
//     the guard in `this.domNode`), so a wheel over the strip bubbles into
//     the same handler as a wheel over the content — and so does a wheel over
//     the gutter (`mouseHandler.ts:188` also registers on `viewDomNode`).
//
// So every region of the editor scrolls: content, gutter, strip and bar.
// The port draws the strip as a viewpart-level sibling of
// `MonacoEditorView`, and a `Stack` stops hit-testing at the first child
// that is hit, so the view's own wheel `Listener` never sees a signal that
// lands on the strip. The strip therefore forwards it the way
// `EditorGutter` already does, through the same `registerWheelScroll` /
// `wheelWouldScroll` pair and the same `editor.scrollbar.*` gates the view
// applies.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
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
  double? sensitivity,
  bool handleMouseWheel = true,
  bool alwaysConsumeMouseWheel = true,
  String? minimapSide,
  bool scrollBeyondLastLine = true,
}) => MonacoEditorOptions(
  fontSize: 14,
  lineHeight: 20,
  scrollBeyondLastLine: scrollBeyondLastLine,
  mouseWheelScrollSensitivity: sensitivity ?? 1,
  extraOptions: <String, Object?>{
    'scrollbar': <String, Object?>{
      'handleMouseWheel': handleMouseWheel,
      'alwaysConsumeMouseWheel': alwaysConsumeMouseWheel,
    },
    if (minimapSide != null)
      'minimap': <String, Object?>{'side': minimapSide},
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

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('wheel over the minimap strip', () {
    testWidgets('scrolls the editor exactly like a wheel over the content', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(tester, scrollState: scroll);

      final Rect strip = tester.getRect(_strip);
      final Rect view = tester.getRect(find.byType(MonacoEditorView));
      expect(scroll.scrollTop, 0);

      final double overContent = await _wheelAt(tester, scroll, view.center);
      expect(
        overContent,
        greaterThan(0),
        reason: 'regression guard: the content still scrolls',
      );

      scroll.setScrollPosition(top: 0);
      await tester.pump();
      final double overStrip = await _wheelAt(tester, scroll, strip.center);
      expect(
        overStrip,
        greaterThan(0),
        reason:
            'upstream listens on the whole view node '
            '(`editorScrollbar.ts:45`), so a wheel over the strip scrolls '
            'the editor too',
      );
      expect(
        overStrip,
        closeTo(overContent, 0.01),
        reason: 'the strip drives the same EditorScrollState',
      );
    });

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
      final Rect strip = tester.getRect(_strip);

      final double after = await _wheelAt(
        tester,
        scroll,
        strip.center,
        delta: const Offset(0, 60),
      );
      expect(
        after,
        closeTo(120, 0.01),
        reason: 'one notch x sensitivity 2 x 60px step',
      );
    });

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
      final Rect strip = tester.getRect(_strip);
      final Rect view = tester.getRect(find.byType(MonacoEditorView));

      expect(await _wheelAt(tester, scroll, strip.center), 0);
      expect(
        await _wheelAt(tester, scroll, view.center),
        0,
        reason: 'the gate is the editor-wide `handleMouseWheel` option',
      );
    });
  });

  group('wheel over the strip inside a scrollable page', () {
    /// Pumps the editor (2 lines, so it cannot scroll) inside a `ListView`
    /// and returns the page's offset after one notch over the strip.
    Future<double> pageOffsetAfterStripWheel(
      WidgetTester tester, {
      required bool alwaysConsumeMouseWheel,
    }) async {
      final ScrollController page = ScrollController();
      addTearDown(page.dispose);
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = MonacoEditorController(
        text: 'one\ntwo',
        options: _options(
          alwaysConsumeMouseWheel: alwaysConsumeMouseWheel,
          // Two lines in a 100px box: without `scrollBeyondLastLine` the
          // editor genuinely has nothing to scroll, which is the premise the
          // `alwaysConsumeMouseWheel` pair needs.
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
      expect(find.byType(EditorMinimap), findsOneWidget);
      expect(
        scroll.canScrollVertically,
        isFalse,
        reason: 'the editor must not be able to scroll for this test',
      );
      await _wheelAt(tester, scroll, tester.getRect(_strip).center);
      return page.offset;
    }

    testWidgets(
      'the editor claims it while it cannot scroll (alwaysConsumeMouseWheel '
      'default true)',
      (WidgetTester tester) async {
        final double offset = await pageOffsetAfterStripWheel(
          tester,
          alwaysConsumeMouseWheel: true,
        );
        expect(
          offset,
          0,
          reason:
              'upstream consumes the event on the view node when '
              '`alwaysConsumeMouseWheel` is set (`scrollableElement.ts:573`)',
        );
      },
    );

    testWidgets('alwaysConsumeMouseWheel: false lets the page take it', (
      WidgetTester tester,
    ) async {
      final double offset = await pageOffsetAfterStripWheel(
        tester,
        alwaysConsumeMouseWheel: false,
      );
      expect(offset, greaterThan(0));
    });
  });

  group('side: left', () {
    testWidgets('the left-hand strip forwards the wheel too', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(
        tester,
        scrollState: scroll,
        options: _options(minimapSide: 'left'),
      );
      final Rect strip = tester.getRect(_strip);
      expect(strip.left, 0);

      final double after = await _wheelAt(tester, scroll, strip.center);
      expect(after, greaterThan(0));
    });
  });
}
