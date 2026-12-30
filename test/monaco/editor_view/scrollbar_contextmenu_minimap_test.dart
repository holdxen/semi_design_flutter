// Upstream-derived behaviour for the workbench (non-standalone) branch of the
// scrollbar context menu: `_showScrollbarContextMenu(anchor)` in
// `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts` (bfbf12b35b9):
//
//  * `_onContextMenu` checks `EditorOption.contextmenu` before dispatching on
//    the target type (`contextmenu.ts:88-97`), so `editor.contextmenu: false`
//    suppresses the menu and focuses + moves the caret to the scrollbar target;
//  * `MouseTargetType.SCROLLBAR` (both scrollbars and the minimap strip,
//    `mouseTarget.ts` `_hitTestScrollbar` / `_hitTestMinimap`) dispatches to
//    `_showScrollbarContextMenu(e.event)`;
//  * `_showScrollbarContextMenu` returns early for the standalone editor
//    (`contextmenu.ts:255-264`, `isStandaloneEditorWorkspace`), which is the
//    port's default (`SemiCodeEditor.workbenchScrollbarContextMenu == false`);
//  * the workbench branch builds its menu from `EditorOption.minimap`
//    (`contextmenu.ts:266-365`): "Minimap" checkbox (`editor.minimap.enabled`),
//    a `Separator` (`contextmenu.ts:311-320`), "Render Characters"
//    (`editor.minimap.renderCharacters`, enabled only while the minimap is
//    on), then the "Vertical size" (`editor.minimap.size`, Proportional/Fill/
//    Fit), "Slider" (`editor.minimap.showSlider`, Mouse Over/Always) and
//    "Side" (`editor.minimap.side`, Right/Left) submenus; each enum submenu
//    returns an inert plain action while the minimap is disabled
//    (`createEnumAction`, `contextmenu.ts:291-309`);
//  * `onHide` refocuses the editor (`contextmenu.ts:398-403`).
//
// The port enables the branch through
// `SemiCodeEditor.workbenchScrollbarContextMenu` (default false = standalone)
// and writes settings through `MonacoEditorOptions.extraOptions['minimap']`
// (the upstream-shaped nested `editor.minimap` option map read by
// `_minimapOption`), mirroring `configurationService.updateValue`.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_minimap.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _scrollbarMenuKey = ValueKey<String>(
  'monaco-scrollbar-context-menu',
);
const ValueKey<String> _scrollbarMenuBarrierKey = ValueKey<String>(
  'monaco-scrollbar-context-menu-barrier',
);
const ValueKey<String> _separatorKey = ValueKey<String>(
  'monaco-scrollbar-context-menu-separator',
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
  bool workbenchScrollbarContextMenu = true,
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
        workbenchScrollbarContextMenu: workbenchScrollbarContextMenu,
      ),
      height: height,
    ),
  );
  await tester.pump();
  effectiveFocus.requestFocus();
  await tester.pump();
  return controller;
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

Finder _menuItem(int index) =>
    find.byKey(ValueKey<String>('monaco-scrollbar-context-menu-item-$index'));

Finder _submenuItem(int index) => find.byKey(
  ValueKey<String>('monaco-scrollbar-context-submenu-item-$index'),
);

Finder _check(int index) =>
    find.byKey(ValueKey<String>('monaco-scrollbar-context-menu-check-$index'));

Finder _submenuCheck(int index) => find.byKey(
  ValueKey<String>('monaco-scrollbar-context-submenu-check-$index'),
);

/// The original nested `editor.minimap` map the menu writes through
/// `MonacoEditorOptions.extraOptions['minimap']`.
Map<String, Object?> _minimapMap(MonacoEditorController controller) {
  final Object? raw = controller.options.extraOptions['minimap'];
  return raw is Map
      ? <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in raw.entries)
            '${entry.key}': entry.value,
        }
      : const <String, Object?>{};
}

