// Widget-level behaviour of the quick-access controller rules that span
// providers (wave140 residuals of MON-F-45).
//
// Upstream references:
//  * `src/vs/platform/quickinput/browser/quickAccess.ts`
//    (`QuickAccessController.doShowOrPick`): the same-provider early return,
//    the cross-provider rewrite (`visibleQuickAccess.value.substr(visible
//    Descriptor.prefix.length)` re-prefixed with the new provider prefix, e.g.
//    goto line `:42` → command palette `>42`), `preserveValue`, the
//    `defaultFilterValue = LAST` path and `lastAcceptedPickerValues` per
//    provider.
//  * `src/vs/platform/quickinput/browser/pickerQuickAccess.ts`: the accepted
//    picker hides (`picker.hide()`) *before* the accepted item's handler runs,
//    so a provider opened by an accepted command row is not fed the accepting
//    filter text.
//  * `src/vs/workbench/browser/workbench.contribution.ts`: the separate
//    `workbench.commandPalette.preserveInput` (default false) and
//    `workbench.quickOpen.preserveInput` (default false) switches.
//  * `src/vs/workbench/contrib/search/browser/anythingQuickAccess.ts`
//    (`defaultFilterValue` reads `workbench.quickOpen.preserveInput`).
//  * `src/vs/platform/quickinput/common/quickAccess.ts`: the unicode exclude
//    rows are an `IQuickInputService.pick` picker, not a quick-access provider
//    (`visibleQuickAccess` is unset and a dismissal resolves `undefined`).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _commandOverlay = ValueKey<String>(
  'monaco-quick-command',
);
const ValueKey<String> _commandInput = ValueKey<String>(
  'monaco-quick-command-input',
);
const ValueKey<String> _helpOverlay = ValueKey<String>('monaco-quick-help');
const ValueKey<String> _helpInput = ValueKey<String>('monaco-quick-help-input');
const ValueKey<String> _gotoLineOverlay = ValueKey<String>('monaco-goto-line');
const ValueKey<String> _symbolPicker = ValueKey<String>('monaco-symbol-picker');
const ValueKey<String> _symbolFilter = ValueKey<String>('monaco-symbol-filter');

Finder _item(String id) =>
    find.byKey(ValueKey<String>('monaco-quick-command-item-$id'));

class _EmptySymbolProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[];
}

Future<
  ({
    MonacoEditorController controller,
    FocusNode focus,
    DocumentSymbolService? symbols,
  })
>
_pumpEditor(
  WidgetTester tester, {
  String text = 'abc\ndef\nghi\n',
  Map<String, Object?>? extraOptions,
  bool? preserveInput,
  bool? quickOpenPreserveInput,
  bool withSymbols = false,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (extraOptions != null) {
    controller.options = controller.options.copyWith(
      extraOptions: extraOptions,
    );
  }
  final FocusNode focus = FocusNode();
  DocumentSymbolService? symbols;
  if (withSymbols) {
    symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _EmptySymbolProvider(),
    );
  }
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
            preserveInput: preserveInput,
            quickOpenPreserveInput: quickOpenPreserveInput,
            documentSymbolService: symbols,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (controller: controller, focus: focus, symbols: symbols);
}

Future<void> _frames(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// Runs an editor command in the mounted widget (the host/`Controller.execute
/// Command` path, not an accepted command row) and lets the overlay settle.
Future<void> _command(
  WidgetTester tester,
  MonacoEditorController controller,
  String id, [
  Object? argument,
]) async {
  expect(controller.executeCommand(id, argument), isTrue, reason: id);
  await _frames(tester);
}

String _commandInputText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_commandInput)).controller.text;

String _helpInputText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_helpInput)).controller.text;

String _gotoLineText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_gotoLineOverlay)).controller!.text;

String _symbolFilterText(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_symbolFilter)).controller.text;

/// Types [query] into the open command palette and accepts the selected row.
Future<void> _acceptCommand(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(_commandInput), query);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pump();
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

UnicodeShowExcludeOptionsArgs _excludeArgs() => UnicodeShowExcludeOptionsArgs(
  codePoint: 0x200D,
  reason: const UnicodeInvisibleReason(),
  inComment: false,
  inString: false,
);

/// Opens the unicode exclude `pick()` rows.
Future<void> _showUnicodeExcludePick(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  await _command(
    tester,
    controller,
    MonacoUnicodeHighlightCommands.showExcludeOptions,
    _excludeArgs(),
  );
}

const String _excludeRow0 =
    '${MonacoUnicodeHighlightCommands.showExcludeOptions}.apply.0';

