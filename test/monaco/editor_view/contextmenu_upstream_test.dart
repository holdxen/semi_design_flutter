// Upstream-derived behaviour for `contrib/contextmenu` (MON-F-11).
//
// Reference: `src/vs/editor/contrib/contextmenu/browser/contextmenu.ts` plus the
// `MenuId.EditorContext` contributions in `clipboard.ts`, `goToCommands.ts`,
// `rename.ts`, `formatActions.ts`, `codeActionCommands.ts` and
// `multicursor.ts`.
//
// Upstream contract covered here:
//  * `editor.contextmenu: false` suppresses the menu (mouse and keyboard) but
//    a mouse right click still moves the cursor to the click position;
//  * `onContextMenu` collapses the selection only when the click is outside
//    every selection;
//  * menu items are the actions whose `when` clause passes: clipboard actions
//    are gated on `writable`, Go to Definition on `hasDefinitionProvider`,
//    Rename on `writable && hasRenameProvider`, Format/Source Action on
//    `writable` + the matching provider/command, Change All Occurrences on
//    `writable`, and Command Palette is always available;
//  * the menu is anchored at the pointer (or the caret for Shift+F10 /
//    ContextMenu key), clamped to the editor viewport;
//  * scrolling the editor hides an open context menu;
//  * items run their action and close the menu; disabled items do nothing.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/code_action.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

import 'upstream_feature_support.dart';

const ValueKey<String> _menuKey = ValueKey<String>('monaco-context-menu');

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 4), uri: 'file:///def.dart'),
  ];
}

class _RenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(range: Range(1, 1, 1, 4), newText: newName),
  ];
}

class _CodeActionProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    CodeAction(
      title: 'Fix it',
      // The context menu "Source Action..." entry requests `source` actions
      // (upstream `SourceAction`); a quickfix alone would be filtered out.
      kind: 'source.organizeImports',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'bar'),
      ],
    ),
  ];
}

class _ReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 2), uri: 'file:///ref.dart'),
  ];
}

class _RefactorAndFixProvider implements CodeActionProvider {
  @override
  Future<List<CodeAction>?> provideCodeActions(
    Document model,
    Range range,
    CancellationToken token,
  ) async => <CodeAction>[
    CodeAction(
      title: 'Fix it',
      kind: 'source.organizeImports',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'bar'),
      ],
    ),
    CodeAction(
      title: 'Extract method',
      kind: 'refactor.extract',
      edit: <MonacoTextEdit>[
        MonacoTextEdit(range: Range(1, 1, 1, 4), newText: 'baz'),
      ],
    ),
  ];
}

class _FormattingProvider implements DocumentFormattingProvider {
  @override
  Future<List<MonacoTextEdit>?> provideDocumentFormattingEdits(
    Document model,
    CancellationToken token,
  ) async => <MonacoTextEdit>[
    MonacoTextEdit(
      range: Range(1, 1, 1, model.getLineMaxColumn(1)),
      newText: 'formatted',
    ),
  ];
}

