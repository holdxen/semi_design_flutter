// Upstream-derived tests for the `editor.suggest` kind visibility filter and
// the completion item range shapes that `editor.suggest.insertMode` needs.
//
// Every expectation below is taken from the upstream VS Code sources at
// `bfbf12b35b9`:
//  * `src/vs/editor/contrib/suggest/browser/suggestModel.ts`
//    (`createSuggestFilter`: a *false* `show*` toggle adds its kind to the
//    `kindFilter`; `showColors` also hides `Customcolor`; `snippetSuggestions:
//    'none'` hides `Snippet`);
//  * `src/vs/editor/contrib/suggest/browser/suggest.ts`
//    (`provideSuggestionItems`: items whose kind is in the filter are skipped,
//    deprecated items are skipped when `showDeprecated` is false);
//  * `src/vs/editor/common/config/editorOptions.ts` (`ISuggestOptions`
//    defaults, `editor.suggest.show*`);
//  * `src/vs/editor/browser/services/editorWorkerService.ts`
//    (`WordBasedCompletionItemProvider`: `range: { insert, replace }`, where
//    `insert` ends at the cursor and `replace` at the word end).
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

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

MonacoEditorOptions _withSuggest(MonacoSuggestOptions suggest) =>
    MonacoEditorOptions(suggest: suggest);

