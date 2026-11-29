// Port of vscode/src/vs/editor/contrib/suggest/browser/suggestInlineCompletions.ts @bfbf12b (247 lines). Translated 1:1. Do not refactor.
//
// Adaptations (no algorithm/control-flow change):
//   - CancellationToken, FuzzyScore, Iterable, Disposable/RefCountedDisposable,
//     ICodeEditor/ICodeEditorService, ITextModel/tokenization, language feature
//     registries, completion model / items, suggest memory / word distance /
//     clipboard services and option helpers are opaque objects or injectable
//     seams through [SuggestInlineCompletionsEnvironment].
//   - `QuickSuggestionsOptions.isAllOff/valueFor` and
//     `SuggestModel.createSuggestFilter` are injected as seams because those
//     modules are not in the translated closure.
//   - All classes extend file-local carriers mirroring the real Disposable /
//     RefCountedDisposable bases.
// ---------------------------------------------------------------------------

/// 1:1: option seam helpers.
typedef SicQuickSuggestionsIsAllOff = bool Function(Object config);
typedef SicQuickSuggestionsValueFor = String Function(Object config, int tokenType);
typedef SicCreateSuggestFilter = Object Function(Object editor);
typedef SicSuggestFilterItemKind = Object Function(Object filter);

/// 1:1: editor service seams.
typedef SicListCodeEditors = List<Object> Function(Object editorService);
typedef SicEditorGetModel = Object? Function(Object editor);
typedef SicEditorGetOption = Object Function(Object editor, Object option);

/// 1:1: tokenization seams.
typedef SicTokenizeIfCheap = void Function(Object model, int lineNumber);
typedef SicGetLineTokens = Object Function(Object model, int lineNumber);
typedef SicFindTokenIndexAtOffset = int Function(Object lineTokens, int offset);
typedef SicGetStandardTokenType = int Function(Object lineTokens, int index);

/// 1:1: model seams.
typedef SicGetWordAtPosition = Object? Function(Object model, Object position);
typedef SicGetWordUntilPosition = Object Function(Object model, Object position);
typedef SicGetValueInRange = String Function(Object model, Object range);
typedef SicModelGetLineCount = int Function(Object model);

/// 1:1: language feature seams.
typedef SicRegisterInlineCompletionsProvider = Object Function(
    Object registry, String pattern, Object provider);
typedef SicCompletionProviderAll = List<Object> Function(Object registry, Object model);

/// 1:1: completion acquisition seams.
typedef SicProvideSuggestionItems = Future<Map<String, Object?>> Function(
    Object completionProvider,
    Object model,
    Object position,
    Object options,
    Object? trigger,
    Object token);
typedef SicCreateCompletionOptions = Object Function(
    Object? filterItemKind, Object? providers);
typedef SicCreateCompletionModel = Object Function(
    List<Object> items,
    int column,
    Object lineContext,
    Object wordDistance,
    Object suggestOptions,
    Object snippetSuggestions,
    Object boostOptions,
    Object? clipboardText,
  );
typedef SicCreateLineContext = Object Function(String leadingLineContent, int characterCountDelta);
typedef SicWordDistanceNone = Object Function();
typedef SicReadClipboard = Future<String> Function(Object clipboardService);

/// 1:1: completion model seams.
typedef SicCompletionItems = List<Object> Function(Object completionModel);
typedef SicCompletionItemScore = int Function(Object item);
typedef SicCompletionItemEditStart = Object Function(Object item);
typedef SicCompletionItemEditInsertEnd = Object Function(Object item);
typedef SicCompletionItemFilterTextLow = Object? Function(Object item);
typedef SicCompletionItemLabelLow = Object Function(Object item);
typedef SicCompletionItemResolve = void Function(Object item, Object token);
typedef SicCompletionItemCompletion = Object Function(Object item);
typedef SicCompletionGetIncompleteProvider = Set<Object> Function(Object completionModel);
typedef SicCompletionLineContext = Object Function(Object completionModel);
typedef SicLineContextCharacterCountDelta = int Function(Object lineContext);
typedef SicCompletionModelSetLineContext = void Function(Object completionModel, Object lineContext);

