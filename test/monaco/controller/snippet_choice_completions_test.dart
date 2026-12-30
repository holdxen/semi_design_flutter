// Upstream-derived tests for the snippet-choice completion provider and its
// `inSnippetChoice` wiring (MON-F-54, wave 176).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `contrib/snippet/browser/snippetController2.ts:165-220` — an inserted
//     session with `hasChoice` gets a `CompletionItemProvider`
//     (`_debugDisplayName: 'snippetChoiceCompletions'`) returning one
//     `CompletionItem` per option (`kind: Value`, `label`/`insertText` = option,
//     `sortText: 'a'.repeat(i + 1)`, `range: activeChoice.range`, `filterText`
//     `${word}_${option}` while the range holds an option, `command:
//     jumpToNextSnippetPlaceholder`) registered with
//     `languageFeaturesService.completionProvider` (`enable()`, `:199-216`);
//   * `:261-296` `_handleChoice` — registers while an `activeChoice` exists,
//     unregisters when it leaves, and re-shows only when the choice instance
//     changed (`_currentChoice !== activeChoice.choice`);
//   * `:301-303` `cancel()` — `_currentChoice = undefined` and the
//     registration is disposed with `_snippetListener.clear()`;
//   * `:348-357` `jumpToNextSnippetPlaceholder` — the `EditorCommand` behind
//     the accepted item's `command` (`InSnippetMode && HasNextTabstop`);
//   * `snippetSession.ts:274-296` / `:804-815` — `activeChoice` /
//     `hasChoice` look at the *first* placeholder of the active group of the
//     first snippet only;
//   * `contrib/suggest/browser/suggest.ts:214-335` `provideSuggestionItems`
//     and `suggestController.ts:598-607` `triggerSuggest(onlyFrom, auto,
//     noFilter)` — `providerFilter` keeps only the listed providers and
//     `noFilter` passes an empty `kindFilter`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/command_catalog.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/code_lens.dart'
    show MonacoCommand;
import 'package:semi_design_flutter/src/monaco/language/completion.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet_session.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/selection.dart';

CancellationToken _token() => (CancellationTokenSource()..token).token;

({MonacoEditorController controller, CompletionService service}) _controller({
  String text = '',
}) {
  final MonacoEditorController controller = MonacoEditorController(text: text);
  addTearDown(controller.dispose);
  final CompletionService service = CompletionService();
  controller.completionService = service;
  return (controller: controller, service: service);
}

bool _contextKey(MonacoEditorController controller, String key) {
  final ContextKeyService context = ContextKeyService(<String, Object?>{});
  controller.applyContextKeys(context);
  return context.get(key) == true;
}

/// A second provider, so a `providerFilter` request can be told apart from an
/// unfiltered one.
class _OtherProvider implements CompletionProvider {
  int requests = 0;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    requests++;
    return const CompletionList(
      items: <CompletionItem>[
        CompletionItem(label: 'other', insertText: 'other'),
      ],
    );
  }
}

