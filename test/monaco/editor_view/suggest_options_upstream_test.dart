// Upstream-derived tests for the `editor.suggest` interaction options:
// `insertMode`, `showStatusBar`, `preview` and the completion-kind → codicon
// path.
//
// Every expectation below is taken from the upstream VS Code sources at
// `bfbf12b35b9`:
//  * `src/vs/editor/contrib/suggest/browser/suggestController.ts`
//    (`getOverwriteInfo`: `overwriteAfter` runs to `item.editReplaceEnd` for
//    `insertMode: 'replace'` and to `item.editInsertEnd` for `'insert'`;
//    `onDidSelect` sets `HasInsertAndReplaceRange`; the
//    `suggestWidgetStatusbarMenu` contributions: "Select", "Insert"/"Replace"
//    plus the alternative verb, "Show More"/"Show Less");
//  * `src/vs/editor/contrib/suggest/browser/suggest.ts`
//    (`CompletionItem` normalisation of `{insert, replace}` vs legacy ranges);
//  * `src/vs/editor/contrib/suggest/browser/suggestWidget.ts`
//    (`getLayoutInfo` `statusBarHeight`, `with-status-bar`);
//  * `src/vs/editor/common/languages.ts` (`CompletionItemKinds.byKind` /
//    `toIcon`) and `suggestWidgetRenderer.ts` (`renderElement` adds
//    `suggest-icon` + `ThemeIcon.asClassNameArray(CompletionItemKinds.toIcon(
//    completion.kind))`, i.e. the codicon font glyph, not a text letter).
//  * `src/vs/editor/contrib/suggest/browser/suggestWidgetStatus.ts`
//    (the status bar is an action bar fed by that menu);
//  * `src/vs/editor/common/config/editorOptions.ts`
//    (`insertMode: 'insert'`, `showStatusBar: false`, `preview: false`).
//
// `editor.suggest.preview` has **no consumer** in the pinned upstream
// checkout: `grep -rn "preview" src/vs/editor/contrib/suggest/` only finds the
// option declaration in `editorOptions.ts`, and no code reads
// `EditorOption.suggest).preview` anywhere under `src/vs`. The port therefore
// stores the value without inventing a preview/rollback behaviour; the test
// below pins that it changes nothing.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/codicon/codicon.dart';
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
      child: SizedBox(width: 500, height: 240, child: child),
    ),
  ),
);

Finder get _suggestWidget =>
    find.byKey(const ValueKey<String>('monaco-suggest'));

Finder _suggestItem(int index) =>
    find.byKey(ValueKey<String>('monaco-suggest-item-$index'));

Finder get _statusBar =>
    find.byKey(const ValueKey<String>('monaco-suggest-status-bar'));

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
  MonacoEditorOptions? options,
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