/// 1:1: completion item seams.
typedef SicCompletionInsertText = Object Function(Object completion);
typedef SicCompletionInsertTextRules = int? Function(Object completion);
typedef SicCompletionAdditionalTextEdits = Object? Function(Object completion);
typedef SicCompletionCommand = Object? Function(Object completion);
typedef SicCompletionAction = Object? Function(Object completion);

/// 1:1: memory service seams.
typedef SicMemorySelect = int Function(
    Object service, Object model, Object position, List<Object> items);

/// 1:1: result lifecycle seams.
typedef SicCreateResult = Object Function(
    Object model,
    int line,
    Object word,
    Object completionModel,
    Object completions,
    Object memoryService,
  );
typedef SicResultCanBeReused = bool Function(Object result, Object model, int line, Object word);
typedef SicResultAcquire = void Function(Object result);
typedef SicResultRelease = void Function(Object result);
typedef SicResultGetItems = List<Object> Function(Object result);
typedef SicResultWordEndColumn = int Function(Object result);
typedef SicCompletionDisposable = Object Function(Object completions);

/// 1:1: misc seams.
typedef SicCreateRange = Object Function(int sl, int sc, int el, int ec);
typedef SicCreatePosition = Object Function(int lineNumber, int column);
typedef SicRegisterEditorFeature = void Function(Object type);
typedef SicSlice = List<Object> Function(List<Object> items, int start, [int? end]);
typedef SicConcat = List<Object> Function(List<Object> a, List<Object> b);
typedef SicFuzzyDefault = int Function();

/// 1:1: module environment.
class SuggestInlineCompletionsEnvironment {
  SuggestInlineCompletionsEnvironment({
    required this.quickSuggestionsIsAllOff,
    required this.quickSuggestionsValueFor,
    required this.createSuggestFilter,
    required this.suggestFilterItemKind,
    required this.listCodeEditors,
    required this.editorGetModel,
    required this.editorGetOption,
    required this.tokenizeIfCheap,
    required this.getLineTokens,
    required this.findTokenIndexAtOffset,
    required this.getStandardTokenType,
    required this.getWordAtPosition,
    required this.getWordUntilPosition,
    required this.getValueInRange,
    required this.registerInlineCompletionsProvider,
    required this.completionProviderAll,
    required this.provideSuggestionItems,
    required this.createCompletionOptions,
    required this.createCompletionModel,
    required this.createLineContext,
    required this.wordDistanceNone,
    required this.readClipboard,
    required this.completionItems,
    required this.completionItemScore,
    required this.completionItemEditStart,
    required this.completionItemEditInsertEnd,
    required this.completionItemFilterTextLow,
    required this.completionItemLabelLow,
    required this.completionItemResolve,
    required this.completionItemCompletion,
    required this.completionGetIncompleteProvider,
    required this.completionLineContext,
    required this.lineContextCharacterCountDelta,
    required this.completionModelSetLineContext,
    required this.completionInsertText,
    required this.completionInsertTextRules,
    required this.completionAdditionalTextEdits,
    required this.completionCommand,
    required this.completionAction,
    required this.memorySelect,
    required this.createResult,
    required this.resultCanBeReused,
    required this.resultAcquire,
    required this.resultRelease,
    required this.resultGetItems,
    required this.resultWordEndColumn,
    required this.completionDisposable,
    required this.createRange,
    required this.createPosition,
    required this.registerEditorFeature,
    required this.slice,
    required this.concat,
    required this.fuzzyDefault,
    required this.quickSuggestionsOption,
    required this.suggestOption,
    required this.snippetSuggestionsOption,
    required this.insertAsSnippetRule,
  });