void main() {
  testWidgets(
    'standalone default keeps the inert SCROLLBAR branch: no menu at all',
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
        workbenchScrollbarContextMenu: false,
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(40, 2)),
      ]);
      await tester.pump();
      focus.unfocus();
      await tester.pump();

      final Finder verticalBar = find.byKey(_verticalBarKey);
      expect(verticalBar, findsOneWidget);
      await _rightClickNearTop(tester, verticalBar);

      // `isStandaloneEditorWorkspace` early return: no scrollbar minimap
      // menu, no EditorContext menu, no cursor move, no focus grab.
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      expect(find.byKey(_menuKey), findsNothing);
      expect(controller.primarySelection.startLineNumber, 40);
      expect(controller.primarySelection.startColumn, 2);
      expect(focus.hasFocus, isFalse);
    },
  );

  testWidgets(
    'workbench branch opens the minimap settings menu at the scrollbar press '
    'with upstream items, separator and check marks',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
      );
      expect(controller.options.minimap, isTrue);

      final Finder verticalBar = find.byKey(_verticalBarKey);
      expect(verticalBar, findsOneWidget);
      await _rightClickNearTop(tester, verticalBar);

      // The scrollbar menu is not `MenuId.EditorContext`.
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(find.byKey(_menuKey), findsNothing);
      // `contextmenu.ts:312-362` labels, localized like the port's context
      // menu: Minimap, separator, Render Characters, Vertical size, Slider,
      // Side.
      expect(find.text('小地图'), findsOneWidget);
      expect(find.byKey(_separatorKey), findsOneWidget);
      expect(find.text('渲染字符'), findsOneWidget);
      expect(find.text('垂直大小'), findsOneWidget);
      expect(find.text('滑块'), findsOneWidget);
      expect(find.text('边侧'), findsOneWidget);
      // Minimap + Render Characters are checked (enabled/renderCharacters
      // both default true, `editorOptions.ts:3582-3583,3587`).
      expect(_check(0), findsOneWidget);
      expect(_check(2), findsOneWidget);
      // No submenu is open until its trigger is chosen.
      expect(find.byKey(_submenuKey), findsNothing);
      // The press leaves the selection alone (upstream only moves the cursor
      // on the editor context menu branch, not the scrollbar branch).
      expect(
        controller.primarySelection,
        Selection.collapsed(const Position(1, 1)),
      );
      // The menu is anchored at the pointer, clamped inside the editor.
      // (The press was at the top edge, so the vertical anchor is not
      // clamped; the horizontal one is clamped by the right edge.)
      final Rect menuRect = tester.getRect(find.byKey(_scrollbarMenuKey));
      final Rect editorRect = tester.getRect(find.byType(SemiCodeEditor));
      expect(menuRect.top, closeTo(4.0, 0.5));
      expect(menuRect.left, greaterThanOrEqualTo(editorRect.left - 0.5));
      expect(menuRect.right, lessThanOrEqualTo(editorRect.right + 0.5));
      expect(menuRect.top, greaterThanOrEqualTo(editorRect.top - 0.5));
      expect(menuRect.bottom, lessThanOrEqualTo(editorRect.bottom + 0.5));
    },
  );

  testWidgets(
    'tapping Minimap flips editor.minimap.enabled and closes the menu',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
      );
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

      await tester.tap(find.text('小地图'));
      await tester.pump();

      // `updateValue('editor.minimap.enabled', !minimapOptions.enabled)`:
      // the nested map carries the new value and the typed field mirrors it.
      expect(_minimapMap(controller)['enabled'], isFalse);
      expect(controller.options.minimap, isFalse);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      // The minimap strip is gone after the option write.
      expect(find.byKey(_minimapKey), findsNothing);

      // Reopen: the minimap entry is unchecked now and the enum entries are
      // inert (`createEnumAction` disabled branch).
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(_check(0), findsNothing);
      expect(
        tester.widget<InkWell>(_menuItem(2)).onTap,
        isNull,
        reason: 'Render Characters is disabled while minimap is off',
      );
      expect(tester.widget<InkWell>(_menuItem(3)).onTap, isNull);
      expect(tester.widget<InkWell>(_menuItem(4)).onTap, isNull);
      expect(tester.widget<InkWell>(_menuItem(5)).onTap, isNull);
      // Tapping a disabled entry does nothing and does not close the menu.
      await tester.tap(_menuItem(3), warnIfMissed: false);
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(_minimapMap(controller).containsKey('size'), isFalse);
    },
  );

  testWidgets(
    'Render Characters toggle writes editor.minimap.renderCharacters and '
    'closes the menu',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
      );
      expect(
        controller.options.minimap,
        isTrue,
        reason: 'the default minimap is enabled',
      );
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(_check(2), findsOneWidget);

      await tester.tap(find.text('渲染字符'));
      await tester.pump();

      expect(_minimapMap(controller)['renderCharacters'], isFalse);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      // The option write reaches the minimap widget.
      final EditorMinimap minimap = tester.widget<EditorMinimap>(
        find.byType(EditorMinimap),
      );
      expect(minimap.renderCharacters, isFalse);

      // Reopen: unchecked now.
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(_check(2), findsNothing);
      expect(_menuItem(2), findsOneWidget);
    },
  );

  testWidgets('Vertical size submenu selects proportional/fill/fit and writes '
      'editor.minimap.size', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final MonacoEditorController controller = await _pump(
      tester,
      text: _document(60),
      scroll: scroll,
    );
    await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
    expect(find.byKey(_submenuKey), findsNothing);

    // The trigger is a submenu entry; tapping it opens the side-popup
    // submenu instead of closing the menu.
    await tester.tap(_menuItem(3));
    await tester.pump();
    expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
    expect(find.byKey(_submenuKey), findsOneWidget);
    expect(find.text('比例'), findsOneWidget);
    expect(find.text('填充'), findsOneWidget);
    expect(find.text('适应'), findsOneWidget);
    // `proportional` is the default (`editorOptions.ts:3579`).
    expect(_submenuCheck(0), findsOneWidget);
    expect(_submenuCheck(1), findsNothing);
    expect(controller.options.extraOptions['minimap'], isNull);

    await tester.tap(_submenuItem(1)); // Fill
    await tester.pump();
    expect(_minimapMap(controller)['size'], 'fill');
    expect(find.byKey(_scrollbarMenuKey), findsNothing);

    // Reopen: submenu closed, and the Size submenu now marks `fill`.
    await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
    await tester.tap(_menuItem(3));
    await tester.pump();
    expect(_submenuCheck(0), findsNothing);
    expect(_submenuCheck(1), findsOneWidget);
    await tester.tap(_submenuItem(2)); // Fit
    await tester.pump();
    expect(_minimapMap(controller)['size'], 'fit');
    expect(
      tester.widget<EditorMinimap>(find.byType(EditorMinimap)).size,
      MinimapSize.fit,
    );
  });

  testWidgets('Slider and Side submenus write editor.minimap.showSlider and '
      'editor.minimap.side', (WidgetTester tester) async {
    final EditorScrollState scroll = EditorScrollState();
    addTearDown(scroll.dispose);
    final MonacoEditorController controller = await _pump(
      tester,
      text: _document(60),
      scroll: scroll,
    );
    await _rightClickNearTop(tester, find.byKey(_verticalBarKey));

    // Slider: Mouse Over (default) / Always.
    await tester.tap(_menuItem(4));
    await tester.pump();
    expect(find.text('鼠标悬停时'), findsOneWidget);
    expect(find.text('始终'), findsOneWidget);
    expect(_submenuCheck(0), findsOneWidget);
    await tester.tap(_submenuItem(1));
    await tester.pump();
    expect(_minimapMap(controller)['showSlider'], 'always');
    expect(
      tester.widget<EditorMinimap>(find.byType(EditorMinimap)).showSlider,
      MinimapShowSlider.always,
    );

    // Side: Right (default) / Left.
    await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
    await tester.tap(_menuItem(5));
    await tester.pump();
    expect(find.text('右侧'), findsOneWidget);
    expect(find.text('左侧'), findsOneWidget);
    expect(_submenuCheck(0), findsOneWidget);
    await tester.tap(_submenuItem(1));
    await tester.pump();
    expect(_minimapMap(controller)['side'], 'left');
    expect(
      tester.widget<EditorMinimap>(find.byType(EditorMinimap)).side,
      MinimapSide.left,
    );
  });

  testWidgets(
    'contextmenu: false suppresses the workbench scrollbar menu and moves the '
    'cursor to the scrollbar target position',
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
        workbenchScrollbarContextMenu: true,
      );
      focus.unfocus();
      await tester.pump();

      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));

      // The `EditorOption.contextmenu` check runs before the target-type
      // dispatch: focus + move the cursor, no menu.
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      expect(find.byKey(_menuKey), findsNothing);
      expect(focus.hasFocus, isTrue);
      final Selection selection = controller.primarySelection;
      expect(selection.startLineNumber, 1);
      expect(
        selection.startColumn,
        controller.model.getLineMaxColumn(selection.startLineNumber),
      );
    },
  );

  testWidgets(
    'Escape and outside press close the menu; arrow keys move and Enter runs '
    'the active entry',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
      );

      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      // Escape closes without changing any option.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      expect(controller.options.extraOptions['minimap'], isNull);

      // Open again: Down moves the selection from Minimap to Render
      // Characters (the separator is skipped), Enter runs it.
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_minimapMap(controller)['renderCharacters'], isFalse);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      // An outside primary press closes the menu (barrier).
      final EditorScrollState scroll2 = EditorScrollState();
      addTearDown(scroll2.dispose);
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(find.byKey(_scrollbarMenuBarrierKey), findsOneWidget);
      await tester.tapAt(const Offset(250, 235));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
    },
  );

  testWidgets(
    'keyboard opens a submenu with Right, runs its entry with Enter, and '
    'Left/Escape step back out',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
      );
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));

      // Down x3: Render Characters (skipped separator counts as one step to
      // 2), then Vertical size (3), Slider (4).
      for (int i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      // Right opens the active submenu.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.byKey(_submenuKey), findsOneWidget);
      expect(find.text('鼠标悬停时'), findsOneWidget);

      // Left closes the submenu only.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(find.byKey(_submenuKey), findsNothing);
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

      // Escape closes the submenu first if open, then the menu.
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

      // Open the submenu and run an entry with Enter.
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      await tester.tap(_menuItem(3));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_minimapMap(controller)['size'], 'fill');
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
    },
  );

  testWidgets(
    'horizontal scrollbar press opens the same minimap menu; minimap press '
    'is the same SCROLLBAR branch',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      // One line wider than the viewport so the horizontal bar is drawn.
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
      // Press near the bar's leading edge so the anchor is not right-clamped.
      final Offset press = Offset(rect.left + 40, rect.center.dy);
      await rightClickAt(tester, press);

      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      // Anchored at the pointer's x in the content viewport's coordinate space
      // (the bar's leading edge is the content viewport's leading edge plus
      // the glyph margin/gutter; the menu renders inside the content stack).
      final Rect menuRect = tester.getRect(find.byKey(_scrollbarMenuKey));
      expect(menuRect.left, closeTo(press.dx, 0.5));
      expect(find.byKey(_menuKey), findsNothing);
      expect(find.text('小地图'), findsOneWidget);
      expect(controller.primarySelection.startLineNumber, 1);
      expect(scroll.scrollLeft, 0);

      // Close, then press the minimap: `_hitTestMinimap` -> SCROLLBAR ->
      // the same menu.
      await tester.tapAt(const Offset(250, 235));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      final Finder minimap = find.byKey(_minimapKey);
      expect(minimap, findsOneWidget);
      await rightClickAt(tester, tester.getRect(minimap).center);
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(find.text('小地图'), findsOneWidget);
    },
  );

  testWidgets(
    'with the Find band open the strip covers the editor top and its press '
    'maps through the band (view.ts:290)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        options: MonacoEditorOptions(minimap: true),
      );
      // `find.addExtraSpaceOnTop` defaults to true (`editorOptions.ts:1811`),
      // so opening Find reserves the band above the band-shifted content.
      expect(
        controller.executeCommand(
          'editor.actions.findWithArgs',
          <String, Object?>{'searchString': 'line'},
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-find-search')),
        findsOneWidget,
      );

      final Rect editor = tester.getRect(find.byType(SemiCodeEditor));
      final Rect viewport = tester.getRect(find.byType(MonacoEditorView));
      final Rect strip = tester.getRect(find.byKey(_minimapKey));
      // The band is reserved: the content viewport starts below it …
      expect(viewport.top, greaterThan(editor.top));
      // … while the strip is upstream's absolute sibling (`view.ts:290`,
      // `minimap.ts:1322`, `_applyLayout` `:1537-1539`): at the editor's
      // top, full height — the band shifts only the view zones
      // (`view.ts:279`), never the minimap node.
      expect(strip.top, closeTo(editor.top, 0.01));
      expect(strip.height, closeTo(editor.height, 0.01));

      // A secondary press in the strip's top pixel row — inside the band the
      // band-shifted Row no longer covers — still reaches the strip.
      await rightClickAt(tester, Offset(strip.center.dx, editor.top + 10));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      // The menu anchor y is viewport-relative: the strip's local y minus
      // the band (`_scrollbarContextMenuAnchor` translates only x), clamped
      // at the viewport's top by `_scrollbarMenuOffset`.
      final Rect menu = tester.getRect(find.byKey(_scrollbarMenuKey));
      expect(menu.top, closeTo(viewport.top, 0.01));

      // Close on the barrier, then press lower in the strip: the target line
      // maps *through* the band (strip y - band = viewport y), so at
      // scrollTop 0 a strip y of 60 is still on the first line — not on the
      // line the raw strip y would name.
      await tester.tapAt(const Offset(250, 235));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      await rightClickAt(tester, Offset(strip.center.dx, editor.top + 60));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(
        controller.primarySelection.startLineNumber,
        1,
        reason: 'strip y 60 - band(< 60) is viewport y < 20 → line 1',
      );
    },
  );

  testWidgets(
    'right-click on non-scrollbar content still opens MenuId.EditorContext, '
    'not the minimap menu',
    (WidgetTester tester) async {
      await _pump(tester, text: _document(60));
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await rightClickAt(tester, origin + const Offset(40, 20));
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      expect(find.text('小地图'), findsNothing);
    },
  );

  testWidgets(
    'an open EditorContext menu stays exclusive: a scrollbar press hits its '
    'barrier, closes it, and the next press opens the scrollbar menu',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pump(tester, text: _document(60), scroll: scroll);
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await rightClickAt(tester, origin + const Offset(40, 20));
      expect(find.byKey(_menuKey), findsOneWidget);

      // The EditorContext menu's barrier covers the editor (upstream's
      // `context-view-block` / outside MOUSE_DOWN hides the context view), so
      // the press closes the menu without reaching the scrollbar.
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_menuKey), findsNothing);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      // A fresh press on the scrollbar now opens the minimap menu instead of
      // MenuId.EditorContext.
      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(find.byKey(_menuKey), findsNothing);
    },
  );

  testWidgets(
    'with minimap off from the start the menu still opens: Minimap is '
    'unchecked and the enum entries are inert until it is toggled on',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
        options: MonacoEditorOptions(minimap: false),
      );
      expect(controller.options.minimap, isFalse);

      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      // `checked: minimapOptions.enabled` -> false; the submenu triggers and
      // Render Characters are disabled (`createEnumAction` inert branch).
      expect(_check(0), findsNothing);
      expect(_menuItem(0), findsOneWidget);
      expect(tester.widget<InkWell>(_menuItem(2)).onTap, isNull);
      expect(tester.widget<InkWell>(_menuItem(3)).onTap, isNull);
      // Tapping the disabled submenu trigger does not open the side-popup
      // submenu; the menu is still open because the entry is inert.
      await tester.tap(_menuItem(4), warnIfMissed: false);
      await tester.pump();
      expect(find.byKey(_submenuKey), findsNothing);
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);

      // Toggle Minimap back on: the typed field and nested map agree, and
      // the submenus become enabled on the next open.
      await tester.tap(_menuItem(0));
      await tester.pump();
      expect(_minimapMap(controller)['enabled'], isTrue);
      expect(controller.options.minimap, isTrue);
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      await _rightClickNearTop(tester, find.byKey(_verticalBarKey));
      expect(_check(0), findsOneWidget);
      await tester.tap(_menuItem(3));
      await tester.pump();
      expect(find.byKey(_submenuKey), findsOneWidget);
      expect(find.text('比例'), findsOneWidget);
    },
  );
}
