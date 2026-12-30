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
//
// Encoded model store (wave139): upstream `textModelTokens.ts` stores encoded
// `LineTokens` (`safeTokenize` -> `tokenizeEncoded` -> `convertToEndOffset`),
// and `EncodedTokensProvider`s therefore drive editor model rendering. This
// part keeps the classic `ModelLineTokens` store (typed `TokenizedToken`
// streams read by the typed renderer) and adds the encoded store next to it
// for every support that has an encoded projection ([EncodedTokenizationSupport]
// directly, or a classic support wrapped by the registry's
// `ClassicEncodedTokenizationSupport` when a token theme is installed):
//
//   * `_encodedLineCache` holds one [ModelLineEncodedTokens] per line:
//     end-offset pairs `[endOffset, metadata, ...]` plus the tokenizer end
//     state, exactly what upstream `ContiguousTokensStore` + the state store
//     hold after `safeTokenize` (`textModelTokens.ts:426-443`);
//   * `getLineEncodedTokens(line)` / `forceTokenization(line)` lazily fill the
//     invalid suffix through `line`, carrying the state and applying the
//     `safeTokenize` fallbacks (line limit, throwing provider, throwing
//     `getInitialState` -> tokenizer absent for the model);
//   * `getLineEncodedTokensWithoutTokenizing(line)` is the pure store read
//     (`ContiguousTokensStore.getTokens`): a not-yet-tokenized line yields the
//     default `[lineLength, defaultMetadata]` stream;
//   * `setEncodedTokens(...)` is the encoded test seam;
//   * edits (`handleContentChanged`), `resetTokenization()`, registry changes
//     (support replaced/removed, `setColorMap`, line-limit option change),
//     language switches and `dispose()` clear both stores;
//   * `hasAccurateTokensForLine` / `isCheapToTokenize` / `tokenizeIfCheap`
//     follow the encoded prefix when an encoded support is active.
//
// `Monaco.colorizeModelLine` reads `MonacoModel.tokenization` when that
// model's language has encoded support (`forceTokenization` then
// `getLineEncodedTokens`), so a repeated colorize reuses the cached prefix
// instead of re-tokenizing it. Still unchanged: the classic `getLineTokens`
// path of an encoded-only provider keeps its documented `nullTokenize`
// fallback (the typed editor renderer reads `TokenizedToken` streams, not
// metadata). Wave140 gives classic supports an encoded projection through
// `registry.encodedSupportFor` (`ClassicEncodedTokenizationSupport` /
// `_toBinaryTokens`) and ports the editor `LineTokens` helpers (`inflate`,
// `sliceAndInflate`, ...). Wave141 wires that projection into this part:
// `_usesEncodedStore` resolves `encodedSupportFor` for a classic support too
// (when bound to a registry with a token theme), so `hasEncodedTokenStore`,
// `forceTokenization`, `getLineEncodedTokens` and `colorizeModelLine` follow
// the encoded store for classic supports, and the encoded pairs come from the
// classic wrapper's `tokenizeEncoded` (`toBinaryTokens` + end offsets).
// Because the Flutter editor renderer still reads the typed store, the same
// classic `tokenizeLine` call also fills `_lineCache`
// (`tokenizeEncodedWithClassicResult`): one provider call per line, the same
// count as upstream's single `tokenizeEncoded`, and state/limit/throw
// fallbacks stay identical in both projections. A classic support in a bare
// registry without a token theme (or installed directly with
// `setTokensProvider`, no registry) keeps the typed-only behavior.

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../language/language_configuration.dart';
import '../language/language_features.dart' show MonacoDisposable;
import '../language/tokenization/classic_encoded_adapter.dart';
import '../language/tokenization/encoded_line_tokens.dart';
import '../language/tokenization/line_limit.dart';
import '../language/tokenization/null_tokenize.dart';
import '../language/tokenization/tokenization_registry.dart';
import '../language/tokenization/tokenization_types.dart';
import '../textbuffer/document.dart';
import '../textbuffer/range.dart';
import '../textmate/encoded_token_attributes.dart';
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

/// Maps a token's language postfix back to a language id — the port's
/// `languageIdOfToken`, the counterpart of upstream's
/// `TokenMetadata.getLanguageId(metadata)` (which decodes the 8-bit language
/// slot of the token metadata; the port records postfixes instead).
///
/// Rules — mirrored from `MonacoEditorController._languageIdForTokenPostfix`
/// (`controller/monaco_editor_controller.dart:2570`), so the store read, the
/// auto-closing gate and the electric reader all classify a token's language
/// the same way:
///
///  * an empty postfix, a missing registry, a missing support for
///    [topLevelLanguageId] and the top-level language's own postfix all mean
///    the top-level language (an unscoped token carries no language);
///  * otherwise an exact registered language-id match wins (`js` registered
///    as a language id keeps its own id), then the registered language whose
///    support owns the postfix (this is how HTML's embedded `js` tokens map
///    to `javascript`);
///  * when nothing matches, the token is treated as the top-level language.
///
/// [topLevelLanguageId] is the model/editor language id; [registry] is the
/// bound `LanguageTokenizationRegistry`, or null when none is bound.
String languageIdOfTokenPostfix(
  String postfix,
  String topLevelLanguageId,
  LanguageTokenizationRegistry? registry,
) {
  if (postfix.isEmpty) return topLevelLanguageId;
  if (registry == null) return topLevelLanguageId;
  final TokenizationSupport? own = registry.supportFor(topLevelLanguageId);
  if (own == null || postfix == own.tokenPostfix) return topLevelLanguageId;
  if (registry.isRegistered(postfix) &&
      registry.supportFor(postfix)?.tokenPostfix == postfix) {
    return postfix;
  }
  for (final String id in registry.registeredLanguageIds) {
    if (id == topLevelLanguageId) continue;
    if (registry.supportFor(id)?.tokenPostfix == postfix) return id;
  }
  return topLevelLanguageId;
}

