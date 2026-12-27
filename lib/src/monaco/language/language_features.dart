// Provider infrastructure shared by all language features (hover, completion,
// diagnostics, formatting, …). This is the pure scheduling/registration core
// modelled after Monaco's `LanguageFeatureRegistry` and `CancellationToken`.
//
// Providers are registered per language selector with a priority. Each feature
// service (added in later milestones) owns one registry and decides how to
// debounce/cancel requests; this file only owns selection and lifecycle.

/// Disposes one registration. Calling it twice is harmless.
typedef MonacoDisposable = void Function();

/// Upstream `CancellationError` (`base/common/errors.ts`): thrown when an
/// operation is cancelled through its [CancellationToken] (or raced against
/// one). The port's older services keep throwing `StateError` from
/// [CancellationToken.throwIfCancelled]; new code that needs to distinguish
/// cancellation from provider failure can use this type.
class CancellationError implements Exception {
  const CancellationError([this.message = 'Operation cancelled']);

  final String message;

  @override
  String toString() => message;
}

/// 1:1: `isCancellationError` (`base/common/errors.ts`).
bool isCancellationError(Object error) => error is CancellationError;

/// Minimal cancellation token; providers may poll [isCancelled] while working.
class CancellationToken {
  CancellationToken._(this._source);

  final CancellationTokenSource _source;

  bool get isCancelled => _source._cancelled;

  /// Upstream spelling of [isCancelled] (`CancellationToken
  /// .isCancellationRequested`, `base/common/cancellation.ts:17`).
  bool get isCancellationRequested => isCancelled;

  void throwIfCancelled() {
    if (isCancelled) throw StateError('Operation cancelled');
  }

  /// 1:1: `CancellationToken.onCancellationRequested`
  /// (`base/common/cancellation.ts:29-34`). [listener] fires at most once when
  /// the token is cancelled; registering it on an already cancelled token
  /// invokes it immediately. The returned disposable unregisters the listener.
  ///
  /// The port's token originally only supported polling (`isCancelled`); this
  /// event is additive and lets services race a pending provider future
  /// against cancellation like upstream `raceCancellationError`.
  MonacoDisposable onCancellationRequested(void Function() listener) =>
      _source._addListener(listener);
}

class CancellationTokenSource {
  /// 1:1: `new CancellationTokenSource(parent?)`
  /// (`base/common/cancellation.ts:165-167`): cancelling [parent] cancels this
  /// source as well.
  CancellationTokenSource([CancellationToken? parent]) {
    if (parent != null) {
      if (parent.isCancelled) {
        _cancelled = true;
      } else {
        _parentListener = parent.onCancellationRequested(cancel);
      }
    }
  }

  bool _cancelled = false;
  late final CancellationToken token = CancellationToken._(this);
  MonacoDisposable? _parentListener;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  MonacoDisposable _addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return () {};
    }
    _listeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _listeners.remove(listener);
    };
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    // Snapshot so a listener that unregisters itself (or another listener)
    // cannot corrupt the iteration, like upstream's Emitter delivery queue.
    for (final void Function() listener
        in List<void Function()>.of(_listeners)) {
      listener();
    }
  }

  /// Cancels the token (the port's documented behaviour; upstream's
  /// `dispose(cancel = false)` default differs) and releases its listeners.
  /// Pass `cancel: false` to only release listeners and the parent link, as
  /// upstream `dispose()` does by default.
  void dispose({bool cancel = true}) {
    if (cancel) this.cancel();
    _listeners.clear();
    _parentListener?.call();
    _parentListener = null;
  }
}

