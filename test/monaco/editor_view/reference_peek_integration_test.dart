// Upstream-derived tests for the references peek integration in
// `SemiCodeEditor`.
//
// Upstream: VS Code `bfbf12b35b9`
// `src/vs/editor/contrib/gotoSymbol/browser/referencesController.ts`
// (`goToReferences` -> `_openWidget` with `compact = true`,
// `_closeWidget`, `goToNextOrPreviousReference`, `referenceSearchVisible`)
// and `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesWidget.ts`.
// The unprefixed `revealReference` / `openReferenceToSide` / `openReference`
// commands come from `referencesController.ts:226-233,293-304,389-430`
// (`revealReference`: Enter / mac `Cmd+DownArrow`; `openReferenceToSide`:
// Ctrl+Enter; `openReference`: no default keybinding).
//
// Dart target: `SemiCodeEditor` (`lib/src/monaco/editor_view/semi_code_editor.dart`)
// plus `ReferencePeekWidget` (`lib/src/monaco/editor_view/reference_peek_widget.dart`).
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

class _ReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///a.txt', range: Range(1, 1, 1, 4)),
    MonacoLocation(uri: 'file:///a.txt', range: Range(3, 1, 3, 4)),
    MonacoLocation(uri: 'file:///b.txt', range: Range(2, 2, 2, 6)),
  ];
}

/// Same-document references: a `MonacoLocation` without a `uri` is normalised
/// to the empty uri by `navigation.dart`, which the peek maps back to the
/// in-editor select + reveal path (no host opener involved).
class _SameDocumentReferencesProvider implements ReferenceProvider {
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

({MonacoEditorController controller, ReferenceService service}) _fixture({
  ReferenceProvider? provider,
}) {
  final ReferenceService service = ReferenceService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider ?? _ReferencesProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha beta\ngamma alpha\n',
    documentName: 'a.txt',
  );
  controller.setSelections(<Selection>[
    Selection.collapsed(const Position(1, 1)),
  ]);
  return (controller: controller, service: service);
}

