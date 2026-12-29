// Upstream-derived coverage for the nested context-menu submenu as a *side
// popup* with the 250ms hover expand (audit `MON-F-11 contextmenu`, residual
// "嵌套菜单侧向弹出与 250ms 悬停展开"). Sources (VS Code HEAD `bfbf12b35b9`):
//
//  * `src/vs/base/browser/ui/menu/menu.ts` `SubmenuMenuActionViewItem`
//    (`:792-935`): `:810` default expand Right/Below; `:812-818` the 250ms
//    `showScheduler` that only acts while `mouseOver`; `:819-827` the 750ms
//    `hideScheduler` that only acts while the submenu is still the active
//    one; `:835-840` the `monaco-submenu-item` class plus the
//    `submenu-indicator` span rendered with `Codicon.menuSubmenu`;
//    `:845-852` RightArrow/Enter opens immediately with the first entry
//    selected; `:884-895` a scroll of the *parent* menu closes the submenu;
//    `:932-957` `calculateSubmenuMenuLayout` places the popup and flips it
//    at the window edge; `:991-1002` LeftArrow closes only the submenu.
//
// The widget-free decision/layout logic lives in
// `lib/src/monaco/editor_view/menu_submenu_layout.dart` and is covered by
// `menu_submenu_layout_test.dart`; this file covers the widget wiring in
// `semi_code_editor.dart`.
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_data.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _scrollbarMenuKey = ValueKey<String>(
  'monaco-scrollbar-context-menu',
);
const ValueKey<String> _submenuKey = ValueKey<String>(
  'monaco-scrollbar-context-submenu',
);
const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);
const ValueKey<String> _horizontalBarKey = ValueKey<String>(
  'editor-horizontal-scrollbar',
);

/// The "Vertical size" submenu trigger (row index 3: Minimap, separator,
/// Render Characters, Vertical size, ...).
const int _sizeTriggerIndex = 3;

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
  double height = 240,
  // A wide host keeps the viewport wide enough for the menu anchored at the
  // right edge to still have room for the popup to its left (upstream's flip
  // at `menu.ts:942-946` needs `entry.left >= submenu.width`); at the
  // default 500px the popup would fall into the "sad case" and cover the
  // menu itself.
  double width = 900,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final EditorScrollState scroll = EditorScrollState();
  addTearDown(scroll.dispose);
  final FocusNode focusNode = FocusNode();
  addTearDown(focusNode.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: focusNode,
        scrollState: scroll,
        workbenchScrollbarContextMenu: true,
      ),
      width: width,
      height: height,
    ),
  );
  await tester.pump();
  // Same as the existing context-menu suites: keyboard events need focus on
  // the editor to reach `_handleScrollbarContextMenuKey`.
  focusNode.requestFocus();
  await tester.pump();
  return controller;
}

/// Reveals the `auto` scrollbars (upstream `ScrollableElement._onMouseOver`)
/// and parks the virtual mouse at the editor center.
Future<void> _hoverEditor(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor))),
  );
  await tester.pump();
}

/// Right-clicks the vertical bar near its top edge: the menu anchors at the
/// right edge, which is what forces the submenu to flip Left.
Future<void> _openMenuAtTopOfVerticalBar(WidgetTester tester) async {
  await _hoverEditor(tester);
  final Rect rect = tester.getRect(find.byKey(_verticalBarKey));
  await rightClickAt(tester, Offset(rect.center.dx, rect.top + 4));
}

Finder _menuItem(int index) =>
    find.byKey(ValueKey<String>('monaco-scrollbar-context-menu-item-$index'));

Finder _submenuItem(int index) => find.byKey(
  ValueKey<String>('monaco-scrollbar-context-submenu-item-$index'),
);

Finder _indicator(int index) => find.byKey(
  ValueKey<String>('monaco-scrollbar-context-menu-submenu-indicator-$index'),
);