/// Selects the languages a provider applies to.
///
/// Upstream `LanguageSelector` is `string | LanguageFilter |
/// ReadonlyArray<...>` (`languageSelector.ts:27`). The port models the
/// string and filter arms with the single-filter constructors
/// [LanguageSelector.language] (the filter's `language` field, which is also
/// the `string` shorthand) and [LanguageSelector.pattern] (the filter's
/// `pattern` field), and the array arm with [LanguageSelector.any], which
/// wraps several selectors into one composite selector. The remaining filter
/// fields (`scheme`, `notebookType`, `hasAccessToAllModels`, `exclusive`) are
/// not modelled.
///
/// [isBuiltin] is the filter's `isBuiltin` flag (`languageSelector.ts:21-24`:
/// "This provider comes from a builtin extension"). It defaults to `false`,
/// matching an omitted flag (and an upstream string selector, which
/// `isBuiltinSelector` always treats as non-builtin,
/// `languageFeatureRegistry.ts:234-244`). An array selector is builtin when
/// `some` element is builtin (`isBuiltinSelector`'s array arm); an empty
/// array is therefore not builtin.
class LanguageSelector {
  const LanguageSelector.language(
    String this.languageId, {
    bool isBuiltin = false,
  }) : pattern = null,
       selectors = null,
       _explicitBuiltin = isBuiltin;

  const LanguageSelector.pattern(RegExp this.pattern, {bool isBuiltin = false})
    : languageId = null,
      selectors = null,
      _explicitBuiltin = isBuiltin;

  /// Upstream's array arm: `ReadonlyArray<string | LanguageFilter>`
  /// (`languageSelector.ts:27`). Each element is a complete selector (the
  /// string/filter arms are modelled by the single-filter constructors).
  ///
  /// Matching is `some` over the elements: the selector matches a language id
  /// when any filter matches it, and an empty array matches none. The
  /// effective builtin flag is `some` over the elements' [isBuiltin] flags
  /// (upstream `isBuiltinSelector(array)` is `selector.some(isBuiltinSelector)`,
  /// `languageFeatureRegistry.ts:238-240`).
  ///
  /// Upstream `score(array)` takes the maximum individual score; the port's
  /// selection is boolean plus a registration-level priority, so the
  /// registration's [LanguageFeatureRegistry.register] `priority` applies
  /// whenever any filter matches.
  ///
  /// The list is stored as given (the constructor is `const`), so callers
  /// should treat it as a read-only `ReadonlyArray` like upstream.
  const LanguageSelector.any(List<LanguageSelector> this.selectors)
    : languageId = null,
      pattern = null,
      _explicitBuiltin = false;

  /// The single-filter fields: exactly one of these is non-null for the
  /// single-filter constructors, and both are null for [LanguageSelector.any].
  final String? languageId;
  final RegExp? pattern;

  /// The array elements for [LanguageSelector.any]; null for a single filter.
  final List<LanguageSelector>? selectors;

  final bool _explicitBuiltin;

  /// Whether this selector is the array form ([LanguageSelector.any]).
  bool get isArray => selectors != null;

  /// Effective builtin flag, mirroring upstream `isBuiltinSelector`
  /// (`languageFeatureRegistry.ts:234-244`): a single filter is builtin when
  /// its `isBuiltin` flag is set (the string arm is never builtin; the port's
  /// string arm is [LanguageSelector.language] with the default `false`), and
  /// an array is builtin when `some` element is builtin. Builtin providers are
  /// de-prioritised against non-builtin providers of the same priority, before
  /// registration time breaks the tie (`languageFeatureRegistry.ts:206-232`).
  ///
  /// A host can also pass the flag at registration time through
  /// [LanguageFeatureRegistry.register]'s `isBuiltin` parameter, mirroring the
  /// extension host folding `extension.isBuiltin` into every selector filter
  /// (`extHostTypeConverters.ts:188-206`). The two flags are OR'ed for the
  /// registration.
  bool get isBuiltin {
    if (_explicitBuiltin) return true;
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors == null) return false;
    return selectors.any((LanguageSelector selector) => selector.isBuiltin);
  }

  /// Whether this selector applies to [id].
  ///
  /// A single filter matches by exact language id or pattern; an array
  /// selector matches when any element matches (`score(array)` is the maximum
  /// of the individual scores, so it is positive iff some filter is positive);
  /// an empty array matches nothing.
  bool matches(String id) {
    final List<LanguageSelector>? selectors = this.selectors;
    if (selectors != null) {
      return selectors.any((LanguageSelector selector) => selector.matches(id));
    }
    if (languageId != null) return languageId == id;
    return pattern?.hasMatch(id) ?? false;
  }
}

