// Host-overridable copy for the three editor context menus (`MON-F-11
// contextmenu`, residual "英文文案/宿主可覆盖文案").
//
// Upstream never hard-codes a label: every string these menus render goes
// through `nls.localize('<key>', '<default English>')`, so the *key* is the
// stable id a host's localization bundle overrides (`ILocalizationService`
// resolves key -> string and wins over the built-in default):
//
//  * workbench scrollbar/minimap menu — `contextmenu.ts:312-365`
//    (`context.minimap.*`, 12 keys);
//  * `MenuId.EditorContext` rows — the contributing action titles
//    (`clipboard.ts:61,98,139,115`, `editorExtensions.ts:661,695,718`,
//    `goToCommands.ts:286,354,711`, `rename.ts:366`, `formatActions.ts:219`,
//    `codeActionCommands.ts:138,188,231`, `multicursor.ts:828`,
//    `standaloneStrings.ts:65`);
//  * `MenuId.StickyScrollContext` — the toggled short title
//    `stickyScrollActions.ts:33` (`localize('stickyScroll', "Sticky Scroll")`).
//
// The port exposes the same model as `SemiCodeEditor.contextMenuLabels`, a
// `Map<String, String>` keyed by those nls keys. `null` (default) and any key
// the map omits keep the port's current label, so the default rendering stays
// byte-identical; `MonacoContextMenuLabels.upstreamEnglish` documents the
// default English upstream renders per key for hosts that want it.
//
// RED-before: everything except "no override renders the current labels"
// constructs `SemiCodeEditor(contextMenuLabels: ...)`, so without the
// `semi_code_editor.dart` hunk this file does not compile — the widget-level
// RED proof recorded in `wave177_report.md`.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');
const ValueKey<String> _stickyMenuKey = ValueKey<String>(
  'monaco-sticky-context-menu',
);
const ValueKey<String> _stickyCheckKey = ValueKey<String>(
  'monaco-sticky-context-check',
);
const ValueKey<String> _scrollbarMenuKey = ValueKey<String>(
  'monaco-scrollbar-context-menu',
);
const ValueKey<String> _submenuKey = ValueKey<String>(
  'monaco-scrollbar-context-submenu',
);
const ValueKey<String> _verticalBarKey = ValueKey<String>(
  'editor-vertical-scrollbar',
);

const String _nestedText =
    'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend';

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
  Map<String, String>? contextMenuLabels,
  bool workbenchScrollbarContextMenu = false,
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
        contextMenuLabels: contextMenuLabels,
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

/// Opens `MenuId.EditorContext` with a secondary press inside the editor.
Future<void> _openEditorMenu(WidgetTester tester) async {
  final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
  await rightClickAt(tester, origin + const Offset(10, 20));
}

/// Opens `MenuId.StickyScrollContext`: the nested scopes must be scrolled
/// under the viewport top so the sticky rows render, then a secondary press
/// on the row (`stickyScrollController.ts:411-419`).
Future<void> _openStickyMenu(WidgetTester tester) async {
  final Offset pointer =
      tester.getTopLeft(
        find.byKey(const ValueKey<String>('monaco-sticky-line-2')),
      ) +
      const Offset(60, 10);
  await rightClickAt(tester, pointer);
}

/// Hovers the editor with a mouse pointer so the `auto` scrollbars reveal
/// (`ScrollableElement._onMouseOver`); without it the bar is
/// `pointer-events: none` and a press would land on the text instead.
Future<void> _hoverEditor(WidgetTester tester) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(SemiCodeEditor))),
  );
  await tester.pump();
}

/// Right-clicks the vertical bar near its leading edge (first visible line).
Future<void> _openScrollbarMenu(WidgetTester tester) async {
  await _hoverEditor(tester);
  final Rect rect = tester.getRect(find.byKey(_verticalBarKey));
  await rightClickAt(tester, Offset(rect.center.dx, rect.top + 4));
}

