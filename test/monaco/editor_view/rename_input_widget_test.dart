// Rename input widget wiring: new-symbol-name candidates, the rename input
// commands and their context keys.
//
// Derived from `src/vs/editor/contrib/rename/browser/rename.ts` +
// `renameWidget.ts` (commit bfbf12b35b9):
//  * `RenameWidget.getInput` asks the new-symbol-name providers once with
//    `NewSymbolNameTriggerKind.Automatic` when the input opens (only providers
//    that opted in via `supportsAutomaticNewSymbolNamesTriggerKind` are asked)
//    and once more with `Invoke` when the user asks (the sparkle button);
//  * `_updateRenameCandidates` deduplicates, drops blank names, the current
//    input and the current name, and the names already offered, then shows what
//    is left (`validDistinctNames.length < 1` -> no update);
//  * `RenameCandidateListView.focusNext` / `focusPrevious`: Down starts at the
//    first candidate and clears the focus past the last one (restoring the
//    current name); Up starts at the last and clears the focus before the first;
//  * `_currentAcceptInput`: the focused candidate wins over the input text, and
//    an unchanged or blank name cancels the rename;
//  * `RenameCandidateListView`'s `onSelectionChange` accepts without preview;
//  * `CONTEXT_RENAME_INPUT_VISIBLE` / `CONTEXT_RENAME_INPUT_FOCUSED` gate the
//    `acceptRenameInput`, `acceptRenameInputWithPreview`, `cancelRenameInput`,
//    `focusNextRenameSuggestion` and `focusPreviousRenameSuggestion` commands.
//
// Expectations are taken from those sources, not from this port's code.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/new_symbol_name.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_edit.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _inputKey = ValueKey<String>('monaco-rename-input');
const ValueKey<String> _candidatesKey = ValueKey<String>(
  'monaco-rename-candidates',
);

ValueKey<String> _candidateKey(int index) =>
    ValueKey<String>('monaco-rename-candidate-$index');

/// A rename provider that renames every occurrence of the prepared word.
class _RenameProvider implements RenameProvider, RenamePrepareProvider {
  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final int start = model.getOffsetAt(position.lineNumber, position.column);
    int from = start;
    while (from > 0 && _isWord(model.getValue().codeUnitAt(from - 1))) {
      from--;
    }
    int to = start;
    final String value = model.getValue();
    while (to < value.length && _isWord(value.codeUnitAt(to))) {
      to++;
    }
    final Position startPosition = model.getPositionAt(from);
    final Position endPosition = model.getPositionAt(to);
    return RenamePrepareResult(
      range: Range(
        startPosition.lineNumber,
        startPosition.column,
        endPosition.lineNumber,
        endPosition.column,
      ),
      placeholder: value.substring(from, to),
    );
  }

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async {
    final String value = model.getValue();
    final int start = model.getOffsetAt(position.lineNumber, position.column);
    int from = start;
    while (from > 0 && _isWord(value.codeUnitAt(from - 1))) {
      from--;
    }
    int to = start;
    while (to < value.length && _isWord(value.codeUnitAt(to))) {
      to++;
    }
    final String current = value.substring(from, to);
    final List<MonacoTextEdit> edits = <MonacoTextEdit>[];
    int index = value.indexOf(current);
    while (index >= 0) {
      final Position startPosition = model.getPositionAt(index);
      final Position endPosition = model.getPositionAt(index + current.length);
      edits.add(
        MonacoTextEdit(
          range: Range(
            startPosition.lineNumber,
            startPosition.column,
            endPosition.lineNumber,
            endPosition.column,
          ),
          newText: newName,
        ),
      );
      index = value.indexOf(current, index + current.length);
    }
    return edits;
  }

  static bool _isWord(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5A) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x5F;
}

