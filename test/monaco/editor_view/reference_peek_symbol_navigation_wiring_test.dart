// SemiCodeEditor wiring for the F-25 gotoSymbol residuals (wave154):
// `SymbolNavigationService` / `hasSymbols`, F12 / Escape command routing, the
// `'goto'`-mode `put` sites, editor-change forwarding, the `Loading...`
// placeholder, `editor.stablePeek`, `peekViewLayout` persistence and the
// cross-editor peek migration hand-off.
//
// Upstream reference: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/symbolNavigation.ts`:
//       - `ctxHasSymbols = new RawContextKey('hasSymbols', false)`; `put(anchor)`
//         sets it, `reset()` clears it; only `put` / `revealNext` / `reset`;
//       - `EditorState.onDidChange`: cursor-position / model-content change
//         resets the walk when the active model's uri+position is not covered
//         by one of the model's references;
//       - `_showMessage`: `Symbol {0} of {1}[, {2} for next]`;
//       - `editor.gotoNextSymbolFromResult` (F12, `hasSymbols`) → `revealNext`;
//         `editor.gotoNextSymbolFromResult.cancel` (Escape, `hasSymbols`) →
//         `reset`.
//   * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts:177-199`
//     `SymbolNavigationAction._onResult`: `if (gotoLocation === 'goto')
//     symbolNavService.put(next)` — only the goto branch, after opening the
//     first reference.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`:
//       - `toggleWidget` (`:87-103`): closes the previous widget, sets
//         `referenceSearchVisible` synchronously, shows `Loading...` before the
//         model promise resolves; `modelPromise.then` applies the model and
//         `model.nearestReference(uri, pos)`;
//       - `LayoutData` read/store under `peekViewLayout`;
//       - `editor.stablePeek`: `closeReferenceSearch` keybindings carry
//         `!config.editor.stablePeek`; the widget Escape ignores while on;
//       - `_gotoReference` foreign-editor branch (`:268-286`): clone the model,
//         close the source widget, open/focus the other editor and
//         `other?.toggleWidget(range, modelPromise, _peekMode)`.
//   * `src/vs/editor/common/config/editorConfigurationSchema.ts:89-93`:
//     `editor.stablePeek` default false.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/commands/default_keybindings.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/controller/options_registry.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _peekKey = ValueKey<String>('monaco-reference-peek');
const ValueKey<String> _loadingKey = ValueKey<String>(
  'monaco-reference-peek-loading',
);
const ValueKey<String> _titleKey = ValueKey<String>(
  'monaco-reference-peek-title',
);
const ValueKey<String> _metaKey = ValueKey<String>(
  'monaco-reference-peek-meta',
);
const ValueKey<String> _treeKey = ValueKey<String>(
  'monaco-reference-peek-tree',
);

/// Two same-document references (uri null → normalised to '' by the reference
/// service and to the active document uri in the symbol-navigation model).
class _TwoReferencesProvider implements ReferenceProvider {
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

/// A single same-document reference (`editor.action.findReferences` always
/// peeks, even for one result).
class _SingleReferenceProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[MonacoLocation(range: Range(1, 1, 1, 4))];
}

/// References in a foreign document (`file:///b.dart`), for the cross-editor
/// peek migration hand-off.
class _ForeignReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///b.dart', range: Range(2, 2, 2, 6)),
    MonacoLocation(uri: 'file:///b.dart', range: Range(4, 1, 4, 3)),
  ];
}

/// A provider whose result the test resolves explicitly, to observe the
/// `Loading...` placeholder before the model promise settles.
class _DeferredReferencesProvider implements ReferenceProvider {
  final Completer<List<MonacoLocation>?> completer =
      Completer<List<MonacoLocation>?>();

  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) => completer.future;
}