class _RegisteredProvider<T> {
  _RegisteredProvider(
    this.selector,
    this.provider,
    this.priority,
    this.order,
    this.isBuiltin, [
    this.label,
  ]);

  final LanguageSelector selector;
  final T provider;
  final int priority;
  final int order;

  /// Effective builtin flag: [LanguageSelector.isBuiltin] (some over the
  /// filters of an array selector) OR the registration-level
  /// `register(isBuiltin:)` flag. Upstream derives it from the selector alone
  /// (`isBuiltinSelector`, `languageFeatureRegistry.ts:234-244`), because the
  /// extension host has already merged the extension's `isBuiltin` into every
  /// filter.
  final bool isBuiltin;

  /// Registration metadata label (upstream
  /// `DocumentSymbolProviderMetadata.label`); null when the host passed none.
  final String? label;
}

/// One matching provider together with the registration metadata that orders
/// it (upstream `Entry<T>`: selector `_score`, builtin flag and registration
/// `_time`).
///
/// [priority] is the port's counterpart of the upstream selector score
/// (`LanguageFeatureRegistry.register(priority:)`); [registrationOrder] is the
/// monotonically increasing registration sequence (`Entry._time`). Higher
/// priority sorts first; for equal priorities a non-builtin provider sorts
/// before a builtin one, and then a later registration sorts first
/// (`LanguageFeatureRegistry._compareByScoreAndTime`,
/// `languageFeatureRegistry.ts:210-232`).
///
/// Consumers that must merge two registries of different provider types into
/// one upstream-ordered list (the document-symbol hierarchical and legacy
/// registries, see `DocumentSymbolService.orderedOutlineProviders`) read these
/// values through [LanguageFeatureRegistry.orderedEntriesFor].
class LanguageFeatureEntry<T> {
  const LanguageFeatureEntry({
    required this.provider,
    required this.priority,
    required this.registrationOrder,
    this.isBuiltin = false,
    this.label,
  });

  final T provider;

  /// Configured registration priority (upstream selector score counterpart).
  final int priority;

  /// Registration sequence (`Entry._time`); higher means registered later.
  final int registrationOrder;

  /// Whether the registration is builtin: [LanguageSelector.isBuiltin] (any
  /// filter of an array selector) or
  /// `LanguageFeatureRegistry.register(isBuiltin: true)`. Consumers that merge
  /// several registries into one upstream-ordered list (for example
  /// `DocumentSymbolService.orderedOutlineProviders`) must apply the same
  /// score → non-builtin-before-builtin → time comparator to it.
  final bool isBuiltin;

  /// Registration metadata label.
  ///
  /// Upstream `LanguageFeatureRegistry.register(selector, provider)` stores no
  /// label (`languageFeatureRegistry.ts:66-73`); the document-symbol label is a
  /// property of the provider object itself
  /// (`common/languages.ts:1766-1772` `DocumentSymbolProvider.displayName`).
  /// The port additionally lets a host pass a label at registration time
  /// (`DocumentSymbolProviderMetadata.label` in the extension-host flow:
  /// `extHostLanguageFeatures.ts:2314-2319` resolves
  /// `(metadata && metadata.label) || _extLabel(extension)` and
  /// `mainThreadLanguageFeatures.ts:179-185` stores it on the registered
  /// provider). See `documentSymbolProviderLabel` for the resolution order.
  final String? label;
}

/// A priority-ordered set of providers selected by language id.
class LanguageFeatureRegistry<T> {
  final List<_RegisteredProvider<T>> _entries = <_RegisteredProvider<T>>[];
  final List<void Function()> _changeListeners = <void Function()>[];

