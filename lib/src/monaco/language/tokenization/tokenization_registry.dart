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

import 'dart:async' show Future, unawaited;

import '../../support/disposable_store.dart' show DisposableLike;
import '../../textmate/encoded_token_attributes.dart' show LanguageId;
import 'classic_encoded_adapter.dart';
import 'encoded_line_tokens.dart';
import 'line_limit.dart';
import 'null_tokenize.dart';
import 'token_theme.dart';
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

/// `IDisposable` returned by [LanguageTokenizationRegistry.register] and
/// [LanguageTokenizationRegistry.registerFactory] (upstream
/// `tokenizationRegistry.ts:34-42,44-57`).
///
/// Disposing removes only the registration it was returned for: a support
/// registration whose language has since been replaced by a different support
/// is a no-op ("`if (this._tokenizationSupports.get(languageId) !== support)
/// return`"), and a factory registration whose language now has a newer
/// factory is a no-op as well. Disposing twice is harmless.
class TokenizationRegistration implements DisposableLike {
  TokenizationRegistration(this._dispose);

  final void Function() _dispose;
  bool _disposed = false;

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _dispose();
  }
}

/// 1:1: upstream `ILazyTokenizationSupport<TSupport>`
/// (`common/languages.ts:2582-2586`): an object whose
/// [tokenizationSupport] future resolves the support (or null).
abstract class LazyTokenizationSupportFactory {
  Future<TokenizationSupport?> get tokenizationSupport;
}

/// 1:1: upstream `LazyTokenizationSupport<TSupport>`
/// (`common/languages.ts:2589-2611`): memoizes the support creation future.
///
/// The first read of [tokenizationSupport] calls the create callback; later
/// reads return the same future, so a factory is invoked at most once and a
/// failing factory is not retried. A failure is reported by the future (the
/// registry's [LanguageTokenizationRegistry.getOrCreate] rethrows it to
/// explicit awaiters); [LanguageTokenizationRegistry.requestFactoryResolution]
/// swallows it for fire-and-forget callers so the language degrades to the
/// null-tokenization fallback.
class LazyTokenizationSupport implements LazyTokenizationSupportFactory {
  LazyTokenizationSupport(this._createSupport);

  final Future<TokenizationSupport?> Function() _createSupport;
  Future<TokenizationSupport?>? _tokenizationSupport;

  @override
  Future<TokenizationSupport?> get tokenizationSupport =>
      _tokenizationSupport ??= _createSupport();

  /// Upstream `LazyTokenizationSupport.dispose`: when the support future was
  /// already created, dispose the resolved support once it arrives. (The
  /// registry's factory data does not call this, matching upstream
  /// `TokenizationSupportFactoryData`, which owns only its registry
  /// registration.)
  void dispose() {
    final Future<TokenizationSupport?>? pending = _tokenizationSupport;
    if (pending != null) {
      pending.then(
        (TokenizationSupport? support) => support?.dispose(),
        // Port deviation: upstream's `.then(...)` would leave a rejected
        // creation promise unhandled; the port's dispose must not leak an
        // uncaught async error for a factory that already failed.
        onError: (Object _) {},
      );
    }
  }
}

/// Mutable registry of language tokenizers (`languageId -> support`).
///
/// Registering an id that already exists replaces the previous support; use
/// [unregister] to remove one. Built-in tokenizers (JSON, plaintext,
/// TypeScript, JavaScript, CSS, HTML) are registered by
/// `registerBuiltinTokenizers` in `lib/src/monaco/languages/`.
///
/// A language can also have a lazy factory registered with [registerFactory]
/// (upstream `tokenizationRegistry.ts:44-88`): the synchronous lookups
/// ([supportFor], [tokenize], [safeTokenize], ...) return null/fall back until
/// the factory has resolved, while [getOrCreate] awaits resolution and
/// [isResolved] reports whether a support exists or a factory is still
/// pending. Resolving a factory registers its support through [register], so
/// listeners get the same `changedLanguages` event and models re-tokenize.
class LanguageTokenizationRegistry {
  LanguageTokenizationRegistry();

  final Map<String, TokenizationSupport> _supports =
      <String, TokenizationSupport>{};