/// Two same-document declarations for the `'goto'`-mode `put` site.
class _TwoDeclarationsProvider implements DeclarationProvider {
  @override
  Future<List<MonacoLocation>?> provideDeclaration(
    Document model,
    Position position,
    CancellationToken token,
  ) async => <MonacoLocation>[
    MonacoLocation(range: Range(1, 1, 1, 4)),
    MonacoLocation(range: Range(2, 1, 2, 4)),
  ];
}

({MonacoEditorController controller, ReferenceService service})
_referenceFixture({ReferenceProvider? provider, MonacoEditorOptions? options}) {
  final ReferenceService service = ReferenceService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider ?? _TwoReferencesProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha beta\ngamma alpha\n',
    documentName: 'a.dart',
    options: options ?? MonacoEditorOptions(fontSize: 14, lineHeight: 20),
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 1)),
  ]);
  return (controller: controller, service: service);
}

Future<FocusNode> _mount(
  WidgetTester tester, {
  required MonacoEditorController controller,
  ReferenceService? referenceService,
  DeclarationService? declarationService,
  SemiCodeEditorHandle? handle,
  ValueChanged<MonacoLocation>? onOpenLocation,
  OpenPeekInEditor? onOpenPeekInEditor,
  String? Function(String key)? onHistoryLoad,
  void Function(String key, String value)? onHistoryStore,
}) async {
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 700,
          height: 400,
          child: SemiCodeEditor(
            controller: controller,
            referenceService: referenceService,
            declarationService: declarationService,
            handle: handle,
            onOpenLocation: onOpenLocation,
            onOpenPeekInEditor: onOpenPeekInEditor,
            onHistoryLoad: onHistoryLoad,
            onHistoryStore: onHistoryStore,
            focusNode: focus,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return focus;
}

Future<void> _runCommand(
  WidgetTester tester,
  MonacoEditorController controller,
  String id,
) async {
  expect(controller.executeCommand(id), isTrue, reason: id);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

ReferencePeekController _peek(WidgetTester tester) => tester
    .widget<ReferencePeekOverlay>(find.byType(ReferencePeekOverlay))
    .controller;

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

SemiCodeEditorStateOf _stateFor(
  WidgetTester tester,
  MonacoEditorController controller,
) => tester.state<SemiCodeEditorStateOf>(
  find.byWidgetPredicate(
    (Widget widget) =>
        widget is SemiCodeEditor && widget.controller == controller,
  ),
);

({MonacoEditorController controller, ReferenceService service})
_declarationFixture() {
  final DeclarationService declarations = DeclarationService();
  declarations.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _TwoDeclarationsProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha beta\ngamma alpha\n',
    options: MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      extraOptions: const <String, Object?>{
        'gotoLocation': <String, Object?>{'multipleDeclarations': 'goto'},
      },
    ),
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 1)),
  ]);
  return (controller: controller, service: ReferenceService());
}

Future<void> _mountDeclarations(
  WidgetTester tester,
  MonacoEditorController controller,
) async {
  final DeclarationService declarations = DeclarationService();
  declarations.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _TwoDeclarationsProvider(),
  );
  final FocusNode focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 700,
          height: 400,
          child: SemiCodeEditor(
            controller: controller,
            declarationService: declarations,
            focusNode: focus,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
}

EditorKeyChord _chord(
  EditorKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  bool meta = false,
}) => EditorKeyChord(key, ctrl: ctrl, shift: shift, alt: alt, meta: meta);

ContextKeyService _keyContext({
  bool stablePeek = false,
  bool hasSymbols = false,
  bool referenceSearchVisible = true,
}) => ContextKeyService(<String, Object?>{
  'editorTextFocus': true,
  'textInputFocus': true,
  'editorFocus': true,
  'writable': true,
  'referenceSearchVisible': referenceSearchVisible,
  'hasSymbols': hasSymbols,
  'config.editor.stablePeek': stablePeek,
  'editorHasSelection': false,
  'editorHasMultipleSelections': false,
  'messageVisible': false,
  'markersNavigationVisible': false,
  'selectionAnchorSet': false,
  'parameterHintsVisible': false,
  'LinkedEditingInputVisible': false,
});

