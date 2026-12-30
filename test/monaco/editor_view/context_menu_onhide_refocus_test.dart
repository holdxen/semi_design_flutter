// `onHide` returns focus to the editor, and a menu open while the widget
// tears down goes away (audit `MON-F-11 contextmenu`, residual "onHide 后
// 显式 refocus（端口与既有菜单一致保持焦点不变）"). Sources (VS Code HEAD
// `bfbf12b35b9`):
//
//  * `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts:377-391` —
//    `onHide: (wasCancelled) => { this._contextMenuIsBeingShownCount--;
//    this._editor.focus(); }`;
//  * `:387-393` — `dispose()`: while a menu is shown the contribution hides
//    the context view instead of leaving it dangling;
//  * `:118` — `_onContextMenu` focuses the editor *before* the menu opens, so
//    the `focusToReturn` captured below is the editor;
//  * `src/vs/platform/contextview/browser/contextMenuHandler.ts:49` —
//    `focusToReturn = getActiveElement()` at show, `:144-163` restores it on
//    hide *while focus is still inside the context view*, `:83` hides on
//    `menu.onDidBlur`, `:166-168` hides the menu in `onWillRun` before the
//    action runs;
//  * `contextmenu.ts:249-251` (editor menu: counter only) vs `:377-380`
//    (workbench scrollbar menu: counter + `this._editor.focus()`).
//
// The port's menu rows never take focus (plain `InkWell`s), so focus is not
// held by the menu: it can only be *elsewhere* at hide time when it was
// already elsewhere when the menu opened (focus leaving the editor while the
// menu is open closes it first — `_onFocusChanged`, the port's
// `menu.onDidBlur`). Those dismissals are what these tests drive. The editor
// and workbench menus then land on the editor again; the sticky menu does
// not, because its upstream show path (`stickyScrollController.ts:411-419`)
// passes no `onHide`, so the only focus handling is the conditional
// `focusToReturn` restore (`contextMenuHandler.ts:155-157`) — which the port
// implements as "focus does not move".
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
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
const ValueKey<String> _submenuKey = ValueKey<String>(
  'monaco-scrollbar-context-submenu',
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

/// The "Vertical size" submenu trigger row (Minimap, separator, Render
/// Characters, Vertical size, ...), same table as the wave174 submenu suite.
const int _sizeTriggerIndex = 3;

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
/// the sentinel owns focus until the right click: upstream focuses the editor
/// first (`contextmenu.ts:118`) and, since wave176, the port does too, so the
/// menu opens with the editor focused — and `onHide` has to end there as well.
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
  group('onHide returns focus to the editor (contextmenu.ts:377-391)', () {
    testWidgets(
      'an outside press closes the editor menu and focuses the editor',
      (WidgetTester tester) async {
        final _Host h = await _pump(tester, focusEditor: false);
        await _rightClickEditor(tester);
        expect(find.byKey(_menuKey), findsOneWidget);
        // `contextmenu.ts:118`: the open path focused the editor first.
        expect(h.editorFocus.hasFocus, isTrue);

        final Offset outside = _outsideTheMenu(tester, find.byKey(_menuKey));
        await tester.tapAt(outside);
        await tester.pump();

        expect(find.byKey(_menuKey), findsNothing);
        expect(h.editorFocus.hasFocus, isTrue);
      },
    );

    testWidgets('choosing an item closes the menu and focuses the editor', (
      WidgetTester tester,
    ) async {
      final _Host h = await _pump(tester, focusEditor: false);
      await _rightClickEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      // `contextmenu.ts:118`: the open path focused the editor first.
      expect(h.editorFocus.hasFocus, isTrue);

      await tester.tap(find.text('全选'));
      await tester.pump();

      expect(find.byKey(_menuKey), findsNothing);
      // Select All over the two-line document.
      expect(h.controller.primarySelection, Selection(1, 1, 2, 4));
      expect(h.editorFocus.hasFocus, isTrue);
    });

    testWidgets('a mouse wheel hides the menu and focuses the editor', (
      WidgetTester tester,
    ) async {
      final _Host h = await _pump(tester, focusEditor: false);
      await _rightClickEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      // `contextmenu.ts:118`: the open path focused the editor first.
      expect(h.editorFocus.hasFocus, isTrue);

      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      final TestPointer pointer = TestPointer(2, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(origin + const Offset(300, 60)),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();

      expect(find.byKey(_menuKey), findsNothing);
      expect(h.editorFocus.hasFocus, isTrue);
    });

    testWidgets('Escape closes the menu and the editor keeps focus', (
      WidgetTester tester,
    ) async {
      // Escape only reaches `_handlePreviewKeyEvent` through the editor's own
      // FocusNode, so the key path always starts with the editor focused and
      // the `onHide` refocus is a no-op there; the guard pins the end state.
      final _Host h = await _pump(tester);
      await _rightClickEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(h.editorFocus.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(find.byKey(_menuKey), findsNothing);
      expect(h.editorFocus.hasFocus, isTrue);
    });

    testWidgets('the action keeps the focus it takes: the menu hides first '
        '(contextMenuHandler.ts:166-168)', (WidgetTester tester) async {
      final _Host h = await _pump(tester, focusEditor: false);
      await _rightClickEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);

      // The menu carries more contributions than fit the 240px host, so the
      // trailing Command Palette action has to be scrolled into view first
      // (same as `contextmenu_upstream_test.dart`).
      await tester.scrollUntilVisible(
        find.text('显示并运行命令'),
        60,
        scrollable: find.descendant(
          of: find.byKey(_menuKey),
          matching: find.byType(Scrollable),
        ),
      );
      // Command Palette opens the quick access overlay, which focuses its
      // own input after the menu is gone; the `onHide` refocus must not run
      // afterwards and steal that focus back.
      await tester.tap(find.text('显示并运行命令'));
      await tester.pump();

      expect(find.byKey(_menuKey), findsNothing);
      expect(FocusManager.instance.primaryFocus, isNot(same(h.editorFocus)));
      expect(h.editorFocus.hasFocus, isFalse);
    });
  });

  group('the workbench menu refocuses; the sticky menu keeps focus', () {
    testWidgets(
      'sticky menu: an outside press closes it and leaves focus where it was '
      '(no onHide in stickyScrollController.ts:411-419)',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          text: _nestedText,
          focusEditor: false,
          scrollIntoScope: true,
        );
        await _openStickyMenu(tester);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(find.byKey(_stickyScrollKey), findsOneWidget);
        expect(h.editorFocus.hasFocus, isFalse);

        final Offset outside = _outsideTheMenu(
          tester,
          find.byKey(_stickyMenuKey),
        );
        await tester.tapAt(outside);
        await tester.pump();

        expect(find.byKey(_stickyMenuKey), findsNothing);
        // Upstream's sticky show path passes no `onHide`, so the only focus
        // handling is `focusToReturn` (`contextMenuHandler.ts:155-157`) — the
        // element focused when the menu opened, i.e. here the host sentinel.
        expect(h.hostFocus.hasFocus, isTrue);
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'sticky menu: choosing the item closes it and leaves focus where it was',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          text: _nestedText,
          focusEditor: false,
          scrollIntoScope: true,
        );
        await _openStickyMenu(tester);
        expect(find.byKey(_stickyMenuKey), findsOneWidget);
        expect(h.editorFocus.hasFocus, isFalse);

        await tester.tap(find.text('Sticky Scroll'));
        await tester.pump();

        expect(find.byKey(_stickyMenuKey), findsNothing);
        expect(h.controller.options.stickyScroll, isFalse);
        expect(h.hostFocus.hasFocus, isTrue);
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'workbench scrollbar menu: outside press closes it and focuses the editor',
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
        expect(h.editorFocus.hasFocus, isFalse);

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

    testWidgets(
      'workbench scrollbar menu: choosing an item closes it and focuses the editor',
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
        expect(h.editorFocus.hasFocus, isFalse);

        await tester.tap(
          find.byKey(
            const ValueKey<String>('monaco-scrollbar-context-menu-item-0'),
          ),
        );
        await tester.pump();

        expect(find.byKey(_scrollbarMenuKey), findsNothing);
        expect(h.editorFocus.hasFocus, isTrue);
      },
    );
  });

  group('focus does not move where there is no menu hide', () {
    testWidgets(
      'closing only the side popup keeps focus; the parent menu stays open '
      '(menu.ts:915-930)',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          text: _linesText,
          focusEditor: false,
          workbenchScrollbarContextMenu: true,
          width: 900,
          // A short host makes the parent menu scrollable, so the wheel below
          // really produces the `ScrollUpdateNotification` that closes the
          // side popup (`menu.ts:884-895`), as in the wave174 submenu suite.
          height: 100,
        );
        await _openWorkbenchScrollbarMenu(tester);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
        expect(h.editorFocus.hasFocus, isFalse);

        await tester.tap(
          find.byKey(
            ValueKey<String>(
              'monaco-scrollbar-context-menu-item-$_sizeTriggerIndex',
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(_submenuKey), findsOneWidget);

        // Scrolling the parent menu closes the popup only — no `onHide`, so
        // focus must stay where it is.
        final Rect menu = tester.getRect(find.byKey(_scrollbarMenuKey));
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: menu.center,
            scrollDelta: const Offset(0, 40),
          ),
        );
        await tester.pump();

        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
        expect(h.hostFocus.hasFocus, isTrue);
        expect(h.editorFocus.hasFocus, isFalse);

        // ...and closing the *menu* afterwards does refocus the editor.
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

    testWidgets(
      'losing focus while a menu is open hides it without taking focus back '
      '(contextMenuHandler.ts:83,155-157)',
      (WidgetTester tester) async {
        final _Host h = await _pump(tester);
        await _rightClickEditor(tester);
        expect(find.byKey(_menuKey), findsOneWidget);
        expect(h.editorFocus.hasFocus, isTrue);

        // The port closes the menu when focus leaves, like `menu.onDidBlur`;
        // unlike the workbench menu's unconditional `editor.focus()` the
        // focus must stay with whatever took it.
        h.hostFocus.requestFocus();
        await tester.pump();

        expect(find.byKey(_menuKey), findsNothing);
        expect(h.hostFocus.hasFocus, isTrue);
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'editor.contextmenu: false never opens a menu and never refocuses',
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
        expect(h.hostFocus.hasFocus, isTrue);
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );
  });

  group('dispose while a menu is open (contextmenu.ts:387-393)', () {
    testWidgets(
      'tearing the widget down with the editor menu open leaves no menu, '
      'no exception and no pending timer',
      (WidgetTester tester) async {
        final _Host h = await _pump(tester);
        await _rightClickEditor(tester);
        expect(find.byKey(_menuKey), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(find.byKey(_menuKey), findsNothing);
        expect(tester.takeException(), isNull);
        // No focus is left pointing into the torn-down editor either.
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets(
      'tearing the widget down with the workbench menu, its side popup and a '
      'pending hover scheduler open leaves nothing behind',
      (WidgetTester tester) async {
        final _Host h = await _pump(
          tester,
          text: _linesText,
          workbenchScrollbarContextMenu: true,
          width: 900,
        );
        await _openWorkbenchScrollbarMenu(tester);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

        // Hover the "Vertical size" row: its 250ms show scheduler is pending
        // when the tree goes away.
        final TestPointer pointer = TestPointer(3, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(
            tester.getCenter(
              find.byKey(
                ValueKey<String>(
                  'monaco-scrollbar-context-menu-item-$_sizeTriggerIndex',
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(find.byKey(_scrollbarMenuKey), findsNothing);
        expect(find.byKey(_submenuKey), findsNothing);
        expect(tester.takeException(), isNull);
        expect(h.editorFocus.hasFocus, isFalse);
      },
    );

    testWidgets('the host can take focus again after the editor is disposed', (
      WidgetTester tester,
    ) async {
      await _pump(tester);
      await _rightClickEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);

      final FocusNode replacement = FocusNode();
      addTearDown(replacement.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: Focus(
                focusNode: replacement,
                child: const SizedBox(width: 80, height: 24),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      replacement.requestFocus();
      await tester.pump();

      expect(find.byKey(_menuKey), findsNothing);
      expect(replacement.hasPrimaryFocus, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
