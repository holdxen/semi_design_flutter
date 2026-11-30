// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/suggest/browser/suggest.ts (471 lines).
// Translated 1:1. Do not refactor.
//
// Adaptations: erased interfaces (ITextModel, ICodeEditor, CompletionItem*
// service contracts) are carried by `dynamic`; TS module-load command
// registration becomes [registerSuggestCommands].
// ---------------------------------------------------------------------------

import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/errors.dart'
    show CancellationError, isCancellationError, onUnexpectedExternalError;
import '../../../../base/common/filters.dart' show FuzzyScore, FuzzyScoreNS;
import '../../../../base/common/lifecycle.dart'
    show DisposableStore, IDisposable, isDisposable;
import '../../../../base/common/stopwatch.dart' show StopWatch;
import '../../../../base/common/types.dart' show assertType;
import '../../../../base/common/uri.dart' show URI;
import '../../../common/core/position.dart' show IPosition, Position;
import '../../../common/core/range.dart' show IRange, Range;
import '../../../common/languages.dart'
    show
        CompletionItemInsertTextRule,
        CompletionItemKind,
        CompletionItemTag,
        CompletionTriggerKind;
import '../../snippet/browser/snippet_parser.dart' show SnippetParser;

/// 1:1: context key constants (values mirror the TS RawContextKey instances).
const Map<String, String> Context = <String, String>{
  'Visible': 'historyNavigationVisible',
  'HasFocusedSuggestion': 'suggestWidgetHasFocusedSuggestion',
  'DetailsVisible': 'suggestWidgetDetailsVisible',
  'DetailsFocused': 'suggestWidgetDetailsFocused',
  'MultipleSuggestions': 'suggestWidgetMultipleSuggestions',
  'MakesTextEdit': 'suggestionMakesTextEdit',
  'AcceptSuggestionsOnEnter': 'acceptSuggestionOnEnter',
  'HasInsertAndReplaceRange': 'suggestionHasInsertAndReplaceRange',
  'InsertMode': 'suggestionInsertMode',
  'CanResolve': 'suggestionCanResolve',
};

/// 1:1: `export class CompletionItem`.
class CompletionItem {
  CompletionItem(this.position, this.completion, this.container, this.provider) {
    final Object? label = completion.label;
    textLabel = label is String
        ? label
        : (label == null ? '' : (label as dynamic).label as String);
    labelLow = textLabel.toLowerCase();
    isInvalid = textLabel.isEmpty;
    final Object? sortText = completion.sortText;
    sortTextLow =
        sortText == null ? null : (sortText as String).toLowerCase();
    final Object? filterText = completion.filterText;
    filterTextLow =
        filterText == null ? null : (filterText as String).toLowerCase();
    extensionId = completion.extensionId;

    final Object? range = completion.range;
    if (Range.isIRange(range)) {
      final IRange r = range as IRange;
      editStart = Position(r.startLineNumber, r.startColumn);
      editInsertEnd = Position(r.endLineNumber, r.endColumn);
      editReplaceEnd = Position(r.endLineNumber, r.endColumn);
      isInvalid = isInvalid ||
          r.endLineNumber > r.startLineNumber ||
          r.startLineNumber != position.lineNumber;
    } else {
      final dynamic r = range;
      editStart = Position(
          r.insert.startLineNumber as int, r.insert.startColumn as int);
      editInsertEnd =
          Position(r.insert.endLineNumber as int, r.insert.endColumn as int);
      editReplaceEnd =
          Position(r.replace.endLineNumber as int, r.replace.endColumn as int);
      isInvalid = isInvalid ||
          (r.insert.endLineNumber as int) > (r.insert.startLineNumber as int) ||
          (r.replace.endLineNumber as int) > (r.replace.startLineNumber as int) ||
          (r.insert.startLineNumber as int) != position.lineNumber ||
          (r.replace.startLineNumber as int) != position.lineNumber ||
          (r.insert.startColumn as int) != (r.replace.startColumn as int);
    }

    dynamic resolver;
    try {
      resolver = provider.resolveCompletionItem;
    } catch (_) {
      resolver = null;
    }
    if (resolver == null) {
      _resolveCache = Future<void>.value();
      _resolveDuration = 0;
    }
  }

  final IPosition position;
  final dynamic completion;
  final dynamic container;
  final dynamic provider;

