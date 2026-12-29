// Opening a context menu focuses the editor first (audit `MON-F-11
// contextmenu`, open-side residual recorded by wave175: "open-side
// `contextmenu.ts:118` focus (also means menu keys only work while the editor
// node has focus)"). Sources (VS Code HEAD `bfbf12b35b9`):
//
//  * `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts:86-97` — the
//    `EditorOption.contextmenu` gate runs first, then the target-type checks
//    (OVERLAY_WIDGET / injected text / SCROLLBAR / non-text);
//  * `:117-118` — `// Ensure the editor gets focus if it hasn't, so the right
//    events are being sent to other contributions` → `this._editor.focus();`,
//    *before* the cursor placement at `:121-133` and *before*
//    `showContextMenu(anchor)` at `:142`. That ordering is what these tests
//    pin: focus is requested while the menu widget does not exist yet, so the
//    menu key handler on the editor node is live the moment the menu shows;
//  * `:109-111` — the SCROLLBAR target dispatches to
//    `_showScrollbarContextMenu` *before* the `:118` focus, and that function
//    (`:255-382`) never calls `focus()` on show; it focuses in `onHide`
//    (`:377-380`), so the workbench scrollbar menu must not move focus when
//    it opens;
//  * `src/vs/editor/contrib/stickyScroll/browser/stickyScrollController.ts:
//    411-419` — the sticky widget's own `_onContextMenu` shows
//    `MenuId.StickyScrollContext` with no focus call and no `onHide`.
//
// The wave175 suite (`context_menu_onhide_refocus_test.dart`) pins the
// close side; these tests pin the open side plus the option gate that must
// not steal focus, and the two menu show paths upstream deliberately leaves
// unfocused.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart' show rightClickAt;

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);
const ValueKey<String> _scrollbarMenuKey = ValueKey<String>(
  'monaco-scrollbar-context-menu',
);
const ValueKey<String> _stickyScrollKey = ValueKey<String>(
  'monaco-sticky-scroll',
);
const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _stickyRow2Key = ValueKey<String>(
  'monaco-sticky-line-2',
);

/// Nested lines so scrolling into scope makes the sticky widget render rows,
/// exactly like `sticky_scroll_a11y_contextmenu_test.dart`.
const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

const String _linesText =
    'line 1\nline 2\nline 3\nline 4\nline 5\nline 6\nline 7\nline 8';

class _Host {
  _Host(this.controller, this.editorFocus, this.hostFocus, this.scroll);

  final MonacoEditorController controller;
  final FocusNode editorFocus;
  final FocusNode hostFocus;
  final EditorScrollState scroll;
}

/// Hosts a focusable sentinel *above* the editor. With `focusEditor: false`
/// the sentinel owns focus until something in the editor takes it — the state
/// a right click on a blurred editor starts from.
Widget _host(
  Widget child, {
  required FocusNode hostFocus,
  double width = 500,
  double height = 240,
}) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Focus(
              focusNode: hostFocus,
              child: const SizedBox(width: 80, height: 24),
            ),
            SizedBox(width: width, height: height, child: child),
          ],
        ),
      ),
    ),
  ),
);

Future<_Host> _pump(
  WidgetTester tester, {
  String text = 'abc\ndef',
  MonacoEditorOptions? options,
  bool workbenchScrollbarContextMenu = false,
  bool focusEditor = true,
  bool scrollIntoScope = false,
  double width = 500,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  addTearDown(controller.dispose);
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  final FocusNode editorFocus = FocusNode(debugLabel: 'editor-under-test');
  addTearDown(editorFocus.dispose);
  final FocusNode hostFocus = FocusNode(debugLabel: 'host-under-test');
  addTearDown(hostFocus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: editorFocus,
        scrollState: scroll,
        workbenchScrollbarContextMenu: workbenchScrollbarContextMenu,
      ),
      hostFocus: hostFocus,
      width: width,
      height: height,
    ),
  );
  await tester.pump();
  if (scrollIntoScope) {
    scroll.setScrollPosition(top: 100);
    await tester.pump();
  }
  if (focusEditor) {
    editorFocus.requestFocus();
  } else {
    hostFocus.requestFocus();
  }
  await tester.pump();
  return _Host(controller, editorFocus, hostFocus, scroll);
}

