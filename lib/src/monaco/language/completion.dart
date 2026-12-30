// Completion providers and the feature service that merges them.
//
// The item/list shapes are a subset of Monaco's `CompletionItem` /
// `CompletionList`; the UI suggest widget is intentionally not part of this
// file. Providers are selected through a LanguageFeatureRegistry and all
// matching providers are consulted (Monaco merges completion lists), with a
// failing provider skipped rather than taking down the whole request.
//
// The merge mirrors upstream `provideSuggestionItems` in
// `contrib/suggest/browser/suggest.ts`:
//  * items of provider lists are concatenated in provider priority order;
//  * the snippet kind is dropped when `editor.suggest.showSnippets` is false
//    or `editor.snippetSuggestions` is `none` (`kindFilter`);
//  * word-based suggestions from the current document are appended when
//    `editor.wordBasedSuggestions` asks for them (upstream
//    `WordBasedCompletionItemProvider` in `browser/services/editorWorkerService.ts`);
//  * the resulting list is sorted by `sortText`, then label, then kind — with
//    snippet items moved to the top/bottom when `editor.snippetSuggestions` is
//    `top`/`bottom` (`getSuggestionComparator`).
// Filtering *scores* stay in the suggest widget, which is where upstream's
// `CompletionModel` scores against the word typed so far.
import '../controller/editor_options.dart';
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'code_lens.dart' show MonacoCommand;
import 'document_highlight.dart' show WordAtPosition, defaultWordPattern;
import 'formatting.dart' show MonacoTextEdit;
import 'language_features.dart';

// `wordBasedSuggestions` suggestion limit (`$textualSuggest`).
const int _wordBasedSuggestionsLimit = 10000;

/// `CompletionItemKind` (`common/languages.ts:350-383`): all 29 upstream kinds,
/// including `Tool` (`languages.ts:381`, codicon `tools` via
/// `CompletionItemKinds.byKind`, `:419`).
///
/// The Dart declaration order is the port's existing order and is kept because
/// `suggest_memory_codec.dart` serialises the enum index of remembered items;
/// it is *not* upstream's numeric order (Method=0 … Text=18, Color=19 … User=25,
/// Issue=26, Tool=27, Snippet=28 "highest value (used for compare!)"). Anything
/// that depends on upstream's numeric ordering, such as
/// [CompletionService.defaultCompletionItemComparator]'s kind tie-break, uses
/// [completionItemKindOrder].
enum CompletionItemKind {
  text,
  method,
  function,
  constructor,
  field,
  variable,
  class_,
  interface,
  module,
  property,
  unit,
  value,
  enum_,
  keyword,
  snippet,
  color,
  file,
  reference,
  customcolor,
  folder,
  enumMember,
  constant,
  struct,
  event,
  operator,
  typeParameter,
  user,
  issue,
  tool,
}

/// `CompletionItemInsertTextRule` (`common/languages.ts:534-547`): bit flags
/// applied to a [CompletionItem.insertText] when it is accepted.
///
/// * [keepWhitespace] — do not adjust the indentation of multiline insert
///   text to the current line (`suggestController.ts` passes
///   `adjustWhitespace: !(insertTextRules & KeepWhitespace)` to
///   `snippetController.insert`);
/// * [insertAsSnippet] — `insertText` is a snippet template and is parsed
///   instead of being escaped and inserted literally.
abstract final class CompletionItemInsertTextRule {
  static const int none = 0;

  /// Adjust whitespace/indentation of multiline insert texts to match the
  /// current line indentation (upstream `KeepWhitespace = 0b001`).
  static const int keepWhitespace = 0x1;

  /// `insertText` is a snippet (upstream `InsertAsSnippet = 0b100`).
  static const int insertAsSnippet = 0x4;
}

