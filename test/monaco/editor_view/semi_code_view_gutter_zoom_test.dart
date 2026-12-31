// `SemiCodeView`'s line-number gutter: the `mouseWheelZoom` claim and the
// shared gesture (MON-F-59, wave188 — wave187 §6.1).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * the zoom listener is registered **once per editor on the view node** —
//     `mouseHandler.ts:188` `addDisposableListener(viewDomNode, MOUSE_WHEEL,
//     onMouseWheel, {capture: true, passive: false})`, gated at `:152` on
//     `EditorOption.mouseWheelZoom` (default false), with the gesture state in
//     one closure (`:144-147`) so a gesture that crosses the content and the
//     gutter keeps accumulating (50 ms window `:171-175`);
//   * the scroll half of that node comes from `editorScrollbar.ts:45`
//     `listenOnDomNode: viewDomNode.domNode` + `:58-63` →
//     `scrollableElement.ts:467,471,487-488,572-577`;
//
// In the port the read-only viewer's gutter is a sibling of `MonacoEditorView`
// inside the `Row` (`semi_code_view.dart:818-899`), so a signal landing on it
// never enters the view's `State`. Before wave188 that gutter was built
// without the three params wave187 added to `EditorLineNumberGutter`
// (`handleMouseWheel` / `alwaysConsumeMouseWheel` / `onZoomWheelSignal`): it
// scrolled ungated and never claimed zoom, even with `SemiCodeView(
// mouseWheelZoom: true)` — while the content beside it zoomed. This suite
// pins the fixed behaviour: the gutter zooms through the **same**
// `EditorWheelZoomGesture` instance the content uses.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_gutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

Widget _host(Widget child, {double width = 600, double height = 300}) =>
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

Future<void> _pumpViewer(
  WidgetTester tester, {
  required EditorScrollState scroll,
  bool mouseWheelZoom = false,
}) async {
  await tester.pumpWidget(
    _host(
      SemiCodeView(
        text: _lines(500),
        fontSize: 12,
        mouseWheelZoom: mouseWheelZoom,
        scrollState: scroll,
      ),
    ),
  );
  await tester.pump();
}

double _fontSize(WidgetTester tester) => tester
    .widget<MonacoEditorView>(find.byType(MonacoEditorView))
    .metrics
    .fontSize;

/// Sends one wheel notch at [position] (no modifier keys held).
Future<void> _wheelAt(
  WidgetTester tester,
  Offset position, {
  Offset delta = const Offset(0, 120),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('wheel over the SemiCodeView gutter', () {
    testWidgets('mouseWheelZoom:true — a Ctrl+wheel zooms, not scrolls', (
      WidgetTester tester,
    ) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpViewer(tester, scroll: scroll, mouseWheelZoom: true);
      scroll.setScrollPosition(top: 120);
      await tester.pump();
      expect(scroll.scrollTop, 120);
      expect(_fontSize(tester), closeTo(12, 0.001));

      final Rect gutter = tester.getRect(find.byType(EditorLineNumberGutter));
      expect(gutter.width, greaterThan(0));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await _wheelAt(tester, gutter.center, delta: const Offset(0, -120));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(
        _fontSize(tester),
        greaterThan(12),
        reason:
            'upstream zooms from the one view-node listener the gutter wheel '
            'also reaches (`mouseHandler.ts:149-188`, gate `:152`); the '
            'viewer gutter must claim the wheel for zoom like the content '
            'and the editor gutter do',
      );
      expect(scroll.scrollTop, 120, reason: 'zooming never scrolls');
    });

    testWidgets('one gesture crossing gutter → content keeps accumulating', (
      WidgetTester tester,
    ) async {
      // `mouseHandler.ts:144-147` keeps the gesture in ONE closure because
      // there is one listener on the view node: 4 × 10 px within 50 ms is one
      // accumulated gesture that reaches the 40 px trackpad threshold exactly
      // once. Separate per-region accumulators would each see < 40 px and
      // produce no step at all.
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpViewer(tester, scroll: scroll, mouseWheelZoom: true);
      scroll.setScrollPosition(top: 120);
      await tester.pump();

      final Rect gutter = tester.getRect(find.byType(EditorLineNumberGutter));
      final Rect view = tester.getRect(find.byType(MonacoEditorView));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      for (int i = 0; i < 3; i++) {
        await _wheelAt(tester, gutter.center, delta: const Offset(0, 10));
      }
      await _wheelAt(tester, view.center, delta: const Offset(0, 10));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      expect(
        _fontSize(tester),
        closeTo(10.8, 0.001),
        reason:
            '4 × 10 px = 40 px = exactly one trackpad step across the gutter '
            "and the content (`mouseHandler.ts:168-184`: deltaY > 0 zooms "
            "out one step) — one shared accumulator, like upstream's single "
            'view-node closure',
      );
      expect(
        scroll.scrollTop,
        120,
        reason: 'every wheel of the gesture was claimed for zoom',
      );
    });

    testWidgets(
      'with the option off (default) the gutter wheel still scrolls',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpViewer(tester, scroll: scroll);

        final Rect gutter = tester.getRect(find.byType(EditorLineNumberGutter));
        await _wheelAt(tester, gutter.center, delta: const Offset(0, 60));
        expect(scroll.scrollTop, closeTo(60, 0.01));

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await _wheelAt(tester, gutter.center, delta: const Offset(0, 60));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(
          scroll.scrollTop,
          closeTo(120, 0.01),
          reason: 'without `mouseWheelZoom` a Ctrl+wheel is an ordinary wheel',
        );
        expect(_fontSize(tester), closeTo(12, 0.001));
      },
    );
  });
}