  final SicQuickSuggestionsIsAllOff quickSuggestionsIsAllOff;
  final SicQuickSuggestionsValueFor quickSuggestionsValueFor;
  final SicCreateSuggestFilter createSuggestFilter;
  final SicSuggestFilterItemKind suggestFilterItemKind;
  final SicListCodeEditors listCodeEditors;
  final SicEditorGetModel editorGetModel;
  final SicEditorGetOption editorGetOption;
  final SicTokenizeIfCheap tokenizeIfCheap;
  final SicGetLineTokens getLineTokens;
  final SicFindTokenIndexAtOffset findTokenIndexAtOffset;
  final SicGetStandardTokenType getStandardTokenType;
  final SicGetWordAtPosition getWordAtPosition;
  final SicGetWordUntilPosition getWordUntilPosition;
  final SicGetValueInRange getValueInRange;
  final SicRegisterInlineCompletionsProvider registerInlineCompletionsProvider;
  final SicCompletionProviderAll completionProviderAll;
  final SicProvideSuggestionItems provideSuggestionItems;
  final SicCreateCompletionOptions createCompletionOptions;
  final SicCreateCompletionModel createCompletionModel;
  final SicCreateLineContext createLineContext;
  final SicWordDistanceNone wordDistanceNone;
  final SicReadClipboard readClipboard;
  final SicCompletionItems completionItems;
  final SicCompletionItemScore completionItemScore;
  final SicCompletionItemEditStart completionItemEditStart;
  final SicCompletionItemEditInsertEnd completionItemEditInsertEnd;
  final SicCompletionItemFilterTextLow completionItemFilterTextLow;
  final SicCompletionItemLabelLow completionItemLabelLow;
  final SicCompletionItemResolve completionItemResolve;
  final SicCompletionItemCompletion completionItemCompletion;
  final SicCompletionGetIncompleteProvider completionGetIncompleteProvider;
  final SicCompletionLineContext completionLineContext;
  final SicLineContextCharacterCountDelta lineContextCharacterCountDelta;
  final SicCompletionModelSetLineContext completionModelSetLineContext;
  final SicCompletionInsertText completionInsertText;
  final SicCompletionInsertTextRules completionInsertTextRules;
  final SicCompletionAdditionalTextEdits completionAdditionalTextEdits;
  final SicCompletionCommand completionCommand;
  final SicCompletionAction completionAction;
  final SicMemorySelect memorySelect;
  final SicCreateResult createResult;
  final SicResultCanBeReused resultCanBeReused;
  final SicResultAcquire resultAcquire;
  final SicResultRelease resultRelease;
  final SicResultGetItems resultGetItems;
  final SicResultWordEndColumn resultWordEndColumn;
  final SicCompletionDisposable completionDisposable;
  final SicCreateRange createRange;
  final SicCreatePosition createPosition;
  final SicRegisterEditorFeature registerEditorFeature;
  final SicSlice slice;
  final SicConcat concat;
  final SicFuzzyDefault fuzzyDefault;
  final Object quickSuggestionsOption;
  final Object suggestOption;
  final Object snippetSuggestionsOption;
  final int insertAsSnippetRule;
}

/// 1:1: module environment (mutable seam used by truth replay).
SuggestInlineCompletionsEnvironment suggestInlineCompletionsEnvironment =
    _defaultSuggestInlineCompletionsEnvironment();

SuggestInlineCompletionsEnvironment _defaultSuggestInlineCompletionsEnvironment() =>
    throw StateError('suggestInlineCompletionsEnvironment must be injected');

/// 1:1: file-local disposable carrier.
class SicDisposable {
  final List<Object> _disposables = <Object>[];
  T register<T>(T disposable) {
    _disposables.add(disposable as Object);
    return disposable;
  }
  void dispose() {
    for (final Object d in _disposables) {
      (d as dynamic).dispose();
    }
    _disposables.clear();
  }
}

/// 1:1: `class SuggestInlineCompletion implements InlineCompletion`.
class SuggestInlineCompletion {
  SuggestInlineCompletion(
    this.range,
    this.insertText,
    this.filterText,
    this.additionalTextEdits,
    this.command,
    this.gutterMenuLinkAction,
    this.completion,
  );

  final bool doNotLog = true;
  final Object range;
  final Object insertText;
  final String filterText;
  final Object? additionalTextEdits;
  final Object? command;
  final Object? gutterMenuLinkAction;
  final Object completion;
}

/// 1:1: `export class SuggestInlineCompletions`.
class SuggestInlineCompletions extends SicDisposable {
  SuggestInlineCompletions(
    this._languageFeatureService,
    this._clipboardService,
    this._suggestMemoryService,
    this._editorService,
  ) {
    register(suggestInlineCompletionsEnvironment.registerInlineCompletionsProvider(
      _languageFeatureService, '*', this,
    ));
  }

  Object? _lastResult;
  final Object _languageFeatureService;
  final Object _clipboardService;
  final Object _suggestMemoryService;
  final Object _editorService;

