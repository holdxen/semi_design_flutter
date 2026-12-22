// Widget-level behaviour of the quick command overlay (F1), MON-F-45.
//
// Upstream reference: `standaloneCommandsQuickAccess.ts` (F1 opens the command
// provider, commands come from the editor's supported actions, Enter runs the
// selected command, Escape closes). The Dart port adapts the quick-input UI to
// the editor's own overlay pattern and exposes commands as controller metadata.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsHandle;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_history.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_command_dialog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/quick_command.dart';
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
  CommandsHistory? commandHistory,
  Set<String>? suggestedCommandIds,
  bool? suggestCommands,
  QuickCommandErrorDialogHandler? onShowErrorDialog,
  Map<String, Object?>? extraOptions,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (readOnly) {
    controller.options = controller.options.copyWith(readOnly: true);
  }
  if (extraOptions != null) {
    controller.options = controller.options.copyWith(
      extraOptions: extraOptions,
    );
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
                commandHistory: commandHistory,
                suggestedCommandIds: suggestedCommandIds,
                suggestCommands: suggestCommands,
                onShowErrorDialog: onShowErrorDialog,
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

class _FakeHistoryStorage implements CommandsHistoryStorage {
  final Map<String, Object?> values = <String, Object?>{};
  int stringWrites = 0;
  int numberWrites = 0;

  @override
  String? readString(String key) {
    final Object? value = values[key];
    return value is String ? value : null;
  }

  @override
  void writeString(String key, String value) {
    stringWrites++;
    values[key] = value;
  }

  @override
  int? readNumber(String key) {
    final Object? value = values[key];
    return value is int ? value : null;
  }

  @override
  void writeNumber(String key, int value) {
    numberWrites++;
    values[key] = value;
  }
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
    // The filter matches the '转换' category, so the indentation commands come
    // first: they are declared before the transformations
    // (`command_catalog.dart`'s `_d(...)` order inside the `转换` category) and
    // the picker keeps that order, exactly like upstream `Array.prototype
    // .sort`, which is stable.
    expect(_item('editor.action.transformToUppercase'), findsOneWidget);
    expect(_item('editor.action.transformToLowercase'), findsOneWidget);
    expect(_item('editor.action.transformToCamelcase'), findsOneWidget);
    expect(_rowSelected(tester, 'editor.action.indentationToTabs'), isTrue);

    // ArrowUp from the first row wraps to the last match; ArrowDown from the
    // last row wraps back to the first.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(_rowSelected(tester, 'editor.action.transformToCamelcase'), isTrue);
    expect(_rowSelected(tester, 'editor.action.indentationToTabs'), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_rowSelected(tester, 'editor.action.indentationToTabs'), isTrue);

    // Move down to the row that uppercases the selection.
    for (int i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(_rowSelected(tester, 'editor.action.transformToUppercase'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'ABC');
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
    // Upstream `ICommandService.getCommands()` only returns registered
    // commands; unregistered/hidden ids never become rows. A filter of >= 3
    // characters can still surface TF-IDF "similar commands", so the empty
    // state is not asserted here (only the row absence).
    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.formatDocument',
    );
    await tester.pump();
    expect(_item('editor.action.formatDocument'), findsNothing);

    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.clipboardCopyAction',
    );
    await tester.pump();
    expect(_item('editor.action.clipboardCopyAction'), findsNothing);

    // Hidden argument-only commands are metadata-only, never palette rows.
    await tester.enterText(
      find.byKey(_commandInput),
      'editor.action.applyTextEdits',
    );
    await tester.pump();
    expect(_item('editor.action.applyTextEdits'), findsNothing);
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

  _testLinux('recently used commands are grouped under a separator', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', commandHistory: history);
    editor.controller.applyTextInput(
      'abcd',
      selectionAnchorOffset: 4,
      selectionExtentOffset: 4,
      closeUndoGroup: true,
    );
    await tester.pump();

    // MRU is recorded through the injected `CommandsHistory` service, like
    // upstream `AbstractCommandsQuickAccessProvider.toCommandPick.accept`.
    expect(history.peek('undo'), isNull);
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(history.peek('undo'), isNotNull);

    // Empty filter: recently used command first, under the "recently used"
    // separator (`localize('recentlyUsed', "recently used")`).
    await tester.pump();
    await _openQuickCommand(tester);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command-separator-0')),
      findsOneWidget,
    );
    expect(find.text('最近使用'), findsOneWidget);
    // The recently used command is the first command row, immediately below
    // the separator; untouched commands follow the "other commands" separator.
    expect(
      tester.getTopLeft(_item('undo')).dy,
      greaterThan(
        tester
            .getTopLeft(
              find.byKey(
                const ValueKey<String>('monaco-quick-command-separator-0'),
              ),
            )
            .dy,
      ),
    );
    expect(find.text('其他命令'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(find.text('其他命令')).dy),
    );
  });

  _testLinux('similar commands appear under their own separator', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    // >= 3 characters with no direct label/alias/id match falls back to the
    // TF-IDF tier (`TFIDF_THRESHOLD = 0.5`, at most 5 results).
    await tester.enterText(
      find.byKey(_commandInput),
      'transform uppercase zzz',
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command-separator-0')),
      findsOneWidget,
    );
    expect(find.text('相似命令'), findsOneWidget);
    expect(_item('editor.action.transformToUppercase'), findsOneWidget);
  });

  _testLinux('matching label ranges are highlighted', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();

    final Text label = tester.widget<Text>(
      find.byKey(const ValueKey<String>('monaco-quick-command-label-undo')),
    );
    final InlineSpan? span = label.textSpan;
    expect(span, isNotNull);
    final List<InlineSpan> children = (span! as TextSpan).children!
        .cast<InlineSpan>();
    final List<String> highlighted = <String>[
      for (final InlineSpan child in children)
        if (child is TextSpan && child.style?.fontWeight == FontWeight.w600)
          child.text ?? '',
    ];
    expect(highlighted, <String>['撤销']);
  });

  _testLinux('a leading > prefix is filtered like upstream filterValue', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '>撤销');
    await tester.pump();
    // `picker.filterValue = value => value.substring(descriptor.prefix.length)`
    // strips the command provider's `>`, so the query still matches.
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
  });

  _testLinux('typing : switches to the goto line provider', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    // Upstream `quickAccess.ts` re-creates the picker for the provider of the
    // typed prefix; `:` belongs to the Go to Line provider.
    await tester.enterText(find.byKey(_commandInput), ':');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('typing :: switches to the goto offset provider', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc\ndef\nghi\n');
    await _openQuickCommand(tester);
    // `standaloneGotoLineQuickAccess.ts` registers the goto-line provider twice:
    // for `GO_TO_LINE_PREFIX` `:` and `GO_TO_OFFSET_PREFIX` `::`. Upstream
    // `registerPickerListeners` re-creates the picker whenever the value
    // resolves to a different provider and `getQuickAccessProvider` resolves
    // the *longest* matching prefix, so `::` must reach the offset flavour.
    await tester.enterText(find.byKey(_commandInput), '::8');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    final Finder gotoLine = find.byKey(
      const ValueKey<String>('monaco-goto-line'),
    );
    expect(gotoLine, findsOneWidget);
    // The provider keeps the offset prefix in the picker value and strips only
    // one `:` (`updatePickerAndEditor`'s
    // `picker.value.trim().substring(GO_TO_LINE_PREFIX.length)`), so `parsePosition`
    // sees `:8` and switches to offset mode.
    final TextField field = tester.widget<TextField>(gotoLine);
    expect(field.controller!.text, '::8');
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-goto-line-preview')),
          )
          .data,
      '按 Enter 转到第 2 行第 4 列。',
    );
    // Offset 8 (1-based) is the 4th column of the 2nd line.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(editor.controller.primarySelection.getPosition().lineNumber, 2);
    expect(editor.controller.primarySelection.getPosition().column, 4);
  });

  _testLinux('the goto offset command opens the offset provider with ::', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc\ndef\nghi\n');
    // `GotoOffsetAction.run` calls
    // `quickAccess.show(GO_TO_OFFSET_PREFIX)` — the picker starts in offset mode.
    await tester.runAsync(() async {
      // no-op async boundary: keeps the command scheduling like the widget path
    });
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pump();
    await tester.pump();
    await tester.enterText(find.byKey(_commandInput), '转到偏移');
    await tester.pump();
    expect(_item('editor.action.gotoOffset'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    final TextField field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
    );
    expect(field.controller!.text, '::');
    // Upstream `picker.buttons = inOffsetMode ? [offsetButton] : []`.
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line-zero-based-toggle')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('aliases are search terms but are not rendered', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc');
    await _openQuickCommand(tester);
    // Upstream `StandaloneCommandsQuickAccessProvider` is constructed with
    // `showAlias: false`: the alias matches, the row shows the category and
    // never the alias text as detail.
    await tester.enterText(find.byKey(_commandInput), 'Command Palette');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    expect(find.text('命令面板'), findsWidgets);
    expect(
      find.descendant(
        of: _item('editor.action.quickCommand'),
        matching: find.text('Command Palette'),
      ),
      findsNothing,
    );
  });

  _testLinux('an injected command history persists on dispose', (
    WidgetTester tester,
  ) async {
    final _FakeHistoryStorage storage = _FakeHistoryStorage();
    final CommandsHistory history = CommandsHistory(storage: storage);
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', commandHistory: history);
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
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(history.peek('undo'), isNotNull);

    // Upstream saves the command history on shutdown; the port's
    // `CommandsHistory.push` already persisted when the command ran, so the
    // cache is present by the time the widget is disposed (the dispose-time
    // `save()` is a no-op).
    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"key":"undo"'),
    );
  });

  _testLinux(
    'MRU writes through storage when a command runs; dispose does not rewrite',
    (WidgetTester tester) async {
      final _FakeHistoryStorage storage = _FakeHistoryStorage();
      final CommandsHistory history = CommandsHistory(storage: storage);
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'abc', commandHistory: history);
      editor.controller.applyTextInput(
        'abcd',
        selectionAnchorOffset: 4,
        selectionExtentOffset: 4,
        closeUndoGroup: true,
      );
      await tester.pump();
      expect(storage.stringWrites, 0);

      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(editor.controller.value, 'abc');
      expect(history.peek('undo'), isNotNull);

      // `CommandsHistory.push` persists immediately (upstream saves on
      // shutdown, which a Flutter widget cannot observe): the cache is already
      // on storage before the widget is disposed and can be reloaded by a new
      // instance.
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
      expect(
        storage.readString(CommandsHistory.prefKeyCache),
        contains('"key":"undo"'),
      );
      expect(CommandsHistory(storage: storage).recentIds, <String>['undo']);

      await tester.pumpWidget(const SizedBox.shrink());
      // The dispose-time `save()` is a no-op because the mutation already
      // cleared `hasChanges`; no double/extra write happens.
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
    },
  );

  _testLinux('removing a recently used command persists immediately', (
    WidgetTester tester,
  ) async {
    final _FakeHistoryStorage storage = _FakeHistoryStorage();
    final CommandsHistory history = CommandsHistory(storage: storage)
      ..push('undo');
    expect(storage.stringWrites, 1);
    await _pumpEditor(tester, text: 'abc', commandHistory: history);
    await _openQuickCommand(tester);
    expect(find.byKey(quickCommandRemoveButtonKey('undo')), findsOneWidget);

    await tester.tap(find.byKey(quickCommandRemoveButtonKey('undo')));
    await tester.pump();
    expect(history.peek('undo'), isNull);
    // `CommandsHistory.remove` persists the deletion right away.
    expect(storage.stringWrites, 2);
    expect(storage.numberWrites, 2);
    expect(CommandsHistory(storage: storage).peek('undo'), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(storage.stringWrites, 2);
    expect(storage.numberWrites, 2);
  });

  _testLinux('recently used rows show a Remove from Recently Used button', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory()..push('undo');
    await _pumpEditor(tester, text: 'abc', commandHistory: history);
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();

    // `toCommandPick` adds the button to picks with a MRU entry, as the last
    // button of the row (`iconClass: Codicon.close`); untouched commands have
    // no remove button.
    expect(find.byKey(quickCommandRemoveButtonKey('undo')), findsOneWidget);
    expect(
      find.byKey(quickCommandRemoveButtonKey('cursorUndo')),
      findsNothing,
    );
    expect(find.byTooltip(quickCommandRemoveTooltip), findsOneWidget);
  });

  _testLinux('recently used rows expose the remove action to semantics', (
    WidgetTester tester,
  ) async {
    // `testWidgets` verifies every semantics handle was disposed before the
    // test teardown runs.
    final SemanticsHandle handle = tester.ensureSemantics();
    try {
      final CommandsHistory history = CommandsHistory()..push('undo');
      await _pumpEditor(tester, text: 'abc', commandHistory: history);
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();

      // The row excludes descendant semantics, so the remove button is offered
      // as a labelled custom action on the row node (upstream exposes it as a
      // labelled button); other rows have no such action.
      expect(
        tester.getSemantics(_item('undo')),
        isSemantics(
          customActions: <CustomSemanticsAction>[
            const CustomSemanticsAction(label: quickCommandRemoveTooltip),
          ],
        ),
      );
      expect(
        tester.getSemantics(_item('cursorUndo')),
        isSemantics(customActions: const <CustomSemanticsAction>[]),
      );
    } finally {
      handle.dispose();
    }
  });

  _testLinux('the remove button drops the MRU entry without running the command', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory()..push('undo');
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', commandHistory: history);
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
    expect(history.peek('undo'), isNotNull);

    await tester.tap(find.byKey(quickCommandRemoveButtonKey('undo')));
    await tester.pump();

    // `trigger` calls `commandsHistory.remove` and returns REMOVE_ITEM: the
    // entry and the row disappear, the command is not executed and the picker
    // stays open.
    expect(history.peek('undo'), isNull);
    expect(_item('undo'), findsNothing);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(editor.controller.value, 'abcd');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
  });

  _testLinux('a removed command returns under its normal group after filtering', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory()..push('undo');
    await _pumpEditor(tester, text: 'abc', commandHistory: history);
    await _openQuickCommand(tester);
    await tester.pump();

    // Empty filter: the MRU entry is the first row, under the recently-used
    // separator, with its remove button.
    expect(find.text('最近使用'), findsOneWidget);
    await tester.tap(find.byKey(quickCommandRemoveButtonKey('undo')));
    await tester.pump();
    expect(_item('undo'), findsNothing);

    // A filter change is a new upstream `_getPicks` run: the command is back
    // (now in its normal group) but no longer recently used.
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(_item('undo'), findsOneWidget);
    expect(find.byKey(quickCommandRemoveButtonKey('undo')), findsNothing);
    expect(history.peek('undo'), isNull);
  });

  _testLinux('suggested commands are grouped under a commonly used separator', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: 'abc',
      suggestedCommandIds: <String>{'undo'},
    );
    await _openQuickCommand(tester);
    await tester.pump();

    // Upstream `addCommonlyUsedSeparator = !!options.suggestedCommandIds`:
    // the separator goes before the first suggested pick that is neither
    // recently used nor a tf-idf result, and the suggested pick sorts before
    // the untouched ones.
    expect(find.text('常用命令'), findsOneWidget);
    expect(find.text('其他命令'), findsOneWidget);
    expect(_item('undo'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('undo')).dy,
      greaterThan(tester.getTopLeft(find.text('常用命令')).dy),
    );
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(find.text('其他命令')).dy),
    );
  });

  _testLinux('two suggested commands keep the provider pick order', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: 'abc',
      suggestedCommandIds: <String>{'undo', 'cursorUndo'},
    );
    await _openQuickCommand(tester);
    await tester.pump();

    // The upstream comparator returns 0 for two suggestions ("honor the order
    // of the array") and relies on the stable sort; the port keeps the
    // candidate order explicitly, so the catalog order (`cursorUndo` before
    // `undo`) wins over the label order (`撤销` before `撤销光标更改`).
    expect(_item('cursorUndo'), findsOneWidget);
    expect(_item('undo'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('cursorUndo')).dy,
      lessThan(tester.getTopLeft(_item('undo')).dy),
    );
    // The suggested block is contiguous and the other-commands separator
    // comes after it.
    expect(find.text('其他命令'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(find.text('其他命令')).dy),
    );
  });

  _testLinux('absent suggested ids keep the plain recently-used grouping', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory()..push('undo');
    await _pumpEditor(tester, text: 'abc', commandHistory: history);
    await _openQuickCommand(tester);
    await tester.pump();

    // The standalone Monaco provider passes no `suggestedCommandIds`
    // (`StandaloneCommandsQuickAccessProvider` uses `{ showAlias: false }`
    // only), so upstream emits no "commonly used" separator and the default
    // port behaviour is unchanged.
    expect(find.text('常用命令'), findsNothing);
    expect(find.text('最近使用'), findsOneWidget);
    expect(find.text('其他命令'), findsOneWidget);
  });

  _testLinux(
    'experimental.suggestCommands=false hides the commonly used group',
    (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        text: 'abc',
        suggestedCommandIds: <String>{'cursorUndo'},
        extraOptions: <String, Object?>{'experimental.suggestCommands': false},
      );
      await _openQuickCommand(tester);
      // Filter to the two `撤销` rows so both are laid out in the lazy list.
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();

      // Upstream `updateOptions` only fills `suggestedCommandIds` when
      // `config.experimental.suggestCommands` is true; with the switch off the
      // palette must fall back to the plain grouping even when ids are given.
      expect(find.text('常用命令'), findsNothing);
      expect(_item('undo'), findsOneWidget);
      expect(_item('cursorUndo'), findsOneWidget);
      // Plain label sort wins again: `撤销` precedes `撤销光标更改`. With the
      // suggestion active `cursorUndo` would sort before `undo`.
      expect(
        tester.getTopLeft(_item('undo')).dy,
        lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
      );
    },
  );

  _testLinux(
    'experimental.suggestCommands=true shows the commonly used group',
    (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        text: 'abc',
        suggestedCommandIds: <String>{'undo'},
        extraOptions: <String, Object?>{'experimental.suggestCommands': true},
      );
      await _openQuickCommand(tester);
      await tester.pump();

      expect(find.text('常用命令'), findsOneWidget);
      expect(find.text('其他命令'), findsOneWidget);
      expect(
        tester.getTopLeft(_item('undo')).dy,
        greaterThan(tester.getTopLeft(find.text('常用命令')).dy),
      );
      expect(
        tester.getTopLeft(_item('undo')).dy,
        lessThan(tester.getTopLeft(find.text('其他命令')).dy),
      );
    },
  );

  _testLinux(
    'the full upstream suggestCommands key and live option changes gate the group',
    (WidgetTester tester) async {
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            suggestedCommandIds: <String>{'undo'},
            extraOptions: <String, Object?>{
              'workbench.commandPalette.experimental.suggestCommands': false,
            },
          );
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      expect(find.text('常用命令'), findsNothing);

      // `CommandsQuickAccessProvider.updateOptions` reacts to configuration
      // changes; the port's option surface is the live `controller.options`.
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.commandPalette.experimental.suggestCommands': true,
        },
      );
      await tester.pump();
      expect(find.text('常用命令'), findsOneWidget);
      expect(_item('undo'), findsOneWidget);

      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{'experimental.suggestCommands': false},
      );
      await tester.pump();
      expect(find.text('常用命令'), findsNothing);
      expect(_item('undo'), findsOneWidget);
    },
  );

  _testLinux('widget suggestCommands parameter gates the group', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: 'abc',
      suggestedCommandIds: <String>{'cursorUndo'},
      suggestCommands: false,
      extraOptions: <String, Object?>{'experimental.suggestCommands': true},
    );
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    // The explicit widget parameter wins over the extraOptions switch.
    expect(find.text('常用命令'), findsNothing);
    expect(_item('cursorUndo'), findsOneWidget);
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
    );
  });

  _testLinux(
    'suggestCommands without a product list does not derive ids from history',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory()..push('undo');
      await _pumpEditor(
        tester,
        text: 'abc',
        commandHistory: history,
        suggestCommands: true,
      );
      await _openQuickCommand(tester);
      await tester.pump();

      // Upstream takes the suggested ids from
      // `productService.commandPaletteSuggestedCommandIds`, never from MRU
      // usage; with no host-supplied ids there is no "commonly used" group,
      // only the recently-used one.
      expect(find.text('最近使用'), findsOneWidget);
      expect(find.text('常用命令'), findsNothing);
      expect(_item('undo'), findsOneWidget);
    },
  );

  _testLinux('suggestCommands=true with an empty id set adds no group', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(
      tester,
      text: 'abc',
      suggestedCommandIds: <String>{},
      suggestCommands: true,
    );
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    // Upstream requires `commandPaletteSuggestedCommandIds?.length`.
    expect(find.text('常用命令'), findsNothing);
    expect(_item('undo'), findsOneWidget);
  });

  _testLinux('a host error dialog handler replaces the self-drawn modal', (
    WidgetTester tester,
  ) async {
    final List<({String message, String? detail})> calls =
        <({String message, String? detail})>[];
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          readOnly: true,
          onShowErrorDialog: (String message, String? detail) {
            calls.add((message: message, detail: detail));
          },
        );
    editor.controller.registerCommand(
      'custom.blocked',
      (Object? argument) {},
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
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    // Upstream `dialogService.error(localize('canNotRun'), toErrorMessage)`
    // is replaced by the host hook with the same (message, detail) pair.
    expect(calls, hasLength(1));
    expect(calls.single.message, contains('执行失败'));
    expect(calls.single.message, contains('自定义阻塞命令'));
    expect(calls.single.detail, isNotNull);
    expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
    // The palette stays open behind the host dialog, like upstream.
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-access-error')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux(
    'a pending host dialog keeps the palette alive and restores filter focus',
    (WidgetTester tester) async {
      final Completer<void> hostDialog = Completer<void>();
      int calls = 0;
      final FocusNode otherFocus = FocusNode();
      addTearDown(otherFocus.dispose);
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            readOnly: true,
            trailing: Focus(
              focusNode: otherFocus,
              child: const SizedBox(width: 20, height: 20),
            ),
            onShowErrorDialog: (String message, String? detail) {
              calls++;
              return hostDialog.future;
            },
          );
      editor.controller.registerCommand(
        'custom.blocked',
        (Object? argument) {},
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
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(calls, 1);
      expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byKey(_commandInput))
            .focusNode
            .hasFocus,
        isTrue,
      );

      // While the host dialog's future is pending, palette shortcuts are inert
      // (upstream's dialog is modal over the picker).
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsOneWidget);

      // Losing focus (the host dialog taking focus) must not close the picker
      // behind the modal host dialog.
      otherFocus.requestFocus();
      await tester.pump();
      expect(otherFocus.hasFocus, isTrue);
      expect(find.byKey(_commandOverlay), findsOneWidget);

      hostDialog.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byKey(_commandInput))
            .focusNode
            .hasFocus,
        isTrue,
      );

      // The palette is usable again once the host dialog closed.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(editor.focus.hasFocus, isTrue);
    },
  );

  _testLinux('a failing command shows a modal error dialog', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', readOnly: true);
    int calls = 0;
    // Registered with `editorReadonly` disallowing it, so executeCommand
    // refuses the handler and upstream reports the rejection through
    // `dialogService.error(..., toErrorMessage(error))`.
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
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, 0);

    expect(find.byKey(quickCommandErrorDialogKey), findsOneWidget);
    expect(find.byKey(quickCommandErrorDialogMessageKey), findsOneWidget);
    expect(find.byKey(quickCommandErrorDialogDetailKey), findsOneWidget);
    expect(find.textContaining('执行失败'), findsOneWidget);
    // The picker stays behind the modal dialog, with its inline reminder.
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-access-error')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(quickCommandErrorDialogOkKey));
    await tester.pump();
    expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
    expect(find.byKey(_commandOverlay), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('a throwing command reports its error text as dialog detail', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc');
    editor.controller.registerCommand(
      'custom.throwing',
      (Object? argument) => throw StateError('boom'),
      metadata: const MonacoCommandMetadata(
        id: 'custom.throwing',
        title: '自定义抛错命令',
        category: '扩展',
      ),
    );
    await tester.pump();

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '自定义抛错');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(find.byKey(quickCommandErrorDialogKey), findsOneWidget);
    // `toErrorMessage(error)` becomes the dialog detail.
    expect(
      tester.widget<Text>(find.byKey(quickCommandErrorDialogDetailKey)).data,
      contains('boom'),
    );
    expect(find.byKey(_commandOverlay), findsOneWidget);

    await tester.tap(find.byKey(quickCommandErrorDialogOkKey));
    await tester.pump();
    expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
  });

  _testLinux('Escape dismisses only the error dialog and restores the filter', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester, text: 'abc', readOnly: true);
    editor.controller.registerCommand(
      'custom.blocked',
      (Object? argument) {},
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
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(quickCommandErrorDialogKey), findsOneWidget);

    // The dialog is modal: Escape/Enter dismiss it first, keep the picker
    // open and give the filter field its focus back.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_commandInput)).focusNode.hasFocus,
      isTrue,
    );

    // A second Escape now closes the picker and returns focus to the editor.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('a command that runs does not show the error dialog', (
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
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(editor.controller.value, 'abc');
    expect(find.byKey(quickCommandErrorDialogKey), findsNothing);
    expect(find.byKey(_commandOverlay), findsNothing);
  });
}