  /// Process-wide registration sequence shared by every registry instance.
  ///
  /// Upstream `LanguageFeatureRegistry._clock` is per-registry, which is
  /// enough because every feature type owns one registry. The port's two
  /// document-symbol registries (`DocumentSymbolService.registry` and
  /// `symbolInformationRegistry`) are one ordered provider pool upstream, so
  /// their registration times must be comparable across the two instances.
  /// A shared monotonic counter preserves the per-registry relative order
  /// (`providersFor` only needs later-registration-first within a registry)
  /// and lets the merged outline list break equal-priority ties the same way
  /// as upstream `_compareByScoreAndTime` (non-builtin before builtin, then
  /// later registration first).
  static int _registrationClock = 0;

  /// Registers [listener] for provider add/remove notifications.
  ///
  /// Mirrors upstream `LanguageFeatureRegistry.onDidChange`: services such as
  /// linked editing re-query when the set of providers changes at runtime.
  /// The returned disposable removes only this registration.
  MonacoDisposable onDidChange(void Function() listener) {
    _changeListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _changeListeners.remove(listener);
    };
  }

  void _notifyChanged() {
    if (_changeListeners.isEmpty) return;
    // A listener may register or dispose providers while being notified; work
    // on a snapshot so every listener that was registered at notification
    // time sees the event exactly once.
    for (final void Function() listener
        in List<void Function()>.of(_changeListeners)) {
      listener();
    }
  }

  /// Registers [provider] for [selector]. [selector] may be a single
  /// [LanguageSelector.language]/[LanguageSelector.pattern] filter or an
  /// array selector ([LanguageSelector.any]) whose filters are matched with
  /// `any` (`some`); an array is one registration (one entry in the registry),
  /// so the provider is listed once even when several of its filters match
  /// the requested language. Higher [priority] wins/comes first.
  /// Equal priorities are ordered non-builtin-before-builtin, then
  /// later-registration-first, by every selection ([providersFor],
  /// [highestPriorityGroupFor], [topPriorityProvidersFor]), mirroring upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`).
  ///
  /// [isBuiltin] is the registration-level counterpart of upstream
  /// `LanguageFilter.isBuiltin` (`languageSelector.ts:20-24`) / the extension
  /// host's `isBuiltin: extension.isBuiltin` when it serializes selectors
  /// (`extHostTypeConverters.ts:188-206`). It is OR'ed with
  /// [LanguageSelector.isBuiltin], so either the selector (for an array, any
  /// of its filters) or the registration can mark a provider as builtin.
  /// Defaults to `false`.
  ///
  /// [label] is optional registration metadata. Upstream's registry has no
  /// such parameter (the document-symbol label lives on the provider as
  /// `displayName`); the port accepts it so hosts can supply the extension
  /// flow's `(metadata.label) || extLabel(extension)` label without wrapping
  /// the provider, and [orderedEntriesFor] exposes it as
  /// [LanguageFeatureEntry.label]. Consumers resolve it against the provider's
  /// structural `displayName` with `documentSymbolProviderLabel` (registration
  /// label wins, empty string kept, null falls back to the provider label).
  MonacoDisposable register({
    required LanguageSelector selector,
    required T provider,
    int priority = 0,
    String? label,
    bool isBuiltin = false,
  }) {
    final _RegisteredProvider<T> entry = _RegisteredProvider<T>(
      selector,
      provider,
      priority,
      _registrationClock++,
      selector.isBuiltin || isBuiltin,
      label,
    );
    _entries.add(entry);
    _notifyChanged();
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      if (_entries.remove(entry)) _notifyChanged();
    };
  }

  /// All providers matching [languageId], highest priority first. Equal
  /// priorities are ordered non-builtin-before-builtin, then
  /// later-registration-first, like upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`): a higher `_score` sorts first,
  /// then a non-builtin selector, then a later `_time`.
  ///
  /// 1:1: `LanguageFeatureRegistry.orderedGroups(model)[0]` — the providers
  /// sharing the highest priority. Upstream buckets groups by `_score` alone
  /// (`languageFeatureRegistry.ts:136-152`), so builtin de-prioritisation
  /// orders members inside the bucket but does not split the group. Upstream's
  /// semantic-token driver only asks that group (`getSemanticTokens.ts:41-44`).
  List<T> highestPriorityGroupFor(String languageId) {
    final List<_RegisteredProvider<T>> matched = _matchingSorted(languageId);
    if (matched.isEmpty) return <T>[];
    final int highest = matched.first.priority;
    return <T>[
      for (final _RegisteredProvider<T> entry in matched)
        if (entry.priority == highest) entry.provider,
    ];
  }

  /// Matching providers with their ordering metadata, in upstream order
  /// (`_compareByScoreAndTime`: higher priority first, equal priorities
  /// non-builtin before builtin, then later registration first). This is the
  /// port counterpart of the entries behind upstream
  /// `LanguageFeatureRegistry.ordered(model)`.
  List<LanguageFeatureEntry<T>> orderedEntriesFor(String languageId) {
    return <LanguageFeatureEntry<T>>[
      for (final _RegisteredProvider<T> entry in _matchingSorted(languageId))
        LanguageFeatureEntry<T>(
          provider: entry.provider,
          priority: entry.priority,
          registrationOrder: entry.order,
          isBuiltin: entry.isBuiltin,
          label: entry.label,
        ),
    ];
  }

  /// All providers matching [languageId] in upstream order:
  /// `LanguageFeatureRegistry.ordered(model)` sorts higher scores first; for
  /// equal scores, non-builtin providers before builtin providers, then later
  /// registrations first via `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`). The port's selector `score`
  /// counterpart is the registration [priority].
  List<T> providersFor(String languageId) {
    return <T>[
      for (final _RegisteredProvider<T> entry in _matchingSorted(languageId))
        entry.provider,
    ];
  }

  /// Providers matching [languageId] that share the highest registered
  /// priority, in upstream order (equal priorities:
  /// non-builtin-before-builtin, then later-registration-first, per
  /// `languageFeatureRegistry.ts:210-232`).
  ///
  /// Mirrors upstream `LanguageFeatureRegistry.orderedGroups(model)[0]`, which
  /// only-top-group features rely on (for example
  /// `DocumentRangeSemanticTokensProvider`). Returns an empty list when nothing
  /// matches.
  List<T> topPriorityProvidersFor(String languageId) =>
      highestPriorityGroupFor(languageId);

  /// Matching entries in upstream order: `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:210-232`) sorts by `_score` descending, then
  /// de-prioritises builtin selectors (non-builtin before builtin), then
  /// `_time` descending (later registration first). The port's explicit
  /// [priority] models upstream's selector `score`; the builtin step reads the
  /// effective builtin flag ([LanguageSelector.isBuiltin], for an array the
  /// `some` over its filters, or `register(isBuiltin:)`). Matching accepts
  /// array selectors through [LanguageSelector.matches]'s `any`.
  List<_RegisteredProvider<T>> _matchingSorted(String languageId) {
    final List<_RegisteredProvider<T>> matched = <_RegisteredProvider<T>>[
      for (final _RegisteredProvider<T> entry in _entries)
        if (entry.selector.matches(languageId)) entry,
    ];
    matched.sort((_RegisteredProvider<T> a, _RegisteredProvider<T> b) {
      final int priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      // De-prioritize built-in providers (`languageFeatureRegistry.ts:217-223`).
      if (a.isBuiltin && !b.isBuiltin) return 1;
      if (!a.isBuiltin && b.isBuiltin) return -1;
      return b.order.compareTo(a.order);
    });
    return matched;
  }

  bool hasProvidersFor(String languageId) =>
      _entries.any((_RegisteredProvider<T> entry) => entry.selector.matches(languageId));

  int get length => _entries.length;

  /// Every registered provider in registration order, selectors ignored.
  ///
  /// Upstream `WorkspaceSymbolProviderRegistry.all()`
  /// (`workbench/contrib/search/common/search.ts:60-83`) is a plain list
  /// without selectors (`register` pushes, `all()` returns a copy), and
  /// `getWorkspaceSymbols` (`:89-137`) asks all of it. Only a feature whose
  /// upstream registry is selector-less may use this; everything else goes
  /// through [providersFor].
  List<T> get all => <T>[
    for (final _RegisteredProvider<T> entry in _entries) entry.provider,
  ];
}
