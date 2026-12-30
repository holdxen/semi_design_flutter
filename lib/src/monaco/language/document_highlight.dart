// Document-highlight providers and the service that merges them.
//
// Mirrors upstream `getOccurrencesAtPosition` (wordHighlighter.ts), including
// the two provider-selection modes:
//
// * default (`mergeProviders: false`, upstream's
//   `editor.occurrencesHighlightFromAllProviders: false`): providers are asked
//   in priority order and the first non-null answer wins. An empty list is a
//   valid answer and stops the search; null/undefined or a thrown error falls
//   through to the next provider.
// * `mergeProviders: true`: every matching non-textual provider is queried and
//   all non-null results are merged in priority order; duplicate ranges are
//   dropped, keeping the highest-priority provider's entry. Like upstream
//   `getOccurrencesAtPosition`, the built-in textual fallback is only used in
//   merge mode when no other provider is registered.
//
// Upstream also registers `TextualDocumentHighlightProvider` for every
// language (`contrib/wordHighlighter/browser/textualHighlightProvider.ts`), so
// plain word occurrences are highlighted even without a language provider.
// [DocumentHighlightService] does the same through
// [DefaultTextualDocumentHighlightProvider], registered at the lowest priority.
import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/piece_tree_types.dart' show FindMatch;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import '../textbuffer/text_model_search.dart';
import '../textbuffer/word_character_classifier.dart' show usualWordSeparators;
import 'language_configuration.dart'
    show languageRegexAllMatches, wordPatternRegexFlags;
import 'language_features.dart';

/// Mirrors upstream `DocumentHighlightKind`.
enum DocumentHighlightKind { text, read, write }

/// Mirrors upstream `DocumentHighlight`: a range that deserves special
/// attention, usually a background-colour highlight.
class DocumentHighlight {
  const DocumentHighlight({
    required this.range,
    this.kind = DocumentHighlightKind.text,
  });

  final Range range;

  /// Defaults to [DocumentHighlightKind.text] like upstream's `kind?:`.
  final DocumentHighlightKind kind;

  @override
  String toString() => 'DocumentHighlight(${kind.name}, $range)';
}

abstract interface class DocumentHighlightProvider {
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  );
}

/// Marker interface for upstream's `TextualDocumentHighlightProvider`.
///
/// In merge mode `getOccurrencesAtPosition` filters these providers out as
/// long as any other provider is registered; the fallback is only used when
/// no language provider exists.
abstract interface class TextualDocumentHighlightProvider
    implements DocumentHighlightProvider {}

/// Mirrors upstream `MultiDocumentHighlightProvider`: returns occurrences of
/// the symbol under [position] for the primary model *and* the other models the
/// editor should highlight (`occurrencesHighlight: 'multiFile'`).
///
/// The result is keyed by the model object (upstream's `ResourceMap` keyed by
/// `model.uri`; the Dart `Document` has no URI, so identity stands in for it).
/// Upstream's `TextualMultiDocumentHighlightFeature` registers the built-in
/// textual provider in both provider registries; [DocumentHighlightService]
/// does the same.
abstract interface class MultiDocumentHighlightProvider {
  Future<Map<Document, List<DocumentHighlight>>?>
  provideMultiDocumentHighlights(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  );
}

/// Upstream's default word definition (`DEFAULT_WORD_REGEXP` in
/// `common/core/wordHelper.ts`): numbers with an optional decimal part, or a
/// run of characters that are neither whitespace nor one of
/// [usualWordSeparators].
/// 1:1: `DEFAULT_WORD_REGEXP` (`wordHelper.ts:50` via `createWordRegExp`,
/// `USUAL_WORD_SEPARATORS = '\`~!@#$%^&*()-=+[{]}\\|;:\'",.<>/?'`).
///
/// The separator set is the upstream one verbatim, so braces (`{`/`}`) split
/// words exactly like VS Code (an earlier port omitted `{[}]`, which made
/// `{"a": 1}` treat `1}` as one word for double-click / word highlight /
/// smart-select).
const String defaultWordPattern =
    r'''(-?\d*\.\d\w*)|([^`~!@#$%^&*()\-=+\[\{\}\]\\|;:'",.<>/?\s]+)''';