  /// Cached classic -> encoded wrappers, one per registered language id whose
  /// support is a classic [TokenizationSupport] (see [encodedSupportFor]).
  ///
  /// Upstream's `TokenizationSupportAdapter` is both the classic and the
  /// encoded support; the port keeps the classic support object registered
  /// (`supportFor` returns it and the typed store keeps using it) and exposes
  /// the encoded projection through this wrapper. Cleared for a language when
  /// its support is registered, unregistered or replaced.
  final Map<String, ClassicEncodedTokenizationSupport>
      _classicEncodedAdapters =
      <String, ClassicEncodedTokenizationSupport>{};

  /// The editor token theme (`TokenTheme`, upstream
  /// `StandaloneThemeService.getColorTheme().tokenTheme`) used to encode
  /// classic token streams through `_toBinaryTokens`.
  ///
  /// Null until a theme is installed (a `Monaco` facade installs the current
  /// standalone theme in its constructor and on every theme change /
  /// colour-map override); a registry without a theme keeps answering null
  /// from [encodedSupportFor] for classic supports.
  TokenThemeResolver? get tokenTheme => _tokenTheme;
  TokenThemeResolver? _tokenTheme;

  /// Installs [theme] as the classic -> encoded theme resolver. Does not fire
  /// a change event by itself: the theme switch's colour-map update
  /// (`setColorMap`) is what tells token stores to drop their cached lines
  /// (`_applyThemeTokenColorMap` calls this before [setColorMap] so listeners
  /// observe the new theme when the colour-map event runs).
  void setTokenTheme(TokenThemeResolver? theme) {
    _tokenTheme = theme;
  }

  /// The `languageId -> encoded language id` hook used by the classic ->
  /// encoded adapter (`languageIdCodec.encodeLanguageId(this._languageId)` in
  /// `_toBinaryTokens`).
  ///
  /// [Monaco] installs its facade codec's `getEncodedLanguageId`. A registry
  /// without an encoder encodes the language slot as
  /// [LanguageId.nullId] (`0`).
  int Function(String languageId)? get encodedLanguageIdEncoder =>
      _encodedLanguageIdEncoder;
  int Function(String languageId)? _encodedLanguageIdEncoder;

  /// Installs the encoder used by the classic -> encoded adapter; see
  /// [encodedLanguageIdEncoder].
  void setEncodedLanguageIdEncoder(
    int Function(String languageId)? encoder,
  ) {
    _encodedLanguageIdEncoder = encoder;
  }

  /// Pending or resolved lazy factories (`tokenizationRegistry.ts:19`
  /// `_factories`). A factory stays here after it resolves; its resolved
  /// support lives in [_supports]. `register` does not remove a factory,
  /// matching upstream.
  final Map<String, _TokenizationSupportFactoryData> _factories =
      <String, _TokenizationSupportFactoryData>{};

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
  ///
  /// Returns a [TokenizationRegistration] mirroring upstream's `IDisposable`
  /// (`tokenizationRegistry.ts:33-42`): disposing it removes the support only
  /// if it is still the one registered for [languageId], then fires the
  /// change event; a superseded registration's disposal is a no-op. A lazy
  /// factory registered for the same language is left untouched (upstream
  /// `register` does not clear `_factories` either).
  TokenizationRegistration register(
    String languageId,
    TokenizationSupport support,
  ) {
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    // A cached classic -> encoded wrapper belongs to the previous support;
    // the next `encodedSupportFor` builds one for the new support (if classic).
    _classicEncodedAdapters.remove(languageId);
    _supports[languageId] = support;
    handleChange(<String>[languageId]);
    return TokenizationRegistration(() {
      if (!identical(_supports[languageId], support)) return;
      _supports.remove(languageId);
      _classicEncodedAdapters.remove(languageId);
      handleChange(<String>[languageId]);
    });
  }

  /// Removes the support registered under [languageId].
  ///
  /// Returns the removed support, or null when nothing was registered.
  /// Fires the [addChangeListener] listeners for [languageId] only when
  /// something was removed, like upstream's registration disposable.
  TokenizationSupport? unregister(String languageId) {
    final TokenizationSupport? removed = _supports.remove(languageId);
    _classicEncodedAdapters.remove(languageId);
    if (removed != null) handleChange(<String>[languageId]);
    return removed;
  }