void main() {
  group('snippetChoiceCompletions registration (snippetController2.ts:165-220)', () {
    test(
      'a choice snippet registers the provider and sets inSnippetChoice',
      () {
        final ({MonacoEditorController controller, CompletionService service})
        h = _controller();
        expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
        expect(h.controller.snippetChoiceCompletionProvider, isNull);

        h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');

        expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
        final CompletionProvider? provider =
            h.controller.snippetChoiceCompletionProvider;
        expect(provider, isNotNull);
        expect(
          h.service.registry.providersFor('plaintext'),
          contains(provider),
          reason: 'the provider is registered in the completion registry',
        );
        expect(
          _contextKey(h.controller, 'inSnippetChoice'),
          isTrue,
          reason: 'SnippetController2.InSnippetChoice (`:62`, `:275-276`)',
        );
      },
    );

    test('a snippet without a choice never registers the provider', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1:plain}-${2:tail}$0');

      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
      expect(h.controller.snippetChoiceCompletionProvider, isNull);
      expect(_contextKey(h.controller, 'inSnippetChoice'), isFalse);
      expect(h.controller.activeSnippetSession!.hasChoice, isFalse);
    });

    test(
      'the provider answers with one item per option in source order',
      () async {
        final ({MonacoEditorController controller, CompletionService service})
        h = _controller();
        final SnippetSession session = h.controller.insertSnippet(
          r'${1|one,two,three|}-${2:tail}$0',
        );
        final CompletionProvider provider =
            h.controller.snippetChoiceCompletionProvider!;
        final Range? choiceRange = session.activeChoiceRange;
        expect(choiceRange, isNotNull);

        final CompletionList? list = await provider.provideCompletionItems(
          h.controller.model,
          h.controller.primarySelection.getPosition(),
          _token(),
        );

        expect(list, isNotNull);
        final List<CompletionItem> items = list!.items;
        expect(items.map((CompletionItem i) => i.label), <String>[
          'one',
          'two',
          'three',
        ]);
        expect(items.map((CompletionItem i) => i.insertText), <String>[
          'one',
          'two',
          'three',
        ]);
        expect(
          items.map((CompletionItem i) => i.kind),
          everyElement(CompletionItemKind.value),
        );
        // `sortText: 'a'.repeat(i + 1)` (`:186`) keeps the source order after
        // the `defaultComparator` sort (`suggest.ts:345-357`).
        expect(items.map((CompletionItem i) => i.sortText), <String>[
          'a',
          'aa',
          'aaa',
        ]);
        // The inserted first option is what the choice range holds, so every
        // item carries `filterText: ${word}_${option}` (`:188`).
        expect(items.map((CompletionItem i) => i.filterText), <String>[
          'one_one',
          'one_two',
          'one_three',
        ]);
        expect(
          items.map((CompletionItem i) => i.range),
          everyElement(choiceRange),
          reason: 'range: activeChoice.range (`:187`)',
        );
        expect(
          items.map((CompletionItem i) => i.command),
          everyElement(
            const MonacoCommand(
              id: 'jumpToNextSnippetPlaceholder',
              title: 'Go to next placeholder...',
            ),
          ),
          reason: 'command: jumpToNextSnippetPlaceholder (`:190-193`)',
        );
      },
    );

    test('the provider answers only at the current cursor position', () async {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
      final CompletionProvider provider =
          h.controller.snippetChoiceCompletionProvider!;

      expect(
        await provider.provideCompletionItems(
          h.controller.model,
          const Position(1, 99),
          _token(),
        ),
        isNull,
        reason: 'Position.equals(editor.getPosition(), position) (`:171-173`)',
      );
      expect(
        await provider.provideCompletionItems(
          h.controller.model,
          h.controller.primarySelection.getPosition(),
          _token(),
        ),
        isNotNull,
      );
    });

    test('leaving the choice unregisters the provider', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
      final CompletionProvider provider =
          h.controller.snippetChoiceCompletionProvider!;

      // Tab (upstream `jumpToNextSnippetPlaceholder`) to the non-choice group.
      h.controller.jumpToNextSnippetPlaceholder();

      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
      expect(
        h.service.registry.providersFor('plaintext'),
        isNot(contains(provider)),
        reason: 'disable() disposed the registration (`:197-199`)',
      );
      // The holder itself survives, like upstream's `_choiceCompletions`
      // (only `insert`/`cancel` replace or drop it, `:165-220,301-303`).
      expect(h.controller.snippetChoiceCompletionProvider, same(provider));
      expect(_contextKey(h.controller, 'inSnippetChoice'), isFalse);
      expect(_contextKey(h.controller, 'inSnippetMode'), isTrue);
    });

    test('ending the session unregisters the provider', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1|one,two,three|}-${2:tail}$0');
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);

      h.controller.executeCommand('leaveSnippet');

      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
      expect(h.controller.snippetChoiceCompletionProvider, isNull);
      expect(_contextKey(h.controller, 'inSnippetChoice'), isFalse);
      expect(_contextKey(h.controller, 'inSnippetMode'), isFalse);
    });

    test('the choice registration follows a second insertSnippet', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1|one,two|}-$0');
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
      final int before = h.service.registry.providersFor('plaintext').length;

      h.controller.insertSnippet(r'${1|alpha,beta|}-$0');

      // `_doInsert` clears the listener first (`:140-142`), so exactly one
      // choice registration is alive — never two.
      expect(h.service.registry.providersFor('plaintext'), hasLength(before));
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
      expect(
        h.service.registry.providersFor('plaintext'),
        contains(h.controller.snippetChoiceCompletionProvider),
      );
    });
  });

  group('_handleChoice show/no-show (snippetController2.ts:261-296)', () {
    test('the show hook runs once per choice instance', () async {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      int shows = 0;
      h.controller.onShowSnippetChoiceSuggestions = () => shows++;

      h.controller.insertSnippet(r'${1|one,two|}-${2|alpha,beta|}$0');
      await Future<void>.delayed(Duration.zero);
      expect(shows, 1, reason: 'a choice became active (`:281-287`)');

      // A selection change inside the same choice does not re-show
      // (`_currentChoice !== activeChoice.choice`, `:277`).
      h.controller.setSelections(<Selection>[
        Selection.collapsed(const Position(1, 3)),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(shows, 1);
      expect(_contextKey(h.controller, 'inSnippetChoice'), isTrue);

      // Tab to the second choice group: a *different* choice instance shows.
      h.controller.jumpToNextSnippetPlaceholder();
      await Future<void>.delayed(Duration.zero);
      expect(shows, 2);

      // Tab off the choice: unregistered, no further show.
      h.controller.jumpToNextSnippetPlaceholder();
      await Future<void>.delayed(Duration.zero);
      expect(shows, 2);
      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
    });

    test('the hook is not called when no view asked for it', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.insertSnippet(r'${1|one,two|}-$0');
      expect(h.controller.onShowSnippetChoiceSuggestions, isNull);
      expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
    });

    test(
      'word typing inside the choice keeps the session and refilters',
      () async {
        // `snippetController2.ts:178,188`: `filterText` is only prefixed with
        // `${word}_` while the choice range holds one of the options. Typing a
        // non-option over the selected option (the editor replaces the
        // selection) drops the prefix, so the suggest widget scores the labels
        // against the typed word instead — the session itself stays in snippet
        // mode with `inSnippetChoice` true (`_updateState`, `:248-251`).
        final ({MonacoEditorController controller, CompletionService service})
        h = _controller();
        int shows = 0;
        h.controller.onShowSnippetChoiceSuggestions = () => shows++;
        final SnippetSession session = h.controller.insertSnippet(
          r'${1|one,two,three|}-${2:tail}$0',
        );
        await Future<void>.delayed(Duration.zero);
        expect(shows, 1);

        h.controller.applyTextInput(
          't-tail',
          selectionAnchorOffset: 1,
          selectionExtentOffset: 1,
          closeUndoGroup: true,
          captureOvertyping: false,
        );
        await Future<void>.delayed(Duration.zero);

        expect(h.controller.value, 't-tail');
        expect(session.modeState.inSnippetMode, isTrue);
        expect(session.modeState.inSnippetChoice, isTrue);
        expect(h.controller.snippetChoiceCompletionsRegistered, isTrue);
        // The same choice instance is active, so `_handleChoice` does not
        // re-show (`:277`).
        expect(shows, 1);

        final CompletionList? list = await h
            .controller
            .snippetChoiceCompletionProvider!
            .provideCompletionItems(
              h.controller.model,
              h.controller.primarySelection.getPosition(),
              _token(),
            );
        expect(list!.items.map((CompletionItem i) => i.label), <String>[
          'one',
          'two',
          'three',
        ]);
        expect(
          list.items.map((CompletionItem i) => i.filterText),
          everyElement(isNull),
          reason: 'isAnyOfOptions is false once the range holds `t` (`:178`)',
        );
      },
    );
  });

  group('jumpToNextSnippetPlaceholder (snippetController2.ts:348-357)', () {
    test('is registered with the upstream precondition metadata', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      expect(
        h.controller.isCommandRegistered('jumpToNextSnippetPlaceholder'),
        isTrue,
      );
      expect(
        h.controller.registeredCommandIds,
        contains('jumpToNextSnippetPlaceholder'),
      );
      final MonacoCommandMetadata? metadata = MonacoCommandCatalog.builtIn
          .metadataFor('jumpToNextSnippetPlaceholder');
      expect(metadata, isNotNull, reason: 'catalog metadata for the command');
      expect(metadata!.when, 'inSnippetMode && hasNextTabstop');
      expect(metadata.category, isNotEmpty);
      expect(metadata.title, isNotEmpty);
    });

    test('no-ops outside snippet mode and advances inside it', () {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.controller.jumpToNextSnippetPlaceholder();
      expect(h.controller.activeSnippetSession, isNull);

      final SnippetSession session = h.controller.insertSnippet(
        r'${1|one,two,three|}-${2:tail}$0',
      );
      expect(session.modeState.inSnippetMode, isTrue);

      h.controller.jumpToNextSnippetPlaceholder();
      expect(session.modeState.inSnippetMode, isTrue);
      expect(session.modeState.inSnippetChoice, isFalse);
      expect(h.controller.primarySelection, Selection(1, 5, 1, 9));
    });
  });

  group('CompletionService providerFilter/noFilter (suggest.ts:214-335)', () {
    test('providerFilter keeps only the choice provider', () async {
      final ({MonacoEditorController controller, CompletionService service}) h =
          _controller();
      h.service.registry.register(
        selector: const LanguageSelector.language('plaintext'),
        provider: _OtherProvider(),
      );
      h.controller.insertSnippet(r'${1|one,two,three|}-$0');
      final CompletionProvider choice =
          h.controller.snippetChoiceCompletionProvider!;
      final Position position = h.controller.primarySelection.getPosition();

      final CompletionList? all = await h.service.provideCompletions(
        controller: h.controller,
        position: position,
      );
      expect(
        all!.items.map((CompletionItem i) => i.label),
        <String>['one', 'two', 'three'],
        reason:
            'the choice provider is registered with `exclusive: true` '
            '(`snippetController2.ts:208-214`), so a matching exclusive '
            'selector takes the registry over: every other entry scores 0 '
            '(`languageFeatureRegistry.ts:191-200`) and an unfiltered '
            'request answers with the choice items only — this is the '
            'candidate path the service now scores, the legacy language-id '
            'path ignored `exclusive`',
      );

      final CompletionList? filtered = await h.service.provideCompletions(
        controller: h.controller,
        position: position,
        providerFilter: <CompletionProvider>{choice},
        noFilter: true,
        includeWordBasedSuggestions: true,
      );
      expect(filtered!.items.map((CompletionItem i) => i.label), <String>[
        'one',
        'two',
        'three',
      ]);

      // Ending the choice disposes the exclusive registration
      // (`snippetController2.ts:197-199`) and every provider is asked again.
      h.controller.jumpToNextSnippetPlaceholder();
      expect(h.controller.snippetChoiceCompletionsRegistered, isFalse);
      final CompletionList? after = await h.service.provideCompletions(
        controller: h.controller,
        position: h.controller.primarySelection.getPosition(),
      );
      expect(
        after!.items.map((CompletionItem i) => i.label),
        contains('other'),
        reason:
            'an unfiltered request asks every provider once the '
            'exclusive registration is gone',
      );
    });
  });
}
