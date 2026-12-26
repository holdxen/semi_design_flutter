// Upstream-derived behaviour for the `SCROLLBAR` branch of `contrib/contextmenu`
// (MON-F-11 open issue: "滚动条专用右键菜单" / "需 MonacoEditorView scrollbar 右键
// 回调").
//
// Reference: `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts`
// (bfbf12b35b9):
//  * `_onContextMenu` first handles `editor.contextmenu: false` (focus + move the
//    cursor to `e.target.position` when no selection contains it), then calls
//    `preventDefault()`/`stopPropagation()` and dispatches on the target type:
//    `if (e.target.type === MouseTargetType.SCROLLBAR) return
//    this._showScrollbarContextMenu(e.event);`
//  * `_showScrollbarContextMenu` is **not** `MenuId.EditorContext`. It builds its
//    own minimap-settings menu from `IConfigurationService` ("Minimap",
//    "Render Characters", "Vertical size", "Slider", "Side"), and it returns
//    immediately for a standalone editor:
//    `if (isStandaloneEditorWorkspace(this._workspaceContextService.getWorkspace())) return;`
//    (upstream commit d2f8c4f7bc7 "Do not show minimap context menu in standalone
//    editor (#175395)"; present in Monaco's bundled
//    `monaco-editor-core/esm/vs/editor/contrib/contextmenu/browser/contextmenu.js`).
//  * `mouseTarget.ts` `_hitTestScrollbar` / `_hitTestMinimap` create the target as
//    `MouseTarget.createScrollbar(element, mouseColumn, position)` where
//    `position = Position(getLineNumberAtVerticalOffset(mouseVerticalOffset),
//    getLineMaxColumn(lineNumber))`. The overview ruler is part of that scrollbar
//    hit test.
//
// This port is the standalone editor (`monaco.create`; no workspace or
// configuration service, and the minimap options that menu writes are not
// rendered), so the derived contract is:
//  * a scrollbar / overview-ruler / minimap secondary press never opens
//    `MenuId.EditorContext`, never moves the cursor and never scrolls;
//  * an already open menu closes on that press (upstream's context view hides on
//    an outside click);
//  * with `editor.contextmenu: false` the option branch runs instead and the
//    editor focuses, moving the cursor to the scrollbar target position.
//
// The port therefore has no scrollbar-specific menu items to check: the upstream
// minimap settings menu is workbench-only and is suppressed for the standalone
// editor this widget ports.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _horizontalBarKey = ValueKey<String>(
  'editor-horizontal-scrollbar',
);
const ValueKey<String> _minimapKey = ValueKey<String>('monaco-minimap');

String _document(int lines) {
  final StringBuffer buffer = StringBuffer();
  for (int i = 1; i <= lines; i++) {
    buffer.writeln('line $i');
  }
  return buffer.toString();
}

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  String text = 'abc',
  MonacoEditorOptions? options,
  FocusNode? focus,
  EditorScrollState? scroll,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
  );
  final FocusNode effectiveFocus = focus ?? FocusNode();
  addTearDown(controller.dispose);
  if (focus == null) addTearDown(effectiveFocus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: effectiveFocus,
        scrollState: scroll,
      ),
      height: height,
    ),
  );
  await tester.pump();
  effectiveFocus.requestFocus();
  await tester.pump();
  return controller;
}

Future<void> _openWithKeyboard(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.f10);
}

/// Hovers the editor with a mouse pointer so the `auto` scrollbars reveal
/// (upstream `ScrollableElement._onMouseOver`). Without this the bar is
/// `pointer-events: none` and a press would land on the text instead.
Future<void> _hoverEditor(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor))),
  );
  await tester.pump();
}

/// Right-clicks the given bar near its leading edge, which maps to the first
/// visible line without depending on the measured line height.
Future<void> _rightClickNearTop(WidgetTester tester, Finder bar) async {
  await _hoverEditor(tester);
  final Rect rect = tester.getRect(bar);
  await rightClickAt(tester, Offset(rect.center.dx, rect.top + 4));
}

