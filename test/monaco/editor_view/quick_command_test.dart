// Widget-level behaviour of the quick command overlay (F1), MON-F-45.
//
// Upstream reference: `standaloneCommandsQuickAccess.ts` (F1 opens the command
// provider, commands come from the editor's supported actions, Enter runs the
// selected command, Escape closes). The Dart port adapts the quick-input UI to
// the editor's own overlay pattern and exposes commands as controller metadata.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _commandOverlay = ValueKey<String>(
  'monaco-quick-command',
);
const ValueKey<String> _commandInput = ValueKey<String>(
  'monaco-quick-command-input',
);
const ValueKey<String> _commandEmpty = ValueKey<String>(
  'monaco-quick-command-empty',
);

Finder _item(String id) =>
    find.byKey(ValueKey<String>('monaco-quick-command-item-$id'));

Finder _shortcut(String id) =>
    find.byKey(ValueKey<String>('monaco-quick-command-shortcut-$id'));

bool _rowSelected(WidgetTester tester, String id) {
  final GestureDetector gesture = tester.widget<GestureDetector>(_item(id));
  final Container container = gesture.child! as Container;
  return container.color != null;
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'a',
  bool readOnly = false,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
  Widget? trailing,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (readOnly) {
    controller.options = controller.options.copyWith(readOnly: true);
  }
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: <Widget>[
            SizedBox(
              width: 500,
              height: 240,
              child: SemiCodeEditor(
                controller: controller,
                focusNode: focus,
                extraKeybindings: extraKeybindings,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus);
}

Future<void> _openQuickCommand(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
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
  _testLinux('F1 opens the command palette with metadata and shortcuts', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');

    await _openQuickCommand(tester);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(find.byKey(_commandInput), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command-list')),
      findsOneWidget,
    );
    expect(find.text('输入命令名称'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_commandInput)).focusNode.hasFocus,
      isTrue,
    );
    expect(editor.focus.hasFocus, isFalse);

    // Upstream quick command lists the command-palette action itself.
    await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    expect(
      tester.widget<Text>(_shortcut('editor.action.quickCommand')).data,
      'F1',
    );

    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(_item('undo'), findsOneWidget);
    expect(tester.widget<Text>(_shortcut('undo')).data, 'Ctrl+Z');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('filtering and Enter run the selected command', (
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

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
    expect(_item('redo'), findsNothing);
    expect(_item('cursorLeft'), findsNothing);
    // Both labels contain 撤销; the exact title sorts first.
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);

    // Redo, then the MRU order is [redo, undo]. Title order would put 撤销
    // before 重做, so this also proves recent commands come first.
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '重做');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abcd');
    expect(find.byKey(_commandOverlay), findsNothing);

    await _openQuickCommand(tester);
    expect(_item('redo'), findsOneWidget);
    expect(_item('undo'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('redo')).dy,
      lessThan(tester.getTopLeft(_item('undo')).dy),
    );
  });

  _testLinux('ArrowUp/ArrowDown choose a row and wrap around', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'AbC');
    editor.controller.setSelections(<Selection>[Selection(1, 1, 1, 4)]);
    await tester.pump();

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '转换为');
    await tester.pump();
    expect(_item('editor.action.transformToUppercase'), findsOneWidget);
    expect(_item('editor.action.transformToLowercase'), findsOneWidget);
    expect(_item('editor.action.transformToCamelcase'), findsOneWidget);
    expect(_rowSelected(tester, 'editor.action.transformToUppercase'), isTrue);

    // ArrowUp from the first row wraps to the last match; ArrowDown from the
    // last row wraps back to the first.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_rowSelected(tester, 'editor.action.transformToCamelcase'), isTrue);
    expect(_rowSelected(tester, 'editor.action.transformToUppercase'), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_rowSelected(tester, 'editor.action.transformToUppercase'), isTrue);

    // First row is Uppercase; ArrowDown selects Lowercase.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_rowSelected(tester, 'editor.action.transformToLowercase'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(find.byKey(_commandOverlay), findsNothing);
  });

  _testLinux('tapping a row runs its command', (WidgetTester tester) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'a');
    editor.controller.applyTextInput(
      'ab',
      selectionAnchorOffset: 2,
      selectionExtentOffset: 2,
      closeUndoGroup: true,
    );
    await tester.pump();
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();

    await tester.tap(_item('undo'));
    await tester.pump();
    expect(editor.controller.value, 'a');
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('no results shows an empty state and Enter does nothing', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '不存在的命令');
    await tester.pump();

    expect(find.byKey(_commandEmpty), findsOneWidget);
    expect(find.text('无匹配命令'), findsOneWidget);
    expect(_item('undo'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command-list')),
      findsNothing,
    );

    // Enter with nothing selected keeps the palette open and runs nothing.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(editor.controller.value, 'abc');
    expect(editor.focus.hasFocus, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('commands without a registered handler are not listed', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');
    // Formatting and clipboard commands are conditional registrations. This
    // controller has neither a formatting service nor a clipboard.
    expect(
      editor.controller.isCommandRegistered('editor.action.formatDocument'),
      isFalse,
    );
    expect(
      editor.controller.isCommandRegistered(
        'editor.action.clipboardCopyAction',
      ),
      isFalse,
    );
    expect(
      editor.controller.executeCommand('editor.action.formatDocument'),
      isFalse,
    );

    await _openQuickCommand(tester);
    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.formatDocument',
    );
    await tester.pump();
    expect(find.byKey(_commandEmpty), findsOneWidget);
    expect(_item('editor.action.formatDocument'), findsNothing);

    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.clipboardCopyAction',
    );
    await tester.pump();
    expect(find.byKey(_commandEmpty), findsOneWidget);
    expect(_item('editor.action.clipboardCopyAction'), findsNothing);

    // Hidden argument-only commands are metadata-only, never palette rows.
    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.applyTextEdits',
    );
    await tester.pump();
    expect(find.byKey(_commandEmpty), findsOneWidget);
  });

  _testLinux('a command that becomes unavailable reports an error', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', readOnly: true);
    int calls = 0;
    // The host claims the command is always available, but registers it as
    // writable-only. The controller refuses it; the overlay must not close
    // silently.
    editor.controller.registerCommand(
      'custom.blocked',
      (Object? argument) => calls++,
      allowReadOnly: false,
      metadata: const MonacoCommandMetadata(
        id: 'custom.blocked',
        title: '自定义阻塞命令',
        category: '扩展',
      ),
    );
    await tester.pump();

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '自定义阻塞');
    await tester.pump();
    expect(_item('custom.blocked'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, 0);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-access-error')),
      findsOneWidget,
    );
    expect(find.textContaining('无法执行命令'), findsOneWidget);
    expect(editor.focus.hasFocus, isFalse);

    // Editing the filter clears the stale error.
    await tester.enterText(find.byKey(_commandInput), '自定义阻塞命令');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-access-error')),
      findsNothing,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('read-only context hides editable commands', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', readOnly: true);
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '删除行');
    await tester.pump();
    expect(find.byKey(_commandEmpty), findsOneWidget);
    expect(_item('editor.action.deleteLines'), findsNothing);

    await tester.enterText(find.byKey(_commandInput), '向左移动光标');
    await tester.pump();
    expect(_item('cursorLeft'), findsOneWidget);
    expect(editor.controller.readOnly, isTrue);
  });

  _testLinux('focus loss closes the overlay and keeps the new focus owner', (
    WidgetTester tester,
  ) async {
    final FocusNode otherFocus = FocusNode();
    addTearDown(otherFocus.dispose);
    await _pumpEditor(
      tester,
      text: 'abc',
      trailing: SizedBox(
        width: 100,
        height: 24,
        child: Focus(focusNode: otherFocus, child: const SizedBox.expand()),
      ),
    );
    await _openQuickCommand(tester);
    expect(find.byKey(_commandOverlay), findsOneWidget);

    otherFocus.requestFocus();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(otherFocus.hasFocus, isTrue);
  });

  _testLinux('tapping outside the palette closes it and restores focus', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-access-barrier')),
      findsOneWidget,
    );

    // The palette is 420 wide and centered in a 500 wide editor: x=5 is
    // outside it and lands on the modal barrier.
    await tester.tapAt(const Offset(5, 100));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('F1 and host bindings resolve through the keymap', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: 'abc',
      extraKeybindings: <KeybindingRule>[
        KeybindingRule(
          const EditorKeyChord(EditorKey.keyP, ctrl: true),
          MonacoQuickAccessCommands.quickCommand,
        ),
      ],
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    // The default F1 rule still works alongside the host binding.
    await _openQuickCommand(tester);
    expect(find.byKey(_commandOverlay), findsOneWidget);
  });
}
