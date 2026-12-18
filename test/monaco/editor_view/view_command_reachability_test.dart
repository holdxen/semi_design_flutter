// Upstream-derived command-reachability tests for the view-level actions
// registered by `SemiCodeEditor` (MON-CORE-06).
//
// Scope: every user action that used to live only inside the widget (fold /
// unfold, Go to Symbol, Go to Definition, Go to References, context menu,
// rename, go to line, hover, suggest, sticky scroll, quick command/help, word
// highlighter) must be reachable through the public
// `MonacoEditorController.executeCommand` API while the editor is mounted.
//
// Upstream references:
//  * folding: `contrib/folding/browser/folding.ts` (action ids, keybindings,
//    `foldingEnabled` precondition, recursive/foldAll variants);
//  * go to symbol: `standalone/browser/quickAccess/standaloneGotoSymbolQuickAccess.ts`;
//  * definition/references: `contrib/gotoSymbol/browser/goToCommands.ts`;
//  * context menu: `contrib/contextmenu/browser/contextmenu.ts`;
//  * rename: `contrib/rename/browser/rename.ts`;
//  * go to line: `standalone/browser/quickAccess/standaloneGotoLineQuickAccess.ts`;
//  * hover: `contrib/hover/browser/hoverActions.ts`;
//  * suggest: `contrib/suggest/browser/suggestController.ts`;
//  * sticky scroll: `contrib/stickyScroll/browser/stickyScrollActions.ts`;
//  * word highlighter: `contrib/wordHighlighter/browser/wordHighlighter.ts`.

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding_label.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_line.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_scroll_state.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/document_symbol.dart';
import 'package:semi_design_flutter/src/monaco/language/formatting.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/rename.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/folding_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child, {double width = 500, double height = 300}) =>
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );

int _rowCount(WidgetTester tester) =>
    tester.widgetList(find.byType(EditorLineWidget)).length;

Future<void> _sendChord(
  WidgetTester tester, {
  LogicalKeyboardKey? modifier,
  required LogicalKeyboardKey key,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

class _SymbolsProvider implements DocumentSymbolProvider {
  @override
  Future<List<DocumentSymbol>?> provideDocumentSymbols(
    Document model,
    CancellationToken token,
  ) async => <DocumentSymbol>[
    DocumentSymbol(
      name: 'alpha',
      kind: 'function',
      range: Range(1, 1, 1, 6),
      selectionRange: Range(1, 1, 1, 6),
    ),
  ];
}

class _DefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 4)),
    MonacoLocation(range: Range(3, 1, 3, 4)),
  ];
}

class _SingleDefinitionProvider implements DefinitionProvider {
  @override
  Future<List<MonacoLocation>?> provideDefinition(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(2, 1, 2, 4)),
  ];
}

class _SingleReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(range: Range(3, 1, 3, 4)),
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
    MonacoLocation(range: Range(1, 1, 1, 4)),
    MonacoLocation(range: Range(2, 1, 2, 4)),
  ];
}

class _RenameProvider implements RenameProvider {
  @override
  Future<List<MonacoTextEdit>?> provideRenameEdits(
    Document model,
    Position position,
    String newName,
    CancellationToken token,
  ) async => const <MonacoTextEdit>[];
}

class _HoverProvider implements HoverProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const MonacoHover(contents: 'hover text');
}

class _CompletionProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(
    items: <CompletionItem>[CompletionItem(label: 'alpha')],
  );
}

