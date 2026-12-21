// Registry that maps language ids to real language tokenizers.
//
// The registry is deliberately independent of the standalone `Monaco` facade:
// a language id is either registered with a [TokenizationSupport] (a real
// tokenizer for that language) or it is not. When it is not, callers such as
// `Monaco.tokenize` use upstream's null tokenization (see `null_tokenize.dart`
// and the `safe*` accessors below) instead of pretending some generic
// tokenizer is the language tokenizer.
//
// Upstream's `TokenizationRegistry.get` also returns null for such a language;
// only the consumers are shielded from it, through the null-tokenization
// fallbacks in `null_tokenize.dart` (`getSafeTokenizationSupport` and
// `safeTokenize`). The `safeSupportFor`/`safeTokenizeLine`/`safeTokenize`
// members below expose the same non-null layer, so dependents (bracket-pair
// colorization, indentation context, tokenized documents) can tokenize
// unconditionally instead of branching on null.

import 'line_limit.dart';
import 'null_tokenize.dart';
import 'tokenization_types.dart';

/// 1:1: `ITokenizationSupportChangedEvent`.
///
/// Fired when a language's tokenization support is registered or removed
/// (upstream `TokenizationRegistry.onDidChange`). Consumers re-tokenize the
/// languages listed in [changedLanguages]; [changedColorMap] announces a theme
/// colour map change (`setColorMap`), which this port does not model yet and
/// therefore keeps false.
class TokenizationSupportChangedEvent {
  const TokenizationSupportChangedEvent({
    required this.changedLanguages,
    this.changedColorMap = false,
  });

  /// Language ids whose support changed.
  final List<String> changedLanguages;

  /// Whether the colour map changed too (always false in this port).
  final bool changedColorMap;

  @override
  String toString() =>
      'TokenizationSupportChangedEvent(${changedLanguages.join(', ')}'
      '${changedColorMap ? ', colorMap' : ''})';
}

/// Mutable registry of language tokenizers (`languageId -> support`).
///
/// Registering an id that already exists replaces the previous support; use
/// [unregister] to remove one. Built-in tokenizers (JSON, plaintext,
/// TypeScript, JavaScript, CSS, HTML) are registered by
/// `registerBuiltinTokenizers` in `lib/src/monaco/languages/`.
class LanguageTokenizationRegistry {
  LanguageTokenizationRegistry();

  final Map<String, TokenizationSupport> _supports =
      <String, TokenizationSupport>{};

  /// `editor.maxTokenizationLineLength`: a line with
  /// `line.length >= maxTokenizationLineLength` is not tokenized.
  ///
  /// Upstream's `MonarchTokenizer` (standalone) and
  /// `TokenizationSupportWithLineLimit` (workbench TextMate) both return the
  /// null tokenization for such a line (`monarchLexer.ts:480/489`,
  /// `tokenizationSupportWithLineLimit.ts:40`): one whole-line `Other` token
  /// and the *incoming* state unchanged. The default is the upstream
  /// configuration default, 20000 (`editorConfigurationSchema.ts:94`).
  ///
  /// Upstream reads the value from `IConfigurationService` (optionally per
  /// language override) and the tokenizer updates its captured value when the
  /// configuration changes. The port keeps one value per registry instance,
  /// which is the standalone-configuration scope (`standaloneServices.ts`
  /// updates `editor.maxTokenizationLineLength` globally from the editor
  /// construction options). `Monaco` mirrors the
  /// `MonacoEditorOptions.maxTokenizationLineLength` of its created/attached
  /// editors into this value. Changing it notifies [addChangeListener]
  /// listeners for every registered language (with upstream `handleChange`)
  /// so synchronously cached model token streams are dropped and re-tokenized;
  /// upstream only updates the captured number.
  int get maxTokenizationLineLength => _maxTokenizationLineLength;
  set maxTokenizationLineLength(int value) {
    if (value == _maxTokenizationLineLength) return;
    _maxTokenizationLineLength = value;
    if (_supports.isNotEmpty) handleChange(_supports.keys.toList());
  }

  int _maxTokenizationLineLength = kDefaultMaxTokenizationLineLength;

  final List<void Function(TokenizationSupportChangedEvent)> _changeListeners =
      <void Function(TokenizationSupportChangedEvent)>[];

