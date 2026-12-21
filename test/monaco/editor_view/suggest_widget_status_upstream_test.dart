// Upstream-derived tests for `SuggestWidgetStatus`
// (`src/vs/editor/contrib/suggest/browser/suggestWidgetStatus.ts`), the action
// bar rendered as the last row of `SuggestWidget`.
//
// Every expectation is taken from the upstream VS Code sources at `bfbf12b35b9`:
//  * `suggestWidgetStatus.ts`: the status bar is a `.suggest-status-bar`
//    holding a *left* and a *right* `ActionBar`, both fed by
//    `suggestWidgetStatusbarMenu`, with a `TextOnlyMenuEntryActionViewItem`
//    (i.e. `"{label} ({keybinding})"` when the action resolves a keybinding,
//    the bare label otherwise);
//  * `suggest.ts` `Context`: `HasFocusedSuggestion` =
//    `suggestWidgetHasFocusedSuggestion`, `DetailsVisible` =
//    `suggestWidgetDetailsVisible`, `HasInsertAndReplaceRange`,
//    `InsertMode`, `CanResolve`;
//  * `suggestController.ts` menu contributions:
//      - left order 0: "Select" (`!HasFocusedSuggestion`);
//      - left order 1: "Insert" / "Replace" from `acceptSelectedSuggestion`
//        (`HasFocusedSuggestion` and `!HasInsertAndReplaceRange`, or
//        `HasInsertAndReplaceRange` + `InsertMode == insert` / `replace`);
//      - left order 2: the opposite verb from
//        `acceptAlternativeSelectedSuggestion` (`HasFocusedSuggestion` +
//        `HasInsertAndReplaceRange` + the opposite `InsertMode`);
//      - right order 1: `toggleSuggestionDetails` `when DetailsVisible &&
//        CanResolve` = "Show Less", `when !DetailsVisible && CanResolve` =
//        "Show More";
//    and `toggleSuggestionDetails`'s precondition
//    `SuggestContext.Visible && SuggestContext.HasFocusedSuggestion`;
//  * `suggestWidget.ts` `_onListFocus` (`CanResolve` is only set while an item
//    is focused), `toggleDetails` (only expands when
//    `canExpandCompletionItem`), `_isDetailsVisible` (a sticky user
//    preference) and `getLayoutInfo` `statusBarHeight`.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      // Wide enough for the 420px suggest panel plus its 220px details pane
      // (`suggestWidget.ts` `defaultSize` 430, `fitWidthToDetails` layout).
      child: SizedBox(width: 760, height: 240, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder get _statusBar =>
    find.byKey(const ValueKey<String>('monaco-suggest-status-bar'));

Finder get _details =>
    find.byKey(const ValueKey<String>('monaco-suggest-details'));

Finder _leftAction(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-status-left-$index'));

Finder get _rightAction =>
    find.byKey(const ValueKey<String>('monaco-suggest-status-right-0'));

Finder _textIn(Finder parent, String text) =>
    find.descendant(of: parent, matching: find.text(text));

class _ItemsProvider implements CompletionProvider {
  _ItemsProvider(this.items);
  final List<CompletionItem> items;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

Future<MonacoEditorController> _mount(
  WidgetTester tester, {
  required CompletionService service,
  String text = '',
  String languageId = 'plaintext',
  MonacoEditorOptions? options,
}) async {
  // `readOnly` is an editor option, so it travels through `options`.
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    languageId: languageId,
    options: (options ?? MonacoEditorOptions()).copyWith(
      readOnly: options?.readOnly ?? false,
    ),
  );
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation, so
/// `selectionMode` never suppresses the focused row.
Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

MonacoEditorOptions _withStatusBar({
  MonacoSuggestInsertMode insertMode = MonacoSuggestInsertMode.insert,
  MonacoSuggestSelectionMode selectionMode = MonacoSuggestSelectionMode.always,
  bool readOnly = false,
}) => MonacoEditorOptions(
  readOnly: readOnly,
  wordBasedSuggestions: MonacoWordBasedSuggestions.off,
  suggest: MonacoSuggestOptions(
    showStatusBar: true,
    selectionMode: selectionMode,
    insertMode: insertMode,
  ),
);

void main() {
  // ---------------------------------------------------------------- layout --
  // `suggestWidgetStatus.ts` `SuggestWidgetStatus`: the row holds both action
  // bars; `suggestWidget.ts` `getLayoutInfo` reserves one item height for it.
  testWidgets('status bar renders as an action bar inside the widget', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_statusBar, findsOneWidget);
    expect(find.descendant(of: _suggestWidget, matching: _statusBar),
        findsOneWidget);
    // Left action bar (single range, focused): exactly one "Insert".
    expect(_leftAction(0), findsOneWidget);
    expect(_textIn(_leftAction(0), 'Insert'), findsOneWidget);
    expect(_leftAction(1), findsNothing);
    // Right action bar.
    expect(_rightAction, findsOneWidget);
  });

  // ----------------------------------------------------- condition matrix --
  group('suggestWidgetStatusbarMenu condition matrix', () {
    // `!HasFocusedSuggestion` (order 0): "Select".
    testWidgets('Select when no suggestion is focused', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          const CompletionItem(label: 'alpha', insertText: 'alpha'),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'a',
        options: _withStatusBar(
          selectionMode: MonacoSuggestSelectionMode.never,
        ),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'aa',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange.empty,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(_statusBar, findsOneWidget);
      expect(_textIn(_leftAction(0), 'Select'), findsOneWidget);
      expect(_textIn(_statusBar, 'Insert'), findsNothing);
      // `CanResolve` is a `widget.onDidFocus` key, so it is unset without a
      // focused item and neither "Show More" nor "Show Less" is contributed.
      expect(_rightAction, findsNothing);
    });

    // `HasFocusedSuggestion && !HasInsertAndReplaceRange` (order 1): "Insert".
    testWidgets('Insert for a single-range item', (WidgetTester tester) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          const CompletionItem(
            label: 'alpha',
            insertText: 'alpha',
            detail: 'local variable',
          ),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'a',
        options: _withStatusBar(
          insertMode: MonacoSuggestInsertMode.replace,
        ),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_textIn(_leftAction(0), 'Insert'), findsOneWidget);
      expect(_leftAction(1), findsNothing);
    });

    // `HasFocusedSuggestion && HasInsertAndReplaceRange && InsertMode.insert`:
    // "Insert" (order 1) + "Replace" (order 2).
    testWidgets('Insert then Replace with a split range in insert mode', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          CompletionItem(
            label: 'foobar',
            insertText: 'foobar',
            range: Range(1, 1, 1, 4),
            insertRange: Range(1, 1, 1, 2),
          ),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'foo',
        options: _withStatusBar(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_textIn(_leftAction(0), 'Insert'), findsOneWidget);
      expect(_textIn(_leftAction(1), 'Replace'), findsOneWidget);
    });

    // `HasFocusedSuggestion && HasInsertAndReplaceRange && InsertMode.replace`:
    // "Replace" (order 1) + "Insert" (order 2).
    testWidgets('Replace then Insert with a split range in replace mode', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          CompletionItem(
            label: 'foobar',
            insertText: 'foobar',
            range: Range(1, 1, 1, 4),
            insertRange: Range(1, 1, 1, 2),
          ),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'foo',
        options: _withStatusBar(
          insertMode: MonacoSuggestInsertMode.replace,
        ),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_textIn(_leftAction(0), 'Replace'), findsOneWidget);
      expect(_textIn(_leftAction(1), 'Insert'), findsOneWidget);
    });

    // `CanResolve` false (`suggestController.ts:212`:
    // `Boolean(item.provider.resolveCompletionItem) ||
    // Boolean(item.completion.documentation) ||
    // item.completion.detail !== item.completion.label`): only when the detail
    // echoes the label, there is no documentation and the provider declares no
    // resolver (the test provider does not), neither "Show More" nor "Show
    // Less" is contributed. A *missing* detail is `undefined !== label`, i.e.
    // true. The resolver-capability case lives in
    // `suggest_resolve_upstream_test.dart`.
    testWidgets('no details toggle when the item cannot resolve', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          const CompletionItem(
            label: 'alpha',
            insertText: 'alpha',
            detail: 'alpha',
          ),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'a',
        options: _withStatusBar(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_statusBar, findsOneWidget);
      expect(_textIn(_statusBar, 'Insert'), findsOneWidget);
      expect(_rightAction, findsNothing);
      expect(_textIn(_statusBar, 'Show More'), findsNothing);
      expect(_textIn(_statusBar, 'Show Less'), findsNothing);
      // `toggleDetails` cannot expand an item without payload either.
      expect(
        controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails),
        isTrue,
      );
      await tester.pump();
      expect(_details, findsNothing);
    });

    // `CanResolve` true for a detail-less item: `undefined !== label`
    // (`suggestController.ts:212`). The status bar offers "Show More" even
    // though `canExpandCompletionItem` (`suggestWidgetDetails.ts:23-25`)
    // rejects the item and `toggleDetails` therefore opens nothing.
    testWidgets('Show More when detail is missing (detail !== label)', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          const CompletionItem(label: 'alpha', insertText: 'alpha'),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'a',
        options: _withStatusBar(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_rightAction, findsOneWidget);
      expect(_textIn(_rightAction, 'Show More'), findsOneWidget);
      expect(
        controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails),
        isTrue,
      );
      await tester.pump();
      expect(_details, findsNothing);
    });

    // `CanResolve && !DetailsVisible`: "Show More" only.
    testWidgets('Show More for a resolveable item with details hidden', (
      WidgetTester tester,
    ) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(<CompletionItem>[
          const CompletionItem(
            label: 'alpha',
            insertText: 'alpha',
            documentation: 'The alpha value.',
          ),
        ]),
      );
      final MonacoEditorController controller = await _mount(
        tester,
        service: service,
        text: 'a',
        options: _withStatusBar(),
      );
      controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _triggerSuggest(tester);
      expect(_textIn(_rightAction, 'Show More'), findsOneWidget);
      expect(_textIn(_statusBar, 'Show Less'), findsNothing);
      // `_isDetailsVisible()` starts false (`expandSuggestionDocs` default).
      expect(_details, findsNothing);
    });
  });

  // ------------------------------------------------------ details toggle --
  // `suggestController.ts` `toggleSuggestionDetails` (right, order 1) and
  // `SuggestWidget.toggleDetails`.
  testWidgets('tapping Show More toggles the details pane and the title', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          documentation: 'The alpha value.',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_details, findsNothing);
    await tester.tap(_rightAction);
    await tester.pump();
    expect(_details, findsOneWidget);
    expect(_textIn(_rightAction, 'Show Less'), findsOneWidget);
    // Toggling back hides it again (`toggleDetails` always reverses).
    await tester.tap(_rightAction);
    await tester.pump();
    expect(_details, findsNothing);
    expect(_textIn(_rightAction, 'Show More'), findsOneWidget);
  });

  // The command and the button share one behaviour: both flip the same state.
  testWidgets('toggleSuggestionDetails command shares the button behaviour', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(
      controller.isCommandRegistered(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    expect(
      controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails),
      isTrue,
    );
    await tester.pump();
    expect(_details, findsOneWidget);
    expect(_textIn(_rightAction, 'Show Less'), findsOneWidget);
    // The button continues from the command's state.
    await tester.tap(_rightAction);
    await tester.pump();
    expect(_details, findsNothing);
  });

  // `toggleSuggestionDetails` precondition (`SuggestContext.Visible &&
  // SuggestContext.HasFocusedSuggestion`): without a suggest list the command
  // must not create a details pane.
  testWidgets('toggleSuggestionDetails cannot open details without a list', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    controller.executeCommand(MonacoViewCommands.toggleSuggestionDetails);
    await tester.pump();
    expect(_details, findsNothing);
    expect(_suggestWidget, findsNothing);
  });

  // `_isDetailsVisible` is the sticky `expandSuggestionDocs` preference
  // (`StorageScope.PROFILE`): the next suggest session keeps the pane open.
  testWidgets('details visibility persists across suggest sessions', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          documentation: 'The alpha value.',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    await tester.tap(_rightAction);
    await tester.pump();
    expect(_details, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(_details, findsOneWidget);
    expect(_textIn(_rightAction, 'Show Less'), findsOneWidget);
  });

  // ------------------------------------------------------------------ a11y --
  // `TextOnlyMenuEntryActionViewItem.updateLabel`: `"{0} ({1})"` when the
  // action resolves a keybinding, the bare label otherwise. The port registers
  // no default chord for `toggleSuggestionDetails` (see the catalog comment),
  // so the row shows the plain upstream titles and each entry exposes its
  // title as the button's semantics label.
  testWidgets('action entries carry the upstream titles as semantics', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_textIn(_statusBar, 'Insert'), findsOneWidget);
    expect(_textIn(_statusBar, 'Show More'), findsOneWidget);
    // No "Label (Chord)" form appears anywhere in the row.
    bool hasParenLabel = false;
    for (final Text text in tester.widgetList<Text>(
      find.descendant(of: _statusBar, matching: find.byType(Text)),
    )) {
      final String? data = text.data;
      if (data != null && data.contains('(') && data.contains(')')) {
        hasParenLabel = true;
      }
    }
    expect(hasParenLabel, isFalse);
    // Every action carries its upstream title as its semantics label.
    expect(
      tester.getSemantics(_rightAction),
      containsSemantics(
        label: 'Show More',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
  });

  // ------------------------------------------------------------- read-only --
  // The status bar action only reads the widget's own UI state, so its command
  // stays registered on a read-only model (`toggleSuggestionDetails` has no
  // `writable` precondition upstream), unlike `triggerSuggest`.
  testWidgets('read-only editor keeps the details toggle available', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          documentation: 'The alpha value.',
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _withStatusBar(readOnly: true),
    );
    expect(controller.options.readOnly, isTrue);
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    // A read-only model never opens the list itself (`triggerSuggest` is a
    // writable action and typing is rejected), so the status bar cannot be
    // reached through the typing path; the read-only-safe precondition is
    // therefore pinned on the command registration instead.
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsNothing);
    expect(_statusBar, findsNothing);
    expect(
      controller.isCommandRegistered(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    expect(
      controller.commandMetadata
          .firstWhere(
            (MonacoCommandMetadata metadata) =>
                metadata.id == MonacoViewCommands.toggleSuggestionDetails,
          )
          .when,
      'suggestWidgetVisible && suggestWidgetHasFocusedSuggestion',
    );
    // The registration survives read-only because
    // `_viewCommandAllowsReadOnly` treats it as a non-editing command, while
    // `triggerSuggest` (which needs `writable`) is still blocked.
    expect(
      controller.executeCommand(MonacoViewCommands.triggerSuggest),
      isFalse,
    );
    expect(_details, findsNothing);
    expect(controller.value, 'a');
  });

  // --------------------------------------------------------- non-widget --
  // Catalog metadata: upstream id, title and availability condition.
  test('toggleSuggestionDetails catalog entry matches upstream', () {
    expect(
      MonacoViewCommands.toggleSuggestionDetails,
      'editor.action.toggleSuggestionDetails',
    );
    expect(
      MonacoViewCommands.allIds,
      contains(MonacoViewCommands.toggleSuggestionDetails),
    );
    final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
        .metadataFor(MonacoViewCommands.toggleSuggestionDetails);
    expect(metadata, isNotNull);
    expect(
      metadata!.when,
      'suggestWidgetVisible && suggestWidgetHasFocusedSuggestion',
    );
    expect(
      metadata.aliases,
      containsAll(<String>['Toggle Suggestion Details', 'Show More', 'Show Less']),
    );
  });
}