/// A new-symbol-name provider whose automatic opt-in is configurable.
class _SuggestionProvider
    implements NewSymbolNameProvider, AutomaticNewSymbolNameProvider {
  _SuggestionProvider(this.names, {this.automatic = false});

  final List<String> names;
  final bool automatic;

  final List<NewSymbolNameTriggerKind> calls = <NewSymbolNameTriggerKind>[];

  @override
  Future<bool> supportsAutomaticTriggerKind() async => automatic;

  @override
  Future<List<NewSymbolName>?> provideNewSymbolNames(
    Document model,
    Range range,
    NewSymbolNameTriggerKind triggerKind,
    CancellationToken token,
  ) async {
    calls.add(triggerKind);
    return <NewSymbolName>[
      for (final String name in names) NewSymbolName(newSymbolName: name),
    ];
  }
}

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 540, height: 460, child: child),
      ),
    ),
  ),
);

String _inputText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(_inputKey)).controller!.text;

/// Boots one editor with a rename provider and optional suggestion provider.
Future<
  ({
    MonacoEditorController controller,
    RenameService rename,
    _SuggestionProvider? suggestions,
  })
>
_pumpEditor(
  WidgetTester tester, {
  required String text,
  List<String>? suggestionNames,
  bool automaticSuggestions = false,
  MonacoEditorOptions? options,
  // Column 8 is inside `main` of `void main() { main(); }`.
  int caretColumn = 8,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'dart',
    options: options ?? MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  final RenameService rename = RenameService();
  final MonacoDisposable renameRegistration = rename.registry.register(
    selector: const LanguageSelector.language('dart'),
    provider: _RenameProvider(),
  );
  addTearDown(renameRegistration);
  _SuggestionProvider? suggestions;
  NewSymbolNameService? suggestionService;
  if (suggestionNames != null) {
    suggestions = _SuggestionProvider(
      suggestionNames,
      automatic: automaticSuggestions,
    );
    suggestionService = NewSymbolNameService();
    final MonacoDisposable registration = suggestionService.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: suggestions,
    );
    addTearDown(registration);
  }
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        renameService: rename,
        newSymbolNameService: suggestionService,
      ),
    ),
  );
  await tester.pump();
  controller.setSelections(<Selection>[
    Selection(1, caretColumn, 1, caretColumn),
  ]);
  await tester.pump();
  return (controller: controller, rename: rename, suggestions: suggestions);
}

/// Opens the rename input through its command (`editor.action.rename`, F2).
Future<void> _openRename(WidgetTester tester) async {
  final SemiCodeEditor widget = tester.widget<SemiCodeEditor>(
    find.byType(SemiCodeEditor),
  );
  widget.controller!.executeCommand(MonacoViewCommands.rename);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

/// A provider returning upstream's `WorkspaceEdit & Rejection`: text edits for
/// the current document plus a resource operation (file rename).
class _WorkspaceRenameProvider
    implements RenameProvider, RenameWorkspaceProvider, RenamePrepareProvider {
  _WorkspaceRenameProvider({required this.resultFor});

  final RenameWorkspaceResult Function(String newName) resultFor;

  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => null;

  @override
  Future<RenamePrepareResult?> prepareRename(
    Document model,
    Position position,
    CancellationToken token,
  ) async => RenamePrepareResult(
    range: Range(1, 6, 1, 10),
    placeholder: 'main',
  );

  @override
  Future<RenameWorkspaceResult?> provideRenameWorkspaceEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => resultFor(newName);
}

/// Records the host-side file rename hooks the rename apply drives.
class _WidgetRenameHost extends WorkspaceFileOperationHost {
  final List<String> events = <String>[];

  @override
  Future<bool> onWillRenameFile(String oldResource, String newResource) async {
    events.add('will:$oldResource->$newResource');
    return true;
  }

  @override
  Future<bool> renameFile(String oldResource, String newResource) async {
    events.add('run:$oldResource->$newResource');
    return true;
  }

  @override
  void onDidRenameFile(String oldResource, String newResource) {
    events.add('did:$oldResource->$newResource');
  }
}

/// Boots an editor whose rename service answers with a full workspace edit and
/// has a file operation host registered.
Future<({MonacoEditorController controller, RenameService rename})>
_pumpWorkspaceEditor(
  WidgetTester tester, {
  required String text,
  required RenameProvider provider,
  required _WidgetRenameHost host,
}) async {
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: 'dart',
    options: MonacoEditorOptions(),
  );
  addTearDown(controller.dispose);
  final RenameService rename = RenameService();
  rename.fileOperationHost = host;
  final MonacoDisposable registration = rename.registry.register(
    selector: const LanguageSelector.language('dart'),
    provider: provider,
  );
  addTearDown(registration);
  await tester.pumpWidget(
    _host(SemiCodeEditor(controller: controller, renameService: rename)),
  );
  await tester.pump();
  controller.setSelections(<Selection>[Selection(1, 7, 1, 7)]);
  await tester.pump();
  return (controller: controller, rename: rename);
}