/// Mirrors upstream `IWordAtPosition` / `getWordAtPosition`.
class WordAtPosition {
  const WordAtPosition({
    required this.word,
    required this.startColumn,
    required this.endColumn,
  });

  /// The matched text.
  final String word;

  /// 1-based inclusive start column.
  final int startColumn;

  /// 1-based inclusive end column (the caret may sit at this column).
  final int endColumn;

  @override
  String toString() => 'WordAtPosition($word, $startColumn..$endColumn)';
}

/// 1:1: `model.getWordAtPosition(position)` for the default word definition
/// (or a language's `wordPattern` when supplied).
///
/// A position touches a word when `startColumn <= column <= endColumn`, so the
/// caret at the end of `foo` belongs to `foo` and the caret at the start of
/// `bar` belongs to `bar` — the same inclusive-end rule as upstream
/// `getWordAtText`. Whitespace and separator runs return null.
WordAtPosition? getWordAtPosition(
  Document model,
  Position position, {
  String? wordPattern,
  String wordPatternFlags = '',
}) {
  final int lineCount = model.getLineCount();
  if (lineCount <= 0) return null;
  final int line = position.lineNumber.clamp(1, lineCount);
  final String text = model.getLineContent(line);
  final int column = position.column.clamp(1, text.length + 1);
  final bool custom = wordPattern != null && wordPattern.isNotEmpty;
  final String source = custom ? wordPattern : defaultWordPattern;
  // Upstream `model.getWordAtPosition` resolves the word definition through
  // `ensureValidWordDefinition`, which keeps all flags of a global regex and
  // otherwise recompiles with `g` + `i`/`m`/`u` only.
  final String? flags = custom ? wordPatternRegexFlags(wordPatternFlags) : '';
  if (flags == null) return null;
  for (final RegExpMatch match in languageRegexAllMatches(
    source,
    text,
    flags,
  )) {
    if (match.end == match.start) continue;
    final int startColumn = match.start + 1;
    final int endColumn = match.end + 1;
    if (startColumn <= column && column <= endColumn) {
      return WordAtPosition(
        word: match.group(0)!,
        startColumn: startColumn,
        endColumn: endColumn,
      );
    }
  }
  return null;
}