  /// Registers [support] under [languageId].
  ///
  /// [languageId] is the key callers pass to `Monaco.tokenize`; it may be an
  /// alias of `support.languageId` (for example `jsonc` pointing at the JSON
  /// support). Throws [ArgumentError] for an empty id. Always fires
  /// [addChangeListener] listeners for [languageId], like upstream `register`.
  void register(String languageId, TokenizationSupport support) {
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    _supports[languageId] = support;
    handleChange(<String>[languageId]);
  }

  /// Removes the support registered under [languageId].
  ///
  /// Returns the removed support, or null when nothing was registered.
  /// Fires the [addChangeListener] listeners for [languageId] only when
  /// something was removed, like upstream's registration disposable.
  TokenizationSupport? unregister(String languageId) {
    final TokenizationSupport? removed = _supports.remove(languageId);
    if (removed != null) handleChange(<String>[languageId]);
    return removed;
  }

  /// Registers a listener for tokenization-support changes.
  void addChangeListener(
    void Function(TokenizationSupportChangedEvent) listener,
  ) {
    _changeListeners.add(listener);
  }

  /// Removes a listener added with [addChangeListener].
  void removeChangeListener(
    void Function(TokenizationSupportChangedEvent) listener,
  ) {
    _changeListeners.remove(listener);
  }

  /// Whether any [addChangeListener] listener is attached.
  bool get hasChangeListeners => _changeListeners.isNotEmpty;

  /// 1:1: upstream `handleChange(languageIds)` — notifies the
  /// [addChangeListener] listeners without touching the registered supports.
  void handleChange(List<String> languageIds) {
    final TokenizationSupportChangedEvent event =
        TokenizationSupportChangedEvent(
          changedLanguages: List<String>.unmodifiable(languageIds),
        );
    for (final void Function(TokenizationSupportChangedEvent) listener
        in List<void Function(TokenizationSupportChangedEvent)>.of(
          _changeListeners,
        )) {
      listener(event);
    }
  }

  /// Whether a real tokenizer is registered for [languageId].
  bool isRegistered(String languageId) => _supports.containsKey(languageId);

  /// The support registered for [languageId], or null.
  TokenizationSupport? supportFor(String languageId) => _supports[languageId];

  /// 1:1: upstream `getSafeTokenizationSupport(languageId)`.
  ///
  /// The registered support, or a [NullTokenizationSupport] for [languageId]
  /// whose tokenization is upstream's `nullTokenize`: one `text` token
  /// (StandardTokenType.Other) covering the whole line, with no bracket
  /// information. Never null, so dependents can tokenize unconditionally
  /// instead of branching on the unregistered language.
  TokenizationSupport safeSupportFor(String languageId) =>
      _supports[languageId] ?? NullTokenizationSupport(languageId);

  /// 1:1: upstream `safeTokenize` (the line-level consumer fallback).
  ///
  /// Tokenizes [line] with the registered support, else with
  /// `nullTokenize(languageId, state)`. Never null and never throws:
  /// upstream `safeTokenize` (`common/model/textModelTokens.ts`) wraps
  /// `tokenizationSupport.tokenizeEncoded(text, hasEOL, state.clone())` in
  /// `try/catch` (`onUnexpectedError(e)`) and then falls back to
  /// `nullTokenizeEncoded(...)`, so a faulty tokenizer still yields one `Other`
  /// token covering the whole line and keeps the line's start state. A throwing
  /// `getInitialState()` is also caught, like upstream
  /// `TokenizerSyntaxTokenBackend.initializeTokenization`, which treats such a
  /// language as having no tokenizer.
  ///
  /// [state] defaults to the support's [TokenizationSupport.initialState]
  /// ([NullTokenizeState] for the null tokenizer), and the null tokenizer
  /// returns that state unchanged as the line's end state, like upstream.
  TokenizationLineResult safeTokenizeLine(
    String line, {
    required String languageId,
    TokenizerState? state,
  }) {
    final TokenizationSupport? support = _supports[languageId];
    TokenizerState startState;
    if (state != null) {
      startState = state;
    } else if (support == null) {
      startState = const NullTokenizeState();
    } else {
      try {
        startState = support.initialState;
      } catch (_) {
        // Upstream treats a tokenizer whose `getInitialState()` throws as
        // absent (`initializeTokenization` returns `[null, null]`).
        startState = const NullTokenizeState();
        return nullTokenize(languageId, startState, line.length);
      }
    }
    if (support == null) {
      return nullTokenize(languageId, startState, line.length);
    }
    try {
      if (isTokenizationLineTooLong(line, _maxTokenizationLineLength)) {
        return nullTokenize(languageId, startState, line.length);
      }
      return support.tokenizeLine(line, startState);
    } catch (_) {
      // Upstream `safeTokenize`'s catch branch: `onUnexpectedError(e)` then
      // `nullTokenizeEncoded(languageId, state)`.
      return nullTokenize(languageId, startState, line.length);
    }
  }

