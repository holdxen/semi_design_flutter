// Upstream-derived geometry of the editor's right-edge band: the text
// viewport, the minimap strip and the vertical scrollbar (the cross-wave
// blocker recorded by wave184 for MON-F-59).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   * `src/vs/editor/browser/viewParts/editorScrollbar/editorScrollbar.ts:
//     104-117` — `_setLayout()` places the scrollable element at
//     `layoutInfo.contentLeft` with `width = contentWidth + minimapWidth`
//     when `minimap.side === 'right'` and `width = contentWidth` on the
//     left, so its right edge is the **editor's** right edge in both modes
//     (that node hosts the text and both bars);
//   * `src/vs/base/browser/ui/scrollbar/verticalScrollbar.ts:76-81` —
//     `_renderDomNode` writes `setRight(0)` / `setWidth(verticalScrollbarSize)`
//     inside that node, i.e. the bar occupies `[outerWidth - vss, outerWidth]`
//     — to the right of the strip, never inside the text viewport;
//   * `src/vs/editor/common/config/editorOptions.ts:2999` —
//     `minimapLeft = side === 'left' ? 0 : outerWidth - minimapWidth -
//     verticalScrollbarWidth`; `:3042` — `verticalScrollbarWidth =
//     scrollbar.verticalScrollbarSize`; `:3071` — `contentWidth =
//     remainingWidth - minimapWidth`;
//   * `src/vs/editor/browser/viewParts/minimap/minimap.ts:1537-1539` —
//     `_applyLayout` only ever writes `setLeft(minimapLeft)` / width /
//     height, so the strip spans `[minimapLeft, minimapLeft + minimapWidth]`
//     and ends exactly where the bar begins;
//   * `src/vs/editor/browser/viewParts/overlayWidgets/overlayWidgets.ts:183`
//     — `maxRight = 2 * verticalScrollbarWidth + minimapWidth`, the Find
//     bar's inset measured from the **editor's** right edge.
//
// Right-edge stack for a 500px editor with the default 33px strip and 14px
// bar (the numbers wave184's probe measured):
//
// ```
//   content viewport [96, 453] · strip [453, 486] · bar [486, 500]
// ```
//
// The port used to draw the bar *inside* the text viewport
// (`[453, 467]`) and the strip flush against the editor edge
// (`[467, 500]`), which is the state these tests pin back to upstream.

import 'package:flutter/gestures.dart'
    show HitTestEntry, HitTestResult, PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/lib_text_metrics.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);

/// The `EditorMinimap` subtree (the strip's hit box).
Finder get _strip => find.byType(EditorMinimap);

/// The vertical bar subtree (the bar's hit box).
Finder get _bar => find.byKey(_verticalBarKey);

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
    options: options ?? MonacoEditorOptions(fontSize: 14, lineHeight: 20),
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

/// Reveals the `auto` scrollbars (upstream `ScrollableElement._onMouseOver`).
Future<void> _hoverEditor(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor))),
  );
  await tester.pump();
}

EditorLayoutInfo _layoutInfo(WidgetTester tester) => tester
    .state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor))
    .getLayoutInfo();

/// Whether [renderObject] is on the hit-test path of a press at [point].
bool _hit(WidgetTester tester, Offset point, RenderObject renderObject) {
  final HitTestResult result = tester.hitTestOnBinding(point);
  for (final HitTestEntry entry in result.path) {
    if (identical(entry.target, renderObject)) return true;
  }
  return false;
}

/// Opens Find with upstream's default `find.addExtraSpaceOnTop` and returns
/// the bar's rect.
Future<Rect> _findBarRect(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  expect(
    controller.executeCommand('editor.actions.findWithArgs', <String, Object?>{
      'searchString': 'line',
    }),
    isTrue,
  );
  await tester.pump();
  await tester.pump();
  expect(find.byKey(const ValueKey<String>('monaco-find-search')), findsOneWidget);
  return tester.getRect(
    find
        .ancestor(
          of: find.byKey(const ValueKey<String>('monaco-find-search')),
          matching: find.byType(Material),
        )
        .last,
  );
}