Finder _scrollbarItem(int index) =>
    find.byKey(ValueKey<String>('monaco-scrollbar-context-menu-item-$index'));

Finder _submenuItem(int index) => find.byKey(
  ValueKey<String>('monaco-scrollbar-context-submenu-item-$index'),
);

Finder _scrollbarCheck(int index) =>
    find.byKey(ValueKey<String>('monaco-scrollbar-context-menu-check-$index'));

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
    'no override renders the port current labels (defaults unchanged)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(tester);
      await _openEditorMenu(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      // Every always-present row keeps its zh default...
      for (final String label in <String>[
        '撤销',
        '重做',
        '剪切',
        '复制',
        '粘贴',
        '复制为纯文本',
        '全选',
        '更改所有匹配项',
        '显示并运行命令',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // ...and no upstream English leaks in without a host map.
      for (final String english in <String>[
        'Undo',
        'Redo',
        'Cut',
        'Copy',
        'Paste',
        'Select All',
        'Change All Occurrences',
        'Command Palette',
      ]) {
        expect(find.text(english), findsNothing, reason: english);
      }
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'one overridden key rewrites only that row of MenuId.EditorContext',
    (WidgetTester tester) async {
      await _pump(
        tester,
        contextMenuLabels: <String, String>{
          MonacoContextMenuLabels.clipboardCopy: 'OVERRIDE-COPY',
        },
      );
      await _openEditorMenu(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.text('OVERRIDE-COPY'), findsOneWidget);
      expect(find.text('复制'), findsNothing);
      // Sibling rows keep their defaults: the map only replaces the key it
      // carries (missing key -> default, like a partial localization bundle).
      expect(find.text('剪切'), findsOneWidget);
      expect(find.text('粘贴'), findsOneWidget);
      expect(find.text('全选'), findsOneWidget);
      // The row still runs `editor.action.clipboardCopyAction`.
      await tester.tap(find.text('OVERRIDE-COPY'));
      await tester.pump();
      expect(find.byKey(_menuKey), findsNothing);
    },
  );

  testWidgets('a key no menu renders changes nothing (upstream action label)', (
    WidgetTester tester,
  ) async {
    await _pump(
      tester,
      contextMenuLabels: <String, String>{
        // `contextmenu.ts:402`: the Shift+F10 EditorAction label; the port
        // executes that keybinding without a menu row.
        MonacoContextMenuLabels.showContextMenuAction: 'UNUSED-OVERRIDE',
      },
    );
    await _openEditorMenu(tester);
    expect(find.byKey(_menuKey), findsOneWidget);
    expect(find.text('UNUSED-OVERRIDE'), findsNothing);
    for (final String label in <String>[
      '剪切',
      '复制',
      '粘贴',
      '全选',
      '更改所有匹配项',
      '显示并运行命令',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets(
    'MenuId.StickyScrollContext honours the override and keeps its check mark',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _nestedText,
        scroll: scroll,
        contextMenuLabels: <String, String>{
          MonacoContextMenuLabels.stickyScroll: 'OVERRIDE-STICKY',
        },
      );
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _openStickyMenu(tester);

      expect(find.byKey(_stickyMenuKey), findsOneWidget);
      // Not `MenuId.EditorContext` (OVERLAY_WIDGET target).
      expect(find.byKey(_menuKey), findsNothing);
      expect(find.text('OVERRIDE-STICKY'), findsOneWidget);
      expect(find.text('粘性滚动'), findsNothing);
      // Checkbox semantics ride along: the toggled item stays checked.
      expect(find.byKey(_stickyCheckKey), findsOneWidget);
      expect(controller.options.stickyScroll, isTrue);

      // Activating the row still toggles `editor.stickyScroll.enabled`.
      await tester.tap(find.text('OVERRIDE-STICKY'));
      await tester.pump();
      expect(find.byKey(_stickyMenuKey), findsNothing);
      expect(controller.options.stickyScroll, isFalse);
    },
  );

  testWidgets(
    'MenuId.StickyScrollContext defaults to the upstream English title',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pump(tester, text: _nestedText, scroll: scroll);
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _openStickyMenu(tester);

      expect(find.byKey(_stickyMenuKey), findsOneWidget);
      // `stickyScrollActions.ts:33`: the toggled short title is
      // `localize('stickyScroll', "Sticky Scroll")`. With no localization
      // bundle installed upstream renders that default English string, so the
      // port's default must be `Sticky Scroll`, not a zh translation.
      expect(find.text('Sticky Scroll'), findsOneWidget);
      expect(find.text('粘性滚动'), findsNothing);
      // The checked row keeps its check mark (`renderShortTitle: true`).
      expect(find.byKey(_stickyCheckKey), findsOneWidget);
      // Only the one editor-contribution item renders.
      expect(
        find.descendant(
          of: find.byKey(_stickyMenuKey),
          matching: find.byType(InkWell),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'the upstreamEnglish host map keeps the sticky title byte-identical',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      await _pump(
        tester,
        text: _nestedText,
        scroll: scroll,
        contextMenuLabels: Map<String, String>.of(
          MonacoContextMenuLabels.upstreamEnglish,
        ),
      );
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      await _openStickyMenu(tester);

      expect(find.byKey(_stickyMenuKey), findsOneWidget);
      // `upstreamEnglish[stickyScroll]` == `Sticky Scroll`, so applying the
      // whole map must render exactly what the default now renders.
      expect(find.text('Sticky Scroll'), findsOneWidget);
      expect(find.text('粘性滚动'), findsNothing);
      expect(find.byKey(_stickyCheckKey), findsOneWidget);
    },
  );

  testWidgets(
    'the workbench scrollbar menu and its enum submenu honour overrides',
    (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      final MonacoEditorController controller = await _pump(
        tester,
        text: _document(60),
        scroll: scroll,
        workbenchScrollbarContextMenu: true,
        contextMenuLabels: <String, String>{
          MonacoContextMenuLabels.minimapMinimap: 'OVERRIDE-MINIMAP',
          MonacoContextMenuLabels.minimapSizeFit: 'OVERRIDE-FIT',
        },
      );
      await _openScrollbarMenu(tester);
      expect(find.byKey(_scrollbarMenuKey), findsOneWidget);
      expect(find.byKey(_menuKey), findsNothing);
      expect(find.text('OVERRIDE-MINIMAP'), findsOneWidget);
      expect(find.text('小地图'), findsNothing);
      // Untouched rows keep their defaults.
      expect(find.text('渲染字符'), findsOneWidget);
      expect(find.text('垂直大小'), findsOneWidget);
      expect(find.text('滑块'), findsOneWidget);
      expect(find.text('边侧'), findsOneWidget);
      // Checkbox semantics unchanged: "Minimap" starts checked.
      expect(_scrollbarCheck(0), findsOneWidget);

      // The "Vertical size" submenu renders its overridden enum entry and
      // still writes `editor.minimap.size` (`createEnumAction`,
      // `contextmenu.ts:287-308`). It must run while the minimap is on: the
      // trigger is an inert plain item while `editor.minimap.enabled` is
      // false (`contextmenu.ts:291-309`).
      await tester.tap(_scrollbarItem(3));
      await tester.pump();
      expect(find.byKey(_submenuKey), findsOneWidget);
      expect(find.text('OVERRIDE-FIT'), findsOneWidget);
      expect(find.text('适应'), findsNothing);
      expect(find.text('比例'), findsOneWidget);
      expect(find.text('填充'), findsOneWidget);
      await tester.tap(_submenuItem(2)); // Fit
      await tester.pump();
      expect(_minimapMap(controller)['size'], 'fit');
      expect(find.byKey(_scrollbarMenuKey), findsNothing);

      // Tapping the overridden row still flips `editor.minimap.enabled`.
      await _openScrollbarMenu(tester);
      await tester.tap(_scrollbarItem(0));
      await tester.pump();
      expect(find.byKey(_scrollbarMenuKey), findsNothing);
      expect(_minimapMap(controller)['enabled'], isFalse);
    },
  );

  testWidgets(
    'an override for the scrollbar menu does not leak into EditorContext',
    (WidgetTester tester) async {
      await _pump(
        tester,
        workbenchScrollbarContextMenu: true,
        contextMenuLabels: <String, String>{
          MonacoContextMenuLabels.minimapMinimap: 'OVERRIDE-MINIMAP',
        },
      );
      await _openEditorMenu(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(find.text('OVERRIDE-MINIMAP'), findsNothing);
      for (final String label in <String>[
        '剪切',
        '复制',
        '粘贴',
        '全选',
        '更改所有匹配项',
        '显示并运行命令',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    },
  );

  testWidgets(
    'keyboard navigation and enablement gating are unchanged with overrides',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
        contextMenuLabels: <String, String>{
          MonacoContextMenuLabels.clipboardCut: 'OVERRIDE-CUT',
          MonacoContextMenuLabels.clipboardCopy: 'OVERRIDE-COPY',
        },
      );
      await _openWithKeyboard(tester);
      expect(find.byKey(_menuKey), findsOneWidget);

      InkWell inkWellFor(String label) => tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );
      // `writable` is false: Cut stays disabled behind its new label, Copy
      // stays enabled (`clipboard.ts:59-72`, `contextmenu.ts` when-clauses).
      expect(inkWellFor('OVERRIDE-CUT').onTap, isNull);
      expect(inkWellFor('OVERRIDE-COPY').onTap, isNotNull);
      // A disabled item keeps the menu open and does not edit.
      await tester.tap(find.text('OVERRIDE-CUT'));
      await tester.pump();
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(controller.value, 'abc');

      // ArrowDown still skips the disabled Undo/Redo/Cut rows and Enter runs
      // the first enabled one, closing the menu first (action runner
      // `onWillRun`, `contextMenuHandler.ts:166-168`).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(_menuKey), findsNothing);
      expect(controller.readOnly, isTrue);
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'upstreamEnglish renders upstream-identical English, port-only rows keep '
    'their label',
    (WidgetTester tester) async {
      await _pump(
        tester,
        contextMenuLabels: Map<String, String>.of(
          MonacoContextMenuLabels.upstreamEnglish,
        ),
      );
      await _openEditorMenu(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      for (final String english in <String>[
        'Undo',
        'Redo',
        'Cut',
        'Copy',
        'Paste',
        'Select All',
        'Change All Occurrences',
        'Command Palette',
      ]) {
        expect(find.text(english), findsOneWidget, reason: english);
      }
      for (final String zh in <String>[
        '撤销',
        '重做',
        '剪切',
        '复制',
        '粘贴',
        '全选',
        '更改所有匹配项',
        '显示并运行命令',
      ]) {
        expect(find.text(zh), findsNothing, reason: zh);
      }
      // Port-only rows (`port.context.copyAsPlainText`) have no upstream
      // equivalent, so they are absent from `upstreamEnglish` and fall back to
      // the port label — documented, not accidental.
      expect(find.text('复制为纯文本'), findsOneWidget);
      expect(find.text('复制为 HTML'), findsNothing); // gated on `onCopyAsHtml`
      expect(find.text('分享…'), findsNothing); // gated on `onShare`
    },
  );
}

/// Opens `MenuId.EditorContext` with the Shift+F10 keybinding
/// (`contextmenu.ts:397-409`), as the upstream suites do.
Future<void> _openWithKeyboard(WidgetTester tester) async {
  await pressShortcut(tester, <LogicalKeyboardKey>[
    LogicalKeyboardKey.shiftLeft,
  ], command: LogicalKeyboardKey.f10);
}