void main() {
  testWidgets(
    'scrollbar press never opens MenuId.EditorContext and never moves the cursor',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
        focus: focus,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(40, 2)),
      ]);
      await tester.pump();
      // Moving the caret reveals it, so the scrollbar press starts from a
      // non-zero offset; the press itself must not change it.
      final double scrollTopBefore = scroll.scrollTop;
      // The standalone scrollbar branch neither focuses nor reveals; only the
      // `editor.contextmenu: false` branch calls `focus()` upstream.
      focus.unfocus();
      await tester.pump();
      expect(focus.hasFocus, isFalse);

      final Finder verticalBar = find.byKey(_verticalBarKey);
      expect(verticalBar, findsOneWidget);
      await _rightClickNearTop(tester, verticalBar);

      // Upstream dispatches the SCROLLBAR target before the text branch, so the
      // context menu is not `MenuId.EditorContext` and the text branch's
      // `setPosition` never runs.
      expect(find.byKey(_menuKey), findsNothing);
      expect(controller.primarySelection.startLineNumber, 40);
      expect(controller.primarySelection.startColumn, 2);
      // Clipboard items of the editor menu are absent.
      expect(find.text('剪切'), findsNothing);
      expect(find.text('复制'), findsNothing);
      // Neither the scroll offset nor focus changes in the standalone branch.
      expect(scroll.scrollTop, scrollTopBefore);
      expect(focus.hasFocus, isFalse);
      expect(
        find.byType(SemiCodeEditor),
        findsOneWidget,
        reason: 'the editor is still on screen',
      );
    },
  );

  testWidgets('horizontal scrollbar press is the same inert SCROLLBAR target', (
    WidgetTester tester,
  ) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    // One line wider than the viewport so the horizontal bar is drawn; without
    // word wrap the bar maps the press to the bottom line of the viewport.
    final MonacoEditorController controller = await _pump(
      tester,
      text: '${'x' * 220}\nsecond line',
      scroll: scroll,
    );
    expect(controller.primarySelection.startLineNumber, 1);

    final Finder horizontalBar = find.byKey(_horizontalBarKey);
    expect(horizontalBar, findsOneWidget);
    await _hoverEditor(tester);
    final Rect rect = tester.getRect(horizontalBar);
    await rightClickAt(tester, rect.center);

    expect(find.byKey(_menuKey), findsNothing);
    expect(controller.primarySelection.startLineNumber, 1);
    expect(controller.primarySelection.startColumn, 1);
    expect(scroll.scrollLeft, 0);
  });

  testWidgets(
    'minimap press is classified as SCROLLBAR: no menu, no jump, no cursor move',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(200),
        scroll: scroll,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(3, 1)),
      ]);
      await tester.pump();

      final Finder minimap = find.byKey(_minimapKey);
      expect(minimap, findsOneWidget);
      await rightClickAt(tester, tester.getRect(minimap).center);

      // A primary press would centre the clicked minimap line; the secondary
      // press stays a context-menu event (`_hitTestMinimap` ->
      // `fulfillScrollbar`) and the standalone scrollbar branch returns.
      expect(find.byKey(_menuKey), findsNothing);
      expect(controller.primarySelection.startLineNumber, 3);
      expect(controller.primarySelection.startColumn, 1);
      expect(scroll.scrollTop, 0);
    },
  );

  testWidgets(
    'contextmenu: false focuses and moves the cursor to the scrollbar target position',
    (WidgetTester tester) async {
      final FocusNode focus = FocusNode();
      addTearDown(focus.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        focus: focus,
        text: _document(60),
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'contextmenu': false},
        ),
      );
      focus.unfocus();
      await tester.pump();
      expect(focus.hasFocus, isFalse);

      final Finder verticalBar = find.byKey(_verticalBarKey);
      expect(verticalBar, findsOneWidget);
      await _rightClickNearTop(tester, verticalBar);

      // The option check runs before the target-type dispatch upstream:
      // `focus()` + `setPosition` unless the selection contains the position.
      expect(focus.hasFocus, isTrue);
      expect(find.byKey(_menuKey), findsNothing);
      final Selection selection = controller.primarySelection;
      expect(
        selection.startColumn,
        controller.model.getLineMaxColumn(selection.startLineNumber),
        reason: '`MouseTarget.createScrollbar` uses the line max column',
      );
      expect(selection.startLineNumber, 1);
    },
  );

  testWidgets('contextmenu: false moves the cursor for a minimap press too', (
    WidgetTester tester,
  ) async {
    final FocusNode focus = FocusNode();
    addTearDown(focus.dispose);
    final MonacoEditorController controller = await _pump(
      tester,
      focus: focus,
      text: _document(200),
      options: MonacoEditorOptions(
        extraOptions: const <String, Object?>{'contextmenu': false},
      ),
    );
    focus.unfocus();
    await tester.pump();
    expect(focus.hasFocus, isFalse);

    final Finder minimap = find.byKey(_minimapKey);
    expect(minimap, findsOneWidget);
    final Rect rect = tester.getRect(minimap);
    await rightClickAt(tester, Offset(rect.center.dx, rect.top + 8));

    expect(focus.hasFocus, isTrue);
    expect(find.byKey(_menuKey), findsNothing);
    final Selection selection = controller.primarySelection;
    expect(selection.startLineNumber, 1);
    expect(
      selection.startColumn,
      controller.model.getLineMaxColumn(selection.startLineNumber),
      reason: '`_hitTestMinimap` uses the line max column',
    );
  });

  testWidgets(
    'an open editor menu closes when the scrollbar is right-clicked',
    (WidgetTester tester) async {
      await _pump(tester, text: _document(60));
      await _openWithKeyboard(tester);
      expect(find.byKey(_menuKey), findsOneWidget);

      final Finder verticalBar = find.byKey(_verticalBarKey);
      expect(verticalBar, findsOneWidget);
      await _rightClickNearTop(tester, verticalBar);

      // Upstream's context view hides on an outside click, and the scrollbar is
      // outside the open menu.
      expect(find.byKey(_menuKey), findsNothing);
    },
  );
}