/// LSP `InsertTextMode` (`CompletionItem.insertTextMode`, LSP 3.16):
/// `asIs = 1`, `adjustIndentation = 2`.
///
/// VS Code's core `CompletionItem` (`common/languages.ts:558-648`) has no
/// `insertTextMode` field and Monaco's `CompletionAdapter`
/// (`lspLanguageFeatures.ts:194-226`) does not read the LSP field, so the
/// accept path's whitespace handling stays driven by
/// [CompletionItem.insertTextRules]'s `KeepWhitespace` bit, exactly like
/// upstream. The port carries the typed value so adapters can forward it.
enum CompletionItemInsertTextMode {
  asIs(1),
  adjustIndentation(2);

  const CompletionItemInsertTextMode(this.lspValue);

  final int lspValue;

  /// Parses the LSP numeric value (`1` = asIs, `2` = adjustIndentation);
  /// anything else is treated as omitted (`null`).
  static CompletionItemInsertTextMode? fromLspValue(int? value) {
    switch (value) {
      case 1:
        return CompletionItemInsertTextMode.asIs;
      case 2:
        return CompletionItemInsertTextMode.adjustIndentation;
      default:
        return null;
    }
  }
}

/// Upstream `CompletionItemKind` numeric value (`common/languages.ts:350-383`),
/// used by `defaultComparator`'s kind tie-break (`suggest.ts:354-357`).
int completionItemKindOrder(CompletionItemKind kind) {
  switch (kind) {
    case CompletionItemKind.method:
      return 0;
    case CompletionItemKind.function:
      return 1;
    case CompletionItemKind.constructor:
      return 2;
    case CompletionItemKind.field:
      return 3;
    case CompletionItemKind.variable:
      return 4;
    case CompletionItemKind.class_:
      return 5;
    case CompletionItemKind.struct:
      return 6;
    case CompletionItemKind.interface:
      return 7;
    case CompletionItemKind.module:
      return 8;
    case CompletionItemKind.property:
      return 9;
    case CompletionItemKind.event:
      return 10;
    case CompletionItemKind.operator:
      return 11;
    case CompletionItemKind.unit:
      return 12;
    case CompletionItemKind.value:
      return 13;
    case CompletionItemKind.constant:
      return 14;
    case CompletionItemKind.enum_:
      return 15;
    case CompletionItemKind.enumMember:
      return 16;
    case CompletionItemKind.keyword:
      return 17;
    case CompletionItemKind.text:
      return 18;
    case CompletionItemKind.color:
      return 19;
    case CompletionItemKind.file:
      return 20;
    case CompletionItemKind.reference:
      return 21;
    case CompletionItemKind.customcolor:
      return 22;
    case CompletionItemKind.folder:
      return 23;
    case CompletionItemKind.typeParameter:
      return 24;
    case CompletionItemKind.user:
      return 25;
    case CompletionItemKind.issue:
      return 26;
    case CompletionItemKind.tool:
      return 27;
    case CompletionItemKind.snippet:
      return 28;
  }
}

class CompletionItem {
  const CompletionItem({
    required this.label,
    this.insertText,
    this.detail,
    this.documentation,
    this.kind = CompletionItemKind.text,
    this.sortText,
    this.filterText,
    this.commitCharacters = const <String>[],
    this.range,
    this.insertRange,
    this.deprecated = false,
    this.preselect = false,
    this.insertTextRules = CompletionItemInsertTextRule.none,
    this.additionalTextEdits = const <MonacoTextEdit>[],
    this.command,
    this.data,
    this.insertTextMode,
  });

  final String label;
  final String? insertText;
  final String? detail;
  final String? documentation;
  final CompletionItemKind kind;
  final String? sortText;
  final String? filterText;
  final List<String> commitCharacters;

  /// `CompletionItem.range`: the edit start and the *replace* end
  /// (`item.editReplaceEnd` in `suggest.ts`). Providers that do not supply a
  /// range use the word at the cursor, which the widget derives on accept.
  final Range? range;

