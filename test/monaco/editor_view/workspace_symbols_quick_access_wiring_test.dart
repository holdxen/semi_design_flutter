// Host wiring of the `#` quick access provider ("Go to Symbol in
// Workspace", MON-F-49): the provider descriptor, the command, the keybinding
// and the mounted `SemiCodeEditor` overlay that makes `symbolsQuickAccess.ts`
// reachable.
//
// Derived from VS Code (commit bfbf12b35b9):
//  * `src/vs/workbench/contrib/search/browser/searchQuickAccess.contribution.ts`
//    lines 29-36: the `SymbolsQuickAccessProvider` registration (prefix `#`,
//    placeholder, context key `inWorkspaceSymbolsPicker`, help entry "Go to
//    Symbol in Workspace" / `workbench.action.showAllSymbols`);
//  * `src/vs/workbench/contrib/search/browser/searchActionsSymbol.ts`
//    lines 15-49: `ShowAllSymbolsAction` — "Go to Symbol in Workspace...",
//    `f1: true`, `keybinding: { weight: KeybindingWeight.WorkbenchContrib,
//    primary: KeyMod.CtrlCmd | KeyCode.KeyT }`, `run` → `quickAccess.show('#')`;
//  * `src/vs/platform/quickinput/browser/quickAccess.ts` lines 57-173
//    (`QuickAccessController.doShowOrPick`: same-descriptor early return,
//    cross-provider carry before `defaultFilterValue`, `adjustValueSelection`,
//    `picker.contextKey`) and lines 196-244 (`registerPickerListeners`: the
//    `onDidChangeValue` provider switch with `preserveValue: true`, and
//    `lastAcceptedPickerValues.set(descriptor, picker.value)` on accept);
//  * `src/vs/workbench/contrib/search/browser/symbolsQuickAccess.ts` lines
//    59-68 (`defaultFilterValue` = `getSelectionSearchString(editor)`), 88
//    (`TYPING_SEARCH_DELAY`), 204-207 (the side button `trigger`), 250-286
//    (`openSymbol`: http(s) → opener service, otherwise the editor with
//    `selection: Range.collapseToStart(range)`).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/quick_access.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon_widget.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/symbols_quick_access.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/workspace_symbol.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const ValueKey<String> _picker = ValueKey<String>(
  'monaco-workspace-symbol-picker',
);
const ValueKey<String> _filter = ValueKey<String>('monaco-workspace-query');
const ValueKey<String> _busy = ValueKey<String>('monaco-workspace-symbol-busy');
const ValueKey<String> _placeholder = ValueKey<String>(
  'monaco-workspace-symbol-placeholder',
);
const ValueKey<String> _empty = ValueKey<String>(
  'monaco-workspace-symbol-empty',
);
const ValueKey<String> _commandOverlay = ValueKey<String>(
  'monaco-quick-command',
);
const ValueKey<String> _commandInput = ValueKey<String>(
  'monaco-quick-command-input',
);
const ValueKey<String> _showAllSymbolsRow = ValueKey<String>(
  'monaco-quick-command-item-workbench.action.showAllSymbols',
);
const ValueKey<String> _showAllSymbolsShortcut = ValueKey<String>(
  'monaco-quick-command-shortcut-workbench.action.showAllSymbols',
);
const ValueKey<String> _helpOverlay = ValueKey<String>('monaco-quick-help');
const ValueKey<String> _helpSymbolsRow = ValueKey<String>(
  'monaco-quick-help-item-#',
);
const ValueKey<String> _helpSymbolsShortcut = ValueKey<String>(
  'monaco-quick-help-shortcut-#',
);
const ValueKey<String> _gotoLineOverlay = ValueKey<String>('monaco-goto-line');
const ValueKey<String> _symbolPicker = ValueKey<String>('monaco-symbol-picker');
const ValueKey<String> _symbolFilter = ValueKey<String>('monaco-symbol-filter');

/// Longer than `SymbolsQuickAccessProvider.TYPING_SEARCH_DELAY` (200 ms).
const Duration _typingDelay = Duration(milliseconds: 250);

Finder _item(int index) =>
    find.byKey(ValueKey<String>('monaco-workspace-symbol-item-$index'));

Finder _sideButton(int index) =>
    find.byKey(ValueKey<String>('monaco-workspace-symbol-side-by-side-$index'));

Finder _rowText(int index, String text) =>
    find.descendant(of: _item(index), matching: find.text(text));