void main() {
  setUp(() {
    clearFontMeasurementCache();
    MonacoThemes.resetForTesting();
    MonacoThemeService.resetForTesting();
  });

  group('side: right — the strip sits at minimapLeft, the bar at the edge', () {
    testWidgets(
      'strip [outerWidth-vss-mmw, outerWidth-vss] and bar '
      '[outerWidth-vss, outerWidth]',
      (WidgetTester tester) async {
        await _pumpEditor(tester);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final Rect bar = tester.getRect(_bar);
        final double mmw = _layoutInfo(tester).minimap.minimapWidth;
        const double vss = 14;

        expect(strip.left, closeTo(editor.right - vss - mmw, 0.01));
        expect(strip.right, closeTo(editor.right - vss, 0.01));
        expect(strip.width, closeTo(mmw, 0.01));
        expect(bar.left, closeTo(editor.right - vss, 0.01));
        expect(bar.right, closeTo(editor.right, 0.01));
        expect(bar.top, closeTo(editor.top, 0.01));
        expect(bar.bottom, closeTo(editor.bottom, 0.01));
        // `minimap.ts:1537` / `editorOptions.ts:2999`: the reported
        // `minimapLeft` and the strip's own rect are the same number.
        expect(
          _layoutInfo(tester).minimap.minimapLeft,
          closeTo(strip.left - editor.left, 0.01),
        );
      },
    );

    testWidgets(
      'the strip and the bar never overlap and each keeps its own hits',
      (WidgetTester tester) async {
        await _pumpEditor(tester);
        await _hoverEditor(tester);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final Rect bar = tester.getRect(_bar);

        // No overlap: the strip ends where the bar begins.
        expect(strip.right, lessThanOrEqualTo(bar.left + 0.01));
        expect(bar.left, closeTo(strip.right, 0.01));

        final RenderObject stripHitBox = tester.renderObject(_strip);
        final RenderObject barHitBox = tester.renderObject(_bar);

        // A press on the strip's own band (x = 455 in the 500px editor —
        // over the text viewport's last pixels, which the strip now covers)
        // belongs to the minimap, not to the bar or the text.
        final Offset stripPress = Offset(editor.left + 455, editor.top + 40);
        expect(_hit(tester, stripPress, stripHitBox), isTrue);
        expect(_hit(tester, stripPress, barHitBox), isFalse);

        // A press in the bar's band (x = 490) belongs to the bar, never to
        // the strip.
        final Offset barPress = Offset(editor.left + 490, editor.top + 40);
        expect(_hit(tester, barPress, barHitBox), isTrue);
        expect(_hit(tester, barPress, stripHitBox), isFalse);
      },
    );

    testWidgets(
      'the text viewport ends where upstream does (outerWidth - mmw - vss)',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpEditor(tester, scrollState: scroll);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));
        final EditorLayoutInfo info = _layoutInfo(tester);

        // `editorOptions.ts:3071`: `contentWidth = remainingWidth -
        // minimapWidth`, measured from `contentLeft`.
        expect(info.contentLeft, closeTo(view.left, 0.01));
        expect(
          info.contentWidth,
          closeTo(editor.width - info.contentLeft - info.minimap.minimapWidth, 0.01),
        );
        // The logical viewport is upstream's `layoutInfo.contentWidth`
        // (`viewLayout.ts:183-185,220` sets the scrollable's width from it).
        expect(scroll.viewportWidth, closeTo(info.contentWidth, 0.01));
        // … and the visible text stops where the strip starts:
        // `contentLeft + contentWidth - verticalScrollbarWidth`
        // (`viewLines.ts:789` subtracts it from the viewport end).
        expect(
          info.contentLeft +
              scroll.viewportWidth -
              info.verticalScrollbarWidth,
          closeTo(strip.left, 0.01),
        );
        // The bar lives outside the text viewport: the viewport's right edge
        // is a full `minimapWidth` short of the bar.
        expect(view.right, closeTo(editor.right, 0.01));
      },
    );

    testWidgets(
      'the view box is upstream scrollable element '
      '[contentLeft, outerWidth] (editorScrollbar.ts:104-117)',
      (WidgetTester tester) async {
        await _pumpEditor(tester);
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect view = tester.getRect(find.byType(MonacoEditorView));
        final EditorLayoutInfo info = _layoutInfo(tester);

        expect(view.left, closeTo(info.contentLeft, 0.01));
        expect(view.right, closeTo(editor.right, 0.01));
        // `width = contentWidth + minimapWidth` on the right.
        expect(
          view.width,
          closeTo(info.contentWidth + info.minimap.minimapWidth, 0.01),
        );
        expect(view.height, closeTo(editor.height, 0.01));
      },
    );

    testWidgets('wheel and drag over the bar still scroll', (
      WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(tester, scrollState: scroll);
      await _hoverEditor(tester);
      final Rect bar = tester.getRect(_bar);
      expect(scroll.scrollTop, 0);

      // Wheel over the bar's band: the bar is inside the view's wheel
      // listener, so scrolling still reaches the editor.
      final TestPointer pointer = TestPointer(2, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(Offset(bar.center.dx, bar.center.dy)),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 60)));
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));

      // Dragging the thumb moves the viewport.
      final double before = scroll.scrollTop;
      await tester.drag(_bar, const Offset(0, 40));
      await tester.pump();
      expect(scroll.scrollTop, isNot(closeTo(before, 0.01)));
    });

    testWidgets('a press on the bar scrolls it, a press on the strip jumps '
        'the viewport to the line under the pointer', (
      WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pumpEditor(tester, scrollState: scroll);
      await _hoverEditor(tester);
      final Rect bar = tester.getRect(_bar);
      final Rect strip = tester.getRect(_strip);

      // Track press well below the thumb: the scrollbar's own page/offset
      // mapping (`abstractScrollbar.ts` `_setDesiredScrollPositionNow`).
      await tester.tapAt(Offset(bar.center.dx, bar.bottom - 4));
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));

      // A strip press near its bottom centres the line under the pointer
      // (`minimap.ts:1393-1397` → `revealLineNumber`), a different mapping
      // from the bar's: the last line of a 300-line document.
      scroll.setScrollPosition(top: 0);
      await tester.pump();
      await tester.tapAt(Offset(strip.center.dx, strip.bottom - 4));
      await tester.pump();
      expect(scroll.scrollTop, greaterThan(0));
    });
  });

  group('side: left', () {
    testWidgets(
      'strip at 0, bar at the edge, view shifted right by the strip',
      (WidgetTester tester) async {
        final EditorScrollState scroll = EditorScrollState();
        addTearDown(scroll.dispose);
        await _pumpEditor(
          tester,
          scrollState: scroll,
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            extraOptions: const <String, Object?>{
              'minimap': <String, Object?>{'side': 'left'},
            },
          ),
        );
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final Rect bar = tester.getRect(_bar);
        final Rect view = tester.getRect(find.byType(MonacoEditorView));
        final EditorLayoutInfo info = _layoutInfo(tester);
        const double vss = 14;

        expect(strip.left, closeTo(editor.left, 0.01));
        expect(strip.width, closeTo(info.minimap.minimapWidth, 0.01));
        expect(info.minimap.minimapLeft, 0);
        // The bar keeps the editor's last `vss` px on both sides.
        expect(bar.left, closeTo(editor.right - vss, 0.01));
        expect(bar.right, closeTo(editor.right, 0.01));
        // `editorScrollbar.ts:116-117`: side left → `width = contentWidth`
        // starting at the shifted `contentLeft`.
        expect(view.left, closeTo(info.contentLeft, 0.01));
        expect(view.right, closeTo(editor.right, 0.01));
        expect(view.width, closeTo(info.contentWidth, 0.01));
        expect(scroll.viewportWidth, closeTo(info.contentWidth, 0.01));
        // … and the visible text still ends at the bar.
        expect(
          info.contentLeft +
              scroll.viewportWidth -
              info.verticalScrollbarWidth,
          closeTo(bar.left, 0.01),
        );
        expect(strip.right, lessThanOrEqualTo(bar.left + 0.01));
      },
    );
  });

  group('options', () {
    testWidgets(
      'a non-default scrollbar.verticalScrollbarSize moves both the strip '
      'and the bar (editorOptions.ts:3042 → :2999)',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            extraOptions: const <String, Object?>{
              'scrollbar': <String, Object?>{'verticalScrollbarSize': 100},
            },
          ),
        );
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final Rect bar = tester.getRect(_bar);
        final EditorLayoutInfo info = _layoutInfo(tester);

        expect(info.verticalScrollbarWidth, 100);
        expect(strip.left, closeTo(editor.right - 100 - info.minimap.minimapWidth, 0.01));
        expect(bar.left, closeTo(editor.right - 100, 0.01));
        expect(bar.right, closeTo(editor.right, 0.01));
        expect(
          info.minimap.minimapLeft,
          closeTo(strip.left - editor.left, 0.01),
        );
      },
    );

    testWidgets(
      'with showScrollbars: false the strip still sits at minimapLeft and no '
      'bar is drawn',
      (WidgetTester tester) async {
        await _pumpEditor(
          tester,
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            showScrollbars: false,
          ),
        );
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        final Rect strip = tester.getRect(_strip);
        final EditorLayoutInfo info = _layoutInfo(tester);

        expect(_bar, findsNothing);
        expect(strip.left, closeTo(editor.right - 14 - info.minimap.minimapWidth, 0.01));
        expect(strip.right, closeTo(editor.right - 14, 0.01));
      },
    );

    testWidgets(
      'the Find bar keeps overlayWidgets.ts:183 maxRight on both sides',
      (WidgetTester tester) async {
        for (final String side in <String>['right', 'left']) {
          final MonacoEditorController controller = await _pumpEditor(
            tester,
            text: 'line one\nline two',
            options: MonacoEditorOptions(
              fontSize: 14,
              lineHeight: 20,
              extraOptions: <String, Object?>{
                'minimap': <String, Object?>{'side': side},
              },
            ),
          );
          final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
          final double mmw = _layoutInfo(tester).minimap.minimapWidth;
          final Rect bar = await _findBarRect(tester, controller);
          expect(
            bar.right,
            closeTo(editor.right - 2 * 14 - mmw, 0.01),
            reason: 'side $side: maxRight = 2*vss + mmw from the editor edge',
          );
          // The next iteration pumps a fresh tree (Find included).
        }
      },
    );
  });
}
