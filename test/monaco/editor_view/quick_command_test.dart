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
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_command_dialog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/quick_command.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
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
const ValueKey<String> _helpOverlay = ValueKey<String>('monaco-quick-help');
const ValueKey<String> _helpInput = ValueKey<String>('monaco-quick-help-input');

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
  int? commandHistoryLength,
  Set<String>? suggestedCommandIds,
  bool? suggestCommands,
  bool? preserveInput,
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
                commandHistoryLength: commandHistoryLength,
                suggestedCommandIds: suggestedCommandIds,
                suggestCommands: suggestCommands,
                preserveInput: preserveInput,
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

String _commandInputText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_commandInput)).controller.text;

String _helpInputText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_helpInput)).controller.text;

/// Types [query] into an open command palette and runs the selected row.
Future<void> _acceptQuickCommand(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(_commandInput), query);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
}

/// Opens the palette, accepts [query], and asserts the palette closed.
Future<void> _runQuickCommandQuery(WidgetTester tester, String query) async {
  await _openQuickCommand(tester);
  await _acceptQuickCommand(tester, query);
  expect(find.byKey(_commandOverlay), findsNothing, reason: query);
}

/// Adds an undo step (`abc` -> `abcd`) so undo/redo are executable.
Future<void> _seedUndoRedo(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  controller.applyTextInput(
    'abcd',
    selectionAnchorOffset: 4,
    selectionExtentOffset: 4,
    closeUndoGroup: true,
  );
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
  // Upstream `QuickAccessController.lastAcceptedPickerValues` is a single
  // workbench-wide map (one `IQuickAccessController` service); the port's
  // default is `QuickAccessMemory.shared`, so each test starts from an empty
  // memory like a fresh workbench.
  setUp(QuickAccessMemory.shared.clear);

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

    // Upstream `CommandsHistory.push` only marks the cache dirty and saves on
    // shutdown; the widget's dispose is the port's shutdown point. The accepted
    // command therefore stays batched in memory until then.
    expect(history.hasChanges, isTrue);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    expect(storage.readString(CommandsHistory.prefKeyCache), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    // The dispose-time `save()` is upstream `saveState`: it flushes the
    // batched cache and counter once.
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(
      storage.readString(CommandsHistory.prefKeyCache),
      contains('"key":"undo"'),
    );
    expect(CommandsHistory(storage: storage).recentIds, <String>['undo']);
  });

  _testLinux(
    'MRU batches in memory until shutdown; dispose flushes the cache once',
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

      // `CommandsHistory.push` sets `hasChanges = true` only: storage is
      // written on shutdown, so a non-shutdown `onWillSaveState(NONE)` leaves
      // the accepted command in memory and a new instance still sees nothing.
      expect(history.hasChanges, isTrue);
      expect(storage.stringWrites, 0);
      expect(storage.numberWrites, 0);
      expect(storage.readString(CommandsHistory.prefKeyCache), isNull);
      history.onWillSaveState(CommandsHistorySaveStateReason.none);
      expect(storage.stringWrites, 0);
      expect(CommandsHistory(storage: storage).recentIds, isEmpty);

      // The widget's dispose is the port's shutdown point: its `save()` behaves
      // like a shutdown `onWillSaveState`, flushing the single pending batch.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
      expect(
        storage.readString(CommandsHistory.prefKeyCache),
        contains('"key":"undo"'),
      );
      expect(CommandsHistory(storage: storage).recentIds, <String>['undo']);

      // A further shutdown is idempotent through `hasChanges`: no rewrite.
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
    },
  );

  _testLinux('removing a recently used command batches until shutdown', (
    WidgetTester tester,
  ) async {
    final _FakeHistoryStorage storage = _FakeHistoryStorage();
    final CommandsHistory history = CommandsHistory(storage: storage)
      ..push('undo');
    expect(storage.stringWrites, 0);
    await _pumpEditor(tester, text: 'abc', commandHistory: history);
    await _openQuickCommand(tester);
    expect(find.byKey(quickCommandRemoveButtonKey('undo')), findsOneWidget);

    await tester.tap(find.byKey(quickCommandRemoveButtonKey('undo')));
    await tester.pump();
    expect(history.peek('undo'), isNull);
    // `CommandsHistory.remove` marks the history dirty; the deletion reaches
    // storage at shutdown only. The earlier push was batched too, so a reload
    // before the flush still sees the empty persisted cache.
    expect(history.hasChanges, isTrue);
    expect(storage.stringWrites, 0);
    expect(storage.numberWrites, 0);
    expect(CommandsHistory(storage: storage).peek('undo'), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    // Dispose flushes the batch once; a further shutdown does not rewrite.
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
    expect(CommandsHistory(storage: storage).peek('undo'), isNull);
    history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
    expect(storage.stringWrites, 1);
    expect(storage.numberWrites, 1);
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
      suggestCommands: true,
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
      suggestCommands: true,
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
    'suggested ids without an explicit suggestCommands gate add no group (upstream default false)',
    (WidgetTester tester) async {
      await _pumpEditor(
        tester,
        text: 'abc',
        suggestedCommandIds: <String>{'undo'},
      );
      await _openQuickCommand(tester);
      // Filter to the two `撤销` rows so both are laid out in the lazy list.
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      // Upstream `updateOptions`: `config.experimental.suggestCommands &&
      // productService.commandPaletteSuggestedCommandIds?.length`; the setting
      // defaults to false (`workbench.contribution.ts:549-554`), so supplying
      // the product list alone adds no "commonly used" group. With no history
      // and no suggested group upstream adds no separators at all
      // (`addOtherSeparator` starts false), so the list is the plain
      // label-sorted commands.
      expect(find.text('常用命令'), findsNothing);
      expect(find.text('最近使用'), findsNothing);
      expect(find.text('其他命令'), findsNothing);
      expect(_item('undo'), findsOneWidget);
      expect(_item('cursorUndo'), findsOneWidget);
      expect(
        tester.getTopLeft(_item('undo')).dy,
        lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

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

  // -------------------------------------------------------------------------
  // `workbench.commandPalette.history`
  // (`CommandsHistory.getConfiguredCommandHistoryLength` -> LRU `limit`)
  // -------------------------------------------------------------------------

  _testLinux(
    'workbench.commandPalette.history caps the MRU list and its grouping',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.history': 2,
            },
          );
      // The configured number becomes the LRU limit before any entry exists
      // (`CommandsHistory.getConfiguredCommandHistoryLength` feeds
      // `cache.limit`).
      expect(history.length, 2);
      await _seedUndoRedo(tester, editor.controller);

      await _runQuickCommandQuery(tester, '撤销'); // undo
      await _runQuickCommandQuery(tester, '重做'); // redo
      await _runQuickCommandQuery(tester, '撤销光标'); // cursorUndo
      expect(editor.controller.value, 'abcd');
      expect(history.recentIds, <String>['cursorUndo', 'redo']);
      expect(history.peek('undo'), isNull);

      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      // `撤销` matches undo and cursorUndo; only cursorUndo survived the cap,
      // so it is the recently-used group and undo falls back under "other".
      expect(find.text('最近使用'), findsOneWidget);
      expect(find.text('其他命令'), findsOneWidget);
      final double recent = tester.getTopLeft(find.text('最近使用')).dy;
      final double other = tester.getTopLeft(find.text('其他命令')).dy;
      expect(tester.getTopLeft(_item('cursorUndo')).dy, greaterThan(recent));
      expect(tester.getTopLeft(_item('cursorUndo')).dy, lessThan(other));
      expect(tester.getTopLeft(_item('undo')).dy, greaterThan(other));
      expect(_rowSelected(tester, 'cursorUndo'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux('workbench.commandPalette.history=0 disables command history', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          commandHistory: history,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.history': 0,
          },
        );
    expect(history.length, 0);
    await _seedUndoRedo(tester, editor.controller);
    await _runQuickCommandQuery(tester, '撤销');
    expect(editor.controller.value, 'abc');
    // `LRUCache(0)`: the push is trimmed immediately.
    expect(history.size, 0);
    expect(history.peek('undo'), isNull);

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
    // No entry is in history, so no recently-used/other separators appear;
    // untouched commands sort by label (`撤销` before `撤销光标更改`).
    expect(find.text('最近使用'), findsNothing);
    expect(find.text('其他命令'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-command-separator-0')),
      findsNothing,
    );
    expect(
      tester.getTopLeft(_item('undo')).dy,
      lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux(
    'an injected history keeps its own length when no setting is supplied',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory(length: 2);
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'abc', commandHistory: history);
      await _seedUndoRedo(tester, editor.controller);
      await _runQuickCommandQuery(tester, '撤销');
      await _runQuickCommandQuery(tester, '重做');
      await _runQuickCommandQuery(tester, '撤销光标');
      // Upstream would use the configuration default 50, but the port's
      // injected `CommandsHistory` seam owns its capacity when the widget is
      // not configured; applying a default would clobber the host's choice.
      expect(history.length, 2);
      expect(history.recentIds, <String>['cursorUndo', 'redo']);
      expect(history.peek('undo'), isNull);
    },
  );

  _testLinux('widget commandHistoryLength wins over the extraOptions key', (
    WidgetTester tester,
  ) async {
    // No injected history: the widget-owned history is the one configured.
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          commandHistoryLength: 2,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.history': 5,
          },
        );
    await _seedUndoRedo(tester, editor.controller);
    await _runQuickCommandQuery(tester, '撤销');
    await _runQuickCommandQuery(tester, '重做');
    await _runQuickCommandQuery(tester, '撤销光标');

    // With the widget override (2) undo was evicted even though the
    // extraOptions key says 5: filtering to `撤销` leaves cursorUndo as the
    // only recently-used match and undo under "other commands". If the 5 had
    // won, both would be in history and no "other commands" group would show.
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(find.text('最近使用'), findsOneWidget);
    expect(find.text('其他命令'), findsOneWidget);
    expect(_rowSelected(tester, 'cursorUndo'), isTrue);
    expect(
      tester.getTopLeft(_item('undo')).dy,
      greaterThan(tester.getTopLeft(find.text('其他命令')).dy),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('removing the history key restores the widget-owned default 50', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          extraOptions: <String, Object?>{
            'workbench.commandPalette.history': 2,
          },
        );
    await _seedUndoRedo(tester, editor.controller);
    await _runQuickCommandQuery(tester, '撤销');
    await _runQuickCommandQuery(tester, '重做');
    await _runQuickCommandQuery(tester, '撤销光标');
    // Configured 2: undo was evicted; cursorUndo is the MRU match for 撤销.
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    expect(_rowSelected(tester, 'cursorUndo'), isTrue);

    // Upstream `getConfiguredCommandHistoryLength` falls back to the default
    // 50 when the setting is absent; the widget-owned history restores it.
    editor.controller.options = editor.controller.options.copyWith(
      extraOptions: <String, Object?>{},
    );
    await tester.pump();

    // Pick undo (second row) after the capacity is back to 50: with capacity
    // 2 this push would evict redo, with 50 all three entries survive.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(_rowSelected(tester, 'undo'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(editor.controller.value, 'abc');

    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '重做');
    await tester.pump();
    expect(_item('redo'), findsOneWidget);
    // `重做` also matches cursorRedo (`重做光标更改`); redo is the
    // recently-used one and therefore sits above the "other commands" group.
    expect(find.text('最近使用'), findsOneWidget);
    expect(find.text('其他命令'), findsOneWidget);
    expect(_rowSelected(tester, 'redo'), isTrue);
    expect(
      tester.getTopLeft(_item('redo')).dy,
      greaterThan(tester.getTopLeft(find.text('最近使用')).dy),
    );
    expect(
      tester.getTopLeft(_item('redo')).dy,
      lessThan(tester.getTopLeft(find.text('其他命令')).dy),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux(
    'live history length changes trim, batch and rebuild the open palette',
    (WidgetTester tester) async {
      final _FakeHistoryStorage storage = _FakeHistoryStorage();
      final CommandsHistory history = CommandsHistory(storage: storage);
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.history': 3,
            },
          );
      await _seedUndoRedo(tester, editor.controller);
      await _runQuickCommandQuery(tester, '撤销');
      await _runQuickCommandQuery(tester, '重做');
      await _runQuickCommandQuery(tester, '撤销光标');
      expect(history.recentIds, <String>['cursorUndo', 'redo', 'undo']);
      // The initial capacity is the load-time `new LRUCache(configured)` limit
      // (non-dirtying, like upstream's constructor path). Push only marks the
      // cache dirty, so the three accepted commands are still batched here.
      expect(storage.stringWrites, 0);
      expect(history.hasChanges, isTrue);

      // `CommandsHistory.updateConfiguration`: assigning `cache.limit` trims
      // the least recently used entries and marks the state dirty; the write
      // waits for the shutdown flush. The counter is untouched.
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{'workbench.commandPalette.history': 1},
      );
      await tester.pump();
      expect(history.length, 1);
      expect(history.recentIds, <String>['cursorUndo']);
      expect(history.peek('undo'), isNull);
      expect(history.peek('redo'), isNull);
      expect(storage.stringWrites, 0);
      expect(history.hasChanges, isTrue);
      // The batched trim (and the three pushes) reach storage on shutdown.
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 1);
      expect(storage.numberWrites, 1);
      expect(storage.readNumber(CommandsHistory.prefKeyCounter), 4);
      expect(CommandsHistory(storage: storage).recentIds, <String>[
        'cursorUndo',
      ]);

      // Growing the limit does not bring evicted entries back; a new push
      // continues the counter above the persisted value (batched until the
      // next shutdown).
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{'workbench.commandPalette.history': 3},
      );
      await tester.pump();
      expect(history.length, 3);
      expect(history.recentIds, <String>['cursorUndo']);
      // `cursorUndo` is still the MRU match for `撤销`, so pick the second row
      // (undo) with ArrowDown.
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      expect(_rowSelected(tester, 'cursorUndo'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_rowSelected(tester, 'undo'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(editor.controller.value, 'abc');
      expect(history.recentIds, <String>['undo', 'cursorUndo']);
      expect(history.peek('undo'), 4);
      expect(storage.stringWrites, 1);

      // Both filtered matches are in history: MRU order, no "other" group.
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      expect(find.text('最近使用'), findsOneWidget);
      expect(find.text('其他命令'), findsNothing);
      expect(
        tester.getTopLeft(_item('undo')).dy,
        lessThan(tester.getTopLeft(_item('cursorUndo')).dy),
      );

      // A live change while the palette is open rebuilds the rows on the
      // trimmed history (`change.options` -> setState).
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{'workbench.commandPalette.history': 0},
      );
      await tester.pump();
      expect(history.length, 0);
      expect(history.size, 0);
      expect(find.text('最近使用'), findsNothing);
      expect(find.text('其他命令'), findsNothing);
      expect(_item('undo'), findsOneWidget);
      expect(_item('cursorUndo'), findsOneWidget);
      // The limit-change dirty flag reaches storage at shutdown only: the
      // persisted cache is still the limit-1 flush until then.
      expect(storage.stringWrites, 1);
      expect(CommandsHistory(storage: storage).recentIds, <String>[
        'cursorUndo',
      ]);
      history.onWillSaveState(CommandsHistorySaveStateReason.shutdown);
      expect(storage.stringWrites, 2);
      expect(CommandsHistory(storage: storage).size, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  // -------------------------------------------------------------------------
  // `workbench.commandPalette.preserveInput`
  // (`CommandsQuickAccessProvider.defaultFilterValue = LAST` ->
  // `QuickAccessController.lastAcceptedPickerValues`)
  // -------------------------------------------------------------------------

  _testLinux(
    'preserveInput=true restores the accepted filter and applies it to MRU',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.preserveInput': true,
            },
          );
      await _seedUndoRedo(tester, editor.controller);
      await _openQuickCommand(tester);
      // No picker has accepted anything yet, so the first open is empty.
      expect(_commandInputText(tester), isEmpty);
      await _acceptQuickCommand(tester, '撤销');
      expect(editor.controller.value, 'abc');
      expect(history.recentIds, <String>['undo']);
      expect(find.byKey(_commandOverlay), findsNothing);

      // `defaultFilterValue = LAST` -> the accepted picker value becomes the
      // initial value and filters the command list.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);
      expect(_item('cursorUndo'), findsOneWidget);
      expect(_item('redo'), findsNothing);
      expect(find.text('最近使用'), findsOneWidget);
      expect(find.text('其他命令'), findsOneWidget);
      final double recent = tester.getTopLeft(find.text('最近使用')).dy;
      final double other = tester.getTopLeft(find.text('其他命令')).dy;
      expect(tester.getTopLeft(_item('undo')).dy, greaterThan(recent));
      expect(tester.getTopLeft(_item('undo')).dy, lessThan(other));
      expect(tester.getTopLeft(_item('cursorUndo')).dy, greaterThan(other));
      expect(_rowSelected(tester, 'undo'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Accepting a different command updates the remembered value.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await _acceptQuickCommand(tester, '重做');
      expect(editor.controller.value, 'abcd');
      expect(history.recentIds, <String>['redo', 'undo']);
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '重做');
      expect(_item('redo'), findsOneWidget);
      expect(_item('undo'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Accepting a row with an empty filter records the empty value too
      // (`lastAcceptedPickerValues.set(descriptor, picker.value)` with `>`),
      // so the previously remembered `重做` is cleared.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '重做');
      await tester.enterText(find.byKey(_commandInput), '');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsNothing);
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux(
    'preserveInput defaults to false and resets the filter on reopen',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(tester, text: 'abc', commandHistory: history);
      await _seedUndoRedo(tester, editor.controller);
      await _runQuickCommandQuery(tester, '撤销');
      expect(history.recentIds, <String>['undo']);

      // `defaultFilterValue` is undefined by default: the picker starts with
      // `>` alone (empty port input) even though the input was `撤销` when the
      // command was accepted.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);
      expect(_item('undo'), findsOneWidget);
      expect(find.text('最近使用'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // An explicit `false` behaves the same.
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': false,
        },
      );
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux(
    'preserveInput remembers only accepted input, not cancelled or no-result entries',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.preserveInput': true,
            },
          );
      await _seedUndoRedo(tester, editor.controller);

      // No accept yet: typing and pressing Escape does not seed the value
      // (`lastAcceptedPickerValues` is only written from `onDidAccept`).
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '重做');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);

      // Accept undo with `撤销`; then cancel a different typed query.
      await _acceptQuickCommand(tester, '撤销');
      expect(history.recentIds, <String>['undo']);
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await tester.enterText(find.byKey(_commandInput), '重做');
      await tester.pump();
      expect(_item('redo'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(history.recentIds, <String>['undo']);
      // The cancelled `重做` is not remembered; the previous accepted value is.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');

      // Enter with no results is not an accept either: the palette stays open
      // and the remembered value is unchanged.
      await tester.enterText(find.byKey(_commandInput), '不存在的命令');
      await tester.pump();
      expect(find.byKey(_commandEmpty), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(history.recentIds, <String>['undo']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux('preserveInput records a command accepted by tapping its row', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          commandHistory: history,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.preserveInput': true,
          },
        );
    await _seedUndoRedo(tester, editor.controller);
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();
    // `picker.onDidAccept` fires for row activation regardless of the input
    // method, so a tapped accept updates the remembered value too.
    await tester.tap(_item('undo'));
    await tester.pump();
    expect(editor.controller.value, 'abc');
    expect(find.byKey(_commandOverlay), findsNothing);
    await _openQuickCommand(tester);
    expect(_commandInputText(tester), '撤销');
    expect(_item('undo'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux(
    'preserveInput is a live option and the accept memory is independent of it',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.preserveInput': false,
            },
          );
      await _seedUndoRedo(tester, editor.controller);
      await _runQuickCommandQuery(tester, '撤销');
      // Off: reopening resets the filter.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // `lastAcceptedPickerValues` is updated regardless of preserveInput; the
      // setting only decides whether it is read. Enabling it live therefore
      // restores the accept that happened while it was off.
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);

      // Changing the setting while the picker is open does not rewrite the
      // current value (`defaultFilterValue` is read when a picker is created).
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': false,
        },
      );
      await tester.pump();
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Off again: the next open resets; turning it back on restores the same
      // remembered value.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), isEmpty);
      editor.controller.options = editor.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await tester.pump();
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux('preserveInput restores a raw value including a typed > prefix', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          commandHistory: history,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.preserveInput': true,
          },
        );
    await _seedUndoRedo(tester, editor.controller);
    await _openQuickCommand(tester);
    // A leading `>` the user typed is part of the raw picker value and is
    // stripped only for filtering (`filterValue`), so it round-trips.
    await _acceptQuickCommand(tester, '>撤销');
    expect(editor.controller.value, 'abc');
    expect(history.recentIds, <String>['undo']);
    await _openQuickCommand(tester);
    expect(_commandInputText(tester), '>撤销');
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
    expect(_rowSelected(tester, 'undo'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('accepting the Show and Run Commands row keeps the typed filter', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    await _pumpEditor(
      tester,
      text: 'abc',
      commandHistory: history,
      extraOptions: <String, Object?>{
        'workbench.commandPalette.preserveInput': true,
      },
    );
    await _openQuickCommand(tester);
    await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    // The row's accept runs `editor.action.quickCommand` ->
    // `quickAccess.show('>')` while the command picker is visible. Upstream
    // `doShowOrPick` returns early for the same provider and, since the
    // value equals the provider prefix, does not rewrite `picker.value`.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(_commandInputText(tester), '显示并运行命令');
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    // `toCommandPick.accept` pushes every accepted pick, the
    // `editor.action.quickCommand` row included.
    expect(history.recentIds, <String>['editor.action.quickCommand']);
    // The picker is re-created (hide-before-accept) and restores the accepted
    // filter through `defaultFilterValue = LAST` because preserveInput is on;
    // the row is already in history, so the fresh list shows it as recently
    // used immediately.
    expect(find.text('最近使用'), findsOneWidget);
    expect(
      find.byKey(quickCommandRemoveButtonKey('editor.action.quickCommand')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    // The accept was recorded, so the next open restores it; the row is now
    // also the recently-used match for that filter.
    await _openQuickCommand(tester);
    expect(_commandInputText(tester), '显示并运行命令');
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    expect(find.text('最近使用'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux(
    'accepting the Show and Run Commands row re-creates the picker: typed filter is not kept without preserveInput',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      await _pumpEditor(tester, text: 'abc', commandHistory: history);
      await _openQuickCommand(tester);
      await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
      await tester.pump();
      expect(_item('editor.action.quickCommand'), findsOneWidget);

      // Upstream `PickerQuickAccessProvider` calls `picker.hide()` before
      // `item.accept()` (`pickerQuickAccess.ts:339-362`) and
      // `QuickInputController.hide` fires `onDidHide` synchronously, clearing
      // `visibleQuickAccess`. The row's `executeCommand(
      // 'editor.action.quickCommand')` -> `quickAccess.show('>')` therefore
      // does NOT take the same-provider early return: with `preserveInput`
      // off (`defaultFilterValue` undefined) the fresh picker holds the bare
      // `>` prefix, i.e. an empty port filter. The typed filter is lost and
      // the freshly pushed row appears under "recently used".
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), isEmpty);
      expect(find.text('最近使用'), findsOneWidget);
      expect(_item('editor.action.quickCommand'), findsOneWidget);
      expect(
        find.byKey(quickCommandRemoveButtonKey('editor.action.quickCommand')),
        findsOneWidget,
      );
      expect(history.recentIds, <String>['editor.action.quickCommand']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux(
    'help reopen and help prefix switches ignore preserveInput (preserveValue)',
    (WidgetTester tester) async {
      final CommandsHistory history = CommandsHistory();
      final ({MonacoEditorController controller, FocusNode focus}) editor =
          await _pumpEditor(
            tester,
            text: 'abc',
            commandHistory: history,
            extraOptions: <String, Object?>{
              'workbench.commandPalette.preserveInput': true,
            },
          );
      await _seedUndoRedo(tester, editor.controller);
      await _runQuickCommandQuery(tester, '撤销');
      expect(history.recentIds, <String>['undo']);

      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      // `?` selects the default help provider (the input's `?` is consumed).
      await tester.enterText(find.byKey(_commandInput), '?');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(_helpInputText(tester), isEmpty);

      // Accepting the `>` help row mirrors
      // `quickAccess.show('>', { preserveValue: true })`: no
      // `defaultFilterValue` restore, so the command input starts empty.
      await tester.enterText(find.byKey(_helpInput), '显示并运行命令');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_helpOverlay), findsNothing);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // The help accept did not overwrite `lastAcceptedPickerValues`.
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await tester.enterText(find.byKey(_commandInput), '?');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_helpOverlay), findsOneWidget);
      // `HelpQuickAccessProvider.onDidChangeValue` opens the typed provider
      // with `{ preserveValue: true }` too.
      await tester.enterText(find.byKey(_helpInput), '>');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_helpOverlay), findsNothing);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _openQuickCommand(tester);
      expect(_commandInputText(tester), '撤销');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  _testLinux('preserveInput does not leak into IQuickInputService.pick rows', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final String temporaryRowId =
        '${MonacoUnicodeHighlightCommands.showExcludeOptions}.apply.0';
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'a\u200Db',
          commandHistory: history,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.preserveInput': true,
          },
        );
    await _openQuickCommand(tester);
    await _acceptQuickCommand(tester, '撤销');
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(history.recentIds, <String>['undo']);

    // `ShowExcludeOptions` runs `IQuickInputService.pick(options)`: a fresh
    // picker with an empty value, not the quick-access command provider.
    expect(
      editor.controller.executeCommand(
        MonacoUnicodeHighlightCommands.showExcludeOptions,
        UnicodeShowExcludeOptionsArgs(
          codePoint: 0x200D,
          reason: const UnicodeInvisibleReason(),
          inComment: false,
          inString: false,
        ),
      ),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(_commandInputText(tester), isEmpty);
    expect(
      find.text('Disable highlighting of invisible characters'),
      findsOneWidget,
    );

    // Accepting an exclude row closes the pick. It is not a quick-access
    // accept, so `lastAcceptedPickerValues` keeps the earlier `撤销`; the
    // temporary override row id is an `IQuickInputService.pick` item and never
    // reaches `toCommandPick.accept`, so it must not enter the MRU history
    // either.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(history.peek(temporaryRowId), isNull);
    expect(history.recentIds, <String>['undo']);
    await _openQuickCommand(tester);
    expect(_commandInputText(tester), '撤销');
    expect(_item('undo'), findsOneWidget);
    expect(_item('cursorUndo'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('widget preserveInput wins over extraOptions', (
    WidgetTester tester,
  ) async {
    final CommandsHistory history = CommandsHistory();
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(
          tester,
          text: 'abc',
          commandHistory: history,
          preserveInput: true,
          extraOptions: <String, Object?>{
            'workbench.commandPalette.preserveInput': false,
          },
        );
    await _seedUndoRedo(tester, editor.controller);
    await _runQuickCommandQuery(tester, '撤销');
    await _openQuickCommand(tester);
    expect(_commandInputText(tester), '撤销');
    expect(_item('undo'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });
}
