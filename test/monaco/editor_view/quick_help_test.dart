// Widget-level behaviour of the quick help overlay (`?`), MON-F-46.
//
// Derived from `standaloneHelpQuickAccess.ts` + `helpQuickAccess.ts`:
// the `?` provider lists the registered quick access providers (sorted by
// prefix, flattened over their help entries) with description, prefix label
// (`…` for the default provider) and the keybinding of the provider's command.
// Accepting a row reopens that provider; typing a provider prefix switches to
// it (`quickAccess.show(prefix, { preserveValue: true })`).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';

const ValueKey<String> _commandOverlay = ValueKey<String>(
  'monaco-quick-command',
);
const ValueKey<String> _commandInput = ValueKey<String>(
  'monaco-quick-command-input',
);
const ValueKey<String> _helpOverlay = ValueKey<String>('monaco-quick-help');
const ValueKey<String> _helpInput = ValueKey<String>('monaco-quick-help-input');
const ValueKey<String> _helpEmpty = ValueKey<String>('monaco-quick-help-empty');
const ValueKey<String> _gotoLineOverlay = ValueKey<String>('monaco-goto-line');
const ValueKey<String> _symbolPicker = ValueKey<String>('monaco-symbol-picker');

Finder _row(String prefix) =>
    find.byKey(ValueKey<String>('monaco-quick-help-item-$prefix'));

Finder _shortcut(String prefix) =>
    find.byKey(ValueKey<String>('monaco-quick-help-shortcut-$prefix'));

class _EmptySymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[];
}

