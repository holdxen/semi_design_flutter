// Codicon rendering of the floating editor toolbar (`contrib/floatingMenu`,
// MON-F-19 widget half).
//
// Upstream `floatingMenu.ts` builds a `MenuWorkbenchToolBar` over the primary
// `MenuId.EditorContent` actions; every `MenuItemAction` carries the menu
// item's icon as its CSS class (`this.class = icon && ThemeIcon.asClassName(icon)`)
// and the action bar paints that codicon in the button. The port resolves the
// icon in `ResolvedFloatingMenu.codiconFor` (`Codicon.byName` for a name,
// `Codicon.byCodepoint` for a raw code point) and `SemiCodeEditor` renders it
// with `CodiconIcon`; an action without an icon (or with a name the bundled
// font/codicon data does not know) stays text-only, because an unknown glyph
// must not break or blank the toolbar (`unresolvedCodiconIds`).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/floating_menu.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-floating-menu');

ValueKey<String> _actionKey(String id) =>
    ValueKey<String>('monaco-floating-menu-action-$id');

ValueKey<String> _iconKey(String id) =>
    ValueKey<String>('monaco-floating-menu-icon-$id');

Future<MonacoEditorController> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar',
  FloatingMenuConfig? floatingMenu,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: MonacoEditorOptions(),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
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
            floatingMenu: floatingMenu ?? const FloatingMenuConfig(),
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

void main() {
  group('floating menu codicons', () {
    testWidgets('default actions stay text-only (upstream has no icon)', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(tester);
      expect(find.byKey(_menuKey), findsOneWidget);
      // The port's default actions (`editor.action.inspectTokens`,
      // `editor.action.quickCommand`) register no upstream menu icon, so their
      // `FloatingMenuAction.codicon` stays null and only text is painted.
      expect(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.byType(CodiconIcon),
        ),
        findsNothing,
      );
      expect(
        find.byKey(_iconKey('editor.action.inspectTokens')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_actionKey('editor.action.inspectTokens')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a codicon name renders the upstream glyph next to the label', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        floatingMenu: const FloatingMenuConfig(
          actions: <FloatingMenuAction>[
            FloatingMenuAction(
              id: 'test.symbolColor',
              label: 'Symbol Color',
              codicon: 'symbol-color',
            ),
          ],
        ),
      );
      expect(find.byKey(_menuKey), findsOneWidget);
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byKey(_iconKey('test.symbolColor')),
      );
      // `ThemeIcon.asClassName(icon)` reduces to `Codicon.byName('symbol-color')`
      // (`codiconsLibrary.ts`: `symbolColor: register('symbol-color', 0xeb5c)`).
      expect(icon.icon!.codePoint, Codicon.byName('symbol-color')!.codePoint);
      expect(icon.icon!.codePoint, 0xeb5c);
      expect(
        find.descendant(
          of: find.byKey(_actionKey('test.symbolColor')),
          matching: find.text('Symbol Color'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(_actionKey('test.symbolColor')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a raw code point renders the same glyph', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        floatingMenu: const FloatingMenuConfig(
          actions: <FloatingMenuAction>[
            FloatingMenuAction(
              id: 'test.colorMode',
              label: 'Color Mode',
              // `ThemeIcon.id` may be a `ThemeIcon`/code point, not only a name.
              codicon: 0xeac6,
            ),
          ],
        ),
      );
      final CodiconIcon icon = tester.widget<CodiconIcon>(
        find.byKey(_iconKey('test.colorMode')),
      );
      expect(icon.icon!.codePoint, 0xeac6);
      expect(
        find.descendant(
          of: find.byKey(_actionKey('test.colorMode')),
          matching: find.text('Color Mode'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('an unknown codicon name keeps the action but paints no icon', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        floatingMenu: const FloatingMenuConfig(
          actions: <FloatingMenuAction>[
            FloatingMenuAction(
              id: 'test.unknown',
              label: 'Unknown Icon',
              codicon: 'not-a-real-codicon-name',
            ),
          ],
        ),
      );
      // The action is still visible with its label (an unresolvable icon class
      // only loses the glyph, never the action).
      expect(find.byKey(_actionKey('test.unknown')), findsOneWidget);
      expect(find.byKey(_iconKey('test.unknown')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_actionKey('test.unknown')),
          matching: find.text('Unknown Icon'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a null codicon keeps the text-only button', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        floatingMenu: const FloatingMenuConfig(
          actions: <FloatingMenuAction>[
            FloatingMenuAction(id: 'test.plain', label: 'Plain Action'),
            FloatingMenuAction(
              id: 'test.withIcon',
              label: 'Icon Action',
              codicon: 'symbol-color',
            ),
          ],
        ),
      );
      expect(find.byKey(_iconKey('test.plain')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_actionKey('test.plain')),
          matching: find.byType(Text),
        ),
        findsOneWidget,
      );
      expect(find.byKey(_iconKey('test.withIcon')), findsOneWidget);
    });
  });
}