/// An editor-viewport point the open menu does not cover, for an outside tap.
Offset _outsideTheMenu(WidgetTester tester, Finder menu) {
  final Rect menuRect = tester.getRect(menu);
  final Rect editor = tester.getRect(find.byType(MonacoEditorView));
  final Offset topLeft = editor.topLeft + const Offset(4, 4);
  if (!menuRect.contains(topLeft)) return topLeft;
  return editor.bottomLeft + const Offset(4, -4);
}

Future<void> _rightClickEditor(WidgetTester tester) async {
  final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
  await rightClickAt(tester, origin + const Offset(30, 60));
}

/// Reveals the `auto` scrollbars the way the wave174 submenu suite does.
Future<void> _hoverEditor(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor))),
  );
  await tester.pump();
}

Future<void> _openWorkbenchScrollbarMenu(WidgetTester tester) async {
  await _hoverEditor(tester);
  final Rect bar = tester.getRect(find.byKey(_verticalBarKey));
  await rightClickAt(tester, Offset(bar.center.dx, bar.top + 4));
}

Future<void> _openStickyMenu(WidgetTester tester) async {
  final Offset row =
      tester.getTopLeft(find.byKey(_stickyRow2Key)) + const Offset(60, 10);
  await rightClickAt(tester, row);
}

