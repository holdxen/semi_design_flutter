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
//
// The registry also owns the theme's token colour table (`setColorMap`,
// `getColorMap`, `getDefaultBackground`, upstream `tokenizationRegistry.ts`
// 95-112). A colour-map change is announced on the same change event with
// `changedColorMap: true` and every registered language in
// `changedLanguages`, which is how upstream token stores drop their caches
// and re-tokenize the whole model.

import 'line_limit.dart';
import 'null_tokenize.dart';
import 'tokenization_types.dart';

/// 1:1: `ITokenizationSupportChangedEvent`.
///
/// Fired when a language's tokenization support is registered, replaced or
/// removed, and when the theme's token colour map changes (upstream
/// `TokenizationRegistry.onDidChange`, `tokenizationRegistry.ts:17-27,95-101`).
/// Consumers re-tokenize the languages listed in [changedLanguages]. A
/// colour-map change lists every registered language and sets
/// [changedColorMap] true (upstream `setColorMap`: `changedLanguages:
/// Array.from(this._tokenizationSupports.keys()), changedColorMap: true`).
class TokenizationSupportChangedEvent {
  const TokenizationSupportChangedEvent({
    required this.changedLanguages,
    this.changedColorMap = false,
  });

  /// Language ids whose support changed.
  final List<String> changedLanguages;

  /// Whether the theme colour map changed (`setColorMap`). False for
  /// support-registration events (`handleChange`, `register`, `unregister`).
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

  /// The theme's token colour table, or null before a theme sets one.
  ///
  /// Upstream stores `Color[] | null`; the port's themes represent the same
  /// table as hex strings indexed by `ColorId` (index 0 is the unset
  /// sentinel; see `SyntaxHighlighter` / `Theme.getColorMap`), so the port
  /// stores `List<String?>`.
  List<String?>? _colorMap;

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
  /// Upstream reads the value from `IConfigurationService` with the
  /// tokenizer's language as `overrideIdentifier` (`monarchLexer.ts:430-437`,
  /// `textMateTokenizationFeatureImpl.ts:305-309,530-538`) and the tokenizer
  /// updates its captured value when the configuration changes. The port keeps
  /// one global value per registry instance, which is the
  /// standalone-configuration scope (`standaloneServices.ts` updates
  /// `editor.maxTokenizationLineLength` globally from the editor construction
  /// options), plus per-language overrides; consumers must resolve the value
  /// through [maxTokenizationLineLengthFor] (see
  /// [setMaxTokenizationLineLengthOverride]). `Monaco` mirrors the
  /// `MonacoEditorOptions.maxTokenizationLineLength` of its created/attached
  /// editors into the global value. Changing it notifies [addChangeListener]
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

  /// Per-language values of `editor.maxTokenizationLineLength`, keyed by the
  /// language id registered in this registry.
  ///
  /// Upstream resolves the setting with
  /// `{ overrideIdentifier: languageId }` (a `"[typescript]": { ... }`
  /// language-specific settings entry) in both tokenization paths:
  ///
  ///  * standalone `MonarchTokenizer`
  ///    (`standalone/common/monarch/monarchLexer.ts:430-437`), which reads
  ///    the value in its constructor and re-reads it on
  ///    `onDidChangeConfiguration`;
  ///  * workbench TextMate (`textMateTokenizationFeatureImpl.ts:305-309`),
  ///    whose `observableConfigValue(key, languageId, ...)`
  ///    (`:530-538`) reads `getValue(key, { overrideIdentifier: languageId })`
  ///    and listens to `affectsConfiguration(key, { overrideIdentifier:
  ///    languageId })`.
  ///
  /// The port has no configuration service, so the resolved per-language
  /// values are supplied directly with [setMaxTokenizationLineLengthOverride].
  /// A language without an entry inherits [maxTokenizationLineLength].
  final Map<String, int> _maxTokenizationLineLengthOverrides = <String, int>{};

  /// The `editor.maxTokenizationLineLength` override for [languageId], or null
  /// when the language inherits the registry-wide [maxTokenizationLineLength].
  int? maxTokenizationLineLengthOverrideFor(String languageId) =>
      _maxTokenizationLineLengthOverrides[languageId];

  /// `editor.maxTokenizationLineLength` as resolved for [languageId]: the
  /// per-language override when set, otherwise the global
  /// [maxTokenizationLineLength].
  ///
  /// This is upstream's
  /// `configurationService.getValue('editor.maxTokenizationLineLength',
  /// { overrideIdentifier: languageId })` (`monarchLexer.ts:430-437`,
  /// `textMateTokenizationFeatureImpl.ts:530-538`). Every registry tokenize
  /// path and every registry-bound consumer (the model tokenization part,
  /// bracket selection) resolves the threshold through this method.
  int maxTokenizationLineLengthFor(String languageId) =>
      _maxTokenizationLineLengthOverrides[languageId] ??
      _maxTokenizationLineLength;

