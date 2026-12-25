// Upstream-derived widget tests for the references-peek host wiring in
// `SemiCodeEditor` (wave150, MON-F-49 residual).
//
// Upstream: VS Code `bfbf12b35b9`
//   * `src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts`:
//       - `SymbolNavigationActionConfig.openInPeek` is passed to
//         `ReferencesController.toggleWidget(range, modelPromise, peekMode)`
//         (`:244`) and becomes `ReferencesController._peekMode` (`:77-89`);
//       - `PeekReferencesAction` (`editor.action.referenceSearch.trigger`,
//         `:707`) and `editor.action.peekLocations` (`:801`) carry
//         `openInPeek: true`; `GoToReferencesAction` (`:672`) and
//         `editor.action.findReferences` (`:853`, `toggleWidget(..., false)`)
//         do not; `editor.action.goToLocations` only peeks for
//         `multiple: 'peek'` / `'gotoAndPeek'` with `openInPeek` false unless
//         its 7th argument says otherwise.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesController.ts`:
//       - `onDidSelectReference(kind: 'goto')`: `_gotoReference(element,
//         pinned: true)` when `_peekMode` (jump and keep the peek, re-anchored
//         via `_widget.show(range)` + `focusOnReferenceTree`), else
//         `openReference(element, false, true)` (close and open pinned);
//       - `revealReference` (`:390-406`): `contextKeys`/`when`
//         `referenceSearchVisible && WorkbenchListFocusContextKey &&
//         !WorkbenchTreeElementCanCollapse && !WorkbenchTreeElementCanExpand`;
//       - `openReference` (`:424-430`): always `openReference(ref, false, true)`
//         (closes the widget) even in peek mode; `openReferenceToSide`: keeps
//         the peek and opens beside.
//   * `src/vs/editor/contrib/gotoSymbol/browser/peek/referencesTree.ts`:
//       - results-tree context keys `listFocus` (composite
//         `listFocus && !inputFocus && !treestickyScrollFocused`),
//         `treeElementCanCollapse` / `treeElementCanExpand` from the focused
//         row.
//
// The wave149 widget (`reference_peek_widget.dart`) exposes `peekMode`,
// `onGotoReference`, `onContextKeysChanged` and `referencePeekContextKeys`;
// this file pins the `SemiCodeEditor` host half: the mode is derived from the
// opening action, Enter/double-click dispatch the mode-appropriate goto, the
// keys are published to the view key context, and the host location hooks are
// called.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/reference_peek_widget.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/navigation.dart';
import 'package:semi_design_flutter/src/monaco/language/references_model.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

const ValueKey<String> _peekKey = ValueKey<String>('monaco-reference-peek');

/// Same-document references: the first reference is at (1,1,1,4), the second
/// at (2,1,2,4) — both in the requesting `file:///a.dart`.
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

/// Two file groups: `file:///a.dart` has two references, `file:///b.dart`
/// one. Flattened rows: `[a.dart, a@(1,1), a@(3,1), b.dart, b@(2,2)]`.
class _MultiFileReferencesProvider implements ReferenceProvider {
  @override
  Future<List<MonacoLocation>?> provideReferences(
    Document model,
    Position position,
    CancellationToken token, {
    required bool includeDeclaration,
  }) async => <MonacoLocation>[
    MonacoLocation(uri: 'file:///a.dart', range: Range(1, 1, 1, 4)),
    MonacoLocation(uri: 'file:///a.dart', range: Range(3, 1, 3, 4)),
    MonacoLocation(uri: 'file:///b.dart', range: Range(2, 2, 2, 6)),
  ];
}

/// Foreign references only (`file:///b.dart`): the peek has no same-document
/// preview model, so a goto goes through the host's `onOpenLocation` hook.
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