List<WorkspaceSymbol> _symbols() => <WorkspaceSymbol>[
  WorkspaceSymbol(
    name: 'main',
    kind: 'function',
    location: MonacoLocation(
      uri: 'file:///lib/app.dart',
      range: Range(3, 1, 3, 8),
    ),
  ),
  WorkspaceSymbol(
    name: 'MainWindow',
    kind: 'class',
    containerName: 'ui',
    location: MonacoLocation(
      uri: 'file:///lib/window.dart',
      range: Range(10, 1, 10, 20),
    ),
  ),
  WorkspaceSymbol(
    name: 'oldApi',
    kind: 'method',
    containerName: 'legacy',
    tags: const <String>{documentSymbolTagDeprecated},
    location: MonacoLocation(
      uri: 'file:///lib/legacy.dart',
      range: Range(1, 1, 1, 8),
    ),
  ),
];

/// A `WorkspaceSymbolProvider` that records every query and answers with a
/// fixed list (the `#` provider scores and sorts it).
class _Symbols implements WorkspaceSymbolProvider {
  _Symbols([this.symbols = const <WorkspaceSymbol>[]]);

  final List<WorkspaceSymbol> symbols;
  final List<String> queries = <String>[];

  @override
  Future<List<WorkspaceSymbol>?> provideWorkspaceSymbols(
    String query,
    CancellationToken token,
  ) async {
    queries.add(query);
    return symbols;
  }
}

/// A resolving provider: an accept opens the resolved location
/// (`resolveWorkspaceSymbol(symbol, token) || symbol`).
class _ResolvingSymbols extends _Symbols
    implements WorkspaceSymbolResolveProvider {
  _ResolvingSymbols()
    : super(<WorkspaceSymbol>[
        WorkspaceSymbol(
          name: 'main',
          kind: 'function',
          location: MonacoLocation(
            uri: 'file:///lib/app.dart',
            range: Range(1, 1, 1, 1),
          ),
        ),
      ]);

  @override
  Future<WorkspaceSymbol?> resolveWorkspaceSymbol(
    WorkspaceSymbol symbol,
    CancellationToken token,
  ) async => WorkspaceSymbol(
    name: symbol.name,
    kind: symbol.kind,
    location: MonacoLocation(
      uri: 'file:///lib/app.dart',
      range: Range(42, 5, 42, 9),
    ),
  );
}

class _DocumentSymbols implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[];
}

WorkspaceSymbolService _service(WorkspaceSymbolProvider provider) {
  final WorkspaceSymbolService service = WorkspaceSymbolService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider,
  );
  return service;
}

/// A mounted `WorkspaceSymbolService` without any provider: nothing to query.
WorkspaceSymbolService _emptyService() => WorkspaceSymbolService();

/// A `WorkspaceSymbolService` whose only provider was registered for another
/// language than the editor's `plaintext`. Upstream's registry is
/// selector-less (`WorkspaceSymbolProviderRegistry.all()`), so it is still
/// queried.
WorkspaceSymbolService _jsonService(_Symbols provider) {
  final WorkspaceSymbolService service = WorkspaceSymbolService();
  service.registry.register(
    selector: const LanguageSelector.language('json'),
    provider: provider,
  );
  return service;
}

typedef _Editor = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
  List<MonacoLocation> opened,
  List<MonacoLocation> openedToSide,
  List<String> links,
});

Future<_Editor> _pumpEditor(
  WidgetTester tester, {
  String text = 'foo bar',
  WorkspaceSymbolService? workspaceSymbolService,
  bool sideHook = false,
  bool linkHook = false,
  bool documentSymbols = false,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
  Map<String, Object?>? extraOptions,
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (extraOptions != null) {
    controller.options = controller.options.copyWith(
      extraOptions: extraOptions,
    );
  }
  final FocusNode focus = FocusNode();
  final List<MonacoLocation> opened = <MonacoLocation>[];
  final List<MonacoLocation> openedToSide = <MonacoLocation>[];
  final List<String> links = <String>[];
  DocumentSymbolService? symbols;
  if (documentSymbols) {
    symbols = DocumentSymbolService();
    symbols.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _DocumentSymbols(),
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
            workspaceSymbolService: workspaceSymbolService,
            documentSymbolService: symbols,
            extraKeybindings: extraKeybindings,
            onOpenLocation: opened.add,
            onOpenLocationToSide: sideHook ? openedToSide.add : null,
            onOpenLink: linkHook ? links.add : null,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
    opened: opened,
    openedToSide: openedToSide,
    links: links,
  );
}

/// `workbench.action.showAllSymbols` through the default chord (`CtrlCmd+T`;
/// the test platform is not macOS, so CtrlCmd is Ctrl).
Future<void> _pressCtrlT(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(_filter), text);
  await tester.pump();
  await tester.pump(_typingDelay);
}

