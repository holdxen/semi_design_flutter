// Widget-level behaviour of the quick help overlay, MON-F-46.
//
// Upstream (`standaloneHelpQuickAccess.ts` + `helpQuickAccess.ts`) registers a
// `?` quick-access provider that lists quick-access providers and their
// keybindings. This port has no provider registry, so the help overlay adapts
// that behaviour: F1 then `?` opens it (the `?` prefix is the upstream entry
// point), and it lists the shared command metadata with platform keybinding
// labels. Like upstream, it excludes the help provider itself.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';

const ValueKey<String> _commandOverlay = ValueKey<String>(
  'monaco-quick-command',
);
const ValueKey<String> _commandInput = ValueKey<String>(
  'monaco-quick-command-input',
);
const ValueKey<String> _helpOverlay = ValueKey<String>('monaco-quick-help');
const ValueKey<String> _helpInput = ValueKey<String>('monaco-quick-help-input');
const ValueKey<String> _helpEmpty = ValueKey<String>('monaco-quick-help-empty');

Finder _item(String id) =>
    find.byKey(ValueKey<String>('monaco-quick-help-item-$id'));

Finder _shortcut(String id) =>
    find.byKey(ValueKey<String>('monaco-quick-help-shortcut-$id'));

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'abc',
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 500,
          height: 240,
          child: SemiCodeEditor(controller: controller, focusNode: focus),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _openHelp(WidgetTester tester, {String prefix = '?'}) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  await tester.pump();
  await tester.pump();
  await tester.enterText(find.byKey(_commandInput), prefix);
  await tester.pump();
  await tester.pump();
}

// Runs a widget test on the Linux keymap and restores the platform override
// inside the test body; Flutter's debug-variable invariant runs before
// `tearDown`.
void _testLinux(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  _testLinux('F1 then ? opens quick help with commands and keybindings', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');

    await _openHelp(tester);
    expect(find.byKey(_helpOverlay), findsOneWidget);
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(find.byKey(_helpInput), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_helpInput)).controller.text,
      isEmpty,
      reason: 'the ? prefix is consumed, like upstream quick access',
    );
    expect(find.text('筛选帮助'), findsOneWidget);
    expect(find.text('快速帮助（命令与键位）'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_helpInput)).focusNode.hasFocus,
      isTrue,
    );
    expect(editor.focus.hasFocus, isFalse);

    // The command-palette provider entry and its F1 shortcut are listed.
    await tester.enterText(find.byKey(_helpInput), '命令面板');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    expect(find.text('显示并运行命令'), findsOneWidget);
    expect(
      tester.widget<Text>(_shortcut('editor.action.quickCommand')).data,
      'F1',
    );

    await tester.enterText(find.byKey(_helpInput), '撤销');
    await tester.pump();
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
    expect(tester.widget<Text>(_shortcut('undo')).data, 'Ctrl+Z');
    expect(tester.widget<Text>(_shortcut('cursorUndo')).data, 'Ctrl+U');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('typing ? with a query seeds the help filter', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester, prefix: '?撤销');
    expect(find.byKey(_helpOverlay), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_helpInput)).controller.text,
      '撤销',
    );
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
  });

  _testLinux('filtering by category lists commands and their shortcuts', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '行操作');
    await tester.pump();
    expect(_item('editor.action.deleteLines'), findsOneWidget);
    expect(_item('editor.action.sortLinesAscending'), findsOneWidget);
    expect(
      tester.widget<Text>(_shortcut('editor.action.deleteLines')).data,
      'Ctrl+Shift+K',
    );
    expect(_item('undo'), findsNothing);
  });

  _testLinux('Enter runs the selected command from help', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');
    editor.controller.applyTextInput(
      'abcd',
      selectionAnchorOffset: 4,
      selectionExtentOffset: 4,
      closeUndoGroup: true,
    );
    await tester.pump();
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '撤销');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('Enter on the command-palette entry opens quick command', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '显示并运行命令');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(
      tester.widget<EditableText>(find.byKey(_commandInput)).focusNode.hasFocus,
      isTrue,
    );
  });

  _testLinux('help excludes itself and has an empty state', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '快速帮助');
    await tester.pump();
    expect(find.byKey(_helpEmpty), findsOneWidget);
    expect(find.text('无匹配命令'), findsOneWidget);
    expect(_item('editor.action.quickHelp'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-help-list')),
      findsNothing,
    );

    // Enter with no matches keeps help open and runs nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsNothing);
  });

  _testLinux('help keybinding labels follow the platform', (
    WidgetTester tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '撤销');
    await tester.pump();
    expect(tester.widget<Text>(_shortcut('undo')).data, '⌘Z');
    expect(tester.widget<Text>(_shortcut('cursorUndo')).data, '⌘U');
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  });
}
