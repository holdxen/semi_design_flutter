// Provider infrastructure shared by all language features (hover, completion,
// diagnostics, formatting, …). This is the pure scheduling/registration core
// modelled after Monaco's `LanguageFeatureRegistry` and `CancellationToken`.
//
// Providers are registered per language selector with a priority. Each feature
// service (added in later milestones) owns one registry and decides how to
// debounce/cancel requests; this file only owns selection and lifecycle.

/// Disposes one registration. Calling it twice is harmless.
typedef MonacoDisposable = void Function();

/// Minimal cancellation token; providers may poll [isCancelled] while working.
class CancellationToken {
  CancellationToken._(this._source);

  final CancellationTokenSource _source;

  bool get isCancelled => _source._cancelled;

  void throwIfCancelled() {
    if (isCancelled) throw StateError('Operation cancelled');
  }
}

class CancellationTokenSource {
  bool _cancelled = false;
  late final CancellationToken token = CancellationToken._(this);

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }

  void dispose() {
    _cancelled = true;
  }
}

/// Selects the languages a provider applies to.
class LanguageSelector {
  const LanguageSelector.language(String this.languageId) : pattern = null;
  const LanguageSelector.pattern(RegExp this.pattern) : languageId = null;

  final String? languageId;
  final RegExp? pattern;

  bool matches(String id) {
    if (languageId != null) return languageId == id;
    return pattern?.hasMatch(id) ?? false;
  }
}

class _RegisteredProvider<T> {
  _RegisteredProvider(this.selector, this.provider, this.priority, this.order);

  final LanguageSelector selector;
  final T provider;
  final int priority;
  final int order;
}

/// A priority-ordered set of providers selected by language id.
class LanguageFeatureRegistry<T> {
  final List<_RegisteredProvider<T>> _entries = <_RegisteredProvider<T>>[];
  final List<void Function()> _changeListeners = <void Function()>[];
  int _nextOrder = 0;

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

  /// Registers [provider] for [selector]. Higher [priority] wins/comes first.
  /// Equal priorities are ordered later-registration-first by the
  /// highest-priority-group selections ([highestPriorityGroupFor] /
  /// [topPriorityProvidersFor]), mirroring upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:206-227`).
  MonacoDisposable register({
    required LanguageSelector selector,
    required T provider,
    int priority = 0,
  }) {
    final _RegisteredProvider<T> entry =
        _RegisteredProvider<T>(selector, provider, priority, _nextOrder++);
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
  /// priorities are ordered later-registration-first, like upstream
  /// `LanguageFeatureRegistry._compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:206-227`): a higher `_score` sorts first,
  /// then a later `_time` sorts first.
  ///
  /// 1:1: `LanguageFeatureRegistry.orderedGroups(model)[0]` — the providers
  /// sharing the highest priority. Upstream's semantic-token driver only asks
  /// that group (`getSemanticTokens.ts:41-44`).
  List<T> highestPriorityGroupFor(String languageId) {
    final List<_RegisteredProvider<T>> matched = _matchingSorted(languageId);
    if (matched.isEmpty) return <T>[];
    final int highest = matched.first.priority;
    return <T>[
      for (final _RegisteredProvider<T> entry in matched)
        if (entry.priority == highest) entry.provider,
    ];
  }

  /// All providers matching [languageId], highest priority first.
  ///
  /// Equal priorities keep **earlier**-registration order here. This is the
  /// pre-existing ordering the non-semantic feature services were written
  /// against; upstream `LanguageFeatureRegistry.ordered(model)` sorts equal
  /// scores later-registration-first via `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:206-227`). The semantic-token group
  /// selections use the upstream order ([highestPriorityGroupFor] /
  /// [topPriorityProvidersFor]); aligning this method (and its other consumers)
  /// is a known remaining deviation.
  List<T> providersFor(String languageId) {
    final List<_RegisteredProvider<T>> matched = <_RegisteredProvider<T>>[
      for (final _RegisteredProvider<T> entry in _entries)
        if (entry.selector.matches(languageId)) entry,
    ];
    matched.sort((_RegisteredProvider<T> a, _RegisteredProvider<T> b) {
      final int priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      return a.order.compareTo(b.order);
    });
    return <T>[
      for (final _RegisteredProvider<T> entry in matched) entry.provider,
    ];
  }

  /// Providers matching [languageId] that share the highest registered
  /// priority, in upstream order (equal priorities: later-registration-first,
  /// per `languageFeatureRegistry.ts:206-227`).
  ///
  /// Mirrors upstream `LanguageFeatureRegistry.orderedGroups(model)[0]`, which
  /// only-top-group features rely on (for example
  /// `DocumentRangeSemanticTokensProvider`). Returns an empty list when nothing
  /// matches.
  List<T> topPriorityProvidersFor(String languageId) =>
      highestPriorityGroupFor(languageId);

  /// Matching entries in upstream order: `_compareByScoreAndTime`
  /// (`languageFeatureRegistry.ts:206-227`) sorts by `_score` descending, then
  /// `_time` descending (later registration first).
  ///
  /// The port's explicit [priority] models upstream's selector `score`; there
  /// is no `isBuiltin` selector flag in this port, so that middle comparator
  /// step has no counterpart here.
  List<_RegisteredProvider<T>> _matchingSorted(String languageId) {
    final List<_RegisteredProvider<T>> matched = <_RegisteredProvider<T>>[
      for (final _RegisteredProvider<T> entry in _entries)
        if (entry.selector.matches(languageId)) entry,
    ];
    matched.sort((_RegisteredProvider<T> a, _RegisteredProvider<T> b) {
      final int priority = b.priority.compareTo(a.priority);
      if (priority != 0) return priority;
      return b.order.compareTo(a.order);
    });
    return matched;
  }

  bool hasProvidersFor(String languageId) =>
      _entries.any((_RegisteredProvider<T> entry) => entry.selector.matches(languageId));

  int get length => _entries.length;
}