void main() {
  group('side popup placement (menu.ts:932-957, 810)', () {
    testWidgets(
      'opens beside the trigger and flips Left near the right edge',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
        expect(find.byKey(_submenuKey), findsNothing);

        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();

        final Rect popup = tester.getRect(find.byKey(_submenuKey));
        final Rect trigger = tester.getRect(
          _menuItem(_sizeTriggerIndex),
        );
        final Rect menu = tester.getRect(find.byKey(_scrollbarMenuKey));
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));

        // Not the old inline-below rendering: the popup starts at the
        // trigger's top edge (upstream aligns it with the trigger, "Below"
        // default) and sits beside the menu, not under the trigger row.
        expect(popup.top, closeTo(trigger.top, 2.0));
        expect(popup.top, lessThan(trigger.bottom));
        // Flipped Left: the trigger hugs the right edge, so there is no room
        // to the right and the popup ends exactly at the trigger's left edge.
        expect(popup.right, lessThanOrEqualTo(trigger.left + 0.5));
        expect(popup.right, greaterThan(editor.left));
        // ...and the flip keeps it inside the viewport.
        expect(popup.left, greaterThanOrEqualTo(editor.left - 0.5));
        expect(popup.right, lessThanOrEqualTo(editor.right + 0.5));
        expect(popup.bottom, lessThanOrEqualTo(editor.bottom + 0.5));
        // It paints above the parent menu (a later Stack child).
        expect(popup.right, lessThanOrEqualTo(menu.right + 0.5));
        expect(find.text('比例'), findsOneWidget);
        expect(find.text('填充'), findsOneWidget);
        expect(find.text('适应'), findsOneWidget);
      },
    );

    testWidgets(
      'expands to the Right when the trigger sits near the left edge',
      (WidgetTester tester) async {
        // One line wider than the viewport so the horizontal bar is drawn;
        // right-clicking it near the left edge anchors the menu there.
        await _pump(tester, text: '${'x' * 220}\nsecond line');
        await _hoverEditor(tester);
        final Rect bar = tester.getRect(find.byKey(_horizontalBarKey));
        await rightClickAt(tester, Offset(bar.left + 6, bar.top + 4));
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();

        final Rect popup = tester.getRect(find.byKey(_submenuKey));
        final Rect trigger = tester.getRect(
          _menuItem(_sizeTriggerIndex),
        );
        // Happy path: no room needed on the left, so the popup starts at the
        // trigger's right edge and keeps the trigger's top (`:936,949`).
        expect(popup.left, greaterThanOrEqualTo(trigger.right - 0.5));
        expect(popup.top, closeTo(trigger.top, 2.0));
      },
    );

    testWidgets(
      'the trigger carries the codicon.menuSubmenu indicator',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);

        // `menu.ts:839`: `<span.submenu-indicator>` with
        // `Codicon.menuSubmenu`; the glyph is constant (the expanded state
        // is `aria-expanded`), so it is the codicon whether or not the
        // popup is open.
        final CodiconIcon closed = tester.widget<CodiconIcon>(
          _indicator(_sizeTriggerIndex),
        );
        expect(closed.icon, Codicon.menuSubmenu);

        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();
        final CodiconIcon opened = tester.widget<CodiconIcon>(
          _indicator(_sizeTriggerIndex),
        );
        expect(opened.icon, Codicon.menuSubmenu);
      },
    );

    testWidgets(
      'the selected popup row carries the menu selection background '
      '(monaco-submenu-item equivalent)',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);
        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();

        // `menu.ts:835` marks the trigger `monaco-submenu-item` and
        // `applyStyle` (`:1055-1067`) paints the selected entry with the
        // selection colors; the port's equivalent is the row whose
        // background is the menu selection color. Clicking opens with the
        // first entry selected (`createSubmenu(true)`).
        Container rowOf(int index) => tester.widget<Container>(
          find.descendant(of: _submenuItem(index), matching: find.byType(Container)),
        );
        expect(rowOf(0).color, isNotNull, reason: 'first entry selected');
        expect(rowOf(1).color, isNull);
        expect(rowOf(2).color, isNull);
      },
    );
  });

  group('hover timing (menu.ts:812-827)', () {
    testWidgets(
      'a trigger hover opens the popup only after 250ms, and not at all '
      'once the pointer leaves',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        final Offset triggerCenter = tester.getCenter(
          _menuItem(_sizeTriggerIndex),
        );
        final Offset neutral = Offset(
          tester.getRect(find.byType(SemiCodeEditor)).left + 4,
          tester.getRect(find.byType(SemiCodeEditor)).top + 4,
        );

        await tester.sendEventToBinding(pointer.hover(triggerCenter));
        await tester.pump();
        // No open before the delay (`menu.ts:817` 250ms).
        expect(find.byKey(_submenuKey), findsNothing);
        await tester.pump(const Duration(milliseconds: 249));
        expect(find.byKey(_submenuKey), findsNothing);
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byKey(_submenuKey), findsOneWidget);

        // Closing it again, then hovering but leaving before the deadline:
        // the run checks `mouseOver` (`:813`) and does nothing.
        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();
        expect(find.byKey(_submenuKey), findsNothing);

        await tester.sendEventToBinding(pointer.hover(triggerCenter));
        await tester.pump();
        await tester.sendEventToBinding(pointer.hover(neutral));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      },
    );

    testWidgets(
      'leaving the trigger hides the popup after 750ms while the menu stays '
      'open',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(tester.getCenter(_menuItem(_sizeTriggerIndex))),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(_submenuKey), findsOneWidget);

        // Leave the trigger for a neutral editor spot (the barrier keeps the
        // menu open; only the popup hides).
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        await tester.sendEventToBinding(
          pointer.hover(Offset(editor.left + 4, editor.top + 4)),
        );
        await tester.pump();
        expect(find.byKey(_submenuKey), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 749));
        expect(
          find.byKey(_submenuKey),
          findsOneWidget,
          reason: 'the 750ms hide has not elapsed yet',
        );
        await tester.pump(const Duration(milliseconds: 1));
        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      },
    );

    testWidgets(
      'entering the popup cancels the pending hide; leaving it schedules '
      'the hide again',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);
        final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          pointer.hover(tester.getCenter(_menuItem(_sizeTriggerIndex))),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byKey(_submenuKey), findsOneWidget);

        // Trigger -> popup: the exit schedules the hide, the enter cancels
        // it (upstream's `isAncestor(activeElement, element)` guard,
        // `:820-822`, with the popup as the trigger's DOM child).
        await tester.sendEventToBinding(
          pointer.hover(tester.getCenter(find.byKey(_submenuKey))),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(
          find.byKey(_submenuKey),
          findsOneWidget,
          reason: 'the hide must not fire while the pointer is inside',
        );

        // Leaving the popup (back to neutral) schedules it again.
        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        await tester.sendEventToBinding(
          pointer.hover(Offset(editor.left + 4, editor.top + 4)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 750));
        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      },
    );
  });

  group('interaction parity (menu.ts:845-852, 884-895, 991-1002)', () {
    testWidgets(
      'clicking the trigger opens immediately with the first entry '
      'selected, and Enter runs it',
      (WidgetTester tester) async {
        final MonacoEditorController controller = await _pump(
          tester,
          text: _document(60),
        );
        await _openMenuAtTopOfVerticalBar(tester);

        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();
        // Immediate — no 250ms wait on the click path (`onClick` ->
        // `createSubmenu(true)`, `menu.ts:907-913`).
        expect(find.byKey(_submenuKey), findsOneWidget);

        // First entry selected: Enter (no arrow in between) runs "比例".
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        final Map<String, Object?> minimap =
            (controller.options.extraOptions['minimap'] as Map)
                .cast<String, Object?>();
        expect(minimap['size'], 'proportional');
        expect(find.byKey(_scrollbarMenuKey), findsNothing);
      },
    );

    testWidgets(
      'Right opens the popup immediately, Left closes only the popup, '
      'Escape steps out one level at a time',
      (WidgetTester tester) async {
        await _pump(tester, text: _document(60));
        await _openMenuAtTopOfVerticalBar(tester);

        // Down x2: index 0 -> 2 (separator skipped) -> 3 (Vertical size).
        for (int i = 0; i < 2; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await tester.pump();
        }
        // `menu.ts:845-852`: RightArrow opens at once (no hover delay).
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(find.byKey(_submenuKey), findsOneWidget);

        // `menu.ts:991-1002`: LeftArrow closes only the submenu.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

        // Escape: submenu first, then the menu.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(find.byKey(_submenuKey), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_submenuKey), findsNothing);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_scrollbarMenuKey), findsNothing);
        expect(find.byKey(_menuKey), findsNothing);
      },
    );

    testWidgets(
      'scrolling the parent menu closes the popup but keeps the menu open '
      '(menu.ts:884-895)',
      (WidgetTester tester) async {
        // A short editor makes the 6-row menu itself scrollable
        // (maxHeight = viewportHeight - 10 = 90 < 169 of content).
        await _pump(tester, text: _document(60), height: 100);
        await _openMenuAtTopOfVerticalBar(tester);
        expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

        await tester.tap(_menuItem(_sizeTriggerIndex));
        await tester.pump();
        expect(find.byKey(_submenuKey), findsOneWidget);

        // A wheel over the parent menu scrolls it (`scrollTopChanged`), and
        // the parent's `onScroll` closes the submenu (`menu.ts:884-895`).
        // The barrier's wheel handler is *not* in this hit path (the menu is
        // the topmost child), so the menu itself stays open. The delta must
        // scroll forward: at offset 0 a negative delta is clamped away and
        // produces no `ScrollUpdateNotification` at all.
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
      },
    );
  });
}
