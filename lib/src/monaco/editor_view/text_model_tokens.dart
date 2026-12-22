// Model-level tokenization part (`ITokenizationTextModelPart`,
// MON-CORE-03).
//
// Upstream `textModelTokens.ts` owns the per-line token store: it tokenizes in
// the background, keeps the tokenizer state at every line start, invalidates
// the suffix of the document after an edit, and exposes
//
//   getLineTokens(lineNumber): ILineTokens
//   onDidChangeTokens: Event<IModelTokensChangedEvent>
//   setTokens(tokens): void                      // test seam
//   setTokensProvider(provider): void
//   resetTokenization(): void
//
// The part also mirrors upstream `TokenizerSyntaxTokenBackend`
// (`common/model/tokens/tokenizerSyntaxTokenBackend.ts`), which subscribes to
// `TokenizationRegistry.onDidChange`: when the support of the model's language
// is registered, replaced or removed, the backend calls
// `todo_resetTokenization()` (flush the token store and fire a full-range
// `onDidChangeTokens`). [bindTokenizationRegistry] is that subscription.
// It covers theme colour-map changes too: upstream `setColorMap` fires
// `changedColorMap: true` with every registered language listed, and the
// backend's listener only checks whether the model's language is among them.
//
// This port keeps the same observable contract with synchronous, on-demand
// tokenization (a documented deviation: upstream tokenizes off the render
// thread and fires `onDidChangeTokens` after a recompute; here a line is
// tokenized when `getLineTokens` first asks for it, and the invalidation event
// is fired immediately with the affected line range).
//
// The port also mirrors upstream's cheap on-demand tokenization contract
// (`textModelTokens.ts:124-139` -> `tokenizerSyntaxTokenBackend.ts:265-276` ->
// `abstractSyntaxTokenBackend.ts:175-180` -> `tokenizationTextModelPart.ts:
// 198-210`):
//
//   hasAccurateTokensForLine(lineNumber): bool
//   isCheapToTokenize(lineNumber): bool
//   tokenizeIfCheap(lineNumber): void       // forceTokenization when cheap
//   forceTokenization(lineNumber): void
//
// Cheap means the line's tokens are already accurate (`line <= _validLineCount`)
// or the line is the first invalid line and shorter than upstream's
// `CHEAP_TOKENIZATION_LENGTH_LIMIT` (2048). `tokenizeIfCheap` only extends the
// valid prefix when cheap; otherwise the store is left untouched. The following
// read is upstream's pure store read (`ContiguousTokensStore.getTokens`), which
// for an untokenized line yields one whole-line `Other` token — not a
// synchronous full-document tokenization. `getLineTokens` keeps the port's
// eager on-demand behavior; `getLineTokensWithoutTokenizing` is the read half
// upstream `getLineTokens` performs, used by quickSuggestions after
// `tokenizeIfCheap`.

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../language/language_configuration.dart';
import '../language/language_features.dart' show MonacoDisposable;
import '../language/tokenization/line_limit.dart';
import '../language/tokenization/null_tokenize.dart';
import '../language/tokenization/tokenization_registry.dart';
import '../language/tokenization/tokenization_types.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import 'text_model.dart' show TextModel;

/// 1:1: `IModelTokensChangedEvent`.
///
/// Upstream carries the changed ranges (`ranges`) and the validity state used
/// by the view; the port keeps the ranges and the version they belong to.
class ModelTokensChangedEvent {
  const ModelTokensChangedEvent({
    required this.ranges,
    required this.versionId,
  });

  /// 1-based inclusive line ranges whose tokens changed.
  final List<Range> ranges;

  /// The model version the event was produced for.
  final int versionId;

  @override
  String toString() =>
      'ModelTokensChangedEvent(${ranges.map((Range r) => '${r.startLineNumber}-${r.endLineNumber}').join(', ')}, v$versionId)';
}

/// One line's token stream (`ILineTokens`): the tokens plus the state at the
/// end of the line (which is the next line's start state).
class ModelLineTokens {
  const ModelLineTokens({required this.tokens, required this.endState});