  /// Upstream `CompletionItem.range.insert` (`item.editInsertEnd`): only
  /// `{insert, replace}` items differ there. `editor.suggest.insertMode`
  /// decides which end the accepted edit reaches (`insert` stops here,
  /// `replace` runs on to [range]'s end). `null` means the legacy single
  /// range, whose insert and replace ends are identical (`suggest.ts`
  /// constructor normalisation).
  final Range? insertRange;

  /// `CompletionItem.tags` containing `CompletionItemTag.Deprecated`; dropped
  /// when `editor.suggest.showDeprecated` is false
  /// (`provideSuggestionItems` in `suggest.ts`).
  final bool deprecated;

  /// `CompletionItem.preselect`: when true the item is pre-selected (among the
  /// top-scored items) while the suggest list shows
  /// (`Memory.select` in `contrib/suggest/browser/suggestMemory.ts`).
  final bool preselect;

  /// `CompletionItem.insertTextRules` (`common/languages.ts:534-547`).
  ///
  /// * [CompletionItemInsertTextRule.insertAsSnippet] expands a snippet
  ///   template regardless of [kind]; a `CompletionItemKind.snippet` item is
  ///   still expanded for compatibility with providers that model snippets
  ///   through the kind alone;
  /// * [CompletionItemInsertTextRule.keepWhitespace] turns off the multiline
  ///   indentation adjustment that `suggestController._insertSuggestion`
  ///   requests through `snippetController.insert({adjustWhitespace: …})`.
  final int insertTextRules;

  /// `CompletionItem.additionalTextEdits` (`common/languages.ts:630`): edits
  /// applied on accept, before the main insert and in the same undo element
  /// (`suggestController.ts:354-377` `executeEdits(
  /// 'suggestController.additionalTextEdits.sync', …)`; `pushUndoStop` before
  /// the batch and after the main insert, with the main insert using
  /// `undoStopBefore/After: false`). Edits must not overlap the main edit.
  ///
  /// When the edits arrive from a later `resolveCompletionItem` (the item had
  /// none at accept time), upstream applies them after the main insert
  /// (`suggestController.ts:379-434`); they are guarded against typing that
  /// happened in between and the editor's late application path uses them.
  final List<MonacoTextEdit> additionalTextEdits;

  /// `CompletionItem.command` (`common/languages.ts:634`; `Command` at
  /// `:2225-2230`): a command run after the item is accepted
  /// (`suggestController.ts:459-471`). When its id is
  /// `editor.action.triggerSuggest` the editor re-triggers suggest with
  /// `{auto: true, retrigger: true}` instead of dispatching a command;
  /// any other command goes through `commandService.executeCommand`.
  ///
  /// The shared [MonacoCommand] is the same `{id, title, arguments}` shape
  /// code lenses and inlay hints use.
  final MonacoCommand? command;

  /// LSP `CompletionItem.data` (LSP 3.16): opaque provider payload. VS Code's
  /// core `CompletionItem` does not carry it (extensions keep it host-side for
  /// `resolveCompletionItem`), so it is metadata only on the port's item; the
  /// LSP adapter still round-trips it through `completionItem/resolve`.
  final Object? data;

  /// LSP `CompletionItem.insertTextMode` (`InsertTextMode`, LSP 3.16). Null
  /// means the provider omitted it (LSP: the client default applies).
  final CompletionItemInsertTextMode? insertTextMode;

  /// `insertTextRules & InsertAsSnippet`.
  bool get insertAsSnippet =>
      (insertTextRules & CompletionItemInsertTextRule.insertAsSnippet) != 0;

  /// `insertTextRules & KeepWhitespace`.
  bool get keepWhitespace =>
      (insertTextRules & CompletionItemInsertTextRule.keepWhitespace) != 0;

  /// `sortText ?? label`: the sort key upstream fills in for every item
  /// (`provideSuggestionItems`).
  String get effectiveSortText => sortText ?? label;
}

class CompletionList {
  const CompletionList({required this.items, this.isIncomplete = false});