/// One line's encoded token stream in the model token store: the end-offset
/// pairs `[endOffset, metadata, ...]` plus the tokenizer state at the end of
/// the line (the next line's start state).
///
/// Upstream `ContiguousTokensStore` stores per line the `Uint32Array` of
/// `(endOffset, metadata)` pairs and `TrackingTokenizationStateStore` stores
/// the end state next to it. The pairs here are the ones upstream
/// `safeTokenize` (`textModelTokens.ts:426-443`) produces after
/// `LineTokens.convertToEndOffset`: the last offset is the line length.
/// [toLineTokens] wraps them in the editor `LineTokens` representation
/// (`language/tokenization/encoded_line_tokens.dart`) the way upstream
/// `ContiguousTokensStore.getTokens` (`contiguousTokensStore.ts:36-52`) does.
class ModelLineEncodedTokens {
  const ModelLineEncodedTokens({required this.tokens, required this.endState});

  /// Flat end-offset pairs `[endOffset, metadata, ...]`: token `i` covers
  /// `[getStartOffset(i), getEndOffset(i))`.
  final List<int> tokens;

  /// State after the line (the next line's start state), or null for the
  /// default stream of a line that has not been tokenized.
  final TokenizerState? endState;

  /// Number of tokens (`tokens.length >>> 1`).
  int get count => tokens.length ~/ 2;

  /// 1:1: `LineTokens.getStartOffset(tokenIndex)`.
  int getStartOffset(int tokenIndex) =>
      tokenIndex > 0 ? tokens[(tokenIndex - 1) << 1] : 0;

  /// 1:1: `LineTokens.getEndOffset(tokenIndex)`.
  int getEndOffset(int tokenIndex) => tokens[tokenIndex << 1];

  /// 1:1: `LineTokens.getMetadata(tokenIndex)`.
  int getMetadata(int tokenIndex) => tokens[(tokenIndex << 1) + 1];

  /// 1:1: `LineTokens.findTokenIndexAtOffset(offset)` over the stored pairs
  /// (see [findIndexInEncodedTokens]).
  int findTokenIndexAtOffset(int offset) =>
      findIndexInEncodedTokens(tokens, offset);

  /// Wraps this stored stream in the editor `LineTokens` representation for
  /// [text] (`new LineTokens(tokens, lineText, languageIdCodec)` upstream).
  ///
  /// The stored list is copied so a consumer holding the returned
  /// [EncodedLineTokens] cannot mutate the cached pairs.
  EncodedLineTokens toLineTokens(String text, LanguageIdDecoder decoder) =>
      EncodedLineTokens(List<int>.of(tokens), text, decoder);

  /// Value equality over the pairs and end state (port test/debug helper;
  /// upstream `ContiguousTokensStore._equals` compares the pairs).
  bool equals(ModelLineEncodedTokens other) {
    if (endState != other.endState) return false;
    if (tokens.length != other.tokens.length) return false;
    for (int i = 0; i < tokens.length; i++) {
      if (tokens[i] != other.tokens[i]) return false;
    }
    return true;
  }

  @override
  String toString() =>
      'ModelLineEncodedTokens(${tokens.length ~/ 2} tokens, endState: $endState)';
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

/// Tokenization part of a model (`ITokenizationTextModelPart`).
///
/// The part is created by [TextModel] and exposed as `model.tokenization`; the
/// standalone `MonacoModel` also owns one (`model.tokenization`, over a
/// `TextModel.wrap(document)` view). It never tokenizes unless a support is
/// installed with [setTokensProvider] or adopted from a bound registry, and
/// falls back to "no tokens" when none is.
class TextModelTokenization extends ChangeNotifier {
  TextModelTokenization(this.model);

  final TextModel model;
  TokenizationSupport? _support;

  /// Tokens per 1-based line index; null means "not computed yet".
  final List<ModelLineTokens?> _lineCache = <ModelLineTokens?>[];

  /// The number of leading lines whose tokens are valid ([_lineCache] prefix).
  int _validLineCount = 0;

  /// Encoded tokens per 1-based line index; null means "not computed yet".
  ///
  /// Populated when the active support has an encoded projection
  /// (`_usesEncodedStore`: an [EncodedTokenizationSupport] or a classic
  /// support wrapped by the registry's `ClassicEncodedTokenizationSupport`);
  /// the classic [_lineCache] stays the typed store for classic supports.
  final List<ModelLineEncodedTokens?> _encodedLineCache =
      <ModelLineEncodedTokens?>[];

  /// The number of leading lines whose encoded tokens and end states are
  /// valid ([_encodedLineCache] prefix).
  int _encodedValidLineCount = 0;

  /// True once the active encoded support's `initialState` threw: upstream
  /// `initializeTokenization` treats such a tokenizer as absent for the whole
  /// model, so every line uses the null encoded fallback and the provider is
  /// not called again.
  bool _encodedInitialStateThrew = false;

  /// Optional `encodeLanguageId` hook for hosts that own a language codec:
  /// upstream `safeTokenize` passes
  /// `languageIdCodec.encodeLanguageId(languageId)` to `nullTokenizeEncoded`.
  /// [TextModel] has no codec (the editor widget does not inject one yet), so
  /// its tokenization encodes to `LanguageId.nullId` (`0`); the standalone
  /// `MonacoModel` injects `Monaco.languages.getEncodedLanguageId`.
  int Function(String languageId)? encodedLanguageIdEncoder;

  /// Whether the active support exposes the encoded metadata stream, i.e.
  /// the encoded store is active alongside (or instead of) the typed store.
  ///
  /// Wave141: a classic support bound to a registry with a token theme
  /// installed resolves through `registry.encodedSupportFor` to the cached
  /// [ClassicEncodedTokenizationSupport] wrapper (upstream
  /// `TokenizationSupportAdapter` implements both `tokenize` and
  /// `tokenizeEncoded`), so classic supports get an encoded store too. A
  /// classic support in a bare registry without a theme (or a support
  /// installed directly with `setTokensProvider` and no registry) keeps the
  /// typed store only, like before.
  bool get _usesEncodedStore => _resolveEncodedSupport() != null;