void main() {
  // `suggestModel.ts` `createSuggestFilter`: every `show*` toggle owns exactly
  // the kinds listed in that function. `showColors` hides both `Color` and
  // `Customcolor` upstream because two settings share the flag.
  group('createSuggestFilter kind mapping', () {
    final List<
      ({
        String name,
        MonacoSuggestOptions suggest,
        List<CompletionItemKind> hidden,
      })
    >
    cases =
        <
          ({
            String name,
            MonacoSuggestOptions suggest,
            List<CompletionItemKind> hidden,
          })
        >[
          (
            name: 'showMethods',
            suggest: const MonacoSuggestOptions(showMethods: false),
            hidden: <CompletionItemKind>[CompletionItemKind.method],
          ),
          (
            name: 'showFunctions',
            suggest: const MonacoSuggestOptions(showFunctions: false),
            hidden: <CompletionItemKind>[CompletionItemKind.function],
          ),
          (
            name: 'showConstructors',
            suggest: const MonacoSuggestOptions(showConstructors: false),
            hidden: <CompletionItemKind>[CompletionItemKind.constructor],
          ),
          (
            name: 'showFields',
            suggest: const MonacoSuggestOptions(showFields: false),
            hidden: <CompletionItemKind>[CompletionItemKind.field],
          ),
          (
            name: 'showVariables',
            suggest: const MonacoSuggestOptions(showVariables: false),
            hidden: <CompletionItemKind>[CompletionItemKind.variable],
          ),
          (
            name: 'showClasses',
            suggest: const MonacoSuggestOptions(showClasses: false),
            hidden: <CompletionItemKind>[CompletionItemKind.class_],
          ),
          (
            name: 'showStructs',
            suggest: const MonacoSuggestOptions(showStructs: false),
            hidden: <CompletionItemKind>[CompletionItemKind.struct],
          ),
          (
            name: 'showInterfaces',
            suggest: const MonacoSuggestOptions(showInterfaces: false),
            hidden: <CompletionItemKind>[CompletionItemKind.interface],
          ),
          (
            name: 'showModules',
            suggest: const MonacoSuggestOptions(showModules: false),
            hidden: <CompletionItemKind>[CompletionItemKind.module],
          ),
          (
            name: 'showProperties',
            suggest: const MonacoSuggestOptions(showProperties: false),
            hidden: <CompletionItemKind>[CompletionItemKind.property],
          ),
          (
            name: 'showEvents',
            suggest: const MonacoSuggestOptions(showEvents: false),
            hidden: <CompletionItemKind>[CompletionItemKind.event],
          ),
          (
            name: 'showOperators',
            suggest: const MonacoSuggestOptions(showOperators: false),
            hidden: <CompletionItemKind>[CompletionItemKind.operator],
          ),
          (
            name: 'showUnits',
            suggest: const MonacoSuggestOptions(showUnits: false),
            hidden: <CompletionItemKind>[CompletionItemKind.unit],
          ),
          (
            name: 'showValues',
            suggest: const MonacoSuggestOptions(showValues: false),
            hidden: <CompletionItemKind>[CompletionItemKind.value],
          ),
          (
            name: 'showConstants',
            suggest: const MonacoSuggestOptions(showConstants: false),
            hidden: <CompletionItemKind>[CompletionItemKind.constant],
          ),
          (
            name: 'showEnums',
            suggest: const MonacoSuggestOptions(showEnums: false),
            hidden: <CompletionItemKind>[CompletionItemKind.enum_],
          ),
          (
            name: 'showEnumMembers',
            suggest: const MonacoSuggestOptions(showEnumMembers: false),
            hidden: <CompletionItemKind>[CompletionItemKind.enumMember],
          ),
          (
            name: 'showKeywords',
            suggest: const MonacoSuggestOptions(showKeywords: false),
            hidden: <CompletionItemKind>[CompletionItemKind.keyword],
          ),
          (
            name: 'showWords',
            suggest: const MonacoSuggestOptions(showWords: false),
            hidden: <CompletionItemKind>[CompletionItemKind.text],
          ),
          (
            name: 'showColors',
            suggest: const MonacoSuggestOptions(showColors: false),
            hidden: <CompletionItemKind>[
              CompletionItemKind.color,
              CompletionItemKind.customcolor,
            ],
          ),
          (
            name: 'showFiles',
            suggest: const MonacoSuggestOptions(showFiles: false),
            hidden: <CompletionItemKind>[CompletionItemKind.file],
          ),
          (
            name: 'showReferences',
            suggest: const MonacoSuggestOptions(showReferences: false),
            hidden: <CompletionItemKind>[CompletionItemKind.reference],
          ),
          (
            name: 'showFolders',
            suggest: const MonacoSuggestOptions(showFolders: false),
            hidden: <CompletionItemKind>[CompletionItemKind.folder],
          ),
          (
            name: 'showTypeParameters',
            suggest: const MonacoSuggestOptions(showTypeParameters: false),
            hidden: <CompletionItemKind>[CompletionItemKind.typeParameter],
          ),
          (
            name: 'showSnippets',
            suggest: const MonacoSuggestOptions(showSnippets: false),
            hidden: <CompletionItemKind>[CompletionItemKind.snippet],
          ),
          (
            name: 'showUsers',
            suggest: const MonacoSuggestOptions(showUsers: false),
            hidden: <CompletionItemKind>[CompletionItemKind.user],
          ),
          (
            name: 'showIssues',
            suggest: const MonacoSuggestOptions(showIssues: false),
            hidden: <CompletionItemKind>[CompletionItemKind.issue],
          ),
        ];
    for (final ({
      String name,
      MonacoSuggestOptions suggest,
      List<CompletionItemKind> hidden,
    })
    entry
        in cases) {
      test('${entry.name}: false hides exactly its kind', () {
        expect(
          hiddenCompletionKinds(_withSuggest(entry.suggest)).toList(),
          entry.hidden,
        );
      });
    }

    test('defaults hide nothing (`show*` defaults are all true)', () {
      expect(hiddenCompletionKinds(MonacoEditorOptions.defaults), isEmpty);
    });

    // `createSuggestFilter` (`suggestModel.ts:678-712`) has no toggle for
    // `Tool` (`languages.ts:381`): tool-kind items are kept even when every
    // other kind's `show*` option is false.
    test('Tool is never hidden (no show* toggle upstream)', () {
      final Set<CompletionItemKind> hidden = hiddenCompletionKinds(
        MonacoEditorOptions(
          suggest: const MonacoSuggestOptions(
            showMethods: false,
            showFunctions: false,
            showConstructors: false,
            showFields: false,
            showVariables: false,
            showClasses: false,
            showStructs: false,
            showInterfaces: false,
            showModules: false,
            showProperties: false,
            showEvents: false,
            showOperators: false,
            showUnits: false,
            showValues: false,
            showConstants: false,
            showEnums: false,
            showEnumMembers: false,
            showKeywords: false,
            showWords: false,
            showColors: false,
            showFiles: false,
            showReferences: false,
            showFolders: false,
            showTypeParameters: false,
            showSnippets: false,
            showUsers: false,
            showIssues: false,
          ),
        ),
      );
      expect(hidden, isNot(contains(CompletionItemKind.tool)));
      // Every other kind maps to a `show*` toggle.
      expect(hidden.length, CompletionItemKind.values.length - 1);
    });

    // `createSuggestFilter`: `snippetSuggestions === 'none'` adds `Snippet`
    // to the filter independently of `showSnippets`.
    test('snippetSuggestions none hides snippets', () {
      final MonacoEditorOptions options = MonacoEditorOptions(
        snippetSuggestions: MonacoSnippetSuggestions.none,
      );
      expect(hiddenCompletionKinds(options), <CompletionItemKind>{
        CompletionItemKind.snippet,
      });
    });
  });

  // `proposeSuggestionItems`/`provideSuggestionItems`: filtered kinds never
  // reach the merged list, so they cannot influence sorting or selection.
  test('hidden kinds are dropped from the merged list', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(label: 'alpha', kind: CompletionItemKind.method),
        const CompletionItem(label: 'beta', kind: CompletionItemKind.function),
      ]),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      languageId: 'dart',
    );
    controller.options = MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      suggest: const MonacoSuggestOptions(showMethods: false),
    );
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    final List<CompletionItem> items = list!.items;
    expect(items.map((CompletionItem item) => item.kind).toList(),
        <CompletionItemKind>[CompletionItemKind.function]);
    controller.dispose();
  });

  // `provideSuggestionItems`: `!options.showDeprecated &&
  // suggestion.tags.includes(CompletionItemTag.Deprecated)` skips the item.
  test('showDeprecated false drops deprecated items', () async {
    final CompletionService service = CompletionService();
    service.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _ItemsProvider(<CompletionItem>[
        const CompletionItem(label: 'alpha', deprecated: true),
        const CompletionItem(label: 'beta'),
      ]),
    );
    final MonacoEditorController controller = MonacoEditorController(
      text: 'a',
      languageId: 'dart',
    );
    controller.options = MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
      suggest: const MonacoSuggestOptions(showDeprecated: false),
    );
    final CompletionList? hidden = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    expect(hidden!.items.single.label, 'beta');

    // The default (`showDeprecated: true`) keeps the item.
    controller.options = MonacoEditorOptions(
      wordBasedSuggestions: MonacoWordBasedSuggestions.off,
    );
    final CompletionList? kept = await service.provideCompletions(
      controller: controller,
      position: const Position(1, 2),
    );
    expect(kept!.items.length, 2);
    controller.dispose();
  });

  // `WordBasedCompletionItemProvider` returns `range: { insert, replace }`:
  // `insert` ends at the cursor, `replace` at the word end. `insertMode`
  // `insert`/`replace` needs both ends on the item.
  test('word based items carry insert and replace ranges', () async {
    final CompletionService service = CompletionService();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'bar\nfoo',
      languageId: 'dart',
    );
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(2, 2),
      includeWordBasedSuggestions: true,
    );
    final CompletionItem item = list!.items.single;
    expect(item.label, 'bar');
    final Range replace = item.range!;
    expect(<int>[
      replace.startLineNumber,
      replace.startColumn,
      replace.endLineNumber,
      replace.endColumn,
    ], <int>[2, 1, 2, 4]);
    final Range insert = item.insertRange!;
    expect(<int>[
      insert.startLineNumber,
      insert.startColumn,
      insert.endLineNumber,
      insert.endColumn,
    ], <int>[2, 1, 2, 2]);
    controller.dispose();
  });

  // `editor.suggest.showWords: false` hides the word-based provider's `Text`
  // items too (it is a regular provider upstream).
  test('showWords false hides word based suggestions', () async {
    final CompletionService service = CompletionService();
    final MonacoEditorController controller = MonacoEditorController(
      text: 'bar\nfoo',
      languageId: 'dart',
    );
    controller.options = MonacoEditorOptions(
      suggest: const MonacoSuggestOptions(showWords: false),
    );
    final CompletionList? list = await service.provideCompletions(
      controller: controller,
      position: const Position(2, 2),
      includeWordBasedSuggestions: true,
    );
    expect(list, isNull);
    controller.dispose();
  });

  // `editorOptions.ts` defaults (`EditorSuggest` constructor) plus the typed
  // round trip: a non-default value must survive `optionValue('suggest')`.
  test('suggest options expose the upstream fields', () {
    final MonacoEditorOptions options = MonacoEditorOptions(
      suggest: const MonacoSuggestOptions(
        insertMode: MonacoSuggestInsertMode.replace,
        showMethods: false,
        showDeprecated: false,
      ),
    );
    final Map<String, Object?> value =
        options.optionValue('suggest')! as Map<String, Object?>;
    expect(value['insertMode'], 'replace');
    expect(value['showMethods'], isFalse);
    expect(value['showDeprecated'], isFalse);
    // Every upstream `show*` key is present, so a user supplied value can never
    // fall back to the registry default by accident.
    expect(
      value.keys,
      containsAll(<String>[
        'showFunctions',
        'showConstructors',
        'showFields',
        'showVariables',
        'showClasses',
        'showStructs',
        'showInterfaces',
        'showModules',
        'showProperties',
        'showEvents',
        'showOperators',
        'showUnits',
        'showValues',
        'showConstants',
        'showEnums',
        'showEnumMembers',
        'showKeywords',
        'showWords',
        'showColors',
        'showFiles',
        'showReferences',
        'showFolders',
        'showTypeParameters',
        'showSnippets',
        'showUsers',
        'showIssues',
      ]),
    );
  });

  // `copyWith`/`==` must see the new fields (they are part of the option
  // object upstream, so a changed value has to invalidate the old options).
  test('copyWith and equality include the suggest fields', () {
    const MonacoSuggestOptions base = MonacoSuggestOptions();
    final MonacoSuggestOptions changed = base.copyWith(
      insertMode: MonacoSuggestInsertMode.replace,
      showClasses: false,
    );
    expect(changed == base, isFalse);
    expect(changed.insertMode, MonacoSuggestInsertMode.replace);
    expect(changed.showClasses, isFalse);
    expect(
      const MonacoSuggestOptions() == const MonacoSuggestOptions(),
      isTrue,
    );
  });
}