  /// 1:1: `async provideInlineCompletions(...)`.
  Future<Object?> provideInlineCompletions(
    Object model,
    Object position,
    Object context,
    Object token,
  ) async {
    final SuggestInlineCompletionsEnvironment env =
        suggestInlineCompletionsEnvironment;
    final dynamic ctx = context;
    if (ctx.selectedSuggestionInfo != null) {
      return null;
    }

    Object? editor;
    for (final Object candidate in env.listCodeEditors(_editorService)) {
      if (identical(env.editorGetModel(candidate), model)) {
        editor = candidate;
        break;
      }
    }
    if (editor == null) {
      return null;
    }

    final Object config = env.editorGetOption(editor, env.quickSuggestionsOption);
    if (env.quickSuggestionsIsAllOff(config)) {
      return null;
    }

    final dynamic pos = position;
    final int lineNumber = pos.lineNumber as int;
    final int column = pos.column as int;
    env.tokenizeIfCheap(model, lineNumber);
    final Object lineTokens = env.getLineTokens(model, lineNumber);
    final int tokenIndex = env.findTokenIndexAtOffset(
        lineTokens, (column - 1 - 1) > 0 ? column - 1 - 1 : 0);
    final int tokenType = env.getStandardTokenType(lineTokens, tokenIndex);
    if (env.quickSuggestionsValueFor(config, tokenType) != 'inline') {
      return null;
    }

    Object? wordInfo = env.getWordAtPosition(model, position);
    Object? triggerCharacterInfo;
    if (wordInfo == null || _wordIsEmpty(wordInfo)) {
      triggerCharacterInfo = _getTriggerCharacterInfo(model, position);
    }
    if ((wordInfo == null || _wordIsEmpty(wordInfo)) &&
        triggerCharacterInfo == null) {
      return null;
    }

    wordInfo ??= env.getWordUntilPosition(model, position);
    if (_wordEndColumn(wordInfo) != column) {
      return null;
    }

    final Object leadingLineContents = env.getValueInRange(
      model,
      env.createRange(lineNumber, 1, lineNumber, column),
    );

    Object result;
    final Object? last = _lastResult;
    if (triggerCharacterInfo == null &&
        last != null &&
        env.resultCanBeReused(last, model, lineNumber, wordInfo)) {
      final Object newLineContext = env.createLineContext(
          leadingLineContents as String,
          column - env.resultWordEndColumn(last));
      env.completionModelSetLineContext(
          _completionModelOf(last), newLineContext);
      env.resultAcquire(last);
      result = last;
    } else {
      final Object filter = env.createSuggestFilter(editor);
      final Object options = env.createCompletionOptions(
        env.suggestFilterItemKind(filter),
        triggerCharacterInfo == null ? null : (triggerCharacterInfo as Map<String, Object?>)['providers'],
      );
      final Object? trigger = triggerCharacterInfo == null
          ? null
          : <String, Object?>{
              'triggerKind': 1,
              'triggerCharacter': (triggerCharacterInfo as Map<String, Object?>)['ch'],
            };
      final Map<String, Object?> completions =
          await env.provideSuggestionItems(
        _languageFeatureService,
        model,
        position,
        options,
        trigger,
        token,
      );

      Object? clipboardText;
      if (completions['needsClipboard'] == true) {
        clipboardText = await env.readClipboard(_clipboardService);
      }

      final Object completionModel = env.createCompletionModel(
        (completions['items'] as List<Object?>).cast<Object>(),
        column,
        env.createLineContext(leadingLineContents as String, 0),
        env.wordDistanceNone(),
        env.editorGetOption(editor, env.suggestOption),
        env.editorGetOption(editor, env.snippetSuggestionsOption),
        <String, Object?>{
          'boostFullMatch': false,
          'firstMatchCanBeWeak': false,
        },
        clipboardText,
      );
      result = env.createResult(
        model,
        lineNumber,
        wordInfo,
        completionModel,
        completions,
        _suggestMemoryService,
      );
    }

    _lastResult = result;
    return result;
  }

  bool _wordIsEmpty(Object wordInfo) {
    final dynamic w = wordInfo;
    final Object? word = w.word;
    return word == null || (word is String && word.isEmpty);
  }

  int _wordEndColumn(Object wordInfo) {
    final dynamic w = wordInfo;
    return w.endColumn as int;
  }

  Object _completionModelOf(Object result) {
    final dynamic r = result;
    return r.completionModel as Object;
  }