  /// The encoded support the active tokenizer resolves to: an
  /// [EncodedTokenizationSupport] installed directly, or – for a classic
  /// support bound to a registry that has a token theme installed – the
  /// registry's [ClassicEncodedTokenizationSupport] wrapper.
  EncodedTokenizationSupport? _resolveEncodedSupport() {
    final TokenizationSupport? support = _support;
    if (support == null) return null;
    if (support is EncodedTokenizationSupport) return support;
    final LanguageTokenizationRegistry? registry = _registry;
    if (registry == null) return null;
    if (!identical(registry.supportFor(model.languageId), support)) return null;
    return registry.encodedSupportFor(model.languageId);
  }

  /// The classic -> encoded wrapper when a classic support is active and its
  /// registry has a token theme (see [_resolveEncodedSupport]).
  ClassicEncodedTokenizationSupport? _classicEncodedWrapper() {
    final TokenizationSupport? support = _support;
    if (support == null || support is EncodedTokenizationSupport) return null;
    final EncodedTokenizationSupport? encoded = _resolveEncodedSupport();
    return encoded is ClassicEncodedTokenizationSupport ? encoded : null;
  }

  int _encodedLanguageId() =>
      encodedLanguageIdEncoder?.call(model.languageId) ?? 0;

  /// Whether an encoded model store is active for this part.
  bool get hasEncodedTokenStore => _usesEncodedStore;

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
    if (identical(_support, support) &&
        (_validLineCount > 0 || _encodedValidLineCount > 0)) {
      return;
    }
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
    _encodedLineCache.clear();
    _encodedValidLineCount = 0;
    _encodedInitialStateThrew = false;
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[_fullRange()],
      versionId: _versionId(),
    ));
  }

  /// 1:1: `resetTokenization()` — drops every cached state, classic and
  /// encoded.
  void resetTokenization() {
    final int oldValid = _validLineCount;
    final int oldEncodedValid = _encodedValidLineCount;
    _lineCache.clear();
    _validLineCount = 0;
    _encodedLineCache.clear();
    _encodedValidLineCount = 0;
    _encodedInitialStateThrew = false;
    if (oldValid > 0 || oldEncodedValid > 0) {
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
  /// The port's `_validLineCount` (classic) / `_encodedValidLineCount`
  /// (encoded) is the number of leading lines whose end state is valid, so
  /// `firstInvalidLineNumber == validLineCount + 1`. When an encoded store is
  /// active ([_usesEncodedStore]) this follows the encoded prefix; a classic
  /// support in a bare registry without a theme follows the typed one. For a
  /// classic support with the theme both prefixes are filled together from
  /// the same classic `tokenizeLine` calls, so they agree. With no tokenizer
  /// support every line reports accurate, like upstream's `!this._tokenizer`
  /// branch. Out-of-range numbers are clamped, matching [getLineTokens] (port
  /// deviation from upstream's `validateLineNumber`).
  bool hasAccurateTokensForLine(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (_support == null) return true;
    if (_usesEncodedStore) return line <= _encodedValidLineCount;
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
    final int validLineCount =
        _usesEncodedStore ? _encodedValidLineCount : _validLineCount;
    final int firstInvalidLineNumber = validLineCount + 1;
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
  ///
  /// For an active [EncodedTokenizationSupport] this fills the encoded store
  /// (`_ensureEncodedValidThrough`), the store upstream `forceTokenization`
  /// fills. For a classic support with a registry-injected token theme the
  /// encoded store is filled through the [ClassicEncodedTokenizationSupport]
  /// wrapper (`_ensureClassicProjectionThrough`); the same classic
  /// `tokenizeLine` call also fills the typed store the editor renderer
  /// reads, so provider call counts and state stay identical to upstream's
  /// one `tokenizeEncoded` per line. A classic support without a theme fills
  /// the typed store as before.
  void forceTokenization(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (_support == null) return;
    if (_usesEncodedStore) {
      _ensureEncodedValidThrough(line);
    } else {
      _ensureValidThrough(line);
    }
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
  /// A *stored* line is read the way upstream reads it after `_massageTokens`
  /// normalized it on write (`contiguousTokensStore.ts:55-85`): an empty line
  /// becomes one default `Other` token unless its first token carries a
  /// different language id (an embedded region), and a stored stream without
  /// tokens becomes the default whole-line `Other` token — the store never
  /// reports `[]` for a tokenized line (see [_readStoredLine]).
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
      if (cached != null) return _readStoredLine(line, cached);
    }
    // Upstream `ContiguousTokensStore.getTokens` for a line that is not in the
    // token store yet: one token with default metadata (Other) spanning the
    // line. `nullTokenizeToken` is the port's canonical whole-line Other token.
    return ModelLineTokens(
      tokens: <TokenizedToken>[nullTokenizeToken(_lineLength(line))],
      endState: null,
    );
  }

  /// The stored-entry read upstream's `ContiguousTokensStore.getTokens`
  /// (`src/vs/editor/common/tokens/contiguousTokensStore.ts:39-56`) performs
  /// once `_massageTokens` (`:55-85`, run by `setTokens` `:117-118`) has
  /// normalized the entry on write:
  ///
  ///  * a ZERO-LENGTH line was folded to `EMPTY_LINE_TOKENS` unless its first
  ///    token carries a *different* language id (`hasDifferentLanguageId`,
  ///    `:57-67` — the embedded-region escape); `getTokens` reads that
  ///    marker back as ONE default `Other` token
  ///    `[0, getDefaultMetadata(topLevelLanguageId)]` (`:247-257`);
  ///  * a stored stream without tokens became the default whole-line `Other`
  ///    token (`:69-74`), so the read never yields `[]` for a tokenized line.
  ///
  /// The port stores provider streams raw at the tokenizer fills (they cover
  /// the line end by construction — `toClassicTokens` /
  /// `EncodedLineTokens.endOffsetTokens` force it like upstream's
  /// `LineTokens.convertToEndOffset` inside `safeTokenize`), so the folds
  /// happen here at the read seam. The cached end state — the next line's
  /// start state, kept in upstream's separate state store — is always
  /// preserved. Lines with tokens and a length above 0 are returned
  /// unchanged; upstream's write-side "last token covers the line end"
  /// clamping (`:76-77`) runs at the `setTokens` / `setEncodedTokens` test
  /// seams instead (wave184, `_clampedLastTokenEnd`), not here.
  ModelLineTokens _readStoredLine(int line, ModelLineTokens cached) {
    final List<TokenizedToken> tokens = cached.tokens;
    final int lineLength = _lineLength(line);
    if (lineLength == 0) {
      final bool keepEmbedded =
          tokens.isNotEmpty &&
          languageIdOfTokenPostfix(
                tokens.first.language,
                model.languageId,
                _registry,
              ) !=
              model.languageId;
      if (keepEmbedded) return cached;
      return ModelLineTokens(
        tokens: <TokenizedToken>[nullTokenizeToken(0)],
        endState: cached.endState,
      );
    }
    if (tokens.isEmpty) {
      return ModelLineTokens(
        tokens: <TokenizedToken>[nullTokenizeToken(lineLength)],
        endState: cached.endState,
      );
    }
    return cached;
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
  /// what all existing port consumers rely on. The read that follows is the
  /// SAME store read upstream's `TokenizerSyntaxTokenBackend.getLineTokens`
  /// performs (`tokenizerSyntaxTokenBackend.ts:279-300` ->
  /// `ContiguousTokensStore.getTokens`, `contiguousTokensStore.ts:36-52`), so
  /// it applies the same folds as [getLineTokensWithoutTokenizing] (see
  /// [_readStoredLine]): a tokenized empty line reads back as one default
  /// `Other` token, a stored stream without tokens reads back as the default
  /// whole-line `Other` token, and the embedded-region escape is kept — the
  /// raw cache entry (the port stores the provider stream unmassaged) is
  /// never returned as-is, so neither read reports `[]` for a tokenized line.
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
    if (cached != null) return _readStoredLine(line, cached);
    // Upstream `ContiguousTokensStore.getTokens` (`:44-51`): a line missing
    // from the store reads back as the default whole-line `Other` stream —
    // the same value [getLineTokensWithoutTokenizing] returns for a line that
    // has not been tokenized. Unreachable after `_ensureValidThrough` (it
    // fills every line through [line]) except through the `setTokens` test
    // seam's unfilled slots.
    return ModelLineTokens(
      tokens: <TokenizedToken>[nullTokenizeToken(_lineLength(line))],
      endState: null,
    );
  }

  /// Encoded counterpart of [getLineTokensWithoutTokenizing]: the pure store
  /// read upstream `TokenizerSyntaxTokenBackend.getLineTokens`
  /// (`tokenizerSyntaxTokenBackend.ts:277-293` ->
  /// `contiguousTokensStore.ts:36-52`) performs for an encoded model.
  ///
  /// Only a support with an encoded projection has an encoded store (an
  /// [EncodedTokenizationSupport], or a classic support wrapped by the
  /// registry's `ClassicEncodedTokenizationSupport` when a theme is
  /// installed); a classic support in a bare registry without a theme (or no
  /// support) returns null. For a line in the valid prefix the cached
  /// [ModelLineEncodedTokens] (pairs + end state) is
  /// returned. A line that has not been tokenized yields upstream
  /// `ContiguousTokensStore.getTokens`'s default stream:
  /// `[lineLength, getDefaultMetadata(encodedLanguageId)]` — one `Other` token
  /// covering the line, no font style, default foreground/background, the
  /// model language's 8-bit slot and `BALANCED_BRACKETS_MASK` — with no end
  /// state. This never calls the tokenizer and never extends
  /// `_encodedValidLineCount`.
  ModelLineEncodedTokens? getLineEncodedTokensWithoutTokenizing(
    int lineNumber,
  ) {
    final int line = _clampedLine(lineNumber);
    if (!_usesEncodedStore) return null;
    if (line <= _encodedValidLineCount) {
      final ModelLineEncodedTokens? cached = _encodedLineCache[line - 1];
      if (cached != null) return cached;
    }
    return ModelLineEncodedTokens(
      tokens: <int>[
        _lineLength(line),
        defaultEncodedTokenMetadata(_encodedLanguageId()),
      ],
      endState: null,
    );
  }

  /// The typed read of the ENCODED store for consumers upstream serves from
  /// its single (encoded) token store — above all the electric-character
  /// gate (`cursorTypeEditOperations.ts:513-517` -> `model.tokenization.
  /// getLineTokens` -> `TokenizerSyntaxTokenBackend.getLineTokens` ->
  /// `ContiguousTokensStore.getTokens`).
  ///
  /// Upstream's model token store IS encoded (`safeTokenize` ->
  /// `tokenizeEncoded` -> `ContiguousTokensStore`), so that read always
  /// decodes the provider's tokens. The port keeps a parallel typed store
  /// for the renderer, but an ENCODED-ONLY provider (an
  /// [EncodedTokenizationSupport] that is not the registry's classic
  /// wrapper) fills only the encoded store ([forceTokenization] ->
  /// `_ensureEncodedValidThrough`): a typed read there reports the default
  /// whole-line `Other` stream and a `notIn` gate would never reject a
  /// comment/string line where upstream rejects it.
  ///
  /// Returns [lineNumber]'s stored encoded pairs decoded to typed
  /// [TokenizedToken]s — standard token type from the metadata slot
  /// (`comment`/`string`/`regex`, else `text` = `Other`), language postfix
  /// from the 8-bit language slot (the model's own slot decodes to the
  /// empty/top-level postfix) — with the folds upstream's `_massageTokens`
  /// applies (`contiguousTokensStore.ts:55-85`: a zero-length line becomes
  /// one default `Other` token unless its first token carries a different
  /// language id; a stream without tokens becomes the default whole-line
  /// `Other` token), and the line's end state.
  ///
  /// Returns null — "the caller keeps the typed read" — when the typed store
  /// is the one holding the tokens (a classic support with the registry's
  /// theme wrapper fills both stores from the same provider call), when the
  /// model has no encoded store, or when [lineNumber] is beyond the encoded
  /// valid prefix (upstream's default read is what the caller falls back to
  /// anyway). Pure store read: never tokenizes and never extends
  /// `_encodedValidLineCount`.
  ModelLineTokens? getLineTokensFromEncodedStoreWithoutTokenizing(
    int lineNumber,
  ) {
    final int line = _clampedLine(lineNumber);
    if (!_usesEncodedStore) return null;
    // Classic dual projection: the typed cache came from the same
    // `tokenizeLine` call and carries the richer scopes.
    if (_classicEncodedWrapper() != null) return null;
    if (line > _encodedValidLineCount) return null;
    final ModelLineEncodedTokens? stored = _encodedLineCache[line - 1];
    if (stored == null) return null;
    return ModelLineTokens(
      tokens: _typedTokensFromEncoded(line, stored.tokens),
      endState: stored.endState,
    );
  }

  /// 1:1: `TokenizerWithStateStore.getStartState(lineNumber)`
  /// (`textModelTokens.ts:35-37`) over the ENCODED store — the state store
  /// upstream's `safeTokenize` fills through `setEndState`
  /// (`textModelTokens.ts:70-71`) and `getTokenTypeIfInsertingCharacter`
  /// (`:80`) reads before re-tokenizing the probe line:
  ///
  /// ```ts
  /// public getStartState(lineNumber: number): TState | null {
  ///   if (lineNumber === 1) { return initialState; }
  ///   return this.getEndState(lineNumber - 1);
  /// }
  /// ```
  ///
  /// (`TrackingTokenizationStateStore.getStartState`, `:271-274`.) Line 1
  /// starts from the encoded support's initial state; every later line from
  /// the PREVIOUS line's stored end state. Returns null when the state is
  /// not in the store: no encoded store active, line 1's initial state threw
  /// (upstream treats such a tokenizer as absent — `initializeTokenization`),
  /// a line beyond the encoded valid prefix, or a slot whose end state was
  /// never stored (the `setEncodedTokens` test seam without `endState`).
  /// Pure state read: never tokenizes and never extends
  /// `_encodedValidLineCount`.
  TokenizerState? getStartStateFromEncodedStore(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (!_usesEncodedStore) return null;
    if (line == 1) {
      if (_encodedInitialStateThrew) return null;
      try {
        return _resolveEncodedSupport()!.initialState;
      } catch (_) {
        // Upstream `initializeTokenization`: a throwing `getInitialState()`
        // is treated as "no tokenizer" for the whole model.
        return null;
      }
    }
    if (line - 1 > _encodedValidLineCount) return null;
    return _encodedLineCache[line - 2]?.endState;
  }

  /// Decodes one line's stored end-offset pairs `[endOffset, metadata, ...]`
  /// into the typed stream the gates read, applying the same folds as
  /// [_readStoredLine] (upstream `_massageTokens` + `getTokens`).
  List<TokenizedToken> _typedTokensFromEncoded(int line, List<int> pairs) {
    final int lineLength = _lineLength(line);
    if (lineLength == 0) {
      // `_massageTokens` (`contiguousTokensStore.ts:57-67`): the empty line
      // collapses unless the FIRST token's language id differs from the
      // model's — `TokenMetadata.getLanguageId(pairs[1])`, compared directly
      // against the encoded id (no codec needed for the comparison).
      final bool hasDifferentLanguageId =
          pairs.length > 1 &&
          EncodedTokenAttributes.getLanguageId(pairs[1]) !=
              _encodedLanguageId();
      if (!hasDifferentLanguageId) {
        return <TokenizedToken>[nullTokenizeToken(0)];
      }
    }
    if (pairs.isEmpty) {
      // `_massageTokens` (`:69-74`): a stored stream without tokens becomes
      // the default whole-line `Other` token.
      return <TokenizedToken>[nullTokenizeToken(lineLength)];
    }
    final List<TokenizedToken> result = <TokenizedToken>[];
    int start = 0;
    for (int i = 0; i + 1 < pairs.length; i += 2) {
      final int end = pairs[i];
      final int metadata = pairs[i + 1];
      result.add(
        TokenizedToken(
          startIndex: start,
          endIndex: end,
          type: _standardTokenTypeName(
            EncodedTokenAttributes.getTokenType(metadata),
          ),
          language: _postfixForEncodedLanguageId(
            EncodedTokenAttributes.getLanguageId(metadata),
          ),
        ),
      );
      start = end;
    }
    return result;
  }

  /// The typed `type` for an encoded `StandardTokenType` slot: `comment`,
  /// `string`, `regex` — the labels the port's `\b(comment|string|regex|
  /// regexp)\b` scope matches (`tokenization.ts:242-260`) consume — and
  /// `text` for `Other` (the port's canonical spelling of upstream's empty
  /// token type, see `null_tokenize.dart`).
  static String _standardTokenTypeName(int standardTokenType) {
    switch (standardTokenType) {
      case StandardTokenType.comment:
        return 'comment';
      case StandardTokenType.string:
        return 'string';
      case StandardTokenType.regEx:
        return 'regex';
      default:
        return 'text';
    }
  }

  /// The token language postfix for an encoded 8-bit language slot: the
  /// model's own slot decodes to the top-level language (empty postfix,
  /// which [languageIdOfTokenPostfix] maps back), and another slot resolves
  /// through the bound registry's encoder to the language whose support owns
  /// that postfix. Without a codec (or an unregistered language) the port
  /// cannot name the language, so the token is treated as top-level — the
  /// same convention `_languageIdForTokenPostfix` applies to an unknown
  /// postfix.
  String _postfixForEncodedLanguageId(int encodedLanguageId) {
    if (encodedLanguageId == _encodedLanguageId()) return '';
    final LanguageTokenizationRegistry? registry = _registry;
    final int Function(String languageId)? encode = encodedLanguageIdEncoder;
    if (registry == null || encode == null) return '';
    for (final String id in registry.registeredLanguageIds) {
      if (id == model.languageId) continue;
      if (encode(id) == encodedLanguageId) {
        return registry.supportFor(id)?.tokenPostfix ?? '';
      }
    }
    return '';
  }

  /// 1:1 (contained): `getLineTokens(lineNumber)` for an encoded model — the
  /// encoded counterpart of [getLineTokens] and the model-level consumer the
  /// upstream `tokenizationTextModelPart.getLineTokens` /
  /// `Colorizer.colorizeModelLine` path reads.
  ///
  /// Returns null when the active support has no encoded projection
  /// ([_usesEncodedStore] false: a classic support in a bare registry without
  /// a theme, or no support). For a support with an encoded projection –
  /// encoded provider or classic wrapper – the invalid suffix through
  /// [lineNumber] is tokenized first (port deviation shared with
  /// [getLineTokens]; upstream `getLineTokens` alone would only read), so the
  /// returned
  /// [ModelLineEncodedTokens.tokens] are the stored end-offset pairs
  /// `[endOffset, metadata, ...]` and [ModelLineEncodedTokens.endState] the
  /// state after the line. Out-of-range numbers are clamped.
  ModelLineEncodedTokens? getLineEncodedTokens(int lineNumber) {
    final int line = _clampedLine(lineNumber);
    if (!_usesEncodedStore) return null;
    _ensureEncodedValidThrough(line);
    return _encodedLineCache[line - 1] ??
        const ModelLineEncodedTokens(tokens: <int>[], endState: null);
  }

  /// Encoded `setTokens` test seam: stores the end-offset pairs
  /// `[endOffset, metadata, ...]` and end state for [lineNumber], makes the
  /// encoded prefix valid through it, and announces a change. The pairs are
  /// copied so later caller mutations do not change the store.
  ///
  /// Before storing, the stream goes through upstream's write-side line-end
  /// clamp: `_massageTokens`'s "Ensure the last token covers the end of the
  /// text" step (`contiguousTokensStore.ts:76-77`, run by `setTokens`
  /// `:117-118`) assigns the last token's end offset to the line length —
  /// the only `_massageTokens` branch the port replays on WRITE (the
  /// zero-length / empty-stream folds happen at the read seam, wave182/183).
  void setEncodedTokens(
    int lineNumber,
    List<int> tokens, {
    TokenizerState? endState,
  }) {
    final int lineCount = _lineCount();
    final int line = lineNumber.clamp(1, lineCount);
    _ensureEncodedCacheLength(line);
    _encodedLineCache[line - 1] = ModelLineEncodedTokens(
      tokens: List<int>.unmodifiable(_clampedLastEndOffset(tokens, line)),
      endState: endState,
    );
    _encodedValidLineCount = line;
    _encodedInitialStateThrew = false;
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[
        Range(line, 1, lineCount, _lineMaxColumn(lineCount)),
      ],
      versionId: _versionId(),
    ));
  }

  /// 1:1: `setTokens` test seam.
  ///
  /// Replaces the cached tokens for one line (and marks every line from it
  /// onwards invalid, like an upstream `setTokens` call that resets the store).
  ///
  /// Before storing, the stream goes through upstream's write-side line-end
  /// clamp: `_massageTokens`'s "Ensure the last token covers the end of the
  /// text" step (`contiguousTokensStore.ts:76-77`, run by `setTokens`
  /// `:117-118`) — an UNCONDITIONAL assignment of the last token's end to the
  /// line length (clamping an overshoot down, extending an undershoot). This
  /// is the only `_massageTokens` branch the port replays on WRITE: the
  /// zero-length line fold and the empty-stream default (`:57-74`) happen at
  /// the read seam ([_readStoredLine], wave182/183). An ordinary stream whose
  /// last token already ends at the line end is stored unchanged (the same
  /// list object — the `identical()` expectations suites rely on).
  void setTokens(int lineNumber, List<TokenizedToken> tokens, {TokenizerState? endState}) {
    final int lineCount = _lineCount();
    final int line = lineNumber.clamp(1, lineCount);
    _ensureCacheLength(line);
    _lineCache[line - 1] = ModelLineTokens(
      tokens: _clampedLastTokenEnd(tokens, line),
      endState: endState,
    );
    _validLineCount = line;
    _notify(ModelTokensChangedEvent(
      ranges: <Range>[
        Range(line, 1, lineCount, _lineMaxColumn(lineCount)),
      ],
      versionId: _versionId(),
    ));
  }

  /// `_massageTokens`'s line-end clamp (`contiguousTokensStore.ts:76-77`:
  /// `tokens[tokens.length - 2] = lineTextLength`) over the typed stream: the
  /// last token's `endIndex` is rewritten to [line]'s length, nothing else
  /// (tokens are not re-sorted, merged or re-based — upstream touches exactly
  /// that one slot). An empty stream is stored as-is (upstream's
  /// empty-stream default `:69-74` is the read-side fold), and a stream whose
  /// last token already ends at the line length keeps the SAME list object.
  List<TokenizedToken> _clampedLastTokenEnd(
    List<TokenizedToken> tokens,
    int line,
  ) {
    if (tokens.isEmpty) return tokens;
    final int lineLength = _lineLength(line);
    final TokenizedToken last = tokens.last;
    if (last.endIndex == lineLength) return tokens;
    final List<TokenizedToken> clamped = List<TokenizedToken>.of(tokens);
    clamped[clamped.length - 1] = TokenizedToken(
      startIndex: last.startIndex,
      endIndex: lineLength,
      type: last.type,
      scope: last.scope,
      language: last.language,
    );
    return clamped;
  }

  /// The encoded twin of [_clampedLastTokenEnd] for `tokens[length - 2] =`
  /// (`contiguousTokensStore.ts:76-77`): the last end offset of the pair
  /// stream is rewritten to [line]'s length. A stream without a complete pair
  /// is stored as-is — upstream's typed-array write to `tokens[-2]` is an
  /// out-of-bounds no-op (the empty-stream default `:69-74` is the read-side
  /// fold), and an already-clamped stream keeps its values.
  List<int> _clampedLastEndOffset(List<int> tokens, int line) {
    if (tokens.length < 2) return tokens;
    final int lineLength = _lineLength(line);
    if (tokens[tokens.length - 2] == lineLength) return tokens;
    final List<int> clamped = List<int>.of(tokens);
    clamped[clamped.length - 2] = lineLength;
    return clamped;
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
    if (fromLine <= _encodedValidLineCount) {
      if (_encodedLineCache.length > fromLine - 1) {
        _encodedLineCache.removeRange(fromLine - 1, _encodedLineCache.length);
      }
      _encodedValidLineCount = fromLine - 1;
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

  void _ensureEncodedCacheLength(int line) {
    while (_encodedLineCache.length < line) {
      _encodedLineCache.add(null);
    }
  }

  /// Tokenizes lines `_validLineCount + 1 .. line`, carrying state across them.
  void _ensureValidThrough(int line) {
    final ClassicEncodedTokenizationSupport? classic =
        _classicEncodedWrapper();
    if (classic != null) {
      // The classic wrapper fills both projections from one classic
      // `tokenizeLine` call (upstream's model only has the encoded store; the
      // port's typed store backs the editor renderer).
      _ensureClassicProjectionThrough(line, classic);
      return;
    }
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
        //
        // Port note: this is the classic typed store (`ModelLineTokens`): it
        // holds `TokenizedToken` streams, not encoded metadata, so the classic
        // `nullTokenize` fallback is the faithful choice here. An encoded
        // provider's model lines use the parallel encoded store
        // (`_ensureEncodedValidThrough` -> `safeTokenizeEncodedLine` ->
        // `ModelLineEncodedTokens`); the typed `getLineTokens` path deliberately
        // keeps its documented null-tokenization fallback for encoded-only
        // providers, and editor rendering reads the typed stream only.
        result = nullTokenize(model.languageId, state, content.length);
      }
      _lineCache[current - 1] =
          ModelLineTokens(tokens: result.tokens, endState: result.endState);
      state = result.endState;
    }
    _validLineCount = line;
  }

  /// Tokenizes encoded lines `_encodedValidLineCount + 1 .. line` through the
  /// upstream `safeTokenize` seam, carrying the tokenizer state across them
  /// (`textModelTokens.ts:59-75,426-443`).
  ///
  /// * A throwing `initialState` makes the tokenizer absent for the whole
  ///   model (`TokenizerSyntaxTokenBackend.initializeTokenization`), so every
  ///   line stores `nullTokenizeEncoded(encodedLanguageId, state)` and the
  ///   provider is never called.
  /// * A registered encoded support goes through
  ///   [LanguageTokenizationRegistry.safeTokenizeEncodedLine], which applies
  ///   the registry's `editor.maxTokenizationLineLength` threshold
  ///   (`isTokenizationLineTooLong`) and the `safeTokenize` catch fallback:
  ///   an over-long line, or a `tokenizeEncoded` / state throw, stores
  ///   `nullTokenizeEncoded(encodedLanguageId, state)` — one token at offset
  ///   0 extended to the line length by `convertToEndOffset`, metadata `Other`
  ///   / default colours / the 8-bit language slot — and keeps the incoming
  ///   state so the next line resumes before the failed/skipped line.
  /// * A support installed directly with `setTokensProvider` (not through the
  ///   registry) is tokenized with the same catch fallback; if a registry is
  ///   bound its per-language line limit still applies (same rule as the
  ///   classic path above).
  ///
  /// Results are stored as [ModelLineEncodedTokens] over the end-offset pairs
  /// the seam returns. [EncodedTokenizationResult.fontInfo] is not stored
  /// (`LineTokens` / `ContiguousTokensStore` do not keep it either; font
  /// decorations are a separate upstream store).
  ///
  /// Wave141: when the active support is a classic support resolved through
  /// the registry's [ClassicEncodedTokenizationSupport] wrapper, the classic
  /// wrapper drives this store (`_ensureClassicProjectionThrough`): its
  /// `tokenizeEncoded` result fills the encoded cache and the classic result
  /// from the same provider call fills the typed cache.
  void _ensureEncodedValidThrough(int line) {
    final ClassicEncodedTokenizationSupport? classic =
        _classicEncodedWrapper();
    if (classic != null) {
      _ensureClassicProjectionThrough(line, classic);
      return;
    }
    final EncodedTokenizationSupport support =
        _support as EncodedTokenizationSupport;
    if (line <= _encodedValidLineCount) return;
    _ensureEncodedCacheLength(line);
    final int encodedLanguageId = _encodedLanguageId();
    TokenizerState state;
    if (_encodedValidLineCount == 0) {
      if (_encodedInitialStateThrew) {
        state = const NullTokenizeState();
      } else {
        try {
          state = support.initialState;
        } catch (_) {
          // Upstream `initializeTokenization`: a throwing `getInitialState()`
          // is treated as "no tokenizer" for the whole model.
          _encodedInitialStateThrew = true;
          state = const NullTokenizeState();
        }
      }
    } else {
      state = _encodedLineCache[_encodedValidLineCount - 1]?.endState ??
          const NullTokenizeState();
    }
    for (int current = _encodedValidLineCount + 1; current <= line; current++) {
      final String content = _lineContent(current);
      final EncodedTokenizationResult result = _encodedInitialStateThrew
          ? _encodedEndOffsets(
              nullTokenizeEncoded(encodedLanguageId, state),
              content.length,
            )
          : _safeTokenizeEncodedLine(
              support,
              content,
              state,
              encodedLanguageId,
            );
      _encodedLineCache[current - 1] = ModelLineEncodedTokens(
        tokens: List<int>.unmodifiable(result.tokens),
        endState: result.endState,
      );
      state = result.endState;
    }
    _encodedValidLineCount = line;
  }

  /// Fills both model stores for a classic support that has a
  /// [ClassicEncodedTokenizationSupport] wrapper (registry token theme
  /// installed): upstream's model token store is encoded-only and every line
  /// goes through `tokenizeEncoded`; the port keeps its typed store for the
  /// editor renderer and fills it from the same classic `tokenizeLine` call
  /// via [ClassicEncodedTokenizationSupport.tokenizeEncodedWithClassicResult].
  ///
  /// Safe-tokenization rules are the upstream `safeTokenize` /
  /// `initializeTokenization` ones, now on both projections:
  ///   * a throwing `initialState` makes the tokenizer absent for the whole
  ///     model (the classic provider is never called; every line is the
  ///     classic `nullTokenize` + encoded `nullTokenizeEncoded` fallback);
  ///   * a line at or above `editor.maxTokenizationLineLength` is skipped and
  ///     both stores keep the incoming state;
  ///   * a throwing `tokenizeLine` falls back the same way and keeps the
  ///     incoming state, so the next line resumes where this one began.
  void _ensureClassicProjectionThrough(
    int line,
    ClassicEncodedTokenizationSupport classic,
  ) {
    if (line <= _validLineCount && line <= _encodedValidLineCount) return;
    final int validCount = _validLineCount < _encodedValidLineCount
        ? _validLineCount
        : _encodedValidLineCount;
    _ensureCacheLength(line);
    _ensureEncodedCacheLength(line);
    final int encodedLanguageId = _encodedLanguageId();
    final LanguageTokenizationRegistry registry = _registry!;
    final int maxTokenizationLineLength = registry.maxTokenizationLineLengthFor(
      model.languageId,
    );
    TokenizerState state;
    if (validCount == 0) {
      if (_encodedInitialStateThrew) {
        state = const NullTokenizeState();
      } else {
        try {
          state = classic.initialState;
        } catch (_) {
          // Upstream `initializeTokenization`: a throwing `getInitialState()`
          // is treated as "no tokenizer" for the whole model.
          _encodedInitialStateThrew = true;
          state = const NullTokenizeState();
        }
      }
    } else {
      state =
          _encodedLineCache[validCount - 1]?.endState ??
          _lineCache[validCount - 1]?.endState ??
          const NullTokenizeState();
    }
    for (int current = validCount + 1; current <= line; current++) {
      final String content = _lineContent(current);
      ModelLineTokens typed;
      ModelLineEncodedTokens encoded;
      if (_encodedInitialStateThrew ||
          isTokenizationLineTooLong(content, maxTokenizationLineLength)) {
        typed = ModelLineTokens(
          tokens: nullTokenize(model.languageId, state, content.length).tokens,
          endState: state,
        );
        encoded = ModelLineEncodedTokens(
          tokens: List<int>.unmodifiable(
            EncodedLineTokens.endOffsetTokens(
              nullTokenizeEncoded(encodedLanguageId, state).tokens,
              content.length,
            ),
          ),
          endState: state,
        );
      } else {
        try {
          final ({TokenizationLineResult classic, EncodedTokenizationResult encoded})
          result = classic.tokenizeEncodedWithClassicResult(content, state);
          typed = ModelLineTokens(
            tokens: result.classic.tokens,
            endState: result.classic.endState,
          );
          encoded = ModelLineEncodedTokens(
            tokens: List<int>.unmodifiable(
              EncodedLineTokens.endOffsetTokens(
                result.encoded.tokens,
                content.length,
              ),
            ),
            endState: result.encoded.endState,
          );
        } catch (_) {
          // Upstream `safeTokenize`'s catch branch: `onUnexpectedError(e)` then
          // `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`.
          typed = ModelLineTokens(
            tokens: nullTokenize(model.languageId, state, content.length).tokens,
            endState: state,
          );
          encoded = ModelLineEncodedTokens(
            tokens: List<int>.unmodifiable(
              EncodedLineTokens.endOffsetTokens(
                nullTokenizeEncoded(encodedLanguageId, state).tokens,
                content.length,
              ),
            ),
            endState: state,
          );
        }
      }
      _lineCache[current - 1] = typed;
      _encodedLineCache[current - 1] = encoded;
      state = encoded.endState ?? state;
    }
    _validLineCount = line;
    _encodedValidLineCount = line;
  }

  /// One line through upstream `safeTokenize` for the encoded store.
  ///
  /// [state] is always the resolved line start state (the store pre-resolves
  /// `initialState` so a throw means "tokenizer absent" for the model).
  EncodedTokenizationResult _safeTokenizeEncodedLine(
    EncodedTokenizationSupport support,
    String content,
    TokenizerState state,
    int encodedLanguageId,
  ) {
    final LanguageTokenizationRegistry? registry = _registry;
    if (registry != null &&
        identical(registry.encodedSupportFor(model.languageId), support)) {
      return registry.safeTokenizeEncodedLine(
        content,
        languageId: model.languageId,
        encodedLanguageId: encodedLanguageId,
        state: state,
      );
    }
    EncodedTokenizationResult fallback() => _encodedEndOffsets(
      nullTokenizeEncoded(encodedLanguageId, state),
      content.length,
    );
    try {
      if (registry != null &&
          isTokenizationLineTooLong(
            content,
            registry.maxTokenizationLineLengthFor(model.languageId),
          )) {
        return fallback();
      }
      return _encodedEndOffsets(
        support.tokenizeEncoded(content, state),
        content.length,
      );
    } catch (_) {
      // Upstream `safeTokenize`'s catch branch: `onUnexpectedError(e)` then
      // `nullTokenizeEncoded(codec.encodeLanguageId(languageId), state)`.
      return fallback();
    }
  }

  /// `LineTokens.convertToEndOffset(r.tokens, text.length)` over a copy.
  EncodedTokenizationResult _encodedEndOffsets(
    EncodedTokenizationResult result,
    int lineLength,
  ) => EncodedTokenizationResult(
    tokens: EncodedLineTokens.endOffsetTokens(result.tokens, lineLength),
    fontInfo: result.fontInfo,
    endState: result.endState,
  );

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
    _encodedLineCache.clear();
    _encodedValidLineCount = 0;
    _encodedInitialStateThrew = false;
    _support = null;
    super.dispose();
  }
}