  late final Position editStart;
  late final Position editInsertEnd;
  late final Position editReplaceEnd;
  late final String textLabel;
  late final String labelLow;
  String? sortTextLow;
  String? filterTextLow;
  late bool isInvalid;
  Object? extensionId;

  /// 1:1: `score`, `distance`, `idx`, `word` — sorting/filtering scratch.
  FuzzyScore score = FuzzyScoreNS.Default;
  int distance = 0;
  int? idx;
  String? word;

  Future<void>? _resolveCache;
  int? _resolveDuration;

  /// 1:1: `get isResolved()`.
  bool get isResolved => _resolveDuration != null;

  /// 1:1: `get resolveDuration()`.
  int get resolveDuration => _resolveDuration ?? -1;

  /// 1:1: `async resolve(token)`.
  Future<void> resolve(CancellationToken token) async {
    if (_resolveCache == null) {
      final IDisposable sub = token.onCancellationRequested((_) {
        _resolveCache = null;
        _resolveDuration = null;
      });
      final StopWatch sw = StopWatch(true);
      _resolveCache = Future<void>.sync(() async {
        final dynamic value =
            await provider.resolveCompletionItem(completion, token) as dynamic;
        if (value is Map) {
          (completion as Map).addAll(value);
        }
        _resolveDuration = sw.elapsed().toInt();
      }).then((_) {}, onError: (Object error, StackTrace stack) {
        if (isCancellationError(error)) {
          _resolveCache = null;
          _resolveDuration = null;
        }
      }).whenComplete(() {
        sub.dispose();
      });
    }
    return _resolveCache!;
  }
}

/// 1:1: `const enum SnippetSortOrder`.
class SnippetSortOrder {
  static const int Top = 0;
  static const int Inline = 1;
  static const int Bottom = 2;
  const SnippetSortOrder._();
}

/// 1:1: `export class CompletionOptions`.
class CompletionOptions {
  CompletionOptions([
    this.snippetSortOrder = SnippetSortOrder.Bottom,
    Set<int>? kindFilter,
    Set<dynamic>? providerFilter,
    Map<dynamic, List<CompletionItem>>? providerItemsToReuse,
    this.showDeprecated = true,
  ])  : kindFilter = kindFilter ?? <int>{},
        providerFilter = providerFilter ?? <dynamic>{},
        providerItemsToReuse = providerItemsToReuse ?? <dynamic, List<CompletionItem>>{};

  static final CompletionOptions defaultOptions = CompletionOptions();

  final int snippetSortOrder;
  final Set<int> kindFilter;
  final Set<dynamic> providerFilter;
  final Map<dynamic, List<CompletionItem>> providerItemsToReuse;
  final bool showDeprecated;
}

dynamic _snippetSuggestSupport;

/// 1:1: `getSnippetSuggestSupport()`.
dynamic getSnippetSuggestSupport() => _snippetSuggestSupport;

/// 1:1: `setSnippetSuggestSupport(support)`.
dynamic setSnippetSuggestSupport(dynamic support) {
  final dynamic old = _snippetSuggestSupport;
  _snippetSuggestSupport = support;
  return old;
}

/// 1:1: `export class CompletionItemModel`.
class CompletionItemModel {
  CompletionItemModel(this.items, this.needsClipboard, this.durations,
      this.disposable);

  final List<CompletionItem> items;
  final bool needsClipboard;
  final Map<String, Object?> durations;
  final IDisposable disposable;
}