Future<MonacoEditorController> _pump(
  WidgetTester tester, {
  String text = 'abc',
  MonacoEditorOptions? options,
  DefinitionService? definitionService,
  RenameService? renameService,
  CodeActionService? codeActionService,
  DocumentFormattingService? formattingService,
  ReferenceService? referenceService,
  FocusNode? focus,
  ValueChanged<String>? onOpenLink,
  ValueChanged<String>? onShare,
  ValueChanged<String>? onCopyAsHtml,
  double height = 240,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: options,
    formattingService: formattingService,
  );
  final FocusNode effectiveFocus = focus ?? FocusNode();
  addTearDown(controller.dispose);
  if (focus == null) addTearDown(effectiveFocus.dispose);
  await tester.pumpWidget(
    featureHost(
      SemiCodeEditor(
        controller: controller,
        focusNode: effectiveFocus,
        definitionService: definitionService,
        renameService: renameService,
        codeActionService: codeActionService,
        referenceService: referenceService,
        onOpenLink: onOpenLink,
        onShare: onShare,
        onCopyAsHtml: onCopyAsHtml,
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

void main() {
  testWidgets(
    'contextmenu: false hides the menu but a right click still moves the caret',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'abc\ndef',
        options: MonacoEditorOptions(
          extraOptions: const <String, Object?>{'contextmenu': false},
        ),
      );
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      final Rect editorRect = tester.getRect(find.byType(MonacoEditorView));
      await rightClickAt(tester, origin + Offset(20, editorRect.height - 10));
      expect(find.byKey(_menuKey), findsNothing);
      // Upstream moves the cursor to the click position before returning.
      expect(controller.primarySelection.startLineNumber, 2);

      await _openWithKeyboard(tester);
      expect(find.byKey(_menuKey), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pump();
      expect(find.byKey(_menuKey), findsNothing);
    },
  );

  testWidgets(
    'menu items follow the upstream when-clauses of the current providers',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(tester);
      await _openWithKeyboard(tester);
      expect(find.byKey(_menuKey), findsOneWidget);

      // Always present (clipboard, select all, command palette).
      expect(find.text('剪切'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('粘贴'), findsOneWidget);
      expect(find.text('全选'), findsOneWidget);
      expect(find.text('显示并运行命令'), findsOneWidget);
      // Provider-gated actions are absent: the widget has no services or
      // providers, mirroring `hasDefinitionProvider` etc. being false.
      expect(find.text('转到定义'), findsNothing);
      expect(find.text('重命名符号'), findsNothing);
      expect(find.text('格式化文档'), findsNothing);
      expect(find.text('源代码操作…'), findsNothing);
      // Change All Occurrences only needs the controller command (always
      // registered here) and a writable editor.
      expect(find.text('更改所有匹配项'), findsOneWidget);

      await tester.tap(find.text('全选'));
      await tester.pump();
      expect(find.byKey(_menuKey), findsNothing);
      expect(controller.primarySelection, Selection(1, 1, 1, 4));
    },
  );

  testWidgets(
    'definition rename format and source action appear only with providers',
    (WidgetTester tester) async {
      final DocumentFormattingService formatting = DocumentFormattingService();
      final DefinitionService definition = DefinitionService();
      final RenameService rename = RenameService();
      final CodeActionService codeActions = CodeActionService();
      final MonacoEditorController controller = await _pump(
        tester,
        height: 420,
        formattingService: formatting,
        definitionService: definition,
        renameService: rename,
        codeActionService: codeActions,
      );
      // Services exist but have no provider for `plaintext`: every gated item
      // stays hidden (upstream keys are provider based, not service based).
      await _openWithKeyboard(tester);
      expect(find.text('转到定义'), findsNothing);
      expect(find.text('重命名符号'), findsNothing);
      expect(find.text('格式化文档'), findsNothing);
      expect(find.text('源代码操作…'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      formatting.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _FormattingProvider(),
      );
      definition.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      rename.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _RenameProvider(),
      );
      codeActions.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _CodeActionProvider(),
      );
      await _openWithKeyboard(tester);
      expect(find.text('转到定义'), findsOneWidget);
      expect(find.text('重命名符号'), findsOneWidget);
      expect(find.text('格式化文档'), findsOneWidget);
      expect(find.text('源代码操作…'), findsOneWidget);

      // Format Document runs the controller command and closes the menu.
      await tester.tap(find.text('格式化文档'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(controller.value, 'formatted');
      expect(find.byKey(_menuKey), findsNothing);
    },
  );

  testWidgets(
    'Source Action menu item opens the code action picker at the selection',
    (WidgetTester tester) async {
      final CodeActionService codeActions = CodeActionService();
      codeActions.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _CodeActionProvider(),
      );
      await _pump(tester, height: 420, codeActionService: codeActions);
      await _openWithKeyboard(tester);
      await tester.tap(find.text('源代码操作…'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-picker')),
        findsOneWidget,
      );
      expect(find.text('Fix it'), findsOneWidget);
    },
  );

  testWidgets(
    'read-only editors keep clipboard disabled and locate/rename gated like upstream',
    (WidgetTester tester) async {
      final DefinitionService definition = DefinitionService();
      definition.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      final RenameService rename = RenameService();
      rename.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _RenameProvider(),
      );
      final MonacoEditorController controller = await _pump(
        tester,
        options: MonacoEditorOptions(readOnly: true),
        definitionService: definition,
        renameService: rename,
      );
      await _openWithKeyboard(tester);

      InkWell inkWellFor(String label) => tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );
      // `writable` is false: Cut/Paste and Rename are disabled.
      expect(inkWellFor('剪切').onTap, isNull);
      expect(inkWellFor('粘贴').onTap, isNull);
      expect(inkWellFor('重命名符号').onTap, isNull);
      // Copy/Select All are not gated on writability.
      expect(inkWellFor('复制').onTap, isNotNull);
      expect(inkWellFor('全选').onTap, isNotNull);
      // Go to Definition only needs `hasDefinitionProvider`, even read-only.
      expect(inkWellFor('转到定义').onTap, isNotNull);

      // Tapping a disabled item keeps the menu open and does not edit.
      await tester.tap(find.text('剪切'));
      await tester.pump();
      expect(find.byKey(_menuKey), findsOneWidget);
      expect(controller.value, 'abc');
    },
  );

  testWidgets(
    'right click inside a selection keeps the selection (upstream onContextMenu)',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'abcdefghij',
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 8)]);
      await tester.pump();
      final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
      await rightClickAt(tester, origin + const Offset(10, 20));
      expect(find.byKey(_menuKey), findsOneWidget);
      // The target position (line 1, around column 2) lies inside the
      // selection, so the selection must not be collapsed.
      expect(controller.primarySelection, Selection(1, 1, 1, 8));
    },
  );

  testWidgets('mouse wheel hides an open context menu', (
    WidgetTester tester,
  ) async {
    await _pump(tester, text: 'abc\ndef');
    await _openWithKeyboard(tester);
    expect(find.byKey(_menuKey), findsOneWidget);
    final Offset origin = tester.getTopLeft(find.byType(MonacoEditorView));
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(origin + const Offset(300, 60)),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(find.byKey(_menuKey), findsNothing);
  });

  testWidgets(
    'menu is anchored at the caret for the keyboard trigger and clamps inside the viewport',
    (WidgetTester tester) async {
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'one\ntwo\nthree\nfour',
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(4, 4)),
      ]);
      await tester.pump();
      final Rect editorRect = tester.getRect(find.byType(MonacoEditorView));
      await _openWithKeyboard(tester);
      final Rect menuRect = tester.getRect(find.byKey(_menuKey));
      expect(menuRect.left, greaterThanOrEqualTo(editorRect.left - 0.5));
      expect(menuRect.top, greaterThanOrEqualTo(editorRect.top - 0.5));
      expect(menuRect.right, lessThanOrEqualTo(editorRect.right + 0.5));
      expect(menuRect.bottom, lessThanOrEqualTo(editorRect.bottom + 0.5));
    },
  );

  testWidgets(
    'Command Palette item at the end of the menu opens quick command',
    (WidgetTester tester) async {
      await _pump(tester);
      await _openWithKeyboard(tester);
      // The menu now carries more contributions than fit in the 240px host;
      // scroll the menu column to the trailing Command Palette action.
      await tester.scrollUntilVisible(
        find.text('显示并运行命令'),
        60,
        scrollable: find.descendant(
          of: find.byKey(_menuKey),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('显示并运行命令'));
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command')),
        findsOneWidget,
      );
    },
  );

  testWidgets('arrow keys skip disabled items and Enter runs the active item', (
    WidgetTester tester,
  ) async {
    final MonacoEditorController controller = await _pump(
      tester,
      text: 'abc',
      options: MonacoEditorOptions(readOnly: true),
    );
    await _openWithKeyboard(tester);
    // First item is Undo (disabled in a fresh document). ArrowDown must skip
    // disabled entries until an enabled item is selected; Enter then runs it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(_menuKey), findsNothing);
    expect(controller.readOnly, isTrue);
    expect(controller.value, 'abc');
  });

  testWidgets(
    'Peek Definition / Peek References appear with providers and open the pickers',
    (WidgetTester tester) async {
      final DefinitionService definition = DefinitionService();
      definition.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      final ReferenceService references = ReferenceService();
      references.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ReferenceProvider(),
      );
      await _pump(
        tester,
        text: 'abc',
        definitionService: definition,
        referenceService: references,
      );
      await _openWithKeyboard(tester);
      // Both Peek entries come from the `MenuId.EditorContextPeek` submenu.
      Finder inMenu(String label) => find.descendant(
        of: find.byKey(_menuKey),
        matching: find.text(label),
      );
      await tester.scrollUntilVisible(
        inMenu('速览定义'),
        60,
        scrollable: find.descendant(
          of: find.byKey(_menuKey),
          matching: find.byType(Scrollable),
        ),
      );
      expect(inMenu('速览定义'), findsOneWidget);
      expect(inMenu('速览引用'), findsOneWidget);
      await tester.tap(inMenu('速览定义'));
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-location-picker')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await _openWithKeyboard(tester);
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.text('速览引用'),
        ),
        60,
        scrollable: find.descendant(
          of: find.byKey(_menuKey),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('速览引用')),
      );
      await tester.pump();
      await tester.pump();
      // `MenuId.EditorContextPeek` → `editor.action.referenceSearch.trigger`
      // (`PeekReferencesAction`, `openInPeek: true`): the references peek, not
      // the generic location picker.
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Refactor and Organize Imports entries filter/apply source actions',
    (WidgetTester tester) async {
      final CodeActionService actions = CodeActionService();
      actions.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _RefactorAndFixProvider(),
      );
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'abc',
        codeActionService: actions,
      );
      await _openWithKeyboard(tester);
      final Finder scrollable = find.descendant(
        of: find.byKey(_menuKey),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('重构…')),
        60,
        scrollable: scrollable,
      );
      await tester.tap(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('重构…')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      // `editor.action.refactor` requests `refactor` actions only.
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-picker')),
        findsOneWidget,
      );
      expect(find.text('Extract method'), findsOneWidget);
      expect(find.text('Fix it'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // `editor.action.organizeImports` with a single valid action applies it
      // (`CodeActionAutoApply.IfSingle`) without showing the picker.
      await _openWithKeyboard(tester);
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.text('组织导入'),
        ),
        60,
        scrollable: scrollable,
      );
      await tester.tap(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('组织导入')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(controller.value, 'bar');
      expect(
        find.byKey(const ValueKey<String>('monaco-code-action-picker')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Copy As / Share entries are host-driven and absent without hooks',
    (WidgetTester tester) async {
      await _pump(tester, text: 'abc');
      await _openWithKeyboard(tester);
      // No hooks -> no HTML copy / share rows; plain-text Copy As is always
      // available.
      expect(find.text('复制为 HTML'), findsNothing);
      expect(find.text('分享…'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.text('复制为纯文本'),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      final List<String> copyAs = <String>[];
      final List<String> shared = <String>[];
      final MonacoEditorController controller = await _pump(
        tester,
        text: 'abc',
        onCopyAsHtml: copyAs.add,
        onShare: shared.add,
      );
      controller.setSelections(<Selection>[Selection(1, 1, 1, 3)]);
      await tester.pump();
      await _openWithKeyboard(tester);
      final Finder scrollable = find.descendant(
        of: find.byKey(_menuKey),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.text('复制为 HTML'),
        ),
        60,
        scrollable: scrollable,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(_menuKey),
          matching: find.text('复制为 HTML'),
        ),
      );
      await tester.pump();
      expect(copyAs, <String>['ab']);

      await _openWithKeyboard(tester);
      await tester.scrollUntilVisible(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('分享…')),
        60,
        scrollable: scrollable,
      );
      await tester.tap(
        find.descendant(of: find.byKey(_menuKey), matching: find.text('分享…')),
      );
      await tester.pump();
      expect(shared, <String>['ab']);
    },
  );
}
