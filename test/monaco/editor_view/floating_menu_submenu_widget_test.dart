// Floating-toolbar submenu behaviour (`contrib/floatingMenu`, MON-F-19,
// wave175): a submenu entry (`ISubmenuItem` → `SubmenuItemAction`) renders as
// ONE toolbar button whose children open as a nested side popup placed by the
// wave-174 `calculateSubmenuMenuLayout` helper.
//
// Upstream references (VS Code @ bfbf12b35b9, 1.148.0):
//   * `src/vs/platform/actions/common/menuService.ts:220-225` one
//     `SubmenuItemAction` per contributed submenu item, children flattened
//     with `Separator.join` (`:222`), dropped when empty (`:223`);
//   * `src/vs/platform/actions/browser/menuEntryActionViewItem.ts:671-690`
//     `createActionViewItem` → `SubmenuEntryActionViewItem`
//     (`:392-409`, `menuAsChild: false` → a side popup), opened on press via
//     `DropdownMenu` `MOUSE_DOWN`/`Tap` (`base/browser/ui/dropdown/
//     dropdown.ts:63-80`) — NOT on hover (hover expand is context-menu-only,
//     `base/browser/ui/menu/menu.ts:812-827`);
//   * `src/vs/base/browser/ui/toolbar/toolbar.ts:171-193` the fallback also
//     renders a `SubmenuAction` as a `DropdownMenuActionViewItem`;
//   * trigger label: `dropdownActionViewItem.ts:127-148` renders the title
//     only; the keybinding provider feeds the dropdown's rows (`:105-110`);
//   * placement: `base/browser/ui/menu/menu.ts:932-957`
//     `calculateSubmenuMenuLayout`, ported in
//     `lib/src/monaco/editor_view/menu_submenu_layout.dart` (wave174) and
//     reused here for the popup's `Positioned` geometry.
//
// The popup wiring lives in `semi_code_editor.dart` (temporary hunk, see
// `/tmp/wave175-bi-semi.diff`); this file is red until that hunk is merged.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

const ValueKey<String> _menuKey = ValueKey<String>('monaco-floating-menu');
const ValueKey<String> _popupKey = ValueKey<String>(
  'monaco-floating-menu-submenu',
);
const ValueKey<String> _barrierKey = ValueKey<String>(
  'monaco-floating-menu-submenu-barrier',
);

ValueKey<String> _actionKey(String id) =>
    ValueKey<String>('monaco-floating-menu-action-$id');

ValueKey<String> _childKey(String id) =>
    ValueKey<String>('monaco-floating-menu-submenu-item-$id');

ValueKey<String> _childSeparatorKey(int index) =>
    ValueKey<String>('monaco-floating-menu-submenu-separator-$index');

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  required FloatingMenuConfig floatingMenu,
  String text = 'foo bar',
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 640,
          height: 320,
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            theme: SemiCodeTheme.vs,
            floatingMenu: floatingMenu,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

/// Two plain actions plus a `z`-group submenu with two child groups
/// (`g1` x2, `g2` x1) — enough to prove sorting, separators and the popup.
FloatingMenuConfig _config({String? childWhen, void Function()? onChildC}) =>
    FloatingMenuConfig(
      actions: <FloatingMenuAction>[
        FloatingMenuAction(id: 'test.first', label: 'First'),
        // The id is a real command with a derived keybinding: the trigger must
        // still render the bare title (no `label (keybinding)` suffix).
        FloatingMenuAction(
          id: 'editor.action.quickCommand',
          label: 'More',
          group: 'z',
          submenu: <FloatingMenuAction>[
            FloatingMenuAction(
              id: 'test.child.a',
              label: 'Child A',
              group: 'g1',
              when: childWhen,
            ),
            FloatingMenuAction(
              id: 'test.child.b',
              label: 'Child B',
              group: 'g1',
              when: childWhen,
            ),
            FloatingMenuAction(
              id: 'test.child.c',
              label: 'Child C',
              group: 'g2',
              when: childWhen,
              onInvoke: onChildC,
            ),
          ],
        ),
      ],
    );

Future<void> _openSubmenu(WidgetTester tester) async {
  await tester.tap(find.byKey(_actionKey('editor.action.quickCommand')));
  await tester.pump();
}

