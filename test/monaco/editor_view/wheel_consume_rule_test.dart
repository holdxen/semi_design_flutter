// The port's wheel-consume rule is upstream's **editor** two-term rule —
// `consumeMouseWheel = didScroll || alwaysConsumeMouseWheel`
// (`scrollableElement.ts:571-577`), with no third term (MON-F-59, wave188 —
// wave187 §6.3).
//
// Upstream reference (VS Code bfbf12b35b9 = 1.148.0):
//
//   `src/vs/base/browser/ui/scrollbar/scrollableElement.ts`
//   ```
//   :571  let consumeMouseWheel = didScroll;
//   :572  if (!consumeMouseWheel && this._options.alwaysConsumeMouseWheel) {
//   :573    consumeMouseWheel = true;
//   :574  }
//   :576  if (!consumeMouseWheel && this._options.consumeMouseWheelIfScrollbarIsNeeded
//             && (this._verticalScrollbar.isNeeded() || this._horizontalScrollbar.isNeeded())) {
//   :577    consumeMouseWheel = true;
//   :578  }
//   :580  if (consumeMouseWheel) { e.preventDefault(); e.stopPropagation(); }
//   ```
//   * the third option defaults to **false** (`:780`) and is declared in
//     `scrollableElementOptions.ts:51`;
//   * grep of `consumeMouseWheelIfScrollbarIsNeeded` across `src/vs` shows it
//     is set only by VS Code workbench components — `hoverWidget.ts:42`,
//     `actionList.ts:2914`, the chat widgets, `terminalInstance.ts:2331`
//     (false), `inlineChatZoneWidget.ts:140`, `connectionDiagnosticsReport.ts:62`
//     — and **never** inside `src/vs/editor/**`: `editorScrollbar.ts:44-65`
//     builds its options without it, so the Monaco editor (and the Monaco
//     standalone API this port implements) always runs the two-term rule;
//   * the port has no counterpart of those workbench hosts either (no hover
//     widget / action list / chat / terminal is ported), so there is no call
//     site to match — the rule the port implements is exactly upstream's
//     editor behaviour;
//
// This suite pins that behaviour at the two discriminating points: a wheel
// that *would* scroll is consumed (first term), and a wheel that would *not*
// scroll bubbles to the enclosing page **even while a scrollbar is needed**
// (the absent third term would have consumed it).
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart' hide Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

Widget _page(ScrollController page, Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: ListView(
        controller: page,
        children: <Widget>[
          SizedBox(height: 100, child: child),
          const SizedBox(height: 2000),
        ],
      ),
    ),
  ),
);

MonacoEditorOptions _options({required bool alwaysConsumeMouseWheel}) =>
    MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      scrollBeyondLastLine: false,
      extraOptions: <String, Object?>{
        'scrollbar': <String, Object?>{
          'alwaysConsumeMouseWheel': alwaysConsumeMouseWheel,
        },
      },
    );

typedef _Host = ({
  MonacoEditorController controller,
  EditorScrollState scroll,
  ScrollController page,
});

Future<_Host> _pumpEditor(
  WidgetTester tester, {
  required bool alwaysConsumeMouseWheel,
}) async {
  final ScrollController page = ScrollController();
  addTearDown(page.dispose);
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  final MonacoEditorController controller = MonacoEditorController(
    text: List<String>.generate(300, (int i) => 'line $i').join('\n'),
    options: _options(alwaysConsumeMouseWheel: alwaysConsumeMouseWheel),
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _page(page, SemiCodeEditor(controller: controller, scrollState: scroll)),
  );
  await tester.pump();
  return (controller: controller, scroll: scroll, page: page);
}

Future<void> _wheelAt(
  WidgetTester tester,
  Offset position, {
  Offset delta = const Offset(0, 60),
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(position);
  await tester.sendEventToBinding(pointer.scroll(delta));
  await tester.pump();
}

void main() {
  testWidgets(
    'alwaysConsume:false + a wheel that would scroll → the editor consumes it '
    '(didScroll, first term)',
    (WidgetTester tester) async {
      final _Host host = await _pumpEditor(
        tester,
        alwaysConsumeMouseWheel: false,
      );
      final Rect view = tester.getRect(find.byType(MonacoEditorView));
      expect(host.scroll.canScrollVertically, isTrue);

      await _wheelAt(tester, view.center, delta: const Offset(0, 60));

      expect(host.scroll.scrollTop, closeTo(60, 0.01));
      expect(
        host.page.offset,
        0,
        reason:
            '`consumeMouseWheel = didScroll` (`scrollableElement.ts:571-574`): '
            'a wheel that scrolls the editor is claimed, so the enclosing '
            'page does not move even with alwaysConsumeMouseWheel: false',
      );
    },
  );

  testWidgets(
    'alwaysConsume:false + a wheel that cannot scroll bubbles out although a '
    'scrollbar is needed (no third term)',
    (WidgetTester tester) async {
      final _Host host = await _pumpEditor(
        tester,
        alwaysConsumeMouseWheel: false,
      );

      // The vertical scrollbar is "needed": the content overflows the
      // viewport (`scrollableElement.ts:576` reads `vertical.isNeeded() ||
      // horizontal.isNeeded()`, i.e. `scrollSize > size`).
      expect(host.scroll.maxScrollTop, greaterThan(0));
      host.scroll.setScrollPosition(top: (1 << 30).toDouble()); // clamps
      await tester.pump();
      expect(host.scroll.scrollTop, host.scroll.maxScrollTop);

      final Rect view = tester.getRect(find.byType(MonacoEditorView));
      await _wheelAt(tester, view.center, delta: const Offset(0, 120));

      expect(
        host.scroll.scrollTop,
        host.scroll.maxScrollTop,
        reason: 'the wheel cannot scroll any further',
      );
      expect(
        host.page.offset,
        greaterThan(0),
        reason:
            "upstream's third term (`consumeMouseWheelIfScrollbarIsNeeded`, "
            '`scrollableElement.ts:576`) would consume this wheel while a '
            'scrollbar is needed, but it defaults to false (`:780`) and '
            '`editorScrollbar.ts:44-65` never sets it — so the wheel bubbles '
            'to the enclosing scrollable, exactly like the port',
      );
    },
  );
}