  /// 1:1: `monaco.editor.tokenize(text, languageId)` with the null-tokenization
  /// fallback: the registered document tokenizer, else one `text`/`Other`
  /// token per line ([nullTokenizeDocument]). Never null and never throws: a
  /// line whose tokenizer call throws falls back to `nullTokenize`, exactly
  /// like the per-line `safeTokenize` catch in `textModelTokens.ts` (the failed
  /// line keeps its start state, so tokenization resumes on the next line).
  TokenizedDocument safeTokenize(String text, {required String languageId}) {
    final TokenizationSupport? support = _supports[languageId];
    final List<String> lines = text.split('\n');
    final List<TokenizedLine> tokenized = <TokenizedLine>[];
    TokenizerState state = const NullTokenizeState();
    bool useSupport = support != null;
    if (support != null) {
      try {
        state = support.initialState;
      } catch (_) {
        // `getInitialState()` threw: upstream treats the language as having no
        // tokenizer, so every line uses the null fallback.
        useSupport = false;
      }
    }
    int startOffset = 0;
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      TokenizationLineResult result;
      if (useSupport) {
        try {
          if (isTokenizationLineTooLong(line, _maxTokenizationLineLength)) {
            result = nullTokenize(languageId, state, line.length);
          } else {
            result = support!.tokenizeLine(line, state);
          }
        } catch (_) {
          result = nullTokenize(languageId, state, line.length);
        }
      } else {
        result = nullTokenize(languageId, state, line.length);
      }
      tokenized.add(
        TokenizedLine(
          lineNumber: i + 1,
          startOffset: startOffset,
          text: line,
          tokens: result.tokens,
          endState: result.endState,
        ),
      );
      state = result.endState;
      startOffset += line.length + 1;
    }
    return TokenizedDocument(languageId: languageId, lines: tokenized);
  }

  /// Snapshot of all registered language ids.
  Set<String> get registeredLanguageIds =>
      unmodifiableLanguageIds(_supports.keys.toSet());

  /// Tokenizes a single line with the support registered for [languageId].
  ///
  /// Returns null when [languageId] has no registered tokenizer. [state] is
  /// the state at the start of the line; when omitted the support's
  /// [TokenizationSupport.initialState] is used.
  TokenizationLineResult? tokenizeLine(
    String line, {
    required String languageId,
    TokenizerState? state,
  }) {
    final TokenizationSupport? support = _supports[languageId];
    if (support == null) return null;
    final TokenizerState startState = state ?? support.initialState;
    if (isTokenizationLineTooLong(line, _maxTokenizationLineLength)) {
      return nullTokenize(languageId, startState, line.length);
    }
    return support.tokenizeLine(line, startState);
  }

  /// Tokenizes a whole document line by line, carrying state across `\n`.
  ///
  /// The document is split on `\n` like the behavior reference capture;
  /// upstream also splits on `\r\n`/`\r` (`base/common/strings.splitLines`),
  /// which is a recorded deviation of this path and of `Monaco.tokenize`.
  /// Returns null when [languageId] has no registered tokenizer; use
  /// [safeTokenize] for the upstream null-tokenization fallback, including its
  /// per-line catch of a throwing tokenizer ([tokenize] lets the exception
  /// propagate, like `monaco.editor.tokenize` with a faulty provider).
  TokenizedDocument? tokenize(String text, {required String languageId}) {
    final TokenizationSupport? support = _supports[languageId];
    if (support == null) return null;
    final List<String> lines = text.split('\n');
    final List<TokenizedLine> tokenized = <TokenizedLine>[];
    TokenizerState state = support.initialState;
    int startOffset = 0;
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      final TokenizationLineResult result =
          isTokenizationLineTooLong(line, _maxTokenizationLineLength)
          ? nullTokenize(languageId, state, line.length)
          : support.tokenizeLine(line, state);
      tokenized.add(
        TokenizedLine(
          lineNumber: i + 1,
          startOffset: startOffset,
          text: line,
          tokens: result.tokens,
          endState: result.endState,
        ),
      );
      state = result.endState;
      startOffset += line.length + 1;
    }
    return TokenizedDocument(languageId: languageId, lines: tokenized);
  }
}