  final List<CompletionItem> items;
  final bool isIncomplete;
}

/// `CompletionTriggerKind` (`common/languages.ts`).
enum CompletionTriggerKind {
  invoke,
  triggerCharacter,
  triggerForIncompleteCompletions,
}

abstract interface class CompletionProvider {
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// `CompletionItemProvider.resolveCompletionItem?`
/// (`common/languages.ts:735`): an optional capability that fills in the
/// details of an item lazily.
///
/// Upstream has no separate interface — a provider either carries the
/// function or it does not ("`resolveCompletionItem`-function", see the
/// comment at `common/languages.ts:705-708`) — so the port models the
/// capability as an optional interface a [CompletionProvider] may also
/// implement, the same way [CompletionTriggerCharacterProvider] models
/// `triggerCharacters`.
///
/// The [item] is the item as it was returned by [CompletionService] (after
/// the merge), and the [model] is the document the suggest session belongs
/// to. The returned item is overlaid onto [item] with
/// [mergeResolvedCompletionItem]; `null` leaves the item unchanged.
abstract interface class CompletionItemResolveProvider {
  Future<CompletionItem?> resolveCompletionItem(
    Document model,
    CompletionItem item,
    CancellationToken token,
  );
}

/// Overlays a resolved [CompletionItem] onto the original [original] the way
/// upstream `CompletionItem.resolve` does with `Object.assign(completion,
/// value)` (`contrib/suggest/browser/suggest.ts:147-149`).
///
/// The upstream completion item is a mutable JS object, so `Object.assign`
/// takes exactly the properties the resolved value carries. Dart
/// [CompletionItem] is immutable and its optional fields default to values
/// (`detail: null`, `additionalTextEdits: const []`, `kind: text`), so
/// "omitted" and "explicitly set to the default" cannot be told apart. The
/// port therefore reads the resolved item as a *patch*:
///
///  * nullable fields ([CompletionItem.insertText], `detail`,
///    `documentation`, `sortText`, `filterText`, `range`, `insertRange`,
///    `command`, `data`, `insertTextMode`) replace the original only when
///    non-null;
///  * `commitCharacters` and `additionalTextEdits` replace the original only
///    when non-empty;
///  * `kind` replaces the original only when it is not the constructor default
///    [CompletionItemKind.text];
///  * `insertTextRules` replaces the original only when it is not
///    [CompletionItemInsertTextRule.none];
///  * `deprecated` / `preselect` are OR-ed onto the original flags;
///  * `label` is kept from the original: upstream caches `textLabel` when the
///    suggest item is created (`suggest.ts:84-90`) and `Object.assign` of the
///    resolved completion does not update it, so a resolved label change never
///    reaches the list.
CompletionItem mergeResolvedCompletionItem(
  CompletionItem original,
  CompletionItem resolved,
) {
  return CompletionItem(
    label: original.label,
    insertText: resolved.insertText ?? original.insertText,
    detail: resolved.detail ?? original.detail,
    documentation: resolved.documentation ?? original.documentation,
    kind: resolved.kind == CompletionItemKind.text
        ? original.kind
        : resolved.kind,
    sortText: resolved.sortText ?? original.sortText,
    filterText: resolved.filterText ?? original.filterText,
    commitCharacters: resolved.commitCharacters.isNotEmpty
        ? resolved.commitCharacters
        : original.commitCharacters,
    range: resolved.range ?? original.range,
    insertRange: resolved.insertRange ?? original.insertRange,
    deprecated: original.deprecated || resolved.deprecated,
    preselect: original.preselect || resolved.preselect,
    insertTextRules:
        resolved.insertTextRules != CompletionItemInsertTextRule.none
        ? resolved.insertTextRules
        : original.insertTextRules,
    additionalTextEdits: resolved.additionalTextEdits.isNotEmpty
        ? resolved.additionalTextEdits
        : original.additionalTextEdits,
    command: resolved.command ?? original.command,
    data: resolved.data ?? original.data,
    insertTextMode: resolved.insertTextMode ?? original.insertTextMode,
  );
}

/// Optional capability for a [CompletionProvider] that wants suggestions on
/// specific characters (for example `.` for member access).
abstract interface class CompletionTriggerCharacterProvider {
  Set<String> get triggerCharacters;
}

/// `SuggestModel.createSuggestFilter(editor)` (`suggestModel.ts`): the set of
/// item kinds hidden by the `editor.suggest.show*` toggles (a *false* toggle
/// adds its kind, a *true* toggle removes it) plus `snippetSuggestions:
/// 'none'`. Upstream maps `showColors` to both `Color` and `Customcolor` and
/// `showSnippets`/`snippetSuggestions` both to `Snippet`; `Unit`, `User` and
/// `Issue` are real upstream kinds and are filtered the same way.
Set<CompletionItemKind> hiddenCompletionKinds(MonacoEditorOptions options) {
  final Set<CompletionItemKind> hidden = <CompletionItemKind>{};
  if (options.snippetSuggestions == MonacoSnippetSuggestions.none) {
    hidden.add(CompletionItemKind.snippet);
  }
  final MonacoSuggestOptions suggest = options.suggest;
  if (!suggest.showMethods) hidden.add(CompletionItemKind.method);
  if (!suggest.showFunctions) hidden.add(CompletionItemKind.function);
  if (!suggest.showConstructors) hidden.add(CompletionItemKind.constructor);
  if (!suggest.showFields) hidden.add(CompletionItemKind.field);
  if (!suggest.showVariables) hidden.add(CompletionItemKind.variable);
  if (!suggest.showClasses) hidden.add(CompletionItemKind.class_);
  if (!suggest.showStructs) hidden.add(CompletionItemKind.struct);
  if (!suggest.showInterfaces) hidden.add(CompletionItemKind.interface);
  if (!suggest.showModules) hidden.add(CompletionItemKind.module);
  if (!suggest.showProperties) hidden.add(CompletionItemKind.property);
  if (!suggest.showEvents) hidden.add(CompletionItemKind.event);
  if (!suggest.showOperators) hidden.add(CompletionItemKind.operator);
  if (!suggest.showUnits) hidden.add(CompletionItemKind.unit);
  if (!suggest.showValues) hidden.add(CompletionItemKind.value);
  if (!suggest.showConstants) hidden.add(CompletionItemKind.constant);
  if (!suggest.showEnums) hidden.add(CompletionItemKind.enum_);
  if (!suggest.showEnumMembers) hidden.add(CompletionItemKind.enumMember);
  if (!suggest.showKeywords) hidden.add(CompletionItemKind.keyword);
  if (!suggest.showWords) hidden.add(CompletionItemKind.text);
  if (!suggest.showColors) {
    hidden.add(CompletionItemKind.color);
    hidden.add(CompletionItemKind.customcolor);
  }
  if (!suggest.showFiles) hidden.add(CompletionItemKind.file);
  if (!suggest.showReferences) hidden.add(CompletionItemKind.reference);
  if (!suggest.showFolders) hidden.add(CompletionItemKind.folder);
  if (!suggest.showTypeParameters) {
    hidden.add(CompletionItemKind.typeParameter);
  }
  if (!suggest.showSnippets) hidden.add(CompletionItemKind.snippet);
  if (!suggest.showUsers) hidden.add(CompletionItemKind.user);
  if (!suggest.showIssues) hidden.add(CompletionItemKind.issue);
  // Upstream `createSuggestFilter` (`suggestModel.ts:678-712`) has no toggle
  // for `Tool`, so tool-kind items are always kept.
  return hidden;
}

/// Merges completion providers exactly like upstream `provideSuggestionItems`.
class CompletionService {
  CompletionService([LanguageFeatureRegistry<CompletionProvider>? registry])
    : registry = registry ?? LanguageFeatureRegistry<CompletionProvider>();