  /// 1:1: `handleItemDidShow(...)`.
  void handleItemDidShow(Object completions, Object item) {
    final SuggestInlineCompletionsEnvironment env =
        suggestInlineCompletionsEnvironment;
    // `item` is a SuggestInlineCompletion; its `.completion` is the
    // CompletionItem whose `resolve` the source invokes.
    env.completionItemResolve((item as dynamic).completion as Object, _tokenNone());
  }

  /// 1:1: `disposeInlineCompletions(result)`.
  void disposeInlineCompletions(Object result) =>
      suggestInlineCompletionsEnvironment.resultRelease(result);

  /// 1:1: `private _getTriggerCharacterInfo(model, position)`.
  Object? _getTriggerCharacterInfo(Object model, Object position) {
    final SuggestInlineCompletionsEnvironment env =
        suggestInlineCompletionsEnvironment;
    final dynamic pos = position;
    final String ch = env.getValueInRange(
      model,
      env.createRange(pos.lineNumber, pos.column - 1, pos.lineNumber, pos.column),
    );
    final Set<Object> providers = <Object>{};
    for (final Object provider in env.completionProviderAll(
        _languageFeatureService, model)) {
      final dynamic p = provider;
      final Object? triggerCharacters = p.triggerCharacters;
      if (triggerCharacters != null &&
          (triggerCharacters as List<Object?>).contains(ch)) {
        providers.add(provider);
      }
    }
    if (providers.isEmpty) {
      return null;
    }
    return <String, Object?>{'providers': providers, 'ch': ch};
  }

  Object _tokenNone() => <String, Object?>{'id': 'none'};

  /// 1:1: build items from a result (used by truth replay).
  List<SuggestInlineCompletion> buildItems(Object result) {
    final SuggestInlineCompletionsEnvironment env =
        suggestInlineCompletionsEnvironment;
    final List<SuggestInlineCompletion> built = <SuggestInlineCompletion>[];
    final Object completionModel = _completionModelOf(result);
    final List<Object> items = env.completionItems(completionModel);
    final int selectedIndex = env.memorySelect(
      _suggestMemoryService,
      modelOf(result),
      <String, Object?>{
        'lineNumber': lineOf(result),
        'column': env.resultWordEndColumn(result) +
            env.lineContextCharacterCountDelta(
                env.completionLineContext(completionModel)),
      },
      items,
    );
    final List<Object> first = env.slice(items, selectedIndex);
    final List<Object> second = env.slice(items, 0, selectedIndex);
    int resolveCount = 5;
    for (final Object item in env.concat(first, second)) {
      if (env.completionItemScore(item) == env.fuzzyDefault()) {
        continue;
      }
      final Object editStart = env.completionItemEditStart(item);
      final Object editInsertEnd = env.completionItemEditInsertEnd(item);
      final dynamic es = editStart;
      final dynamic ee = editInsertEnd;
      final Object range = env.createRange(
        es.lineNumber,
        es.column,
        ee.lineNumber,
        ee.column + env.lineContextCharacterCountDelta(
            env.completionLineContext(completionModel)),
      );
      final Object completion = env.completionItemCompletion(item);
      final int? rules = env.completionInsertTextRules(completion);
      final Object insertText = rules != null &&
              (rules & env.insertAsSnippetRule) != 0
          ? <String, Object?>{
              'snippet': env.completionInsertText(completion),
            }
          : env.completionInsertText(completion);
      built.add(SuggestInlineCompletion(
        range,
        insertText,
        (env.completionItemFilterTextLow(item) ??
            env.completionItemLabelLow(item)) as String,
        env.completionAdditionalTextEdits(completion),
        env.completionCommand(completion),
        env.completionAction(completion),
        item,
      ));
      if (resolveCount-- >= 0) {
        env.completionItemResolve(completion, _tokenNone());
      }
    }
    return built;
  }

  Object modelOf(Object result) {
    final dynamic r = result;
    return r.model as Object;
  }

  int lineOf(Object result) {
    final dynamic r = result;
    return r.line as int;
  }
}

/// 1:1: `registerEditorFeature(SuggestInlineCompletions)`.
void registerSuggestInlineCompletions() =>
    suggestInlineCompletionsEnvironment.registerEditorFeature(
        SuggestInlineCompletions);