({MonacoEditorController controller, ReferenceService service}) _fixture({
  ReferenceProvider? provider,
  Map<String, Object?>? extraOptions,
}) {
  final ReferenceService service = ReferenceService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: provider ?? _SameDocumentReferencesProvider(),
  );
  final MonacoEditorController controller = MonacoEditorController(
    text: 'alpha beta\ngamma alpha\n',
    documentName: 'a.dart',
    options: MonacoEditorOptions(
      fontSize: 14,
      lineHeight: 20,
      extraOptions: extraOptions ?? const <String, Object?>{},
    ),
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

/// Runs an async command and the peek's model/first-frame focus work.
Future<void> _openCommand(
  WidgetTester tester,
  MonacoEditorController controller,
  String id,
) async {
  expect(controller.executeCommand(id), isTrue, reason: id);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

ReferencePeekController _peek(WidgetTester tester) =>
    tester.widget<ReferencePeekOverlay>(find.byType(ReferencePeekOverlay)).controller;

SemiCodeEditorStateOf _state(WidgetTester tester) =>
    tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor));

void main() {
  testWidgets('peekMode is derived from the opening action (openInPeek), not '
      'from the gotoLocation multiple setting', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(
          extraOptions: <String, Object?>{
            'gotoLocation': <String, Object?>{
              'multiple': 'peek',
              'multipleReferences': 'peek',
            },
          },
        );
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // `GoToReferencesAction` (`editor.action.goToReferences`, openInPeek:
    // false) peeks because `gotoLocation.multipleReferences` is `'peek'` with
    // several results, but the controller's `_peekMode` is false.
    await _openCommand(tester, f.controller, 'editor.action.goToReferences');
    expect(_peek(tester).peekMode, isFalse);

    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();
    expect(find.byKey(_peekKey), findsNothing);

    // `PeekReferencesAction` (`editor.action.referenceSearch.trigger`,
    // openInPeek: true): the peek opens with `_peekMode === true`.
    await _openCommand(tester, f.controller, MonacoViewCommands.peekReferences);
    expect(_peek(tester).peekMode, isTrue);

    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();

    // `findReferences` calls `toggleWidget(range, references, false)`: false.
    await _openCommand(tester, f.controller, 'editor.action.findReferences');
    expect(_peek(tester).peekMode, isFalse);
    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();

    // `editor.action.peekLocations` forwards to `goToLocations` with
    // `openInPeek: true`: true. `editor.action.goToLocations` itself has
    // `openInPeek: false`: false, even when `multiple` is `'peek'`.
    await _openCommand(tester, f.controller, 'editor.action.peekLocations');
    expect(_peek(tester).peekMode, isTrue);
    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();

    await _openCommand(tester, f.controller, 'editor.action.goToLocations');
    expect(_peek(tester).peekMode, isFalse);
  });

  testWidgets('peek mode Enter jumps to the reference and keeps the peek open, '
      're-anchored at the target start', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> opened = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocation: opened.add,
    );
    await _openCommand(
      tester,
      f.controller,
      MonacoViewCommands.peekReferences,
    );
    final ReferencePeekController peek = _peek(tester);
    expect(peek.peekMode, isTrue);
    expect(peek.selected!.range, Range(1, 1, 1, 4));

    // `ReferenceWidget.revealReference` -> `kind: 'goto'` ->
    // `_gotoReference(element, pinned: true)`: jump in this editor, keep the
    // peek, `_widget.show(range)` collapses the widget anchor to the start.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(find.byKey(_peekKey), findsOneWidget);
    expect(peek.isOpen, isTrue);
    expect(peek.anchor, Range(1, 1, 1, 1));
    expect(opened, isEmpty);
    // The results tree keeps keyboard focus (`focusOnReferenceTree`).
    expect(_state(tester).referencePeekContextKeysForTest()['listFocus'], isTrue);

    // Moving the focused row to the second reference reveals its preview and
    // anchors the peek at its full range (`onPreviewReference`).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(peek.selected!.range, Range(2, 1, 2, 4));
    expect(peek.anchor, Range(2, 1, 2, 4));

    // Enter again: goto the second reference, still keeping the peek.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(2, 1, 2, 4));
    expect(find.byKey(_peekKey), findsOneWidget);
    expect(peek.anchor, Range(2, 1, 2, 1));
  });

  testWidgets('non-peek mode Enter closes the peek and opens the reference; '
      'openReference closes it even in peek mode', (WidgetTester tester) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);

    // `goToReferences` (openInPeek: false): Enter is `openReference(element,
    // false, true)` — close the peek and open pinned.
    await _openCommand(tester, f.controller, 'editor.action.goToReferences');
    expect(_peek(tester).peekMode, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(find.byKey(_peekKey), findsNothing);

    // Peek mode: Enter keeps the peek, but the `openReference` command is
    // `CommandsRegistry`'s `openReference(ref, false, true)` which starts with
    // `if (!sideBySide) closeWidget()` regardless of `_peekMode`.
    await _openCommand(
      tester,
      f.controller,
      MonacoViewCommands.peekReferences,
    );
    expect(_peek(tester).peekMode, isTrue);
    expect(f.controller.executeCommand('openReference'), isTrue);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(1, 1, 1, 4));
    expect(find.byKey(_peekKey), findsNothing);
  });

  testWidgets('double-click in peek mode is a goto that keeps the peek open', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture();
    addTearDown(f.controller.dispose);
    await _mount(tester, f.controller, f.service);
    await _openCommand(
      tester,
      f.controller,
      MonacoViewCommands.peekReferences,
    );
    final ReferencePeekController peek = _peek(tester);
    final OneReference second = peek.model.references.last;
    final Finder row = find.byKey(
      ValueKey<String>('monaco-reference-peek-ref-${second.id}'),
    );
    await tester.tap(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    expect(f.controller.primarySelection, Selection(2, 1, 2, 4));
    expect(find.byKey(_peekKey), findsOneWidget);
    expect(peek.isOpen, isTrue);
    expect(peek.anchor, Range(2, 1, 2, 1));
  });

  testWidgets('a focused file row disables Enter and publishes '
      'treeElementCanCollapse / treeElementCanExpand with listFocus', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _MultiFileReferencesProvider());
    addTearDown(f.controller.dispose);
    final FocusNode focus = await _mount(tester, f.controller, f.service);
    await _openCommand(tester, f.controller, 'editor.action.goToReferences');
    final ReferencePeekController peek = _peek(tester);
    expect(peek.selected!.range, Range(1, 1, 1, 4));

    // The widget is autofocused; the focused row is the selected reference.
    Map<String, Object?> keys = _state(tester)
        .referencePeekContextKeysForTest();
    expect(keys, <String, Object?>{
      'referenceSearchVisible': true,
      'listFocus': true,
      'treeElementCanCollapse': false,
      'treeElementCanExpand': false,
      'inputFocus': false,
      'treestickyScrollFocused': false,
      'hasSymbols': false,
      'config.editor.stablePeek': false,
    });

    // ArrowUp focuses the expanded `a.dart` file row (collapsible, not
    // collapsed): `treeElementCanCollapse` turns true.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(peek.focusedRow!.isFile, isTrue);
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['referenceSearchVisible'], isTrue);
    expect(keys['listFocus'], isTrue);
    expect(keys['treeElementCanCollapse'], isTrue);
    expect(keys['treeElementCanExpand'], isFalse);

    // `revealReference`'s `when` negates both keys: Enter on a file node does
    // nothing (the tree does not toggle on Enter because
    // `expandOnlyOnTwistieClick` defaults to true) and the peek stays open.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(_peekKey), findsOneWidget);
    expect(f.controller.primarySelection, Selection.collapsed(const Position(1, 1)));

    // ArrowLeft collapses the file row: the two keys flip.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(peek.isCollapsed(peek.model.groups.first), isTrue);
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['treeElementCanCollapse'], isFalse);
    expect(keys['treeElementCanExpand'], isTrue);
    expect(keys['listFocus'], isTrue);

    // ArrowRight expands it again; ArrowDown moves back to a reference row,
    // which clears both tree-element keys.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['treeElementCanCollapse'], isTrue);
    expect(keys['treeElementCanExpand'], isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(peek.focusedRow!.isFile, isFalse);
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['treeElementCanCollapse'], isFalse);
    expect(keys['treeElementCanExpand'], isFalse);

    // Moving focus back to the editor clears the composite `listFocus`
    // (`listFocus && !inputFocus && !treestickyScrollFocused`), while
    // `referenceSearchVisible` stays true.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['listFocus'], isFalse);
    expect(keys['referenceSearchVisible'], isTrue);

    // Closing the peek clears the published keys with it.
    expect(f.controller.executeCommand('closeReferenceSearch'), isTrue);
    await tester.pump();
    keys = _state(tester).referencePeekContextKeysForTest();
    expect(keys['referenceSearchVisible'], isFalse);
    expect(keys['listFocus'], isFalse);
    expect(keys['treeElementCanCollapse'], isFalse);
    expect(keys['treeElementCanExpand'], isFalse);
  });

  testWidgets('peek mode goto of a foreign reference calls the host '
      'onOpenLocation hook, keeps the peek and re-anchors it', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _ForeignReferencesProvider());
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> opened = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocation: opened.add,
    );
    await _openCommand(
      tester,
      f.controller,
      MonacoViewCommands.peekReferences,
    );
    final ReferencePeekController peek = _peek(tester);
    expect(peek.peekMode, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(opened, hasLength(1));
    expect(opened.single.uri, 'file:///b.dart');
    expect(opened.single.range, Range(2, 2, 2, 6));
    expect(find.byKey(_peekKey), findsOneWidget);
    expect(peek.isOpen, isTrue);
    expect(peek.anchor, Range(2, 2, 2, 2));
    // The single-editor port leaves the requesting document untouched when the
    // target lives in another resource (the host opened it).
    expect(f.controller.primarySelection, Selection.collapsed(const Position(1, 1)));
  });

  testWidgets('Ctrl+Enter uses onOpenLocationToSide (falling back to '
      'onOpenLocation) and keeps the peek open in peek mode', (
    WidgetTester tester,
  ) async {
    final ({MonacoEditorController controller, ReferenceService service}) f =
        _fixture(provider: _ForeignReferencesProvider());
    addTearDown(f.controller.dispose);
    final List<MonacoLocation> opened = <MonacoLocation>[];
    final List<MonacoLocation> side = <MonacoLocation>[];
    await _mount(
      tester,
      f.controller,
      f.service,
      onOpenLocation: opened.add,
      onOpenLocationToSide: side.add,
    );
    await _openCommand(
      tester,
      f.controller,
      MonacoViewCommands.peekReferences,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(side, hasLength(1));
    expect(side.single.uri, 'file:///b.dart');
    expect(side.single.range, Range(2, 2, 2, 6));
    expect(opened, isEmpty);
    expect(find.byKey(_peekKey), findsOneWidget);

    // Without `onOpenLocationToSide`, the side-by-side path falls back to the
    // host's `onOpenLocation` hook (same-document references are revealed in
    // place when neither hook is supplied).
    final ({MonacoEditorController controller, ReferenceService service}) g =
        _fixture(provider: _SameDocumentReferencesProvider());
    addTearDown(g.controller.dispose);
    final List<MonacoLocation> fallback = <MonacoLocation>[];
    await _mount(tester, g.controller, g.service, onOpenLocation: fallback.add);
    await _openCommand(
      tester,
      g.controller,
      MonacoViewCommands.peekReferences,
    );
    expect(g.controller.executeCommand('openReferenceToSide'), isTrue);
    await tester.pump();
    expect(fallback, hasLength(1));
    expect(fallback.single.uri, isNull);
    expect(fallback.single.range, Range(1, 1, 1, 4));
    expect(find.byKey(_peekKey), findsOneWidget);
  });
}