Future<({MonacoEditorController controller, FocusNode focus})> _pumpEditor(
  WidgetTester tester, {
  String text = 'abc',
  DocumentSymbolService? documentSymbolService,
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
          child: SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            documentSymbolService: documentSymbolService,
          ),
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
  // Shared accepted-input memory starts empty for each test (upstream one
  // workbench-wide `QuickAccessController` map).
  setUp(QuickAccessMemory.shared.clear);

  _testLinux('F1 then ? lists quick access providers with keybindings', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, FocusNode focus}) editor =
        await _pumpEditor(tester);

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
    expect(find.text('快速帮助（快速访问提供器）'), findsOneWidget);

    // Upstream help entries: default provider (`…`, "Show all Quick Access
    // Providers"), `:` Go to Line/Column, `>` Show And Run Commands.
    expect(_row('default'), findsOneWidget);
    expect(find.text('…'), findsOneWidget);
    expect(find.text('显示所有快速访问提供器'), findsOneWidget);
    expect(_row(':'), findsOneWidget);
    expect(find.text('转到行/列…'), findsOneWidget);
    expect(tester.widget<Text>(_shortcut(':')).data, 'Ctrl+G');
    expect(_row('>'), findsOneWidget);
    expect(find.text('显示并运行命令'), findsOneWidget);
    expect(tester.widget<Text>(_shortcut('>')).data, 'F1');

    // `@` (Go to Symbol) needs a document symbol provider: the standalone
    // descriptor is gated the same way the port's symbol picker is.
    expect(_row('@'), findsNothing);
    expect(editor.focus.hasFocus, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(editor.focus.hasFocus, isTrue);
  });

  _testLinux('typing ? with a query seeds the help filter', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester, prefix: '?列');
    expect(
      tester.widget<EditableText>(find.byKey(_helpInput)).controller.text,
      '列',
    );
    expect(_row(':'), findsOneWidget);
    expect(find.text('转到行/列…'), findsOneWidget);
    // Only the Go to Line description mentions 列.
    expect(_row('>'), findsNothing);
    expect(_row('default'), findsNothing);
  });

  _testLinux('typing a provider prefix switches to that provider', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    // Upstream `HelpQuickAccessProvider` `onDidChangeValue` opens the provider
    // whose prefix was typed (`?`+`>` selects the command provider).
    await tester.enterText(find.byKey(_helpInput), '>');
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byKey(_commandInput)).focusNode.hasFocus,
      isTrue,
    );
  });

  _testLinux('Enter reopens the selected provider', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '显示并运行命令');
    await tester.pump();
    expect(_row('>'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(find.byKey(_helpOverlay), findsNothing);

    // The goto-line provider opens the Go to Line overlay.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '转到行');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_gotoLineOverlay), findsOneWidget);
    expect(find.byKey(_helpOverlay), findsNothing);
  });

  _testLinux('the :: (Go to Offset) row opens the offset provider', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester, text: 'abc\ndef\nghi\n');
    await _openHelp(tester);
    // `standaloneGotoLineQuickAccess.ts` registers the goto-line provider a
    // second time for `GO_TO_OFFSET_PREFIX` (`::`) with help entry
    // "Go to Offset..." and `GotoOffsetAction.ID`.
    expect(_row('::'), findsOneWidget);
    expect(find.text('转到偏移…'), findsOneWidget);

    await tester.enterText(find.byKey(_helpInput), '转到偏移');
    await tester.pump();
    expect(_row('::'), findsOneWidget);
    expect(_row(':'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_helpOverlay), findsNothing);
    // `GotoOffsetAction.run` shows the picker with `GO_TO_OFFSET_PREFIX`, so
    // the Go to Line overlay opens in offset mode (the `::` prefix and the
    // zero-based toggle are visible).
    final TextField field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('monaco-goto-line')),
    );
    expect(field.controller!.text, '::');
    expect(
      find.byKey(const ValueKey<String>('monaco-goto-line-zero-based-toggle')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('help rows are ordered with localeCompare (@ before >)', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolService symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _EmptySymbolProvider(),
    );
    await _pumpEditor(tester, documentSymbolService: symbols);
    await _openHelp(tester);
    // `helpQuickAccess.ts`: `.sort((a, b) => a.prefix.localeCompare(b.prefix))`.
    // ICU orders '@' before '>', so the `@` row sits above the `>` row (Dart's
    // code-unit order would put `>` first; `quick_access_locale_test.dart`
    // pins the collator itself).
    expect(_row('@'), findsOneWidget);
    expect(_row('>'), findsOneWidget);
    expect(
      tester.getTopLeft(_row('@')).dy,
      lessThan(tester.getTopLeft(_row('>')).dy),
    );
    // `:` and `::` both sort before the symbols ('' < ':' < '::' < '@' < '>').
    expect(
      tester.getTopLeft(_row(':')).dy,
      lessThan(tester.getTopLeft(_row('::')).dy),
    );
    expect(
      tester.getTopLeft(_row('::')).dy,
      lessThan(tester.getTopLeft(_row('@')).dy),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  _testLinux('the default provider row keeps help open', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '所有');
    await tester.pump();
    expect(_row('default'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    // Accepting the `…` row shows the default provider again (help itself).
    expect(find.byKey(_helpOverlay), findsOneWidget);
    expect(find.byKey(_commandOverlay), findsNothing);
  });

  _testLinux('@ provider appears when a document symbol provider exists', (
    WidgetTester tester,
  ) async {
    final DocumentSymbolService symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _EmptySymbolProvider(),
    );
    await _pumpEditor(tester, documentSymbolService: symbols);
    await _openHelp(tester);
    expect(_row('@'), findsOneWidget);
    expect(find.text('转到符号…'), findsOneWidget);
    expect(tester.widget<Text>(_shortcut('@')).data, 'Ctrl+Shift+O');

    await tester.enterText(find.byKey(_helpInput), '转到符号');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(_symbolPicker), findsOneWidget);
  });

  _testLinux('help has an empty state for unmatched providers', (
    WidgetTester tester,
  ) async {
    await _pumpEditor(tester);
    await _openHelp(tester);
    await tester.enterText(find.byKey(_helpInput), '不存在的提供器');
    await tester.pump();
    expect(find.byKey(_helpEmpty), findsOneWidget);
    expect(find.text('无匹配快速访问提供器'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('monaco-quick-help-list')),
      findsNothing,
    );

    // Enter with no rows keeps help open and runs nothing.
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
    // Upstream `GoToLineAction` uses `WinCtrl` on macOS (Ctrl+G, not Cmd+G).
    expect(tester.widget<Text>(_shortcut(':')).data, '⌃G');
    expect(tester.widget<Text>(_shortcut('>')).data, 'F1');
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  });
}
