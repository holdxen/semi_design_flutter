// The snippet-choice completion provider of upstream
// `SnippetController2.insert` (`snippetController2.ts:165-220`) and the
// `enable()` / `disable()` holder `_handleChoice` drives (`:261-296`).
//
// Reference: VS Code `src/vs/editor` (checkout bfbf12b35b9 = 1.148.0):
//
//   * `snippetController2.ts:165-220` — while the inserted session
//     `hasChoice`, the controller builds one `CompletionItemProvider`
//     (`_debugDisplayName: 'snippetChoiceCompletions'`) that returns one
//     `CompletionItem` per `activeChoice.choice.options[i]`
//     (`kind: CompletionItemKind.Value`, `label`/`insertText` = option,
//     `sortText: 'a'.repeat(i + 1)`, `range: activeChoice.range`,
//     `filterText: ${word}_${option}` when the choice range already holds one
//     of the options, and `command: jumpToNextSnippetPlaceholder`), and an
//     `enable()` / `disable()` pair that registers it in
//     `languageFeaturesService.completionProvider` with the model's selector
//     (`language`/`pattern`/`scheme`/`exclusive: true`, `:211-215`).
//   * `snippetController2.ts:261-296` `_handleChoice` — the provider is
//     registered only while an `activeChoice` exists and is re-shown only
//     when the active choice *instance* changes (`_currentChoice !==
//     activeChoice.choice`, `:277`); the suggest list is opened through
//     `showSimpleSuggestions(editor, provider)` (`:283-287`), i.e.
//     `SuggestController.triggerSuggest(onlyFrom: {provider}, auto: false,
//     noFilter: true)` (`suggest.ts:434-438`, `suggestController.ts:598-607`).
//   * `snippetController2.ts:301-303` `cancel()` — `_currentChoice` is
//     cleared and the registration is disposed with `_snippetListener`.
//
// The holder lives on the controller (upstream's contribution is editor
// scoped) and reads the session through a callback, so it always serves the
// controller-owned `MonacoEditorController.activeSnippetSession`.

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'code_lens.dart' show MonacoCommand;
import 'completion.dart';
import 'language_features.dart';
import 'snippet_session.dart';

/// The active choice of a snippet session: the options of the tab stop's
/// first placeholder plus the document range those options occupy.
typedef SnippetChoice = ({List<String> options, Range range});

/// Upstream `_choiceCompletions` (`snippetController2.ts:75,220`): the
/// `snippetChoiceCompletions` provider plus the `enable()` / `disable()` pair
/// that registers it in the completion registry while a choice is active.
class SnippetChoiceCompletions {
  SnippetChoiceCompletions({
    // The public parameter names keep the upstream wording of the holder's
    // two dependencies (see `SnippetSession`'s constructor for the same rule).
    // ignore: prefer_initializing_formals
    required MonacoEditorController controller,
    // ignore: prefer_initializing_formals
    required SnippetSession? Function() session,
    // ignore: prefer_initializing_formals
  }) : _controller = controller,
       // ignore: prefer_initializing_formals
       _session = session;

  /// Upstream `_debugDisplayName: 'snippetChoiceCompletions'`
  /// (`snippetController2.ts:169`).
  static const String debugDisplayName = 'snippetChoiceCompletions';

  final MonacoEditorController _controller;
  final SnippetSession? Function() _session;

  MonacoDisposable? _registration;

  /// The provider as registered by [enable]; the widget restricts a suggest
  /// request to it the way upstream `showSimpleSuggestions` passes it as
  /// `onlyFrom` (`suggest.ts:434-438`).
  late final CompletionProvider provider = _SnippetChoiceProvider(this);

  /// Whether the provider is currently registered in the completion registry
  /// (`isRegistered` in the upstream `enable` / `disable` closure, `:196-216`).
  bool get isRegistered => _registration != null;

  /// The session this holder serves (the controller-owned snippet session).
  SnippetSession? get session => _session();

  MonacoEditorController get controller => _controller;

  /// Upstream `enable()` (`snippetController2.ts:199-208`): registers the
  /// provider for the model's language with `exclusive: true`, once.
  ///
  /// The port's `LanguageSelector` models `pattern`/`scheme` only against a
  /// document URI the port does not carry on the controller's [Document], so
  /// the registration matches on the language id alone (the port's completion
  /// request is scoped to one document anyway). `exclusive` is kept for
  /// parity; the widget reproduces upstream's exclusive takeover by
  /// restricting every request to this provider while it is registered.
  void enable() {
    if (_registration != null) return;
    final CompletionService? service = _controller.completionService;
    if (service == null) return;
    _registration = service.registry.register(
      selector: LanguageSelector.language(
        _controller.languageId,
        exclusive: true,
      ),
      provider: provider,
    );
  }

  /// Upstream `disable()` (`snippetController2.ts:197-199`): disposes the
  /// registration; a later [enable] registers a fresh one.
  void disable() {
    final MonacoDisposable? registration = _registration;
    _registration = null;
    registration?.call();
  }

  /// Upstream `SnippetSession.activeChoice` (`snippetSession.ts:274-291`):
  /// the *first* placeholder of the active tab-stop group when it is a
  /// choice, with the document range of that placeholder.
  SnippetChoice? get activeChoice {
    final SnippetSession? session = _session();
    if (session == null) return null;
    final List<String> options = session.activeChoices;
    if (options.isEmpty) return null;
    final Range? range = session.activeChoiceRange;
    if (range == null) return null;
    return (options: options, range: range);
  }
}

/// Port of the `provideCompletionItems` closure of upstream's
/// `snippetChoiceCompletions` provider (`snippetController2.ts:170-194`).
class _SnippetChoiceProvider implements CompletionProvider {
  _SnippetChoiceProvider(this._holder);

  final SnippetChoiceCompletions _holder;

  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async {
    final SnippetSession? session = _holder.session;
    // `:171-173`: only while the served session exists, on the controller's
    // own model, and for the position the cursor is at right now.
    if (session == null ||
        !identical(model, _holder.controller.model) ||
        _holder.controller.primarySelection.getPosition() != position) {
      return null;
    }
    final SnippetChoice? activeChoice = _holder.activeChoice;
    // `:174-177`: no active choice (or an empty option list) yields nothing.
    if (activeChoice == null || activeChoice.options.isEmpty) return null;
    final String word = model.getValueInRange(activeChoice.range);
    // `:178`: when the choice range already holds one of the options (the
    // initial state — the first option is what the snippet inserted), every
    // item's `filterText` is prefixed with the current word so that the
    // suggest widget keeps all options while the word matches only one of
    // them (`completionModel.ts:199-216` scores `filterText` against the
    // word).
    final bool isAnyOfOptions = activeChoice.options.any(
      (String option) => option == word,
    );
    final List<CompletionItem> suggestions = <CompletionItem>[
      for (int i = 0; i < activeChoice.options.length; i++)
        CompletionItem(
          kind: CompletionItemKind.value,
          label: activeChoice.options[i],
          insertText: activeChoice.options[i],
          sortText: 'a' * (i + 1),
          range: activeChoice.range,
          filterText: isAnyOfOptions
              ? '${word}_${activeChoice.options[i]}'
              : null,
          command: const MonacoCommand(
            id: 'jumpToNextSnippetPlaceholder',
            title: 'Go to next placeholder...',
          ),
        ),
    ];
    return CompletionList(items: suggestions);
  }
}