/// 1:1: `provideSuggestionItems`.
Future<CompletionItemModel> provideSuggestionItems(
  dynamic registry,
  dynamic model,
  Position position, [
  CompletionOptions? options,
  Map<String, Object?>? context,
  CancellationToken? token,
]) async {
  options ??= CompletionOptions.defaultOptions;
  context ??= <String, Object?>{'triggerKind': CompletionTriggerKind.Invoke};
  token ??= CancellationToken.none;
  final CompletionOptions opts = options;

  final StopWatch sw = StopWatch();
  final Position pos = position.clone();

  final dynamic word = model.getWordAtPosition(pos);
  final Range defaultReplaceRange = word != null
      ? Range(pos.lineNumber, word.startColumn as int, pos.lineNumber,
          word.endColumn as int)
      : Range.fromPositions(pos);
  final Map<String, Object?> defaultRange = <String, Object?>{
    'replace': defaultReplaceRange,
    'insert':
        defaultReplaceRange.setEndPosition(pos.lineNumber, pos.column),
  };

  final List<CompletionItem> result = <CompletionItem>[];
  final DisposableStore disposables = DisposableStore();
  final List<Map<String, Object?>> durations = <Map<String, Object?>>[];
  bool needsClipboard = false;

  bool onCompletionList(dynamic provider, dynamic container, StopWatch sw) {
    bool didAddResult = false;
    if (container == null) {
      return didAddResult;
    }
    for (final dynamic suggestion in (container.suggestions as List<dynamic>)) {
      if (!opts.kindFilter.contains(suggestion.kind)) {
        if (!opts.showDeprecated &&
            suggestion.tags != null &&
            (suggestion.tags as List<dynamic>)
                .contains(CompletionItemTag.Deprecated)) {
          continue;
        }
        if (suggestion.range == null) {
          suggestion.range = defaultRange;
        }
        if (suggestion.sortText == null) {
          suggestion.sortText = suggestion.label is String
              ? suggestion.label
              : suggestion.label.label;
        }
        if (!needsClipboard &&
            suggestion.insertTextRules != null &&
            ((suggestion.insertTextRules as int) &
                    CompletionItemInsertTextRule.InsertAsSnippet) !=
                0) {
          needsClipboard = SnippetParser.guessNeedsClipboard(
              suggestion.insertText as String? ?? '');
        }
        result.add(CompletionItem(pos, suggestion, container, provider));
        didAddResult = true;
      }
    }
    if (isDisposable(container)) {
      disposables.add(container as IDisposable);
    }
    durations.add(<String, Object?>{
      'providerName': (provider as dynamic).debugDisplayName ?? 'unknown_provider',
      'elapsedProvider': container.duration ?? -1,
      'elapsedOverall': sw.elapsed(),
    });
    return didAddResult;
  }

  // Ask snippets in parallel to asking "real" providers.
  final Future<void> snippetCompletions = (() async {
    if (_snippetSuggestSupport == null ||
        opts.kindFilter.contains(CompletionItemKind.Snippet)) {
      return;
    }
    final List<CompletionItem>? reuse =
        opts.providerItemsToReuse[_snippetSuggestSupport];
    if (reuse != null) {
      for (final CompletionItem item in reuse) {
        result.add(item);
      }
      return;
    }
    if (opts.providerFilter.isNotEmpty &&
        !opts.providerFilter.contains(_snippetSuggestSupport)) {
      return;
    }
    final StopWatch sw = StopWatch();
    final dynamic list = await _snippetSuggestSupport.provideCompletionItems(
        model, pos, context, token);
    onCompletionList(_snippetSuggestSupport, list, sw);
  })();

  for (final dynamic providerGroup
      in (registry.orderedGroups(model) as List<dynamic>)) {
    bool didAddResult = false;
    await Future.wait((providerGroup as List<dynamic>).map((dynamic provider) async {
      final List<CompletionItem>? reuse =
          opts.providerItemsToReuse[provider];
      if (reuse != null) {
        for (final CompletionItem item in reuse) {
          result.add(item);
        }
        didAddResult = didAddResult || reuse.isNotEmpty;
        return;
      }
      if (opts.providerFilter.isNotEmpty &&
          !opts.providerFilter.contains(provider)) {
        return;
      }
      try {
        final StopWatch sw = StopWatch();
        final dynamic list = await provider.provideCompletionItems(
            model, pos, context, token);
        didAddResult = onCompletionList(provider, list, sw) || didAddResult;
      } catch (error) {
        onUnexpectedExternalError(error);
      }
    }));

    if (didAddResult || token.isCancellationRequested) {
      break;
    }
  }

  await snippetCompletions;

  if (token.isCancellationRequested) {
    disposables.dispose();
    throw CancellationError();
  }

  final List<CompletionItem> sorted = List<CompletionItem>.from(result)
    ..sort(getSuggestionComparator(opts.snippetSortOrder));
  return CompletionItemModel(
    sorted,
    needsClipboard,
    <String, Object?>{'entries': durations, 'elapsed': sw.elapsed()},
    disposables,
  );
}