Future<void> _openPalette(WidgetTester tester, String filter) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  await tester.pump();
  await tester.pump();
  if (filter.isNotEmpty) {
    await tester.enterText(find.byKey(_commandInput), filter);
    await tester.pump();
  }
}

TextEditingController _filterOf(WidgetTester tester) =>
    tester.widget<EditableText>(find.byKey(_filter)).controller;

EditorKeyChord _chord(EditorKey key, {bool ctrl = false, bool meta = false}) =>
    EditorKeyChord(key, ctrl: ctrl, meta: meta);

ContextKeyService _context({bool workspaceSymbols = true}) =>
    ContextKeyService(<String, Object?>{
      'textInputFocus': true,
      'editorTextFocus': true,
      'editorFocus': true,
      // The `@` descriptor is gated on its own provider key.
      'editorHasDocumentSymbolProvider': true,
      'hasWorkspaceSymbolProvider': workspaceSymbols,
    });

void main() {
  setUp(QuickAccessMemory.shared.clear);

  // `searchQuickAccess.contribution.ts:29-36` registers the provider next to
  // the standalone ones; the standalone set itself is unchanged (`#` is a
  // workbench contribution) and the registry the editor resolves through adds
  // it, gated on a workspace symbol provider like the `@` descriptor.
  group('registry', () {
    test('the standalone set has no #; the editor registry adds it', () {
      expect(
        QuickAccessRegistry.standalone
            .providers(_context())
            .map((QuickAccessProviderDescriptor p) => p.prefix),
        <String>['', '::', ':', '@', '>'],
      );
      // `registerQuickAccessProvider` sorts by decreasing prefix length only
      // (stable), so the workbench `#` follows the equal-length standalone
      // prefixes; the `?` help list is what `localeCompare` orders.
      expect(
        QuickAccessRegistry.standaloneWithWorkbench
            .providers(_context())
            .map((QuickAccessProviderDescriptor p) => p.prefix),
        <String>['', '::', ':', '@', '>', '#'],
      );
      expect(
        QuickAccessRegistry.standaloneWithWorkbench
            .providers(_context(workspaceSymbols: false))
            .map((QuickAccessProviderDescriptor p) => p.prefix),
        <String>['', '::', ':', '@', '>'],
      );
    });

    test('the # descriptor mirrors the upstream registration', () {
      final QuickAccessProviderDescriptor descriptor = QuickAccessRegistry
          .standaloneWithWorkbench
          .providers(_context())
          .singleWhere(
            (QuickAccessProviderDescriptor p) =>
                p.prefix == SymbolsQuickAccessProvider.prefix,
          );
      expect(descriptor.prefix, '#');
      expect(
        descriptor.placeholder,
        isNotNull,
        reason:
            '`placeholder: localize(\'symbolsQuickAccessPlaceholder\', ...)`',
      );
      expect(descriptor.when, 'hasWorkspaceSymbolProvider');
      expect(descriptor.helpEntries, hasLength(1));
      expect(descriptor.helpEntries.single.description, '转到工作区中的符号…');
      expect(
        descriptor.helpEntries.single.commandId,
        'workbench.action.showAllSymbols',
      );
      // The provider model re-exports the same registration strings.
      expect(
        descriptor.helpEntries.single.commandId,
        SymbolsQuickAccessProvider.commandId,
      );
      expect(symbolsQuickAccessContextKey, 'inWorkspaceSymbolsPicker');
      expect(
        SymbolsQuickAccessProvider.placeholder,
        'Type the name of a symbol to open.',
      );
      expect(symbolsQuickAccessCommandId, showAllSymbolsCommandId);
    });

    test('# values resolve to the provider only while gated on', () {
      final QuickAccessRegistry registry =
          QuickAccessRegistry.standaloneWithWorkbench;
      expect(registry.providerForValue('#main', _context())?.prefix, '#');
      expect(registry.providerForValue('#', _context())?.prefix, '#');
      expect(
        registry
            .providerForValue('#main', _context(workspaceSymbols: false))
            ?.prefix,
        '',
        reason: 'without a provider the value is the default provider\'s',
      );
    });

    test('the ? help list places # between @ and > (ICU order)', () {
      final List<String> prefixes = <String>[
        for (final QuickAccessHelpPick pick
            in QuickAccessRegistry.standaloneWithWorkbench.helpPicks(
              _context(),
            ))
          pick.prefix,
      ];
      // `helpQuickAccess.ts`: `providerA.prefix.localeCompare(providerB
      // .prefix)`; ICU puts `@` before `#` before `>`.
      expect(prefixes, <String>['', ':', '::', '@', '#', '>']);
      final QuickAccessHelpPick symbols = QuickAccessRegistry
          .standaloneWithWorkbench
          .helpPicks(_context())
          .singleWhere((QuickAccessHelpPick p) => p.prefix == '#');
      expect(symbols.label, '#');
      expect(symbols.description, '转到工作区中的符号…');
      expect(symbols.commandId, 'workbench.action.showAllSymbols');
      // No workspace symbol provider: no `#` row at all.
      expect(
        <String>[
          for (final QuickAccessHelpPick pick
              in QuickAccessRegistry.standaloneWithWorkbench.helpPicks(
                _context(workspaceSymbols: false),
              ))
            pick.prefix,
        ],
        <String>['', ':', '::', '@', '>'],
      );
    });
  });

  // `searchActionsSymbol.ts:15-49`: `f1: true`, no category, the upstream
  // title among the aliases, and the port gate on its `when`.
  group('command catalog', () {
    test('workbench.action.showAllSymbols is a gated UI action', () {
      final MonacoCommandMetadata? descriptor = MonacoCommandCatalog.builtIn
          .metadataFor(MonacoQuickAccessCommands.showAllSymbols);
      expect(descriptor, isNotNull);
      expect(descriptor!.title, '转到工作区中的符号…');
      expect(descriptor.when, 'hasWorkspaceSymbolProvider');
      expect(descriptor.aliases, contains('Go to Symbol in Workspace...'));
      expect(descriptor.aliases, contains('Go to Symbol in Workspace'));
      expect(
        MonacoQuickAccessCommands.uiActionIds,
        contains('workbench.action.showAllSymbols'),
      );
      expect(
        descriptor.isAvailable(_context()),
        isTrue,
        reason: 'a provider for the language lists the row',
      );
      expect(
        descriptor.isAvailable(_context(workspaceSymbols: false)),
        isFalse,
      );
    });
  });

  // `keybinding: { weight: KeybindingWeight.WorkbenchContrib, primary:
  // KeyMod.CtrlCmd | KeyCode.KeyT }`.
  group('keybindings', () {
    final KeybindingResolver mac = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.mac),
    );
    final KeybindingResolver linux = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
    );
    final KeybindingResolver windows = KeybindingResolver(
      defaultMonacoKeybindings(os: MonacoOperatingSystem.windows),
    );

    test('CtrlCmd+T resolves to showAllSymbols while gated on', () {
      expect(
        mac.resolve(_chord(EditorKey.keyT, meta: true), _context()),
        'workbench.action.showAllSymbols',
      );
      expect(
        linux.resolve(_chord(EditorKey.keyT, ctrl: true), _context()),
        'workbench.action.showAllSymbols',
      );
      expect(
        windows.resolve(_chord(EditorKey.keyT, ctrl: true), _context()),
        'workbench.action.showAllSymbols',
      );
      // Without a provider the chord is free: a host binding keeps it.
      expect(
        mac.resolve(
          _chord(EditorKey.keyT, meta: true),
          _context(workspaceSymbols: false),
        ),
        isNull,
      );
      expect(
        linux.resolve(
          _chord(EditorKey.keyT, ctrl: true),
          _context(workspaceSymbols: false),
        ),
        isNull,
      );
    });

    test('Ctrl+T on macOS stays editor.action.transposeLetters', () {
      expect(
        mac.resolve(_chord(EditorKey.keyT, ctrl: true), _context()),
        'editor.action.transposeLetters',
      );
      // Cmd+T is a different chord; the transpose rule does not shadow it.
      expect(
        mac.resolve(_chord(EditorKey.keyT, meta: true), _context()),
        'workbench.action.showAllSymbols',
      );
    });

    test('the WorkbenchContrib weight outranks a default-weight host rule', () {
      final KeybindingResolver withHost = KeybindingResolver(<KeybindingRule>[
        ...defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
        KeybindingRule(_chord(EditorKey.keyT, ctrl: true), 'test.newTab'),
      ]);
      expect(
        withHost.resolve(_chord(EditorKey.keyT, ctrl: true), _context()),
        'workbench.action.showAllSymbols',
      );
      expect(
        withHost.resolve(
          _chord(EditorKey.keyT, ctrl: true),
          _context(workspaceSymbols: false),
        ),
        'test.newTab',
      );
    });
  });

  group('SemiCodeEditor overlay', () {
    // `defaultFilterValue` (`symbolsQuickAccess.ts:59-68`) →
    // `getSelectionSearchString(editor)`: the caret sits inside `foo`, so the
    // picker is seeded with that word; `adjustValueSelection` selects the
    // whole filter (`[prefix.length, value.length]`).
    testWidgets('Ctrl+T seeds the filter with the word at the caret', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(provider),
      );
      expect(editor.state.quickAccessContextKeysForTest(), <String, Object?>{
        'hasWorkspaceSymbolProvider': true,
        'inWorkspaceSymbolsPicker': false,
        'editorHasDocumentSymbolProvider': false,
      });

      await _pressCtrlT(tester);
      expect(find.byKey(_picker), findsOneWidget);
      expect(_filterOf(tester).text, 'foo');
      expect(
        _filterOf(tester).selection,
        const TextSelection(baseOffset: 0, extentOffset: 3),
        reason: '`adjustValueSelection` selects the whole port filter text',
      );
      expect(find.byKey(_placeholder), findsNothing);
      expect(
        editor.state
            .quickAccessContextKeysForTest()['inWorkspaceSymbolsPicker'],
        isTrue,
        reason: 'picker.contextKey = descriptor.contextKey',
      );
      // The busy query runs behind the typing delay, then the rows arrive.
      expect(find.byKey(_busy), findsOneWidget);
      expect(_item(0), findsNothing);
      await tester.pump(_typingDelay);
      expect(find.byKey(_busy), findsNothing);
      expect(provider.queries, <String>['foo']);
      // `foo` seeds the query; the provider answers with everything and the
      // provider-side scoring decides (no label contains `foo`).
      expect(_item(0), findsNothing);
      expect(find.byKey(_empty), findsOneWidget);
    });

    testWidgets('rows carry icon, label, container • path and side button', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await tester.pump(_typingDelay);
      await _type(tester, 'main');
      // `main` out-scores the `MainWindow` subsequence match.
      expect(_rowText(0, 'main'), findsOneWidget);
      expect(_rowText(1, 'MainWindow'), findsOneWidget);
      // `description: containerName • relativePath`.
      expect(_rowText(1, 'ui • /lib/window.dart'), findsOneWidget);
      expect(_item(2), findsNothing);
      expect(_sideButton(0), findsOneWidget);
      expect(_sideButton(1), findsOneWidget);
      // `iconClass: SymbolKinds.toIcon(symbol.kind)` plus the row's
      // open-to-the-side button icon.
      expect(
        find.descendant(of: _item(0), matching: find.byType(CodiconIcon)),
        findsNWidgets(2),
      );
    });

    testWidgets('Enter opens collapseToStart through onOpenLocation', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await _type(tester, 'main');
      expect(_item(0), findsOneWidget);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(editor.opened, hasLength(1));
      expect(editor.opened.single.uri, 'file:///lib/app.dart');
      expect(
        editor.opened.single.range,
        Range(3, 1, 3, 1),
        reason:
            '`selection: Range.collapseToStart(symbolToOpen.location.range)`',
      );
      expect(
        editor.openedToSide,
        isEmpty,
        reason: 'the default accept opens in the active group',
      );
      expect(find.byKey(_picker), findsNothing);
      expect(editor.focus.hasFocus, isTrue);
      expect(
        editor.state
            .quickAccessContextKeysForTest()['inWorkspaceSymbolsPicker'],
        isFalse,
      );
    });

    testWidgets('a deprecated symbol is struck through without highlights', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await _type(tester, 'oldApi');
      expect(_item(0), findsOneWidget);
      final Text label = tester.widget<Text>(_rowText(0, 'oldApi'));
      expect(label.style?.decoration, TextDecoration.lineThrough);
    });

    testWidgets(
      'without any registered provider the row, the help row and the chord '
      'are absent',
      (WidgetTester tester) async {
        final List<String> ran = <String>[];
        final _Editor editor = await _pumpEditor(
          tester,
          workspaceSymbolService: _emptyService(),
          extraKeybindings: <KeybindingRule>[
            KeybindingRule(_chord(EditorKey.keyT, ctrl: true), 'test.newTab'),
          ],
        );
        editor.controller.registerCommand('test.newTab', (Object? _) {
          ran.add('newTab');
        });
        expect(
          editor.state
              .quickAccessContextKeysForTest()['hasWorkspaceSymbolProvider'],
          isFalse,
        );

        // The chord falls through to the host binding.
        await _pressCtrlT(tester);
        expect(ran, <String>['newTab']);
        expect(find.byKey(_picker), findsNothing);

        await _openPalette(tester, '?');
        expect(find.byKey(_helpOverlay), findsOneWidget);
        expect(find.byKey(_helpSymbolsRow), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await _openPalette(tester, '工作区');
        expect(find.byKey(_showAllSymbolsRow), findsNothing);
      },
    );

    // Upstream `WorkspaceSymbolProviderRegistry` (`search.ts:60-83`) has no
    // selectors and `getWorkspaceSymbols` asks all of it: a provider
    // registered for another language is queried from this editor too.
    testWidgets('a provider registered for another language is still queried', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _jsonService(provider),
      );
      expect(
        editor.state
            .quickAccessContextKeysForTest()['hasWorkspaceSymbolProvider'],
        isTrue,
      );
      await _pressCtrlT(tester);
      await tester.pump(_typingDelay);
      expect(find.byKey(_picker), findsOneWidget);
      expect(provider.queries, <String>['foo']);
      expect(find.byKey(_helpSymbolsRow), findsNothing);
      await _type(tester, 'main');
      expect(_rowText(0, 'main'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await _openPalette(tester, '?');
      expect(find.byKey(_helpSymbolsRow), findsOneWidget);
    });

    testWidgets('the palette row runs quickAccess.show(#)', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      await _pumpEditor(tester, workspaceSymbolService: _service(provider));
      await _openPalette(tester, 'showAllSymbols');
      expect(find.byKey(_showAllSymbolsRow), findsOneWidget);
      // The row carries the chord derived from the default keymap.
      expect(
        tester.widget<Text>(find.byKey(_showAllSymbolsShortcut)).data,
        'Ctrl+T',
      );
      expect(
        find.descendant(
          of: find.byKey(_showAllSymbolsRow),
          matching: find.text('转到工作区中的符号…'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_showAllSymbolsRow));
      await tester.pump();
      await tester.pump(_typingDelay);
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(find.byKey(_picker), findsOneWidget);
      // The word at the caret seeds the picker (`defaultFilterValue`).
      expect(_filterOf(tester).text, 'foo');
      expect(provider.queries, <String>['foo']);
    });

    testWidgets('the ? help row # opens the picker with an empty filter', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      await _pumpEditor(tester, workspaceSymbolService: _service(provider));
      await _openPalette(tester, '?');
      expect(find.byKey(_helpOverlay), findsOneWidget);
      expect(find.byKey(_helpSymbolsRow), findsOneWidget);
      expect(find.text('转到工作区中的符号…'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(_helpSymbolsShortcut)).data,
        'Ctrl+T',
      );

      await tester.tap(find.byKey(_helpSymbolsRow));
      await tester.pump();
      await tester.pump(_typingDelay);
      // `show('#', { preserveValue: true })`: the bare prefix, so no
      // `defaultFilterValue` and the caret at offset 0.
      expect(_filterOf(tester).text, isEmpty);
      expect(
        _filterOf(tester).selection,
        const TextSelection.collapsed(offset: 0),
      );
      expect(find.byKey(_placeholder), findsOneWidget);
      expect(find.byKey(_helpOverlay), findsNothing);
      // Empty filter: every symbol, sorted by name (`compareSymbols`).
      expect(provider.queries, <String>['']);
      expect(_rowText(0, 'main'), findsOneWidget);
      expect(_rowText(1, 'MainWindow'), findsOneWidget);
      expect(_rowText(2, 'oldApi'), findsOneWidget);
    });

    testWidgets('typing #query in the command palette switches to it', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      await _pumpEditor(tester, workspaceSymbolService: _service(provider));
      await _openPalette(tester, '#main');
      expect(find.byKey(_commandOverlay), findsNothing);
      expect(find.byKey(_picker), findsOneWidget);
      expect(_filterOf(tester).text, 'main');
      expect(
        _filterOf(tester).selection,
        const TextSelection.collapsed(offset: 4),
        reason: 'preserveValue keeps the caret at the end',
      );
      await tester.pump(_typingDelay);
      expect(provider.queries, <String>['main']);
      expect(_rowText(0, 'main'), findsOneWidget);

      // A typed `#` leading the filter is the first filter character (the
      // field holds the text after the provider prefix, so this is an
      // upstream picker value of `##main`): same provider, no switch. A `>`
      // switches back to the palette (`onDidChangeValue` → `show(value,
      // { preserveValue: true })`).
      await tester.enterText(find.byKey(_filter), '#main');
      await tester.pump();
      await tester.pump(_typingDelay);
      expect(_filterOf(tester).text, '#main');
      expect(find.byKey(_picker), findsOneWidget);
      expect(provider.queries, <String>['main', '#main']);
      expect(find.byKey(_empty), findsOneWidget);
      await tester.enterText(find.byKey(_filter), '>undo');
      await tester.pump();
      expect(find.byKey(_picker), findsNothing);
      expect(find.byKey(_commandOverlay), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byKey(_commandInput)).controller.text,
        '>undo',
      );
      // The superseded query's typing-delay timer still runs to completion.
      await tester.pump(_typingDelay);
    });

    testWidgets('typing : in the # filter opens Go to Line', (
      WidgetTester tester,
    ) async {
      await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await tester.enterText(find.byKey(_filter), ':12');
      await tester.pump();
      expect(find.byKey(_picker), findsNothing);
      expect(find.byKey(_gotoLineOverlay), findsOneWidget);
      await tester.pump(_typingDelay);
    });

    testWidgets('cross-provider carry and the same-provider re-show', (
      WidgetTester tester,
    ) async {
      final _Symbols provider = _Symbols(_symbols());
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(provider),
        documentSymbols: true,
      );
      // A visible `@` picker with a filter contributes its remainder.
      expect(
        editor.controller.executeCommand('editor.action.quickOutline'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(_symbolPicker), findsOneWidget);
      await tester.enterText(find.byKey(_symbolFilter), 'foo');
      await tester.pump();
      expect(
        editor.controller.executeCommand('workbench.action.showAllSymbols'),
        isTrue,
      );
      await tester.pump();
      await tester.pump(_typingDelay);
      expect(_filterOf(tester).text, 'foo', reason: 'the carried @ remainder');
      expect(
        _filterOf(tester).selection,
        const TextSelection(baseOffset: 0, extentOffset: 3),
      );
      expect(find.byKey(_symbolPicker), findsNothing);
      expect(provider.queries, <String>['foo']);

      // Same descriptor: `show('#')` while visible keeps the typed value and
      // does not re-run the query; only the selection is adjusted again.
      await tester.enterText(find.byKey(_filter), 'bar');
      await tester.pump();
      await tester.pump(_typingDelay);
      expect(provider.queries, <String>['foo', 'bar']);
      expect(
        editor.controller.executeCommand('workbench.action.showAllSymbols'),
        isTrue,
      );
      await tester.pump();
      await tester.pump(_typingDelay);
      expect(_filterOf(tester).text, 'bar');
      expect(
        _filterOf(tester).selection,
        const TextSelection(baseOffset: 0, extentOffset: 3),
        reason: 'adjustValueSelection re-selects the filter',
      );
      expect(provider.queries, <String>['foo', 'bar']);
    });

    testWidgets('side button, background accept and the no-results row', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
        sideHook: true,
      );
      await _pressCtrlT(tester);
      await _type(tester, 'main');
      expect(_item(0), findsOneWidget);

      // Ctrl/Cmd+Enter (`canAcceptInBackground`): opens while the picker stays
      // open and keeps focus (`preserveFocus`). With the default
      // `openEditorPinned` (`enablePreviewFromQuickOpen: false`) the held
      // ctrlCmd makes it a side open (`openEditorPinned && keyMods.ctrlCmd`).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(editor.openedToSide, hasLength(1));
      expect(editor.openedToSide.single.uri, 'file:///lib/app.dart');
      expect(editor.opened, isEmpty);
      expect(find.byKey(_picker), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byKey(_filter)).focusNode.hasFocus,
        isTrue,
      );

      // Side button: `forceOpenSideBySide` → the host's side opener. The
      // trigger is not an accept, so the plain opener is never called.
      await tester.tap(_sideButton(0));
      await tester.pump();
      expect(editor.openedToSide, hasLength(2));
      expect(editor.openedToSide.last.uri, 'file:///lib/app.dart');
      expect(editor.opened, isEmpty);
      expect(find.byKey(_picker), findsNothing);
      expect(editor.focus.hasFocus, isTrue);

      // No-results row: a non-empty filter that matched nothing.
      await _pressCtrlT(tester);
      await _type(tester, 'zzz');
      expect(find.byKey(_empty), findsOneWidget);
      expect(find.text('没有匹配的工作区符号'), findsOneWidget);
      expect(_item(0), findsNothing);
      // Enter on the no-results row does nothing (no `accept` upstream).
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.byKey(_picker), findsOneWidget);
      expect(editor.opened, isEmpty);
      expect(editor.openedToSide, hasLength(2));
    });

    testWidgets(
      'enablePreviewFromQuickOpen keeps a background accept in the active group',
      (WidgetTester tester) async {
        final _Editor editor = await _pumpEditor(
          tester,
          workspaceSymbolService: _service(_Symbols(_symbols())),
          sideHook: true,
          // `openEditorPinned = !enablePreviewFromQuickOpen || !enablePreview`.
          extraOptions: <String, Object?>{
            'workbench.editor.enablePreviewFromQuickOpen': true,
          },
        );
        await _pressCtrlT(tester);
        await _type(tester, 'main');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(editor.opened, hasLength(1));
        expect(editor.opened.single.uri, 'file:///lib/app.dart');
        expect(editor.openedToSide, isEmpty);
        expect(find.byKey(_picker), findsOneWidget);
      },
    );

    testWidgets(
      'an empty filter with no symbols shows nothing (upstream #172613)',
      (WidgetTester tester) async {
        // Whitespace only: no word at the caret, so `defaultFilterValue` is
        // null and the filter stays empty.
        await _pumpEditor(
          tester,
          text: '  ',
          workspaceSymbolService: _service(_Symbols()),
        );
        await _pressCtrlT(tester);
        await tester.pump(_typingDelay);
        expect(find.byKey(_picker), findsOneWidget);
        expect(find.byKey(_empty), findsNothing);
        expect(_item(0), findsNothing);
        expect(find.byKey(_busy), findsNothing);
      },
    );

    testWidgets('Up/Down move the active row; Escape closes and refocuses', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await _type(tester, 'main');
      bool selected(int index) => tester
          .widget<Semantics>(
            find
                .ancestor(of: _item(index), matching: find.byType(Semantics))
                .first,
          )
          .properties
          .selected!;
      expect(selected(0), isTrue);
      expect(selected(1), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(selected(0), isFalse);
      expect(selected(1), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(selected(0), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.byKey(_picker), findsNothing);
      expect(editor.focus.hasFocus, isTrue);
      expect(
        editor.state
            .quickAccessContextKeysForTest()['inWorkspaceSymbolsPicker'],
        isFalse,
      );
    });

    testWidgets('http(s) locations go to the opener service', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(
          _Symbols(<WorkspaceSymbol>[
            WorkspaceSymbol(
              name: 'docs',
              kind: 'file',
              location: MonacoLocation(
                uri: 'https://example.dev/docs',
                range: Range(1, 1, 1, 1),
              ),
            ),
          ]),
        ),
        linkHook: true,
      );
      await _pressCtrlT(tester);
      await tester.pump(_typingDelay);
      await _type(tester, 'docs');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      // `openerService.open(uri, { fromUserGesture: true, ... })`.
      expect(editor.links, <String>['https://example.dev/docs']);
      expect(editor.opened, isEmpty);
      expect(find.byKey(_picker), findsNothing);
    });

    testWidgets(
      'without a link opener an http location goes to onOpenLocation',
      (WidgetTester tester) async {
        final _Editor editor = await _pumpEditor(
          tester,
          workspaceSymbolService: _service(
            _Symbols(<WorkspaceSymbol>[
              WorkspaceSymbol(
                name: 'docs',
                kind: 'file',
                location: MonacoLocation(
                  uri: 'https://example.dev/docs',
                  range: Range(1, 1, 1, 1),
                ),
              ),
            ]),
          ),
        );
        await _pressCtrlT(tester);
        await tester.pump(_typingDelay);
        await _type(tester, 'docs');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(editor.opened, hasLength(1));
        expect(editor.opened.single.uri, 'https://example.dev/docs');
      },
    );

    testWidgets('a resolving provider opens the resolved location', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_ResolvingSymbols()),
      );
      await _pressCtrlT(tester);
      await _type(tester, 'main');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(editor.opened, hasLength(1));
      expect(
        editor.opened.single.range,
        Range(42, 5, 42, 5),
        reason: 'collapseToStart of the range resolveWorkspaceSymbol returned',
      );
    });

    testWidgets('the side opener falls back to onOpenLocation', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(_Symbols(_symbols())),
      );
      await _pressCtrlT(tester);
      await _type(tester, 'main');
      await tester.tap(_sideButton(0));
      await tester.pump();
      expect(editor.opened, hasLength(1));
      expect(find.byKey(_picker), findsNothing);
    });

    testWidgets('a same-document location moves the caret in this editor', (
      WidgetTester tester,
    ) async {
      final _Editor editor = await _pumpEditor(
        tester,
        workspaceSymbolService: _service(
          _Symbols(<WorkspaceSymbol>[
            WorkspaceSymbol(
              name: 'here',
              kind: 'function',
              location: MonacoLocation(range: Range(1, 5, 1, 8)),
            ),
          ]),
        ),
      );
      await _pressCtrlT(tester);
      await tester.pump(_typingDelay);
      await _type(tester, 'here');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(editor.opened, isEmpty);
      // `_acceptLocation`'s in-editor path selects `options.selection`.
      expect(editor.controller.primarySelection.startLineNumber, 1);
      expect(editor.controller.primarySelection.startColumn, 5);
    });
  });
}