void main() {
  group('rename input commands', () {
    testWidgets('the five rename commands exist while the input is open', (
      WidgetTester tester,
    ) async {
      // `rename.ts` registers acceptRenameInput, acceptRenameInputWithPreview,
      // cancelRenameInput, focusNextRenameSuggestion and
      // focusPreviousRenameSuggestion; all of them are gated on
      // `renameInputVisible`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      for (final String id in MonacoRenameCommands.allIds) {
        expect(
          editor.controller.isCommandRegistered(id),
          isTrue,
          reason: id,
        );
      }
      await _openRename(tester);
      expect(find.byKey(_inputKey), findsOneWidget);
      expect(_inputText(tester), 'main');
    });

    testWidgets('commands without the rename input open do nothing', (
      WidgetTester tester,
    ) async {
      // Every command carries `CONTEXT_RENAME_INPUT_VISIBLE` as its
      // precondition, so an unsatisfied precondition makes the command a no-op.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      for (final String id in MonacoRenameCommands.allIds) {
        editor.controller.executeCommand(id);
      }
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void main() { main(); }');
    });

    testWidgets('acceptRenameInput applies the typed name and closes', (
      WidgetTester tester,
    ) async {
      // `_currentAcceptInput` completes with the input's value; the controller
      // then applies `provideRenameEdits`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), 'run');
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInput,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void run() { run(); }');
    });

    testWidgets('acceptRenameInput with the unchanged name cancels', (
      WidgetTester tester,
    ) async {
      // `_currentAcceptInput`: `newName === currentName` ->
      // `cancelInput(true, ...)`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      expect(_inputText(tester), 'main');
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInput,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(
        editor.controller.value,
        'void main() { main(); }',
        reason: 'an unchanged name must not edit the document',
      );
    });

    testWidgets('acceptRenameInput with a blank name cancels', (
      WidgetTester tester,
    ) async {
      // `_currentAcceptInput`: `newName.trim().length === 0` -> cancel.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), '   ');
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInput,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void main() { main(); }');
    });

    testWidgets('cancelRenameInput closes without editing', (
      WidgetTester tester,
    ) async {
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), 'run');
      await tester.pump();
      expect(
        editor.controller.executeCommand(MonacoRenameCommands.cancelRenameInput),
        isTrue,
      );
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void main() { main(); }');
    });

    testWidgets('Escape in the input cancels the rename', (
      WidgetTester tester,
    ) async {
      // `cancelRenameInput` primary keybinding: `KeyCode.Escape`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void main() { main(); }');
    });

    testWidgets('Enter in the input accepts the rename', (
      WidgetTester tester,
    ) async {
      // `acceptRenameInput` primary keybinding: `KeyCode.Enter`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), 'run');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void run() { run(); }');
    });

    testWidgets('acceptRenameInputWithPreview applies like the plain accept', (
      WidgetTester tester,
    ) async {
      // `rename.ts` gates the preview command on
      // `renameInputVisible && config.editor.rename.enablePreview`, and
      // `supportPreview` additionally requires
      // `bulkEditService.hasPreviewHandler()`. Without a preview handler the
      // edits are applied directly, so the result matches `acceptRenameInput`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), 'run');
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInputWithPreview,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void run() { run(); }');
    });

    testWidgets('Ctrl+Enter in the input takes the preview path', (
      WidgetTester tester,
    ) async {
      // `acceptRenameInputWithPreview` primary keybinding:
      // `KeyMod.CtrlCmd + KeyCode.Enter`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      await tester.enterText(find.byKey(_inputKey), 'run');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void run() { run(); }');
    });
  });

  group('new-symbol-name candidates', () {
    testWidgets('the input asks automatic providers when it opens', (
      WidgetTester tester,
    ) async {
      // `RenameWidget.getInput` -> `_requestRenameCandidates(currentName, false)`
      // with `NewSymbolNameTriggerKind.Automatic`; only providers whose
      // `supportsAutomaticNewSymbolNamesTriggerKind` resolves true are asked.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start', 'begin'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      expect(editor.suggestions!.calls, <NewSymbolNameTriggerKind>[
        NewSymbolNameTriggerKind.automatic,
      ]);
      expect(find.byKey(_candidatesKey), findsOneWidget);
      expect(find.byKey(_candidateKey(0)), findsOneWidget);
      expect(find.byKey(_candidateKey(1)), findsOneWidget);
      expect(find.text('start'), findsOneWidget);
      expect(find.text('begin'), findsOneWidget);
    });

    testWidgets('providers without automatic opt-in are not asked', (
      WidgetTester tester,
    ) async {
      // The automatic filter is
      // `providers.filter(([_, supportsAutomatic]) => supportsAutomatic)`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start'],
      );
      await _openRename(tester);
      await tester.pump();
      expect(
        editor.suggestions!.calls,
        isEmpty,
        reason: 'a provider that did not opt in is skipped for the automatic '
            'trigger',
      );
      expect(find.byKey(_candidatesKey), findsNothing);
    });

    testWidgets('the current name and blank suggestions are dropped', (
      WidgetTester tester,
    ) async {
      // `validDistinctNames` filter: `newSymbolName.trim().length > 0 &&
      // newSymbolName !== input.value && newSymbolName !== currentName &&
      // !_candidates.has(newSymbolName)`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['main', '  ', 'start', 'start'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      expect(find.byKey(_candidatesKey), findsOneWidget);
      expect(find.byKey(_candidateKey(0)), findsOneWidget);
      expect(
        find.byKey(_candidateKey(1)),
        findsNothing,
        reason: 'current/blank/duplicate names are filtered out',
      );
      expect(find.text('start'), findsOneWidget);
      expect(find.text('main'), findsWidgets);
      expect(editor.controller.value, 'void main() { main(); }');
    });

    testWidgets('Down moves through candidates and clears past the last', (
      WidgetTester tester,
    ) async {
      // `focusNext`: no focus -> `focusFirst`; last -> `setFocus([])` and the
      // current name returns to the input.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start', 'begin'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      expect(_inputText(tester), 'main');

      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'start');

      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'begin');

      // Past the last candidate the focus clears and the current name returns.
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'main');
    });

    testWidgets('Up moves backwards and starts at the last candidate', (
      WidgetTester tester,
    ) async {
      // `focusPrevious`: no focus -> `focusLast`; first -> `setFocus([])`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start', 'begin'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();

      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusPreviousRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'begin');

      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusPreviousRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'start');

      // Before the first candidate the focus clears.
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusPreviousRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'main');
    });

    testWidgets('accept uses the focused candidate over the input text', (
      WidgetTester tester,
    ) async {
      // `_currentAcceptInput`: a focused candidate wins
      // (`newName = focusedCandidate`).
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      await tester.enterText(find.byKey(_inputKey), 'typed');
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'start');
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInput,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void start() { start(); }');
    });

    testWidgets('clicking a candidate accepts it without preview', (
      WidgetTester tester,
    ) async {
      // `RenameCandidateListView`'s `onSelectionChange` ->
      // `this.acceptInput(false)` ("we don't allow preview with mouse click").
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      await tester.tap(find.byKey(_candidateKey(0)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.byKey(_inputKey), findsNothing);
      expect(editor.controller.value, 'void start() { start(); }');
    });

    testWidgets('editing the input clears the candidate focus', (
      WidgetTester tester,
    ) async {
      // `_inputWithButton.onDidInputChange` ->
      // `this._renameCandidateListView?.clearFocus()`.
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(
        tester,
        text: 'void main() { main(); }',
        suggestionNames: <String>['start', 'begin'],
        automaticSuggestions: true,
      );
      await _openRename(tester);
      await tester.pump();
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      await tester.pump();
      expect(_inputText(tester), 'start');

      await tester.enterText(find.byKey(_inputKey), 'edited');
      await tester.pump();
      // Accept takes the input text again (no candidate is focused).
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.acceptRenameInput,
        ),
        isTrue,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(editor.controller.value, 'void edited() { edited(); }');
    });
  });

  group('rename context keys', () {
    test('the two keys use the upstream names', () {
      // `renameWidget.ts`: `new RawContextKey<boolean>('renameInputVisible', …)`
      // and `new RawContextKey<boolean>('renameInputFocused', …)`.
      expect(renameInputVisibleContextKey, 'renameInputVisible');
      expect(renameInputFocusedContextKey, 'renameInputFocused');
    });

    testWidgets('renameInputVisible gates every rename command', (
      WidgetTester tester,
    ) async {
      // The commands' upstream precondition is `CONTEXT_RENAME_INPUT_VISIBLE`,
      // so they only run while the input is shown and stop running once it
      // hides (the key is reset in `_hide`).
      final ({
        MonacoEditorController controller,
        RenameService rename,
        _SuggestionProvider? suggestions,
      })
      editor = await _pumpEditor(tester, text: 'void main() { main(); }');
      await _openRename(tester);
      expect(
        editor.controller.executeCommand(
          MonacoRenameCommands.focusNextRenameSuggestion,
        ),
        isTrue,
      );
      expect(
        editor.controller.executeCommand(MonacoRenameCommands.cancelRenameInput),
        isTrue,
      );
      await tester.pump();
      // Hidden again: the commands do nothing (the key is reset in `_hide`).
      editor.controller.executeCommand(MonacoRenameCommands.cancelRenameInput);
      editor.controller.executeCommand(
        MonacoRenameCommands.focusPreviousRenameSuggestion,
      );
      expect(find.byKey(_inputKey), findsNothing);
    });
  });

  group('rename result with a file rename', () {
    testWidgets(
      'routes the resource operation to the registered host and announces '
      'the success summary',
      (WidgetTester tester) async {
        // Upstream `rename.ts` hands the whole `WorkspaceEdit` to
        // `bulkEditService.apply(...)`; file edits go through the workbench
        // working copy file service, and on success `alert(...)` announces
        // "Successfully renamed '{0}' to '{1}'. Summary: {2}".
        final _WidgetRenameHost host = _WidgetRenameHost();
        final List<String> announced = <String>[];
        final ({MonacoEditorController controller, RenameService rename})
        editor = await _pumpWorkspaceEditor(
          tester,
          text: 'void main() {}',
          host: host,
          provider: _WorkspaceRenameProvider(
            resultFor: (String newName) => RenameWorkspaceResult(
              edit: WorkspaceEdit(
                edits: <WorkspaceEditOperation>[
                  WorkspaceTextEdit(
                    resource: '',
                    textEdit: MonacoTextEdit(
                      range: Range(1, 6, 1, 10),
                      newText: newName,
                    ),
                  ),
                  const WorkspaceFileEdit(
                    oldResource: 'file:///a.dart',
                    newResource: 'file:///b.dart',
                  ),
                ],
              ),
            ),
          ),
        );
        editor.controller.addAnnouncementListener(announced.add);
        await _openRename(tester);
        expect(find.byKey(_inputKey), findsOneWidget);
        expect(_inputText(tester), 'main');
        await tester.enterText(find.byKey(_inputKey), 'run');
        await tester.pump();
        expect(
          editor.controller.executeCommand(
            MonacoRenameCommands.acceptRenameInput,
          ),
          isTrue,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump();
        expect(find.byKey(_inputKey), findsNothing);
        expect(editor.controller.value, 'void run() {}');
        expect(host.events, <String>[
          'will:file:///a.dart->file:///b.dart',
          'run:file:///a.dart->file:///b.dart',
          'did:file:///a.dart->file:///b.dart',
        ]);
        expect(
          announced,
          <String>[
            "Successfully renamed 'main' to 'run'. Summary: Made 1 text edits "
                'in 1 files, also created or deleted 1 files',
          ],
        );
      },
    );
  });
}
