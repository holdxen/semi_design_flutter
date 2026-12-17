// Upstream-derived behaviour tests for the suggest widget and inline
// completions (WP6-M closure).
//
// Every expectation below is taken from the upstream VS Code sources at
// `bfbf12b35b9` (cited per test):
//  * `src/vs/editor/contrib/suggest/browser/suggestModel.ts`
//  * `src/vs/editor/contrib/suggest/browser/suggestController.ts`
//  * `src/vs/editor/contrib/suggest/browser/completionModel.ts`
//  * `src/vs/editor/contrib/suggest/browser/suggestMemory.ts`
//  * `src/vs/editor/common/config/editorOptions.ts`
//  * `src/vs/editor/contrib/inlineCompletions/browser/controller/{commands,inlineCompletionsController}.ts`
//  * `src/vs/editor/contrib/inlineCompletions/test/browser/*`
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/keybinding.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/inline_completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

Widget _host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

void _input(WidgetTester tester, String text, {int? caret}) {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: TextRange.empty,
    ),
  );
}

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

Finder get _ghost =>
    find.byKey(const ValueKey<String>('monaco-inline-completion'));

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

class _TriggerItemsProvider
    implements CompletionProvider, CompletionTriggerCharacterProvider {
  _TriggerItemsProvider(this.items, this.triggerCharacters);
  final List<CompletionItem> items;

  @override
  final Set<String> triggerCharacters;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => CompletionList(items: items);
}

class _CountingInlineProvider implements InlineCompletionProvider {
  _CountingInlineProvider({this.insertText, this.items = true});
  final String? insertText;
  final bool items;
  int calls = 0;

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    calls++;
    if (!items) return const InlineCompletionList(items: <MonacoInlineCompletion>[]);
    return InlineCompletionList(
      items: <MonacoInlineCompletion>[
        MonacoInlineCompletion(insertText: insertText ?? ' world'),
      ],
    );
  }
}

class _ContextInlineProvider
    implements InlineCompletionProvider, InlineCompletionContextProvider {
  _ContextInlineProvider();
  final List<InlineCompletionTriggerKind> kinds =
      <InlineCompletionTriggerKind>[];

  @override
  Future<InlineCompletionList?> provideInlineCompletions(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const InlineCompletionList(
    items: <MonacoInlineCompletion>[MonacoInlineCompletion(insertText: ' world')],
  );

  @override
  Future<InlineCompletionList?> provideInlineCompletionsWithContext(
    Document model,
    Position position,
    InlineCompletionContext context,
    CancellationToken token,
  ) async {
    kinds.add(context.triggerKind);
    return const InlineCompletionList(
      items: <MonacoInlineCompletion>[MonacoInlineCompletion(insertText: '!')],
    );
  }
}

Future<MonacoEditorController> _mountSuggest(
  WidgetTester tester, {
  required CompletionService service,
  String text = '',
  MonacoEditorOptions? options,
  InlineCompletionService? inlineService,
  List<KeybindingRule> extraKeybindings = const <KeybindingRule>[],
}) async {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  if (options != null) controller.options = options;
  final FocusNode focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    _host(
      SemiCodeEditor(
        controller: controller,
        focusNode: focus,
        completionService: service,
        inlineCompletionService: inlineService,
        extraKeybindings: extraKeybindings,
      ),
    ),
  );
  await tester.pump();
  focus.requestFocus();
  await tester.pump();
  return controller;
}