  /// 1:1: upstream `TokenizationRegistry.registerFactory`
  /// (`tokenizationRegistry.ts:44-57`).
  ///
  /// Registers a lazy [LazyTokenizationSupportFactory] for [languageId] and
  /// returns the disposable that removes it
  /// (`tokenizationRegistry.ts:48-56`). Registering a factory for a language
  /// that already has one disposes the old factory data first; if the old
  /// factory had already resolved, its support registration is disposed
  /// (removing the support only if it is still current) and a change event
  /// fires before the new factory is stored. The factory is NOT invoked here:
  /// it runs when [getOrCreate] (or [requestFactoryResolution]) first asks
  /// for a support and no support is registered yet. An existing registered
  /// support is never replaced by a factory — [getOrCreate] returns the
  /// support without resolving the factory, matching upstream.
  ///
  /// Throws [ArgumentError] for an empty [languageId] (the same port guard as
  /// [register]; upstream's map would accept the empty key).
  TokenizationRegistration registerFactory(
    String languageId,
    LazyTokenizationSupportFactory factory,
  ) {
    if (languageId.isEmpty) {
      throw ArgumentError.value(languageId, 'languageId', 'must not be empty');
    }
    // `this._factories.get(languageId)?.dispose();`
    _factories.remove(languageId)?.dispose();
    final _TokenizationSupportFactoryData myData =
        _TokenizationSupportFactoryData(this, languageId, factory);
    _factories[languageId] = myData;
    return TokenizationRegistration(() {
      final _TokenizationSupportFactoryData? current = _factories[languageId];
      if (current == null || !identical(current, myData)) return;
      _factories.remove(languageId);
      myData.dispose();
    });
  }

  /// 1:1: upstream `TokenizationRegistry.getOrCreate`
  /// (`tokenizationRegistry.ts:59-74`).
  ///
  /// Returns the support already registered for [languageId]; otherwise, if a
  /// lazy factory is pending, awaits its resolution and returns the support it
  /// registered (or null when the factory resolved to null, was disposed
  /// while pending, or had already resolved without producing a support). No
  /// factory, or a factory that already finished, returns null without
  /// retrying. A factory that throws makes this future complete with that
  /// error; the failed state is memoized by [LazyTokenizationSupport], so a
  /// later call does not re-invoke it.
  Future<TokenizationSupport?> getOrCreate(String languageId) async {
    final TokenizationSupport? support = _supports[languageId];
    if (support != null) return support;
    final _TokenizationSupportFactoryData? factory = _factories[languageId];
    if (factory == null || factory.isResolved) return null;
    await factory.resolve();
    return _supports[languageId];
  }

  /// 1:1: upstream `TokenizationRegistry.isResolved`
  /// (`tokenizationRegistry.ts:76-88`): true when a support is registered,
  /// when no factory exists, or when the factory has finished (including one
  /// that resolved to null); false while a factory is still pending.
  bool isResolved(String languageId) {
    if (_supports.containsKey(languageId)) return true;
    final _TokenizationSupportFactoryData? factory = _factories[languageId];
    if (factory == null || factory.isResolved) return true;
    return false;
  }

  /// The port counterpart of upstream's un-awaited
  /// `TokenizationRegistry.getOrCreate(languageId)` calls:
  ///
  ///  * `monaco.editor.tokenize` (`standalone/browser/standaloneEditor.ts:388`)
  ///    kicks off creation and then tokenizes synchronously with whatever
  ///    support exists (the null-tokenization fallback while the factory is
  ///    still pending);
  ///  * `ILanguageService.requestRichLanguageFeatures`
  ///    (`common/services/languageService.ts:148`) ensures tokenizers are
  ///    created when a model first requests rich features for a language.
  ///
  /// Starts [getOrCreate] when a pending factory exists and no support is
  /// registered, without waiting for it. Errors from the factory are swallowed
  /// here (the [getOrCreate] future itself still throws to explicit awaiters);
  /// upstream's un-awaited call would surface them as an unhandled rejection.
  void requestFactoryResolution(String languageId) {
    final _TokenizationSupportFactoryData? factory = _factories[languageId];
    if (factory == null ||
        factory.isResolved ||
        _supports.containsKey(languageId)) {
      return;
    }
    unawaited(_resolveFactoryIgnoringErrors(languageId));
  }