  /// Sets the per-language `editor.maxTokenizationLineLength` override for
  /// [languageId]; null removes it so the language inherits the global value.
  ///
  /// The value may be configured before the language is registered; it takes
  /// effect for that language's tokenize calls immediately. Like registering a
  /// support, changing the effective value notifies [addChangeListener]
  /// listeners for [languageId] (only when the language is registered, and
  /// only when the override value actually changed) so a bound token store
  /// drops its cached lines and re-tokenizes the language. Upstream's
  /// configuration listener re-reads the captured value for each existing
  /// tokenizer; the port adds the cache-drop notification on top of that,
  /// matching its existing global-threshold design.
  ///
  /// Throws [ArgumentError] for an empty language id, like [register].
  void setMaxTokenizationLineLengthOverride(String languageId, int? value) {
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    final int? previous = _maxTokenizationLineLengthOverrides[languageId];
    if (previous == value) return;
    if (value == null) {
      _maxTokenizationLineLengthOverrides.remove(languageId);
    } else {
      _maxTokenizationLineLengthOverrides[languageId] = value;
    }
    if (_supports.containsKey(languageId)) {
      handleChange(<String>[languageId]);
    }
  }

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
  ///
  /// Fires with [TokenizationSupportChangedEvent.changedColorMap] false, like
  /// upstream `handleChange` (`tokenizationRegistry.ts:26-31`).
  void handleChange(List<String> languageIds) {
    _fireChange(changedLanguages: languageIds, changedColorMap: false);
  }

  /// 1:1: upstream `TokenizationRegistry.setColorMap`
  /// (`tokenizationRegistry.ts:95-101`).
  ///
  /// Stores [colorMap] as the active token colour table and fires one
  /// [addChangeListener] event with `changedColorMap: true` and
  /// `changedLanguages` = every registered language id, in registration order
  /// (`Array.from(this._tokenizationSupports.keys())`). This is how a theme
  /// switch tells token stores to drop their cached token streams: upstream
  /// `TokenizerSyntaxTokenBackend` only checks
  /// `e.changedLanguages.indexOf(languageId) === -1`
  /// (`tokenizerSyntaxTokenBackend.ts:51-57`), so a colour-map event reaches
  /// `todo_resetTokenization()` for every model whose language has a
  /// registered support. A model whose language is unregistered is not listed
  /// and therefore does not reset, exactly like upstream.
  ///
  /// Upstream fires unconditionally: there is no equality check, so setting
  /// the same map again — or setting a map when no language is registered,
  /// which fires with an empty `changedLanguages` — still notifies. `null`
  /// clears the stored map (`getColorMap()` returns null again) and fires the
  /// same colour-map event; upstream's registry signature is non-null
  /// (`Color[]`), but standalone `monaco.languages.setColorMap(null)` clears the
  /// override and the theme re-applies its own map
  /// (`standaloneLanguages.ts:374-385`), so a clear announces a colour-map
  /// change too.
  ///
  /// The map is kept as an unmodifiable snapshot: it is stored before the
  /// event fires (upstream order), so listeners observe the new map, and
  /// mutating the caller's list afterwards cannot change registry state while
  /// listeners run.
  void setColorMap(List<String?>? colorMap) {
    _colorMap = colorMap == null ? null : List<String?>.unmodifiable(colorMap);
    _fireChange(
      changedLanguages: _supports.keys.toList(growable: false),
      changedColorMap: true,
    );
  }

  /// 1:1: upstream `TokenizationRegistry.getColorMap`
  /// (`tokenizationRegistry.ts:103-105`): the colour table most recently set
  /// with [setColorMap], or null before any theme set one.
  List<String?>? getColorMap() => _colorMap;

  /// 1:1: upstream `TokenizationRegistry.getDefaultBackground`
  /// (`tokenizationRegistry.ts:107-112`):
  ///
  /// ```ts
  /// if (this._colorMap && this._colorMap.length > ColorId.DefaultBackground) {
  ///   return this._colorMap[ColorId.DefaultBackground];
  /// }
  /// return null;
  /// ```
  ///
  /// `ColorId.DefaultBackground` is 2 (`encodedTokenAttributes.ts:29-33`), so
  /// this is the entry at index 2, or null when the map is unset, shorter than
  /// three entries, or has a null entry there (upstream returns the same
  /// possibly-null entry).
  String? getDefaultBackground() {
    final List<String?>? colorMap = _colorMap;
    if (colorMap != null && colorMap.length > 2) return colorMap[2];
    return null;
  }

  /// Fires a [TokenizationSupportChangedEvent] to a snapshot of the current
  /// listeners (upstream `Emitter.fire`).
  void _fireChange({
    required List<String> changedLanguages,
    required bool changedColorMap,
  }) {
    final TokenizationSupportChangedEvent event =
        TokenizationSupportChangedEvent(
          changedLanguages: List<String>.unmodifiable(changedLanguages),
          changedColorMap: changedColorMap,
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
      if (isTokenizationLineTooLong(
        line,
        maxTokenizationLineLengthFor(languageId),
      )) {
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
    final int maxTokenizationLineLength = maxTokenizationLineLengthFor(
      languageId,
    );
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      TokenizationLineResult result;
      if (useSupport) {
        try {
          if (isTokenizationLineTooLong(line, maxTokenizationLineLength)) {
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
    if (isTokenizationLineTooLong(
      line,
      maxTokenizationLineLengthFor(languageId),
    )) {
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
    final int maxTokenizationLineLength = maxTokenizationLineLengthFor(
      languageId,
    );
    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i];
      final TokenizationLineResult result =
          isTokenizationLineTooLong(line, maxTokenizationLineLength)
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