/// Upstream's built-in `TextualDocumentHighlightProvider`: highlight every
/// occurrence of the word under the position, with kind
/// [DocumentHighlightKind.text].
///
/// It uses the same plain, case-sensitive, whole-word search as upstream:
/// `model.findMatches(word.word, true, false, true, USUAL_WORD_SEPARATORS,
/// false)`.
class DefaultTextualDocumentHighlightProvider
    implements
        TextualDocumentHighlightProvider,
        MultiDocumentHighlightProvider {
  const DefaultTextualDocumentHighlightProvider();

  /// 1:1: `LIMIT_FIND_COUNT` in `textModel.ts` (upstream `findMatches` default).
  static const int limit = 999;

  @override
  Future<List<DocumentHighlight>?> provideDocumentHighlights(
    Document model,
    Position position,
    CancellationToken token,
  ) => provideDocumentHighlightsWithWordPattern(
    model,
    position,
    token,
    wordPattern: null,
  );

  /// Same as [provideDocumentHighlights], using the language's `wordPattern`
  /// when one is configured (upstream's `model.getWordAtPosition` resolves the
  /// word through the language configuration).
  Future<List<DocumentHighlight>?> provideDocumentHighlightsWithWordPattern(
    Document model,
    Position position,
    CancellationToken token, {
    required String? wordPattern,
    String wordPatternFlags = '',
  }) async {
    if (token.isCancelled) return const <DocumentHighlight>[];
    final WordAtPosition? word = getWordAtPosition(
      model,
      position,
      wordPattern: wordPattern,
      wordPatternFlags: wordPatternFlags,
    );
    if (word == null) return const <DocumentHighlight>[];
    final List<FindMatch> matches = TextModelSearch.findMatches(
      model,
      SearchParams(word.word, false, true, usualWordSeparators),
      model.getFullModelRange(),
      false,
      limit,
    );
    if (token.isCancelled) return const <DocumentHighlight>[];
    return <DocumentHighlight>[
      for (final FindMatch match in matches)
        DocumentHighlight(range: match.range, kind: DocumentHighlightKind.text),
    ];
  }

  /// 1:1: `TextualDocumentHighlightProvider.provideMultiDocumentHighlights`:
  /// finds the word under [position] in the primary model and in every other
  /// model, returning one map entry per model. Entries are written even when a
  /// model has no match (an empty highlight list is a valid answer), exactly
  /// like upstream's `result.set(model.uri, highlights)`.
  @override
  Future<Map<Document, List<DocumentHighlight>>> provideMultiDocumentHighlights(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  ) => provideMultiDocumentHighlightsWithWordPattern(
    primaryModel,
    position,
    otherModels,
    token,
    wordPattern: null,
  );

  /// Same as [provideMultiDocumentHighlights], using the primary controller's
  /// language `wordPattern` (upstream resolves the word through
  /// `primaryModel.getWordAtPosition`, which honours the language configuration).
  Future<Map<Document, List<DocumentHighlight>>>
  provideMultiDocumentHighlightsWithWordPattern(
    Document primaryModel,
    Position position,
    List<Document> otherModels,
    CancellationToken token, {
    required String? wordPattern,
    String wordPatternFlags = '',
  }) async {
    final Map<Document, List<DocumentHighlight>> result =
        <Document, List<DocumentHighlight>>{};
    if (token.isCancelled) return result;
    final WordAtPosition? word = getWordAtPosition(
      primaryModel,
      position,
      wordPattern: wordPattern,
      wordPatternFlags: wordPatternFlags,
    );
    if (word == null) return result;
    for (final Document model in <Document>[primaryModel, ...otherModels]) {
      if (token.isCancelled) return result;
      final List<FindMatch> matches = TextModelSearch.findMatches(
        model,
        SearchParams(word.word, false, true, usualWordSeparators),
        model.getFullModelRange(),
        false,
        limit,
      );
      result[model] = <DocumentHighlight>[
        for (final FindMatch match in matches)
          DocumentHighlight(
            range: match.range,
            kind: DocumentHighlightKind.text,
          ),
      ];
    }
    return result;
  }
}

