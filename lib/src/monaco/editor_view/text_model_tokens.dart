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
//
// This port keeps the same observable contract with synchronous, on-demand
// tokenization (a documented deviation: upstream tokenizes off the render
// thread and fires `onDidChangeTokens` after a recompute; here a line is
// tokenized when `getLineTokens` first asks for it, and the invalidation event
// is fired immediately with the affected line range).

import 'package:flutter/foundation.dart' show ChangeNotifier;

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
}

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

  void Function(TokenizationSupportChangedEvent)? _registryListener;
  void Function(String)? _languageListener;

  final List<void Function(ModelTokensChangedEvent)> _listeners =
      <void Function(ModelTokensChangedEvent)>[];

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
  /// [changedColorMap] events also name every registered language upstream,
  /// so they re-tokenize too.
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

  /// 1:1: `getLineTokens(lineNumber)` (`ITextModel.getLineTokens`).
  ///
  /// [lineNumber] is 1-based; out-of-range numbers are clamped to the model.
  /// Returns the tokens covering the whole line. With no support installed the
  /// result is empty (upstream's `nullTokenize`).
  ModelLineTokens getLineTokens(int lineNumber) {
    final int lineCount = _lineCount();
    final int line = lineNumber.clamp(1, lineCount);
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
        // deviation) it tokenizes every line.
        result = registry == null
            ? support.tokenizeLine(content, state)
            : tokenizeLineWithLineLimit(
                support: support,
                line: content,
                state: state,
                maxTokenizationLineLength: registry.maxTokenizationLineLength,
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

  String _lineContent(int line) => model.getLineContent(line);

  int _lineMaxColumn(int line) => model.getLineMaxColumn(line);

  int _versionId() => model.getVersionId();

  @override
  void dispose() {
    unbindTokenizationRegistry();
    _listeners.clear();
    _lineCache.clear();
    _validLineCount = 0;
    _support = null;
    super.dispose();
  }
}