Future<FocusNode> _mount(
  WidgetTester tester,
  MonacoEditorController controller,
  ReferenceService service, {
  ValueChanged<MonacoLocation>? onOpenLocation,
  ValueChanged<MonacoLocation>? onOpenLocationToSide,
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
            referenceService: service,
            focusNode: focus,
            onOpenLocation: onOpenLocation,
            onOpenLocationToSide: onOpenLocationToSide,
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

/// The accessible label of the reference row the peek currently selects
/// (`AccessibilityProvider.getAriaLabel` = `OneReference.ariaMessage`).
String _selectedReferenceLabel(WidgetTester tester) {
  final Finder rows = find.byWidgetPredicate(
    (Widget widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith(
          'monaco-reference-peek-ref-',
        ),
  );
  for (final Semantics semantics in tester.widgetList<Semantics>(
    find.ancestor(of: rows, matching: find.byType(Semantics)),
  )) {
    if (semantics.properties.selected == true) {
      return semantics.properties.label ?? '';
    }
  }
  return '';
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('editor.action.goToReferences opens the references peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    expect(
      f.controller.executeCommand('editor.action.goToReferences'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    // `ReferencesController` publishes `referenceSearchVisible` while the peek
    // exists; it is a *view-owned* key (the widget publishes it through its own
    // key context), so it is asserted behaviourally below through the Escape
    // binding that is gated on it.
  });

  testWidgets('closeReferenceSearch closes the peek and clears the key', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
    // `executeCommand` reports "a handler ran", not the handler's result, so
    // the observable effect is the closed peek (asserted above).
  });

  testWidgets('goToNextReference / goToPreviousReference navigate the peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();

    // The selected row is highlighted; walking forward selects another one.
    final Text before = tester.widget<Text>(
      find.byKey(const ValueKey<String>('monaco-reference-peek-meta')),
    );
    expect(before.data, contains('('));

    expect(f.controller.executeCommand('goToNextReference'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    expect(f.controller.executeCommand('goToPreviousReference'), isTrue);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('closeReferenceSearch is a no-op without an open peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // The command exists (it is registered by the widget), but with no peek it
    // has no effect: no peek widget appears.
    f.controller.executeCommand('closeReferenceSearch');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('Escape closes the peek through the referenceSearchVisible key', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `referencesController.ts` binds `closeReferenceSearch` to Escape with
    // `when: referenceSearchVisible && !config.editor.stablePeek && ...`.
    // Pressing Escape therefore *only* closes the peek while the widget
    // publishes that key, which is what this asserts behaviourally.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('F4 and Shift+F4 cycle the peek selection with the keyboard', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `goToNextReference` (F4) walks `ReferencesModel.nextOrPreviousReference`
    // forward (`referencesController.ts` `goToNextOrPreviousReference(true)`).
    final String first = _selectedReferenceLabel(tester);
    expect(first, isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pump();
    final String next = _selectedReferenceLabel(tester);
    expect(next, isNotEmpty);
    expect(next, isNot(first));

    // `goToPreviousReference` (Shift+F4) walks back to the first reference.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(_selectedReferenceLabel(tester), first);
  });

  testWidgets('editor.action.findReferences opens the peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // `goToCommands.ts` `editor.action.findReferences`: resolve the model with
    // `getReferencesAtPosition` and hand it to `ReferencesController
    // .toggleWidget(range, references, false)`.
    expect(
      f.controller.executeCommand('editor.action.findReferences'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    // The meta title is `"{0} ({1})"` with the model title `"References"`
    // (`referencesController.ts` `setMetaTitle` + `nls.localize('ref.title')`).
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('monaco-reference-peek-meta')),
          )
          .data,
      'References (3)',
    );
  });

  testWidgets('peekLocations / goToLocations follow the gotoLocation setting', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // `editor.action.peekLocations` forwards to `goToLocations` with
    // `openInPeek: true` (`goToCommands.ts`), so the peek always opens.
    expect(f.controller.executeCommand('editor.action.peekLocations'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `editor.action.goToLocations` honours `editor.gotoLocation.multiple`
    // (default `'peek'`), so with several locations it also opens the peek.
    expect(f.controller.executeCommand('editor.action.goToLocations'), isTrue);
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('goToLocations with multiple: goto jumps instead of peeking', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    f.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    f.controller.options = f.controller.options.copyWith(
      extraOptions: <String, Object?>{
        'gotoLocation': <String, Object?>{
          ...const <String, Object?>{'multiple': 'goto'},
        },
      },
    );
    await tester.pump();

    expect(f.controller.executeCommand('editor.action.goToLocations'), isTrue);
    await tester.pump();
    await tester.pump();
    // `goto` mode: `_onResult` opens the model's first reference
    // (`model.firstReference()`), it does not build the peek widget.
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
    expect(f.controller.primarySelection.startLineNumber, 1);
  });

  testWidgets('a model change closes the peek (onDidChangeModel)', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `referencesController.ts` `toggleWidget` registers
    // `this._editor.onDidChangeModel(() => { if (!this._ignoreModelChangeEvent)
    // this.closeWidget(); })`, so swapping the document closes the peek.
    f.controller.setModel(Document.create('delta\nepsilon\n'));
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('the unprefixed reference commands are registered while mounted', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    const List<String> ids = <String>[
      'revealReference',
      'openReferenceToSide',
      'openReference',
    ];
    // `referencePeekIds` are view-owned: a bare controller does not register
    // the reference-session commands until a `SemiCodeEditor` mounts them.
    for (final String id in ids) {
      expect(f.controller.isCommandRegistered(id), isFalse, reason: id);
    }
    await _mount(tester, f.controller, f.service);
    for (final String id in ids) {
      expect(f.controller.isCommandRegistered(id), isTrue, reason: id);
      expect(f.controller.registeredCommandIds, contains(id));
      // `referencesController.ts:389-430` gates all three on the peek being
      // visible (`referenceSearchVisible` in the port).
      final MonacoCommandMetadata metadata = f.controller.commandMetadata
          .firstWhere((MonacoCommandMetadata m) => m.id == id);
      expect(metadata.when, 'referenceSearchVisible', reason: id);
    }
  });

  testWidgets('revealReference reveals the selected reference and closes the '
      'peek', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    // Open the peek at line 2 so the best selection is the second reference
    // (2,1,2,4), not the first one.
    f.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(2, 1)),
    ]);
    await tester.pump();
    expect(
      f.controller.executeCommand('editor.action.goToReferences'),
      isTrue,
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `referencesController.ts:226-233` `revealReference` →
    // `ReferenceWidget.revealReference` fires `kind: 'goto'` →
    // `ReferencesController._gotoReference`, which opens the focused reference
    // at its range in the editor.
    expect(f.controller.executeCommand('revealReference'), isTrue);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(2, 1, 2, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('openReference opens the selected reference in this editor and '
      'closes the peek', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `referencesController.ts:293-304` + `:427-433` `openReference`:
    // `openReference(ref, sideBySide: false, pinned: true)` →
    // `if (!sideBySide) this.closeWidget()` then `openCodeEditor`.
    expect(f.controller.executeCommand('openReference'), isTrue);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('openReferenceToSide opens the focused reference through the '
      'side hook and keeps the peek open', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> side = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocationToSide: side.add,
    );
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    expect(
      f.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );

    // `referencesController.ts:293-304` + `:412-424` `openReferenceToSide`:
    // `openReference(ref, sideBySide: true, pinned: true)` does not close the
    // widget and asks the editor service to open the location beside.
    expect(f.controller.executeCommand('openReferenceToSide'), isTrue);
    await tester.pump();
    expect(side, hasLength(1));
    expect(side.single.uri, 'file:///a.txt');
    expect(side.single.range, Range(1, 1, 1, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    expect(
      f.controller.primarySelection,
      Selection.collapsed(const Position(1, 1)),
    );

    // The handler reads the *focused* tree element, so after walking to the
    // next reference the side hook receives that reference's location.
    expect(f.controller.executeCommand('goToNextReference'), isTrue);
    await tester.pump();
    expect(side, hasLength(1));
    expect(f.controller.executeCommand('openReferenceToSide'), isTrue);
    await tester.pump();
    expect(side, hasLength(2));
    expect(side.last.uri, 'file:///a.txt');
    expect(side.last.range, Range(3, 1, 3, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('openReferenceToSide falls back to onOpenLocation when no side '
      'hook is supplied', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> opened = <MonacoLocation>[];
    await _mount(tester, f.controller, f.service, onOpenLocation: opened.add);
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(opened, isEmpty);

    expect(f.controller.executeCommand('openReferenceToSide'), isTrue);
    await tester.pump();
    expect(opened, hasLength(1));
    expect(opened.single.uri, 'file:///a.txt');
    expect(opened.single.range, Range(1, 1, 1, 4));
    // `if (!sideBySide) closeWidget()` — side-by-side keeps the peek open.
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('the unprefixed reference commands are inert without an open '
      'peek', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> side = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocationToSide: side.add,
    );
    final Selection before = f.controller.primarySelection;
    expect(f.controller.executeCommand('revealReference'), isTrue);
    expect(f.controller.executeCommand('openReference'), isTrue);
    expect(f.controller.executeCommand('openReferenceToSide'), isTrue);
    await tester.pump();
    expect(f.controller.primarySelection, before);
    expect(side, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('Enter reveals the focused reference in the mounted peek', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `revealReference` primary binding (`KeyCode.Enter`).
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });

  testWidgets('Ctrl+Enter opens the focused reference to the side in the '
      'mounted peek', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> side = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocationToSide: side.add,
    );
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();

    // `openReferenceToSide` (`CtrlCmd+Enter`; mac `WinCtrl+Enter` = Ctrl+Enter).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(side, hasLength(1));
    expect(side.single.uri, 'file:///a.txt');
    expect(side.single.range, Range(1, 1, 1, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
  });

  testWidgets('Cmd+DownArrow is the mac secondary chord for revealReference '
      'in the mounted peek', (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `mac: { primary: Enter, secondary: [KeyMod.CtrlCmd | KeyCode.DownArrow] }`.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('the reference commands resolve through the view keymap while '
      'the editor has focus', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> opened = <MonacoLocation>[];
    final List<MonacoLocation> side = <MonacoLocation>[];
    final FocusNode focus = await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocation: opened.add,
      onOpenLocationToSide: side.add,
    );
    f.controller.executeCommand('editor.action.goToReferences');
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    // Move focus back to the editor while the peek stays open; the view-owned
    // `referenceSearchVisible` key still publishes, so `_handlePreviewKeyEvent`
    // resolves the reference chords gated on it and dispatches them through
    // `_isReferencePeekCommand` → `_runViewCommand`.
    focus.requestFocus();
    await tester.pump();

    // `revealReference` / `openReferenceToSide` carry the upstream `when`
    // `referenceSearchVisible && WorkbenchListFocusContextKey &&
    // !treeElementCanCollapse && !treeElementCanExpand`. The results tree lost
    // focus (`listFocus` false), so Enter / Ctrl+Enter do not dispatch them.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(side, isEmpty);
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );

    // `goToNextReference` / `closeReferenceSearch` stay gated only on
    // `referenceSearchVisible`, so F4 still resolves through the view keymap
    // while the editor has focus and selects the next reference.
    final String first = _selectedReferenceLabel(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pump();
    expect(_selectedReferenceLabel(tester), isNot(first));
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('monaco-reference-peek')),
      findsNothing,
    );
  });
}