/// 1:1: `defaultComparator`.
int defaultComparator(CompletionItem a, CompletionItem b) {
  if (a.sortTextLow != null && b.sortTextLow != null) {
    if (a.sortTextLow!.compareTo(b.sortTextLow!) < 0) {
      return -1;
    } else if (a.sortTextLow!.compareTo(b.sortTextLow!) > 0) {
      return 1;
    }
  }
  if (a.textLabel.compareTo(b.textLabel) < 0) {
    return -1;
  } else if (a.textLabel.compareTo(b.textLabel) > 0) {
    return 1;
  }
  return (a.completion.kind as int) - (b.completion.kind as int);
}

/// 1:1: `snippetUpComparator`.
int snippetUpComparator(CompletionItem a, CompletionItem b) {
  if (a.completion.kind != b.completion.kind) {
    if (a.completion.kind == CompletionItemKind.Snippet) {
      return -1;
    } else if (b.completion.kind == CompletionItemKind.Snippet) {
      return 1;
    }
  }
  return defaultComparator(a, b);
}

/// 1:1: `snippetDownComparator`.
int snippetDownComparator(CompletionItem a, CompletionItem b) {
  if (a.completion.kind != b.completion.kind) {
    if (a.completion.kind == CompletionItemKind.Snippet) {
      return 1;
    } else if (b.completion.kind == CompletionItemKind.Snippet) {
      return -1;
    }
  }
  return defaultComparator(a, b);
}

final Map<int, int Function(CompletionItem, CompletionItem)> _snippetComparators =
    <int, int Function(CompletionItem, CompletionItem)>{
  SnippetSortOrder.Top: snippetUpComparator,
  SnippetSortOrder.Bottom: snippetDownComparator,
  SnippetSortOrder.Inline: defaultComparator,
};

/// 1:1: `getSuggestionComparator(snippetConfig)`.
int Function(CompletionItem, CompletionItem) getSuggestionComparator(
        int snippetConfig) =>
    _snippetComparators[snippetConfig] ?? defaultComparator;

/// 1:1: the module-load `_executeCompletionItemProvider` command.
void registerSuggestCommands({
  required dynamic languageFeaturesService,
  required dynamic textModelService,
  void Function(String id, Function handler)? registerCommand,
}) {
  final void Function(String, Function) add = registerCommand ??
      (String id, Function handler) =>
          throw StateError('no command registry: $id');
  add('_executeCompletionItemProvider', (dynamic accessor, List<Object?> args) async {
    final Object? uri = args.isNotEmpty ? args[0] : null;
    final Object? position = args.length > 1 ? args[1] : null;
    final Object? triggerCharacter = args.length > 2 ? args[2] : null;
    final Object? maxItemsToResolve = args.length > 3 ? args[3] : null;
    assertType(URI.isUri(uri));
    assertType(Position.isIPosition(position));
    assertType(triggerCharacter is String || triggerCharacter == null);
    assertType(maxItemsToResolve is num || maxItemsToResolve == null);

    final dynamic completionProvider =
        languageFeaturesService.completionProvider;
    final dynamic ref =
        await textModelService.createModelReference(uri);
    try {
      final Map<String, Object?> result = <String, Object?>{
        'incomplete': false,
        'suggestions': <dynamic>[],
      };
      final List<Future<void>> resolving = <Future<void>>[];
      final dynamic actualPosition = ref.object.textEditorModel
          .validatePosition(position);
      final CompletionItemModel completions = await provideSuggestionItems(
          completionProvider, ref.object.textEditorModel,
          actualPosition as Position, null, <String, Object?>{
        'triggerCharacter': triggerCharacter,
        'triggerKind': triggerCharacter != null
            ? CompletionTriggerKind.TriggerCharacter
            : CompletionTriggerKind.Invoke,
      });
      for (final CompletionItem item in completions.items) {
        if (resolving.length < ((maxItemsToResolve as int?) ?? 0)) {
          resolving.add(item.resolve(CancellationToken.none));
        }
        result['incomplete'] =
            (result['incomplete'] as bool) || (item.container.incomplete as bool);
        (result['suggestions'] as List<dynamic>).add(item.completion);
      }
      try {
        await Future.wait(resolving);
        return result;
      } finally {
        Future<void>.delayed(const Duration(milliseconds: 100),
            () => completions.disposable.dispose());
      }
    } finally {
      ref.dispose();
    }
  });
}