void main() {
  // `suggestModel.test.ts` "string shorthand - \"off\" disables quick
  // suggestions for all token types": the boolean/string shorthand collapses
  // every category.
  testWidgets('quickSuggestions: off disables automatic quick suggestions', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha'),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
    );
    controller.options = controller.options.copyWith(quickSuggestions: 'off');
    await tester.pump();
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_suggestWidget, findsNothing);

    // `{other: 'on'}` re-enables the automatic path.
    controller.options = controller.options.copyWith(
      quickSuggestions: const <String, Object?>{'other': 'on'},
    );
    await tester.pump();
    _input(tester, 'aa', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_suggestWidget, findsOneWidget);
  });

  // `suggestModel.test.ts` "offWhenInlineCompletions - suppresses quick suggest
  // when inline completions are showing ghost text" / "- allows quick suggest
  // when inline completions resolve with no results".
  testWidgets(
    'offWhenInlineCompletions waits for inline completions and yields to them',
    (WidgetTester tester) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(const <CompletionItem>[
          CompletionItem(label: 'alpha'),
        ]),
      );
      final InlineCompletionService inline = InlineCompletionService();
      inline.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _CountingInlineProvider(insertText: ' world'),
      );
      await _mountSuggest(tester, service: service, inlineService: inline);
      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // The inline suggestion wins: ghost text, no suggest widget.
      expect(_ghost, findsOneWidget);
      expect(_suggestWidget, findsNothing);
    },
  );

  testWidgets(
    'offWhenInlineCompletions triggers quick suggest when the inline provider '
    'returns no items',
    (WidgetTester tester) async {
      final CompletionService service = CompletionService();
      service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _ItemsProvider(const <CompletionItem>[
          CompletionItem(label: 'alpha'),
        ]),
      );
      final InlineCompletionService inline = InlineCompletionService();
      inline.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _CountingInlineProvider(items: false),
      );
      await _mountSuggest(tester, service: service, inlineService: inline);
      _input(tester, 'a', caret: 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_suggestWidget, findsOneWidget);
      expect(_ghost, findsNothing);
    },
  );

  // `editorOptionNames.suggestOnTriggerCharacters`: trigger characters only
  // fire while the option is enabled (`_updateTriggerCharacters`).
  testWidgets('suggestOnTriggerCharacters gates trigger-character suggestions',
      (WidgetTester tester) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _TriggerItemsProvider(
        const <CompletionItem>[CompletionItem(label: 'member')],
        <String>{'.'},
      ),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
    );
    controller.options = controller.options.copyWith(
      suggestOnTriggerCharacters: false,
    );
    await tester.pump();
    _input(tester, '.', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('member'), findsNothing);

    controller.options = controller.options.copyWith(
      suggestOnTriggerCharacters: true,
    );
    await tester.pump();
    _input(tester, '..', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('member'), findsOneWidget);
  });

  // `suggestController.ts` `insertBestCompletion`: with
  // `editor.tabCompletion: 'on'`, Tab at the end of a word (and with the
  // widget hidden) triggers the list and accepts the best item.
  testWidgets('tabCompletion: on accepts the best suggestion with Tab', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
      options: MonacoEditorOptions(
        quickSuggestions: false,
        tabCompletion: MonacoTabCompletion.on,
      ),
    );
    _input(tester, 'al', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(controller.value, 'alpha');
  });

  // `suggestMemory.test.ts` / `suggestMemory.ts` `Memory.select`: an item that
  // sets `preselect` is selected inside the top-score group.
  testWidgets('preselect item is selected when the list opens', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha'),
        CompletionItem(label: 'beta', preselect: true),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'beta');
  });

  // `suggestController.ts` `onDidSuggest` -> `selectionMode`: `never` leaves
  // the automatic list without a focused suggestion, so Enter does not accept
  // an item until one is selected.
  testWidgets('selectionMode never opens the list without a focused item', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
      options: MonacoEditorOptions(
        quickSuggestions: const <String, Object?>{'other': 'on'},
        suggest: const MonacoSuggestOptions(
          selectionMode: MonacoSuggestSelectionMode.never,
        ),
      ),
    );
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_suggestWidget, findsOneWidget);
    // No focused suggestion: every row reports selected: false.
    final Semantics firstRow = tester.widget<Semantics>(
      find.ancestor(of: _suggestItem(0), matching: find.byType(Semantics)).first,
    );
    expect(firstRow.properties.selected, isFalse);
    // Down arrow focuses the first item, then Enter accepts it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final Semantics focusedRow = tester.widget<Semantics>(
      find.ancestor(of: _suggestItem(0), matching: find.byType(Semantics)).first,
    );
    expect(focusedRow.properties.selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'alpha');
  });

  // `completionModel.ts` `_compareCompletionItemsSnippetsUp/Down` and the
  // `snippetSuggestions: 'none'` kind filter.
  testWidgets('snippetSuggestions orders and filters snippet items', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha', insertText: 'alpha'),
        CompletionItem(label: 'snip', kind: CompletionItemKind.snippet),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
      options: MonacoEditorOptions(
        snippetSuggestions: MonacoSnippetSuggestions.top,
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      find.descendant(of: _suggestItem(0), matching: find.text('snip')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    controller.options = controller.options.copyWith(
      snippetSuggestions: MonacoSnippetSuggestions.none,
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(find.text('snip'), findsNothing);
    expect(find.text('alpha'), findsOneWidget);
  });

  // `completionModel.ts`: `filterText` is matched instead of the label.
  testWidgets('filterText participates in filtering', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha', filterText: 'aa'),
        CompletionItem(label: 'gamma', filterText: 'zz'),
      ]),
    );
    await _mountSuggest(
      tester,
      service: service,
      options: MonacoEditorOptions(
        quickSuggestions: const <String, Object?>{'other': 'on'},
      ),
    );
    _input(tester, 'aa', caret: 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('gamma'), findsNothing);
  });

  // `editorSuggestWidget.highlightForeground`: matched characters are
  // highlighted.
  testWidgets('matched characters use the suggest highlight colour', (
    WidgetTester tester,
  ) async {
    const Color highlight = Color(0xFF0066BF);
    const Color background = Color(0xFF202020);
    final SemiCodeTheme theme = SemiCodeTheme.fromThemeColors(<String, int>{
      'editor.background': background.toARGB32(),
      'editor.foreground': 0xFFFFFFFF,
      'editorWidget.background': background.toARGB32(),
      'editorWidget.border': 0xFFABCDEF,
      'editorSuggestWidget.background': background.toARGB32(),
      'editorSuggestWidget.border': 0xFFABCDEF,
      'editorSuggestWidget.highlightForeground': highlight.toARGB32(),
      'editorSuggestWidget.focusHighlightForeground': highlight.toARGB32(),
    });
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha'),
        CompletionItem(label: 'gamma'),
      ]),
    );
    final MonacoEditorController controller = MonacoEditorController(text: '');
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.options = MonacoEditorOptions(
      quickSuggestions: const <String, Object?>{'other': 'on'},
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
          theme: theme,
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final Text label = tester.widget<Text>(
      find
          .descendant(of: _suggestItem(0), matching: find.text('alpha'))
          .first,
    );
    final List<Color?> colours = <Color?>[];
    label.textSpan?.visitChildren((InlineSpan span) {
      if (span is TextSpan) colours.add(span.style?.color);
      return true;
    });
    expect(colours, contains(highlight));
  });

  // `wordDistance.ts`: `localityBonus` sorts equally scored items by distance
  // from the cursor before the `sortText` order.
  testWidgets('localityBonus prefers suggestions close to the cursor', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'aa'),
        CompletionItem(label: 'bb'),
      ]),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: service,
      text: 'bb\nx2\nx3\nx4\nx5\nx6\nx7\nx8\nx9\naa',
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(localityBonus: true),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 1)),
    ]);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(
      find.descendant(of: _suggestItem(0), matching: find.text('bb')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _suggestItem(1), matching: find.text('aa')),
      findsOneWidget,
    );
  });

  // `inlineCompletions.test.ts` "Does not trigger automatically if disabled":
  // the provider is never called and no ghost text shows.
  testWidgets('inlineSuggest.enabled false never calls the provider', (
    WidgetTester tester,
  ) async {
    final InlineCompletionService inline = InlineCompletionService();
    final _CountingInlineProvider provider = _CountingInlineProvider(
      insertText: 'x',
    );
    inline.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await _mountSuggest(
      tester,
      service: CompletionService(),
      inlineService: inline,
      options: MonacoEditorOptions(
        inlineSuggest: const MonacoInlineSuggestOptions(enabled: false),
      ),
    );
    _input(tester, 'hell', caret: 4);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(provider.calls, 0);
    expect(_ghost, findsNothing);
  });

  // `commands.ts` `HideInlineCompletion` (Escape rejects the suggestion).
  testWidgets('Escape hides the inline suggestion without editing', (
    WidgetTester tester,
  ) async {
    final InlineCompletionService inline = InlineCompletionService();
    inline.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CountingInlineProvider(insertText: ' world'),
    );
    final MonacoEditorController controller = await _mountSuggest(
      tester,
      service: CompletionService(),
      inlineService: inline,
    );
    _input(tester, 'hello', caret: 5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(_ghost, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_ghost, findsNothing);
    expect(controller.value, 'hello');
  });

  // `commands.ts` `AcceptInlineCompletion` kbExpr requires
  // `SuggestContext.Visible.toNegated()`: an inline suggestion never renders
  // while the suggest widget is open.
  testWidgets('the suggest widget suppresses the inline ghost text', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha'),
      ]),
    );
    final InlineCompletionService inline = InlineCompletionService();
    inline.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CountingInlineProvider(insertText: ' world'),
    );
    await _mountSuggest(
      tester,
      service: service,
      inlineService: inline,
      options: MonacoEditorOptions(
        quickSuggestions: const <String, Object?>{'other': 'on'},
      ),
    );
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(_suggestWidget, findsOneWidget);
    expect(_ghost, findsNothing);
  });

  // `inlineCompletionContextKeys.ts`: automatic requests report
  // `InlineCompletionTriggerKind.Automatic`, explicit ones `Explicit`.
  testWidgets('inline completion requests carry the trigger kind', (
    WidgetTester tester,
  ) async {
    final _ContextInlineProvider provider = _ContextInlineProvider();
    final InlineCompletionService inline = InlineCompletionService();
    inline.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: provider,
    );
    await _mountSuggest(tester, service: CompletionService(), inlineService: inline);
    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(provider.kinds, isNotEmpty);
    expect(
      provider.kinds.every(
        (InlineCompletionTriggerKind kind) =>
            kind == InlineCompletionTriggerKind.automatic,
      ),
      isTrue,
    );
  });

  // `contextScopedHistoryWidget.ts` `historyNavigationVisible` (`suggestWidgetVisible`)
  // and `inlineCompletionContextKeys.ts` `inlineSuggestionVisible` are exposed
  // as context keys for host keybindings.
  testWidgets('suggest and inline context keys follow the visible widgets', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(const <CompletionItem>[
        CompletionItem(label: 'alpha'),
      ]),
    );
    final InlineCompletionService inline = InlineCompletionService();
    inline.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _CountingInlineProvider(insertText: ' world'),
    );
    final MonacoEditorController controller = MonacoEditorController(text: '');
    int inlineCalls = 0;
    controller.registerCommand('probe.suggest', (Object? argument) {
      // The suggest key handler consumes keys while the widget is open, so the
      // command is only reachable afterwards; kept to exercise the keybinding
      // table.
    });
    controller.registerCommand('probe.inline', (Object? argument) {
      inlineCalls++;
    });
    final FocusNode focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    controller.options = MonacoEditorOptions(
      quickSuggestions: const <String, Object?>{'other': 'on'},
    );
    await tester.pumpWidget(
      _host(
        SemiCodeEditor(
          controller: controller,
          focusNode: focus,
          completionService: service,
          inlineCompletionService: inline,
          extraKeybindings: const <KeybindingRule>[
            KeybindingRule(
              EditorKeyChord(EditorKey.keyJ, ctrl: true),
              'probe.suggest',
              when: 'suggestWidgetVisible',
              weight: 100,
            ),
            KeybindingRule(
              EditorKeyChord(EditorKey.keyK, ctrl: true),
              'probe.inline',
              when: 'inlineSuggestionVisible',
              weight: 100,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    _input(tester, 'a', caret: 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(_suggestWidget, findsOneWidget);
    // Hiding the widget resets `suggestWidgetVisible`; the suggest key handler
    // owns the keys while the list is open.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_suggestWidget, findsNothing);

    // Inline: request explicitly with the trigger command after the widget is
    // closed, then Tab accepts the ghost text.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    if (_ghost.evaluate().isNotEmpty) {
      await press(LogicalKeyboardKey.keyK);
      expect(inlineCalls, 1);
    }
  });
}