class DocumentHighlightService {
  DocumentHighlightService([
    LanguageFeatureRegistry<DocumentHighlightProvider>? registry,
    bool includeTextualProvider = true,
    LanguageFeatureRegistry<MultiDocumentHighlightProvider>?
    multiDocumentRegistry,
  ]) : registry =
           registry ?? LanguageFeatureRegistry<DocumentHighlightProvider>(),
       multiDocumentRegistry =
           multiDocumentRegistry ??
           LanguageFeatureRegistry<MultiDocumentHighlightProvider>() {
    if (includeTextualProvider) {
      // Upstream registers the textual provider with the wildcard selector
      // `'*'` (`textualHighlightProvider.ts:86-87` for both
      // `documentHighlightProvider` and `multiDocumentHighlightProvider`),
      // which scores 5 for *every* candidate language
      // (`languageSelector.ts:45-60`) and therefore never depends on the
      // model's URI. The port previously registered
      // `LanguageSelector.pattern(RegExp('.*'))`, which matched only by
      // accident on the legacy language-id path (`matches` ran the regex over
      // the language id) and scores 0 on the candidate path whenever the host
      // supplied no `documentUri` — dropping the fallback that is supposed to
      // answer when no language provider does.
      this.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: const DefaultTextualDocumentHighlightProvider(),
        // Below every user provider: only consulted when lighter providers have
        // no answer (default mode) or when no other provider exists (merge).
        priority: -1000,
      );
      // Upstream `TextualMultiDocumentHighlightFeature` also registers the
      // textual provider for `multiDocumentHighlightProvider`.
      this.multiDocumentRegistry.register(
        selector: const LanguageSelector.language('*'),
        provider: const DefaultTextualDocumentHighlightProvider(),
        priority: -1000,
      );
    }
  }

  final LanguageFeatureRegistry<DocumentHighlightProvider> registry;

  /// Upstream `multiDocumentHighlightProvider`: consulted by
  /// `getOccurrencesAcrossMultipleModels` when `occurrencesHighlight` is
  /// `multiFile` and other editors/models are available.
  final LanguageFeatureRegistry<MultiDocumentHighlightProvider>
  multiDocumentRegistry;

  /// Queries one provider. The built-in textual fallback receives the
  /// controller's language `wordPattern`, mirroring upstream's
  /// `model.getWordAtPosition` inside `TextualDocumentHighlightProvider`.
  Future<List<DocumentHighlight>?> _provide(
    DocumentHighlightProvider provider,
    MonacoEditorController controller,
    Position position,
    CancellationToken token,
  ) {
    if (provider is DefaultTextualDocumentHighlightProvider) {
      return provider.provideDocumentHighlightsWithWordPattern(
        controller.model,
        position,
        token,
        wordPattern: controller.languageConfiguration?.wordPattern,
        wordPatternFlags:
            controller.languageConfiguration?.wordPatternFlags ?? '',
      );
    }
    return provider.provideDocumentHighlights(
      controller.model,
      position,
      token,
    );
  }

  /// [mergeProviders] mirrors upstream's
  /// `editor.occurrencesHighlightFromAllProviders` option and defaults to
  /// `false` like upstream: only the highest-priority provider that returns a
  /// non-null list contributes. Pass `true` to merge all matching providers.
  Future<List<DocumentHighlight>> provideHighlights({
    required MonacoEditorController controller,
    required Position position,
    bool mergeProviders = false,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // `getOccurrencesAtPosition` walks `registry.ordered(model)`
    // (`wordHighlighter.ts:47`), which is candidate-scored
    // (`languageFeatureRegistry.ts:171-203`) and returned in
    // `_compareByScoreAndTime` order (`:210-232`); the language-id-only
    // `providersFor` keeps registrations the ordered list dropped (scheme/glob
    // or unsynchronized) and ranks the rest by registration priority instead
    // of the selector score. Both the `first(...)` single-provider walk
    // (`:59-69`) and the `mergeProviders` parallel walk (`:50-57`) consume
    // that same ordered list, as does the port below.
    final List<DocumentHighlightProvider> ordered = registry
        .providersForCandidate(controller.languageFeatureCandidate);
    if (!mergeProviders) {
      for (final DocumentHighlightProvider provider in ordered) {
        if (effectiveToken.isCancelled) break;
        try {
          final List<DocumentHighlight>? highlights = await _provide(
            provider,
            controller,
            position,
            effectiveToken,
          );
          if (effectiveToken.isCancelled) return <DocumentHighlight>[];
          // Upstream accepts any non-null result, including an empty list.
          if (highlights != null) return highlights;
        } catch (_) {
          continue;
        }
      }
      return <DocumentHighlight>[];
    }
    // Upstream merge mode ignores the textual fallback as long as at least one
    // language provider is registered.
    final List<DocumentHighlightProvider> nonTextual = ordered
        .where(
          (DocumentHighlightProvider provider) =>
              provider is! TextualDocumentHighlightProvider,
        )
        .toList(growable: false);
    final List<DocumentHighlightProvider> providers = nonTextual.isNotEmpty
        ? nonTextual
        : ordered;
    final List<DocumentHighlight> result = <DocumentHighlight>[];
    final Set<String> seenRanges = <String>{};
    for (final DocumentHighlightProvider provider in providers) {
      if (effectiveToken.isCancelled) break;
      try {
        final List<DocumentHighlight>? highlights = await _provide(
          provider,
          controller,
          position,
          effectiveToken,
        );
        if (highlights == null || effectiveToken.isCancelled) continue;
        for (final DocumentHighlight highlight in highlights) {
          // Upstream `mergeHighlights` deduplicates by the exact range and
          // keeps the first (highest-priority) provider's entry.
          final String key =
              '${highlight.range.startLineNumber}:'
              '${highlight.range.startColumn}:'
              '${highlight.range.endLineNumber}:'
              '${highlight.range.endColumn}';
          if (seenRanges.add(key)) {
            result.add(highlight);
          }
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }

  /// 1:1: `getOccurrencesAcrossMultipleModels` (wordHighlighter.ts): ask the
  /// matching multi-document providers in priority order and return the first
  /// non-null answer. An empty map is a valid answer and stops the search,
  /// like upstream `first(...)` with a `result !== undefined && result !== null`
  /// predicate.
  ///
  /// Each provider only receives the other controllers its selector matches
  /// (`score(provider.selector, otherModel.uri, otherModel.getLanguageId(), ...)
  /// > 0` upstream; here the equivalent registry lookup decides). The
  /// primary model is always queried.
  Future<Map<Document, List<DocumentHighlight>>> provideMultiModelHighlights({
    required MonacoEditorController controller,
    required Position position,
    required List<MonacoEditorController> otherControllers,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    // `getOccurrencesAcrossMultipleModels` walks `registry.ordered(model)` for
    // the primary model (`wordHighlighter.ts:92`) and, per provider, filters
    // the other models with `shouldSynchronizeModel(otherModel)` followed by
    // `score(provider.selector, otherModel.uri, otherModel.getLanguageId(),
    // true, undefined, undefined) > 0` (`:97-103`). Both legs are
    // candidate-scored, so both the provider list and the membership test move
    // off the language-id-only `providersFor`.
    final List<MultiDocumentHighlightProvider> ordered = multiDocumentRegistry
        .providersForCandidate(controller.languageFeatureCandidate);
    for (final MultiDocumentHighlightProvider provider in ordered) {
      if (effectiveToken.isCancelled) break;
      final List<Document> otherModels = <Document>[
        for (final MonacoEditorController other in otherControllers)
          if (multiDocumentRegistry
              .providersForCandidate(other.languageFeatureCandidate)
              .contains(provider))
            other.model,
      ];
      try {
        final Map<Document, List<DocumentHighlight>>? highlights =
            await _provideMulti(
              provider,
              controller,
              position,
              otherModels,
              effectiveToken,
            );
        if (effectiveToken.isCancelled) {
          return <Document, List<DocumentHighlight>>{};
        }
        if (highlights != null) return highlights;
      } catch (_) {
        continue;
      }
    }
    return <Document, List<DocumentHighlight>>{};
  }

  /// Multi-model counterpart of [_provide]; the built-in textual provider
  /// receives the controller's language `wordPattern`.
  Future<Map<Document, List<DocumentHighlight>>?> _provideMulti(
    MultiDocumentHighlightProvider provider,
    MonacoEditorController controller,
    Position position,
    List<Document> otherModels,
    CancellationToken token,
  ) {
    if (provider is DefaultTextualDocumentHighlightProvider) {
      return provider.provideMultiDocumentHighlightsWithWordPattern(
        controller.model,
        position,
        otherModels,
        token,
        wordPattern: controller.languageConfiguration?.wordPattern,
        wordPatternFlags:
            controller.languageConfiguration?.wordPatternFlags ?? '',
      );
    }
    return provider.provideMultiDocumentHighlights(
      controller.model,
      position,
      otherModels,
      token,
    );
  }
}