void main() {
  group('command registration and metadata', () {
    testWidgets('all view-level commands are registered while mounted and '
        'removed on dispose', (WidgetTester tester) async {
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_host(SemiCodeEditor(controller: controller)));
      await tester.pump();

      for (final String id in <String>[
        ...MonacoViewCommands.allIds,
        ...MonacoQuickAccessCommands.uiActionIds,
      ]) {
        expect(
          controller.isCommandRegistered(id),
          isTrue,
          reason: '$id should be registered while the editor is mounted',
        );
        expect(
          MonacoCommandCatalog.builtIn.metadataFor(id),
          isNotNull,
          reason: '$id must have quick-command metadata',
        );
      }

      await tester.pumpWidget(_host(const SizedBox.shrink()));
      await tester.pump();
      for (final String id in MonacoViewCommands.allIds) {
        expect(
          controller.isCommandRegistered(id),
          isFalse,
          reason: '$id must be removed when the view detaches',
        );
      }
    });

    testWidgets('read-only blocks writable view commands, keeps the rest', (
      WidgetTester tester,
    ) async {
      final RenameService rename = RenameService();
      rename.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _RenameProvider(),
      );
      final MonacoEditorController controller = MonacoEditorController(
        text: 'abc',
        options: MonacoEditorOptions(readOnly: true),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, renameService: rename)),
      );
      await tester.pump();

      expect(controller.executeCommand('editor.action.rename'), isFalse);
      expect(
        controller.executeCommand('editor.action.triggerSuggest'),
        isFalse,
      );
      expect(controller.executeCommand('editor.fold'), isTrue);
      expect(controller.executeCommand('editor.action.gotoLine'), isTrue);
    });
  });

  group('fold/unfold commands', () {
    late MonacoEditorController controller;

    Future<void> mount(
      WidgetTester tester, {
      List<FoldingRegion> regions = const <FoldingRegion>[],
    }) async {
      controller = MonacoEditorController(text: 'a\nb\nc\nd\ne\nf');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(SemiCodeEditor(controller: controller, foldingRegions: regions)),
      );
      await tester.pump();
    }

    const List<FoldingRegion> nested = <FoldingRegion>[
      FoldingRegion(startLine: 1, endLine: 4),
      FoldingRegion(startLine: 2, endLine: 3),
      FoldingRegion(startLine: 5, endLine: 6),
    ];

    testWidgets('fold/unfold/toggleFold collapse and expand the region at the '
        'cursor', (WidgetTester tester) async {
      await mount(tester, regions: nested);
      expect(_rowCount(tester), 6);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      expect(controller.executeCommand('editor.fold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3, reason: 'lines 2..4 hidden by 1..4');

      expect(controller.executeCommand('editor.unfold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);

      expect(controller.executeCommand('editor.toggleFold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3);
      expect(controller.executeCommand('editor.toggleFold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);
    });

    testWidgets('foldAll/unfoldAll and recursive variants', (
      WidgetTester tester,
    ) async {
      await mount(tester, regions: nested);
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      expect(controller.executeCommand('editor.foldAll'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 2, reason: 'only fold heads 1 and 5 remain');

      expect(controller.executeCommand('editor.unfoldAll'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);

      // Recursive fold: target 1..4 plus nested 2..3 collapse together.
      expect(controller.executeCommand('editor.foldRecursively'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3);

      // Unfold only the outer region: nested 2..3 stays collapsed (it hides
      // line 3 but keeps its own head on line 2).
      expect(controller.executeCommand('editor.unfold'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 5, reason: 'line 3 stays hidden by 2..3');

      expect(controller.executeCommand('editor.unfoldRecursively'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);

      expect(controller.executeCommand('editor.toggleFoldRecursively'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 3);
      expect(controller.executeCommand('editor.toggleFoldRecursively'), isTrue);
      await tester.pump();
      expect(_rowCount(tester), 6);
    });

    testWidgets(
      'gotoParentFold/gotoPreviousFold/gotoNextFold move the cursor',
      (WidgetTester tester) async {
        await mount(tester, regions: nested);
        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(2, 1)),
        ]);
        await tester.pump();
        expect(controller.executeCommand('editor.gotoParentFold'), isTrue);
        await tester.pump();
        expect(controller.primarySelection.getPosition(), const Position(1, 1));

        controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 1)),
        ]);
        await tester.pump();
        expect(controller.executeCommand('editor.gotoNextFold'), isTrue);
        await tester.pump();
        expect(controller.primarySelection.getPosition(), const Position(5, 1));

        expect(controller.executeCommand('editor.gotoPreviousFold'), isTrue);
        await tester.pump();
        expect(controller.primarySelection.getPosition(), const Position(1, 1));
      },
    );

    testWidgets('Ctrl+K Ctrl+L toggles the fold through the keymap', (
      WidgetTester tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final FocusNode focus = FocusNode();
      controller = MonacoEditorController(text: 'a\nb\nc\nd\ne\nf');
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            focusNode: focus,
            foldingRegions: nested,
          ),
        ),
      );
      await tester.pump();
      focus.requestFocus();
      await tester.pump();
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();

      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        key: LogicalKeyboardKey.keyK,
      );
      await _sendChord(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
        key: LogicalKeyboardKey.keyL,
      );
      await tester.pump();
      expect(_rowCount(tester), 3);
      debugDefaultTargetPlatformOverride = null;
    });

    test('default keymap resolves fold chords and labels', () {
      KeybindingResolver resolver() => KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final ContextKeyService context = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'foldingEnabled': true,
      });
      EditorKeyChord chord(
        EditorKey key, {
        bool ctrl = false,
        bool shift = false,
      }) => EditorKeyChord(key, ctrl: ctrl, shift: shift);
      expect(
        resolver().resolve(
          chord(EditorKey.bracketLeft, ctrl: true, shift: true),
          context,
        ),
        'editor.fold',
      );
      expect(
        resolver().resolve(
          chord(EditorKey.bracketRight, ctrl: true, shift: true),
          context,
        ),
        'editor.unfold',
      );
      expect(
        resolver().resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.keyL, ctrl: true),
        ], context),
        'editor.toggleFold',
      );
      expect(
        resolver().resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.digit0, ctrl: true),
        ], context),
        'editor.foldAll',
      );
      expect(
        resolver().resolveSequence(<EditorKeyChord>[
          chord(EditorKey.keyK, ctrl: true),
          chord(EditorKey.keyJ, ctrl: true),
        ], context),
        'editor.unfoldAll',
      );
      // `foldingEnabled` gates the keybindings, mirroring the upstream
      // `CONTEXT_FOLDING_ENABLED` precondition.
      final ContextKeyService disabled = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'foldingEnabled': false,
      });
      expect(
        resolver().resolve(
          chord(EditorKey.bracketLeft, ctrl: true, shift: true),
          disabled,
        ),
        isNull,
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.fold',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+Shift+[',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.toggleFold',
          os: MonacoOperatingSystem.linux,
        ),
        'Ctrl+K Ctrl+L',
      );
    });
  });

  group('navigation and overlay commands via executeCommand', () {
    late MonacoEditorController controller;

    Future<void> mount(
      WidgetTester tester, {
      DocumentSymbolService? symbols,
      DefinitionService? definitions,
      ReferenceService? references,
      RenameService? rename,
      HoverService? hover,
      CompletionService? completion,
      String text = 'alpha\nbeta\ngamma',
    }) async {
      controller = MonacoEditorController(text: text);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(
            controller: controller,
            documentSymbolService: symbols,
            definitionService: definitions,
            referenceService: references,
            renameService: rename,
            hoverService: hover,
            completionService: completion,
          ),
        ),
      );
      await tester.pump();
    }

    DocumentSymbolService symbolService() {
      final DocumentSymbolService service = DocumentSymbolService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _SymbolsProvider(),
      );
      return service;
    }

    DefinitionService definitionService() {
      final DefinitionService service = DefinitionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _DefinitionProvider(),
      );
      return service;
    }

    ReferenceService referenceService() {
      final ReferenceService service = ReferenceService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ReferenceProvider(),
      );
      return service;
    }

    DefinitionService singleDefinitionService() {
      final DefinitionService service = DefinitionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _SingleDefinitionProvider(),
      );
      return service;
    }

    ReferenceService singleReferenceService() {
      final ReferenceService service = ReferenceService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _SingleReferenceProvider(),
      );
      return service;
    }

    RenameService renameService() {
      final RenameService service = RenameService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _RenameProvider(),
      );
      return service;
    }

    HoverService hoverService() {
      final HoverService service = HoverService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _HoverProvider(),
      );
      return service;
    }

    CompletionService completionService() {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _CompletionProvider(),
      );
      return service;
    }

    testWidgets('editor.action.quickOutline opens the symbol picker', (
      WidgetTester tester,
    ) async {
      await mount(tester, symbols: symbolService());
      expect(controller.executeCommand('editor.action.quickOutline'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-symbol-picker')),
        findsOneWidget,
      );
    });

    testWidgets('editor.action.revealDefinition opens the definition picker', (
      WidgetTester tester,
    ) async {
      await mount(tester, definitions: definitionService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(
        controller.executeCommand('editor.action.revealDefinition'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-location-picker')),
        findsOneWidget,
      );
      expect(find.text('定义'), findsOneWidget);
    });

    testWidgets('editor.action.goToReferences opens the reference picker', (
      WidgetTester tester,
    ) async {
      await mount(tester, references: referenceService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(controller.executeCommand('editor.action.goToReferences'), isTrue);
      await tester.pump();
      await tester.pump();
      // `referencesController.ts`: `goToReferences` opens the references
      // *peek* (`ReferencePeekWidget`), not the generic location picker.
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );
    });

    testWidgets('peek commands keep the picker open for a single location', (
      WidgetTester tester,
    ) async {
      await mount(tester, definitions: singleDefinitionService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      // Go to definition (no peek) jumps directly for one location.
      expect(controller.executeCommand('editor.action.revealDefinition'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-location-picker')),
        findsNothing,
      );
      expect(controller.primarySelection, Selection(2, 1, 2, 4));

      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(controller.executeCommand('editor.action.peekDefinition'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-location-picker')),
        findsOneWidget,
      );
    });

    testWidgets('peek references command forces the references peek', (
      WidgetTester tester,
    ) async {
      await mount(tester, references: singleReferenceService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(
        controller.executeCommand('editor.action.referenceSearch.trigger'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      // `goToCommands.ts` `PeekReferencesAction` sets `openInPeek: true`, so
      // `_onResult` always calls `_openInPeek` → `ReferencesController
      // .toggleWidget` and the references *peek* opens, even for a single
      // reference. It never falls back to the generic location picker.
      expect(
        find.byKey(const ValueKey<String>('monaco-reference-peek')),
        findsOneWidget,
      );
    });

    testWidgets('editor.action.showContextMenu opens the context menu', (
      WidgetTester tester,
    ) async {
      await mount(tester);
      expect(
        controller.executeCommand('editor.action.showContextMenu'),
        isTrue,
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-context-menu')),
        findsOneWidget,
      );
    });

    testWidgets('editor.action.rename opens the rename input', (
      WidgetTester tester,
    ) async {
      await mount(tester, rename: renameService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await tester.pump();
      expect(controller.executeCommand('editor.action.rename'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-rename-input')),
        findsOneWidget,
      );
    });

    testWidgets('editor.action.gotoLine opens the goto-line bar', (
      WidgetTester tester,
    ) async {
      await mount(tester);
      expect(controller.executeCommand('editor.action.gotoLine'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-goto-line')),
        findsOneWidget,
      );
    });

    testWidgets('find commands open/close the find widget and run searches', (
      WidgetTester tester,
    ) async {
      await mount(tester, text: 'foo bar foo');
      final Finder search = find.byKey(
        const ValueKey<String>('monaco-find-search'),
      );
      final Finder replace = find.byKey(
        const ValueKey<String>('monaco-find-replace'),
      );
      expect(controller.executeCommand('actions.find'), isTrue);
      await tester.pump();
      expect(search, findsOneWidget);
      expect(replace, findsNothing);

      await tester.enterText(search, 'foo');
      await tester.pump();
      expect(controller.primarySelection, Selection(1, 1, 1, 4));
      expect(find.text('1/2'), findsOneWidget);

      // Next/previous matches move the primary selection.
      expect(
        controller.executeCommand('editor.action.nextMatchFindAction'),
        isTrue,
      );
      await tester.pump();
      expect(controller.primarySelection, Selection(1, 9, 1, 12));
      expect(
        controller.executeCommand('editor.action.previousMatchFindAction'),
        isTrue,
      );
      await tester.pump();
      expect(controller.primarySelection, Selection(1, 1, 1, 4));

      // Select all matches creates one selection per occurrence.
      expect(
        controller.executeCommand('editor.action.selectAllMatches'),
        isTrue,
      );
      await tester.pump();
      expect(controller.selections, hasLength(2));

      // Find-and-replace variant opens the replace field too; replacing all
      // rewrites every match.
      expect(
        controller.executeCommand('editor.action.startFindReplaceAction'),
        isTrue,
      );
      await tester.pump();
      expect(replace, findsOneWidget);
      await tester.enterText(replace, 'baz');
      await tester.pump();
      expect(controller.executeCommand('editor.action.replaceAll'), isTrue);
      await tester.pump();
      expect(controller.value, 'baz bar baz');

      expect(controller.executeCommand('closeFindWidget'), isTrue);
      await tester.pump();
      expect(search, findsNothing);
      expect(replace, findsNothing);
    });

    testWidgets('find options commands toggle case, whole word and regex', (
      WidgetTester tester,
    ) async {
      await mount(tester, text: 'Foo foo foobar foo');
      expect(controller.executeCommand('actions.find'), isTrue);
      await tester.pump();
      final Finder search = find.byKey(
        const ValueKey<String>('monaco-find-search'),
      );

      // Case-insensitive by default: "foo" matches Foo, foo, foobar and foo.
      await tester.enterText(search, 'foo');
      await tester.pump();
      expect(find.text('1/4'), findsOneWidget);
      expect(
        controller.executeCommand('toggleFindCaseSensitive'),
        isTrue,
      );
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);

      // Whole word removes "foobar".
      expect(controller.executeCommand('toggleFindWholeWord'), isTrue);
      await tester.pump();
      expect(find.text('1/2'), findsOneWidget);
      expect(controller.executeCommand('toggleFindWholeWord'), isTrue);
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);

      // Regex: literal "f.o" has no match, "f.o" as a pattern matches "foo".
      await tester.enterText(search, 'f.o');
      await tester.pump();
      expect(find.text('无结果'), findsOneWidget);
      expect(controller.executeCommand('toggleFindRegex'), isTrue);
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
    });

    testWidgets('actions.findWithSelection seeds the search from the '
        'selection', (WidgetTester tester) async {
      await mount(tester, text: 'alpha beta alpha');
      controller.setSelections(<Selection>[Selection(1, 1, 1, 6)]);
      await tester.pump();
      expect(
        controller.executeCommand('actions.findWithSelection'),
        isTrue,
      );
      await tester.pump();
      final Finder search = find.byKey(
        const ValueKey<String>('monaco-find-search'),
      );
      expect(search, findsOneWidget);
      expect(
        tester.widget<TextField>(search).controller!.text,
        'alpha',
      );
      // Upstream researches from the find start position (the selection's
      // active column 6), so the next match after it is selected.
      expect(find.text('2/2'), findsOneWidget);
    });

    testWidgets('editor.action.showHover shows hover contents', (
      WidgetTester tester,
    ) async {
      await mount(tester, hover: hoverService());
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 1)),
      ]);
      await tester.pump();
      expect(controller.executeCommand('editor.action.showHover'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-hover')),
        findsOneWidget,
      );
      expect(find.text('hover text'), findsOneWidget);
    });

    testWidgets('editor.action.triggerSuggest shows the suggest widget', (
      WidgetTester tester,
    ) async {
      await mount(tester, completion: completionService(), text: 'alp');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 4)),
      ]);
      await tester.pump();
      expect(controller.executeCommand('editor.action.triggerSuggest'), isTrue);
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-suggest')),
        findsOneWidget,
      );
      expect(find.text('alpha'), findsOneWidget);
    });

    testWidgets('editor.action.quickCommand and quickHelp open the overlays', (
      WidgetTester tester,
    ) async {
      await mount(tester);
      expect(controller.executeCommand('editor.action.quickCommand'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-command')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(controller.executeCommand('editor.action.quickHelp'), isTrue);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-quick-help')),
        findsOneWidget,
      );
    });

    testWidgets('word highlighter commands are reachable from the mounted '
        'editor', (WidgetTester tester) async {
      await mount(tester, text: 'foo bar foo');
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      expect(
        controller.executeCommand('editor.action.wordHighlight.trigger'),
        isTrue,
      );
      await tester.pump();
      await tester.pump();
      expect(controller.hasWordHighlights, isTrue);
      expect(controller.wordHighlights.length, greaterThanOrEqualTo(2));
    });

    testWidgets('editor.action.toggleStickyScroll toggles the option and the '
        'sticky overlay', (WidgetTester tester) async {
      final EditorScrollState scroll = EditorScrollState();
      addTearDown(scroll.dispose);
      controller = MonacoEditorController(
        text: 'root\n  child\n    a\n    b\n    c\n    d\n    e\n  end\nend',
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _host(
          SemiCodeEditor(controller: controller, scrollState: scroll),
          height: 120,
        ),
      );
      await tester.pump();
      scroll.setScrollPosition(top: 100);
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        findsOneWidget,
      );
      expect(controller.options.stickyScroll, isTrue);

      expect(
        controller.executeCommand('editor.action.toggleStickyScroll'),
        isTrue,
      );
      await tester.pump();
      expect(controller.options.stickyScroll, isFalse);
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        findsNothing,
      );

      expect(
        controller.executeCommand('editor.action.toggleStickyScroll'),
        isTrue,
      );
      await tester.pump();
      expect(controller.options.stickyScroll, isTrue);
      expect(
        find.byKey(const ValueKey<String>('monaco-sticky-scroll')),
        findsOneWidget,
      );
    });
  });

  group('keybindings for view actions', () {
    test('navigation chords resolve through the default keymap', () {
      final KeybindingResolver linux = KeybindingResolver(
        defaultMonacoKeybindings(os: MonacoOperatingSystem.linux),
      );
      final ContextKeyService all = ContextKeyService(<String, Object?>{
        'editorTextFocus': true,
        'textInputFocus': true,
        'writable': true,
        'editorHasDocumentSymbolProvider': true,
        'editorHasDefinitionProvider': true,
        'editorHasReferenceProvider': true,
        'editorHasRenameProvider': true,
        'editorHasHoverProvider': true,
        'editorHasCompletionItemProvider': true,
      });
      expect(
        linux.resolve(
          const EditorKeyChord(EditorKey.keyO, ctrl: true, shift: true),
          all,
        ),
        'editor.action.quickOutline',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.f12), all),
        'editor.action.revealDefinition',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.f12, shift: true), all),
        'editor.action.goToReferences',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.f2), all),
        'editor.action.rename',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.keyG, ctrl: true), all),
        'editor.action.gotoLine',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.space, ctrl: true), all),
        'editor.action.triggerSuggest',
      );
      expect(
        linux.resolveSequence(const <EditorKeyChord>[
          EditorKeyChord(EditorKey.keyK, ctrl: true),
          EditorKeyChord(EditorKey.keyI, ctrl: true),
        ], all),
        'editor.action.showHover',
      );
      expect(
        linux.resolve(const EditorKeyChord(EditorKey.f10, shift: true), all),
        'editor.action.showContextMenu',
      );
      expect(
        monacoCommandKeybindingLabel(
          'editor.action.revealDefinition',
          os: MonacoOperatingSystem.linux,
        ),
        'F12',
      );
    });
  });
}