void main() {
  group('floating toolbar submenu (SubmenuItemAction → nested side popup)', () {
    testWidgets('tapping the submenu button opens the children as a side popup '
        'placed by calculateSubmenuMenuLayout (menu.ts:932-957)', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester, floatingMenu: _config());
      expect(find.byKey(_popupKey), findsNothing);

      await _openSubmenu(tester);

      expect(find.byKey(_popupKey), findsOneWidget);
      expect(find.text('Child A'), findsOneWidget);
      expect(find.text('Child B'), findsOneWidget);
      expect(find.text('Child C'), findsOneWidget);

      final Rect popup = tester.getRect(find.byKey(_popupKey));
      final Rect trigger = tester.getRect(
        find.byKey(_actionKey('editor.action.quickCommand')),
      );
      final Rect editor = tester.getRect(find.byType(SemiCodeEditor));

      // Horizontal: the trigger hugs the bottom-right edge, so there is
      // no room to its right — the helper's second branch places the popup
      // so that `popup.left = trigger.left - popup.width`
      // (`submenuLayoutAxis`, `menu.ts:66-87` port), i.e. the popup's
      // right edge ends exactly at the trigger's left edge (the same
      // Left flip wave174 pins for the context-menu submenu).
      expect(popup.right, closeTo(trigger.left, 0.5));
      // Vertical: the popup would fall past the bottom edge, so it flips
      // up and the `:952-956` alignment shifts it down by the trigger
      // height — its bottom edge lands exactly on the trigger's bottom.
      expect(popup.bottom, closeTo(trigger.bottom, 0.5));
      // And it stays inside the viewport, the helper's other guarantee.
      expect(popup.left, greaterThanOrEqualTo(editor.left - 0.5));
      expect(popup.right, lessThanOrEqualTo(editor.right + 0.5));
      expect(popup.top, greaterThanOrEqualTo(editor.top - 0.5));
      expect(popup.bottom, lessThanOrEqualTo(editor.bottom + 0.5));
      expect(popup.width, 196);
    });

    testWidgets('a child row runs its action and closes the popup', (
      WidgetTester tester,
    ) async {
      int invoked = 0;
      await _pumpEditor(
        tester,
        floatingMenu: _config(onChildC: () => invoked++),
      );
      await _openSubmenu(tester);
      expect(find.byKey(_popupKey), findsOneWidget);

      await tester.tap(find.byKey(_childKey('test.child.c')));
      await tester.pump();

      expect(invoked, 1);
      expect(find.byKey(_popupKey), findsNothing);
      // The toolbar itself stays (upstream's dropdown close does not
      // touch the overlay widget).
      expect(find.byKey(_menuKey), findsOneWidget);
    });

    testWidgets('child groups are separated inside the popup '
        '(Separator.join, menuService.ts:222)', (WidgetTester tester) async {
      await _pumpEditor(tester, floatingMenu: _config());
      await _openSubmenu(tester);

      // Two child groups (`g1`, `g2`) → exactly one separator between
      // them; rows of one group never gain one.
      expect(find.byKey(_childSeparatorKey(0)), findsOneWidget);
      expect(find.byKey(_childSeparatorKey(1)), findsNothing);
    });

    testWidgets(
      'an outside tap closes the popup (dropdown context-view dismiss)',
      (WidgetTester tester) async {
        await _pumpEditor(tester, floatingMenu: _config());
        await _openSubmenu(tester);
        expect(find.byKey(_popupKey), findsOneWidget);
        // The outside-press dismiss layer covers the viewport while the popup
        // is open.
        expect(find.byKey(_barrierKey), findsOneWidget);

        final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
        await tester.tapAt(Offset(editor.center.dx, editor.center.dy));
        await tester.pump();

        expect(find.byKey(_popupKey), findsNothing);
        expect(find.byKey(_barrierKey), findsNothing);
        expect(find.byKey(_menuKey), findsOneWidget);
      },
    );

    testWidgets(
      'the trigger renders the bare title, never `label (keybinding)`',
      (WidgetTester tester) async {
        await _pumpEditor(tester, floatingMenu: _config());
        // `editor.action.quickCommand` has a derived keybinding, so a plain
        // action would compose `label (keybinding)`; the submenu trigger
        // must not (`dropdownActionViewItem.ts:127-148` renders the label
        // only — keybindings belong to the dropdown's rows).
        expect(
          find.descendant(
            of: find.byKey(_actionKey('editor.action.quickCommand')),
            matching: find.byType(Text),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(_actionKey('editor.action.quickCommand')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          'More',
        );
      },
    );

    testWidgets('a submenu with no visible child renders no button at all '
        '(menuService.ts:223)', (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        floatingMenu: _config(childWhen: 'unknownContextKey'),
      );
      // The `SubmenuItemAction` is never created, so the button is gone —
      // but the rest of the toolbar still renders.
      expect(
        find.byKey(_actionKey('editor.action.quickCommand')),
        findsNothing,
      );
      expect(find.byKey(_actionKey('test.first')), findsOneWidget);
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.byKey(_popupKey), findsNothing);
    });
  });
}