  final LanguageFeatureRegistry<CompletionProvider> registry;

  /// The provider that produced each item (`CompletionItem.provider` in
  /// upstream `suggest.ts:45-82`). An [Expando] is a weak identity map, so
  /// items dropped from the suggest list do not keep their provider alive.
  final Expando<CompletionProvider> _itemProvider = Expando<CompletionProvider>(
    'completionItemProvider',
  );

  /// Whether [item] was produced by a provider that can resolve it
  /// (`Boolean(item.provider.resolveCompletionItem)` in
  /// `suggestController.ts:212`).
  bool canResolveCompletionItem(CompletionItem item) =>
      _itemProvider[item] is CompletionItemResolveProvider;

  /// Resolves [item] through the provider that produced it.
  ///
  /// Mirrors the provider call behind `CompletionItem.resolve` in
  /// `contrib/suggest/browser/suggest.ts:140-161`: the provider that supplied
  /// the item is asked to fill in `insertText` / `detail` / `documentation` /
  /// `additionalTextEdits` / …, and the result is overlaid onto [item]. The
  /// returned item is tagged with the provider too, so a resolved replacement
  /// (now stored in the suggest list) still reports
  /// [canResolveCompletionItem] and can be resolved again if a cancellation
  /// reset the caller's cache.
  ///
  /// Returns `null` when the item's provider is not a
  /// [CompletionItemResolveProvider] or when the token is cancelled. Provider
  /// errors and malformed results propagate to the caller, which decides
  /// whether they are retryable (upstream only retries cancellation errors).
  Future<CompletionItem?> resolveCompletionItem({
    required Document model,
    required CompletionItem item,
    CancellationToken? token,
  }) async {
    final CompletionProvider? provider = _itemProvider[item];
    if (provider is! CompletionItemResolveProvider) return null;
    final CompletionItemResolveProvider resolver =
        provider as CompletionItemResolveProvider;
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    if (effectiveToken.isCancelled) return null;
    final CompletionItem? resolved = await resolver.resolveCompletionItem(
      model,
      item,
      effectiveToken,
    );
    if (resolved == null || effectiveToken.isCancelled) return null;
    final CompletionItem merged = mergeResolvedCompletionItem(item, resolved);
    _itemProvider[merged] = provider;
    return merged;
  }