  Future<void> _resolveFactoryIgnoringErrors(String languageId) async {
    try {
      await getOrCreate(languageId);
    } catch (_) {
      // A faulty factory leaves the language on the null-tokenization
      // fallback; the port's fire-and-forget callers must not leak an
      // unhandled async error.
    }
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

  /// The registered support for [languageId] on its encoded metadata path
  /// (`ITokenizationSupport.tokenizeEncoded`), else null.
  ///
  /// * A registered `MonacoEncodedTokensProvider` is adapted by
  ///   `EncodedTokensProviderTokenizationSupport` (an
  ///   [EncodedTokenizationSupport]) and returned as-is.
  /// * A classic support (the port's typed built-in tokenizers and the classic
  ///   manual-provider adapter, which emit scopes only) is wrapped in a
  ///   [ClassicEncodedTokenizationSupport] when a token theme is installed on
  ///   this registry (`setTokenTheme`, which `Monaco` calls with the current
  ///   standalone theme's `TokenTheme`): upstream `TokenizationSupportAdapter`
  ///   implements both `tokenize` and `tokenizeEncoded`, encoding the classic
  ///   scopes through `_toBinaryTokens`. The wrapper is cached per language id
  ///   and dropped when the support is replaced/unregistered; the wrapped
  ///   support itself stays what [supportFor] returns.
  /// * An unregistered language, or a classic support in a bare registry with
  ///   no token theme installed, returns null (upstream's standalone theme
  ///   service always has a theme, so `Monaco` always enables the classic
  ///   wrapper).
  ///
  /// Call the result's `tokenizeEncoded` for upstream
  /// `ITokenizationSupport.tokenizeEncoded`, or use [tokenizeEncodedLine] /
  /// [safeTokenizeEncodedLine] for the registry-seam rules (line limit, state
  /// defaulting, error fallback).
  EncodedTokenizationSupport? encodedSupportFor(String languageId) {
    final TokenizationSupport? support = _supports[languageId];
    if (support == null) return null;
    if (support is EncodedTokenizationSupport) return support;
    if (_tokenTheme == null) return null;
    final ClassicEncodedTokenizationSupport? cached =
        _classicEncodedAdapters[languageId];
    if (cached != null && identical(cached.classicSupport, support)) {
      return cached;
    }
    final ClassicEncodedTokenizationSupport adapter =
        ClassicEncodedTokenizationSupport(
          languageId: languageId,
          classicSupport: support,
          tokenThemeProvider: () => _tokenTheme,
          encodeLanguageId: (String id) =>
              _encodedLanguageIdEncoder?.call(id) ?? LanguageId.nullId,
        );
    _classicEncodedAdapters[languageId] = adapter;
    return adapter;
  }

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

  /// Tokenizes one [line] on the encoded metadata path
  /// (`ITokenizationSupport.tokenizeEncoded`, `common/languages.ts:116-127`,
  /// plus the port's registry seam).
  ///
  /// Returns null when [languageId] has no encoded support: an unregistered
  /// language, or a classic support in a bare registry with no token theme
  /// installed. With a theme installed (`Monaco` always installs the current
  /// standalone theme's `TokenTheme`), a classic support — typed built-in
  /// tokenizer or classic manual provider — is wrapped by
  /// [ClassicEncodedTokenizationSupport], which is upstream
  /// `TokenizationSupportAdapter.tokenizeEncoded` / `_toBinaryTokens`: the
  /// classic scopes are matched by the theme and packed into
  /// `[startIndex, metadata, ...]` pairs with the theme colour ids, standard
  /// token type bits, the encoded language id of this registry's encoder and
  /// the balanced-brackets bit.
  ///
  /// For a registered encoded provider the returned [EncodedTokenizationResult]
  /// carries the provider's `[startIndex, metadata, ...]` pairs unchanged
  /// (start-offset based; the provider owns the encoded language-id / font /
  /// colour bits), an empty `fontInfo`, and the provider's `endState` as-is
  /// (upstream's `EncodedTokenizationSupportAdapter.tokenizeEncoded` does not
  /// reuse the incoming state either). [state] defaults to the support's
  /// [TokenizationSupport.initialState].
  ///
  /// The port's registry-wide `editor.maxTokenizationLineLength` threshold is
  /// applied at this seam like on the classic paths: a line with
  /// `line.length >= maxTokenizationLineLengthFor(languageId)` is not handed to
  /// the provider and yields `nullTokenizeEncoded(encodedLanguageId, state)` —
  /// `[0, 0x02008000 | encodedLanguageId]`, the incoming state unchanged.
  /// Upstream's manual encoded adapter is not wrapped in
  /// `TokenizationSupportWithLineLimit`, so the raw adapter's
  /// `tokenizeEncoded` does not check the threshold; only this registry seam
  /// applies the port-wide rule (the same documented deviation as for the
  /// classic manual adapter). [encodedLanguageId] is used only for that
  /// fallback's language slot; pass `Monaco.getEncodedLanguageId(languageId)`
  /// (or `LanguageId.nullId` when there is no codec value).
  ///
  /// A throwing provider propagates, like [tokenizeLine]; use
  /// [safeTokenizeEncodedLine] for the upstream `safeTokenize` fallback.
  ///
  /// Port adaptation: like the raw provider adapter (upstream
  /// `EncodedTokenizationSupportAdapter.tokenizeEncoded` /
  /// `ITokenizationSupport.tokenizeEncoded`), the returned pairs stay
  /// start-offset based. Upstream's consumers wrap the result in editor
  /// `LineTokens` after running `LineTokens.convertToEndOffset`; use
  /// `EncodedLineTokens.fromStartOffsets` / `fromEncodedResult` for that.
  /// [safeTokenizeEncodedLine] is the `safeTokenize` seam and therefore
  /// already returns end-offset pairs.
  EncodedTokenizationResult? tokenizeEncodedLine(
    String line, {
    required String languageId,
    TokenizerState? state,
    int encodedLanguageId = LanguageId.nullId,
  }) {
    final EncodedTokenizationSupport? support = encodedSupportFor(languageId);
    if (support == null) return null;
    final TokenizerState startState = state ?? support.initialState;
    if (isTokenizationLineTooLong(
      line,
      maxTokenizationLineLengthFor(languageId),
    )) {
      return nullTokenizeEncoded(encodedLanguageId, startState);
    }
    return support.tokenizeEncoded(line, startState);
  }

  /// `safeTokenize`'s catch/fallback branch on the encoded provider path
  /// (`textModelTokens.ts:426-443`): never null and never throws.
  ///
  /// Uses the encoded support registered for [languageId] when there is one
  /// (an encoded provider, or a classic support wrapped in
  /// [ClassicEncodedTokenizationSupport] once a token theme is installed) and
  /// [line] is under the limit; when there is no encoded support (an
  /// unregistered language, or a classic support in a bare registry with no
  /// theme), when the line is over-long, or when the provider's
  /// `tokenizeEncoded` / `getInitialState` throws, returns
  /// `nullTokenizeEncoded(encodedLanguageId, startState)` — one token and the
  /// start state unchanged, so the next line resumes from the state before the
  /// skipped/failed line.
  ///
  /// [state] defaults to the support's [TokenizationSupport.initialState]
  /// (or [NullTokenizeState] when there is no encoded support / it throws),
  /// like [safeTokenizeLine]. A throwing `getInitialState` is caught the same
  /// way upstream's `initializeTokenization` treats such a tokenizer as absent.
  ///
  /// 1:1 `safeTokenize` tail: after the success / fallback result it runs
  /// `LineTokens.convertToEndOffset(r.tokens, text.length)`. This accessor
  /// therefore returns **end-offset** pairs: `[endOffset, metadata, ...]`
  /// where the last offset is always `line.length` (a token starting at
  /// [line]'s length extends to the line end; `nullTokenizeEncoded`'s
  /// `[0, metadata]` becomes `[line.length, metadata]`). The provider's own
  /// token list is not mutated (the port copies before converting; upstream
  /// adapters share the provider's `Uint32Array` and mutate it in place).
  /// Wrap the result with `EncodedLineTokens.fromEncodedResult(result, line,
  /// decoder)` — or use [EncodedLineTokens.fromStartOffsets] with
  /// [tokenizeEncodedLine], which deliberately stays start-offset based.
  EncodedTokenizationResult safeTokenizeEncodedLine(
    String line, {
    required String languageId,
    int encodedLanguageId = LanguageId.nullId,
    TokenizerState? state,
  }) {
    final EncodedTokenizationSupport? encoded = encodedSupportFor(languageId);
    EncodedTokenizationResult toEndOffsets(EncodedTokenizationResult result) =>
        EncodedTokenizationResult(
          tokens: EncodedLineTokens.endOffsetTokens(result.tokens, line.length),
          fontInfo: result.fontInfo,
          endState: result.endState,
        );
    TokenizerState startState;
    if (state != null) {
      startState = state;
    } else if (encoded == null) {
      startState = const NullTokenizeState();
    } else {
      try {
        startState = encoded.initialState;
      } catch (_) {
        // Upstream treats a tokenizer whose `getInitialState()` throws as
        // absent (`initializeTokenization` returns `[null, null]`).
        return toEndOffsets(
          nullTokenizeEncoded(encodedLanguageId, const NullTokenizeState()),
        );
      }
    }
    if (encoded == null) {
      return toEndOffsets(nullTokenizeEncoded(encodedLanguageId, startState));
    }
    try {
      if (isTokenizationLineTooLong(
        line,
        maxTokenizationLineLengthFor(languageId),
      )) {
        return toEndOffsets(
          nullTokenizeEncoded(encodedLanguageId, startState),
        );
      }
      return toEndOffsets(encoded.tokenizeEncoded(line, startState));
    } catch (_) {
      // Upstream `safeTokenize`'s catch branch: `onUnexpectedError(e)` then
      // `nullTokenizeEncoded(languageIdCodec.encodeLanguageId(languageId),
      // state)`.
      return toEndOffsets(nullTokenizeEncoded(encodedLanguageId, startState));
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

/// 1:1: upstream `TokenizationSupportFactoryData`
/// (`tokenizationRegistry.ts:114-155`).
///
/// Owns one pending lazy factory for one language. `resolve` memoizes
/// `_create`: on completion it marks itself resolved and, when the factory
/// produced a non-null support and this data was not disposed in the
/// meantime, registers that support through the registry (keeping the
/// registration so `dispose` can remove it). `dispose` flags the data as
/// disposed and disposes the registration (removing the support only if it is
/// still the current one for the language). It does not invoke the factory or
/// dispose the factory object itself, matching upstream
/// `TokenizationSupportFactoryData.dispose`.
class _TokenizationSupportFactoryData implements DisposableLike {
  _TokenizationSupportFactoryData(
    this._registry,
    this._languageId,
    this._factory,
  );

  final LanguageTokenizationRegistry _registry;
  final String _languageId;
  final LazyTokenizationSupportFactory _factory;

  bool _isDisposed = false;
  bool _isResolved = false;
  Future<void>? _resolvePromise;
  TokenizationRegistration? _registration;

  /// Upstream `isResolved`: true once the factory's future has completed
  /// (even if it resolved to null or this data was disposed while pending).
  bool get isResolved => _isResolved;

  @override
  void dispose() {
    _isDisposed = true;
    final TokenizationRegistration? registration = _registration;
    _registration = null;
    registration?.dispose();
  }

  /// Memoizes the creation work like upstream `TokenizationSupportFactoryData
  /// .resolve` (`if (!this._resolvePromise) this._resolvePromise = this._create()`).
  Future<void> resolve() => _resolvePromise ??= _create();

  Future<void> _create() async {
    // `const value = await this._factory.tokenizationSupport;`
    final TokenizationSupport? value = await _factory.tokenizationSupport;
    // `this._isResolved = true;`
    _isResolved = true;
    // `if (value && !this._isDisposed) { this._register(this._registry.register(this._languageId, value)); }`
    if (value != null && !_isDisposed) {
      _registration = _registry.register(_languageId, value);
    }
  }
}