void main() {
  // Upstream `lastAcceptedPickerValues` is one workbench-wide map; reset the
  // port's shared default between tests so each starts like a fresh workbench.
  setUp(QuickAccessMemory.shared.clear);

  // -------------------------------------------------------------------------
  // Cross-provider remainder carry (`QuickAccessController.doShowOrPick`)
  // -------------------------------------------------------------------------

  testWidgets(
    'goto line :42 carries its remainder into the command palette as >42',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      await _command(tester, env.controller, 'editor.action.gotoLine');
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      // The port renders the goto-line overlay's value without the single `:`
      // prefix in line mode; typing `:42` into the field is the upstream raw
      // value `:42` (the provider strips one `:`).
      await tester.enterText(find.byKey(_gotoLineOverlay), ':42');
      await tester.pump();
      expect(_gotoLineText(tester), ':42');
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('monaco-goto-line-preview')),
            )
            .data,
        startsWith('按 Enter 转到第 '),
      );

      // Host opens the command provider while the goto-line picker is visible:
      // upstream show('>') rewrites `:42` → `>42`; the port's command input is
      // the value after the fixed `>` prefix.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(
        find.byKey(_gotoLineOverlay),
        findsNothing,
        reason: 'the new picker hides the goto-line picker',
      );
      expect(_commandInputText(tester), '42');
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command-empty')),
        findsOneWidget,
        reason: 'the carried value filters the command list like a typed >42',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsNothing);
      // A cancelled goto-line picker restores its saved view state
      // (`editorNavigationQuickAccess.ts` token cancellation).
      expect(env.controller.primarySelection.getPosition().lineNumber, 1);
    },
  );

  testWidgets(
    'goto line offset ::8 carries the offset remainder into the command palette as >8',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      await _command(tester, env.controller, 'editor.action.gotoLine');
      await tester.enterText(find.byKey(_gotoLineOverlay), '::8');
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey<String>('monaco-goto-line-zero-based-toggle'),
        ),
        findsOneWidget,
        reason: ':: selects offset mode',
      );

      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(
        _commandInputText(tester),
        '8',
        reason: 'remainder after the `::` provider prefix',
      );
      expect(find.byKey(_gotoLineOverlay), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'the current-line seed is the goto line remainder carried into the command palette',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      env.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(2, 1)),
      ]);
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.gotoLine');
      expect(_gotoLineText(tester), '2');
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '2');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'a command palette value carries into goto line and goto offset',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '42');
      await tester.pump();
      expect(_commandInputText(tester), '42');

      // show(':') with `>42` visible → `:42`; the port's line-mode text drops
      // the single `:` prefix.
      await _command(tester, env.controller, 'editor.action.gotoLine');
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(_gotoLineText(tester), '42');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_gotoLineOverlay), findsNothing);

      // show('::') with `>42` visible → `::42`: the port's offset text keeps
      // the full `::42` raw value (the parser strips one `:`).
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '42');
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.gotoOffset');
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(_gotoLineText(tester), '::42');
      expect(
        find.byKey(
          const ValueKey<String>('monaco-goto-line-zero-based-toggle'),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets('a command palette value carries into quick help', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      DocumentSymbolService? symbols,
    })
    env = await _pumpEditor(tester);
    await _command(tester, env.controller, 'editor.action.quickCommand');
    await tester.enterText(find.byKey(_commandInput), '撤销');
    await tester.pump();

    await _command(tester, env.controller, 'editor.action.quickHelp');
    expect(find.byKey(_helpOverlay), findsOneWidget);
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(_helpInputText(tester), '撤销');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  testWidgets('a help filter value carries into the command palette', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      DocumentSymbolService? symbols,
    })
    env = await _pumpEditor(tester);
    await _seedUndoRedo(tester, env.controller);
    await _command(tester, env.controller, 'editor.action.quickHelp');
    expect(find.byKey(_helpOverlay), findsOneWidget);
    await tester.enterText(find.byKey(_helpInput), '撤销');
    await tester.pump();
    expect(_helpInputText(tester), '撤销');

    await _command(tester, env.controller, 'editor.action.quickCommand');
    expect(find.byKey(_commandOverlay), findsOneWidget);
    expect(find.byKey(_helpOverlay), findsNothing);
    expect(_commandInputText(tester), '撤销');
    expect(_item('undo'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  testWidgets('a command palette value carries into the symbol picker', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      DocumentSymbolService? symbols,
    })
    env = await _pumpEditor(tester, withSymbols: true);
    await _command(tester, env.controller, 'editor.action.quickCommand');
    await tester.enterText(find.byKey(_commandInput), 'foo');
    await tester.pump();

    await _command(tester, env.controller, 'editor.action.quickOutline');
    expect(find.byKey(_symbolPicker), findsOneWidget);
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(_symbolFilterText(tester), 'foo');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(_symbolPicker), findsNothing);
  });

  testWidgets(
    'the carry beats preserveInput LAST restore and does not overwrite the memory',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await _acceptCommand(tester, '撤销');
      expect(find.byKey(_commandOverlay), findsNothing);

      await _command(tester, env.controller, 'editor.action.gotoLine');
      await tester.enterText(find.byKey(_gotoLineOverlay), ':42');
      await tester.pump();
      // A visible other picker's remainder wins over `defaultFilterValue`:
      // the command palette opens with `42`, not the remembered `撤销`.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '42');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // The carry only rewrote the input; nothing was accepted, so the
      // remembered command input is still `撤销` for a plain open.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'preserveValue / reset shows skip the carry and preserveInput (unicode exclude pick)',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        text: 'a\u200Db',
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
          'workbench.quickOpen.preserveInput': true,
        },
      );
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await _acceptCommand(tester, '撤销');
      expect(find.byKey(_commandOverlay), findsNothing);

      // A goto-line picker is visible with a value; the unicode pick's
      // `IQuickInputService.pick` is a fresh picker: no carry, no LAST, and it
      // hides the goto-line picker.
      await _command(tester, env.controller, 'editor.action.gotoLine');
      await tester.enterText(find.byKey(_gotoLineOverlay), ':42');
      await tester.pump();
      await _showUnicodeExcludePick(tester, env.controller);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), isEmpty);
      expect(find.byKey(_gotoLineOverlay), findsNothing);
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'preserveValue: true (typed prefix switch) skips carrying the help filter into the command palette',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      await _command(tester, env.controller, 'editor.action.gotoLine');
      await tester.enterText(find.byKey(_gotoLineOverlay), ':42');
      await tester.pump();
      // Host opens help: the visible goto-line remainder `42` is carried.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), '42');

      // Typing the command provider's prefix switches providers with
      // `{ preserveValue: true }` upstream: the already-typed value is taken
      // as is (`>` alone, an empty port filter), not rewritten from the help
      // picker's current value.
      await tester.enterText(find.byKey(_helpInput), '>');
      await _frames(tester);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(find.byKey(_helpOverlay), findsNothing);
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'same-provider re-show keeps the value (help and command palette)',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester);
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '撤销');
      await tester.pump();
      // `show('>')` while the command picker is visible: the value passed is
      // the provider prefix itself, so the typed filter stays.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '撤销');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await _command(tester, env.controller, 'editor.action.quickHelp');
      await tester.enterText(find.byKey(_helpInput), '转到行');
      await tester.pump();
      expect(_helpInputText(tester), '转到行');
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(_helpInputText(tester), '转到行');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'an accepted command row hides its picker first, so no carry leaks into the provider it opens',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester, withSymbols: true);
      await _seedUndoRedo(tester, env.controller);

      // Accepting the "Go to Offset..." row while the filter is `转到偏移`:
      // `picker.hide()` runs before the action's `show('::')`, so the picker
      // opens as `::`, not `::转到偏移`.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '转到偏移');
      await tester.pump();
      expect(_item('editor.action.gotoOffset'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      expect(_gotoLineText(tester), '::');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Accepting "Go to Symbol..." from the command palette opens the symbol
      // picker with an empty filter (the accepting command filter is not
      // carried).
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '转到符号');
      await tester.pump();
      expect(_item('editor.action.quickOutline'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      expect(find.byKey(_symbolPicker), findsOneWidget);
      expect(_symbolFilterText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Accepting the "Quick Help" row opens help empty (no carry from the
      // accepting command filter, and `quickOpen.preserveInput` is off).
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await tester.enterText(find.byKey(_commandInput), '快速帮助');
      await tester.pump();
      expect(_item('editor.action.quickHelp'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(_helpInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'same-provider goto line / go to offset re-show keeps the typed value (early return)',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester, text: 'abc\ndef\nghi\n');
      await _command(tester, env.controller, 'editor.action.gotoLine');
      await tester.enterText(find.byKey(_gotoLineOverlay), '42');
      await tester.pump();
      // `show(':')` while the `:` picker is visible: upstream `doShowOrPick`
      // takes the same-descriptor early return (`value === descriptor.prefix`)
      // and keeps `picker.value`; it does not reset to the port's current-line
      // seed.
      await _command(tester, env.controller, 'editor.action.gotoLine');
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      expect(_gotoLineText(tester), '42');

      // Offset: the same `::` descriptor visible with `::8`; `show('::')`
      // keeps the typed offset (not the bare `::` seed). Typing `::8` moves
      // the picker to the `::` descriptor (`onDidChangeValue` re-creates the
      // picker with `preserveValue: true` upstream).
      await tester.enterText(find.byKey(_gotoLineOverlay), '::8');
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.gotoOffset');
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      expect(_gotoLineText(tester), '::8');
      expect(
        find.byKey(const ValueKey<String>('monaco-goto-line-zero-based-toggle')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'accepted-input memory is shared across editors like one workbench QuickAccessController',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        text: 'abc',
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await _acceptCommand(tester, '撤销');
      expect(find.byKey(_commandOverlay), findsNothing);

      // Upstream `lastAcceptedPickerValues` is a map on the workbench-wide
      // `IQuickAccessController` service: a second editor's command picker
      // restores the value the first accepted.
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env2 = await _pumpEditor(
        tester,
        text: 'xyz',
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await _command(tester, env2.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '撤销');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  // -------------------------------------------------------------------------
  // `workbench.quickOpen.preserveInput` (separate from the command palette's)
  // -------------------------------------------------------------------------

  testWidgets(
    'quickOpen.preserveInput restores the last accepted help filter and the command palette is unaffected',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        extraOptions: <String, Object?>{
          'workbench.quickOpen.preserveInput': true,
        },
      );
      // No accept yet: the first help open is empty.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), isEmpty);
      await tester.enterText(find.byKey(_helpInput), '转到行');
      await tester.pump();
      // Accepting the filtered help row records the help picker's value
      // (`onDidAccept` before the row handler) and opens goto line.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      expect(find.byKey(_helpOverlay), findsNothing);
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_gotoLineOverlay), findsNothing);

      // Reopening help restores `转到行` and filters the help rows with it.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(_helpInputText(tester), '转到行');
      final Finder helpRow = find.byKey(
        const ValueKey<String>('monaco-quick-help-item-:'),
      );
      expect(helpRow, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-help-item->')),
        findsNothing,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Cancelling help does not overwrite the accepted memory.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      await tester.enterText(find.byKey(_helpInput), '转到偏移');
      await tester.pump();
      expect(_helpInputText(tester), '转到偏移');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), '转到行');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // `workbench.commandPalette.preserveInput` is off (its own default), so
      // the command palette does not restore anything; the help setting does
      // not gate it either.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'commandPalette.preserveInput does not gate help and quickOpen does not gate the command palette',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await _acceptCommand(tester, '撤销');
      expect(find.byKey(_commandOverlay), findsNothing);

      // Help is empty even though the command palette's switch is on (the
      // default prefix provider reads `workbench.quickOpen.preserveInput`).
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(_helpInputText(tester), isEmpty);
      await tester.enterText(find.byKey(_helpInput), '转到行');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // The command palette restores its own accepted input.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets(
    'quickOpen.preserveInput short alias, live option and widget precedence',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        extraOptions: <String, Object?>{'quickOpen.preserveInput': true},
      );
      // Accept a help row to record the help value.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      await tester.enterText(find.byKey(_helpInput), '转到行');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _frames(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // The short alias restores it.
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), '转到行');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // The memory is independent of the setting: switching it off live makes
      // the next open reset, switching it back on restores the same value.
      env.controller.options = env.controller.options.copyWith(
        extraOptions: <String, Object?>{'quickOpen.preserveInput': false},
      );
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), isEmpty);
      env.controller.options = env.controller.options.copyWith(
        extraOptions: <String, Object?>{
          'workbench.quickOpen.preserveInput': true,
        },
      );
      await tester.pump();
      // Changing the option while the picker is open does not rewrite it.
      expect(_helpInputText(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), '转到行');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets('widget quickOpenPreserveInput wins over extraOptions', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      DocumentSymbolService? symbols,
    })
    env = await _pumpEditor(
      tester,
      quickOpenPreserveInput: true,
      extraOptions: <String, Object?>{
        'workbench.quickOpen.preserveInput': false,
      },
    );
    await _command(tester, env.controller, 'editor.action.quickHelp');
    await tester.enterText(find.byKey(_helpInput), '转到行');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _frames(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await _command(tester, env.controller, 'editor.action.quickHelp');
    expect(_helpInputText(tester), '转到行');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  testWidgets(
    'quickOpen.preserveInput records a help row accepted by tapping it',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        extraOptions: <String, Object?>{
          'workbench.quickOpen.preserveInput': true,
        },
      );
      await _command(tester, env.controller, 'editor.action.quickHelp');
      await tester.enterText(find.byKey(_helpInput), '转到行');
      await tester.pump();
      // `picker.onDidAccept` fires for row activation however the row was
      // activated, so a tap records the help value too.
      await tester.tap(
        find.byKey(const ValueKey<String>('monaco-quick-help-item-:')),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_helpOverlay), findsNothing);
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await _command(tester, env.controller, 'editor.action.quickHelp');
      expect(_helpInputText(tester), '转到行');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  // -------------------------------------------------------------------------
  // `_quickAccessEntriesOverride` (unicode exclude `pick()` rows) dismissal
  // -------------------------------------------------------------------------

  testWidgets(
    'Escape clears the unicode exclude override rows and temporary commands',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(
        tester,
        text: 'a\u200Db',
        extraOptions: <String, Object?>{
          'workbench.commandPalette.preserveInput': true,
        },
      );
      await _seedUndoRedo(tester, env.controller);
      await _command(tester, env.controller, 'editor.action.quickCommand');
      await _acceptCommand(tester, '撤销');
      expect(
        env.controller.registeredCommandIds.contains(_excludeRow0),
        isFalse,
      );

      await _showUnicodeExcludePick(tester, env.controller);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(
        _commandInputText(tester),
        isEmpty,
        reason: 'the pick is reset/preserveValue: no LAST restore',
      );
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsOneWidget,
      );
      expect(
        env.controller.registeredCommandIds.contains(_excludeRow0),
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(
        env.controller.registeredCommandIds.contains(_excludeRow0),
        isFalse,
        reason: 'cancelling the pick unregisters its temporary row commands',
      );
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsNothing,
      );

      // A later normal open lists the commands again (no stale override rows),
      // and the preserved command memory is intact.
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), '撤销');
      expect(_item('undo'), findsOneWidget);
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsNothing,
        reason: 'the previous pick override rows must not linger',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      // Without preserveInput a fresh open is empty and still shows the
      // normal command list, not the override rows.
      env.controller.options = env.controller.options.copyWith(
        extraOptions: <String, Object?>{},
      );
      await tester.pump();
      await _command(tester, env.controller, 'editor.action.quickCommand');
      expect(_commandInputText(tester), isEmpty);
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsNothing,
      );
      // Filtering reaches the command-palette action itself: the list is the
      // normal command list.
      await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
      await tester.pump();
      expect(_item('editor.action.quickCommand'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );

  testWidgets('focus-loss dismissal clears the unicode exclude override rows', (
    WidgetTester tester,
  ) async {
    final ({
      MonacoEditorController controller,
      FocusNode focus,
      DocumentSymbolService? symbols,
    })
    env = await _pumpEditor(tester, text: 'a\u200Db');
    await _showUnicodeExcludePick(tester, env.controller);
    expect(
      find.text('Disable highlighting of invisible characters'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(_commandInput), 'Disable');
    await tester.pump();
    expect(find.byKey(_commandOverlay), findsOneWidget);

    // Focus moves to the editor: the palette closes like a quick input.
    env.focus.requestFocus();
    await _frames(tester);
    expect(find.byKey(_commandOverlay), findsNothing);
    expect(env.controller.registeredCommandIds.contains(_excludeRow0), isFalse);

    await _command(tester, env.controller, 'editor.action.quickCommand');
    expect(_commandInputText(tester), isEmpty);
    expect(
      find.text('Disable highlighting of invisible characters'),
      findsNothing,
    );
    await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
    await tester.pump();
    expect(_item('editor.action.quickCommand'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
  });

  testWidgets(
    'switching from the unicode exclude pick to help clears its override rows',
    (WidgetTester tester) async {
      final ({
        MonacoEditorController controller,
        FocusNode focus,
        DocumentSymbolService? symbols,
      })
      env = await _pumpEditor(tester, text: 'a\u200Db');
      await _showUnicodeExcludePick(tester, env.controller);
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsOneWidget,
      );
      // Typing `?` selects the default/help provider while the pick is open.
      await tester.enterText(find.byKey(_commandInput), '?');
      await _frames(tester);
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(
        env.controller.registeredCommandIds.contains(_excludeRow0),
        isFalse,
      );

      // The help -> `>` row opens the command provider. Its list must be the
      // normal command list, without the cancelled pick's rows.
      await tester.enterText(find.byKey(_helpInput), '>');
      await _frames(tester);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(_commandInputText(tester), isEmpty);
      expect(
        find.text('Disable highlighting of invisible characters'),
        findsNothing,
      );
      await tester.enterText(find.byKey(_commandInput), '显示并运行命令');
      await tester.pump();
      expect(_item('editor.action.quickCommand'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
    },
  );
}
