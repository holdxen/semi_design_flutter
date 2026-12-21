// Upstream-derived tests for the six `SuggestContext` keys published by
// `_buildKeyContext` in wave 113:
//   `suggestWidgetDetailsVisible`, `suggestWidgetDetailsFocused`,
//   `suggestionMakesTextEdit`, `suggestionHasInsertAndReplaceRange`,
//   `suggestionInsertMode`, `suggestionCanResolve`.
//
// Upstream reference (VS Code `bfbf12b35b9`, 1.148.0):
//   * `contrib/suggest/browser/suggest.ts:33-42` `Context` (the raw keys and
//     their `RawContextKey` defaults):
//       - `suggestWidgetDetailsVisible` (`DetailsVisible`, default `false`);
//       - `suggestWidgetDetailsFocused` (`DetailsFocused`, default `false`);
//       - `suggestionMakesTextEdit` (`MakesTextEdit`, default `true`);
//       - `suggestionHasInsertAndReplaceRange` (default `false`);
//       - `suggestionInsertMode` (string, default `undefined`);
//       - `suggestionCanResolve` (default `false`).
//   * `contrib/suggest/browser/suggestWidget.ts:302-310`: the widget binds
//     `DetailsVisible` / `DetailsFocused` / `HasFocusedSuggestion` /
//     `MultipleSuggestions`, and binds `DetailsFocused` from
//     `dom.trackFocus(this._details.widget.domNode)` (true while the details
//     pane has DOM focus);
//     `:727-741` `toggleDetails` sets `DetailsVisible` true/false, and only
//     opens when `canExpandCompletionItem` (or explain mode) holds;
//     `:1008-1012` visibility is the sticky `expandSuggestionDocs` storage
//     preference (`_isDetailsVisible` / `_setDetailsVisible`), so hiding the
//     widget does not reset it.
//   * `contrib/suggest/browser/suggestController.ts:157-159`: `InsertMode` is
//     bound from the `editor.suggest.insertMode` option at controller
//     construction and re-read on every `model.onDidTrigger` — it is an editor
//     option, **not** a `CompletionItem` field.
//   * `contrib/suggest/browser/suggestController.ts:184-214` `widget.onDidFocus`:
//       - `:185-206` `MakesTextEdit`: stays true unless
//         `acceptSuggestionOnEnter === 'smart' && model.state === State.Auto &&
//         !additionalTextEdits && !(insertTextRules & InsertAsSnippet) &&
//         endColumn - startColumn === insertText.length`, in which case it is
//         `oldText !== insertText`;
//       - `:209` `HasInsertAndReplaceRange`:
//         `!Position.equals(item.editInsertEnd, item.editReplaceEnd)`;
//       - `:212` `CanResolve`: `Boolean(item.provider.resolveCompletionItem) ||
//         Boolean(item.completion.documentation) ||
//         item.completion.detail !== item.completion.label`. The strict
//         inequality means a *missing* detail counts as resolveable.
//   * `contrib/suggest/browser/suggest.ts:226-228` `provideSuggestionItems` +
//     `:100-115` `CompletionItem`: range-less items get the default
//     `{insert, replace}` range from `model.getWordAtPosition(position)` —
//     insert ends at the caret, replace at the word end — which is what
//     range-less `HasInsertAndReplaceRange` / `editStart` derive from.
//   * `contrib/suggest/browser/suggestWidgetDetails.ts:23-25`:
//     `canExpandCompletionItem` = `Boolean(documentation || (detail &&
//     detail !== label))`, narrower than `CanResolve` (a missing detail does
//     not expand).
//
// The port recomputes the item-derived keys from the focused item on every
// `_buildKeyContext`; tests read the same helper via
// `SemiCodeEditorStateOf.suggestContextKeysForTest`.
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
      // Wide enough for the 420px suggest panel plus its 220px details pane.
      child: SizedBox(width: 760, height: 300, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder get _details =>
    find.byKey(const ValueKey<String>('monaco-suggest-details'));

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

typedef _Harness = ({
  MonacoEditorController controller,
  FocusNode focus,
  SemiCodeEditorStateOf state,
});

Future<_Harness> _mount(
  WidgetTester tester, {
  required CompletionService service,
  String text = '',
  MonacoEditorOptions? options,
}) async {
  final MonacoEditorOptions base = options ?? MonacoEditorOptions();
  final MonacoEditorController controller = MonacoEditorController(
    text: text,
    options: base.copyWith(
      // Only the registered test provider should contribute items.
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      readOnly: false,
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
  return (
    controller: controller,
    focus: focus,
    state: tester.state<SemiCodeEditorStateOf>(find.byType(SemiCodeEditor)),
  );
}

CompletionService _serviceWith(List<CompletionItem> items) {
  final CompletionService service = CompletionService();
  service.registry.register(
    selector: const LanguageSelector.language('plaintext'),
    provider: _ItemsProvider(items),
  );
  return service;
}

/// `TriggerSuggestAction` (Ctrl + Space): an explicit invocation, so the
/// triggered session is `State.Manual` (`_suggestSessionAuto == false`) and
/// `selectionMode` never suppresses the focused row.
Future<void> _triggerSuggest(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.space);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump();
}

/// Types [text] into the editor (`tester.testTextInput.updateEditingValue`)
/// and lets the quick-suggest timer (`quickSuggestionsDelay`, default 10 ms)
/// fire an automatic trigger (`State.Auto`).
Future<void> _type(WidgetTester tester, String text, {int? caret}) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
  await tester.pump();
}

MonacoEditorOptions _options({
  MonacoAcceptSuggestionOnEnter acceptSuggestionOnEnter =
      MonacoAcceptSuggestionOnEnter.on,
  MonacoSuggestInsertMode insertMode = MonacoSuggestInsertMode.insert,
  MonacoSuggestSelectionMode selectionMode = MonacoSuggestSelectionMode.always,
}) => MonacoEditorOptions(
  acceptSuggestionOnEnter: acceptSuggestionOnEnter,
  suggest: MonacoSuggestOptions(
    insertMode: insertMode,
    selectionMode: selectionMode,
  ),
);

void main() {
  // ------------------------------------------------------------- defaults --
  // `suggest.ts:33-42`: the `RawContextKey` defaults are false for all six
  // except `suggestionMakesTextEdit` (true), and `suggestionInsertMode` is
  // `undefined` until the controller binds it to the option (always bound in
  // `suggestController.ts:157-159`).
  testWidgets('suggest keys report the RawContextKey defaults before opening', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
      ]),
      text: 'a',
      options: _options(),
    );
    expect(harness.state.suggestContextKeysForTest(), <String, Object?>{
      'suggestWidgetDetailsVisible': false,
      'suggestWidgetDetailsFocused': false,
      'suggestionMakesTextEdit': true,
      'suggestionHasInsertAndReplaceRange': false,
      'suggestionInsertMode': 'insert',
      'suggestionCanResolve': false,
    });
    expect(_suggestWidget, findsNothing);
  });

  // `suggestController.ts:157-159`: `InsertMode` is the
  // `editor.suggest.insertMode` option (bound at construction and on each
  // trigger), not anything on the selected item.
  testWidgets('suggestionInsertMode is bound from editor.suggest.insertMode', (
    WidgetTester tester,
  ) async {
    final CompletionService service = _serviceWith(const <CompletionItem>[
      CompletionItem(label: 'alpha', insertText: 'alpha'),
    ]);
    final _Harness harness = await _mount(
      tester,
      service: service,
      text: 'a',
      options: _options(insertMode: MonacoSuggestInsertMode.replace),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionInsertMode'],
      'replace',
    );

    // The key is re-read from the option on the next trigger
    // (`model.onDidTrigger`), so a changed option reaches it after retrigger.
    harness.controller.options = harness.controller.options.copyWith(
      suggest: const MonacoSuggestOptions(
        insertMode: MonacoSuggestInsertMode.insert,
      ),
    );
    await tester.pump();
    await _triggerSuggest(tester);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionInsertMode'],
      'insert',
    );
  });

  // --------------------------------------------------------- details keys --
  // `suggestWidget.ts:302-310` + `:727-741`: `DetailsVisible` follows
  // `toggleDetails`; `DetailsFocused` follows DOM focus inside the details
  // pane; opening only works for an expandable item (or explain mode).
  testWidgets('details visibility and focus keys follow the details pane', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
          documentation: 'The alpha value.',
        ),
      ]),
      text: 'a',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(_details, findsNothing);
    Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestWidgetDetailsVisible'], isFalse);
    expect(keys['suggestWidgetDetailsFocused'], isFalse);

    // The pane is not rendered, so it cannot hold focus.
    harness.state.focusSuggestDetailsForTest(focused: true);
    await tester.pump();
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
      isFalse,
    );

    expect(
      harness.controller.executeCommand(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    await tester.pump();
    expect(_details, findsOneWidget);
    keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestWidgetDetailsVisible'], isTrue);
    expect(keys['suggestWidgetDetailsFocused'], isFalse);

    harness.state.focusSuggestDetailsForTest(focused: true);
    await tester.pump();
    keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestWidgetDetailsVisible'], isTrue);
    expect(keys['suggestWidgetDetailsFocused'], isTrue);

    harness.state.focusSuggestDetailsForTest(focused: false);
    await tester.pump();
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsFocused'],
      isFalse,
    );

    expect(
      harness.controller.executeCommand(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    await tester.pump();
    expect(_details, findsNothing);
    keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestWidgetDetailsVisible'], isFalse);
    expect(keys['suggestWidgetDetailsFocused'], isFalse);
  });

  // `suggestWidget.ts:1008-1012`: `DetailsVisible` is the sticky
  // `expandSuggestionDocs` preference, not "the pane is currently on screen".
  // Hiding the widget leaves the key set, and the next trigger re-opens it.
  testWidgets('DetailsVisible is a sticky preference across widget hides', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          documentation: 'The alpha value.',
        ),
      ]),
      text: 'a',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(
      harness.controller.executeCommand(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    await tester.pump();
    expect(_details, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
      isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
      isTrue,
    );

    await _triggerSuggest(tester);
    expect(_details, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
      isTrue,
    );
  });

  // `toggleDetails` (`suggestWidget.ts:727-741`) only opens for an item
  // satisfying `canExpandCompletionItem` (`suggestWidgetDetails.ts:23-25`).
  testWidgets('DetailsVisible stays false when the item cannot expand', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
      ]),
      text: 'a',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(
      harness.controller.executeCommand(
        MonacoViewCommands.toggleSuggestionDetails,
      ),
      isTrue,
    );
    await tester.pump();
    expect(_details, findsNothing);
    expect(
      harness.state.suggestContextKeysForTest()['suggestWidgetDetailsVisible'],
      isFalse,
    );
  });

  // ----------------------------------------- hasInsertAndReplaceRange key --
  // `suggestController.ts:209`: `!Position.equals(item.editInsertEnd,
  // item.editReplaceEnd)`. A legacy single `range` has equal ends; a
  // `{insert, replace}` range whose ends differ reports true.
  testWidgets('HasInsertAndReplaceRange compares insert and replace ends', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(<CompletionItem>[
        // Legacy single range: editInsertEnd == editReplaceEnd (1,4).
        CompletionItem(label: 'fa', insertText: 'fa', range: Range(1, 1, 1, 4)),
        // `{insert, replace}`: editInsertEnd (1,2) != editReplaceEnd (1,4).
        CompletionItem(
          label: 'fb',
          insertText: 'fb',
          range: Range(1, 1, 1, 4),
          insertRange: Range(1, 1, 1, 2),
        ),
        // Range-less: upstream's default range has replace end at the word end
        // ('foo' -> col 4) and insert end at the caret (col 2).
        CompletionItem(label: 'fc', insertText: 'fc'),
      ]),
      text: 'foo',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);

    Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestionHasInsertAndReplaceRange'], isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestionHasInsertAndReplaceRange'], isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestionHasInsertAndReplaceRange'], isTrue);
  });

  // Default range: `model.getWordAtPosition(position)` ends at the caret when
  // the caret is right after the word (text `foo`, caret at 1,4), so insert and
  // replace ends coincide.
  testWidgets('HasInsertAndReplaceRange is false at the end of a word', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(
          label: 'foobar',
          insertText: 'foobar',
          detail: 'local variable',
        ),
      ]),
      text: 'foo',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    // A focused item is proven by `CanResolve` (focus-gated): false would also
    // be the default when the filtered list is empty.
    final Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestionCanResolve'], isTrue);
    expect(keys['suggestionHasInsertAndReplaceRange'], isFalse);
  });

  // `getWordAtPosition(position)` returns the word when the caret sits at its
  // end *before whitespace*: text `foo ` with caret at 1,4 -> word 'foo' ends at
  // column 4, equal to the caret, so the default insert/replace ends coincide.
  testWidgets('HasInsertAndReplaceRange is false right before whitespace', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(
          label: 'foobar',
          insertText: 'foobar',
          detail: 'local variable',
        ),
      ]),
      text: 'foo ',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 4)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    final Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestionCanResolve'], isTrue);
    expect(keys['suggestionHasInsertAndReplaceRange'], isFalse);
  });

  // -------------------------------------------- suggestionMakesTextEdit --
  // `suggestController.ts:185-206`: with smart Enter on an automatically
  // triggered session, retyping the already typed text makes no text edit.
  testWidgets(
    'MakesTextEdit is false when smart Enter retypes the typed text',
    (WidgetTester tester) async {
      final _Harness harness = await _mount(
        tester,
        service: _serviceWith(const <CompletionItem>[
          CompletionItem(label: 'al', insertText: 'al'),
        ]),
        text: 'a',
        options: _options(
          acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
        ),
      );
      harness.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 2)),
      ]);
      await tester.pump();
      await _type(tester, 'al');
      expect(_suggestWidget, findsOneWidget);
      expect(
        harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
        isFalse,
      );
    },
  );

  // Same text, same smart Enter, but the trigger was explicit (`State.Manual`):
  // the key stays true (`model.state === State.Auto` is false).
  testWidgets('MakesTextEdit is true for an explicit trigger', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'al', insertText: 'al'),
      ]),
      text: 'al',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // The `acceptSelectedSuggestion` Enter keybinding is gated by
  // `MakesTextEdit` (`suggestController.ts:855-857`): with smart Enter on an
  // automatic session where the suggestion has nothing left to type, Enter
  // does not accept (nor memorize) the suggestion.
  testWidgets('smart Enter does not accept a no-op suggestion', (
    WidgetTester tester,
  ) async {
    const ValueKey<String> item0 = ValueKey<String>('monaco-suggest-item-0');
    const ValueKey<String> item1 = ValueKey<String>('monaco-suggest-item-1');
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        // B (`text`, preselect): default selection; kind order (Text=18) puts
        // it after A (`method`=0) on a label tie.
        CompletionItem(
          label: 'al',
          insertText: 'al',
          kind: CompletionItemKind.text,
          preselect: true,
        ),
        // A (`method`): the no-op item (typed 'al' == insertText 'al'). If Enter
        // accepted it, `recentlyUsed` memory would select A on the next trigger.
        CompletionItem(
          label: 'al',
          insertText: 'al',
          kind: CompletionItemKind.method,
        ),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ).copyWith(suggestSelection: MonacoSuggestSelection.recentlyUsed),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    // Row 1 (B, preselect) is focused on open.
    expect(
      tester.getSemantics(find.byKey(item1)),
      isSemantics(isSelected: true),
    );
    // Move to row 0 (A), whose insertText equals the already typed text.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(
      tester.getSemantics(find.byKey(item0)),
      isSemantics(isSelected: true),
    );
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isFalse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    expect(harness.controller.value, 'al');

    // A was not accepted, so the `recentlyUsed` memory is still empty: the
    // next manual trigger selects B (its `preselect`) again. An accept would
    // have memorized A (`kind: method`) and selected row 0 instead.
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(item1)),
      isSemantics(isSelected: true),
    );
    expect(
      tester.getSemantics(find.byKey(item0)),
      isSemantics(isSelected: false),
    );
  });

  // Same text but an explicit trigger (`State.Manual`): `MakesTextEdit` stays
  // true (`suggestController.ts:185-206`), so the Enter keybinding accepts and
  // the key does not reach the editor.
  testWidgets('smart Enter accepts on an explicit trigger', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'al', insertText: 'al'),
      ]),
      text: 'al',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 3)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    expect(harness.controller.value, 'al');
  });

  // Equal length, but the already typed text differs from `insertText`:
  // `oldText !== insertText` -> true.
  testWidgets('MakesTextEdit is true when the insert text differs', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'al', insertText: 'xy'),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // The typed span is shorter than `insertText`: unequal lengths -> true.
  testWidgets('MakesTextEdit is true when the typed span is shorter', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // Snippet items (`insertTextRules & InsertAsSnippet`) never take the
  // `oldText !== insertText` branch: the key stays true.
  testWidgets('MakesTextEdit is true for a snippet item', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(
          label: 'al',
          insertText: 'al',
          kind: CompletionItemKind.snippet,
        ),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // `acceptSuggestionOnEnter === 'on'`: the smart branch does not run at all.
  testWidgets('MakesTextEdit is true when acceptSuggestionOnEnter is on', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'al', insertText: 'al'),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.on,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // `acceptSuggestionOnEnter === 'off'`: likewise not the smart branch.
  testWidgets('MakesTextEdit is true when acceptSuggestionOnEnter is off', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        CompletionItem(label: 'al', insertText: 'al'),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.off,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // `item.editStart` is the item's range start (`suggest.ts:103-115`), not the
  // default word start: range start col 2 leaves a 1-character typed span,
  // unlike the 2-character word, so the lengths differ -> true.
  testWidgets('MakesTextEdit uses the item range start as editStart', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(<CompletionItem>[
        CompletionItem(label: 'ab', insertText: 'ab', range: Range(1, 2, 1, 3)),
      ]),
      text: 'a',
      options: _options(
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'ab');
    expect(_suggestWidget, findsOneWidget);
    expect(
      harness.state.suggestContextKeysForTest()['suggestionMakesTextEdit'],
      isTrue,
    );
  });

  // ------------------------------------------------ suggestionCanResolve --
  // `suggestController.ts:212`: provider resolver || documentation (truthy) ||
  // detail !== label (strict: missing detail counts). These static items come
  // from a plain provider (no resolver); the provider-resolver term is covered
  // end-to-end by `suggest_resolve_upstream_test.dart`.
  testWidgets('CanResolve follows documentation and detail !== label', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(const <CompletionItem>[
        // detail differs from label -> true.
        CompletionItem(label: 'a', insertText: 'a', detail: 'local variable'),
        // documentation present -> true.
        CompletionItem(label: 'b', insertText: 'b', documentation: 'Docs.'),
        // detail echoes the label and no documentation -> false.
        CompletionItem(label: 'c', insertText: 'c', detail: 'c'),
        // missing detail: `undefined !== label` -> true.
        CompletionItem(label: 'd', insertText: 'd'),
      ]),
      text: '',
      options: _options(),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);

    const List<bool> expected = <bool>[true, true, false, true];
    for (int i = 0; i < expected.length; i++) {
      if (i > 0) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      expect(
        harness.state.suggestContextKeysForTest()['suggestionCanResolve'],
        expected[i],
        reason: 'item index $i',
      );
    }
  });

  // Without a focused suggestion the item-derived keys report their defaults.
  // `selectionMode: never` + automatic trigger leaves `_suggestIndex == -1`.
  testWidgets('item-derived keys are false without a focused suggestion', (
    WidgetTester tester,
  ) async {
    final _Harness harness = await _mount(
      tester,
      service: _serviceWith(<CompletionItem>[
        CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          detail: 'local variable',
          documentation: 'The alpha value.',
          range: Range(1, 1, 1, 4),
          insertRange: Range(1, 1, 1, 2),
        ),
      ]),
      text: 'a',
      options: _options(
        selectionMode: MonacoSuggestSelectionMode.never,
        acceptSuggestionOnEnter: MonacoAcceptSuggestionOnEnter.smart,
      ),
    );
    harness.controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _type(tester, 'al');
    expect(_suggestWidget, findsOneWidget);
    final Map<String, Object?> keys = harness.state.suggestContextKeysForTest();
    expect(keys['suggestWidgetDetailsVisible'], isFalse);
    expect(keys['suggestWidgetDetailsFocused'], isFalse);
    expect(keys['suggestionMakesTextEdit'], isTrue);
    expect(keys['suggestionHasInsertAndReplaceRange'], isFalse);
    expect(keys['suggestionCanResolve'], isFalse);
  });
}