  final List<TokenizedToken> tokens;
  final TokenizerState? endState;

  /// 1:1: `LineTokens.findTokenIndexAtOffset(offset)`
  /// (`common/tokens/lineTokens.ts:202-204`), which forwards to
  /// `findIndexInTokensArray` (`:61-84`).
  ///
  /// Returns the token containing [offset]: the first token whose exclusive end
  /// offset is greater than [offset]. When [offset] equals a token's end offset
  /// it is the first character of the next token, so the *next* token is
  /// returned (upstream's `endOffset === desiredIndex -> mid + 1`); offsets
  /// before the first/last token clamp to the first/last token. An empty token
  /// list is index 0 (upstream's `tokens.length <= 2` guard).
  int findTokenIndexAtOffset(int offset) =>
      findLineTokenIndexAtOffset(tokens, offset);
}

/// 1:1: `LineTokens.findIndexInTokensArray` (`common/tokens/lineTokens.ts:
/// 61-84`), over the port's [TokenizedToken] list.
///
/// Upstream stores `(endOffset, metadata)` pairs and binary-searches on
/// `endOffset`; the port's [TokenizedToken.endIndex] is that exclusive end
/// offset. The `endOffset == desiredIndex` branch returns `mid + 1`, so the
/// token starting at [offset] wins over the one ending there.
int findLineTokenIndexAtOffset(List<TokenizedToken> tokens, int offset) {
  if (tokens.length <= 1) return 0;
  int low = 0;
  int high = tokens.length - 1;
  while (low < high) {
    final int mid = low + ((high - low) ~/ 2);
    final int endOffset = tokens[mid].endIndex;
    if (endOffset == offset) {
      return mid + 1;
    } else if (endOffset < offset) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

/// Upstream `Constants.CHEAP_TOKENIZATION_LENGTH_LIMIT`
/// (`common/model/textModelTokens.ts:26-28`): only a line shorter than this may
/// be tokenized synchronously on demand when it is the first invalid line.
///
/// This is *not* `editor.maxTokenizationLineLength` (the configuration default
/// is 20000): upstream `isCheapToTokenize` compares against this fixed 2048
/// limit, while `maxTokenizationLineLength` only decides whether a line that
/// is tokenized at all gets the null-tokenization fallback.
const int kCheapTokenizationLengthLimit = 2048;

/// Tokenization part of a [TextModel].
///
/// The part is created by [TextModel] and exposed as `model.tokenization`; it
/// never tokenizes unless a support is installed with [setTokensProvider], and
/// falls back to "no tokens" when none is.
class TextModelTokenization extends ChangeNotifier {
  TextModelTokenization(this.model);

  final TextModel model;
  TokenizationSupport? _support;

  /// Tokens per 1-based line index; null means "not computed yet".
  final List<ModelLineTokens?> _lineCache = <ModelLineTokens?>[];

  /// The number of leading lines whose tokens are valid ([_lineCache] prefix).
  int _validLineCount = 0;

  /// The registry this part is bound to, or null (see
  /// [bindTokenizationRegistry]).
  LanguageTokenizationRegistry? _registry;

  /// The registry bound with [bindTokenizationRegistry], or null.
  ///
  /// Consumers that resolve a tokenizer from another registry (the editor
  /// widget owns one per `Monaco` instance) compare this with their current
  /// registry before reading the cached lines.
  LanguageTokenizationRegistry? get tokenizationRegistry => _registry;

  void Function(TokenizationSupportChangedEvent)? _registryListener;
  void Function(String)? _languageListener;

  /// The language-configuration registry this part is bound to, or null (see
  /// [bindLanguageConfigurationRegistry]).
  LanguageConfigurationRegistry? _languageConfigurationRegistry;

  /// Subscription to [LanguageConfigurationRegistry.onDidChange].
  MonacoDisposable? _languageConfigurationSubscription;

  /// The language-configuration service this part is bound to, or null (see
  /// [bindLanguageConfigurationService]).
  LanguageConfigurationService? _languageConfigurationService;

  /// Subscription to [LanguageConfigurationService.onDidChange].
  MonacoDisposable? _languageConfigurationServiceSubscription;

  final List<void Function(ModelTokensChangedEvent)> _listeners =
      <void Function(ModelTokensChangedEvent)>[];

  /// Listeners for `onDidChangeLanguageConfiguration`.
  final List<void Function()> _languageConfigurationListeners =
      <void Function()>[];

  /// The installed tokenizer support, or null.
  TokenizationSupport? get tokenizationSupport => _support;

  /// 1:1: `setTokensProvider` (`setTokens` in older upstream versions).
  ///
  /// Installing a support invalidates every cached line; passing null turns
  /// tokenization off (upstream's `nullTokenize` path returns no tokens).
  void setTokensProvider(TokenizationSupport? support) {
    if (identical(_support, support) && _validLineCount > 0) return;
    _support = support;
    resetTokenization();
  }

  /// 1:1: the registry subscription of upstream `TokenizerSyntaxTokenBackend`:
  ///
  /// ```ts
  /// this._register(TokenizationRegistry.onDidChange((e) => {
  ///   const languageId = this.getLanguageId();
  ///   if (e.changedLanguages.indexOf(languageId) === -1) return;
  ///   this.todo_resetTokenization();
  /// }));
  /// this.todo_resetTokenization();
  /// ```
  ///
  /// The part adopts the support currently registered for
  /// [TextModel.languageId] (upstream `initializeTokenization` reads
  /// `TokenizationRegistry.get(languageId)` rather than a provider installed by
  /// the host) and then — on every registry change that names the model's
  /// language — drops the cached lines and fires a full-range
  /// [ModelTokensChangedEvent] (`todo_resetTokenization(changedLanguages)`).
  ///
  /// A theme colour-map change (`LanguageTokenizationRegistry.setColorMap`)
  /// takes this same path: upstream fires `changedColorMap: true` with every
  /// registered language in `changedLanguages`
  /// (`tokenizationRegistry.ts:95-101`), and `TokenizerSyntaxTokenBackend`
  /// does not inspect the flag separately — it only tests whether the model's
  /// language is listed (`tokenizerSyntaxTokenBackend.ts:51-57`). Models whose
  /// language has a registered support are therefore flushed and re-tokenized
  /// from line 1; a model whose language is unregistered is not listed and
  /// stays untouched.
  void bindTokenizationRegistry(LanguageTokenizationRegistry registry) {
    if (!identical(_registry, registry)) {
      unbindTokenizationRegistry();
      _registry = registry;
      _registryListener = _handleRegistryChanged;
      registry.addChangeListener(_registryListener!);
      // A language change recreates the upstream backend from the registry
      // (`TextModel._tokenizationChanged`), so keep the support in sync.
      _languageListener = _handleLanguageChanged;
      model.addLanguageListener(_languageListener!);
    }
    _adoptRegistrySupport();
    // Upstream fires `todo_resetTokenization()` once when the backend is
    // created, so a freshly bound part announces the (possibly empty) change
    // like the constructor does.
    _forceResetTokenization();
  }

  /// Detaches from the registry bound with [bindTokenizationRegistry].
  void unbindTokenizationRegistry() {
    final LanguageTokenizationRegistry? registry = _registry;
    final void Function(TokenizationSupportChangedEvent)? registryListener =
        _registryListener;
    if (registry != null && registryListener != null) {
      registry.removeChangeListener(registryListener);
    }
    final void Function(String)? languageListener = _languageListener;
    if (languageListener != null) {
      model.removeLanguageListener(languageListener);
    }
    _registry = null;
    _registryListener = null;
    _languageListener = null;
  }

  void _adoptRegistrySupport() {
    final LanguageTokenizationRegistry? registry = _registry;
    if (registry == null) return;
    _support = registry.supportFor(model.languageId);
  }

  /// Upstream `TokenizerSyntaxTokenBackend`'s registry listener:
  ///
  /// ```ts
  /// this._register(TokenizationRegistry.onDidChange((e) => {
  ///   const languageId = this.getLanguageId();
  ///   if (e.changedLanguages.indexOf(languageId) === -1) return;
  ///   this.todo_resetTokenization();
  /// }));
  /// ```
  ///
  /// `changedColorMap` is deliberately not checked: `setColorMap` itself puts
  /// every registered support key into `changedLanguages`, so the language
  /// test below already decides whether this model resets. The clear + full
  /// range notification is `todo_resetTokenization()` (store flushed before
  /// the event, all lines announced, tokenizer re-resolved from the registry).
  void _handleRegistryChanged(TokenizationSupportChangedEvent event) {
    final LanguageTokenizationRegistry? registry = _registry;
    if (registry == null) return;
    if (!event.changedLanguages.contains(model.languageId)) return;
    // `todo_resetTokenization()`: flush first, then resolve the support
    // (`initializeTokenization`), then fire.
    _adoptRegistrySupport();
    _forceResetTokenization();
  }

  void _handleLanguageChanged(String languageId) {
    final LanguageTokenizationRegistry? registry = _registry;
    if (registry == null) return;
    // `setLanguage` already reset (and announced) the store; only the support
    // still has to follow the new language.
    _adoptRegistrySupport();
  }

  /// Binds this part to [registry]'s language-configuration change
  /// notification.
  ///
  /// 1:1: upstream `TextModel` subscribes to
  /// `_languageConfigurationService.onDidChange` and forwards the event to
  /// `_tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e)`
  /// (`common/model/textModel.ts:408-411`), which fires
  /// `onDidChangeLanguageConfiguration` when the event affects the model's
  /// language (`common/model/tokens/tokenizationTextModelPart.ts:127-131`):
  ///
  /// ```ts
  /// public handleLanguageConfigurationServiceChange(e): void {
  ///   if (e.affects(this._languageId)) {
  ///     this._onDidChangeLanguageConfiguration.fire({});
  ///   }
  /// }
  /// ```
  ///
  /// The port's [LanguageConfigurationRegistry] event names one language id,
  /// so "affects" is an equality check against the model's *current* language
  /// id, read at event time (so `setLanguage` needs no re-binding). Config
  /// changes do not flush the token store upstream — token types come from the
  /// `TokenizationRegistry` support, not the language configuration — so this
  /// only emits [addLanguageConfigurationChangeListener] events and never an
  /// [ModelTokensChangedEvent]. Binding itself does not fire; only a real
  /// configuration change does.
  void bindLanguageConfigurationRegistry(
      LanguageConfigurationRegistry registry) {
    if (identical(_languageConfigurationRegistry, registry)) return;
    unbindLanguageConfigurationRegistry();
    _languageConfigurationRegistry = registry;
    _languageConfigurationSubscription =
        registry.onDidChange(_handleLanguageConfigurationChanged);
  }

  /// Binds this part to [service]'s language-configuration change
  /// notification, mirroring the exact upstream subscription
  /// (`common/model/textModel.ts:408-411` ->
  /// `common/model/tokens/tokenizationTextModelPart.ts:127-131`):
  ///
  /// ```ts
  /// this._register(this._languageConfigurationService.onDidChange(e => {
  ///   this._bracketPairs.handleLanguageConfigurationServiceChange(e);
  ///   this._tokenizationTextModelPart.handleLanguageConfigurationServiceChange(e);
  /// }));
  ///
  /// public handleLanguageConfigurationServiceChange(e): void {
  ///   if (e.affects(this._languageId)) {
  ///     this._onDidChangeLanguageConfiguration.fire({});
  ///   }
  /// }
  /// ```
  ///
  /// Unlike [bindLanguageConfigurationRegistry], this observes the
  /// service-level event: a global change (`languageId` null or empty; for
  /// example an `editor.language.brackets` override) affects every language
  /// and therefore fires this model's event, while a language-scoped change
  /// fires only when [LanguageConfigurationServiceChangeEvent.affects] the
  /// model's *current* language id. As above, no tokens are invalidated.
  /// Binding itself does not fire.
  void bindLanguageConfigurationService(LanguageConfigurationService service) {
    if (identical(_languageConfigurationService, service)) return;
    unbindLanguageConfigurationRegistry();
    _languageConfigurationService = service;
    _languageConfigurationServiceSubscription =
        service.onDidChange(_handleLanguageConfigurationServiceChanged);
  }

  /// Detaches both the registry bound with
  /// [bindLanguageConfigurationRegistry] and the service bound with
  /// [bindLanguageConfigurationService]. The name is kept for existing
  /// callers; it releases whichever language-configuration binding is active.
  void unbindLanguageConfigurationRegistry() {
    _languageConfigurationSubscription?.call();
    _languageConfigurationSubscription = null;
    _languageConfigurationRegistry = null;
    _languageConfigurationServiceSubscription?.call();
    _languageConfigurationServiceSubscription = null;
    _languageConfigurationService = null;
  }

  void _handleLanguageConfigurationChanged(
      LanguageConfigurationChangeEvent event) {
    if (event.languageId != model.languageId) return;
    _notifyLanguageConfigurationChanged();
  }

  void _handleLanguageConfigurationServiceChanged(
      LanguageConfigurationServiceChangeEvent event) {
    if (!event.affects(model.languageId)) return;
    _notifyLanguageConfigurationChanged();
  }

  /// Registers a listener for model language-configuration changes (upstream
  /// `ITokenizationTextModelPart.onDidChangeLanguageConfiguration`; the
  /// upstream event payload `IModelLanguageConfigurationChangedEvent` is
  /// empty).
  void addLanguageConfigurationChangeListener(void Function() listener) {
    _languageConfigurationListeners.add(listener);
  }

  /// Removes a listener added with [addLanguageConfigurationChangeListener].
  void removeLanguageConfigurationChangeListener(void Function() listener) {
    _languageConfigurationListeners.remove(listener);
  }

  void _notifyLanguageConfigurationChanged() {
    if (_languageConfigurationListeners.isEmpty) return;
    for (final void Function() listener
        in List<void Function()>.of(_languageConfigurationListeners)) {
      listener();
    }
  }

  void _forceResetTokenization() {
    _lineCache.clear();
    _validLineCount = 0;
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[_fullRange()],
      versionId: _versionId(),
    ));
  }

  /// 1:1: `resetTokenization()` — drops every cached state.
  void resetTokenization() {
    final int oldValid = _validLineCount;
    _lineCache.clear();
    _validLineCount = 0;
    if (oldValid > 0) {
      _notify(ModelTokensChangedEvent(
        ranges: <Range>[_fullRange()],
        versionId: _versionId(),
      ));
    }
  }

  /// Registers a listener for [ModelTokensChangedEvent].
  void addTokenChangeListener(
    void Function(ModelTokensChangedEvent) listener,
  ) {
    _listeners.add(listener);
  }

  /// Removes a listener added with [addTokenChangeListener].
  void removeTokenChangeListener(
    void Function(ModelTokensChangedEvent) listener,
  ) {
    _listeners.remove(listener);
  }

  /// 1:1: `hasAccurateTokensForLine(lineNumber)`
  /// (`tokenizerSyntaxTokenBackend.ts:265-270` ->
  /// `textModelTokens.ts:124-127`).
  ///
  /// Upstream:
  ///
  /// ```ts
  /// if (!this._tokenizer) {
  ///   return true;
  /// }
  /// const firstInvalidLineNumber = store.getFirstInvalidEndStateLineNumberOrMax();
  /// return lineNumber < firstInvalidLineNumber;
  /// ```
  ///
  /// The port's `_validLineCount` is the number of leading lines whose end
  /// state is valid, so `firstInvalidLineNumber == _validLineCount + 1`. With
  /// no tokenizer support every line reports accurate, like upstream's
  /// `!this._tokenizer` branch. Out-of-range numbers are clamped, matching
  /// [getLineTokens] (port deviation from upstream's `validateLineNumber`).
  bool hasAccurateTokensForLine(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (_support == null) return true;
    return line <= _validLineCount;
  }

  /// 1:1: `isCheapToTokenize(lineNumber)` (`textModelTokens.ts:129-139`):
  ///
  /// ```ts
  /// const firstInvalidLineNumber = store.getFirstInvalidEndStateLineNumberOrMax();
  /// if (lineNumber < firstInvalidLineNumber) {
  ///   return true;
  /// }
  /// if (lineNumber === firstInvalidLineNumber
  ///     && this._textModel.getLineLength(lineNumber) < 2048) {
  ///   return true;
  /// }
  /// return false;
  /// ```
  ///
  /// i.e. a line whose tokens are already accurate is always cheap, and the
  /// first invalid line is cheap only while it is shorter than
  /// [kCheapTokenizationLengthLimit]. Later unvalidated lines are not cheap:
  /// reaching them would first have to tokenize every line between line 1 and
  /// the caret. Without a tokenizer every line is cheap (upstream
  /// `TokenizerSyntaxTokenBackend.isCheapToTokenize`'s `!this._tokenizer`
  /// branch).
  bool isCheapToTokenize(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (_support == null) return true;
    final int firstInvalidLineNumber = _validLineCount + 1;
    if (line < firstInvalidLineNumber) return true;
    if (line == firstInvalidLineNumber &&
        _lineContent(line).length < kCheapTokenizationLengthLimit) {
      return true;
    }
    return false;
  }

  /// 1:1: `tokenizeIfCheap(lineNumber)` (`abstractSyntaxTokenBackend.ts:
  /// 175-180`):
  ///
  /// ```ts
  /// if (this.isCheapToTokenize(lineNumber)) {
  ///   this.forceTokenization(lineNumber);
  /// }
  /// ```
  ///
  /// When the line is not cheap the store is left untouched: the following
  /// [getLineTokensWithoutTokenizing] read yields the default whole-line
  /// `Other` stream (upstream `ContiguousTokensStore.getTokens`), so
  /// quickSuggestions classifies the caret as `other` rather than forcing a
  /// synchronous full-document tokenization. When cheap, tokenization extends
  /// the valid prefix only through [lineNumber] — exactly what upstream
  /// `updateTokensUntilLine` does.
  void tokenizeIfCheap(int lineNumber) {
    if (isCheapToTokenize(lineNumber)) {
      forceTokenization(lineNumber);
    }
  }

  /// 1:1: `forceTokenization(lineNumber)` (`tokenizerSyntaxTokenBackend.ts:
  /// 258-263`): `updateTokensUntilLine(builder, lineNumber)` tokenizes the
  /// invalid suffix through [lineNumber] (carrying each line's end state) and
  /// stores the results. With no support this is a no-op, like upstream's
  /// `_tokenizer?.updateTokensUntilLine(...)`.
  ///
  /// The on-demand port does not emit a token-change event here, matching its
  /// existing `getLineTokens` deviation; the state and tokens are still the
  /// same values upstream would store. Out-of-range line numbers are clamped.
  void forceTokenization(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (_support == null) return;
    _ensureValidThrough(line);
  }

  /// The pure store read upstream `getLineTokens` performs (`getLineTokens`
  /// calls `_tokens.getTokens(...)` and never tokenizes; `forceTokenization` /
  /// `tokenizeIfCheap` populate the store).
  ///
  /// For a line through the valid prefix this returns the cached
  /// [ModelLineTokens]. For a line that has not been tokenized (or a line whose
  /// cache entry is missing) it returns upstream `ContiguousTokensStore.getTokens`
  /// `:39-53`'s default stream: one token covering the whole line with default
  /// metadata — `StandardTokenType.Other`, which the port records as the
  /// canonical `text` token — and no end state. With no support installed the
  /// same whole-line `Other` stream is returned (upstream's
  /// `nullTokenizeEncoded` fallback; the language without a tokenizer has no
  /// real tokens).
  ///
  /// Unlike [getLineTokens] this never calls the tokenizer and never extends
  /// `_validLineCount`; out-of-range numbers are clamped.
  ModelLineTokens getLineTokensWithoutTokenizing(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    final TokenizationSupport? support = _support;
    if (support == null) {
      return ModelLineTokens(
        tokens: <TokenizedToken>[nullTokenizeToken(_lineLength(line))],
        endState: const NullTokenizeState(),
      );
    }
    if (line <= _validLineCount) {
      final ModelLineTokens? cached = _lineCache[line - 1];
      if (cached != null) return cached;
    }
    // Upstream `ContiguousTokensStore.getTokens` for a line that is not in the
    // token store yet: one token with default metadata (Other) spanning the
    // line. `nullTokenizeToken` is the port's canonical whole-line Other token.
    return ModelLineTokens(
      tokens: <TokenizedToken>[nullTokenizeToken(_lineLength(line))],
      endState: null,
    );
  }

  /// 1:1: `getLineTokens(lineNumber)` (`ITextModel.getLineTokens`).
  ///
  /// [lineNumber] is 1-based; out-of-range numbers are clamped to the model.
  /// Returns the tokens covering the whole line. With no support installed the
  /// result is upstream's null tokenization: one whole-line `Other` token.
  ///
  /// Port deviation: upstream `getLineTokens` only reads the token store and
  /// never tokenizes (see [getLineTokensWithoutTokenizing]); this method
  /// lazily tokenizes the invalid suffix through [lineNumber] first, which is
  /// what all existing port consumers rely on.
  ModelLineTokens getLineTokens(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    final TokenizationSupport? support = _support;
    if (support == null) {
      // Upstream `safeTokenize` (`textModelTokens.ts`): a language without a
      // registered tokenizer falls back to `nullTokenizeEncoded` and then
      // `LineTokens.convertToEndOffset(tokens, text.length)` — one `Other`
      // token spanning the whole line, never an empty token list.
      final int endColumn = _lineMaxColumn(line);
      return ModelLineTokens(
        tokens: <TokenizedToken>[nullTokenizeToken(endColumn - 1)],
        endState: const NullTokenizeState(),
      );
    }

    _ensureValidThrough(line);
    final ModelLineTokens? cached = _lineCache[line - 1];
    return cached ??
        const ModelLineTokens(tokens: <TokenizedToken>[], endState: null);
  }

  /// 1:1: `setTokens` test seam.
  ///
  /// Replaces the cached tokens for one line (and marks every line from it
  /// onwards invalid, like an upstream `setTokens` call that resets the store).
  void setTokens(int lineNumber, List<TokenizedToken> tokens, {TokenizerState? endState}) {
    final int lineCount = _lineCount();
    final int line = lineNumber.clamp(1, lineCount);
    _ensureCacheLength(line);
    _lineCache[line - 1] = ModelLineTokens(tokens: tokens, endState: endState);
    _validLineCount = line;
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[
        Range(line, 1, lineCount, _lineMaxColumn(lineCount)),
      ],
      versionId: _versionId(),
    ));
  }

  /// Called by the owning model after a content change: invalidates the line
  /// suffix starting at the first changed line (upstream does the same in
  /// `_invalidateLineTokens`), then notifies observers.
  void handleContentChanged(DocumentContentChangedEvent event) {
    if (_support == null) return;
    final int firstChangedLine = _firstChangedLine(event);
    final int lineCount = _lineCount();
    final int fromLine = firstChangedLine.clamp(1, lineCount);
    if (fromLine <= _validLineCount) {
      if (_lineCache.length > fromLine - 1) {
        _lineCache.removeRange(fromLine - 1, _lineCache.length);
      }
      _validLineCount = fromLine - 1;
    }
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[
        Range(fromLine, 1, lineCount, _lineMaxColumn(lineCount)),
      ],
      versionId: event.versionId,
    ));
  }

  int _firstChangedLine(DocumentContentChangedEvent event) {
    if (event.changes.isEmpty) return 1;
    int first = event.changes.first.range.startLineNumber;
    for (final DocumentContentChange change in event.changes) {
      if (change.range.startLineNumber < first) first = change.range.startLineNumber;
    }
    return first;
  }

  Range _fullRange() {
    final int lineCount = _lineCount();
    return Range(1, 1, lineCount, _lineMaxColumn(lineCount));
  }

  void _ensureCacheLength(int line) {
    while (_lineCache.length < line) {
      _lineCache.add(null);
    }
  }

  /// Tokenizes lines `_validLineCount + 1 .. line`, carrying state across them.
  void _ensureValidThrough(int line) {
    final TokenizationSupport support = _support!;
    if (line <= _validLineCount) return;
    _ensureCacheLength(line);
    TokenizerState state = _validLineCount == 0
        ? support.initialState
        : (_lineCache[_validLineCount - 1]?.endState ?? support.initialState);
    for (int current = _validLineCount + 1; current <= line; current++) {
      final String content = _lineContent(current);
      final LanguageTokenizationRegistry? registry = _registry;
      TokenizationLineResult result;
      try {
        // Upstream's registered tokenizer skips a line at or above
        // `editor.maxTokenizationLineLength` (`MonarchTokenizer.tokenizeEncoded`
        // `monarchLexer.ts:489`; `TokenizationSupportWithLineLimit.tokenizeEncoded`
        // `tokenizationSupportWithLineLimit.ts:40`) and returns
        // `nullTokenizeEncoded(encodedLanguageId, state)`: one whole-line
        // `Other` token, incoming state unchanged. The next line therefore
        // resumes from the state before the skipped line.
        //
        // The threshold is part of the registry-bound path (the port stores
        // the configured value on `LanguageTokenizationRegistry`). A support
        // installed directly with `setTokensProvider` and no registry has no
        // configured limit; like upstream's standalone `TokensProvider`
        // adapter (`standaloneLanguages.ts:428-439`, the recorded JSON/JSONC
        // deviation) it tokenizes every line. The value is resolved for the
        // model's language because upstream reads
        // `editor.maxTokenizationLineLength` with
        // `{ overrideIdentifier: model.getLanguageId() }`
        // (`monarchLexer.ts:430-437`,
        // `textMateTokenizationFeatureImpl.ts:305-309,530-538`).
        result = registry == null
            ? support.tokenizeLine(content, state)
            : tokenizeLineWithLineLimit(
                support: support,
                line: content,
                state: state,
                maxTokenizationLineLength: registry
                    .maxTokenizationLineLengthFor(model.languageId),
              );
      } catch (_) {
        // Upstream `safeTokenize` (`textModelTokens.ts`): the tokenizer's error
        // is reported (`onUnexpectedError`) and the line falls back to
        // `nullTokenizeEncoded`, which keeps the line's start state so the next
        // line resumes where this one began.
        result = nullTokenize(model.languageId, state, content.length);
      }
      _lineCache[current - 1] =
          ModelLineTokens(tokens: result.tokens, endState: result.endState);
      state = result.endState;
    }
    _validLineCount = line;
  }

  void _notify(ModelTokensChangedEvent event) {
    for (final void Function(ModelTokensChangedEvent) listener
        in List<void Function(ModelTokensChangedEvent)>.of(_listeners)) {
      listener(event);
    }
    notifyListeners();
  }

  int _lineCount() => model.getLineCount().clamp(1, 0x7FFFFFFF);

  int _clampedLine(int lineNumber) => lineNumber.clamp(1, _lineCount());

  String _lineContent(int line) => model.getLineContent(line);

  int _lineLength(int line) => model.getLineContent(line).length;

  int _lineMaxColumn(int line) => model.getLineMaxColumn(line);

  int _versionId() => model.getVersionId();

  @override
  void dispose() {
    unbindLanguageConfigurationRegistry();
    unbindTokenizationRegistry();
    _listeners.clear();
    _languageConfigurationListeners.clear();
    _lineCache.clear();
    _validLineCount = 0;
    _support = null;
    super.dispose();
  }
}