void main() {
  group('editor.stablePeek option', () {
    test('typed field, optionValue and the registry entry', () {
      expect(MonacoEditorOptions.defaults.stablePeek, isFalse);
      expect(MonacoEditorOptions.defaults.optionValue('stablePeek'), isFalse);
      final MonacoEditorOptions options = MonacoEditorOptions(stablePeek: true);
      expect(options.stablePeek, isTrue);
      expect(options.optionValue('stablePeek'), isTrue);
      expect(options.copyWith(stablePeek: false).stablePeek, isFalse);
      expect(options, options.copyWith(stablePeek: true));
      // `extraOptions` override accepted for hosts configuring schema keys
      // through the generic map.
      expect(
        MonacoEditorOptions(
          extraOptions: const <String, Object?>{'stablePeek': true},
        ).optionValue('stablePeek'),
        isTrue,
      );
      // `editor.stablePeek` is a configuration-schema key, not one of the 180
      // `EditorOption` keys: registered in its own group, reachable through
      // the shared lookup map.
      final MonacoOptionSpec? spec = monacoConfigOptionSpecByKey['stablePeek'];
      expect(spec, isNotNull);
      expect(spec!.type, 'boolean');
      expect(spec.defaultValue, isFalse);
      expect(spec.status, MonacoOptionStatus.implemented);
      expect(spec.note, isNotEmpty);
      expect(monacoOptionSpecByKey['stablePeek'], same(spec));
      expect(monacoOptionSpecs, hasLength(180));
      expect(
        monacoOptionSpecs.any((MonacoOptionSpec s) => s.key == 'stablePeek'),
        isFalse,
      );
    });
  });

  group('hasSymbols context key + F12 / Escape routing', () {
    testWidgets(
      "goto-mode declarations put the first reference and publish hasSymbols; "
      'F12 walks revealNext and Escape resets',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _declarationFixture();
        addTearDown(f.controller.dispose);
        await _mountDeclarations(tester, f.controller);
        final SemiCodeEditorStateOf state = _state(tester);
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.revealDeclaration,
        );

        // `_onResult` goto branch: first reference opened, then
        // `symbolNavService.put(next)` → `ctxHasSymbols.set(true)`.
        expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);
        expect(f.controller.messageController.isVisible, isTrue);
        expect(
          f.controller.messageController.message,
          allOf(startsWith('Symbol 1 of 2'), contains('F12')),
        );

        // `editor.gotoNextSymbolFromResult` (F12, `hasSymbols`) →
        // `revealNext`: cycles to the second reference, collapsing the
        // selection to the start of its range, and re-shows the message.
        await tester.sendKeyEvent(LogicalKeyboardKey.f12);
        await tester.pump();
        expect(
          f.controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);
        expect(
          f.controller.messageController.message,
          startsWith('Symbol 2 of 2'),
        );

        // F12 wraps modulo the reference count.
        await tester.sendKeyEvent(LogicalKeyboardKey.f12);
        await tester.pump();
        expect(
          f.controller.primarySelection,
          Selection.collapsed(const Position(1, 1)),
        );
        expect(
          f.controller.messageController.message,
          startsWith('Symbol 1 of 2'),
        );

        // `editor.gotoNextSymbolFromResult.cancel` (Escape, `hasSymbols`) →
        // `reset`: `ctxHasSymbols.reset()` and the status message closes.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);
        expect(f.controller.messageController.isVisible, isFalse);
      },
    );

    testWidgets(
      'goToLocations with multiple: goto accepts the first reference and then '
      'keeps the model for F12; peek modes never put',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            extraOptions: const <String, Object?>{
              'gotoLocation': <String, Object?>{'multiple': 'goto'},
            },
          ),
        );
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );
        final SemiCodeEditorStateOf state = _state(tester);
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToLocations,
        );

        // `_acceptReferenceLocation(links.first)` selects the full range; the
        // model is then transferred to `SymbolNavigationService.put(first)`.
        expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
        expect(find.byKey(_peekKey), findsNothing);
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.f12);
        await tester.pump();
        expect(
          f.controller.primarySelection,
          Selection.collapsed(const Position(2, 1)),
        );
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);

        // Cancel the goto walk first so the next command starts from
        // `hasSymbols == false`.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);

        // `'peek'` mode opens the references peek and must NOT publish
        // `hasSymbols` (`_onResult`'s put is confined to the goto branch).
        f.controller.options = f.controller.options.copyWith(
          extraOptions: const <String, Object?>{
            'gotoLocation': <String, Object?>{'multiple': 'peek'},
          },
        );
        await tester.pump();
        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToLocations,
        );
        expect(find.byKey(_peekKey), findsOneWidget);
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);
      },
    );

    testWidgets(
      'editor changes forward: a cursor inside a reference keeps hasSymbols, '
      'a cursor outside resets it, and a model change resets it',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _declarationFixture();
        addTearDown(f.controller.dispose);
        await _mountDeclarations(tester, f.controller);
        final SemiCodeEditorStateOf state = _state(tester);

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.revealDeclaration,
        );
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);

        // `EditorState.onDidChange`: position (1,2) is inside the first
        // reference range (1,1)-(1,4) → the walk stays active and the status
        // message survives the selection change.
        f.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);
        expect(f.controller.messageController.isVisible, isTrue);
        expect(
          f.controller.messageController.message,
          startsWith('Symbol 1 of 2'),
        );

        // A content change with the cursor still inside a reference range also
        // keeps the walk (upstream checks uri + position containment).
        f.controller.value = 'alpha beta\ngamma ALPHA\n';
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);

        // Moving the cursor outside every reference range resets.
        f.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(3, 1)),
        ]);
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);
        expect(f.controller.messageController.isVisible, isFalse);

        // A model switch (`onDidChangeModel`) resets the pending walk.
        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.revealDeclaration,
        );
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);
        f.controller.setModel(Document.create('x\ny\n'));
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);
      },
    );

    testWidgets(
      'a foreign goto-mode walk forwards each target to onOpenLocation with '
      'its selection collapsed to the range start',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(
          provider: _ForeignReferencesProvider(),
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            extraOptions: const <String, Object?>{
              'gotoLocation': <String, Object?>{'multiple': 'goto'},
            },
          ),
        );
        addTearDown(f.controller.dispose);
        final List<MonacoLocation> opened = <MonacoLocation>[];
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
          onOpenLocation: opened.add,
        );
        final SemiCodeEditorStateOf state = _state(tester);

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToLocations,
        );
        // First reference: the host opens the foreign document at its range.
        expect(opened, hasLength(1));
        expect(opened.single.uri, 'file:///b.dart');
        expect(opened.single.range, Range(2, 2, 2, 6));
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);

        // F12 (`revealNext`) opens the second foreign reference selecting
        // `Range.collapseToStart(reference.range)`.
        await tester.sendKeyEvent(LogicalKeyboardKey.f12);
        await tester.pump();
        expect(opened, hasLength(2));
        expect(opened.last.uri, 'file:///b.dart');
        expect(opened.last.range, Range(4, 1, 4, 1));
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isTrue);
        expect(
          f.controller.messageController.message,
          startsWith('Symbol 2 of 2'),
        );

        // Returning to the source editor (a selection change whose uri is not
        // one of the foreign references) resets the walk.
        f.controller.setSelections(<Selection>[
          Selection.collapsed(const Position(1, 2)),
        ]);
        await tester.pump();
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);
      },
    );
  });

  group('Loading... placeholder (ReferencesController.toggleWidget)', () {
    testWidgets(
      'findReferences shows Loading... before the provider resolves, then '
      'completes with the model and nearest selection',
      (WidgetTester tester) async {
        final _DeferredReferencesProvider provider =
            _DeferredReferencesProvider();
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(provider: provider);
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );
        final SemiCodeEditorStateOf state = _state(tester);

        expect(
          f.controller.executeCommand('editor.action.findReferences'),
          isTrue,
        );
        await tester.pump();

        // The widget exists synchronously with the Loading... title before
        // `modelPromise` resolves.
        expect(find.byKey(_peekKey), findsOneWidget);
        expect(find.byKey(_loadingKey), findsOneWidget);
        expect(find.byKey(_titleKey), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(_titleKey)).data,
          referencePeekLoadingTitle,
        );
        expect(find.byKey(_treeKey), findsNothing);
        expect(_peek(tester).isLoading, isTrue);
        expect(
          state.referencePeekContextKeysForTest()['referenceSearchVisible'],
          isTrue,
        );
        expect(state.referencePeekContextKeysForTest()['hasSymbols'], isFalse);

        provider.completer.complete(<MonacoLocation>[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        await tester.pump();
        await tester.pump();

        expect(find.byKey(_loadingKey), findsNothing);
        expect(find.byKey(_treeKey), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(_metaKey)).data,
          'References (2)',
        );
        final ReferencePeekController peek = _peek(tester);
        expect(peek.isLoading, isFalse);
        // `model.nearestReference(uri, pos)` for the requesting document at
        // the primary cursor (1,1).
        expect(peek.selected!.range, Range(1, 1, 1, 4));
      },
    );

    testWidgets(
      'Peek References (referenceSearch.trigger) shows Loading... and '
      'completes with peekMode true',
      (WidgetTester tester) async {
        final _DeferredReferencesProvider provider =
            _DeferredReferencesProvider();
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(provider: provider);
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );

        expect(
          f.controller.executeCommand(MonacoViewCommands.peekReferences),
          isTrue,
        );
        await tester.pump();
        expect(find.byKey(_loadingKey), findsOneWidget);
        expect(_peek(tester).isLoading, isTrue);
        expect(_peek(tester).peekMode, isTrue);

        provider.completer.complete(<MonacoLocation>[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_loadingKey), findsNothing);
        expect(_peek(tester).isLoading, isFalse);
        expect(_peek(tester).peekMode, isTrue);
        expect(_peek(tester).selected!.range, Range(1, 1, 1, 4));
      },
    );

    testWidgets(
      'closing while Loading... cancels the request: a late provider answer '
      'does not reopen the peek',
      (WidgetTester tester) async {
        final _DeferredReferencesProvider provider =
            _DeferredReferencesProvider();
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(provider: provider);
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );

        f.controller.executeCommand('editor.action.findReferences');
        await tester.pump();
        expect(find.byKey(_loadingKey), findsOneWidget);

        // Escape runs `closeReferenceSearch` (`referenceSearchVisible &&
        // !config.editor.stablePeek`), closing the loading peek and bumping
        // the request id.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
        expect(find.byKey(_loadingKey), findsNothing);

        provider.completer.complete(<MonacoLocation>[
          MonacoLocation(range: Range(1, 1, 1, 4)),
          MonacoLocation(range: Range(2, 1, 2, 4)),
        ]);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
        expect(find.byKey(_loadingKey), findsNothing);
      },
    );

    testWidgets(
      'an empty provider result drops Loading... and shows the no-references '
      'message instead of a stale peek',
      (WidgetTester tester) async {
        final _DeferredReferencesProvider provider =
            _DeferredReferencesProvider();
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(provider: provider);
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );

        f.controller.executeCommand('editor.action.findReferences');
        await tester.pump();
        expect(find.byKey(_loadingKey), findsOneWidget);

        provider.completer.complete(<MonacoLocation>[]);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
        expect(find.byKey(_loadingKey), findsNothing);
        expect(f.controller.messageController.isVisible, isTrue);
        expect(
          f.controller.messageController.message,
          'No references found for \'alpha\'',
        );
      },
    );

    testWidgets('findReferences always peeks, even for a single reference', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, ReferenceService service}) f =
          _referenceFixture(provider: _SingleReferenceProvider());
      addTearDown(f.controller.dispose);
      await _mount(
        tester,
        controller: f.controller,
        referenceService: f.service,
      );

      await _runCommand(tester, f.controller, 'editor.action.findReferences');
      // `editor.action.findReferences` calls `toggleWidget(..., false)`
      // directly (`goToCommands.ts:853`), so one reference still peeks.
      expect(find.byKey(_peekKey), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(_metaKey)).data, 'References (1)');
    });
  });

  group('editor.stablePeek', () {
    test('closeReferenceSearch Escape bindings carry '
        '!config.editor.stablePeek', () {
      for (final MonacoOperatingSystem os in MonacoOperatingSystem.values) {
        final KeybindingResolver resolver = KeybindingResolver(
          defaultMonacoKeybindings(os: os),
        );
        expect(
          resolver.resolve(_chord(EditorKey.escape), _keyContext()),
          MonacoViewCommands.closeReferenceSearch,
          reason: os.name,
        );
        expect(
          resolver.resolve(
            _chord(EditorKey.escape, shift: true),
            _keyContext(),
          ),
          MonacoViewCommands.closeReferenceSearch,
          reason: os.name,
        );
        // `when: referenceSearchVisible && !config.editor.stablePeek`.
        expect(
          resolver.resolve(
            _chord(EditorKey.escape),
            _keyContext(stablePeek: true),
          ),
          isNot(MonacoViewCommands.closeReferenceSearch),
          reason: os.name,
        );
        expect(
          resolver.resolve(
            _chord(EditorKey.escape, shift: true),
            _keyContext(stablePeek: true),
          ),
          isNot(MonacoViewCommands.closeReferenceSearch),
          reason: os.name,
        );
      }
    });

    testWidgets(
      'with stablePeek on, config.editor.stablePeek is published and Escape '
      'leaves the peek open; turning it off lets Escape close',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            stablePeek: true,
          ),
        );
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
        );
        final SemiCodeEditorStateOf state = _state(tester);

        expect(
          state.referencePeekContextKeysForTest()['config.editor.stablePeek'],
          isTrue,
        );
        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToReferences,
        );
        expect(find.byKey(_peekKey), findsOneWidget);
        expect(_peek(tester).isOpen, isTrue);

        // Widget Escape ignores while `stablePeek`; the keybinding is gated on
        // `!config.editor.stablePeek`; the host command route keeps the peek.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_peekKey), findsOneWidget);
        expect(_peek(tester).isOpen, isTrue);
        expect(
          state.referencePeekContextKeysForTest()['referenceSearchVisible'],
          isTrue,
        );
        expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
        await tester.pump();
        expect(find.byKey(_peekKey), findsOneWidget);

        // `editor.schema` change: typed option flipped back to the default.
        f.controller.options = f.controller.options.copyWith(stablePeek: false);
        await tester.pump();
        expect(
          state.referencePeekContextKeysForTest()['config.editor.stablePeek'],
          isFalse,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
      },
    );
  });

  group('LayoutData persistence (peekViewLayout)', () {
    testWidgets(
      'open reads peekViewLayout through the history storage seam and close '
      'persists the controller layout before dropping it',
      (WidgetTester tester) async {
        final Map<String, String> storage = <String, String>{
          referencePeekLayoutStorageKey: '{"ratio":0.42,"heightInLines":9}',
        };
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture();
        addTearDown(f.controller.dispose);
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
          onHistoryLoad: (String key) => storage[key],
          onHistoryStore: (String key, String value) => storage[key] = value,
        );

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToReferences,
        );
        final ReferencePeekController peek = _peek(tester);
        expect(
          peek.layoutData,
          ReferencePeekLayoutData(ratio: 0.42, heightInLines: 9),
        );

        // `_splitView.onDidSashChange` / `ZoneWidget` height sash update the
        // controller's layout.
        peek.layoutData.ratio = 0.55;
        peek.layoutData.heightInLines = 12;

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
        expect(storage.containsKey(referencePeekLayoutStorageKey), isTrue);
        expect(
          referencePeekLayoutDataFromStorage(
            storage[referencePeekLayoutStorageKey],
          ),
          ReferencePeekLayoutData(ratio: 0.55, heightInLines: 12),
        );

        // The stored layout is read back on the next open.
        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.goToReferences,
        );
        expect(
          _peek(tester).layoutData,
          ReferencePeekLayoutData(ratio: 0.55, heightInLines: 12),
        );

        // A model switch closes the peek through `_closeReferencesPeek` and
        // persists the updated layout as well (`onDidChangeModel`).
        _peek(tester).layoutData.ratio = 0.6;
        f.controller.setModel(Document.create('delta\nepsilon\n'));
        await tester.pump();
        expect(find.byKey(_peekKey), findsNothing);
        expect(
          referencePeekLayoutDataFromStorage(
            storage[referencePeekLayoutStorageKey],
          ),
          ReferencePeekLayoutData(ratio: 0.6, heightInLines: 12),
        );
      },
    );
  });

  group('cross-editor peek migration (_gotoReference foreign editor)', () {
    testWidgets(
      'peek-mode goto of a foreign reference closes the source peek, calls '
      'onOpenLocation and hands the clone to the target editor via '
      'onOpenPeekInEditor / SemiCodeEditorHandle.openReferencePeekMigration',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(
          provider: _ForeignReferencesProvider(),
          options: MonacoEditorOptions(
            fontSize: 14,
            lineHeight: 20,
            extraOptions: const <String, Object?>{
              'gotoLocation': <String, Object?>{'multipleReferences': 'peek'},
            },
          ),
        );
        final MonacoEditorController target = MonacoEditorController(
          text: 'x alpha y\nalpha z\n',
          documentName: 'b.dart',
          options: MonacoEditorOptions(fontSize: 14, lineHeight: 20),
        );
        addTearDown(f.controller.dispose);
        addTearDown(target.dispose);
        final FocusNode targetFocus = FocusNode();
        addTearDown(targetFocus.dispose);
        final SemiCodeEditorHandle sourceHandle = SemiCodeEditorHandle();
        final SemiCodeEditorHandle targetHandle = SemiCodeEditorHandle();
        addTearDown(sourceHandle.dispose);
        addTearDown(targetHandle.dispose);

        final List<MonacoLocation> opened = <MonacoLocation>[];
        ReferencePeekMigration? handed;
        ReferencePeekLayoutData? handedLayout;

        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: Column(
                children: <Widget>[
                  SizedBox(
                    width: 700,
                    height: 280,
                    child: SemiCodeEditor(
                      controller: f.controller,
                      referenceService: f.service,
                      handle: sourceHandle,
                      focusNode: FocusNode(),
                      onHistoryLoad: (String key) =>
                          key == referencePeekLayoutStorageKey
                          ? '{"ratio":0.45,"heightInLines":10}'
                          : null,
                      onOpenLocation: (MonacoLocation location) {
                        opened.add(location);
                        target.setSelections(<Selection>[
                          Selection.collapsed(
                            Position(
                              location.range.startLineNumber,
                              location.range.startColumn,
                            ),
                          ),
                        ]);
                        targetFocus.requestFocus();
                      },
                      onOpenPeekInEditor:
                          (
                            MonacoLocation location,
                            ReferencePeekMigration migration,
                            ReferencePeekLayoutData layoutData,
                          ) {
                            handed = migration;
                            handedLayout = layoutData;
                            return targetHandle.openReferencePeekMigration(
                              migration,
                              layoutData: layoutData,
                            );
                          },
                    ),
                  ),
                  SizedBox(
                    width: 700,
                    height: 280,
                    child: SemiCodeEditor(
                      controller: target,
                      handle: targetHandle,
                      focusNode: targetFocus,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.peekReferences,
        );
        expect(find.byType(ReferencePeekOverlay), findsOneWidget);
        expect(_peek(tester).peekMode, isTrue);

        // Enter in peek mode → `_gotoReferenceKeepingPeek` → foreign branch.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        await tester.pump();
        await tester.pump();

        // The host opened the target at the collapsed start; the clone was
        // handed over with the same peekMode and the persisted layout.
        expect(opened, hasLength(1));
        expect(opened.single.uri, 'file:///b.dart');
        expect(opened.single.range, Range(2, 2, 2, 6));
        expect(handed, isNotNull);
        expect(handed!.peekMode, isTrue);
        expect(handed!.anchor, Range(2, 2, 2, 2));
        expect(
          handedLayout,
          ReferencePeekLayoutData(ratio: 0.45, heightInLines: 10),
        );

        // Only the target editor shows a peek now.
        final ReferencePeekController peek = _peek(tester);
        expect(peek.isOpen, isTrue);
        expect(peek.isLoading, isFalse);
        expect(peek.peekMode, isTrue);
        expect(peek.anchor, Range(2, 2, 2, 2));
        expect(peek.model.references.length, 2);
        expect(peek.model.title, 'References');
        expect(
          peek.layoutData,
          ReferencePeekLayoutData(ratio: 0.45, heightInLines: 10),
        );
        // Target editor's `nearestReference(uri, pos)` for its own document at
        // the migrated anchor start.
        expect(peek.selected!.uri, 'file:///b.dart');
        expect(peek.selected!.range, Range(2, 2, 2, 6));

        final SemiCodeEditorStateOf sourceState = _stateFor(
          tester,
          f.controller,
        );
        final SemiCodeEditorStateOf targetState = _stateFor(tester, target);
        expect(
          sourceState
              .referencePeekContextKeysForTest()['referenceSearchVisible'],
          isFalse,
        );
        expect(
          targetState
              .referencePeekContextKeysForTest()['referenceSearchVisible'],
          isTrue,
        );
      },
    );

    testWidgets(
      'without onOpenPeekInEditor the single-editor fallback is kept: the '
      'source peek stays open and re-anchors at the target start',
      (WidgetTester tester) async {
        final ({MonacoEditorController controller, ReferenceService service})
        f = _referenceFixture(provider: _ForeignReferencesProvider());
        addTearDown(f.controller.dispose);
        final List<MonacoLocation> opened = <MonacoLocation>[];
        await _mount(
          tester,
          controller: f.controller,
          referenceService: f.service,
          onOpenLocation: opened.add,
        );
        await _runCommand(
          tester,
          f.controller,
          MonacoViewCommands.peekReferences,
        );
        final ReferencePeekController peek = _peek(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(opened, hasLength(1));
        expect(opened.single.uri, 'file:///b.dart');
        expect(find.byKey(_peekKey), findsOneWidget);
        expect(peek.isOpen, isTrue);
        expect(peek.anchor, Range(2, 2, 2, 2));
      },
    );

    testWidgets('a host declining the migration releases the cloned model', (
      WidgetTester tester,
    ) async {
      final ({MonacoEditorController controller, ReferenceService service}) f =
          _referenceFixture(provider: _ForeignReferencesProvider());
      addTearDown(f.controller.dispose);
      ReferencePeekMigration? handed;
      await _mount(
        tester,
        controller: f.controller,
        referenceService: f.service,
        onOpenLocation: (MonacoLocation _) {},
        onOpenPeekInEditor:
            (
              MonacoLocation _,
              ReferencePeekMigration migration,
              ReferencePeekLayoutData _,
            ) {
              handed = migration;
              return false;
            },
      );
      await _runCommand(
        tester,
        f.controller,
        MonacoViewCommands.peekReferences,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // The source widget was closed (`closeWidget()` upstream) and the
      // declined clone is disposed, not left attached anywhere.
      expect(find.byKey(_peekKey), findsNothing);
      expect(handed, isNotNull);
      expect(handed!.model.references, isEmpty);
    });
  });
}