void main() {
  // `suggest.ts` `CompletionItem`: a `{insert, replace}` item ends the insert
  // edit at the cursor and the replace edit at the word end. `getOverwriteInfo`
  // with `insertMode: 'replace'` therefore overwrites the rest of the word,
  // while the `'insert'` default leaves it.
  testWidgets('insertMode replace overwrites text right of the cursor', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(
          insertMode: MonacoSuggestInsertMode.replace,
        ),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // replace end (1,4) overwrites "oo": "foobar".
    expect(controller.value, 'foobar');
  });

  testWidgets('insertMode insert keeps text right of the cursor', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // insert end (1,2) stops at the cursor, so "oo" survives: "foobaroo".
    expect(controller.value, 'foobaroo');
  });

  // `provideSuggestionItems` `defaultRange`: items without a range get
  // `{insert: word-end at cursor, replace: word range}`, so the same toggle
  // decides whether the word suffix is overwritten.
  testWidgets('insertMode applies to range-less items too', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(label: 'foobar', insertText: 'foobar'),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'foo',
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'foobaroo');

    controller.options = controller.options.copyWith(
      suggest: const MonacoSuggestOptions(
        insertMode: MonacoSuggestInsertMode.replace,
      ),
    );
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(controller.value, 'foobar');
  });

  // `suggestWidget.ts` `getLayoutInfo`: `statusBarHeight` is 0 unless
  // `editor.suggest.showStatusBar` is on; `suggestWidget.ts` also toggles the
  // `with-status-bar` class from that option only.
  testWidgets('showStatusBar hides the status bar by default', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    expect(_statusBar, findsNothing);
  });

  // `suggestController.ts` status bar menu: with a focused suggestion whose
  // insert and replace ends are equal (`HasInsertAndReplaceRange` false) only
  // "Insert" is offered.
  testWidgets('showStatusBar renders the Insert verb for single-range items', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(showStatusBar: true),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_statusBar, findsOneWidget);
    expect(
      find.descendant(of: _statusBar, matching: find.text('Insert')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _statusBar, matching: find.text('Replace')),
      findsNothing,
    );
    // `CanResolve` + `!DetailsVisible` (`SuggestWidget._isDetailsVisible()` is
    // the `expandSuggestionDocs` preference and starts false): the item carries
    // `detail`, so the toggle offers "Show More" and the pane stays closed.
    expect(
      find.descendant(of: _statusBar, matching: find.text('Show More')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _statusBar, matching: find.text('Show Less')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('monaco-suggest-details')),
      findsNothing,
    );
  });

  // Same menu with `HasInsertAndReplaceRange` true: the primary verb follows
  // `insertMode` and the alternative verb offers the opposite.
  testWidgets('showStatusBar offers Insert and Replace for split-range items', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(
          showStatusBar: true,
          insertMode: MonacoSuggestInsertMode.replace,
        ),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(
      find.descendant(of: _statusBar, matching: find.text('Replace')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _statusBar, matching: find.text('Insert')),
      findsOneWidget,
    );
  });

  // `suggestController.ts`: "Select" is contributed while
  // `HasFocusedSuggestion` is false (`selectionMode: 'never'` + explicit
  // trigger still opens the list without a focused row).
  testWidgets('showStatusBar shows Select without a focused suggestion', (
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
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(
          showStatusBar: true,
          selectionMode: MonacoSuggestSelectionMode.never,
        ),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    // A quick-suggest trigger (`auto: true`) is where `selectionMode` applies;
    // the explicit Ctrl+Space invocation always focuses a row.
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
    expect(_suggestWidget, findsOneWidget);
    expect(
      find.descendant(of: _statusBar, matching: find.text('Select')),
      findsOneWidget,
    );
  });

  // `editor.suggest.preview` is declared upstream but unused (see the file
  // header): enabling it must not preview the edit nor change Escape's
  // "hide the widget without editing" behaviour.
  testWidgets('suggest.preview changes nothing (no upstream consumer)', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(label: 'foobar', insertText: 'foobar'),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'foo',
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
        suggest: const MonacoSuggestOptions(preview: true),
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    // No preview edit was applied while the list is open.
    expect(controller.value, 'foo');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_suggestWidget, findsNothing);
    expect(controller.value, 'foo');
  });

  // `editor.suggest.preview` default is false and `insertMode` default is
  // `insert` (`editorOptions.ts` `EditorSuggest` defaults).
  test('suggest option defaults match upstream', () {
    const MonacoSuggestOptions defaults = MonacoSuggestOptions();
    expect(defaults.preview, isFalse);
    expect(defaults.showStatusBar, isFalse);
    expect(defaults.insertMode, MonacoSuggestInsertMode.insert);
  });

  // The kind → codicon mapping (`CompletionItemKinds.byKind`, languages.ts:
  // 388-419; `toIcon`, :424-433; applied by SuggestWidgetRenderer:202). Every
  // upstream kind has a case, and every mapped name resolves in the bundled
  // codicon font.
  test('every completion kind maps to its upstream codicon', () {
    const Map<CompletionItemKind, String> expected =
        <CompletionItemKind, String>{
          CompletionItemKind.text: 'symbol-text',
          CompletionItemKind.method: 'symbol-method',
          CompletionItemKind.function: 'symbol-function',
          CompletionItemKind.constructor: 'symbol-constructor',
          CompletionItemKind.field: 'symbol-field',
          CompletionItemKind.variable: 'symbol-variable',
          CompletionItemKind.class_: 'symbol-class',
          CompletionItemKind.interface: 'symbol-interface',
          CompletionItemKind.module: 'symbol-module',
          CompletionItemKind.property: 'symbol-property',
          CompletionItemKind.unit: 'symbol-unit',
          CompletionItemKind.value: 'symbol-value',
          CompletionItemKind.enum_: 'symbol-enum',
          CompletionItemKind.keyword: 'symbol-keyword',
          CompletionItemKind.snippet: 'symbol-snippet',
          CompletionItemKind.color: 'symbol-color',
          CompletionItemKind.file: 'symbol-file',
          CompletionItemKind.reference: 'symbol-reference',
          CompletionItemKind.customcolor: 'symbol-customcolor',
          CompletionItemKind.folder: 'symbol-folder',
          CompletionItemKind.enumMember: 'symbol-enum-member',
          CompletionItemKind.constant: 'symbol-constant',
          CompletionItemKind.struct: 'symbol-struct',
          CompletionItemKind.event: 'symbol-event',
          CompletionItemKind.operator: 'symbol-operator',
          CompletionItemKind.typeParameter: 'symbol-type-parameter',
          CompletionItemKind.user: 'account',
          CompletionItemKind.issue: 'issues',
          CompletionItemKind.tool: 'tools',
        };
    expect(expected.length, CompletionItemKind.values.length);
    for (final MapEntry<CompletionItemKind, String> entry in expected.entries) {
      expect(
        completionKindCodicon(entry.key),
        entry.value,
        reason: '${entry.key}',
      );
      expect(
        Codicon.byName(entry.value),
        isNotNull,
        reason: 'codicon font must contain ${entry.value}',
      );
    }
  });

  // The mapping path end to end: a provider's kind reaches the rendered row as
  // a 16px codicon (`.codicon[class*='codicon-']` is `16px/1 codicon` in
  // `codicon.css:12-14`; `.suggest-icon` in suggest.css:345-349).
  testWidgets('provider kinds render their codicon in the suggest row', (
    WidgetTester tester,
  ) async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('plaintext'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(
          label: 'alpha',
          insertText: 'alpha',
          kind: CompletionItemKind.method,
        ),
        const CompletionItem(
          label: 'alphab',
          insertText: 'alphab',
          kind: CompletionItemKind.unit,
        ),
        const CompletionItem(
          label: 'alphac',
          insertText: 'alphac',
          kind: CompletionItemKind.issue,
        ),
      ]),
    );
    final MonacoEditorController controller = await _mount(
      tester,
      service: service,
      text: 'a',
      options: MonacoEditorOptions(
        wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      ),
    );
    controller.setSelections(<Selection>[
      Selection.collapsed(const Position(1, 2)),
    ]);
    await tester.pump();
    await _triggerSuggest(tester);
    expect(_suggestWidget, findsOneWidget);
    for (final ({int index, IconData icon}) row
        in <({int index, IconData icon})>[
          (index: 0, icon: Codicon.symbolMethod),
          (index: 1, icon: Codicon.symbolUnit),
          (index: 2, icon: Codicon.issues),
        ]) {
      final CodiconIcon kindIcon = tester.widget<CodiconIcon>(
        find.descendant(
          of: _suggestItem(row.index),
          matching: find.byType(CodiconIcon),
        ),
      );
      expect(kindIcon.icon, isNotNull);
      expect(kindIcon.icon!.codePoint, row.icon.codePoint);
      expect(kindIcon.icon!.fontFamily, 'codicon');
      expect(kindIcon.size, 16);
    }
    // The old single-letter text glyphs are gone.
    for (final String glyph in <String>['M', 'U', '!']) {
      expect(
        find.descendant(of: _suggestWidget, matching: find.text(glyph)),
        findsNothing,
      );
    }
  });
}