void main() {
  group(
    'opening the editor menu focuses the editor first (contextmenu.ts:117-118)',
    () {
      testWidgets(
        'a right click on a blurred editor focuses it before the menu widget '
        'is built',
        (WidgetTester tester) async {
          final _Host h = await _pump(tester, focusEditor: false);
          expect(h.editorFocus.hasFocus, isFalse);

          // `FocusNode.requestFocus` is applied in a microtask
          // (`FocusManager._markNeedsUpdate` → `scheduleMicrotask
          // (applyFocusChangesIfNeeded)`), while the menu only enters the
          // tree on the next frame. Recording whether the menu exists at the
          // moment focus lands therefore orders the two: upstream calls
          // `focus()` (`contextmenu.ts:118`) before `showContextMenu`
          // (`:142`), so the focus listener must fire with no menu yet.
          bool? menuBuiltWhenFocusArrived;
          void onFocusArrived() {
            if (!h.editorFocus.hasFocus) return;
            if (menuBuiltWhenFocusArrived != null) return;
            menuBuiltWhenFocusArrived = find
                .byKey(_menuKey)
                .evaluate()
                .isNotEmpty;
          }

          h.editorFocus.addListener(onFocusArrived);
          addTearDown(() => h.editorFocus.removeListener(onFocusArrived));

          await _rightClickEditor(tester);

          expect(find.byKey(_menuKey), findsOneWidget);
          expect(h.editorFocus.hasFocus, isTrue);
          expect(h.hostFocus.hasFocus, isFalse);
          expect(
            menuBuiltWhenFocusArrived,
            isFalse,
            reason:
                'focus is requested before the menu is shown: the focus '
                'listener runs in the pre-build microtask with no menu in the '
                'tree (contextmenu.ts:118 before :142)',
          );
        },
      );

      testWidgets(
        'menu keys work immediately after opening from a non-focused editor',
        (WidgetTester tester) async {
          final _Host h = await _pump(tester, focusEditor: false);
          await _rightClickEditor(tester);
          expect(find.byKey(_menuKey), findsOneWidget);

          // The menu key handler lives on the editor's Focus node
          // (`_handlePreviewKeyEvent`): with the old open path the host
          // sentinel still owned focus, so these keys went nowhere and the
          // menu never moved or ran anything.
          //
          // Items in a fresh two-line document: 撤销/重做 are disabled, so
          // five ArrowDowns walk剪切 → 复制 → 粘贴 → 复制为纯文本 → 全选.
          for (int i = 0; i < 5; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          }
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();

          expect(
            find.byKey(_menuKey),
            findsNothing,
            reason:
                'Enter was handled by the menu key handler, which only '
                'runs while the editor node has focus',
          );
          // 全选 over the two-line document.
          expect(h.controller.primarySelection, Selection(1, 1, 2, 4));
          expect(h.editorFocus.hasFocus, isTrue);
        },
      );

      testWidgets('open-focus and the wave175 onHide refocus are idempotent', (
        WidgetTester tester,
      ) async {
        final _Host h = await _pump(tester, focusEditor: false);
        await _rightClickEditor(tester);
        expect(find.byKey(_menuKey), findsOneWidget);
        expect(h.editorFocus.hasFocus, isTrue);

        final Offset outside = _outsideTheMenu(tester, find.byKey(_menuKey));
        await tester.tapAt(outside);
        await tester.pump();

        expect(find.byKey(_menuKey), findsNothing);
        // `_onContextMenuHidden` requests focus the editor already holds:
        // a no-op that must not bounce focus back to the host sentinel.
        expect(h.editorFocus.hasFocus, isTrue);
        expect(h.hostFocus.hasFocus, isFalse);
      });
    },
  );

  group('show paths that upstream leaves unfocused keep that behaviour', () {
    testWidgets(
      'editor.contextmenu: false does not steal focus on a content right click',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          focusEditor: false,
          options: MonacoEditorOptions(
            extraOptions: <String, Object?>{'contextmenu': false},
          ),
        );
        await _rightClickEditor(tester);

        expect(find.byKey(_menuKey), findsNothing);
        expect(
          h.hostFocus.hasFocus,
          isTrue,
          reason:
              'the option gate opens no menu and moves no focus here '
              '(pinned by wave175; contrast the scrollbar gate branch, '
              'contextmenu.ts:86-93, which does call focus())',
        );
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets('sticky menu: showing it leaves focus where it was '
        '(stickyScrollController.ts:411-419 has no focus call)', (
      WidgetTester tester,
    ) async {
      final _Host h = await _pump(
        tester,
        text: _nestedText,
        focusEditor: false,
        scrollIntoScope: true,
      );
      await _openStickyMenu(tester);

      expect(find.byKey(_stickyMenuKey), findsOneWidget);
      expect(find.byKey(_stickyScrollKey), findsOneWidget);
      expect(
        h.hostFocus.hasFocus,
        isTrue,
        reason:
            'the sticky widget shows its menu without focusing the '
            'editor upstream',
      );
      expect(h.editorFocus.hasFocus, isFalse);
    });

    testWidgets(
      'workbench scrollbar menu: showing it leaves focus where it was; only '
      'the hide refocuses (contextmenu.ts:109-111, :255-382, :377-380)',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          text: _linesText,
          focusEditor: false,
          workbenchScrollbarContextMenu: true,
          width: 900,
        );
        await _openWorkbenchScrollbarMenu(tester);

        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
        expect(
          h.hostFocus.hasFocus,
          isTrue,
          reason:
              'the SCROLLBAR branch dispatches before the :118 focus and '
              '_showScrollbarContextMenu never focuses on show',
        );
        expect(h.editorFocus.hasFocus, isFalse);

        // ...and the unconditional `onHide` focus (`contextmenu.ts:379`) still
        // lands on the editor when the menu closes.
        final Offset outside = _outsideTheMenu(
          tester,
          find.byKey(_scrollbarMenuKey),
        );
        await tester.tapAt(outside);
        await tester.pump();

        expect(find.byKey(_scrollbarMenuKey), findsNothing);
        expect(h.editorFocus.hasFocus, isTrue);
      },
    );
  });
}