  Future<CompletionList?> provideCompletions({
    required MonacoEditorController controller,
    required Position position,
    CancellationToken? token,
    bool inlineCompletionsAvailable = false,
    // Word-based suggestions are upstream's `WordBasedCompletionItemProvider`,
    // i.e. a *registered provider* the editor asks when the option allows it.
    // The service only appends them when the widget asks (see
    // `SemiCodeEditor`); the raw provider merge keeps the provider list intact.
    bool includeWordBasedSuggestions = false,
    // `CompletionOptions.providerFilter` (`suggest.ts:169-180`), set by
    // `SuggestController.triggerSuggest(onlyFrom, …)` (`:598-607`): only the
    // listed providers are asked — upstream's snippet-choice picker passes
    // its own provider (`showSimpleSuggestions`, `suggest.ts:434-438`).
    Set<CompletionProvider>? providerFilter,
    // `noFilter` of the same `triggerSuggest` call (`:602`): an empty
    // `kindFilter`, i.e. the `editor.suggest.show*` toggles do not hide
    // kinds. The word-based suggestions are a provider upstream, so they are
    // excluded by `providerFilter` rather than by this flag.
    bool noFilter = false,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final MonacoEditorOptions options = controller.options;
    final List<CompletionItem> items = <CompletionItem>[];
    bool incomplete = false;
    // Candidate-scoring selection: upstream asks
    // `completionProvider.orderedGroups(model)` for the items
    // (`provideSuggestionItems`, `suggest.ts:293`) and `completionProvider
    // .all(model)` for the trigger-character / `has(model)` gates
    // (`suggestModel.ts:232,337,444`, `suggestInlineCompletions.ts:233`,
    // `codeEditorWidget.ts:2407`) — every upstream lookup is scored against
    // the model, never against a bare language id. The candidate carries the
    // host's `documentUri` (stand-in for `model.uri`) and the model's buffer
    // length (`shouldSynchronizeModel`, `model.ts:1629-1633`), so glob /
    // relative-pattern / `scheme` selectors and the 50 MB sync gate now apply
    // here exactly as they do upstream; plain `languages` selectors keep
    // scoring 10 exactly as before. Provider ordering is the candidate path's
    // (`_compareByScoreAndTime`, `languageFeatureRegistry.ts:210-232`).
    for (final CompletionProvider provider in registry.providersForCandidate(
      controller.languageFeatureCandidate,
    )) {
      // "check if this provider is filtered out"
      // (`suggest.ts:306-308`).
      if (providerFilter != null && !providerFilter.contains(provider)) {
        continue;
      }
      if (effectiveToken.isCancelled) break;
      try {
        final CompletionList? result = await provider.provideCompletionItems(
          controller.model,
          position,
          effectiveToken,
        );
        if (result == null || effectiveToken.isCancelled) continue;
        for (final CompletionItem item in result.items) {
          _itemProvider[item] = provider;
        }
        items.addAll(result.items);
        incomplete = incomplete || result.isIncomplete;
      } catch (_) {
        continue;
      }
    }
    // `kindFilter` (`createSuggestFilter` + `provideSuggestionItems`): hidden
    // kinds and deprecated items (when `showDeprecated` is off) are dropped
    // before the merge, so they cannot influence sorting or selection either.
    final Set<CompletionItemKind> hiddenKinds = noFilter
        ? const <CompletionItemKind>{}
        : hiddenCompletionKinds(options);
    final bool showDeprecated = options.suggest.showDeprecated;
    final List<CompletionItem> filtered = <CompletionItem>[
      for (final CompletionItem item in items)
        if (!hiddenKinds.contains(item.kind) &&
            (showDeprecated || !item.deprecated))
          item,
    ];
    final List<CompletionItem> merged = <CompletionItem>[
      ...filtered,
      if (includeWordBasedSuggestions && providerFilter == null)
        // The word-based provider is a normal provider upstream, so its items
        // pass the same `kindFilter` (e.g. `editor.suggest.showWords: false`
        // hides them).
        for (final CompletionItem item
            in _wordBasedSuggestions(
              controller: controller,
              position: position,
              options: options,
              inlineCompletionsAvailable: inlineCompletionsAvailable,
            ))
          if (!hiddenKinds.contains(item.kind) &&
              (showDeprecated || !item.deprecated))
            item,
    ];
    if (merged.isEmpty) return null;
    final List<CompletionItem> sorted = merged.toList(growable: false)
      ..sort(_comparator(options.snippetSuggestions));
    return CompletionList(items: sorted, isIncomplete: incomplete);
  }

  /// `getSuggestionComparator(snippetSortOrder)` followed by upstream
  /// `defaultComparator`: snippet items first/last for `top`/`bottom`, then
  /// `(sortText, label, kind)`.
  static Comparator<CompletionItem> _comparator(
    MonacoSnippetSuggestions snippetSortOrder,
  ) =>
      (CompletionItem a, CompletionItem b) {
        if (snippetSortOrder == MonacoSnippetSuggestions.top ||
            snippetSortOrder == MonacoSnippetSuggestions.bottom) {
          final bool aSnippet = a.kind == CompletionItemKind.snippet;
          final bool bSnippet = b.kind == CompletionItemKind.snippet;
          if (aSnippet != bSnippet) {
            if (snippetSortOrder == MonacoSnippetSuggestions.top) {
              return aSnippet ? -1 : 1;
            }
            return aSnippet ? 1 : -1;
          }
        }
        return defaultCompletionItemComparator(a, b);
      };

  /// `defaultComparator` in `contrib/suggest/browser/suggest.ts`.
  static int defaultCompletionItemComparator(
    CompletionItem a,
    CompletionItem b,
  ) {
    final int bySortText = a.effectiveSortText.compareTo(b.effectiveSortText);
    if (bySortText != 0) return bySortText;
    final int byLabel = a.label.compareTo(b.label);
    if (byLabel != 0) return byLabel;
    // Upstream compares the numeric `CompletionItemKind` values
    // (`suggest.ts:354-357`), where Snippet is the highest value (28) and Tool
    // is 27; the Dart enum's declaration order is not that order.
    return completionItemKindOrder(a.kind) - completionItemKindOrder(b.kind);
  }

  /// Word-based suggestions (`WordBasedCompletionItemProvider` +
  /// `$textualSuggest`): every word of the current document that is not
  /// numeric and not the word being typed. Upstream reads words from the
  /// language's word definition over *all* documents in the
  /// `matchingDocuments` / `allDocuments` modes; the port only has one
  /// document, so those modes behave like `currentDocument`.
  List<CompletionItem> _wordBasedSuggestions({
    required MonacoEditorController controller,
    required Position position,
    required MonacoEditorOptions options,
    required bool inlineCompletionsAvailable,
  }) {
    final MonacoWordBasedSuggestions mode = options.wordBasedSuggestions;
    if (mode == MonacoWordBasedSuggestions.off) return const <CompletionItem>[];
    if (mode == MonacoWordBasedSuggestions.offWithInlineSuggestions &&
        inlineCompletionsAvailable) {
      return const <CompletionItem>[];
    }
    final Document model = controller.model;
    final RegExp pattern;
    try {
      pattern = RegExp(defaultWordPattern);
    } on FormatException {
      return const <CompletionItem>[];
    }
    // `model.getWordAtPosition(position)` (the leading word is excluded).
    WordAtPosition? leading;
    final int line = position.lineNumber;
    final String lineText = model.getLineContent(line);
    final int column = position.column;
    for (final RegExpMatch match in pattern.allMatches(lineText)) {
      if (match.end == match.start) continue;
      final int startColumn = match.start + 1;
      final int endColumn = match.end + 1;
      if (startColumn <= column && column <= endColumn) {
        leading = WordAtPosition(
          word: match.group(0)!,
          startColumn: startColumn,
          endColumn: endColumn,
        );
        break;
      }
    }
    final Range replace = leading == null
        ? Range.fromPositions(position)
        : Range(line, leading.startColumn, line, leading.endColumn);
    final Set<String> seen = <String>{};
    for (int lineNumber = 1; lineNumber <= model.getLineCount(); lineNumber++) {
      for (final RegExpMatch match
          in pattern.allMatches(model.getLineContent(lineNumber))) {
        if (match.end == match.start) continue;
        final String word = match.group(0)!;
        if (word == leading?.word) continue;
        // `!isNaN(Number(word))` — numeric words are not suggested.
        if (num.tryParse(word) != null) continue;
        if (!seen.add(word)) continue;
        if (seen.length > _wordBasedSuggestionsLimit) break;
      }
      if (seen.length > _wordBasedSuggestionsLimit) break;
    }
    return <CompletionItem>[
      for (final String word in seen)
        CompletionItem(
          label: word,
          insertText: word,
          kind: CompletionItemKind.text,
          // Upstream `WordBasedCompletionItemProvider` returns
          // `range: { insert, replace }` where `insert` ends at the cursor and
          // `replace` ends at the word end (`_wordBasedSuggestions` caller in
          // `editorWorkerService.ts`), which is what makes
          // `editor.suggest.insertMode` observable for these items.
          range: Range(
            replace.startLineNumber,
            replace.startColumn,
            replace.endLineNumber,
            replace.endColumn,
          ),
          insertRange: Range(
            position.lineNumber,
            replace.startColumn,
            position.lineNumber,
            position.column,
          ),
        ),
    ];
  }
}
