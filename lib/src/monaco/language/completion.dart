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
import 'document_highlight.dart' show WordAtPosition, defaultWordPattern;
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
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final MonacoEditorOptions options = controller.options;
    final List<CompletionItem> items = <CompletionItem>[];
    bool incomplete = false;
    for (final CompletionProvider provider in registry.providersFor(
      controller.languageId,
    )) {
      if (effectiveToken.isCancelled) break;
      try {
        final CompletionList? result = await provider.provideCompletionItems(
          controller.model,
          position,
          effectiveToken,
        );
        if (result == null || effectiveToken.isCancelled) continue;
        items.addAll(result.items);
        incomplete = incomplete || result.isIncomplete;
      } catch (_) {
        continue;
      }
    }
    // `kindFilter` (`createSuggestFilter` + `provideSuggestionItems`): hidden
    // kinds and deprecated items (when `showDeprecated` is off) are dropped
    // before the merge, so they cannot influence sorting or selection either.
    final Set<CompletionItemKind> hiddenKinds = hiddenCompletionKinds(options);
    final bool showDeprecated = options.suggest.showDeprecated;
    final List<CompletionItem> filtered = <CompletionItem>[
      for (final CompletionItem item in items)
        if (!hiddenKinds.contains(item.kind) &&
            (showDeprecated || !item.deprecated))
          item,
    ];
    final List<CompletionItem> merged = <CompletionItem>[
      ...filtered,
      if (includeWordBasedSuggestions)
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
